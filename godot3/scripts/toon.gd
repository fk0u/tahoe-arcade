extends Node
## Cartoon drawing kit (autoload "Toon"): thick outlines, soft shadows, glossy highlights and the Tahoe Buddy mascot.
## Everything is drawn with CanvasItem calls (no image assets) and runs on OpenGL ES 2.0 TV GPUs.
## Geometry and fonts are cached: the unit circle per point count, one DynamicFont per size/outline, text widths.

const INK = Color("0b1220")
const PLAYER = [Color("38bdf8"), Color("f43f5e"), Color("22c55e"), Color("eab308"), Color("a855f7"), Color("f97316"), Color("14b8a6"), Color("ec4899")]
const ANSWER = [Color("f43f5e"), Color("3b82f6"), Color("eab308"), Color("22c55e")]
const FONT_PATHS = ["/system/fonts/Roboto-Black.ttf", "/system/fonts/Roboto-Bold.ttf", "/system/fonts/DroidSans-Bold.ttf",
	"/System/Library/Fonts/Supplemental/Arial Rounded Bold.ttf", "/System/Library/Fonts/Supplemental/Arial Bold.ttf"]

const OUTLINE_DIRS = [Vector2(1, 0), Vector2(-1, 0), Vector2(0, 1), Vector2(0, -1), Vector2(0.7, 0.7), Vector2(-0.7, 0.7), Vector2(0.7, -0.7), Vector2(-0.7, -0.7)]
# buddy baking: a 256x256 transparent Viewport renders one buddy (size 90) per request
const BAKE_TEX = 256.0
const BAKE_SIZE = 90.0
const BAKE_CX = 128.0
const BAKE_CY = 124.0
const BAKE_FEET = 214.0   # BAKE_CY + BAKE_SIZE: where the body meets the ground
var _baked = {}
var _bake_queue = {}
var _bake_vp: Viewport
var _bake_canvas: Node2D
var _bake_busy = ""
var _data: DynamicFontData
var _rounded = {}
var _fonts = {}
var _widths = {}
var _unit = {}
## Player look, keyed by colour html (each player's colour is unique): a Party.Player with hat, eyes, emote.
var looks = {}
const HATS = ["Tanpa topi", "Peci", "Mahkota", "Pita", "Topi pesta", "Ikat kepala", "Topi koki", "Helm"]
const EYES = ["Bulat", "Ngantuk", "Berbinar", "Kacamata hitam", "Kacamata bulat"]
const EMOTES = {"wave": "Halo!", "dance": "Joget!", "laugh": "Haha!", "angry": "Grr!", "cry": "Huhu...", "gg": "GG!"}

func _ready() -> void:
	_bake_vp = Viewport.new()
	_bake_vp.size = Vector2(BAKE_TEX, BAKE_TEX)
	_bake_vp.transparent_bg = true
	_bake_vp.usage = Viewport.USAGE_2D
	_bake_vp.render_target_v_flip = true
	_bake_vp.render_target_update_mode = Viewport.UPDATE_DISABLED
	add_child(_bake_vp)
	_bake_canvas = preload("res://scripts/bake_canvas.gd").new()
	_bake_vp.add_child(_bake_canvas)
	VisualServer.connect("frame_post_draw", self, "_bake_done")
	var f = File.new()
	for p in FONT_PATHS:
		if f.file_exists(p):
			_data = DynamicFontData.new()
			_data.font_path = p
			break

func font(size: int, outline := 0) -> Font:
	var k = size * 100 + outline
	if not _fonts.has(k):
		if _data == null:
			_fonts[k] = get_tree().root.get_font("font", "Label")
		else:
			var df = DynamicFont.new()
			df.font_data = _data
			df.size = size
			df.outline_size = outline
			df.outline_color = INK
			df.use_filter = true
			_fonts[k] = df
	return _fonts[k]

