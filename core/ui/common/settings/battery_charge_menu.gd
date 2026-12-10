@icon("res://assets/editor-icons/material-symbols--battery-profile-sharp.svg")
extends Node
class_name BatteryChargeMenu

## Adds battery charge limiting to the settings power section.
##
## Works on any handheld through the kernel's standard charge control
## interfaces (see [ChargeLimitClient]): the choice is between charging to
## 100% and stopping at 80%, shown as a firmware battery care dropdown where
## the machine offers Long Life mode or as a plain limit where it exposes
## charge thresholds. The controls hide themselves on machines with neither.
## Changing the choice runs the external [code]ogui-battery-health[/code]
## command and shows a red error underneath when it fails. The choice is
## stored in OGUI settings and re-applied on boot.

var settings_manager := load("res://core/global/settings_manager.tres") as SettingsManager

const SETTINGS_SECTION := "battery_charge"

## Percentage charging stops at when the limit is on
const LIMITED_PERCENT := 80

var _client := ChargeLimitClient.new()

# True while values are being restored, so handlers do not write
var _loading := false

@onready var status_label := $%ChargeStatusLabel as Label
@onready var limit_dropdown := $%ChargeLimitDropdown as Dropdown
@onready var error_label := $%ChargeErrorLabel as Label

# All controls this script manages, hidden when unsupported
var _controls: Array[Control] = []


func _ready() -> void:
	_controls = [status_label, limit_dropdown, error_label]

	# No kernel interface here at all, this section has nothing to offer
	if _client.detect() == ChargeLimitClient.Mode.NONE:
		_set_controls_visible(false)
		return

	# The dropdown scene ships with a placeholder item, drop it first
	limit_dropdown.clear()
	limit_dropdown.add_item("Charge to 100%")
	if _client.mode == ChargeLimitClient.Mode.PROTECTION:
		limit_dropdown.add_item("Battery care (~80%)")
	else:
		limit_dropdown.add_item("Charge to 80%")
	limit_dropdown.visible = true
	limit_dropdown.item_selected.connect(_on_limit_selected)

	_load_choice()
	_apply_boot()


func _set_controls_visible(visible: bool) -> void:
	for control in _controls:
		control.visible = visible


## Shows the saved choice, falling back to what the battery reports, and
## 100% when neither is known. A failed read must never block the section,
## the choice is written on boot either way
func _load_choice() -> void:
	_loading = true
	var saved: int = settings_manager.get_value(SETTINGS_SECTION, "percent", -1)
	if saved < 0:
		saved = _hardware_percent()
	limit_dropdown.selected = 1 if saved > 0 and saved < ChargeLimitClient.FULL_CHARGE else 0
	_loading = false
	_show_state()


## What the battery reports doing right now, -1 when unknown
func _hardware_percent() -> int:
	if _client.mode == ChargeLimitClient.Mode.PROTECTION:
		var hardware := _client.get_protection()
		return -1 if hardware < 0 else (LIMITED_PERCENT if hardware == 1 else ChargeLimitClient.FULL_CHARGE)
	return _client.get_end_threshold()


## Pushes the saved choice to the battery when boot found it different
func _apply_boot() -> void:
	var want: int = settings_manager.get_value(SETTINGS_SECTION, "percent", -1)
	if want < 0:
		return
	if _hardware_percent() != want:
		_push(want)


func _on_limit_selected(index: int) -> void:
	if _loading or index < 0:
		return
	_push(LIMITED_PERCENT if index == 1 else ChargeLimitClient.FULL_CHARGE)


## Applies the limit through the helper command and shows the outcome
func _push(percent: int) -> void:
	settings_manager.set_value(SETTINGS_SECTION, "percent", percent)
	var result: Dictionary = _client.apply(percent)
	var status := int(result["status"])
	if status == 0:
		error_label.visible = false
		status_label.text = _status_text(percent)
	elif status < 0:
		_show_write_error(
			"Could not run %s. Install it somewhere in PATH." % ChargeLimitClient.HELPER_COMMAND
		)
	else:
		_show_write_error("command failure with exit status %d. stderr:\n%s" % [status, result["stderr"]])


func _status_text(percent: int) -> String:
	if percent >= ChargeLimitClient.FULL_CHARGE:
		return "Charging to 100%"
	if _client.mode == ChargeLimitClient.Mode.PROTECTION:
		return "Battery care is on, charging stops near 80%"
	return "Charging stops at %d%%" % percent


func _show_state() -> void:
	status_label.visible = true
	error_label.visible = false
	status_label.text = _status_text(
		LIMITED_PERCENT if limit_dropdown.selected == 1 else ChargeLimitClient.FULL_CHARGE
	)


func _show_write_error(message: String) -> void:
	status_label.text = "Last change did not reach the battery"
	error_label.text = message
	error_label.visible = true
