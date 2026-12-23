extends Node

signal lives_changed(current_lives: int, max_lives: int)
signal quest_changed(current_quest: String)
signal save_created(save_data: Dictionary)
signal game_over
signal battle_started(enemy: Node)
signal battle_enemy_changed(enemy: Node)
signal battle_ended
signal encounter_lifecycle_changed(context: Dictionary)
signal encounter_game_over(context: Dictionary)
signal mode_changed(previous_mode: GameMode, current_mode: GameMode)
signal task_state_changed(previous_index: int, current_index: int, event: Dictionary)
signal canonical_activity_boundary(event: Dictionary)
signal progression_session_reset(source: String)
signal time_limit_reached
signal playtime_warning(remaining_minutes: int)
signal experience_changed(state: Dictionary)

enum GameMode { EXPLORATION, DIALOGUE, CUTSCENE, BATTLE, MENU }

const SAVE_VERSION := 9
const AUTHORITATIVE_MANUAL_SNAPSHOT_KEYS: Array[String] = [
	"player_name", "gender", "grade_level", "student_id", "parent_id",
	"learning_cycle_version", "learning_cycle_started_at", "current_quest",
	"scene_path", "current_map", "player_position", "current_lives", "max_lives",
	"encounter_context", "city_of_knowledge_unlocked", "city_first_arrival_seen",
	"city_school_stage_complete", "city_next_path_unlocked", "city_school_stage",
	"deep_forest_defeated_bandits", "pinehill_unlocked", "pinehill_old_man_completed",
	"pinehill_defeated_bandits", "wizard_defeated", "wizard_thanks_complete", "return_to_city_stage",
	"return_path_defeated_bandits", "final_teacher_defeated", "journey_complete",
	"oakleaf_defeated_bandits", "oakleaf_boss_defeated", "oakleaf_return_to_teacher",
	"activity_started_at", "completed_player_facing_tasks", "current_task_index",
	"score", "correct_answers", "incorrect_answers", "total_questions",
	"progress_percentage", "lesson_progress", "total_quests_completed",
	"total_play_time", "difficulty_level",
]
const TELEMETRY_CONTRACT_VERSION := "2.0"
const QUEST_GRAPH_VERSION := "oakleaf-city-pinehill-v1"
const START_SCENE_PATH := "res://interiors/player_house.tscn"
const DEFAULT_QUEST := "No active quest"
const TUTORIAL_QUEST := "Tutorial"
const EXPERIENCE_REWARD_CORRECT_ANSWER := 10
const EXPERIENCE_REWARD_BANDIT := 25
const EXPERIENCE_REWARD_QUEST := 100
const EXPERIENCE_REWARD_ACHIEVEMENT := 50
const EXPERIENCE_REWARD_HISTORY_LIMIT := 512
const SAVE_DIRECTORY := "user://saves"
const LOCAL_QA_SAVE_DIRECTORY := "user://qa_local_saves"
const DEVICE_INSTALLATION_ID_PATH := "user://device_installation_id.txt"
const TERMS_VERSION := "1.0"
const TERMS_ACCEPTANCE_PATH := "user://terms_acceptance.json"
const TERMS_APP_ACCEPTANCE_PATH := "user://terms_app_acceptance.json"
var _terms_app_acceptance_path_qa_override := ""
const VALID_REGISTRATION_GRADES := ["Grade 1", "Grade 2", "Grade 3", "Grade 4", "Grade 5", "Grade 6"]
const OAKLEAF_BANDIT_IDS: Array[String] = [
	"oakleaf_bandits1",
	"oakleaf_bandits2",
	"oakleaf_bandits3",
	"oakleaf_bandits4",
	"oakleaf_bandits5",
]
const OAKLEAF_BOSS_ID := "oakleaf_boss_bandit"
const OAKLEAF_BANDIT_TASK_INDEX := 3
const OAKLEAF_BOSS_TASK_INDEX := 4
const OAKLEAF_RETURN_TEACHER_TASK_INDEX := 5
const CITY_OF_KNOWLEDGE_TASK_INDEX := 6
const CITY_SCHOOL_TASK_INDEX := 7
const CITY_SCHOOL_TEACHER_TASK_INDEX := 8
const CITY_NEXT_PATH_TASK_INDEX := 9
const DEEP_FOREST_BANDIT_TASK_INDEX := 10
const PINEHILL_ARRIVAL_TASK_INDEX := 11
const PINEHILL_OLD_MAN_TASK_INDEX := 12
const PINEHILL_BANDIT_TASK_INDEX := 13
const WIZARD_TASK_INDEX := 14
const RETURN_CITY_TASK_INDEX := 15
const FINAL_SCHOOL_TASK_INDEX := 16
const FINAL_TEACHER_TASK_INDEX := 17
# Kept as a legacy identifier for manual-save migration. This path is never
# loaded as a playable scene; old saves are normalized to the shared City map.
const DEEPEST_FOREST_PATH := "res://scenes/deepest_forest_path.tscn"

const DEEP_FOREST_BANDIT_IDS: Array[String] = [
	"deep_forest_bandits1",
	"deep_forest_bandits2",
	"deep_forest_bandits3",
	"deep_forest_bandits4",
	"deep_forest_bandits5",
]
const PINEHILL_BANDIT_IDS: Array[String] = [
	"pinehill_bandits1",
	"pinehill_bandits2",
	"pinehill_bandits3",
	"pinehill_bandits4",
]
const WIZARD_COMPLETION_NOTIFICATION: Dictionary = {
	"type": "quest_completed",
	"key": "quest:pinehill:wizard:complete",
	"title": "Pinehill Wizard Completed!",
	"description": "Return to the City of Knowledge.",
}
const RETURN_PATH_BANDIT_IDS: Array[String] = []
const PROGRESSION_BANDIT_IDS: Array[String] = DEEP_FOREST_BANDIT_IDS + PINEHILL_BANDIT_IDS + RETURN_PATH_BANDIT_IDS

const PLAYER_SCENES := {
	"male": "res://player/player_male.tscn",
	"female": "res://player/player_female.tscn"
}

const LARGE_HEART_SCENES := {
	"res://scenes/oak_leaf_village.tscn": true,
	"res://scenes/city_of_knowledge.tscn": true,
	"res://scenes/2nd Village/Pinehill Village.tscn": true
}

const LEGACY_SCENE_ALIASES := {
	"res://interiors/players_house.tscn": "res://interiors/player_house.tscn",
	"res://world/player_house_outside_door.tscn": "res://scenes/oak_leaf_village.tscn",
	"res://world/teacher_house_outside_door.tscn": "res://scenes/oak_leaf_village.tscn",
	"res://world/npc_house_outside_door.tscn": "res://scenes/oak_leaf_village.tscn",
	"res://scenes/pinehill_village.tscn": "res://scenes/2nd Village/Pinehill Village.tscn",
	# The retired wrapper used the City map as a backdrop. Redirect its saves
	# into the canonical City scene while preserving the saved position and
	# progression flags.
	DEEPEST_FOREST_PATH: "res://scenes/city_of_knowledge.tscn"
}

const SCENE_FALLBACK_SPAWNS := {
	"res://interiors/player_house.tscn": Vector2(297, 45),
	"res://scenes/oak_leaf_village.tscn": Vector2(682, 286),
	"res://scenes/city_of_knowledge.tscn": Vector2(608, 272),
	"res://scenes/2nd Village/Pinehill Village.tscn": Vector2(176, 368)
}

var player_name := ""
var gender := "male"
var grade_level := ""
var student_id := ""
var parent_id := ""
var _verified_player_session_student_id := ""
var _verified_player_session_parent_id := ""
var device_installation_id := ""
var _save_directory := SAVE_DIRECTORY
var _terms_session_accepted := false
var learning_cycle_version: int = 0
var learning_cycle_started_at: String = ""
var historical_replay_mode := false
var replay_origin_learning_cycle_version := -1
var _new_game_registration: Dictionary = {}
var _quest_start_checkpoint: Dictionary = {}
var _load_game_browse_context: Dictionary = {}
var _pending_academic_results: Array[Dictionary] = []
var _pending_academic_activities: Array[Dictionary] = []
var _question_repetition_cycle_key := ""
var _correct_question_identities: Dictionary = {}
var _attempted_question_identities_by_encounter: Dictionary = {}

var current_quest := DEFAULT_QUEST
var current_lives := 3
var max_lives := 3

var current_scene_path := START_SCENE_PATH
var current_map := ""
var player_position := Vector2.ZERO
var battle_active: bool = false
var current_battle_enemy_path: NodePath = NodePath()
var encounter_context: Dictionary = {}

var city_of_knowledge_unlocked := false
var city_first_arrival_seen := false
var city_school_stage_complete := false
var city_next_path_unlocked := false
var city_school_stage: int = 0
var deep_forest_defeated_bandits: Dictionary = {}
var pinehill_unlocked := false
var pinehill_old_man_completed := false
var pinehill_defeated_bandits: Dictionary = {}
var wizard_defeated := false
var wizard_thanks_complete := false
var return_to_city_stage: int = 0
var return_path_defeated_bandits: Dictionary = {}
var final_teacher_defeated := false
var journey_complete := false
var score: int = 0
var correct_answers: int = 0
var incorrect_answers: int = 0
var total_questions: int = 0
var progress_percentage: int = 0
var lesson_progress: int = 0
var total_quests_completed: int = 0
var total_play_time: int = 0
var player_level: int = 1
var experience_points: int = 0
var experience_answer_sequence: int = 0
var experience_reward_event_ids: Array[String] = []
var _total_play_time_fraction: float = 0.0
var difficulty_level: String = "Unknown"

var current_task_index: int = 0
var oakleaf_defeated_bandits: Dictionary = {}
var oakleaf_boss_defeated: bool = false
var oakleaf_return_to_teacher: bool = false
var _tutorial_activity_started: bool = false
var _tutorial_activity_completed: bool = false
var _started_task_activity_ids: Dictionary = {}
var _activity_started_at: Dictionary = {}
var _completed_player_facing_tasks: Dictionary = {}
var tasks = [
	{
		"activity_id": "go-to-teachers-house",
		# The activity endpoint accepts a conservative task-id character set, so
		# retain the player-facing quest text below and use this safe audit label.
		"activity_label": "Go to Teacher House",
		"tutorial_activity": {
			"activity_id": "tutorial",
			"activity_label": "Tutorial",
		},
		"quest_text": "Go to the Teacher's House",
		"dialogue": ["Get inside the house", "The teacher is waiting."]
	},
	{
		"activity_id": "talk-to-the-teacher",
		"activity_label": "Talk to the Teacher",
		"quest_text": "Talk to the Teacher",
		"dialogue": ["You are ready. Travel through the forest and reach the City of Knowledge.", "Reward: Forest Path unlocked"]
	},
	{
		"activity_id": "first-bandit-math-challenge",
		"activity_label": "Challenge the Player with Math Questions",
		"quest_text": "Challenge the player with math questions ",
		"dialogue": ["You want to pass? Solve this first!"],
		"next_scene": "res://Battle/Battle-Enemy/male_vs_bandit.tscn",
		"complete_after_battle": true,
		"question_scope": {
			"difficulty": "Easy",
		}
	},
	{
		"activity_id": "oakleaf-bandits",
		"activity_label": "Defeat the Oakleaf Bandits",
		"quest_text": "Defeat All Bandits",
	},
	{
		"activity_id": "oakleaf-boss-bandit",
		"activity_label": "Defeat the Boss Bandit",
		"quest_text": "Defeat the Boss Bandit",
	},
	{
		"activity_id": "oakleaf-return-to-teacher",
		"activity_label": "Return to the Teacher",
		"quest_text": "Return to the Teacher",
		"dialogue": [
			"Teacher: You defeated the Oakleaf Bandits and their Boss.",
			"Teacher: The City of Knowledge and School are now open to you.",
		],
	},
	{
		"activity_id": "go-to-city-of-knowledge",
		"activity_label": "Go to the City of Knowledge",
		"quest_text": "Go to the City of Knowledge School.",
	},
	{
		"activity_id": "go-to-school",
		"activity_label": "Go to the School",
		"quest_text": "Go to the School.",
		"dialogue": [
			"Teacher: You made it to the City of Knowledge.",
			"Teacher: But your journey is not over yet.",
			"Teacher: The path through the City of Knowledge leads to Pinehill Village.",
			"Teacher: Continue your journey and overcome the challenges ahead.",
		],
	},
	{
		"activity_id": "talk-to-city-school-teacher",
		"activity_label": "Talk to the Math Teacher",
		"quest_text": "Talk to the Math Teacher.",
		"dialogue": [
			"Teacher: You made it to the City of Knowledge.",
			"Teacher: But your journey is not over yet.",
			"Teacher: The path through the City of Knowledge leads to Pinehill Village.",
			"Teacher: Continue your journey and overcome the challenges ahead.",
		]
	},
	{
		"activity_id": "go-to-pinehill-village",
		"activity_label": "Go to the Pinehill Path",
		"quest_text": "Go to the Pinehill Path.",
	},
	{
		"activity_id": "deep-forest-bandits",
		"activity_label": "Defeat the Five City Bandits",
		"quest_text": "Defeat the Five Bandits in the City of Knowledge.",
	},
	{
		"activity_id": "pinehill-arrival",
		"activity_label": "Reach Pinehill Village",
		"quest_text": "Continue to Pinehill Village.",
	},
	{
		"activity_id": "talk-to-old-man",
		"activity_label": "Talk to the Old Lady",
		"quest_text": "Find someone who knows about the Wizard.",
		"dialogue": [
			"Old Lady: You must be the young traveler from the City of Knowledge.",
			"Old Lady: A powerful Wizard waits outside the house ahead.",
			"Old Lady: But four guards protect the path to him.",
			"Old Lady: Defeat them first, then challenge the Wizard outside.",
		]
	},
	{
		"activity_id": "pinehill-bandits",
		"activity_label": "Defeat the Wizard's Guards",
		"quest_text": "Defeat the Wizard's 4 Guards.",
	},
	{
		"activity_id": "defeat-the-wizard",
		"activity_label": "Challenge the Wizard",
		"quest_text": "Talk to the Wizard",
		"dialogue": [
			"Wizard: So you defeated all of my guards.",
			"Wizard: You have come far, but knowledge alone will not be enough.",
			"Wizard: Show me what you have learned.",
		]
	},
	{
		"activity_id": "return-to-city-of-knowledge",
		"activity_label": "Return to the City of Knowledge",
		"quest_text": "Return to the City of Knowledge.",
	},
	{
		"activity_id": "return-to-city-school",
		"activity_label": "Go to the School",
		"quest_text": "Return to the School.",
	},
	{
		"activity_id": "final-teacher",
		"activity_label": "Face the Teacher's Final Challenge",
		"quest_text": "Face the Teacher's Final Challenge.",
		"encounter_id": "final_teacher",
		"question_scope": {"difficulty": "Difficult"},
		"male_battle_scene": "res://Battle/Battle-Enemy/male_vs_teacher.tscn",
		"female_battle_scene": "res://Battle/Battle-Enemy/female_vs_teacher.tscn",
		"dialogue": [
			"Teacher: You finally discovered the truth.",
			"Teacher: Every challenge you faced was part of your journey.",
			"Teacher: The bandits, the Wizard, and every mathematics challenge tested what you have learned.",
			"Teacher: You have grown stronger with every problem you solved.",
			"Teacher: But your journey is not complete yet.",
			"Teacher: Show me everything you have learned in one final challenge.",
		],
		"victory_dialogue": [
			"Teacher: Excellent work.",
			"Teacher: You overcame every challenge and continued even when the problems became difficult.",
			"Teacher: You proved how much you have learned.",
			"Teacher: Your journey through Theresian's Quest is complete.",
			"Teacher: Congratulations, Math Champion. Keep practicing and keep learning.",
		]
	},
]

const DEFAULT_PLAYTIME_LIMIT_MINUTES := 60
const MAX_ENCOUNTER_LOSSES := 3
const PLAYTIME_WARNING_MINUTES := [30, 20, 15, 5, 1]
var playtime_limit_minutes: int = DEFAULT_PLAYTIME_LIMIT_MINUTES
var playtime_remaining_minutes: int = DEFAULT_PLAYTIME_LIMIT_MINUTES
var playtime_remaining_seconds: float = DEFAULT_PLAYTIME_LIMIT_MINUTES * 60.0
var playtime_authorized: bool = true
var playtime_countdown_active: bool = false
var _playtime_limit_triggered: bool = false
var _playtime_warning_notified: Dictionary = {}

var _pending_scene_spawn: Dictionary = {}
var _return_context: Dictionary = {}
var _resume_on_next_scene_load := false
var _resume_scene_path: String = ""
var _resume_player_position: Vector2 = Vector2.ZERO
var _resume_facing_direction: String = ""
var _current_battle_enemy: Node = null

var player_won: bool = false
var enemy_hp: int = 100

var _mode_stack: Array[GameMode] = [GameMode.MENU]


func get_mode() -> GameMode:
	return _mode_stack.back()


func set_mode(mode: GameMode) -> void:
	var previous_mode := get_mode()
	_mode_stack = [mode]
	if previous_mode != mode:
		mode_changed.emit(previous_mode, mode)


func push_mode(mode: GameMode) -> GameMode:
	var previous_mode := get_mode()
	if previous_mode != mode:
		_mode_stack.append(mode)
		mode_changed.emit(previous_mode, mode)
	return get_mode()


func pop_mode() -> GameMode:
	var previous_mode := get_mode()
	if _mode_stack.size() > 1:
		_mode_stack.pop_back()
		mode_changed.emit(previous_mode, get_mode())
	return get_mode()


func reset():
	score = 0
	player_won = false
	enemy_hp = 100
	_reset_experience_progress()


func complete_task() -> void:
	if current_task_index < tasks.size():
		current_task_index += 1


func _reset_oakleaf_progression() -> void:
	oakleaf_defeated_bandits.clear()
	for encounter_id in OAKLEAF_BANDIT_IDS:
		oakleaf_defeated_bandits[encounter_id] = false
	oakleaf_boss_defeated = false
	oakleaf_return_to_teacher = false


func _reset_world_progression() -> void:
	city_school_stage = 0
	deep_forest_defeated_bandits.clear()
	for encounter_id in DEEP_FOREST_BANDIT_IDS:
		deep_forest_defeated_bandits[encounter_id] = false
	pinehill_unlocked = false
	pinehill_old_man_completed = false
	pinehill_defeated_bandits.clear()
	for encounter_id in PINEHILL_BANDIT_IDS:
		pinehill_defeated_bandits[encounter_id] = false
	wizard_defeated = false
	wizard_thanks_complete = false
	return_to_city_stage = 0
	return_path_defeated_bandits.clear()
	for encounter_id in RETURN_PATH_BANDIT_IDS:
		return_path_defeated_bandits[encounter_id] = false
	final_teacher_defeated = false
	journey_complete = false


func is_oakleaf_bandit_defeated(encounter_id: String) -> bool:
	return bool(oakleaf_defeated_bandits.get(encounter_id.strip_edges(), false))


func is_oakleaf_encounter_defeated(encounter_id: String) -> bool:
	var normalized_id := encounter_id.strip_edges()
	if normalized_id == OAKLEAF_BOSS_ID:
		return oakleaf_boss_defeated
	return is_oakleaf_bandit_defeated(normalized_id)


func get_oakleaf_defeated_bandit_count() -> int:
	var defeated_count := 0
	for encounter_id in OAKLEAF_BANDIT_IDS:
		if is_oakleaf_bandit_defeated(encounter_id):
			defeated_count += 1
	return defeated_count


