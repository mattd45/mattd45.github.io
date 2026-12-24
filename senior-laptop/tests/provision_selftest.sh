#!/usr/bin/env bash
# Dry-run each provisioning script and check the review-fix behaviour is present.
set -u
HERE="$(cd "$(dirname "$0")/.." && pwd)"
fail=0
bad() { echo "FAIL: $1"; fail=1; }
dry() { DRY_RUN=1 SENIOR_LAPTOP_DIR="$HERE" HER_NAME=Ann WIFI_SSID=H TAILSCALE_AUTHKEY=k HEALTHCHECK_URL=u bash "$HERE/scripts/$1" 2>&1; }
expect() { dry "$1" | grep -qF -- "$2" || bad "$1 should do: $2"; }
refuse() { ! dry "$1" | grep -qF -- "$2" || bad "$1 must not do: $2"; }

# greetd runs on vt 1; an enabled getty@tty1 grabs that VT and kills sway ~5s after boot (found on the laptop).
expect 07-desktop.sh "systemctl mask getty@tty1.service"
expect 07-shell.sh "/opt/senior-laptop/shell/icons/gmail.png"
expect 01-base.sh "chmod 0711 /home/grandma"                       # airlock must be able to reach ~/Downloads
expect 01-base.sh "chmod 0700 /home/admin"
expect 01-base.sh "write /etc/systemd/system/apt-daily.timer.d/10-senior.conf"
expect 01-base.sh "write /etc/systemd/system/apt-daily-upgrade.timer.d/10-senior.conf"
expect 01-base.sh "enable --now snapper-cleanup.timer"
grep -q -- "--cleanup-algorithm number" "$HERE/scripts/01-base.sh" || bad "snapshots must carry a cleanup algorithm"
# SSH stays on while we provision over it; only 10-lock-ssh.sh turns it off (decisions.md).
refuse 01-base.sh "disable --now ssh"
# greetd must start exactly ONE sway: an [initial_session] plus [default_session] started two (the first exits
# after ~5s, its shell loop survives) and she got two Home windows side by side.
! grep -q "^\[initial_session\]" "$HERE/scripts/01-base.sh" || bad "01-base.sh must not define greetd [initial_session] (starts a second sway)"
expect 01-base.sh "write /etc/systemd/system/conservation-mode.service"
expect 01-base.sh "enable --now conservation-mode.service"
expect 01-base.sh "/usr/local/sbin/senior-laptop-update"
expect 01-base.sh "write /etc/tmpfiles.d/senior-laptop-update.conf"
expect 01-base.sh "write /etc/systemd/system/senior-laptop-update.path"
expect 01-base.sh "write /etc/systemd/system/senior-laptop-update.service"
expect 01-base.sh "enable --now senior-laptop-update.path"
expect 01-base.sh "write /etc/systemd/system/senior-laptop-wifi.service"
expect 01-base.sh "enable --now senior-laptop-wifi.path"
# a re-run of 01 after stage 10 must not bring the SSH server back
grep -q 'ssh.socket' "$(dirname "$0")/../scripts/01-base.sh" || { echo "FAIL: 01-base.sh must leave SSH off once locked"; fail=1; }
expect 02-network.sh "ufw allow in proto tcp from 192.168.0.0/16 to any port 22"
expect 10-lock-ssh.sh "systemctl disable --now ssh"
expect 10-lock-ssh.sh "ufw delete allow in proto tcp from 192.168.0.0/16 to any port 22"
# DNS must be Quad9 only: not the router's (DHCP) DNS, and no LLMNR/mDNS listener on the network.
grep -q "ignore-auto-dns=true" "$HERE/scripts/02-network.sh" || bad "Wi-Fi profiles must ignore DHCP-supplied DNS (ignore-auto-dns=true)"
grep -q "^LLMNR=no" "$HERE/scripts/02-network.sh" || bad "resolved must disable LLMNR (it listens on 5355)"
grep -q "^MulticastDNS=no" "$HERE/scripts/02-network.sh" || bad "resolved must disable mDNS"
expect 02-network.sh "systemctl restart systemd-resolved"
expect 03-remote.sh "--accept-dns=false"
# Lynis hygiene (first device run scored 78, target 80): tools, banners, stricter umask. lynis itself is
# needed by verify/checks/99-acceptance.sh.
expect 04-hardening.sh "apt-get install -y lynis debsums apt-show-versions acct sysstat libpam-tmpdir"
expect 04-hardening.sh "write /etc/issue.net"
expect 04-hardening.sh "systemd-tmpfiles --create"   # a re-run of 04 remounts quarantine; tmpfiles restores airlock:grandma 0730
grep -q "quarantine tmpfs size=512M,mode=0730" "$HERE/hardening/fstab-mounts.txt" || bad "quarantine tmpfs must be mode 0730 (she drops files in, cannot list)"
# NOT umask 027: files she creates (downloads in quarantine) must stay readable by the airlock user (verify 06 caught it).
refuse 04-hardening.sh "login.defs UMASK 027"
expect 05-browser.sh "--headless"
expect 05-browser.sh "HOME=/home/grandma"
expect 06-airlock.sh "AlertExceedsMax yes"
expect 06-airlock.sh "mask clamav-freshclam-once"          # fails at every boot (log lock race); the freshclam daemon already updates
expect 06-airlock.sh "clamdscan --ping"                # clamd needs ~1 min to load signatures before it answers
expect 06-airlock.sh "wait for ClamAV signatures"   # clamd is skipped at install if signatures are not there yet
expect 08-printing-usb.sh "generate-policy -P"
expect 08-printing-usb.sh "systemctl restart usbguard"      # the daemon starts before the rules exist; it must reload them
# A laptop has built-in input and her printer may be somewhere else: script 08 must not abort for those.
out="$(NO_PRINTER=1 DRY_RUN=1 SENIOR_LAPTOP_DIR="$HERE" bash "$HERE/scripts/08-printing-usb.sh" 2>&1)"
grep -q "skipping the printer queue" <<<"$out" || bad "08 with NO_PRINTER=1 should skip the printer queue"
! grep -q "lpadmin -p" <<<"$out" || bad "08 with NO_PRINTER=1 must not create a queue"
! grep -q "plug them in first" "$HERE/scripts/08-printing-usb.sh" || bad "08 must not abort when no USB mouse/keyboard is present (laptops have built-in ones)"
expect 09-updates-monitoring.sh "chgrp airlock /etc/senior-laptop-monitor.env"

[ $fail -eq 0 ] && echo "provision selftest OK"
exit $fail
