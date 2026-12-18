extends SceneTree

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var composer := MapArtworkComposer.new()
	root.add_child(composer)
	var records: Array[Dictionary] = composer.compose_all()
	if records.size() != 3:
		push_error("MAP_ARTWORK_BAKE=FAIL reason=world_count expected=3 actual=%d" % records.size())
		quit(1)
		return
	var summaries: Array[Dictionary] = []
	for entry in records:
		summaries.append({"key":entry.key,"bounds":str(entry.bounds),"preview":entry.preview_path,"navigation":entry.navigation_path})
	print("MAP_ARTWORK_BAKE=PASS count=%d summaries=%s" % [summaries.size(), JSON.stringify(summaries)])
	quit(0)
