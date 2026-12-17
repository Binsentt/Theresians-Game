extends Control

const LEADERBOARD_FONT: FontFile = preload("res://Font/PressStart2P.ttf")
const ROW_HEIGHT := 42.0
const ROW_FONT_SIZE := 13
const DESIGN_CANVAS_SIZE := Vector2(1216.0, 544.0)

var _refresh_generation: int = 0


var _grade_selector: OptionButton
var _layout_canvas: Control
var _grade_buttons: Array[Button] = []
var _page_controls: HBoxContainer
var _previous_page_button: Button
var _next_page_button: Button
var _page_indicator: Label
var _selected_grade := 1
var _grade_page := 0
var _grade_entries: Array = []
var _grade_entries_authoritative := false
var _grade_entries_synthetic := false

func _ready() -> void:
	_layout_canvas = get_node_or_null("LayoutCanvas") as Control
	_fit_design_canvas()
	var viewport := get_viewport()
	if viewport != null and not viewport.size_changed.is_connected(_fit_design_canvas):
		viewport.size_changed.connect(_fit_design_canvas)
	_build_grade_rankings_controls()
	_set_loading_state()
	await _refresh_leaderboard_from_api()


func _fit_design_canvas() -> void:
	if _layout_canvas == null or get_viewport() == null:
		return
	var viewport_size := get_viewport().get_visible_rect().size
	if viewport_size.x <= 0.0 or viewport_size.y <= 0.0:
		return
	var scale_factor := minf(viewport_size.x / DESIGN_CANVAS_SIZE.x, viewport_size.y / DESIGN_CANVAS_SIZE.y)
	_layout_canvas.scale = Vector2.ONE * scale_factor
	_layout_canvas.position = (viewport_size - DESIGN_CANVAS_SIZE * scale_factor) * 0.5