## Every font size in use: a size never seen before rasterizes its glyphs on the spot (hundreds of ms on a TV CPU),
## so requested sizes snap to this list and all of it is warmed up at start-up (warm_text).
const SIZES = [16, 20, 24, 26, 28, 30, 32, 34, 36, 40, 44, 52, 60, 64, 72, 80, 90, 110, 120, 150, 180, 220]

static func snap(size: int) -> int:
	var best = SIZES[0]
	for v in SIZES:
		if abs(v - size) < abs(best - size): best = v
	return best

## Draws every glyph at every size once, off-screen, so no game frame pays for rasterizing.
func warm_text(ci: CanvasItem, sz: int) -> void:
	var glyphs = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789 !?.,:;'-+/()%#·~"
	if sz >= 110: glyphs = "0123456789!?ABCDEFGHIJKLMNOPQRSTUVWXYZ"
	font(sz).draw(ci.get_canvas_item(), Vector2(-4000, -4000), glyphs, Color(1, 1, 1, 0.01))

func text_width(s: String, size: int) -> float:
	size = snap(size)
	var k = s + "|" + str(size)
	if not _widths.has(k):
		if _widths.size() > 4000: _widths.clear()
		_widths[k] = font(size).get_string_size(s).x
	return _widths[k]

## Text with a dark cartoon outline. align: -1 left, 0 centre, 1 right. y is the baseline.
func text(ci: CanvasItem, s: String, pos: Vector2, size: int, color: Color, align := 0, outline := 0) -> void:
	size = snap(size)
	var w = text_width(s, size)
	var x = pos.x - (w / 2.0 if align == 0 else (w if align == 1 else 0.0))
	var f = font(size)
	if outline > 0:
		var o = max(2.0, outline * 0.45)
		var ink = alpha(INK, color.a)
		for d in OUTLINE_DIRS:
			ci.draw_string(f, Vector2(x, pos.y) + d * o, s, ink)
	ci.draw_string(f, Vector2(x, pos.y), s, color)

func rounded(r: Rect2, radius: float, steps := 5) -> PoolVector2Array:
	var key = Rect2(r.position.round(), r.size.round())
	var k = [key, int(radius), steps]
	if _rounded.has(k): return _rounded[k]
	if _rounded.size() > 600: _rounded.clear()
	var pts = PoolVector2Array()
	radius = min(radius, min(r.size.x, r.size.y) / 2.0)
	var corners = [r.position + Vector2(r.size.x - radius, radius), r.position + Vector2(r.size.x - radius, r.size.y - radius),
		r.position + Vector2(radius, r.size.y - radius), r.position + Vector2(radius, radius)]
	for c in 4:
		for i in steps + 1:
			var a = -PI / 2 + c * PI / 2 + PI / 2 * i / steps
			pts.append(corners[c] + Vector2(cos(a), sin(a)) * radius)
	_rounded[k] = pts
	return pts

static func center(r: Rect2) -> Vector2:
	return r.position + r.size / 2.0

func closed(pts: PoolVector2Array) -> PoolVector2Array:
	var c = PoolVector2Array(pts)
	c.append(pts[0])
	return c

## A cartoon panel: drop shadow, fill, top shine, thick outline.
func panel(ci: CanvasItem, r: Rect2, color: Color, radius := 28.0, outline := 6.0, shadow := 10.0) -> void:
	if shadow > 0:
		ci.draw_colored_polygon(rounded(Rect2(r.position + Vector2(0, shadow), r.size), radius), Color(0, 0, 0, 0.35))
	var pts = rounded(r, radius)
	ci.draw_colored_polygon(pts, color)
	var shine = Rect2(r.position + Vector2(radius * 0.5, 8), Vector2(r.size.x - radius, min(r.size.y * 0.32, 44.0)))
	ci.draw_colored_polygon(rounded(shine, radius * 0.6), Color(1, 1, 1, 0.12))
	if outline > 0:
		ci.draw_polyline(closed(pts), INK, outline, true)

