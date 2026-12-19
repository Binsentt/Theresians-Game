extends CanvasLayer

const MAIN_MENU_SCENE := "res://scenes/main_menu.tscn"
const SETTINGS_INGAME_SCENE := preload("res://scenes/Settings-Ingame/settings_ingame.tscn")
const RUNTIME_MAP_CANVAS := preload("res://scripts/runtime_map_canvas.gd")
const MAP_ARTWORK_COMPOSER := preload("res://tools/map_artwork_composer.gd")
const INTERIOR_MAP_COMPOSER := preload("res://scripts/interior_map_composer.gd")
const TIME_PANEL_RECT := Rect2(Vector2(14.0, 12.0), Vector2(164.0, 54.0))
const QUEST_MAX_WIDTH := 440.0
const QUEST_EDGE_MARGIN := 16.0
const MAP_REFRESH_INTERVAL_SECONDS := 0.12

@onready var time_panel: PanelContainer = $TimeMargin/TimePanel
@onready var time_header: Label = $TimeMargin/TimePanel/TimeContent/TimeHeader
@onready var time_label: Label = $TimeMargin/TimePanel/TimeContent/TimeLabel
@onready var quest_guide: PanelContainer = $QuestGuide
@onready var quest_label: Label = $QuestGuide/QuestContent/QuestLabel
@onready var quest_heading: Label = $QuestGuide/QuestContent/HeadingRow/Heading
@onready var game_over_overlay: Control = $GameOverOverlay
@onready var yes_button: Button = $GameOverOverlay/PanelContainer/VBoxContainer/ButtonsRow/YesButton
@onready var no_button: Button = $GameOverOverlay/PanelContainer/VBoxContainer/ButtonsRow/NoButton
@onready var time_margin: MarginContainer = $TimeMargin

var _last_time_visual_state := ""
var _time_panel_styles: Dictionary = {}
var _quest_normal_style: StyleBoxFlat
var _quest_achievement_style: StyleBoxFlat
var _last_quest_text := ""
var _last_achievement_state := false
var _quest_change_tween: Tween
var _last_city_unlocked := false
var _last_pinehill_unlocked := false
var _last_journey_complete := false
var _map_world_root: Node2D
var _map_player: Node2D
var _map_canvas: Control
var _map_backdrop: TextureRect
var _map_backdrop_tint: ColorRect
var _map_tap_target: Control
var _map_close_button: Button
var _bandit_count_label: Label
var _enemy_summary_panel: PanelContainer
var _enemy_world_label: Label
var _location_panel: PanelContainer
var _location_label: Label
var _map_npc_nodes: Array[Node2D] = []
var _map_bandit_nodes: Array[Node2D] = []
var _last_map_player_position := Vector2.INF
var _last_map_heading := Vector2.DOWN
var _map_unavailable_reason := ""
var _map_mode_tween: Tween
var _map_refresh_elapsed := MAP_REFRESH_INTERVAL_SECONDS
var _experience_panel: PanelContainer
var _experience_level_label: Label
var _experience_value_label: Label
var _experience_bar: ProgressBar
var _experience_gain_label: Label
var _experience_tween: Tween
var _experience_gain_tween: Tween


var _map_is_interior := false
var _map_bounds := Rect2()
var _map_exit_position := Vector2.INF
var _map_exit_node: Node2D
var _interior_world_bandit_count := 0
var _lives_game_over := false
var _game_over_retry_in_progress := false
var _game_over_return_in_progress := false

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_seed_progression_notification_state()
	_build_settings_overlay()
	_build_gameplay_map_hud()
	_build_hud_styles()
	_build_experience_hud()
	_update_quest_label()
	_update_playtime_label()
	game_over_overlay.visible = false
	if not get_viewport().size_changed.is_connected(_on_viewport_size_changed):
		get_viewport().size_changed.connect(_on_viewport_size_changed)

	if not GameState.quest_changed.is_connected(_on_quest_changed):
		GameState.quest_changed.connect(_on_quest_changed)
	if not GameState.experience_changed.is_connected(_on_experience_changed):
		GameState.experience_changed.connect(_on_experience_changed)
	if not GameState.task_state_changed.is_connected(_on_task_state_changed):
		GameState.task_state_changed.connect(_on_task_state_changed)
	if not GameState.game_over.is_connected(_on_game_over):
		GameState.game_over.connect(_on_game_over)
	if not GameState.time_limit_reached.is_connected(_on_time_limit_reached):
		GameState.time_limit_reached.connect(_on_time_limit_reached)
	if not yes_button.pressed.is_connected(_on_yes_button_pressed):
		yes_button.pressed.connect(_on_yes_button_pressed)
	if not no_button.pressed.is_connected(_on_no_button_pressed):
		no_button.pressed.connect(_on_no_button_pressed)
	# Seed the first QuestGuide layout synchronously so its wrapping Label never
	# exposes the one-pixel-width/full-height fallback between scene entry and
	# the first rendered frame.
	_layout_hud()
	_layout_game_over_overlay()
	await RenderingServer.frame_post_draw
	_layout_hud()
	_layout_game_over_overlay()

func _process(delta: float) -> void:
	_update_playtime_label()
	_map_refresh_elapsed += delta
	if _map_refresh_elapsed >= MAP_REFRESH_INTERVAL_SECONDS:
		_map_refresh_elapsed = 0.0
		_update_gameplay_map_hud()
	if _location_panel != null and _map_canvas != null:
		var map_is_visible := String(_map_canvas.get("mode")) == "minimap"
		var should_show_location := map_is_visible and GameState.get_mode() == GameState.GameMode.EXPLORATION and not bool(GameState.battle_active) and not _dialogue_ui_is_active()
		if _location_panel.visible != should_show_location:
			_location_panel.visible = should_show_location

func _seed_progression_notification_state() -> void:
	_last_city_unlocked = bool(GameState.city_of_knowledge_unlocked)
	_last_pinehill_unlocked = bool(GameState.pinehill_unlocked)
	_last_journey_complete = bool(GameState.journey_complete)