func _build_grade_rankings_controls() -> void:
	var layout := get_node_or_null("LayoutCanvas") as Control
	var background := get_node_or_null("LayoutCanvas/LeaderboardBG") as Control
	if layout == null or background == null:
		return

	background.position = Vector2(107.0, 143.0)
	background.size = Vector2(1026.0, 340.0)

	var rows_scroll := _rows_scroll()
	if rows_scroll != null:
		rows_scroll.position = Vector2(24.0, 62.0)
		rows_scroll.size = Vector2(978.0, 260.0)
	var rows := _rows_container()
	if rows != null:
		rows.add_theme_constant_override(&"separation", 1)
	var status := _status_label()
	if status != null:
		status.position = Vector2(24.0, 62.0)
		status.size = Vector2(978.0, 260.0)
		status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		status.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		status.add_theme_font_size_override(&"font_size", 12)
		status.clip_text = false

	var select_grade_label := Label.new()
	select_grade_label.name = "SelectGradeLabel"
	select_grade_label.position = Vector2(322.0, 118.0)
	select_grade_label.size = Vector2(228.0, 38.0)
	select_grade_label.text = "SELECT GRADE"
	select_grade_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	select_grade_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	select_grade_label.add_theme_font_override(&"font", LEADERBOARD_FONT)
	select_grade_label.add_theme_font_size_override(&"font_size", 12)
	select_grade_label.add_theme_color_override(&"font_color", Color("#e4b747"))
	select_grade_label.add_theme_color_override(&"font_outline_color", Color("#061432"))
	select_grade_label.add_theme_constant_override(&"outline_size", 4)
	select_grade_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layout.add_child(select_grade_label)

	_grade_selector = OptionButton.new()
	_grade_selector.name = "GradeRankingSelector"
	_grade_selector.position = Vector2(560.0, 118.0)
	_grade_selector.size = Vector2(310.0, 38.0)
	_grade_selector.custom_minimum_size = Vector2(310.0, 38.0)
	_grade_selector.focus_mode = Control.FOCUS_NONE
	_grade_selector.add_theme_font_override(&"font", LEADERBOARD_FONT)
	_grade_selector.add_theme_font_size_override(&"font_size", 12)
	_grade_selector.add_theme_color_override(&"font_color", Color("#fff0c7"))
	_grade_selector.add_theme_color_override(&"font_hover_color", Color("#ffe07a"))
	_grade_selector.add_theme_color_override(&"font_pressed_color", Color("#e4b747"))
	var dropdown_style := StyleBoxFlat.new()
	dropdown_style.bg_color = Color("#081832")
	dropdown_style.border_color = Color("#e4b747")
	dropdown_style.set_border_width_all(2)
	dropdown_style.set_corner_radius_all(5)
	dropdown_style.content_margin_left = 10.0
	dropdown_style.content_margin_right = 26.0
	dropdown_style.content_margin_top = 4.0
	dropdown_style.content_margin_bottom = 4.0
	_grade_selector.add_theme_stylebox_override(&"normal", dropdown_style)
	_grade_selector.add_theme_stylebox_override(&"hover", dropdown_style.duplicate())
	_grade_selector.add_theme_stylebox_override(&"pressed", dropdown_style.duplicate())
	_grade_selector.add_theme_stylebox_override(&"focus", dropdown_style.duplicate())
	var arrow_image := Image.create(13, 7, false, Image.FORMAT_RGBA8)
	arrow_image.fill(Color(0.0, 0.0, 0.0, 0.0))
	for row_index in range(6):
		for column_index in range(13):
			if column_index >= 6 - row_index and column_index <= 6 + row_index:
				arrow_image.set_pixel(column_index, row_index, Color("#e4b747"))
	_grade_selector.add_theme_icon_override(&"arrow", ImageTexture.create_from_image(arrow_image))
	var popup := _grade_selector.get_popup()
	popup.add_theme_font_override(&"font", LEADERBOARD_FONT)
	popup.add_theme_font_size_override(&"font_size", 12)
	popup.add_theme_color_override(&"font_color", Color("#fff0c7"))
	var popup_style := StyleBoxFlat.new()
	popup_style.bg_color = Color("#081832")
	popup_style.border_color = Color("#e4b747")
	popup_style.set_border_width_all(2)
	popup_style.set_corner_radius_all(3)
	popup.add_theme_stylebox_override(&"panel", popup_style)
	for grade in range(1, 7):
		_grade_selector.add_item("Grade %d" % grade, grade)
	_grade_selector.select(0)
	_grade_selector.item_selected.connect(func(index: int) -> void: _on_grade_selected(index + 1))
	layout.add_child(_grade_selector)

	_page_controls = HBoxContainer.new()
	_page_controls.name = "LeaderboardPageControls"
	_page_controls.position = Vector2(343.0, 477.0)
	_page_controls.size = Vector2(530.0, 38.0)
	_page_controls.alignment = BoxContainer.ALIGNMENT_CENTER
	_page_controls.add_theme_constant_override(&"separation", 8)
	layout.add_child(_page_controls)
	_previous_page_button = _create_page_button("PREVIOUS")
	_previous_page_button.name = "PreviousPageButton"
	_previous_page_button.pressed.connect(_on_page_requested.bind(-1))
	_page_controls.add_child(_previous_page_button)
	_page_indicator = Label.new()
	_page_indicator.name = "PageIndicator"
	_page_indicator.custom_minimum_size = Vector2(210.0, 38.0)
	_page_indicator.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_page_indicator.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_page_indicator.add_theme_font_override(&"font", LEADERBOARD_FONT)
	_page_indicator.add_theme_font_size_override(&"font_size", 9)
	_page_indicator.add_theme_color_override(&"font_color", Color("#fff0c7"))
	_page_controls.add_child(_page_indicator)
	_next_page_button = _create_page_button("NEXT")
	_next_page_button.name = "NextPageButton"
	_next_page_button.pressed.connect(_on_page_requested.bind(1))
	_page_controls.add_child(_next_page_button)
	_update_page_controls(false)
func _create_page_button(label_text: String) -> Button:
	var button := Button.new()
	button.text = label_text
	button.custom_minimum_size = Vector2(148.0, 38.0)
	button.focus_mode = Control.FOCUS_NONE
	button.add_theme_font_override(&"font", LEADERBOARD_FONT)
	button.add_theme_font_size_override(&"font_size", 9)
	button.add_theme_color_override(&"font_color", Color("#fff0c7"))
	button.add_theme_color_override(&"font_hover_color", Color("#ffe07a"))
	button.add_theme_color_override(&"font_disabled_color", Color("#858b9d"))
	var normal := StyleBoxFlat.new()
	normal.bg_color = Color("#10264b")
	normal.border_color = Color("#e4b747")
	normal.set_border_width_all(2)
	normal.set_corner_radius_all(4)
	normal.content_margin_left = 5.0
	normal.content_margin_right = 5.0
	normal.content_margin_top = 4.0
	normal.content_margin_bottom = 4.0
	button.add_theme_stylebox_override(&"normal", normal)
	button.add_theme_stylebox_override(&"hover", normal.duplicate())
	button.add_theme_stylebox_override(&"disabled", normal.duplicate())
	return button
func _on_grade_selected(grade: int) -> void:
	if grade < 1 or grade > 6:
		return
	_selected_grade = grade
	_grade_page = 0
	_grade_entries.clear()
	_grade_entries_authoritative = false
	_grade_entries_synthetic = false
	if _grade_selector != null and _grade_selector.selected != grade - 1:
		_grade_selector.select(grade - 1)
	_show_grade_unavailable()
	_update_page_controls(false)

