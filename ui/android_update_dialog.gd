extends Control

signal primary_action
signal later_pressed

const FONT_PATH := "res://Font/PressStart2P.ttf"
const PANEL_TEXTURE_PATH := "res://Images/popup.png"

var _panel: NinePatchRect
var _title: Label
var _details: Label
var _status: Label
var _progress: ProgressBar
var _primary: Button
var _later: Button
var _button_action := "download"


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_build_ui()
	get_viewport().size_changed.connect(_layout_for_viewport)
	_layout_for_viewport()


func configure(version_name: String, size_bytes: int) -> void:
	if _title == null:
		call_deferred("configure", version_name, size_bytes)
		return
	_title.text = "UPDATE AVAILABLE"
	_details.text = "Version %s is ready (%s). Your saved game data stays on this device." % [version_name, _format_bytes(size_bytes)]
	_status.text = "Download and verify the signed update, then confirm installation in Android."


func set_status(value: String) -> void:
	if _status != null:
		_status.text = value


func set_progress(ratio: float) -> void:
	if _progress != null:
		_progress.value = clampf(ratio, 0.0, 1.0) * 100.0


func set_primary_enabled(enabled: bool) -> void:
	if _primary != null:
		_primary.disabled = not enabled


func set_download_retry_ready(status_text: String) -> void:
	_button_action = "download"
	if _primary != null:
		_primary.text = "RETRY DOWNLOAD"
		_primary.disabled = false
	if _status != null:
		_status.text = status_text
	if _progress != null:
		_progress.value = 0.0


func set_download_ready(_version_name: String) -> void:
	_button_action = "install"
	_primary.text = "INSTALL UPDATE"
	_status.text = "Download verified. Android will ask you to confirm the installation."
	_progress.value = 100.0


func set_install_ready() -> void:
	_button_action = "install"
	_primary.text = "INSTALL UPDATE"
	_primary.disabled = false


func set_install_permission_required() -> void:
	_button_action = "permission"
	_primary.text = "ALLOW INSTALL"
	_primary.disabled = false
	_status.text = "Android requires permission to install apps from this source."


func _build_ui() -> void:
	var backdrop := ColorRect.new()
	backdrop.name = "Backdrop"
	backdrop.color = Color(0.015, 0.035, 0.09, 0.78)
	backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(backdrop)

	var center := CenterContainer.new()
	center.name = "CenterContainer"
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(center)

	_panel = NinePatchRect.new()
	_panel.name = "ExistingGamePopupFrame"
	_panel.texture = load(PANEL_TEXTURE_PATH) as Texture2D
	_panel.patch_margin_left = 38
	_panel.patch_margin_top = 38
	_panel.patch_margin_right = 38
	_panel.patch_margin_bottom = 38
	_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	_panel.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	center.add_child(_panel)

	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 56)
	margin.add_theme_constant_override("margin_top", 38)
	margin.add_theme_constant_override("margin_right", 56)
	margin.add_theme_constant_override("margin_bottom", 34)
	_panel.add_child(margin)

	var layout := VBoxContainer.new()
	layout.add_theme_constant_override("separation", 14)
	layout.alignment = BoxContainer.ALIGNMENT_CENTER
	margin.add_child(layout)

	_title = _make_label("UPDATE AVAILABLE", 17, Color(1.0, 0.84, 0.31, 1.0))
	_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	layout.add_child(_title)
	_details = _make_label("", 10, Color(1.0, 0.96, 0.78, 1.0))
	_details.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_details.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	layout.add_child(_details)
	_status = _make_label("", 9, Color(0.93, 0.94, 1.0, 1.0))
	_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	layout.add_child(_status)
	_progress = ProgressBar.new()
	_progress.custom_minimum_size = Vector2(0, 22)
	_progress.min_value = 0
	_progress.max_value = 100
	_progress.show_percentage = false
	layout.add_child(_progress)

	var buttons := HBoxContainer.new()
	buttons.alignment = BoxContainer.ALIGNMENT_CENTER
	buttons.add_theme_constant_override("separation", 18)
	layout.add_child(buttons)
	_primary = _make_button("DOWNLOAD UPDATE")
	_primary.pressed.connect(_on_primary_pressed)
	buttons.add_child(_primary)
	_later = _make_button("LATER")
	_later.pressed.connect(func() -> void: later_pressed.emit())
	buttons.add_child(_later)


func _layout_for_viewport() -> void:
	if _panel == null:
		return
	var viewport_size := get_viewport_rect().size
	var width_limit := maxf(280.0, viewport_size.x - 28.0)
	var height_limit := maxf(220.0, viewport_size.y - 28.0)
	var panel_width := minf(width_limit, maxf(540.0, viewport_size.x * 0.78))
	var panel_height := minf(height_limit, maxf(310.0, viewport_size.y * 0.74))
	_panel.custom_minimum_size = Vector2(panel_width, panel_height)
	if viewport_size.x < 600.0:
		_panel.patch_margin_left = 26
		_panel.patch_margin_right = 26
		_panel.get_child(0).add_theme_constant_override("margin_left", 38)
		_panel.get_child(0).add_theme_constant_override("margin_right", 38)
	else:
		_panel.patch_margin_left = 38
		_panel.patch_margin_right = 38
		_panel.get_child(0).add_theme_constant_override("margin_left", 56)
		_panel.get_child(0).add_theme_constant_override("margin_right", 56)


func _make_label(value: String, size: int, color: Color) -> Label:
	var label := Label.new()
	label.text = value
	label.add_theme_font_override("font", load(FONT_PATH) as Font)
	label.add_theme_font_size_override("font_size", size)
	label.add_theme_color_override("font_color", color)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return label


func _make_button(value: String) -> Button:
	var button := Button.new()
	button.text = value
	button.custom_minimum_size = Vector2(190, 60)
	button.focus_mode = Control.FOCUS_ALL
	button.add_theme_font_override("font", load(FONT_PATH) as Font)
	button.add_theme_font_size_override("font_size", 8)
	button.add_theme_color_override("font_color", Color(1.0, 0.88, 0.48, 1.0))
	button.add_theme_color_override("font_hover_color", Color(1.0, 0.98, 0.78, 1.0))
	button.add_theme_stylebox_override("normal", _button_style(Color(0.85, 0.62, 0.18, 1.0)))
	button.add_theme_stylebox_override("hover", _button_style(Color(1.0, 0.84, 0.36, 1.0)))
	button.add_theme_stylebox_override("pressed", _button_style(Color(1.0, 0.93, 0.62, 1.0)))
	return button


func _button_style(border: Color) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.024, 0.08, 0.22, 0.97)
	style.set_border_width_all(3)
	style.border_color = border
	style.set_corner_radius_all(7)
	style.content_margin_left = 12
	style.content_margin_right = 12
	style.content_margin_top = 10
	style.content_margin_bottom = 10
	return style


func _on_primary_pressed() -> void:
	primary_action.emit()


func _format_bytes(size: int) -> String:
	if size >= 1024 * 1024:
		return "%.1f MB" % (float(size) / float(1024 * 1024))
	return "%.0f KB" % (float(size) / 1024.0)
