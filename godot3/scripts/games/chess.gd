extends "res://scripts/games/party_game.gd"
## Catur: the first two players play (the rest watch); alone, an AI plays black. Full rules: castling, en passant,
## promotion (to a queen), check, mate and stalemate. Tap a piece then a square on the phone. 60 s per move, then a
## random legal move is played so the game never stalls. Win +6, draw +2 each.

const TIME = 60.0
const VAL = {"P": 1, "N": 3, "B": 3, "R": 5, "Q": 9, "K": 0}
var board = []        # 64 strings: "" or colour+piece, e.g. "wK"; index = row * 8 + col, row 0 = black's back rank
var side = "w"
var castle = {"wK": true, "wQ": true, "bK": true, "bQ": true}
var ep = -1           # en passant target square
var players = {}      # "w"/"b" -> Player
var sel = {}          # pid -> selected square
var last = [-1, -1]
var turn_t = 0.0
var plies = 0
var result = ""       # "w", "b", "draw"
var why = ""

func get_id() -> String: return "chess"
func round_label() -> String: return "Atur bidak"

func setup() -> void:
	title = "Catur"; accent = Color("a16207"); rounds = 1
	how_to = "Ketuk bidak di HP, lalu ketuk kotak tujuan. Skak mat raja lawan!"

func round_start() -> void:
	board = []
	for _i in 64: board.append("")
	var back = ["R", "N", "B", "Q", "K", "B", "N", "R"]
	for c in 8:
		board[c] = "b" + back[c]; board[8 + c] = "bP"
		board[48 + c] = "wP"; board[56 + c] = "w" + back[c]
	side = "w"; ep = -1; last = [-1, -1]; plies = 0; result = ""; why = ""
	castle = {"wK": true, "wQ": true, "bK": true, "bQ": true}
	var on = Party.online()
	players = {"w": on[0] if on.size() > 0 else null, "b": on[1] if on.size() > 1 else null}
	sel.clear(); turn_t = 0.0

func play_start() -> void:
	turn_t = 0.0
	_layouts()

func player_changed() -> void:
	for s in ["w", "b"]:
		if players[s] and not players[s].online and state == S.PLAY:
			result = "b" if s == "w" else "w"; why = "lawan keluar"
			set_state(S.REVEAL)

# ------------------------------------------------------------------ rules
func _col(i: int) -> int: return i % 8
func _row(i: int) -> int: return i / 8

func pseudo(b: Array, s: String, epsq: int, cs: Dictionary) -> Array:
	var out = []
	var them = "b" if s == "w" else "w"
	for i in 64:
		var pc: String = b[i]
		if pc == "" or pc[0] != s: continue
		var r = _row(i); var c = _col(i)
		match pc[1]:
			"P":
				var fwd = -1 if s == "w" else 1
				var r1 = r + fwd
				if r1 >= 0 and r1 < 8:
					if b[r1 * 8 + c] == "":
						out.append([i, r1 * 8 + c])
						var start = 6 if s == "w" else 1
						if r == start and b[(r + 2 * fwd) * 8 + c] == "": out.append([i, (r + 2 * fwd) * 8 + c])
					for dc in [-1, 1]:
						var c1 = c + dc
						if c1 < 0 or c1 > 7: continue
						var t2 = r1 * 8 + c1
						if (b[t2] != "" and b[t2][0] == them) or t2 == epsq: out.append([i, t2])
			"N":
				for d in [[1, 2], [2, 1], [-1, 2], [-2, 1], [1, -2], [2, -1], [-1, -2], [-2, -1]]:
					var rr = r + d[0]; var cc = c + d[1]
					if rr >= 0 and rr < 8 and cc >= 0 and cc < 8 and (b[rr * 8 + cc] == "" or b[rr * 8 + cc][0] == them): out.append([i, rr * 8 + cc])
			"K":
				for dr in [-1, 0, 1]:
					for dc in [-1, 0, 1]:
						if dr == 0 and dc == 0: continue
						var rr = r + dr; var cc = c + dc
						if rr >= 0 and rr < 8 and cc >= 0 and cc < 8 and (b[rr * 8 + cc] == "" or b[rr * 8 + cc][0] == them): out.append([i, rr * 8 + cc])
				# castling: squares between empty, king not in check and not passing through an attacked square
				var home = 60 if s == "w" else 4
				if i == home and not attacked(b, home, them):
					if cs[s + "K"] and b[home + 1] == "" and b[home + 2] == "" and b[home + 3] == s + "R" and not attacked(b, home + 1, them): out.append([i, home + 2])
					if cs[s + "Q"] and b[home - 1] == "" and b[home - 2] == "" and b[home - 3] == "" and b[home - 4] == s + "R" and not attacked(b, home - 1, them): out.append([i, home - 2])
			_:
				var dirs = []
				if pc[1] in ["R", "Q"]: dirs += [[1, 0], [-1, 0], [0, 1], [0, -1]]
				if pc[1] in ["B", "Q"]: dirs += [[1, 1], [1, -1], [-1, 1], [-1, -1]]
				for d in dirs:
					var rr = r + d[0]; var cc = c + d[1]
					while rr >= 0 and rr < 8 and cc >= 0 and cc < 8:
						var q = b[rr * 8 + cc]
						if q == "": out.append([i, rr * 8 + cc])
						else:
							if q[0] == them: out.append([i, rr * 8 + cc])
							break
						rr += d[0]; cc += d[1]
	return out

