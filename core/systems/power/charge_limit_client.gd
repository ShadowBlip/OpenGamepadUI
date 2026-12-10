@icon("res://assets/editor-icons/material-symbols--battery-profile-sharp.svg")
extends RefCounted
class_name ChargeLimitClient

## Reads the standard Linux battery charge limit interfaces and applies
## changes through an external helper command.
##
## Support is detected purely by the presence of the kernel's standard
## power-supply attributes, so every device whose kernel driver implements
## them works with no device specific code:
##   - [code]charge_control_end_threshold[/code]: charge to a percentage.
##     Exposed as [method Mode.THRESHOLD].
##   - [code]charge_types[/code] offering [code]Long_Life[/code]: firmware
##     battery care mode, which stops near 80%. Exposed as
##     [method Mode.PROTECTION].
## When the files are missing the feature is simply not available.
##
## Writing is delegated to [constant HELPER_COMMAND], which is looked up in
## PATH and receives the percentage as its only argument, so any
## implementation can be swapped in without changing the launcher. The
## command must exit 0 on success; on failure its exit status and stderr
## are shown to the user.

## Helper command that applies the charge limit, looked up in PATH
const HELPER_COMMAND := "ogui-battery-health"

const FULL_CHARGE := 100

## Which standard interface this machine exposes
enum Mode {
	NONE,
	THRESHOLD,
	PROTECTION,
}

## Root of the power supply class; swap in a fake tree for tests
var sysfs_root := "/sys/class/power_supply"
## The interface detected on this machine, one of [enum Mode]
var mode: int = Mode.NONE

var _batteries: PackedStringArray = PackedStringArray()
var logger := Log.get_logger("ChargeLimit")


## Scans the power supply class and updates [member mode].
## Returns the detected mode.
func detect() -> int:
	mode = Mode.NONE
	_batteries.clear()
	var dir := DirAccess.open(sysfs_root)
	if dir == null:
		return mode
	var names: Array = dir.get_directories()
	names.sort()
	for name: String in names:
		if name.begins_with("BAT"):
			_batteries.append(name)
	for bat: String in _batteries:
		if _exists(bat, "charge_control_end_threshold"):
			mode = Mode.THRESHOLD
			return mode
	# Fall back to the firmware care mode; it may take a couple of reads
	# before the embedded controller answers, so a failing read with the
	# file present still counts as support
	var care := false
	for bat: String in _batteries:
		if not _exists(bat, "charge_types"):
			continue
		var types := _read(bat, "charge_types")
		if types.contains("Long_Life") or types == "":
			care = true
	if care:
		mode = Mode.PROTECTION
	return mode


## Reads which charge mode the firmware reports as active in protection
## mode. Returns 1 for battery care, 0 for full charging and -1 when the
## battery will not say (embedded controller still busy).
func get_protection() -> int:
	for bat: String in _batteries:
		if not _exists(bat, "charge_types"):
			continue
		var types := _read(bat, "charge_types")
		if types == "":
			return -1
		# The kernel marks the selected type in square brackets
		return 1 if types.contains("[Long_Life]") else 0
	return -1


## Reads the configured end threshold, or -1 when unknown.
func get_end_threshold() -> int:
	for bat: String in _batteries:
		if not _exists(bat, "charge_control_end_threshold"):
			continue
		var value := _read(bat, "charge_control_end_threshold")
		if value.is_valid_int():
			return value.to_int()
	return -1


## Runs the helper command to charge up to [param percent]. Returns a
## dictionary with [code]status[/code]: 0 when the command applied the
## limit, a positive exit status when it refused, or a negative value when
## it could not be run at all; and [code]stderr[/code]: everything the
## command wrote to stderr.
func apply(percent: int) -> Dictionary:
	var output: Array = []
	var status := OS.execute(HELPER_COMMAND, [str(clampi(percent, 1, FULL_CHARGE))], output, true)
	if status < 0:
		logger.warn("Could not run %s: %s" % [HELPER_COMMAND, error_string(status)])
	return {"status": status, "stderr": "\n".join(output)}


func _exists(bat: String, attr: String) -> bool:
	return FileAccess.file_exists(sysfs_root.path_join(bat).path_join(attr))


func _read(bat: String, attr: String) -> String:
	# Embedded controllers can momentarily reject reads, right after a write
	# for example, so give the battery a few short chances
	for attempt in 3:
		var file := FileAccess.open(sysfs_root.path_join(bat).path_join(attr), FileAccess.READ)
		if file != null:
			var text := file.get_as_text().strip_edges()
			if file.get_error() == OK and text != "":
				return text
		if attempt < 2:
			OS.delay_msec(60)
	return ""
