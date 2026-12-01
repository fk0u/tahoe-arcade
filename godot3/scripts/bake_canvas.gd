extends Node2D
## Draws the one buddy body being baked by Toon into its offscreen Viewport.

var spec = []

func _draw() -> void:
	if spec.empty():
		return
	Toon._body(self, Vector2(Toon.BAKE_CX, Toon.BAKE_CY), Toon.BAKE_SIZE, spec[0], Toon.BAKE_SIZE, Toon.BAKE_SIZE)