## Is square sq attacked by colour by? (pawns, knights, sliders, king)
func attacked(b: Array, sq: int, by: String) -> bool:
	var r = _row(sq); var c = _col(sq)
	var pr = r + (1 if by == "w" else -1)   # a white pawn attacks from the row below
	for dc in [-1, 1]:
		if pr >= 0 and pr < 8 and c + dc >= 0 and c + dc < 8 and b[pr * 8 + c + dc] == by + "P": return true
	for d in [[1, 2], [2, 1], [-1, 2], [-2, 1], [1, -2], [2, -1], [-1, -2], [-2, -1]]:
		var rr = r + d[0]; var cc = c + d[1]
		if rr >= 0 and rr < 8 and cc >= 0 and cc < 8 and b[rr * 8 + cc] == by + "N": return true
	for dr in [-1, 0, 1]:
		for dc in [-1, 0, 1]:
			var rr = r + dr; var cc = c + dc
			if (dr != 0 or dc != 0) and rr >= 0 and rr < 8 and cc >= 0 and cc < 8 and b[rr * 8 + cc] == by + "K": return true
	for d in [[1, 0], [-1, 0], [0, 1], [0, -1], [1, 1], [1, -1], [-1, 1], [-1, -1]]:
		var rr = r + d[0]; var cc = c + d[1]
		while rr >= 0 and rr < 8 and cc >= 0 and cc < 8:
			var q = b[rr * 8 + cc]
			if q != "":
				if q[0] == by:
					var straight = d[0] == 0 or d[1] == 0
					if q[1] == "Q" or (straight and q[1] == "R") or (not straight and q[1] == "B"): return true
				break
			rr += d[0]; cc += d[1]
	return false

## Plays a move on a copy and returns [board, ep, castle].
func apply(b: Array, m: Array, epsq: int, cs: Dictionary) -> Array:
	var nb = b.duplicate()
	var pc: String = nb[m[0]]
	var s = pc[0]
	var ncs = cs.duplicate()
	var nep = -1
	if pc[1] == "P" and m[1] == epsq: nb[m[1] + (8 if s == "w" else -8)] = ""   # en passant capture
	if pc[1] == "P" and abs(m[1] - m[0]) == 16: nep = (m[0] + m[1]) / 2
	if pc[1] == "K":
		ncs[s + "K"] = false; ncs[s + "Q"] = false
		if m[1] - m[0] == 2:
			nb[m[0] + 1] = nb[m[0] + 3]; nb[m[0] + 3] = ""
		elif m[0] - m[1] == 2:
			nb[m[0] - 1] = nb[m[0] - 4]; nb[m[0] - 4] = ""
	for sq in [m[0], m[1]]:   # a rook moving or being captured ends that castling right
		if sq == 63: ncs["wK"] = false
		if sq == 56: ncs["wQ"] = false
		if sq == 7: ncs["bK"] = false
		if sq == 0: ncs["bQ"] = false
	nb[m[1]] = pc; nb[m[0]] = ""
	if pc[1] == "P" and (_row(m[1]) == 0 or _row(m[1]) == 7): nb[m[1]] = s + "Q"
	return [nb, nep, ncs]

