#!/bin/sh
# OpenGamepadUI PIN lock: systemd sleep hook.
#
# Install as /usr/lib/systemd/system-sleep/ogui-pin-lock.sh (mode 755).
# systemd runs it around EVERY real suspend/hibernate transition - power
# button, lid close, idle timer, or an external "systemctl suspend" -
# with $1=pre|post and $2=suspend|hibernate. It writes a transition token
# that the OGUI card-ui sleep watchdog polls, so the device re-locks
# deterministically on wake (and locks shortly before an externally
# triggered sleep) instead of relying on clock-drift guessing alone.
#
# Notes (measured on systemd 257):
# - systemd-sleep FREEZES user.slice BEFORE running these hooks, so
#   userspace cannot observe the "pre" token or draw anything before the
#   hardware sleeps (a sleep here only delays suspend without helping the
#   lock render). The "post" token is therefore the binding re-lock
#   signal; the "pre" token is still written - on older systemd (no early
#   freeze) userspace does see it, and it makes logs complete.
# - systemd-suspend.service has PrivateTmp=yes: debug output from this
#   hook must NOT go to /tmp (it evaporates); use /run or the journal.

dir=/run/opengamepadui
mkdir -p "$dir" && chmod 777 "$dir"
echo "$1 $2 $(date +%s%N)" > "$dir/sleep-transition"
chmod 666 "$dir/sleep-transition"