func _build_gameplay_map_hud() -> void:
	# The isolated responsive-preview harness renders the production HUD inside a
	# SubViewport, whose source world is provided explicitly at runtime. Normal
	# gameplay continues to use SceneTree.current_scene.
	var preview_world: Variant = get_meta("preview_world_root") if has_meta("preview_world_root") else null
	_map_world_root = preview_world as Node2D if preview_world is Node2D else get_tree().current_scene as Node2D
	if _map_world_root == null:
		_map_unavailable_reason = "No active world scene."
		return
	var scene_path := String(_map_world_root.scene_file_path).replace("\\", "/")
	var world_spec := _map_spec_for_scene(scene_path)
	if world_spec.is_empty():
		_map_unavailable_reason = "The active scene is not one of the three mapped worlds or supported interiors."
		return
	_map_is_interior = _is_interior_scene(scene_path)
	var interior_data: Dictionary = {}
	var navigation_texture: Texture2D
	var bounds: Rect2
	if _map_is_interior:
		interior_data = INTERIOR_MAP_COMPOSER.compose(_map_world_root)
		navigation_texture = interior_data.get("texture") as Texture2D
		bounds = interior_data.get("bounds", Rect2())
		_map_exit_node = _map_world_root.find_child("ExitDoor", true, false) as Node2D
		if _map_exit_node == null:
			_map_exit_node = _map_world_root.find_child("Interior-House Door", true, false) as Node2D
		_map_exit_position = interior_data.get("exit_position", Vector2.INF)
		_interior_world_bandit_count = _count_static_active_bandits(world_spec)
	else:
		navigation_texture = load(String(world_spec.get("navigation", ""))) as Texture2D
		var world_for_bounds: Node2D = _map_world_root if scene_path == String(world_spec.get("scene", "")) else _instantiate_static_world(String(world_spec.get("scene", "")))
		if world_for_bounds == null:
			_map_unavailable_reason = "World bounds could not be resolved."
			return
		var bounds_reader := MAP_ARTWORK_COMPOSER.new()
		bounds = bounds_reader._world_bounds(world_for_bounds)
		bounds_reader.free()
		if world_for_bounds != _map_world_root:
			world_for_bounds.free()
	_map_bounds = bounds
	if navigation_texture == null:
		_map_unavailable_reason = "Approved navigation artwork is unavailable."
		return
	if bounds.size.x <= 0.0 or bounds.size.y <= 0.0:
		_map_unavailable_reason = "Map bounds are invalid."
		return
	_map_player = _find_player_node(_map_world_root)
	_collect_live_map_nodes(_map_world_root)
	if _map_is_interior:
		_refresh_interior_world_enemy_count()

	_map_backdrop = TextureRect.new()
	_map_backdrop.name = "GameplayMapBlurredBackdrop"
	_map_backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_map_backdrop.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_map_backdrop.stretch_mode = TextureRect.STRETCH_SCALE
	_map_backdrop.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	_map_backdrop.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_map_backdrop.visible = false
	add_child(_map_backdrop)
	_map_backdrop_tint = ColorRect.new()
	_map_backdrop_tint.name = "GameplayMapBackdropTint"
	_map_backdrop_tint.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_map_backdrop_tint.color = Color(0.015, 0.025, 0.07, 0.48)
	_map_backdrop_tint.mouse_filter = Control.MOUSE_FILTER_STOP
	_map_backdrop_tint.visible = false
	add_child(_map_backdrop_tint)

	_map_canvas = RUNTIME_MAP_CANVAS.new() as Control
	_map_canvas.name = "GameplayNavigationMap"
	_map_canvas.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_map_canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_map_canvas.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_map_canvas.set("mode", "minimap")
	_map_canvas.set("map_texture", navigation_texture)
	_map_canvas.set("map_bounds", bounds)
	_map_canvas.set("world_key", String(world_spec.get("key", "")))
	_map_canvas.set("world_label", String(interior_data.get("label", world_spec.get("name", ""))))
	_map_canvas.set("show_exit_marker", _map_is_interior and _map_exit_position != Vector2.INF)
	_map_canvas.set("exit_position", _map_exit_position)
	_map_canvas.set("player_position", _map_player.global_position if _map_player != null else bounds.get_center())
	_map_canvas.set("player_heading", Vector2.DOWN)
	_map_canvas.set("map_inset", 5.0)
	_map_canvas.set("pixel_font", load("res://Font/PressStart2P.ttf") as Font)
	_map_canvas.set("frame_texture", load("res://Images/popup.png") as Texture2D)
	_map_canvas.set("show_player_marker", _map_player != null)
	_map_canvas.set("show_quest_marker", false)
	add_child(_map_canvas)

	_map_tap_target = Control.new()
	_map_tap_target.name = "GameplayMinimapTapTarget"
	_map_tap_target.mouse_filter = Control.MOUSE_FILTER_STOP
	_map_tap_target.gui_input.connect(_on_gameplay_minimap_input)
	add_child(_map_tap_target)
	_map_close_button = _duplicate_settings_gold_x()
	if _map_close_button != null:
		_map_close_button.name = "GameplayMapCloseButton"
		_map_close_button.tooltip_text = "Close map"
		_map_close_button.visible = false
		_map_close_button.pressed.connect(_close_gameplay_map)
		add_child(_map_close_button)

	_enemy_summary_panel = PanelContainer.new()
	_enemy_summary_panel.name = "GameplayEnemySummaryPanel"
	_enemy_summary_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_enemy_summary_panel.z_index = 5
	var enemy_style := StyleBoxFlat.new()
	enemy_style.bg_color = Color(0.02, 0.045, 0.12, 0.94)
	enemy_style.border_color = Color("#e4b747")
	enemy_style.set_border_width_all(1)
	enemy_style.set_corner_radius_all(4)
	enemy_style.content_margin_left = 7.0
	enemy_style.content_margin_right = 7.0
	enemy_style.content_margin_top = 3.0
	enemy_style.content_margin_bottom = 3.0
	_enemy_summary_panel.add_theme_stylebox_override("panel", enemy_style)
	var enemy_summary_content := VBoxContainer.new()
	enemy_summary_content.name = "EnemySummaryContent"
	enemy_summary_content.add_theme_constant_override("separation", 2)
	enemy_summary_content.alignment = BoxContainer.ALIGNMENT_CENTER
	_enemy_summary_panel.add_child(enemy_summary_content)
	_enemy_world_label = Label.new()
	_enemy_world_label.name = "EnemyWorldLabel"
	_enemy_world_label.add_theme_font_override("font", load("res://Font/PressStart2P.ttf") as Font)
	_enemy_world_label.add_theme_font_size_override("font_size", 6)
	_enemy_world_label.add_theme_color_override("font_color", Color("#e4b747"))
	_enemy_world_label.add_theme_color_override("font_outline_color", Color("#061432"))
	_enemy_world_label.add_theme_constant_override("outline_size", 2)
	_enemy_world_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_enemy_world_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_enemy_world_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_enemy_world_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	enemy_summary_content.add_child(_enemy_world_label)
	_bandit_count_label = Label.new()
	_bandit_count_label.name = "EnemyCountLabel"
	_bandit_count_label.add_theme_font_override("font", load("res://Font/PressStart2P.ttf") as Font)
	_bandit_count_label.add_theme_font_size_override("font_size", 7)
	_bandit_count_label.add_theme_color_override("font_color", Color("#fff0c7"))
	_bandit_count_label.add_theme_color_override("font_outline_color", Color("#061432"))
	_bandit_count_label.add_theme_constant_override("outline_size", 2)
	_bandit_count_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_bandit_count_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_bandit_count_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_bandit_count_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	enemy_summary_content.add_child(_bandit_count_label)
	add_child(_enemy_summary_panel)

	_location_panel = PanelContainer.new()
	_location_panel.name = "GameplayLocationIndicator"
	var location_style := StyleBoxFlat.new()
	location_style.bg_color = Color(0.02, 0.045, 0.12, 0.92)
	location_style.border_color = Color("#e4b747")
	location_style.set_border_width_all(2)
	location_style.content_margin_left = 8.0
	location_style.content_margin_right = 8.0
	location_style.content_margin_top = 4.0
	location_style.content_margin_bottom = 4.0
	_location_panel.add_theme_stylebox_override("panel", location_style)
	_location_label = Label.new()
	_location_label.add_theme_font_override("font", load("res://Font/PressStart2P.ttf") as Font)
	_location_label.add_theme_font_size_override("font_size", 8)
	_location_label.add_theme_color_override("font_color", Color("#fff0c7"))
	_location_label.add_theme_color_override("font_outline_color", Color("#061432"))
	_location_label.add_theme_constant_override("outline_size", 2)
	_location_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_location_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_location_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_location_panel.add_child(_location_label)
	_location_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_location_panel)
	if not get_viewport().size_changed.is_connected(_layout_gameplay_map_hud):
		get_viewport().size_changed.connect(_layout_gameplay_map_hud)
	_update_gameplay_map_hud()
	_layout_gameplay_map_hud()


func _map_spec_for_scene(scene_path: String) -> Dictionary:
	var normalized := scene_path.to_lower()
	if normalized == "res://scenes/oak_leaf_village.tscn" or normalized in ["res://interiors/player_house.tscn", "res://interiors/teacher_house.tscn", "res://interiors/npc_house.tscn"]:
		return MAP_ARTWORK_COMPOSER.WORLD_SPECS[0]
	if normalized == "res://scenes/city_of_knowledge.tscn" or normalized in ["res://interiors/school.tscn", "res://interiors/hotel.tscn"]:
		return MAP_ARTWORK_COMPOSER.WORLD_SPECS[1]
	if normalized == "res://scenes/2nd village/pinehill village.tscn":
		return MAP_ARTWORK_COMPOSER.WORLD_SPECS[2]
	return {}



func _is_interior_scene(scene_path: String) -> bool:
	var normalized := scene_path.replace("\\", "/").to_lower()
	return normalized in [
		"res://interiors/player_house.tscn",
		"res://interiors/npc_house.tscn",
		"res://interiors/teacher_house.tscn",
		"res://interiors/school.tscn",
		"res://interiors/hotel.tscn",
	]


func _count_static_active_bandits(world_spec: Dictionary) -> int:
	var world_key := String(world_spec.get("key", ""))
	var scene_path := String(world_spec.get("scene", ""))
	if world_key.is_empty() or scene_path.is_empty():
		return 0
	var static_world := _instantiate_static_world(scene_path)
	if static_world == null:
		return 0
	var active_count := 0
	for node in static_world.find_children("*", "Node2D", true, false):
		var key := String(node.name).to_lower()
		var is_encounter_actor := key.contains("bandit") or key.contains("enemy") or key in [
			"boss-wizard", "boss-bandit", "teacher", "math-teacher", "mathteacher",
		]
		if not is_encounter_actor or key.contains("trigger"):
			continue
		if _is_map_encounter_active(world_key, String(node.name)):
			active_count += 1
	static_world.free()
	return active_count



func _interior_world_encounter_count(world_spec: Dictionary, world_key: String) -> int:
	return _count_static_active_bandits(world_spec) + _active_map_bandit_positions(world_key).size()

func _refresh_interior_world_enemy_count() -> void:
	if not _map_is_interior or _map_canvas == null:
		return
	var world_key := String(_map_canvas.get("world_key"))
	for spec in MAP_ARTWORK_COMPOSER.WORLD_SPECS:
		if String(spec.get("key", "")) == world_key:
			_interior_world_bandit_count = _interior_world_encounter_count(spec, world_key)
			return

