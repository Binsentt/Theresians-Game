extends RefCounted

const MAP_ARTWORK_COMPOSER := preload("res://tools/map_artwork_composer.gd")
const MAX_IMAGE_EDGE := 768


static func compose(scene_root: Node2D) -> Dictionary:
	if scene_root == null:
		return {}
	var bounds_reader := MAP_ARTWORK_COMPOSER.new()
	var bounds: Rect2 = bounds_reader._world_bounds(scene_root)
	bounds_reader.free()
	if bounds.size.x <= 0.0 or bounds.size.y <= 0.0:
		return {}
	bounds = bounds.grow(6.0)
	var image_scale := minf(1.0, float(MAX_IMAGE_EDGE) / maxf(bounds.size.x, bounds.size.y))
	var image_size := Vector2i(
		maxi(32, ceili(bounds.size.x * image_scale)),
		maxi(32, ceili(bounds.size.y * image_scale))
	)
	var image := Image.create(image_size.x, image_size.y, false, Image.FORMAT_RGBA8)
	image.fill(Color("#18283a"))
	var layers := scene_root.find_children("*", "TileMapLayer", true, false)
	layers.sort_custom(func(a: Node, b: Node) -> bool: return _layer_order(a) < _layer_order(b))
	for node in layers:
		_draw_tile_layer(image, node as TileMapLayer, bounds, image_scale)
	_draw_static_sprites(image, scene_root, bounds, image_scale)
	var exit_node := scene_root.find_child("ExitDoor", true, false) as Node2D
	if exit_node == null:
		exit_node = scene_root.find_child("Interior-House Door", true, false) as Node2D
	var label := _interior_label(scene_root.scene_file_path)
	return {
		"texture": ImageTexture.create_from_image(image),
		"bounds": bounds,
		"world_key": _parent_world_key(scene_root.scene_file_path),
		"label": label,
		"exit_position": exit_node.global_position if exit_node != null else Vector2.INF,
		"has_exit": exit_node != null,
		"image_size": image_size,
	}


static func _layer_order(layer: Node) -> int:
	var key := String(layer.name).to_lower()
	if key.contains("floor") or key.contains("ground"):
		return 0
	if key.contains("wall"):
		return 2
	return 1


static func _draw_tile_layer(image: Image, layer: TileMapLayer, bounds: Rect2, image_scale: float) -> void:
	if layer == null or layer.tile_set == null:
		return
	var source_images: Dictionary = {}
	var tile_size := Vector2(layer.tile_set.tile_size) * layer.global_scale.abs()
	var draw_size := Vector2i(maxi(1, roundi(tile_size.x * image_scale)), maxi(1, roundi(tile_size.y * image_scale)))
	for cell: Vector2i in layer.get_used_cells():
		var source_id := layer.get_cell_source_id(cell)
		var atlas_coords := layer.get_cell_atlas_coords(cell)
		var alternative := layer.get_cell_alternative_tile(cell)
		var source := layer.tile_set.get_source(source_id)
		var tile_image: Image
		var source_rect := Rect2i()
		if source is TileSetAtlasSource:
			var atlas := source as TileSetAtlasSource
			var texture := atlas.texture
			if texture != null:
				var image_key := texture.resource_path if not texture.resource_path.is_empty() else str(texture.get_instance_id())
				if not source_images.has(image_key):
					source_images[image_key] = texture.get_image()
				var atlas_image := source_images[image_key] as Image
				if atlas_image != null and not atlas_image.is_empty():
					source_rect = atlas.get_tile_texture_region(atlas_coords, alternative)
					if source_rect.size.x > 0 and source_rect.size.y > 0:
						tile_image = atlas_image.get_region(source_rect)
		if tile_image != null and not tile_image.is_empty():
			var data: TileData = null
			if source is TileSetAtlasSource:
				data = (source as TileSetAtlasSource).get_tile_data(atlas_coords, alternative)
			if data != null:
				if data.transpose:
					tile_image.transpose()
				if data.flip_h:
					tile_image.flip_x()
				if data.flip_v:
					tile_image.flip_y()
			tile_image.resize(draw_size.x, draw_size.y, Image.INTERPOLATE_NEAREST)
			var center := layer.to_global(layer.map_to_local(cell))
			var destination := Vector2i(((center - bounds.position) * image_scale - Vector2(draw_size) * 0.5).round())
			image.blend_rect(tile_image, Rect2i(Vector2i.ZERO, tile_image.get_size()), destination)
		else:
			var fallback := Color("#b88b48") if _layer_order(layer) == 2 else Color("#425b68")
			var center := layer.to_global(layer.map_to_local(cell))
			var destination := Vector2i(((center - bounds.position) * image_scale - Vector2(draw_size) * 0.5).round())
			image.fill_rect(Rect2i(destination, draw_size), fallback)


