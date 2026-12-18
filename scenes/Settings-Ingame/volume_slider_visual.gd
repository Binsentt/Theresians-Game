@tool
extends HSlider

const GRABBER_TEXTURE: Texture2D = preload("res://Images/grabber.png")
const GRABBER_SIZE := Vector2i(30, 29)

var _compact_grabber: ImageTexture


func _ready() -> void:
	_apply_compact_grabber()


func _apply_compact_grabber() -> void:
	if _compact_grabber == null:
		var image := GRABBER_TEXTURE.get_image()
		image.resize(GRABBER_SIZE.x, GRABBER_SIZE.y, Image.INTERPOLATE_NEAREST)
		_compact_grabber = ImageTexture.create_from_image(image)
	for icon_name: StringName in [&"grabber", &"grabber_highlight", &"grabber_disabled"]:
		add_theme_icon_override(icon_name, _compact_grabber)
