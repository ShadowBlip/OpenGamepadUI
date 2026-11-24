extends RefCounted
class_name PinLock

## Helpers to store and verify the device PIN lock code.
##
## The PIN is never stored in plain text: a random salt is generated and a
## salted SHA-256 hash of the code is stored in settings. This is a UI
## deterrent to keep casual users out, not a cryptographic security boundary.

## The settings section used to store the lock configuration.
const SECTION := "security.pin_lock"

## Controller button actions typed as PIN digits on the PIN screens: dpad for
## 1-4, triggers and shoulders for 5-8, face buttons for 9 and 0.
##
## The face button entries look crossed because Xbox-style pads follow the
## kernel's letter aliases: input-event-codes.h defines BTN_X as BTN_NORTH
## and BTN_Y as BTN_WEST, so xpad, the Deck, and Sunshine's Xbox emulation
## all report a press of Y as BTN_WEST and of X as BTN_NORTH. The input
## icons follow the same aliases (joypad/y is the north texture), so the
## keypad's glyph badges stay truthful with these bindings.
const PIN_BUTTON_DIGITS := {
	"ui_up": "1",
	"ui_left": "2",
	"ui_down": "3",
	"ui_right": "4",
	"ogui_left_trigger": "5",
	"ogui_right_trigger": "6",
	"ogui_tab_left": "7",
	"ogui_tab_right": "8",
	"ogui_west": "9",
	"ogui_north": "0",
}

## Action whose button acts as backspace on the PIN screens.
const PIN_BACK_ACTION := "ogui_east"

## Consecutive wrong PINs accepted before lockouts start.
const FREE_ATTEMPTS := 3

## True from process start until the session is first unlocked with a
## correct PIN (or the lock is configured away). Covers the boot window
## where the pipe and other entry points are already live but the card UI
## has not pushed the lock screen yet.
static var _boot_lock_pending := true

## Lockout durations in minutes. The first wrong PIN past FREE_ATTEMPTS locks
## for the first entry and every wrong PIN after that escalates to the next
## one; the last entry (an hour) repeats from then on. Attempts are blocked
## while locked out, so a duration can never change mid-wait.
const LOCKOUT_MINUTES := [1, 5, 10, 20, 30, 60, 60, 60]

## Sleep-guard helper (see the script header): holds logind's sleep delay
## inhibitor so the PIN screen is drawn BEFORE the machine suspends.
const SLEEP_GUARD_REPO := "res://packaging/systemd/ogui-prepare-for-sleep.sh"
const SLEEP_GUARD_INSTALLED := "/usr/lib/opengamepadui/ogui-prepare-for-sleep.sh"


## Arms or disarms the logind sleep guard to match the lock's enabled state.
## Call at startup and after every enable/disable of the lock.
static func sync_sleep_guard() -> void:
	if is_enabled():
		_launch_sleep_guard()
	else:
		OS.execute("pkill", ["-f", "ogui-prepare-for-sleep.sh"])


static func _launch_sleep_guard() -> void:
	var script := ProjectSettings.globalize_path(SLEEP_GUARD_REPO)
	if not FileAccess.file_exists(script):
		script = SLEEP_GUARD_INSTALLED
	if not FileAccess.file_exists(script):
		return
	# Detached (setsid): survives this process; the helper enforces single
	# instance (flock) and disarms itself if OpenGamepadUI goes away.
	OS.execute("sh", ["-c", "setsid nohup '%s' >/dev/null 2>&1 < /dev/null &" % script])


## Returns whether the PIN lock is enabled.
static func is_enabled() -> bool:
	var settings := load("res://core/global/settings_manager.tres") as SettingsManager
	return settings.get_value(SECTION, "enabled", false)


## Returns whether the lock screen is currently displayed, i.e. the device
## is locked. Menu, launcher and pipe entry points check this to keep the
## lock from being bypassed. A session that starts with the lock enabled
## counts as locked from process start, before the lock screen itself is
## on the stack, so nothing can launch during the startup gap.
static func is_locked() -> bool:
	if _boot_lock_pending and is_enabled():
		return true
	var state_machine := load("res://assets/state/state_machines/menu_state_machine.tres") as StateMachine
	var lock_state := load("res://assets/state/states/pin_lock.tres") as State
	return state_machine.has_state(lock_state)


## Marks the session as unlocked. Every path that dismisses the lock screen
## after a correct PIN must call this.
static func note_unlocked() -> void:
	_boot_lock_pending = false


## Returns whether the lock screen shows typed PIN digits instead of masking
## them. Hidden by default so onlookers cannot read the code off the screen.
static func show_pin() -> bool:
	var settings := load("res://core/global/settings_manager.tres") as SettingsManager
	return settings.get_value(SECTION, "show_pin", false)


## Enables or disables showing typed PIN digits on the lock screen.
static func set_show_pin(enabled: bool) -> void:
	var settings := load("res://core/global/settings_manager.tres") as SettingsManager
	settings.set_value(SECTION, "show_pin", enabled)


## Returns whether switching to the desktop session must be confirmed with
## the PIN first. Only takes effect while the lock itself is enabled.
static func desktop_lock_enabled() -> bool:
	var settings := load("res://core/global/settings_manager.tres") as SettingsManager
	return settings.get_value(SECTION, "desktop_lock", false)


## Enables or disables the PIN confirmation for switching to the desktop.
static func set_desktop_lock_enabled(enabled: bool) -> void:
	var settings := load("res://core/global/settings_manager.tres") as SettingsManager
	settings.set_value(SECTION, "desktop_lock", enabled)