static func _draw_static_sprites(image: Image, scene_root: Node2D, bounds: Rect2, image_scale: float) -> void:
	for node in scene_root.find_children("*", "Sprite2D", true, false):
		var sprite := node as Sprite2D
		if sprite == null or sprite.texture == null or _has_dynamic_actor_parent(sprite):
			continue
		var texture_image := sprite.texture.get_image()
		if texture_image == null or texture_image.is_empty():
			continue
		var source_rect: Rect2i
		if sprite.region_enabled:
			source_rect = Rect2i(sprite.region_rect)
		else:
			var frames := Vector2i(maxi(1, sprite.hframes), maxi(1, sprite.vframes))
			var frame_size := Vector2i(floori(float(texture_image.get_width()) / float(frames.x)), floori(float(texture_image.get_height()) / float(frames.y)))
			var frame_position := Vector2i(sprite.frame_coords.x * frame_size.x, sprite.frame_coords.y * frame_size.y)
			source_rect = Rect2i(frame_position, frame_size)
		if source_rect.size.x <= 0 or source_rect.size.y <= 0:
			continue
		var sprite_image := texture_image.get_region(source_rect)
		var scale := sprite.global_scale.abs() * image_scale
		var draw_size := Vector2i(maxi(1, roundi(source_rect.size.x * scale.x)), maxi(1, roundi(source_rect.size.y * scale.y)))
		if draw_size.x > 256 or draw_size.y > 256:
			continue
		sprite_image.resize(draw_size.x, draw_size.y, Image.INTERPOLATE_NEAREST)
		if sprite.flip_h:
			sprite_image.flip_x()
		if sprite.flip_v:
			sprite_image.flip_y()
		var sprite_center := sprite.global_position + sprite.global_transform.basis_xform(sprite.offset)
		var destination := Vector2i(((sprite_center - bounds.position) * image_scale - Vector2(draw_size) * 0.5).round())
		image.blend_rect(sprite_image, Rect2i(Vector2i.ZERO, sprite_image.get_size()), destination)


static func _has_dynamic_actor_parent(node: Node) -> bool:
	var ancestor := node.get_parent()
	while ancestor != null:
		if ancestor is CharacterBody2D or ancestor is AnimatableBody2D:
			return true
		ancestor = ancestor.get_parent()
	return false


static func _interior_label(scene_path: String) -> String:
	match scene_path.replace("\\", "/").to_lower():
		"res://interiors/player_house.tscn": return "PLAYER HOUSE"
		"res://interiors/npc_house.tscn": return "NPC HOUSE"
		"res://interiors/teacher_house.tscn": return "TEACHER HOUSE"
		"res://interiors/school.tscn": return "SCHOOL"
		"res://interiors/hotel.tscn": return "HOTEL"
	return scene_path.get_file().get_basename().replace("_", " ").to_upper()


static func _parent_world_key(scene_path: String) -> String:
	var normalized := scene_path.replace("\\", "/").to_lower()
	if normalized in ["res://interiors/player_house.tscn", "res://interiors/npc_house.tscn", "res://interiors/teacher_house.tscn"]:
		return "oakleaf"
	if normalized in ["res://interiors/school.tscn", "res://interiors/hotel.tscn"]:
		return "city_of_knowledge"
	return ""