func legal(b: Array, s: String, epsq: int, cs: Dictionary) -> Array:
	var out = []
	var them = "b" if s == "w" else "w"
	for m in pseudo(b, s, epsq, cs):
		var nb = apply(b, m, epsq, cs)[0]
		if not attacked(nb, nb.find(s + "K"), them): out.append(m)
	return out

func _make(m: Array) -> void:
	var cap = board[m[1]] != ""
	var a = apply(board, m, ep, castle)
	board = a[0]; ep = a[1]; castle = a[2]
	last = m; plies += 1
	side = "b" if side == "w" else "w"
	turn_t = 0.0
	sel.clear()
	Sfx.play("hit" if cap else "tick", 1.2)
	if cap: main.feedback(main.Tier.SMALL, _sq_pos(m[1]), Color.white)
	var moves = legal(board, side, ep, castle)
	var them = "b" if side == "w" else "w"
	var check = attacked(board, board.find(side + "K"), them)
	if moves.empty():
		result = them if check else "draw"
		why = "skak mat" if check else "remis (tak bisa melangkah)"
		set_state(S.REVEAL)
	elif plies >= 200:
		result = "draw"; why = "remis (200 langkah)"
		set_state(S.REVEAL)
	elif check:
		main.floater("SKAK!", _sq_pos(board.find(side + "K")) + Vector2(0, -60), Color("ef4444"), 60)
		Sfx.play("whoosh")
	_layouts()

func msg(p, d: Dictionary) -> void:
	if state != S.PLAY or players.get(side) != p or d.get("t") != "sq": return
	var i = int(d.get("i", -1))
	if i < 0 or i > 63: return
	var s0 = sel.get(p.pid, -1)
	if board[i] != "" and board[i][0] == side:
		sel[p.pid] = i
		Sfx.play("blip", 1.4)
	elif s0 >= 0:
		for m in legal(board, side, ep, castle):
			if m[0] == s0 and m[1] == i:
				_make(m)
				return
		sel.erase(p.pid)
	_layouts()

func play_tick(dt: float) -> void:
	turn_t += dt
	if turn_t > TIME:
		var moves = legal(board, side, ep, castle)
		if moves.size() > 0:
			main.floater("Waktu habis!", Vector2(960, 140), Color.white, 50)
			_make(moves[randi() % moves.size()])

func _layouts() -> void:
	for p in Party.online():
		var me = "w" if players.get("w") == p else ("b" if players.get("b") == p else "")
		if me == "":
			Party.send(p, Party.wait("Menonton catur", "Lihat layar TV"))
			continue
		var targets = []
		var s0 = sel.get(p.pid, -1)
		if s0 >= 0:
			for m in legal(board, side, ep, castle):
				if m[0] == s0: targets.append(m[1])
		Party.send(p, {"v": "chess", "board": board, "me": me, "turn": side == me, "sel": s0, "moves": targets, "last": last})

func reveal_start() -> void:
	for s in ["w", "b"]:
		var p = players.get(s)
		if p == null: continue
		var gain = 6 if result == s else (2 if result == "draw" else 0)
		p.score += gain
		Party.send(p, Party.result(1 if result == s else 0, "Kamu menang!" if result == s else ("Remis" if result == "draw" else "Kamu kalah"), why, 300 if result == s else 0))
		if result == s:
			p.emote = "gg"; p.emote_until = OS.get_ticks_msec() + 3000
	Sfx.play("win")
func reveal_seconds() -> float: return 5.0

# ------------------------------------------------------------------ AI
## One ply plus the opponent's best capture reply: cheap enough for a TV CPU, and it does not hang pieces.
func _material(b: Array, s: String) -> float:
	var v = 0.0
	for i in 64:
		var q: String = b[i]
		if q == "": continue
		var x = VAL[q[1]]
		if q[1] == "P": x += (6 - _row(i) if q[0] == "w" else _row(i) - 1) * 0.08   # pawns like to advance
		if q[1] in ["N", "B"] and _row(i) > 1 and _row(i) < 6 and _col(i) > 1 and _col(i) < 6: x += 0.25   # centre
		v += x if q[0] == s else -x
	return v

