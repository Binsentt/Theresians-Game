extends Node

const DIALOGUE_SCENE := preload("res://ui/progression_dialogue_overlay.tscn")
const DIALOGUE_PAGINATOR := preload("res://scripts/dialogue_paginator.gd")

var _checks := 0
var _failures: Array[String] = []


func _ready() -> void:
	call_deferred("_run")


func _expect(condition: bool, label: String) -> void:
	_checks += 1
	if not condition:
		_failures.append(label)
		push_error(label)


func _run() -> void:
	var dialogue := DIALOGUE_SCENE.instantiate() as CanvasLayer
	add_child(dialogue)
	await get_tree().process_frame
	await get_tree().process_frame
	var panel := dialogue.get_node("DialoguePanel") as Control
	var label := dialogue.get_node("DialoguePanel/DialogueLabel") as Label
	var nameplate := dialogue.get_node_or_null("DialoguePanel/DialogueNameplate") as PanelContainer
	var viewport := get_viewport().get_visible_rect().size
	var rect := panel.get_global_rect()
	_expect(absf(rect.size.y / viewport.y - 0.20) <= 0.02, "dialogue frame remains a compact fixed-height panel near the bottom")
	_expect(absf(rect.position.x / viewport.x - 0.055) <= 0.01, "dialogue frame uses the approved left-side placement")
	_expect(absf(rect.end.x / viewport.x - 0.725) <= 0.01, "dialogue frame ends before the ACT-side clearance zone")
	_expect(label.horizontal_alignment == HORIZONTAL_ALIGNMENT_LEFT, "dialogue body is left aligned")
	_expect(nameplate != null and nameplate.get_node_or_null("SpeakerNameLabel") is Label, "speaker name uses a separate framed nameplate")
	_expect(dialogue.get_node_or_null("DialoguePanel/ContinuePrompt") == null, "dialogue panel does not contain an ACT/TAP instruction")
	var long_text := "Ada thanks the traveler for helping the village, restoring the road, and protecting everyone. "
	long_text += "The villagers are grateful and will remember the journey. ".repeat(4)
	dialogue.show_lines([long_text], "Ada")
	await get_tree().process_frame
	await get_tree().process_frame
	var pages: Array = dialogue.get("_lines")
	_expect(pages.size() > 1, "long authored dialogue is divided into multiple fixed-panel pages")
	_expect(DIALOGUE_PAGINATOR.normalize_pages(pages) == long_text.strip_edges(), "pagination preserves every dialogue word in its original order")
	if not pages.is_empty():
		_expect(label.text == pages[0], "first page is rendered before input advances dialogue")
		for page_index in range(pages.size()):
			dialogue.call("_advance_once")
			await get_tree().process_frame
		_expect(not panel.visible, "last dialogue page closes through the existing deliberate interaction path")
	if is_instance_valid(dialogue):
		dialogue.queue_free()
	await get_tree().process_frame
	print("DIALOGUE_LAYOUT_CONTRACT_TEST checks=%d failed=%d" % [_checks, _failures.size()])
	get_tree().quit(1 if not _failures.is_empty() else 0)
