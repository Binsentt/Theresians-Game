extends Node

const QUEST_UI_SCRIPT := preload("res://world/QuestUI.gd")
const TEACHER_INTERACTION_SCRIPT := preload("res://scripts/teacher_task_interaction.gd")
const BANDIT_ADAPTER_SCRIPT := preload("res://scripts/task_dialogue_adapter.gd")

var _failures: Array[String] = []


class BanditDialogueStub extends Node:
    signal release_requested

    var calls := 0
    var speaker_name := ""

    func show_completed_with_dialogue(value: String = "") -> void:
        calls += 1
        speaker_name = value
        await release_requested


class TeacherDialogueStub extends Node:
    signal release_requested

    var calls := 0

    func play_teacher_dialogue() -> void:
        calls += 1
        GameState.current_task_index += 1
        await release_requested


func _ready() -> void:
    call_deferred("_run")


func _run() -> void:
    var original_mode := GameState.get_mode()
    var original_task_index := GameState.current_task_index
    var manager := get_tree().root.get_node_or_null("QuestNotificationManager")
    _expect(manager != null, "QuestNotificationManager autoload must be available.")

    if manager != null:
        _exercise_notification_contract(manager)

    await _exercise_dialogue_contract()
    _exercise_scene_contracts(manager)

    GameState.set_mode(original_mode)
    GameState.current_task_index = original_task_index
    # The notification manager deliberately uses timers for presentation-only
    # panels. Cancel its final fixture and let any suspended notification task
    # resume before the test runner exits.
    if manager != null and manager.has_method("_on_progression_session_reset"):
        manager.call("_on_progression_session_reset", "quest_dialogue_test_cleanup")
    await get_tree().create_timer(3.3).timeout
    await get_tree().process_frame

    var result_file := FileAccess.open("user://quest_presentation_dialogue_regression_test_result.json", FileAccess.WRITE)
    if result_file != null:
        result_file.store_string(JSON.stringify({"passed": _failures.is_empty(), "failures": _failures}))
        result_file.close()

    if _failures.is_empty():
        print("quest_presentation_dialogue_regression_test: PASS")
        get_tree().quit(0)
        return

    for failure in _failures:
        push_error(failure)
    get_tree().quit(1)


