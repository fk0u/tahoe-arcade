extends "res://scripts/games/kart.gd"
## Reli 3D: rally cars on dirt, built on the Tahoe Kart engine. Low grip, so the tail steps out in corners; hold DRIFT
## for a turbo. Two laps over crests on one of three stages (Sirkuit Sentul, Gurun Merah, Jalur Salju), six cars.
## No items: just driving. Same tilt controller as the kart.

# the old 2D stage layouts (TV pixels), kept as the stages' shape; the third number is the height of a crest
const STAGES = [
	{"name": "Sirkuit Sentul", "scenery": "forest", "sky": "93c5fd", "fog": "c7e3f5",
		"road": ["b08955", "a67d4b"], "verge": "65a30d", "ground": ["4d7c0f", "4a780c"], "barrier": ["ef4444", "f8fafc"], "bank": "78716c", "horizon": "3f6212",
		"pts": [[420, 300, 0], [1000, 260, 3], [1500, 300, 0], [1720, 520, 0], [1560, 820, 4], [1200, 880, 0], [1000, 650, 0], [760, 640, 2], [560, 880, 0], [260, 800, 0], [200, 520, 0]]},
	{"name": "Gurun Merah", "scenery": "desert", "sky": "fde68a", "fog": "fcd9a8",
		"road": ["fdba74", "f9ab62"], "verge": "ea580c", "ground": ["c2410c", "b93d0b"], "barrier": ["1f2937", "fbbf24"], "bank": "9a3412", "horizon": "9a3412",
		"pts": [[300, 250, 0], [900, 220, 0], [1100, 480, 4], [1450, 230, 0], [1700, 420, 0], [1650, 850, 3], [1100, 860, 0], [800, 620, 0], [500, 880, 2], [220, 640, 0]]},
	{"name": "Jalur Salju", "scenery": "snow", "sky": "c7d2fe", "fog": "e2e8f0",
		"road": ["94a3b8", "8a99ae"], "verge": "f1f5f9", "ground": ["e2e8f0", "dbe3ec"], "barrier": ["2563eb", "f8fafc"], "bank": "cbd5e1", "horizon": "cbd5e1",
		"pts": [[260, 540, 0], [500, 230, 3], [960, 370, 0], [1420, 230, 4], [1680, 540, 0], [1420, 860, 0], [960, 720, 3], [500, 860, 0]]},
]
const SCALE = 0.34

var stage = STAGES[0]

func get_id() -> String: return "rally"
func round_label() -> String: return "Reli 3D"

func configure() -> void:
	title = "Reli 3D"; accent = Color("f97316")
	how_to = "Miringkan HP untuk setir, GAS untuk jalan. Jalan tanah licin: tahan DRIFT di tikungan!"
	stage = STAGES[randi() % STAGES.size()]
	for a in OS.get_cmdline_args():   # the recorder picks a stage with --map=N
		if a.begins_with("--map="): stage = STAGES[int(a.substr(6)) % STAGES.size()]
	map_name = stage.name
	laps = 2
	racers_max = 6
	use_items = false
	slide = 0.22
	offroad_k = 0.6
	road_half = 7.5
	wall_half = 11.0
	control = []
	for p in stage.pts: control.append([(p[0] - 960) * SCALE, (p[1] - 540) * SCALE, p[2]])
	sky = Color(stage.sky)
	fog = Color(stage.fog)
	theme = {"road": stage.road, "kerb": false, "verge": stage.verge, "ground": stage.ground, "sea": false,
		"barrier": stage.barrier, "bank": stage.bank, "horizon": stage.horizon, "scenery": stage.scenery, "dashes": false}

func vehicle_mesh(b, col: Color) -> ArrayMesh: return b.rally_car(col, mat)