func _instantiate_static_world(scene_path: String) -> Node2D:
	var packed := load(scene_path) as PackedScene
	if packed == null:
		return null
	var world := packed.instantiate() as Node2D
	if world == null:
		return null
	var nodes: Array[Node] = [world]
	nodes.append_array(world.find_children("*", "", true, false))
	for node in nodes:
		node.process_mode = Node.PROCESS_MODE_DISABLED
		node.set_process(false)
		node.set_physics_process(false)
		node.set_process_input(false)
		node.set_process_unhandled_input(false)
		if node.get_script() != null:
			node.set_script(null)
	return world


func _find_player_node(root: Node) -> Node2D:
	if root == null:
		return null
	for node in get_tree().get_nodes_in_group("player_character"):
		if node is Node2D and root == node.get_parent() or (node is Node2D and root.is_ancestor_of(node)):
			return node as Node2D
	var named := root.find_child("Player", true, false) as Node2D
	return named


func _collect_live_map_nodes(root: Node2D) -> void:
	_map_npc_nodes.clear()
	_map_bandit_nodes.clear()
	if root == null:
		return
	for node in root.find_children("*", "Node2D", true, false):
		var actor := node as Node2D
		var key := String(node.name).to_lower()
		var is_trigger := key.contains("trigger")
		var is_teacher := key in ["teacher", "math-teacher", "mathteacher"]
		var is_encounter := key.contains("bandit") or key.contains("enemy") or key in ["boss-wizard", "boss-bandit"]
		var is_npc := key.contains("npc") or key.contains("villager") or key.contains("adult-male") or is_teacher
		if (is_encounter or is_teacher) and not is_trigger:
			_map_bandit_nodes.append(actor)
		if is_npc and not key.contains("house") and not key.contains("collision") and not key.contains("area") and not is_trigger:
			_map_npc_nodes.append(actor)
func _update_gameplay_map_hud() -> void:
	if _map_canvas == null:
		return
	var gameplay_map_available := GameState.get_mode() == GameState.GameMode.EXPLORATION and not bool(GameState.battle_active)
	_set_gameplay_map_available(gameplay_map_available)
	if not gameplay_map_available:
		return
	var world_key := String(_map_canvas.get("world_key"))
	var player_position: Vector2 = _map_player.global_position if is_instance_valid(_map_player) else Vector2.ZERO
	var heading := _last_map_heading
	if is_instance_valid(_map_player):
		var animation := _player_animation(_map_player)
		if not animation.is_empty():
			heading = _heading_from_animation(animation)
		if _last_map_player_position != Vector2.INF and player_position.distance_to(_last_map_player_position) > 0.2:
			heading = (player_position - _last_map_player_position).normalized()
		_last_map_player_position = player_position
		_last_map_heading = heading
		_map_canvas.set("player_position", player_position)
		_map_canvas.set("player_heading", heading)
	_map_canvas.set("npcs", _active_map_npc_positions(world_key))
	var bandit_positions: Array[Vector2] = _active_map_bandit_positions(world_key)
	_map_canvas.set("bandits", bandit_positions)
	var quest_target := _resolve_quest_target(world_key, player_position)
	if _map_is_interior and quest_target != Vector2.INF and not _map_bounds.has_point(quest_target):
		quest_target = Vector2.INF
	_map_canvas.set("show_quest_marker", quest_target != Vector2.INF)
	if quest_target != Vector2.INF:
		_map_canvas.set("quest_position", quest_target)
	if _map_is_interior and is_instance_valid(_map_exit_node):
		_map_exit_position = _map_exit_node.global_position
		_map_canvas.set("show_exit_marker", true)
		_map_canvas.set("exit_position", _map_exit_position)
	if _enemy_world_label != null:
		_enemy_world_label.text = String(_map_canvas.get("world_label")).to_upper()
	if _bandit_count_label != null:
		var enemy_count := _interior_world_bandit_count if _map_is_interior else bandit_positions.size()
		_bandit_count_label.text = "ENEMIES: %d LEFT" % enemy_count
	if _enemy_summary_panel != null:
		_enemy_summary_panel.visible = String(_map_canvas.get("mode")) == "minimap"
	if _location_label != null:
		_location_label.text = _current_location_text()
	_map_canvas.queue_redraw()
	_layout_gameplay_map_hud()
func _positions_for_map_nodes(nodes: Array[Node2D]) -> Array[Vector2]:
	var result: Array[Vector2] = []
	for node in nodes:
		if is_instance_valid(node) and not node.is_queued_for_deletion() and node.is_visible_in_tree():
			result.append(node.global_position)
	return result



func _active_map_npc_positions(world_key: String) -> Array[Vector2]:
	var result: Array[Vector2] = []
	for node in _map_npc_nodes:
		if not is_instance_valid(node) or node.is_queued_for_deletion() or not node.is_visible_in_tree():
			continue
		var key := String(node.name).to_lower()
		var becomes_encounter := world_key == "city_of_knowledge" and key in ["teacher", "math-teacher", "mathteacher"]
		if becomes_encounter and _is_map_encounter_active(world_key, String(node.name)):
			continue
		result.append(node.global_position)
	return result


func _active_map_bandit_positions(world_key: String) -> Array[Vector2]:
	var result: Array[Vector2] = []
	for node in _map_bandit_nodes:
		if not is_instance_valid(node) or node.is_queued_for_deletion() or not node.is_visible_in_tree():
			continue
		if _is_map_encounter_active(world_key, String(node.name)):
			result.append(node.global_position)
	return result


func _map_bandit_encounter_id(world_key: String, actor_name: String) -> String:
	var normalized := actor_name.to_lower()
	if world_key == "oakleaf":
		if normalized == "boss-bandit":
			return "oakleaf_boss_bandit"
		for index in 5:
			var expected := "bandits" if index == 0 else "bandits%d" % (index + 1)
			if normalized == expected:
				return "oakleaf_bandits%d" % (index + 1)
	elif world_key == "city_of_knowledge":
		if normalized in ["teacher", "math-teacher", "mathteacher"]:
			return "final_teacher"
		for index in 5:
			var expected := "bandits" if index == 0 else "bandits%d" % (index + 1)
			if normalized == expected:
				return "deep_forest_bandits%d" % (index + 1)
	elif world_key == "pinehill":
		if normalized == "boss-wizard":
			return "pinehill_wizard"
		for index in 4:
			var expected := "bandits" if index == 0 else "bandits%d" % (index + 1)
			if normalized == expected:
				return "pinehill_bandits%d" % (index + 1)
	return ""


func _is_map_encounter_active(world_key: String, actor_name: String) -> bool:
	if GameState.battle_active or GameState.get_mode() != GameState.GameMode.EXPLORATION:
		return false
	var encounter_id := _map_bandit_encounter_id(world_key, actor_name)
	if encounter_id.is_empty():
		return false
	if world_key == "oakleaf":
		return bool(GameState.call("can_start_oakleaf_encounter", encounter_id))
	return bool(GameState.call("can_start_progression_encounter", encounter_id))


func _set_gameplay_map_available(is_available: bool) -> void:
	if _map_canvas == null:
		return
	if not is_available and String(_map_canvas.get("mode")) == "expanded":
		if _map_mode_tween != null and _map_mode_tween.is_running():
			_map_mode_tween.kill()
		_map_canvas.set("mode", "minimap")
		_map_canvas.modulate.a = 1.0
		if _map_backdrop != null:
			_map_backdrop.visible = false
			_map_backdrop.modulate.a = 1.0
		if _map_backdrop_tint != null:
			_map_backdrop_tint.visible = false
			_map_backdrop_tint.modulate.a = 1.0
		if _map_close_button != null:
			_map_close_button.hide()
		if _map_tap_target != null:
			_map_tap_target.hide()
	_map_canvas.visible = is_available
	if not is_available:
		if _enemy_summary_panel != null:
			_enemy_summary_panel.hide()
		if _location_panel != null:
			_location_panel.hide()
		return
	if _map_tap_target != null:
		_map_tap_target.visible = String(_map_canvas.get("mode")) == "minimap"
	if _map_close_button != null:
		_map_close_button.visible = String(_map_canvas.get("mode")) == "expanded"


