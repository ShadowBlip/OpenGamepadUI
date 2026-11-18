extends LineEdit
class_name SearchBar

signal search_submitted(text: String)

var state_machine := load("res://assets/state/state_machines/menu_state_machine.tres") as StateMachine
var library_state := load("res://assets/state/states/library.tres") as State

var keyboard_context := KeyboardContext.new(KeyboardContext.TYPE.GODOT, self)
@export var keyboard: KeyboardInstance = preload("res://core/global/keyboard_instance.tres")



# Called when the node enters the scene tree for the first time.
func _ready() -> void:
	text_changed.connect(_on_text_changed)


func _on_text_changed(new_text: String) -> void:
	if state_machine.current_state() != library_state:
		state_machine.push_state(library_state)
		grab_focus.call_deferred()
	search_submitted.emit(text)


# Handle GUI input to request opening the on-screen keyboard.
func _gui_input(event: InputEvent) -> void:
	# A click is explicit intent to type, so mouse and touch open the
	# keyboard even before the bar holds focus (touch taps arrive emulated
	# as mouse button events). The event is not consumed, so the line edit
	# still places the caret at the click position.
	if event is InputEventMouseButton \
			and event.pressed \
			and event.button_index == MOUSE_BUTTON_LEFT:
		_open_keyboard()
		return
	if not has_focus():
		return
	if not event.is_action_released("ogui_south"):
		return

	_open_keyboard()


# Enters the state this bar lives in and opens the virtual keyboard.
func _open_keyboard() -> void:
	if state_machine.current_state() != library_state:
		state_machine.push_state(library_state)
	keyboard.open(keyboard_context)
