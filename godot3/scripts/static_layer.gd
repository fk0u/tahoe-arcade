extends Node2D
## One drawing layer of a screen: calls screen.<method>(self). Redrawn only when the screen asks.

var screen
var method = "draw_static"

func _draw() -> void:
	if screen:
		screen.call(method, self)
