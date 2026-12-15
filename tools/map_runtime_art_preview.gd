extends Node

## Isolated runtime preview harness. It composes its map layers from the source
## world's TileMapLayer atlas cells and uses scene coordinates for live markers.
@export_enum("minimap", "expanded") var preview_mode := "minimap"
@export_enum("Default", "oakleaf", "city_of_knowledge", "pinehill") var preview_world_key := "Default"
@export var gameplay_hud_only := false
@export var keep_running_after_capture := false
@export var preview_viewport_size := Vector2i.ZERO

const OUTPUT_DIR := "res://map-preview-output/final"
const GAMEPLAY_HUD_OUTPUT_DIR := "res://map-preview-output/ui-polish-20261215-owner-minimap"
const PROFILE := {"student_id":"99990001", "parent_id":"999900", "player_name":"Map Preview Hero", "grade_level":"Grade 1", "gender":"male"}
const GOLD := Color("#e4b747")
const PALE := Color("#fff0c7")
const NAVY := Color("#061432")
const RED := Color("#ed5147")
const BLUE := Color("#64c9ff")

var selected_index := 0
var world_root: Node2D
var player: Node2D
var last_player_position := Vector2.INF
var last_player_animation := ""
var quest_target := Vector2.ZERO
var npc_nodes: Array[Node2D] = []
var bandit_nodes: Array[Node2D] = []
var world_bounds := Rect2(Vector2.ZERO, Vector2.ONE)
var map_texture: Texture2D
var map_canvas: RuntimeMapCanvas
var settings_scene_instance: Control
var close_button: Button
var action_button_preview: Control
var overlay_layer: CanvasLayer
var backdrop: TextureRect
var backdrop_tint: ColorRect
var minimap_input: Control

const RuntimeMapCanvas := preload("res://scripts/runtime_map_canvas.gd")

func _ready() -> void:
	_apply_preview_viewport()
	call_deferred("_build_preview")

func _process(_delta: float) -> void:
	if map_canvas == null or player == null or not is_instance_valid(player):
		return
	var current_player_position := player.global_position
	var current_animation := _current_player_animation()
	if not current_animation.is_empty() and current_animation != last_player_animation:
		map_canvas.player_heading = _heading_from_animation(current_animation)
	last_player_animation = current_animation
	if last_player_position != Vector2.INF and current_player_position.distance_to(last_player_position) > 0.2:
		map_canvas.player_heading = (current_player_position - last_player_position).normalized()
	last_player_position = current_player_position
	map_canvas.player_position = current_player_position
	map_canvas.npcs = _positions_for(npc_nodes)
	map_canvas.bandits = _active_bandit_positions()
	map_canvas.queue_redraw()
	if minimap_input != null and map_canvas.mode == "minimap":
		minimap_input.position = map_canvas.minimap_rect.position
		minimap_input.size = map_canvas.minimap_rect.size

func _apply_preview_viewport() -> void:
	var requested := Vector2i.ZERO
	var width := OS.get_environment("MAP_PREVIEW_WIDTH")
	var height := OS.get_environment("MAP_PREVIEW_HEIGHT")
	if width.is_valid_int() and height.is_valid_int():
		requested = Vector2i(width.to_int(), height.to_int())
	else:
		requested = preview_viewport_size
	if requested.x >= 640 and requested.y >= 360:
		var render_viewport := get_viewport()
		if render_viewport is SubViewport:
			# The editor's embedded game window has a host-controlled size. The
			# responsive preview fixtures render into an isolated SubViewport so
			# their saved captures use the requested device ratio exactly.
			(render_viewport as SubViewport).size = requested
		else:
			DisplayServer.window_set_size(requested, get_tree().root.get_window_id())

func _build_preview() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUTPUT_DIR))
	_isolate_local_runtime()
	selected_index = _selected_world_index()
	var spec: Dictionary = MapArtworkComposer.WORLD_SPECS[selected_index]
	var game_state := get_node_or_null("/root/GameState")
	if game_state != null and game_state.has_method("start_new_game"):
		game_state.start_new_game(PROFILE, false)
	var packed_world := load(String(spec.scene)) as PackedScene
	var bounds_world := packed_world.instantiate() as Node2D if packed_world != null else null
	if bounds_world == null:
		push_error("Unable to inspect the selected playable world bounds.")
		get_tree().quit(1)
		return
	_freeze_scene_scripts(bounds_world, true)
	var bounds_helper := MapArtworkComposer.new()
	world_bounds = bounds_helper._world_bounds(bounds_world)
	bounds_world.free()
	bounds_helper.free()
	map_texture = load(String(spec.navigation)) as Texture2D
	if map_texture == null or world_bounds.size.x <= 0.0 or world_bounds.size.y <= 0.0:
		push_error("Approved navigation artwork or playable world bounds are unavailable.")
		get_tree().quit(1)
		return
	_load_playable_world(String(spec.scene), game_state)
	await _frames(8)
	if gameplay_hud_only:
		var hud_preview_passed := await _capture_gameplay_hud(spec)
		if not keep_running_after_capture:
			get_tree().quit(0 if hud_preview_passed else 1)
		return
	var background_image := get_viewport().get_texture().get_image()
	var background := ImageTexture.create_from_image(background_image)
	_create_overlay(background, String(spec.key), String(spec.name), 5)
	await _frames(3)
	if OS.get_environment("MAP_PREVIEW_INTERACTION_TEST") == "1":
		await _exercise_map_interaction()
	if OS.get_environment("MAP_PREVIEW_MARKER_TEST") == "1":
		await _exercise_dynamic_markers()
	var tag := OS.get_environment("MAP_PREVIEW_CAPTURE_TAG")
	if tag.is_empty():
		tag = "%s-%s" % [preview_mode, String(spec.key)]
	await _frames(3)
	await RenderingServer.frame_post_draw
	if not _validate_layout_geometry():
		get_tree().quit(1)
		return
	var output := "%s/%s.png" % [OUTPUT_DIR, tag]
	var image := get_viewport().get_texture().get_image()
	var error := image.save_png(ProjectSettings.globalize_path(output))
	_write_capture_report(output, image.get_size(), spec, error)
	print("MAP_RUNTIME_PREVIEW=PASS mode=%s world=%s player=%s quest=%s npcs=%d bandits=%d bounds=%s screenshot=%s error=%s" % [preview_mode, String(spec.key), str(player.global_position if player != null else Vector2.ZERO), str(quest_target), npc_nodes.size(), bandit_nodes.size(), str(world_bounds), output, str(error)])
	get_tree().quit(0 if error == OK else 1)