func are_all_oakleaf_bandits_defeated() -> bool:
	return get_oakleaf_defeated_bandit_count() == OAKLEAF_BANDIT_IDS.size()


func can_start_oakleaf_encounter(encounter_id: String) -> bool:
	var normalized_id := encounter_id.strip_edges()
	if normalized_id in OAKLEAF_BANDIT_IDS:
		if is_oakleaf_bandit_defeated(normalized_id):
			return false
		if normalized_id == OAKLEAF_BANDIT_IDS[0]:
			return current_task_index == 2
		return current_task_index == OAKLEAF_BANDIT_TASK_INDEX
	if normalized_id == OAKLEAF_BOSS_ID:
		return current_task_index == OAKLEAF_BOSS_TASK_INDEX \
				and are_all_oakleaf_bandits_defeated() \
				and not oakleaf_boss_defeated
	return false


func record_oakleaf_encounter_victory(encounter_id: String) -> Dictionary:
	return _record_oakleaf_encounter_victory(encounter_id, true)


func _record_oakleaf_encounter_victory(encounter_id: String, persist: bool) -> Dictionary:
	var normalized_id := encounter_id.strip_edges()
	if normalized_id in OAKLEAF_BANDIT_IDS:
		if not can_start_oakleaf_encounter(normalized_id):
			return {"changed": false, "action": "blocked", "encounter_id": normalized_id}
		oakleaf_defeated_bandits[normalized_id] = true
		award_experience_once("bandit:%s" % normalized_id, EXPERIENCE_REWARD_BANDIT, "bandit_defeated")
		var previous_index := current_task_index
		var bandit_number := OAKLEAF_BANDIT_IDS.find(normalized_id) + 1
		var bandit_event := build_canonical_activity_event({
			"type": "task_completed",
			"key": "quest:oakleaf:bandit:%d:complete" % bandit_number,
			"title": "Oakleaf Bandit Defeated",
			"description": "Defeat the remaining Oakleaf Bandits.",
			"canonical_task_id": "oakleaf-bandits",
			"canonical_milestone_id": "oakleaf.bandits.bandit_%d" % bandit_number,
			"is_player_facing": false,
		}, OAKLEAF_BANDIT_TASK_INDEX, "task_completed")
		canonical_activity_boundary.emit(bandit_event)
		if normalized_id != OAKLEAF_BANDIT_IDS[0] and are_all_oakleaf_bandits_defeated():
			current_task_index = OAKLEAF_BOSS_TASK_INDEX
		current_quest = get_current_quest_text()
		quest_changed.emit(current_quest)
		if current_task_index != previous_index:
			var all_bandits_event := build_canonical_activity_event({
				"type": "task_completed",
				"key": "quest:oakleaf:normal-bandits:complete",
				"title": "Oakleaf Bandits Complete",
				"description": "The Boss Bandit is now available.",
				"canonical_task_id": "oakleaf-bandits",
				"canonical_milestone_id": "oakleaf.bandits.complete",
			}, OAKLEAF_BANDIT_TASK_INDEX, "task_completed")
			task_state_changed.emit(previous_index, current_task_index, all_bandits_event)
			_start_current_task_activity_after_transition(previous_index)
		if persist and normalized_id != OAKLEAF_BANDIT_IDS[0]:
			save_checkpoint()
		return {
			"changed": true,
			"action": "bandit_defeated",
			"encounter_id": normalized_id,
			"defeated_count": get_oakleaf_defeated_bandit_count(),
			"current_index": current_task_index,
		}

	if normalized_id == OAKLEAF_BOSS_ID:
		if not can_start_oakleaf_encounter(normalized_id):
			return {"changed": false, "action": "blocked", "encounter_id": normalized_id}
		oakleaf_boss_defeated = true
		award_experience_once("bandit:%s" % normalized_id, EXPERIENCE_REWARD_BANDIT, "bandit_defeated")
		oakleaf_return_to_teacher = true
		var previous_index := current_task_index
		current_task_index = OAKLEAF_RETURN_TEACHER_TASK_INDEX
		current_quest = get_current_quest_text()
		quest_changed.emit(current_quest)
		var boss_event := build_canonical_activity_event({
			"type": "task_completed",
			"key": "quest:oakleaf:boss:complete",
			"title": "Task 3 Complete",
			"description": "Return to the Teacher.",
			"canonical_task_id": "oakleaf-boss-bandit",
			"canonical_milestone_id": "oakleaf.boss.complete",
		}, OAKLEAF_BOSS_TASK_INDEX, "task_completed")
		# Boss completion closes the combined Oakleaf challenge. Normal Bandits
		# are internal milestones and must not create a second player-facing task.
		_record_player_facing_completion("oakleaf-bandits")
		task_state_changed.emit(previous_index, current_task_index, boss_event)
		_start_current_task_activity_after_transition(previous_index)
		if persist:
			save_checkpoint()
		return {
			"changed": true,
			"action": "boss_defeated",
			"encounter_id": normalized_id,
			"current_index": current_task_index,
		}

	return {"changed": false, "action": "ignored", "encounter_id": normalized_id}


func is_oakleaf_return_to_teacher_active() -> bool:
	return oakleaf_return_to_teacher and current_task_index == OAKLEAF_RETURN_TEACHER_TASK_INDEX


func complete_oakleaf_teacher_return() -> Dictionary:
	if not is_oakleaf_return_to_teacher_active():
		return {"changed": false, "action": "blocked"}
	var previous_index := current_task_index
	oakleaf_return_to_teacher = false
	city_of_knowledge_unlocked = true
	current_task_index = CITY_OF_KNOWLEDGE_TASK_INDEX
	current_quest = get_current_quest_text()
	quest_changed.emit(current_quest)
	var event := {
		"type": "task_completed",
		"key": "quest:oakleaf:return-teacher:complete",
		"title": "Task 4 Complete",
		"description": "Go to the City of Knowledge School.",
		"source": "teacher_task_interaction",
		"reason": "oakleaf_boss_return",
	}
	_record_player_facing_completion("oakleaf-return-to-teacher")
	event = build_canonical_activity_event(event, previous_index, "task_completed")
	task_state_changed.emit(previous_index, current_task_index, event)
	_start_current_task_activity_after_transition(previous_index)
	_notify_progress(event)
	var save_path := save_checkpoint()
	return {
		"changed": true,
		"action": "oakleaf_complete",
		"current_index": current_task_index,
		"save_path": save_path,
	}


func is_city_school_active() -> bool:
	return city_of_knowledge_unlocked \
			and city_first_arrival_seen \
			and not city_school_stage_complete \
			and current_task_index in [CITY_SCHOOL_TASK_INDEX, CITY_SCHOOL_TEACHER_TASK_INDEX]


func is_city_next_path_unlocked() -> bool:
	return city_next_path_unlocked


func is_pinehill_unlocked() -> bool:
	return pinehill_unlocked


func mark_city_first_arrival() -> Dictionary:
	if not city_of_knowledge_unlocked \
			or city_first_arrival_seen \
			or city_school_stage_complete \
			or city_next_path_unlocked \
			or current_task_index != CITY_OF_KNOWLEDGE_TASK_INDEX:
		return {"changed": false, "action": "blocked"}

	city_first_arrival_seen = true
	city_school_stage = 1
	var previous_index := current_task_index
	current_task_index = CITY_SCHOOL_TASK_INDEX
	current_quest = get_current_quest_text()
	quest_changed.emit(current_quest)
	var event := {
		"type": "task_completed",
		"key": "quest:city:first-arrival:complete",
		"title": "City of Knowledge Reached",
		"description": "Go to the School.",
		"source": "city_scene_entry",
		"reason": "city_unlocked_arrival",
	}
	event = build_canonical_activity_event(event, previous_index, "task_completed")
	task_state_changed.emit(previous_index, current_task_index, event)
	_start_current_task_activity_after_transition(previous_index)
	_notify_progress(event)
	var save_path := save_checkpoint()
	return {
		"changed": true,
		"action": "city_first_arrival",
		"current_index": current_task_index,
		"save_path": save_path,
	}


func complete_city_school_teacher() -> Dictionary:
	if not is_city_school_active():
		return {"changed": false, "action": "blocked"}

	city_school_stage_complete = true
	city_next_path_unlocked = true
	city_school_stage = 2
	var previous_index := current_task_index
	# Preserve the established School completion checkpoint. The City scene entry
	# below activates the newly restored deep-forest encounter stage.
	current_task_index = CITY_NEXT_PATH_TASK_INDEX
	current_quest = get_current_quest_text()
	quest_changed.emit(current_quest)
	var event := {
		"type": "task_completed",
		"key": "quest:city:school-teacher:complete",
		"title": "School Complete",
		"description": "Go to the Pinehill Path.",
		"source": "teacher_task_interaction",
		"reason": "city_school_teacher",
	}
	_record_player_facing_completion(String(get_task_activity_metadata(previous_index).get("canonical_task_id", "talk-to-city-school-teacher")))
	event = build_canonical_activity_event(event, previous_index, "task_completed")
	task_state_changed.emit(previous_index, current_task_index, event)
	_start_current_task_activity_after_transition(previous_index)
	_notify_progress(event)
	var save_path := save_checkpoint()
	return {
		"changed": true,
		"action": "city_school_complete",
		"current_index": current_task_index,
		"save_path": save_path,
	}


func is_final_teacher_active() -> bool:
	return current_task_index == FINAL_TEACHER_TASK_INDEX \
			and not final_teacher_defeated \
			and not journey_complete \
			and return_to_city_stage >= 2


func _progression_group_for_id(encounter_id: String) -> String:
	var normalized_id := encounter_id.strip_edges()
	if normalized_id in DEEP_FOREST_BANDIT_IDS:
		return "deep_forest"
	if normalized_id in PINEHILL_BANDIT_IDS:
		return "pinehill"
	if normalized_id in RETURN_PATH_BANDIT_IDS:
		return "return_path"
	return ""


func _progression_defeat_map(group: String) -> Dictionary:
	match group:
		"deep_forest":
			return deep_forest_defeated_bandits
		"pinehill":
			return pinehill_defeated_bandits
		"return_path":
			return return_path_defeated_bandits
		_:
			return {}


func is_progression_encounter_defeated(encounter_id: String) -> bool:
	var normalized_id := encounter_id.strip_edges()
	if normalized_id == "pinehill_wizard":
		return wizard_defeated
	if normalized_id == "final_teacher":
		return final_teacher_defeated
	var group := _progression_group_for_id(normalized_id)
	if group.is_empty():
		return false
	return bool(_progression_defeat_map(group).get(normalized_id, false))


func complete_wizard_thanks_event() -> void:
	if wizard_thanks_complete or not wizard_defeated:
		return
	wizard_thanks_complete = true
	# This is story-state persistence only; it does not emit an academic task or
	# commit staged quiz results.
	save_checkpoint()


func are_all_progression_bandits_defeated(group: String) -> bool:
	var normalized_group := group.strip_edges().to_lower()
	var ids: Array[String] = []
	match normalized_group:
		"deep_forest":
			ids = DEEP_FOREST_BANDIT_IDS
		"pinehill":
			ids = PINEHILL_BANDIT_IDS
		"return_path":
			ids = RETURN_PATH_BANDIT_IDS
		_:
			return false
	var defeated := _progression_defeat_map(normalized_group)
	for encounter_id in ids:
		if not bool(defeated.get(encounter_id, false)):
			return false
	return true


func can_start_progression_encounter(encounter_id: String) -> bool:
	var normalized_id := encounter_id.strip_edges()
	if is_progression_encounter_defeated(normalized_id):
		return false
	var group := _progression_group_for_id(normalized_id)
	if group == "deep_forest":
		return current_task_index == DEEP_FOREST_BANDIT_TASK_INDEX
	if group == "pinehill":
		return current_task_index == PINEHILL_BANDIT_TASK_INDEX and pinehill_old_man_completed
	if normalized_id == "pinehill_wizard":
		return current_task_index == WIZARD_TASK_INDEX \
				and are_all_progression_bandits_defeated("pinehill") \
				and not wizard_defeated
	if normalized_id == "final_teacher":
		return is_final_teacher_active()
	return false


func _advance_progression_checkpoint(previous_index: int, next_index: int, key: String, title: String, description: String) -> void:
	if next_index <= previous_index:
		return
	current_task_index = next_index
	current_quest = get_current_quest_text()
	quest_changed.emit(current_quest)
	var task_id := String(get_task_activity_metadata(previous_index).get("canonical_task_id", ""))
	var completion_event := build_canonical_activity_event({
		"type": "task_completed",
		"key": key,
		"title": title,
		"description": description,
		"canonical_task_id": task_id,
	}, previous_index, "task_completed")
	_record_player_facing_completion(task_id)
	task_state_changed.emit(previous_index, current_task_index, completion_event)
	_start_current_task_activity_after_transition(previous_index)


func record_progression_encounter_victory(encounter_id: String, persist: bool = true) -> Dictionary:
	var normalized_id := encounter_id.strip_edges()
	if not can_start_progression_encounter(normalized_id):
		return {"changed": false, "action": "blocked", "encounter_id": normalized_id}
	var group := _progression_group_for_id(normalized_id)
	if not group.is_empty():
		_progression_defeat_map(group)[normalized_id] = true
		if group in ["deep_forest", "pinehill"]:
			award_experience_once("bandit:%s" % normalized_id, EXPERIENCE_REWARD_BANDIT, "bandit_defeated")
	var previous_index := current_task_index
	var action := "progression_encounter_defeated"
	if group == "deep_forest" and are_all_progression_bandits_defeated(group):
		pinehill_unlocked = true
		current_task_index = PINEHILL_ARRIVAL_TASK_INDEX
		action = "deep_forest_complete"
	elif group == "pinehill" and are_all_progression_bandits_defeated(group):
		current_task_index = WIZARD_TASK_INDEX
		action = "pinehill_bandits_complete"
	elif normalized_id == "pinehill_wizard":
		wizard_defeated = true
		return_to_city_stage = 2
		current_task_index = RETURN_CITY_TASK_INDEX
		action = "wizard_complete"
	elif normalized_id == "final_teacher":
		final_teacher_defeated = true
		journey_complete = true
		award_experience_once("achievement:math-champion", EXPERIENCE_REWARD_ACHIEVEMENT, "achievement_unlocked")
		city_school_stage = 4
		current_task_index = tasks.size()
		action = "journey_complete"
	var encounter_number := 0
	if group == "deep_forest":
		encounter_number = DEEP_FOREST_BANDIT_IDS.find(normalized_id) + 1
	elif group == "pinehill":
		encounter_number = PINEHILL_BANDIT_IDS.find(normalized_id) + 1
	if encounter_number > 0:
		var internal_event := build_canonical_activity_event({
			"type": "task_completed",
			"key": "quest:%s:bandit:%d:complete" % [group, encounter_number],
			"canonical_task_id": String(get_task_activity_metadata(previous_index).get("canonical_task_id", "")),
			"canonical_milestone_id": "%s.bandit_%d" % [group, encounter_number],
			"is_player_facing": false,
		}, previous_index, "task_completed")
		canonical_activity_boundary.emit(internal_event)
	if current_task_index != previous_index:
		_advance_progression_checkpoint(previous_index, current_task_index,
			"quest:world:%s" % action, action.replace("_", " ").capitalize(), get_current_quest_text())
		if action == "wizard_complete":
			_notify_progress(WIZARD_COMPLETION_NOTIFICATION)
	else:
		current_quest = get_current_quest_text()
		quest_changed.emit(current_quest)
	var save_path := ""
	if persist:
		save_path = save_checkpoint()
	return {
		"changed": true,
		"action": action,
		"encounter_id": normalized_id,
		"current_index": current_task_index,
		"save_path": save_path,
	}


func complete_pinehill_old_man() -> Dictionary:
	if pinehill_old_man_completed or current_task_index != PINEHILL_OLD_MAN_TASK_INDEX:
		return {"changed": false, "action": "blocked"}
	pinehill_old_man_completed = true
	var previous_index := current_task_index
	_advance_progression_checkpoint(previous_index, PINEHILL_BANDIT_TASK_INDEX,
		"quest:pinehill:old-man", "Old Lady", "Defeat the Wizard's 4 Guards.")
	var save_path := save_checkpoint()
	return {"changed": true, "action": "old_man_complete", "current_index": current_task_index, "save_path": save_path}


## Player-facing alias. The legacy function/key remains for save compatibility.
func complete_pinehill_old_lady() -> Dictionary:
	return complete_pinehill_old_man()


func get_current_quest_text() -> String:
	if is_tutorial_active():
		return TUTORIAL_QUEST
	if journey_complete:
		return "Math Champion"
	if current_task_index == CITY_NEXT_PATH_TASK_INDEX:
		return "Go to the Pinehill Path."
	if current_task_index == DEEP_FOREST_BANDIT_TASK_INDEX:
		return "Defeat the Five Bandits in the City of Knowledge."
	if current_task_index == PINEHILL_BANDIT_TASK_INDEX:
		return "Defeat the Wizard's 4 Guards."
	if current_task_index == WIZARD_TASK_INDEX:
		return "Talk to the Wizard"
	if current_task_index == FINAL_TEACHER_TASK_INDEX:
		return "Face the Teacher's Final Challenge."
	if current_task_index >= PINEHILL_OLD_MAN_TASK_INDEX and current_task_index < PINEHILL_BANDIT_TASK_INDEX:
		return "Find someone who knows about the Wizard."
	if current_task_index == PINEHILL_ARRIVAL_TASK_INDEX:
		return "Continue to Pinehill Village."
	if current_task_index == RETURN_CITY_TASK_INDEX:
		return "Return to the City of Knowledge."
	if current_task_index == FINAL_SCHOOL_TASK_INDEX:
		return "Return to the School."
	if city_first_arrival_seen:
		if current_task_index == CITY_SCHOOL_TEACHER_TASK_INDEX:
			return "Talk to the Math Teacher"
		return "Go to the School"
	if current_task_index == OAKLEAF_BANDIT_TASK_INDEX:
		return "Defeat All Bandits"
	if current_task_index >= 0 and current_task_index < tasks.size():
		return String(tasks[current_task_index].get("quest_text", ""))
	return current_quest.strip_edges()


func _notify_progress(event: Dictionary) -> void:
	var notification_manager := get_node_or_null("/root/QuestNotificationManager")
	if notification_manager == null:
		return
	if not notification_manager.has_method("show_quest_updated"):
		return
	var event_type := String(event.get("type", ""))
	var title := String(event.get("title", "Quest Update"))
	var description := String(event.get("description", ""))
	var event_key := String(event.get("key", ""))
	if event_type == "task_trigger":
		notification_manager.call(
			"show_task_trigger",
			title,
			description,
			event_key,
			String(event.get("portrait_path", ""))
		)
	elif event_type == "quest_completed":
		notification_manager.call("show_quest_completed", title, description, event_key)
	elif event_type == "task_completed":
		notification_manager.call("show_task_completed", title, description, event_key)
	else:
		notification_manager.call("show_quest_updated", title, description, event_key)


