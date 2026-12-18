extends Node

signal load_world_selected(world_key: String)
signal load_selection_cancelled
signal new_game_world_selected(world_key: String, scene_path: String)
signal new_game_selection_cancelled

const OAKLEAF := "res://scenes/oak_leaf_village.tscn"
const CITY := "res://scenes/city_of_knowledge.tscn"
const PINEHILL := "res://scenes/2nd Village/Pinehill Village.tscn"
const MAP_CAPTURE_SIZE := Vector2i(960, 420)
const POPUP_FRAME := "res://Images/popup.png"
const SETTINGS_SCENE := "res://scenes/Settings-Ingame/settings_ingame.tscn"
const PIXEL_FONT := "res://Font/PressStart2P.ttf"
const OUTPUT_REPORT := "res://map-preview-output/new-game-carousel-report.json"

const WORLD_DEFINITIONS: Array[Dictionary] = [
	{"key":"oakleaf", "name": "OAKLEAF VILLAGE", "subtitle": "STARTING WORLD: OAKLEAF", "status": "UNLOCKED • STARTING WORLD", "hint": "AVAILABLE TO BEGIN YOUR JOURNEY", "scene": OAKLEAF, "preview_art":"res://art/maps/oakleaf-world-preview.png", "navigation_art":"res://art/maps/oakleaf-navigation-map.png", "locked": false},
	{"key":"city_of_knowledge", "name": "CITY OF KNOWLEDGE", "subtitle": "OAKLEAF IS THE AVAILABLE STARTING WORLD", "status": "LOCKED", "hint": "UNLOCKS AFTER OAKLEAF", "scene": CITY, "preview_art":"res://art/maps/city-of-knowledge-world-preview.png", "navigation_art":"res://art/maps/city-of-knowledge-navigation-map.png", "locked": true},
	{"key":"pinehill", "name": "PINEHILL VILLAGE", "subtitle": "OAKLEAF IS THE AVAILABLE STARTING WORLD", "status": "LOCKED", "hint": "UNLOCKS AFTER CITY OF KNOWLEDGE", "scene": PINEHILL, "preview_art":"res://art/maps/pinehill-world-preview.png", "navigation_art":"res://art/maps/pinehill-navigation-map.png", "locked": true}
]

const GOLD := Color("#e4b747")
const PALE := Color("#fff0c7")
const MUTED := Color("#a9b5cd")
const GREEN := Color("#8fd17b")

@onready var layer: CanvasLayer = $OverlayLayer
@onready var overlay_root: Control = $OverlayLayer/OverlayRoot
@onready var backdrop: TextureRect = $OverlayLayer/OverlayRoot/Backdrop
@onready var backdrop_tint: ColorRect = $OverlayLayer/OverlayRoot/BackdropTint
@onready var frame: TextureRect = $OverlayLayer/OverlayRoot/Frame
@onready var title_label: Label = $OverlayLayer/OverlayRoot/Title
@onready var subtitle_label: Label = $OverlayLayer/OverlayRoot/Subtitle
@onready var map_panel: Panel = $OverlayLayer/OverlayRoot/MapPanel
@onready var map_image: TextureRect = $OverlayLayer/OverlayRoot/MapPanel/MapImage
@onready var annotations: Control = $OverlayLayer/OverlayRoot/MapPanel/MapAnnotations
@onready var world_name_label: Label = $OverlayLayer/OverlayRoot/WorldName
@onready var status_label: Label = $OverlayLayer/OverlayRoot/WorldStatus
@onready var hint_label: Label = $OverlayLayer/OverlayRoot/WorldHint
@onready var left_button: Button = $OverlayLayer/OverlayRoot/LeftArrow
@onready var right_button: Button = $OverlayLayer/OverlayRoot/RightArrow
@onready var indicators: HBoxContainer = $OverlayLayer/OverlayRoot/PageIndicators
@onready var close_slot: Control = $OverlayLayer/OverlayRoot/CloseSlot
@onready var select_world_button: Button = $OverlayLayer/OverlayRoot/SelectWorldButton

var pixel_font: Font
var world_records: Array[Dictionary] = []
var current_world_index := 0
var close_button: Button
var last_layout_report: Dictionary = {}
var is_initialized := false
var _load_selection_mode := false
var _new_game_selection_mode := false
var _available_load_worlds: Dictionary = {}
var _active_world_definitions: Array[Dictionary] = []
var _page_transition: Tween

