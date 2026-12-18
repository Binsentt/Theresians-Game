extends Control

const GOLD := Color("#e4b747")
const PALE := Color("#fff0c7")
const NAVY := Color("#061432")
const RED := Color("#ed5147")
const BLUE := Color("#64c9ff")

signal minimap_tapped
var mode := "minimap"
var map_texture: Texture2D
var map_bounds := Rect2(Vector2.ZERO, Vector2.ONE)
var world_key := "oakleaf"
var world_label := "OAKLEAF VILLAGE"
var player_position := Vector2.ZERO
var player_heading := Vector2.DOWN
var show_player_marker := true
var quest_position := Vector2.ZERO
var show_quest_marker := true
var exit_position := Vector2.INF
var show_exit_marker := false
var npcs: Array[Vector2] = []
var bandits: Array[Vector2] = []
var map_inset := 5.0
var pixel_font: Font
var frame_texture: Texture2D
var minimap_rect := Rect2()
var expanded_map_rect := Rect2()
var frame_rect := Rect2()
var _cached_player := Vector2(INF, INF)
var _minimap_texture: ImageTexture
var _expanded := false

func _draw() -> void:
	if mode == "minimap":
		_draw_minimap()
	else:
		_draw_expanded()

func _draw_minimap() -> void:
	var safe := _safe_rect()
	minimap_rect = calculate_minimap_rect(safe)
	var diameter := minimap_rect.size.x
	var center := minimap_rect.get_center()
	var outer_radius := diameter * 0.5
	draw_circle(center, outer_radius + 11.0, Color(0.015, 0.03, 0.10, 0.93))
	_draw_minimap_crop(minimap_rect)
	var map_radius := outer_radius - 7.0
	if _minimap_texture != null:
		draw_texture_rect(_minimap_texture, Rect2(center - Vector2.ONE * map_radius, Vector2.ONE * map_radius * 2.0), false)
	if show_player_marker:
		_draw_circle_marker(center, player_position, map_radius, 0, true)
	if show_quest_marker:
		_draw_circle_marker(center, quest_position, map_radius, 1, true)
	if show_exit_marker:
		_draw_circle_marker(center, exit_position, map_radius, 4, true)
	for point in npcs:
		_draw_circle_marker(center, point, map_radius, 2, true)
	for point in bandits:
		_draw_circle_marker(center, point, map_radius, 3, true)
	draw_arc(center, outer_radius + 4.0, 0.0, TAU, 96, GOLD, 3.0, true)
	draw_arc(center, outer_radius - 1.0, 0.0, TAU, 96, Color("#4f93d4"), 1.5, true)
	for tick in 8:
		var angle := TAU * float(tick) / 8.0
		var outer := center + Vector2(cos(angle), sin(angle)) * (outer_radius + 3.0)
		var inner := center + Vector2(cos(angle), sin(angle)) * (outer_radius - (10.0 if tick % 2 == 0 else 6.0))
		draw_line(outer, inner, GOLD, 1.5, true)


static func minimap_diameter_for_viewport(viewport_size: Vector2) -> float:
	var height_scale := 0.24 if viewport_size.y <= 480.0 else 0.25
	var diameter := minf(154.0, minf(viewport_size.y * height_scale, viewport_size.x * 0.18))
	return maxf(110.0, diameter)


func calculate_minimap_rect(safe_override: Rect2 = Rect2()) -> Rect2:
	var safe := safe_override if safe_override.size.x > 0.0 and safe_override.size.y > 0.0 else _safe_rect()
	var diameter := minimap_diameter_for_viewport(safe.size)
	# Align with the Current Quest top row and reserve the original Settings
	# button's 77 px right inset plus 11 px of clear space.
	var right_reserve := 88.0
	var desired_x := safe.end.x - diameter - right_reserve
	var min_x := safe.position.x + 8.0
	var max_x := maxf(min_x, safe.end.x - diameter - 8.0)
	var left := clampf(desired_x, min_x, max_x)
	return Rect2(Vector2(left, safe.position.y + 12.0), Vector2.ONE * diameter)
