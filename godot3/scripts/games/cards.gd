extends "res://scripts/games/party_game.gd"
## Kartu Warna: a shedding card game. Match the top card's colour or symbol; action cards skip the next player,
## reverse the order, make them draw two, or change the colour (+4 also makes them draw four). Hands are private on
## each phone; the TV shows the table. A turn lasts 20 s (then a card is drawn for you), so nobody can stall.
## First to empty their hand wins (+5); everyone else +1 per card fewer than the biggest hand.

const COLS = [Color("ef4444"), Color("3b82f6"), Color("22c55e"), Color("eab308")]
const COL_NAMES = ["Merah", "Biru", "Hijau", "Kuning"]
const WILD = 4
const TURN_TIME = 20.0
var deck = []
var pile = []           # discard pile, last = top
var hands = {}          # pid -> [card]
var order = []          # players in seat order
var turn = 0
var dir = 1
var color = 0           # the colour in play (a wild sets it)
var pending = 0         # cards the next player must draw (+2 / +4 stacks are not allowed: simple rules)
var turn_t = 0.0
var winner = null
var banner = ""
var banner_t = 0.0
var fly = []            # [card, from, to, t] cards flying on the table

func get_id() -> String: return "cards"
func round_label() -> String: return "Bagi kartu"

func setup() -> void:
	hud = false; title = "Kartu Warna"; accent = Color("ef4444"); rounds = 1
	how_to = "Samakan warna atau simbol. Kartu ada di HP-mu. Habiskan kartu duluan!"

func round_start() -> void:
	deck.clear(); pile.clear(); hands.clear(); fly.clear()
	for c in 4:
		for k in ["0", "1", "1", "2", "2", "3", "3", "4", "4", "5", "5", "6", "6", "7", "7", "8", "8", "9", "9", "skip", "skip", "rev", "rev", "+2", "+2"]:
			deck.append({"c": c, "k": k})
	for _i in 4:
		deck.append({"c": WILD, "k": "wild"}); deck.append({"c": WILD, "k": "+4"})
	deck.shuffle()
	order = Party.online()
	for p in order:
		hands[p.pid] = []
		for _i in 7: hands[p.pid].append(deck.pop_back())
	var first = deck.pop_back()
	while first.c == WILD:
		deck.push_front(first); first = deck.pop_back()
	pile.append(first); color = first.c
	turn = 0; dir = 1; pending = 0; winner = null; turn_t = 0.0

func play_start() -> void:
	turn_t = 0.0
	_layouts()

func player_changed() -> void:
	# a player who left is skipped; their cards go back under the deck
	for p in order.duplicate():
		if not p.online:
			var i = order.find(p)
			for c in hands.get(p.pid, []): deck.push_front(c)
			hands.erase(p.pid)
			order.erase(p)
			if i < turn: turn -= 1
			if order.size() > 0: turn = posmod(turn, order.size())
	if state == S.PLAY and order.size() < 2: set_state(S.REVEAL)
	else: _layouts()

func current():
	return order[turn] if order.size() > 0 else null

func _playable(card) -> bool:
	var top = pile.back()
	return card.c == WILD or card.c == color or card.k == top.k

func _draw_cards(p, n: int) -> void:
	for _i in n:
		if deck.empty():
			var top = pile.pop_back()
			deck = pile.duplicate(); pile = [top]
			deck.shuffle()
			for c in deck:
				if c.k == "wild" or c.k == "+4": c.c = WILD   # a played wild goes back colourless
		if deck.empty(): return
		hands[p.pid].append(deck.pop_back())
		fly.append([null, Vector2(860, 520), _seat(order.find(p)), 0.0])

func msg(p, d: Dictionary) -> void:
	if state != S.PLAY or current() != p: return
	var hand = hands[p.pid]
	match d.get("t"):
		"play":
			var i = int(d.get("i", -1))
			if i < 0 or i >= hand.size() or not _playable(hand[i]): return
			var card = hand[i]
			hand.remove(i)
			if card.c == WILD:
				var pick = int(d.get("color", -1))
				if pick < 0 or pick > 3: pick = _best_color(hand)
				card = {"c": pick, "k": card.k}
			pile.append(card); color = card.c
			fly.append([card, _seat(turn), Vector2(1060, 520), 0.0])
			Sfx.play("blip", 1.2)
			if hand.size() == 1: _say("%s: SATU!" % p.name)
			if hand.empty():
				winner = p
				set_state(S.REVEAL)
				return
			_effect(card)
		"draw":
			_draw_cards(p, 1)
			Sfx.play("tick", 0.9)
			var last = hand.back()
			if not _playable(last): _next(1)   # nothing to play: the turn passes
			else: turn_t = 0.0
	_layouts()

