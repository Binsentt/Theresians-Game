extends Node
class_name MapArtworkComposer

const PAPER := Color("#d8c58f")
const PAPER_SHADE := Color("#b89b5b")
const NAVY := Color("#14294a")
const GOLD := Color("#c78f2c")

const WORLD_SPECS: Array[Dictionary] = [
	{"key":"oakleaf", "name":"Oakleaf Village", "scene":"res://scenes/oak_leaf_village.tscn", "preview":"res://art/maps/oakleaf-world-preview.png", "navigation":"res://art/maps/oakleaf-navigation-map.png"},
	{"key":"city_of_knowledge", "name":"City of Knowledge", "scene":"res://scenes/city_of_knowledge.tscn", "preview":"res://art/maps/city-of-knowledge-world-preview.png", "navigation":"res://art/maps/city-of-knowledge-navigation-map.png"},
	{"key":"pinehill", "name":"Pinehill Village", "scene":"res://scenes/2nd Village/Pinehill Village.tscn", "preview":"res://art/maps/pinehill-world-preview.png", "navigation":"res://art/maps/pinehill-navigation-map.png"}
]

func compose_all() -> Array[Dictionary]:
	var output: Array[Dictionary] = []
	for spec in WORLD_SPECS:
		var record := compose_world(spec)
		if record.is_empty():
			return []
		output.append(record)
	return output

func compose_world(spec: Dictionary) -> Dictionary:
	var packed := load(String(spec.scene)) as PackedScene
	if packed == null:
		push_error("Map source scene unavailable: %s" % String(spec.scene))
		return {}
	var world := packed.instantiate() as Node2D
	if world == null:
		return {}
	_disable_logic(world)
	add_child(world)
	var bounds := _world_bounds(world)
	if bounds.size.x <= 0.0 or bounds.size.y <= 0.0:
		world.queue_free()
		return {}
	var preview := _compose_image(world, bounds, true)
	var navigation := _compose_image(world, bounds, false)
	var preview_path := String(spec.preview)
	var navigation_path := String(spec.navigation)
	var preview_error := _save_image(preview, preview_path)
	var navigation_error := _save_image(navigation, navigation_path)
	if preview_error != OK or navigation_error != OK:
		push_error("Map artwork save failed for %s: preview=%s navigation=%s" % [String(spec.key), str(preview_error), str(navigation_error)])
		world.queue_free()
		return {}
	var record := {
		"key": String(spec.key),
		"name": String(spec.name),
		"scene": String(spec.scene),
		"bounds": bounds,
		"preview_texture": ImageTexture.create_from_image(preview),
		"navigation_texture": ImageTexture.create_from_image(navigation),
		"preview_size": preview.get_size(),
		"navigation_size": navigation.get_size(),
		"preview_path": preview_path,
		"navigation_path": navigation_path,
		"content_inset_preview": 24,
		"content_inset_navigation": 5
	}
	world.queue_free()
	return record

func _compose_image(world: Node2D, bounds: Rect2, preview_style: bool) -> Image:
	var inset := 24 if preview_style else 5
	var natural_size := Vector2i(ceili(bounds.size.x), ceili(bounds.size.y))
	var image := Image.create(natural_size.x + inset * 2, natural_size.y + inset * 2, false, Image.FORMAT_RGBA8)
	image.fill(PAPER if preview_style else Color("#15213a"))
	if preview_style:
		_draw_paper_grain(image)
	var layers := world.find_children("*", "TileMapLayer", true, false)
	for node in layers:
		_draw_tile_layer(image, node as TileMapLayer, bounds, inset)
	_draw_landmark_sprites(image, world, bounds, inset)
	if preview_style:
		_draw_preview_frame(image)
	else:
		_draw_navigation_frame(image)
	return image

