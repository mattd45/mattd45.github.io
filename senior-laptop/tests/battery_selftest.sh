#!/usr/bin/env bash
# Self-test for hardening/conservation-mode.sh against a fake sysfs tree.
set -u
HERE="$(cd "$(dirname "$0")/.." && pwd)"
HELPER="$HERE/hardening/conservation-mode.sh"
fail=0
bad() { echo "FAIL: $1"; fail=1; }
d="$(mktemp -d)"; trap 'rm -rf "$d"' EXIT
[ -f "$HELPER" ] || { echo "FAIL: $HELPER missing"; exit 1; }

# 1. Lenovo ideapad_laptop file is set to 1.
mkdir -p "$d/a/devices/platform/PNP0C09:00/VPC2004:00"
echo 0 >"$d/a/devices/platform/PNP0C09:00/VPC2004:00/conservation_mode"
SYSFS_ROOT="$d/a" bash "$HELPER" >/dev/null 2>&1 || bad "conservation_mode case should exit 0"
[ "$(cat "$d/a/devices/platform/PNP0C09:00/VPC2004:00/conservation_mode")" = 1 ] || bad "conservation_mode not set to 1"

# 2. Generic battery threshold is capped at 80.
mkdir -p "$d/b/class/power_supply/BAT0"
echo 100 >"$d/b/class/power_supply/BAT0/charge_control_end_threshold"
SYSFS_ROOT="$d/b" bash "$HELPER" >/dev/null 2>&1 || bad "threshold case should exit 0"
[ "$(cat "$d/b/class/power_supply/BAT0/charge_control_end_threshold")" = 80 ] || bad "threshold not set to 80"

# 3. Neither interface present: exit 0 (never fail boot) and say so.
mkdir -p "$d/c"
out="$(SYSFS_ROOT="$d/c" bash "$HELPER" 2>&1)" || bad "no-interface case must exit 0"
grep -qi 'no conservation' <<<"$out" || bad "no-interface case should say so"

[ $fail -eq 0 ] && echo "battery selftest OK"
exit $fail
