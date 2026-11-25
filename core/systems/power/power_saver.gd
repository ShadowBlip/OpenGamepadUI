@icon("res://assets/editor-icons/power-meter.svg")
extends Node
class_name PowerSaver

## Monitors user activity and dims the screen, locks the device, or suspends
## it after periods of inactivity.
##
## Timeouts are configured in the "power" section of the settings and can be
## pushed at runtime with [method apply_settings]. A timeout of 0 minutes
## disables that action. The gamescope input counters keep gamepad, keyboard
## and mouse input inside a running game counting as activity.

const SECTION := "power"
const MINUTE := 60

var display := load("res://core/global/display_manager.tres") as DisplayManager
var settings := load("res://core/global/settings_manager.tres") as SettingsManager
var power_manager := load("res://core/systems/power/power_manager.tres") as UPowerInstance
var gamescope := load("res://core/systems/gamescope/gamescope.tres") as GamescopeInstance
var state_machine := load("res://assets/state/state_machines/global_state_machine.tres") as StateMachine
var in_game_state := load("res://assets/state/states/in_game.tres") as State

var dim_after_inactivity_mins := 5
var dim_percent := 10
var dim_when_charging := true
var suspend_after_inactivity_mins := 20
var suspend_when_charging := false
var lock_after_inactivity_mins := 5

@onready var dim_timer := $%DimTimer as Timer
@onready var suspend_timer := $%SuspendTimer as Timer
@onready var gamescope_timer := $%GamescopeCheckTimer as Timer

var lock_timer := Timer.new()

var dimmed := false
var prev_brightness := {}
var supports_brightness := display.supports_brightness()
var has_battery := false
var display_device := power_manager.get_display_device()
var gamescope_input_counters: Dictionary[int, int] = {}
var logger := Log.get_logger("PowerSaver")


func _ready() -> void:
	add_to_group("power_saver")
	gamescope_timer.timeout.connect(_on_gamescope_check_timeout)
	if display_device:
		has_battery = display_device.is_present

	lock_timer.name = "LockTimer"
	lock_timer.one_shot = true
	lock_timer.timeout.connect(_on_lock_timer_timeout)
	add_child(lock_timer)

	dim_timer.timeout.connect(_on_dim_timer_timeout)
	suspend_timer.timeout.connect(_on_suspend_timer_timeout)
	apply_settings()


## Reloads the power settings and re-arms the inactivity timers. Call this
## after changing any value in the "power" settings section.
func apply_settings() -> void:
	dim_after_inactivity_mins = settings.get_value(SECTION, "dim_after_inactivity_mins", dim_after_inactivity_mins) as int
	dim_when_charging = settings.get_value(SECTION, "dim_when_charging", dim_when_charging) as bool
	suspend_after_inactivity_mins = settings.get_value(SECTION, "suspend_after_inactivity_mins", suspend_after_inactivity_mins) as int
	suspend_when_charging = settings.get_value(SECTION, "suspend_when_charging", suspend_when_charging) as bool
	lock_after_inactivity_mins = settings.get_value(SECTION, "lock_after_inactivity_mins", lock_after_inactivity_mins) as int

	# The dimmer was just disabled while the screen is dimmed: bring it back
	# now, there is no activity event to do it anymore.
	if dimmed and (dim_after_inactivity_mins <= 0 or not supports_brightness):
		_restore_after_dim()

	_rearm(dim_timer, supports_brightness, dim_after_inactivity_mins)
	_rearm(lock_timer, true, lock_after_inactivity_mins)
	_rearm(suspend_timer, true, suspend_after_inactivity_mins)


# Start a timer with the given inactivity timeout, or stop it when the action
# is disabled or configured to never fire.
func _rearm(timer: Timer, enabled: bool, minutes: int) -> void:
	if enabled and minutes > 0:
		timer.start(minutes * MINUTE)
		return
	timer.stop()


func _on_dim_timer_timeout() -> void:
	if _game_running():
		# Postpone: inactivity cannot be measured while a game has focus.
		_rearm(dim_timer, supports_brightness, dim_after_inactivity_mins)
		return
	# If dimming is disabled when charging, check the battery state
	if has_battery and display_device and not dim_when_charging:
		var status := display_device.state
		if status in [UPowerDevice.STATE_CHARGING, UPowerDevice.STATE_FULLY_CHARGED]:
			logger.debug("Not dimming because battery is charging")
			return
	if not has_battery and not dim_when_charging:
		return

	# Save the old brightness setting
	prev_brightness = {}
	var backlights := display.get_backlight_paths()
	for backlight in backlights:
		prev_brightness[backlight] = display.get_brightness(backlight)

	# Set the brightness
	logger.debug("Dimming screen due to inactivty")
	var percent: float = dim_percent * 0.01
	display.set_brightness(percent)
	logger.debug("Lowering FPS due to inactivity")
	Engine.max_fps = 10
	dimmed = true