func _draw_expanded() -> void:
	var safe := _safe_rect()
	var available := safe.size - Vector2(24.0, 16.0)
	var height := minf(available.y, 540.0)
	var width := minf(available.x, height * 1.58)
	height = minf(height, width / 1.50)
	frame_rect = Rect2(safe.position + (safe.size - Vector2(width, height)) * 0.5, Vector2(width, height))
	if frame_texture != null:
		draw_texture_rect(frame_texture, frame_rect, false)
	else:
		draw_rect(frame_rect, NAVY, true)
	var scale_factor := height / 540.0
	var content := _frame_content_rect(frame_rect)
	_draw_center_text("WORLD NAVIGATION MAP", Vector2(content.get_center().x, content.position.y + 15.0 * scale_factor), maxi(11, roundi(16.0 * scale_factor)), GOLD)
	_draw_center_text(world_label.to_upper(), Vector2(content.get_center().x, content.position.y + 34.0 * scale_factor), maxi(8, roundi(10.0 * scale_factor)), PALE)
	var map_top := content.position.y + 54.0 * scale_factor
	var map_height := maxf(1.0, content.size.y - 121.0 * scale_factor)
	var available_map := Rect2(Vector2(content.position.x, map_top), Vector2(content.size.x, map_height))
	var texture_size := Vector2(map_texture.get_size()) if map_texture != null else Vector2.ONE
	var fit_scale := minf(available_map.size.x / texture_size.x, available_map.size.y / texture_size.y)
	var fitted_size := texture_size * fit_scale
	expanded_map_rect = Rect2(available_map.position + (available_map.size - fitted_size) * 0.5, fitted_size)
	draw_rect(expanded_map_rect.grow(4.0), Color("#05102a"), true)
	if map_texture != null:
		draw_texture_rect(map_texture, expanded_map_rect, false)
	draw_rect(expanded_map_rect, GOLD, false, maxf(1.5, 2.0 * scale_factor), false)
	if show_player_marker:
		_draw_rect_marker(player_position, 0, false)
	if show_quest_marker:
		_draw_rect_marker(quest_position, 1, false)
	if show_exit_marker:
		_draw_rect_marker(exit_position, 4, false)
	for point in npcs:
		_draw_rect_marker(point, 2, false)
	for point in bandits:
		_draw_rect_marker(point, 3, false)
	_draw_legend(frame_rect, scale_factor)

func _draw_minimap_crop(map_rect: Rect2) -> void:
	if map_texture == null or map_bounds.size.x <= 0.0 or map_bounds.size.y <= 0.0:
		return
	if _minimap_texture != null and player_position.distance_to(_cached_player) < 1.0:
		return
	var source := map_texture.get_image()
	if source == null or source.is_empty():
		return
	source.convert(Image.FORMAT_RGBA8)
	var source_scale := Vector2((float(source.get_width()) - map_inset * 2.0) / map_bounds.size.x, (float(source.get_height()) - map_inset * 2.0) / map_bounds.size.y)
	var span := 300.0
	var crop_size := Vector2i(maxi(1, roundi(span * source_scale.x)), maxi(1, roundi(span * source_scale.y)))
	var center_px := Vector2(map_inset, map_inset) + Vector2(player_position.x - map_bounds.position.x, player_position.y - map_bounds.position.y) * source_scale
	var requested := Rect2i(Vector2i((center_px - Vector2(crop_size) * 0.5).floor()), crop_size)
	var crop := Image.create(crop_size.x, crop_size.y, false, Image.FORMAT_RGBA8)
	crop.fill(Color("#192e43"))
	var source_rect := Rect2i(Vector2i.ZERO, source.get_size())
	var overlap := requested.intersection(source_rect)
	if overlap.size.x > 0 and overlap.size.y > 0:
		var destination := overlap.position - requested.position
		crop.blit_rect(source, overlap, destination)
	var center_crop := Vector2(crop_size) * 0.5
	var radius := minf(float(crop_size.x), float(crop_size.y)) * 0.5 - 1.0
	for y in crop.get_height():
		for x in crop.get_width():
			if Vector2(x + 0.5, y + 0.5).distance_to(center_crop) > radius:
				var pixel := crop.get_pixel(x, y)
				pixel.a = 0.0
				crop.set_pixel(x, y, pixel)
	_minimap_texture = ImageTexture.create_from_image(crop)
	_cached_player = player_position

