#!/bin/sh
# ogui-prepare-for-sleep.sh — Steam-style pre-sleep PIN lock guard.
#
# WHY: recent systemd (257 measured on the dev VM) freezes user.slice from
# systemd-sleep BEFORE running system-sleep hooks, so a hook can never let
# an app draw a lock screen - userspace is already frozen. The sanctioned
# mechanism (systemd.io/INHIBITOR_LOCKS; what full session shells such as
# Steam on Deck use) is to hold a DELAY inhibitor for "sleep" ahead of time:
# logind emits PrepareForSleep(true) EARLY in every sleep transaction and
# waits (5 s cap) for delay locks to be released before it freezes
# anything, so userspace is fully alive and visible during that window.
#
# WHAT: OpenGamepadUI arms/disarms one instance (pin_lock.gd ->
# sync_sleep_guard) while the PIN lock is enabled. Each cycle:
#   1. hold the sleep delay inhibitor, then busctl-wait for PrepareForSleep;
#   2. when it fires, write the same "pre suspend <epoch-ns>" transition
#      token that packaging/systemd-sleep/ogui-pin-lock.sh writes - the
#      card_ui watchdog (0.25 s poll) raises the PIN screen immediately;
#   3. after a render grace, exit the inhibited child, releasing the lock:
#      only NOW the transaction proceeds to freeze + sleep.
# The device enters sleep with the PIN pad on screen - on EVERY suspend
# path (lid close, external systemctl, power daemon), not just the ones
# OGUI starts itself.
#
# DIAGNOSTICS: timestamps in /run/opengamepadui/prepare-for-sleep.log
# (never /tmp: systemd-suspend.service has PrivateTmp=yes). Compare with
# the journal: the release line must predate "Successfully froze unit
# 'user.slice'", otherwise the race was lost.
#
# SAFETY: exits when OpenGamepadUI is gone (a delay inhibitor is never left
# orphaned); flock guarantees a single instance. If polkit/logind refuse
# the inhibitor it backs off - wake re-lock still works via
# packaging/systemd-sleep/ogui-pin-lock.sh.
#
# Requires: systemd >= 252 (busctl wait), util-linux (flock).

set -u
DIR=/run/opengamepadui
TOKEN=$DIR/sleep-transition
LOCKFILE=$DIR/prepare-for-sleep.lock
LOG=$DIR/prepare-for-sleep.log
OGUI_MATCH="opengamepad-ui"
GRACE_SECONDS=1.2   # render time bought from logind (hard cap 5 s)

ts() { date +%H:%M:%S.%3N; }

if [ "${1:-}" = "--cycle" ]; then
	# Runs INSIDE systemd-inhibit: the delay lock is held for this whole
	# branch, so the sleep transaction cannot advance past PrepareForSleep.
	echo "$(ts) cycle armed, waiting for PrepareForSleep" >> "$LOG"
	busctl wait --system org.freedesktop.login1 /org/freedesktop/login1 \
		org.freedesktop.login1.Manager PrepareForSleep || exit 3
	echo "$(ts) PrepareForSleep received, writing token" >> "$LOG"
	echo "pre suspend $(date +%s%N)" > "$TOKEN" 2>/dev/null
	chmod 666 "$TOKEN" 2>/dev/null
	sleep "$GRACE_SECONDS"
	echo "$(ts) grace done, releasing inhibitor" >> "$LOG"
	exit 0
fi

mkdir -p "$DIR" 2>/dev/null || exit 1
chmod 777 "$DIR" 2>/dev/null
exec 9>"$LOCKFILE" || exit 1
flock -n 9 || exit 0   # another instance is already armed

echo "$(ts) sleep guard armed (PID $$)" >> "$LOG"
while pgrep -f "$OGUI_MATCH" >/dev/null 2>&1; do
	t0=$(date +%s)
	systemd-inhibit --what=sleep --who="OpenGamepadUI" \
		--why="Show PIN lock before suspend" --mode=delay -- "$0" --cycle
	rc=$?
	if [ "$rc" -ne 0 ] && [ $(( $(date +%s) - t0 )) -lt 2 ]; then
		# Usually logind refusing a fresh inhibit while its sleep operation
		# is already starting: the pre event of THIS sleep was served by the
		# previous cycle; retrying arms us for the next one.
		echo "$(ts) inhibit cycle failed (rc=$rc), retrying in 5 s" >> "$LOG"
		sleep 5
	fi
done
echo "$(ts) OpenGamepadUI gone, disarming" >> "$LOG"
