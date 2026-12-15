extends CharacterBody2D

@export var speed = 20
@export var move_time = 3.0

var timer = 0.0
var triggered = false
var step = 0
var _tutorial_activity_completed = false

@onready var panel: Control = get_parent().get_node_or_null("CanvasLayer/Panel") as Control
@onready var label = panel.get_node("TextLabel")
@onready var image = panel.get_node("Image")
@onready var audio = $AudioStreamPlayer2D

func _ready():
	panel.visible = false
	var next_button := panel.get_node_or_null("Button") as Button
	if next_button != null:
		next_button.visible = false
		next_button.disabled = true
		next_button.mouse_filter = Control.MOUSE_FILTER_IGNORE
		next_button.focus_mode = Control.FOCUS_NONE
	if not GameState.is_tutorial_active():
		hide_npc()
func _physics_process(delta):
	if timer < move_time:
		velocity = Vector2.UP * speed
		timer += delta
	else:
		velocity = Vector2.ZERO

		if not triggered:
			triggered = true
			start_tutorial()

	move_and_slide()


# 👉 START
func start_tutorial():
	if not GameState.is_tutorial_active():
		return
	panel.visible = true
	step = 0
	show_step()
	InteractionManager.register(self)


func can_interact() -> bool:
	return GameState.is_tutorial_active() and panel.visible


func interact() -> bool:
	if not can_interact():
		return false
	next_step()
	return true


func get_interaction_position() -> Vector2:
	return global_position


func get_interaction_priority() -> int:
	return 100


func _exit_tree() -> void:
	InteractionManager.unregister(self)


# 👉 SHOW CURRENT STEP
func show_step():
	if step == 0:
		label.text = "Welcome, student. I will teach you how to play and prepare you for your journey."

		audio.stream = preload("res://audio/teacher1.mp3")
	if step == 1:
		label.text = "Use T pad buttons to move."
		image.texture = preload("res://Images/move.png")
		audio.stream = preload("res://audio/move.mp3")

	elif step == 2:
		label.text = "Press interact button to interact."
		image.texture = preload("res://Images/interact.png")
		audio.stream = preload("res://audio/interact.mp3")

	elif step == 3:
		label.text = "Answer math questions to progress."
		image.texture = preload("res://Images/quiz.png")
		audio.stream = preload("res://audio/quiz.mp3")

	elif step == 4:
		label.text = "You only have three chances to answer incorrectly.If you fail, you must repeat the challenge."
		audio.stream = preload("res://audio/last.mp3")

	elif step == 5:
		label.text = "Well done! You have completed the Quest."
		image.texture = preload("res://Images/completed.png")
		audio.stream = preload("res://audio/completed.mp3")

	elif step == 6:
		label.text = "You have unlocked your first quest.Oakleaf Village is now open for exploration."
		audio.stream = preload("res://audio/quest.mp3")

	elif step == 7:
		label.text = "AFTER TUTORIAL. Come to my house and talk to me"
		audio.stream = preload("res://audio/come.mp3")

		image.texture = null

	audio.play()


# 👉 NEXT BUTTON
func next_step():
	step += 1

	if step > 7:
		if not _tutorial_activity_completed:
			_tutorial_activity_completed = GameState.complete_tutorial_activity()
		panel.visible = false
		hide_npc()
	else:
		show_step()

func hide_npc():
	print("Hiding full NPCTeacher")
	InteractionManager.unregister(self)

	# stop logic
	set_physics_process(false)
	set_process(false)

	# disable collision
	var col = get_node_or_null("CollisionShape2D")
	if col:
		col.set_deferred("disabled", true)

	# hide ALL children visually
	for child in get_children():
		if child is CanvasItem:
			child.hide()

	# hide root last
	hide()

func _on_button_pressed() -> void:
	next_step() # Replace with function body.
