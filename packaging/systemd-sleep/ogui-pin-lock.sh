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

# Optional dev-VM convenience: real S3 inside QEMU cannot be woken from the
# host (incus resume is ignored; there is no virtual power button), so arm a
# one-shot RTC alarm and the guest returns by itself - to the lock screen,
# since the PrepareForSleep guard drew the PIN before sleeping.
# On real hardware the config file is absent (or 0) and this is a no-op:
# the power button wakes the device as always.
#   /etc/opengamepadui/pin-lock.conf:  dev_auto_wake_seconds=300
auto_wake_seconds=0
[ -r /etc/opengamepadui/pin-lock.conf ] && . /etc/opengamepadui/pin-lock.conf
if [ "$1" = "pre" ] && [ "${dev_auto_wake_seconds:-0}" -gt 0 ] 2>/dev/null; then
  a=/sys/class/rtc/rtc0/wakealarm
  w=$(cat "$a" 2>/dev/null)
  if [ -z "$w" ] || [ "$w" = "0" ]; then    # no alarm pending (kernel reads "")
    echo "+$dev_auto_wake_seconds" > "$a" 2>/dev/null
    echo "ogui-pin-lock: RTC auto-wake armed +${dev_auto_wake_seconds}s (wakealarm=$(cat "$a" 2>/dev/null))"
  else
    # An explicit alarm is already pending (e.g. the toolkit's s3 mode
    # armed +N before suspending) - never override it.
    echo "ogui-pin-lock: wake alarm already pending (wakealarm=$w), leaving it"
  fi
fi
