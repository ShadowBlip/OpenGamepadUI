@icon("res://assets/editor-icons/fluent--pipeline-20-filled.svg")
extends Node
class_name PipeManager

## Class for managing control messages sent through a named pipe
##
## The [PipeManager] creates a named pipe in `/run/user/<uid>/opengamepadui`
## that can be used as a communication mechanism to send OpenGamepadUI commands
## from another process. This is mostly done to handle custom `ogui://` URIs
## which can be used to react in different ways. Supported commands are:[br]
##   - [code]ogui://run/<game name>[/code]: launch a library game[br]
##   - [code]ogui://notify/<message>[/code]: show a notification[br]
##   - [code]ogui://ui/<menu|quick|osk>[/code]: toggle a UI popup[br]
##   - [code]ogui://screenshot[/code]: capture the current screen[br]
##   - [code]ogui://lock[/code]: show the PIN lock screen[br]
##   - [code]ogui://unlock/<pin>[/code]: unlock with the given PIN[br][br]
##
## While the device is PIN locked every command except [code]notify[/code],
## [code]lock[/code] and [code]unlock[/code] is refused. The PIN passed to
## [code]unlock[/code] is never logged and wrong attempts start the same
## escalating lockouts as the on-screen keypad.
##
## The pipe is created with owner-only permissions inside the user's private
## runtime directory, so only the user running OpenGamepadUI can send commands.

const RUN_FOLDER: String = "/run/user/{}/opengamepadui"
const URI_PREFIX: String = "ogui://"

signal line_written(line: String)

var launch_manager := load("res://core/global/launch_manager.tres") as LaunchManager
var library_manager := load("res://core/global/library_manager.tres") as LibraryManager
var notification_manager := load("res://core/global/notification_manager.tres") as NotificationManager
var screenshot_manager := load("res://core/systems/screenshot/screenshot_manager.tres") as ScreenshotManager
var settings_manager := load("res://core/global/settings_manager.tres") as SettingsManager

## Reference to the on-screen keyboard instance used by the ui/osk command.
var osk := load("res://core/global/keyboard_instance.tres") as KeyboardInstance
## The Global State Machine
var state_machine := load("res://assets/state/state_machines/global_state_machine.tres") as StateMachine
## State machine controlling the popup menus, shared with the InputManager.
var popup_state_machine := (
	preload("res://assets/state/state_machines/popup_state_machine.tres") as StateMachine
)
var in_game_menu_state := preload("res://assets/state/states/in_game_menu.tres") as State
var main_menu_state := preload("res://assets/state/states/main_menu.tres") as State
var quick_bar_state := preload("res://assets/state/states/quick_bar_menu.tres") as State
var osk_state := preload("res://assets/state/states/osk.tres") as State
var popup_state := preload("res://assets/state/states/popup.tres") as State
## State machine holding the card UI menus, including the PIN lock screen.
var menu_state_machine := load("res://assets/state/state_machines/menu_state_machine.tres") as StateMachine
## The PIN lock screen state; present on [menu_state_machine] while locked.
var pin_lock_state := load("res://assets/state/states/pin_lock.tres") as State

var pipe: FifoReader
var pipe_path: String
var logger := Log.get_logger("PipeManager", Log.LEVEL.DEBUG)


func _ready() -> void:
	# Ensure the run directory exists
	var run_path := get_run_path()
	DirAccess.make_dir_recursive_absolute(run_path)
	
	# Create a unix named pipe
	pipe_path = get_pipe_path()
	if pipe_path.is_empty():
		logger.error("Failed to get pipe path!")
		return
	logger.info("Opening pipe:", pipe_path)
	pipe = FifoReader.new()
	if pipe.open(pipe_path) != OK:
		return
	# Enforce owner-only access to the pipe. The pipe is created with a 0700
	# mode inside the private /run/user/<uid> directory, but a pipe left over
	# from a previous run would keep its old mode, so set it explicitly here.
	OS.execute("chmod", ["600", pipe_path])
	pipe.line_written.connect(_on_line_written)
	add_child(pipe)


## Returns the path to the named pipe (e.g. /run/user/1000/opengamepadui/opengamepadui-0)
func get_pipe_path() -> String:
	var run_path := get_run_path()
	if run_path.is_empty():
		return ""
	var path := "/".join([run_path, "opengamepadui-0"])
	return path


## Returns the run path for the current user (e.g. /run/user/1000/opengamepadui)
func get_run_path() -> String:
	var uid := get_uid()
	if uid < 0:
		return ""
	var run_folder := RUN_FOLDER.format([uid], "{}")

	return run_folder


## Returns the current user id (e.g. 1000)
func get_uid() -> int:
	var output: Array = []
	if OS.execute("id", ["-u"], output) != OK:
		return -1
	if output.is_empty():
		return -1
	var data := output[0] as String
	var uid := data.to_int()

	return uid


func _on_line_written(line: String) -> void:
	if line.is_empty():
		return
	# Keep PINs passed to ogui://unlock out of the session log.
	if line.begins_with(URI_PREFIX + "unlock"):
		logger.debug("Received piped message:", URI_PREFIX + "unlock/***")
	else:
		logger.debug("Received piped message:", line)
	line_written.emit(line)

	# Check to see if the message is an ogui URI
	if line.begins_with(URI_PREFIX):
		_handle_uri_request(line)