func _exercise_notification_contract(manager: Node) -> void:
    _expect(
        manager.has_method("show_task_trigger"),
        "Task Trigger API must exist for the approved New Objective presentation."
    )
    _expect(
        manager.has_method("get_active_notification_key"),
        "Notification manager must expose the active stable key for regression coverage."
    )
    _expect(
        manager.has_method("get_pending_notification_count"),
        "Notification manager must expose the queued count for regression coverage."
    )

    if not (
        manager.has_method("show_task_trigger")
        and manager.has_method("get_active_notification_key")
        and manager.has_method("get_pending_notification_count")
    ):
        return

    var notification_layer := manager.get_node_or_null("QuestNotificationLayer")
    var trigger_panel := manager.get_node_or_null("QuestNotificationLayer/TaskTriggerPanel") as Control
    var complete_panel := manager.get_node_or_null("QuestNotificationLayer/TaskCompletePanel") as Control
    _expect(notification_layer != null, "The existing manager owns the only notification CanvasLayer.")
    _expect(trigger_panel != null and complete_panel != null, "Task Trigger and Task Complete use separate panel instances.")
    _expect(
        trigger_panel != null and complete_panel != null
            and trigger_panel.mouse_filter == Control.MOUSE_FILTER_IGNORE
            and complete_panel.mouse_filter == Control.MOUSE_FILTER_IGNORE,
        "Nonblocking notification panels must ignore pointer input."
    )

    GameState.set_mode(GameState.GameMode.EXPLORATION)
    var task_before := GameState.current_task_index
    manager.call(
        "show_task_trigger",
        "Task 1",
        "Talk to the Teacher",
        "quest:main:task:0:arrival",
        "res://Images/NPC.jpg"
    )
    _expect(
        GameState.get_mode() == GameState.GameMode.EXPLORATION,
        "Task Trigger notification must not enter DIALOGUE mode."
    )
    _expect(
        GameState.current_task_index == task_before,
        "Task Trigger notification must not advance quest state."
    )
    _expect(
        String(manager.call("get_active_notification_key")) == "quest:main:task:0:arrival",
        "Task Trigger must become the active stable-key notification."
    )
    var layout_frames := 0
    while trigger_panel != null and not trigger_panel.visible and layout_frames < 8:
        await get_tree().process_frame
        layout_frames += 1
    await get_tree().process_frame
    await get_tree().process_frame
    _exercise_compact_trigger_layout(trigger_panel)

    manager.call(
        "show_task_trigger",
        "Task 1",
        "Talk to the Teacher",
        "quest:main:task:0:arrival",
        "res://Images/NPC.jpg"
    )
    _expect(
        int(manager.call("get_pending_notification_count")) == 0,
        "An active Task Trigger duplicate must not be queued."
    )

    GameState.progression_session_reset.emit("quest_presentation_test_before_queue")
    await get_tree().process_frame
    _expect(
        String(manager.call("get_active_notification_key")) == "",
        "A progression reset must clear an active quest notification."
    )

    GameState.set_mode(GameState.GameMode.DIALOGUE)
    manager.call(
        "show_task_completed",
        "Task 3 Complete",
        "Battle completed",
        "quest:main:task:2:complete"
    )
    _expect(
        GameState.get_mode() == GameState.GameMode.DIALOGUE,
        "Task Complete notification must not change the active dialogue mode."
    )
    _expect(
        int(manager.call("get_pending_notification_count")) == 1,
        "Task Complete must queue while dialogue is active."
    )

    manager.call(
        "show_task_completed",
        "Task 3 Complete",
        "Battle completed",
        "quest:main:task:2:complete"
    )
    _expect(
        int(manager.call("get_pending_notification_count")) == 1,
        "A queued Task Complete duplicate must not be queued twice."
    )

    GameState.set_mode(GameState.GameMode.EXPLORATION)
    await get_tree().process_frame
    _expect(
        String(manager.call("get_active_notification_key")) == "quest:main:task:2:complete",
        "Queued Task Complete must appear after EXPLORATION resumes."
    )

    GameState.set_mode(GameState.GameMode.DIALOGUE)
    manager.call(
        "show_task_completed",
        "Task 3 Complete",
        "Battle completed",
        "quest:main:task:2:stale"
    )
    GameState.progression_session_reset.emit("quest_presentation_test")
    GameState.set_mode(GameState.GameMode.EXPLORATION)
    await get_tree().process_frame
    _expect(
        int(manager.call("get_pending_notification_count")) == 0,
        "A progression reset must discard stale queued notifications."
    )


func _exercise_compact_trigger_layout(trigger_panel: Control) -> void:
    var portrait := trigger_panel.get_node_or_null("TaskTriggerContent/PortraitSlot/Portrait") as TextureRect if trigger_panel != null else null
    var headline := trigger_panel.get_node_or_null("TaskTriggerContent/TaskTriggerLabels/Headline") as Label if trigger_panel != null else null
    var body := trigger_panel.get_node_or_null("TaskTriggerContent/TaskTriggerLabels/Body") as Label if trigger_panel != null else null
    _expect(
        trigger_panel != null and is_equal_approx(trigger_panel.size.y, 96.0),
        "Task Trigger must retain its compact 96px panel height when NPC.jpg is present."
    )
    _expect(
        portrait != null and portrait.visible and portrait.size.x <= 72.0 and portrait.size.y <= 72.0,
        "The NPC portrait must be visible but constrained to the compact notification slot."
    )
    if trigger_panel != null and portrait != null:
        var panel_rect := trigger_panel.get_global_rect()
        var portrait_rect := portrait.get_global_rect()
        _expect(
            panel_rect.encloses(portrait_rect),
            "The Task Trigger portrait must remain entirely inside the notification panel."
        )
        var viewport_size := get_viewport().get_visible_rect().size
        _expect(
            is_equal_approx(panel_rect.get_center().x, viewport_size.x * 0.5)
                and is_equal_approx(viewport_size.y - panel_rect.end.y, 28.0),
            "Teacher portrait task trigger must sit bottom-center with a safe viewport margin."
        )
    _expect(
        headline != null and body != null
            and headline.visible and body.visible
            and not headline.text.is_empty() and not body.text.is_empty()
            and headline.size.y > 0.0 and body.size.y > 0.0,
        "Task Trigger headline and objective text must remain visibly laid out with the portrait."
    )


