extends Control

const SAVE_ENTRY_SCENE := preload("res://ui/save_entry.tscn")
const LoadingScreenController := preload("res://scripts/loading_screen.gd")
const LOADING_SCENE_PATH := "res://scenes/loading_screen.tscn"
const TERMS_GATE_SCRIPT := preload("res://scripts/terms_gate.gd")
const CONFIRMATION_FONT: Font = preload("res://Font/PressStart2P.ttf")
const SLOW_ONLINE_VERIFICATION_FEEDBACK_DELAY_SECONDS := 0.75
const WORLD_MAP_CAROUSEL_SCENE := preload("res://tools/new_game_world_map_carousel.tscn")
const LOAD_GAME_LAYOUT_SIZE := Vector2(1215.0, 545.0)
const BACKGROUND_MENU_POSITION := Vector2(608.0, 271.0)
const BACKGROUND_MENU_SCALE := Vector2(0.7916665, 0.53320307)
const LOAD_GAME_ART_POSITION := Vector2(608.0, 304.0)
const LOAD_GAME_ART_SCALE := Vector2(0.82747394, 0.6645508)
const SAVE_PANEL_POSITION := Vector2(182.25, 114.45)
const SAVE_PANEL_SIZE := Vector2(850.5, 392.4)
const TITLE_POSITION := Vector2(400.0, 58.0)
const TITLE_SIZE := Vector2(414.0, 46.0)
const BACK_BUTTON_POSITION := Vector2(182.0, 438.0)
const BACK_BUTTON_SIZE := Vector2(148.0, 43.0)

@onready var saves_container: VBoxContainer = $TextureRect/SavePanel/MarginContainer/Content/ScrollContainer/SavesContainer
@onready var empty_label: Label = $TextureRect/SavePanel/MarginContainer/Content/EmptyLabel
@onready var delete_confirmation: ConfirmationDialog = $DeleteSaveConfirmation
@onready var delete_all_button: Button = get_node_or_null("TextureRect/SavePanel/MarginContainer/Content/Footer/DeleteAllButton") as Button
@onready var delete_all_confirmation: ConfirmationDialog = get_node_or_null("DeleteAllSaveConfirmation") as ConfirmationDialog
@onready var save_footer: HBoxContainer = get_node_or_null("TextureRect/SavePanel/MarginContainer/Content/Footer") as HBoxContainer
@onready var load_background: TextureRect = get_node_or_null("TextureRect") as TextureRect
@onready var background_menu: Sprite2D = get_node_or_null("TextureRect/BackgroundMenu") as Sprite2D
@onready var load_game_art: Sprite2D = get_node_or_null("TextureRect/Loadgame") as Sprite2D
@onready var save_panel: PanelContainer = get_node_or_null("TextureRect/SavePanel") as PanelContainer
@onready var title_label: Label = get_node_or_null("Label") as Label
@onready var back_button: Button = get_node_or_null("Button") as Button

var _save_transitioning: bool = false
var _pending_delete_path: String = ""
var _delete_all_pending: bool = false
var _student_terms_gate: Control
var _online_verification_pending: bool = false
var _all_visible_saves: Array[Dictionary] = []
var _available_worlds: Dictionary = {"oakleaf": true, "city_of_knowledge": false, "pinehill": false}
var _selected_world_key := ""
var _world_picker: Node
var _change_world_button: Button
var _unclassified_save_count := 0

func _ready() -> void:
	MusicManager.play_for_scene(scene_file_path)
	_configure_confirmation_dialog(delete_confirmation, true)
	if delete_all_confirmation != null:
		_configure_confirmation_dialog(delete_all_confirmation, true)
	if not delete_confirmation.confirmed.is_connected(_on_delete_confirmed):
		delete_confirmation.confirmed.connect(_on_delete_confirmed)
	if not delete_confirmation.canceled.is_connected(_on_delete_canceled):
		delete_confirmation.canceled.connect(_on_delete_canceled)
	if not delete_confirmation.close_requested.is_connected(_on_delete_canceled):
		delete_confirmation.close_requested.connect(_on_delete_canceled)
	if delete_all_button != null and not delete_all_button.pressed.is_connected(_on_delete_all_requested):
		delete_all_button.pressed.connect(_on_delete_all_requested)
	if delete_all_confirmation != null and not delete_all_confirmation.confirmed.is_connected(_on_delete_all_confirmed):
		delete_all_confirmation.confirmed.connect(_on_delete_all_confirmed)
	if delete_all_confirmation != null and not delete_all_confirmation.canceled.is_connected(_on_delete_all_canceled):
		delete_all_confirmation.canceled.connect(_on_delete_all_canceled)
	if delete_all_confirmation != null and not delete_all_confirmation.close_requested.is_connected(_on_delete_all_canceled):
		delete_all_confirmation.close_requested.connect(_on_delete_all_canceled)
	if not get_viewport().size_changed.is_connected(_apply_fixed_canvas_layout):
		get_viewport().size_changed.connect(_apply_fixed_canvas_layout)
	_create_change_world_button()
	_refresh_save_list()
	_apply_fixed_canvas_layout()


