extends Node

@export_enum("minimap", "expanded", "registration") var preview_mode: String = "minimap"

const OAK := "res://scenes/oak_leaf_village.tscn"
const CITY := "res://scenes/city_of_knowledge.tscn"
const PINEHILL := "res://scenes/2nd Village/Pinehill Village.tscn"
const PROFILE := {"student_id":"99990001", "parent_id":"999900", "player_name":"Map Preview Hero", "grade_level":"Grade 1", "gender":"male"}
const OUTPUT_DIR := "res://map-preview-output"
const GOLD := Color(0.95, 0.82, 0.44, 1.0)
const PALE := Color(0.95, 0.94, 0.83, 1.0)
const NAVY := Color(0.025, 0.045, 0.13, 0.96)
const RED := Color(0.92, 0.24, 0.20, 1.0)
const GREEN := Color(0.58, 0.86, 0.50, 1.0)
const MUTED := Color(0.70, 0.73, 0.83, 1.0)

var game_state: Node
var player_position := Vector2(0, 0)
var quest_position := Vector2(0, 0)
var bandit_positions: Array[Vector2] = []

class MapCanvas extends Control:
	var mode := "minimap"
	var font: Font
	var frame_texture: Texture2D
	var map_data: Dictionary = {}
	var blur_texture: Texture2D
	var world_cards: Array[Dictionary] = []
	var player_world := Vector2.ZERO
	var quest_world := Vector2.ZERO
	var bandit_world: Array[Vector2] = []
	var minimap_rect := Rect2()
	var expanded_rect := Rect2()
	var registration_cards: Array[Rect2] = []
	var close_rect := Rect2()
	var safe_rect := Rect2()

	func _draw() -> void:
		match mode:
			"minimap": _draw_minimap()
			"expanded": _draw_expanded()
			"registration": _draw_registration()

	func _draw_minimap() -> void:
		var usable := _safe_view_rect()
		safe_rect = usable
		var diameter := minf(164.0, minf(usable.size.y * 0.31, usable.size.x * 0.18))
		var margin_right := maxf(18.0, size.x * 0.028)
		var top := maxf(usable.position.y + 76.0, usable.position.y + usable.size.y * 0.168)
		var map_rect := Rect2(Vector2(usable.end.x - margin_right - diameter, top), Vector2(diameter, diameter))
		minimap_rect = map_rect.grow(9.0)
		var center := map_rect.get_center()
		var radius := map_rect.size.x * 0.5
		draw_circle(center, radius + 9, Color(0.025, 0.035, 0.09, 0.94))
		var texture := map_data.get("texture") as Texture2D
		if texture != null:
			draw_texture_rect(texture, map_rect, false, Color.WHITE)
		var marker_scale := diameter / 164.0
		_draw_world_marker(map_rect, player_world, "player", true, marker_scale)
		_draw_world_marker(map_rect, quest_world, "quest", true, marker_scale)
		for marker in bandit_world:
			_draw_world_marker(map_rect, marker, "bandit", true, marker_scale)
		draw_arc(center, radius + 5.0 * marker_scale, 0.0, TAU, 80, GOLD, maxf(1.5, 3.0 * marker_scale), true)
		draw_arc(center, radius - 3.0 * marker_scale, 0.0, TAU, 80, Color(0.28, 0.56, 0.91, 1.0), maxf(1.0, 1.5 * marker_scale), true)
		for tick in 8:
			var angle := TAU * float(tick) / 8.0
			var outer := center + Vector2(cos(angle), sin(angle)) * (radius + 4.0 * marker_scale)
			var inner := center + Vector2(cos(angle), sin(angle)) * (radius - (9.0 if tick % 2 == 0 else 5.0) * marker_scale)
			draw_line(outer, inner, GOLD, maxf(1.0, 1.5 * marker_scale), true)
		_draw_text_center("OAKLEAF", Vector2(center.x, map_rect.end.y + 16.0 * marker_scale), maxi(5, roundi(8.0 * marker_scale)), GOLD)
		_draw_text_center("TAP MAP TO EXPAND", Vector2(center.x, map_rect.end.y + 30.0 * marker_scale), maxi(5, roundi(6.0 * marker_scale)), PALE)

	func _draw_expanded() -> void:
		var frame := _frame_rect()
		var scale_factor := _frame_scale(frame)
		if frame_texture != null:
			draw_texture_rect(frame_texture, frame, false, Color.WHITE)
		var map_rect := _expanded_map_rect(frame)
		expanded_rect = map_rect
		var texture := map_data.get("texture") as Texture2D
		if texture != null:
			draw_texture_rect(texture, map_rect, false, Color.WHITE)
		draw_rect(map_rect, GOLD, false, 2.0, false)
		_draw_world_marker(map_rect, player_world, "player", false, scale_factor)
		_draw_world_marker(map_rect, quest_world, "quest", false, scale_factor)
		for marker in bandit_world:
			_draw_world_marker(map_rect, marker, "bandit", false, scale_factor)
		_draw_text_center("OAKLEAF VILLAGE", Vector2(frame.position.x + frame.size.x * 0.50, frame.position.y + 145.0 * scale_factor), _font_size(11, scale_factor), GOLD)
		_draw_legend(frame)

	func _draw_registration() -> void:
		var frame := _frame_rect()
		var scale_factor := _frame_scale(frame)
		if frame_texture != null:
			draw_texture_rect(frame_texture, frame, false, Color.WHITE)
		_draw_text_center("WORLD MAP PREVIEW", Vector2(frame.position.x + frame.size.x * 0.50, frame.position.y + 145.0 * scale_factor), _font_size(11, scale_factor), GOLD)
		_draw_text_center("YOUR JOURNEY BEGINS IN OAKLEAF", Vector2(frame.position.x + frame.size.x * 0.50, frame.position.y + 164.0 * scale_factor), _font_size(7, scale_factor), PALE)
		var card_width := 174.0 * scale_factor
		var card_height := 212.0 * scale_factor
		var gap := 10.0 * scale_factor
		var total := card_width * 3.0 + gap * 2.0
		var left := frame.position.x + (frame.size.x - total) * 0.5
		var top := frame.position.y + 181.0 * scale_factor
		registration_cards.clear()
		for index in mini(3, world_cards.size()):
			var card_rect := Rect2(Vector2(left + float(index) * (card_width + gap), top), Vector2(card_width, card_height))
			registration_cards.append(card_rect)
			var card := world_cards[index]
			draw_rect(card_rect, Color(0.025, 0.055, 0.16, 0.96), true)
			draw_rect(card_rect, GOLD if index == 0 else Color(0.46, 0.51, 0.65, 1.0), false, maxf(1.0, 1.5 * scale_factor))
			var thumb_rect := Rect2(card_rect.position + Vector2(7, 8) * scale_factor, Vector2(card_rect.size.x - 14.0 * scale_factor, 105.0 * scale_factor))
			var thumb := card.get("texture") as Texture2D
			if thumb != null:
				draw_texture_rect(thumb, thumb_rect, false, Color.WHITE)
			draw_rect(thumb_rect, GOLD, false, maxf(1.0, scale_factor))
			_draw_text_center(String(card.get("title", "WORLD")), Vector2(card_rect.get_center().x, card_rect.position.y + 133.0 * scale_factor), _font_size(7, scale_factor), GOLD)
			var status := String(card.get("status", "LOCKED"))
			var status_color := GREEN if index == 0 else MUTED
			_draw_text_center(status, Vector2(card_rect.get_center().x, card_rect.position.y + 156.0 * scale_factor), _font_size(7, scale_factor), status_color)
			_draw_text_center(String(card.get("detail", "")), Vector2(card_rect.get_center().x, card_rect.position.y + 180.0 * scale_factor), _font_size(5, scale_factor), PALE)
			if index > 0:
				_draw_lock(Vector2(card_rect.end.x - 19.0 * scale_factor, card_rect.position.y + 20.0 * scale_factor), scale_factor)
			else:
				draw_circle(Vector2(card_rect.end.x - 19.0 * scale_factor, card_rect.position.y + 20.0 * scale_factor), 5.5 * scale_factor, GREEN)
				draw_arc(Vector2(card_rect.end.x - 19.0 * scale_factor, card_rect.position.y + 20.0 * scale_factor), 8.0 * scale_factor, 0, TAU, 24, GOLD, maxf(1.0, scale_factor))
		_draw_text_center("PREVIEW ONLY  •  CLOSE TO RETURN TO PROFILE", Vector2(frame.get_center().x, frame.end.y - 126.0 * scale_factor), _font_size(6, scale_factor), PALE)

	func _frame_rect() -> Rect2:
		var usable := _safe_view_rect()
		safe_rect = usable
		var height := minf(usable.size.y - 4.0, 540.0)
		var width := height * 1.5
		if width > usable.size.x - 32.0:
			width = maxf(1.0, usable.size.x - 32.0)
			height = width / 1.5
		return Rect2(usable.position + (usable.size - Vector2(width, height)) * 0.5, Vector2(width, height))

	func _safe_view_rect() -> Rect2:
		var view := Rect2(Vector2.ZERO, size)
		if not OS.has_feature("android") and not OS.has_feature("ios"):
			return view
		var safe_area := DisplayServer.get_display_safe_area()
		var window_position := DisplayServer.window_get_position()
		var window_size := DisplayServer.window_get_size()
		if safe_area.size.x <= 0 or safe_area.size.y <= 0 or window_size.x <= 0 or window_size.y <= 0:
			return view
		var ratio := Vector2(size.x / float(window_size.x), size.y / float(window_size.y))
		var local_safe := Rect2(Vector2(safe_area.position - window_position) * ratio, Vector2(safe_area.size) * ratio)
		var clipped := view.intersection(local_safe)
		return clipped if clipped.size.x > 0 and clipped.size.y > 0 else view

	func _frame_scale(frame: Rect2) -> float:
		return frame.size.y / 540.0

	func _font_size(base_size: int, scale_factor: float) -> int:
		return maxi(5, roundi(float(base_size) * scale_factor))

	func _expanded_map_rect(frame: Rect2) -> Rect2:
		var scale_factor := _frame_scale(frame)
		return Rect2(frame.position + Vector2(132.0, 166.0) * scale_factor, Vector2(546.0, 208.0) * scale_factor)

	func _draw_legend(frame: Rect2) -> void:
		var scale_factor := _frame_scale(frame)
		var y := frame.position.y + 389.0 * scale_factor
		var x := frame.position.x + 145.0 * scale_factor
		_draw_player_icon(Vector2(x, y - 2.0 * scale_factor), 5.0 * scale_factor)
		draw_string(font, Vector2(x + 12.0 * scale_factor, y + 2.0 * scale_factor), "PLAYER", HORIZONTAL_ALIGNMENT_LEFT, -1, _font_size(6, scale_factor), PALE)
		x += 116.0 * scale_factor
		_draw_quest_icon(Vector2(x, y - 2.0 * scale_factor), 5.0 * scale_factor)
		draw_string(font, Vector2(x + 12.0 * scale_factor, y + 2.0 * scale_factor), "QUEST", HORIZONTAL_ALIGNMENT_LEFT, -1, _font_size(6, scale_factor), PALE)
		x += 108.0 * scale_factor
		_draw_bandit_icon(Vector2(x, y - 2.0 * scale_factor), 5.0 * scale_factor)
		draw_string(font, Vector2(x + 12.0 * scale_factor, y + 2.0 * scale_factor), "BANDITS", HORIZONTAL_ALIGNMENT_LEFT, -1, _font_size(6, scale_factor), PALE)
		

	func _draw_world_marker(map_rect: Rect2, world_position: Vector2, kind: String, clip_circle: bool, marker_scale: float = 1.0) -> void:
		if map_data.is_empty():
			return
		var center_world: Vector2 = map_data.get("center", Vector2.ZERO)
		var view_size: Vector2 = map_data.get("view_size", Vector2(1, 1))
		var zoom: float = float(map_data.get("zoom", 1.0))
		var image_point := (world_position - center_world) * zoom + view_size * 0.5
		var point := map_rect.position + Vector2(image_point.x / view_size.x * map_rect.size.x, image_point.y / view_size.y * map_rect.size.y)
		if clip_circle:
			var center := map_rect.get_center()
			var radius := map_rect.size.x * 0.5 - 12.0
			var delta := point - center
			if delta.length() > radius:
				point = center + delta.normalized() * radius
		else:
			point.x = clampf(point.x, map_rect.position.x + 5, map_rect.end.x - 5)
			point.y = clampf(point.y, map_rect.position.y + 5, map_rect.end.y - 5)
		match kind:
			"player": _draw_player_icon(point, (7.0 if clip_circle else 9.0) * marker_scale)
			"quest":
				if clip_circle:
					draw_line(map_rect.get_center(), point, GOLD, maxf(1.0, 1.4 * marker_scale), true)
				_draw_quest_icon(point, (6.0 if clip_circle else 8.0) * marker_scale)
			"bandit": _draw_bandit_icon(point, (5.0 if clip_circle else 7.0) * marker_scale)

	func _draw_player_icon(point: Vector2, radius: float) -> void:
		draw_circle(point, radius + 2.0, Color(0.02, 0.03, 0.08, 0.95))
		draw_colored_polygon(PackedVector2Array([point + Vector2(0, -radius), point + Vector2(radius * 0.72, radius * 0.72), point, point + Vector2(-radius * 0.72, radius * 0.72)]), GOLD)
		draw_arc(point, radius + 1.2, 0, TAU, 24, PALE, 1.0, true)

	func _draw_quest_icon(point: Vector2, radius: float) -> void:
		draw_circle(point, radius + 3, Color(0.02, 0.03, 0.08, 0.95))
		draw_colored_polygon(PackedVector2Array([point + Vector2(0, -radius), point + Vector2(radius, 0), point + Vector2(0, radius), point + Vector2(-radius, 0)]), GOLD)
		draw_circle(point, maxf(1.5, radius * 0.28), Color(0.16, 0.24, 0.48, 1.0))

	func _draw_bandit_icon(point: Vector2, radius: float) -> void:
		draw_circle(point, radius + 2.5, Color(0.02, 0.03, 0.08, 0.95))
		draw_colored_polygon(PackedVector2Array([point + Vector2(0, -radius), point + Vector2(radius, 0), point + Vector2(0, radius), point + Vector2(-radius, 0)]), RED)
		draw_line(point + Vector2(-radius * 0.35, -radius * 0.35), point + Vector2(radius * 0.35, radius * 0.35), PALE, 1.0, true)
		draw_line(point + Vector2(radius * 0.35, -radius * 0.35), point + Vector2(-radius * 0.35, radius * 0.35), PALE, 1.0, true)

	func _draw_lock(center: Vector2, scale_factor: float = 1.0) -> void:
		draw_rect(Rect2(center + Vector2(-5, -1) * scale_factor, Vector2(10, 8) * scale_factor), MUTED, true)
		draw_arc(center + Vector2(0, -1) * scale_factor, 4.0 * scale_factor, PI, TAU, 16, MUTED, maxf(1.0, 1.5 * scale_factor), true)

	func _draw_text_center(text: String, center: Vector2, font_size: int, color: Color) -> void:
		if font == null:
			return
		var text_size := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size)
		draw_string(font, Vector2(center.x - text_size.x * 0.5, center.y + text_size.y * 0.32), text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, color)

