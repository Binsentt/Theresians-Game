extends "res://tools/preservation_restoration_test.gd"
## Real physics entry exercises the product's collision-signal call stack.
## All live transports are removed before fixture state or gameplay is opened.

var transitions: Array[Dictionary] = []
var scene_changes := 0

func _ready() -> void:
	get_tree().node_added.connect(func(node: Node) -> void:
		if node is HTTPRequest:
			node.free()
			push_error("Physics fixture rejected a live HTTPRequest node")
			get_tree().quit(2)
	)
	_run.call_deferred()

func _run() -> void:
	for autoload_name in ["RemoteSync", "QuestionProvider"]:
		get_node("/root/" + autoload_name).free()
	var api := get_node("/root/HttpApi")
	api.set("base_url", "")
	api.set("local_qa_only", true)
	api.set("production_qa_mode", false)
	state = get_node("/root/GameState")
	state.set_script(load("res://tools/preservation_regression_state.gd"))
	state.fixture_path = "user://saves/major_physics_%d.json" % Time.get_ticks_usec()
	inputs = get_node("/root/InputManager")
	interactions = get_node("/root/InteractionManager")
	get_tree().current_scene = null
	get_tree().scene_changed.connect(func() -> void: scene_changes += 1)
	state.start_new_game(PROFILE, false)
	state.complete_tutorial_activity()
	await _load(HOUSE)
	await _enter_door(OAK, "Player House exit")
	var reached_teacher_house := await _walk_oak_teacher_house_route()
	if not reached_teacher_house:
		# Keep the unrelated transition assertions runnable after a route failure;
		# the route assertion above remains a hard failure with actual position and
		# collision evidence in its trace.
		await _arrival_trigger()
		await _enter_door(TEACHER, "Teacher House animated entrance")
	await _enter_door(OAK, "Teacher House immediate exit")
	await _verify_teacher_house_return_movement()
	await _enter_door(HOUSE, "Player House animated entrance")
	await _hotel_round_trip("BlueHotelDoor")
	await _hotel_round_trip("RedHotelDoor")
	# Stop the real shared audio player and let its fade/release complete before
	# this short-lived physics test quits. This keeps ObjectDB leak diagnostics
	# meaningful instead of leaving an MP3 playback alive at process exit.
	var music_manager := get_node_or_null("/root/MusicManager")
	if music_manager != null and music_manager.has_method("stop_music"):
		await music_manager.stop_music()
		await get_tree().create_timer(0.3).timeout
	var failed := checks.filter(func(row: Dictionary) -> bool: return not row.passed).size()
	var result := {"passed":checks.size() - failed, "failed":failed, "checks":checks,
		"transitions":transitions, "live_network_calls":0, "scene_changes":scene_changes,
		"canonical_root":ProjectSettings.globalize_path("res://")}
	var output := FileAccess.open("res://docs/qa/2026-09-07-major-physics-runtime.json", FileAccess.WRITE)
	output.store_string(JSON.stringify(result, "\t") + "\n")
	output.close()
	print("MAJOR_PHYSICS_TRANSITION_TEST " + JSON.stringify({"passed":checks.size() - failed, "failed":failed}))
	get_tree().quit(1 if failed else 0)

func _physics_frames(count: int) -> void:
	for frame in count:
		await get_tree().physics_frame