func _exercise_dialogue_contract() -> void:
    var canvas_layer := CanvasLayer.new()
    canvas_layer.name = "DialogueTestCanvas"

    var dialogue_panel := PanelContainer.new()
    dialogue_panel.name = "DialoguePanel"
    dialogue_panel.visible = false
    var dialogue_label := Label.new()
    dialogue_label.name = "DialogueLabel"
    dialogue_panel.add_child(dialogue_label)
    canvas_layer.add_child(dialogue_panel)

    var quest_ui := QUEST_UI_SCRIPT.new() as Panel
    quest_ui.name = "Panel"
    canvas_layer.add_child(quest_ui)
    get_tree().root.add_child(canvas_layer)
    await get_tree().process_frame

    _expect(
        quest_ui.has_method("begin_dialogue"),
        "QuestUI must expose one deliberate dialogue session API."
    )
    _expect(
        quest_ui.has_method("get_dialogue_line_index"),
        "QuestUI must expose dialogue line state for regression coverage."
    )

    if quest_ui.has_method("begin_dialogue") and quest_ui.has_method("get_dialogue_line_index"):
        # Reproduce the real interaction ordering: the opening press begins an
        # interaction, entering DIALOGUE clears that held mobile state, then
        # line one is rendered. The original press cannot consume line one.
        GameState.set_mode(GameState.GameMode.EXPLORATION)
        InputManager.set_mobile_interact_pressed(true)
        GameState.set_mode(GameState.GameMode.DIALOGUE)
        quest_ui.call("begin_dialogue", ["Line 1", "Line 2"])
        # begin_dialogue waits for layout to settle before rendering. Wait for
        # that asynchronous first render, with a finite bound, before checking
        # that the opening press did not also consume the line.
        for _frame in range(8):
            if not String(dialogue_label.text).is_empty():
                break
            await get_tree().process_frame
        _expect(dialogue_panel.visible, "Opening dialogue must show the one shared DialoguePanel.")
        _expect(
            String(dialogue_label.text) == "Line 1...",
            "The opening Interact action must render the first line with its non-final continuation marker."
        )
        _expect(
            int(quest_ui.call("get_dialogue_line_index")) == 0,
            "The opening Interact action must not consume line 1."
        )

        await get_tree().process_frame
        await get_tree().process_frame
        _expect(
            int(quest_ui.call("get_dialogue_line_index")) == 0,
            "Held Interact must not skip the opening dialogue line."
        )

        InputManager.set_mobile_interact_pressed(false)
        await get_tree().process_frame
        InputManager.set_mobile_interact_pressed(true)
        await get_tree().process_frame
        _expect(
            int(quest_ui.call("get_dialogue_line_index")) == 1,
            "One deliberate Interact edge must advance exactly one dialogue line."
        )

        await get_tree().process_frame
        _expect(
            int(quest_ui.call("get_dialogue_line_index")) == 1,
            "A held advancing press must not skip a second dialogue line."
        )

        InputManager.set_mobile_interact_pressed(false)
        await get_tree().process_frame
        InputManager.set_mobile_interact_pressed(true)
        await get_tree().process_frame
        _expect(
            not dialogue_panel.visible,
            "The final deliberate Interact press must close DialoguePanel once."
        )
        InputManager.set_mobile_interact_pressed(false)

        await _exercise_adapter_guards(canvas_layer)

    canvas_layer.queue_free()
    await get_tree().process_frame
    InputManager.clear_mobile_state()


