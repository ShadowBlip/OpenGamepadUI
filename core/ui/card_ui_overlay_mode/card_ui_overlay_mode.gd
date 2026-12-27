extends Control

# Managers
var platform := load("res://core/global/platform.tres") as Platform
var gamescope := load("res://core/systems/gamescope/gamescope.tres") as GamescopeInstance

## Whether the underlay window held STEAM_OVERLAY when we last took over.
var set_steam_input_focus := false
var set_steam_overlay_focus := false
var set_steam_notification := 0
var launch_manager := load("res://core/global/launch_manager.tres") as LaunchManager
var settings_manager := load("res://core/global/settings_manager.tres") as SettingsManager
var input_plumber := load("res://core/systems/input/input_plumber.tres") as InputPlumberInstance

# State
var state_machine := (
	preload("res://assets/state/state_machines/global_state_machine.tres") as StateMachine
)
var menu_state_machine := preload("res://assets/state/state_machines/menu_state_machine.tres") as StateMachine
var popup_state_machine := preload("res://assets/state/state_machines/popup_state_machine.tres") as StateMachine
var menu_state := preload("res://assets/state/states/menu.tres") as State
var popup_state := preload("res://assets/state/states/popup.tres") as State
var quick_bar_state := preload("res://assets/state/states/quick_bar_menu.tres") as State
var settings_state := preload("res://assets/state/states/settings.tres") as State
var gamepad_state := preload("res://assets/state/states/gamepad_settings.tres") as State
var main_menu_state := preload("res://assets/state/states/main_menu.tres") as State
var base_state := preload("res://assets/state/states/in_game.tres") as State

# Xwayland 
# The states that must hold input focus while open, matching the state list
# the overlay input manager keeps.
var managed_states: Array[State] = [quick_bar_state, settings_state, gamepad_state, main_menu_state]
var _steam_popup_states: Array[State] = [
	preload("res://assets/state/states/steam_quick_access.tres") as State,
	preload("res://assets/state/states/steam_main_menu.tres") as State,
]
var xwayland_ogui: GamescopeDBusXWayland
var overlay_window_id := 0

# Process
var PID: int = OS.get_process_id()
var launch_args := OS.get_cmdline_user_args()
var cmdargs := OS.get_cmdline_args()
var underlay_log: FileAccess
var underlay_process: int
var underlay_window_id: int
var xwayland_primary: GamescopeDBusXWayland
var _watched_steam_windows: Array[int] = []

# UI References
@onready var quick_bar_menu := $%QuickBarMenu
@onready var settings_menu := $%SettingsMenu
@onready var plugin_manager := $%PluginManager

# Constants

const remove_list: PackedStringArray = [
	"KeyboardButton",
	"NotifyButton",
	"HelpButton",
	"VolumeSlider",
	"BrightnessSlider",
	"PerGameToggle",
	"MangoAppSlider",
	"FramerateLimitSlider",
	"RefreshRateSlider"
	]

const settings_remove_list: PackedStringArray = [
	"LibraryButton",
	"NetworkButton",
	"BluetoothButton",
	"AudioButton"
	]

# Logger
var logger := Log.get_logger("Main", Log.LEVEL.INFO)

## Sets up overlay mode.
func _init():
	# Discover the OpenGamepadUI window ID
	_ensure_xwaylands()
	if overlay_window_id <= 0:
		logger.error("Unable to detect Window ID. Overlay is not going to work!")
	logger.info("Found primary window id: {0}".format([overlay_window_id]))

	# Ensure LaunchManager doesn't override our custom overlay management l
	launch_manager.should_manage_overlay = false

	# Set up plugin manager for quick-bar tags
	var plugin_loader := load("res://core/global/plugin_loader.tres") as PluginLoader
	var filters : Array[Callable] = [plugin_loader.filter_by_tag.bind("quick-bar")]
	plugin_loader.set_plugin_filters(filters)


