extends Node
## Who is in the room. Players keep their colour and score for as long as the room lives. The first player still
## connected leads: they pick and start games (the TV remote can always do it too).

signal changed

class Player:
	var pid: String
	var name: String
	var color: Color
	var online = true
	var joined_at = 0
	var score = 0
	var round = 0
	var streak = 0

var players: Dictionary = {}   # pid -> Player
var votes: Dictionary = {}     # pid -> game id

func _ready() -> void:
	Room.joined.connect(_on_join)
	Room.left.connect(_on_left)

func reset() -> void:
	players.clear(); votes.clear()
	changed.emit()

func _on_join(pid: String, name: String) -> void:
	var p: Player = players.get(pid)
	if p == null:
		if players.size() >= Toon.PLAYER.size():
			return
		p = Player.new()
		p.pid = pid
		p.name = name if name != "" else "Pemain"
		p.color = Toon.PLAYER[_free_color()]
		p.joined_at = Time.get_ticks_msec()
		players[pid] = p
	else:
		p.online = true
		if name != "": p.name = name
	changed.emit()

func _on_left(pid: String) -> void:
	var p: Player = players.get(pid)
	if p:
		p.online = false
		changed.emit()

func forget_offline() -> void:
	for pid in players.keys():
		if not players[pid].online:
			players.erase(pid); votes.erase(pid)

func _free_color() -> int:
	for i in Toon.PLAYER.size():
		var used = false
		for p in players.values():
			if p.color == Toon.PLAYER[i]: used = true
		if not used: return i
	return 0

func online() -> Array:
	var out = []
	for p in players.values():
		if p.online: out.append(p)
	out.sort_custom(func(a, b): return a.joined_at < b.joined_at)
	return out

func lead() -> Player:
	var o = online()
	return o[0] if o.size() > 0 else null

func ranking() -> Array:
	var r = players.values()
	r.sort_custom(func(a, b): return a.score > b.score)
	return r

## Sends a controller layout to one player, with their colour and name.
func send(p: Player, layout: Dictionary) -> void:
	var m = layout.duplicate()
	m["color"] = "#" + p.color.to_html(false)
	m["name"] = p.name
	Room.send(p.pid, m)

func send_all(layout: Dictionary) -> void:
	for p in online():
		send(p, layout)

static func wait(text: String, sub := "") -> Dictionary:
	return {"v": "wait", "text": text, "sub": sub}

static func result(rank: int, text: String, sub := "", buzz := 0) -> Dictionary:
	var m = {"v": "result", "text": text, "sub": sub}
	if rank > 0: m["rank"] = rank
	if buzz > 0: m["buzz"] = buzz
	return m
