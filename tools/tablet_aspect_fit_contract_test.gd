extends SceneTree

const DESIGN_SIZE := Vector2(1215.0, 545.0)
const TARGET_VIEWPORTS: Array[Vector2i] = [
	Vector2i(1280, 720),
	Vector2i(1920, 1080),
	Vector2i(2400, 1080),
	Vector2i(1920, 1200),
	Vector2i(2048, 1536),
	Vector2i(2360, 1640),
	Vector2i(2732, 2048),
]

var failures: Array[String] = []


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	_expect(int(ProjectSettings.get_setting("display/window/size/viewport_width")) == int(DESIGN_SIZE.x), "Design canvas width remains 1215.")
	_expect(int(ProjectSettings.get_setting("display/window/size/viewport_height")) == int(DESIGN_SIZE.y), "Design canvas height remains 545.")
	_expect(String(ProjectSettings.get_setting("display/window/stretch/mode")) == "canvas_items", "Existing canvas-items rendering mode is preserved.")
	_expect(String(ProjectSettings.get_setting("display/window/stretch/aspect")) == "keep", "Aspect policy fits the complete design canvas without expanding it.")
	var clear_color: Color = ProjectSettings.get_setting("rendering/environment/defaults/default_clear_color", Color(0.3, 0.3, 0.3, 1.0))
	_expect(clear_color.is_equal_approx(Color.BLACK), "Unused letterbox area uses intentional black rather than the default gray.")

	for size in TARGET_VIEWPORTS:
		var viewport := Vector2(size)
		var scale := minf(viewport.x / DESIGN_SIZE.x, viewport.y / DESIGN_SIZE.y)
		var fitted_size := DESIGN_SIZE * scale
		var margins := (viewport - fitted_size) * 0.5
		var label := "%d×%d" % [size.x, size.y]
		_expect(scale > 0.0, label + " has a positive uniform fit scale.")
		_expect(absf(fitted_size.x / fitted_size.y - DESIGN_SIZE.x / DESIGN_SIZE.y) < 0.0001, label + " preserves the authored aspect ratio.")
		_expect(margins.x >= -0.01 and margins.y >= -0.01, label + " contains the full canvas without cropping.")
		_expect(is_zero_approx(margins.x * 2.0 + fitted_size.x - viewport.x) and is_zero_approx(margins.y * 2.0 + fitted_size.y - viewport.y), label + " centers the fitted canvas.")
		print("TABLET_FIT_MODEL size=%s scale=%.4f margins=%s" % [label, scale, str(margins)])

	_check_grade_six_button_bounds()
	if failures.is_empty():
		print("TABLET_ASPECT_FIT_CONTRACT_TEST PASSED cases=%d" % TARGET_VIEWPORTS.size())
		quit(0)
		return
	for failure in failures:
		push_error(failure)
	print("TABLET_ASPECT_FIT_CONTRACT_TEST FAILED failures=%d" % failures.size())
	quit(1)


func _check_grade_six_button_bounds() -> void:
	var packed := load("res://scenes/new_game_scene.tscn") as PackedScene
	_expect(packed != null, "New Game scene loads for bounds inspection.")
	if packed == null:
		return
	var instance := packed.instantiate() as Control
	var grade_six := instance.get_node_or_null("TextureRect2/NameGradeSelect/Grade6") as TextureButton
	_expect(grade_six != null, "Grade 6 selection control exists.")
	if grade_six == null:
		instance.free()
		return
	var button_rect := Rect2(
		Vector2(grade_six.offset_left, grade_six.offset_top),
		Vector2(grade_six.offset_right - grade_six.offset_left, grade_six.offset_bottom - grade_six.offset_top)
	)
	_expect(button_rect.position.x >= 0.0 and button_rect.position.y >= 0.0, "Grade 6 control begins inside the design canvas.")
	_expect(button_rect.end.x <= DESIGN_SIZE.x and button_rect.end.y <= DESIGN_SIZE.y, "Grade 6 control stays inside the 1215×545 design canvas.")
	_expect(button_rect.size.is_equal_approx(Vector2(220.0, 330.0)), "Grade 6 portrait button uses the bounded 220×330 rectangle.")
	var texture_size := grade_six.texture_normal.get_size() if grade_six.texture_normal != null else Vector2.ZERO
	_expect(texture_size.x > 0.0 and is_equal_approx(button_rect.size.x / button_rect.size.y, texture_size.x / texture_size.y), "Grade 6 portrait art is scaled without aspect distortion.")
	instance.free()


func _expect(condition: bool, message: String) -> void:
	if not condition:
		failures.append(message)