func advance_task_and_save(event: Dictionary) -> Dictionary:
	if current_task_index >= tasks.size():
		return {"advanced": false, "save_path": ""}

	var previous_index := current_task_index
	current_task_index += 1
	current_quest = get_current_quest_text()
	var event_type := String(event.get("type", ""))
	if event_type in ["task_completed", "quest_completed"]:
		var completion_task_id := String(event.get("canonical_task_id", ""))
		if completion_task_id.is_empty():
			completion_task_id = String(get_task_activity_metadata(previous_index).get("canonical_task_id", ""))
		_record_player_facing_completion(completion_task_id)
		event = build_canonical_activity_event(event, previous_index, event_type)
	var save_path := save_checkpoint()
	task_state_changed.emit(previous_index, current_task_index, event)
	_start_current_task_activity_after_transition(previous_index)
	_notify_progress(event)
	return {
		"advanced": true,
		"save_path": save_path,
		"previous_index": previous_index,
		"current_index": current_task_index
	}


func get_task_activity_metadata(task_index: int) -> Dictionary:
	if task_index < 0 or task_index >= tasks.size():
		return {}
	var task: Variant = tasks[task_index]
	if not (task is Dictionary):
		return {}
	var activity_id := String(task.get("activity_id", "")).strip_edges()
	var activity_label := String(task.get("activity_label", task.get("quest_text", ""))).strip_edges()
	if activity_id.is_empty() or activity_label.is_empty():
		return {}
	return {
		"activity_id": activity_id,
		"activity_label": activity_label,
		"canonical_task_id": activity_id,
	}


func canonical_map_id() -> String:
	var candidate := String(current_map).to_lower()
	if candidate.contains("pinehill"):
		return "pinehill_village"
	if candidate.contains("city"):
		return "city_of_knowledge"
	if candidate.contains("forest") or candidate.contains("path"):
		return "deepest_forest_path"
	if candidate.contains("oak") or candidate.contains("teacher"):
		return "oakleaf_village"
	var scene_candidate := String(current_scene_path).to_lower()
	if scene_candidate.contains("pinehill"):
		return "pinehill_village"
	if scene_candidate.contains("city"):
		return "city_of_knowledge"
	if scene_candidate.contains("forest") or scene_candidate.contains("path"):
		return "deepest_forest_path"
	return "oakleaf_village"


func canonical_difficulty_for_map(map_id: String) -> String:
	match map_id:
		"oakleaf_village":
			return "Easy"
		"city_of_knowledge":
			return "Normal"
		"pinehill_village":
			return "Difficult"
		"deepest_forest_path":
			return "Normal"
		_:
			return "Unknown"


func _utc_timestamp() -> String:
	return Time.get_datetime_string_from_system(true) + "Z"


func _activity_phase(event_type: String) -> String:
	return "complete" if event_type in ["task_completed", "quest_completed"] else "start"


func _activity_started_duration(activity_id: String) -> Dictionary:
	var started: Variant = _activity_started_at.get(activity_id, {})
	return started if started is Dictionary else {}


func safe_int_value(value: Variant, fallback: int = -1) -> int:
	if value is int:
		return value
	if value is float:
		if not is_finite(value):
			return fallback
		return int(value)
	if value is String:
		var text: String = value.strip_edges()
		if text.is_empty():
			return fallback
		if text.is_valid_int():
			return text.to_int()
		if text.is_valid_float():
			var parsed: float = text.to_float()
			return int(parsed) if is_finite(parsed) else fallback
	return fallback


func safe_float_value(value: Variant, fallback: float = -1.0) -> float:
	if value is int or value is float:
		var numeric: float = float(value)
		return numeric if is_finite(numeric) else fallback
	if value is String:
		var text: String = value.strip_edges()
		if text.is_empty() or not text.is_valid_float():
			return fallback
		var parsed: float = text.to_float()
		return parsed if is_finite(parsed) else fallback
	return fallback


func safe_text_value(value: Variant, fallback: String = "") -> String:
	if value is String:
		return value.strip_edges()
	if value is StringName or value is int or value is float:
		return str(value).strip_edges()
	return fallback


func build_canonical_activity_event(event: Dictionary, task_index: int, event_type: String = "") -> Dictionary:
	var result := event.duplicate(true)
	var explicit_metadata: Variant = result.get("activity", {})
	var metadata: Dictionary = {}
	if explicit_metadata is Dictionary and not explicit_metadata.is_empty():
		metadata = explicit_metadata
	else:
		metadata = get_task_activity_metadata(task_index)
	var activity_id := safe_text_value(result.get("canonical_activity_id", result.get("activity_id", metadata.get("activity_id", ""))))
	if activity_id.is_empty():
		activity_id = safe_text_value(metadata.get("canonical_task_id", ""))
	var canonical_task_id := safe_text_value(result.get("canonical_task_id", metadata.get("canonical_task_id", activity_id)))
	var resolved_type := safe_text_value(event_type if not event_type.is_empty() else result.get("type", ""))
	var phase := _activity_phase(resolved_type)
	var map_id := safe_text_value(result.get("map_id", canonical_map_id()), canonical_map_id())
	var milestone_id := safe_text_value(result.get("canonical_milestone_id", "%s.complete" % canonical_task_id))
	var stable_event_id := safe_text_value(result.get("activity_event_id", ""))
	if stable_event_id.is_empty():
		stable_event_id = "cycle:%d:activity:%s:%s" % [learning_cycle_version, activity_id, phase]
	var started := _activity_started_duration(activity_id)
	var started_at := safe_text_value(result.get("started_at", started.get("started_at", "")))
	var completed_at := safe_text_value(result.get("completed_at", _utc_timestamp() if phase == "complete" else ""))
	var duration_seconds := safe_int_value(result.get("duration_seconds", -1), -1)
	if duration_seconds < 0 and phase == "complete" and started.has("started_unix"):
		var started_unix := safe_float_value(started.get("started_unix", -1.0), -1.0)
		if started_unix >= 0.0:
			duration_seconds = maxi(0, int(Time.get_unix_time_from_system() - started_unix))
	result["telemetry_contract_version"] = TELEMETRY_CONTRACT_VERSION
	result["quest_graph_version"] = QUEST_GRAPH_VERSION
	result["activity_event_id"] = stable_event_id
	result["canonical_activity_id"] = activity_id
	result["canonical_quest_id"] = safe_text_value(result.get("canonical_quest_id", "main"), "main")
	result["canonical_task_id"] = canonical_task_id
	result["canonical_milestone_id"] = milestone_id
	result["map_id"] = map_id
	result["difficulty"] = canonical_difficulty_for_map(map_id)
	result["started_at"] = started_at
	result["completed_at"] = completed_at
	if duration_seconds >= 0:
		result["duration_seconds"] = duration_seconds
	else:
		result["duration_seconds"] = null
	result["is_player_facing"] = bool(result.get("is_player_facing", true))
	return result


func _record_player_facing_completion(task_id: String) -> void:
	var normalized := task_id.strip_edges()
	if normalized.is_empty() or _completed_player_facing_tasks.has(normalized):
		return
	_completed_player_facing_tasks[normalized] = true
	total_quests_completed = _completed_player_facing_tasks.size()
	award_experience_once("quest:%s" % normalized, EXPERIENCE_REWARD_QUEST, "quest_completed")


func _reset_experience_progress() -> void:
	player_level = 1
	experience_points = 0
	experience_answer_sequence = 0
	experience_reward_event_ids.clear()
	experience_changed.emit({"type": "restore", "level": player_level, "experience": experience_points, "required": get_experience_required_for_next_level()})


func get_experience_required_for_next_level(level: int = -1) -> int:
	var effective_level := player_level if level < 1 else level
	return 100 + (maxi(1, effective_level) - 1) * 50


func next_experience_answer_event_id() -> String:
	experience_answer_sequence += 1
	return "answer:%d" % experience_answer_sequence


func record_quiz_answer_experience(is_correct: bool, event_id: String) -> Dictionary:
	if not is_correct:
		return {"awarded": false, "reason": "incorrect_answer"}
	return award_experience_once(event_id, EXPERIENCE_REWARD_CORRECT_ANSWER, "correct_answer")


func award_experience_once(event_id: String, amount: int, source: String) -> Dictionary:
	var normalized_event_id := event_id.strip_edges()
	if historical_replay_mode:
		return {"awarded": false, "reason": "historical_replay"}
	if normalized_event_id.is_empty() or amount <= 0:
		return {"awarded": false, "reason": "invalid_reward"}
	if experience_reward_event_ids.has(normalized_event_id):
		return {"awarded": false, "reason": "duplicate_event"}

	experience_reward_event_ids.append(normalized_event_id)
	while experience_reward_event_ids.size() > EXPERIENCE_REWARD_HISTORY_LIMIT:
		experience_reward_event_ids.pop_front()
	var previous_level := player_level
	var previous_experience := experience_points
	var remaining_experience := experience_points + amount
	var levels_gained: Array[int] = []
	while remaining_experience >= get_experience_required_for_next_level(player_level):
		remaining_experience -= get_experience_required_for_next_level(player_level)
		player_level += 1
		levels_gained.append(player_level)
	experience_points = remaining_experience
	var result := {
		"type": "reward",
		"awarded": true,
		"event_id": normalized_event_id,
		"amount": amount,
		"source": source,
		"previous_level": previous_level,
		"level": player_level,
		"levels_gained": levels_gained,
		"previous_experience": previous_experience,
		"experience": experience_points,
		"required": get_experience_required_for_next_level(),
	}
	experience_changed.emit(result)
	return result


func _restore_experience_progress(data: Dictionary) -> void:
	player_level = maxi(1, int(data.get("player_level", 1)))
	experience_points = maxi(0, int(data.get("experience_points", 0)))
	experience_answer_sequence = maxi(0, int(data.get("experience_answer_sequence", 0)))
	experience_reward_event_ids.clear()
	var raw_event_ids: Variant = data.get("experience_reward_event_ids", [])
	if raw_event_ids is Array:
		for raw_event_id in raw_event_ids:
			var event_id := String(raw_event_id).strip_edges()
			if not event_id.is_empty() and not experience_reward_event_ids.has(event_id):
				experience_reward_event_ids.append(event_id)
				if event_id.begins_with("answer:"):
					var saved_sequence := event_id.trim_prefix("answer:")
					if saved_sequence.is_valid_int():
						experience_answer_sequence = maxi(experience_answer_sequence, saved_sequence.to_int())
	while experience_reward_event_ids.size() > EXPERIENCE_REWARD_HISTORY_LIMIT:
		experience_reward_event_ids.pop_front()
	while experience_points >= get_experience_required_for_next_level(player_level):
		experience_points -= get_experience_required_for_next_level(player_level)
		player_level += 1
	experience_changed.emit({"type": "restore", "level": player_level, "experience": experience_points, "required": get_experience_required_for_next_level()})


func emit_tutorial_activity_started() -> bool:
	if _tutorial_activity_started or not is_tutorial_active():
		return false
	var tutorial_metadata := _get_tutorial_activity_metadata()
	if tutorial_metadata.is_empty():
		return false
	_tutorial_activity_started = true
	_activity_started_at["tutorial"] = {
		"started_at": _utc_timestamp(),
		"started_unix": Time.get_unix_time_from_system(),
	}
	var start_event := build_canonical_activity_event({
		"type": "task_trigger",
		"key": "tutorial:start",
		"previous_index": -1,
		"current_index": 0,
		"activity": tutorial_metadata,
	}, 0, "task_trigger")
	canonical_activity_boundary.emit(start_event)
	return true


func is_tutorial_active() -> bool:
	return current_task_index == 0 and not _tutorial_activity_completed


func complete_tutorial_activity() -> bool:
	if not is_tutorial_active():
		return false
	var tutorial_metadata := _get_tutorial_activity_metadata()
	if tutorial_metadata.is_empty():
		return false
	_tutorial_activity_completed = true
	_record_player_facing_completion("tutorial")
	current_quest = String(tasks[0].get("quest_text", ""))
	quest_changed.emit(current_quest)
	var completion_event := build_canonical_activity_event({
		"type": "task_completed",
		"key": "tutorial:complete",
		"title": "Task 1 Complete",
		"description": "Tutorial complete. Go to the Teacher's House.",
		"previous_index": 0,
		"current_index": 0,
		"activity": tutorial_metadata,
	}, 0, "task_completed")
	canonical_activity_boundary.emit(completion_event)
	_notify_progress(completion_event)
	emit_current_task_activity_started()
	return true


func emit_current_task_activity_started() -> bool:
	var metadata := get_task_activity_metadata(current_task_index)
	var activity_id := String(metadata.get("activity_id", ""))
	if activity_id.is_empty() or _started_task_activity_ids.has(activity_id):
		return false
	_started_task_activity_ids[activity_id] = true
	_activity_started_at[activity_id] = {
		"started_at": _utc_timestamp(),
		"started_unix": Time.get_unix_time_from_system(),
	}
	var start_event := build_canonical_activity_event({
		"type": "task_trigger",
		"key": "task:%s:start" % activity_id,
		"previous_index": current_task_index,
		"current_index": current_task_index,
		"activity": metadata,
	}, current_task_index, "task_trigger")
	canonical_activity_boundary.emit(start_event)
	return true


func _start_current_task_activity_after_transition(previous_index: int) -> void:
	# Telemetry is best-effort and never controls quest progression. Each task ID
	# is guarded by _started_task_activity_ids, so repeated scene entry is safe.
	if current_task_index == previous_index or current_task_index < 0 or current_task_index >= tasks.size():
		return
	emit_current_task_activity_started()


func _get_tutorial_activity_metadata() -> Dictionary:
	if tasks.is_empty() or not (tasks[0] is Dictionary):
		return {}
	var metadata: Variant = tasks[0].get("tutorial_activity", {})
	if not (metadata is Dictionary):
		return {}
	var activity_id := String(metadata.get("activity_id", "")).strip_edges()
	var activity_label := String(metadata.get("activity_label", "")).strip_edges()
	if activity_id.is_empty() or activity_label.is_empty():
		return {}
	return {
		"activity_id": activity_id,
		"activity_label": activity_label,
	}


func is_valid_six_digit_id(value: String) -> bool:
	if value.length() != 6:
		return false
	for character in value:
		var codepoint := character.unicode_at(0)
		if codepoint < 48 or codepoint > 57:
			return false
	return true


func sanitize_six_digit_id(value: String) -> String:
	var digits := ""
	for character in value:
		var codepoint := character.unicode_at(0)
		if codepoint >= 48 and codepoint <= 57:
			digits += character
			if digits.length() == 6:
				break
	return digits


func is_valid_existing_student_id(value: String) -> bool:
	return is_valid_six_digit_id(value) or is_valid_new_student_id(value)


func establish_verified_player_session(student_code: String, parent_code: String) -> bool:
	var normalized_student_id := sanitize_student_id(student_code.strip_edges())
	var normalized_parent_id := sanitize_six_digit_id(parent_code.strip_edges())
	if not is_valid_existing_student_id(normalized_student_id) or not is_valid_six_digit_id(normalized_parent_id):
		return false
	student_id = normalized_student_id
	parent_id = normalized_parent_id
	_verified_player_session_student_id = normalized_student_id
	_verified_player_session_parent_id = normalized_parent_id
	return true


func has_verified_player_session() -> bool:
	return is_valid_existing_student_id(_verified_player_session_student_id) \
			and is_valid_six_digit_id(_verified_player_session_parent_id) \
			and student_id.strip_edges() == _verified_player_session_student_id \
			and parent_id.strip_edges() == _verified_player_session_parent_id


func clear_verified_player_session() -> void:
	_verified_player_session_student_id = ""
	_verified_player_session_parent_id = ""
	student_id = ""
	parent_id = ""


func is_valid_new_student_id(value: String) -> bool:
	if value.length() != 8:
		return false
	for character in value:
		var codepoint := character.unicode_at(0)
		if codepoint < 48 or codepoint > 57:
			return false
	return true


func sanitize_student_id(value: String) -> String:
	var digits := ""
	for character in value:
		var codepoint := character.unicode_at(0)
		if codepoint >= 48 and codepoint <= 57:
			digits += character
			if digits.length() == 8:
				break
	return digits


func begin_new_game_registration() -> void:
	_new_game_registration = {
		"gender": "",
		"student_id": "",
		"parent_id": "",
		"student_name": "",
		"grade": "",
		"section": "",
		"learning_cycle": {}
	}


func get_new_game_registration() -> Dictionary:
	return _new_game_registration.duplicate(true)


func update_new_game_registration(values: Dictionary) -> void:
	for key in ["gender", "student_id", "parent_id", "student_name", "grade", "section", "learning_cycle"]:
		if values.has(key):
			_new_game_registration[key] = values[key]


func clear_new_game_registration() -> void:
	_new_game_registration.clear()


func is_valid_new_game_registration(values: Dictionary) -> bool:
	var gender_value := String(values.get("gender", "")).to_lower()
	var grade_value := String(values.get("grade", ""))
	return (
		gender_value in ["male", "female"]
		and is_valid_existing_student_id(String(values.get("student_id", "")))
		and is_valid_six_digit_id(String(values.get("parent_id", "")))
		and not String(values.get("student_name", "")).strip_edges().is_empty()
		and grade_value in VALID_REGISTRATION_GRADES
	)


func start_new_game(profile: Dictionary, emit_progression_session_reset: bool = true) -> void:
	clear_load_game_browse_context()
	# A New Game is a new per-Student progression session. Never let the
	# previous profile's answer/progress counters leak into this profile's save
	# or remote progress projection.
	score = 0
	correct_answers = 0
	incorrect_answers = 0
	total_questions = 0
	progress_percentage = 0
	lesson_progress = 0
	total_play_time = 0
	_total_play_time_fraction = 0.0
	difficulty_level = "Unknown"
	_reset_experience_progress()
	player_name = String(profile.get("player_name", "")).strip_edges()
	gender = String(profile.get("gender", "male")).to_lower()
	grade_level = String(profile.get("grade_level", "")).strip_edges()
	student_id = String(profile.get("student_id", ""))
	parent_id = String(profile.get("parent_id", ""))
	historical_replay_mode = false
	replay_origin_learning_cycle_version = -1
	set_learning_cycle(profile.get("learning_cycle", {}))

	current_quest = TUTORIAL_QUEST
	current_lives = max_lives
	current_scene_path = START_SCENE_PATH
	player_position = get_scene_fallback_spawn(START_SCENE_PATH)
	city_of_knowledge_unlocked = false
	city_first_arrival_seen = false
	city_school_stage_complete = false
	city_next_path_unlocked = false
	current_task_index = 0
	_quest_start_checkpoint.clear()
	_reset_oakleaf_progression()
	_reset_world_progression()
	_tutorial_activity_started = false
	_tutorial_activity_completed = false
	_started_task_activity_ids.clear()
	_activity_started_at.clear()
	_completed_player_facing_tasks.clear()
	clear_pending_academic_events()
	total_quests_completed = 0
	_pending_scene_spawn.clear()
	_return_context.clear()
	encounter_context.clear()
	_clear_battle_state()
	_clear_resume_state()
	clear_question_repetition_state()
	set_mode(GameMode.EXPLORATION)

	lives_changed.emit(current_lives, max_lives)
	quest_changed.emit(current_quest)
	if emit_progression_session_reset:
		progression_session_reset.emit("new_game")


func set_learning_cycle(descriptor: Variant) -> bool:
	if not (descriptor is Dictionary):
		return false
	var raw_version: Variant = descriptor.get("version", 0)
	var normalized_version: Variant = _normalize_learning_cycle_version(raw_version)
	if normalized_version == null:
		return false
	learning_cycle_version = int(normalized_version)
	var raw_started_at: Variant = descriptor.get("started_at", "")
	learning_cycle_started_at = raw_started_at.strip_edges() if raw_started_at is String else ""
	_ensure_question_repetition_context()
	return true


