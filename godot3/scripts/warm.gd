extends Node2D
## Warms the glyph cache (see Toon.warm_text) one font size per frame after start-up, so the hub appears at once
## and no later game frame pays for rasterizing; big sizes only warm the characters they are used for.
var _i = 0

func _draw() -> void:
	if _i < Toon.SIZES.size(): Toon.warm_text(self, Toon.SIZES[_i])

func _process(_dt: float) -> void:
	_i += 1
	if _i >= Toon.SIZES.size(): queue_free()
	else: update()
