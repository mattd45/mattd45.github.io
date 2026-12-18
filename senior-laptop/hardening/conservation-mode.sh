#!/usr/bin/env bash
# Cap battery charge at about 80% (Lenovo "Conservation Mode"). Installed to
# /usr/local/sbin/senior-laptop-conservation and run at every boot by conservation-mode.service.
# SYSFS_ROOT is overridable for tests. Never fails: a missing interface must not break boot.
set -u
root="${SYSFS_ROOT:-/sys}"
done_any=0
shopt -s nullglob
# Lenovo ideapad_laptop driver: 1 = stop charging at ~60-80%.
for f in "$root"/devices/platform/*/VPC2004:*/conservation_mode "$root"/bus/platform/drivers/ideapad_acpi/VPC2004:*/conservation_mode; do
  if echo 1 >"$f" 2>/dev/null; then echo "conservation_mode on: $f"; done_any=1; break; fi
done
# Generic kernel interface (newer kernels/models).
for f in "$root"/class/power_supply/BAT*/charge_control_end_threshold; do
  if echo 80 >"$f" 2>/dev/null; then echo "charge limit 80: $f"; done_any=1; fi
done
[ "$done_any" = 1 ] || echo "no conservation interface found under $root (driver ideapad_laptop loaded?)"
exit 0