func _ready() -> void:
	pixel_font = load(PIXEL_FONT) as Font
	_prepare_frame()
	_prepare_labels()
	_prepare_buttons()
	_prepare_indicators()
	_create_close_button()
	_prepare_select_world_button()
	left_button.pressed.connect(_navigate.bind(-1))
	right_button.pressed.connect(_navigate.bind(1))
	select_world_button.pressed.connect(_select_current_world)
	overlay_root.resized.connect(_apply_layout)
	_apply_layout()

func initialize(registration_backdrop: Texture2D) -> void:
	_load_selection_mode = false
	_new_game_selection_mode = false
	_available_load_worlds.clear()
	_active_world_definitions.clear()
	for definition in WORLD_DEFINITIONS:
		_active_world_definitions.append(definition.duplicate(true))
	select_world_button.hide()
	_initialize_preview(registration_backdrop)


func initialize_for_load(registration_backdrop: Texture2D, available_worlds: Dictionary) -> void:
	_load_selection_mode = true
	_new_game_selection_mode = false
	_available_load_worlds = available_worlds.duplicate(true)
	_active_world_definitions.clear()
	for original in WORLD_DEFINITIONS:
		var definition := original.duplicate(true)
		var key := String(definition.get("key", ""))
		var unlocked := key == "oakleaf" or bool(_available_load_worlds.get(key, false))
		definition["locked"] = not unlocked
		definition["status"] = "AVAILABLE SAVES" if unlocked else "LOCKED"
		definition["subtitle"] = "CHOOSE A WORLD TO VIEW ITS SAVED GAMES"
		definition["hint"] = "SELECT WORLD TO VIEW SAVES" if unlocked else "COMPLETE EARLIER ADVENTURES TO UNLOCK"
		_active_world_definitions.append(definition)
	select_world_button.text = "VIEW SAVED GAMES"
	select_world_button.show()
	_initialize_preview(registration_backdrop)


func initialize_for_new_game(registration_backdrop: Texture2D, eligible_worlds: Dictionary) -> void:
	_load_selection_mode = false
	_new_game_selection_mode = true
	_available_load_worlds.clear()
	_active_world_definitions.clear()
	for original in WORLD_DEFINITIONS:
		var definition := original.duplicate(true)
		var key := String(definition.get("key", ""))
		var unlocked := bool(eligible_worlds.get(key, false))
		definition["locked"] = not unlocked
		definition["status"] = "AVAILABLE TO START" if unlocked else "LOCKED"
		definition["subtitle"] = "CHOOSE AN ELIGIBLE STARTING WORLD"
		definition["hint"] = "START YOUR ADVENTURE HERE" if unlocked else String(definition.get("hint", "COMPLETE EARLIER ADVENTURES TO UNLOCK"))
		_active_world_definitions.append(definition)
	select_world_button.text = "START"
	select_world_button.show()
	_initialize_preview(registration_backdrop)


func _initialize_preview(registration_backdrop: Texture2D) -> void:
	_set_backdrop(registration_backdrop)
	_apply_layout()
	_render_world_previews()
	is_initialized = true
	layer.visible = true
	_show_world(0)
	_apply_layout()
	_write_report()

func set_external_world(index: int) -> void:
	_show_world(index)

func _prepare_frame() -> void:
	frame.texture = load(POPUP_FRAME) as Texture2D
	frame.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	frame.stretch_mode = TextureRect.STRETCH_SCALE
	frame.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	map_image.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	map_image.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	map_image.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	map_image.mouse_filter = Control.MOUSE_FILTER_IGNORE
	annotations.mouse_filter = Control.MOUSE_FILTER_IGNORE
	annotations.set("pixel_font", pixel_font)

func _prepare_labels() -> void:
	for label in [title_label, subtitle_label, world_name_label, status_label, hint_label]:
		label.add_theme_font_override("font", pixel_font)
		label.add_theme_color_override("font_outline_color", Color("#020817"))
		label.add_theme_constant_override("outline_size", 3)
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	title_label.add_theme_color_override("font_color", GOLD)
	subtitle_label.add_theme_color_override("font_color", PALE)
	world_name_label.add_theme_color_override("font_color", GOLD)
	status_label.add_theme_color_override("font_color", GREEN)
	hint_label.add_theme_color_override("font_color", PALE)