func _exercise_adapter_guards(canvas_layer: CanvasLayer) -> void:
    var teacher_ui := TeacherDialogueStub.new()
    teacher_ui.name = "TeacherQuestUI"
    canvas_layer.add_child(teacher_ui)

    var teacher := TEACHER_INTERACTION_SCRIPT.new()
    teacher.quest_ui_path = NodePath("../TeacherQuestUI")
    canvas_layer.add_child(teacher)
    GameState.current_task_index = 1
    GameState.set_mode(GameState.GameMode.EXPLORATION)
    await get_tree().process_frame

    _expect(teacher.interact(), "Teacher interaction must start once while exploring.")
    _expect(
        not teacher.interact(),
        "Teacher interaction must reject a second input while dialogue is active."
    )
    teacher_ui.release_requested.emit()
    await get_tree().process_frame
    _expect(
        GameState.current_task_index == 2,
        "Teacher dialogue completion must advance the quest exactly once."
    )
    _expect(
        teacher_ui.calls == 1,
        "Teacher adapter must invoke its existing continuation exactly once."
    )

    var bandit_ui := BanditDialogueStub.new()
    bandit_ui.name = "BanditQuestUI"
    canvas_layer.add_child(bandit_ui)

    var bandit := BANDIT_ADAPTER_SCRIPT.new()
    bandit.quest_ui_path = NodePath("../BanditQuestUI")
    bandit.require_task_index = 2
    canvas_layer.add_child(bandit)
    GameState.current_task_index = 2
    GameState.set_mode(GameState.GameMode.EXPLORATION)
    await get_tree().process_frame

    _expect(bandit.interact(), "Bandit dialogue must start once while exploring.")
    _expect(
        not bandit.interact(),
        "Bandit dialogue must reject a second activation while its session is active."
    )
    bandit_ui.release_requested.emit()
    await get_tree().process_frame
    _expect(
        bandit_ui.calls == 1,
        "Bandit dialogue adapter must invoke the existing battle continuation once."
    )
    _expect(
        bandit_ui.speaker_name == bandit.speaker_name,
        "Bandit dialogue adapter passes its assigned role name to the dialogue host."
    )

    teacher.queue_free()
    teacher_ui.queue_free()
    bandit.queue_free()
    bandit_ui.queue_free()


func _exercise_scene_contracts(_manager: Node) -> void:
    var oak_leaf_source := _read_source("res://scenes/oak_leaf_village.tscn")
    var greeting_source := _read_source("res://NPC/Npc/old_adult_women_Dialog.gd")
    var task_adapter_source := _read_source("res://scripts/task_dialogue_adapter.gd")
    _expect(
        oak_leaf_source.count("[node name=\"DialoguePanel\" type=\"Panel\" parent=\"CanvasLayer\"") == 1,
        "Oak Leaf must contain exactly one shared Panel-based DialoguePanel."
    )
    _expect(
        not oak_leaf_source.contains("TeacherTriggerPortrait"),
        "The old top-right Teacher portrait path must be removed from Oak Leaf."
    )
    _expect(
        oak_leaf_source.contains("[node name=\"QuestText\" type=\"Label\" parent=\"CanvasLayer/Panel\"")
            and oak_leaf_source.contains("[node name=\"DialoguePanel\" type=\"Panel\" parent=\"CanvasLayer\""),
        "The legacy Panel-based QuestUI bridge and one DialoguePanel must remain separate."
    )

    var hud_source := _read_source("res://ui/game_hud.tscn")
    _expect(
        hud_source.contains("CurrentQuest") or hud_source.contains("Quest"),
        "The existing GameHUD Current Quest presentation remains the persistent objective owner."
    )
    var mobile_source := _read_source("res://ui/mobile_controls.tscn")
    var mobile_scene := load("res://ui/mobile_controls.tscn").instantiate() as CanvasLayer
    var movement_buttons := mobile_scene.get_node_or_null("Root/MovementMargin/MovementBox") as Control
    var action_button := mobile_scene.get_node_or_null("Root/ActionMargin/ActionButton") as Control
    _expect(
        mobile_source.contains("ActionButton") and movement_buttons != null and action_button != null,
        "The approved D-pad and Interact controls remain present without background panels."
    )
    _expect(
        mobile_scene.get_node_or_null("Root/MovementMargin/MovementPanel") == null
            and mobile_scene.get_node_or_null("Root/ActionMargin/ActionPanel") == null,
        "The owner-approved transparent D-pad and ACT wrapper panels remain removed."
    )
    mobile_scene.free()
    _expect(
        greeting_source.contains("func show_dialogue_timed()")
            and greeting_source.contains("await quest_ui.begin_dialogue([greeting_message], npc_display_name)"),
        "Existing NPC greeting wiring must retain its public entry point and use the shared deliberate-input dialogue flow."
    )
    _expect(
        task_adapter_source.contains("@export var speaker_name: String = \"\"")
            and task_adapter_source.contains("await quest_ui.show_completed_with_dialogue(speaker_name)")
            and oak_leaf_source.contains("speaker_name = \"Bandit\""),
        "The first Bandit interaction must pass its role-based speaker name into the shared dialogue panel."
    )


func _read_source(path: String) -> String:
    return FileAccess.get_file_as_string(path) if FileAccess.file_exists(path) else ""


func _expect(condition: bool, message: String) -> void:
    if not condition:
        _failures.append(message)
