extends PanelContainer
class_name WifiNetworkRow

## A single wireless network row on the network settings page: signal
## strength and SSID on the left, security and speed as status text below,
## and action buttons on the right: Connect (Disconnect when active) and
## Forget for saved networks. Only the buttons take input, so scrolling the
## list by pressing the row body never acts on a network.

## Emitted when a row button is pressed. Action is one of connect,
## disconnect, or forget.
signal action_pressed(action: String, ssid: String)

var ssid := ""
var connected := false

@onready var icon := $%Icon as TextureRect
@onready var name_label := $%NameLabel as Label
@onready var status_label := $%StatusLabel as Label
@onready var primary_button := $%PrimaryButton as CardButton
@onready var forget_button := $%ForgetButton as CardButton


func _ready() -> void:
	primary_button.pressed.connect(_on_primary_pressed)
	forget_button.pressed.connect(_on_forget_pressed)


## Updates the row from an access point. connected marks the active network,
## saved shows the Forget button for networks with a stored profile.
func set_network(ap: NetworkAccessPoint, is_connected: bool, saved: bool) -> void:
	ssid = ap.ssid
	connected = is_connected
	primary_button.disabled = false
	forget_button.disabled = false
	name_label.text = ap.ssid
	var parts := []
	parts.append("Secured" if ap.flags > ap.NM_802_11_AP_SEC_NONE else "Open")
	var bitrate := int(round(ap.max_bitrate / 1024.0))
	parts.append(str(bitrate) + " Mb/s")
	if connected:
		parts.append("Connected")
	status_label.text = " · ".join(parts)
	icon.texture = NetworkManager.get_strength_texture(ap.strength)
	primary_button.text = "Disconnect" if connected else "Connect"
	forget_button.visible = saved


## Shows operation status text and locks the buttons while it runs
func set_busy(text: String) -> void:
	primary_button.disabled = true
	forget_button.disabled = true
	status_label.text = text


## Restores the buttons and shows the result of a finished operation
func show_result(text: String) -> void:
	primary_button.disabled = false
	forget_button.disabled = false
	status_label.text = text


func _on_primary_pressed() -> void:
	if ssid == "":
		return
	if connected:
		action_pressed.emit("disconnect", ssid)
	else:
		action_pressed.emit("connect", ssid)


func _on_forget_pressed() -> void:
	if ssid != "":
		action_pressed.emit("forget", ssid)