func _resolve_quest_target(world_key: String, player_position: Vector2) -> Vector2:
	if _map_world_root == null or String(_map_world_root.scene_file_path).to_lower().begins_with("res://interiors/"):
		return Vector2.INF
	var activity_id := ""
	if GameState.current_task_index >= 0 and GameState.current_task_index < GameState.tasks.size():
		activity_id = String(GameState.tasks[GameState.current_task_index].get("activity_id", "")).to_lower()
	if activity_id in ["oakleaf-bandits", "oakleaf-boss-bandit", "deep-forest-bandits", "pinehill-bandits"]:
		var active_bandits := _active_map_bandit_positions(world_key)
		if not active_bandits.is_empty():
			var nearest := active_bandits[0]
			for point in active_bandits:
				if point.distance_squared_to(player_position) < nearest.distance_squared_to(player_position):
					nearest = point
			return nearest
	var terms: Array[String] = []
	match activity_id:
		"go-to-teachers-house": terms = ["teacherhouse", "teacher-house"]
		"talk-to-the-teacher", "oakleaf-return-to-teacher", "talk-to-city-school-teacher", "final-teacher": terms = ["teacher"]
		"go-to-city-of-knowledge": terms = ["go-to-city-of-knowledge"]
		"go-to-school", "return-to-city-school": terms = ["schooldoor", "school"]
		"go-to-pinehill-village", "return-to-city-of-knowledge": terms = ["pinehill-to-city-of-knowledge", "pinehill"]
		"pinehill-arrival": terms = ["pinehill village", "pinehillvillage"]
		"talk-to-old-man": terms = ["old-man", "oldman"]
		"defeat-the-wizard": terms = ["wizard"]
		_:
			if world_key == "oakleaf": terms = ["go-to-city-of-knowledge"]
			elif world_key == "city_of_knowledge": terms = ["schooldoor"]
			elif world_key == "pinehill": terms = ["pinehill-to-city-of-knowledge"]
	for term in terms:
		var candidates: Array[Node2D] = []
		for node in _map_world_root.find_children("*", "Node2D", true, false):
			var normalized_name := String(node.name).to_lower().replace("_", "-")
			if normalized_name.contains(term.to_lower()) and not normalized_name.contains("trigger") and not normalized_name.contains("collision"):
				candidates.append(node as Node2D)
		if not candidates.is_empty():
			return candidates[0].global_position
	return Vector2.INF


func _player_animation(player: Node2D) -> String:
	for node in player.find_children("*", "AnimatedSprite2D", true, false):
		return String((node as AnimatedSprite2D).animation).to_lower()
	return ""


func _heading_from_animation(animation: String) -> Vector2:
	if animation.contains("left"): return Vector2.LEFT
	if animation.contains("right"): return Vector2.RIGHT
	if animation.contains("up"): return Vector2.UP
	return Vector2.DOWN


func _current_location_text() -> String:
	var location := String(GameState.current_map).strip_edges()
	if location.is_empty() or location.begins_with("res://"):
		location = String(_map_world_root.scene_file_path.get_file().get_basename()) if _map_world_root != null else "World"
	location = location.replace("_", " ").replace("  ", " ")
	return "LOCATION  ·  %s" % location.to_upper()


func _dialogue_ui_is_active() -> bool:
	for dialogue_node: Node in get_tree().get_nodes_in_group("dialogue_ui"):
		if dialogue_node is Control and dialogue_node.is_visible_in_tree():
			return true
	return false


func _safe_viewport_rect() -> Rect2:
	var viewport_size := get_viewport().get_visible_rect().size
	var full := Rect2(Vector2.ZERO, viewport_size)
	if not OS.has_feature("android") and not OS.has_feature("ios"):
		return full
	var safe := DisplayServer.get_display_safe_area()
	var window_size := DisplayServer.window_get_size()
	if safe.size.x <= 0 or safe.size.y <= 0 or window_size.x <= 0 or window_size.y <= 0:
		return full
	var scale := Vector2(viewport_size.x / float(window_size.x), viewport_size.y / float(window_size.y))
	var window_position := DisplayServer.window_get_position()
	var local := Rect2(Vector2(safe.position - window_position) * scale, Vector2(safe.size) * scale)
	var intersection := full.intersection(local)
	return intersection if intersection.size.x > 0.0 and intersection.size.y > 0.0 else full


func _layout_gameplay_map_hud() -> void:
	if _map_canvas == null:
		return
	var safe := _safe_viewport_rect()
	var available := GameState.get_mode() == GameState.GameMode.EXPLORATION and not bool(GameState.battle_active)
	_set_gameplay_map_available(available)
	var minimap_rect: Rect2 = _map_canvas.call("calculate_minimap_rect", safe) if _map_canvas.has_method("calculate_minimap_rect") else _map_canvas.get("minimap_rect")
	_map_canvas.set("minimap_rect", minimap_rect)
	var is_minimap := available and String(_map_canvas.get("mode")) == "minimap"
	if _map_tap_target != null:
		_map_tap_target.visible = is_minimap
		if is_minimap:
			_map_tap_target.position = minimap_rect.position
			_map_tap_target.size = minimap_rect.size
	if _enemy_summary_panel != null:
		_enemy_summary_panel.visible = is_minimap
		var action := _find_mobile_action_button()
		var action_rect := action.get_global_rect() if action != null else Rect2()
		var summary_rect := _enemy_summary_layout_for_viewport(safe, minimap_rect, action_rect)
		_enemy_summary_panel.position = summary_rect.position
		_enemy_summary_panel.size = summary_rect.size
	if _location_panel != null:
		var dialogue_active := _dialogue_ui_is_active()
		_location_panel.visible = is_minimap and not dialogue_active
		if _location_label != null:
			_location_label.text = _current_location_text()
		var font := _location_label.get_theme_font("font") if _location_label != null else null
		var text_width := font.get_string_size(_location_label.text, HORIZONTAL_ALIGNMENT_LEFT, -1.0, 8).x if font != null and _location_label != null else 180.0
		var max_width := maxf(120.0, minf(340.0, safe.size.x * 0.44))
		var panel_width := clampf(text_width + 20.0, minf(126.0, max_width), max_width)
		var text_width_available := maxf(1.0, panel_width - 18.0)
		var line_count := maxi(1, ceili(text_width / text_width_available))
		var line_height := font.get_height(8) if font != null else 10.0
		var panel_height := maxf(32.0, line_height * line_count + 12.0)
		var panel_size := Vector2(panel_width, panel_height)
		var panel_position := Vector2(safe.end.x - panel_width - 14.0, safe.end.y - panel_height - 22.0)
		var action := _find_mobile_action_button()
		if action != null and Rect2(panel_position, panel_size).intersects(action.get_global_rect()):
			panel_position.y = maxf(safe.position.y + 80.0, action.get_global_rect().position.y - panel_height - 12.0)
		if _location_label != null:
			_location_label.custom_minimum_size = Vector2(maxf(1.0, panel_width - 18.0), maxf(1.0, panel_height - 10.0))
			_location_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			_location_label.size_flags_vertical = Control.SIZE_EXPAND_FILL
		_location_panel.position = panel_position
		_location_panel.size = panel_size
	if _map_close_button != null and String(_map_canvas.get("mode")) == "expanded":
		_position_gameplay_map_close_button(safe)

func _find_mobile_action_button() -> Control:
	var scene := get_tree().current_scene
	if scene == null or scene.find_child("ActionButton", true, false) == null:
		scene = _map_world_root
	if scene == null:
		return null
	var action := scene.find_child("ActionButton", true, false) as Control
	return action


func _enemy_summary_layout_for_viewport(safe: Rect2, minimap_rect: Rect2, action_rect: Rect2 = Rect2(), world_text_override: String = "", count_text_override: String = "") -> Rect2:
	var pixel_font := load("res://Font/PressStart2P.ttf") as Font
	var world_text := world_text_override
	if world_text.is_empty():
		world_text = _enemy_world_label.text if _enemy_world_label != null and not _enemy_world_label.text.is_empty() else "PINEHILL VILLAGE"
	var count_text := count_text_override
	if count_text.is_empty():
		count_text = _bandit_count_label.text if _bandit_count_label != null and not _bandit_count_label.text.is_empty() else "ENEMIES: 999 LEFT"
	var world_width := pixel_font.get_string_size(world_text, HORIZONTAL_ALIGNMENT_LEFT, -1.0, 6).x if pixel_font != null else float(world_text.length() * 7)
	var count_width := pixel_font.get_string_size(count_text, HORIZONTAL_ALIGNMENT_LEFT, -1.0, 7).x if pixel_font != null else float(count_text.length() * 8)
	var maximum_width := maxf(1.0, safe.size.x - 16.0)
	var panel_width := minf(maximum_width, maxf(112.0, maxf(world_width, count_width) + 18.0))
	var panel_height := 32.0
	if pixel_font != null:
		panel_height = maxf(panel_height, pixel_font.get_height(6) + pixel_font.get_height(7) + 2.0 + 6.0 + 2.0)
	var panel_size := Vector2(panel_width, panel_height)
	var desired_center_x := minimap_rect.get_center().x + 6.0
	var panel_rect := Rect2(
		Vector2(clampf(desired_center_x - panel_size.x * 0.5, safe.position.x + 8.0, safe.end.x - panel_size.x - 8.0), minimap_rect.end.y + 10.0),
		panel_size
	)
	if action_rect.size.x <= 0.0 or action_rect.size.y <= 0.0 or not panel_rect.intersects(action_rect):
		return panel_rect
	var left_candidate := Rect2(Vector2(action_rect.position.x - panel_size.x - 12.0, panel_rect.position.y), panel_size)
	if safe.encloses(left_candidate) and not left_candidate.intersects(action_rect) and not left_candidate.intersects(minimap_rect):
		return left_candidate
	var right_candidate := Rect2(Vector2(action_rect.end.x + 12.0, panel_rect.position.y), panel_size)
	if safe.encloses(right_candidate) and not right_candidate.intersects(action_rect) and not right_candidate.intersects(minimap_rect):
		return right_candidate
	return panel_rect