func _validate_layout_geometry() -> bool:
	var view := Rect2(Vector2.ZERO, get_viewport().get_visible_rect().size)
	var settings_rect := Rect2()
	if preview_mode == "expanded":
		var content := map_canvas._frame_content_rect(map_canvas.frame_rect)
		var close_rect := close_button.get_global_rect() if close_button != null else Rect2()
		if not view.encloses(map_canvas.frame_rect) or not content.encloses(map_canvas.expanded_map_rect):
			push_error("Expanded map or ornamental frame escaped its responsive viewport/content area.")
			return false
		if close_button == null or not content.encloses(close_rect) or close_rect.intersects(map_canvas.expanded_map_rect):
			push_error("Original close control escaped the blue content area or overlaps the map.")
			return false
	else:
		if not view.encloses(map_canvas.minimap_rect):
			push_error("Circular minimap escaped the responsive viewport.")
			return false
		if settings_scene_instance != null:
			var settings_button := settings_scene_instance.get_node_or_null("Settings-Logo-Button") as Control
			if settings_button != null:
				# This original button is a viewport-anchored Control placed below
				# the world's Camera2D. Reconstruct its viewport rectangle from its
				# scene anchors/offsets, avoiding the world-camera global transform.
				settings_rect = _settings_button_viewport_rect(settings_button, view.size)
		if settings_rect.size.x > 0.0 and map_canvas.minimap_rect.intersects(settings_rect):
			push_error("Minimap overlaps the original Settings button.")
			return false
		var center := map_canvas.minimap_rect.get_center()
		var title_width := map_canvas.pixel_font.get_string_size(String(MapArtworkComposer.WORLD_SPECS[selected_index].name).to_upper(), HORIZONTAL_ALIGNMENT_LEFT, -1, 8).x
		var helper_width := map_canvas.pixel_font.get_string_size("TAP MAP TO EXPAND", HORIZONTAL_ALIGNMENT_LEFT, -1, 6).x
		var title_rect := Rect2(Vector2(center.x - title_width * 0.5, map_canvas.minimap_rect.end.y + 7.0), Vector2(title_width, 13.0))
		var helper_rect := Rect2(Vector2(center.x - helper_width * 0.5, map_canvas.minimap_rect.end.y + 20.0), Vector2(helper_width, 11.0))
		if not view.encloses(title_rect) or not view.encloses(helper_rect):
			push_error("Minimap labels escaped the responsive viewport.")
			return false
		if action_button_preview != null:
			var action_rect := _canvas_rect(action_button_preview)
			if title_rect.intersects(action_rect) or helper_rect.intersects(action_rect) or map_canvas.minimap_rect.intersects(action_rect):
				push_error("Minimap or its labels overlap the existing Action control.")
				return false
	print("MAP_LAYOUT_GEOMETRY=PASS mode=%s viewport=%s map=%s settings=%s action=%s close=%s" % [preview_mode, str(view.size), str(map_canvas.expanded_map_rect if preview_mode == "expanded" else map_canvas.minimap_rect), str(settings_rect if preview_mode == "minimap" else Rect2()), str(_canvas_rect(action_button_preview) if action_button_preview != null else Rect2()), str(close_button.get_global_rect() if close_button != null else Rect2())])
	return true

func _canvas_rect(control: Control) -> Rect2:
	# get_global_rect() is in the control's canvas; world controls may be under
	# a camera/canvas transform while the preview overlay is in viewport space.
	var transform := control.get_global_transform_with_canvas()
	var corners: Array[Vector2] = [
		transform * Vector2.ZERO,
		transform * Vector2(control.size.x, 0.0),
		transform * control.size,
		transform * Vector2(0.0, control.size.y),
	]
	var minimum := corners[0]
	var maximum := corners[0]
	for corner in corners:
		minimum.x = minf(minimum.x, corner.x)
		minimum.y = minf(minimum.y, corner.y)
		maximum.x = maxf(maximum.x, corner.x)
		maximum.y = maxf(maximum.y, corner.y)
	return Rect2(minimum, maximum - minimum)

func _settings_button_viewport_rect(button: Control, viewport_size: Vector2) -> Rect2:
	var origin := Vector2(viewport_size.x * button.anchor_left + button.offset_left, viewport_size.y * button.anchor_top + button.offset_top)
	return Rect2(origin, button.size)