func ellipse(c: Vector2, rx: float, ry: float, n := 28) -> PoolVector2Array:
	if not _unit.has(n):
		var u = PoolVector2Array()
		for i in n:
			u.append(Vector2(cos(TAU * i / n), sin(TAU * i / n)))
		_unit[n] = u
	# scale + move the cached unit circle in one native call instead of a GDScript loop over the points
	return Transform2D(Vector2(rx, 0), Vector2(0, ry), c).xform(_unit[n])

## A filled oval drawn natively: draw_circle under a scale transform (no per-point GDScript work).
## Note: it resets the canvas transform afterwards, so do not call it inside another draw_set_transform.
func oval(ci: CanvasItem, c: Vector2, rx: float, ry: float, color: Color) -> void:
	if rx <= 0 or ry <= 0: return
	ci.draw_colored_polygon(ellipse(c, rx, ry, 12 if rx < 20 else (20 if rx < 60 else 28)), color)

func oval_line(ci: CanvasItem, c: Vector2, rx: float, ry: float, width: float, color := INK) -> void:
	if rx <= 0 or ry <= 0: return
	var k = ry / rx
	ci.draw_set_transform(c, 0, Vector2(1, k))
	ci.draw_arc(Vector2.ZERO, rx, 0, TAU, 32, color, width / sqrt(k) if k < 1 else width, true)
	ci.draw_set_transform(Vector2.ZERO, 0, Vector2.ONE)

func blob(ci: CanvasItem, c: Vector2, rx: float, ry: float, color: Color, outline := 6.0) -> void:
	if outline > 0:
		oval(ci, c, rx + outline * 0.5, ry + outline * 0.5, INK)
		oval(ci, c, rx - outline * 0.5, ry - outline * 0.5, color)
	else:
		oval(ci, c, rx, ry, color)

## The Tahoe Buddy: a round jelly creature that breathes and blinks. squash > 1 is wide and flat; look is where the
## eyes point (-1..1); mood: 0 happy, 1 surprised, 2 dizzy, 3 determined.
## The Tahoe Buddy. Its body (shadow, feet, jelly, belly, gloss) is baked once per colour into a texture and drawn as
## one squashed quad; the face (eyes, blink, gaze, mood, mouth, cheeks) is drawn live on top, so expressions stay alive
## at the cost of a few small shapes. Until a colour's bake is ready the full vector path is used.
## A decorative buddy (menus, icons): never wears a player's hat, eyes or emote even if it shares their colour.
func mascot(ci: CanvasItem, pos: Vector2, size: float, color: Color, t: float, squash := 1.0, look := Vector2.ZERO, mood := 0, seed_ := 0.0) -> void:
	_draw_buddy(ci, pos, size, color, t, squash, look, mood, seed_, null)

## A player's buddy: wears that player's look (found by colour, which is unique per player).
func buddy(ci: CanvasItem, pos: Vector2, size: float, color: Color, t: float, squash := 1.0, look := Vector2.ZERO, mood := 0, seed_ := 0.0) -> void:
	_draw_buddy(ci, pos, size, color, t, squash, look, mood, seed_, looks.get(color.to_html(false)))