func _position_gameplay_map_close_button(safe: Rect2) -> void:
	if _map_close_button == null or _map_canvas == null:
		return
	var available := safe.size - Vector2(24.0, 16.0)
	var height := minf(available.y, 540.0)
	var width := minf(available.x, height * 1.58)
	height = minf(height, width / 1.50)
	var frame := Rect2(safe.position + (safe.size - Vector2(width, height)) * 0.5, Vector2(width, height))
	var content := Rect2(frame.position + Vector2(frame.size.x * 0.145, frame.size.y * 0.235), Vector2(frame.size.x * 0.71, frame.size.y * 0.61))
	var button_size := Vector2(maxf(44.0, minf(52.0, height * 0.09)), maxf(44.0, minf(52.0, height * 0.09)))
	_map_close_button.size = button_size
	_map_close_button.position = Vector2(content.end.x - button_size.x - 18.0 * (height / 540.0), content.position.y + 22.0 * (height / 540.0))
	_map_close_button.z_index = 20


func _duplicate_settings_gold_x() -> Button:
	var instance := SETTINGS_INGAME_SCENE.instantiate() as Control
	if instance == null:
		return null
	var original := instance.get_node_or_null("SettingsPopup/TextureRect/X") as Button
	var duplicate := original.duplicate(0) as Button if original != null else null
	if duplicate != null:
		duplicate.set_script(null)
		duplicate.custom_minimum_size = Vector2(48.0, 48.0)
		duplicate.size = Vector2(48.0, 48.0)
		duplicate.focus_mode = Control.FOCUS_NONE
		duplicate.mouse_filter = Control.MOUSE_FILTER_STOP
	instance.free()
	return duplicate


func _on_gameplay_minimap_input(event: InputEvent) -> void:
	var activate: bool = (event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT) or (event is InputEventScreenTouch and event.pressed)
	if activate and _map_canvas != null:
		_map_tap_target.accept_event()
		_open_gameplay_map()


func _open_gameplay_map() -> void:
	if _map_canvas == null or not _map_canvas.visible or String(_map_canvas.get("mode")) == "expanded":
		return
	var image := get_viewport().get_texture().get_image()
	if image != null and not image.is_empty():
		_map_backdrop.texture = ImageTexture.create_from_image(image)
		var blur := Shader.new()
		blur.code = "shader_type canvas_item; void fragment(){ vec2 d=TEXTURE_PIXEL_SIZE*1.5; vec4 c=texture(TEXTURE,UV)*4.0; c+=texture(TEXTURE,UV+vec2(d.x,0.0))*2.0; c+=texture(TEXTURE,UV-vec2(d.x,0.0))*2.0; c+=texture(TEXTURE,UV+vec2(0.0,d.y))*2.0; c+=texture(TEXTURE,UV-vec2(0.0,d.y))*2.0; c+=texture(TEXTURE,UV+d)+texture(TEXTURE,UV-d); c+=texture(TEXTURE,UV+vec2(d.x,-d.y))+texture(TEXTURE,UV+vec2(-d.x,d.y)); COLOR=c/16.0; }"
		var material := ShaderMaterial.new()
		material.shader = blur
		_map_backdrop.material = material
	_map_backdrop.visible = true
	_map_backdrop_tint.visible = true
	_map_canvas.set("mode", "expanded")
	_map_canvas.modulate.a = 0.0
	_map_backdrop.modulate.a = 0.0
	_map_backdrop_tint.modulate.a = 0.0
	if _map_tap_target != null: _map_tap_target.hide()
	if _map_close_button != null: _map_close_button.show()
	_layout_gameplay_map_hud()
	_map_mode_tween = create_tween()
	_map_mode_tween.set_parallel(true)
	_map_mode_tween.tween_property(_map_canvas, "modulate:a", 1.0, 0.18)
	_map_mode_tween.tween_property(_map_backdrop, "modulate:a", 1.0, 0.18)
	_map_mode_tween.tween_property(_map_backdrop_tint, "modulate:a", 1.0, 0.18)
	_map_canvas.queue_redraw()


func _close_gameplay_map() -> void:
	if _map_canvas == null or String(_map_canvas.get("mode")) != "expanded":
		return
	if _map_mode_tween != null and _map_mode_tween.is_running():
		_map_mode_tween.kill()
	_map_mode_tween = create_tween()
	_map_mode_tween.set_parallel(true)
	_map_mode_tween.tween_property(_map_canvas, "modulate:a", 0.0, 0.12)
	_map_mode_tween.tween_property(_map_backdrop, "modulate:a", 0.0, 0.12)
	_map_mode_tween.tween_property(_map_backdrop_tint, "modulate:a", 0.0, 0.12)
	await _map_mode_tween.finished
	_map_canvas.set("mode", "minimap")
	_map_canvas.modulate.a = 1.0
	_map_backdrop.visible = false
	_map_backdrop_tint.visible = false
	_map_backdrop.modulate.a = 1.0
	_map_backdrop_tint.modulate.a = 1.0
	if _map_close_button != null: _map_close_button.hide()
	if _map_tap_target != null:
		_map_tap_target.show()
		_layout_gameplay_map_hud()
	_map_canvas.queue_redraw()


func _on_progression_transition(_previous_index: int, _current_index: int, _event: Dictionary) -> void:
	if not _last_city_unlocked and bool(GameState.city_of_knowledge_unlocked):
		_show_progression_notification("WORLD UNLOCKED", "City of Knowledge is now open.", "world-unlock:city-of-knowledge")
	if not _last_pinehill_unlocked and bool(GameState.pinehill_unlocked):
		_show_progression_notification("WORLD UNLOCKED", "Pinehill Village is now open.", "world-unlock:pinehill")
	if not _last_journey_complete and bool(GameState.journey_complete):
		_show_progression_notification("ACHIEVEMENT UNLOCKED", "Math Champion", "achievement:math-champion")
	_last_city_unlocked = bool(GameState.city_of_knowledge_unlocked)
	_last_pinehill_unlocked = bool(GameState.pinehill_unlocked)
	_last_journey_complete = bool(GameState.journey_complete)
	_update_quest_label()


func _show_progression_notification(title: String, description: String, key: String) -> void:
	var notifications := get_node_or_null("/root/QuestNotificationManager")
	if notifications != null and notifications.has_method("show_system_notification"):
		notifications.call("show_system_notification", title, description, key)


func _update_playtime_label() -> void:
	if time_label == null:
		return
	var limit_minutes := maxi(0, int(GameState.playtime_limit_minutes))
	var remaining_seconds := maxf(0.0, float(GameState.get_playtime_remaining_seconds()))
	var visual_state := _time_visual_state(limit_minutes, remaining_seconds)
	_apply_time_visual_state(visual_state)
	var display_text := "--:--" if visual_state == "DISABLED" else _format_remaining_time(remaining_seconds)
	if time_label.text != display_text:
		time_label.text = display_text


func _format_remaining_time(remaining_seconds: float) -> String:
	var whole_seconds := maxi(0, int(floor(remaining_seconds)))
	var minutes := int(whole_seconds / 60.0)
	var seconds := whole_seconds % 60
	return "%02d:%02d" % [minutes, seconds]


func _time_visual_state(limit_minutes: int, remaining_seconds: float) -> String:
	if limit_minutes <= 0:
		return "DISABLED"
	if remaining_seconds <= 60.0:
		return "CRITICAL_1"
	if remaining_seconds <= 300.0:
		return "WARNING_5"
	if remaining_seconds <= 900.0:
		return "WARNING_15"
	return "NORMAL"


func _build_hud_styles() -> void:
	var base_panel := time_panel.get_theme_stylebox("panel") as StyleBoxFlat
	if base_panel != null:
		var palette := {
			"NORMAL": Color(0.94902, 0.823529, 0.443137, 1.0),
			"WARNING_15": Color(1.0, 0.901961, 0.34902, 1.0),
			"WARNING_5": Color(1.0, 0.619608, 0.270588, 1.0),
			"CRITICAL_1": Color(0.913725, 0.333333, 0.321569, 1.0),
			"DISABLED": Color(0.478431, 0.498039, 0.552941, 1.0),
		}
		for state in palette:
			var panel_style := base_panel.duplicate() as StyleBoxFlat
			panel_style.border_color = palette[state]
			if state == "DISABLED":
				panel_style.bg_color = Color(0.066667, 0.07451, 0.113725, 0.94)
			_time_panel_styles[state] = panel_style

	var base_quest := quest_guide.get_theme_stylebox("panel") as StyleBoxFlat
	if base_quest != null:
		_quest_normal_style = base_quest.duplicate() as StyleBoxFlat
		_quest_achievement_style = base_quest.duplicate() as StyleBoxFlat
		_quest_achievement_style.border_color = Color(1.0, 0.878431, 0.407843, 1.0)
		quest_guide.add_theme_stylebox_override("panel", _quest_normal_style)