func _question_repetition_context_key() -> String:
	return "%s|%d" % [student_id.strip_edges(), learning_cycle_version]


func _ensure_question_repetition_context() -> void:
	var context_key := _question_repetition_context_key()
	if _question_repetition_cycle_key == context_key:
		return
	_question_repetition_cycle_key = context_key
	_correct_question_identities.clear()
	_attempted_question_identities_by_encounter.clear()


func clear_question_repetition_state() -> void:
	_question_repetition_cycle_key = _question_repetition_context_key()
	_correct_question_identities.clear()
	_attempted_question_identities_by_encounter.clear()


func question_repetition_identity(question: Dictionary) -> String:
	var normalized_grade := str(question.get("grade", question.get("grade_level", ""))).strip_edges().to_lower()
	var normalized_difficulty := str(question.get("difficulty", "")).strip_edges().to_lower()
	var normalized_question_set := str(question.get("question_set_id", "")).strip_edges()
	var scope_identity := "%s|%s|%s" % [normalized_grade, normalized_difficulty, normalized_question_set]
	var canonical_id: Variant = question.get("question_id", null)
	if canonical_id is int and canonical_id > 0:
		return "id:%d" % int(canonical_id)
	if canonical_id is float and canonical_id > 0.0 and canonical_id == floor(canonical_id):
		return "id:%d" % int(canonical_id)
	if canonical_id is String and canonical_id.strip_edges().is_valid_int() and canonical_id.to_int() > 0:
		return "id:%d" % canonical_id.to_int()
	var stable_id := str(question.get("id", "")).strip_edges()
	if not stable_id.is_empty() and not stable_id.begins_with("question:"):
		return "id:%s" % stable_id
	var choices: Array = question.get("choices", question.get("options", []))
	var normalized_choices: Array[String] = []
	for choice in choices:
		normalized_choices.append(str(choice).strip_edges().to_lower())
	var normalized_text := str(question.get("question", question.get("text", ""))).strip_edges().to_lower()
	var normalized_correct := str(question.get("correct", question.get("correct_answer", ""))).strip_edges().to_lower()
	return "fingerprint:%s" % ("%s|%s|%s|%s" % [scope_identity, normalized_text, "|".join(normalized_choices), normalized_correct]).sha256_text()


func _question_attempt_scope_key() -> String:
	var encounter_id := str(encounter_context.get("encounter_id", "")).strip_edges()
	if encounter_id.is_empty():
		return "no-encounter"
	var retry_count := maxi(0, int(encounter_context.get("retry_count", 0)))
	return "%s|retry:%d" % [encounter_id, retry_count]


func is_question_repetition_excluded(question: Dictionary) -> bool:
	_ensure_question_repetition_context()
	var identity := question_repetition_identity(question)
	if identity.is_empty():
		return false
	if _correct_question_identities.has(identity):
		return true
	var attempted: Array = _attempted_question_identities_by_encounter.get(_question_attempt_scope_key(), [])
	return attempted.has(identity)


func record_question_attempt(question: Dictionary, is_correct: bool) -> void:
	_ensure_question_repetition_context()
	var identity := question_repetition_identity(question)
	if identity.is_empty():
		return
	var encounter_key := _question_attempt_scope_key()
	var attempted: Array = Array(_attempted_question_identities_by_encounter.get(encounter_key, []))
	if not attempted.has(identity):
		attempted.append(identity)
	_attempted_question_identities_by_encounter[encounter_key] = attempted
	if is_correct:
		_correct_question_identities[identity] = true


func get_question_repetition_state() -> Dictionary:
	_ensure_question_repetition_context()
	return {
		"cycle_key": _question_repetition_cycle_key,
		"correct_question_identities": _correct_question_identities.keys(),
		"attempted_question_identities_by_encounter": _attempted_question_identities_by_encounter.duplicate(true),
	}


func restore_question_repetition_state(value: Variant) -> void:
	clear_question_repetition_state()
	if not (value is Dictionary):
		return
	if str(value.get("cycle_key", "")) != _question_repetition_cycle_key:
		return
	var raw_correct: Variant = value.get("correct_question_identities", [])
	if raw_correct is Array:
		for identity in raw_correct:
			var normalized := str(identity).strip_edges()
			if not normalized.is_empty():
				_correct_question_identities[normalized] = true
	var raw_attempted: Variant = value.get("attempted_question_identities_by_encounter", {})
	if raw_attempted is Dictionary:
		for raw_key in raw_attempted.keys():
			var encounter_key := str(raw_key).strip_edges()
			if encounter_key.is_empty():
				continue
			var identities: Array[String] = []
			var raw_identities: Variant = raw_attempted.get(raw_key, [])
			if raw_identities is Array:
				for identity in raw_identities:
					var normalized := str(identity).strip_edges()
					if not normalized.is_empty() and not identities.has(normalized):
						identities.append(normalized)
			_attempted_question_identities_by_encounter[encounter_key] = identities


func _normalize_learning_cycle_version(raw_version: Variant) -> Variant:
	if raw_version is int:
		if raw_version < 0:
			return null
		return raw_version
	if raw_version is float:
		if raw_version < 0.0 or not is_equal_approx(raw_version, round(raw_version)):
			return null
		return int(raw_version)
	if raw_version is String:
		var version_text: String = String(raw_version).strip_edges()
		if version_text.is_empty() or not version_text.is_valid_int():
			return null
		var parsed_version: int = version_text.to_int()
		if parsed_version < 0:
			return null
		return parsed_version
	return null


func get_learning_cycle_descriptor() -> Dictionary:
	return {
		"version": learning_cycle_version,
		"started_at": learning_cycle_started_at,
	}


func configure_playtime_allowance(response_body: Dictionary, reset_warning_state: bool = false) -> void:
	if response_body.is_empty():
		playtime_authorized = false
		playtime_countdown_active = false
		playtime_remaining_minutes = 0
		playtime_remaining_seconds = 0.0
		playtime_limit_minutes = DEFAULT_PLAYTIME_LIMIT_MINUTES
		_playtime_limit_triggered = false
		_playtime_warning_notified.clear()
		return

	var daily_limit := safe_int_value(response_body.get("daily_limit_minutes", DEFAULT_PLAYTIME_LIMIT_MINUTES), DEFAULT_PLAYTIME_LIMIT_MINUTES)
	if daily_limit <= 0:
		daily_limit = DEFAULT_PLAYTIME_LIMIT_MINUTES

	var remaining_minutes := safe_int_value(response_body.get("remaining_minutes", daily_limit), daily_limit)
	var response_remaining_seconds := safe_float_value(response_body.get("remaining_seconds", remaining_minutes * 60), float(remaining_minutes * 60))
	var api_authorized := bool(response_body.get("can_play", true))
	if response_body.has("should_block"):
		api_authorized = api_authorized and not bool(response_body.get("should_block", false))

	var previous_remaining_seconds := playtime_remaining_seconds
	if reset_warning_state:
		_playtime_warning_notified.clear()
		_playtime_limit_triggered = false
		previous_remaining_seconds = response_remaining_seconds

	playtime_limit_minutes = max(0, daily_limit)
	playtime_remaining_seconds = maxf(0.0, response_remaining_seconds)
	playtime_remaining_minutes = int(ceil(playtime_remaining_seconds / 60.0))
	playtime_authorized = api_authorized
	playtime_countdown_active = api_authorized and playtime_limit_minutes > 0 and playtime_remaining_seconds > 0.0
	_emit_crossed_playtime_warnings(previous_remaining_seconds, playtime_remaining_seconds)

	if playtime_remaining_seconds <= 0.0:
		playtime_countdown_active = false
		playtime_authorized = false
		playtime_remaining_minutes = 0
		playtime_remaining_seconds = 0.0
		_emit_time_limit_reached_once()

func consume_playtime_clock(delta: float) -> void:
	if not playtime_countdown_active:
		return
	if delta <= 0.0:
		return
	if playtime_remaining_seconds <= 0.0:
		playtime_countdown_active = false
		playtime_authorized = false
		playtime_remaining_minutes = 0
		playtime_remaining_seconds = 0.0
		_emit_time_limit_reached_once()
		return

	var previous_remaining_seconds := playtime_remaining_seconds
	# Count only the portion of this frame that was covered by the active playtime
	# lease. This keeps cumulative saved playtime truthful when the limit expires
	# partway through a frame.
	_accumulate_total_play_time(minf(delta, playtime_remaining_seconds))
	playtime_remaining_seconds = maxf(0.0, playtime_remaining_seconds - delta)
	_emit_crossed_playtime_warnings(previous_remaining_seconds, playtime_remaining_seconds)
	if playtime_remaining_seconds <= 0.0:
		playtime_remaining_seconds = 0.0
		playtime_remaining_minutes = 0
		playtime_authorized = false
		playtime_countdown_active = false
		_emit_time_limit_reached_once()
		return

	playtime_remaining_minutes = int(ceil(playtime_remaining_seconds / 60.0))


func _accumulate_total_play_time(elapsed_seconds: float) -> void:
	if elapsed_seconds <= 0.0:
		return
	_total_play_time_fraction += elapsed_seconds
	var whole_seconds := int(floor(_total_play_time_fraction))
	if whole_seconds <= 0:
		return
	total_play_time += whole_seconds
	_total_play_time_fraction -= float(whole_seconds)

func get_playtime_remaining_seconds() -> float:
	return playtime_remaining_seconds


func _emit_crossed_playtime_warnings(previous_seconds: float, current_seconds: float) -> void:
	if previous_seconds <= 0.0 or current_seconds >= previous_seconds:
		return
	for warning_minutes in PLAYTIME_WARNING_MINUTES:
		var threshold_seconds := float(warning_minutes * 60)
		if previous_seconds > threshold_seconds and current_seconds <= threshold_seconds and not _playtime_warning_notified.has(warning_minutes):
			_playtime_warning_notified[warning_minutes] = true
			playtime_warning.emit(warning_minutes)


func _emit_time_limit_reached_once() -> void:
	if _playtime_limit_triggered:
		return
	_playtime_limit_triggered = true
	time_limit_reached.emit()

func has_existing_game_profile_for_student_id(student_id: String) -> bool:
	var normalized_id := String(student_id)
	if not is_valid_existing_student_id(normalized_id):
		return false

	var directory := DirAccess.open(ProjectSettings.globalize_path(get_save_directory()))
	if directory == null:
		return false

	directory.list_dir_begin()
	var file_name := directory.get_next()
	while not file_name.is_empty():
		if not directory.current_is_dir() and file_name.ends_with(".json"):
			var save_path := get_save_directory() + "/" + file_name
			var save_data := _read_save_file(save_path)
			if not save_data.is_empty():
				var saved_student_id := String(save_data.get("student_id", ""))
				if saved_student_id == normalized_id:
					directory.list_dir_end()
					return true
		file_name = directory.get_next()
	directory.list_dir_end()
	return false

func finalize_new_game_registration(server_authorized: bool = false) -> bool:
	var values := get_new_game_registration()
	if not is_valid_new_game_registration(values):
		return false
	# New Game normally protects a device-local profile. The canonical New Game
	# controller may override that guard only after the backend has explicitly
	# authorized this Student/Parent pair and issued the playtime decision.
	if not server_authorized and has_existing_game_profile_for_student_id(String(values.get("student_id", ""))):
		return false

	start_new_game({
		"player_name": String(values.get("student_name", "")).strip_edges(),
		"gender": String(values.get("gender", "")).to_lower(),
		"student_id": String(values.get("student_id", "")),
		"parent_id": String(values.get("parent_id", "")),
		"grade_level": String(values.get("grade", "")),
		"learning_cycle": values.get("learning_cycle", {})
	}, false)
	clear_new_game_registration()
	return true


func handle_scene_entered(scene_path: String) -> void:
	current_scene_path = _normalize_scene_path(scene_path)
	var previous_scene_task_index := current_task_index
	if current_scene_path == "res://scenes/city_of_knowledge.tscn":
		if return_to_city_stage >= 2 and current_task_index == RETURN_CITY_TASK_INDEX:
			current_task_index = FINAL_SCHOOL_TASK_INDEX
			current_quest = get_current_quest_text()
			quest_changed.emit(current_quest)
			save_checkpoint()
			_start_current_task_activity_after_transition(previous_scene_task_index)
		elif city_school_stage_complete and current_task_index == CITY_NEXT_PATH_TASK_INDEX:
			current_task_index = DEEP_FOREST_BANDIT_TASK_INDEX
			current_quest = get_current_quest_text()
			quest_changed.emit(current_quest)
			save_checkpoint()
			_start_current_task_activity_after_transition(previous_scene_task_index)
		else:
			mark_city_first_arrival()
	elif current_scene_path == "res://interiors/school.tscn":
		if current_task_index == CITY_SCHOOL_TASK_INDEX and city_first_arrival_seen and not city_school_stage_complete:
			current_task_index = CITY_SCHOOL_TEACHER_TASK_INDEX
			current_quest = get_current_quest_text()
			quest_changed.emit(current_quest)
			save_checkpoint()
			_start_current_task_activity_after_transition(previous_scene_task_index)
		elif current_task_index == FINAL_SCHOOL_TASK_INDEX and return_to_city_stage >= 2:
			current_task_index = FINAL_TEACHER_TASK_INDEX
			current_quest = get_current_quest_text()
			quest_changed.emit(current_quest)
			save_checkpoint()
			_start_current_task_activity_after_transition(previous_scene_task_index)
	elif current_scene_path == "res://scenes/2nd Village/Pinehill Village.tscn" \
			and pinehill_unlocked and current_task_index == PINEHILL_ARRIVAL_TASK_INDEX:
		current_task_index = PINEHILL_OLD_MAN_TASK_INDEX
		current_quest = get_current_quest_text()
		quest_changed.emit(current_quest)
		save_checkpoint()
		_start_current_task_activity_after_transition(previous_scene_task_index)
func get_player_scene_path() -> String:
	return PLAYER_SCENES.get(gender, PLAYER_SCENES["male"])

func capture_runtime(scene_path: String, position: Vector2) -> void:
	current_scene_path = _normalize_scene_path(scene_path)
	player_position = position


func begin_battle(enemy: Node) -> void:
	if enemy == null or not is_instance_valid(enemy):
		return

	battle_active = true
	_current_battle_enemy = enemy
	current_battle_enemy_path = enemy.get_path()
	if get_mode() != GameMode.BATTLE:
		push_mode(GameMode.BATTLE)
	battle_started.emit(enemy)
	battle_enemy_changed.emit(enemy)


func begin_encounter(options: Dictionary = {}) -> Dictionary:
	var encounter_id := String(options.get("encounter_id", "")).strip_edges()
	if encounter_id.is_empty():
		encounter_id = "encounter:%d" % current_task_index
	var preserved_retry_count := 0
	if String(encounter_context.get("encounter_id", "")) == encounter_id \
			and int(encounter_context.get("quest_checkpoint", -1)) == current_task_index:
		preserved_retry_count = maxi(0, int(encounter_context.get("retry_count", 0)))
	var requested_question_scope: Variant = options.get("question_scope", encounter_context.get("question_scope", {}))
	var source_scene_path := _normalize_scene_path(String(options.get("source_scene_path", current_scene_path)))
	var source_position := player_position
	var requested_position: Variant = options.get("source_position", source_position)
	if requested_position is Vector2:
		source_position = requested_position
	elif requested_position is Dictionary:
		source_position = _dictionary_to_vector2(requested_position)

	encounter_context = {
		"encounter_id": encounter_id,
		"source_scene_path": source_scene_path,
		"source_position": _vector2_to_dictionary(source_position),
		"quest_checkpoint": clampi(int(options.get("quest_checkpoint", current_task_index)), 0, tasks.size()),
		"retry_count": maxi(0, int(options.get("retry_count", preserved_retry_count))),
		"escape_allowed": bool(options.get("escape_allowed", false)),
		"question_scope": _normalize_question_scope(requested_question_scope, source_scene_path),
	}
	battle_active = true
	if get_mode() != GameMode.BATTLE:
		push_mode(GameMode.BATTLE)
	encounter_lifecycle_changed.emit(encounter_context.duplicate(true))
	return encounter_context.duplicate(true)


func get_active_encounter_context() -> Dictionary:
	return encounter_context.duplicate(true)


func get_encounter_question_scope() -> Dictionary:
	if encounter_context.is_empty():
		return _normalize_question_scope({}, current_scene_path)
	return _normalize_question_scope(
		encounter_context.get("question_scope", {}),
		String(encounter_context.get("source_scene_path", current_scene_path))
	)


func record_encounter_loss() -> Dictionary:
	if encounter_context.is_empty():
		return {"retry_count": 0, "game_over": false, "action": "none"}

	var retry_count := int(encounter_context.get("retry_count", 0)) + 1
	encounter_context["retry_count"] = retry_count
	_clear_battle_state()
	if get_mode() == GameMode.BATTLE:
		pop_mode()

	# Retry bookkeeping cannot keep a zero-life player in a retryable encounter.
	# Battle UI owns the per-question heart loss; once those lives are exhausted,
	# return to the saved checkpoint flow immediately instead of leaving the
	# restored world with no Game Over presentation.
	if retry_count < MAX_ENCOUNTER_LOSSES and current_lives > 0:
		_restore_encounter_return_position()
		var retry_result := {
			"retry_count": retry_count,
			"game_over": false,
			"action": "retry",
			"context": encounter_context.duplicate(true),
		}
		encounter_lifecycle_changed.emit(encounter_context.duplicate(true))
		battle_ended.emit()
		return retry_result

	var game_over_context := encounter_context.duplicate(true)
	current_task_index = clampi(int(encounter_context.get("quest_checkpoint", current_task_index)), 0, tasks.size())
	encounter_context.clear()
	quest_changed.emit(current_quest)
	battle_ended.emit()
	encounter_game_over.emit(game_over_context)
	game_over.emit()
	return {
		"retry_count": retry_count,
		"game_over": true,
		"action": "game_over",
		"context": game_over_context,
	}


func is_escape_allowed_encounter_id(encounter_id: String) -> bool:
	var normalized_id := encounter_id.strip_edges().to_lower()
	return normalized_id in OAKLEAF_BANDIT_IDS \
			or normalized_id in DEEP_FOREST_BANDIT_IDS \
			or normalized_id in PINEHILL_BANDIT_IDS


func can_escape_current_encounter() -> bool:
	if not battle_active or encounter_context.is_empty():
		return false
	var encounter_id := String(encounter_context.get("encounter_id", ""))
	return is_escape_allowed_encounter_id(encounter_id) and bool(encounter_context.get("escape_allowed", false))


func record_encounter_escape() -> Dictionary:
	if not can_escape_current_encounter():
		return {"success": false, "action": "blocked", "context": encounter_context.duplicate(true)}

	var escaped_context := encounter_context.duplicate(true)
	_clear_battle_state()
	if get_mode() == GameMode.BATTLE:
		pop_mode()
	_restore_encounter_return_position()
	# Preserve the encounter checkpoint and loss count for a later re-entry. Escaping
	# never advances a quest, restores lives, grants a reward, or records a defeat.
	encounter_lifecycle_changed.emit(encounter_context.duplicate(true))
	battle_ended.emit()
	return {
		"success": true,
		"action": "escaped",
		"context": escaped_context,
		"retry_count": int(escaped_context.get("retry_count", 0)),
	}


