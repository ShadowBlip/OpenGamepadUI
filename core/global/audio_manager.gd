extends Resource
class_name AudioManager

## Manage system volume and audio devices
## 
## The AudioManager is responsible for managing the system volume and audio
## devices if the host supports it.

signal volume_changed(value: float)
signal volume_mute_toggled()

## Types of volume changes that are supported
enum VOLUME {
	ABSOLUTE,
	RELATIVE,
}

## Limit the maximum volume to 200%
const volume_limit := "2.0"

## Current volume
var current_volume := await _get_current_volume()
var _muted := false
var _output_devices := PackedStringArray()
var _current_output := ""


func _init() -> void:
	current_volume = await _get_current_volume()
	_output_devices = await _get_devices("Audio/Sink")


## Returns true if the system has audio controls we support
func supports_audio() -> bool:
	var code := OS.execute("which", ["wpctl"])
	return code == 0


## Sets the current audio device volume based on the given value. The volume
## value should be in the form of a percent where 1.0 equals 100%. The type
## can be either absolute (default) or relative volume values.[br][br]
##     [codeblock]
##     const AudioManager := preload("res://core/global/audio_manager.tres")
##     ...
##     AudioManager.set_volume(1.0) # Set volume to 100%
##     AudioManager.set_volume(-0.06, AudioManager.TYPE.RELATIVE) # Decrease volume by 6%
##     [/codeblock]
func set_volume(value: float, type: VOLUME = VOLUME.ABSOLUTE) -> int:
	var is_negative := false
	if value < 0:
		is_negative = true
		value = abs(value)
		
	# Clamp the value to min and max values
	value = minf(volume_limit.to_float(), value)
	value = maxf(0, value)
	if is_negative:
		value *= -1
	
	# Set the volume immediately and async control the system volume
	var last_volume := current_volume
	if type == VOLUME.ABSOLUTE:
		current_volume = value
	else:
		current_volume += value
	if last_volume != current_volume:
		volume_changed.emit(current_volume)

	# Build the wireplumber arguments
	var suffix := "%"
	if type == VOLUME.RELATIVE:
		if value < 0:
			suffix = "%-"
			value = abs(value)
		else:
			suffix = "%+"
		
	var percent := value * 100
	var args: Array[String] = ["set-volume", "--limit", volume_limit, "@DEFAULT_AUDIO_SINK@", str(percent) + suffix]
	var cmd := Command.create("wpctl", args)
	cmd.timeout = 5.0
	cmd.execute()
	var code := await cmd.finished as int
	
	return code


## Toggles mute on the current audio device
func toggle_mute() -> int:
	_muted = !_muted
	volume_mute_toggled.emit()
	var cmd := Command.create("wpctl", ["set-mute", "@DEFAULT_AUDIO_SINK@", "toggle"])
	cmd.timeout = 5.0
	cmd.execute()
	var code := await cmd.finished as int
	return code


## Sets the current output device to the given device
func set_output_device(device: String) -> int:
	return await _set_default_device(device, "Audio/Sink")


## Sets the current input device to the given device
func set_input_device(device: String) -> int:
	return await _set_default_device(device, "Audio/Source")


# Makes the device with the given description the wireplumber default
func _set_default_device(device: String, media_class: String) -> int:
	var ids := PackedStringArray()
	var devices := PackedStringArray()
	for id in await _get_wpctl_object_ids():
		var lines := await _wpctl_inspect(id)
		var node_name: String
		var matches_class := false
		for line in lines:
			if line.contains("node.description"):
				node_name = line.split('"', false)[-1]
			elif line.contains("media.class"):
				# Exact match: internal nodes (e.g. "Audio/Source/Internal")
				# cannot become the default and would silently fail here.
				matches_class = line.split('"', false)[-1] == media_class
		if matches_class and node_name != "":
			devices.append(node_name)
			ids.append(id)

	if not device in devices:
		return -1
	var i := devices.find(device)
	var device_id := ids[i]

	var cmd := Command.create("wpctl", ["set-default", device_id])
	cmd.timeout = 5.0
	cmd.execute()

	return await cmd.finished as int


## Returns the currently set output device
func get_current_output_device() -> String:
	return await _get_current_device_description("@DEFAULT_AUDIO_SINK@")


## Returns the currently set input device
func get_current_input_device() -> String:
	return await _get_current_device_description("@DEFAULT_AUDIO_SOURCE@")


# Returns the node description of the given wireplumber target
func _get_current_device_description(target: String) -> String:
	var lines := await _wpctl_inspect(target)
	for line in lines:
		if line.contains("node.description"):
			return line.split('"', false)[-1]
	return ""


## Returns the current volume as a percentage. E.g. 0.52 is 52%
func get_current_volume() -> float:
	return current_volume


## Fetch the volume for the current output device
func _get_current_volume() -> float:
	return await _get_volume_for("@DEFAULT_AUDIO_SINK@")