func _draw_buddy(ci: CanvasItem, pos: Vector2, size: float, color: Color, t: float, squash: float, look: Vector2, mood: int, seed_: float, who) -> void:
	var key = color.to_html(false)
	var eyes = 0
	var emote = ""
	var blink = -1
	var mouth = 0
	if who != null:
		eyes = who.eyes
		if OS.get_ticks_msec() < who.emote_until: emote = who.emote
	# emote poses move and stretch the whole body
	var et = t * 1.0
	match emote:
		"dance":
			pos += Vector2(sin(et * 9) * size * 0.25, -abs(sin(et * 9)) * size * 0.35)
			squash *= 1.0 + 0.12 * cos(et * 18)
		"laugh":
			pos.y -= abs(sin(et * 14)) * size * 0.12
			squash *= 1.06; blink = 1; mouth = 1
		"angry":
			pos.x += sin(et * 60) * size * 0.05
			mood = 3; squash *= 1.08
		"cry":
			squash *= 0.94; mouth = 2
		"wave", "gg":
			pos.y -= abs(sin(et * 6)) * size * 0.06
	var tex = _baked.get(key)
	var breathe = 1.0 + 0.035 * sin(t * 2.6 + seed_ * 1.7)
	var sx = squash * breathe
	var sy = 1.0 / squash / breathe
	if tex == null:
		if not _bake_queue.has(key): _bake_queue[key] = [color]
		_body(ci, pos, size, color, size * sx, size * sy)
	else:
		var k = size / BAKE_SIZE
		ci.draw_texture_rect(tex, Rect2(pos.x - BAKE_CX * k * sx, pos.y + size - BAKE_FEET * k * sy, BAKE_TEX * k * sx, BAKE_TEX * k * sy), false)
	_face(ci, pos, size, size * sx, size * sy, t, look, mood, seed_, blink, eyes, mouth)
	if who != null:
		if who.hat > 0: _hat(ci, who.hat, pos, size, size * sx, size * sy, t)
		if emote != "": _emote(ci, emote, pos, size, size * sx, size * sy, t, color)

## Hats sit on the top of the head and follow its squash.
func _hat(ci: CanvasItem, hat: int, pos: Vector2, size: float, rx: float, ry: float, t: float) -> void:
	var top = Vector2(pos.x, pos.y + size - 2.0 * ry)
	var w = rx * 0.9
	var o = max(3.0, size * 0.06)
	match hat:
		1:   # peci
			var r = Rect2(top.x - w * 0.62, top.y - size * 0.3, w * 1.24, size * 0.42)
			ci.draw_colored_polygon(rounded(r.grow(o * 0.5), size * 0.14, 3), INK)
			ci.draw_colored_polygon(rounded(r, size * 0.12, 3), Color("1f2937"))
			ci.draw_line(Vector2(r.position.x + 4, r.end.y - size * 0.1), Vector2(r.end.x - 4, r.end.y - size * 0.1), Color("374151"), size * 0.05)
		2:   # mahkota
			var b = top.y + size * 0.06
			var pts = PoolVector2Array([Vector2(top.x - w * 0.55, b), Vector2(top.x - w * 0.6, b - size * 0.42), Vector2(top.x - w * 0.28, b - size * 0.2),
				Vector2(top.x, b - size * 0.5), Vector2(top.x + w * 0.28, b - size * 0.2), Vector2(top.x + w * 0.6, b - size * 0.42), Vector2(top.x + w * 0.55, b)])
			ci.draw_colored_polygon(pts, Color("facc15"))
			ci.draw_polyline(closed(pts), INK, o, true)
			ci.draw_circle(Vector2(top.x, b - size * 0.12), size * 0.07, Color("f43f5e"))
		3:   # pita
			var c = top + Vector2(rx * 0.35, size * 0.05)
			for sx in [-1, 1]:
				var pts = PoolVector2Array([c, c + Vector2(sx * size * 0.32, -size * 0.2), c + Vector2(sx * size * 0.32, size * 0.18)])
				ci.draw_colored_polygon(pts, Color("ec4899"))
				ci.draw_polyline(closed(pts), INK, o * 0.8, true)
			ci.draw_circle(c, size * 0.09, Color("f9a8d4"))
		4:   # topi pesta
			var b = top.y + size * 0.08
			var tip = Vector2(top.x + size * 0.08, b - size * 0.75)
			var pts = PoolVector2Array([Vector2(top.x - size * 0.3, b), tip, Vector2(top.x + size * 0.3, b)])
			ci.draw_colored_polygon(pts, Color("a855f7"))
			ci.draw_line(Vector2(top.x - size * 0.16, b - size * 0.3), Vector2(top.x + size * 0.2, b - size * 0.34), Color("facc15"), size * 0.08)
			ci.draw_polyline(closed(pts), INK, o, true)
			ci.draw_circle(tip, size * 0.1, Color("facc15"))
		5:   # ikat kepala
			var y = top.y + ry * 0.38
			ci.draw_line(Vector2(pos.x - rx * 0.86, y), Vector2(pos.x + rx * 0.86, y), INK, size * 0.2)
			ci.draw_line(Vector2(pos.x - rx * 0.84, y), Vector2(pos.x + rx * 0.84, y), Color("dc2626"), size * 0.13)
			var tail = Vector2(pos.x + rx * 0.9, y)
			ci.draw_line(tail, tail + Vector2(size * 0.35, size * (0.1 + 0.08 * sin(t * 9))), Color("dc2626"), size * 0.09)
			ci.draw_line(tail, tail + Vector2(size * 0.3, size * (0.3 + 0.08 * sin(t * 9 + 1))), Color("dc2626"), size * 0.09)
		6:   # topi koki
			var b = top.y + size * 0.08
			var r = Rect2(top.x - w * 0.45, b - size * 0.28, w * 0.9, size * 0.3)
			ci.draw_colored_polygon(rounded(r.grow(o * 0.5), 6, 2), INK)
			ci.draw_colored_polygon(rounded(r, 5, 2), Color.white)
			for k in [-1, 0, 1]:
				blob(ci, Vector2(top.x + k * w * 0.32, b - size * 0.45), size * 0.24, size * 0.22, Color.white, o * 0.8)
		7:   # helm
			var c = Vector2(pos.x, top.y + ry * 0.55)
			var pts = PoolVector2Array()
			for i in 15:
				var a = PI + PI * i / 14.0
				pts.append(c + Vector2(cos(a) * rx * 1.04, sin(a) * ry * 0.62))
			ci.draw_colored_polygon(pts, Color("f8fafc"))
			ci.draw_polyline(closed(pts), INK, o, true)
			ci.draw_line(c + Vector2(-rx * 0.15, -ry * 0.6), c + Vector2(-rx * 0.15, 0), Color("ef4444"), size * 0.1)
			ci.draw_line(c + Vector2(rx * 0.15, -ry * 0.6), c + Vector2(rx * 0.15, 0), Color("ef4444"), size * 0.1)