func _draw_tile_layer(image: Image, layer: TileMapLayer, bounds: Rect2, inset: int) -> void:
	if layer == null or layer.tile_set == null:
		return
	var atlas_image_cache: Dictionary = {}
	for cell in layer.get_used_cells():
		var source_id := layer.get_cell_source_id(cell)
		if not layer.tile_set.has_source(source_id):
			continue
		var source := layer.tile_set.get_source(source_id)
		if not source is TileSetAtlasSource:
			continue
		var atlas := source as TileSetAtlasSource
		var atlas_coords := layer.get_cell_atlas_coords(cell)
		if not atlas.has_tile(atlas_coords):
			continue
		var region := atlas.get_tile_texture_region(atlas_coords, 0)
		if region.size.x <= 0 or region.size.y <= 0:
			continue
		var texture := atlas.texture
		if texture == null:
			continue
		var cache_key := str(texture.get_instance_id())
		var atlas_image: Image
		if atlas_image_cache.has(cache_key):
			atlas_image = atlas_image_cache[cache_key]
		else:
			atlas_image = texture.get_image()
			if atlas_image == null or atlas_image.is_empty():
				continue
			atlas_image_cache[cache_key] = atlas_image
		var tile_image := atlas_image.get_region(region)
		if tile_image.is_empty():
			continue
		var alternative := layer.get_cell_alternative_tile(cell)
		tile_image = _apply_tile_transform(tile_image, alternative)
		var world_center := layer.to_global(layer.map_to_local(cell))
		var local_scale := layer.global_scale
		var draw_size := Vector2(tile_image.get_size()) * local_scale
		if draw_size.x <= 0.0 or draw_size.y <= 0.0:
			continue
		if not is_equal_approx(local_scale.x, 1.0) or not is_equal_approx(local_scale.y, 1.0):
			tile_image.resize(maxi(1, roundi(draw_size.x)), maxi(1, roundi(draw_size.y)), Image.INTERPOLATE_NEAREST)
		var destination := Vector2i(roundi(world_center.x - bounds.position.x + inset - draw_size.x * 0.5), roundi(world_center.y - bounds.position.y + inset - draw_size.y * 0.5))
		_blend_clipped(image, tile_image, destination)

func _apply_tile_transform(image: Image, alternative: int) -> Image:
	var transformed := image.duplicate()
	if alternative & TileSetAtlasSource.TRANSFORM_TRANSPOSE:
		transformed = _transpose_image(transformed)
	if alternative & TileSetAtlasSource.TRANSFORM_FLIP_H:
		transformed.flip_x()
	if alternative & TileSetAtlasSource.TRANSFORM_FLIP_V:
		transformed.flip_y()
	return transformed

func _transpose_image(source: Image) -> Image:
	source.convert(Image.FORMAT_RGBA8)
	var result := Image.create(source.get_height(), source.get_width(), false, Image.FORMAT_RGBA8)
	for y in source.get_height():
		for x in source.get_width():
			result.set_pixel(y, x, source.get_pixel(x, y))
	return result

func _draw_landmark_sprites(image: Image, world: Node2D, bounds: Rect2, inset: int) -> void:
	var candidates: Array[Node] = []
	for node in world.find_children("*", "Node2D", true, false):
		if node is Sprite2D or node is AnimatedSprite2D:
			if _is_world_landmark(node):
				candidates.append(node)
	candidates.sort_custom(func(a: Node, b: Node) -> bool:
		var a_item := a as CanvasItem
		var b_item := b as CanvasItem
		return a_item.z_index < b_item.z_index
	)
	for node in candidates:
		var texture := _sprite_texture(node)
		if texture == null:
			continue
		var sprite_image := texture.get_image()
		if sprite_image == null or sprite_image.is_empty():
			continue
		if node is Sprite2D and (node as Sprite2D).region_enabled:
			var region := (node as Sprite2D).region_rect
			if region.size.x > 0.0 and region.size.y > 0.0:
				sprite_image = sprite_image.get_region(Rect2i(Vector2i(region.position), Vector2i(region.size)))
		if sprite_image.is_empty():
			continue
		var scale := (node as Node2D).global_scale
		var draw_size := Vector2(sprite_image.get_size()) * scale
		if draw_size.x <= 0.0 or draw_size.y <= 0.0:
			continue
		if not is_equal_approx(scale.x, 1.0) or not is_equal_approx(scale.y, 1.0):
			sprite_image.resize(maxi(1, roundi(draw_size.x)), maxi(1, roundi(draw_size.y)), Image.INTERPOLATE_NEAREST)
		var centered := true
		var offset := Vector2.ZERO
		if node is Sprite2D:
			centered = (node as Sprite2D).centered
			offset = (node as Sprite2D).offset * scale
		var world_pos := (node as Node2D).global_position + offset
		var destination := Vector2i(roundi(world_pos.x - bounds.position.x + inset - (draw_size.x * 0.5 if centered else 0.0)), roundi(world_pos.y - bounds.position.y + inset - (draw_size.y * 0.5 if centered else 0.0)))
		_blend_clipped(image, sprite_image, destination)