func _exercise_dynamic_markers() -> void:
	var old_player := player.global_position
	var old_heading := map_canvas.player_heading
	var old_npc := npc_nodes[0].global_position if not npc_nodes.is_empty() else Vector2.ZERO
	var old_bandit := bandit_nodes[0].global_position if not bandit_nodes.is_empty() else Vector2.ZERO
	player.global_position = old_player + Vector2(16.0, 0.0)
	if not npc_nodes.is_empty():
		npc_nodes[0].global_position = old_npc + Vector2(16.0, 0.0)
	if not bandit_nodes.is_empty():
		bandit_nodes[0].global_position = old_bandit + Vector2(16.0, 0.0)
	await _frames(2)
	var passed := is_equal_approx(map_canvas.player_position.x, old_player.x + 16.0) and map_canvas.player_heading.is_equal_approx(Vector2.RIGHT)
	var navigation_center := map_canvas.world_to_navigation_screen(world_bounds.get_center())
	var minimap_center := Vector2(80.0, 80.0)
	passed = passed and navigation_center.distance_to(map_canvas.expanded_map_rect.get_center()) < 1.0
	passed = passed and map_canvas.world_to_minimap_screen(map_canvas.player_position, minimap_center, 50.0, false).distance_to(minimap_center) < 0.01
	if not npc_nodes.is_empty():
		passed = passed and is_equal_approx(map_canvas.npcs[0].x, old_npc.x + 16.0)
	if not bandit_nodes.is_empty():
		passed = passed and is_equal_approx(map_canvas.bandits[0].x, old_bandit.x + 16.0)
	var old_bandit_count := map_canvas.bandits.size()
	if not bandit_nodes.is_empty():
		bandit_nodes[0].hide()
		await _frames(2)
		passed = passed and map_canvas.bandits.size() == old_bandit_count - 1
		bandit_nodes[0].show()
	player.global_position = old_player
	map_canvas.player_heading = old_heading
	var player_sprite := player.find_child("AnimatedSprite2D", true, false) as AnimatedSprite2D
	var original_animation := player_sprite.animation if player_sprite != null else &""
	if player_sprite != null and player_sprite.sprite_frames != null and player_sprite.sprite_frames.has_animation("walk_left"):
		player_sprite.animation = &"walk_left"
		await _frames(2)
		passed = passed and map_canvas.player_heading.is_equal_approx(Vector2.LEFT)
		player_sprite.animation = original_animation
		await _frames(2)
		map_canvas.player_heading = old_heading
	if not npc_nodes.is_empty():
		npc_nodes[0].global_position = old_npc
	if not bandit_nodes.is_empty():
		bandit_nodes[0].global_position = old_bandit
	await _frames(2)
	if passed:
		print("MAP_MARKER_DYNAMICS=PASS player=PASS direction_from_motion_and_facing=PASS npc=PASS bandit=PASS defeated_bandit_removed=PASS remaining_count=PASS shared_world_coordinate_mapping=PASS")
	else:
		push_error("Player, NPC, or bandit marker did not follow its actual world node.")

func _exercise_map_interaction() -> void:
	if map_canvas.mode == "minimap":
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = true
		event.position = map_canvas.minimap_rect.get_center()
		Input.parse_input_event(event)
		await _frames(2)
		if map_canvas.mode != "expanded":
			push_error("Minimap activation failed to open the expanded map.")
			return
	if not await _close_to_minimap(true):
		return
	var touch := InputEventScreenTouch.new()
	touch.index = 7
	touch.pressed = true
	touch.position = map_canvas.minimap_rect.get_center()
	Input.parse_input_event(touch)
	await _frames(2)
	if map_canvas.mode != "expanded":
		push_error("Touch activation failed to open the expanded map.")
		return
	if not await _close_to_minimap(false):
		return
	print("MAP_INTERACTION=PASS minimap_mouse_tap=PASS minimap_touch_tap=PASS close_touch=PASS close_mouse=PASS returns_to_minimap=PASS")

func _close_to_minimap(use_touch: bool) -> bool:
	if close_button == null:
		push_error("Expanded-map close control was not created from the existing Settings button.")
		return false
	var point := close_button.get_global_rect().get_center()
	if use_touch:
		var touch_down := InputEventScreenTouch.new()
		touch_down.index = 11
		touch_down.pressed = true
		touch_down.position = point
		Input.parse_input_event(touch_down)
		await _frames(1)
		var touch_up := InputEventScreenTouch.new()
		touch_up.index = 11
		touch_up.pressed = false
		touch_up.position = point
		Input.parse_input_event(touch_up)
	else:
		var mouse_down := InputEventMouseButton.new()
		mouse_down.button_index = MOUSE_BUTTON_LEFT
		mouse_down.pressed = true
		mouse_down.position = point
		Input.parse_input_event(mouse_down)
		await _frames(1)
		var mouse_up := InputEventMouseButton.new()
		mouse_up.button_index = MOUSE_BUTTON_LEFT
		mouse_up.pressed = false
		mouse_up.position = point
		Input.parse_input_event(mouse_up)
	await _frames(2)
	if map_canvas.mode != "minimap":
		push_error("Expanded-map close did not restore the minimap.")
		return false
	return true

func _isolate_local_runtime() -> void:
	for singleton in ["RemoteSync", "HttpApi", "QuestionProvider"]:
		var node := get_node_or_null("/root/" + singleton)
		if node != null:
			node.free()
	var input_manager := get_node_or_null("/root/InputManager")
	if input_manager != null and input_manager.has_method("clear_mobile_state"):
		input_manager.clear_mobile_state()
	var game_state := get_node_or_null("/root/GameState")
	if game_state != null:
		game_state.set_script(load("res://tools/preservation_regression_state.gd"))