## The search is spread over several bot ticks (2 candidate moves each, about 30 ms on a TV CPU), so no single frame stalls the TV.
var _cand = []
var _best = null
var _best_v = -1e9
var _cand_ply = -1

func bot_think(p) -> Array:
	if players.get(side) != p or turn_t < 0.6: return []
	if _cand_ply != plies:
		_cand_ply = plies
		_cand = legal(board, side, ep, castle)
		_cand.shuffle()
		_best = null; _best_v = -1e9
	var them = "b" if side == "w" else "w"
	for _k in 2:
		if _cand.empty(): break
		var m = _cand.pop_back()
		var a = apply(board, m, ep, castle)
		var v = _material(a[0], side)
		var worst = 0.0
		for r in pseudo(a[0], them, a[1], a[2]):
			if a[0][r[1]] != "":
				var nb = apply(a[0], r, a[1], a[2])[0]
				if not attacked(nb, nb.find(them + "K"), side): worst = max(worst, v - _material(nb, side))
		if attacked(a[0], a[0].find(them + "K"), side) and legal(a[0], them, a[1], a[2]).empty(): v += 1000   # mate
		v -= worst
		if v > _best_v:
			_best_v = v
			_best = m
	if not _cand.empty() or _best == null: return []
	var mv = _best
	_best = null
	return [{"t": "sq", "i": mv[0]}, {"t": "sq", "i": mv[1]}]

# ------------------------------------------------------------------ drawing
const SQ = 104.0
var origin = Vector2(960 - 4 * SQ, 540 - 4 * SQ + 20)

func _sq_pos(i: int) -> Vector2:
	return origin + Vector2(_col(i) + 0.5, _row(i) + 0.5) * SQ

## The board, its frame and the coordinates never change: drawn once into the backdrop layer.
func draw_back(ci: CanvasItem) -> void:
	ci.draw_rect(Rect2(0, 0, 1920, 1080), Color("292524"))
	for i in 12: Toon.oval(ci, Vector2(fmod(i * 571.0, 1920.0), fmod(i * 293.0, 1080.0)), 220, 90, Color(1, 1, 1, 0.02))
	Toon.panel(ci, Rect2(origin, Vector2(8, 8) * SQ).grow(26), Color("78350f"), 20, 8, 12)
	for i in 64:
		ci.draw_rect(Rect2(origin + Vector2(_col(i), _row(i)) * SQ, Vector2(SQ, SQ)), Color("b45309") if (_row(i) + _col(i)) % 2 == 1 else Color("fde68a"))
	for c in 8:
		Toon.text(ci, "abcdefgh"[c], origin + Vector2((c + 0.5) * SQ, 8 * SQ + 22), 20, Color("fde68a"), 0)
		Toon.text(ci, str(8 - c), origin + Vector2(-16, (c + 0.5) * SQ + 8), 20, Color("fde68a"), 0)