## Returns the PIN-screen key a controller event stands for: a digit,
## "back" for backspace, or "" when the event is not a mapped button. Both
## press and release match so menus can consume the whole pair and keep the
## keypad's own gamepad shortcuts from firing as well.
##
## InputPlumber delivers every press twice (the raw SDL event and an injected
## action carrying a dbus_path meta, like the PIN menus' own guards): the
## injected action always counts, the raw event only while InputPlumber is
## not running. Keyboard events and the engine's automatic action copies
## never match, so typing stays a separate path.
static func pin_key_for(event: InputEvent) -> String:
	if event.has_meta("dbus_path"):
		pass
	elif event is InputEventJoypadButton or event is InputEventJoypadMotion:
		var input_plumber := load("res://core/systems/input/input_plumber.tres") as InputPlumberInstance
		if input_plumber.is_running():
			return ""
	else:
		return ""
	if event.is_action(PIN_BACK_ACTION):
		return "back"
	for action in PIN_BUTTON_DIGITS:
		if event.is_action(action):
			return PIN_BUTTON_DIGITS[action]
	return ""


## Returns whether a PIN code has been configured.
static func has_pin() -> bool:
	var settings := load("res://core/global/settings_manager.tres") as SettingsManager
	var stored := settings.get_value(SECTION, "hash", "") as String
	return stored != ""


## Generates a new random salt to hash a PIN with.
static func generate_salt() -> String:
	return Crypto.new().generate_random_bytes(16).hex_encode()


## Stores the given PIN code as a salted SHA-256 hash.
static func set_pin(pin: String, salt: String) -> void:
	var settings := load("res://core/global/settings_manager.tres") as SettingsManager
	settings.set_value(SECTION, "salt", salt)
	settings.set_value(SECTION, "hash", _hash(salt, pin))


## Clears the stored PIN code and disables the lock.
static func clear_pin() -> void:
	var settings := load("res://core/global/settings_manager.tres") as SettingsManager
	settings.set_value(SECTION, "enabled", false)
	settings.erase_section_key(SECTION, "salt")
	settings.erase_section_key(SECTION, "hash")
	note_unlocked()
	reset_failures()


## Enables or disables the lock without changing the stored code. Changing
## the setting from within the (necessarily unlocked) settings UI also
## settles the startup lock assumption.
static func set_enabled(enabled: bool) -> void:
	var settings := load("res://core/global/settings_manager.tres") as SettingsManager
	settings.set_value(SECTION, "enabled", enabled)
	note_unlocked()


## Returns whether the given code matches the stored PIN hash.
static func verify(pin: String) -> bool:
	var settings := load("res://core/global/settings_manager.tres") as SettingsManager
	var salt := settings.get_value(SECTION, "salt", "") as String
	var stored := settings.get_value(SECTION, "hash", "") as String
	if salt == "" or stored == "":
		return false
	return _hash(salt, pin) == stored


## Records a wrong PIN entry. Once past FREE_ATTEMPTS this starts a lockout,
## escalating to the next LOCKOUT_MINUTES entry with every further wrong PIN.
## Returns the lockout length in seconds, 0 while still inside the free
## attempts.
static func register_failure() -> int:
	var settings := load("res://core/global/settings_manager.tres") as SettingsManager
	var fails := int(settings.get_value(SECTION, "fail_count", 0)) + 1
	settings.set_value(SECTION, "fail_count", fails)
	if fails < FREE_ATTEMPTS:
		return 0
	var step := mini(fails - FREE_ATTEMPTS, LOCKOUT_MINUTES.size() - 1)
	var seconds: int = LOCKOUT_MINUTES[step] * 60
	settings.set_value(SECTION, "lockout_until", Time.get_unix_time_from_system() + seconds)
	return seconds


## Seconds remaining before another PIN attempt is allowed, 0 when there is
## no lockout. The end time is stored as a UTC epoch, so the penalty survives
## restarts; moving the system clock is the one way around it.
static func lockout_seconds_left() -> int:
	var settings := load("res://core/global/settings_manager.tres") as SettingsManager
	var until := float(settings.get_value(SECTION, "lockout_until", 0.0))
	return maxi(int(ceil(until - Time.get_unix_time_from_system())), 0)


## Returns whether PIN entry is currently locked out.
static func is_locked_out() -> bool:
	return lockout_seconds_left() > 0


## Clears the wrong-attempt count and any lockout. Call after a correct PIN.
static func reset_failures() -> void:
	var settings := load("res://core/global/settings_manager.tres") as SettingsManager
	settings.erase_section_key(SECTION, "fail_count")
	settings.erase_section_key(SECTION, "lockout_until")


## Formats a lockout duration as h:mm:ss or m:ss for display.
static func format_lockout(seconds: int) -> String:
	if seconds >= 3600:
		return "%d:%02d:%02d" % [seconds / 3600, (seconds % 3600) / 60, seconds % 60]
	return "%d:%02d" % [seconds / 60, seconds % 60]


## Raises the lock screen immediately if the lock is enabled. Called when the
## system is about to suspend so the device is already locked before the
## display turns off, instead of only after it wakes up again. Does nothing
## when the lock is disabled or already displayed.
static func lock_now() -> void:
	if not is_enabled():
		return
	var state_machine := load("res://assets/state/state_machines/menu_state_machine.tres") as StateMachine
	var lock_state := load("res://assets/state/states/pin_lock.tres") as State
	if state_machine.has_state(lock_state):
		return
	state_machine.push_state(lock_state)


## Returns the salted SHA-256 hash of the given PIN as a hex string.
static func _hash(salt: String, pin: String) -> String:
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update(salt.to_utf8_buffer())
	ctx.update(pin.to_utf8_buffer())
	return ctx.finish().hex_encode()
