"""Shell logic with no GTK imports, so it can be tested anywhere (spec section 7)."""
from __future__ import annotations

import json
import os
import subprocess
from dataclasses import dataclass
from datetime import datetime
from pathlib import Path

from copydeck import text


@dataclass(frozen=True)
class Account:
    label: str
    command: list[str]


@dataclass(frozen=True)
class Tile:
    label: str
    command: list[str]
    icon: str
    image: str | None = None            # logo PNG, relative to the shell folder
    accounts: tuple[Account, ...] = ()  # when set, the card shows one button per account


def load_tiles(path: Path) -> list[Tile]:
    tiles = []
    for t in json.loads(Path(path).read_text(encoding="utf-8")):
        accounts = tuple(Account(a["label"], list(a["command"])) for a in t.get("accounts", []))
        tiles.append(Tile(t["label"], list(t["command"]), t["icon"], t.get("image"), accounts))
    return tiles


class ClickDebouncer:
    """Ignore a second click inside the window (a Windows-style double-click does one thing)."""

    def __init__(self, window_ms: int = 600) -> None:
        self.window_ms = window_ms
        self._last: int | None = None

    def accept(self, now_ms: int) -> bool:
        if self._last is not None and now_ms - self._last < self.window_ms:
            return False
        self._last = now_ms
        return True


def greeting(now: datetime, name: str) -> str:
    part = "morning" if now.hour < 12 else "afternoon" if now.hour < 18 else "evening"
    return f"Good {part}, {name}"


def date_text(now: datetime) -> str:
    return f"{now:%A} {now.day} {now:%B}"


def clock_text(now: datetime) -> str:
    return f"{now.hour % 12 or 12}:{now.minute:02d} {'AM' if now.hour < 12 else 'PM'}"


def help_lines(connected: bool) -> list[str]:
    lines = [text("help_title")]
    phone = os.environ.get("ADMIN_PHONE", "")
    if phone:
        lines.append(phone)
    if connected:
        lines.append(text("connected_for_support"))
    return lines


def load_env_file(path: Path) -> None:
    """Read KEY=value lines (optionally quoted) into os.environ without overriding real values."""
    try:
        content = Path(path).read_text()
    except OSError:
        return
    for line in content.splitlines():
        line = line.strip()
        if not line or line.startswith("#") or "=" not in line:
            continue
        key, value = line.split("=", 1)
        os.environ.setdefault(key.strip(), value.strip().strip('"'))


def support_connected(run=subprocess.run) -> bool:
    try:
        out = run(["tailscale", "status", "--json"], capture_output=True, text=True, timeout=5)
    except (OSError, subprocess.SubprocessError):
        return False
    return '"BackendState": "Running"' in out.stdout


class DelayedConfirm:
    """A confirmation that ignores clicks until it has been on screen for a moment, so the
    second click of a double-click can never confirm it."""

    def __init__(self, delay_ms: int = 1000) -> None:
        self.delay_ms = delay_ms
        self._shown: int | None = None

    def shown(self, now_ms: int) -> None:
        self._shown = now_ms

    def accept(self, now_ms: int) -> bool:
        return self._shown is not None and now_ms - self._shown >= self.delay_ms


def stop_process(proc, timeout: float = 5.0) -> None:
    """Ask an app to quit, wait for it, and kill it if it hangs (so the next launch of the same
    Firefox profile never meets a half-closed one)."""
    if proc is None or proc.poll() is not None:
        return
    proc.terminate()
    try:
        proc.wait(timeout=timeout)
    except subprocess.TimeoutExpired:
        proc.kill()
        proc.wait()


def list_downloads(directory: Path) -> list[Path]:
    """Her delivered files, newest first, without hidden or partial leftovers."""
    directory = Path(directory)
    if not directory.is_dir():
        return []
    files = [p for p in directory.iterdir() if p.is_file() and not p.name.startswith(".")]
    return sorted(files, key=lambda p: p.stat().st_mtime, reverse=True)