func _apply_fixed_canvas_layout() -> void:
	if not is_inside_tree():
		return
	var viewport_size := get_viewport().get_visible_rect().size
	if viewport_size.x <= 0.0 or viewport_size.y <= 0.0:
		return
	# Keep the phone-authored Load Game composition at its designed size on larger
	# windows. Smaller viewports scale the complete composition uniformly and
	# center it, leaving the surrounding viewport clear for intentional bars.
	var uniform_scale := minf(1.0, minf(viewport_size.x / LOAD_GAME_LAYOUT_SIZE.x, viewport_size.y / LOAD_GAME_LAYOUT_SIZE.y))
	var origin := (viewport_size - LOAD_GAME_LAYOUT_SIZE * uniform_scale) * 0.5
	if background_menu != null:
		background_menu.position = origin + BACKGROUND_MENU_POSITION * uniform_scale
		background_menu.scale = BACKGROUND_MENU_SCALE * uniform_scale
	if load_game_art != null:
		load_game_art.position = origin + LOAD_GAME_ART_POSITION * uniform_scale
		load_game_art.scale = LOAD_GAME_ART_SCALE * uniform_scale
	if save_panel != null:
		save_panel.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
		save_panel.position = origin + SAVE_PANEL_POSITION * uniform_scale
		save_panel.size = SAVE_PANEL_SIZE
		save_panel.scale = Vector2.ONE * uniform_scale
	if title_label != null:
		title_label.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
		title_label.position = origin + TITLE_POSITION * uniform_scale
		title_label.size = TITLE_SIZE
		title_label.scale = Vector2.ONE * uniform_scale
	if back_button != null:
		back_button.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
		back_button.position = origin + BACK_BUTTON_POSITION * uniform_scale
		back_button.size = BACK_BUTTON_SIZE
		back_button.scale = Vector2.ONE * uniform_scale


func _configure_confirmation_dialog(dialog: ConfirmationDialog, destructive_action: bool) -> void:
	if dialog == null:
		return
	dialog.process_mode = Node.PROCESS_MODE_ALWAYS
	dialog.exclusive = true
	dialog.unresizable = true
	dialog.borderless = true
	dialog.transient = true
	dialog.mode = Window.MODE_WINDOWED
	dialog.min_size = Vector2i(480, 180)
	var panel_style := StyleBoxFlat.new()
	panel_style.bg_color = Color(0.025, 0.055, 0.16, 1.0)
	panel_style.border_color = Color(0.94902, 0.823529, 0.443137, 1.0)
	panel_style.set_border_width_all(4)
	panel_style.content_margin_left = 20.0
	panel_style.content_margin_right = 20.0
	panel_style.content_margin_top = 18.0
	panel_style.content_margin_bottom = 18.0
	panel_style.shadow_color = Color(0.0, 0.0, 0.0, 0.72)
	panel_style.shadow_size = 6
	panel_style.shadow_offset = Vector2(3.0, 3.0)
	dialog.add_theme_stylebox_override("panel", panel_style)
	dialog.add_theme_stylebox_override("titlebar", _make_confirmation_titlebar_style())
	dialog.add_theme_stylebox_override("titlebar_selected", _make_confirmation_titlebar_style())
	dialog.add_theme_color_override("title_color", Color(1.0, 0.82, 0.32, 1.0))
	dialog.add_theme_font_override("title_font", CONFIRMATION_FONT)
	dialog.add_theme_font_size_override("title_font_size", 9)
	dialog.add_theme_color_override("font_color", Color(0.96, 0.91, 0.77, 1.0))
	dialog.add_theme_color_override("font_hover_color", Color(1.0, 0.95, 0.78, 1.0))
	dialog.add_theme_font_override("font", CONFIRMATION_FONT)
	dialog.add_theme_font_size_override("font_size", 10)
	var prompt := dialog.get_label()
	if prompt != null:
		prompt.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		prompt.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		prompt.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	for button: Button in [dialog.get_ok_button(), dialog.get_cancel_button()]:
		button.custom_minimum_size = Vector2(142.0, 42.0)
		button.add_theme_font_override("font", CONFIRMATION_FONT)
		button.add_theme_font_size_override("font_size", 8)
		button.add_theme_color_override("font_color", Color(0.98, 0.86, 0.5, 1.0))
		button.add_theme_color_override("font_hover_color", Color(1.0, 0.97, 0.82, 1.0))
		button.add_theme_color_override("font_pressed_color", Color(0.93, 0.75, 0.32, 1.0))
		var destructive: bool = destructive_action and button == dialog.get_ok_button()
		button.add_theme_stylebox_override("normal", _make_confirmation_button_style(false, destructive))
		button.add_theme_stylebox_override("hover", _make_confirmation_button_style(true, destructive))
		button.add_theme_stylebox_override("pressed", _make_confirmation_button_style(false, destructive, true))