func _apply_time_visual_state(state: String) -> void:
	if state == _last_time_visual_state:
		return
	_last_time_visual_state = state
	if _time_panel_styles.has(state):
		time_panel.add_theme_stylebox_override("panel", _time_panel_styles[state])


func _on_game_over() -> void:
	if game_over_overlay == null or game_over_overlay.visible:
		return
	_raise_game_over_overlay_above_notifications()
	_lives_game_over = true
	_game_over_retry_in_progress = false
	_game_over_return_in_progress = false
	InputManager.lock_input("game_over")
	var label := get_node_or_null("GameOverOverlay/PanelContainer/VBoxContainer/Label") as Label
	var description := get_node_or_null("GameOverOverlay/PanelContainer/VBoxContainer/Description") as Label
	if label != null:
		label.text = "GAME OVER"
	if description != null:
		description.text = "Do you want to try again?"
	yes_button.text = "YES"
	yes_button.visible = true
	yes_button.disabled = false
	no_button.text = "NO"
	no_button.visible = true
	no_button.disabled = false
	_layout_game_over_overlay()
	game_over_overlay.visible = true
	_layout_game_over_overlay()
	call_deferred("_layout_game_over_overlay")


func _on_time_limit_reached() -> void:
	_raise_game_over_overlay_above_notifications()
	_lives_game_over = false
	_game_over_retry_in_progress = false
	_game_over_return_in_progress = false
	InputManager.lock_input("daily_time_limit")
	var label := get_node_or_null("GameOverOverlay/PanelContainer/VBoxContainer/Label") as Label
	var description := get_node_or_null("GameOverOverlay/PanelContainer/VBoxContainer/Description") as Label
	if label != null:
		label.text = "DAILY PLAYTIME COMPLETE"
		label.add_theme_font_size_override("font_size", 12)
	if description != null:
		description.text = "You have reached today's playtime limit.\nYour progress has been saved."
		description.add_theme_font_size_override("font_size", 11)
	if game_over_overlay != null:
		yes_button.visible = false
		no_button.text = "RETURN TO MAIN MENU"
		no_button.visible = true
		_layout_game_over_overlay()
		game_over_overlay.visible = true
		_layout_game_over_overlay()
		call_deferred("_layout_game_over_overlay")
	no_button.add_theme_font_size_override("font_size", 11)
	no_button.disabled = false


func show_time_limit_reached() -> void:
	_on_time_limit_reached()


func _raise_game_over_overlay_above_notifications() -> void:
	# Quest completion notices use their own CanvasLayer, which can be above the
	# regular HUD. A terminal modal must remain readable and interactive even if
	# a notice is still fading out when the player loses the final life or time.
	var notification_manager := get_node_or_null("/root/QuestNotificationManager")
	var notification_layer: CanvasLayer
	if notification_manager != null:
		notification_layer = notification_manager.get("_root_layer") as CanvasLayer
	layer = maxi(layer, notification_layer.layer + 1 if notification_layer != null else 3)


func _on_yes_button_pressed() -> void:
	if not _lives_game_over or _game_over_retry_in_progress or _game_over_return_in_progress:
		return
	_game_over_retry_in_progress = true
	yes_button.disabled = true
	no_button.disabled = true
	var recovery: Dictionary = GameState.restore_game_over_checkpoint()
	if not bool(recovery.get("ok", false)):
		_game_over_retry_in_progress = false
		yes_button.disabled = false
		no_button.disabled = false
		push_warning("Game Over retry could not restore the active Student checkpoint; the Student identity was retained.")
		return
	var scene_path := String(recovery.get("scene_path", ""))
	if scene_path.is_empty():
		scene_path = GameState.START_SCENE_PATH
	get_tree().paused = false
	InputManager.unlock_input("game_over")
	InputManager.unlock_input("daily_time_limit")
	var change_result := get_tree().change_scene_to_file(scene_path)
	if change_result != OK:
		_game_over_retry_in_progress = false
		yes_button.disabled = false
		no_button.disabled = false
		push_error("Game Over retry could not open the restored gameplay scene: %s" % scene_path)


func _on_no_button_pressed() -> void:
	if _game_over_retry_in_progress or _game_over_return_in_progress:
		return
	_game_over_return_in_progress = true
	yes_button.disabled = true
	no_button.disabled = true
	if _lives_game_over:
		if RemoteSync != null and RemoteSync.has_method("request_end_playtime_session"):
			await RemoteSync.request_end_playtime_session()
		var discard_result: Dictionary = GameState.discard_unsaved_run()
		if not bool(discard_result.get("ok", false)):
			GameState.reset_lives()
	get_tree().paused = false
	InputManager.unlock_input("game_over")
	InputManager.unlock_input("daily_time_limit")
	var change_result := get_tree().change_scene_to_file(MAIN_MENU_SCENE)
	if change_result != OK:
		_game_over_return_in_progress = false
		no_button.disabled = false
		yes_button.disabled = false
		push_error("Game Over could not return to the Main Menu.")


func _build_settings_overlay() -> void:
	if get_node_or_null("Settings-Ingame") != null:
		return

	var settings_ui: Control = SETTINGS_INGAME_SCENE.instantiate() as Control
	if settings_ui == null:
		push_error("Unable to load in-game settings scene.")
		return

	settings_ui.name = "Settings-Ingame"
	settings_ui.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(settings_ui)


func _on_quest_changed(_current_quest: String) -> void:
	_update_quest_label()


func _on_task_state_changed(_previous_index: int, _current_index: int, _event: Dictionary) -> void:
	_update_quest_label()
	_refresh_interior_world_enemy_count()
	_update_gameplay_map_hud()
	_on_progression_transition(_previous_index, _current_index, _event)

func _update_quest_label() -> void:
	_set_quest_text(_get_active_quest_text())


func _set_quest_text(quest_text: String) -> void:
	if quest_label == null or quest_guide == null:
		return
	var normalized_text := quest_text.strip_edges()
	var text_changed := normalized_text != _last_quest_text
	var had_previous_text := not _last_quest_text.is_empty()
	_last_quest_text = normalized_text
	var has_text := not normalized_text.is_empty()
	var is_achievement := has_text and bool(GameState.journey_complete) and normalized_text.to_lower() == "math champion"
	quest_guide.visible = has_text
	quest_label.visible = has_text
	quest_label.text = normalized_text
	if quest_heading != null:
		quest_heading.text = "ACHIEVEMENT" if is_achievement else "CURRENT QUEST"
	if is_achievement != _last_achievement_state:
		_last_achievement_state = is_achievement
		if _quest_achievement_style != null and is_achievement:
			quest_guide.add_theme_stylebox_override("panel", _quest_achievement_style)
		elif _quest_normal_style != null:
			quest_guide.add_theme_stylebox_override("panel", _quest_normal_style)
	_layout_hud()
	if text_changed and had_previous_text and has_text:
		_animate_quest_change()


func _animate_quest_change() -> void:
	if _quest_change_tween != null and _quest_change_tween.is_running():
		_quest_change_tween.kill()
	quest_guide.modulate = Color(1.0, 1.0, 1.0, 0.74)
	_quest_change_tween = create_tween()
	_quest_change_tween.tween_property(quest_guide, "modulate:a", 1.0, 0.2)


func _on_viewport_size_changed() -> void:
	_layout_hud()
	_layout_gameplay_map_hud()
	_layout_game_over_overlay()


func _layout_hud() -> void:
	if quest_guide == null or quest_label == null:
		return
	var safe := _safe_viewport_rect()
	var geometry := _quest_layout_for_viewport(safe.size, quest_label.text)
	# A wrapping Label can report a viewport-tall minimum while its parent
	# container is still only one pixel wide on the first layout pass. Seed its
	# actual/minimum width from the panel's available content width before the
	# PanelContainer measures its children, then normal container layout takes
	# over without the transient full-height minimum.
	var panel_style := quest_guide.get_theme_stylebox("panel")
	var panel_horizontal_margins := panel_style.get_minimum_size().x if panel_style != null else 24.0
	var quest_text_width := maxf(1.0, geometry.size.x - panel_horizontal_margins)
	quest_label.custom_minimum_size.x = quest_text_width
	var quest_font := quest_label.get_theme_font("font")
	var quest_font_size := quest_label.get_theme_font_size("font_size")
	var quest_line_height := quest_font.get_height(quest_font_size) if quest_font != null else 12.0
	var quest_line_count := maxi(1, int(geometry.get("line_count", 1)))
	quest_label.size = Vector2(quest_text_width, quest_line_height * quest_line_count)
	quest_label.update_minimum_size()
	quest_guide.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	quest_guide.position = safe.position + geometry.position
	quest_guide.size = geometry.size
	if time_margin != null:
		time_margin.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
		time_margin.position = safe.position + Vector2(12.0, 12.0)
	var experience_layout := _experience_hud_layout_for_viewport(safe)
	var experience_font_size := int(experience_layout.get("font_size", 8))
	if _experience_level_label != null:
		_experience_level_label.add_theme_font_size_override("font_size", experience_font_size)
	if _experience_value_label != null:
		_experience_value_label.add_theme_font_size_override("font_size", experience_font_size)
	if _experience_panel != null:
		_experience_panel.position = experience_layout["panel_rect"].position
		_experience_panel.size = experience_layout["panel_rect"].size
	if _experience_gain_label != null:
		_experience_gain_label.size = _experience_gain_label.get_combined_minimum_size()
		_experience_gain_label.position = experience_layout["gain_rect"].position
	_layout_gameplay_map_hud()


