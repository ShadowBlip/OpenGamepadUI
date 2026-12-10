# BluetoothDeviceRow

**Inherits:** [PanelContainer](https://docs.godotengine.org/en/stable/classes/class_panelcontainer.html)

A single device row on the bluetooth settings page: identity on the left, one contextual action button (Pair, Connect or Disconnect) and a Forget button on the right. Only the buttons take input, so scrolling the list by pressing the row body never acts on a device, with touch or gamepad.
## Properties

| Type | Name | Default |
| ---- | ---- | ------- |
| [BluetoothDevice](../BluetoothDevice) | [device](./#device) |  |
| [TextureRect](https://docs.godotengine.org/en/stable/classes/class_texturerect.html) | [icon](./#icon) | <unknown> |
| [Label](https://docs.godotengine.org/en/stable/classes/class_label.html) | [name_label](./#name_label) | <unknown> |
| [Label](https://docs.godotengine.org/en/stable/classes/class_label.html) | [status_label](./#status_label) | <unknown> |
| [CardButton](../CardButton) | [primary_button](./#primary_button) | <unknown> |
| [CardButton](../CardButton) | [forget_button](./#forget_button) | <unknown> |

## Methods

| Returns | Signature |
| ------- | --------- |
| void | [set_busy](./#set_busy)(status: [String](https://docs.godotengine.org/en/stable/classes/class_string.html)) |
| void | [show_result](./#show_result)(text: [String](https://docs.godotengine.org/en/stable/classes/class_string.html)) |


------------------

## Property Descriptions

### `device`


[BluetoothDevice](../BluetoothDevice) device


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

### `set_busy()`


void **set_busy**(status: [String](https://docs.godotengine.org/en/stable/classes/class_string.html))


Shows operation status text and locks the buttons while it runs
### `show_result()`


void **show_result**(text: [String](https://docs.godotengine.org/en/stable/classes/class_string.html))


Restores the buttons and shows the result of a finished operation
