#!/usr/bin/env bash
# Task 2: accounts, auto-login, quiet boot, snapshots, updates, nightly reboot.
set -euo pipefail
# shellcheck source-path=SCRIPTDIR source=lib.sh
. "$(dirname "$0")/lib.sh"
require_root

run apt-get install -y sudo snapper btrfs-progs unattended-upgrades greetd

# Accounts (admin's password is set by hand; see runbook).
id grandma >/dev/null 2>&1 || run useradd -m -s /bin/bash -c "${HER_NAME:-Grandma}" grandma
id admin >/dev/null 2>&1 || run useradd -m -s /bin/bash -G sudo admin
run_ok gpasswd -d grandma sudo
run chmod 0700 /home/admin
run chmod 0711 /home/grandma     # others may pass through (not list) so the airlock service can reach ~/Downloads
run passwd -l root

# Services she must not have. sshd is deliberately NOT here: we provision over it, and
# scripts/10-lock-ssh.sh turns it off as the very last step (decisions.md, ruling B1).
run apt-get install -y openssh-server
# Once 10-lock-ssh has masked the socket, a re-run must not bring the LAN SSH server back.
if [ "$(systemctl is-enabled ssh.socket 2>/dev/null || true)" = masked ]; then
  run systemctl disable --now ssh
else
  run systemctl enable --now ssh
fi
run_ok systemctl disable --now bluetooth

# One-command updates over SSH (Tailscale): sudo senior-laptop-update
run install -D -m 0755 "$SENIOR_LAPTOP_DIR/hardening/senior-laptop-update.sh" /usr/local/sbin/senior-laptop-update

# "Check for updates" button: Margaret may only DROP a flag file (a directory she can write to but not list);
# a root service notices it and runs the one fixed update command. She never gets sudo or a shell.
write_file /etc/tmpfiles.d/senior-laptop-update.conf 0644 <<'TMPF'
d /run/senior-laptop-update 0730 root grandma -
d /run/senior-laptop-status 0755 root root -
TMPF
run systemd-tmpfiles --create
write_file /etc/systemd/system/senior-laptop-update.path 0644 <<'UNIT'
[Unit]
Description=Margaret tapped "Check for updates"

[Path]
PathExists=/run/senior-laptop-update/request
Unit=senior-laptop-update.service

[Install]
WantedBy=multi-user.target
UNIT
write_file /etc/systemd/system/senior-laptop-update.service 0644 <<'UNIT'
[Unit]
Description=Update the senior laptop kit (snapshot, apply, verify, roll back on failure)
After=network-online.target

[Service]
Type=oneshot
Environment=KIT_DIR=/home/admin/kit
ExecStart=/usr/local/sbin/senior-laptop-update --auto
TimeoutStartSec=1800
UNIT
run systemctl daemon-reload
run systemctl enable --now senior-laptop-update.path

# Wi-Fi screen: she hands a network name and password to a root helper, which checks them strictly.
run install -D -m 0755 "$SENIOR_LAPTOP_DIR/hardening/wifi_apply.py" /usr/local/sbin/senior-laptop-wifi
write_file /etc/tmpfiles.d/senior-laptop-wifi.conf 0644 <<'TMPF'
d /run/senior-laptop-wifi 0730 root grandma -
TMPF
run systemd-tmpfiles --create
write_file /etc/systemd/system/senior-laptop-wifi.path 0644 <<'UNIT'
[Unit]
Description=A network was chosen on the Wi-Fi screen

[Path]
PathExists=/run/senior-laptop-wifi/request
Unit=senior-laptop-wifi.service

[Install]
WantedBy=multi-user.target
UNIT
write_file /etc/systemd/system/senior-laptop-wifi.service 0644 <<'UNIT'
[Unit]
Description=Connect to the chosen Wi-Fi network

[Service]
Type=oneshot
ExecStart=/usr/bin/python3 -I /usr/local/sbin/senior-laptop-wifi
TimeoutStartSec=180
UNIT
run systemctl daemon-reload
run systemctl enable --now senior-laptop-wifi.path

# Battery: stop charging at ~80% (Lenovo Conservation Mode), re-applied at every boot.
run install -D -m 0755 "$SENIOR_LAPTOP_DIR/hardening/conservation-mode.sh" /usr/local/sbin/senior-laptop-conservation
write_file /etc/systemd/system/conservation-mode.service 0644 <<'UNIT'
[Unit]
Description=Limit battery charge to ~80% (Conservation Mode)
After=multi-user.target

[Service]
Type=oneshot
RemainAfterExit=yes
ExecStart=/usr/local/sbin/senior-laptop-conservation

[Install]
WantedBy=multi-user.target
UNIT
run systemctl daemon-reload
run systemctl enable --now conservation-mode.service

# Auto-login straight to the shell: no login screen. ONE session only (default_session): adding an
# [initial_session] as well started two sways and two Home windows (decisions.md).
write_file /etc/greetd/config.toml 0644 <<'TOML'
[terminal]
vt = 1

[default_session]
command = "sway --config /opt/senior-laptop/shell/sway.conf"
user = "grandma"
TOML
run systemctl enable greetd

# Quiet boot, hidden boot menu.
if [ -f /etc/default/grub ] || [ "$DRY_RUN" = 1 ]; then
  set_kv /etc/default/grub GRUB_TIMEOUT 0
  set_kv /etc/default/grub GRUB_TIMEOUT_STYLE hidden
  grub_add_param /etc/default/grub quiet
  run update-grub
fi

# Snapshots: one before and one after every apt run, pruned so the disk never fills.
[ -e /etc/snapper/configs/root ] || run snapper -c root create-config /
run_ok snapper -c root set-config NUMBER_CLEANUP=yes NUMBER_LIMIT=8 NUMBER_LIMIT_IMPORTANT=4
run systemctl enable --now snapper-cleanup.timer
write_file /etc/apt/apt.conf.d/80snapper 0644 <<'APT'
DPkg::Pre-Invoke  { "snapper -c root create -t single --cleanup-algorithm number -d 'apt-pre' || true"; };
DPkg::Post-Invoke { "snapper -c root create -t single --cleanup-algorithm number -d 'apt-post' || true"; };
APT

# Unattended security upgrades, nightly reboot at 04:00.
write_file /etc/apt/apt.conf.d/20auto-upgrades 0644 <<'APT'
APT::Periodic::Update-Package-Lists "1";
APT::Periodic::Unattended-Upgrade "1";
APT
run systemctl enable unattended-upgrades

write_file /etc/systemd/system/nightly-reboot.service 0644 <<'UNIT'
[Unit]
Description=Nightly reboot

[Service]
Type=oneshot
ExecStart=/bin/systemctl reboot
UNIT
write_file /etc/systemd/system/nightly-reboot.timer 0644 <<'UNIT'
[Unit]
Description=Nightly reboot at 04:00

[Timer]
OnCalendar=*-*-* 04:00:00

[Install]
WantedBy=timers.target
UNIT
# Updates land at 03:00-03:30, before the 04:00 reboot, never while she is using Firefox.
write_file /etc/systemd/system/apt-daily.timer.d/10-senior.conf 0644 <<'CONF'
[Timer]
OnCalendar=
OnCalendar=*-*-* 03:00
RandomizedDelaySec=0
CONF
write_file /etc/systemd/system/apt-daily-upgrade.timer.d/10-senior.conf 0644 <<'CONF'
[Timer]
OnCalendar=
OnCalendar=*-*-* 03:30
RandomizedDelaySec=0
CONF
run systemctl daemon-reload
run systemctl enable --now nightly-reboot.timer
log "done"