func _ready() -> void:
	_apply_preview_viewport()
	call_deferred("_run_preview")

func _apply_preview_viewport() -> void:
	var width_text := OS.get_environment("MAP_PREVIEW_WIDTH")
	var height_text := OS.get_environment("MAP_PREVIEW_HEIGHT")
	if not width_text.is_valid_int() or not height_text.is_valid_int():
		return
	var requested := Vector2i(width_text.to_int(), height_text.to_int())
	if requested.x < 640 or requested.y < 360:
		push_warning("Ignoring preview dimensions below the responsive test minimum: %s" % str(requested))
		return
	DisplayServer.window_set_size(requested, get_tree().root.get_window_id())

func _run_preview() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUTPUT_DIR))
	_isolate_runtime()
	if preview_mode == "registration":
		await _registration_preview()
	else:
		await _gameplay_preview()
	await _frames(8)
	await RenderingServer.frame_post_draw
	var image := get_viewport().get_texture().get_image()
	var filename := "%s/preview-%s.png" % [OUTPUT_DIR, preview_mode]
	var save_error := image.save_png(ProjectSettings.globalize_path(filename))
	var report := FileAccess.open(OUTPUT_DIR + "/preview-report.txt", FileAccess.WRITE)
	if report != null:
		var overlay := get_node_or_null("LocalMapPreviewOverlay") as CanvasLayer
		var canvas := overlay.get_node_or_null("MapPreviewCanvas") as MapCanvas if overlay != null else null
		var close := overlay.get_node_or_null("X") as Button if overlay != null else null
		var frame_report := "none"
		var map_report := "none"
		var card_report := "none"
		var close_report := "none"
		var safe_report := "none"
		if canvas != null:
			frame_report = str(canvas._frame_rect())
			map_report = str(canvas.expanded_rect if preview_mode == "expanded" else canvas.minimap_rect)
			card_report = str(canvas.registration_cards)
			safe_report = str(canvas.safe_rect)
		if close != null:
			close_report = str(close.get_global_rect())
		report.store_string("mode=%s\nviewport=%s\nsafe=%s\nframe=%s\nmap=%s\ncards=%s\nclose=%s\nimage=%s\n" % [preview_mode, str(image.get_size()), safe_report, frame_report, map_report, card_report, close_report, filename])
		report.close()
	print("MAP_PREVIEW_CAPTURED mode=%s file=%s size=%s error=%s" % [preview_mode, filename, str(image.get_size()), str(save_error)])
	if preview_mode == "minimap" or save_error != OK:
		get_tree().quit(0 if save_error == OK else 1)

