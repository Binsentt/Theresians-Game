extends Control

const MAIN_MENU_SCENE := "res://scenes/main_menu.tscn"

@onready var return_button: Button = $CenterContainer/PanelContainer/VBoxContainer/ReturnButton
@onready var game_over_sound: AudioStreamPlayer = $GameOverSound

var _game_over_sound_played: bool = false

func _ready() -> void:
	return_button.disabled = false
	if not return_button.pressed.is_connected(_on_return_button_pressed):
		return_button.pressed.connect(_on_return_button_pressed)
	MusicManager.stop_music()
	_play_game_over_sound_once()

func _play_game_over_sound_once() -> void:
	if _game_over_sound_played:
		return
	_game_over_sound_played = true
	game_over_sound.play()

func _exit_tree() -> void:
	if game_over_sound != null and game_over_sound.playing:
		game_over_sound.stop()

func _on_return_button_pressed() -> void:
	if RemoteSync != null and RemoteSync.has_method("request_end_playtime_session"):
		await RemoteSync.request_end_playtime_session()
	var discard_result: Dictionary = GameState.discard_unsaved_run()
	if not bool(discard_result.get("ok", false)):
		GameState.reset_lives()
	get_tree().change_scene_to_file(MAIN_MENU_SCENE)
