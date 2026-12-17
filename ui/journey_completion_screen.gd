extends CanvasLayer

signal closed

const PANEL_MAX_SIZE := Vector2(2200.0, 1400.0)
const END_CARD_DURATION := 1.6
const END_CARD_FADE_IN := 0.32
const END_CARD_FADE_OUT := 0.28
const PIXEL_FONT := preload("res://Font/PressStart2P.ttf")
const COMPLETION_STING := preload("res://audio/completed.mp3")
const COMPLETION_FRAME := preload("res://Images/newgame.png")
const MENU_BACKGROUND := preload("res://Images/Background-Menu.png")
const LAUREL_LEFT := preload("res://dahonleft.png")
const LAUREL_RIGHT := preload("res://dahonright.png")

var selected_action := ""
var _action_selected := false
var _screen_root: Control
var _background: TextureRect
var _backdrop: ColorRect
var _panel: PanelContainer
var _frame_style: StyleBoxTexture
var _the_end_card: CenterContainer
var _the_end_label: Label
var _end_card_rule_top: ColorRect
var _end_card_rule_bottom: ColorRect
var _summary_content: VBoxContainer
var _summary_rows: VBoxContainer
var _completion_sound: AudioStreamPlayer
var _champion_plaque: PanelContainer
var _champion_label: Label
var _title_label: Label
var _congratulations_label: Label
var _adventure_label: Label
var _main_menu_button: Button
var _font_scale := 1.0


func _ready() -> void:
	layer = 20
	build_screen()
	_apply_layout(get_viewport().get_visible_rect().size)
	get_viewport().size_changed.connect(_on_viewport_size_changed)
	_play_presentation()


