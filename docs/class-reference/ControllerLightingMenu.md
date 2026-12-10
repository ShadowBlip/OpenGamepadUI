# ControllerLightingMenu

**Inherits:** [VBoxContainer](https://docs.godotengine.org/en/stable/classes/class_vboxcontainer.html)

Quick bar card for the controller LED lights, driven by HueSync.
## Description

Talks to the HueSync decky plugin through DeckyClient instead of touching the LEDs directly, so every handheld HueSync supports works without any device specific code. The mode list and which controls apply (colour, speed, brightness) are read from the device's reported capabilities. The chosen state is stored in OGUI settings and re-applied on boot, and the backend also persists it on the device.
## Properties

| Type | Name | Default |
| ---- | ---- | ------- |
| [SettingsManager](../SettingsManager) | [settings_manager](./#settings_manager) | <unknown> |
| [int](https://docs.godotengine.org/en/stable/classes/class_int.html) | [custom_index](./#custom_index) | <unknown> |
| [HuesyncClient](../HuesyncClient) | [huesync](./#huesync) | <unknown> |
| [FocusGroup](../FocusGroup) | [focus_group](./#focus_group) | <unknown> |
| [Label](https://docs.godotengine.org/en/stable/classes/class_label.html) | [status_label](./#status_label) | <unknown> |
| [CardButton](../CardButton) | [refresh_button](./#refresh_button) | <unknown> |
| [Dropdown](../Dropdown) | [effect_dropdown](./#effect_dropdown) | <unknown> |
| [Dropdown](../Dropdown) | [colour_dropdown](./#colour_dropdown) | <unknown> |
| [ColorRect](https://docs.godotengine.org/en/stable/classes/class_colorrect.html) | [color_preview](./#color_preview) | <unknown> |
| [ValueSlider](../ValueSlider) | [red_slider](./#red_slider) | <unknown> |
| [ValueSlider](../ValueSlider) | [green_slider](./#green_slider) | <unknown> |
| [ValueSlider](../ValueSlider) | [blue_slider](./#blue_slider) | <unknown> |
| [ValueSlider](../ValueSlider) | [speed_slider](./#speed_slider) | <unknown> |
| [ValueSlider](../ValueSlider) | [brightness_slider](./#brightness_slider) | <unknown> |
| [Timer](https://docs.godotengine.org/en/stable/classes/class_timer.html) | [apply_timer](./#apply_timer) | <unknown> |
| [Timer](https://docs.godotengine.org/en/stable/classes/class_timer.html) | [offline_timer](./#offline_timer) | <unknown> |



------------------

## Property Descriptions

### `settings_manager`


[SettingsManager](../SettingsManager) settings_manager


!!! note
    There is currently no description for this property. Please help us by contributing one!

### `custom_index`


[int](https://docs.godotengine.org/en/stable/classes/class_int.html) custom_index


!!! note
    There is currently no description for this property. Please help us by contributing one!

### `huesync`


[HuesyncClient](../HuesyncClient) huesync


!!! note
    There is currently no description for this property. Please help us by contributing one!

### `focus_group`


[FocusGroup](../FocusGroup) focus_group


!!! note
    There is currently no description for this property. Please help us by contributing one!

### `status_label`


[Label](https://docs.godotengine.org/en/stable/classes/class_label.html) status_label


!!! note
    There is currently no description for this property. Please help us by contributing one!

### `refresh_button`


[CardButton](../CardButton) refresh_button


!!! note
    There is currently no description for this property. Please help us by contributing one!

### `effect_dropdown`


[Dropdown](../Dropdown) effect_dropdown


!!! note
    There is currently no description for this property. Please help us by contributing one!

### `colour_dropdown`


[Dropdown](../Dropdown) colour_dropdown


!!! note
    There is currently no description for this property. Please help us by contributing one!

### `color_preview`


[ColorRect](https://docs.godotengine.org/en/stable/classes/class_colorrect.html) color_preview


!!! note
    There is currently no description for this property. Please help us by contributing one!

### `red_slider`


[ValueSlider](../ValueSlider) red_slider


!!! note
    There is currently no description for this property. Please help us by contributing one!

### `green_slider`


[ValueSlider](../ValueSlider) green_slider


!!! note
    There is currently no description for this property. Please help us by contributing one!

### `blue_slider`


[ValueSlider](../ValueSlider) blue_slider


!!! note
    There is currently no description for this property. Please help us by contributing one!

### `speed_slider`


[ValueSlider](../ValueSlider) speed_slider


!!! note
    There is currently no description for this property. Please help us by contributing one!

### `brightness_slider`


[ValueSlider](../ValueSlider) brightness_slider


!!! note
    There is currently no description for this property. Please help us by contributing one!

### `apply_timer`


[Timer](https://docs.godotengine.org/en/stable/classes/class_timer.html) apply_timer


!!! note
    There is currently no description for this property. Please help us by contributing one!

### `offline_timer`


[Timer](https://docs.godotengine.org/en/stable/classes/class_timer.html) offline_timer


!!! note
    There is currently no description for this property. Please help us by contributing one!