## Starts the --overlay-mode session.
func _ready() -> void:
	# Workaround old versions that don't pass launch args via update pack
	# TODO: Parse the parent PID's CLI args and use those instead.
	if "--skip-update-pack" in cmdargs and launch_args.size() == 0:
		logger.warn("Launched via update pack without arguments! Falling back to default.")
		launch_args = PackedStringArray(["steam", "-gamepadui", "-steamos3", "-steampal", "-steamdeck"])

	# Configure the locale
	logger.debug("Setup Locale")
	var locale := settings_manager.get_value("general", "locale", "en_US") as String
	TranslationServer.set_locale(locale)

	logger.debug("Setup Platform")
	# Load any platform-specific logic
	platform.load(get_tree().get_root())

	# Set the FPS limit
	logger.debug("Setup FPS Limit")
	Engine.max_fps = settings_manager.get_value("general", "max_fps", 60) as int
	
	# Set window size to native resolution
	logger.debug("Setup Window Size")
	var screen_size : Vector2i = DisplayServer.screen_get_size()
	var window : Window = get_window()
	window.set_size(screen_size)

	# Set up the session
	logger.debug("Setup Overlay Mode")
	_setup_overlay_mode(launch_args)

	# Set the theme if one was set
	var theme_path := settings_manager.get_value("general", "theme", "res://assets/themes/card_ui-darksoul.tres") as String
	if theme_path.is_empty():
		logger.error("Failed to load theme from settings manager.")
		return
	logger.debug("Setting theme to: " + theme_path)
	var loaded_theme = load(theme_path)
	if loaded_theme != null:
		@warning_ignore("unsafe_call_argument")
		set_theme(loaded_theme)
	else:
		logger.debug("Unable to load theme")


## Finds needed PID's and global vars, Starts the user defined program as an
## underlay process.
func _setup_overlay_mode(args: PackedStringArray) -> void:
	# Always push the base state if we end up with an empty stack.
	var on_states_emptied := func():
		state_machine.push_state.call_deferred(base_state)
	state_machine.emptied.connect(on_states_emptied)

	# Back button wont close windows without this. OverlayInputManager prevents poping the last state.
	state_machine.push_state(base_state)

	# Whenever the menu state is refreshed, refresh the menu state machine to
	# re-grab focus.
	var on_menu_refreshed := func():
		menu_state_machine.refresh()
	menu_state.refreshed.connect(on_menu_refreshed)

	# Whenever the menu state is entered, refresh the menu state machine to
	# re-grab focus
	var on_menu_state_entered := func(_from: State):
		menu_state_machine.refresh()
	menu_state.state_entered.connect(on_menu_state_entered)
	var on_menu_state_removed := func():
		menu_state_machine.clear_states()
	menu_state.state_removed.connect(on_menu_state_removed)
	var on_menu_states_empty := func():
		state_machine.remove_state(menu_state)
	menu_state_machine.emptied.connect(on_menu_states_empty)

	# Whenever an popup state is pushed, update the global state
	var on_popup_state_changed := func(_from: State, to: State):
		logger.info("Popup stack changed: {0} -> {1}".format([_from, to]))

		# Only our own popups justify the global take-over. Reacting to a Steam
		# observed state would steal focus the moment its menu opens, which is
		# how MM came to hide immediately upon opening.
		if _managed_state_open():
			state_machine.push_state(popup_state)
		else:
			state_machine.remove_state(popup_state)
	popup_state_machine.state_changed.connect(on_popup_state_changed)

	# Show/hide the overlay when we enter/exit the in-game state
	base_state.state_entered.connect(_on_base_state_entered)
	base_state.state_exited.connect(_on_base_state_exited)

	# Don't crash if we're not launching another program.
	if args.is_empty():
		logger.warn("overlay mode started with no launcher arguments.")
		return

	if "steam" in args:
		logger.info("Starting Steam with args:", args)
		_start_steam_process(args)
	else:
		logger.info("Starting underlay process with args:", args)
		var log_path := OS.get_environment("HOME") + "/.underlay-stdout.log"
		_start_underlay_process(args, log_path)

	# Remove unneeded/conflicting elements from default menues

	_remove_children(remove_list, quick_bar_menu)
	_remove_children(settings_remove_list, settings_menu)

	# Enable InputPlumber management of all supported input devices
	input_plumber.manage_all_devices = true

	# Setup inputplumber to receive guide presses.
	input_plumber.set_intercept_mode(InputPlumberInstance.INTERCEPT_MODE_PASS)
	input_plumber.set_intercept_activation(PackedStringArray(["Gamepad:Button:Guide", "Gamepad:Button:East"]), "Gamepad:Button:QuickAccess2")

	# Sets the intercept mode and intercept activation keys to what overlay_mode expects.
	var on_device_changed := func(device: CompositeDevice):
		var intercept_mode := input_plumber.intercept_mode
		logger.debug("Setting intercept mode to: " + str(intercept_mode))
		device.intercept_mode = intercept_mode
		device.set_intercept_activation(PackedStringArray(["Gamepad:Button:Guide", "Gamepad:Button:East"]), "Gamepad:Button:QuickAccess2")
	input_plumber.composite_device_added.connect(on_device_changed)