func build_screen() -> void:
	_screen_root = Control.new()
	_screen_root.name = "ScreenRoot"
	_screen_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_screen_root.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_screen_root)

	_background = TextureRect.new()
	_background.name = "CompletionBackground"
	_background.texture = MENU_BACKGROUND
	_background.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_background.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	_background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_background.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_screen_root.add_child(_background)

	_backdrop = ColorRect.new()
	_backdrop.name = "DimBackdrop"
	_backdrop.color = Color(0.012, 0.025, 0.067, 0.84)
	_backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_backdrop.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_screen_root.add_child(_backdrop)

	_panel = PanelContainer.new()
	_panel.name = "CompletionPanel"
	_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_frame_style = _build_panel_style()
	_panel.add_theme_stylebox_override("panel", _frame_style)
	_panel.visible = false
	_screen_root.add_child(_panel)

	_the_end_card = CenterContainer.new()
	_the_end_card.name = "TheEndCard"
	_the_end_card.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_the_end_card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_screen_root.add_child(_the_end_card)
	var end_card_content := VBoxContainer.new()
	end_card_content.name = "EndCardContent"
	end_card_content.alignment = BoxContainer.ALIGNMENT_CENTER
	end_card_content.add_theme_constant_override("separation", 14)
	end_card_content.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_the_end_card.add_child(end_card_content)

	_end_card_rule_top = _make_end_card_rule("EndCardTopRule")
	end_card_content.add_child(_end_card_rule_top)
	_the_end_label = _make_label("THE END", 44, Color(1.0, 0.81, 0.35))
	_the_end_label.name = "TheEndLabel"
	_the_end_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	_the_end_label.custom_minimum_size = Vector2(360.0, 58.0)
	_the_end_label.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_the_end_label.clip_text = false
	end_card_content.add_child(_the_end_label)
	_end_card_rule_bottom = _make_end_card_rule("EndCardBottomRule")
	end_card_content.add_child(_end_card_rule_bottom)

	_summary_content = VBoxContainer.new()
	_summary_content.name = "SummaryContent"
	_summary_content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_summary_content.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_summary_content.add_theme_constant_override("separation", 7)
	_summary_content.visible = false
	_panel.add_child(_summary_content)

	_title_label = _make_label("THERESIAN'S QUEST COMPLETE", 32, Color(1.0, 0.81, 0.35))
	_title_label.name = "TitleLabel"
	_title_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	_title_label.custom_minimum_size.y = 50.0
	_title_label.clip_text = false
	_summary_content.add_child(_title_label)

	_champion_plaque = PanelContainer.new()
	_champion_plaque.name = "ChampionPlaque"
	_champion_plaque.custom_minimum_size = Vector2(500.0, 60.0)
	_champion_plaque.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_champion_plaque.add_theme_stylebox_override("panel", _build_plaque_style())
	var champion_row := HBoxContainer.new()
	champion_row.name = "ChampionRow"
	champion_row.alignment = BoxContainer.ALIGNMENT_CENTER
	champion_row.add_theme_constant_override("separation", 12)
	_champion_plaque.add_child(champion_row)
	var left_laurel := _make_laurel(LAUREL_LEFT, "ChampionLaurelLeft")
	champion_row.add_child(left_laurel)
	_champion_label = _make_label("MATH CHAMPION", 25, Color(1.0, 0.88, 0.52))
	_champion_label.name = "ChampionLabel"
	_champion_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	_champion_label.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_champion_label.clip_text = false
	champion_row.add_child(_champion_label)
	var right_laurel := _make_laurel(LAUREL_RIGHT, "ChampionLaurelRight")
	champion_row.add_child(right_laurel)
	_summary_content.add_child(_champion_plaque)

	var congratulations_panel := PanelContainer.new()
	congratulations_panel.name = "CongratulationsPanel"
	congratulations_panel.custom_minimum_size.y = 76.0
	congratulations_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	congratulations_panel.add_theme_stylebox_override("panel", _build_message_style())
	var congratulations_stack := VBoxContainer.new()
	congratulations_stack.name = "CongratulationsStack"
	congratulations_stack.alignment = BoxContainer.ALIGNMENT_CENTER
	congratulations_stack.add_theme_constant_override("separation", 3)
	congratulations_panel.add_child(congratulations_stack)
	_congratulations_label = _make_label("Congratulations!", 21, Color(1.0, 0.84, 0.42))
	_congratulations_label.name = "CongratulationsLabel"
	_congratulations_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	congratulations_stack.add_child(_congratulations_label)
	_adventure_label = _make_label("You completed your Mathematics Adventure!", 15, Color(0.97, 0.97, 1.0))
	_adventure_label.name = "AdventureCompleteLabel"
	_adventure_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	congratulations_stack.add_child(_adventure_label)
	_summary_content.add_child(congratulations_panel)

	var results_divider := _make_results_rule("SummaryDivider")
	_summary_content.add_child(results_divider)

	_summary_rows = VBoxContainer.new()
	_summary_rows.name = "SummaryRows"
	_summary_rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_summary_rows.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_summary_rows.add_theme_constant_override("separation", 1)
	_summary_content.add_child(_summary_rows)
	_populate_summary_rows()

	var actions := CenterContainer.new()
	actions.name = "Actions"
	actions.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	actions.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_summary_content.add_child(actions)

	_main_menu_button = _make_button("Main Menu", "MainMenuButton")
	_main_menu_button.pressed.connect(_select_action.bind("main_menu"))
	actions.add_child(_main_menu_button)

	_completion_sound = AudioStreamPlayer.new()
	_completion_sound.name = "CompletionSound"
	_completion_sound.stream = COMPLETION_STING
	_completion_sound.bus = AudioSettingsManager.SFX_BUS_NAME
	_completion_sound.max_polyphony = 1
	add_child(_completion_sound)

func build_summary_rows() -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	var player_name_value := String(GameState.player_name).strip_edges()
	if not player_name_value.is_empty():
		rows.append({"label": "Student", "value": player_name_value})
	var grade := String(GameState.grade_level).strip_edges()
	if not grade.is_empty():
		rows.append({"label": "Grade", "value": grade})
	if GameState.journey_complete:
		for region_name in ["Oak Leaf", "City of Knowledge", "Pinehill", "Math Teacher"]:
			rows.append({"label": region_name, "value": "Completed"})
	var answered := int(GameState.total_questions)
	if answered > 0:
		rows.append({"label": "Correct Answers", "value": str(int(GameState.correct_answers))})
		var incorrect := maxi(0, int(GameState.incorrect_answers))
		if incorrect > 0:
			rows.append({"label": "Incorrect Answers", "value": str(incorrect)})
		rows.append({"label": "Total Answers", "value": str(answered)})
	return rows


func get_panel_rect_for_viewport(viewport_size: Vector2) -> Rect2:
	var horizontal_margin := clampf(viewport_size.x * 0.025, 20.0, 64.0)
	var vertical_margin := clampf(viewport_size.y * 0.04, 18.0, 44.0)
	var available_size := Vector2(
		maxf(0.0, viewport_size.x - horizontal_margin * 2.0),
		maxf(0.0, viewport_size.y - vertical_margin * 2.0)
	)
	var panel_size := Vector2(
		minf(PANEL_MAX_SIZE.x, available_size.x),
		minf(PANEL_MAX_SIZE.y, available_size.y)
	)
	return Rect2((viewport_size - panel_size) * 0.5, panel_size)