func _handle_uri_request(uri: String) -> void:
	var path := uri.replace(URI_PREFIX, "")
	var parts: Array[String]
	parts.assign(path.split("/"))
	if parts.is_empty():
		return
	var cmd := parts.pop_front() as String
	logger.info("Received URI command:", cmd)

	# Anything that can start an app or open a menu is refused while the
	# device is PIN locked. Notifications stay available so a script can
	# explain why nothing happened, and lock/unlock implement their own
	# checks (unlock verifies the PIN against the stored hash).
	if cmd not in ["notify", "lock", "unlock"] and PinLock.is_locked():
		logger.warn("Device is locked, ignoring URI command: " + cmd)
		return

	match cmd:
		"run":
			_handle_run_cmd(parts)
		"notify":
			_handle_notify_cmd(parts)
		"ui":
			_handle_ui_cmd(parts)
		"screenshot":
			_handle_screenshot_cmd()
		"lock":
			_handle_lock_cmd()
		"unlock":
			_handle_unlock_cmd(parts)


## Toggles a UI popup based on the rest of the URI: ogui://ui/<menu|quick|osk>
func _handle_ui_cmd(args: Array[String]) -> void:
	if args.is_empty():
		logger.debug("No UI action found in URI")
		return
	match args[0]:
		"menu":
			_toggle_main_menu()
		"quick":
			_toggle_quick_bar()
		"osk":
			_toggle_osk()


## Opens or closes the main menu, mirroring the guide button behavior.
func _toggle_main_menu() -> void:
	var state := popup_state_machine.current_state()
	if state == main_menu_state:
		popup_state_machine.pop_state()
		return
	if state in [quick_bar_state, osk_state]:
		popup_state_machine.replace_state(main_menu_state)
		return
	popup_state_machine.push_state(main_menu_state)


## Opens or closes the quick bar, mirroring the quick bar action behavior.
func _toggle_quick_bar() -> void:
	var state := popup_state_machine.current_state()
	if state == quick_bar_state:
		popup_state_machine.pop_state()
		return
	if state in [main_menu_state, in_game_menu_state, osk_state]:
		popup_state_machine.replace_state(quick_bar_state)
		return
	popup_state_machine.push_state(quick_bar_state)


## Opens or closes the on-screen keyboard, mirroring the OSK action behavior.
func _toggle_osk() -> void:
	var state := popup_state_machine.current_state()
	if state == osk_state:
		osk.close()
		popup_state_machine.pop_state()
		return

	if state in [main_menu_state, in_game_menu_state, quick_bar_state]:
		popup_state_machine.replace_state(osk_state)
	else:
		popup_state_machine.push_state(osk_state)
	state_machine.push_state(popup_state)

	var context := KeyboardContext.new()
	context.type = KeyboardContext.TYPE.X11
	osk.open(context)


## Shows the rest of the URI as a notification: gui://notify/<message>
func _handle_notify_cmd(args: Array[String]) -> void:
	if args.is_empty():
		logger.debug("No message found in notify URI")
		return
	var notify := Notification.new("/".join(args))
	notification_manager.show(notify)


## Captures a screenshot of the current screen: ogui://screenshot
func _handle_screenshot_cmd() -> void:
	screenshot_manager.take_screenshot()


## Raises the PIN lock screen: ogui://lock. Only works while a PIN lock is
## configured; use the settings menu to enable one.
func _handle_lock_cmd() -> void:
	if not PinLock.is_enabled():
		logger.warn("Ignoring lock command: PIN lock is not enabled")
		return
	PinLock.lock_now()


## Unlocks the device with the PIN from the URI: ogui://unlock/<pin>. The
## PIN is checked against the stored hash and never logged; wrong attempts
## trigger the same escalating lockouts as the on-screen keypad.
func _handle_unlock_cmd(args: Array[String]) -> void:
	if not PinLock.is_locked():
		logger.debug("Ignoring unlock command: device is not locked")
		return
	if args.is_empty() or args[0].is_empty():
		logger.warn("No PIN found in unlock URI")
		return
	if PinLock.is_locked_out():
		logger.warn("Ignoring unlock command: PIN entry is in lockout")
		return

	if not PinLock.verify(args[0]):
		var locked_for := PinLock.register_failure()
		logger.warn("Wrong PIN in unlock URI, lockout=%d s" % locked_for)
		return

	PinLock.note_unlocked()
	PinLock.reset_failures()
	menu_state_machine.remove_state(pin_lock_state)
	logger.info("Device unlocked via pipe command")


func _handle_run_cmd(args: Array[String]) -> void:
	if args.is_empty():
		logger.debug("No game name was found in URI")
		return
	var game_name := args[0]
	var library_item := library_manager.get_app_by_name(game_name)
	if not library_item:
		logger.warn("Unable to find game with name:", game_name)
		return

	# Select the provider
	var launch_item := library_item.launch_items[0] as LibraryLaunchItem
	var section := "game.{0}".format([library_item.name.to_lower()])
	var provider_id = settings_manager.get_value(section, "provider", "")
	if provider_id != "":
		var p := library_item.get_launch_item(provider_id)
		if p != null:
			launch_item = p

	# Start the game
	logger.info("Starting game:", game_name)
	launch_manager.launch(launch_item)


func _exit_tree() -> void:
	if not pipe:
		return
	pipe.close()