func _effect(card) -> void:
	match card.k:
		"skip":
			_say("%s dilewati!" % order[posmod(turn + dir, order.size())].name)
			_next(2)
		"rev":
			dir = -dir
			_say("Balik arah!")
			_next(1 if order.size() > 2 else 2)
		"+2":
			var victim = order[posmod(turn + dir, order.size())]
			_draw_cards(victim, 2)
			_say("%s ambil 2!" % victim.name)
			_next(2)
		"+4":
			var victim2 = order[posmod(turn + dir, order.size())]
			_draw_cards(victim2, 4)
			_say("%s ambil 4! Warna %s" % [victim2.name, COL_NAMES[color]])
			_next(2)
		"wild":
			_say("Warna jadi %s" % COL_NAMES[color])
			_next(1)
		_:
			_next(1)
	main.feedback(main.Tier.SMALL, Vector2(1060, 520), COLS[color])

func _next(steps: int) -> void:
	turn = posmod(turn + dir * steps, order.size())
	turn_t = 0.0
	var p = current()
	if p and not p.bot: Sfx.play("ok", 1.4)

func _say(s: String) -> void:
	banner = s; banner_t = 1.8

func _best_color(hand: Array) -> int:
	var n = [0, 0, 0, 0]
	for c in hand:
		if c.c < WILD: n[c.c] += 1
	var best = 0
	for i in 4:
		if n[i] > n[best]: best = i
	return best

func play_tick(dt: float) -> void:
	turn_t += dt
	banner_t -= dt
	for f in fly: f[3] += dt * 3.0
	while fly.size() > 0 and fly[0][3] >= 1.0: fly.pop_front()
	if turn_t > TURN_TIME:   # out of time: draw one and pass
		var p = current()
		if p:
			_draw_cards(p, 1)
			_say("%s kehabisan waktu" % p.name)
		_next(1)
		_layouts()
	if state_t > 600: set_state(S.REVEAL)

## Phones get their own hand: which cards can be played, and whether it is their turn.
func _layouts() -> void:
	var cur = current()
	for p in order:
		var hand = hands.get(p.pid, [])
		var cards = []
		for c in hand: cards.append({"c": c.c, "k": c.k, "ok": p == cur and _playable(c)})
		Party.send(p, {"v": "hand", "cards": cards, "turn": p == cur, "top": {"c": color, "k": pile.back().k}, "who": cur.name if cur else ""})

func reveal_start() -> void:
	var most = 0
	for p in order: most = max(most, hands[p.pid].size())
	for p in order:
		var gain = 5 if p == winner else max(0, most - hands[p.pid].size())
		p.score += gain
		Party.send(p, Party.result(1 if p == winner else 0, "Kamu menang!" if p == winner else "%s menang" % (winner.name if winner else "-"), "+%d poin" % gain, 300 if p == winner else 0))
	if winner:
		winner.emote = "dance"; winner.emote_until = OS.get_ticks_msec() + 3000
		Sfx.play("win")
func reveal_seconds() -> float: return 4.0

# ------------------------------------------------------------------ AI
var _think = 0.0
func bot_think(p) -> Array:
	if current() != p: return []
	if turn_t < 1.2: return []    # a short "thinking" pause so a human can follow
	var hand = hands[p.pid]
	var best = -1
	for i in hand.size():
		if _playable(hand[i]):
			# prefer actions, keep wilds for last
			if best < 0 or (hand[i].c != WILD and (hand[best].c == WILD or hand[i].k.length() > 1)): best = i
	if best < 0: return [{"t": "draw"}]
	return [{"t": "play", "i": best, "color": _best_color(hand)}]

# ------------------------------------------------------------------ drawing
func _seat(i: int) -> Vector2:
	var n = max(1, order.size())
	var a = PI / 2 + TAU * i / n
	return Vector2(960, 520) + Vector2(cos(a) * 760, sin(a) * 330)