func _populate_summary_rows() -> void:
	for child in _summary_rows.get_children():
		child.queue_free()
	for row_value in build_summary_rows():
		var row_data: Dictionary = row_value
		var row_key := String(row_data["label"]).replace(" ", "")
		var row := HBoxContainer.new()
		row.name = "SummaryRow_%s" % row_key
		row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.size_flags_vertical = Control.SIZE_EXPAND_FILL
		row.custom_minimum_size.y = 24.0

		var label := _make_label(String(row_data["label"]), 16, Color(1.0, 0.83, 0.42))
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		label.name = "SummaryLabel_%s" % row_key
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		label.size_flags_stretch_ratio = 0.33
		label.autowrap_mode = TextServer.AUTOWRAP_OFF
		label.clip_text = false
		row.add_child(label)

		var value := _make_label(String(row_data["value"]), 16, Color(1.0, 0.92, 0.7))
		value.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		value.name = "SummaryValue_%s" % row_key
		value.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		value.size_flags_stretch_ratio = 0.67
		value.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		value.clip_text = false
		row.add_child(value)
		_summary_rows.add_child(row)
		var separator := ColorRect.new()
		separator.name = "Separator_%s" % row_key
		separator.color = Color(0.94, 0.72, 0.28, 0.55)
		separator.custom_minimum_size.y = 1.0
		separator.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		separator.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_summary_rows.add_child(separator)

func _make_label(text_value: String, font_size: int, color: Color) -> Label:
	var label := Label.new()
	label.text = text_value
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_font_override("font", PIXEL_FONT)
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.set_meta("completion_base_font_size", font_size)
	label.set_meta("completion_min_font_size", maxi(10, int(round(font_size * 0.7))))
	return label

func _make_button(text_value: String, node_name: String) -> Button:
	var button := Button.new()
	button.name = node_name
	button.text = text_value.to_upper()
	button.custom_minimum_size = Vector2(340.0, 64.0)
	button.focus_mode = Control.FOCUS_ALL
	button.add_theme_font_override("font", PIXEL_FONT)
	button.add_theme_font_size_override("font_size", 18)
	button.set_meta("completion_base_font_size", 18)
	button.add_theme_color_override("font_color", Color(1.0, 0.92, 0.7))
	button.add_theme_color_override("font_hover_color", Color(1.0, 1.0, 0.91))
	button.add_theme_color_override("font_pressed_color", Color(1.0, 1.0, 1.0))
	button.add_theme_stylebox_override("normal", _build_button_style(Color(0.27, 0.1, 0.035), Color(0.96, 0.69, 0.18)))
	button.add_theme_stylebox_override("hover", _build_button_style(Color(0.38, 0.16, 0.04), Color(1.0, 0.82, 0.31)))
	button.add_theme_stylebox_override("pressed", _build_button_style(Color(0.19, 0.07, 0.02), Color(0.94, 0.71, 0.25)))
	button.add_theme_stylebox_override("focus", _build_button_style(Color(0.27, 0.1, 0.035, 0.92), Color(1.0, 0.91, 0.55)))
	return button

func _build_panel_style() -> StyleBoxTexture:
	var style := StyleBoxTexture.new()
	style.texture = COMPLETION_FRAME
	style.texture_margin_left = 38.0
	style.texture_margin_right = 38.0
	style.texture_margin_top = 34.0
	style.texture_margin_bottom = 34.0
	style.content_margin_left = 52.0
	style.content_margin_right = 52.0
	style.content_margin_top = 52.0
	style.content_margin_bottom = 44.0
	return style

func _build_button_style(background: Color, border: Color) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = background
	style.border_color = border
	style.set_border_width_all(3)
	style.set_corner_radius_all(4)
	style.content_margin_left = 20.0
	style.content_margin_right = 20.0
	style.content_margin_top = 12.0
	style.content_margin_bottom = 12.0
	return style

func _build_plaque_style() -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.035, 0.105, 0.25, 0.98)
	style.border_color = Color(0.98, 0.72, 0.18, 1.0)
	style.set_border_width_all(3)
	style.set_corner_radius_all(4)
	style.content_margin_left = 18.0
	style.content_margin_right = 18.0
	style.content_margin_top = 5.0
	style.content_margin_bottom = 5.0
	return style