func _load_playable_world(scene_path: String, game_state: Node) -> void:
	var packed := load(scene_path) as PackedScene
	if packed == null:
		push_error("Playable world scene could not load: " + scene_path)
		return
	world_root = packed.instantiate() as Node2D
	world_root.name = "ActualPlayableWorldPreview"
	_freeze_scene_scripts(world_root, true)
	get_viewport().add_child(world_root)
	if get_viewport() == get_tree().root:
		get_tree().current_scene = world_root
	var player_scene_path := String(game_state.call("get_player_scene_path")) if game_state != null and game_state.has_method("get_player_scene_path") else "res://player/male_player.tscn"
	var player_packed := load(player_scene_path) as PackedScene
	if player_packed != null:
		player = player_packed.instantiate() as Node2D
		player.name = "Player"
		_freeze_scene_scripts(player, false)
		# Keep only the production camera implementation active in this isolated
		# preview. Other Player scripts remain detached to avoid gameplay/API side
		# effects while verifying expanded tablet viewport behavior.
		var camera := player.get_node_or_null("Camera2D") as Camera2D
		if camera != null:
			camera.set_script(load("res://scripts/player_camera.gd"))
		world_root.add_child(player)
		var spawn := world_bounds.get_center()
		if game_state != null and game_state.has_method("get_scene_fallback_spawn"):
			spawn = game_state.call("get_scene_fallback_spawn", scene_path)
		player.global_position = spawn
		if camera != null:
			camera.position_smoothing_enabled = false
			camera.make_current()
	var hud_scene := load("res://ui/game_hud.tscn") as PackedScene
	if hud_scene != null:
		var hud := hud_scene.instantiate()
		hud.set_meta("preview_world_root", world_root)
		world_root.add_child(hud)
	var controls_scene := load("res://ui/mobile_controls.tscn") as PackedScene
	if controls_scene != null:
		var controls := controls_scene.instantiate()
		world_root.add_child(controls)
		action_button_preview = controls.get_node_or_null("Root/ActionMargin/ActionPanel/ActionButton") as Control
	var settings_packed := load("res://scenes/Settings-Ingame/settings_ingame.tscn") as PackedScene
	if settings_packed != null:
		settings_scene_instance = settings_packed.instantiate() as Control
		world_root.add_child(settings_scene_instance)
		var popup := settings_scene_instance.get_node_or_null("SettingsPopup") as CanvasItem
		if popup != null:
			popup.visible = false
	_collect_world_markers(world_root, scene_path)
	print("MAP_WORLD_SOURCE scene=%s bounds=%s spawn=%s settings_button=existing-scene-button" % [scene_path, str(world_bounds), str(player.global_position if player != null else Vector2.ZERO)])

func _collect_world_markers(world: Node2D, scene_path: String) -> void:
	npc_nodes.clear()
	bandit_nodes.clear()
	quest_target = world_bounds.get_center()
	for node in world.find_children("*", "Node2D", true, false):
		var node2d := node as Node2D
		var key := node.name.to_lower()
		if (key.contains("bandit") or key.contains("enemy")) and not key.contains("trigger"):
			bandit_nodes.append(node2d)
		elif (key.contains("npc") or key.contains("villager") or key.contains("adult-male")) and not key.contains("house") and not key.contains("collision") and not key.contains("area"):
			npc_nodes.append(node2d)
	if scene_path == "res://scenes/oak_leaf_village.tscn":
		var oak_quest := world.find_child("Go-to-City-of-Knowledge", true, false) as Node2D
		if oak_quest != null:
			quest_target = oak_quest.global_position
	elif scene_path == "res://scenes/city_of_knowledge.tscn":
		var school := world.find_child("SchoolDoor", true, false) as Node2D
		if school != null:
			quest_target = school.global_position
	else:
		var city_exit := world.find_child("Pinehill-to-City-of-Knowledge", true, false) as Node2D
		if city_exit != null:
			quest_target = city_exit.global_position

func _freeze_scene_scripts(root: Node, hide_canvas_layers: bool) -> void:
	var nodes: Array[Node] = [root]
	nodes.append_array(root.find_children("*", "", true, false))
	for node in nodes:
		node.process_mode = Node.PROCESS_MODE_DISABLED
		node.set_process(false)
		node.set_physics_process(false)
		node.set_process_input(false)
		node.set_process_unhandled_input(false)
		if node.get_script() != null:
			node.set_script(null)
		if hide_canvas_layers and node is CanvasLayer:
			(node as CanvasLayer).visible = false