## The emote: hands for the gesture and a speech bubble above the head.
func _emote(ci: CanvasItem, e: String, pos: Vector2, size: float, rx: float, ry: float, t: float, color: Color) -> void:
	var mid = Vector2(pos.x, pos.y + size - ry)
	var hand = color.lightened(0.15)
	var hr = size * 0.17
	match e:
		"wave":
			var a = -0.9 + 0.5 * sin(t * 14)
			var h = mid + Vector2(rx * 0.95, -ry * 0.1) + Vector2(cos(a), sin(a)) * size * 0.55
			blob(ci, h, hr, hr, hand, max(3.0, size * 0.05))
		"gg":
			var clap = abs(sin(t * 12)) * size * 0.18
			for sx in [-1, 1]:
				blob(ci, mid + Vector2(sx * (size * 0.2 + clap), ry * 0.25), hr, hr, hand, max(3.0, size * 0.05))
		"dance":
			for sx in [-1, 1]:
				blob(ci, mid + Vector2(sx * rx * 1.05, -ry * (0.4 + 0.3 * sin(t * 9 + sx))), hr, hr, hand, max(3.0, size * 0.05))
			text(ci, "~", mid + Vector2(rx * 1.3, -ry * 1.2 + sin(t * 6) * 10), int(size * 0.7), Color.white, 0)
		"angry":
			for k in 2:
				var u = fmod(t * 1.5 + k * 0.5, 1.0)
				oval(ci, mid + Vector2((k * 2 - 1) * rx * 0.6, -ry * 1.1 - u * size * 0.6), size * 0.14 * (1 + u), size * 0.1 * (1 + u), Color(1, 1, 1, 0.6 * (1 - u)))
		"cry":
			for sx in [-1, 1]:
				var u = fmod(t * 1.6 + (sx + 1) * 0.3, 1.0)
				ci.draw_circle(mid + Vector2(sx * rx * 0.33, -ry * 0.05 + u * size * 0.7), size * 0.06, Color(0.55, 0.85, 1.0, 1.0 - u))
	var label = EMOTES.get(e, "")
	var fs = int(clamp(size * 0.45, 20, 44))
	var w = text_width(label, fs) + fs * 1.1
	var c = Vector2(pos.x, pos.y + size - 2.0 * ry - size * 0.55)
	var r = Rect2(c.x - w / 2, c.y - fs * 1.2, w, fs * 1.5)
	ci.draw_colored_polygon(rounded(r.grow(3), fs * 0.6, 3), INK)
	ci.draw_colored_polygon(rounded(r, fs * 0.6, 3), Color.white)
	ci.draw_colored_polygon(PoolVector2Array([Vector2(c.x - 8, r.end.y - 1), Vector2(c.x + 8, r.end.y - 1), Vector2(c.x, r.end.y + 12)]), Color.white)
	text(ci, label, Vector2(c.x, r.end.y - fs * 0.38), fs, INK, 0)

