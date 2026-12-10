# WifiNetworkRow

**Inherits:** [PanelContainer](https://docs.godotengine.org/en/stable/classes/class_panelcontainer.html)

A single wireless network row on the network settings page: signal strength and SSID on the left, security and speed as status text below, and action buttons on the right: Connect (Disconnect when active) and Forget for saved networks. Only the buttons take input, so scrolling the list by pressing the row body never acts on a network.
## Properties

| Type | Name | Default |
| ---- | ---- | ------- |
| [String](https://docs.godotengine.org/en/stable/classes/class_string.html) | [ssid](./#ssid) | "" |
| [bool](https://docs.godotengine.org/en/stable/classes/class_bool.html) | [connected](./#connected) | false |
| [TextureRect](https://docs.godotengine.org/en/stable/classes/class_texturerect.html) | [icon](./#icon) | <unknown> |
| [Label](https://docs.godotengine.org/en/stable/classes/class_label.html) | [name_label](./#name_label) | <unknown> |
| [Label](https://docs.godotengine.org/en/stable/classes/class_label.html) | [status_label](./#status_label) | <unknown> |
| [CardButton](../CardButton) | [primary_button](./#primary_button) | <unknown> |
| [CardButton](../CardButton) | [forget_button](./#forget_button) | <unknown> |

## Methods

| Returns | Signature |
| ------- | --------- |
| void | [set_network](./#set_network)(ap: [NetworkAccessPoint](../NetworkAccessPoint), is_connected: [bool](https://docs.godotengine.org/en/stable/classes/class_bool.html), saved: [bool](https://docs.godotengine.org/en/stable/classes/class_bool.html)) |
| void | [set_busy](./#set_busy)(text: [String](https://docs.godotengine.org/en/stable/classes/class_string.html)) |
| void | [show_result](./#show_result)(text: [String](https://docs.godotengine.org/en/stable/classes/class_string.html)) |


------------------

## Property Descriptions

### `ssid`


[String](https://docs.godotengine.org/en/stable/classes/class_string.html) ssid = <span style="color: red;">""</span>


!!! note
    There is currently no description for this property. Please help us by contributing one!

### `connected`


[bool](https://docs.godotengine.org/en/stable/classes/class_bool.html) connected = <span style="color: red;">false</span>


!!! note
    There is currently no description for this property. Please help us by contributing one!

### `icon`


[TextureRect](https://docs.godotengine.org/en/stable/classes/class_texturerect.html) icon


!!! note
    There is currently no description for this property. Please help us by contributing one!

### `name_label`


[Label](https://docs.godotengine.org/en/stable/classes/class_label.html) name_label


!!! note
    There is currently no description for this property. Please help us by contributing one!

### `status_label`


[Label](https://docs.godotengine.org/en/stable/classes/class_label.html) status_label


!!! note
    There is currently no description for this property. Please help us by contributing one!

### `primary_button`


[CardButton](../CardButton) primary_button


!!! note
    There is currently no description for this property. Please help us by contributing one!

### `forget_button`


[CardButton](../CardButton) forget_button


!!! note
    There is currently no description for this property. Please help us by contributing one!




------------------

## Method Descriptions

### `set_network()`


void **set_network**(ap: [NetworkAccessPoint](../NetworkAccessPoint), is_connected: [bool](https://docs.godotengine.org/en/stable/classes/class_bool.html), saved: [bool](https://docs.godotengine.org/en/stable/classes/class_bool.html))


Updates the row from an access point. connected marks the active network, saved shows the Forget button for networks with a stored profile.
### `set_busy()`


void **set_busy**(text: [String](https://docs.godotengine.org/en/stable/classes/class_string.html))


Shows operation status text and locks the buttons while it runs
### `show_result()`


void **show_result**(text: [String](https://docs.godotengine.org/en/stable/classes/class_string.html))


Restores the buttons and shows the result of a finished operation
