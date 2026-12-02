extends Node2D
## A drawing node for Kota Tahoe: calls target.method(self, arg) in _draw. Static chunks of the city use it once
## and are then baked to a texture (tex, drawn over rect), so the Mali GPU draws one quad per chunk instead of
## hundreds of shapes; the moving layer calls update() every frame.

var target
var method = ""
var arg = null
var tex: Texture = null
var origin = Vector2.ZERO   # draw offset while baking

func _draw() -> void:
	if tex:
		draw_texture_rect(tex, arg, false)
		return
	if origin != Vector2.ZERO: draw_set_transform(-origin, 0, Vector2.ONE)
	if target: target.call(method, self, arg)