## Bakes every player colour up front, so no bake happens mid-game.
func prewarm() -> void:
	for c in PLAYER + [Color("374151"), Color("f97316")]:
		var key = c.to_html(false)
		if not _baked.has(key): _bake_queue[key] = [c]

func buddy_vector(ci: CanvasItem, pos: Vector2, size: float, color: Color, t: float, squash := 1.0, look := Vector2.ZERO, mood := 0, seed_ := 0.0) -> void:
	var breathe = 1.0 + 0.035 * sin(t * 2.6 + seed_ * 1.7)
	_body(ci, pos, size, color, size * squash * breathe, size / squash / breathe)
	_face(ci, pos, size, size * squash * breathe, size / squash / breathe, t, look, mood, seed_, -1, 0, 0)

func _body(ci: CanvasItem, pos: Vector2, size: float, color: Color, rx: float, ry: float) -> void:
	var base = pos + Vector2(0, size - ry)
	var squash = rx / size
	oval(ci, pos + Vector2(0, size * 0.98), size * squash, size * 0.26, Color(0, 0, 0, 0.14))
	oval(ci, pos + Vector2(0, size * 0.98), size * 0.72 * squash, size * 0.18, Color(0, 0, 0, 0.22))
	for sx in [-1, 1]:
		blob(ci, pos + Vector2(sx * rx * 0.42, size * 0.9), size * 0.2, size * 0.12, color.darkened(0.25), max(3.0, size * 0.06))
	blob(ci, base, rx, ry, color, max(4.0, size * 0.09))
	oval(ci, base + Vector2(0, ry * 0.45), rx * 0.7, ry * 0.35, color.darkened(0.15))
	oval(ci, base + Vector2(-rx * 0.38, -ry * 0.45), rx * 0.22, ry * 0.14, Color(1, 1, 1, 0.55))
	ci.draw_circle(base + Vector2(-rx * 0.12, -ry * 0.62), size * 0.05, Color(1, 1, 1, 0.7))
	ci.draw_arc(base, rx * 0.86, 0.2, 1.3, 10, Color(1, 1, 1, 0.18), size * 0.07, true)