# Show the PIN lock screen after the idle timeout. lock_now() does nothing
# when no PIN lock is configured.
func _on_lock_timer_timeout() -> void:
	if not PinLock.is_enabled():
		return
	if _game_running():
		# Postpone: inactivity cannot be measured while a game has focus.
		_rearm(lock_timer, true, lock_after_inactivity_mins)
		return
	logger.info("Locking due to inactivity")
	PinLock.lock_now()


# Whether the fullscreen game state itself is current. While the game has
# input focus the launcher observes no input at all: game events are routed
# to the game window only, and not every gamescope build publishes the input
# counter atom the gamescope check relies on. Inactivity cannot be
# distinguished from gameplay, so the timers hold. With a launcher menu or
# popup on top of the game, input flows to the launcher again and the timers
# behave normally.
func _game_running() -> bool:
	return state_machine.current_state() == in_game_state


func _on_suspend_timer_timeout() -> void:
	if _game_running():
		# Postpone: inactivity cannot be measured while a game has focus.
		_rearm(suspend_timer, true, suspend_after_inactivity_mins)
		return
	# If suspend is disabled when charging, check the battery state
	if has_battery and display_device and not suspend_when_charging:
		var status := display_device.state
		if status in [UPowerDevice.STATE_CHARGING, UPowerDevice.STATE_FULLY_CHARGED]:
			logger.debug("Not suspending because battery is charging")
			return
	if not has_battery and not suspend_when_charging:
		return

	logger.info("Suspending due to inactivity")
	# Lock the device as part of suspending so the PIN screen is already
	# displayed before the system sleeps, not only once it wakes up.
	PinLock.lock_now()
	# Do not sleep until the lock screen has actually been presented: wait
	# for the next frames to finish drawing so the display can never show
	# anything other than the PIN screen when it powers off.
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var output := []
	if OS.execute("systemctl", ["suspend"], output) != OK:
		logger.warn("Failed to suspend: '" + output[0] + "'")


func _input(_event: InputEvent) -> void:
	if supports_brightness and dim_after_inactivity_mins > 0:
		if dimmed:
			_restore_after_dim()
		_rearm(dim_timer, true, dim_after_inactivity_mins)
	_rearm(lock_timer, true, lock_after_inactivity_mins)
	_rearm(suspend_timer, true, suspend_after_inactivity_mins)


# Restore the brightness and framerate that were captured before dimming.
func _restore_after_dim() -> void:
	dimmed = false
	logger.debug("Reverting brightness setting from activity")
	for percent in prev_brightness.values():
		display.set_brightness(percent)
		break
	logger.debug("Reverting FPS from activity")
	Engine.max_fps = settings.get_value("general", "max_fps", 60) as int


## Called at a regular interval to check if gamescope input counters have changed.
## Gamepad inputs will be routed to all running applications (including OpenGamepadUI)
## which can be used to check for inactivity, but keyboard/mouse inputs will not.
## To work around this, this method will check the input counter atom in gamescope
## which will change whenever keyboard/mouse input is detected.
func _on_gamescope_check_timeout() -> void:
	# Loop through each xwayland instance to see if any have received mouse or
	# keyboard inputs since the last check
	var detected_input := false
	for xwayland_type in [gamescope.XWAYLAND_TYPE_PRIMARY, gamescope.XWAYLAND_TYPE_OGUI]:
		if not _has_gamescope_input_counter_changed(xwayland_type):
			continue
		detected_input = true
		var xwayland := gamescope.get_xwayland(xwayland_type)
		if not xwayland:
			continue
		self.gamescope_input_counters[xwayland_type] = xwayland.get_input_counter()

	if not detected_input:
		return

	self._input(null)


## Returns true if input counter for the given gamescope type is different
## than the one recorded in `self.gamescope_input_counters`
func _has_gamescope_input_counter_changed(xwayland_type: int) -> bool:
	var xwayland := gamescope.get_xwayland(xwayland_type)
	if not xwayland:
		return false
	var last := _get_last_input_counter_for(xwayland_type)
	var current := xwayland.get_input_counter()

	return last != current


## Returns the last set input counter for the given XWayland type.
func _get_last_input_counter_for(xwayland_type: int) -> int:
	var counter := 0
	if xwayland_type in self.gamescope_input_counters:
		counter = gamescope_input_counters[xwayland_type]
	return counter