func record_encounter_victory() -> Dictionary:
	if encounter_context.is_empty():
		return {"success": true, "action": "none"}
	var completed_context := encounter_context.duplicate(true)
	# Persist the exact world return point captured when the encounter began.
	# Victory autosaves happen below, after the context is cleared, so copy the
	# source state first instead of allowing a stale runtime position into Save.
	current_scene_path = _normalize_scene_path(String(completed_context.get("source_scene_path", current_scene_path)))
	player_position = _dictionary_to_vector2(completed_context.get("source_position", _vector2_to_dictionary(player_position)))
	encounter_context.clear()
	_clear_battle_state()
	if get_mode() == GameMode.BATTLE:
		pop_mode()
	battle_ended.emit()
	encounter_lifecycle_changed.emit({})
	var oakleaf_result := _record_oakleaf_encounter_victory(
		String(completed_context.get("encounter_id", "")),
		true
	)
	var progression_result := record_progression_encounter_victory(
		String(completed_context.get("encounter_id", "")),
		true
	)
	return {
		"success": true,
		"action": "victory",
		"context": completed_context,
		"oakleaf": oakleaf_result,
		"progression": progression_result,
	}


func end_battle() -> void:
	if not battle_active and current_battle_enemy_path.is_empty():
		_clear_battle_state()
		if get_mode() == GameMode.BATTLE:
			pop_mode()
		return

	_clear_battle_state()
	if get_mode() == GameMode.BATTLE:
		pop_mode()
	battle_ended.emit()


func is_battle_active() -> bool:
	return battle_active and get_current_battle_enemy() != null


func get_current_battle_enemy() -> Node:
	if _current_battle_enemy != null and is_instance_valid(_current_battle_enemy):
		return _current_battle_enemy

	if current_battle_enemy_path.is_empty():
		return null

	var enemy: Node = get_node_or_null(current_battle_enemy_path)
	if enemy == null:
		_clear_battle_state()
		return null

	_current_battle_enemy = enemy
	return enemy


func save_game() -> String:
	# Compatibility entry point for callers that mean an explicit player Save.
	return save_manual_game()


func save_manual_game() -> String:
	var owner_id := _get_current_save_owner_id()
	if owner_id.is_empty():
		push_warning("Manual save skipped because no valid Student identity is active.")
		return ""
	_ensure_save_directory()

	var sequence := _get_last_manual_save_sequence(owner_id) + 1
	var save_path := _get_manual_save_path(owner_id, sequence)
	while FileAccess.file_exists(save_path):
		sequence += 1
		save_path = _get_manual_save_path(owner_id, sequence)

	_ensure_quest_start_checkpoint()
	var data := build_save_data()
	data["save_kind"] = "manual"
	data["manual_save_sequence"] = sequence
	data["commit_trigger"] = "manual_save"
	var save_commit_id := _generate_save_commit_id()
	if save_commit_id.is_empty():
		push_error("Unable to generate a secure identifier for the manual save.")
		return ""
	data["save_commit_id"] = save_commit_id
	var temporary_path := _get_manual_save_temporary_path(owner_id, sequence)
	if not _write_verified_save_temporary(temporary_path, data):
		push_error("Unable to write and verify the manual save.")
		return ""
	var promote_error := DirAccess.rename_absolute(
		ProjectSettings.globalize_path(temporary_path),
		ProjectSettings.globalize_path(save_path)
	)
	if promote_error != OK:
		_remove_save_temporary(temporary_path)
		push_error("Unable to promote the verified manual save.")
		return ""

	var saved_data := _read_save_file(save_path)
	if not _is_manual_save_owned_by_current_student(saved_data):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(save_path))
		push_error("The promoted manual save failed its ownership verification.")
		return ""

	var checkpoint_data := saved_data.duplicate(true)
	checkpoint_data["save_kind"] = "checkpoint"
	checkpoint_data["last_manual_save_sequence"] = sequence
	checkpoint_data.erase("manual_save_sequence")
	var checkpoint_path := _write_checkpoint_data(owner_id, checkpoint_data)
	if checkpoint_path.is_empty():
		push_warning("Manual save succeeded, but the hidden checkpoint could not be refreshed.")

	saved_data["save_path"] = save_path
	save_created.emit(saved_data)
	return save_path


func save_checkpoint() -> String:
	var owner_id := _get_current_save_owner_id()
	if owner_id.is_empty():
		push_warning("Checkpoint skipped because no valid Student identity is active.")
		return ""
	_ensure_save_directory()
	_ensure_quest_start_checkpoint()
	var data := build_save_data()
	data["save_kind"] = "checkpoint"
	data["last_manual_save_sequence"] = _get_last_manual_save_sequence(owner_id)
	var save_path := _write_checkpoint_data(owner_id, data)
	if save_path.is_empty():
		return ""
	data["save_path"] = save_path
	save_created.emit(data)
	return save_path


func save_daily_time_limit_game() -> String:
	var owner_id := _get_current_save_owner_id()
	if owner_id.is_empty():
		push_warning("Daily time-limit save skipped because no valid Student identity is active.")
		return ""
	_ensure_save_directory()
	var data := build_save_data()
	var date_key := String(data.get("save_date", ""))
	data["save_kind"] = "daily_time_limit"
	data["commit_trigger"] = "daily_time_limit"
	var save_commit_id := _generate_save_commit_id()
	if save_commit_id.is_empty():
		push_error("Unable to generate a secure identifier for the daily time-limit save.")
		return ""
	data["save_commit_id"] = save_commit_id
	data["forced_save_date"] = date_key
	data["manual_save_sequence"] = 0
	var save_path := _get_daily_time_limit_save_path(owner_id)
	if not _write_owned_visible_save_atomically(save_path, data, "daily_time_limit"):
		push_error("Unable to write and verify the daily time-limit recovery save.")
		return ""
	data["save_path"] = save_path
	save_created.emit(data)
	return save_path


func stage_pending_academic_result(payload: Dictionary) -> bool:
	if historical_replay_mode:
		return false
	var event_id := String(payload.get("result_event_id", "")).strip_edges()
	if not is_valid_existing_student_id(student_id) or not is_valid_six_digit_id(parent_id) \
			or event_id.is_empty() or String(payload.get("student_id", "")).strip_edges() != student_id.strip_edges() \
			or String(payload.get("parent_id", "")).strip_edges() != parent_id.strip_edges():
		return false
	for event in _pending_academic_results:
		if String(event.get("result_event_id", "")) == event_id:
			return true
	_pending_academic_results.append(payload.duplicate(true))
	save_checkpoint()
	return true


func stage_pending_academic_activity(payload: Dictionary, endpoint: String = "/api/game/activity") -> bool:
	if historical_replay_mode:
		return false
	var event_key := String(payload.get("event_key", payload.get("activity_event_id", ""))).strip_edges()
	if not is_valid_existing_student_id(student_id) or not is_valid_six_digit_id(parent_id) or event_key.is_empty():
		return false
	for event in _pending_academic_activities:
		if String(event.get("event_key", "")) == event_key:
			return true
	_pending_academic_activities.append({
		"event_key": event_key,
		"path": endpoint,
		"student_id": student_id,
		"parent_id": parent_id,
		"learning_cycle_version": learning_cycle_version,
		"payload": payload.duplicate(true),
	})
	save_checkpoint()
	return true


func get_pending_academic_event_count() -> int:
	return _pending_academic_results.size() + _pending_academic_activities.size()


func get_pending_academic_events() -> Dictionary:
	return {
		"results": _pending_academic_results.duplicate(true),
		"activities": _pending_academic_activities.duplicate(true),
	}


func clear_pending_academic_events() -> void:
	_pending_academic_results.clear()
	_pending_academic_activities.clear()


func mark_academic_commit_enqueued(save_data: Dictionary) -> void:
	var results: Variant = save_data.get("pending_academic_results", [])
	var activities: Variant = save_data.get("pending_academic_activities", [])
	var result_ids: Dictionary = {}
	var activity_keys: Dictionary = {}
	if results is Array:
		for result: Variant in results:
			if result is Dictionary:
				result_ids[String(result.get("result_event_id", ""))] = true
	if activities is Array:
		for activity: Variant in activities:
			if activity is Dictionary:
				activity_keys[String(activity.get("event_key", ""))] = true
		_remove_committed_events_from_pending_buffers(result_ids, activity_keys)
		_strip_committed_events_from_owned_saves(result_ids, activity_keys)


func _remove_committed_events_from_pending_buffers(result_ids: Dictionary, activity_keys: Dictionary) -> void:
	var kept_results: Array[Dictionary] = []
	for event in _pending_academic_results:
		if not result_ids.has(String(event.get("result_event_id", ""))):
			kept_results.append(event)
	_pending_academic_results = kept_results
	var kept_activities: Array[Dictionary] = []
	for event in _pending_academic_activities:
		if not activity_keys.has(String(event.get("event_key", ""))):
			kept_activities.append(event)
	_pending_academic_activities = kept_activities


func _strip_committed_events_from_owned_saves(result_ids: Dictionary, activity_keys: Dictionary) -> void:
	if result_ids.is_empty() and activity_keys.is_empty():
		return
	var directory := DirAccess.open(ProjectSettings.globalize_path(get_save_directory()))
	if directory == null:
		return
	var paths: Array[String] = []
	directory.list_dir_begin()
	var file_name := directory.get_next()
	while not file_name.is_empty():
		if not directory.current_is_dir() and file_name.ends_with(".json"):
			paths.append(get_save_directory() + "/" + file_name)
		file_name = directory.get_next()
	directory.list_dir_end()
	for save_path in paths:
		var data := _read_save_file(save_path)
		if not _is_save_owned_by_current_student(data):
			continue
		var changed := false
		var results: Variant = data.get("pending_academic_results", [])
		if results is Array:
			var kept_results: Array = []
			for result: Variant in results:
				if result is Dictionary and result_ids.has(String(result.get("result_event_id", ""))):
					changed = true
				else:
					kept_results.append(result)
			data["pending_academic_results"] = kept_results
		var activities: Variant = data.get("pending_academic_activities", [])
		if activities is Array:
			var kept_activities: Array = []
			for activity: Variant in activities:
				if activity is Dictionary and activity_keys.has(String(activity.get("event_key", ""))):
					changed = true
				else:
					kept_activities.append(activity)
			data["pending_academic_activities"] = kept_activities
		if changed:
			_persist_owned_save_atomically(save_path, data)


func restore_game_over_checkpoint() -> Dictionary:
	var owner_id := _get_current_save_owner_id()
	if owner_id.is_empty():
		return {"ok": false, "reason": "missing_student_identity"}

	var checkpoint_data: Dictionary = {}
	var safe_location: Dictionary = {}
	var checkpoint_source := "safe_in_memory_fallback"
	for candidate_path in [
		_get_current_student_save_path(owner_id),
		_get_student_save_recovery_path(owner_id),
	]:
		var candidate := _read_save_file(candidate_path)
		if _is_game_over_checkpoint_owned_by_current_identity(candidate):
			checkpoint_data = candidate
			checkpoint_source = "hidden_current_checkpoint"
			break

	if not checkpoint_data.is_empty():
		apply_save_data(checkpoint_data, false)
		safe_location = _select_game_over_safe_location(current_scene_path, player_position)
		current_scene_path = String(safe_location.get("scene_path", START_SCENE_PATH))
		player_position = safe_location.get("position", get_scene_fallback_spawn(current_scene_path))
		current_map = String(safe_location.get("current_map", _game_over_map_name(current_scene_path)))
		checkpoint_source = "hidden_checkpoint_safe_respawn"
	else:
		safe_location = _select_game_over_safe_location(current_scene_path, player_position)
		current_scene_path = String(safe_location.get("scene_path", START_SCENE_PATH))
		player_position = safe_location.get("position", get_scene_fallback_spawn(current_scene_path))
		current_map = String(safe_location.get("current_map", _game_over_map_name(current_scene_path)))
		checkpoint_source = String(safe_location.get("source", "safe_in_memory_fallback"))

	max_lives = 3
	current_lives = 3
	_clear_battle_state()
	encounter_context.clear()
	_clear_resume_state()
	_return_context.clear()
	current_quest = get_current_quest_text()
	set_mode(GameMode.EXPLORATION)
	queue_scene_spawn(current_scene_path, player_position, "", String(safe_location.get("marker_name", "")))
	lives_changed.emit(current_lives, max_lives)
	quest_changed.emit(current_quest)
	var refreshed_checkpoint_path := save_checkpoint()
	return {
		"ok": true,
		"source": checkpoint_source,
		"scene_path": current_scene_path,
		"player_position": player_position,
		"marker_name": String(safe_location.get("marker_name", "")),
		"student_id": student_id,
		"parent_id": parent_id,
		"current_task_index": current_task_index,
		"current_quest": current_quest,
		"checkpoint_refreshed": not refreshed_checkpoint_path.is_empty(),
	}


func discard_unsaved_run() -> Dictionary:
	var owner_id := _get_current_save_owner_id()
	if owner_id.is_empty() or not is_valid_six_digit_id(parent_id):
		return {"ok": false, "reason": "missing_student_identity"}
	for checkpoint_path in [_get_current_student_save_path(owner_id), _get_student_save_recovery_path(owner_id)]:
		if not FileAccess.file_exists(checkpoint_path):
			continue
		var checkpoint := _read_save_file(checkpoint_path)
		if _is_game_over_checkpoint_owned_by_current_identity(checkpoint) \
				and String(checkpoint.get("save_kind", "")) == "checkpoint":
			DirAccess.remove_absolute(ProjectSettings.globalize_path(checkpoint_path))
	clear_pending_academic_events()
	var profile := {
		"student_id": student_id,
		"parent_id": parent_id,
		"player_name": player_name,
		"grade_level": grade_level,
		"gender": gender,
		"learning_cycle": get_learning_cycle_descriptor(),
	}
	start_new_game(profile, false)
	return {"ok": true, "student_id": student_id, "manual_saves_preserved": true}


func prepare_daily_time_limit_state() -> bool:
	var in_battle := battle_active or get_mode() == GameMode.BATTLE \
			or current_lives <= 0 or current_scene_path.to_lower().contains("_vs_")
	if in_battle:
		var recovery := restore_game_over_checkpoint()
		if not bool(recovery.get("ok", false)):
			return false
		return not battle_active and get_mode() == GameMode.EXPLORATION \
				and _is_recoverable_gameplay_scene(current_scene_path)
	return _is_recoverable_gameplay_scene(current_scene_path)


func _ensure_quest_start_checkpoint() -> void:
	if _quest_start_checkpoint.is_empty() \
			or int(_quest_start_checkpoint.get("current_task_index", -1)) != current_task_index \
			or not _is_game_over_checkpoint_owned_by_current_identity(_quest_start_checkpoint):
		_quest_start_checkpoint = build_save_data()
		_quest_start_checkpoint.erase("quest_start_checkpoint")
		_quest_start_checkpoint.erase("save_path")
		_quest_start_checkpoint.erase("save_kind")
		_quest_start_checkpoint.erase("manual_save_sequence")
		_quest_start_checkpoint.erase("last_manual_save_sequence")
		_quest_start_checkpoint["checkpoint_kind"] = "quest_start"
		_quest_start_checkpoint["encounter_context"] = {}
		_quest_start_checkpoint["current_lives"] = max_lives
		_quest_start_checkpoint["max_lives"] = max_lives


func _is_recoverable_gameplay_scene(scene_path: String) -> bool:
	var normalized_path := _normalize_scene_path(scene_path)
	if SCENE_FALLBACK_SPAWNS.has(normalized_path):
		return ResourceLoader.exists(normalized_path)
	return normalized_path.begins_with("res://interiors/") and ResourceLoader.exists(normalized_path)


func _select_game_over_safe_location(preferred_scene_path: String, preferred_position: Vector2) -> Dictionary:
	var progression_location := _safe_game_over_location_for_task(current_task_index)
	if not progression_location.is_empty():
		return _resolve_game_over_marker_location(progression_location, "safe_progression_marker")

	var normalized_path := _normalize_scene_path(preferred_scene_path)
	if not _is_recoverable_gameplay_scene(normalized_path):
		normalized_path = START_SCENE_PATH
		if journey_complete or final_teacher_defeated or return_to_city_stage >= 2:
			normalized_path = "res://scenes/city_of_knowledge.tscn"
		elif pinehill_unlocked:
			normalized_path = "res://scenes/2nd Village/Pinehill Village.tscn"
		elif city_of_knowledge_unlocked:
			normalized_path = "res://scenes/city_of_knowledge.tscn"
		elif oakleaf_boss_defeated:
			normalized_path = "res://scenes/oak_leaf_village.tscn"
	var marker_name := _safe_respawn_marker_for_scene(normalized_path)
	var fallback_position := get_scene_fallback_spawn(normalized_path)
	if _is_recoverable_gameplay_scene(normalized_path) and not marker_name.is_empty():
		return _resolve_game_over_marker_location({
			"scene_path": normalized_path,
			"marker_name": marker_name,
			"position": fallback_position,
		}, "safe_scene_marker")
	var safe_scene := normalized_path if _is_recoverable_gameplay_scene(normalized_path) else START_SCENE_PATH
	var safe_position := preferred_position if safe_scene == normalized_path and preferred_position != Vector2.ZERO else get_scene_fallback_spawn(safe_scene)
	return {"scene_path": safe_scene, "position": safe_position, "marker_name": "", "current_map": _game_over_map_name(safe_scene), "source": "safe_in_memory_fallback"}


func _safe_game_over_location_for_task(task_index: int) -> Dictionary:
	if task_index >= 0 and task_index <= 2:
		return {"scene_path": START_SCENE_PATH, "marker_name": "PlayerSpawn", "position": get_scene_fallback_spawn(START_SCENE_PATH)}
	if task_index in [OAKLEAF_BANDIT_TASK_INDEX, OAKLEAF_BOSS_TASK_INDEX, OAKLEAF_RETURN_TEACHER_TASK_INDEX]:
		return {"scene_path": "res://scenes/oak_leaf_village.tscn", "marker_name": "PlayerHouseExitSpawn", "position": Vector2.ZERO}
	if task_index == CITY_OF_KNOWLEDGE_TASK_INDEX:
		return {"scene_path": "res://scenes/city_of_knowledge.tscn", "marker_name": "spawn_from_oakleaf", "position": Vector2.ZERO}
	if task_index in [CITY_SCHOOL_TASK_INDEX, CITY_SCHOOL_TEACHER_TASK_INDEX, CITY_NEXT_PATH_TASK_INDEX]:
		return {"scene_path": "res://scenes/city_of_knowledge.tscn", "marker_name": "spawn_from_school", "position": Vector2.ZERO}
	if task_index == DEEP_FOREST_BANDIT_TASK_INDEX:
		return {"scene_path": "res://interiors/school.tscn", "marker_name": "PlayerSpawn", "position": Vector2.ZERO}
	if task_index in [PINEHILL_ARRIVAL_TASK_INDEX, PINEHILL_OLD_MAN_TASK_INDEX, PINEHILL_BANDIT_TASK_INDEX, WIZARD_TASK_INDEX, RETURN_CITY_TASK_INDEX]:
		return {"scene_path": "res://scenes/2nd Village/Pinehill Village.tscn", "marker_name": "spawn_from_city", "position": Vector2.ZERO}
	if task_index == FINAL_SCHOOL_TASK_INDEX:
		return {"scene_path": "res://scenes/city_of_knowledge.tscn", "marker_name": "spawn_from_pinehill", "position": Vector2.ZERO}
	if task_index >= FINAL_TEACHER_TASK_INDEX:
		return {"scene_path": "res://interiors/school.tscn", "marker_name": "PlayerSpawn", "position": Vector2.ZERO}
	return {}


