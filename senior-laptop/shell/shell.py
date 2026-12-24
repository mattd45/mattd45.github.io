#!/usr/bin/env python3
"""The custom shell: Home screen, bottom bar and messages (spec section 7).

Needs GTK 3 and gtk-layer-shell; runs inside the locked-down sway session. Logic lives in
core.py and messages.py (tested off-device); this file only wires widgets to it.
"""
import os
import subprocess
import sys
import urllib.parse
from datetime import datetime
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))

import gi  # noqa: E402

gi.require_version("Gtk", "3.0")
gi.require_version("Gdk", "3.0")
gi.require_version("GtkLayerShell", "0.1")
from gi.repository import Gdk, GdkPixbuf, GLib, Gtk, GtkLayerShell, Pango  # noqa: E402

import core  # noqa: E402
import messages  # noqa: E402
from copydeck import text  # noqa: E402

core.load_env_file(Path("/etc/senior-laptop.env"))
DOWNLOADS = Path(os.environ.get("SENIOR_DOWNLOADS", "/home/grandma/Downloads"))


def big_button(label, css_class=None):
    button = Gtk.Button(label=label)
    if css_class:
        button.get_style_context().add_class(css_class)
    return button


class Toast(Gtk.Window):
    """A large, calm message at the top of the screen. Goes away on click or after 10 seconds."""

    def __init__(self, message):
        super().__init__()
        GtkLayerShell.init_for_window(self)
        GtkLayerShell.set_layer(self, GtkLayerShell.Layer.OVERLAY)
        GtkLayerShell.set_anchor(self, GtkLayerShell.Edge.TOP, True)
        GtkLayerShell.set_margin(self, GtkLayerShell.Edge.TOP, 40)
        GtkLayerShell.set_keyboard_mode(self, GtkLayerShell.KeyboardMode.NONE)
        box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=16)
        box.get_style_context().add_class("toast")
        label = Gtk.Label(label=message)
        label.set_line_wrap(True)
        ok = big_button("OK")
        ok.connect("clicked", lambda _b: self.destroy())
        box.pack_start(label, True, True, 0)
        box.pack_start(ok, False, False, 0)
        self.add(box)
        self.show_all()
        GLib.timeout_add_seconds(10, self._expire)

    def _expire(self):
        self.destroy()
        return False


