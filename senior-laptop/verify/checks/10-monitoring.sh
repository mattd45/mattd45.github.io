#!/usr/bin/env bash
# Task 9 check: heartbeat timer active, health-check reachable, alert helper installed.
# Manual: `senior-laptop-alert test` reaches the admin; Wi-Fi off for 15 minutes triggers the alert.
set -eu
# Heartbeat is optional (decisions.md B3): with no HEALTHCHECK_URL the timer still runs and does nothing.
systemctl is-active --quiet senior-laptop-heartbeat.timer
[ -x /usr/local/bin/senior-laptop-alert ]
[ "$(stat -c %a /etc/senior-laptop-monitor.env)" = 640 ]
# shellcheck source=/dev/null
. /etc/senior-laptop-monitor.env
if [ -n "$HEALTHCHECK_URL" ]; then curl -fsS -m 10 -o /dev/null "$HEALTHCHECK_URL"; fi
[ -f /etc/systemd/system/airlock.service.d/10-alert.conf ]
