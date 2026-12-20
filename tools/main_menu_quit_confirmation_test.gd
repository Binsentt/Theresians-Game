extends SceneTree

const QUIT_BUTTON_SCRIPT := preload("res://scripts/quit_btn.gd")

var _failures: Array[String] = []
var _checks := 0


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var http_api := root.get_node_or_null("HttpApi")
	if http_api == null or not bool(http_api.call("is_local_qa_profile_active")):
		push_error("Main Menu Quit confirmation test requires the local-only QA profile.")
		quit(1)
		return

	var fake_scene := Control.new()
	fake_scene.name = "SyntheticMainMenu"
	root.add_child(fake_scene)
	current_scene = fake_scene
	var menu := VBoxContainer.new()
	menu.name = "VBoxContainer"
	fake_scene.add_child(menu)
	var quit_button := Button.new()
	quit_button.name = "QuitBtn"
	quit_button.set_script(QUIT_BUTTON_SCRIPT)
	menu.add_child(quit_button)
	await process_frame

	var dialog := fake_scene.get_node_or_null("QuitConfirmationDialog") as ConfirmationDialog
	_check(dialog != null, "Main Menu Quit creates the reusable owner-themed confirmation panel")
	if dialog == null:
		_finish()
		return
	_check(dialog.unresizable and dialog.borderless and dialog.transient and dialog.mode == Window.MODE_WINDOWED, "Quit confirmation has no native move or resize chrome")
	_check(not dialog.visible, "Quit confirmation starts hidden")
	_check(dialog.title == "Quit Game?" and dialog.dialog_text == "Are you sure you want to quit?", "Quit prompt states the action clearly")
	_check(dialog.get_ok_button().text == "QUIT" and dialog.get_cancel_button().text == "CANCEL", "Quit confirmation has explicit action and cancellation labels")
	_check(dialog.get_theme_stylebox("titlebar") is StyleBoxFlat and dialog.get_theme_stylebox("titlebar_selected") is StyleBoxFlat, "Quit confirmation uses the game-themed titlebar")
	_check(dialog.get_label().horizontal_alignment == HORIZONTAL_ALIGNMENT_CENTER, "Quit prompt is centered")
	_check(dialog.canceled.is_connected(Callable(quit_button, "_on_quit_confirmation_cancelled")), "Cancel uses the non-destructive close handler")
	_check(dialog.close_requested.is_connected(Callable(quit_button, "_on_quit_confirmation_cancelled")), "Window close uses the non-destructive cancel handler")

	quit_button.pressed.emit()
	await process_frame
	_check(dialog.visible, "Activating Main Menu Quit opens confirmation instead of exiting immediately")
	dialog.canceled.emit()
	await process_frame
	_check(not dialog.visible and not quit_button.disabled, "Cancel closes the dialog without exiting or disabling the Quit control")

	quit_button.pressed.emit()
	await process_frame
	_check(dialog.visible, "Quit can be requested again after cancellation")
	if dialog.visible and DisplayServer.get_name() != "headless":
		await process_frame
		await process_frame
		var dialog_texture := dialog.get_texture()
		if dialog_texture != null:
			var screenshot := dialog_texture.get_image()
			var output_path := "user://qa_test_artifacts/main_menu_quit_confirmation.png"
			var absolute_output := ProjectSettings.globalize_path(output_path)
			DirAccess.make_dir_recursive_absolute(absolute_output.get_base_dir())
			_check(screenshot.save_png(output_path) == OK, "Actual runtime quit dialog screenshot is captured")
	if not _failures.is_empty():
		_finish()
		return
	_check(quit_button.pressed.is_connected(Callable(quit_button, "_show_quit_confirmation")), "Confirm path is gated behind the dialog")
	_check(dialog.confirmed.is_connected(Callable(quit_button, "_on_quit_confirmation_confirmed")), "Only confirmation starts the existing quit fade")
	_check(not quit_button.disabled, "Quit remains enabled until explicit confirmation")
	_finish()


func _check(condition: bool, description: String) -> void:
	_checks += 1
	if condition:
		print("PASS: ", description)
	else:
		_failures.append(description)
		push_error("FAIL: " + description)


func _finish() -> void:
	print("MAIN_MENU_QUIT_CONFIRMATION_TEST passed=%d failed=%d" % [_checks - _failures.size(), _failures.size()])
	quit(1 if not _failures.is_empty() else 0)