func _isolate_runtime() -> void:
	for singleton_name in ["RemoteSync", "HttpApi", "QuestionProvider"]:
		var singleton := get_node_or_null("/root/" + singleton_name)
		if singleton != null:
			singleton.free()
	game_state = get_node("/root/GameState")
	game_state.set_script(load("res://tools/preservation_regression_state.gd"))
	var input_manager := get_node_or_null("/root/InputManager")
	if input_manager != null:
		input_manager.clear_mobile_state()

func _gameplay_preview() -> void:
	game_state.start_new_game(PROFILE, false)
	if game_state.tasks.size() > game_state.CITY_OF_KNOWLEDGE_TASK_INDEX:
		game_state.current_task_index = game_state.CITY_OF_KNOWLEDGE_TASK_INDEX
		game_state.current_quest = String(game_state.tasks[game_state.current_task_index].get("quest_text", "Go to the City of Knowledge School."))
	var world: Node2D = (load(OAK) as PackedScene).instantiate() as Node2D
	world.name = "ActualOakleafGameplayPreview"
	world.set_script(null)
	_freeze_map_scene(world)
	get_tree().root.add_child(world)
	get_tree().current_scene = world
	var player_scene_path: String = game_state.get_player_scene_path()
	var player: Node2D = (load(player_scene_path) as PackedScene).instantiate() as Node2D
	player.name = "PreviewPlayerCharacter"
	world.add_child(player)
	player.global_position = game_state.get_scene_fallback_spawn(OAK)
	player.set_process(false)
	player.set_physics_process(false)
	var player_camera := player.get_node_or_null("Camera2D") as Camera2D
	if player_camera != null:
		player_camera.set_process(false)
		player_camera.set_physics_process(false)
		player_camera.position_smoothing_enabled = false
		player_camera.make_current()
	var hud: CanvasLayer = (load("res://ui/game_hud.tscn") as PackedScene).instantiate() as CanvasLayer
	hud.name = "GameHUD"
	world.add_child(hud)
	var controls: CanvasLayer = (load("res://ui/mobile_controls.tscn") as PackedScene).instantiate() as CanvasLayer
	controls.name = "MobileControls"
	world.add_child(controls)
	await _frames(12)
	player_position = player.global_position
	var quest_node := world.get_node_or_null("Go-to-City-of-Knowledge") as Node2D
	quest_position = quest_node.global_position if quest_node != null else Vector2(1210, 285)
	for bandit_name in ["Bandits", "Bandits2", "Bandits3", "Bandits4", "Bandits5", "Boss-Bandit"]:
		var bandit := world.get_node_or_null(bandit_name) as Node2D
		if bandit != null:
			bandit_positions.append(bandit.global_position)
	var blurred := await _capture_texture()
	var focus := await _create_map_view(OAK, Vector2i(320, 320), player_position, 0.72, true)
	if preview_mode == "expanded":
		focus = await _create_map_view(OAK, Vector2i(546, 232), Vector2(640, 312), 0.42, false)
	_add_overlay(focus, blurred, [])