func _face(ci: CanvasItem, pos: Vector2, size: float, rx: float, ry: float, t: float, look: Vector2, mood: int, seed_: float, force_blink: int, eyes := 0, mouth := 0) -> void:
	var base = pos + Vector2(0, size - ry)
	var blink = fmod(t + seed_, 3.7) < 0.12 if force_blink < 0 else force_blink == 1
	var eye_y = base.y - ry * 0.12
	for sx in [-1, 1]:
		var e = Vector2(base.x + sx * rx * 0.33, eye_y)
		if mood == 2:
			ci.draw_line(e + Vector2(-8, -8) * size / 60, e + Vector2(8, 8) * size / 60, INK, size * 0.08, true)
			ci.draw_line(e + Vector2(-8, 8) * size / 60, e + Vector2(8, -8) * size / 60, INK, size * 0.08, true)
		elif eyes == 3:
			pass   # sunglasses drawn below, over both eyes
		elif blink:
			if force_blink == 1:   # happy closed eyes: ^ ^
				ci.draw_line(e + Vector2(-size * 0.12, size * 0.04), e + Vector2(0, -size * 0.06), INK, size * 0.07, true)
				ci.draw_line(e + Vector2(0, -size * 0.06), e + Vector2(size * 0.12, size * 0.04), INK, size * 0.07, true)
			else:
				ci.draw_line(e + Vector2(-size * 0.13, 0), e + Vector2(size * 0.13, 0), INK, size * 0.07, true)
		else:
			var big = 1.15 if eyes == 2 else 1.0
			oval(ci, e, size * 0.17 * big, size * (0.22 if mood == 1 else 0.19) * big, Color.white)
			ci.draw_circle(e + look * size * 0.06 + Vector2(0, size * 0.02), size * 0.09 * big, INK)
			ci.draw_circle(e + look * size * 0.06 + Vector2(-size * 0.03, -size * 0.03), size * 0.03 * big, Color.white)
			if eyes == 2:
				ci.draw_circle(e + look * size * 0.06 + Vector2(size * 0.035, size * 0.045), size * 0.018, Color.white)
			elif eyes == 1:   # sleepy: lid over the top half
				var lid = PoolVector2Array()
				for i in 9:
					var a = PI + PI * i / 8.0
					lid.append(e + Vector2(cos(a) * size * 0.19, sin(a) * size * 0.21))
				lid.append(e + Vector2(size * 0.19, size * 0.02)); lid.append(e + Vector2(-size * 0.19, size * 0.02))
				ci.draw_colored_polygon(lid, Color(0.15, 0.18, 0.26))
			elif eyes == 4:
				ci.draw_arc(e, size * 0.24, 0, TAU, 16, INK, size * 0.06, true)
		if mood == 3:
			ci.draw_line(e + Vector2(-sx * size * 0.2, -size * 0.3), e + Vector2(sx * size * 0.12, -size * 0.2), INK, size * 0.07, true)
	if eyes == 3 and mood != 2:
		var l = Vector2(base.x - rx * 0.33, eye_y)
		var r = Vector2(base.x + rx * 0.33, eye_y)
		ci.draw_line(l, r, INK, size * 0.07)
		for e in [l, r]:
			ci.draw_colored_polygon(rounded(Rect2(e.x - size * 0.2, e.y - size * 0.12, size * 0.4, size * 0.24), size * 0.1, 3), INK)
			ci.draw_line(e + Vector2(-size * 0.12, -size * 0.06), e + Vector2(-size * 0.04, -size * 0.06), Color(1, 1, 1, 0.5), size * 0.03)
	elif eyes == 4 and mood != 2:
		ci.draw_line(Vector2(base.x - rx * 0.33 + size * 0.24, eye_y), Vector2(base.x + rx * 0.33 - size * 0.24, eye_y), INK, size * 0.05)
	var m = Vector2(base.x, base.y + ry * 0.22)
	if mood == 1 or mouth == 1:
		oval(ci, m, size * (0.13 if mouth == 1 else 0.09), size * 0.12, INK)
		if mouth == 1: oval(ci, m + Vector2(0, size * 0.05), size * 0.07, size * 0.04, Color("f87171"))
	elif mouth == 2:
		ci.draw_arc(m + Vector2(0, size * 0.1), size * 0.13, PI + 0.4, TAU - 0.4, 10, INK, size * 0.07, true)
	else:
		ci.draw_arc(m + Vector2(0, -size * 0.08), size * 0.16, 0.25, PI - 0.25, 10, INK, size * 0.07, true)
	for sx in [-1, 1]:
		oval(ci, Vector2(base.x + sx * rx * 0.58, eye_y + size * 0.2), size * 0.1, size * 0.06, Color(1, 0.45, 0.55, 0.5))