func _enter_door(destination: String, label: String, door_name: String = "") -> void:
	var source := get_tree().current_scene
	var door: Area2D = null
	for candidate in source.find_children("*", "Area2D", true, false):
		if candidate.has_method("_resolve_destination_scene_path") \
				and candidate._resolve_destination_scene_path() == destination \
				and (door_name.is_empty() or candidate.name == door_name):
			door = candidate
			break
	_expect(door != null, label + ": original door binding exists")
	if door == null:
		return
	var physical_events := [0]
	door.body_entered.connect(func(_body: Node2D) -> void: physical_events[0] += 1)
	var player := get_tree().get_first_node_in_group("player_character") as Node2D
	player.set_physics_process(false)
	player.global_position = Vector2(-4000, -4000)
	await _physics_frames(4)
	var shape := door.find_child("CollisionShape2D", true, false) as CollisionShape2D
	_expect(shape != null and not shape.disabled, label + ": original active collision sensor exists")
	if shape == null:
		return
	var row := {"label":label, "source":source.scene_file_path, "destination":destination,
		"door":str(door.get_path()), "open_animation":door.play_open_animation_before_transition,
		"fade":door.play_fade_transition, "frame_duration":door.animation_step_duration, "fade_duration":door.fade_duration}
	var changes_before := scene_changes
	var checkpoint: int = state.current_task_index
	player.global_position = shape.global_position
	var deadline := Time.get_ticks_msec() + 8000
	while scene_changes == changes_before and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
	await _frames(8)
	var arrived := get_tree().current_scene
	_expect(physical_events[0] == 1, label + ": engine body_entered occurs once")
	_expect(scene_changes == changes_before + 1 and arrived != null and arrived.scene_file_path == destination, label + ": one transition reaches the preserved destination")
	_expect(state.current_task_index == checkpoint, label + ": door preserves quest checkpoint")
	_expect(not inputs.is_input_locked(), label + ": destination restores input")
	_expect(arrived.get_node_or_null("MobileControls") != null and arrived.get_node("MobileControls").visible, label + ": approved world controls restore")
	row.physical_entries = physical_events[0]
	row.scene_changes = scene_changes - changes_before
	row.checkpoint = state.current_task_index
	transitions.append(row)