func _prepare_buttons() -> void:
	_style_arrow(left_button)
	_style_arrow(right_button)
	left_button.text = "<"
	right_button.text = ">"
	left_button.focus_mode = Control.FOCUS_NONE
	right_button.focus_mode = Control.FOCUS_NONE
	left_button.tooltip_text = "Previous world preview"
	right_button.tooltip_text = "Next world preview"


func _prepare_select_world_button() -> void:
	select_world_button.hide()
	select_world_button.text = "VIEW SAVED GAMES"
	select_world_button.custom_minimum_size = Vector2(180.0, 40.0)
	select_world_button.focus_mode = Control.FOCUS_NONE
	select_world_button.add_theme_font_override("font", pixel_font)
	select_world_button.add_theme_font_size_override("font_size", 8)
	select_world_button.add_theme_color_override("font_color", GOLD)
	select_world_button.add_theme_color_override("font_hover_color", PALE)
	select_world_button.add_theme_stylebox_override("normal", _arrow_style(Color("#081947")))
	select_world_button.add_theme_stylebox_override("hover", _arrow_style(Color("#16336e")))
	select_world_button.add_theme_stylebox_override("pressed", _arrow_style(Color("#07112f")))
	select_world_button.add_theme_stylebox_override("disabled", _arrow_style(Color("#19223a")))
	select_world_button.mouse_filter = Control.MOUSE_FILTER_STOP

func _style_arrow(button: Button) -> void:
	button.add_theme_font_override("font", pixel_font)
	button.add_theme_font_size_override("font_size", 24)
	button.add_theme_color_override("font_color", GOLD)
	button.add_theme_color_override("font_hover_color", PALE)
	button.add_theme_color_override("font_pressed_color", Color("#d39221"))
	button.add_theme_color_override("font_outline_color", Color("#020817"))
	button.add_theme_constant_override("outline_size", 4)
	button.add_theme_stylebox_override("normal", _arrow_style(Color("#081947")))
	button.add_theme_stylebox_override("hover", _arrow_style(Color("#16336e")))
	button.add_theme_stylebox_override("pressed", _arrow_style(Color("#07112f")))
	button.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	button.add_theme_stylebox_override("disabled", _arrow_style(Color("#0b1633")))
	button.mouse_filter = Control.MOUSE_FILTER_STOP

func _arrow_style(fill: Color) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = fill
	style.border_color = GOLD
	style.set_border_width_all(2)
	style.corner_radius_top_left = 3
	style.corner_radius_top_right = 3
	style.corner_radius_bottom_left = 3
	style.corner_radius_bottom_right = 3
	style.content_margin_left = 4
	style.content_margin_right = 4
	style.content_margin_top = 4
	style.content_margin_bottom = 4
	return style

func _prepare_indicators() -> void:
	indicators.add_theme_constant_override("separation", 11)
	indicators.alignment = BoxContainer.ALIGNMENT_CENTER
	for child in indicators.get_children():
		if child is Panel:
			var style := StyleBoxFlat.new()
			style.bg_color = Color("#27344f")
			style.border_color = MUTED
			style.set_border_width_all(1)
			(child as Panel).add_theme_stylebox_override("panel", style)

func _create_close_button() -> void:
	var settings_scene := load(SETTINGS_SCENE) as PackedScene
	if settings_scene == null:
		push_error("Original Settings scene could not be loaded for its gold X button.")
		return
	var settings := settings_scene.instantiate()
	var original := settings.get_node_or_null("SettingsPopup/TextureRect/X") as Button
	if original == null:
		settings.free()
		push_error("Original Settings gold X button was not found.")
		return
	close_button = original.duplicate(0) as Button
	settings.free()
	close_button.name = "OriginalGoldX"
	close_button.custom_minimum_size = Vector2(48.0, 48.0)
	close_button.size = Vector2(48.0, 48.0)
	close_button.focus_mode = Control.FOCUS_NONE
	close_button.tooltip_text = "Close World Map Preview"
	close_button.mouse_filter = Control.MOUSE_FILTER_STOP
	close_slot.add_child(close_button)
	close_button.pressed.connect(_close_preview)

