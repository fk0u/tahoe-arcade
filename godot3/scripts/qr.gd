## A small QR Code encoder (byte mode, error correction L, versions 1-5, mask 0), enough for the room link.
## Follows ISO/IEC 18004; structure after Project Nayuki's reference encoder.

const DATA_L = [0, 19, 34, 55, 80, 108]   # data codewords per version (one block)
const ECC_L = [0, 7, 10, 15, 20, 26]       # error correction codewords
const ALIGN = [[], [], [6, 18], [6, 22], [6, 26], [6, 30]]

## Returns a square array of rows of bools (true = dark), or an empty array if the text is too long.
static func encode(text: String) -> Array:
	var bytes = text.to_utf8()
	var ver = 0
	for v in range(1, 6):
		if 4 + 8 + bytes.size() * 8 <= DATA_L[v] * 8:
			ver = v
			break
	if ver == 0:
		return []
	var bits = []
	_put(bits, 4, 4)
	_put(bits, bytes.size(), 8)
	for b in bytes:
		_put(bits, b, 8)
	var cap = DATA_L[ver] * 8
	_put(bits, 0, int(min(4, cap - bits.size())))
	while bits.size() % 8 != 0:
		bits.append(0)
	var data = []
	for i in range(0, bits.size(), 8):
		var v = 0
		for j in 8:
			v = (v << 1) | bits[i + j]
		data.append(v)
	var pad = 0xEC
	while data.size() < DATA_L[ver]:
		data.append(pad)
		pad = 0x11 if pad == 0xEC else 0xEC
	var all = data.duplicate()
	all.append_array(_remainder(data, _divisor(ECC_L[ver])))

	var size = ver * 4 + 17
	var mod = []
	var fn = []
	for y in size:
		var r = []
		var f = []
		for x in size:
			r.append(false)
			f.append(false)
		mod.append(r); fn.append(f)
	for i in size:
		_mark(mod, fn, 6, i, i % 2 == 0)
		_mark(mod, fn, i, 6, i % 2 == 0)
	for c in [Vector2(3, 3), Vector2(size - 4, 3), Vector2(3, size - 4)]:
		for dy in range(-4, 5):
			for dx in range(-4, 5):
				var x = int(c.x) + dx
				var y = int(c.y) + dy
				if x >= 0 and x < size and y >= 0 and y < size:
					var d = int(max(abs(dx), abs(dy)))
					_mark(mod, fn, x, y, d != 2 and d != 4)
	var al = ALIGN[ver]
	for i in al.size():
		for j in al.size():
			if (i == 0 and j == 0) or (i == 0 and j == al.size() - 1) or (i == al.size() - 1 and j == 0):
				continue
			for dy in range(-2, 3):
				for dx in range(-2, 3):
					_mark(mod, fn, al[i] + dx, al[j] + dy, int(max(abs(dx), abs(dy))) != 1)
	_format(mod, fn, size)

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

static func _mark(mod: Array, fn: Array, x: int, y: int, dark: bool) -> void:
	mod[y][x] = dark
	fn[y][x] = true

static func _format(mod: Array, fn: Array, size: int) -> void:
	var data = (1 << 3) | 0   # ECC L, mask 0
	var rem = data
	for k in 10:
		rem = (rem << 1) ^ ((rem >> 9) * 0x537)
	var b = ((data << 10) | rem) ^ 0x5412
	for k in 6:
		_mark(mod, fn, 8, k, ((b >> k) & 1) == 1)
	_mark(mod, fn, 8, 7, ((b >> 6) & 1) == 1)
	_mark(mod, fn, 8, 8, ((b >> 7) & 1) == 1)
	_mark(mod, fn, 7, 8, ((b >> 8) & 1) == 1)
	for k in range(9, 15):
		_mark(mod, fn, 14 - k, 8, ((b >> k) & 1) == 1)
	for k in 8:
		_mark(mod, fn, size - 1 - k, 8, ((b >> k) & 1) == 1)
	for k in range(8, 15):
		_mark(mod, fn, 8, size - 15 + k, ((b >> k) & 1) == 1)
	_mark(mod, fn, 8, size - 8, true)

static func _put(bits: Array, v: int, n: int) -> void:
	for k in range(n - 1, -1, -1):
		bits.append((v >> k) & 1)

static func _mul(x: int, y: int) -> int:
	var z = 0
	for k in range(7, -1, -1):
		z = (z << 1) ^ ((z >> 7) * 0x11D)
		z ^= ((y >> k) & 1) * x
	return z & 0xFF

static func _divisor(deg: int) -> Array:
	var r = []
	for k in deg: r.append(0)
	r[deg - 1] = 1
	var root = 1
	for k in deg:
		for j in deg:
			r[j] = _mul(r[j], root)
			if j + 1 < deg:
				r[j] ^= r[j + 1]
		root = _mul(root, 0x02)
	return r

static func _remainder(data: Array, div: Array) -> Array:
	var r = []
	for k in div.size(): r.append(0)
	for b in data:
		var factor = b ^ r.pop_front()
		r.append(0)
		for k in div.size():
			r[k] ^= _mul(div[k], factor)
	return r

## Renders the code into a texture with one pixel per module (white quiet zone). Drawn scaled up without filtering,
## so it stays crisp and costs one draw call; building it is a few hundred set_pixel calls instead of tens of thousands.
static func texture(m: Array, _cell := 1) -> ImageTexture:
	if m.empty():
		return null
	var n = m.size() + 4
	var img = Image.new()
	img.create(n, n, false, Image.FORMAT_RGB8)
	img.fill(Color.white)
	img.lock()
	for y in m.size():
		for x in m.size():
			if m[y][x]: img.set_pixel(x + 2, y + 2, Color("0b1220"))
	img.unlock()
	var tex = ImageTexture.new()
	tex.create_from_image(img, 0)
	return tex
