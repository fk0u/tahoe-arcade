extends Node2D
## A full-screen view (hub, lobby, a game). Main forwards remote keys and phone messages to the screen on top.

var main   # main.gd
var t = 0.0
## Content that does not change every frame is drawn once into this layer (behind the screen's own _draw) and
## replayed by the GPU at no CPU cost. Set static_dirty = true when it must be redrawn; draw it in draw_static(ci).
## Layers, back to front: backdrop (static, draw_back), sky life (every frame, draw_life), static content
## (draw_static), then the screen's own _draw for what animates.
var back_layer = preload("res://scripts/static_layer.gd").new()
var life_layer = preload("res://scripts/static_layer.gd").new()
var static_layer = preload("res://scripts/static_layer.gd").new()
var static_dirty = true

func _init() -> void:
	back_layer.screen = self; back_layer.method = "draw_back"
	life_layer.screen = self; life_layer.method = "draw_life"
	static_layer.screen = self
	for l in [back_layer, life_layer, static_layer]:
		l.show_behind_parent = true
		add_child(l)

## Painted art by path, kept alive for as long as this screen lives. A texture loaded inside a draw call and then
## dropped is freed while the static layer still points at it (it renders white), so screens hold them here.
var _art = {}
func art(path: String) -> Texture:
	if not _art.has(path): _art[path] = load(path)
	return _art[path]

func draw_back(_ci: CanvasItem) -> void:
	pass

func draw_life(_ci: CanvasItem) -> void:
	pass

func draw_static(_ci: CanvasItem) -> void:
	pass

func enter(_args: Dictionary) -> void:
	pass

## action: "left", "right", "up", "down", "ok", "back". Return false to let Main handle it (back to the hub).
func key(_action: String, _pressed: bool) -> bool:
	return false

func msg(_p, _data: Dictionary) -> void:
	pass

var tick_us = 0
var tick_max_us = 0
var draw_max_us = 0

func _process(dt: float) -> void:
	t += dt
	var a = OS.get_ticks_usec()
	tick(dt)
	tick_us = OS.get_ticks_usec() - a
	tick_max_us = max(tick_max_us, tick_us)
	if static_dirty:
		static_dirty = false
		static_layer.update()
		back_layer.update()
	life_layer.update()
	update()

func tick(_dt: float) -> void:
	pass
