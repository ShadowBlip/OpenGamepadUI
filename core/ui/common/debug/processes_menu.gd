extends Control

var gamescope := load("res://core/systems/gamescope/gamescope.tres") as GamescopeInstance

## Currently selected PID, -1 when no row is selected
var _selected_pid := -1

## Map of gamescope displays to XWayland instance
## E.g. {":0": <XWayland>, ":1": <XWayland>}
var _xwaylands := {}

## Row buttons by "<display>:<pid>" key, kept in sync on every refresh so
## rebuilding never steals controller focus
var _buttons := {}

## Exclusive selection across all rows
var _button_group := ButtonGroup.new()

@onready var refresh_timer := $RefreshTimer as Timer
@onready var process_list := $%ProcessList as VBoxContainer
@onready var kill_button := $%KillButton as Button
@onready var selection_label := $%SelectionLabel as Label


# Called when the node enters the scene tree for the first time.
func _ready() -> void:
	# Discover Gamescope displays
	var xwaylands := gamescope.get_xwaylands()
	for xwayland in xwaylands:
		_xwaylands[xwayland.name] = xwayland

	# Pause refresh when the list is not visible
	var on_visible_changed := func():
		if visible:
			refresh_timer.start()
			return
		refresh_timer.stop()
	visibility_changed.connect(on_visible_changed)
	refresh_timer.timeout.connect(_update_process_list)

	kill_button.button_up.connect(_on_kill_pressed)

	if visible:
		refresh_timer.start()


# Adds a row button for the given process on the given display
func _add_process_row(display_name: String, pid: int) -> void:
	var status: Dictionary = Reaper.get_pid_status(pid)
	var process_name: String = status.get("Name", "unknown")

	var row := Button.new()
	row.text = "%d  %s  (%s)" % [pid, process_name, display_name]
	row.alignment = HORIZONTAL_ALIGNMENT_LEFT
	row.toggle_mode = true
	row.button_group = _button_group

	# Tapping a row selects it; the Kill button acts on the selection
	var on_toggled := func(on: bool) -> void:
		if on:
			_selected_pid = pid
			selection_label.text = "Selected: %s (%d)" % [process_name, pid]
			kill_button.disabled = false
			return
		if _selected_pid == pid:
			_selected_pid = -1
			selection_label.text = "Nothing selected"
			kill_button.disabled = true
	row.toggled.connect(on_toggled)

	_buttons["%s:%d" % [display_name, pid]] = row
	process_list.add_child(row)


# Triggers when the kill button is pressed
func _on_kill_pressed() -> void:
	if _selected_pid < 1:
		return
	Reaper.reap(_selected_pid)
	OS.kill(_selected_pid)
	kill_button.disabled = true


# Rebuilds the row buttons for every known display, leaving existing rows
# untouched so focus survives the refresh
func _update_process_list() -> void:
	# Discover displays on every refresh: a game's XWayland display only
	# exists while the game runs, which is usually after this menu loaded
	for xwayland in gamescope.get_xwaylands():
		if not xwayland.name in _xwaylands:
			_xwaylands[xwayland.name] = xwayland
	if _xwaylands.is_empty():
		return

	var alive := {}
	for display_name: String in _xwaylands.keys():
		var xwayland := _xwaylands[display_name] as GamescopeXWayland

		# Every process that owns a window on this display
		var pids := {}
		for window in xwayland.get_all_windows(xwayland.root_window_id):
			for pid in xwayland.get_pids_for_window(window):
				pids[pid] = true

		for pid in pids.keys():
			var key := "%s:%d" % [display_name, pid]
			alive[key] = true
			if not key in _buttons:
				_add_process_row(display_name, pid)

	# Drop rows whose process no longer owns a window
	for key: String in _buttons.keys():
		if key in alive:
			continue
		var row: Button = _buttons[key]
		if _selected_pid > 0 and key.ends_with(":%d" % _selected_pid):
			_selected_pid = -1
			selection_label.text = "Nothing selected"
			kill_button.disabled = true
		_buttons.erase(key)
		row.queue_free()
