extends SceneTree
## Records the Sumo scene: P1 drives right, P2 drives left, on different heights. Saves a contact sheet of every 4th frame.
var main
var f = 0
var shots = []
var scen = 0
const SCEN = [
	["offset", Vector2(-280, -40), Vector2(280, 40), Vector2(1, 0), Vector2(-1, 0)],
	["head-on", Vector2(-280, 0), Vector2(280, 0), Vector2(1, 0), Vector2(-0.6, 0)],
]
func _init():
	for a in OS.get_cmdline_args():
		if a.begins_with("--scen="): scen = int(a.substr(7))
	main = load("res://main.tscn").instance()
	root.add_child(main)
func _idle(_d):
	f += 1
	var party = root.get_node("Party")
	if f == 5:
		party._on_join("aaaa1111", "P1"); party._on_join("bbbb2222", "P2")
	if f == 30:
		_start()
	if f > 30 and is_instance_valid(main.screen) and main.screen.has_method("_wrestler"):
		var s = SCEN[scen]
		main._on_message("aaaa1111", {"t": "stick", "x": s[3].x, "y": s[3].y})
		main._on_message("bbbb2222", {"t": "stick", "x": s[4].x, "y": s[4].y})
		if (f - 30) % 4 == 0 and shots.size() < 48:
			var img = root.get_texture().get_data()
			img.flip_y()
			if shots.size() == 20: img.save_png("res://../build/rec/full-%s.png" % SCEN[scen][0])
			img.resize(480, 270)
			shots.append(img)
		if shots.size() >= 48:
			_sheet(SCEN[scen][0])
			quit(); return false
	return false
func _start():
	main._swap("sumo", {})
	var sc = main.screen
	sc.set_state(sc.S.PLAY)
	sc.state_t = 1.0
	var s = SCEN[scen]
	sc.bodies["aaaa1111"].pos = sc.center + s[1]; sc.bodies["bbbb2222"].pos = sc.center + s[2]
	f = 31
func _sheet(name):
	var out = Image.new()
	out.create(480 * 6, 270 * 8, false, Image.FORMAT_RGB8)
	for i in shots.size():
		shots[i].convert(Image.FORMAT_RGB8)
		out.blit_rect(shots[i], Rect2(0, 0, 480, 270), Vector2((i % 6) * 480, (i / 6) * 270))
	out.save_png("res://../build/rec/sumo-%s.png" % name)
	print("saved ", name)