func _walk_oak_teacher_house_route() -> bool:
	var scene := get_tree().current_scene
	var player := get_tree().get_first_node_in_group("player_character") as CharacterBody2D
	var door := scene.get_node_or_null("Teacher-House/Teacher_House_Outside-door") as Area2D if scene != null else null
	_expect(scene != null and scene.scene_file_path == OAK, "Oak Leaf route begins on the actual returned outdoor map")
	_expect(player != null and door != null, "Oak Leaf route uses the actual player and Teacher House doorway sensor")
	if player == null or door == null:
		return false
	var arrival_trigger := scene.get_node_or_null("TeacherHouseTaskTrigger") as Area2D
	var arrival_events := [0]
	_expect(arrival_trigger != null and arrival_trigger.monitoring,
		"Physical route starts with the original active Teacher House arrival trigger")
	if arrival_trigger != null:
		arrival_trigger.task_triggered.connect(func(_event: Dictionary) -> void: arrival_events[0] += 1)
	var start_position := player.global_position
	var door_position := door.global_position
	var house_root := scene.get_node_or_null("Teacher-House") as AnimatedSprite2D
	_expect(house_root != null, "Teacher House root resolves to the authored animated house instance")
	if house_root != null:
		_expect(house_root.get_node_or_null("NpcBodyCollision") == null,
			"Teacher House is not misclassified as an NPC foot blocker; its explicit BuildingCollision remains authoritative")
	var collision_names: Array[String] = []
	var collision_details: Array[String] = []
	var last_position := start_position
	var checkpoint_saves_before: int = state.fixture_checkpoint_save_count
	inputs.clear_mobile_state()
	# Follow the visible approach from the Player House exit to the open space
	# west of the Teacher House, continue down to the outdoor return-spawn lane,
	# move across to the door, then walk up through the actual doorway sensor.
	# A straight horizontal sweep at spawn height is not a valid doorway route.
	inputs.set_mobile_direction(InputManager.DIRECTION_RIGHT, true)
	for frame_index in 210:
		await get_tree().physics_frame
		if get_tree().current_scene != scene or not is_instance_valid(player):
			break
	inputs.set_mobile_direction(InputManager.DIRECTION_RIGHT, false)
	await _physics_frames(2)
	var west_approach := player.global_position
	inputs.set_mobile_direction(InputManager.DIRECTION_DOWN, true)
	for frame_index in 52:
		await get_tree().physics_frame
		if get_tree().current_scene != scene or not is_instance_valid(player):
			break
	inputs.set_mobile_direction(InputManager.DIRECTION_DOWN, false)
	await _physics_frames(2)
	var south_approach := player.global_position
	inputs.set_mobile_direction(InputManager.DIRECTION_RIGHT, true)
	for frame_index in 66:
		await get_tree().physics_frame
		if get_tree().current_scene != scene or not is_instance_valid(player):
			break
	inputs.set_mobile_direction(InputManager.DIRECTION_RIGHT, false)
	await _physics_frames(2)
	var doorway_approach := player.global_position
	inputs.set_mobile_direction(InputManager.DIRECTION_UP, true)
	var changes_before := scene_changes
	var deadline := Time.get_ticks_msec() + 10000
	while scene_changes == changes_before and Time.get_ticks_msec() < deadline:
		await get_tree().physics_frame
		if not is_instance_valid(player):
			break
		last_position = player.global_position
		for collision_index in player.get_slide_collision_count():
			var slide := player.get_slide_collision(collision_index)
			var collider := slide.get_collider() as Node
			if collider != null and not collision_names.has(String(collider.name)):
				collision_names.append(String(collider.name))
				collision_details.append("%s@%s point=%s normal=%s" % [
					String(collider.get_path()), str(collider.global_position),
					str(slide.get_position()), str(slide.get_normal())
				])
		if get_tree().current_scene != scene:
			break
	inputs.set_mobile_direction(InputManager.DIRECTION_UP, false)
	while get_tree().current_scene == null and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
	await _frames(8)
	var active_scene := get_tree().current_scene
	var reached := scene_changes == changes_before + 1 and active_scene != null and active_scene.scene_file_path == TEACHER
	print("OAK_TEACHER_HOUSE_ROUTE " + JSON.stringify({
		"start": str(start_position),
		"west_approach": str(west_approach),
		"south_approach": str(south_approach),
		"doorway_approach": str(doorway_approach),
		"door": str(door_position),
		"last_player_position": str(last_position),
		"destination": active_scene.scene_file_path if active_scene != null else "none",
		"colliders_seen": collision_names,
		"collision_details": collision_details,
		"task_index": state.current_task_index,
		"checkpoint_saves": state.fixture_checkpoint_save_count - checkpoint_saves_before,
	}))
	_expect(reached, "Actual movement follows the Oak Leaf approach and transitions through the physical Teacher House doorway")
	if reached:
		_expect(state.current_task_index == 1, "Physical route triggers the Teacher House arrival checkpoint exactly once")
		_expect(arrival_events[0] == 1, "Actual doorway contact emits exactly one Teacher House arrival event")
		_expect(state.fixture_checkpoint_save_count == checkpoint_saves_before + 1, "Physical route persists exactly one local synthetic Teacher House arrival checkpoint")
	return reached


func _verify_teacher_house_return_movement() -> void:
	var scene := get_tree().current_scene
	var player := get_tree().get_first_node_in_group("player_character") as CharacterBody2D
	var marker := scene.get_node_or_null("TeacherHouseExitSpawn") as Node2D if scene != null else null
	_expect(player != null and marker != null, "Teacher House return uses the actual outdoor player and approved return marker")
	if player == null or marker == null:
		return
	var before := player.global_position
	_expect(before.distance_to(marker.global_position) <= 1.0, "Teacher House return lands on the approved marker without a manual reposition")
	inputs.clear_mobile_state()
	inputs.set_mobile_direction(InputManager.DIRECTION_DOWN, true)
	await _physics_frames(20)
	inputs.set_mobile_direction(InputManager.DIRECTION_DOWN, false)
	await _physics_frames(2)
	var after := player.global_position
	print("OAK_TEACHER_HOUSE_RETURN_MOVEMENT " + JSON.stringify({
		"start": str(before),
		"end": str(after),
		"distance": before.distance_to(after),
		"input_locked": inputs.is_input_locked(),
	}))
	_expect(not inputs.is_input_locked(), "Teacher House return restores gameplay input")
	_expect(after.distance_to(before) >= 5.0, "Player can walk away from the Teacher House return spawn through the actual collision geometry")

