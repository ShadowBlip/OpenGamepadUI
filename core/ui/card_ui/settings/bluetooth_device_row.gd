extends PanelContainer
class_name BluetoothDeviceRow

## A single device row on the bluetooth settings page: identity on the left,
## one contextual action button (Pair, Connect or Disconnect) and a Forget
## button on the right. Only the buttons take input, so scrolling the list
## by pressing the row body never acts on a device, with touch or gamepad.

## Emitted when one of the row buttons is pressed.
signal action_pressed(action: String, device: BluetoothDevice)

const ICON_DEFAULT := "res://assets/editor-icons/bluetooth.svg"
const ICON_MAP := {
	"input-gaming": "res://assets/ui/icons/gamepad-bold.svg",
	"audio-headphones": "res://assets/ui/icons/headphones.svg",
}

var device: BluetoothDevice: set = _set_device

@onready var icon := $%Icon as TextureRect
@onready var name_label := $%NameLabel as Label
@onready var status_label := $%StatusLabel as Label
@onready var primary_button := $%PrimaryButton as CardButton
@onready var forget_button := $%ForgetButton as CardButton

func _ready() -> void:
	primary_button.pressed.connect(_on_primary_pressed)
	forget_button.pressed.connect(_on_forget_pressed)
	if device:
		_refresh()


func _exit_tree() -> void:
	if device and device.updated.is_connected(_refresh):
		device.updated.disconnect(_refresh)


func _set_device(value: BluetoothDevice) -> void:
	if device == value:
		return
	if device and device.updated.is_connected(_refresh):
		device.updated.disconnect(_refresh)
	device = value
	if device and is_node_ready():
		device.updated.connect(_refresh)
		_refresh()


## Shows operation status text and locks the buttons while it runs
func set_busy(status: String) -> void:
	primary_button.disabled = true
	forget_button.disabled = true
	status_label.text = status


## Restores the buttons and shows the result of a finished operation
func show_result(text: String) -> void:
	primary_button.disabled = false
	forget_button.disabled = false
	status_label.text = text + " · " + _status_text()


func _on_primary_pressed() -> void:
	if not device:
		return
	if not device.paired:
		action_pressed.emit("pair", device)
	elif device.connected:
		action_pressed.emit("disconnect", device)
	else:
		action_pressed.emit("connect", device)


func _on_forget_pressed() -> void:
	if device and device.paired:
		action_pressed.emit("forget", device)


# Rebuilds labels and button state from the device
func _refresh(_unused = null) -> void:
	if not device:
		return
	primary_button.disabled = false
	forget_button.disabled = false
	name_label.text = device.name
	status_label.text = _status_text()
	icon.texture = load(ICON_MAP.get(device.icon, ICON_DEFAULT))
	if not device.paired:
		primary_button.text = "Pair"
	else:
		primary_button.text = "Disconnect" if device.connected else "Connect"
	forget_button.visible = device.paired


func _status_text() -> String:
	var parts := []
	parts.append("Paired" if device.paired else "Not paired")
	if device.connected:
		parts.append("Connected")
	parts.append(device.address)
	return " · ".join(parts)