func _registration_preview() -> void:
	var registration: Node = (load("res://scenes/new_game_scene.tscn") as PackedScene).instantiate()
	registration.name = "ActualNewGameRegistrationPreview"
	get_tree().root.add_child(registration)
	get_tree().current_scene = registration
	await _frames(30)
	var form: Node = registration.get_node_or_null("TextureRect2")
	if form != null:
		for step_name in ["GenderSelect", "StudentParentId", "NameGradeSelect"]:
			var step := form.get_node_or_null(step_name) as CanvasItem
			if step != null:
				step.visible = step_name == "NameGradeSelect"
	var fade := registration.get_node_or_null("Fade") as CanvasItem
	if fade != null:
		fade.visible = false
	await _frames(4)
	var blurred := await _capture_texture()
	var cards: Array[Dictionary] = []
	var world_definitions := [
		{"title":"OAKLEAF", "status":"START WORLD", "detail":"AVAILABLE", "path":OAK},
		{"title":"CITY OF KNOWLEDGE", "status":"LOCKED", "detail":"AFTER OAKLEAF", "path":CITY},
		{"title":"PINEHILL", "status":"LOCKED", "detail":"AFTER THE CITY", "path":PINEHILL},
	]
	for definition in world_definitions:
		var data := await _create_map_view(String(definition.path), Vector2i(320, 176), Vector2.ZERO, 0.0, false)
		cards.append({"title":definition.title, "status":definition.status, "detail":definition.detail, "texture":data.texture})
	_add_overlay({}, blurred, cards)