func _safe_respawn_marker_for_scene(scene_path: String) -> String:
	match _normalize_scene_path(scene_path):
		"res://interiors/player_house.tscn", "res://interiors/school.tscn", "res://interiors/teacher_house.tscn", "res://interiors/npc_house.tscn":
			return "PlayerSpawn"
		"res://scenes/oak_leaf_village.tscn":
			return "PlayerHouseExitSpawn"
		"res://scenes/city_of_knowledge.tscn":
			return "spawn_from_pinehill"
		"res://scenes/2nd Village/Pinehill Village.tscn":
			return "spawn_from_city"
	return ""


func _resolve_game_over_marker_location(location: Dictionary, source: String) -> Dictionary:
	var scene_path := _normalize_scene_path(String(location.get("scene_path", START_SCENE_PATH)))
	if not _is_recoverable_gameplay_scene(scene_path):
		return {}
	var marker_name := String(location.get("marker_name", "")).strip_edges()
	var fallback_position: Vector2 = location.get("position", get_scene_fallback_spawn(scene_path))
	var position := _get_scene_marker_position(scene_path, marker_name, fallback_position)
	return {
		"scene_path": scene_path,
		"position": position,
		"marker_name": marker_name,
		"current_map": _game_over_map_name(scene_path),
		"source": source,
	}


func _get_scene_marker_position(scene_path: String, marker_name: String, fallback_position: Vector2) -> Vector2:
	if marker_name.is_empty():
		return fallback_position
	var packed_scene := load(scene_path) as PackedScene
	if packed_scene == null:
		return fallback_position
	var root := packed_scene.instantiate()
	if root == null:
		return fallback_position
	var marker := root.find_child(marker_name, true, false) as Node2D
	var position := marker.global_position if marker != null else fallback_position
	root.free()
	return position


func _game_over_map_name(scene_path: String) -> String:
	match _normalize_scene_path(scene_path):
		"res://interiors/player_house.tscn": return "Player House"
		"res://interiors/school.tscn": return "School"
		"res://interiors/teacher_house.tscn": return "Teacher House"
		"res://interiors/npc_house.tscn": return "NPC House"
		"res://scenes/oak_leaf_village.tscn": return "Oakleaf Village"
		"res://scenes/city_of_knowledge.tscn": return "City of Knowledge"
		"res://scenes/2nd Village/Pinehill Village.tscn": return "Pinehill Village"
	return scene_path


func _write_checkpoint_data(owner_id: String, data: Dictionary) -> String:
	var save_path := _get_current_student_save_path(owner_id)
	var recovery_path := _get_student_save_recovery_path(owner_id)
	if FileAccess.file_exists(save_path) and not _is_save_owned_by_current_student(_read_save_file(save_path)):
		push_warning("Checkpoint skipped because the current-save ownership could not be verified.")
		return ""
	if FileAccess.file_exists(recovery_path) and not _is_save_owned_by_current_student(_read_save_file(recovery_path)):
		push_warning("Checkpoint skipped because the recovery-save ownership could not be verified.")
		return ""

	var checkpoint_data := data.duplicate(true)
	checkpoint_data["save_kind"] = "checkpoint"
	var temporary_path := _get_student_save_temporary_path(owner_id)
	if not _write_verified_save_temporary(temporary_path, checkpoint_data):
		push_error("Unable to write and verify the current checkpoint.")
		return ""

	var current_save_moved_to_recovery := false
	if FileAccess.file_exists(save_path):
		if FileAccess.file_exists(recovery_path):
			var remove_recovery_error := DirAccess.remove_absolute(ProjectSettings.globalize_path(recovery_path))
			if remove_recovery_error != OK:
				_remove_save_temporary(temporary_path)
				push_error("Unable to rotate the checkpoint recovery copy.")
				return ""
		var move_current_error := DirAccess.rename_absolute(
			ProjectSettings.globalize_path(save_path),
			ProjectSettings.globalize_path(recovery_path)
		)
		if move_current_error != OK:
			_remove_save_temporary(temporary_path)
			push_error("Unable to preserve the previous checkpoint.")
			return ""
		current_save_moved_to_recovery = true

	var promote_error := DirAccess.rename_absolute(
		ProjectSettings.globalize_path(temporary_path),
		ProjectSettings.globalize_path(save_path)
	)
	if promote_error != OK:
		if current_save_moved_to_recovery:
			var restore_error := DirAccess.rename_absolute(
				ProjectSettings.globalize_path(recovery_path),
				ProjectSettings.globalize_path(save_path)
			)
			if restore_error != OK:
				push_error("Checkpoint promotion failed; the previous checkpoint remains in its recovery path.")
		_remove_save_temporary(temporary_path)
		push_error("Unable to promote the verified checkpoint.")
		return ""

	var saved_data := _read_save_file(save_path)
	if not _is_save_owned_by_current_student(saved_data) or String(saved_data.get("save_kind", "")) != "checkpoint":
		_remove_save_temporary(temporary_path)
		if FileAccess.file_exists(save_path):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(save_path))
		if current_save_moved_to_recovery:
			DirAccess.rename_absolute(
				ProjectSettings.globalize_path(recovery_path),
				ProjectSettings.globalize_path(save_path)
			)
		push_error("The promoted checkpoint failed its ownership verification.")
		return ""
	return save_path


func _get_current_student_save_path(owner_id: String) -> String:
	return "%s/save_%s_current.json" % [get_save_directory(), owner_id]


func _get_student_save_recovery_path(owner_id: String) -> String:
	return "%s/save_%s_recovery.json" % [get_save_directory(), owner_id]


func _get_student_save_temporary_path(owner_id: String) -> String:
	return "%s/.save_%s_current_%d.tmp" % [get_save_directory(), owner_id, Time.get_ticks_usec()]


func _get_manual_save_path(owner_id: String, sequence: int) -> String:
	return "%s/save_%s_manual_%06d.json" % [get_save_directory(), owner_id, sequence]


func _get_daily_time_limit_save_path(owner_id: String) -> String:
	return "%s/save_%s_daily_time_limit.json" % [get_save_directory(), owner_id]


func _get_manual_save_temporary_path(owner_id: String, sequence: int) -> String:
	return "%s/.save_%s_manual_%06d_%d.tmp" % [get_save_directory(), owner_id, sequence, Time.get_ticks_usec()]


func _get_last_manual_save_sequence(owner_id: String) -> int:
	var highest_sequence := 0
	var checkpoint_paths := [
		_get_current_student_save_path(owner_id),
		_get_student_save_recovery_path(owner_id),
	]
	for checkpoint_path in checkpoint_paths:
		var checkpoint := _read_save_file(String(checkpoint_path))
		if _is_save_owned_by_current_student(checkpoint):
			highest_sequence = maxi(highest_sequence, int(checkpoint.get("last_manual_save_sequence", checkpoint.get("manual_save_sequence", 0))))

	var directory := DirAccess.open(ProjectSettings.globalize_path(get_save_directory()))
	if directory == null:
		return highest_sequence
	var manual_prefix := "save_%s_manual_" % owner_id
	directory.list_dir_begin()
	var file_name := directory.get_next()
	while not file_name.is_empty():
		if not directory.current_is_dir() and file_name.begins_with(manual_prefix) and file_name.ends_with(".json"):
			var manual_data := _read_save_file(get_save_directory() + "/" + file_name)
			if _is_manual_save_owned_by_current_student(manual_data):
				highest_sequence = maxi(highest_sequence, int(manual_data.get("manual_save_sequence", 0)))
		file_name = directory.get_next()
	directory.list_dir_end()
	return highest_sequence


func _write_verified_save_temporary(temporary_path: String, data: Dictionary) -> bool:
	var file := FileAccess.open(temporary_path, FileAccess.WRITE)
	if file == null:
		return false
	file.store_string(JSON.stringify(data, "\t"))
	file.flush()
	var write_error := file.get_error()
	file.close()
	if write_error != OK:
		_remove_save_temporary(temporary_path)
		return false
	var written_data := _read_save_file(temporary_path)
	if not _is_save_owned_by_current_student(written_data):
		_remove_save_temporary(temporary_path)
		return false
	return true


func _remove_save_temporary(temporary_path: String) -> void:
	if FileAccess.file_exists(temporary_path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(temporary_path))


func _write_owned_visible_save_atomically(save_path: String, data: Dictionary, expected_kind: String) -> bool:
	if FileAccess.file_exists(save_path):
		var existing := _read_save_file(save_path)
		if not _is_daily_time_limit_save_owned_by_current_student(existing):
			return false
	var nonce := str(Time.get_ticks_usec())
	var temporary_path := "%s.%s.tmp" % [save_path, nonce]
	var backup_path := "%s.%s.backup" % [save_path, nonce]
	if not _write_verified_save_temporary(temporary_path, data):
		return false
	var had_existing := FileAccess.file_exists(save_path)
	if had_existing:
		var backup_error := DirAccess.rename_absolute(ProjectSettings.globalize_path(save_path), ProjectSettings.globalize_path(backup_path))
		if backup_error != OK:
			_remove_save_temporary(temporary_path)
			return false
	var promote_error := DirAccess.rename_absolute(ProjectSettings.globalize_path(temporary_path), ProjectSettings.globalize_path(save_path))
	if promote_error != OK:
		if had_existing:
			DirAccess.rename_absolute(ProjectSettings.globalize_path(backup_path), ProjectSettings.globalize_path(save_path))
		_remove_save_temporary(temporary_path)
		return false
	var promoted := _read_save_file(save_path)
	if not _is_daily_time_limit_save_owned_by_current_student(promoted) \
			or String(promoted.get("save_kind", "")) != expected_kind:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(save_path))
		if had_existing:
			DirAccess.rename_absolute(ProjectSettings.globalize_path(backup_path), ProjectSettings.globalize_path(save_path))
		return false
	if had_existing and FileAccess.file_exists(backup_path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(backup_path))
	return true


func _persist_owned_save_atomically(save_path: String, data: Dictionary) -> bool:
	if not _is_save_owned_by_current_student(_read_save_file(save_path)):
		return false
	var nonce := str(Time.get_ticks_usec())
	var temporary_path := "%s.%s.commit.tmp" % [save_path, nonce]
	var backup_path := "%s.%s.commit-backup" % [save_path, nonce]
	if not _write_verified_save_temporary(temporary_path, data):
		return false
	var backup_error := DirAccess.rename_absolute(ProjectSettings.globalize_path(save_path), ProjectSettings.globalize_path(backup_path))
	if backup_error != OK:
		_remove_save_temporary(temporary_path)
		return false
	var promote_error := DirAccess.rename_absolute(ProjectSettings.globalize_path(temporary_path), ProjectSettings.globalize_path(save_path))
	if promote_error != OK:
		DirAccess.rename_absolute(ProjectSettings.globalize_path(backup_path), ProjectSettings.globalize_path(save_path))
		_remove_save_temporary(temporary_path)
		return false
	var promoted := _read_save_file(save_path)
	if not _is_save_owned_by_current_student(promoted):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(save_path))
		DirAccess.rename_absolute(ProjectSettings.globalize_path(backup_path), ProjectSettings.globalize_path(save_path))
		return false
	DirAccess.remove_absolute(ProjectSettings.globalize_path(backup_path))
	return true


func build_save_data() -> Dictionary:
	var datetime := Time.get_datetime_dict_from_system()
	var timestamp := int(Time.get_unix_time_from_system())
	var save_date := "%04d-%02d-%02d" % [
		int(datetime.get("year", 0)),
		int(datetime.get("month", 0)),
		int(datetime.get("day", 0))
	]
	var save_time := "%02d:%02d:%02d" % [
		int(datetime.get("hour", 0)),
		int(datetime.get("minute", 0)),
		int(datetime.get("second", 0))
	]

	return {
		"save_version": SAVE_VERSION,
		"player_name": player_name,
		"gender": gender,
		"grade_level": grade_level,
		"student_id": student_id,
		"parent_id": parent_id,
		"device_installation_id": get_device_installation_id(),
		"learning_cycle_version": learning_cycle_version,
		"learning_cycle_started_at": learning_cycle_started_at,
		"historical_replay_mode": historical_replay_mode,
		"replay_origin_learning_cycle_version": replay_origin_learning_cycle_version,
		"current_quest": TUTORIAL_QUEST if is_tutorial_active() else current_quest,
		"scene_path": current_scene_path,
		"current_map": current_map,
		"player_position": {
			"x": player_position.x,
			"y": player_position.y
		},
		"current_lives": current_lives,
		"max_lives": max_lives,
		"encounter_context": encounter_context.duplicate(true),
		"city_of_knowledge_unlocked": city_of_knowledge_unlocked,
		"city_first_arrival_seen": city_first_arrival_seen,
		"city_school_stage_complete": city_school_stage_complete,
		"city_next_path_unlocked": city_next_path_unlocked,
		"city_school_stage": city_school_stage,
		"deep_forest_defeated_bandits": deep_forest_defeated_bandits.duplicate(true),
		"pinehill_unlocked": pinehill_unlocked,
		"pinehill_old_man_completed": pinehill_old_man_completed,
		"pinehill_defeated_bandits": pinehill_defeated_bandits.duplicate(true),
		"wizard_defeated": wizard_defeated,
		"wizard_thanks_complete": wizard_thanks_complete,
		"return_to_city_stage": return_to_city_stage,
		"return_path_defeated_bandits": return_path_defeated_bandits.duplicate(true),
		"final_teacher_defeated": final_teacher_defeated,
		"journey_complete": journey_complete,
		"oakleaf_defeated_bandits": oakleaf_defeated_bandits.duplicate(true),
		"oakleaf_boss_defeated": oakleaf_boss_defeated,
		"oakleaf_return_to_teacher": oakleaf_return_to_teacher,
		"activity_started_at": _activity_started_at.duplicate(true),
		"completed_player_facing_tasks": _completed_player_facing_tasks.duplicate(true),
		"current_task_index": current_task_index,
		"quest_start_checkpoint": _quest_start_checkpoint.duplicate(true),
		"score": score,
		"correct_answers": correct_answers,
		"incorrect_answers": incorrect_answers,
		"total_questions": total_questions,
		"progress_percentage": progress_percentage,
		"lesson_progress": lesson_progress,
		"total_quests_completed": total_quests_completed,
		"player_level": player_level,
		"experience_points": experience_points,
		"experience_answer_sequence": experience_answer_sequence,
		"experience_reward_event_ids": experience_reward_event_ids.duplicate(),
		"total_play_time": total_play_time,
		"difficulty_level": difficulty_level,
		"question_repetition_state": get_question_repetition_state(),
		"pending_academic_results": _pending_academic_results.duplicate(true),
		"pending_academic_activities": _pending_academic_activities.duplicate(true),
		"save_date": save_date,
		"save_time": save_time,
		"save_timestamp": timestamp
	}

func list_saves() -> Array[Dictionary]:
	var saves: Array[Dictionary] = []
	var owner_id := _get_current_save_owner_id()
	if owner_id.is_empty():
		return saves
	_migrate_latest_legacy_checkpoint(owner_id)
	var directory := DirAccess.open(ProjectSettings.globalize_path(get_save_directory()))
	if directory == null:
		return saves

	directory.list_dir_begin()
	var file_name := directory.get_next()
	while not file_name.is_empty():
		if not directory.current_is_dir() and file_name.ends_with(".json"):
			var save_path := get_save_directory() + "/" + file_name
			var save_data := _read_save_file(save_path)
			# Manual saves and the single daily-limit recovery slot are visible.
			# Ordinary checkpoints and ambiguous legacy files remain hidden.
			if _is_manual_save_owned_by_current_student(save_data) \
					or _is_daily_time_limit_save_owned_by_current_student(save_data):
				saves.append(_prepare_save_entry(save_data, save_path))
		file_name = directory.get_next()

	directory.list_dir_end()
	saves.sort_custom(Callable(self, "_sort_visible_saves"))
	var manual_slot := 0
	for index in range(saves.size()):
		if String(saves[index].get("save_kind", "")) == "manual":
			manual_slot += 1
			saves[index]["slot_number"] = manual_slot
		else:
			saves[index]["slot_number"] = 0
	return saves


func _migrate_latest_legacy_checkpoint(owner_id: String) -> void:
	var current_data := _read_save_file(_get_current_student_save_path(owner_id))
	if _is_save_owned_by_current_student(current_data):
		return
	var recovery_data := _read_save_file(_get_student_save_recovery_path(owner_id))
	if _is_save_owned_by_current_student(recovery_data):
		return

	var directory := DirAccess.open(ProjectSettings.globalize_path(get_save_directory()))
	if directory == null:
		return
	var legacy_saves: Array[Dictionary] = []
	directory.list_dir_begin()
	var file_name := directory.get_next()
	while not file_name.is_empty():
		if not directory.current_is_dir() and file_name.ends_with(".json"):
			var save_path := get_save_directory() + "/" + file_name
			if save_path != _get_current_student_save_path(owner_id) \
					and save_path != _get_student_save_recovery_path(owner_id):
				var save_data := _read_save_file(save_path)
				if _is_save_owned_by_current_student(save_data) \
						and String(save_data.get("save_kind", "")).is_empty():
					var prepared := _prepare_save_entry(save_data, save_path)
					if bool(prepared.get("loadable", false)):
						legacy_saves.append(prepared)
		file_name = directory.get_next()
	directory.list_dir_end()
	if legacy_saves.is_empty():
		return
	legacy_saves.sort_custom(Callable(self, "_sort_saves_desc"))
	var newest_legacy := legacy_saves[0].duplicate(true)
	newest_legacy["save_kind"] = "checkpoint"
	newest_legacy["last_manual_save_sequence"] = _get_last_manual_save_sequence(owner_id)
	newest_legacy.erase("save_path")
	_write_checkpoint_data(owner_id, newest_legacy)


func load_save(
		path: String,
		emit_progression_session_reset: bool = true,
		authoritative_learning_cycle: Dictionary = {}
) -> Dictionary:
	var data := peek_save_data(path)
	if data.is_empty() or not bool(data.get("loadable", false)):
		return {}
	var cycle_to_apply: Dictionary = {}
	if set_learning_cycle_descriptor_is_valid(authoritative_learning_cycle):
		data = annotate_save_learning_cycle(data, authoritative_learning_cycle)
		if not bool(data.get("loadable", false)):
			return {}
		cycle_to_apply = authoritative_learning_cycle
	else:
		# A historical replay needs a server-authenticated current cycle. An
		# offline/direct load may continue only when its saved cycle matches the
		# already-established runtime cycle and the slot is not replay-marked.
		if bool(data.get("historical_replay_mode", false)) \
				or int(data.get("learning_cycle_version", 0)) != learning_cycle_version:
			return {}
	apply_save_data(data, emit_progression_session_reset, cycle_to_apply)
	data["scene_path"] = current_scene_path
	return data

func peek_save_data(path: String) -> Dictionary:
	var save_path := _validated_save_path(path)
	if save_path.is_empty() or not FileAccess.file_exists(save_path):
		return {}
	var data := _read_save_file(save_path)
	if not _is_save_owned_by_current_student(data):
		return {}
	return _prepare_save_entry(data, save_path)


func delete_save(path: String) -> bool:
	var save_path := _validated_save_path(path)
	if save_path.is_empty() or not FileAccess.file_exists(save_path):
		return false
	var save_data := _read_save_file(save_path)
	if not _is_manual_save_owned_by_current_student(save_data):
		return false
	var visible_manual_paths: Array[String] = []
	for visible_save in list_saves():
		visible_manual_paths.append(String(visible_save.get("save_path", "")))
	if not visible_manual_paths.has(save_path):
		return false
	return DirAccess.remove_absolute(ProjectSettings.globalize_path(save_path)) == OK