func _show_grade_unavailable() -> void:
	_show_status("Grade %d rankings are currently unavailable." % _selected_grade)
	if _page_indicator != null:
		_page_indicator.text = "PAGE 1 / 1"
	_update_page_controls(false)

func _on_page_requested(direction: int) -> void:
	if not (_grade_entries_authoritative or _grade_entries_synthetic):
		return
	var page_count := _grade_page_count()
	_grade_page = clampi(_grade_page + direction, 0, page_count - 1)
	_render_selected_grade_page()


func _grade_page_count() -> int:
	var limited_count := mini(_grade_entries.size(), 12)
	return maxi(1, ceili(float(limited_count) / 6.0))


func _render_selected_grade_page() -> void:
	if _selected_grade < 1 or not (_grade_entries_authoritative or _grade_entries_synthetic):
		_show_grade_unavailable()
		return
	var page_count := _grade_page_count()
	_grade_page = clampi(_grade_page, 0, page_count - 1)
	var start := _grade_page * 6
	var page_entries: Array = _grade_entries.slice(start, mini(start + 6, mini(_grade_entries.size(), 12)))
	if _grade_entries_synthetic:
		_show_status("SYNTHETIC QA DATA — GRADE %d" % _selected_grade)
	_render_entries(page_entries)
	if _page_indicator != null:
		_page_indicator.text = "PAGE %d / %d%s" % [_grade_page + 1, page_count, " • QA" if _grade_entries_synthetic else ""]
	_update_page_controls(true)


func _update_page_controls(has_grade_pages: bool) -> void:
	if _previous_page_button == null or _next_page_button == null:
		return
	var usable := has_grade_pages and (_grade_entries_authoritative or _grade_entries_synthetic)
	var page_count := _grade_page_count() if usable else 1
	_previous_page_button.disabled = not usable or _grade_page <= 0
	_next_page_button.disabled = not usable or _grade_page >= page_count - 1
	if not usable and _selected_grade > 0 and _page_indicator != null:
		_page_indicator.text = "PAGE 1 / 1"

func _update_grade_button_styles() -> void:
	for index in _grade_buttons.size():
		var button := _grade_buttons[index]
		var selected := index + 1 == _selected_grade
		var style := StyleBoxFlat.new()
		style.bg_color = Color("#1b4070") if selected else Color("#081832")
		style.border_color = Color("#ffe07a") if selected else Color("#b78a37")
		style.set_border_width_all(3 if selected else 1)
		style.set_corner_radius_all(3)
		style.content_margin_left = 2.0
		style.content_margin_right = 2.0
		style.content_margin_top = 1.0
		style.content_margin_bottom = 1.0
		button.add_theme_stylebox_override(&"normal", style)
		button.add_theme_stylebox_override(&"hover", style.duplicate())
		button.add_theme_stylebox_override(&"pressed", style.duplicate())


func _set_grade_entries_for_qa(grade: int, entries: Array) -> bool:
	if not OS.has_feature("editor") or grade < 1 or grade > 6:
		return false
	var accepted: Array = []
	var seen_ranks: Dictionary = {}
	for entry in entries:
		if not (entry is Dictionary):
			continue
		var row := _normalized_row_data(entry)
		if row.is_empty():
			continue
		var rank := int(entry.get("rank", 0))
		if rank < 1 or rank > 12 or seen_ranks.has(rank):
			continue
		seen_ranks[rank] = true
		accepted.append(entry.duplicate(true))
		if accepted.size() >= 12:
			break
	_selected_grade = grade
	_grade_page = 0
	_grade_entries = accepted
	_grade_entries_authoritative = false
	_grade_entries_synthetic = true
	if _grade_selector != null:
		_grade_selector.select(grade - 1)
	_render_selected_grade_page()
	return true
func refresh_leaderboard() -> void:
	await _refresh_leaderboard_from_api()


func _set_loading_state() -> void:
	_show_status("Loading leaderboard...")


func _set_empty_state() -> void:
	_show_status("No leaderboard records yet.")


func _set_connection_error_state() -> void:
	_show_status("Leaderboard unavailable.")


func _show_status(message: String) -> void:
	_clear_rows()
	var rows_scroll := _rows_scroll()
	if rows_scroll != null:
		rows_scroll.visible = false
	var status_label := _status_label()
	if status_label != null:
		status_label.text = message
		status_label.visible = true