func _make_confirmation_titlebar_style() -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.025, 0.055, 0.16, 1.0)
	style.border_color = Color(0.94902, 0.823529, 0.443137, 1.0)
	style.border_width_bottom = 2
	style.content_margin_left = 14.0
	style.content_margin_right = 14.0
	style.content_margin_top = 8.0
	style.content_margin_bottom = 6.0
	return style


func _make_confirmation_button_style(hovered: bool, destructive: bool, pressed: bool = false) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	if destructive:
		style.bg_color = Color(0.40, 0.075, 0.11, 1.0) if not pressed else Color(0.28, 0.045, 0.07, 1.0)
		if hovered:
			style.bg_color = Color(0.58, 0.12, 0.15, 1.0)
	else:
		style.bg_color = Color(0.035, 0.16, 0.43, 1.0) if not pressed else Color(0.02, 0.095, 0.29, 1.0)
		if hovered:
			style.bg_color = Color(0.08, 0.27, 0.58, 1.0)
	style.border_color = Color(1.0, 0.78, 0.24, 1.0)
	style.set_border_width_all(3)
	style.content_margin_left = 10.0
	style.content_margin_right = 10.0
	style.content_margin_top = 6.0
	style.content_margin_bottom = 6.0
	return style


func _refresh_save_list() -> void:
	for child in saves_container.get_children():
		child.queue_free()

	if not _has_valid_session_identity():
		empty_label.text = "Sign in from New Game to view your saved games."
		empty_label.visible = true
		if delete_all_button != null:
			delete_all_button.disabled = true
		_all_visible_saves.clear()
		_available_worlds = {"oakleaf": true, "city_of_knowledge": false, "pinehill": false}
		_unclassified_save_count = 0
		_selected_world_key = ""
		if is_instance_valid(_world_picker):
			_world_picker.queue_free()
			_world_picker = null
		if _change_world_button != null:
			_change_world_button.hide()
		return

	_all_visible_saves = GameState.list_saves()
	_available_worlds = _available_worlds_for_saves(_all_visible_saves)
	_unclassified_save_count = 0
	for save_data in _all_visible_saves:
		if classify_saved_world(save_data).is_empty():
			_unclassified_save_count += 1
	if _selected_world_key.is_empty():
		for child in saves_container.get_children():
			child.queue_free()
		empty_label.text = _unknown_save_notice("Choose a world to view its saved games.")
		empty_label.visible = true
		if delete_all_button != null:
			delete_all_button.disabled = true
		if _change_world_button != null:
			_change_world_button.hide()
		_open_world_picker()
		return
	_render_selected_world_saves()