func _create_overlay(background_texture: Texture2D, key: String, label: String, inset: int) -> void:
	overlay_layer = CanvasLayer.new()
	overlay_layer.name = "LocalRuntimeMapOverlay"
	overlay_layer.layer = 90
	add_child(overlay_layer)
	backdrop = TextureRect.new()
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	backdrop.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	backdrop.stretch_mode = TextureRect.STRETCH_SCALE
	backdrop.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	backdrop.texture = background_texture
	backdrop.visible = preview_mode == "expanded"
	backdrop.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var blur := Shader.new()
	blur.code = "shader_type canvas_item; void fragment(){ vec2 d=TEXTURE_PIXEL_SIZE*1.4; vec4 c=texture(TEXTURE,UV)*4.0; c+=texture(TEXTURE,UV+vec2(d.x,0.0))*2.0; c+=texture(TEXTURE,UV-vec2(d.x,0.0))*2.0; c+=texture(TEXTURE,UV+vec2(0.0,d.y))*2.0; c+=texture(TEXTURE,UV-vec2(0.0,d.y))*2.0; c+=texture(TEXTURE,UV+d)+texture(TEXTURE,UV-d); c+=texture(TEXTURE,UV+vec2(d.x,-d.y))+texture(TEXTURE,UV+vec2(-d.x,d.y)); COLOR=c/16.0; }"
	var blur_material := ShaderMaterial.new()
	blur_material.shader = blur
	backdrop.material = blur_material
	overlay_layer.add_child(backdrop)
	backdrop_tint = ColorRect.new()
	backdrop_tint.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	backdrop_tint.color = Color(0.015, 0.025, 0.07, 0.44)
	backdrop_tint.mouse_filter = Control.MOUSE_FILTER_STOP
	backdrop_tint.visible = preview_mode == "expanded"
	overlay_layer.add_child(backdrop_tint)
	map_canvas = RuntimeMapCanvas.new()
	map_canvas.name = "MapCanvas"
	map_canvas.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	map_canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	map_canvas.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	map_canvas.mode = preview_mode
	map_canvas.map_texture = map_texture
	map_canvas.map_bounds = world_bounds
	map_canvas.world_key = key
	map_canvas.world_label = label
	map_canvas.player_position = player.global_position if player != null else world_bounds.get_center()
	map_canvas.player_heading = _initial_player_heading()
	last_player_animation = _current_player_animation()
	last_player_position = map_canvas.player_position
	map_canvas.quest_position = quest_target
	map_canvas.npcs = _positions_for(npc_nodes)
	map_canvas.bandits = _active_bandit_positions()
	map_canvas.map_inset = float(inset)
	map_canvas.pixel_font = load("res://Font/PressStart2P.ttf") as Font
	map_canvas.frame_texture = load("res://Images/popup.png") as Texture2D
	overlay_layer.add_child(map_canvas)
	if preview_mode == "minimap":
		minimap_input = Control.new()
		minimap_input.name = "MinimapTapTarget"
		minimap_input.mouse_filter = Control.MOUSE_FILTER_STOP
		minimap_input.gui_input.connect(_on_minimap_gui_input)
		overlay_layer.add_child(minimap_input)
	var settings_packed := load("res://scenes/Settings-Ingame/settings_ingame.tscn") as PackedScene
	if settings_packed != null and preview_mode == "expanded":
		var settings := settings_packed.instantiate()
		close_button = (settings.get_node_or_null("SettingsPopup/TextureRect/X") as Button).duplicate(0) if settings.get_node_or_null("SettingsPopup/TextureRect/X") is Button else null
		settings.free()
	if close_button != null:
		close_button.name = "OriginalSettingsGoldX"
		close_button.tooltip_text = "Close map"
		close_button.focus_mode = Control.FOCUS_NONE
		close_button.pressed.connect(_close_expanded)
		overlay_layer.add_child(close_button)
		_position_close_button()
		get_viewport().size_changed.connect(_position_close_button)
	map_canvas.resized.connect(_position_close_button)
	map_canvas.queue_redraw()
	await get_tree().process_frame
	if minimap_input != null and map_canvas.mode == "minimap":
		minimap_input.position = map_canvas.minimap_rect.position
		minimap_input.size = map_canvas.minimap_rect.size

func _open_expanded() -> void:
	if map_canvas == null:
		return
	map_canvas.mode = "expanded"
	backdrop.visible = true
	backdrop_tint.visible = true
	if minimap_input != null:
		minimap_input.visible = false
	if close_button == null:
		var scene := load("res://scenes/Settings-Ingame/settings_ingame.tscn") as PackedScene
		var instance := scene.instantiate() if scene != null else null
		var original := instance.get_node_or_null("SettingsPopup/TextureRect/X") as Button if instance != null else null
		if original != null:
			close_button = original.duplicate(0) as Button
			close_button.name = "OriginalSettingsGoldX"
			close_button.tooltip_text = "Close map"
			close_button.focus_mode = Control.FOCUS_NONE
			close_button.pressed.connect(_close_expanded)
			overlay_layer.add_child(close_button)
		if instance != null:
			instance.free()
	if close_button != null:
		close_button.visible = true
		_position_close_button()
	map_canvas.queue_redraw()
	print("EXPANDED_MAP_OPEN world=%s markers=%d" % [map_canvas.world_key, map_canvas.npcs.size() + map_canvas.bandits.size() + 2])

func _close_expanded() -> void:
	if map_canvas == null:
		return
	map_canvas.mode = "minimap"
	backdrop.visible = false
	if backdrop_tint != null:
		backdrop_tint.visible = false
	if minimap_input != null:
		minimap_input.visible = true
	if close_button != null:
		close_button.visible = false
	map_canvas.queue_redraw()
	print("EXPANDED_MAP_CLOSED returned_to_minimap=true")

func _position_close_button() -> void:
	if close_button == null or map_canvas == null or map_canvas.mode != "expanded":
		return
	var safe := Rect2(Vector2.ZERO, get_viewport().get_visible_rect().size)
	var available := safe.size - Vector2(24.0, 16.0)
	var height := minf(available.y, 540.0)
	var width := minf(available.x, height * 1.58)
	height = minf(height, width / 1.50)
	var frame := Rect2((safe.size - Vector2(width, height)) * 0.5, Vector2(width, height))
	var content := Rect2(frame.position + Vector2(frame.size.x * 0.145, frame.size.y * 0.235), Vector2(frame.size.x * 0.71, frame.size.y * 0.61))
	var button_size := Vector2(maxf(38.0, minf(50.0, height * 0.09)), maxf(38.0, minf(50.0, height * 0.09)))
	close_button.size = button_size
	close_button.position = Vector2(content.end.x - button_size.x - 18.0 * (height / 540.0), content.position.y + 22.0 * (height / 540.0))
	close_button.z_index = 20