func _draw_circle_marker(center: Vector2, world_point: Vector2, radius: float, kind: int, clip: bool) -> void:
	var point := world_to_minimap_screen(world_point, center, radius, clip)
	match kind:
		0:
			_draw_player_arrow(point, 8.0)
		1:
			draw_circle(point, 8.0, NAVY)
			draw_colored_polygon(PackedVector2Array([point + Vector2(0,-7), point + Vector2(7,0), point + Vector2(0,7), point + Vector2(-7,0)]), GOLD)
		2:
			draw_circle(point, 5.0, NAVY)
			draw_circle(point, 3.2, BLUE)
		3:
			draw_circle(point, 7.0, NAVY)
			draw_colored_polygon(PackedVector2Array([point + Vector2(0,-6), point + Vector2(6,0), point + Vector2(0,6), point + Vector2(-6,0)]), RED)
			draw_line(point + Vector2(-2,-2), point + Vector2(2,2), PALE, 1.0, true)
		4:
			draw_circle(point, 7.0, NAVY)
			draw_rect(Rect2(point + Vector2(-4.0, -5.0), Vector2(8.0, 10.0)), Color("#91e6c0"), false, 2.0, true)
			draw_line(point + Vector2(1.5, -2.0), point + Vector2(1.5, 3.0), Color("#91e6c0"), 1.5, true)

func _draw_rect_marker(world_point: Vector2, kind: int, ignored: bool) -> void:
	var point := world_to_navigation_screen(world_point)
	match kind:
		0:
			_draw_player_arrow(point, 7.0)
		1:
			draw_circle(point, 7.0, NAVY)
			draw_colored_polygon(PackedVector2Array([point + Vector2(0,-6), point + Vector2(6,0), point + Vector2(0,6), point + Vector2(-6,0)]), GOLD)
		2:
			draw_circle(point, 4.5, NAVY)
			draw_circle(point, 2.8, BLUE)
		3:
			draw_circle(point, 6.0, NAVY)
			draw_colored_polygon(PackedVector2Array([point + Vector2(0,-5), point + Vector2(5,0), point + Vector2(0,5), point + Vector2(-5,0)]), RED)
		4:
			draw_circle(point, 7.0, NAVY)
			draw_rect(Rect2(point + Vector2(-4.0, -5.0), Vector2(8.0, 10.0)), Color("#91e6c0"), false, 2.0, true)
			draw_line(point + Vector2(1.5, -2.0), point + Vector2(1.5, 3.0), Color("#91e6c0"), 1.5, true)

func world_to_navigation_screen(world_point: Vector2) -> Vector2:
	var margins := Vector2.ZERO
	if map_texture != null and map_texture.get_width() > 0 and map_texture.get_height() > 0:
		margins = Vector2(map_inset / float(map_texture.get_width()) * expanded_map_rect.size.x, map_inset / float(map_texture.get_height()) * expanded_map_rect.size.y)
	var inset_rect := Rect2(expanded_map_rect.position + margins, expanded_map_rect.size - margins * 2.0)
	var normalized := Vector2((world_point.x - map_bounds.position.x) / map_bounds.size.x, (world_point.y - map_bounds.position.y) / map_bounds.size.y)
	var point := inset_rect.position + normalized * inset_rect.size
	point.x = clampf(point.x, inset_rect.position.x + 4.0, inset_rect.end.x - 4.0)
	point.y = clampf(point.y, inset_rect.position.y + 4.0, inset_rect.end.y - 4.0)
	return point

func world_to_minimap_screen(world_point: Vector2, center: Vector2, radius: float, clip_to_circle: bool = true) -> Vector2:
	var point := center + (world_point - player_position) * (radius * 2.0 / 300.0)
	var delta := point - center
	if clip_to_circle and delta.length() > radius - 8.0:
		point = center + delta.normalized() * (radius - 8.0)
	return point