func _build_message_style() -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.025, 0.075, 0.19, 0.82)
	style.border_color = Color(0.88, 0.63, 0.18, 1.0)
	style.set_border_width_all(2)
	style.set_corner_radius_all(3)
	style.content_margin_left = 18.0
	style.content_margin_right = 18.0
	style.content_margin_top = 7.0
	style.content_margin_bottom = 7.0
	return style


func _make_laurel(texture: Texture2D, node_name: String) -> TextureRect:
	var laurel := TextureRect.new()
	laurel.name = node_name
	laurel.texture = texture
	laurel.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	laurel.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	laurel.custom_minimum_size = Vector2(34.0, 48.0)
	laurel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return laurel


func _make_end_card_rule(node_name: String) -> ColorRect:
	var rule := ColorRect.new()
	rule.name = node_name
	rule.color = Color(1.0, 0.74, 0.19, 0.92)
	rule.custom_minimum_size = Vector2(360.0, 2.0)
	rule.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	rule.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return rule


func _make_results_rule(node_name: String) -> ColorRect:
	var rule := ColorRect.new()
	rule.name = node_name
	rule.color = Color(0.96, 0.73, 0.25, 0.82)
	rule.custom_minimum_size.y = 2.0
	rule.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rule.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return rule


func _layout_end_card(viewport_size: Vector2) -> void:
	if _the_end_label == null:
		return
	var rule_width := clampf(viewport_size.x * 0.31, 250.0, 520.0)
	_end_card_rule_top.custom_minimum_size.x = rule_width
	_end_card_rule_bottom.custom_minimum_size.x = rule_width
	var title_size := maxi(32, int(round(44.0 * _font_scale)))
	_the_end_label.add_theme_font_size_override("font_size", title_size)
	var title_width := PIXEL_FONT.get_string_size("THE END", HORIZONTAL_ALIGNMENT_CENTER, -1.0, title_size).x
	_the_end_label.custom_minimum_size = Vector2(minf(viewport_size.x * 0.78, maxf(title_width + 24.0, rule_width * 0.84)), title_size * 1.55)


func _apply_typography(viewport_size: Vector2) -> void:
	if _summary_content == null:
		return
	for child in _summary_content.find_children("*", "Label", true, false):
		var label := child as Label
		if label == null:
			continue
		var base_size := int(label.get_meta("completion_base_font_size", 16))
		var min_size := int(label.get_meta("completion_min_font_size", 10))
		var fitted_size := maxi(min_size, int(round(base_size * _font_scale)))
		label.add_theme_font_size_override("font_size", fitted_size)

	if _main_menu_button != null:
		var button_size := maxi(14, int(round(float(_main_menu_button.get_meta("completion_base_font_size", 18)) * _font_scale)))
		_main_menu_button.add_theme_font_size_override("font_size", button_size)
		_main_menu_button.custom_minimum_size = Vector2(
			clampf(viewport_size.x * 0.27, 260.0, 430.0),
			clampf(viewport_size.y * 0.09, 56.0, 76.0)
		)
	if _champion_plaque != null:
		_champion_plaque.custom_minimum_size = Vector2(
			clampf(viewport_size.x * 0.43, 390.0, 570.0),
			clampf(viewport_size.y * 0.082, 56.0, 74.0)
		)
		for laurel_name in ["ChampionLaurelLeft", "ChampionLaurelRight"]:
			var laurel := _champion_plaque.find_child(laurel_name, true, false) as Control
			if laurel != null:
				laurel.custom_minimum_size = Vector2(34.0 * _font_scale, 48.0 * _font_scale)
	var congratulations_panel := _summary_content.get_node_or_null("CongratulationsPanel") as Control
	if congratulations_panel != null:
		congratulations_panel.custom_minimum_size.y = clampf(viewport_size.y * 0.105, 64.0, 86.0)
	var row_height := clampf(viewport_size.y * 0.036, 20.0, 30.0)
	for child in _summary_rows.get_children():
		if child is HBoxContainer:
			(child as HBoxContainer).custom_minimum_size.y = row_height
	_summary_rows.add_theme_constant_override("separation", maxi(1, int(round(2.0 * _font_scale))))


