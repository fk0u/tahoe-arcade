extends Node2D
## Vignette (soft dark edges that pull the eye to the centre) and the iris wipe between screens.
## The vignette is one small gradient texture stretched over the screen: a single draw call.

var iris = 1.0 setget set_iris
var _vig: Texture

func set_iris(v: float) -> void:
	iris = v
	update()

func _ready() -> void:
	var img = Image.new()
	img.create(128, 72, false, Image.FORMAT_RGBA8)
	img.lock()
	for y in 72:
		for x in 128:
			var d = Vector2((x - 63.5) / 63.5, (y - 35.5) / 35.5).length() / 1.2
			var a = clamp((d - 0.55) / 0.45, 0.0, 1.0)
			img.set_pixel(x, y, Color(0, 0, 0, 0.45 * a * a))
	img.unlock()
	var tex = ImageTexture.new()
	tex.create_from_image(img, Texture.FLAG_FILTER)
	_vig = tex

func _draw() -> void:
	draw_texture_rect(_vig, Rect2(0, 0, 1920, 1080), false)
	if iris < 1.0:
		var r = 1150.0 * iris
		var c = Vector2(960, 540)
		# everything outside the circle is ink: a thick ring wide enough to reach the corners
		draw_arc(c, r + 700, 0, TAU, 64, Toon.INK, 1400, false)
		if r > 4: draw_arc(c, r, 0, TAU, 64, Color("facc15"), 10, true)
