extends Node
## Who is in the room. Players keep their colour and score for as long as the room lives. The first player still
## connected leads: they pick and start games (the TV remote can always do it too).

signal changed

class Player:
	var pid = ""
	var name = ""
	var color = Color.white
	var online = true
	var joined_at = 0
	var score = 0
	var streak = 0
	var total = 0      # points summed over every game this session
	var wins = 0       # games won this session
	var hat = 0        # Toon.HATS index
	var eyes = 0       # Toon.EYES index
	var emote = ""     # Toon.EMOTES id, shown until emote_until
	var emote_until = 0
	var emote_at = 0
	var bot = false    # an AI player: no phone, the game drives it through bot_think()

var players = {}   # pid -> Player
var votes = {}     # pid -> game id

func _ready() -> void:
	get_node("/root/Room").connect("joined", self, "_on_join")
	get_node("/root/Room").connect("left", self, "_on_left")

func reset() -> void:
	players.clear(); votes.clear(); Toon.looks.clear()
	emit_signal("changed")

func _on_join(pid: String, name: String) -> void:
	var p = players.get(pid)
	if p == null:
		if players.size() >= Toon.PLAYER.size(): forget_offline()
		if players.size() >= Toon.PLAYER.size():
			return
		p = Player.new()
		p.pid = pid
		p.name = name if name != "" else "Pemain"
		p.color = Toon.PLAYER[_free_color()]
		p.joined_at = OS.get_ticks_msec()
		players[pid] = p
		_dress(p)
	else:
		p.online = true
		if name != "": p.name = name
		var ci = Toon.PLAYER.find(p.color)
		if ci < 0 or _taken(ci, p): p.color = Toon.PLAYER[_free_color()]
		_dress(p)
	emit_signal("changed")

func _on_left(pid: String) -> void:
	var p = players.get(pid)
	if p:
		p.online = false
		emit_signal("changed")

## Profile and emote messages are handled here for every screen, so a player can change their look any time.
## Returns true if the message was one of these.
func handle(p, d: Dictionary) -> bool:
	match d.get("t", ""):
		"profile":
			var nm = str(d.get("name", "")).strip_edges().left(16)
			if nm != "": p.name = nm
			if d.has("color"):
				var ci = int(d.get("color"))
				if ci >= 0 and ci < Toon.PLAYER.size() and not _taken(ci, p): p.color = Toon.PLAYER[ci]
			p.hat = int(clamp(int(d.get("hat", p.hat)), 0, Toon.HATS.size() - 1))
			p.eyes = int(clamp(int(d.get("eyes", p.eyes)), 0, Toon.EYES.size() - 1))
			_dress(p)
			emit_signal("changed")
			return true
		"emote":
			var e = str(d.get("e", ""))
			var now = OS.get_ticks_msec()
			if Toon.EMOTES.has(e) and now - p.emote_at > 600:   # rate limit: a spammed button cannot flood the screen
				p.emote = e; p.emote_at = now; p.emote_until = now + 2200
				_dress(p)
				Sfx.play("blip", 1.3)
			return true
	return false

## Tells Toon how to draw this player's buddy (keyed by colour, which is unique per player), and tells every phone
## which colours are taken.
func _dress(p) -> void:
	for k in Toon.looks.keys():
		if Toon.looks[k] == p: Toon.looks.erase(k)
	Toon.looks[p.color.to_html(false)] = p
	_profile_all()

func _profile_all() -> void:
	for q in online():
		if q.bot: continue
		var taken = []
		for i in Toon.PLAYER.size():
			if _taken(i, q): taken.append(i)
		Room.send(q.pid, {"color": "#" + q.color.to_html(false), "name": q.name, "profile": {"color": Toon.PLAYER.find(q.color), "hat": q.hat, "eyes": q.eyes, "taken": taken}})

func _taken(ci: int, me) -> bool:
	for o in players.values():
		if o != me and o.online and o.color == Toon.PLAYER[ci]: return true
	return false

class ByTotal:
	static func cmp(a, b): return a.total > b.total or (a.total == b.total and a.wins > b.wins)

func leaderboard() -> Array:
	var r = online()
	r.sort_custom(ByTotal, "cmp")
	return r

func forget_offline() -> void:
	for pid in players.keys():
		if not players[pid].online:
			players.erase(pid)
			votes.erase(pid)

func _free_color() -> int:
	for i in Toon.PLAYER.size():
		var used = false
		for p in players.values():
			if p.online and p.color == Toon.PLAYER[i]: used = true
		if not used: return i
	return 0

class ByJoin:
	static func cmp(a, b): return a.joined_at < b.joined_at
class ByScore:
	static func cmp(a, b): return a.score > b.score

func online() -> Array:
	var out = []
	for p in players.values():
		if p.online: out.append(p)
	out.sort_custom(ByJoin, "cmp")
	return out

func lead():
	for p in online():
		if not p.bot: return p
	return null

const BOT_NAMES = ["Bot Ucok", "Bot Siti", "Bot Joko", "Bot Ayu", "Bot Budi", "Bot Rara", "Bot Dodi"]

## Adds an AI player with a free colour and a random look. Returns it, or null when the room is full.
func add_bot():
	if online().size() >= Toon.PLAYER.size(): return null
	var p = Player.new()
	var n = 0
	for q in players.values():
		if q.bot: n += 1
	p.pid = "bot-%d-%d" % [n, OS.get_ticks_msec()]
	p.name = BOT_NAMES[n % BOT_NAMES.size()]
	p.bot = true
	p.color = Toon.PLAYER[_free_color()]
	p.hat = randi() % Toon.HATS.size()
	p.eyes = randi() % Toon.EYES.size()
	p.joined_at = OS.get_ticks_msec()
	players[p.pid] = p
	_dress(p)
	emit_signal("changed")
	return p

func remove_bot() -> bool:
	var last = null
	for q in players.values():
		if q.bot and (last == null or q.joined_at > last.joined_at): last = q
	if last == null: return false
	players.erase(last.pid); votes.erase(last.pid)
	for k in Toon.looks.keys():
		if Toon.looks[k] == last: Toon.looks.erase(k)
	emit_signal("changed")
	return true

func humans() -> int:
	var n = 0
	for p in online():
		if not p.bot: n += 1
	return n

func ranking() -> Array:
	var r = []
	for p in players.values():
		if p.online: r.append(p)
	r.sort_custom(ByScore, "cmp")
	return r

## Sends a controller layout to one player, with their colour and name.
func send(p, layout: Dictionary) -> void:
	if p.bot: return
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
