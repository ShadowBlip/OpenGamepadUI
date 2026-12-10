# BatteryChargeMenu

**Inherits:** [Node](https://docs.godotengine.org/en/stable/classes/class_node.html)

Adds battery charge limiting to the settings power section.
## Description

Works on any handheld through the kernel's standard charge control interfaces (see [ChargeLimitClient](../ChargeLimitClient)): the choice is between charging to 100% and stopping at 80%, shown as a firmware battery care dropdown where the machine offers Long Life mode or as a plain limit where it exposes charge thresholds. The controls hide themselves on machines with neither. Changing the choice runs the external [code](https://docs.godotengine.org/en/stable/classes/class_code.html)ogui-battery-health[/code](https://docs.godotengine.org/en/stable/classes/class_/code.html) command and shows a red error underneath when it fails. The choice is stored in OGUI settings and re-applied on boot.
## Properties

| Type | Name | Default |
| ---- | ---- | ------- |
| [SettingsManager](../SettingsManager) | [settings_manager](./#settings_manager) | <unknown> |
| [Label](https://docs.godotengine.org/en/stable/classes/class_label.html) | [status_label](./#status_label) | <unknown> |
| [Dropdown](../Dropdown) | [limit_dropdown](./#limit_dropdown) | <unknown> |
| [Label](https://docs.godotengine.org/en/stable/classes/class_label.html) | [error_label](./#error_label) | <unknown> |



------------------

## Property Descriptions

### `settings_manager`


[SettingsManager](../SettingsManager) settings_manager


!!! note
    There is currently no description for this property. Please help us by contributing one!

### `status_label`


[Label](https://docs.godotengine.org/en/stable/classes/class_label.html) status_label


!!! note
    There is currently no description for this property. Please help us by contributing one!

### `limit_dropdown`


[Dropdown](../Dropdown) limit_dropdown


!!! note
    There is currently no description for this property. Please help us by contributing one!

### `error_label`


[Label](https://docs.godotengine.org/en/stable/classes/class_label.html) error_label


!!! note
    There is currently no description for this property. Please help us by contributing one!