func delete_all_saves() -> Dictionary:
	var deleted_count := 0
	var failed_count := 0
	for save_data in list_saves():
		if String(save_data.get("save_kind", "")) != "manual":
			continue
		var save_path := String(save_data.get("save_path", ""))
		if save_path.is_empty():
			continue
		if delete_save(save_path):
			deleted_count += 1
		else:
			failed_count += 1
	return {
		"deleted_count": deleted_count,
		"failed_count": failed_count,
	}


func _is_authoritative_manual_snapshot(data: Dictionary) -> bool:
	if int(data.get("save_version", -1)) != SAVE_VERSION \
			or String(data.get("save_kind", "")) != "manual" \
			or int(data.get("manual_save_sequence", 0)) <= 0:
		return false
	for key in AUTHORITATIVE_MANUAL_SNAPSHOT_KEYS:
		if not data.has(key):
			return false
	return data.get("player_position") is Dictionary \
			and data.get("encounter_context") is Dictionary \
			and data.get("oakleaf_defeated_bandits") is Dictionary \
			and data.get("deep_forest_defeated_bandits") is Dictionary \
			and data.get("pinehill_defeated_bandits") is Dictionary \
			and data.get("return_path_defeated_bandits") is Dictionary \
			and data.get("activity_started_at") is Dictionary \
			and data.get("completed_player_facing_tasks") is Dictionary


func apply_save_data(
		data: Dictionary,
		emit_progression_session_reset: bool = true,
		authoritative_learning_cycle: Dictionary = {}
) -> void:
	var authoritative_manual_snapshot := _is_authoritative_manual_snapshot(data)
	var saved_cycle_version := maxi(0, int(data.get("learning_cycle_version", 0)))
	var saved_replay_mode := bool(data.get("historical_replay_mode", false))
	var saved_replay_origin := int(data.get("replay_origin_learning_cycle_version", -1))
	_clear_battle_state()
	player_name = String(data.get("player_name", ""))
	gender = String(data.get("gender", "male")).to_lower()
	grade_level = String(data.get("grade_level", ""))
	student_id = String(data.get("student_id", ""))
	parent_id = String(data.get("parent_id", ""))
	if set_learning_cycle_descriptor_is_valid(authoritative_learning_cycle):
		set_learning_cycle(authoritative_learning_cycle)
		historical_replay_mode = saved_replay_mode or saved_cycle_version != learning_cycle_version
		if historical_replay_mode:
			replay_origin_learning_cycle_version = saved_replay_origin if saved_replay_origin >= 0 else saved_cycle_version
		else:
			replay_origin_learning_cycle_version = -1
	elif saved_replay_mode:
		# Keep the already authenticated runtime cycle when re-applying a
		# pre-annotated replay snapshot in an isolated test/internal path.
		historical_replay_mode = true
		replay_origin_learning_cycle_version = saved_replay_origin if saved_replay_origin >= 0 else saved_cycle_version
	else:
		set_learning_cycle({
			"version": saved_cycle_version,
			"started_at": String(data.get("learning_cycle_started_at", "")),
		})
		historical_replay_mode = false
		replay_origin_learning_cycle_version = -1

	current_quest = String(data.get("current_quest", DEFAULT_QUEST))
	current_scene_path = _normalize_scene_path(String(data.get("scene_path", START_SCENE_PATH)))
	current_map = String(data.get("current_map", ""))
	if current_map.strip_edges().is_empty():
		current_map = String(data.get("scene_path", ""))

	var pos = data.get("player_position", {})
	player_position = Vector2(
		float(pos.get("x", 0)),
		float(pos.get("y", 0))
	)

	current_lives = int(data.get("current_lives", 3))
	max_lives = maxi(1, int(data.get("max_lives", 3)))
	current_lives = clampi(current_lives, 0, max_lives)
	encounter_context = _normalize_encounter_context(data.get("encounter_context", {}))
	city_of_knowledge_unlocked = bool(data.get("city_of_knowledge_unlocked", false))
	city_first_arrival_seen = bool(data.get("city_first_arrival_seen", false))
	city_school_stage_complete = bool(data.get("city_school_stage_complete", false))
	city_next_path_unlocked = bool(data.get("city_next_path_unlocked", false))
	city_school_stage = clampi(int(data.get("city_school_stage", 0)), 0, 4)
	var loaded_task_index := clampi(int(data.get("current_task_index", 0)), 0, tasks.size())
	current_task_index = loaded_task_index
	if not authoritative_manual_snapshot:
		if not data.has("city_first_arrival_seen"):
			city_first_arrival_seen = loaded_task_index >= CITY_SCHOOL_TASK_INDEX
		if not data.has("city_school_stage_complete"):
			city_school_stage_complete = loaded_task_index >= CITY_NEXT_PATH_TASK_INDEX
		if not data.has("city_next_path_unlocked"):
			city_next_path_unlocked = loaded_task_index >= CITY_NEXT_PATH_TASK_INDEX
		if city_next_path_unlocked or city_school_stage_complete:
			current_task_index = maxi(current_task_index, CITY_NEXT_PATH_TASK_INDEX)
		elif city_first_arrival_seen:
			current_task_index = maxi(current_task_index, CITY_SCHOOL_TASK_INDEX)
		if not data.has("city_school_stage"):
			city_school_stage = 2 if city_school_stage_complete else (1 if city_first_arrival_seen else 0)
	oakleaf_defeated_bandits = _normalize_oakleaf_defeated_bandits(
		data.get("oakleaf_defeated_bandits", null),
		loaded_task_index
	)
	oakleaf_boss_defeated = bool(data.get("oakleaf_boss_defeated", false))
	oakleaf_return_to_teacher = bool(data.get("oakleaf_return_to_teacher", false))
	deep_forest_defeated_bandits = _normalize_progression_defeated_bandits(
		data.get("deep_forest_defeated_bandits", null), DEEP_FOREST_BANDIT_IDS
	)
	pinehill_unlocked = bool(data.get("pinehill_unlocked", false))
	pinehill_old_man_completed = bool(data.get("pinehill_old_man_completed", false))
	pinehill_defeated_bandits = _normalize_progression_defeated_bandits(
		data.get("pinehill_defeated_bandits", null), PINEHILL_BANDIT_IDS
	)
	wizard_defeated = bool(data.get("wizard_defeated", false))
	wizard_thanks_complete = bool(data.get("wizard_thanks_complete", false))
	return_to_city_stage = clampi(int(data.get("return_to_city_stage", 0)), 0, 2)
	return_path_defeated_bandits = _normalize_progression_defeated_bandits(
		data.get("return_path_defeated_bandits", null), RETURN_PATH_BANDIT_IDS
	)
	final_teacher_defeated = bool(data.get("final_teacher_defeated", false))
	journey_complete = bool(data.get("journey_complete", false))
	if not authoritative_manual_snapshot:
		# Forward reconciliation remains for incomplete legacy snapshots. Complete
		# current-format manual slots are immutable gameplay checkpoints: their own
		# saved index and flags are authoritative, even when later slots advanced.
		if journey_complete or final_teacher_defeated:
			journey_complete = journey_complete or final_teacher_defeated
			final_teacher_defeated = true
			city_school_stage = 4
			current_task_index = tasks.size()
		elif return_to_city_stage >= 2:
			current_task_index = maxi(current_task_index, RETURN_CITY_TASK_INDEX)
		elif wizard_defeated:
			return_to_city_stage = 2
			current_task_index = maxi(current_task_index, RETURN_CITY_TASK_INDEX)
		elif are_all_progression_bandits_defeated("pinehill"):
			current_task_index = maxi(current_task_index, WIZARD_TASK_INDEX)
		elif pinehill_old_man_completed:
			current_task_index = maxi(current_task_index, PINEHILL_BANDIT_TASK_INDEX)
		elif pinehill_unlocked:
			current_task_index = maxi(current_task_index, PINEHILL_ARRIVAL_TASK_INDEX)
		elif are_all_progression_bandits_defeated("deep_forest"):
			current_task_index = maxi(current_task_index, PINEHILL_ARRIVAL_TASK_INDEX)
	# Existing saves persist current_quest. Unmarked legacy saves retain
	# their existing task checkpoint rather than replaying an unrecorded tutorial.
	_tutorial_activity_completed = current_task_index > 0 or current_quest != TUTORIAL_QUEST
	# Older saves can carry a completed checkpoint with an obsolete quest title.
	# The checkpoint is authoritative; reconcile presentation without replaying tasks.
	if not authoritative_manual_snapshot:
		current_quest = get_current_quest_text()
	_tutorial_activity_started = false
	_started_task_activity_ids.clear()
	_activity_started_at = data.get("activity_started_at", {}).duplicate(true) if data.get("activity_started_at", {}) is Dictionary else {}
	_completed_player_facing_tasks = data.get("completed_player_facing_tasks", {}).duplicate(true) if data.get("completed_player_facing_tasks", {}) is Dictionary else {}
	score = int(data.get("score", 0))
	correct_answers = int(data.get("correct_answers", 0))
	incorrect_answers = int(data.get("incorrect_answers", 0))
	total_questions = int(data.get("total_questions", 0))
	progress_percentage = int(data.get("progress_percentage", 0))
	lesson_progress = int(data.get("lesson_progress", 0))
	total_quests_completed = _completed_player_facing_tasks.size() if not _completed_player_facing_tasks.is_empty() else int(data.get("total_quests_completed", 0))
	_restore_experience_progress(data)
	total_play_time = int(data.get("total_play_time", 0))
	_total_play_time_fraction = 0.0
	difficulty_level = String(data.get("difficulty_level", "Unknown"))
	restore_question_repetition_state(data.get("question_repetition_state", {}))
	var loaded_quest_checkpoint: Variant = data.get("quest_start_checkpoint", {})
	if loaded_quest_checkpoint is Dictionary and _is_game_over_checkpoint_owned_by_current_identity(loaded_quest_checkpoint):
		_quest_start_checkpoint = loaded_quest_checkpoint.duplicate(true)
	else:
		_quest_start_checkpoint.clear()
	_restore_pending_academic_events(data)
	set_mode(GameMode.EXPLORATION)
	queue_scene_spawn(current_scene_path, player_position)

	lives_changed.emit(current_lives, max_lives)
	quest_changed.emit(current_quest)
	if emit_progression_session_reset:
		progression_session_reset.emit("load")


func _restore_pending_academic_events(data: Dictionary) -> void:
	_pending_academic_results.clear()
	_pending_academic_activities.clear()
	if historical_replay_mode or bool(data.get("historical_replay_mode", false)):
		return
	if String(data.get("student_id", "")).strip_edges() != student_id.strip_edges() \
			or String(data.get("parent_id", "")).strip_edges() != parent_id.strip_edges():
		return
	var saved_cycle := int(data.get("learning_cycle_version", 0))
	var raw_results: Variant = data.get("pending_academic_results", [])
	if raw_results is Array:
		for result: Variant in raw_results:
			if result is Dictionary \
					and String(result.get("student_id", "")).strip_edges() == student_id.strip_edges() \
					and String(result.get("parent_id", "")).strip_edges() == parent_id.strip_edges() \
					and int(result.get("learning_cycle_version", saved_cycle)) == learning_cycle_version \
					and not String(result.get("result_event_id", "")).strip_edges().is_empty():
				_pending_academic_results.append(result.duplicate(true))
	var raw_activities: Variant = data.get("pending_academic_activities", [])
	if raw_activities is Array:
		for activity: Variant in raw_activities:
			if activity is Dictionary \
					and String(activity.get("student_id", "")).strip_edges() == student_id.strip_edges() \
					and String(activity.get("parent_id", "")).strip_edges() == parent_id.strip_edges() \
					and int(activity.get("learning_cycle_version", saved_cycle)) == learning_cycle_version \
					and activity.get("payload", null) is Dictionary \
					and not String(activity.get("event_key", "")).strip_edges().is_empty():
				_pending_academic_activities.append(activity.duplicate(true))

# ================================
# HELPERS
# ================================
func should_use_large_player_hearts(scene_path: String, in_battle: bool = false) -> bool:
	if in_battle:
		return false

	scene_path = _normalize_scene_path(scene_path)
	if scene_path.begins_with("res://interiors/"):
		return true

	return LARGE_HEART_SCENES.has(scene_path)


func get_scene_fallback_spawn(scene_path: String) -> Vector2:
	scene_path = _normalize_scene_path(scene_path)
	return SCENE_FALLBACK_SPAWNS.get(scene_path, Vector2.ZERO)

func has_latest_save() -> bool:
	return not get_latest_save_path().is_empty()


func begin_load_game_browse(origin_scene_path: String, origin_position: Vector2) -> bool:
	var normalized_scene_path := _normalize_scene_path(origin_scene_path)
	if not _is_recoverable_gameplay_scene(normalized_scene_path):
		return false
	var origin_map := current_map
	capture_runtime(normalized_scene_path, origin_position)
	_load_game_browse_context = {
		"scene_path": normalized_scene_path,
		"player_position": origin_position,
		"current_map": origin_map,
		"student_id": student_id,
		"parent_id": parent_id,
		"current_task_index": current_task_index,
		"current_lives": current_lives,
	}
	return true


func has_load_game_browse_context() -> bool:
	return not _load_game_browse_context.is_empty()


func cancel_load_game_browse() -> Dictionary:
	if _load_game_browse_context.is_empty():
		return {}
	var context := _load_game_browse_context.duplicate(true)
	_load_game_browse_context.clear()
	var scene_path := _normalize_scene_path(String(context.get("scene_path", START_SCENE_PATH)))
	if not _is_recoverable_gameplay_scene(scene_path):
		return {}
	current_scene_path = scene_path
	player_position = context.get("player_position", get_scene_fallback_spawn(scene_path))
	current_map = String(context.get("current_map", current_map))
	queue_scene_spawn(scene_path, player_position)
	return {"ok": true, "scene_path": scene_path, "player_position": player_position}


func clear_load_game_browse_context() -> void:
	_load_game_browse_context.clear()

func get_latest_save_path() -> String:
	var latest_path := ""
	var latest_timestamp := -1
	for save_data in list_saves():
		if not bool(save_data.get("loadable", false)):
			continue
		var timestamp := int(save_data.get("save_timestamp", 0))
		if latest_path.is_empty() or timestamp >= latest_timestamp:
			latest_path = String(save_data.get("save_path", ""))
			latest_timestamp = timestamp
	return latest_path

func load_latest_save() -> Dictionary:
	var latest_save_path := get_latest_save_path()
	if latest_save_path.is_empty():
		return {}

	var data := load_save(latest_save_path)
	if data.is_empty():
		return {}

	var scene_path := _normalize_scene_path(String(data.get("scene_path", START_SCENE_PATH)))
	if not ResourceLoader.exists(scene_path):
		scene_path = START_SCENE_PATH

	queue_scene_spawn(
		scene_path,
		player_position,
		"",
		""
	)
	current_scene_path = scene_path
	return data

func queue_scene_spawn(scene_path: String, position: Vector2, facing_direction: String = "", marker_name: String = "") -> void:
	var normalized_scene_path := _normalize_scene_path(scene_path)
	var normalized_facing_direction := facing_direction.to_lower().strip_edges()
	_pending_scene_spawn = {
		"scene_path": normalized_scene_path,
		"position": position,
		"facing_direction": normalized_facing_direction,
		"marker_name": marker_name.strip_edges()
	}
	_resume_scene_path = normalized_scene_path
	_resume_player_position = position
	_resume_facing_direction = normalized_facing_direction
	_resume_on_next_scene_load = true
	current_scene_path = normalized_scene_path
	player_position = position

func consume_pending_scene_spawn(scene_path: String) -> Dictionary:
	var normalized_scene_path := _normalize_scene_path(scene_path)
	if _pending_scene_spawn.is_empty():
		return {}

	var pending_scene_path := _normalize_scene_path(String(_pending_scene_spawn.get("scene_path", "")))
	if pending_scene_path != normalized_scene_path:
		return {}

	var pending_spawn: Dictionary = _pending_scene_spawn.duplicate(true)
	_pending_scene_spawn.clear()
	return pending_spawn


func consume_spawn_position(scene_path: String, default_position: Vector2) -> Vector2:
	if _resume_on_next_scene_load and _resume_scene_path == _normalize_scene_path(scene_path):
		return _resume_player_position

	return default_position


func consume_spawn_facing_direction(scene_path: String, default_direction: String = "") -> String:
	if _resume_on_next_scene_load and _resume_scene_path == _normalize_scene_path(scene_path):
		var facing_direction: String = _resume_facing_direction if not _resume_facing_direction.is_empty() else default_direction
		_clear_resume_state()
		return facing_direction

	return default_direction

func set_return_context(scene_path: String, position: Vector2, facing_direction: String = "") -> void:
	_return_context = {
		"scene_path": _normalize_scene_path(scene_path),
		"position": position,
		"facing_direction": facing_direction.to_lower().strip_edges()
	}

func has_return_context() -> bool:
	return not _return_context.is_empty()

func get_return_scene_path() -> String:
	return String(_return_context.get("scene_path", ""))

func get_return_spawn_position() -> Vector2:
	return _return_context.get("position", Vector2.ZERO)

func get_return_facing_direction() -> String:
	return String(_return_context.get("facing_direction", ""))

func reset_lives() -> void:
	current_lives = max_lives
	lives_changed.emit(current_lives, max_lives)

func _normalize_scene_path(scene_path: String) -> String:
	return String(LEGACY_SCENE_ALIASES.get(scene_path, scene_path))


func _ensure_save_directory() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(get_save_directory()))


func enable_local_qa_mode() -> void:
	_save_directory = LOCAL_QA_SAVE_DIRECTORY
	_ensure_save_directory()
	print("GameState: LOCAL QA save namespace — " + _save_directory)


func get_save_directory() -> String:
	return _save_directory

func lose_life(amount: int = 1) -> void:
	current_lives = max(0, current_lives - amount)
	lives_changed.emit(current_lives, max_lives)

	# Battle owners finish their animation and restore the world before reporting
	# the terminal loss. Emitting here would replace the world mid-battle.
	if current_lives <= 0 and not battle_active:
		game_over.emit()


func _normalize_question_scope(scope: Variant, source_scene_path: String) -> Dictionary:
	var normalized: Dictionary = {}
	if scope is Dictionary:
		var grade := String(scope.get("grade", scope.get("grade_level", ""))).strip_edges()
		var difficulty := _normalize_difficulty(String(scope.get("difficulty", "")))
		if not grade.is_empty():
			normalized["grade"] = grade
		if not difficulty.is_empty():
			normalized["difficulty"] = difficulty
	if not normalized.has("grade") and not grade_level.strip_edges().is_empty():
		normalized["grade"] = grade_level.strip_edges()
	if not normalized.has("difficulty"):
		normalized["difficulty"] = _difficulty_for_scene(source_scene_path)
	return normalized


func _normalize_difficulty(value: String) -> String:
	match value.strip_edges().to_lower():
		"easy":
			return "Easy"
		"medium", "average", "normal":
			return "Normal"
		"hard", "difficult":
			return "Difficult"
		_:
			return ""