func _fit_result_value_fonts() -> void:
	if not is_inside_tree() or _summary_rows == null:
		return
	await get_tree().process_frame
	if not is_inside_tree():
		return
	for row_node in _summary_rows.get_children():
		var row := row_node as HBoxContainer
		if row == null or row.get_child_count() < 2:
			continue
		var value := row.get_child(1) as Label
		if value == null or value.size.x <= 1.0:
			continue
		var base_size := int(value.get_meta("completion_base_font_size", 16))
		var min_size := int(value.get_meta("completion_min_font_size", 10))
		var font_size := maxi(min_size, int(round(base_size * _font_scale)))
		while font_size > min_size and PIXEL_FONT.get_string_size(value.text, HORIZONTAL_ALIGNMENT_RIGHT, -1.0, font_size).x > value.size.x - 6.0:
			font_size -= 1
		value.add_theme_font_size_override("font_size", font_size)
		var required_width := PIXEL_FONT.get_string_size(value.text, HORIZONTAL_ALIGNMENT_RIGHT, -1.0, font_size).x
		if required_width <= value.size.x - 6.0:
			value.autowrap_mode = TextServer.AUTOWRAP_OFF
		else:
			value.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			var estimated_lines := ceili(required_width / maxf(value.size.x, 1.0))
			row.custom_minimum_size.y = maxf(row.custom_minimum_size.y, float(estimated_lines * (font_size + 4)))
func _apply_layout(viewport_size: Vector2) -> void:
	if _panel == null or viewport_size.x <= 0.0 or viewport_size.y <= 0.0:
		return
	var panel_rect := get_panel_rect_for_viewport(viewport_size)
	_panel.anchor_left = 0.5
	_panel.anchor_right = 0.5
	_panel.anchor_top = 0.5
	_panel.anchor_bottom = 0.5
	_panel.offset_left = -panel_rect.size.x * 0.5
	_panel.offset_right = panel_rect.size.x * 0.5
	_panel.offset_top = -panel_rect.size.y * 0.5
	_panel.offset_bottom = panel_rect.size.y * 0.5
	_panel.custom_minimum_size = Vector2.ZERO
	_panel.pivot_offset = panel_rect.size * 0.5

	var inner_margin_x := clampf(panel_rect.size.x * 0.058, 52.0, 102.0)
	_frame_style.content_margin_left = inner_margin_x
	_frame_style.content_margin_right = inner_margin_x
	_frame_style.content_margin_top = clampf(panel_rect.size.y * 0.075, 38.0, 70.0)
	_frame_style.content_margin_bottom = clampf(panel_rect.size.y * 0.065, 34.0, 62.0)

	_font_scale = clampf(minf(viewport_size.x / 1280.0, viewport_size.y / 720.0), 0.82, 1.18)
	if _summary_content != null:
		_summary_content.add_theme_constant_override("separation", int(round(7.0 * _font_scale)))
	_apply_typography(viewport_size)
	_layout_end_card(viewport_size)
	call_deferred("_fit_result_value_fonts")

func _on_viewport_size_changed() -> void:
	_apply_layout(get_viewport().get_visible_rect().size)


func _play_presentation() -> void:
	_panel.modulate.a = 1.0
	_panel.scale = Vector2.ONE
	_panel.visible = false
	_summary_content.visible = false
	_the_end_card.visible = true
	_the_end_card.modulate.a = 0.0
	_backdrop.color.a = 0.0

	var fade_in := create_tween()
	fade_in.set_parallel(true)
	fade_in.tween_property(_backdrop, "color:a", 0.84, END_CARD_FADE_IN)
	fade_in.tween_property(_the_end_card, "modulate:a", 1.0, END_CARD_FADE_IN)
	await fade_in.finished
	if not is_inside_tree():
		return

	var hold_duration := maxf(0.0, END_CARD_DURATION - END_CARD_FADE_IN - END_CARD_FADE_OUT)
	await get_tree().create_timer(hold_duration).timeout
	if not is_inside_tree():
		return

	var fade_out := create_tween()
	fade_out.tween_property(_the_end_card, "modulate:a", 0.0, END_CARD_FADE_OUT)
	await fade_out.finished
	if not is_inside_tree():
		return

	_the_end_card.visible = false
	_panel.visible = true
	_summary_content.visible = true
	await _fit_result_value_fonts()	
	if not is_inside_tree():
		return
	_panel.modulate.a = 0.0
	_panel.scale = Vector2(0.985, 0.985)
	var reveal := create_tween()
	reveal.set_parallel(true)
	reveal.tween_property(_panel, "modulate:a", 1.0, 0.38)
	reveal.tween_property(_panel, "scale", Vector2.ONE, 0.38).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	if _completion_sound != null and not _completion_sound.playing:
		_completion_sound.play()

func get_end_card_duration() -> float:
	return END_CARD_DURATION


func _select_action(action: String) -> void:
	if _action_selected:
		return
	if action != "main_menu":
		return
	_action_selected = true
	selected_action = action
	closed.emit()