func _render_selected_world_saves() -> void:
	for child in saves_container.get_children():
		child.queue_free()
	var saves: Array[Dictionary] = []	
	for save_data in _all_visible_saves:
		if classify_saved_world(save_data) == _selected_world_key:
			saves.append(save_data)
	var world_name := _world_name(_selected_world_key)
	empty_label.text = _unknown_save_notice("No saved games in %s." % world_name)
	empty_label.visible = saves.is_empty() or _unclassified_save_count > 0
	var has_manual_save := false
	for save_data in _all_visible_saves:
		if String(save_data.get("save_kind", "")) == "manual":
			has_manual_save = true
			break
	if delete_all_button != null:
		delete_all_button.disabled = _save_transitioning or not has_manual_save
	if _change_world_button != null:
		_change_world_button.visible = true
		_change_world_button.disabled = _save_transitioning

	for index in range(saves.size()):
		var save_data: Dictionary = saves[index]
		var save_entry: Control = SAVE_ENTRY_SCENE.instantiate() as Control
		saves_container.add_child(save_entry)
		save_entry.setup(save_data)
		save_entry.set_slot_number(int(save_data.get("slot_number", index + 1)))
		save_entry.save_selected.connect(_on_save_selected)
		save_entry.save_delete_requested.connect(_on_delete_requested)
	if is_instance_valid(_world_picker):
		_world_picker.queue_free()
		_world_picker = null


func _create_change_world_button() -> void:
	if save_footer == null or delete_all_button == null or _change_world_button != null:
		return
	_change_world_button = delete_all_button.duplicate(0) as Button
	if _change_world_button == null:
		return
	_change_world_button.name = "ChangeWorldButton"
	_change_world_button.text = "CHANGE WORLD"
	_change_world_button.hide()
	save_footer.add_child(_change_world_button)
	_change_world_button.pressed.connect(_on_change_world_requested)


func _on_change_world_requested() -> void:
	if _save_transitioning or not _has_valid_session_identity():
		return
	_selected_world_key = ""
	_open_world_picker()


func _open_world_picker() -> void:
	if not _has_valid_session_identity():
		return
	if is_instance_valid(_world_picker):
		var overlay := _world_picker.get_node_or_null("OverlayLayer") as CanvasLayer
		if overlay != null:
			overlay.show()
		return
	if WORLD_MAP_CAROUSEL_SCENE == null:
		empty_label.text = "World map preview is unavailable. Your saves are unchanged."
		empty_label.visible = true
		return
	_world_picker = WORLD_MAP_CAROUSEL_SCENE.instantiate()
	_world_picker.name = "LoadGameWorldPicker"
	add_child(_world_picker)
	if _world_picker.has_signal("load_world_selected"):
		_world_picker.connect("load_world_selected", Callable(self, "_on_load_world_selected"))
	if _world_picker.has_signal("load_selection_cancelled"):
		_world_picker.connect("load_selection_cancelled", Callable(self, "_on_load_selection_cancelled"))
	var background_texture: Texture2D = load_background.texture if load_background != null else null
	_world_picker.call("initialize_for_load", background_texture, _available_worlds)


func _on_load_world_selected(world_key: String) -> void:
	if not _has_valid_session_identity() or world_key not in ["oakleaf", "city_of_knowledge", "pinehill"]:
		return
	_selected_world_key = world_key
	_render_selected_world_saves()


func _on_load_selection_cancelled() -> void:
	_selected_world_key = ""
	for child in saves_container.get_children():
		child.queue_free()
	if is_instance_valid(_world_picker):
		_world_picker.queue_free()
		_world_picker = null
	empty_label.text = _unknown_save_notice("Choose a world to view its saved games.")
	empty_label.visible = true
	if _change_world_button != null:
		_change_world_button.text = "CHOOSE WORLD"
		_change_world_button.visible = true
		_change_world_button.disabled = false


func _available_worlds_for_saves(saves: Array[Dictionary]) -> Dictionary:
	var available := {"oakleaf": true, "city_of_knowledge": false, "pinehill": false}
	for save_data in saves:
		var save_world := classify_saved_world(save_data)
		if not save_world.is_empty():
			available[save_world] = true
		if bool(save_data.get("city_of_knowledge_unlocked", false)) or bool(save_data.get("city_next_path_unlocked", false)):
			available["city_of_knowledge"] = true
		if bool(save_data.get("pinehill_unlocked", false)):
			available["pinehill"] = true
	return available


