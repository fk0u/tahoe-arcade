class_name QR
## A small QR Code encoder (byte mode, error correction L, versions 1-5, mask 0), enough for the room link.
## Follows ISO/IEC 18004; structure after Project Nayuki's reference encoder.

const DATA_L := [0, 19, 34, 55, 80, 108]   # data codewords per version (one block)
const ECC_L := [0, 7, 10, 15, 20, 26]       # error correction codewords
const ALIGN := [[], [], [6, 18], [6, 22], [6, 26], [6, 30]]

## Returns a square array of rows of bools (true = dark), or an empty array if the text is too long.
static func encode(text: String) -> Array:
	var bytes = text.to_utf8_buffer()
	var ver = 0
	for v in range(1, 6):
		if 4 + 8 + bytes.size() * 8 <= DATA_L[v] * 8:
			ver = v
			break
	if ver == 0:
		return []
	var bits: Array[int] = []
	_put(bits, 0b0100, 4)
	_put(bits, bytes.size(), 8)
	for b in bytes:
		_put(bits, b, 8)
	var cap: int = DATA_L[ver] * 8
	_put(bits, 0, min(4, cap - bits.size()))
	while bits.size() % 8 != 0:
		bits.append(0)
	var data: Array[int] = []
	for i in range(0, bits.size(), 8):
		var v = 0
		for j in 8:
			v = (v << 1) | bits[i + j]
		data.append(v)
	var pad = 0xEC
	while data.size() < DATA_L[ver]:
		data.append(pad)
		pad = 0x11 if pad == 0xEC else 0xEC
	var ecc = _remainder(data, _divisor(ECC_L[ver]))
	var all: Array[int] = data.duplicate()
	all.append_array(ecc)

	var size = ver * 4 + 17
	var mod = []
	var fn = []
	for y in size:
		var r = []; var f = []
		r.resize(size); f.resize(size); r.fill(false); f.fill(false)
		mod.append(r); fn.append(f)
	var set_fn = func(x: int, y: int, dark: bool) -> void:
		mod[y][x] = dark; fn[y][x] = true
	for i in size:
		set_fn.call(6, i, i % 2 == 0)
		set_fn.call(i, 6, i % 2 == 0)
	for c in [Vector2i(3, 3), Vector2i(size - 4, 3), Vector2i(3, size - 4)]:
		for dy in range(-4, 5):
			for dx in range(-4, 5):
				var x: int = c.x + dx; var y: int = c.y + dy
				if x >= 0 and x < size and y >= 0 and y < size:
					var d: int = max(abs(dx), abs(dy))
					set_fn.call(x, y, d != 2 and d != 4)
	var al: Array = ALIGN[ver]
	for i in al.size():
		for j in al.size():
			if (i == 0 and j == 0) or (i == 0 and j == al.size() - 1) or (i == al.size() - 1 and j == 0):
				continue
			for dy in range(-2, 3):
				for dx in range(-2, 3):
					set_fn.call(al[i] + dx, al[j] + dy, max(abs(dx), abs(dy)) != 1)
	_format(mod, fn, size, set_fn)

	var i = 0
	var right = size - 1
	while right >= 1:
		if right == 6:
			right = 5
		for vert in size:
			for j in 2:
				var x = right - j
				var upward = ((right + 1) & 2) == 0
				var y = size - 1 - vert if upward else vert
				if not fn[y][x] and i < all.size() * 8:
					mod[y][x] = ((all[i >> 3] >> (7 - (i & 7))) & 1) == 1
					i += 1
		right -= 2
	for y in size:
		for x in size:
			if not fn[y][x] and (x + y) % 2 == 0:
				mod[y][x] = not mod[y][x]
	return mod

static func _format(mod: Array, fn: Array, size: int, set_fn: Callable) -> void:
	var data = (1 << 3) | 0   # ECC L, mask 0
	var rem = data
	for k in 10:
		rem = (rem << 1) ^ ((rem >> 9) * 0x537)
	var b = ((data << 10) | rem) ^ 0x5412
	var bit = func(k: int) -> bool: return ((b >> k) & 1) == 1
	for k in 6:
		set_fn.call(8, k, bit.call(k))
	set_fn.call(8, 7, bit.call(6))
	set_fn.call(8, 8, bit.call(7))
	set_fn.call(7, 8, bit.call(8))
	for k in range(9, 15):
		set_fn.call(14 - k, 8, bit.call(k))
	for k in 8:
		set_fn.call(size - 1 - k, 8, bit.call(k))
	for k in range(8, 15):
		set_fn.call(8, size - 15 + k, bit.call(k))
	set_fn.call(8, size - 8, true)

static func _put(bits: Array[int], v: int, n: int) -> void:
	for k in range(n - 1, -1, -1):
		bits.append((v >> k) & 1)

static func _mul(x: int, y: int) -> int:
	var z = 0
	for k in range(7, -1, -1):
		z = (z << 1) ^ ((z >> 7) * 0x11D)
		z ^= ((y >> k) & 1) * x
	return z & 0xFF

static func _divisor(deg: int) -> Array[int]:
	var r: Array[int] = []
	r.resize(deg); r.fill(0)
	r[deg - 1] = 1
	var root = 1
	for k in deg:
		for j in deg:
			r[j] = _mul(r[j], root)
			if j + 1 < deg:
				r[j] ^= r[j + 1]
		root = _mul(root, 0x02)
	return r

static func _remainder(data: Array[int], div: Array[int]) -> Array[int]:
	var r: Array[int] = []
	r.resize(div.size()); r.fill(0)
	for b in data:
		var factor: int = b ^ r.pop_front()
		r.append(0)
		for k in div.size():
			r[k] ^= _mul(div[k], factor)
	return r

## Draws the code with a white quiet zone into rect.
static func draw(ci: CanvasItem, m: Array, rect: Rect2) -> void:
	ci.draw_rect(rect, Color.WHITE)
	if m.is_empty():
		return
	var n = m.size() + 4
	var cell = rect.size.x / n
	for y in m.size():
		for x in m.size():
			if m[y][x]:
				ci.draw_rect(Rect2(rect.position + Vector2(x + 2, y + 2) * cell, Vector2(cell + 0.5, cell + 0.5)), Toon.INK)
