extends Node
## Procedural sound effects from a small synth (no audio files). Each call varies pitch about 1 semitone and volume
## about 2 dB so repeated sounds never feel identical. Sounds are synthesised once at start-up.

const RATE = 22050.0
const KINDS = ["blip", "tick", "ok", "coin", "hit", "boom", "whoosh", "error", "win"]
var _players = []
var _next = 0
var _cache = {}

func _ready() -> void:
	for i in 6:
		var p = AudioStreamPlayer.new()
		p.volume_db = -8
		add_child(p)
		_players.append(p)
	for k in KINDS:
		_cache[k] = _make(k)

## kind: "blip", "ok", "hit", "boom", "win", "tick", "error", "whoosh", "coin"
func play(kind: String, pitch := 1.0) -> void:
	if not _cache.has(kind):
		_cache[kind] = _make(kind)
	var p = _players[_next]
	_next = (_next + 1) % _players.size()
	p.stream = _cache[kind]
	p.pitch_scale = pitch * rand_range(0.945, 1.06)
	p.volume_db = -8 + rand_range(-2.0, 2.0)
	p.play()

func _make(kind: String) -> AudioStreamSample:
	var notes = []   # [freq_start, freq_end, seconds, wave, gain]
	match kind:
		"blip":
			notes = [[880, 1100, 0.05, "sq", 0.25]]
		"tick":
			notes = [[1400, 1400, 0.025, "sq", 0.15]]
		"ok":
			notes = [[660, 660, 0.06, "sq", 0.25], [990, 990, 0.09, "sq", 0.25]]
		"coin":
			notes = [[988, 988, 0.05, "sq", 0.25], [1319, 1319, 0.14, "sq", 0.25]]
		"hit":
			notes = [[220, 70, 0.12, "noise", 0.6]]
		"boom":
			notes = [[160, 30, 0.45, "noise", 0.8]]
		"whoosh":
			notes = [[300, 1200, 0.18, "noise", 0.35]]
		"error":
			notes = [[220, 160, 0.22, "saw", 0.3]]
		"win":
			notes = [[523, 523, 0.1, "sq", 0.25], [659, 659, 0.1, "sq", 0.25], [784, 784, 0.1, "sq", 0.25], [1047, 1047, 0.35, "sq", 0.3]]
		_:
			notes = [[440, 440, 0.05, "sq", 0.2]]
	var data = PoolByteArray()
	var phase = 0.0
	for n in notes:
		var count = int(RATE * n[2])
		for i in count:
			var u = float(i) / count
			var f = lerp(float(n[0]), float(n[1]), u)
			phase += f / RATE
			var v = 0.0
			match n[3]:
				"sq":
					v = 1.0 if fmod(phase, 1.0) < 0.5 else -1.0
				"saw":
					v = fmod(phase, 1.0) * 2.0 - 1.0
				_:
					v = randf() * 2.0 - 1.0
			var env = min(1.0, u * 40.0) * pow(1.0 - u, 1.6)
			var s = int(clamp(v * env * n[4], -1.0, 1.0) * 32767)
			data.append(s & 0xFF); data.append((s >> 8) & 0xFF)
	var w = AudioStreamSample.new()
	w.format = AudioStreamSample.FORMAT_16_BITS
	w.mix_rate = int(RATE)
	w.data = data
	return w
