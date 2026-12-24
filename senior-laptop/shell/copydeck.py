"""Plain-language copy deck: the only place user-facing text lives (docs/ux-spec.md).

Named copydeck (not copy) so it never shadows Python's standard library `copy` module.
Wording is DRAFT until confirmed with her (plan Task 1b).
"""
import os
from collections import defaultdict

COPY = {
    "offline": "The internet isn't connected. Tap Help and {ADMIN_NAME} will sort it out.",
    "printer_paper_ink": "The printer needs paper or ink. Ask {ADMIN_NAME}.",
    "printer_offline": "The printer is switched off. Please switch it on.",
    "new_device_blocked": "A new device was blocked. Ask {ADMIN_NAME}.",
    "download_safe": "Checked and safe.",
    "download_held": "I couldn't check that file yet. Ask {ADMIN_NAME}.",
    "download_blocked": "That file isn't allowed, so it was removed.",
    "downloads_empty": "No files yet.",
    "print_sent": "Sent to the printer.",
    "turn_off_confirm": "Turn off the computer?",
    "turn_off_yes": "Turn off",
    "turn_off_no": "Keep working",
    "help_title": "Need help? Call {ADMIN_NAME}",
    "connected_for_support": "{ADMIN_NAME} can see this computer if you ask.",
    "update_button": "Check for updates",
    "update_running": "Updating. Please wait, this can take a few minutes. Don't turn the computer off.",
    "update_uptodate": "Everything is already up to date.",
    "update_done": "Updated. Everything is ready.",
    "update_failed": "The update didn't work, so the old version is back. Ask {ADMIN_NAME}.",
    "update_unavailable": "Updates aren't available right now. Ask {ADMIN_NAME}.",
    "wifi_button": "Wi-Fi",
    "wifi_title": "Choose your Wi-Fi",
    "wifi_none": "No Wi-Fi networks found yet. Tap Look again.",
    "wifi_password": "Type the Wi-Fi password",
    "wifi_show": "Show the password",
    "wifi_connect": "Connect",
    "wifi_back": "Go back",
    "wifi_again": "Look again",
    "wifi_short": "Wi-Fi passwords are at least 8 letters or numbers.",
    "wifi_connecting": "Connecting. Please wait.",
    "wifi_connected": "Connected. The internet is ready.",
    "wifi_failed": "That didn't work. Check the password and try again.",
    "wifi_unavailable": "Wi-Fi setup isn't available right now. Ask {ADMIN_NAME}.",
    "block_page": "That page isn't available. Tap Help and {ADMIN_NAME} will sort it out.",
}

_FALLBACKS = {"ADMIN_NAME": "your helper", "ADMIN_PHONE": "", "HER_NAME": "there"}


def text(key: str, **extra: str) -> str:
    """Return COPY[key] with {ADMIN_NAME}, {ADMIN_PHONE}, {HER_NAME} filled in."""
    values = defaultdict(str, {k: os.environ.get(k) or v for k, v in _FALLBACKS.items()})
    values.update(extra)
    return COPY[key].format_map(values)