func _is_world_landmark(node: Node) -> bool:
	var name_text := node.name.to_lower()
	if name_text.contains("bandit") or name_text.contains("npc") or name_text.contains("player") or name_text.contains("collision") or name_text.contains("door") or name_text.contains("spawn") or name_text.contains("exit") or name_text.contains("trigger"):
		return false
	for key in ["house", "school", "hotel", "library", "market", "shop", "building", "landmark", "inn", "hall"]:
		if name_text.contains(key):
			return true
	return false

func _sprite_texture(node: Node) -> Texture2D:
	if node is Sprite2D:
		return (node as Sprite2D).texture
	if node is AnimatedSprite2D:
		var sprite := node as AnimatedSprite2D
		if sprite.sprite_frames == null:
			return null
		var animation_name: String = sprite.animation if sprite.sprite_frames.has_animation(sprite.animation) else "default"
		if not sprite.sprite_frames.has_animation(animation_name) or sprite.sprite_frames.get_frame_count(animation_name) == 0:
			return null
		return sprite.sprite_frames.get_frame_texture(animation_name, 0)
	return null

func _world_bounds(world: Node2D) -> Rect2:
	var bounds_node := world.find_child("MapCameraBounds", true, false)
	if bounds_node is Node2D and bounds_node.get("limit_right") != null:
		var left := float(bounds_node.get("limit_left"))
		var top := float(bounds_node.get("limit_top"))
		var right := float(bounds_node.get("limit_right"))
		var bottom := float(bounds_node.get("limit_bottom"))
		var start := (bounds_node as Node2D).to_global(Vector2(left, top))
		var finish := (bounds_node as Node2D).to_global(Vector2(right, bottom))
		if finish.x > start.x and finish.y > start.y:
			return Rect2(start, finish - start)
	var found := false
	var minimum := Vector2(INF, INF)
	var maximum := Vector2(-INF, -INF)
	for node in world.find_children("*", "TileMapLayer", true, false):
		var layer := node as TileMapLayer
		if layer.tile_set == null or layer.get_used_cells().is_empty():
			continue
		for cell in layer.get_used_cells():
			var half := Vector2(layer.tile_set.tile_size) * layer.global_scale * 0.5
			var center := layer.to_global(layer.map_to_local(cell))
			minimum = minimum.min(center - half)
			maximum = maximum.max(center + half)
			found = true
	if found and maximum.x > minimum.x and maximum.y > minimum.y:
		return Rect2(minimum, maximum - minimum)
	return Rect2(Vector2.ZERO, Vector2(1280, 656))

func _blend_clipped(destination: Image, source: Image, at: Vector2i) -> void:
	var from := Vector2i.ZERO
	var size := source.get_size()
	if at.x < 0:
		from.x = -at.x
		size.x += at.x
		at.x = 0
	if at.y < 0:
		from.y = -at.y
		size.y += at.y
		at.y = 0
	size.x = mini(size.x, destination.get_width() - at.x)
	size.y = mini(size.y, destination.get_height() - at.y)
	if size.x > 0 and size.y > 0:
		destination.blend_rect(source, Rect2i(from, size), at)

