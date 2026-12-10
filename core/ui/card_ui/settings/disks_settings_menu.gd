extends ScrollContainer

var udisks2 := load("res://core/systems/disks/disk_manager.tres") as UDisks2Instance
var steam_disks := load("res://core/systems/disks/steam_removable_media_manager.tres") as SteamRemovableMediaManager

const drive_card_scene: PackedScene = preload("res://core/ui/components/drive_card.tscn")

# How often the drive list is re-read while this menu is visible
const AUTO_REFRESH_INTERVAL := 5.0

var logger := Log.get_logger("DisksMenu", Log.LEVEL.INFO)

var _pending_devices: Array[BlockDevice] = []
var _rebuild_pending := false
var _refresh_timer := Timer.new()

@onready var container: VBoxContainer = $%DriveCardContainer
@onready var focus_group: FocusGroup = $%FocusGroup
@onready var no_drive_label: Label = $%NoDisksLabel


# Called when the node enters the scene tree for the first time.
func _ready():
	if not udisks2.is_running():
		return

	udisks2.unprotected_devices_updated.connect(_on_drives_updated)

	_refresh_timer.wait_time = AUTO_REFRESH_INTERVAL
	_refresh_timer.timeout.connect(_auto_refresh)
	add_child(_refresh_timer)

	visibility_changed.connect(_on_visibility_changed)
	_on_visibility_changed()

	_queue_rebuild(udisks2.get_unprotected_devices())


func _on_visibility_changed() -> void:
	if visible:
		_refresh_timer.start()
	else:
		_refresh_timer.stop()


func _auto_refresh() -> void:
	if not is_visible_in_tree():
		return
	_queue_rebuild(udisks2.get_unprotected_devices())


func _on_drives_updated(devices: Array[BlockDevice]) -> void:
	_queue_rebuild(devices)


# Coalesces refresh requests so a burst of device signals rebuilds the card
# list once at the end of the frame, using the latest data.
func _queue_rebuild(devices: Array[BlockDevice]) -> void:
	_pending_devices = devices
	if _rebuild_pending:
		return
	_rebuild_pending = true
	_rebuild.call_deferred()


func _rebuild() -> void:
	_rebuild_pending = false
	var devices := _pending_devices
	logger.debug("Rebuilding drive list")

	# Release focus before any drive card below is freed. A freed control that
	# stays focused, or keeps viewport connections, crashes the engine when
	# the focus machinery touches it next.
	var viewport := get_viewport()
	if viewport:
		var focus_owner := viewport.gui_get_focus_owner()
		if focus_owner and is_ancestor_of(focus_owner):
			viewport.gui_release_focus()

	# Clear the current grid of items
	var keep_nodes := [focus_group]
	for child in container.get_children():
		if child in keep_nodes:
			continue
		container.remove_child(child)
		child.queue_free()

	# Show a label if no drives are available
	if devices.size() == 0:
		no_drive_label.visible = true
		container.visible = false
		return

	no_drive_label.visible = false
	container.visible = true

	# Poplulate drives
	var last_focus: FocusGroup
	for drive in devices:
		var drive_type = drive.dbus_path.trim_prefix(steam_disks.BLOCK_PREFIX)

		# Ignore loop devices
		if drive_type.contains("loop"):
			continue

		# Create Drive Card
		var drive_card := drive_card_scene.instantiate() as DriveCard
		container.add_child(drive_card)
		drive_card.setup(drive)
		drive_card.visible = true

		# Set up focus
		var drive_focus: FocusGroup = drive_card.drive_focus_group
		if last_focus:
			last_focus.focus_neighbor_bottom = drive_focus
			drive_focus.focus_neighbor_top = last_focus
		last_focus = drive_focus
