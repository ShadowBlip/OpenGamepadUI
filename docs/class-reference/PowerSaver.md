# PowerSaver

**Inherits:** [Node](https://docs.godotengine.org/en/stable/classes/class_node.html)

Monitors user activity and dims the screen, locks the device, or suspends it after periods of inactivity.
## Description

Timeouts are configured in the "power" section of the settings and can be pushed at runtime with [method apply_settings](https://docs.godotengine.org/en/stable/classes/class_method apply_settings.html). A timeout of 0 minutes disables that action. The gamescope input counters keep gamepad, keyboard and mouse input inside a running game counting as activity.
## Properties

| Type | Name | Default |
| ---- | ---- | ------- |
| [DisplayManager](../DisplayManager) | [display](./#display) | <unknown> |
| [SettingsManager](../SettingsManager) | [settings](./#settings) | <unknown> |
| [UPowerInstance](../UPowerInstance) | [power_manager](./#power_manager) | <unknown> |
| [GamescopeInstance](../GamescopeInstance) | [gamescope](./#gamescope) | <unknown> |
| [int](https://docs.godotengine.org/en/stable/classes/class_int.html) | [dim_after_inactivity_mins](./#dim_after_inactivity_mins) | 5 |
| [int](https://docs.godotengine.org/en/stable/classes/class_int.html) | [dim_percent](./#dim_percent) | 10 |
| [bool](https://docs.godotengine.org/en/stable/classes/class_bool.html) | [dim_when_charging](./#dim_when_charging) | true |
| [int](https://docs.godotengine.org/en/stable/classes/class_int.html) | [suspend_after_inactivity_mins](./#suspend_after_inactivity_mins) | 20 |
| [bool](https://docs.godotengine.org/en/stable/classes/class_bool.html) | [suspend_when_charging](./#suspend_when_charging) | false |
| [int](https://docs.godotengine.org/en/stable/classes/class_int.html) | [lock_after_inactivity_mins](./#lock_after_inactivity_mins) | 5 |
| [Timer](https://docs.godotengine.org/en/stable/classes/class_timer.html) | [dim_timer](./#dim_timer) | <unknown> |
| [Timer](https://docs.godotengine.org/en/stable/classes/class_timer.html) | [suspend_timer](./#suspend_timer) | <unknown> |
| [Timer](https://docs.godotengine.org/en/stable/classes/class_timer.html) | [gamescope_timer](./#gamescope_timer) | <unknown> |
| [Timer](https://docs.godotengine.org/en/stable/classes/class_timer.html) | [lock_timer](./#lock_timer) | <unknown> |
| [bool](https://docs.godotengine.org/en/stable/classes/class_bool.html) | [dimmed](./#dimmed) | false |
| [Dictionary](https://docs.godotengine.org/en/stable/classes/class_dictionary.html) | [prev_brightness](./#prev_brightness) | {} |
| [bool](https://docs.godotengine.org/en/stable/classes/class_bool.html) | [supports_brightness](./#supports_brightness) | <unknown> |
| [bool](https://docs.godotengine.org/en/stable/classes/class_bool.html) | [has_battery](./#has_battery) | false |
| [UPowerDevice](../UPowerDevice) | [display_device](./#display_device) | <unknown> |
| [Dictionary[int, int]](https://docs.godotengine.org/en/stable/classes/class_dictionary.html) | [gamescope_input_counters](./#gamescope_input_counters) | {} |
| [CustomLogger](../CustomLogger) | [logger](./#logger) | <unknown> |

## Methods

| Returns | Signature |
| ------- | --------- |
| void | [apply_settings](./#apply_settings)() |


------------------

## Property Descriptions

### `display`


[DisplayManager](../DisplayManager) display


!!! note
    There is currently no description for this property. Please help us by contributing one!

### `settings`


[SettingsManager](../SettingsManager) settings


!!! note
    There is currently no description for this property. Please help us by contributing one!

### `power_manager`


[UPowerInstance](../UPowerInstance) power_manager


!!! note
    There is currently no description for this property. Please help us by contributing one!

### `gamescope`


[GamescopeInstance](../GamescopeInstance) gamescope


!!! note
    There is currently no description for this property. Please help us by contributing one!

### `dim_after_inactivity_mins`


[int](https://docs.godotengine.org/en/stable/classes/class_int.html) dim_after_inactivity_mins = <span style="color: red;">5</span>


!!! note
    There is currently no description for this property. Please help us by contributing one!

### `dim_percent`


[int](https://docs.godotengine.org/en/stable/classes/class_int.html) dim_percent = <span style="color: red;">10</span>


!!! note
    There is currently no description for this property. Please help us by contributing one!

### `dim_when_charging`


[bool](https://docs.godotengine.org/en/stable/classes/class_bool.html) dim_when_charging = <span style="color: red;">true</span>


!!! note
    There is currently no description for this property. Please help us by contributing one!

### `suspend_after_inactivity_mins`


[int](https://docs.godotengine.org/en/stable/classes/class_int.html) suspend_after_inactivity_mins = <span style="color: red;">20</span>


!!! note
    There is currently no description for this property. Please help us by contributing one!

### `suspend_when_charging`


[bool](https://docs.godotengine.org/en/stable/classes/class_bool.html) suspend_when_charging = <span style="color: red;">false</span>


!!! note
    There is currently no description for this property. Please help us by contributing one!

### `lock_after_inactivity_mins`


[int](https://docs.godotengine.org/en/stable/classes/class_int.html) lock_after_inactivity_mins = <span style="color: red;">5</span>


!!! note
    There is currently no description for this property. Please help us by contributing one!

### `dim_timer`


[Timer](https://docs.godotengine.org/en/stable/classes/class_timer.html) dim_timer


!!! note
    There is currently no description for this property. Please help us by contributing one!

### `suspend_timer`


[Timer](https://docs.godotengine.org/en/stable/classes/class_timer.html) suspend_timer


!!! note
    There is currently no description for this property. Please help us by contributing one!

### `gamescope_timer`


[Timer](https://docs.godotengine.org/en/stable/classes/class_timer.html) gamescope_timer


!!! note
    There is currently no description for this property. Please help us by contributing one!

### `lock_timer`


[Timer](https://docs.godotengine.org/en/stable/classes/class_timer.html) lock_timer


!!! note
    There is currently no description for this property. Please help us by contributing one!

### `dimmed`


[bool](https://docs.godotengine.org/en/stable/classes/class_bool.html) dimmed = <span style="color: red;">false</span>


!!! note
    There is currently no description for this property. Please help us by contributing one!

### `prev_brightness`


[Dictionary](https://docs.godotengine.org/en/stable/classes/class_dictionary.html) prev_brightness = <span style="color: red;">{}</span>


!!! note
    There is currently no description for this property. Please help us by contributing one!

### `supports_brightness`


[bool](https://docs.godotengine.org/en/stable/classes/class_bool.html) supports_brightness


!!! note
    There is currently no description for this property. Please help us by contributing one!

### `has_battery`


[bool](https://docs.godotengine.org/en/stable/classes/class_bool.html) has_battery = <span style="color: red;">false</span>


!!! note
    There is currently no description for this property. Please help us by contributing one!

### `display_device`


[UPowerDevice](../UPowerDevice) display_device


!!! note
    There is currently no description for this property. Please help us by contributing one!

### `gamescope_input_counters`


[Dictionary[int, int]](https://docs.godotengine.org/en/stable/classes/class_dictionary.html) gamescope_input_counters = <span style="color: red;">{}</span>


!!! note
    There is currently no description for this property. Please help us by contributing one!

### `logger`


[CustomLogger](../CustomLogger) logger


!!! note
    There is currently no description for this property. Please help us by contributing one!




------------------

## Method Descriptions

### `apply_settings()`


void **apply_settings**()


Reloads the power settings and re-arms the inactivity timers. Call this after changing any value in the "power" settings section.
