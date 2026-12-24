#!/usr/bin/env python3
"""Root helper behind the Wi-Fi screen (decisions B12). Run by senior-laptop-wifi.service.

The request file is written by the grandma account, so it is untrusted: it is size-limited, never
followed through a symlink, strictly checked, and its values only ever become separate nmcli
arguments (no shell). New profiles always ignore the router's DNS, so Quad9 stays in charge.
"""
import json
import os
import re
import stat
import subprocess
import sys
import time

REQUEST = "/run/senior-laptop-wifi/request"
STATUS = "/run/senior-laptop-status/wifi"


def parse_request(raw):
    """(ssid, password, sae) or None."""
    try:
        data = json.loads(raw)
        ssid, password, sae = data["ssid"], data["password"], data.get("sae", False)
    except (ValueError, KeyError, TypeError, AttributeError, RecursionError):
        return None
    if not isinstance(ssid, str) or not isinstance(password, str) or not isinstance(sae, bool):
        return None
    try:
        ssid_bytes = len(ssid.encode("utf-8"))
    except UnicodeError:
        return None
    if not 1 <= ssid_bytes <= 32 or not 8 <= len(password) <= 63:
        return None
    if not ssid.isprintable() or not password.isprintable():
        return None
    return ssid, password, sae


def add_command(ssid, password, sae):
    return ["nmcli", "connection", "add", "type", "wifi", "con-name", ssid, "ssid", ssid,
            "wifi-sec.key-mgmt", "sae" if sae else "wpa-psk", "wifi-sec.psk", password,
            "ipv4.ignore-auto-dns", "yes", "ipv6.ignore-auto-dns", "yes", "connection.autoconnect", "yes"]


def _profiles_named(name, run):
    out = run(["nmcli", "-t", "-f", "UUID,NAME", "connection", "show"], capture_output=True, text=True,
              timeout=30).stdout
    found = []
    for line in out.splitlines():
        uuid, _, rest = line.partition(":")
        if rest.replace("\\:", ":").replace("\\\\", "\\") == name:
            found.append(uuid)
    return found


def connect(ssid, password, sae, run=subprocess.run):
    """Add and start a profile. The old one for this network is removed only if the new one works."""
    old = _profiles_named(ssid, run)
    added = run(add_command(ssid, password, sae), capture_output=True, text=True, timeout=30)
    match = re.search(r"\(([0-9a-f-]{36})\)", added.stdout or "")
    if added.returncode != 0 or not match:
        return False
    new = match.group(1)
    try:
        up = run(["nmcli", "--wait", "45", "connection", "up", "uuid", new], capture_output=True,
                 text=True, timeout=60).returncode == 0
    except subprocess.TimeoutExpired:
        up = False
    for uuid in (old if up else [new]):
        run(["nmcli", "connection", "delete", "uuid", uuid], capture_output=True, text=True, timeout=30)
    return up


def read_request(path=REQUEST):
    """Read and delete the flag file without following links."""
    try:
        fd = os.open(path, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK)
    except OSError:
        _remove(path)
        return ""
    try:
        if not stat.S_ISREG(os.fstat(fd).st_mode):
            return ""
        return os.read(fd, 1024).decode("utf-8", "replace")
    finally:
        os.close(fd)
        _remove(path)


def _remove(path):
    try:
        os.unlink(path)
    except IsADirectoryError:
        os.rmdir(path)          # an empty directory would otherwise retrigger the path unit
    except OSError:
        pass


def write_status(state):
    with open(STATUS + ".tmp", "w", encoding="utf-8") as handle:
        handle.write(f"{state} {int(time.time())}\n")
    os.chmod(STATUS + ".tmp", 0o644)
    os.replace(STATUS + ".tmp", STATUS)


def main():
    request = parse_request(read_request())
    if request is None:
        write_status("failed")
        return 1
    write_status("connecting")
    try:
        ok = connect(*request)
    except (OSError, subprocess.SubprocessError) as error:
        print(f"nmcli failed: {type(error).__name__}", file=sys.stderr)   # never print the arguments
        ok = False
    write_status("connected" if ok else "failed")
    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main())