# Removes specified child elements from the given Node.
func _remove_children(remove_list: PackedStringArray, parent:Node) -> void:
	var child_count := parent.get_child_count()
	var to_remove_list: Array[Node] = []

	for child_idx in child_count:
		var child := parent.get_child(child_idx)
		logger.trace("Checking if " + child.name + " in remove list...")
		if child.name in remove_list:
			logger.trace(child.name + " queued for removal!")
			to_remove_list.append(child)
			continue

		logger.trace(child.name + " is not a node we are looking for.")
		var grandchild_count := child.get_child_count()
		if grandchild_count > 0:
			logger.trace("Checking " + child.name + "'s children...")
			_remove_children(remove_list, child)

	for child in to_remove_list:
		logger.trace("Removing " + child.name)
		child.queue_free()


## Starts Steam as an underlay process
func _start_steam_process(args: PackedStringArray) -> void:
	logger.debug("Starting steam: " + str(args))
	var underlay_log_path := OS.get_environment("HOME") + "/.steam-stdout.log"

	# Steam creates its window late, so let the daemon's lifecycle signal finish the lookup.
	_ensure_xwaylands()

	_start_underlay_process(args, underlay_log_path)
	_refresh_underlay_window_id()

	# Start timer to check if steam has exited.
	var exit_timer := Timer.new()
	exit_timer.set_one_shot(false)
	exit_timer.set_timer_process_callback(Timer.TIMER_PROCESS_IDLE)
	exit_timer.timeout.connect(_check_exit)
	add_child(exit_timer)
	exit_timer.start()


## Called to start the specified underlay process and redirects logging to a
## seperate log file.
func _start_underlay_process(args: PackedStringArray, _log_path: String) -> void:
	logger.debug("Starting underlay process: " + str(args))
	## TODO: Fix this so it works
	## Set up logging in the new thread.
	#args.append("2>&1")
	#args.append(log_path)

	# Setup logging
	#underlay_log = FileAccess.open(log_path, FileAccess.WRITE)
	#var error := FileAccess.get_open_error()
	#if error != OK:
		#logger.warn("Got error opening log file.")
	#else:
		#logger.info("Started logging underlay process at " + log_path)
	var command: String = args[0]
	args.remove_at(0)
	underlay_process = Reaper.create_process(command, args)