# ---- "Check for updates": she only drops a flag; a root service does the work ----
UPDATE_REQUEST = Path("/run/senior-laptop-update/request")
UPDATE_STATUS = Path("/run/senior-laptop-status/update")
UPDATE_STATES = ("running", "uptodate", "done", "failed")
_UPDATE_COPY = {"running": "update_running", "uptodate": "update_uptodate",
                "done": "update_done", "failed": "update_failed"}


def request_update(request: Path = UPDATE_REQUEST) -> bool:
    """Ask the root update service to run. False if a request is already waiting or it can't be made."""
    try:
        fd = os.open(request, os.O_CREAT | os.O_EXCL | os.O_WRONLY, 0o600)
    except OSError:
        return False
    os.close(fd)
    return True


def parse_update_status(text_value: str):
    """'done 1766400000' -> ('done', 1766400000); anything unexpected -> None."""
    parts = text_value.split()
    if len(parts) != 2 or parts[0] not in UPDATE_STATES or not parts[1].isdigit():
        return None
    return parts[0], int(parts[1])


def update_outcome(text_value: str, since: int):
    """The state to act on, ignoring anything written before `since` (an older update's result)."""
    parsed = parse_update_status(text_value)
    if parsed is None or parsed[1] < since:
        return None
    return parsed[0]


def update_copy_key(state: str) -> str:
    return _UPDATE_COPY[state]


# ---- Wi-Fi screen: list networks ourselves; a root helper does the connecting ----
WIFI_REQUEST = Path("/run/senior-laptop-wifi/request")
WIFI_STATUS = Path("/run/senior-laptop-status/wifi")
WIFI_SCAN = ["nmcli", "-t", "-f", "SSID,SIGNAL,SECURITY", "device", "wifi", "list"]


@dataclass(frozen=True)
class Network:
    ssid: str
    signal: int
    sae: bool       # WPA3 only


def _split_terse(line: str) -> list[str]:
    """Split one `nmcli -t` line: ':' separates fields, backslash escapes."""
    fields, current, escaped = [], "", False
    for char in line:
        if escaped:
            current, escaped = current + char, False
        elif char == "\\":
            escaped = True
        elif char == ":":
            fields.append(current)
            current = ""
        else:
            current += char
    fields.append(current)
    return fields


def parse_wifi_scan(output: str) -> list[Network]:
    """Password-protected, named networks, strongest first, one entry per name."""
    best: dict[str, Network] = {}
    for line in output.splitlines():
        fields = _split_terse(line)
        if len(fields) != 3 or not fields[0] or not fields[1].isdigit():
            continue
        ssid, signal, security = fields[0], int(fields[1]), fields[2]
        if "WPA" not in security:
            continue                      # no open or out-of-date networks
        sae = "WPA3" in security and "WPA2" not in security and "WPA1" not in security
        if ssid not in best or signal > best[ssid].signal:
            best[ssid] = Network(ssid, signal, sae)
    return sorted(best.values(), key=lambda n: n.signal, reverse=True)


def wifi_password_ok(password: str) -> bool:
    return 8 <= len(password) <= 63


def request_wifi(ssid: str, password: str, sae: bool, request: Path = WIFI_REQUEST) -> bool:
    """Hand the details to the root helper. Written aside then linked, so it is never seen half done."""
    request = Path(request)
    aside = request.with_name(request.name + ".new")
    try:
        fd = os.open(aside, os.O_CREAT | os.O_EXCL | os.O_WRONLY, 0o600)
    except FileExistsError:
        aside.unlink(missing_ok=True)
        return False
    except OSError:
        return False
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as handle:
            json.dump({"ssid": ssid, "password": password, "sae": sae}, handle)
        os.link(aside, request)          # fails if a request is already waiting
        return True
    except OSError:
        return False
    finally:
        aside.unlink(missing_ok=True)


def wifi_outcome(text_value: str, since: int):
    parts = text_value.split()
    if len(parts) != 2 or parts[0] not in ("connecting", "connected", "failed") or not parts[1].isdigit():
        return None
    return parts[0] if int(parts[1]) >= since else None