func draw_stage() -> void:
	for k in last:
		if k >= 0: draw_rect(Rect2(origin + Vector2(_col(k), _row(k)) * SQ, Vector2(SQ, SQ)), Color(0.2, 0.8, 1.0, 0.35))
	var them = "b" if side == "w" else "w"
	var ksq = board.find(side + "K") if board.size() == 64 else -1
	if ksq >= 0 and attacked(board, ksq, them):
		Toon.oval(self, _sq_pos(ksq), SQ * 0.48, SQ * 0.48, Color(1, 0.15, 0.15, 0.55 + 0.2 * sin(t * 8)))
	for p in Party.online():
		var s0 = sel.get(p.pid, -1)
		if s0 >= 0: draw_rect(Rect2(origin + Vector2(_col(s0), _row(s0)) * SQ, Vector2(SQ, SQ)), Color(1, 1, 0, 0.45))
	for i in 64:
		if board.size() == 64 and board[i] != "": _piece(_sq_pos(i), board[i])
	# players beside the board
	for s in ["w", "b"]:
		var p = players.get(s)
		if p == null: continue
		var x = 300.0 if s == "w" else 1620.0
		var active = side == s and state == S.PLAY
		Toon.panel(self, Rect2(x - 170, 420, 340, 300), Color("1e293b") if not active else Color("334155"), 30, 6, 8)
		Toon.buddy(self, Vector2(x, 520), 56, p.color, t, 1.0 + (0.06 * sin(t * 6) if active else 0.0), Vector2.ZERO, 3 if active else 0)
		Toon.text(self, p.name.left(10), Vector2(x, 650), 32, Color.white, 0, 6)
		Toon.text(self, "PUTIH" if s == "w" else "HITAM", Vector2(x, 690), 24, Color("facc15"), 0)
		if active: draw_arc(Vector2(x, 480), 100, -PI / 2, -PI / 2 + TAU * (1.0 - turn_t / TIME), 40, Color("facc15"), 8, true)
	if state == S.REVEAL:
		var s2 = "Remis" if result == "draw" else ("%s menang!" % players[result].name if players.get(result) else "Selesai")
		var w2 = Toon.text_width(s2 + "  ·  " + why, 54) + 100
		Toon.panel(self, Rect2(960 - w2 / 2, 120, w2, 100), Color("facc15"), 50, 8, 10)
		Toon.text(self, s2 + "  ·  " + why, Vector2(960, 188), 54, Toon.INK, 0)

## Chunky cartoon pieces (no font glyphs: the TV may lack them).
func _piece(c: Vector2, pc: String) -> void:
	var fill = Color("f8fafc") if pc[0] == "w" else Color("1f2937")
	var line = Toon.INK if pc[0] == "w" else Color("e5e7eb")
	var pts = PoolVector2Array()
	match pc[1]:
		"P": pts = PoolVector2Array([Vector2(-22, 36), Vector2(22, 36), Vector2(12, 4), Vector2(16, -8), Vector2(0, -26), Vector2(-16, -8), Vector2(-12, 4)])
		"R": pts = PoolVector2Array([Vector2(-26, 38), Vector2(26, 38), Vector2(20, -14), Vector2(26, -14), Vector2(26, -36), Vector2(14, -36), Vector2(14, -26), Vector2(6, -26), Vector2(6, -36), Vector2(-6, -36), Vector2(-6, -26), Vector2(-14, -26), Vector2(-14, -36), Vector2(-26, -36), Vector2(-26, -14), Vector2(-20, -14)])
		"N": pts = PoolVector2Array([Vector2(-24, 38), Vector2(26, 38), Vector2(22, 0), Vector2(14, -30), Vector2(-6, -40), Vector2(-28, -14), Vector2(-20, -4), Vector2(-4, -14), Vector2(-16, 14)])
		"B": pts = PoolVector2Array([Vector2(-24, 38), Vector2(24, 38), Vector2(14, 18), Vector2(20, -6), Vector2(0, -36), Vector2(-20, -6), Vector2(-14, 18)])
		"Q": pts = PoolVector2Array([Vector2(-26, 38), Vector2(26, 38), Vector2(30, -26), Vector2(14, -6), Vector2(8, -38), Vector2(0, -8), Vector2(-8, -38), Vector2(-14, -6), Vector2(-30, -26)])
		"K": pts = PoolVector2Array([Vector2(-26, 38), Vector2(26, 38), Vector2(22, -12), Vector2(6, -12), Vector2(6, -24), Vector2(14, -24), Vector2(14, -32), Vector2(6, -32), Vector2(6, -42), Vector2(-6, -42), Vector2(-6, -32), Vector2(-14, -32), Vector2(-14, -24), Vector2(-6, -24), Vector2(-6, -12), Vector2(-22, -12)])
	for k in pts.size(): pts[k] = c + pts[k] * 1.1
	Toon.oval(self, c + Vector2(0, 40), 30, 9, Color(0, 0, 0, 0.3))
	draw_colored_polygon(pts, fill)
	draw_polyline(Toon.closed(pts), line, 4, true)
