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

## Process names by "<display>:<pid>" key, captured when the row is created
var _names := {}

## Collapsed tree branches by "<display>:<pid>" key. Branches are expanded
## unless a row says otherwise, so new processes show up visible.
var _collapsed := {}

## Header labels by display name
var _headers := {}

## Draw-order layout entries. Display headers are {"header": name}; process
## rows are {"key", "pid", "depth", "has_children", "child_count"}.
var _layout: Array = []

## View mode: nested process tree (toggle on), or flat list (toggle off).
## Remembered across sessions
var _tree_mode := true

## On/off switch at the top of the list for the tree view
var _mode_toggle := load("res://core/ui/components/toggle.tscn").instantiate() as Toggle

var settings := load("res://core/global/settings_manager.tres") as SettingsManager

## Exclusive selection across all rows
var _button_group := ButtonGroup.new()

# Indent per tree depth. Leading spaces keep rows single-button-wide: the
# whole row stays one touch target and one controller focus stop.
const INDENT := "        "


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

	# View mode switch sits at the top of the list as a normal focus/touch
	# target, styled like the toggles in the settings menus
	_tree_mode = settings.get_value("debug", "processes_tree_view", true) as bool
	_mode_toggle.text = "Tree view"
	_mode_toggle.button_pressed = _tree_mode
	_mode_toggle.toggled.connect(_on_mode_toggled)
	process_list.add_child(_mode_toggle)

	if visible:
		refresh_timer.start()


# Switches between the tree and flat list views, remembering the choice
func _on_mode_toggled(on: bool) -> void:
	_tree_mode = on
	settings.set_value("debug", "processes_tree_view", on)
	_update_process_list()


# Adds a row button for the given process. Pressing a row selects it; on
# branches the press also expands/collapses, so one big target serves touch
# and the A button alike.
func _add_process_row(key: String, pid: int, process_name: String) -> void:
	var row := Button.new()
	row.alignment = HORIZONTAL_ALIGNMENT_LEFT
	row.toggle_mode = true
	row.button_group = _button_group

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

	# Fires even when re-pressing the already selected row (which "toggled"
	# does not), so a branch can be collapsed again without selecting others.
	var on_pressed := func() -> void:
		var entry := _layout_entry(key)
		if entry.is_empty() or not entry["has_children"]:
			return
		_collapsed[key] = not _collapsed.get(key, false)
		_apply_layout()
	row.button_up.connect(on_pressed)

	_names[key] = process_name
	_buttons[key] = row
	process_list.add_child(row)


# Triggers when the kill button is pressed
func _on_kill_pressed() -> void:
	if _selected_pid < 1:
		return
	Reaper.reap(_selected_pid)
	OS.kill(_selected_pid)
	kill_button.disabled = true


# Rebuilds the tree layout for every known display, leaving existing rows
# untouched so focus survives the refresh
func _update_process_list() -> void:
	# Discover displays on every refresh: a game's XWayland display only
	# exists while the game runs, which is usually after this menu loaded
	for xwayland in gamescope.get_xwaylands():
		if not xwayland.name in _xwaylands:
			_xwaylands[xwayland.name] = xwayland
	if _xwaylands.is_empty():
		return

	_layout.clear()
	for display_name: String in _xwaylands.keys():
		var xwayland := _xwaylands[display_name] as GamescopeXWayland

		# Every process that owns a window on this display
		var pids := {}
		for window in xwayland.get_all_windows(xwayland.root_window_id):
			for pid in xwayland.get_pids_for_window(window):
				pids[pid] = true

		_layout.append({"header": display_name})

		if not _tree_mode:
			# Flat list: every process on its own line, ordered by PID
			var all_pids: Array = pids.keys()
			all_pids.sort()
			for pid in all_pids:
				_layout.append({
					"key": "%s:%d" % [display_name, pid],
					"pid": pid,
					"depth": 0,
					"has_children": false,
					"child_count": 0,
				})
			continue

		# Nest each process under its nearest ancestor that also owns a
		# window, so child processes group beneath their game or launcher
		var children_of := {}
		var roots: Array = []
		for pid in pids.keys():
			var ancestor := _nearest_window_ancestor(pid, pids)
			if ancestor > 0:
				if not ancestor in children_of:
					children_of[ancestor] = []
				children_of[ancestor].append(pid)
			else:
				roots.append(pid)

		# Flatten the tree depth-first for drawing
		var stack: Array = []
		roots.sort()
		for i in range(roots.size() - 1, -1, -1):
			stack.push_back({"pid": roots[i], "depth": 0})
		while stack.size() > 0:
			var entry: Dictionary = stack.pop_back()
			var pid: int = entry["pid"]
			var depth: int = entry["depth"]
			var kids: Array = children_of.get(pid, [])
			kids.sort()
			_layout.append({
				"key": "%s:%d" % [display_name, pid],
				"pid": pid,
				"depth": depth,
				"has_children": kids.size() > 0,
				"child_count": kids.size(),
			})
			for k in range(kids.size() - 1, -1, -1):
				stack.push_back({"pid": kids[k], "depth": depth + 1})

	_apply_layout()
	_remove_stale_rows()