func _on_minimap_gui_input(event: InputEvent) -> void:
	var activate := false
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		activate = true
	elif event is InputEventScreenTouch and event.pressed:
		activate = true
	if activate:
		_open_expanded()
		minimap_input.accept_event()

func _positions_for(nodes: Array[Node2D]) -> Array[Vector2]:
	var result: Array[Vector2] = []
	for node in nodes:
		if is_instance_valid(node):
			result.append(node.global_position)
	return result

func _active_bandit_positions() -> Array[Vector2]:
	var result: Array[Vector2] = []
	for node in bandit_nodes:
		if not is_instance_valid(node) or node.is_queued_for_deletion() or not node.is_visible_in_tree():
			continue
		var scene_path := String(world_root.scene_file_path) if world_root != null else ""
		var encounter_id := _bandit_encounter_id(scene_path, String(node.name))
		var state := get_node_or_null("/root/GameState")
		var defeated := false
		if state != null and not encounter_id.is_empty():
			if scene_path == "res://scenes/oak_leaf_village.tscn" and state.has_method("is_oakleaf_encounter_defeated"):
				defeated = bool(state.call("is_oakleaf_encounter_defeated", encounter_id))
			elif state.has_method("is_progression_encounter_defeated"):
				defeated = bool(state.call("is_progression_encounter_defeated", encounter_id))
		if not defeated:
			result.append(node.global_position)
	return result

func _bandit_encounter_id(scene_path: String, node_name: String) -> String:
	var normalized_name := node_name.to_lower()
	if scene_path == "res://scenes/oak_leaf_village.tscn":
		if normalized_name == "boss-bandit":
			return "oakleaf_boss_bandit"
		for index in 5:
			var actor_name := "bandits" if index == 0 else "bandits%d" % (index + 1)
			if normalized_name == actor_name:
				return "oakleaf_bandits%d" % (index + 1)
	elif scene_path == "res://scenes/city_of_knowledge.tscn":
		for index in 5:
			var actor_name := "bandits" if index == 0 else "bandits%d" % (index + 1)
			if normalized_name == actor_name:
				return "deep_forest_bandits%d" % (index + 1)
	elif scene_path == "res://scenes/2nd Village/Pinehill Village.tscn":
		for index in 4:
			var actor_name := "bandits" if index == 0 else "bandits%d" % (index + 1)
			if normalized_name == actor_name:
				return "pinehill_bandits%d" % (index + 1)
	return ""

func _initial_player_heading() -> Vector2:
	return _heading_from_animation(_current_player_animation())

func _current_player_animation() -> String:
	if player == null:
		return ""
	for node in player.find_children("*", "AnimatedSprite2D", true, false):
		return String((node as AnimatedSprite2D).animation).to_lower()
	return ""

func _heading_from_animation(animation: String) -> Vector2:
	var normalized := animation.to_lower()
	if normalized.contains("left"):
		return Vector2.LEFT
	if normalized.contains("right"):
		return Vector2.RIGHT
	if normalized.contains("up"):
		return Vector2.UP
	return Vector2.DOWN

func _selected_world_index() -> int:
	var value := preview_world_key if preview_world_key != "Default" else OS.get_environment("MAP_PREVIEW_WORLD")
	match value.to_lower():
		"city", "city_of_knowledge", "city-of-knowledge": return 1
		"pinehill", "pinehill_village": return 2
		_: return 0