func _add_overlay(map_data: Dictionary, blurred: Texture2D, cards: Array[Dictionary]) -> void:
	var layer := CanvasLayer.new()
	layer.name = "LocalMapPreviewOverlay"
	layer.layer = 90
	add_child(layer)
	if preview_mode != "minimap" and blurred != null:
		var backdrop := TextureRect.new()
		backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		backdrop.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		backdrop.stretch_mode = TextureRect.STRETCH_SCALE
		backdrop.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
		backdrop.texture = blurred
		var shader := Shader.new()
		shader.code = """
		shader_type canvas_item;
		uniform float blur_radius = 2.0;
		void fragment() {
			vec2 d = TEXTURE_PIXEL_SIZE * blur_radius;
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
		material.shader = shader
		backdrop.material = material
		layer.add_child(backdrop)
		var tint := ColorRect.new()
		tint.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		tint.color = Color(0.025, 0.045, 0.13, 0.44)
		layer.add_child(tint)
	var canvas := MapCanvas.new()
	canvas.mode = preview_mode
	canvas.name = "MapPreviewCanvas"
	canvas.font = load("res://Font/PressStart2P.ttf")
	canvas.frame_texture = load("res://Images/popup.png")
	canvas.map_data = map_data
	canvas.blur_texture = blurred
	canvas.world_cards = cards
	canvas.player_world = player_position
	canvas.quest_world = quest_position
	canvas.bandit_world = bandit_positions
	canvas.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	canvas.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	layer.add_child(canvas)
	if preview_mode == "minimap":
		return
	var settings := preload("res://scenes/Settings-Ingame/settings_ingame.tscn").instantiate()
	var close := settings.get_node("SettingsPopup/TextureRect/X").duplicate(0) as Button
	settings.free()
	layer.add_child(close)
	close.focus_mode = Control.FOCUS_NONE
	_position_map_close_button(close, canvas)
	canvas.resized.connect(_position_map_close_button.bind(close, canvas))
	close.pressed.connect(_close_preview.bind(layer))
	close.gui_input.connect(_touch_close.bind(close, layer))

func _position_map_close_button(button: Button, canvas: MapCanvas) -> void:
	var frame := canvas._frame_rect()
	var frame_scale := canvas._frame_scale(frame)
	button.position = frame.position + Vector2(602.0, 121.0) * frame_scale
	canvas.close_rect = Rect2(button.position, button.size)

var touch_id := -1

func _touch_close(event: InputEvent, button: Button, layer: CanvasLayer) -> void:
	if event is InputEventScreenTouch:
		if event.pressed and touch_id == -1:
			touch_id = event.index
		elif not event.pressed and event.index == touch_id:
			touch_id = -1
			if not event.canceled and Rect2(Vector2.ZERO, button.size).has_point(event.position):
				_close_preview(layer)
		button.accept_event()

func _close_preview(layer: CanvasLayer) -> void:
	if layer.visible:
		layer.hide()
		print("CLOSED ", preview_mode)
		layer.queue_free()

func _create_map_view(scene_path: String, target_size: Vector2i, center_override: Vector2, zoom_override: float, mask_circle: bool) -> Dictionary:
	var viewport := SubViewport.new()
	viewport.name = "PreviewMapViewport"
	viewport.size = target_size
	viewport.disable_3d = true
	viewport.transparent_bg = false
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	viewport.world_2d = World2D.new()
	add_child(viewport)
	var packed := load(scene_path) as PackedScene
	if packed == null:
		push_error("Could not load actual world scene for map preview: " + scene_path)
		return {}
	var world := packed.instantiate()
	world.set_script(null)
	world.name = "StaticActualWorldMap"
	_freeze_map_scene(world)
	viewport.add_child(world)
	var bounds := _world_bounds(world)
	var center := center_override if zoom_override > 0 else bounds.get_center()
	var zoom := zoom_override
	if zoom <= 0:
		zoom = minf(float(target_size.x) / maxf(1.0, bounds.size.x), float(target_size.y) / maxf(1.0, bounds.size.y)) * 0.91
	var camera := Camera2D.new()
	camera.name = "PreviewMapCamera"
	camera.zoom = Vector2(zoom, zoom)
	world.add_child(camera)
	camera.global_position = center
	camera.enabled = true
	camera.make_current()
	await _frames(6)
	await RenderingServer.frame_post_draw
	var image := viewport.get_texture().get_image()
	if mask_circle:
		image.convert(Image.FORMAT_RGBA8)
		var image_center := Vector2(image.get_size()) * 0.5
		var radius := minf(float(image.get_width()), float(image.get_height())) * 0.49
		for y in image.get_height():
			for x in image.get_width():
				if Vector2(x + 0.5, y + 0.5).distance_to(image_center) > radius:
					image.set_pixel(x, y, Color(0, 0, 0, 0))
	var texture := ImageTexture.create_from_image(image)
	var data := {"texture":texture, "center":center, "zoom":zoom, "view_size":Vector2(target_size), "bounds":bounds, "scene":scene_path}
	viewport.free()
	return data

func _freeze_map_scene(root: Node) -> void:
	root.process_mode = Node.PROCESS_MODE_DISABLED
	if root is CanvasItem:
		(root as CanvasItem).visible = true
	for node in root.find_children("*", "", true, false):
		node.process_mode = Node.PROCESS_MODE_DISABLED
		node.set_process(false)
		node.set_physics_process(false)
		node.set_process_input(false)
		if node is CanvasLayer:
			(node as CanvasLayer).visible = false
		if node.name in ["GameHUD", "MobileControls", "BattleLayer", "DialoguePanel", "CanvasLayer"] and node is CanvasItem:
			(node as CanvasItem).visible = false

func _world_bounds(root: Node) -> Rect2:
	var bounds_node := root.find_child("MapCameraBounds", true, false)
	if bounds_node != null and bounds_node.get("limit_right") != null:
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
	return Rect2(Vector2(0, -16), Vector2(1280, 656))

func _capture_texture() -> Texture2D:
	await RenderingServer.frame_post_draw
	var image := get_viewport().get_texture().get_image()
	return ImageTexture.create_from_image(image)

func _frames(count: int) -> void:
	for index in count:
		await get_tree().process_frame



