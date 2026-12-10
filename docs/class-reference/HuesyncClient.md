# HuesyncClient

**Inherits:** [Node](https://docs.godotengine.org/en/stable/classes/class_node.html)

Client for the HueSync decky plugin backend.
## Description

HueSync runs as a Decky Loader plugin and controls the controller LEDs of many handhelds. This wrapper speaks to it through DeckyClient using the same positional arguments as the HueSync browser frontend: set_color(mode, r, g, b, r2, g2, b2, init, brightness, speed, brightness_level, zone_colors, zone_enabled, persist).
## Properties

| Type | Name | Default |
| ---- | ---- | ------- |
| [Dictionary](https://docs.godotengine.org/en/stable/classes/class_dictionary.html) | [modes](./#modes) | {} |
| [Dictionary](https://docs.godotengine.org/en/stable/classes/class_dictionary.html) | [device](./#device) | {} |
| [PackedStringArray](https://docs.godotengine.org/en/stable/classes/class_packedstringarray.html) | [hardware_modes](./#hardware_modes) | PackedStringArray() |

## Methods

| Returns | Signature |
| ------- | --------- |
| [bool](https://docs.godotengine.org/en/stable/classes/class_bool.html) | [is_online](./#is_online)() |
| void | [retry](./#retry)() |
| [Dictionary](https://docs.godotengine.org/en/stable/classes/class_dictionary.html) | [get_led_state](./#get_led_state)() |
| void | [refresh_capabilities](./#refresh_capabilities)() |
| [bool](https://docs.godotengine.org/en/stable/classes/class_bool.html) | [set_state](./#set_state)(mode: [String](https://docs.godotengine.org/en/stable/classes/class_string.html), color: [Color](https://docs.godotengine.org/en/stable/classes/class_color.html), speed_index: [int](https://docs.godotengine.org/en/stable/classes/class_int.html), brightness: [int](https://docs.godotengine.org/en/stable/classes/class_int.html)) |


------------------

## Property Descriptions

### `modes`


[Dictionary](https://docs.godotengine.org/en/stable/classes/class_dictionary.html) modes = <span style="color: red;">{}</span>


RGB modes supported by the device, keyed by mode name, each value describing which controls the mode supports (color, speed, brightness)
### `device`


[Dictionary](https://docs.godotengine.org/en/stable/classes/class_dictionary.html) device = <span style="color: red;">{}</span>


Device capabilities (zones, power_led, suspend_mode, device_type)
### `hardware_modes`


[PackedStringArray](https://docs.godotengine.org/en/stable/classes/class_packedstringarray.html) hardware_modes = <span style="color: red;">PackedStringArray()</span>


Modes the controller hardware itself renders, in the plugin's reported order. Empty when the installed HueSync does not report them, which means every mode in [member modes](https://docs.godotengine.org/en/stable/classes/class_member modes.html) is usable



------------------

## Method Descriptions

### `is_online()`


[bool](https://docs.godotengine.org/en/stable/classes/class_bool.html) **is_online**()


!!! note
    There is currently no description for this method. Please help us by contributing one!

### `retry()`


void **retry**()


Retries connecting right away, or reloads the capabilities when the service is already connected
### `get_led_state()`


[Dictionary](https://docs.godotengine.org/en/stable/classes/class_dictionary.html) **get_led_state**()


Reports the last mode/colour the device confirmed writing, as {"mode": String, "color": Array}. Empty when the installed HueSync build cannot report it, which means changes cannot be verified
### `refresh_capabilities()`


void **refresh_capabilities**()


Requests a fresh capabilities read from the backend
### `set_state()`


[bool](https://docs.godotengine.org/en/stable/classes/class_bool.html) **set_state**(mode: [String](https://docs.godotengine.org/en/stable/classes/class_string.html), color: [Color](https://docs.godotengine.org/en/stable/classes/class_color.html), speed_index: [int](https://docs.godotengine.org/en/stable/classes/class_int.html), brightness: [int](https://docs.godotengine.org/en/stable/classes/class_int.html))


Applies a lighting state. Colour and speed are only used by the modes that support them; the backend decides what to do with the rest. Returns whether the backend accepted the change.