func _set_backdrop(texture: Texture2D) -> void:
	backdrop.texture = texture
	backdrop.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	backdrop.stretch_mode = TextureRect.STRETCH_SCALE
	backdrop.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	var blur := Shader.new()
	blur.code = """
	shader_type canvas_item;
	void fragment() {
		vec2 d = TEXTURE_PIXEL_SIZE * 1.5;
		vec4 c = texture(TEXTURE, UV) * 4.0;
		c += texture(TEXTURE, UV + vec2(d.x, 0.0)) * 2.0;
		c += texture(TEXTURE, UV - vec2(d.x, 0.0)) * 2.0;
		c += texture(TEXTURE, UV + vec2(0.0, d.y)) * 2.0;
		c += texture(TEXTURE, UV - vec2(0.0, d.y)) * 2.0;
		c += texture(TEXTURE, UV + d) + texture(TEXTURE, UV - d);
		c += texture(TEXTURE, UV + vec2(d.x, -d.y)) + texture(TEXTURE, UV + vec2(-d.x, d.y));
		COLOR = c / 16.0;
	}
	"""
	var material := ShaderMaterial.new()
	material.shader = blur
	backdrop.material = material
	backdrop_tint.color = Color(0.025, 0.045, 0.13, 0.48)

func _apply_layout() -> void:
	if overlay_root == null or frame == null:
		return
	var safe := _safe_view_rect()
	var frame_rect := _calculate_frame_rect(safe)
	var scale_factor := frame_rect.size.y / 540.0
	frame.position = frame_rect.position
	frame.size = frame_rect.size
	title_label.position = frame_rect.position + Vector2(frame_rect.size.x * 0.17, frame_rect.size.y * 0.300)
	title_label.size = Vector2(frame_rect.size.x * 0.53, frame_rect.size.y * 0.045)
	subtitle_label.position = frame_rect.position + Vector2(frame_rect.size.x * 0.17, frame_rect.size.y * 0.350)
	subtitle_label.size = Vector2(frame_rect.size.x * 0.53, frame_rect.size.y * 0.035)
	map_panel.position = frame_rect.position + Vector2(frame_rect.size.x * 0.27, frame_rect.size.y * 0.390)
	map_panel.size = Vector2(frame_rect.size.x * 0.44, frame_rect.size.y * 0.300)
	var touch_size := maxf(48.0, minf(60.0, frame_rect.size.y * 0.105))
	left_button.size = Vector2(touch_size, touch_size)
	right_button.size = Vector2(touch_size, touch_size)
	left_button.position = frame_rect.position + Vector2(frame_rect.size.x * 0.20, frame_rect.size.y * 0.540 - touch_size * 0.5)
	right_button.position = frame_rect.position + Vector2(frame_rect.size.x * 0.72, frame_rect.size.y * 0.540 - touch_size * 0.5)
	world_name_label.position = frame_rect.position + Vector2(frame_rect.size.x * 0.18, frame_rect.size.y * 0.700)
	world_name_label.size = Vector2(frame_rect.size.x * 0.64, frame_rect.size.y * 0.044)
	status_label.position = frame_rect.position + Vector2(frame_rect.size.x * 0.18, frame_rect.size.y * 0.745)
	status_label.size = Vector2(frame_rect.size.x * 0.64, frame_rect.size.y * 0.030)
	hint_label.position = frame_rect.position + Vector2(frame_rect.size.x * 0.12, frame_rect.size.y * 0.778)
	hint_label.size = Vector2(frame_rect.size.x * 0.76, frame_rect.size.y * 0.025)
	var indicator_size := maxf(12.0, roundf(14.0 * scale_factor))
	var indicator_gap := maxf(7.0, roundf(11.0 * scale_factor))
	var indicator_row_width := indicator_size * 3.0 + indicator_gap * 2.0
	select_world_button.position = Vector2(frame_rect.get_center().x - frame_rect.size.x * 0.17, frame_rect.position.y + frame_rect.size.y * 0.835)
	select_world_button.size = Vector2(frame_rect.size.x * 0.34, maxf(38.0, minf(48.0, frame_rect.size.y * 0.09)))
	select_world_button.visible = _load_selection_mode or _new_game_selection_mode
	select_world_button.disabled = (_load_selection_mode or _new_game_selection_mode) and (_active_world_definitions.size() <= current_world_index or bool(_active_world_definitions[current_world_index].get("locked", true)))
	var indicator_y_factor := 0.935 if (_load_selection_mode or _new_game_selection_mode) else 0.810
	indicators.position = Vector2(frame_rect.get_center().x - indicator_row_width * 0.5, frame_rect.position.y + frame_rect.size.y * indicator_y_factor)
	indicators.size = Vector2(indicator_row_width, indicator_size)
	indicators.custom_minimum_size = indicators.size
	if close_button != null:
		close_slot.position = frame_rect.position + Vector2(frame_rect.size.x * 0.72, frame_rect.size.y * 0.290)
		close_slot.size = close_button.size
		close_button.position = Vector2.ZERO
	for label in [title_label, subtitle_label, world_name_label, status_label, hint_label]:
		label.add_theme_font_size_override("font_size", _label_size(label, scale_factor))
	_apply_layout_style(scale_factor)
	last_layout_report = _layout_geometry(safe, frame_rect)
	if is_initialized:
		var geometry_ok := bool(last_layout_report.get("inside_safe_frame", false)) and bool(last_layout_report.get("no_layout_overlap", false))
		if geometry_ok:
			print("WORLD_MAP_LAYOUT_VALIDATION=PASS viewport=%s no_overlap=true inside_safe_frame=true" % str(overlay_root.size))
		else:
			push_error("WORLD_MAP_LAYOUT_VALIDATION=FAIL details=%s" % JSON.stringify(last_layout_report))
	_write_report()

