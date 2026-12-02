class_name Toon
## Cartoon drawing kit: thick outlines, soft shadows, glossy highlights, and the Tahoe Buddy mascot.
## Everything is drawn with CanvasItem calls, so the art is crisp at any TV resolution and needs no image assets.

const INK := Color("0b1220")
const PLAYER := [Color("38bdf8"), Color("f43f5e"), Color("22c55e"), Color("eab308"), Color("a855f7"), Color("f97316"), Color("14b8a6"), Color("ec4899")]
const ANSWER := [Color("f43f5e"), Color("3b82f6"), Color("eab308"), Color("22c55e")]

static var _font: Font

static func font() -> Font:
	if _font == null:
		var f = SystemFont.new()
		f.font_names = PackedStringArray(["Nunito", "Baloo 2", "Roboto", "sans-serif"])
		f.font_weight = 800
		f.antialiasing = TextServer.FONT_ANTIALIASING_GRAY
		_font = f
	return _font

## Text with a dark cartoon outline. align: -1 left, 0 centre, 1 right. y is the baseline.
static func text(ci: CanvasItem, s: String, pos: Vector2, size: int, color: Color, align := 0, outline := 0, outline_color := INK) -> void:
	var f = font()
	var w = text_width(s, size)
	var x = pos.x - (w / 2.0 if align == 0 else (w if align == 1 else 0.0))
	if outline > 0:
		ci.draw_string_outline(f, Vector2(x, pos.y), s, HORIZONTAL_ALIGNMENT_LEFT, -1, size, outline, outline_color)
	ci.draw_string(f, Vector2(x, pos.y), s, HORIZONTAL_ALIGNMENT_LEFT, -1, size, color)

static var _widths := {}

## Text widths are cached: the same labels are measured every frame.
static func text_width(s: String, size: int) -> float:
	var k = s + "|" + str(size)
	if not _widths.has(k):
		if _widths.size() > 4000: _widths.clear()
		_widths[k] = font().get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
	return _widths[k]

static func rounded(r: Rect2, radius: float, steps := 6) -> PackedVector2Array:
	var pts = PackedVector2Array()
	radius = min(radius, min(r.size.x, r.size.y) / 2.0)
	var corners = [r.position + Vector2(r.size.x - radius, radius), r.position + Vector2(r.size.x - radius, r.size.y - radius),
		r.position + Vector2(radius, r.size.y - radius), r.position + Vector2(radius, radius)]
	for c in 4:
		for i in steps + 1:
			var a = -PI / 2 + c * PI / 2 + PI / 2 * i / steps
			pts.append(corners[c] + Vector2(cos(a), sin(a)) * radius)
	return pts

## A cartoon panel: drop shadow, fill, top shine, thick outline.
static func panel(ci: CanvasItem, r: Rect2, color: Color, radius := 28.0, outline := 6.0, shadow := 10.0) -> void:
	if shadow > 0:
		ci.draw_colored_polygon(rounded(Rect2(r.position + Vector2(0, shadow), r.size), radius), Color(0, 0, 0, 0.35))
	var pts = rounded(r, radius)
	ci.draw_colored_polygon(pts, color)
	var shine = Rect2(r.position + Vector2(radius * 0.5, 8), Vector2(r.size.x - radius, min(r.size.y * 0.32, 44.0)))
	ci.draw_colored_polygon(rounded(shine, radius * 0.6), Color(1, 1, 1, 0.12))
	if outline > 0:
		var closed = pts.duplicate()
		closed.append(pts[0])
		ci.draw_polyline(closed, INK, outline, true)

static var _unit := {}

## Ellipse outline points. The unit circle per point count is computed once and reused every frame.
static func ellipse(center: Vector2, rx: float, ry: float, n := 32) -> PackedVector2Array:
	var u: PackedVector2Array = _unit.get(n, PackedVector2Array())
	if u.is_empty():
		for i in n:
			u.append(Vector2(cos(TAU * i / n), sin(TAU * i / n)))
		_unit[n] = u
	var pts = PackedVector2Array()
	pts.resize(n)
	for i in n:
		pts[i] = center + Vector2(u[i].x * rx, u[i].y * ry)
	return pts

static func blob(ci: CanvasItem, c: Vector2, rx: float, ry: float, color: Color, outline := 6.0) -> void:
	var pts = ellipse(c, rx, ry)
	ci.draw_colored_polygon(pts, color)
	if outline > 0:
		var closed = pts.duplicate(); closed.append(pts[0])
		ci.draw_polyline(closed, INK, outline, true)