## Finds the window whose atoms we swap with. The daemon's FocusedWindow
## property names the window gamescope actually routes input to, which pid
## and X11-atom lookups kept getting wrong: Steam's windows belong to
## steamwebhelper children and get recreated, and while our overlay is up our
## own window is the focus holder. Re-run on every toggle, dropping a cached
## id as soon as it goes stale.
func _refresh_underlay_window_id() -> void:
	_ensure_xwaylands()
	if xwayland_ogui == null:
		return
	# Keep the cached window while it lives: Steam's QAM opens as a new
	# focused window, and re-pointing the cache there would save and restore
	# atoms on a transient popup instead of Steam's real window.
	if underlay_window_id > 0 and not xwayland_ogui.has_window(underlay_window_id):
		underlay_window_id = 0
	if underlay_window_id > 0:
		return
	var focused := xwayland_primary.focused_window if xwayland_primary != null else 0
	logger.debug("Underlay lookup: focused {0}, overlay window {1}".format([focused, overlay_window_id]))
	if focused > 0 and focused != overlay_window_id and xwayland_ogui.has_window(focused) \
			and not _is_gamescope_internal(focused):
		logger.info("Found steam! " + str(focused))
		underlay_window_id = focused
		return
	for window in xwayland_ogui.get_all_windows(xwayland_ogui.root_window_id):
		if window == overlay_window_id:
			continue
		if xwayland_ogui.has_input_focus(window) and not _is_gamescope_internal(window):
			logger.info("Found steam! " + str(window))
			underlay_window_id = window
			return

	logger.debug("Underlay lookup failed: focused {0} not usable and no focused window among {1} windows".format(
		[focused, xwayland_ogui.get_all_windows(xwayland_ogui.root_window_id).size()]))


## A webhelper rebuild can leave a blank fullscreen window owned by gamescope
## alone (pids == [1]) holding STEAM_INPUT_FOCUS. Swapping with one restores
## focus into a surface nothing renders, which reads as lost input.
func _is_gamescope_internal(window_id: int) -> bool:
	var pids := xwayland_ogui.get_pids_for_window(window_id)
	if pids.size() == 1 and pids[0] == 1:
		logger.debug("Ignoring gamescope-internal window {0} (pids == [1])".format([window_id]))
		return true
	return false


## Returns true if the cached underlay window id still names a live window.
func _underlay_window_alive() -> bool:
	_ensure_xwaylands()
	return underlay_window_id > 0 and xwayland_ogui != null and xwayland_ogui.has_window(underlay_window_id)


## Gamescope discovery can finish after this scene loads, so re-fetch the
## XWayland instance and cached ids whenever they are missing.
func _ensure_xwaylands() -> void:
	if xwayland_ogui == null:
		xwayland_ogui = gamescope.get_xwayland(gamescope.XWAYLAND_TYPE_OGUI)
		if xwayland_ogui == null:
			# The daemon may publish its display later, so the signal retries.
			if not gamescope.displays_updated.is_connected(_ensure_xwaylands):
				gamescope.displays_updated.connect(_ensure_xwaylands)
			return

		if overlay_window_id <= 0:
			var ogui_windows := xwayland_ogui.get_windows_for_pid(PID)
			if not ogui_windows.is_empty():
				overlay_window_id = ogui_windows[0]
				logger.info("Found primary window id: {0}".format([overlay_window_id]))

	if not xwayland_ogui.window_created.is_connected(_on_underlay_window_created):
		xwayland_ogui.window_created.connect(_on_underlay_window_created)
		logger.debug("Armed signal: window_created on OGUI XWayland")
	if not xwayland_ogui.window_property_updated.is_connected(_on_steam_property_updated):
		xwayland_ogui.window_property_updated.connect(_on_steam_property_updated)
		logger.debug("Armed signal: window_property_updated on OGUI XWayland")

	if xwayland_primary == null:
		xwayland_primary = gamescope.get_xwayland(gamescope.XWAYLAND_TYPE_PRIMARY)
	if xwayland_primary != null and not xwayland_primary.focused_window_updated.is_connected(_on_focused_window_updated):
		xwayland_primary.focused_window_updated.connect(_on_focused_window_updated)
		logger.debug("Armed signal: focused_window_updated on primary XWayland")




## Returns true while an overlay state should hold input focus. Our menus
## open on three machines, the quick bar on the popup stack, settings on the
## global one, and gamepad and library settings on the menu stack.
func _managed_state_open() -> bool:
	var open := popup_state_machine.has_any_state(managed_states) \
			or state_machine.has_any_state(managed_states) \
			or menu_state_machine.has_any_state(managed_states)
	if open:
		logger.debug("Managed state open (popup_stack={0} global_stack={1})".format(
			[popup_state_machine.current_state(), state_machine.current_state()]))
	return open