func _label_size(label: Label, scale_factor: float) -> int:
	if label == title_label:
		return maxi(12, roundi(17.0 * scale_factor))
	if label == world_name_label:
		return maxi(10, roundi(14.0 * scale_factor))
	if label == hint_label:
		return maxi(7, roundi(8.0 * scale_factor))
	return maxi(7, roundi(9.0 * scale_factor))

func _apply_layout_style(scale_factor: float) -> void:
	var panel_style := StyleBoxFlat.new()
	panel_style.bg_color = Color("#071435")
	panel_style.border_color = GOLD
	panel_style.set_border_width_all(maxi(2, roundi(2.0 * scale_factor)))
	panel_style.corner_radius_top_left = 4
	panel_style.corner_radius_top_right = 4
	panel_style.corner_radius_bottom_left = 4
	panel_style.corner_radius_bottom_right = 4
	panel_style.shadow_color = Color(0.0, 0.0, 0.0, 0.72)
	panel_style.shadow_size = maxi(2, roundi(4.0 * scale_factor))
	map_panel.add_theme_stylebox_override("panel", panel_style)
	var page_names := ["Oakleaf", "City", "Pinehill"]
	var indicator_size := maxf(12.0, roundf(14.0 * scale_factor))
	for child in indicators.get_children():
		if child is Panel:
			var selected: bool = child.name == page_names[current_world_index]
			var style := StyleBoxFlat.new()
			style.bg_color = GOLD if selected else Color("#253355")
			style.border_color = PALE if selected else MUTED
			style.set_border_width_all(1)
			style.set_expand_margin_all(0.0)
			(child as Panel).add_theme_stylebox_override("panel", style)
			(child as Panel).custom_minimum_size = Vector2.ONE * indicator_size
			(child as Panel).size = Vector2.ONE * indicator_size
	indicators.add_theme_constant_override("separation", maxi(7, roundi(11.0 * scale_factor)))

func _safe_view_rect() -> Rect2:
	var view := Rect2(Vector2.ZERO, overlay_root.size)
	if not OS.has_feature("android") and not OS.has_feature("ios"):
		return view
	var safe_area := DisplayServer.get_display_safe_area()
	var window_position := DisplayServer.window_get_position()
	var window_size := DisplayServer.window_get_size()
	if safe_area.size.x <= 0 or safe_area.size.y <= 0 or window_size.x <= 0 or window_size.y <= 0:
		return view
	var ratio := Vector2(overlay_root.size.x / float(window_size.x), overlay_root.size.y / float(window_size.y))
	var local_safe := Rect2(Vector2(safe_area.position - window_position) * ratio, Vector2(safe_area.size) * ratio)
	var clipped := view.intersection(local_safe)
	return clipped if clipped.size.x > 0.0 and clipped.size.y > 0.0 else view

func _calculate_frame_rect(safe: Rect2) -> Rect2:
	var available_height := maxf(1.0, safe.size.y - 12.0)
	var frame_height := minf(540.0, available_height)
	var frame_width := frame_height * 1.5
	if frame_width > safe.size.x - 20.0:
		frame_width = maxf(1.0, safe.size.x - 20.0)
		frame_height = frame_width / 1.5
	return Rect2(safe.position + (safe.size - Vector2(frame_width, frame_height)) * 0.5, Vector2(frame_width, frame_height))

