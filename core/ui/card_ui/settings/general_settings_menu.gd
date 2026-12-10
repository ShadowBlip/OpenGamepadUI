extends Control

const user_themes_path := "user://themes"
const card_button_scene := preload("res://core/ui/components/card_button.tscn")
const theme_setter_scene := preload("res://core/systems/user_interface/theme_setter.tscn")

var SettingsManager := load("res://core/global/settings_manager.tres") as SettingsManager
var NotificationManager := load("res://core/global/notification_manager.tres") as NotificationManager
var Version := load("res://core/global/version.tres") as Version
var platform := load("res://core/global/platform.tres") as Platform
var hardware_manager := load("res://core/systems/hardware/hardware_manager.tres") as HardwareManager
var feature_flags := load("res://core/systems/features/feature_flags.tres") as FeatureFlags
var update_available := false
var update_installed := false
var logger := Log.get_logger("GeneralSettings")

@onready var updater := $SoftwareUpdater as SoftwareUpdater
@onready var update_timer := $UpdateTimer as Timer
@onready var update_section := $%UpdateSection as VBoxContainer
@onready var auto_update_toggle := $%AutoUpdateToggle
@onready var check_update_button := $%CheckUpdateButton
@onready var update_button := $%UpdateButton
@onready var themes_container := $%ThemeButtonContainer
@onready var pin_toggle := $%PinToggle
@onready var show_pin_toggle := $%ShowPinToggle
@onready var set_pin_button := $%SetPinButton
@onready var remove_pin_button := $%RemovePinButton

# The 'set new PIN' dialog instance, while it is open.
var _pin_setup_menu: Control
@onready var platform_container := $%PlatformContainer
@onready var platform_image := $%PlatformImage
@onready var platform_name := $%PlatformNameLabel
@onready var client_version_text := $%ClientVersionText as SelectableText
@onready var engine_version_text := $%EngineVersionText as SelectableText
@onready var plugin_version_text := $%PluginApiVersionText as SelectableText
@onready var os_text := $%OSText as SelectableText
@onready var product_text := $%ProductText as SelectableText
@onready var vendor_text := $%VendorText as SelectableText
@onready var cpu_text := $%CPUModelText as SelectableText
@onready var gpu_text := $%GPUModelText as SelectableText
@onready var driver_text := $%GPUDriverText as SelectableText
@onready var kernel_text := $%KernelVerText as SelectableText
@onready var bios_text := $%BIOSVerText as SelectableText
@onready var lang_dropdown := $%LanguageDropdown as Dropdown


# Called when the node enters the scene tree for the first time.
func _ready() -> void:
	# Set system info text
	client_version_text.text = "v{0}".format([str(Version.core)])
	var engine_version_info := Engine.get_version_info()
	engine_version_text.text = engine_version_info["string"]
	plugin_version_text.text = PluginLoader.PLUGIN_API_VERSION
	os_text.text = platform.os_info.pretty_name
	product_text.text = hardware_manager.get_product_name()
	vendor_text.text = hardware_manager.get_vendor_name()
	if hardware_manager.cpu:
		cpu_text.text = hardware_manager.cpu.model
	if hardware_manager.gpu:
		gpu_text.text = hardware_manager.gpu.model
		driver_text.text = hardware_manager.gpu.driver
	kernel_text.text = hardware_manager.get_kernel_version()
	bios_text.text = hardware_manager.get_bios_version()
	
	# Try to detect the platform and platform image
	if product_text.text == "Jupiter" and vendor_text.text == "Valve":
		platform_image.texture = load("res://assets/images/platform/steamdeck.png")
		platform_name.text = "Steam Deck"
	else:
		platform_container.visible = false

	# Add user theme selection buttons
	_add_user_themes()

	# Configure check updates
	var on_check_updates := func():
		var check_update_text := check_update_button.text as String
		check_update_button.text = "Checking..."
		check_update_button.disabled = true
		updater.check_for_updates()
		var available := await updater.update_available as bool
		check_update_button.disabled = false
		check_update_button.text = check_update_text
		if not available:
			var notify := Notification.new("Client is already up to date")
			NotificationManager.show(notify)
			return
		var notify := Notification.new("New client update is available")
		NotificationManager.show(notify)
		update_available = true
		update_button.disabled = false
	check_update_button.pressed.connect(on_check_updates)

	# Configure install update
	var on_install_update := func():
		update_button.disabled = true
		updater.install_update(updater.update_pack_url)
		var status := await updater.update_installed as int
		if status == OK:
			var notify := Notification.new("Client update installed successfully")
			NotificationManager.show(notify)
			update_installed = true
			return
		update_button.disabled = false
		var notify := Notification.new("Failed to install client update")
		NotificationManager.show(notify)
	update_button.pressed.connect(on_install_update)

	# Configure auto updates
	var auto_update := SettingsManager.get_value("general.updates", "auto_update", false) as bool
	auto_update_toggle.button_pressed = auto_update
	var on_auto_update_toggled := func(toggled: bool):
		SettingsManager.set_value("general.updates", "auto_update", toggled)
		if toggled:
			update_timer.start()
		else:
			update_timer.stop()
	auto_update_toggle.toggled.connect(on_auto_update_toggled)
	update_timer.timeout.connect(_on_autoupdate)
	if auto_update and feature_flags.is_enabled("updater"):
		update_timer.start()

	# Hide the update section when the updater feature is disabled
	feature_flags.feature_changed.connect(_on_feature_changed)
	_update_update_section(feature_flags.is_enabled("updater"))

	# Configure the PIN lock controls
	pin_toggle.button_pressed = PinLock.is_enabled()
	show_pin_toggle.button_pressed = PinLock.show_pin()
	_refresh_pin_buttons()
	pin_toggle.toggled.connect(_on_pin_lock_toggled)
	show_pin_toggle.toggled.connect(_on_show_pin_toggled)
	set_pin_button.pressed.connect(_open_pin_setup.bind(false))
	remove_pin_button.pressed.connect(_open_pin_setup.bind(true))

	# Configure the language dropdown
	var current_locale := SettingsManager.get_value("general", "locale", "en_US") as String
	lang_dropdown.clear()
	# E.g. ["en_US", "es_MX"]
	var i := 0
	for locale in TranslationServer.get_loaded_locales():
		var language := locale.split("_")[0]
		var language_name := tr(TranslationServer.get_language_name(language))
		lang_dropdown.add_item(language_name)
		lang_dropdown.option_button.set_item_metadata(i, locale)
		if locale == current_locale:
			lang_dropdown.select(i)
		i += 1

	# Update the locale when it is changed
	var on_language_change := func(idx: int) -> void:
		if idx < 0:
			logger.warn("Invalid language index selected:", idx)
			return
		var locale := lang_dropdown.option_button.get_item_metadata(idx) as String
		var language_name := lang_dropdown.option_button.get_item_text(idx)
		logger.info("Setting language to: " + locale)
		TranslationServer.set_locale(locale)
		SettingsManager.set_value("general", "locale", locale)
	lang_dropdown.item_selected.connect(on_language_change)