## Takes STEAM_INPUT_FOCUS back when another overlay holds it while one of our
## states is open.
func _reassert_input_focus() -> void:
	if overlay_window_id <= 0 or xwayland_ogui == null:
		_ensure_xwaylands()
		return
	if xwayland_ogui.has_input_focus(overlay_window_id):
		return
	# Never write focus while a Steam popup is on screen; a write landing in
	# its window-tree rebuild leaves focus half-moved and wedges input. The
	# signals that fire on popup close re-run this path.
	for state in _steam_popup_states:
		if popup_state_machine.has_state(state):
			logger.debug("Re-assert held: Steam popup {0} is on screen".format([state]))
			return
	logger.info("Another overlay holds input focus; re-asserting")
	if xwayland_ogui.set_input_focus(overlay_window_id, 1) != OK:
		logger.error("Unable to re-assert STEAM_INPUT_FOCUS atom!")


## Called when gamescope moves keyboard focus. Steam's QAM takes focus by
## setting STEAM_INPUT_FOCUS on its own window, which we can watch; the new
## window id tells us which window to watch. Re-writing our own atom fires a
## PropertyNotify, so gamescope re-picks the last holder and we win.
func _on_focused_window_updated(_from: int, to: int) -> void:
	# Steam's wedge flap re-signals the same window endlessly. Re-asserting on
	# an unchanged value rewrites the focus atom every few milliseconds and the
	# focus re-route itself is what makes both Steam's menu and our window flick.
	if _from == to:
		return

	# Assert focus only when another process is trying to take it from us.
	for pid in xwayland_primary.get_pids_for_window(to):
		if launch_manager.is_ogui_process(pid):
			return

	var managed := _managed_state_open()
	logger.debug("Focused window updated: from {0} to {1}, overlay window {2}, managed open {3}".format(
		[_from, to, overlay_window_id, managed]))
	if to == overlay_window_id or not managed:
		return
	_watch_steam_window(to)

	# Take focus back only when Steam actually holds it on the new window.
	if xwayland_ogui != null and xwayland_ogui.has_input_focus(to):
		_reassert_input_focus()


## Starts watching a Steam-side window for STEAM_INPUT_FOCUS changes.
func _watch_steam_window(window_id: int) -> void:
	if window_id <= 0 or window_id in _watched_steam_windows:
		return
	if xwayland_ogui != null and xwayland_ogui.watch_window(window_id) == OK:
		_watched_steam_windows.append(window_id)


## Called when a watched window's atom changes. If Steam asserted input on
## its own window while one of our states is open, take focus back.
func _on_steam_property_updated(window_id: int, property: String) -> void:
	var managed := _managed_state_open()
	var holds := xwayland_ogui != null and xwayland_ogui.has_input_focus(window_id)
	logger.debug("Steam property updated: window {0} property {1} ours {2} managed open {3} steam holds input focus {4}".format(
		[window_id, property, window_id == overlay_window_id, managed, holds]))
	if window_id == overlay_window_id or property != "STEAM_INPUT_FOCUS":
		return
	if not managed:
		return
	if holds:
		logger.info("Steam asserted input on window {0}; re-asserting ours".format([window_id]))
		_reassert_input_focus()


## Re-checks the underlay lookup when the daemon reports a new window.
func _on_underlay_window_created(_window_id: int) -> void:
	if underlay_window_id > 0:
		return
	_refresh_underlay_window_id()