func _render_world_previews() -> void:
	world_records.clear()
	for definition in WORLD_DEFINITIONS:
		var texture := load(String(definition.preview_art)) as Texture2D
		if texture == null:
			push_error("Approved world map preview texture is unavailable: %s" % String(definition.preview_art))
			return
		world_records.append({
			"texture": texture,
			"source_size": Vector2(texture.get_size()),
			"landmarks": [],
			"scene": String(definition.scene),
			"preview_path": String(definition.preview_art)
		})
	print("WORLD_MAP_ART_REUSED count=%d approved_textures=true regenerated=false" % world_records.size())

func _render_world_overview(definition: Dictionary) -> Dictionary:
	var packed := load(String(definition.scene)) as PackedScene
	if packed == null:
		push_error("Unable to load actual map scene: " + String(definition.scene))
		return {}
	var viewport := SubViewport.new()
	viewport.name = "ActualWorldMapCapture"
	viewport.size = MAP_CAPTURE_SIZE
	viewport.disable_3d = true
	viewport.transparent_bg = false
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	viewport.world_2d = World2D.new()
	add_child(viewport)
	var world := packed.instantiate() as Node2D
	world.name = "Static_" + String(definition.name).replace(" ", "")
	_disable_world_logic(world)
	viewport.add_child(world)
	var bounds := _world_bounds(world)
	var center := bounds.get_center()
	var zoom := minf(float(MAP_CAPTURE_SIZE.x) / maxf(1.0, bounds.size.x), float(MAP_CAPTURE_SIZE.y) / maxf(1.0, bounds.size.y)) * 0.92
	var camera := Camera2D.new()
	camera.name = "PreviewMapCamera"
	camera.zoom = Vector2(zoom, zoom)
	world.add_child(camera)
	camera.global_position = center
	camera.make_current()
	var landmarks := _collect_landmarks(world)
	await _frames(7)
	await RenderingServer.frame_post_draw
	var image := viewport.get_texture().get_image()
	image.convert(Image.FORMAT_RGBA8)
	var texture := ImageTexture.create_from_image(image)
	var record := {
		"texture": texture,
		"scene": String(definition.scene),
		"bounds": bounds,
		"center": center,
		"zoom": zoom,
		"source_size": Vector2(MAP_CAPTURE_SIZE),
		"landmarks": landmarks
	}
	remove_child(viewport)
	viewport.free()
	return record

func _disable_world_logic(root: Node) -> void:
	root.set_script(null)
	root.process_mode = Node.PROCESS_MODE_DISABLED
	for node in root.find_children("*", "", true, false):
		node.process_mode = Node.PROCESS_MODE_DISABLED
		node.set_process(false)
		node.set_physics_process(false)
		node.set_process_input(false)
		node.set_process_unhandled_input(false)
		node.set_script(null)
		if node is CanvasLayer:
			(node as CanvasLayer).visible = false
		if node.name in ["GameHUD", "MobileControls", "BattleLayer", "DialoguePanel", "CanvasLayer"] and node is CanvasItem:
			(node as CanvasItem).visible = false

func _collect_landmarks(root: Node) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for node in root.find_children("*", "Node2D", true, false):
		if not (node is AnimatedSprite2D or node is Sprite2D):
			continue
		var name := node.name.to_lower()
		if name.contains("display") or name.contains("door") or name.contains("exit") or name.contains("spawn") or name.contains("collision"):
			continue
		var label := ""
		if name.contains("school"):
			label = "SCHOOL"
		elif name.contains("hotel"):
			label = "HOTEL"
		elif name.contains("student-house"):
			label = "STUDENT HOUSE"
		elif name.contains("teacher-house"):
			label = "TEACHER HOUSE"
		elif name.contains("npc-house"):
			label = "NPC HOUSE"
		elif name.contains("house"):
			label = "HOUSE"
		elif name.contains("library"):
			label = "LIBRARY"
		elif name.contains("market"):
			label = "MARKET"
		elif name.contains("shop"):
			label = "SHOP"
		if label.is_empty():
			continue
		result.append({"label": label, "position": (node as Node2D).global_position})
		if result.size() >= 3:
			break
	return result