func _draw_legend(frame: Rect2, scale_factor: float) -> void:
	var content := _frame_content_rect(frame)
	var baseline := content.end.y - 14.0 * (frame.size.y / 540.0)
	var start_x := frame.position.x + frame.size.x * 0.17
	var spacing := frame.size.x * 0.17
	var legend_items: Array[Dictionary] = []
	if show_player_marker:
		legend_items.append({"kind":0,"label":"PLAYER"})
	if show_quest_marker:
		legend_items.append({"kind":1,"label":"QUEST"})
	if show_exit_marker:
		legend_items.append({"kind":4,"label":"EXIT"})
	legend_items.append({"kind":2,"label":"NPC"})
	legend_items.append({"kind":3,"label":"ENEMIES %d" % bandits.size()})
	for index in legend_items.size():
		var x := start_x + spacing * index
		var kind := int(legend_items[index].kind)
		match kind:
			0: draw_colored_polygon(PackedVector2Array([Vector2(x,baseline-7),Vector2(x+6,baseline+4),Vector2(x,baseline+1),Vector2(x-6,baseline+4)]), GOLD)
			1: draw_colored_polygon(PackedVector2Array([Vector2(x,baseline-7),Vector2(x+6,baseline),Vector2(x,baseline+7),Vector2(x-6,baseline)]), GOLD)
			2: draw_circle(Vector2(x,baseline),4.0,BLUE)
			3: draw_colored_polygon(PackedVector2Array([Vector2(x,baseline-5),Vector2(x+5,baseline),Vector2(x,baseline+5),Vector2(x-5,baseline)]), RED)
			4:
				draw_rect(Rect2(Vector2(x - 4.0, baseline - 5.0), Vector2(8.0, 10.0)), Color("#91e6c0"), false, 1.5)
				draw_line(Vector2(x + 1.0, baseline - 2.0), Vector2(x + 1.0, baseline + 3.0), Color("#91e6c0"), 1.0, true)
		if pixel_font != null:
			draw_string(pixel_font, Vector2(x + 10.0 * scale_factor, baseline + 3.0 * scale_factor), String(legend_items[index].label), HORIZONTAL_ALIGNMENT_LEFT, -1, maxi(6, roundi(7.0 * scale_factor)), PALE)

func _draw_player_arrow(point: Vector2, radius: float) -> void:
	var direction := player_heading.normalized() if player_heading.length() > 0.01 else Vector2.DOWN
	var side := Vector2(-direction.y, direction.x)
	draw_circle(point, radius + 1.5, NAVY)
	draw_colored_polygon(PackedVector2Array([
		point + direction * radius,
		point - direction * radius * 0.65 + side * radius * 0.72,
		point - direction * radius * 0.25,
		point - direction * radius * 0.65 - side * radius * 0.72,
	]), GOLD)

func _draw_center_text(text: String, center: Vector2, font_size: int, color: Color) -> void:
	if pixel_font == null:
		return
	var width := pixel_font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
	draw_string(pixel_font, Vector2(center.x - width * 0.5, center.y + font_size * 0.35), text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, color)

func _safe_rect() -> Rect2:
	var full := Rect2(Vector2.ZERO, size)
	if not OS.has_feature("android") and not OS.has_feature("ios"):
		return full
	var safe := DisplayServer.get_display_safe_area()
	if safe.size.x <= 0 or safe.size.y <= 0:
		return full
	var window := DisplayServer.window_get_size()
	if window.x <= 0 or window.y <= 0:
		return full
	var scale := Vector2(size.x / float(window.x), size.y / float(window.y))
	var window_position := DisplayServer.window_get_position()
	var local := Rect2(Vector2(safe.position - window_position) * scale, Vector2(safe.size) * scale)
	var clipped := full.intersection(local)
	return clipped if clipped.size.x > 0.0 and clipped.size.y > 0.0 else full

func _frame_content_rect(frame: Rect2) -> Rect2:
	# The original popup art keeps its blue writing surface inside the gold
	# ornament. These proportions follow the actual popup texture, not a new frame.
	return Rect2(frame.position + Vector2(frame.size.x * 0.145, frame.size.y * 0.235), Vector2(frame.size.x * 0.71, frame.size.y * 0.61))

func _gui_input(event: InputEvent) -> void:
	if mode != "minimap":
		return
	var activate := false
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		activate = minimap_rect.has_point(event.position)
	elif event is InputEventScreenTouch and event.pressed:
		activate = minimap_rect.has_point(event.position)
	if activate:
		minimap_tapped.emit()
		accept_event()