func _difficulty_for_scene(scene_path: String) -> String:
	var normalized_scene_path := _normalize_scene_path(scene_path).to_lower()
	if normalized_scene_path.contains("city_of_knowledge"):
		return "Normal"
	if normalized_scene_path.contains("pinehill") or normalized_scene_path.contains("2nd village"):
		return "Difficult"
	return "Easy"


func _restore_encounter_return_position() -> void:
	if encounter_context.is_empty():
		return
	var source_scene_path := _normalize_scene_path(String(encounter_context.get("source_scene_path", current_scene_path)))
	var source_position := _dictionary_to_vector2(encounter_context.get("source_position", {}))
	current_scene_path = source_scene_path
	player_position = source_position
	if not is_inside_tree():
		return
	var tree := get_tree()
	if tree == null:
		return
	var current_scene := tree.current_scene
	if current_scene != null and _normalize_scene_path(current_scene.scene_file_path) == source_scene_path:
		var player := tree.get_first_node_in_group("player_character") as Node2D
		if player != null:
			player.global_position = source_position
		return
	queue_scene_spawn(source_scene_path, source_position)


func _normalize_encounter_context(value: Variant) -> Dictionary:
	if not (value is Dictionary) or value.is_empty():
		return {}
	var source_scene_path := _normalize_scene_path(String(value.get("source_scene_path", current_scene_path)))
	return {
		"encounter_id": String(value.get("encounter_id", "")).strip_edges(),
		"source_scene_path": source_scene_path,
		"source_position": _vector2_to_dictionary(_dictionary_to_vector2(value.get("source_position", {}))),
		"quest_checkpoint": clampi(int(value.get("quest_checkpoint", current_task_index)), 0, tasks.size()),
		"retry_count": maxi(0, int(value.get("retry_count", 0))),
		"escape_allowed": bool(value.get("escape_allowed", false)),
		"question_scope": _normalize_question_scope(value.get("question_scope", {}), source_scene_path),
	}


func _normalize_oakleaf_defeated_bandits(value: Variant, loaded_task_index: int) -> Dictionary:
	var normalized: Dictionary = {}
	for encounter_id in OAKLEAF_BANDIT_IDS:
		normalized[encounter_id] = false
	if value is Dictionary:
		for encounter_id in OAKLEAF_BANDIT_IDS:
			normalized[encounter_id] = bool(value.get(encounter_id, false))
		return normalized
	# Version 8 saves have no per-encounter field, but checkpoint 3 is only
	# reachable after the original First Bandit task has completed.
	if loaded_task_index >= OAKLEAF_BANDIT_TASK_INDEX:
		normalized[OAKLEAF_BANDIT_IDS[0]] = true
	return normalized


func _normalize_progression_defeated_bandits(value: Variant, ids: Array[String]) -> Dictionary:
	var normalized: Dictionary = {}
	for encounter_id in ids:
		normalized[encounter_id] = false
	if value is Dictionary:
		for encounter_id in ids:
			normalized[encounter_id] = bool(value.get(encounter_id, false))
	return normalized


func _vector2_to_dictionary(value: Vector2) -> Dictionary:
	return {"x": value.x, "y": value.y}


func _read_save_file(save_path: String) -> Dictionary:
	if not FileAccess.file_exists(save_path):
		return {}

	var file := FileAccess.open(save_path, FileAccess.READ)
	if file == null:
		return {}

	var json := JSON.new()
	var parse_error := json.parse(file.get_as_text())
	file.close()

	if parse_error == OK and json.data is Dictionary:
		return json.data

	return {}


func _get_current_save_owner_id() -> String:
	var owner_id := student_id.strip_edges()
	if not is_valid_existing_student_id(owner_id):
		return ""
	return owner_id


func _is_save_owned_by_current_student(data: Dictionary) -> bool:
	var owner_id := _get_current_save_owner_id()
	if owner_id.is_empty() or data.is_empty():
		return false
	if String(data.get("student_id", "")).strip_edges() != owner_id:
		return false
	# New saves are device-scoped. A legacy Student-owned save without the new
	# metadata remains readable for compatibility; ownerless records are still
	# hidden because they cannot prove either identity.
	var saved_device_id := String(data.get("device_installation_id", "")).strip_edges()
	return saved_device_id.is_empty() or saved_device_id == get_device_installation_id()


func _is_game_over_checkpoint_owned_by_current_identity(data: Dictionary) -> bool:
	var owner_id := _get_current_save_owner_id()
	if owner_id.is_empty() or data.is_empty():
		return false
	if String(data.get("student_id", "")).strip_edges() != owner_id:
		return false
	if String(data.get("parent_id", "")).strip_edges() != parent_id.strip_edges():
		return false
	var saved_device_id := String(data.get("device_installation_id", "")).strip_edges()
	return saved_device_id.is_empty() or saved_device_id == get_device_installation_id()


func _is_manual_save_owned_by_current_student(data: Dictionary) -> bool:
	return _is_save_owned_by_current_student(data) \
		and String(data.get("save_kind", "")) == "manual" \
		and int(data.get("manual_save_sequence", 0)) > 0


func _is_daily_time_limit_save_owned_by_current_student(data: Dictionary) -> bool:
	return _is_game_over_checkpoint_owned_by_current_identity(data) \
		and String(data.get("save_kind", "")) == "daily_time_limit" \
		and String(data.get("commit_trigger", "")) == "daily_time_limit" \
		and not String(data.get("save_commit_id", "")).strip_edges().is_empty()


func get_device_installation_id() -> String:
	if not device_installation_id.is_empty():
		return device_installation_id
	if FileAccess.file_exists(DEVICE_INSTALLATION_ID_PATH):
		var existing := FileAccess.open(DEVICE_INSTALLATION_ID_PATH, FileAccess.READ)
		if existing != null:
			device_installation_id = existing.get_as_text().strip_edges()
			existing.close()
	if device_installation_id.is_empty():
		var runtime_identity := OS.get_unique_id().strip_edges()
		if runtime_identity.is_empty():
			runtime_identity = "%s-%d-%d" % [OS.get_name().to_lower(), int(Time.get_unix_time_from_system()), Time.get_ticks_usec()]
		device_installation_id = "device-%s" % runtime_identity
		var created := FileAccess.open(DEVICE_INSTALLATION_ID_PATH, FileAccess.WRITE)
		if created != null:
			created.store_string(device_installation_id)
			created.close()
	return device_installation_id


func _generate_save_commit_id() -> String:
	var random_bytes := Crypto.new().generate_random_bytes(16)
	if random_bytes.size() != 16:
		return ""
	return "save:%s" % random_bytes.hex_encode()


func has_current_terms_acceptance(for_student_id: String = "") -> bool:
	var owner_id := for_student_id.strip_edges() if not for_student_id.strip_edges().is_empty() else student_id.strip_edges()
	if is_debug_terms_run() and not _terms_session_accepted:
		return false
	if owner_id.is_empty():
		return false
	var records := _read_terms_acceptance_records()
	var parsed: Variant = records.get(owner_id, {})
	if not (parsed is Dictionary):
		return false
	return String(parsed.get("student_id", "")).strip_edges() == owner_id \
			and String(parsed.get("device_installation_id", "")).strip_edges() == get_device_installation_id() \
			and String(parsed.get("terms_version", "")).strip_edges() == TERMS_VERSION \
			and not String(parsed.get("accepted_at", "")).strip_edges().is_empty()


func _read_terms_acceptance_records() -> Dictionary:
	if not FileAccess.file_exists(TERMS_ACCEPTANCE_PATH):
		return {}
	var file := FileAccess.open(TERMS_ACCEPTANCE_PATH, FileAccess.READ)
	if file == null:
		return {}
	var parsed: Variant = JSON.parse_string(file.get_as_text())
	file.close()
	if not (parsed is Dictionary):
		return {}
	if parsed.get("records", null) is Dictionary:
		return parsed.get("records", {})
	var legacy_student_id := String(parsed.get("student_id", "")).strip_edges()
	if legacy_student_id.is_empty():
		return {}
	return {legacy_student_id: parsed}


func is_debug_terms_run() -> bool:
	return OS.is_debug_build()


func has_terms_session_acceptance() -> bool:
	return _terms_session_accepted


func reset_terms_session_acceptance() -> void:
	_terms_session_accepted = false


func _read_terms_app_acceptance() -> Dictionary:
	var acceptance_path := _terms_app_acceptance_path()
	if not FileAccess.file_exists(acceptance_path):
		return {}
	var file := FileAccess.open(acceptance_path, FileAccess.READ)
	if file == null:
		return {}
	var parsed: Variant = JSON.parse_string(file.get_as_text())
	file.close()
	return parsed if parsed is Dictionary else {}


func get_terms_app_acceptance_student_id() -> String:
	var parsed := _read_terms_app_acceptance()
	return String(parsed.get("student_id", "")).strip_edges()


func has_current_terms_app_acceptance() -> bool:
	var parsed := _read_terms_app_acceptance()
	if parsed.is_empty():
		return false
	return String(parsed.get("device_installation_id", "")).strip_edges() == get_device_installation_id() and String(parsed.get("terms_version", "")).strip_edges() == TERMS_VERSION and not String(parsed.get("accepted_at", "")).strip_edges().is_empty()


func record_terms_app_acceptance() -> bool:
	var existing := _read_terms_app_acceptance()
	var existing_owner := String(existing.get("student_id", "")).strip_edges()
	var file := FileAccess.open(_terms_app_acceptance_path(), FileAccess.WRITE)
	if file == null:
		return false
	file.store_string(JSON.stringify({
		"device_installation_id": get_device_installation_id(),
		"terms_version": TERMS_VERSION,
		"accepted_at": _utc_timestamp(),
		"student_id": existing_owner,
	}))
	file.close()
	_terms_session_accepted = true
	return true


func bind_current_terms_acceptance_to_student(for_student_id: String) -> bool:
	var owner_id := for_student_id.strip_edges()
	if owner_id.is_empty() or not has_current_terms_app_acceptance():
		return false
	var existing := _read_terms_app_acceptance()
	var existing_owner := String(existing.get("student_id", "")).strip_edges()
	if not existing_owner.is_empty() and existing_owner != owner_id:
		return false
	if existing_owner.is_empty():
		var file := FileAccess.open(_terms_app_acceptance_path(), FileAccess.WRITE)
		if file == null:
			return false
		existing["student_id"] = owner_id
		file.store_string(JSON.stringify(existing))
		file.close()
	_terms_session_accepted = true
	return record_terms_acceptance(owner_id)


func set_terms_app_acceptance_path_for_qa(path: String) -> bool:
	if not OS.is_debug_build():
		return false
	var normalized := path.replace("\\", "/").strip_edges()
	if not normalized.begins_with("user://qa_test_artifacts/terms_startup_flow_test_") \
			or normalized.contains("/../") or normalized.ends_with("/"):
		return false
	_terms_app_acceptance_path_qa_override = normalized
	return true


func reset_terms_app_acceptance_path_for_qa() -> void:
	_terms_app_acceptance_path_qa_override = ""


func _terms_app_acceptance_path() -> String:
	return _terms_app_acceptance_path_qa_override if not _terms_app_acceptance_path_qa_override.is_empty() else TERMS_APP_ACCEPTANCE_PATH


func record_terms_acceptance(for_student_id: String = "") -> bool:
	var owner_id := for_student_id.strip_edges() if not for_student_id.strip_edges().is_empty() else student_id.strip_edges()
	if owner_id.is_empty():
		return false
	var records := _read_terms_acceptance_records()
	records[owner_id] = {
		"student_id": owner_id,
		"device_installation_id": get_device_installation_id(),
		"terms_version": TERMS_VERSION,
		"accepted_at": _utc_timestamp(),
	}
	var file := FileAccess.open(TERMS_ACCEPTANCE_PATH, FileAccess.WRITE)
	if file == null:
		return false
	file.store_string(JSON.stringify({"records": records}))
	file.close()
	return true


func _prepare_save_entry(data: Dictionary, save_path: String) -> Dictionary:
	var prepared := data.duplicate(true)
	prepared["save_path"] = save_path
	prepared["save_kind"] = String(prepared.get("save_kind", ""))
	prepared["player_name"] = String(prepared.get("player_name", "Unknown")).strip_edges()
	if String(prepared.get("player_name", "")).is_empty():
		prepared["player_name"] = "Unknown"
	prepared["gender"] = String(prepared.get("gender", "male")).to_lower()
	prepared["grade_level"] = String(prepared.get("grade_level", ""))
	prepared["current_quest"] = String(prepared.get("current_quest", DEFAULT_QUEST))
	prepared["save_date"] = String(prepared.get("save_date", "----/--/--"))
	prepared["save_time"] = String(prepared.get("save_time", "--:--:--"))
	prepared["save_timestamp"] = int(prepared.get("save_timestamp", 0))
	prepared["learning_cycle_version"] = maxi(0, int(prepared.get("learning_cycle_version", 0)))
	prepared["learning_cycle_started_at"] = String(prepared.get("learning_cycle_started_at", "")).strip_edges()
	var scene_path := _normalize_scene_path(String(prepared.get("scene_path", "")).strip_edges())
	if scene_path.is_empty():
		scene_path = START_SCENE_PATH
	prepared["scene_path"] = scene_path

	var load_error := _get_save_load_error(prepared)
	prepared["loadable"] = load_error.is_empty()
	prepared["save_valid"] = load_error.is_empty()
	prepared["save_error"] = load_error
	return prepared


func annotate_save_learning_cycle(data: Dictionary, descriptor: Dictionary) -> Dictionary:
	var prepared := _prepare_save_entry(data, String(data.get("save_path", "")))
	if not bool(prepared.get("loadable", false)):
		return prepared
	if not set_learning_cycle_descriptor_is_valid(descriptor):
		prepared["loadable"] = false
		prepared["save_valid"] = false
		prepared["save_error"] = "Unable to verify Learning Cycle. Connect to continue."
		return prepared
	var saved_version := maxi(0, int(prepared.get("learning_cycle_version", 0)))
	var current_version := maxi(0, int(descriptor.get("version", 0)))
	var is_manual_save := String(prepared.get("save_kind", "")) == "manual" \
			and int(prepared.get("manual_save_sequence", 0)) > 0
	var already_historical := bool(prepared.get("historical_replay_mode", false))
	if saved_version > current_version:
		prepared["loadable"] = false
		prepared["save_valid"] = false
		prepared["save_error"] = "Learning Cycle mismatch"
		return prepared
	if saved_version < current_version and not is_manual_save and not already_historical:
		prepared["loadable"] = false
		prepared["save_valid"] = false
		prepared["save_error"] = "Previous Learning Cycle"
		return prepared
	if saved_version < current_version and not already_historical:
		prepared["historical_replay_mode"] = true
		prepared["replay_origin_learning_cycle_version"] = saved_version
	elif already_historical:
		prepared["historical_replay_mode"] = true
		var replay_origin := int(prepared.get("replay_origin_learning_cycle_version", -1))
		prepared["replay_origin_learning_cycle_version"] = replay_origin if replay_origin >= 0 else saved_version
	else:
		prepared["historical_replay_mode"] = false
		prepared["replay_origin_learning_cycle_version"] = -1
	prepared["learning_cycle_version"] = current_version
	prepared["learning_cycle_started_at"] = String(descriptor.get("started_at", "")).strip_edges()
	if bool(prepared.get("historical_replay_mode", false)) or saved_version != current_version:
		prepared["pending_academic_results"] = []
		prepared["pending_academic_activities"] = []
	prepared["loadable"] = true
	prepared["save_valid"] = true
	prepared["save_error"] = ""
	return prepared


func set_learning_cycle_descriptor_is_valid(descriptor: Variant) -> bool:
	if not (descriptor is Dictionary):
		return false
	var raw_version: Variant = descriptor.get("version", null)
	return _normalize_learning_cycle_version(raw_version) != null


func _build_unavailable_save_entry(save_path: String, message: String) -> Dictionary:
	return {
		"save_path": save_path,
		"player_name": "Unknown",
		"gender": "male",
		"grade_level": "",
		"current_quest": DEFAULT_QUEST,
		"save_date": "----/--/--",
		"save_time": "--:--:--",
		"save_timestamp": 0,
		"scene_path": "",
		"loadable": false,
		"save_valid": false,
		"save_error": message,
	}


func _get_save_load_error(data: Dictionary) -> String:
	if not is_valid_existing_student_id(String(data.get("student_id", ""))):
		return "This save is missing a valid Student ID and cannot be loaded."
	if not is_valid_six_digit_id(String(data.get("parent_id", "")).strip_edges()):
		return "This save is missing a valid Parent ID and cannot be loaded."
	var scene_path := String(data.get("scene_path", "")).strip_edges()
	if scene_path.is_empty() or not ResourceLoader.exists(scene_path):
		return "This save references an unavailable game scene and cannot be loaded."
	return ""


func _validated_save_path(path: String) -> String:
	var requested_path := path.strip_edges()
	var save_prefix := get_save_directory() + "/"
	if not requested_path.begins_with(save_prefix):
		return ""

	var file_name := requested_path.get_file()
	var relative_path := requested_path.substr(save_prefix.length())
	if file_name.is_empty() or file_name != relative_path or not file_name.ends_with(".json"):
		return ""

	return save_prefix + file_name


func _dictionary_to_vector2(value: Variant) -> Vector2:
	if value is Dictionary:
		return Vector2(float(value.get("x", 0.0)), float(value.get("y", 0.0)))

	return Vector2.ZERO


func _clear_resume_state() -> void:
	_resume_on_next_scene_load = false
	_resume_scene_path = ""
	_resume_player_position = Vector2.ZERO
	_resume_facing_direction = ""


func _clear_battle_state() -> void:
	battle_active = false
	current_battle_enemy_path = NodePath()
	_current_battle_enemy = null


func _sort_saves_desc(a: Dictionary, b: Dictionary) -> bool:
	var a_timestamp := int(a.get("save_timestamp", 0))
	var b_timestamp := int(b.get("save_timestamp", 0))
	if a_timestamp != b_timestamp:
		return a_timestamp > b_timestamp

	# Timestamp is authoritative for current saves. Date/time remains the
	# truthful fallback for legacy entries or same-second saves.
	var a_date_time := "%sT%s" % [
		String(a.get("save_date", "")).strip_edges(),
		String(a.get("save_time", "")).strip_edges()
	]
	var b_date_time := "%sT%s" % [
		String(b.get("save_date", "")).strip_edges(),
		String(b.get("save_time", "")).strip_edges()
	]
	if a_date_time != b_date_time:
		return a_date_time > b_date_time
	return String(a.get("save_path", "")) > String(b.get("save_path", ""))


func _sort_manual_saves_asc(a: Dictionary, b: Dictionary) -> bool:
	var a_sequence := int(a.get("manual_save_sequence", 0))
	var b_sequence := int(b.get("manual_save_sequence", 0))
	if a_sequence != b_sequence:
		return a_sequence < b_sequence
	var a_timestamp := int(a.get("save_timestamp", 0))
	var b_timestamp := int(b.get("save_timestamp", 0))
	if a_timestamp != b_timestamp:
		return a_timestamp < b_timestamp
	return String(a.get("save_path", "")) < String(b.get("save_path", ""))


func _sort_visible_saves(a: Dictionary, b: Dictionary) -> bool:
	var a_kind := String(a.get("save_kind", ""))
	var b_kind := String(b.get("save_kind", ""))
	if a_kind != b_kind:
		return a_kind == "manual"
	if a_kind == "manual":
		return _sort_manual_saves_asc(a, b)
	return int(a.get("save_timestamp", 0)) > int(b.get("save_timestamp", 0))
