class_name Screen
extends Node2D
## A full-screen view (hub, lobby, a game). Main forwards remote keys and phone messages to the screen on top.

var main: Node   # main.gd
var t = 0.0

func enter(_args: Dictionary) -> void:
	pass

## action: "left", "right", "up", "down", "ok", "back". Return false to let Main handle it (back to the hub).
func key(_action: String, _pressed: bool) -> bool:
	return false

func msg(_p, _data: Dictionary) -> void:
	pass

func _process(dt: float) -> void:
	t += dt
	tick(dt)
	queue_redraw()

func tick(_dt: float) -> void:
	pass
