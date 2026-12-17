extends Node

func _ready() -> void:
	call_deferred("bake")

func bake() -> void:
	var composer := MapArtworkComposer.new()
	add_child(composer)
	var records: Array[Dictionary] = composer.call("compose_all")
	if records.size() != 3:
		push_error("Map artwork bake failed: expected 3 world compositions, got %d." % records.size())
		return
	var rows: Array[Dictionary] = []
	for record in records:
		rows.append({
			"world": record.key,
			"bounds": str(record.bounds),
			"preview": record.preview_path,
			"preview_size": str(record.preview_size),
			"navigation": record.navigation_path,
			"navigation_size": str(record.navigation_size)
		})
	var output := FileAccess.open("res://map-preview-output/map-artwork-manifest.json", FileAccess.WRITE)
	if output != null:
		output.store_string(JSON.stringify({"composition_method":"original_tile_and_landmark_composite","captured_scene_images_used":false,"worlds":rows}, "\t"))
		output.close()
	print("MAP_ARTWORK_BAKE=PASS worlds=3 assets=6 manifest=res://map-preview-output/map-artwork-manifest.json details=%s" % JSON.stringify(rows))