func _capture_gameplay_hud(spec: Dictionary) -> bool:
	var active_world: Node = world_root if world_root != null else get_tree().current_scene
	var hud := active_world.get_node_or_null("GameHUD") as CanvasLayer if active_world != null else null
	if hud == null:
		push_error("Gameplay HUD preview could not find the real GameHUD instance.")
		return false
	var map_canvas := hud.get("_map_canvas") as Control
	if map_canvas == null:
		push_error("Gameplay HUD did not create a world navigation map: %s" % String(hud.get("_map_unavailable_reason")))
		return false
	var failures: Array[String] = []
	var viewport_size := get_viewport().get_visible_rect().size
	var viewport_rect := Rect2(Vector2.ZERO, viewport_size)
	var minimap_rect: Rect2 = map_canvas.get("minimap_rect")
	var bandit_label := hud.get("_bandit_count_label") as Label
	var enemy_summary_panel := hud.get("_enemy_summary_panel") as Control
	var enemy_world_label := hud.get("_enemy_world_label") as Label
	var player_camera := active_world.find_child("Camera2D", true, false) as Camera2D if active_world != null else null
	var location_panel := hud.get("_location_panel") as Control
	var tap_target := hud.get("_map_tap_target") as Control
	var time_panel := hud.get_node_or_null("TimeMargin/TimePanel") as Control
	var quest_panel := hud.get_node_or_null("QuestGuide") as Control
	var experience_panel := hud.get_node_or_null("ExperienceStatusPanel") as Control
	var experience_labels := hud.get_node_or_null("ExperienceStatusPanel/ExperienceStatusContent/ExperienceStatusLabels") as HBoxContainer
	var experience_level_label := hud.get_node_or_null("ExperienceStatusPanel/ExperienceStatusContent/ExperienceStatusLabels/LevelLabel") as Label
	var experience_value_label := hud.get_node_or_null("ExperienceStatusPanel/ExperienceStatusContent/ExperienceStatusLabels/ExperienceValueLabel") as Label
	var experience_bar := hud.get_node_or_null("ExperienceStatusPanel/ExperienceStatusContent/ExperienceProgressBar") as ProgressBar
	var settings_button := hud.get_node_or_null("Settings-Ingame/Settings-Logo-Button") as Control
	var movement_control := active_world.find_child("MovementMargin", true, false) as Control if active_world != null else null
	var action_control := active_world.find_child("ActionButton", true, false) as Control if active_world != null else null
	if String(map_canvas.get("mode")) != "minimap":
		failures.append("Gameplay map did not start in minimap mode.")
	if String(map_canvas.get("world_key")) != String(spec.key):
		failures.append("Gameplay map used the wrong world key.")
	if not viewport_rect.encloses(minimap_rect):
		failures.append("Circular minimap is outside the full-screen viewport.")
	if bandit_label == null or not bandit_label.is_visible_in_tree() or not viewport_rect.encloses(bandit_label.get_global_rect()):
		failures.append("Enemy count is missing or outside the viewport.")
	if enemy_summary_panel == null or not enemy_summary_panel.is_visible_in_tree() or not viewport_rect.encloses(enemy_summary_panel.get_global_rect()):
		failures.append("World/enemy summary panel is missing or outside the viewport.")
	if enemy_world_label == null or enemy_world_label.text != String(spec.name).to_upper():
		failures.append("World label does not match the active world.")
	if quest_panel != null:
		var quest_rect := quest_panel.get_global_rect()
		if absf(minimap_rect.position.y - quest_rect.position.y) > 1.0 or quest_rect.intersects(minimap_rect):
			failures.append("Minimap is not aligned beside the Current Quest top row.")
	if settings_button != null:
		var settings_rect := _settings_button_viewport_rect(settings_button, viewport_size)
		if minimap_rect.intersects(settings_rect):
			failures.append("Raised minimap overlaps the existing Settings button.")
	if enemy_summary_panel != null and enemy_summary_panel.get_global_rect().intersects(minimap_rect):
		failures.append("World/enemy summary overlaps the minimap.")
	if enemy_summary_panel != null and action_control != null and enemy_summary_panel.get_global_rect().intersects(action_control.get_global_rect()):
		failures.append("World/enemy summary overlaps the ACT touch area.")
	if location_panel == null or not location_panel.is_visible_in_tree() or not viewport_rect.encloses(location_panel.get_global_rect()):
		failures.append("Current location indicator is missing or outside the viewport.")
	if tap_target == null or not tap_target.get_global_rect().size.is_equal_approx(minimap_rect.size):
		failures.append("Minimap touch target does not match the visible map circle.")
	if time_panel != null and quest_panel != null and time_panel.get_global_rect().intersects(quest_panel.get_global_rect()):
		failures.append("Quest and time HUD panels overlap.")
	if experience_panel == null or not experience_panel.is_visible_in_tree() or not viewport_rect.encloses(experience_panel.get_global_rect()):
		failures.append("Level/EXP progress panel is missing or outside the gameplay viewport.")
	if experience_level_label == null or not experience_level_label.text.begins_with("LEVEL "):
		failures.append("Player level is missing from the gameplay HUD.")
	if experience_value_label == null or not experience_value_label.text.ends_with(" EXP"):
		failures.append("Current/required EXP is missing from the gameplay HUD.")
	if experience_labels == null or experience_level_label == null or experience_value_label == null:
		failures.append("Level and EXP do not expose a horizontal label group.")
	else:
		var labels_rect := experience_labels.get_global_rect()
		var level_rect := experience_level_label.get_global_rect()
		var value_rect := experience_value_label.get_global_rect()
		if not (experience_labels is HBoxContainer) or absf(level_rect.get_center().y - value_rect.get_center().y) > 1.0 or level_rect.end.x + 1.0 > value_rect.position.x:
			failures.append("LEVEL and EXP are not side-by-side on one centered line.")
		if experience_panel != null and absf(labels_rect.get_center().x - experience_panel.get_global_rect().get_center().x) > 1.0:
			failures.append("Level/EXP labels are not centered in their panel.")
	if experience_bar != null and experience_labels != null:
		var bar_rect := experience_bar.get_global_rect()
		if bar_rect.position.y < experience_labels.get_global_rect().end.y or experience_panel == null or absf(bar_rect.get_center().x - experience_panel.get_global_rect().get_center().x) > 1.0:
			failures.append("EXP progress bar is not centered beneath the one-line labels.")
	if experience_panel != null and time_panel != null and experience_panel.get_global_rect().intersects(time_panel.get_global_rect()):
		failures.append("Level/EXP panel overlaps the time card.")
	if experience_panel != null and quest_panel != null and experience_panel.get_global_rect().intersects(quest_panel.get_global_rect()):
		failures.append("Level/EXP panel overlaps the quest card.")
	if experience_panel != null and movement_control != null:
		if experience_panel.position.y < movement_control.get_global_rect().end.y + 7.0 or experience_panel.get_global_rect().intersects(movement_control.get_global_rect()):
			failures.append("Level/EXP panel is not positioned below the movement pad.")
	var experience_gain := hud.get_node_or_null("ExperienceGainLabel") as Control
	if experience_gain != null and movement_control != null and experience_gain.get_global_rect().intersects(movement_control.get_global_rect()):
		failures.append("EXP reward toast overlaps the movement touch area.")
	var canvas_bandits: Array = map_canvas.get("bandits")
	var captured_bandit_marker_count: int = canvas_bandits.size()
	var captured_npc_marker_count: int = (map_canvas.get("npcs") as Array).size()
	var captured_enemy_count_label := bandit_label.text if bandit_label != null else ""
	if bandit_label != null and bandit_label.text != "ENEMIES: %d LEFT" % canvas_bandits.size():
		failures.append("Enemy count text does not match active gated combatant markers.")
	var screenshot_path := "%s/%s-%dx%d.png" % [GAMEPLAY_HUD_OUTPUT_DIR, String(spec.key), int(viewport_size.x), int(viewport_size.y)]
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(GAMEPLAY_HUD_OUTPUT_DIR))
	await RenderingServer.frame_post_draw
	var image := get_viewport().get_texture().get_image()
	var save_error := image.save_png(ProjectSettings.globalize_path(screenshot_path))
	var original_mode: Variant = GameState.get_mode()
	hud.call("_open_gameplay_map")
	await _frames(2)
	if String(map_canvas.get("mode")) != "expanded":
		failures.append("Map tap did not expand the live gameplay map.")
	GameState.set_mode(GameState.GameMode.BATTLE)
	hud.call("_update_gameplay_map_hud")
	if map_canvas.visible or String(map_canvas.get("mode")) != "minimap":
		failures.append("Gameplay map stayed open during battle mode.")
	if location_panel != null and location_panel.visible:
		failures.append("Location indicator remained visible during battle mode.")
	GameState.set_mode(original_mode)
	hud.call("_update_gameplay_map_hud")
	if not map_canvas.visible:
		failures.append("Gameplay map did not return after leaving battle mode.")
	var report := {
		"world": String(spec.key),
		"scene": String(spec.scene),
		"viewport": viewport_size,
		"window_size": DisplayServer.window_get_size(),
		"camera_zoom": player_camera.zoom if player_camera != null else Vector2.ZERO,
		"navigation_art": String(spec.navigation),
		"map_mode": String(map_canvas.get("mode")),
		"player_marker_visible": bool(map_canvas.get("show_player_marker")),
		"quest_marker_visible": bool(map_canvas.get("show_quest_marker")),
		"npc_marker_count": captured_npc_marker_count,
		"bandit_marker_count": captured_bandit_marker_count,
		"enemy_count_label": captured_enemy_count_label,
		"world_label": enemy_world_label.text if enemy_world_label != null else "",
		"enemy_summary_rect": enemy_summary_panel.get_global_rect() if enemy_summary_panel != null else Rect2(),
		"location_label": String((hud.get("_location_label") as Label).text) if hud.get("_location_label") is Label else "",
		"experience_level": experience_level_label.text if experience_level_label != null else "",
		"experience_progress": experience_value_label.text if experience_value_label != null else "",
		"experience_panel_rect": experience_panel.get_global_rect() if experience_panel != null else Rect2(),
		"minimap_rect": minimap_rect,
		"screenshot": screenshot_path,
		"save_error": save_error,
		"failures": failures,
	}
	var report_path := screenshot_path.get_basename() + ".json"
	var report_file := FileAccess.open(report_path, FileAccess.WRITE)
	if report_file != null:
		report_file.store_string(JSON.stringify(report, "\t"))
		report_file.close()
	if save_error != OK:
		failures.append("Gameplay HUD screenshot could not be written.")
	if not failures.is_empty():
		for failure in failures:
			push_error(failure)
		print("GAMEPLAY_HUD_PREVIEW=FAIL world=%s viewport=%s errors=%d screenshot=%s" % [String(spec.key), str(viewport_size), failures.size(), screenshot_path])
		return false
	print("GAMEPLAY_HUD_PREVIEW=PASS world=%s viewport=%s bandits=%d npcs=%d screenshot=%s" % [String(spec.key), str(viewport_size), captured_bandit_marker_count, captured_npc_marker_count, screenshot_path])
	return true