func _world_bounds(root: Node2D) -> Rect2:
	var bounds_node := root.find_child("MapCameraBounds", true, false)
	if bounds_node != null and bounds_node.get("limit_right") != null and bounds_node is Node2D:
		var left := float(bounds_node.get("limit_left"))
		var top := float(bounds_node.get("limit_top"))
		var right := float(bounds_node.get("limit_right"))
		var bottom := float(bounds_node.get("limit_bottom"))
		var start := (bounds_node as Node2D).to_global(Vector2(left, top))
		var finish := (bounds_node as Node2D).to_global(Vector2(right, bottom))
		if finish.x > start.x and finish.y > start.y:
			return Rect2(start, finish - start)
	var found := false
	var minimum := Vector2(INF, INF)
	var maximum := Vector2(-INF, -INF)
	for node in root.find_children("*", "TileMapLayer", true, false):
		var layer := node as TileMapLayer
		var used := layer.get_used_rect()
		if used.size == Vector2i.ZERO or layer.tile_set == null:
			continue
		var tile_size := Vector2(layer.tile_set.tile_size)
		var last_cell := used.position + used.size - Vector2i.ONE
		var a := layer.to_global(layer.map_to_local(used.position)) - tile_size * 0.5
		var b := layer.to_global(layer.map_to_local(last_cell)) + tile_size * 0.5
		minimum.x = minf(minimum.x, a.x)
		minimum.y = minf(minimum.y, a.y)
		maximum.x = maxf(maximum.x, b.x)
		maximum.y = maxf(maximum.y, b.y)
		found = true
	if found and maximum.x > minimum.x and maximum.y > minimum.y:
		return Rect2(minimum, maximum - minimum)
	return Rect2(Vector2.ZERO, Vector2(1280.0, 656.0))

func _show_world(index: int) -> void:
	if world_records.is_empty():
		return
	current_world_index = clampi(index, 0, world_records.size() - 1)
	var definition: Dictionary = _active_world_definitions[current_world_index] if _active_world_definitions.size() == world_records.size() else WORLD_DEFINITIONS[current_world_index]
	var record: Dictionary = world_records[current_world_index]
	map_image.texture = record.get("texture") as Texture2D
	var locked := bool(definition.locked)
	map_image.material = _grayscale_material() if locked else null
	var typed_landmarks: Array[Dictionary] = []
	for landmark in record.get("landmarks", []):
		if landmark is Dictionary:
			typed_landmarks.append(landmark)
	annotations.configure(typed_landmarks, record.get("source_size", Vector2.ZERO), record.get("center", Vector2.ZERO), float(record.get("zoom", 1.0)), pixel_font)
	title_label.text = "WORLD MAP PREVIEW"
	subtitle_label.text = String(definition.subtitle)
	world_name_label.text = String(definition.name)
	status_label.text = String(definition.status)
	status_label.add_theme_color_override("font_color", GREEN if not locked else MUTED)
	hint_label.text = String(definition.hint)
	left_button.visible = current_world_index > 0
	right_button.visible = current_world_index < world_records.size() - 1
	select_world_button.disabled = (_load_selection_mode or _new_game_selection_mode) and locked
	select_world_button.visible = _load_selection_mode or _new_game_selection_mode
	select_world_button.text = "START" if _new_game_selection_mode else "VIEW SAVED GAMES"
	_apply_layout_style(frame.size.y / 540.0)
	print("WORLD_MAP_PAGE index=%d name=%s locked=%s scene=%s landmarks=%s previous=%s next=%s" % [current_world_index, String(definition.name), str(locked), String(definition.scene), str(record.get("landmarks", [])), str(left_button.visible), str(right_button.visible)])
	_write_report()

func _navigate(delta: int) -> void:
	if world_records.is_empty():
		return
	var next_index := current_world_index + delta
	if next_index < 0 or next_index >= world_records.size():
		return
	if _page_transition != null and _page_transition.is_running():
		_page_transition.kill()
	var page_items: Array[CanvasItem] = [map_panel, world_name_label, status_label, hint_label]
	for item in page_items:
		item.modulate.a = 0.38
	_show_world(next_index)
	_page_transition = create_tween()
	_page_transition.set_parallel(true)
	for item in page_items:
		_page_transition.tween_property(item, "modulate:a", 1.0, 0.14).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)