class Shell:
    def __init__(self):
        self.tiles = core.load_tiles(HERE / "tiles.json")
        self.debounce = core.ClickDebouncer()
        self.confirm = core.DelayedConfirm()
        self.app = None
        self.seen_messages = set()
        self.active_alerts = set()
        self.update_since = 0
        self.update_polls = 0
        self._build_main()
        self._build_bar()
        self._tick()          # after both windows exist: it updates the greeting and the bar clock
        GLib.timeout_add_seconds(1, self._tick)
        GLib.timeout_add_seconds(2, self._poll_spool)
        GLib.timeout_add_seconds(20, self._poll_status)
        GLib.timeout_add_seconds(3, lambda: self._announce_last_update() and False)

    # ---- windows ----
    def _build_main(self):
        self.main = Gtk.Window()
        self.main.set_decorated(False)
        self.main.maximize()
        self.stack = Gtk.Stack()
        self.main.add(self.stack)
        self._build_home()
        self.stack.add_named(Gtk.Box(), "help")
        self.stack.add_named(Gtk.Box(), "downloads")
        self.stack.add_named(self._turn_off_page(), "turnoff")
        self.main.show_all()

    def _page(self):
        box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=24)
        box.set_border_width(40)
        box.get_style_context().add_class("page")
        return box

    def _chip(self, index, tile):
        """The icon square: the real logo if the tile has one, otherwise the emoji."""
        chip = Gtk.Box(halign=Gtk.Align.START)
        for name in ("icon-chip", f"chip-{index % 5}"):
            chip.get_style_context().add_class(name)
        if tile.image:
            logo = Gtk.Image.new_from_pixbuf(
                GdkPixbuf.Pixbuf.new_from_file_at_size(str(HERE / tile.image), 96, 96))
        else:
            logo = Gtk.Label(label=tile.icon)
            logo.get_style_context().add_class("icon-emoji")
        chip.set_center_widget(logo)
        return chip

    def _card(self, index, tile):
        """One big white card: icon square, the name, and 'Open' (or one button per account)."""
        box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=16)
        title = Gtk.Label(label=tile.label, xalign=0)
        title.set_line_wrap(True)
        title.get_style_context().add_class("card-title")
        box.pack_start(self._chip(index, tile), False, False, 0)
        box.pack_start(title, True, True, 0)
        if tile.accounts:
            for account in reversed(tile.accounts):   # pack_end stacks upwards, so reverse keeps 1 above 2
                pick = big_button(account.label, "account")
                pick.connect("clicked", lambda _b, a=account: self._on_account(a))
                box.pack_end(pick, False, False, 0)
            box.get_style_context().add_class("card")
            return box
        opener = Gtk.Label(label="Open  \u2192", xalign=0)
        opener.get_style_context().add_class("card-open")
        box.pack_end(opener, False, False, 0)
        button = Gtk.Button()
        button.get_style_context().add_class("card")
        button.add(box)
        button.connect("clicked", self._on_tile, tile)
        return button

    def _on_account(self, account):
        if self._click_ok():
            self.launch(account.command)

    def _build_home(self):
        page = self._page()
        header = Gtk.Box(spacing=48)
        self.clock_big = Gtk.Label(xalign=0)
        self.clock_big.get_style_context().add_class("clock-big")
        words = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, valign=Gtk.Align.CENTER)
        self.greeting = Gtk.Label(xalign=0)
        self.greeting.get_style_context().add_class("greeting")
        self.datetime = Gtk.Label(xalign=0)
        self.datetime.get_style_context().add_class("datetime")
        words.pack_start(self.greeting, False, False, 0)
        words.pack_start(self.datetime, False, False, 0)
        header.pack_start(self.clock_big, False, False, 0)
        header.pack_start(words, False, False, 0)
        page.pack_start(header, False, False, 0)
        cards = Gtk.Box(spacing=24, homogeneous=True, valign=Gtk.Align.CENTER)
        for index, tile in enumerate(self.tiles):
            cards.pack_start(self._card(index, tile), True, True, 0)
        page.pack_start(cards, True, True, 0)
        off = big_button("Turn off", "danger")
        off.set_halign(Gtk.Align.END)
        off.connect("clicked", lambda _b: self._on_turn_off())
        page.pack_start(off, False, False, 0)
        self.stack.add_named(page, "home")

    def _turn_off_page(self):
        page = self._page()
        page.pack_start(Gtk.Label(label=text("turn_off_confirm")), True, True, 0)
        keep = big_button(text("turn_off_no"), "danger")
        keep.connect("clicked", lambda _b: self.go_home())
        self.keep_button = keep
        yes = big_button(text("turn_off_yes"), "danger")
        yes.connect("clicked", lambda _b: self._power_off())
        page.pack_start(keep, False, False, 0)   # "Keep working" comes first and is the default
        page.pack_start(yes, False, False, 0)
        return page

    def _build_bar(self):
        self.bar = Gtk.Window()
        GtkLayerShell.init_for_window(self.bar)
        GtkLayerShell.set_layer(self.bar, GtkLayerShell.Layer.OVERLAY)   # stays visible over fullscreen Firefox
        for edge in (GtkLayerShell.Edge.BOTTOM, GtkLayerShell.Edge.LEFT, GtkLayerShell.Edge.RIGHT):
            GtkLayerShell.set_anchor(self.bar, edge, True)
        GtkLayerShell.auto_exclusive_zone_enable(self.bar)
        GtkLayerShell.set_keyboard_mode(self.bar, GtkLayerShell.KeyboardMode.NONE)
        box = Gtk.Box(spacing=6)
        box.get_style_context().add_class("bar")
        for label, handler in (("Home", self.go_home), ("Back", self.back), ("Print", self.print_page),
                               ("Volume -", lambda: self.volume("5%-")), ("Volume +", lambda: self.volume("5%+")),
                               ("Help", self.show_help)):
            button = big_button(label)
            button.connect("clicked", lambda _b, h=handler: h())
            box.pack_start(button, False, False, 0)
        self.clock = Gtk.Label()
        self.clock.get_style_context().add_class("clock")
        box.pack_end(self.clock, False, False, 0)
        self.bar.add(box)
        self.bar.show_all()

    # ---- behaviour ----
    def _tick(self):
        now = datetime.now()
        self.greeting.set_text(core.greeting(now, os.environ.get("HER_NAME", "there")))
        self.clock_big.set_text(core.clock_text(now))
        self.datetime.set_text(core.date_text(now))
        self.clock.set_text(core.clock_text(now))
        if self.app is not None and self.app.poll() is not None:
            self.go_home()
        return True

    def _now_ms(self):
        return GLib.get_monotonic_time() // 1000

    def _click_ok(self):
        return self.debounce.accept(self._now_ms())

    def _on_turn_off(self):
        if not self._click_ok():
            return
        self.confirm.shown(self._now_ms())
        self.stack.set_visible_child_name("turnoff")
        self.keep_button.grab_focus()                  # "Keep working" is the default

    def _power_off(self):
        if self.confirm.accept(self._now_ms()):        # ignore the second click of a double-click
            subprocess.Popen(["systemctl", "poweroff"])

    def _on_tile(self, _button, tile):
        if not self._click_ok():
            return
        if tile.command[0] == "internal:help":
            self.show_help()
        elif tile.command[0] == "internal:downloads":
            self.show_downloads()
        else:
            self.launch(tile.command)

    def launch(self, command):
        self._stop_app()
        self.app = subprocess.Popen(command)
        self.main.hide()

    def _stop_app(self):
        core.stop_process(self.app)
        self.app = None

    def go_home(self):
        self._stop_app()
        self.stack.set_visible_child_name("home")
        self.main.show()

    def show_help(self):
        self._stop_app()
        page = self._page()
        for line in core.help_lines(core.support_connected()):
            label = Gtk.Label(label=line)
            label.set_line_wrap(True)
            page.pack_start(label, False, False, 0)
        check = big_button(text("update_button"), "filebtn")
        check.connect("clicked", lambda _b: self.check_for_updates())
        wifi = big_button(text("wifi_button"), "filebtn")
        wifi.connect("clicked", lambda _b: self.show_wifi())
        page.pack_start(wifi, False, False, 0)
        page.pack_start(check, False, False, 0)
        self._replace_page("help", page)

    # ---- "Check for updates": drop a flag, then watch the status file a root service writes ----
    def check_for_updates(self):
        if not self._click_ok():
            return
        self.update_since = int(datetime.now().timestamp())
        if not core.request_update():
            Toast(text("update_unavailable"))
            return
        self.update_polls = 0
        page = self._page()
        self.update_label = Gtk.Label(label=text("update_running"))
        self.update_label.set_line_wrap(True)
        self.update_ok = big_button("OK", "filebtn")
        self.update_ok.connect("clicked", lambda _b: self.go_home())
        page.pack_start(self.update_label, True, True, 0)
        page.pack_start(self.update_ok, False, False, 0)
        self._replace_page("update", page)
        self.update_ok.set_sensitive(False)
        GLib.timeout_add_seconds(2, self._poll_update)

    def _poll_update(self):
        self.update_polls += 1
        try:
            status = core.UPDATE_STATUS.read_text()
        except OSError:
            status = ""
        outcome = core.update_outcome(status, self.update_since)
        if outcome in ("uptodate", "done", "failed"):
            self.update_label.set_text(text(core.update_copy_key(outcome)))
            self.update_ok.set_sensitive(True)
            return False
        if self.update_polls > 900:          # 30 minutes with no answer: stop waiting
            self.update_label.set_text(text("update_failed"))
            self.update_ok.set_sensitive(True)
            return False
        return True

    def _announce_last_update(self):
        """The Home screen restarts during an update, so say how it went once it is back."""
        try:
            parsed = core.parse_update_status(core.UPDATE_STATUS.read_text())
        except OSError:
            return
        if parsed and parsed[0] in ("done", "failed") and datetime.now().timestamp() - parsed[1] < 300:
            Toast(text(core.update_copy_key(parsed[0])))

    # ---- Wi-Fi: pick a network, type the password; a root helper connects ----
    def show_wifi(self):
        page = self._page()
        page.pack_start(Gtk.Label(label=text("wifi_title")), False, False, 0)
        try:
            out = subprocess.run(core.WIFI_SCAN, capture_output=True, text=True, timeout=20).stdout
        except (OSError, subprocess.SubprocessError):
            out = ""
        networks = core.parse_wifi_scan(out)
        listing = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=16)
        for network in networks:
            button = big_button(f"{network.ssid}   ({network.signal}%)", "filebtn")
            button.connect("clicked", lambda _b, n=network: self.show_wifi_password(n))
            listing.pack_start(button, False, False, 0)
        if not networks:
            listing.pack_start(Gtk.Label(label=text("wifi_none")), False, False, 0)
        scroller = Gtk.ScrolledWindow()
        scroller.add(listing)
        page.pack_start(scroller, True, True, 0)
        again = big_button(text("wifi_again"), "filebtn")
        again.connect("clicked", lambda _b: self.show_wifi())
        page.pack_start(again, False, False, 0)
        self._replace_page("wifi", page)

    def show_wifi_password(self, network):
        page = self._page()
        for line in (network.ssid, text("wifi_password")):
            page.pack_start(Gtk.Label(label=line), False, False, 0)
        entry = Gtk.Entry()
        entry.set_max_length(63)
        show = Gtk.CheckButton(label=text("wifi_show"))
        show.set_active(True)                      # easier to type when you can see it
        show.connect("toggled", lambda box: entry.set_visibility(box.get_active()))
        note = Gtk.Label()
        connect = big_button(text("wifi_connect"), "filebtn")
        back = big_button(text("wifi_back"), "filebtn")
        submit = lambda _w: self.connect_wifi(network, entry.get_text(), note)
        connect.connect("clicked", submit)
        entry.connect("activate", submit)          # the Enter key works too
        back.connect("clicked", lambda _b: self.show_wifi())
        for widget in (entry, show, note, connect, back):
            page.pack_start(widget, False, False, 0)
        self._replace_page("wifi-password", page)
        entry.grab_focus()

    def connect_wifi(self, network, password, note):
        if not self._click_ok():
            return
        if not core.wifi_password_ok(password):
            note.set_text(text("wifi_short"))
            return
        since = int(datetime.now().timestamp())
        if not core.request_wifi(network.ssid, password, network.sae):
            note.set_text(text("wifi_unavailable"))
            return
        page = self._page()
        label = Gtk.Label(label=text("wifi_connecting"))
        label.set_line_wrap(True)
        done = big_button("OK", "filebtn")
        done.connect("clicked", lambda _b: self.go_home())
        page.pack_start(label, True, True, 0)
        page.pack_start(done, False, False, 0)
        self._replace_page("wifi-result", page)
        done.set_sensitive(False)
        polls = [0]

        def poll():
            polls[0] += 1
            try:
                status = core.WIFI_STATUS.read_text()
            except OSError:
                status = ""
            outcome = core.wifi_outcome(status, since)
            if outcome not in ("connected", "failed") and polls[0] < 60:
                return True
            label.set_text(text("wifi_connected" if outcome == "connected" else "wifi_failed"))
            done.set_sensitive(True)
            return False

        GLib.timeout_add_seconds(2, poll)

    def show_downloads(self):
        page = self._page()
        files = core.list_downloads(DOWNLOADS)
        if not files:
            page.pack_start(Gtk.Label(label=text("downloads_empty")), False, False, 0)
        listing = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=16)
        for path in files:
            button = big_button(path.name, "filebtn")
            button.get_child().set_ellipsize(Pango.EllipsizeMode.MIDDLE)
            url = "file://" + urllib.parse.quote(str(path))
            button.connect("clicked", lambda _b, u=url: self.launch(
                ["firefox-esr", "--no-remote", "--kiosk", "-P", "google", u]))
            listing.pack_start(button, False, False, 0)
        scroller = Gtk.ScrolledWindow()
        scroller.add(listing)
        page.pack_start(scroller, True, True, 0)
        self._replace_page("downloads", page)

    def _replace_page(self, name, page):
        old = self.stack.get_child_by_name(name)
        if old is not None:
            self.stack.remove(old)
        page.show_all()
        self.stack.add_named(page, name)
        self.stack.set_visible_child_name(name)
        self.main.show()

    def back(self):
        subprocess.Popen(["wtype", "-M", "alt", "-k", "Left", "-m", "alt"])

    def print_page(self):
        subprocess.Popen(["wtype", "-M", "ctrl", "-k", "p", "-m", "ctrl"])
        GLib.timeout_add_seconds(2, lambda: Toast(text("print_sent")) and False)

    def volume(self, step):
        subprocess.Popen(["wpctl", "set-volume", "@DEFAULT_AUDIO_SINK@", step])

    # ---- messages ----
    def _poll_spool(self):
        for message in messages.read_new_messages(messages.SPOOL, self.seen_messages):
            Toast(message)
        return True

    def _poll_status(self):
        current = {m for m in (messages.connectivity_message(), messages.printer_message(),
                               messages.usb_blocked_message()) if m}
        for message in current - self.active_alerts:   # only announce a problem when it first appears
            Toast(message)
        self.active_alerts = current
        return True


def main():
    css = Gtk.CssProvider()
    css.load_from_path(str(HERE / "theme.css"))
    Gtk.StyleContext.add_provider_for_screen(Gdk.Screen.get_default(), css,
                                             Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION)
    Shell()
    Gtk.main()


if __name__ == "__main__":
    main()