func _draw_paper_grain(image: Image) -> void:
	var paper := Image.create(image.get_width(), image.get_height(), false, Image.FORMAT_RGBA8)
	paper.fill(Color(0, 0, 0, 0))
	for y in range(3, image.get_height(), 11):
		for x in range(3 + (y % 7), image.get_width(), 13):
			paper.set_pixel(x, y, Color(PAPER_SHADE.r, PAPER_SHADE.g, PAPER_SHADE.b, 0.10))
	image.blend_rect(paper, Rect2i(Vector2i.ZERO, paper.get_size()), Vector2i.ZERO)

func _draw_preview_frame(image: Image) -> void:
	var margin := 13
	image.fill_rect(Rect2i(Vector2i(0, 0), Vector2i(image.get_width(), margin)), PAPER_SHADE)
	image.fill_rect(Rect2i(Vector2i(0, image.get_height() - margin), Vector2i(image.get_width(), margin)), PAPER_SHADE)
	image.fill_rect(Rect2i(Vector2i(0, 0), Vector2i(margin, image.get_height())), PAPER_SHADE)
	image.fill_rect(Rect2i(Vector2i(image.get_width() - margin, 0), Vector2i(margin, image.get_height())), PAPER_SHADE)
	image.fill_rect(Rect2i(Vector2i(4, 4), Vector2i(image.get_width() - 8, 2)), GOLD)
	image.fill_rect(Rect2i(Vector2i(4, image.get_height() - 6), Vector2i(image.get_width() - 8, 2)), GOLD)
	image.fill_rect(Rect2i(Vector2i(4, 4), Vector2i(2, image.get_height() - 8)), GOLD)
	image.fill_rect(Rect2i(Vector2i(image.get_width() - 6, 4), Vector2i(2, image.get_height() - 8)), GOLD)
	_draw_compass(image, Vector2i(image.get_width() - 18, 18))

func _draw_navigation_frame(image: Image) -> void:
	image.fill_rect(Rect2i(Vector2i(0, 0), Vector2i(image.get_width(), 3)), GOLD)
	image.fill_rect(Rect2i(Vector2i(0, image.get_height() - 3), Vector2i(image.get_width(), 3)), GOLD)
	image.fill_rect(Rect2i(Vector2i(0, 0), Vector2i(3, image.get_height())), GOLD)
	image.fill_rect(Rect2i(Vector2i(image.get_width() - 3, 0), Vector2i(3, image.get_height())), GOLD)

func _draw_compass(image: Image, center: Vector2i) -> void:
	for offset in range(-5, 6):
		image.set_pixel(center.x, center.y + offset, NAVY)
		image.set_pixel(center.x + offset, center.y, NAVY)
	for offset in range(-3, 4):
		image.set_pixel(center.x + offset, center.y + offset, GOLD)
		image.set_pixel(center.x + offset, center.y - offset, GOLD)
	image.set_pixel(center.x, center.y, Color("#fff0c4"))

func _save_image(image: Image, resource_path: String) -> Error:
	var absolute := ProjectSettings.globalize_path(resource_path)
	var directory := absolute.get_base_dir()
	var error := DirAccess.make_dir_recursive_absolute(directory)
	if error != OK and error != ERR_ALREADY_EXISTS:
		return error
	return image.save_png(absolute)

func _disable_logic(root: Node) -> void:
	root.process_mode = Node.PROCESS_MODE_DISABLED
	root.set_script(null)
	for child in root.find_children("*", "", true, false):
		child.process_mode = Node.PROCESS_MODE_DISABLED
		child.set_process(false)
		child.set_physics_process(false)
		child.set_process_input(false)
		child.set_process_unhandled_input(false)
		child.set_script(null)