func _select_current_world() -> void:
	if (not _load_selection_mode and not _new_game_selection_mode) or world_records.is_empty():
		return
	if current_world_index < 0 or current_world_index >= _active_world_definitions.size():
		return
	var definition: Dictionary = _active_world_definitions[current_world_index]
	if bool(definition.get("locked", true)):
		return
	layer.visible = false
	if _new_game_selection_mode:
		new_game_world_selected.emit(String(definition.get("key", "")), String(definition.get("scene", "")))
	else:
		load_world_selected.emit(String(definition.get("key", "")))

func _grayscale_material() -> ShaderMaterial:
	var shader := Shader.new()
	shader.code = """
	shader_type canvas_item;
	void fragment() {
		vec4 sample_color = texture(TEXTURE, UV) * COLOR;
		float gray = dot(sample_color.rgb, vec3(0.299, 0.587, 0.114));
		float dimmed = clamp(gray * 0.88 + 0.05, 0.0, 1.0);
		COLOR = vec4(vec3(dimmed), sample_color.a);
	}
	"""
	var material := ShaderMaterial.new()
	material.shader = shader
	return material

func _close_preview() -> void:
	layer.visible = false
	if _load_selection_mode:
		load_selection_cancelled.emit()
	elif _new_game_selection_mode:
		new_game_selection_cancelled.emit()
	else:
		print("WORLD_MAP_PREVIEW_CLOSED returned_to_registration=true progression_unchanged=true")

func _write_report() -> void:
	if not is_initialized and world_records.is_empty():
		return
	var entry := _current_world_report()
	entry["layout"] = last_layout_report
	var file := FileAccess.open(OUTPUT_REPORT, FileAccess.WRITE)
	if file != null:
		file.store_string(JSON.stringify(entry, "	"))
		file.close()

func _current_world_report() -> Dictionary:
	var record: Dictionary = world_records[current_world_index] if not world_records.is_empty() else {}
	var definition: Dictionary = _active_world_definitions[current_world_index] if current_world_index < _active_world_definitions.size() else (WORLD_DEFINITIONS[current_world_index] if current_world_index < WORLD_DEFINITIONS.size() else {})
	return {
		"world_index": current_world_index,
		"world_name": definition.get("name", ""),
		"locked": definition.get("locked", false),
		"source_scene": definition.get("scene", ""),
		"landmarks": record.get("landmarks", []),
		"show_previous": left_button.visible,
		"show_next": right_button.visible,
		"progression_mutated": false
	}

func _layout_geometry(safe: Rect2, frame_rect: Rect2) -> Dictionary:
	var controls := {
		"title": title_label.get_global_rect(),
		"subtitle": subtitle_label.get_global_rect(),
		"map": map_panel.get_global_rect(),
		"left": left_button.get_global_rect(),
		"right": right_button.get_global_rect(),
		"world": world_name_label.get_global_rect(),
		"status": status_label.get_global_rect(),
		"hint": hint_label.get_global_rect(),
		"indicators": indicators.get_global_rect()
	}
	if select_world_button.visible:
		controls["select"] = select_world_button.get_global_rect()
	if close_button != null:
		controls["close"] = close_button.get_global_rect()
	var inside := true
	for name in controls:
		if not safe.encloses(controls[name]) or not frame_rect.encloses(controls[name]):
			inside = false
	var no_overlap: bool = not controls["map"].intersects(controls["left"]) and not controls["map"].intersects(controls["right"])
	no_overlap = no_overlap and not controls["title"].intersects(controls.get("close", Rect2()))
	no_overlap = no_overlap and not controls["subtitle"].intersects(controls.get("close", Rect2()))
	no_overlap = no_overlap and not controls["map"].intersects(controls["world"])
	no_overlap = no_overlap and not controls["map"].intersects(controls.get("close", Rect2()))
	no_overlap = no_overlap and not controls["world"].intersects(controls["status"])
	no_overlap = no_overlap and not controls["status"].intersects(controls["hint"])
	no_overlap = no_overlap and not controls["hint"].intersects(controls["indicators"])
	if controls.has("select"):
		no_overlap = no_overlap and not controls["hint"].intersects(controls["select"]) and not controls["select"].intersects(controls["indicators"])
	no_overlap = no_overlap and not controls["left"].intersects(controls["right"])
	return {"viewport": str(overlay_root.size), "safe": str(safe), "frame": str(frame_rect), "controls": controls, "inside_safe_frame": inside, "no_layout_overlap": no_overlap}

func _frames(count: int) -> void:
	for index in count:
		await get_tree().process_frame
