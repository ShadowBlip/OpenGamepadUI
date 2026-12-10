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
@onready var exit_button := $%ExitButton
@onready var cancel_button := $%CancelButton


# Called when the node enters the scene tree for the first time.
func _ready() -> void:
	power_state.state_entered.connect(_on_state_entered)
	lock_button.button_up.connect(_on_lock)
	suspend_button.button_down.connect(_on_systemctl_cmd.bind("suspend"))
	shutdown_button.button_down.connect(_on_systemctl_cmd.bind("poweroff"))
	reboot_button.button_down.connect(_on_systemctl_cmd.bind("reboot"))
	exit_button.button_down.connect(_on_exit)
	cancel_button.button_up.connect(_on_cancel)


func _on_state_entered(_from: State) -> void:
	# Locking only makes sense once a PIN is configured.
	lock_button.visible = PinLock.is_enabled()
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


func _on_cancel() -> void:
	state_machine.pop_state()