func _render_entries(entries: Array) -> void:
	var rows := _rows_container()
	var rows_scroll := _rows_scroll()
	if rows == null or rows_scroll == null:
		_set_connection_error_state()
		return

	_clear_rows()
	for entry: Variant in entries:
		var row_data := _normalized_row_data(entry)
		if row_data.is_empty():
			continue
		rows.add_child(_create_row(row_data))

	if rows.get_child_count() == 0:
		_set_empty_state()
		return

	var status_label := _status_label()
	if status_label != null:
		status_label.visible = false
	rows_scroll.visible = true
	rows_scroll.scroll_vertical = 0


func _normalized_row_data(entry: Variant) -> Dictionary:
	if not (entry is Dictionary):
		return {}
	var rank := int(entry.get("rank", 0))
	var display_name := str(entry.get("display_name", "")).strip_edges()
	if rank <= 0 or display_name.is_empty():
		return {}
	var grade := str(entry.get("grade", "")).strip_edges()
	return {
		"rank": "#%d" % rank,
		"display_name": display_name,
		"grade": grade if not grade.is_empty() else "--",
		"game_score": _format_correct_answer_count(entry.get("correct_answers", null)),
	}


func _create_row(row_data: Dictionary) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.name = "LeaderboardRow"
	row.custom_minimum_size = Vector2(954.0, ROW_HEIGHT)
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override(&"separation", 0)
	row.add_child(_create_row_label("Rank", str(row_data["rank"]), 176.0))
	row.add_child(_create_row_label("DisplayName", str(row_data["display_name"]), 294.0))
	row.add_child(_create_row_label("Grade", str(row_data["grade"]), 288.0))
	row.add_child(_create_row_label("GameScore", str(row_data["game_score"]), 196.0))
	return row

func _create_row_label(label_name: String, value: String, minimum_width: float) -> Label:
	var label := Label.new()
	label.name = label_name
	label.custom_minimum_size = Vector2(minimum_width, ROW_HEIGHT)
	label.size_flags_horizontal = Control.SIZE_FILL
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.text = value
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.clip_text = true
	label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	label.tooltip_text = value
	label.add_theme_color_override(&"font_color", Color(0.8980392, 0.7529412, 0.41568628, 1.0))
	label.add_theme_color_override(&"font_shadow_color", Color(0.78039217, 0.627451, 0.30980393, 1.0))
	label.add_theme_color_override(&"font_outline_color", Color(0.0, 0.0, 0.0, 0.99607843))
	label.add_theme_constant_override(&"outline_size", 5)
	label.add_theme_font_override(&"font", LEADERBOARD_FONT)
	label.add_theme_font_size_override(&"font_size", ROW_FONT_SIZE)
	return label

func _clear_rows() -> void:
	var rows := _rows_container()
	if rows == null:
		return
	for row in rows.get_children():
		row.free()


func _rows_scroll() -> ScrollContainer:
	return get_node_or_null("LayoutCanvas/LeaderboardBG/LeaderboardRowsScroll") as ScrollContainer

func _rows_container() -> VBoxContainer:
	return get_node_or_null("LayoutCanvas/LeaderboardBG/LeaderboardRowsScroll/LeaderboardRows") as VBoxContainer

func _status_label() -> Label:
	return get_node_or_null("LayoutCanvas/LeaderboardBG/LeaderboardStatusLabel") as Label

func _refresh_leaderboard_from_api() -> void:
	_refresh_generation += 1
	var request_generation := _refresh_generation
	_set_loading_state()
	var remote_sync := get_node_or_null("/root/RemoteSync")
	if remote_sync == null or not remote_sync.has_method("request_game_leaderboard"):
		if request_generation == _refresh_generation:
			_set_connection_error_state()
		return

	var result: Dictionary = await remote_sync.request_game_leaderboard()
	if request_generation != _refresh_generation:
		return
	if not bool(result.get("ok", false)):
		_set_connection_error_state()
		return
	var entries: Variant = result.get("entries", [])
	if not (entries is Array) or entries.is_empty():
		if _selected_grade > 0:
			_show_grade_unavailable()
		else:
			_set_empty_state()
		return
	if _selected_grade > 0:
		_show_grade_unavailable()
		return
	_render_entries(entries)
	if _page_indicator != null:
		_page_indicator.text = "GLOBAL TOP 6"
	_update_page_controls(false)

func _format_correct_answer_count(answer_count: Variant) -> String:
	if answer_count is int:
		return str(answer_count) if answer_count >= 0 else "--"
	if answer_count is float:
		var count_float: float = answer_count
		if not is_finite(count_float) or count_float < 0.0 or not is_equal_approx(count_float, roundf(count_float)):
			return "--"
		return str(int(roundf(count_float)))
	if answer_count is String:
		var normalized_count := String(answer_count).strip_edges()
		if not normalized_count.is_valid_int():
			return "--"
		var parsed_count := int(normalized_count)
		return str(parsed_count) if parsed_count >= 0 else "--"
	return "--"