# Looks for user defined themes and creates buttons to select those themes
func _add_user_themes() -> void:
	# Do nothing if no themes directory exists
	if not DirAccess.dir_exists_absolute(user_themes_path):
		logger.debug("No user themes found in: " + user_themes_path)
		return
	
	# Discover theme resources
	var theme_files := DirAccess.get_files_at(user_themes_path)
	for filename in theme_files:
		var path := "/".join([user_themes_path, filename])
		logger.debug("Discovered possible user theme: " + path)
		
		# Load and validate the theme
		var user_theme := load(path)
		if not user_theme is Theme:
			logger.warn("Unable to load theme resource: " + path)
			continue
		var theme_name := user_theme.get_meta("name", "") as String
		if theme_name == "":
			logger.warn("Theme does not have required 'name' metadata field: " + path)
			continue
		
		# Build the theme switcher button
		var button := card_button_scene.instantiate() as CardButton
		button.text = theme_name
		button.custom_minimum_size.x = 158
		button.click_focuses = false
		
		# Add the theme setter behavior
		var theme_setter := theme_setter_scene.instantiate() as ThemeSetter
		theme_setter.theme = user_theme
		theme_setter.on_signal = "button_up"
		button.add_child(theme_setter)

		# Add the button to the settings menu
		themes_container.add_child(button)
		logger.debug("Add user theme: " + theme_name)


# Shows or hides the update section for the updater feature
func _update_update_section(enabled: bool) -> void:
	update_section.visible = enabled


# Reacts to a feature flag being toggled at runtime
func _on_feature_changed(feature: Feature, enabled: bool) -> void:
	if feature.id != "updater":
		return
	_update_update_section(enabled)
	update_timer.stop()
	if enabled and SettingsManager.get_value("general.updates", "auto_update", false) as bool:
		update_timer.start()


func _on_autoupdate() -> void:
	logger.info("Automatically checking for updates...")
	check_update_button.disabled = true
	updater.check_for_updates()
	var available := await updater.update_available as bool
	check_update_button.disabled = false
	if not available:
		logger.info("No new updates available")
		return

	logger.info("New update was found. Trying to install it.")
	update_button.disabled = true
	updater.install_update(updater.update_pack_url)
	var status := await updater.update_installed as int
	if status == OK:
		update_installed = true
		return
	update_button.disabled = false


# --- PIN lock ---

# Refreshes the PIN rows and toggle to match the stored configuration.
func _refresh_pin_buttons() -> void:
	var has_pin := PinLock.has_pin()
	set_pin_button.button_text = "Change PIN" if has_pin else "Set PIN"
	remove_pin_button.visible = has_pin
	pin_toggle.button_pressed = PinLock.is_enabled()


# Reacts to the "Require PIN" toggle; enabling it first requires a code.
func _on_pin_lock_toggled(toggled: bool) -> void:
	if toggled and not PinLock.has_pin():
		pin_toggle.button_pressed = false
		_open_pin_setup(false)
		return
	PinLock.set_enabled(toggled)


# Reacts to the "Show PIN digits" toggle.
func _on_show_pin_toggled(toggled: bool) -> void:
	PinLock.set_show_pin(toggled)


# Opens the full-screen PIN dialog above everything. When a code is already
# stored, the dialog first asks for it before allowing a change or removal.
func _open_pin_setup(remove: bool) -> void:
	if is_instance_valid(_pin_setup_menu):
		return
	_pin_setup_menu = preload("res://core/ui/card_ui/lock/pin_setup_menu.tscn").instantiate()
	_pin_setup_menu.mode = PinSetupMenu.MODE_REMOVE if remove else PinSetupMenu.MODE_CHANGE
	_pin_setup_menu.tree_exited.connect(_on_pin_setup_closed)
	get_tree().root.add_child(_pin_setup_menu)


# The setup dialog closed (saved, removed or cancelled): update the rows and
# put focus back on the PIN row.
func _on_pin_setup_closed() -> void:
	_refresh_pin_buttons()
	if not set_pin_button.is_visible_in_tree():
		return
	# The row itself is a PanelContainer, which cannot hold focus: grabbing it
	# is a silent no-op and the input manager would then drop focus on the
	# first focusable control of the whole UI. Grab the button inside the row,
	# deferred so it lands after the dialog's own focus release.
	var focus_target := FocusGroup.find_focusable([set_pin_button])
	if focus_target != null:
		focus_target.grab_focus.call_deferred()