func _hotel_round_trip(entrance_name: String) -> void:
	await _load(CITY)
	await _enter_door("res://interiors/hotel.tscn", entrance_name + " entry", entrance_name)
	if get_tree().current_scene == null or get_tree().current_scene.scene_file_path != "res://interiors/hotel.tscn":
		return
	await _enter_door(CITY, entrance_name + " return", "ExitDoor")
	await _physics_frames(45)
	var current := get_tree().current_scene
	_expect(current != null and current.scene_file_path == CITY,
		entrance_name + " hotel exit return spawn does not retrigger a hotel-entry loop")
	var player := get_tree().get_first_node_in_group("player_character") as CharacterBody2D
	var marker_name := entrance_name.replace("Door", "ExitMarker")
	var return_marker := current.get_node_or_null(marker_name) as Marker2D if current != null else null
	_expect(player != null and return_marker != null,
		entrance_name + " return resolves the authored player and return marker")
	if player == null or return_marker == null:
		return
	var spawn_distance := player.global_position.distance_to(return_marker.global_position)
	_expect(spawn_distance <= 1.0,
		entrance_name + " returns the player to its authored clear-space marker")
	inputs.clear_mobile_state()
	var return_start := player.global_position
	inputs.set_mobile_direction(InputManager.DIRECTION_DOWN, true)
	await _physics_frames(12)
	inputs.set_mobile_direction(InputManager.DIRECTION_DOWN, false)
	await _physics_frames(2)
	var movement_distance := player.global_position.distance_to(return_start)
	print("HOTEL_RETURN_MOVEMENT " + JSON.stringify({
		"door": entrance_name,
		"spawn": str(return_start),
		"marker": str(return_marker.global_position),
		"spawn_distance": spawn_distance,
		"movement_distance": movement_distance,
		"input_locked": inputs.is_input_locked()
	}))
	_expect(not inputs.is_input_locked(),
		entrance_name + " return restores gameplay input")
	_expect(movement_distance >= 5.0,
		entrance_name + " return spawn allows player movement through the actual collision geometry")

func _arrival_trigger() -> void:
	var scene := get_tree().current_scene
	_expect(scene.scene_file_path == OAK, "Arrival fixture uses canonical Oakleaf")
	var trigger := scene.get_node("TeacherHouseTaskTrigger") as Area2D
	var player := get_tree().get_first_node_in_group("player_character") as Node2D
	player.set_physics_process(false)
	player.global_position = Vector2(-4000, -4000)
	await _physics_frames(4)
	var events := [0]
	trigger.task_triggered.connect(func(_event: Dictionary) -> void: events[0] += 1)
	var checkpoints_before: int = state.fixture_checkpoint_save_count
	player.global_position = trigger.get_node("CollisionShape2D").global_position
	await _physics_frames(6)
	_expect(events[0] == 1 and state.current_task_index == 1, "Physical Teacher House arrival advances exactly once")
	_expect(state.fixture_checkpoint_save_count == checkpoints_before + 1, "Physical arrival saves exactly one progression checkpoint")
	_expect(not trigger.monitoring and not trigger.monitorable, "Consumed arrival disables its existing sensor")
	player.global_position = Vector2(-4000, -4000)
	await _physics_frames(4)
	player.global_position = trigger.get_node("CollisionShape2D").global_position
	await _physics_frames(4)
	_expect(events[0] == 1 and state.current_task_index == 1 and state.fixture_checkpoint_save_count == checkpoints_before + 1, "Reentry cannot duplicate arrival, checkpoint, or progression")
