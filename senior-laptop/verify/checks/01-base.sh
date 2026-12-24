#!/usr/bin/env bash
# Task 2 check: accounts, services, snapshots, updates.
set -eu
id grandma >/dev/null
id admin >/dev/null
if id -nG grandma | tr ' ' '\n' | grep -qx -e sudo -e adm; then echo "grandma has admin rights"; exit 1; fi
# sshd stays on while provisioning (verify/checks/11-ssh-locked.sh checks it is off at the end).
if systemctl is-active --quiet bluetooth; then echo "bluetooth is running"; exit 1; fi
if systemctl is-enabled --quiet bluetooth 2>/dev/null; then echo "bluetooth is enabled"; exit 1; fi
[ "$(passwd -S root | awk '{print $2}')" = "L" ]
snapper -c root list >/dev/null
systemctl is-enabled --quiet nightly-reboot.timer
systemctl is-enabled --quiet unattended-upgrades
grep -q 'user = "grandma"' /etc/greetd/config.toml
systemctl is-enabled --quiet conservation-mode.service
systemctl is-enabled --quiet senior-laptop-update.path
[ -x /usr/local/sbin/senior-laptop-update ]
stat -c "%U:%G %a" /run/senior-laptop-update | grep -qx "root:grandma 730"   # she can drop a flag, not read or list
systemctl is-enabled --quiet senior-laptop-wifi.path
[ -x /usr/local/sbin/senior-laptop-wifi ]
stat -c "%U:%G %a" /run/senior-laptop-wifi | grep -qx "root:grandma 730"
