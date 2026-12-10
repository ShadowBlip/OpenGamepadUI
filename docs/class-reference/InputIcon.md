# InputIcon

**Inherits:** [HBoxContainer](https://docs.godotengine.org/en/stable/classes/class_hboxcontainer.html)


## Properties

| Type | Name | Default |
| ---- | ---- | ------- |
| [InputIconManager](../InputIconManager) | [input_icons](./#input_icons) | <unknown> |
| [Label](https://docs.godotengine.org/en/stable/classes/class_label.html) | [label](./#label) | <unknown> |
| [Texture[]](https://docs.godotengine.org/en/stable/classes/class_texture.html) | [textures](./#textures) | [] |
| [TextureRect[]](https://docs.godotengine.org/en/stable/classes/class_texturerect.html) | [texture_rects](./#texture_rects) | [] |
| [Node[]](https://docs.godotengine.org/en/stable/classes/class_node.html) | [internal_children](./#internal_children) | [] |
| [String](https://docs.godotengine.org/en/stable/classes/class_string.html) | [text](./#text) | "" |
| [String](https://docs.godotengine.org/en/stable/classes/class_string.html) | [path](./#path) | "" |
| [int](https://docs.godotengine.org/en/stable/classes/class_int.html) | [show_only](./#show_only) | 0 |
| [int](https://docs.godotengine.org/en/stable/classes/class_int.html) | [force_type](./#force_type) | 0 |
| [String](https://docs.godotengine.org/en/stable/classes/class_string.html) | [force_mapping](./#force_mapping) | "" |
| [String](https://docs.godotengine.org/en/stable/classes/class_string.html) | [tap_action](./#tap_action) | "" |
| [bool](https://docs.godotengine.org/en/stable/classes/class_bool.html) | [text_right](./#text_right) | false |
| [int](https://docs.godotengine.org/en/stable/classes/class_int.html) | [max_width](./#max_width) | 40 |



------------------

## Property Descriptions

### `input_icons`


[InputIconManager](../InputIconManager) input_icons


!!! note
    There is currently no description for this property. Please help us by contributing one!

### `label`


[Label](https://docs.godotengine.org/en/stable/classes/class_label.html) label


!!! note
    There is currently no description for this property. Please help us by contributing one!

### `textures`


[Texture[]](https://docs.godotengine.org/en/stable/classes/class_texture.html) textures = <span style="color: red;">[]</span>


!!! note
    There is currently no description for this property. Please help us by contributing one!

### `texture_rects`


[TextureRect[]](https://docs.godotengine.org/en/stable/classes/class_texturerect.html) texture_rects = <span style="color: red;">[]</span>


!!! note
    There is currently no description for this property. Please help us by contributing one!

### `internal_children`


[Node[]](https://docs.godotengine.org/en/stable/classes/class_node.html) internal_children = <span style="color: red;">[]</span>


!!! note
    There is currently no description for this property. Please help us by contributing one!

### `text`


[String](https://docs.godotengine.org/en/stable/classes/class_string.html) text = <span style="color: red;">""</span>


Optional text to display next to the icon(s)
### `path`


[String](https://docs.godotengine.org/en/stable/classes/class_string.html) path = <span style="color: red;">""</span>


Icon path can be either an action name defined in the action map, or an input path (e.g. "joypad/south", "key/a", etc.).
### `show_only`


[int](https://docs.godotengine.org/en/stable/classes/class_int.html) show_only = <span style="color: red;">0</span>


Whether or not an icon should be displayed
### `force_type`


[int](https://docs.godotengine.org/en/stable/classes/class_int.html) force_type = <span style="color: red;">0</span>


Force the icon to always show the given type of icon
### `force_mapping`


[String](https://docs.godotengine.org/en/stable/classes/class_string.html) force_mapping = <span style="color: red;">""</span>


Force using the given icon mapping for a particular device
### `tap_action`


[String](https://docs.godotengine.org/en/stable/classes/class_string.html) tap_action = <span style="color: red;">""</span>


When set, the icon reacts to touch/click by pressing this input action, so on screen hints can drive the same logic as the hardware button
### `text_right`


[bool](https://docs.godotengine.org/en/stable/classes/class_bool.html) text_right = <span style="color: red;">false</span>


Show the text to the right of the icons instead of the left
### `max_width`


[int](https://docs.godotengine.org/en/stable/classes/class_int.html) max_width = <span style="color: red;">40</span>


The maximum width of each icon texture