# Fetch the volume for the given wireplumber target
func _get_volume_for(target: String) -> float:
	var cmd := Command.create("wpctl", ["get-volume", target])
	cmd.timeout = 5.0
	cmd.execute()
	var code := await cmd.finished as int
	if code != OK:
		return -1
	return _parse_volume(cmd.stdout)


# Parses the value out of wpctl's "Volume: 0.52" output
func _parse_volume(text: String) -> float:
	var parts := text.split(" ")
	if parts.size() < 2:
		return -1
	var vol_text := parts[1].strip_edges()
	if not vol_text.is_valid_float():
		return -1
	return vol_text.to_float()


## Fetch the volume for the current input device
func get_current_input_volume() -> float:
	return await _get_volume_for("@DEFAULT_AUDIO_SOURCE@")


## Sets the microphone volume. The value should be in the form of a percent
## where 1.0 equals 100%.
func set_input_volume(value: float) -> int:
	value = minf(volume_limit.to_float(), value)
	value = maxf(0, value)
	var percent := value * 100
	var cmd := Command.create("wpctl", ["set-volume", "--limit", volume_limit, "@DEFAULT_AUDIO_SOURCE@", str(percent) + "%"])
	cmd.timeout = 5.0
	cmd.execute()
	return await cmd.finished as int


## Returns the raw wpctl status text, for cheap device-change detection
func get_status() -> String:
	var cmd := Command.create("wpctl", ["status"])
	cmd.timeout = 5.0
	cmd.execute()
	var code := await cmd.finished as int
	if code != OK:
		return ""
	return cmd.stdout


## Returns a list of audio output devices
func get_output_devices() -> PackedStringArray:
	return await _get_devices("Audio/Sink")


## Returns a list of audio input devices
func get_input_devices() -> PackedStringArray:
	return await _get_devices("Audio/Source")


# Returns the descriptions of all nodes with the given media class
func _get_devices(media_class: String) -> PackedStringArray:
	var devices := PackedStringArray()
	var unavailable := await _get_unavailable_node_names(media_class)
	for id in await _get_wpctl_object_ids():
		var lines := await _wpctl_inspect(id)
		var node_name: String
		var technical_name := ""
		var matches_class := false
		for line in lines:
			if line.contains("node.description"):
				node_name = line.split('"', false)[-1]
			elif line.contains("node.name"):
				technical_name = line.split('"', false)[-1]
			elif line.contains("media.class"):
				# Exact match: classes such as "Audio/Source/Internal" are
				# implementation nodes that cannot become the default.
				matches_class = line.split('"', false)[-1] == media_class
		if matches_class and node_name != "" and not node_name.contains("Monitor"):
			# Ports that are hard-unavailable (e.g. a jack input with nothing
			# plugged in) cannot become the default either; hide them so the
			# list only offers devices that can actually be chosen.
			if unavailable.has(technical_name):
				continue
			if not devices.has(node_name):
				devices.append(node_name)

	return devices


# Returns a dictionary of node names whose ports are all reported as not
# available, keyed for quick lookup. Uses pactl, which exposes port
# availability; if pactl is not installed nothing is filtered.
func _get_unavailable_node_names(media_class: String) -> Dictionary:
	var unavailable := {}
	if OS.execute("which", ["pactl"]) != 0:
		return unavailable

	var kind := "sources" if media_class == "Audio/Source" else "sinks"
	var cmd := Command.create("pactl", ["list", kind])
	cmd.timeout = 5.0
	cmd.execute()
	var code := await cmd.finished as int
	if code != OK:
		return unavailable

	var current := ""
	var has_ports := false
	var any_available := false
	for line in cmd.stdout.split("\n"):
		var stripped := line.strip_edges()
		if stripped.begins_with("Name: "):
			if has_ports and not any_available:
				unavailable[current] = true
			current = stripped.substr(6).strip_edges()
			has_ports = false
			any_available = false
		elif stripped.contains("availability"):
			has_ports = true
			if not stripped.contains("not available"):
				# "available" or "availability unknown": treat as usable
				any_available = true
	if has_ports and not any_available:
		unavailable[current] = true

	return unavailable


# Inspects the given wirepipe object
func _wpctl_inspect(id: String) -> PackedStringArray:
	var cmd := Command.create("wpctl", ["inspect", id])
	cmd.timeout = 5.0
	cmd.execute()
	var code := await cmd.finished as int
	if code != OK:
		return PackedStringArray()
	return cmd.stdout.split("\n")


# Returns an array of discovered Wirepipe object IDs
func _get_wpctl_object_ids() -> PackedStringArray:
	var ids := PackedStringArray()

	var text := await get_status()
	if text == "":
		return ids

	var regex := RegEx.new()
	regex.compile("  [0-9]+\\.")
	for line in text.split("\n"):
		var result := regex.search(line)
		if not result:
			continue
		var id_text := result.get_string()
		ids.append(id_text.strip_edges().replace(".", ""))

	return ids