func _write_capture_report(path: String, size: Vector2i, spec: Dictionary, result: Error) -> void:
	var settings_button_rect := Rect2()
	if settings_scene_instance != null:
		var settings_button := settings_scene_instance.get_node_or_null("Settings-Logo-Button") as Control
		if settings_button != null:
			settings_button_rect = _settings_button_viewport_rect(settings_button, Vector2(size))
	var close_rect := close_button.get_global_rect() if close_button != null and close_button.visible else Rect2()
	var marker_rect := map_canvas.expanded_map_rect if map_canvas.mode == "expanded" else map_canvas.minimap_rect
	var report := {
		"mode": preview_mode,
		"world": spec.get("key", ""),
		"source_scene": spec.get("scene", ""),
		"viewport": size,
		"world_bounds": world_bounds,
		"map_screen_rect": marker_rect,
		"frame_screen_rect": map_canvas.frame_rect,
		"ornamental_content_rect": map_canvas._frame_content_rect(map_canvas.frame_rect) if map_canvas.mode == "expanded" else Rect2(),
		"close_button_rect": close_rect,
		"existing_settings_button_rect": settings_button_rect,
		"player_world": player.global_position if player != null else Vector2.ZERO,
		"quest_world": quest_target,
		"player_normalized_world": Vector2((player.global_position.x - world_bounds.position.x) / world_bounds.size.x, (player.global_position.y - world_bounds.position.y) / world_bounds.size.y) if player != null else Vector2.ZERO,
		"npc_markers": _positions_for(npc_nodes),
		"bandit_markers": _positions_for(bandit_nodes),
		"screenshot": path,
		"save_error": result
	}
	var report_name := path.get_file().get_basename()
	var file := FileAccess.open("%s/%s-report.json" % [OUTPUT_DIR, report_name], FileAccess.WRITE)
	if file != null:
		file.store_string(JSON.stringify(report, "\t"))
		file.close()

func _frames(count: int) -> void:
	for _index in count:
		await get_tree().process_frame
