extends Control

var state_machine := (
	preload("res://assets/state/state_machines/popup_state_machine.tres") as StateMachine
)
var power_state := load("res://assets/state/states/power_menu.tres") as State
var logger := Log.get_logger("PowerMenu")

@onready var focus_group := $%FocusGroup
@onready var lock_button := $%LockButton
@onready var suspend_button := $%SuspendButton
@onready var reboot_button := $%RebootButton
@onready var shutdown_button := $%ShutdownButton
@onready var desktop_button := $%DesktopButton
@onready var exit_button := $%ExitButton
@onready var exit_separator := $%HSeparator
@onready var cancel_button := $%CancelButton

## Desktop session switching only works on systems that ship the Plasma
## session and the SteamOS autologin helper (deckify / SteamOS-style setups).
const PLASMA_SESSION_FILE := "/usr/share/wayland-sessions/plasma.desktop"
const SESSION_SELECT_HELPER := "/usr/lib/steamos/steam-set-session"

## Quitting OpenGamepadUI is only meaningful when it runs as a sub-launcher
## inside a desktop session, so the Exit button is opt-in: it shows only when
## OGUI_ENABLE_EXIT_BUTTON is set to a truthy value.
const EXIT_BUTTON_ENV := "OGUI_ENABLE_EXIT_BUTTON"
const TRUTHY := ["1", "true", "yes", "on", "enable", "enabled"]


# Called when the node enters the scene tree for the first time.
func _ready() -> void:
	power_state.state_entered.connect(_on_state_entered)
	lock_button.button_up.connect(_on_lock)
	suspend_button.button_down.connect(_on_systemctl_cmd.bind("suspend"))
	shutdown_button.button_down.connect(_on_systemctl_cmd.bind("poweroff"))
	reboot_button.button_down.connect(_on_systemctl_cmd.bind("reboot"))
	desktop_button.button_down.connect(_on_switch_desktop)
	exit_button.button_down.connect(_on_exit)
	cancel_button.button_up.connect(_on_cancel)

	var show_exit := OS.get_environment(EXIT_BUTTON_ENV).to_lower() in TRUTHY
	exit_button.visible = show_exit
	exit_separator.visible = show_exit


func _on_state_entered(_from: State) -> void:
	# Locking only makes sense once a PIN is configured.
	lock_button.visible = PinLock.is_enabled()
	# Offer the desktop only where the session switch machinery exists.
	desktop_button.visible = (
		FileAccess.file_exists(PLASMA_SESSION_FILE) and FileAccess.file_exists(SESSION_SELECT_HELPER)
	)
	if focus_group:
		focus_group.grab_focus()


# Present the PIN screen immediately without suspending, like Win+L.
# The push is deferred so closing this popup cannot drop the lock state
# on the same frame; the lock screen simply covers the menus underneath.
func _on_lock() -> void:
	logger.info("Lock requested from power menu")
	state_machine.clear_states()
	call_deferred("_push_lock")


func _push_lock() -> void:
	PinLock.lock_now()
	var sm := load("res://assets/state/state_machines/menu_state_machine.tres") as StateMachine
	var lock_state := load("res://assets/state/states/pin_lock.tres") as State
	logger.info("Lock state active: %s" % ("yes" if sm.has_state(lock_state) else "NO"))


func _on_systemctl_cmd(command: String) -> void:
	state_machine.clear_states()
	# Lock the device as part of suspending so the PIN screen is already
	# displayed before the system sleeps, not only once it wakes up.
	if command == "suspend":
		PinLock.lock_now()
	var exec := func():
		var output: Array = []
		if OS.execute("systemctl", [command], output) != OK:
			logger.warn("Failed to " + command + ": '" + output[0] + "'")
	# Do not sleep until the lock screen has actually been presented: wait
	# for the next frames to finish drawing so the display can never show
	# anything other than the PIN screen when it powers off.
	if command == "suspend":
		await get_tree().process_frame
		await RenderingServer.frame_post_draw
	exec.call_deferred()


func _on_exit() -> void:
	get_tree().quit()


# Steam-style session switch: point the display manager's autologin at the
# desktop session, then bounce the display manager so it logs straight into
# it. The desktop ships its own "Return to gaming mode" launcher that
# rewrites the target back, so no state needs to be restored from here.
func _on_switch_desktop() -> void:
	logger.info("Switch to desktop requested")
	state_machine.clear_states()
	if not (PinLock.is_enabled() and PinLock.desktop_lock_enabled()):
		_run_desktop_switch()
		return
	# Cover the screen with the lock immediately, like suspending, and only
	# carry out the switch once the PIN screen was actually passed: the lock
	# stays on top until a correct PIN pops it, so a wrong code (or nobody
	# at the device) can never let the switch through.
	var menu_state_machine := load("res://assets/state/state_machines/menu_state_machine.tres") as StateMachine
	var lock_state := load("res://assets/state/states/pin_lock.tres") as State
	PinLock.lock_now()
	while menu_state_machine.has_state(lock_state):
		await menu_state_machine.state_changed
	_run_desktop_switch()


func _run_desktop_switch() -> void:
	logger.info("Switching to the desktop session")
	var output: Array = []
	if OS.execute("sudo", ["-n", SESSION_SELECT_HELPER, "plasma.desktop"], output) != OK:
		logger.warning("Failed to select the desktop session: %s" % output)
		return
	# Restarting the display manager tears down this session with it; the
	# greeter then autologs into the freshly selected desktop session.
	OS.execute("sudo", ["-n", "systemctl", "restart", "display-manager"], output)


func _on_cancel() -> void:
	state_machine.pop_state()