## The Tahoe Buddy: a round jelly creature. squash > 1 is wide and flat; look is where the eyes point (-1..1);
## mood: 0 happy, 1 surprised, 2 dizzy, 3 determined.
static func buddy(ci: CanvasItem, pos: Vector2, size: float, color: Color, t: float, squash := 1.0, look := Vector2.ZERO, mood := 0, blink_seed := 0.0) -> void:
	var breathe = 1.0 + 0.035 * sin(t * 2.6 + blink_seed * 1.7)
	var rx = size * squash * breathe
	var ry = size / squash / breathe
	var base = pos + Vector2(0, size - ry)
	# soft two-step contact shadow
	ci.draw_colored_polygon(ellipse(pos + Vector2(0, size * 0.98), size * 1.0 * squash, size * 0.26), Color(0, 0, 0, 0.14))
	ci.draw_colored_polygon(ellipse(pos + Vector2(0, size * 0.98), size * 0.72 * squash, size * 0.18), Color(0, 0, 0, 0.22))
	# little feet peeking out under the body
	for sx in [-1, 1]:
		blob(ci, pos + Vector2(sx * rx * 0.42, size * 0.9), size * 0.2, size * 0.12, color.darkened(0.25), max(3.0, size * 0.06))
	# body with darker belly band and gloss
	blob(ci, base, rx, ry, color, max(4.0, size * 0.09))
	ci.draw_colored_polygon(ellipse(base + Vector2(0, ry * 0.45), rx * 0.7, ry * 0.35), color.darkened(0.15))
	ci.draw_colored_polygon(ellipse(base + Vector2(-rx * 0.38, -ry * 0.45), rx * 0.22, ry * 0.14), Color(1, 1, 1, 0.55))
	ci.draw_circle(base + Vector2(-rx * 0.12, -ry * 0.62), size * 0.05, Color(1, 1, 1, 0.7))
	# rim light on the lower right edge
	ci.draw_arc(base, rx * 0.86, 0.2, 1.3, 12, Color(1, 1, 1, 0.18), size * 0.07, true)
	# eyes
	var blink = fmod(t + blink_seed, 3.7) < 0.12
	var eye_y = base.y - ry * 0.12
	for sx in [-1, 1]:
		var e = Vector2(base.x + sx * rx * 0.33, eye_y)
		if mood == 2:
			ci.draw_line(e + Vector2(-8, -8) * size / 60, e + Vector2(8, 8) * size / 60, INK, size * 0.08, true)
			ci.draw_line(e + Vector2(-8, 8) * size / 60, e + Vector2(8, -8) * size / 60, INK, size * 0.08, true)
		elif blink:
			ci.draw_line(e + Vector2(-size * 0.13, 0), e + Vector2(size * 0.13, 0), INK, size * 0.07, true)
		else:
			ci.draw_colored_polygon(ellipse(e, size * 0.17, size * (0.22 if mood == 1 else 0.19)), Color.WHITE)
			ci.draw_circle(e + look * size * 0.06 + Vector2(0, size * 0.02), size * 0.09, INK)
			ci.draw_circle(e + look * size * 0.06 + Vector2(-size * 0.03, -size * 0.03), size * 0.03, Color.WHITE)
		if mood == 3:
			ci.draw_line(e + Vector2(-sx * size * 0.2, -size * 0.3), e + Vector2(sx * size * 0.12, -size * 0.2), INK, size * 0.07, true)
	# mouth
	var m = Vector2(base.x, base.y + ry * 0.22)
	if mood == 1:
		ci.draw_colored_polygon(ellipse(m, size * 0.09, size * 0.12), INK)
	else:
		ci.draw_arc(m + Vector2(0, -size * 0.08), size * 0.16, 0.25, PI - 0.25, 12, INK, size * 0.07, true)
	# cheeks
	for sx in [-1, 1]:
		ci.draw_colored_polygon(ellipse(Vector2(base.x + sx * rx * 0.58, eye_y + size * 0.2), size * 0.1, size * 0.06), Color(1, 0.45, 0.55, 0.5))

static func star(ci: CanvasItem, c: Vector2, r: float, color: Color, outline := 0.0) -> void:
	var pts = PackedVector2Array()
	for i in 10:
		var a = PI / 5 * i - PI / 2
		pts.append(c + Vector2(cos(a), sin(a)) * (r if i % 2 == 0 else r * 0.45))
	ci.draw_colored_polygon(pts, color)
	if outline > 0:
		pts.append(pts[0]); ci.draw_polyline(pts, INK, outline, true)

## A sky gradient with rolling cartoon hills and drifting clouds.
static func scenery(ci: CanvasItem, t: float, top: Color, bottom: Color, hill_a: Color, hill_b: Color) -> void:
	var sky = PackedVector2Array([Vector2(0, 0), Vector2(1920, 0), Vector2(1920, 1080), Vector2(0, 1080)])
	ci.draw_polygon(sky, PackedColorArray([top, top, bottom, bottom]))
	for i in 18:
		var tw = 0.5 + 0.5 * sin(t * (1.3 + i * 0.17) + i * 2.1)
		var sp = Vector2(fmod(i * 467.0, 1920.0), 40.0 + fmod(i * 131.0, 420.0))
		ci.draw_circle(sp, 2.0 + 2.5 * tw, Color(1, 1, 1, 0.12 + 0.3 * tw))
	for i in 7:
		var x = fmod(i * 340.0 + t * (14 + i * 3), 2300.0) - 200
		var y = 120.0 + (i * 97) % 260
		for k in 3:
			ci.draw_colored_polygon(ellipse(Vector2(x + k * 55, y - (k % 2) * 22), 70, 42), Color(1, 1, 1, 0.07))
	for layer in 2:
		var pts = PackedVector2Array()
		var col: Color = hill_a if layer == 0 else hill_b
		var base_y = 820.0 + layer * 90
		for i in 49:
			var x = i * 40.0
			pts.append(Vector2(x, base_y - 60 * sin(x / (300.0 - layer * 80) + t * 0.05 * (layer + 1) + layer * 2.0) - 30 * sin(x / 120.0 + layer)))
		pts.append(Vector2(1920, 1080)); pts.append(Vector2(0, 1080))
		ci.draw_colored_polygon(pts, col)