# Positions, (re)creates and labels the rows for the current layout. Hidden
# rows drop out of the controller focus chain automatically (FocusGroup).
func _apply_layout() -> void:
	# The mode toggle is always the first entry; content starts after it
	process_list.move_child(_mode_toggle, 0)
	var index := 1
	# Tracks whether the subtree under a key is hidden
	var hidden_below := {}
	for layout_index in _layout.size():
		var entry: Dictionary = _layout[layout_index]
		if "header" in entry:
			var header := _get_header(entry["header"] as String)
			header.visible = true
			process_list.move_child(header, index)
			index += 1
			continue

		var key: String = entry["key"]
		var pid: int = entry["pid"]
		if not key in _buttons:
			var status: Dictionary = Reaper.get_pid_status(pid)
			_add_process_row(key, pid, status.get("Name", "unknown"))
		var row: Button = _buttons[key]

		var depth: int = entry["depth"]
		var collapsed_here := _collapsed.get(key, false) as bool
		var visible := not _is_hidden(layout_index, hidden_below)
		var text := INDENT.repeat(depth)
		if entry["has_children"]:
			text += "[+] " if collapsed_here else "[-] "
		text += "%d  %s" % [pid, _names[key]]
		if entry["has_children"] and collapsed_here:
			text += "  (%d)" % entry["child_count"]
		row.text = text
		row.visible = visible
		hidden_below[key] = (not visible) or collapsed_here
		process_list.move_child(row, index)
		index += 1

	# Let the container re-sort so the FocusGroup rewires its chains around
	# the new visibility (hidden rows drop out of the controller focus chain)
	process_list.queue_sort()


# Returns true when any ancestor branch of the layout entry at the given
# index is collapsed. Entries are laid out parents-first, so the parent is
# the closest earlier entry at depth - 1.
func _is_hidden(layout_index: int, hidden_below: Dictionary) -> bool:
	var depth: int = _layout[layout_index]["depth"]
	if depth == 0:
		return false
	for i in range(layout_index - 1, -1, -1):
		var candidate: Dictionary = _layout[i]
		if "header" in candidate:
			return false
		if candidate["depth"] == depth - 1:
			return hidden_below.get(candidate["key"], false)
		if candidate["depth"] < depth:
			return false
	return false


# Returns the closest ancestor PID of the given PID that is part of the pids
# set, or -1 when none exists (making the process a tree root)
func _nearest_window_ancestor(pid: int, pids: Dictionary) -> int:
	var ancestor := Reaper.get_parent_pid(pid)
	var guard := 0
	while ancestor > 1 and guard < 16:
		if ancestor in pids:
			return ancestor
		ancestor = Reaper.get_parent_pid(ancestor)
		guard += 1
	return -1


# Returns the header label for a display, creating it when missing
func _get_header(display_name: String) -> Label:
	if display_name in _headers:
		return _headers[display_name]
	var header := Label.new()
	header.name = "Display%s" % display_name.replace(":", "")
	header.text = "Display %s" % display_name
	header.add_theme_font_size_override("font_size", 26)
	header.add_theme_constant_override("margin_top", 10)
	_headers[display_name] = header
	process_list.add_child(header)
	return header


# Drops rows whose process no longer owns a window, plus their collapse state
func _remove_stale_rows() -> void:
	var alive := {}
	for entry in _layout:
		if not "key" in entry:
			continue
		alive[entry["key"]] = true

	for key: String in _buttons.keys():
		if key in alive:
			continue
		var row: Button = _buttons[key]
		if _selected_pid > 0 and key.ends_with(":%d" % _selected_pid):
			_selected_pid = -1
			selection_label.text = "Nothing selected"
			kill_button.disabled = true
		_buttons.erase(key)
		_names.erase(key)
		_collapsed.erase(key)
		row.queue_free()


# Returns the current layout entry for the key, or an empty dictionary when
# the row is not part of the current layout
func _layout_entry(key: String) -> Dictionary:
	for entry in _layout:
		if "key" in entry and entry["key"] == key:
			return entry
	return {}