func draw_card(pos: Vector2, card, scale := 1.0, rot := 0.0) -> void:
	draw_set_transform(pos, rot, Vector2(scale, scale))
	var r = Rect2(-60, -86, 120, 172)
	draw_colored_polygon(Toon.rounded(r.grow(6), 18, 3), Toon.INK)
	if card == null:   # back
		draw_colored_polygon(Toon.rounded(r, 14, 3), Color("1e293b"))
		Toon.oval(self, Vector2.ZERO, 44, 66, Color("ef4444"))
		Toon.text(self, "KW", Vector2(0, 14), 40, Color("facc15"), 0, 8)
	else:
		var col = Color("1f2937") if card.c == WILD else COLS[card.c]
		draw_colored_polygon(Toon.rounded(r, 14, 3), col)
		draw_set_transform(pos, rot + 0.5, Vector2(scale, scale))
		Toon.oval(self, Vector2.ZERO, 44, 74, Color.white)
		draw_set_transform(pos, rot, Vector2(scale, scale))
		if card.c == WILD and card.k in ["wild", "+4"]:
			for q in 4: draw_circle(Vector2(-16 + (q % 2) * 32, -16 + (q / 2) * 32), 15, COLS[q])
		var label = {"skip": "X", "rev": "<>", "wild": "", "+2": "+2", "+4": "+4"}.get(card.k, card.k)
		Toon.text(self, label, Vector2(0, 22), 64 if label.length() <= 1 else 52, col if card.c != WILD else Color.white, 0, 10)
		Toon.text(self, label, Vector2(-38, -54), 26, Color.white, 0, 6)
	draw_set_transform(Vector2.ZERO, 0, Vector2.ONE)

func draw_stage() -> void:
	draw_rect(Rect2(0, 0, 1920, 1080), Color("064e3b"))
	Toon.blob(self, Vector2(960, 540), 900, 420, Color("065f46"), 10)
	Toon.oval(self, Vector2(960, 520), 800, 340, Color("047857"))
	# deck and discard pile
	for k in 3: draw_card(Vector2(860 - k * 3, 520 - k * 3), null)
	if pile.size() > 0:
		if pile.size() > 1: draw_card(Vector2(1052, 528), pile[pile.size() - 2], 1.0, -0.12)
		draw_card(Vector2(1060, 520), pile.back(), 1.05 + 0.03 * sin(t * 4), 0.06)
	# colour in play and direction
	draw_arc(Vector2(960, 520), 230, 0, TAU, 64, Toon.alpha(COLS[color], 0.6), 12, true)
	for k in 3:
		var a = t * 0.8 * dir + k * TAU / 3
		var p0 = Vector2(960, 520) + Vector2(cos(a), sin(a) * 0.9) * 230
		var p1 = Vector2(960, 520) + Vector2(cos(a + 0.25 * dir), sin(a + 0.25 * dir) * 0.9) * 230
		draw_line(p0, p1, Color.white, 10)
	# players around the table: buddy, name, hand fanned as card backs, turn ring and timer
	var cur = current()
	for i in order.size():
		var p = order[i]
		var s = _seat(i)
		var n = hands.get(p.pid, []).size()
		if p == cur and state == S.PLAY:
			Toon.oval(self, s + Vector2(0, 30), 120, 50, Toon.alpha(COLS[color], 0.4))
			draw_arc(s + Vector2(0, -40), 80, -PI / 2, -PI / 2 + TAU * (1.0 - turn_t / TURN_TIME), 32, Color("facc15"), 8, true)
		for k in min(n, 12):
			draw_card(s + Vector2((k - min(n, 12) / 2.0) * 16, 40), null, 0.4, (k - min(n, 12) / 2.0) * 0.06)
		Toon.buddy(self, s + Vector2(0, -80), 40, p.color, t, 1.0 + (0.08 * sin(t * 8) if p == cur else 0.0), Vector2.ZERO, 3 if p == cur else 0, i)
		Toon.text(self, "%s  %d" % [p.name.left(8), n], s + Vector2(0, 110), 26, Color.white, 0, 6)
	for f in fly:
		var u = f[3]
		var pos = f[1].linear_interpolate(f[2], u) + Vector2(0, -sin(u * PI) * 120)
		draw_card(pos, f[0], 0.7, u * 3.0)
	if banner_t > 0 and banner != "":
		var w = Toon.text_width(banner, 52) + 80
		Toon.panel(self, Rect2(960 - w / 2, 120, w, 90), COLS[color], 45, 7, 8)
		Toon.text(self, banner, Vector2(960, 182), 52, Color.white, 0, 10)
	if cur and state == S.PLAY:
		Toon.text(self, "Giliran %s" % cur.name, Vector2(960, 1000), 34, Color("facc15"), 0, 8)
	if state == S.REVEAL:
		var s2 = ("%s menang!" % winner.name) if winner else "Permainan selesai"
		var w2 = Toon.text_width(s2, 64) + 100
		Toon.panel(self, Rect2(960 - w2 / 2, 140, w2, 110), Color("facc15"), 55, 8, 10)
		Toon.text(self, s2, Vector2(960, 218), 64, Toon.INK, 0)
