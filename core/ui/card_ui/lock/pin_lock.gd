extends RefCounted
class_name PinLock

## Helpers to store and verify the device PIN lock code.
##
## The PIN is never stored in plain text: a random salt is generated and a
## salted SHA-256 hash of the code is stored in settings. This is a UI
## deterrent to keep casual users out, not a cryptographic security boundary.

## The settings section used to store the lock configuration.
const SECTION := "security.pin_lock"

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


## Enables or disables the lock without changing the stored code.
static func set_enabled(enabled: bool) -> void:
	var settings := load("res://core/global/settings_manager.tres") as SettingsManager
	settings.set_value(SECTION, "enabled", enabled)


## Returns whether the given code matches the stored PIN hash.
static func verify(pin: String) -> bool:
	var settings := load("res://core/global/settings_manager.tres") as SettingsManager
	var salt := settings.get_value(SECTION, "salt", "") as String
	var stored := settings.get_value(SECTION, "hash", "") as String
	if salt == "" or stored == "":
		return false
	return _hash(salt, pin) == stored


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
