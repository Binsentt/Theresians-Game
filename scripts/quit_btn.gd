extends Button

const CONFIRMATION_FONT: Font = preload("res://Font/PressStart2P.ttf")
const EXIT_DIALOG_SIZE := Vector2i(420, 176)

@export var normal_scale: Vector2 = Vector2.ONE
@export var hover_scale: Vector2 = Vector2(1.04, 1.04)
@export var pressed_scale: Vector2 = Vector2(0.96, 0.96)
@export var hover_duration: float = 0.10
@export var press_duration: float = 0.05
@export var release_duration: float = 0.10

@onready var fade: CanvasItem = get_tree().current_scene.get_node_or_null("Fade") as CanvasItem
@onready var menu: Control = get_tree().current_scene.get_node_or_null("VBoxContainer") as Control

var _tween: Tween
var _is_hovered := false
var _is_pressed := false
var _quit_confirmation: ConfirmationDialog
var _quit_confirmed := false

func _ready() -> void:
	flat = false
	focus_mode = Control.FOCUS_NONE
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND

	mouse_entered.connect(_on_mouse_entered)
	mouse_exited.connect(_on_mouse_exited)
	resized.connect(_update_pivot)
	if not pressed.is_connected(_show_quit_confirmation):
		pressed.connect(_show_quit_confirmation)
	_update_pivot()
	call_deferred("_build_quit_confirmation")

func _update_pivot() -> void:
	pivot_offset = size / 2.0

func _animate_to(target_scale: Vector2, duration: float) -> void:
	if _tween != null:
		_tween.kill()

	_tween = create_tween()
	_tween.set_trans(Tween.TRANS_SINE)
	_tween.set_ease(Tween.EASE_OUT)
	_tween.tween_property(self, "scale", target_scale, duration)

func _target_scale() -> Vector2:
	if _is_pressed:
		return pressed_scale
	if _is_hovered:
		return hover_scale
	return normal_scale

func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			_is_pressed = true
			_animate_to(pressed_scale, press_duration)
		else:
			_is_pressed = false
			_animate_to(_target_scale(), release_duration)


func _build_quit_confirmation() -> void:
	if is_instance_valid(_quit_confirmation):
		return
	var owner_scene := get_tree().current_scene
	if owner_scene == null:
		owner_scene = get_parent()
	if owner_scene == null:
		return

	_quit_confirmation = ConfirmationDialog.new()
	_quit_confirmation.name = "QuitConfirmationDialog"
	_quit_confirmation.title = "Quit Game?"
	_quit_confirmation.dialog_text = "Are you sure you want to quit?"
	_quit_confirmation.ok_button_text = "QUIT"
	_quit_confirmation.cancel_button_text = "CANCEL"
	_quit_confirmation.exclusive = true
	_quit_confirmation.process_mode = Node.PROCESS_MODE_ALWAYS
	_quit_confirmation.unresizable = true
	_quit_confirmation.borderless = true
	_quit_confirmation.transient = true
	_quit_confirmation.mode = Window.MODE_WINDOWED
	_quit_confirmation.min_size = EXIT_DIALOG_SIZE
	_quit_confirmation.add_theme_stylebox_override("panel", _make_dialog_panel())
	_quit_confirmation.add_theme_stylebox_override("titlebar", _make_titlebar_style())
	_quit_confirmation.add_theme_stylebox_override("titlebar_selected", _make_titlebar_style())
	_quit_confirmation.add_theme_color_override("title_color", Color("#f2d273"))
	_quit_confirmation.add_theme_font_override("title_font", CONFIRMATION_FONT)
	_quit_confirmation.add_theme_font_size_override("title_font_size", 9)
	_quit_confirmation.add_theme_font_override("font", CONFIRMATION_FONT)
	_quit_confirmation.add_theme_font_size_override("font_size", 9)
	_quit_confirmation.add_theme_color_override("font_color", Color("#f4efdc"))
	_quit_confirmation.confirmed.connect(_on_quit_confirmation_confirmed)
	_quit_confirmation.canceled.connect(_on_quit_confirmation_cancelled)
	_quit_confirmation.close_requested.connect(_on_quit_confirmation_cancelled)
	var prompt := _quit_confirmation.get_label()
	if prompt != null:
		prompt.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		prompt.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		prompt.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	for dialog_button in [_quit_confirmation.get_ok_button(), _quit_confirmation.get_cancel_button()]:
		dialog_button.custom_minimum_size = Vector2(136.0, 42.0)
		dialog_button.add_theme_font_override("font", CONFIRMATION_FONT)
		dialog_button.add_theme_font_size_override("font_size", 8)
		dialog_button.add_theme_color_override("font_color", Color("#f2d273"))
		dialog_button.add_theme_stylebox_override("normal", _make_dialog_button_style(false))
		dialog_button.add_theme_stylebox_override("hover", _make_dialog_button_style(true))
	_quit_confirmation.hide()
	owner_scene.add_child(_quit_confirmation)


func _make_dialog_panel() -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Color("#101e3b")
	style.border_color = Color("#f2d273")
	style.set_border_width_all(3)
	style.set_corner_radius_all(8)
	style.content_margin_left = 20.0
	style.content_margin_right = 20.0
	style.content_margin_top = 14.0
	style.content_margin_bottom = 14.0
	return style


func _make_titlebar_style() -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Color("#101e3b")
	style.border_color = Color("#f2d273")
	style.border_width_bottom = 2
	style.content_margin_left = 14.0
	style.content_margin_right = 14.0
	style.content_margin_top = 8.0
	style.content_margin_bottom = 6.0
	return style


func _make_dialog_button_style(hovered: bool) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Color("#1c3b68") if hovered else Color("#102447")
	style.border_color = Color("#f2d273")
	style.set_border_width_all(2)
	style.set_corner_radius_all(5)
	style.content_margin_left = 10.0
	style.content_margin_right = 10.0
	style.content_margin_top = 6.0
	style.content_margin_bottom = 6.0
	return style


func _show_quit_confirmation() -> void:
	if _quit_confirmed or _quit_confirmation == null:
		return
	_quit_confirmation.popup_centered(EXIT_DIALOG_SIZE)


func _on_quit_confirmation_cancelled() -> void:
	if _quit_confirmed:
		return
	if _quit_confirmation != null:
		_quit_confirmation.hide()
	disabled = false


func _on_quit_confirmation_confirmed() -> void:
	if _quit_confirmed:
		return
	_quit_confirmed = true
	disabled = true
	if _quit_confirmation != null:
		_quit_confirmation.get_ok_button().disabled = true
		_quit_confirmation.get_cancel_button().disabled = true
	await _fade_and_quit()

func _fade_and_quit() -> void:
	if menu != null:
		menu.mouse_filter = Control.MOUSE_FILTER_IGNORE

	var tween := create_tween()
	tween.set_trans(Tween.TRANS_SINE)
	tween.set_ease(Tween.EASE_OUT)

	if menu != null:
		tween.tween_property(menu, "modulate:a", 0.0, 0.15)
	if fade != null:
		tween.parallel().tween_property(fade, "modulate:a", 1.0, 0.25)

	await tween.finished
	get_tree().quit()

func _on_mouse_entered() -> void:
	_is_hovered = true
	if not _is_pressed:
		_animate_to(hover_scale, hover_duration)

func _on_mouse_exited() -> void:
	_is_hovered = false
	if not _is_pressed:
		_animate_to(normal_scale, hover_duration)
