#!/usr/bin/env bash
# Task 8: CUPS (admin-only) with her USB printer, and USBGuard allowing only her devices.
# Plug in any external mouse/keyboard (and the printer, unless NO_PRINTER=1) BEFORE running this: USBGuard learns them now.
set -euo pipefail
# shellcheck source-path=SCRIPTDIR source=lib.sh
. "$(dirname "$0")/lib.sh"
require_root
KIT="${SENIOR_LAPTOP_DIR:-$(cd "$(dirname "$0")/.." && pwd)}"
name="${PRINTER_NAME:-Home-Printer}"

run apt-get install -y cups ipp-usb usbguard python3
run systemctl enable --now cups ipp-usb
run_ok systemctl disable --now cups-browsed          # network printer discovery: not needed, has had remote bugs
run_ok gpasswd -d grandma lpadmin
run_ok usermod -aG lpadmin admin

# The queue: driverless where the printer supports it (plan Task 8 step 1 picks the driver otherwise).
# NO_PRINTER=1 (config.env) skips it: the printer may be at her house. Re-run `--only 08` there with it plugged in.
if [ "${NO_PRINTER:-0}" = 1 ]; then
  log "NO_PRINTER=1: skipping the printer queue; re-run provision.sh --only 08 with the printer plugged in"
else
  uri="${PRINTER_URI:-}"
  if [ -z "$uri" ] && [ "$DRY_RUN" != 1 ]; then uri="$(driverless 2>/dev/null | head -n1 || true)"; fi
  if [ -z "$uri" ] && [ "$DRY_RUN" != 1 ]; then
    echo "No printer found. Plug it in, set PRINTER_URI, or set NO_PRINTER=1 in config.env (runbook Task 8 step 1)." >&2; exit 1
  fi
  run lpadmin -p "$name" -E -v "${uri:-ipp://localhost:60000/ipp/print}" -m everywhere
  run lpoptions -d "$name"
fi

# USBGuard: allow what is plugged in now if it is a mouse, keyboard, printer or hub; block the rest.
run install -d -m 0755 /opt/senior-laptop/scripts
run install -m 0644 "$KIT/scripts/usbguard_tools.py" /opt/senior-laptop/scripts/usbguard_tools.py
if [ "$DRY_RUN" = 1 ]; then
  echo "+ usbguard generate-policy -P | usbguard_tools.py filter > /etc/usbguard/rules.conf"
else
  rules="$(usbguard generate-policy -P | python3 "$KIT/scripts/usbguard_tools.py" filter)"
  inputs="$(printf '%s\n' "$rules" | python3 "$KIT/scripts/usbguard_tools.py" count)"
  # A laptop's own keyboard and touchpad are not USB: zero USB input devices is normal, not an error.
  [ "$inputs" -ge 1 ] || log "no USB mouse or keyboard plugged in; only built-in input works until you re-run this with one"
  printf '%s\n' "$rules" | write_file /etc/usbguard/rules.conf 0600
fi
for kv in ImplicitPolicyTarget=block PresentDevicePolicy=apply-policy InsertedDevicePolicy=apply-policy; do
  set_kv /etc/usbguard/usbguard-daemon.conf "${kv%%=*}" "${kv#*=}"
done
write_file /etc/systemd/system/usb-blocked-flag.service 0644 <<'UNIT'
[Unit]
Description=Flag when a new input device was blocked (shows a message to her)
After=usbguard.service

[Service]
ExecStart=/bin/sh -c 'usbguard watch | /usr/bin/python3 /opt/senior-laptop/scripts/usbguard_tools.py watch'
Restart=always

[Install]
WantedBy=multi-user.target
UNIT
run systemctl daemon-reload
run systemctl enable --now usbguard usb-blocked-flag
run systemctl restart usbguard   # it was started (installed) before rules.conf existed, and a re-run changes the rules
run systemctl restart usb-blocked-flag
log "done. Admin recovery: usbguard list-devices -b ; usbguard allow-device <id> -p"
