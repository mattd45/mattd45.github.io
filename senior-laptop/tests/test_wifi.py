"""Tests for the Wi-Fi screen (decisions B12): parsing and the root helper's input checks."""
import importlib.util
import json
import sys
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "shell"))
import core  # noqa: E402


def helper():
    path = ROOT / "hardening" / "wifi_apply.py"
    assert path.exists(), "hardening/wifi_apply.py is missing"
    spec = importlib.util.spec_from_file_location("wifi_apply", path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def test_scan_output_becomes_a_clean_list_strongest_first():
    out = "Weak:30:WPA2\nHome\\:Net:80:WPA2 WPA3\nHome\\:Net:40:WPA2\nOpenCafe:99:\n:70:WPA2\nNew:60:WPA3\n"
    nets = core.parse_wifi_scan(out)
    assert [n.ssid for n in nets] == ["Home:Net", "New", "Weak"]   # no open or hidden ones, no duplicates
    assert nets[0].signal == 80
    assert [n.sae for n in nets] == [False, True, False]           # WPA3-only needs SAE


def test_wifi_request_is_written_atomically_and_only_once(tmp_path):
    flag = tmp_path / "request"
    assert core.request_wifi("Home", "password1", False, flag) is True
    assert json.loads(flag.read_text(encoding="utf-8")) == {"ssid": "Home", "password": "password1", "sae": False}
    assert core.request_wifi("Home", "password1", False, flag) is False
    assert core.request_wifi("Home", "password1", False, tmp_path / "nope" / "request") is False
    assert sorted(p.name for p in tmp_path.iterdir()) == ["request"]


def test_password_length_is_checked_before_asking():
    assert core.wifi_password_ok("12345678") and core.wifi_password_ok("x" * 63)
    assert not core.wifi_password_ok("1234567") and not core.wifi_password_ok("x" * 64)


def test_helper_rejects_anything_unexpected():
    h = helper()
    assert h.parse_request('{"ssid":"Home","password":"password1","sae":false}') == ("Home", "password1", False)
    for bad in ("", "[]", "not json", '{"ssid":"","password":"password1"}',
                '{"ssid":"a\\nb","password":"password1"}', '{"ssid":"%s","password":"password1"}' % ("x" * 33),
                '{"ssid":"Home","password":"short"}', '{"ssid":"Home","password":12345678}',
                '{"ssid":"Home","password":"pass\\u0000word1"}', "[" * 2000):
        assert h.parse_request(bad) is None, bad


def test_helper_keeps_quad9_dns_and_never_uses_a_shell():
    h = helper()
    args = h.add_command("--Home; rm -rf /", "password1", sae=False)
    assert args[0] == "nmcli" and "--Home; rm -rf /" in args
    assert args[args.index("ipv4.ignore-auto-dns") + 1] == "yes"
    assert args[args.index("ipv6.ignore-auto-dns") + 1] == "yes"
    assert args[args.index("wifi-sec.key-mgmt") + 1] == "wpa-psk"
    assert "sae" in h.add_command("Home", "password1", sae=True)


class Result:
    def __init__(self, returncode=0, stdout=""):
        self.returncode, self.stdout = returncode, stdout


def fake_nmcli(up_works):
    calls = []

    def run(args, **_kwargs):
        calls.append(args)
        if args[1:3] == ["-t", "-f"]:
            return Result(stdout="old-uuid:Home\nother:Else\n")
        if "add" in args:
            return Result(stdout="Connection 'Home' (11111111-2222-3333-4444-555555555555) successfully added.\n")
        if "up" in args:
            return Result(0 if up_works else 4)
        return Result()
    return run, calls


def test_a_working_password_replaces_the_old_profile():
    run, calls = fake_nmcli(up_works=True)
    assert helper().connect("Home", "password1", False, run=run) is True
    assert ["nmcli", "connection", "delete", "uuid", "old-uuid"] in calls
    assert not any(c[-1].startswith("11111111") and "delete" in c for c in calls)


def test_a_wrong_password_removes_the_new_profile_and_keeps_the_old_one():
    run, calls = fake_nmcli(up_works=False)
    assert helper().connect("Home", "wrongpass1", False, run=run) is False
    assert ["nmcli", "connection", "delete", "uuid", "11111111-2222-3333-4444-555555555555"] in calls
    assert not any("old-uuid" in c for c in calls)


def test_wifi_copy_is_present():
    import copydeck
    for key in ("wifi_button", "wifi_title", "wifi_none", "wifi_password", "wifi_show", "wifi_connect",
                "wifi_back", "wifi_again", "wifi_short", "wifi_connecting", "wifi_connected", "wifi_failed",
                "wifi_unavailable"):
        assert copydeck.text(key).strip(), key
