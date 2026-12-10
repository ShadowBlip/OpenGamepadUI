@tool
extends Effect
class_name GrowerEffect

## Grow the given target's custom minimum size to the size of the given content
##
## Optionally an inside panel and separator can be specified to make them visible
## when the parent fully grows.

signal shrink_finished

@export_category("Targets")
## The target node to grow. This will animate the minimum custom size of this node
## to be the size of the content container.
@export var target: Control = get_parent()
## Content that the target node will grow to match the size.
@export var content_container: Control
## Optional inside panel to toggle visibility after growing.
@export var inside_panel: Control
## Optional separator to toggle visibility after growing.
@export var separator: Control
@export_category("Animation")
## The speed of the grow animation in seconds.
@export var grow_speed := 0.2

var tween: Tween
var shrink_signal: String
var base_height := 0.0
var settled := true


func _ready() -> void:
	notify_property_list_changed()
	# Do nothing if running in the editor
	if Engine.is_editor_hint():
		return
	if shrink_signal != "":
		get_parent().connect(shrink_signal, _on_shrink_signal)


func _on_signal() -> void:
	grow()


func _on_shrink_signal():
	shrink()


func grow() -> void:
	settled = false
	if tween:
		tween.kill()
	tween = get_tree().create_tween()
	
	var content_size := 0
	if content_container:
		content_size = content_container.size.y

	var target_size := target.size.y + content_size
	base_height = target.size.y
	content_container.visible = false
	tween.tween_property(target, "custom_minimum_size", Vector2(0, target_size), grow_speed)
	if inside_panel:
		tween.tween_property(inside_panel, "visible", true, 0)
	if content_container:
		tween.tween_property(content_container, "visible", true, 0)
	if separator:
		tween.tween_property(separator, "visible", true, 0)
	if inside_panel:
		tween.tween_property(inside_panel, "modulate", Color(1, 1, 1, 1), 0.1)
	if content_container:
		tween.tween_property(content_container, "modulate", Color(1, 1, 1, 1), grow_speed)
	
	var on_finished := func():
		# The tween invalidates itself when done, after which is_finished()
		# reports false, so completion is tracked here instead of by polling
		# the tween.
		settled = true
		effect_finished.emit()
	tween.tween_callback(on_finished)


func shrink() -> void:
	settled = false
	if tween:
		tween.kill()
	tween = get_tree().create_tween()
	tween.tween_property(content_container, "modulate", Color(1, 1, 1, 0), grow_speed)
	if inside_panel:
		tween.tween_property(inside_panel, "modulate", Color(1, 1, 1, 0), 0.1)
	if separator:
		tween.tween_property(separator, "visible", false, 0)
	if inside_panel:
		tween.tween_property(inside_panel, "visible", false, 0)
	if content_container:
		tween.tween_property(content_container, "visible", false, 0)
	tween.tween_property(target, "custom_minimum_size", Vector2(0, 0), grow_speed)
	var on_finished := func():
		base_height = 0
		settled = true
		shrink_finished.emit()
	tween.tween_callback(on_finished)


# Keeps the target's height matched to the content while grown, so the card
# shrinks or grows when rows inside the content change visibility. The height
# is re-checked every frame instead of on a container signal because nested
# containers deep in the content do not always re-sort their ancestors, and
# the minimum size of the content only depends on the content itself, so an
# unchanged check here can never loop with the layout.
func _process(_delta: float) -> void:
	if base_height <= 0 or not content_container or not content_container.visible:
		return
	if not settled:
		return

	var wanted := base_height + content_container.get_combined_minimum_size().y
	if not is_equal_approx(target.custom_minimum_size.y, wanted):
		target.custom_minimum_size.y = wanted


## Recursively calculates the total height of all children for the given node
func _calculate_size(control: Control) -> int:
	var size := 0
	for child in control.get_children():
		if not child is Control:
			continue
		size += _calculate_size(child)

	if not control is Container:
		print("Adding node size for ", control.name, ": ", control.size.y)
		size += control.size.y

	return size


# Customize editor properties that we expose. Here we dynamically look up
# the parent node's signals so we can display them in a list.
func _get_property_list():
	# By default, `on_signal` is not visible in the editor.
	var property_usage := PROPERTY_USAGE_NO_EDITOR

	var parent_signals := []
	if get_parent() != null:
		property_usage = PROPERTY_USAGE_DEFAULT
		for sig in get_parent().get_signal_list():
			parent_signals.push_back(sig["name"])

	var properties := []
	properties.append(
			{
				"name": "on_signal",
				"type": TYPE_STRING,
				"usage": property_usage,  # See above assignment.
				"hint": PROPERTY_HINT_ENUM,
				"hint_string": ",".join(parent_signals)
			}
	)
	properties.append(
			{
				"name": "shrink_signal",
				"type": TYPE_STRING,
				"usage": property_usage,  # See above assignment.
				"hint": PROPERTY_HINT_ENUM,
				"hint_string": ",".join(parent_signals)
			}
	)

	return properties


func _get_configuration_warnings() -> PackedStringArray:
	var warnings := PackedStringArray()
	if not target:
		warnings.append("Target node to grow must be selected")
	if not content_container:
		warnings.append("Content container must be selected to determine size to grow to!")
		
	return warnings
