extends "res://scripts/screen.gd"
## The podium: places rise one by one, the winner dances, confetti falls. OK (or the lead phone) returns to the lobby.

var game = ""
var title = ""
var rank = []

func enter(args: Dictionary) -> void:
	game = args.get("game", "")
	title = args.get("title", "")
	rank = Party.ranking()
	# session leaderboard: every game adds its points, the game winner gets a win (ties share it)
	for i in rank.size():
		rank[i].total += rank[i].score
		if rank[i].score > 0 and rank[i].score == rank[0].score: rank[i].wins += 1
	for i in rank.size():
		Party.send(rank[i], Party.result(i + 1, "Juara!" if i == 0 else "Peringkat %d" % (i + 1), "%d poin" % rank[i].score, 400 if i == 0 else 60))
	Sfx.play("win")
	if rank.size() > 0:
		main.feedback(main.Tier.LARGE, Vector2(960, 420), rank[0].color)

func key(a: String, pressed: bool) -> bool:
	if pressed and (a == "ok" or a == "back"):
		main.go("lobby", {"pick": game})
	return true

func msg(p, d: Dictionary) -> void:
	if d.get("t") == "start" and p == Party.lead():
		main.go("lobby", {"pick": game})

func tick(_dt: float) -> void:
	main.fx.confetti()
	if t > 18: main.go("lobby", {"pick": game})

func _draw() -> void:
	Toon.scenery(self, t, Color("312e81"), Color("0b1220"), Color("4338ca"), Color("3730a3"))
	for i in 10:
		var a = t * 0.3 + i * TAU / 10
		draw_colored_polygon(PoolVector2Array([Vector2(960, 560), Vector2(960, 560) + Vector2(cos(a), sin(a)) * 1400, Vector2(960, 560) + Vector2(cos(a + 0.18), sin(a + 0.18)) * 1400]), Color(1, 1, 1, 0.04))
	Toon.text(self, "HASIL " + title.to_upper(), Vector2(960, 110), 64, Color("facc15"), 0, 14)
	var order = [1, 0, 2]
	var heights = [260.0, 380.0, 190.0]
	var cols = [Color("cbd5e1"), Color("facc15"), Color("d97706")]
	for k in 3:
		var i: int = order[k]
		if i >= rank.size(): continue
		var rise: float = clamp((t - 0.4 - k * 0.35) / 0.6, 0.0, 1.0)
		if rise <= 0: continue
		rise = 1.0 - pow(1.0 - rise, 3)
		var p = rank[i]
		var x = 960 + (k - 1) * 420.0
		var h: float = heights[k] * rise
		var r = Rect2(x - 180, 960 - h, 360, h)
		Toon.panel(self, r, cols[k], 20, 7, 0)
		Toon.text(self, str(i + 1), Vector2(x, 960 - h + 120), 110, Color(0, 0, 0, 0.3), 0)
		var dance = abs(sin(t * 6)) * 30 if i == 0 else abs(sin(t * 3 + k)) * 8
		Toon.buddy(self, Vector2(x, 960 - h - 90 - dance), 80, p.color, t, 1.0 + (0.1 * sin(t * 12) if i == 0 else 0.0), Vector2.ZERO, 0, i)
		if i == 0: Toon.star(self, Vector2(x, 960 - h - 230 - dance), 44, Color("facc15"), 6)
		Toon.text(self, p.name.left(10), Vector2(x, 960 - h - 300 + (60 if i != 0 else 0)), 44, Color.white, 0, 10)
		Toon.text(self, "%d poin" % p.score, Vector2(x, 1020), 36, Color.white, 0, 8)
	var rest = ""
	for i in range(3, rank.size()):
		rest += "%d. %s %d    " % [i + 1, rank[i].name, rank[i].score]
	if rest != "": Toon.text(self, rest.strip_edges(), Vector2(960, 1060), 28, Color("e2e8f0"), 0, 6)
	Toon.text(self, "OK untuk kembali ke lobi", Vector2(1880, 1060), 24, Color(1, 1, 1, 0.5), 1)


static func iclamp(v, a, b): return int(clamp(v, a, b))
static func iceil(v): return int(ceil(v))