func _quest_layout_for_viewport(viewport_size: Vector2, objective: String) -> Dictionary:
	var left_bound := maxf(12.0, TIME_PANEL_RECT.end.x + 12.0)
	var minimap_diameter := RUNTIME_MAP_CANVAS.minimap_diameter_for_viewport(viewport_size)
	# Keep the quest panel left of the raised minimap and its Settings-button gap.
	var right_bound := viewport_size.x - minimap_diameter - 104.0
	if right_bound <= left_bound + 80.0:
		left_bound = 8.0
	var available_width := maxf(1.0, right_bound - left_bound)
	var panel_width := minf(QUEST_MAX_WIDTH, available_width)
	var line_count := _estimate_quest_lines(objective, maxf(1.0, panel_width - 24.0))
	var panel_height := 40.0 + float(line_count) * 15.0
	panel_height = minf(panel_height, maxf(1.0, viewport_size.y - 24.0))
	var centered_left := (viewport_size.x - panel_width) * 0.5
	var left := clampf(centered_left, left_bound, maxf(left_bound, right_bound - panel_width))
	return {
		"position": Vector2(left, 12.0),
		"size": Vector2(panel_width, panel_height),
		"line_count": line_count,
	}

func _experience_hud_layout_for_viewport(safe_viewport: Rect2, movement_rect_override: Rect2 = Rect2(), level_text_override: String = "", value_text_override: String = "") -> Dictionary:
	# Keep the card below the lower-left movement pad, with its reward toast below it.
	var movement_rect := movement_rect_override
	if movement_rect.size == Vector2.ZERO:
		var scene := get_tree().current_scene
		if scene == null or scene.find_child("MovementMargin", true, false) == null:
			scene = _map_world_root
		var movement := scene.find_child("MovementMargin", true, false) as Control if scene != null else null
		if movement != null:
			movement_rect = movement.get_global_rect()
		else:
			movement_rect = Rect2(safe_viewport.position + Vector2(56.0, safe_viewport.size.y - 330.0), Vector2(230.0, 256.0))
	var level_text := level_text_override if not level_text_override.is_empty() else "LEVEL %d" % int(GameState.player_level)
	var required := GameState.get_experience_required_for_next_level()
	var value_text := value_text_override if not value_text_override.is_empty() else "%d/%d EXP" % [int(GameState.experience_points), required]
	var pixel_font := load("res://Font/PressStart2P.ttf") as Font
	var font_size := 8
	var labels_gap := 10.0
	var level_width := float(level_text.length() * font_size)
	var value_width := float(value_text.length() * font_size)
	if pixel_font != null:
		level_width = pixel_font.get_string_size(level_text, HORIZONTAL_ALIGNMENT_LEFT, -1.0, font_size).x
		value_width = pixel_font.get_string_size(value_text, HORIZONTAL_ALIGNMENT_LEFT, -1.0, font_size).x
	var labels_width := level_width + labels_gap + value_width
	var maximum_width := maxf(1.0, safe_viewport.size.x - 24.0)
	var maximum_content_width := maxf(1.0, maximum_width - 18.0)
	# Retain the standard pixel-font size for normal values; step down only for
	# unusually long counters that cannot fit on one line within the safe area.
	while labels_width > maximum_content_width and pixel_font != null and font_size > 6:
		font_size -= 1
		level_width = pixel_font.get_string_size(level_text, HORIZONTAL_ALIGNMENT_LEFT, -1.0, font_size).x
		value_width = pixel_font.get_string_size(value_text, HORIZONTAL_ALIGNMENT_LEFT, -1.0, font_size).x
		labels_width = level_width + labels_gap + value_width
	var content_width := maxf(112.0, labels_width)
	var panel_width := minf(maximum_width, maxf(130.0, content_width + 18.0))
	var panel_height := 34.0
	if pixel_font != null:
		panel_height = maxf(panel_height, pixel_font.get_height(font_size) + 2.0 + 8.0 + 6.0 + 2.0)
	var panel_size := Vector2(panel_width, panel_height)
	var panel_rect := Rect2(safe_viewport.position + Vector2(12.0, movement_rect.end.y - safe_viewport.position.y + 8.0), panel_size)
	var gain_size := Vector2(96.0, 16.0)
	var gain_rect := Rect2(Vector2(panel_rect.position.x, panel_rect.end.y + 2.0), gain_size)
	return {
		"panel_rect": panel_rect,
		"gain_rect": gain_rect,
		"movement_rect": movement_rect,
		"font_size": font_size,
		"labels_width": labels_width,
	}

func _build_experience_hud() -> void:
	_experience_panel = PanelContainer.new()
	_experience_panel.name = "ExperienceStatusPanel"
	_experience_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_experience_panel.custom_minimum_size = Vector2(130.0, 34.0)
	_experience_panel.size = Vector2(130.0, 34.0)
	_experience_panel.z_index = 4
	var panel_style := StyleBoxFlat.new()
	panel_style.bg_color = Color(0.035294, 0.050980, 0.117647, 0.96)
	panel_style.border_color = Color("#e4b747")
	panel_style.set_border_width_all(1)
	panel_style.set_corner_radius_all(4)
	panel_style.content_margin_left = 8.0
	panel_style.content_margin_right = 8.0
	panel_style.content_margin_top = 3.0
	panel_style.content_margin_bottom = 3.0
	_experience_panel.add_theme_stylebox_override("panel", panel_style)
	add_child(_experience_panel)

	var content := VBoxContainer.new()
	content.name = "ExperienceStatusContent"
	content.add_theme_constant_override("separation", 2)
	content.alignment = BoxContainer.ALIGNMENT_CENTER
	content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_experience_panel.add_child(content)

	var labels := HBoxContainer.new()
	labels.name = "ExperienceStatusLabels"
	labels.add_theme_constant_override("separation", 10)
	labels.alignment = BoxContainer.ALIGNMENT_CENTER
	labels.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	content.add_child(labels)
	var pixel_font := load("res://Font/PressStart2P.ttf") as Font
	_experience_level_label = Label.new()
	_experience_level_label.name = "LevelLabel"
	_experience_level_label.add_theme_font_override("font", pixel_font)
	_experience_level_label.add_theme_font_size_override("font_size", 8)
	_experience_level_label.add_theme_color_override("font_color", Color("#e4b747"))
	_experience_level_label.add_theme_color_override("font_outline_color", Color("#061432"))
	_experience_level_label.add_theme_constant_override("outline_size", 2)
	_experience_level_label.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_experience_level_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_experience_level_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_experience_level_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	_experience_level_label.clip_text = false
	_experience_level_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	labels.add_child(_experience_level_label)
	_experience_value_label = Label.new()
	_experience_value_label.name = "ExperienceValueLabel"
	_experience_value_label.add_theme_font_override("font", pixel_font)
	_experience_value_label.add_theme_font_size_override("font_size", 8)
	_experience_value_label.add_theme_color_override("font_color", Color("#fff0c7"))
	_experience_value_label.add_theme_color_override("font_outline_color", Color("#061432"))
	_experience_value_label.add_theme_constant_override("outline_size", 2)
	_experience_value_label.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_experience_value_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_experience_value_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_experience_value_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	_experience_value_label.clip_text = false
	_experience_value_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	labels.add_child(_experience_value_label)

	_experience_bar = ProgressBar.new()
	_experience_bar.name = "ExperienceProgressBar"
	_experience_bar.custom_minimum_size = Vector2(112.0, 8.0)
	_experience_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_experience_bar.min_value = 0.0
	_experience_bar.show_percentage = false
	_experience_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var track_style := StyleBoxFlat.new()
	track_style.bg_color = Color("#293953")
	track_style.set_corner_radius_all(2)
	var fill_style := StyleBoxFlat.new()
	fill_style.bg_color = Color("#e4b747")
	fill_style.set_corner_radius_all(2)
	_experience_bar.add_theme_stylebox_override("background", track_style)
	_experience_bar.add_theme_stylebox_override("fill", fill_style)
	content.add_child(_experience_bar)

	_experience_gain_label = Label.new()
	_experience_gain_label.name = "ExperienceGainLabel"
	_experience_gain_label.visible = false
	_experience_gain_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_experience_gain_label.add_theme_font_override("font", pixel_font)
	_experience_gain_label.add_theme_font_size_override("font_size", 8)
	_experience_gain_label.add_theme_color_override("font_color", Color("#fff0c7"))
	_experience_gain_label.add_theme_color_override("font_outline_color", Color("#061432"))
	_experience_gain_label.add_theme_constant_override("outline_size", 3)
	_experience_gain_label.z_index = 5
	add_child(_experience_gain_label)
	_refresh_experience_hud()