static func classify_saved_world(save_data: Dictionary) -> String:
	var scene_path := String(save_data.get("scene_path", "")).strip_edges().replace("\\", "/").to_lower()
	match scene_path:
		"res://scenes/oak_leaf_village.tscn", "res://interiors/player_house.tscn", "res://interiors/teacher_house.tscn", "res://interiors/npc_house.tscn":
			return "oakleaf"
		"res://scenes/city_of_knowledge.tscn", "res://interiors/school.tscn", "res://interiors/hotel.tscn":
			return "city_of_knowledge"
		"res://scenes/2nd village/pinehill village.tscn":
			return "pinehill"
	var current_map := String(save_data.get("current_map", "")).strip_edges().to_lower()
	match current_map:
		"oakleaf village", "player house", "teacher house", "npc house":
			return "oakleaf"
		"city of knowledge", "school", "hotel":
			return "city_of_knowledge"
		"pinehill village":
			return "pinehill"
	return ""


func _world_name(world_key: String) -> String:
	match world_key:
		"oakleaf": return "Oakleaf Village"
		"city_of_knowledge": return "City of Knowledge"
		"pinehill": return "Pinehill Village"
	return "the selected world"


func _unknown_save_notice(message: String) -> String:
	if _unclassified_save_count <= 0:
		return message
	return "%s %d older save(s) have no recognized world location and remain hidden from this list." % [message, _unclassified_save_count]


func _on_delete_requested(save_path: String) -> void:
	if _save_transitioning or save_path.is_empty():
		return
	_pending_delete_path = save_path
	delete_confirmation.popup_centered()


func _on_delete_confirmed() -> void:
	var save_path := _pending_delete_path
	_pending_delete_path = ""
	if save_path.is_empty():
		return
	if GameState.delete_save(save_path):
		_refresh_save_list()
		return

	empty_label.text = "Unable to delete selected save."
	empty_label.visible = true


func _on_delete_canceled() -> void:
	_pending_delete_path = ""

func _on_delete_all_requested() -> void:
	if _save_transitioning or delete_all_confirmation == null:
		return
	_delete_all_pending = true
	delete_all_confirmation.popup_centered()

func _on_delete_all_confirmed() -> void:
	if not _delete_all_pending:
		return
	_delete_all_pending = false
	var deletion_result: Dictionary = GameState.delete_all_saves()
	var deletion_failed := int(deletion_result.get("failed_count", 0)) > 0

	_refresh_save_list()
	if deletion_failed:
		empty_label.text = "Unable to delete all saved games."
		empty_label.visible = true

func _on_delete_all_canceled() -> void:
	_delete_all_pending = false


func _has_valid_session_identity() -> bool:
	return GameState.has_verified_player_session() \
			and GameState.is_valid_existing_student_id(String(GameState.student_id).strip_edges()) \
			and GameState.is_valid_six_digit_id(String(GameState.parent_id).strip_edges())

