extends Control

var AudioManager := load("res://core/global/audio_manager.tres") as AudioManager

## Guards the sliders while their values are synced from the system: the
## ValueSlider setter emits value_changed even for programmatic writes, so
## without this a sync would echo back as a volume write.
var _syncing_volume := false

## True while a device-list read is in flight; a refresh requested during a
## read is coalesced into a single rerun so the dropdowns' clear-and-fill
## cannot interleave.
var _devices_updating := false
var _devices_update_queued := false

@onready var output_volume := $%VolumeSlider
@onready var output_device := $%OutputDevice as Dropdown
@onready var input_volume := $%MicVolumeSlider
@onready var input_device := $%InputDevice as Dropdown


# Called when the node enters the scene tree for the first time.
func _ready() -> void:
	if not AudioManager.supports_audio():
		output_volume.visible = false
		output_device.visible = false
		input_volume.visible = false
		input_device.visible = false
		return

	output_volume.value_changed.connect(_on_output_volume_slider_changed)
	output_device.item_selected.connect(_on_output_device_changed)
	AudioManager.volume_changed.connect(_on_output_volume_changed)

	input_volume.value_changed.connect(_on_input_volume_slider_changed)
	input_device.item_selected.connect(_on_input_device_changed)

	# The menu is shown and hidden rather than recreated, so re-read the
	# devices and volumes every time it opens; anything changed elsewhere
	# shows up without a restart.
	visibility_changed.connect(_on_visibility_changed)
	_refresh_from_system()


func _on_visibility_changed() -> void:
	if not is_visible_in_tree():
		return
	_refresh_from_system()


# Pulls the current device lists and system volumes onto the controls
func _refresh_from_system() -> void:
	_update_devices()
	_refresh_volumes()


# Pulls the current system volumes onto the sliders without echoing the
# synced values back as volume writes
func _refresh_volumes() -> void:
	_syncing_volume = true
	var output := await AudioManager._get_current_volume()
	if output >= 0:
		output_volume.value = output * 100
	var input := await AudioManager.get_current_input_volume()
	if input >= 0:
		input_volume.value = input * 100
	_syncing_volume = false


func _on_output_volume_changed(value: float) -> void:
	if _syncing_volume:
		return
	output_volume.value = value * 100


# Re-reads both device dropdowns with the current defaults selected
func _update_devices() -> void:
	if _devices_updating:
		_devices_update_queued = true
		return
	_devices_updating = true
	var current_output := await AudioManager.get_current_output_device()
	var output_devices := await AudioManager.get_output_devices()
	var current_input := await AudioManager.get_current_input_device()
	var input_devices := await AudioManager.get_input_devices()
	_devices_updating = false
	_fill_dropdown(output_device, output_devices, current_output)
	_fill_dropdown(input_device, input_devices, current_input)

	if _devices_update_queued:
		_devices_update_queued = false
		_update_devices()


# Replaces the dropdown's items and selects the current device
func _fill_dropdown(dropdown: Dropdown, items: PackedStringArray, current: String) -> void:
	dropdown.clear()
	if items.is_empty():
		return
	var selected := 0
	for i in items.size():
		dropdown.add_item(items[i])
		if items[i] == current:
			selected = i
	dropdown.select(selected)


func _on_output_device_changed(idx: int) -> void:
	# Read the label off the dropdown itself; re-fetching the device list by
	# index could race a refresh and shift the list under the selection.
	var device := output_device.option_button.get_item_text(idx)
	AudioManager.set_output_device(device)


func _on_input_device_changed(idx: int) -> void:
	var device := input_device.option_button.get_item_text(idx)
	AudioManager.set_input_device(device)


func _on_output_volume_slider_changed(value: float) -> void:
	if _syncing_volume:
		return
	var percent := value * 0.01
	AudioManager.set_volume(percent)


func _on_input_volume_slider_changed(value: float) -> void:
	if _syncing_volume:
		return
	var percent := value * 0.01
	AudioManager.set_input_volume(percent)