func _refresh_experience_hud() -> void:
	if _experience_panel == null:
		return
	var required := GameState.get_experience_required_for_next_level()
	_experience_level_label.text = "LEVEL %d" % int(GameState.player_level)
	_experience_value_label.text = "%d/%d EXP" % [int(GameState.experience_points), required]
	_experience_bar.max_value = float(required)
	_experience_bar.value = float(GameState.experience_points)
	_layout_hud()


func _on_experience_changed(state: Dictionary) -> void:
	if String(state.get("type", "")) != "reward":
		_refresh_experience_hud()
		return
	var previous_level := int(state.get("previous_level", GameState.player_level))
	var previous_experience := int(state.get("previous_experience", GameState.experience_points))
	var current_level := int(state.get("level", GameState.player_level))
	var current_experience := int(state.get("experience", GameState.experience_points))
	var current_required := maxi(1, int(state.get("required", GameState.get_experience_required_for_next_level())))
	var levels_gained: Array = state.get("levels_gained", [])
	_experience_level_label.text = "LEVEL %d" % current_level
	_experience_value_label.text = "%d/%d EXP" % [current_experience, current_required]
	_layout_hud()
	if _experience_tween != null and _experience_tween.is_running():
		_experience_tween.kill()
	_experience_tween = create_tween()
	if not levels_gained.is_empty():
		var previous_required := maxi(1, GameState.get_experience_required_for_next_level(previous_level))
		_experience_bar.max_value = float(previous_required)
		_experience_bar.value = float(previous_experience)
		_experience_tween.tween_property(_experience_bar, "value", float(previous_required), 0.22)
		_experience_tween.tween_callback(func():
			_experience_bar.max_value = float(current_required)
			_experience_bar.value = 0.0
		)
		if current_experience > 0:
			_experience_tween.tween_property(_experience_bar, "value", float(current_experience), 0.24)
	else:
		_experience_bar.max_value = float(current_required)
		_experience_bar.value = float(previous_experience)
		_experience_tween.tween_property(_experience_bar, "value", float(current_experience), 0.32)
	_show_experience_gain(int(state.get("amount", 0)))
	var notifications := get_node_or_null("/root/QuestNotificationManager")
	if notifications != null and notifications.has_method("show_system_notification"):
		for reached_level in levels_gained:
			notifications.call("show_system_notification", "LEVEL UP!", "You reached Level %d." % int(reached_level), "level-up:%d" % int(reached_level))


func _layout_game_over_overlay() -> void:
	if game_over_overlay == null:
		return
	var panel := game_over_overlay.get_node_or_null("PanelContainer") as PanelContainer
	var content := game_over_overlay.get_node_or_null("PanelContainer/VBoxContainer") as VBoxContainer
	var title := game_over_overlay.get_node_or_null("PanelContainer/VBoxContainer/Label") as Label
	var description := game_over_overlay.get_node_or_null("PanelContainer/VBoxContainer/Description") as Label
	var spacer := game_over_overlay.get_node_or_null("PanelContainer/VBoxContainer/ContentSpacer") as Control
	var buttons_row := game_over_overlay.get_node_or_null("PanelContainer/VBoxContainer/ButtonsRow") as HBoxContainer
	if panel == null or content == null or title == null or description == null or buttons_row == null or yes_button == null or no_button == null:
		return
	var safe := _safe_viewport_rect()
	var panel_width := minf(340.0, maxf(1.0, safe.size.x - 24.0))
	var panel_height := minf(170.0, maxf(1.0, safe.size.y - 24.0))
	var available_text_width := maxf(1.0, panel_width - 40.0)
	description.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY
	description.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	description.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	description.custom_minimum_size = Vector2(available_text_width, 0.0)
	description.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	buttons_row.alignment = BoxContainer.ALIGNMENT_CENTER
	buttons_row.add_theme_constant_override("separation", 12)
	var retry_width := minf(126.0, maxf(96.0, (panel_width - 56.0) * 0.5))
	yes_button.custom_minimum_size = Vector2(retry_width, 48.0)
	no_button.custom_minimum_size = Vector2(retry_width, 48.0) if yes_button.visible else Vector2(minf(280.0, panel_width - 40.0), 48.0)
	yes_button.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	no_button.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	yes_button.alignment = HORIZONTAL_ALIGNMENT_CENTER
	no_button.alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	title.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY
	title.custom_minimum_size = Vector2(available_text_width, 0.0)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if spacer != null:
		spacer.custom_minimum_size = Vector2(0.0, 4.0)
		spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	content.add_theme_constant_override("separation", 8)
	var panel_size := Vector2(panel_width, panel_height)
	panel.custom_minimum_size = panel_size
	panel.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	panel.position = safe.position + (safe.size - panel_size) * 0.5
	panel.size = panel_size


func _estimate_text_lines(text: String, font: Font, font_size: int, available_width: float) -> int:
	if font == null or text.is_empty():
		return 1
	var total_lines := 0
	for paragraph in text.split("\n"):
		var line := ""
		for word in paragraph.split(" ", false):
			var candidate := word if line.is_empty() else line + " " + word
			if line.is_empty() or font.get_string_size(candidate, HORIZONTAL_ALIGNMENT_LEFT, -1.0, font_size).x <= available_width:
				line = candidate
			else:
				total_lines += 1
				line = word
			while font.get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1.0, font_size).x > available_width and line.length() > 1:
				var split_at := line.length() - 1
				while split_at > 1 and font.get_string_size(line.substr(0, split_at), HORIZONTAL_ALIGNMENT_LEFT, -1.0, font_size).x > available_width:
					split_at -= 1
				total_lines += 1
				line = line.substr(split_at)
		total_lines += 1
	return maxi(1, total_lines)


func _show_experience_gain(amount: int) -> void:
	if amount <= 0 or _experience_gain_label == null:
		return
	if _experience_gain_tween != null and _experience_gain_tween.is_running():
		_experience_gain_tween.kill()
	_experience_gain_label.text = "+%d EXP" % amount
	_experience_gain_label.visible = true
	_experience_gain_label.modulate = Color.WHITE
	_layout_hud()
	_experience_gain_tween = create_tween()
	_experience_gain_tween.set_parallel(true)
	_experience_gain_tween.tween_property(_experience_gain_label, "position:y", _experience_gain_label.position.y - 12.0, 0.7)
	_experience_gain_tween.tween_property(_experience_gain_label, "modulate:a", 0.0, 0.7)
	_experience_gain_tween.chain().tween_callback(func(): _experience_gain_label.visible = false)


func _estimate_quest_lines(objective: String, available_width: float) -> int:
	if objective.is_empty():
		return 1
	var font := quest_label.get_theme_font("font")
	var font_size := quest_label.get_theme_font_size("font_size")
	var line_width := 0.0
	var lines := 1
	for word in objective.split(" ", false):
		var word_width := font.get_string_size(word, HORIZONTAL_ALIGNMENT_LEFT, -1.0, font_size).x
		var space_width := font.get_string_size(" ", HORIZONTAL_ALIGNMENT_LEFT, -1.0, font_size).x if line_width > 0.0 else 0.0
		if line_width > 0.0 and line_width + space_width + word_width > available_width:
			lines += 1
			line_width = word_width
		else:
			line_width += space_width + word_width
	return lines


func _get_active_quest_text() -> String:
	if GameState.has_method("get_current_quest_text"):
		var authoritative_text := String(GameState.call("get_current_quest_text")).strip_edges()
		if not authoritative_text.is_empty() and authoritative_text != GameState.DEFAULT_QUEST:
			return authoritative_text
	if bool(GameState.journey_complete):
		return "Math Champion"
	if GameState.is_tutorial_active():
		return GameState.TUTORIAL_QUEST
	if GameState.current_task_index >= 0 and GameState.current_task_index < GameState.tasks.size():
		return String(GameState.tasks[GameState.current_task_index].get("quest_text", "")).strip_edges()

	var fallback_quest := GameState.current_quest.strip_edges()
	return "" if fallback_quest == GameState.DEFAULT_QUEST else fallback_quest