func _on_save_selected(save_path: String) -> void:
	if _save_transitioning or not _has_valid_session_identity():
		return

	_save_transitioning = true
	var save_data: Dictionary = GameState.peek_save_data(save_path)
	if save_data.is_empty():
		empty_label.text = "Unable to load selected save."
		empty_label.visible = true
		_save_transitioning = false
		return
	if not bool(save_data.get("loadable", false)):
		empty_label.text = String(save_data.get("save_error", "This save is unavailable. Delete it or create a new save."))
		empty_label.visible = true
		_save_transitioning = false
		return
	var selected_student_id := String(save_data.get("student_id", "")).strip_edges()
	if not await _ensure_terms_accepted_for_student(selected_student_id):
		empty_label.text = "Please accept the Terms & Conditions before loading this save."
		empty_label.visible = true
		_save_transitioning = false
		return

	empty_label.hide()
	_online_verification_pending = true
	call_deferred("_show_slow_online_verification_status_after_delay")
	var cycle_result: Dictionary = await RemoteSync.request_learning_cycle(
		String(save_data.get("student_id", "")),
		String(save_data.get("parent_id", ""))
	)
	var cycle_descriptor: Dictionary = cycle_result.get("learning_cycle", {}) if bool(cycle_result.get("ok", false)) else {}
	save_data = GameState.annotate_save_learning_cycle(save_data, cycle_descriptor)
	if not bool(save_data.get("loadable", false)):
		_online_verification_pending = false
		empty_label.text = String(save_data.get("save_error", cycle_result.get("error", "Unable to verify Learning Cycle. Connect to continue.")))
		empty_label.visible = true
		_save_transitioning = false
		return

	var scene_path: String = String(save_data.get("scene_path", ""))
	if scene_path.is_empty():
		_online_verification_pending = false
		empty_label.hide()
		_save_transitioning = false
		return

	var playtime_result: Dictionary = await RemoteSync.request_playtime_session({
		"_force_refresh": true,
		"student_id": String(save_data.get("student_id", "")),
		"parent_id": String(save_data.get("parent_id", "")),
		"student_name": String(save_data.get("player_name", "")),
		"grade_level": String(save_data.get("grade_level", "")),
		"section": ""
	})
	_online_verification_pending = false
	if not playtime_result.ok or playtime_result.get("can_play", true) == false or playtime_result.get("should_block", false) == true:
		var error_message := String(playtime_result.get("error", "Unable to connect to playtime service."))
		if playtime_result.get("status", 0) == 403 or playtime_result.get("should_block", false) == true:
			error_message = String(playtime_result.get("error", "Daily playtime limit reached."))
		empty_label.text = error_message
		empty_label.visible = true
		_save_transitioning = false
		return
	empty_label.hide()
	var authoritative_start_cycle: Variant = playtime_result.get("learning_cycle", {})
	var verified_learning_cycle: Dictionary = cycle_descriptor
	if GameState.set_learning_cycle_descriptor_is_valid(authoritative_start_cycle):
		verified_learning_cycle = authoritative_start_cycle
	if not GameState.set_learning_cycle_descriptor_is_valid(verified_learning_cycle):
		await RemoteSync.request_end_playtime_session()
		empty_label.text = "Unable to verify Learning Cycle. Connect to continue."
		empty_label.visible = true
		_save_transitioning = false
		return
	save_data = GameState.annotate_save_learning_cycle(save_data, verified_learning_cycle)
	if not bool(save_data.get("loadable", false)):
		await RemoteSync.request_end_playtime_session()
		empty_label.text = String(save_data.get("save_error", "Learning Cycle mismatch"))
		empty_label.visible = true
		_save_transitioning = false
		return

	var applied_save: Dictionary = GameState.load_save(save_path, false, verified_learning_cycle)
	if applied_save.is_empty():
		empty_label.text = "Unable to load selected save."
		empty_label.visible = true
		_save_transitioning = false
		return
	GameState.set_learning_cycle(verified_learning_cycle)
	if GameState.has_method("clear_load_game_browse_context"):
		GameState.clear_load_game_browse_context()

	LoadingScreenController.prepare_load_game(scene_path)
	var result: int = get_tree().change_scene_to_file(LOADING_SCENE_PATH)
	if result != OK:
		LoadingScreenController.cancel_pending_request()
		_save_transitioning = false
		if GameState.has_method("clear_load_game_browse_context"):
			GameState.clear_load_game_browse_context()


func resolve_back_navigation() -> String:
	if GameState.has_method("cancel_load_game_browse"):
		var context: Dictionary = GameState.cancel_load_game_browse()
		if bool(context.get("ok", false)):
			return String(context.get("scene_path", "res://scenes/main_menu.tscn"))
	return "res://scenes/main_menu.tscn"


func _show_slow_online_verification_status_after_delay() -> void:
	await get_tree().create_timer(SLOW_ONLINE_VERIFICATION_FEEDBACK_DELAY_SECONDS).timeout
	if _online_verification_pending and is_inside_tree():
		empty_label.text = "Connecting..."
		empty_label.visible = true


func _ensure_terms_accepted_for_student(for_student_id: String) -> bool:
	if for_student_id.is_empty():
		return false
	if GameState.has_current_terms_app_acceptance():
		return true
	if is_instance_valid(_student_terms_gate):
		return false
	_student_terms_gate = TERMS_GATE_SCRIPT.new() as Control
	_student_terms_gate.name = "LoadStudentTermsGate"
	add_child(_student_terms_gate)
	var completion_state := {"accepted": false, "cancelled": false}
	_student_terms_gate.accepted.connect(func() -> void: completion_state["accepted"] = true)
	_student_terms_gate.cancelled.connect(func() -> void: completion_state["cancelled"] = true)
	while is_instance_valid(_student_terms_gate) and not bool(completion_state["accepted"]) and not bool(completion_state["cancelled"]):
		await get_tree().process_frame
	if is_instance_valid(_student_terms_gate):
		_student_terms_gate.queue_free()
	_student_terms_gate = null
	return bool(completion_state["accepted"]) and GameState.has_current_terms_app_acceptance()
