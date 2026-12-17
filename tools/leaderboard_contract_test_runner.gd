extends Node


func _ready() -> void:
	var http_api := get_tree().root.get_node_or_null("HttpApi")
	if http_api == null:
		push_error("LOCAL_QA_HTTP_API_MISSING")
		get_tree().quit(2)
		return
	http_api.set("qa_local_profile_active", true)
	if not bool(http_api.call("enable_local_qa_mode", "http://127.0.0.1:5000")):
		push_error("LOCAL_QA_PROFILE_ACTIVATION_FAILED")
		get_tree().quit(2)
		return
	var runner := load("res://tools/game_leaderboard_contract_test.tscn") as PackedScene
	if runner == null:
		push_error("LEADERBOARD_CONTRACT_TEST_MISSING")
		get_tree().quit(2)
		return
	add_child(runner.instantiate())