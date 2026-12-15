extends Control

var landmarks: Array[Dictionary] = []
var source_size := Vector2.ZERO
var camera_center := Vector2.ZERO
var camera_zoom := 1.0
var pixel_font: Font

const NAVY := Color("#071638")
const GOLD := Color("#e1ad42")
const PALE := Color("#fff0c4")

func configure(next_landmarks: Array[Dictionary], next_source_size: Vector2, next_center: Vector2, next_zoom: float, next_font: Font) -> void:
	landmarks = next_landmarks.duplicate(true)
	source_size = next_source_size
	camera_center = next_center
	camera_zoom = next_zoom
	pixel_font = next_font
	queue_redraw()

func _draw() -> void:
	if landmarks.is_empty() or source_size.x <= 0.0 or source_size.y <= 0.0:
		return
	var display_rect := _fitted_texture_rect()
	if display_rect.size.x <= 0.0 or display_rect.size.y <= 0.0:
		return
	var font_size := clampi(roundi(minf(display_rect.size.x / 66.0, display_rect.size.y / 25.0)), 6, 8)
	var occupied: Array[Rect2] = []
	for landmark in landmarks:
		var world_position: Vector2 = landmark.get("position", Vector2.ZERO)
		var image_position := (world_position - camera_center) * camera_zoom + source_size * 0.5
		var point := display_rect.position + Vector2(image_position.x / source_size.x * display_rect.size.x, image_position.y / source_size.y * display_rect.size.y)
		if not display_rect.grow(-4.0).has_point(point):
			continue
		draw_circle(point, 7.0, NAVY)
		draw_circle(point, 4.5, GOLD)
		draw_circle(point, 1.8, PALE)
		if pixel_font == null:
			continue
		var label := String(landmark.get("label", "LANDMARK"))
		var label_width := ceilf(pixel_font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x) + 12.0
		var label_height := float(font_size + 9)
		var candidates: Array[Vector2] = [
			Vector2(9.0, -label_height - 4.0),
			Vector2(9.0, 7.0),
			Vector2(-label_width - 9.0, -label_height - 4.0),
			Vector2(-label_width - 9.0, 7.0)
		]
		var safe_map_rect := display_rect.grow(-3.0)
		var chosen := Rect2()
		var found := false
		for offset in candidates:
			var candidate := Rect2(point + offset, Vector2(label_width, label_height))
			if not safe_map_rect.encloses(candidate):
				continue
			var overlaps := false
			for previous in occupied:
				if candidate.intersects(previous):
					overlaps = true
					break
			if not overlaps:
				chosen = candidate
				found = true
				break
		if not found:
			continue
		occupied.append(chosen)
		draw_line(point, chosen.position + Vector2(4.0, chosen.size.y * 0.5), GOLD, 1.2, true)
		draw_rect(chosen, NAVY, true)
		draw_rect(chosen, GOLD, false, 1.0, false)
		draw_string(pixel_font, chosen.position + Vector2(5.0, font_size + 3.0), label, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, PALE)

func _fitted_texture_rect() -> Rect2:
	var scale_factor := minf(size.x / source_size.x, size.y / source_size.y)
	var fitted := source_size * scale_factor
	return Rect2((size - fitted) * 0.5, fitted)