func star(ci: CanvasItem, c: Vector2, r: float, color: Color, outline := 0.0) -> void:
	var pts = PoolVector2Array()
	for i in 10:
		var a = PI / 5 * i - PI / 2
		pts.append(c + Vector2(cos(a), sin(a)) * (r if i % 2 == 0 else r * 0.45))
	ci.draw_colored_polygon(pts, color)
	if outline > 0:
		ci.draw_polyline(closed(pts), INK, outline, true)

## Static backdrop: sky gradient and rolling cartoon hills (drawn once into a static layer).
func scenery(ci: CanvasItem, t: float, top: Color, bottom: Color, hill_a: Color, hill_b: Color) -> void:
	ci.draw_polygon(PoolVector2Array([Vector2(0, 0), Vector2(1920, 0), Vector2(1920, 1080), Vector2(0, 1080)]), PoolColorArray([top, top, bottom, bottom]))
	for layer in 2:
		var pts = PoolVector2Array()
		var col: Color = hill_a if layer == 0 else hill_b
		var base_y = 820.0 + layer * 90
		for i in 33:
			var x = i * 60.0
			pts.append(Vector2(x, base_y - 60 * sin(x / (300.0 - layer * 80) + t * 0.05 * (layer + 1) + layer * 2.0) - 30 * sin(x / 120.0 + layer)))
		pts.append(Vector2(1920, 1080)); pts.append(Vector2(0, 1080))
		ci.draw_colored_polygon(pts, col)

## Live sky details over a static backdrop: twinkling sparkles and drifting clouds.
func sky_life(ci: CanvasItem, t: float) -> void:
	for i in 14:
		var tw = 0.5 + 0.5 * sin(t * (1.3 + i * 0.17) + i * 2.1)
		ci.draw_circle(Vector2(fmod(i * 467.0, 1920.0), 40.0 + fmod(i * 131.0, 420.0)), 2.0 + 2.5 * tw, Color(1, 1, 1, 0.12 + 0.3 * tw))
	for i in 6:
		var x = fmod(i * 380.0 + t * (14 + i * 3), 2300.0) - 200
		var y = 120.0 + (i * 97) % 260
		oval(ci, Vector2(x, y), 80, 40, Color(1, 1, 1, 0.07))
		oval(ci, Vector2(x + 60, y - 18), 60, 36, Color(1, 1, 1, 0.07))

static func alpha(c: Color, a: float) -> Color:
	return Color(c.r, c.g, c.b, a)


func _process(_dt: float) -> void:
	if _bake_busy != "" or _bake_queue.empty():
		return
	_bake_busy = _bake_queue.keys()[0]
	var spec = _bake_queue[_bake_busy]
	_bake_queue.erase(_bake_busy)
	_bake_canvas.spec = spec
	_bake_canvas.update()
	_bake_vp.render_target_update_mode = Viewport.UPDATE_ONCE

var _bake_wait = 0

func _bake_done() -> void:
	if _bake_busy == "":
		return
	_bake_wait += 1
	if _bake_wait < 2:   # the frame that requested the render, then the frame that drew it
		return
	_bake_wait = 0
	var img = _bake_vp.get_texture().get_data()
	var tex = ImageTexture.new()
	tex.create_from_image(img, Texture.FLAG_FILTER | Texture.FLAG_MIPMAPS)
	_baked[_bake_busy] = tex
	_bake_busy = ""