## Called when the base state is entered.
func _on_base_state_entered(_from: State) -> void:
	logger.debug("Setting Underlay proccess window as overlay")
	_refresh_underlay_window_id()

	input_plumber.set_intercept_mode(InputPlumberInstance.INTERCEPT_MODE_PASS)

	if xwayland_ogui == null:
		logger.warn("No Gamescope XWayland available; cannot manage overlay window state")
		return

	# Hand every atom back exactly as we found it: restore each one only if
	# the underlay held it when we took over. Without this the underlay's
	# window comes back with the wrong routing state and input dies.
	if xwayland_ogui.set_window_state(overlay_window_id, 0, 0) != OK:
		logger.error("Unable to set window state for the overlay window!")
	if underlay_window_id > 0:
		logger.info("Handing atoms back to underlay {0}: saved focus={1} overlay={2} notification={3}; live focus={4} overlay={5} notification={6}".format(
			[underlay_window_id, set_steam_input_focus, set_steam_overlay_focus, set_steam_notification,
				xwayland_ogui.has_input_focus(underlay_window_id), xwayland_ogui.get_overlay(underlay_window_id) == 1,
				xwayland_ogui.get_notification(underlay_window_id)]))
		# Steam re-asserts its own atoms on menu close; rewriting an unchanged
		# value doubles the focus re-route and multiplies wedge chances.
		if set_steam_input_focus and not xwayland_ogui.has_input_focus(underlay_window_id) \
				and xwayland_ogui.set_input_focus(underlay_window_id, 1) != OK:
			logger.error("Unable to restore input focus to the underlay window!")
		if set_steam_overlay_focus and not xwayland_ogui.has_overlay(underlay_window_id) \
				and xwayland_ogui.set_overlay(underlay_window_id, 1) != OK:
			logger.error("Unable to restore overlay to the underlay window!")
		if set_steam_notification > 0 \
				and xwayland_ogui.get_notification(underlay_window_id) != set_steam_notification \
				and xwayland_ogui.set_notification(underlay_window_id, set_steam_notification) != OK:
			logger.error("Unable to restore notification to the underlay window!")
	set_steam_input_focus = false
	set_steam_overlay_focus = false
	set_steam_notification = 0
	logger.info("Retired Steam atom snapshot")


## Called when the base state is exited.
func _on_base_state_exited(_to: State) -> void:
	logger.debug("Setting OpenGamepadUI window as overlay")
	_refresh_underlay_window_id()

	if xwayland_ogui == null:
		logger.warn("No Gamescope XWayland available; cannot manage overlay window state")
		return

	input_plumber.set_intercept_mode(InputPlumberInstance.INTERCEPT_MODE_ALL)

	# Take focus and the overlay slot from the underlay, remembering whether it
	# held the overlay so _on_base_state_entered can hand it back.
	if xwayland_ogui.set_window_state(overlay_window_id, 1, 1) != OK:
		logger.error("Unable to set window state for the overlay window!")
	if underlay_window_id > 0:
		set_steam_input_focus = xwayland_ogui.has_input_focus(underlay_window_id)
		set_steam_overlay_focus = xwayland_ogui.get_overlay(underlay_window_id) == 1
		set_steam_notification = xwayland_ogui.get_notification(underlay_window_id)
		logger.info("Steam atoms snapshotted on underlay {0}: focus={1} overlay={2} notification={3}".format(
			[underlay_window_id, set_steam_input_focus, set_steam_overlay_focus, set_steam_notification]))
		# The in-game underlay usually holds none of these atoms; writing zeros
		# anyway re-runs Steam's focus selection and multiplies wedge chances.
		if (set_steam_input_focus or set_steam_overlay_focus) \
				and xwayland_ogui.set_window_state(underlay_window_id, 0, 0) != OK:
			logger.error("Unable to set window state for the underlay window!")
		if set_steam_notification > 0 and xwayland_ogui.set_notification(underlay_window_id, 0) != OK:
			logger.error("Unable to clear notification on the underlay window!")


## Verifies steam is still running by checking for the steam overlay, closes otherwise.
func _check_exit() -> void:
	if Reaper.get_pid_state(underlay_process) in ["R (running)", "S (sleeping)"]:
		return
	# A stale id can name a recycled window, so only trust the overlay atom on
	# a window we know is still alive.
	if _underlay_window_alive() and xwayland_ogui.has_overlay(underlay_window_id):
		return
	logger.debug("Steam closed. Shutting down.")
	get_tree().quit()
