extends Control

const MAP_SIZE := 192
const PROVINCE_SEED_COUNT := 96
const MAX_CHRONICLE := 50

const BIOME_COLORS := {
	"ocean": Color("#1a3050"),
	"coast": Color("#c8b898"),
	"tundra": Color("#b8c0c8"),
	"boreal": Color("#2a4a28"),
	"temperate": Color("#3a6830"),
	"plains": Color("#6a8838"),
	"steppe": Color("#8a8848"),
	"desert": Color("#b8a060"),
	"swamp": Color("#3a5028"),
	"highland": Color("#6a6a50"),
	"snowcap": Color("#d0d8e8"),
	"badlands": Color("#7a5038"),
	"jungle": Color("#2a6a32")
}

const EVENT_TYPES := {
	"war_declared": {"severity": "major", "category": "political"},
	"province_revolt": {"severity": "moderate", "category": "political"},
	"dragon_sighted": {"severity": "critical", "category": "monster"},
	"necromancer_rises": {"severity": "major", "category": "monster"},
	"plague_outbreak": {"severity": "critical", "category": "nature"},
	"trade_boom": {"severity": "moderate", "category": "economic"},
	"hero_emerges": {"severity": "moderate", "category": "character"}
}

const RULER_NAMES := ["Aldric", "Cassian", "Theodric", "Lysara", "Helena", "Bjorn", "Sigrid", "Torvald"]
const PROVINCE_PREFIX := ["Ash", "Iron", "Stone", "Rot", "Black", "Green", "Cinder", "Dawn", "Grim", "Silver"]
const PROVINCE_SUFFIX := ["mere", "wall", "ford", "hold", "marsh", "reach", "peak", "field", "rest", "point"]

@onready var map_texture: TextureRect = get_node("Margin/Root/LeftPanel/MapFrame/MapTexture")
@onready var day_label: Label = get_node("Margin/Root/LeftPanel/Toolbar/DayLabel")
@onready var province_title: Label = get_node("Margin/Root/RightPanel/ProvinceTitle")
@onready var province_info: RichTextLabel = get_node("Margin/Root/RightPanel/ProvinceInfo")
@onready var chronicle_label: RichTextLabel = get_node("Margin/Root/RightPanel/Chronicle")
@onready var regenerate_button: Button = get_node("Margin/Root/LeftPanel/Toolbar/RegenerateButton")
@onready var next_day_button: Button = get_node("Margin/Root/LeftPanel/Toolbar/NextDayButton")

var rng := RandomNumberGenerator.new()
var day := 1
var height_map: PackedFloat32Array
var biome_map: PackedStringArray
var province_map: PackedInt32Array
var provinces: Array[Dictionary] = []
var factions: Array[Dictionary] = []
var events: Array[Dictionary] = []
var chronicle: Array[Dictionary] = []
var selected_province := -1

func _ready() -> void:
	rng.randomize()
	if not _validate_nodes():
		return
	regenerate_button.pressed.connect(_on_regenerate_pressed)
	next_day_button.pressed.connect(_on_next_day_pressed)
	map_texture.gui_input.connect(_on_map_gui_input)
	_generate_world()



func _validate_nodes() -> bool:
	var nodes_ok := map_texture != null and day_label != null and province_title != null and province_info != null and chronicle_label != null and regenerate_button != null and next_day_button != null
	if not nodes_ok:
		push_error("CampaignMap setup failed: one or more UI node paths are invalid.")
	return nodes_ok

func _on_regenerate_pressed() -> void:
	day = 1
	_generate_world()


func _on_next_day_pressed() -> void:
	day += 1
	_tick_campaign_day()
	_update_ui()


func _on_map_gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		var local := map_texture.get_local_mouse_position()
		var size := map_texture.size
		if size.x <= 0 or size.y <= 0:
			return
		var cell_x := int(clampf(local.x / size.x, 0.0, 0.9999) * MAP_SIZE)
		var cell_y := int(clampf(local.y / size.y, 0.0, 0.9999) * MAP_SIZE)
		var idx := cell_y * MAP_SIZE + cell_x
		if idx >= 0 and idx < province_map.size():
			selected_province = province_map[idx]
			_update_ui()


func _generate_world() -> void:
	height_map = PackedFloat32Array()
	height_map.resize(MAP_SIZE * MAP_SIZE)
	biome_map = PackedStringArray()
	biome_map.resize(MAP_SIZE * MAP_SIZE)
	province_map = PackedInt32Array()
	province_map.resize(MAP_SIZE * MAP_SIZE)
	provinces.clear()
	factions.clear()
	events.clear()
	chronicle.clear()
	selected_province = -1

	_generate_height()
	_generate_climate()
	_generate_provinces()
	_generate_factions()
	_seed_chronicle()
	_render_map()
	_update_ui()


func _generate_height() -> void:
	for y in MAP_SIZE:
		for x in MAP_SIZE:
			var nx := float(x) / MAP_SIZE - 0.5
			var ny := float(y) / MAP_SIZE - 0.5
			var dist := sqrt(nx * nx + ny * ny)
			var continental := clampf(1.0 - dist * 1.6, 0.0, 1.0)
			var n1 := _noise2d(x * 0.017, y * 0.017)
			var n2 := _noise2d(x * 0.051 + 31.3, y * 0.051 - 11.9) * 0.5
			var n3 := _noise2d(x * 0.11 - 18.2, y * 0.11 + 44.0) * 0.22
			var height := clampf(continental * 0.75 + n1 * 0.25 + n2 * 0.15 + n3, 0.0, 1.0)
			height_map[y * MAP_SIZE + x] = height


func _generate_climate() -> void:
	for y in MAP_SIZE:
		for x in MAP_SIZE:
			var idx := y * MAP_SIZE + x
			var h := height_map[idx]
			var latitude := abs(float(y) / MAP_SIZE - 0.5) * 2.0
			var temp := clampf(1.0 - latitude - h * 0.4, 0.0, 1.0)
			var moisture := clampf(0.55 + _noise2d(x * 0.023 + 7.0, y * 0.023 - 13.0) * 0.35 - h * 0.35, 0.0, 1.0)
			biome_map[idx] = _classify_biome(h, temp, moisture)


func _generate_provinces() -> void:
	var seeds: Array[Vector2i] = []
	var tries := 0
	while seeds.size() < PROVINCE_SEED_COUNT and tries < PROVINCE_SEED_COUNT * 16:
		tries += 1
		var x := rng.randi_range(0, MAP_SIZE - 1)
		var y := rng.randi_range(0, MAP_SIZE - 1)
		var idx := y * MAP_SIZE + x
		if biome_map[idx] == "ocean" or biome_map[idx] == "snowcap":
			continue
		var accepted := true
		for s in seeds:
			if s.distance_to(Vector2i(x, y)) < 10.0:
				accepted = false
				break
		if accepted:
			seeds.append(Vector2i(x, y))

	for i in seeds.size():
		provinces.append({
			"id": i,
			"name": _generate_province_name(),
			"population": rng.randi_range(900, 8000),
			"danger": rng.randi_range(10, 75),
			"faith": rng.randi_range(10, 90),
			"magic": rng.randi_range(5, 80),
			"stability": rng.randi_range(25, 90),
			"wealth": rng.randi_range(20, 85),
			"faction_id": -1,
			"biome": "plains",
			"neighbors": PackedInt32Array(),
			"center": seeds[i],
			"atmosphere": ""
		})

	for y in MAP_SIZE:
		for x in MAP_SIZE:
			var idx := y * MAP_SIZE + x
			if biome_map[idx] == "ocean":
				province_map[idx] = -1
				continue
			var best_id := 0
			var best_dist := INF
			for i in seeds.size():
				var d := seeds[i].distance_squared_to(Vector2i(x, y))
				if d < best_dist:
					best_dist = d
					best_id = i
			province_map[idx] = best_id

	var neighbor_sets: Array = []
	neighbor_sets.resize(provinces.size())
	for i in neighbor_sets.size():
		neighbor_sets[i] = {}

	for y in MAP_SIZE:
		for x in MAP_SIZE:
			var idx := y * MAP_SIZE + x
			var pid := province_map[idx]
			if pid < 0:
				continue
			provinces[pid]["biome"] = biome_map[idx]
			for n in [Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 0), Vector2i(0, -1)]:
				var nx := x + n.x
				var ny := y + n.y
				if nx < 0 or ny < 0 or nx >= MAP_SIZE or ny >= MAP_SIZE:
					continue
				var npid := province_map[ny * MAP_SIZE + nx]
				if npid >= 0 and npid != pid:
					neighbor_sets[pid][npid] = true

	for i in provinces.size():
		var neighbors := PackedInt32Array()
		for key in neighbor_sets[i].keys():
			neighbors.append(int(key))
		provinces[i]["neighbors"] = neighbors
		provinces[i]["atmosphere"] = _build_atmosphere(provinces[i])


func _generate_factions() -> void:
	var faction_count := min(6, max(3, provinces.size() / 18))
	for i in faction_count:
		factions.append({
			"id": i,
			"name": "House %s" % [RULER_NAMES[rng.randi() % RULER_NAMES.size()]],
			"military": rng.randi_range(50, 120),
			"wealth": rng.randi_range(40, 120),
			"color": Color.from_hsv(float(i) / max(1, faction_count), 0.5, 1.0)
		})

	for province in provinces:
		if rng.randf() < 0.12:
			province["faction_id"] = -1
		else:
			province["faction_id"] = rng.randi() % faction_count


func _tick_campaign_day() -> void:
	for province in provinces:
		province["stability"] = clampi(province["stability"] + rng.randi_range(-3, 2), 0, 100)
		province["danger"] = clampi(province["danger"] + rng.randi_range(-2, 3), 0, 100)
		province["magic"] = clampi(province["magic"] + rng.randi_range(-1, 2), 0, 100)
		province["faith"] = clampi(province["faith"] + rng.randi_range(-2, 2), 0, 100)
		province["wealth"] = clampi(province["wealth"] + rng.randi_range(-3, 3), 0, 100)
		province["atmosphere"] = _build_atmosphere(province)
		_roll_events_for_province(province)
	if chronicle.size() > MAX_CHRONICLE:
		chronicle = chronicle.slice(chronicle.size() - MAX_CHRONICLE, chronicle.size())
	_render_map()


func _roll_events_for_province(province: Dictionary) -> void:
	if rng.randf() < 0.025 and province["danger"] > 60:
		_add_event("dragon_sighted", province, "A great shadow circles above %s. Livestock vanish by dawn." % province["name"])
	if rng.randf() < 0.04 and province["magic"] > 65:
		_add_event("necromancer_rises", province, "The dead refuse burial in %s. Graves split and pale fire burns." % province["name"])
	if rng.randf() < 0.035 and province["stability"] < 30:
		_add_event("province_revolt", province, "Riots consume %s after another brutal levy." % province["name"])
	if rng.randf() < 0.02 and province["faith"] < 30 and province["magic"] > 55:
		_add_event("plague_outbreak", province, "A wasting sickness grips %s; roads close and bells toll." % province["name"])
	if rng.randf() < 0.03 and province["wealth"] > 70:
		_add_event("trade_boom", province, "Caravans crowd %s as coin and spices flood the market." % province["name"])


func _add_event(event_type: String, province: Dictionary, text: String) -> void:
	var event := {
		"day": day,
		"type": event_type,
		"province_id": province["id"],
		"severity": EVENT_TYPES[event_type]["severity"],
		"category": EVENT_TYPES[event_type]["category"],
		"text": text
	}
	events.append(event)
	chronicle.append(event)


func _seed_chronicle() -> void:
	for i in 8:
		var province := provinces[rng.randi() % provinces.size()]
		var entry := "Day %d: %s" % [max(1, day - (8 - i)), _seed_line_for_province(province)]
		chronicle.append({
			"day": max(1, day - (8 - i)),
			"severity": "moderate",
			"category": "world",
			"text": entry,
			"province_id": province["id"]
		})


func _seed_line_for_province(province: Dictionary) -> String:
	var options := [
		"Refugees from %s report militia patrols and hungry roads.",
		"A mercenary company took contract work in %s after border skirmishes.",
		"Merchants claim river trade through %s is unusually profitable.",
		"Pilgrims gathered in %s after rumors of a roadside miracle."
	]
	return options[rng.randi() % options.size()] % province["name"]


func _update_ui() -> void:
	day_label.text = "Day %d" % day
	if selected_province >= 0 and selected_province < provinces.size():
		var p := provinces[selected_province]
		province_title.text = "%s (%s)" % [p["name"], p["biome"].capitalize()]
		var faction_name := "Lawless"
		if p["faction_id"] >= 0:
			faction_name = factions[p["faction_id"]]["name"]
		province_info.text = "[b]Faction:[/b] %s\n[b]Population:[/b] %d\n[b]Stability:[/b] %d\n[b]Danger:[/b] %d\n[b]Faith:[/b] %d\n[b]Magic:[/b] %d\n[b]Wealth:[/b] %d\n\n[i]%s[/i]" % [
			faction_name,
			p["population"],
			p["stability"],
			p["danger"],
			p["faith"],
			p["magic"],
			p["wealth"],
			p["atmosphere"]
		]
	else:
		province_title.text = "Province"
		province_info.text = "Select a province to inspect local political, magical, and threat conditions."

	var lines: PackedStringArray = []
	for i in range(chronicle.size() - 1, max(-1, chronicle.size() - 18), -1):
		var c := chronicle[i]
		var icon := _severity_icon(c.get("severity", "minor"))
		var text := c["text"]
		if not text.begins_with("Day"):
			text = "Day %d: %s" % [c["day"], text]
		lines.append("%s %s" % [icon, text])
	chronicle_label.text = "\n".join(lines)


func _render_map() -> void:
	var image := Image.create(MAP_SIZE, MAP_SIZE, false, Image.FORMAT_RGBA8)
	for y in MAP_SIZE:
		for x in MAP_SIZE:
			var idx := y * MAP_SIZE + x
			var pid := province_map[idx]
			var biome := biome_map[idx]
			var base := BIOME_COLORS.get(biome, Color.DIM_GRAY)
			if pid >= 0 and provinces[pid]["faction_id"] >= 0:
				base = base.lerp(factions[provinces[pid]["faction_id"]]["color"], 0.16)
			var border := false
			if x > 0 and province_map[idx - 1] != pid:
				border = true
			elif y > 0 and province_map[idx - MAP_SIZE] != pid:
				border = true
			if border:
				base = base.darkened(0.35)
			if pid == selected_province:
				base = base.lightened(0.2)
			image.set_pixel(x, y, base)
	var texture := ImageTexture.create_from_image(image)
	map_texture.texture = texture


func _classify_biome(height: float, temp: float, moisture: float) -> String:
	if height < 0.28:
		return "ocean"
	if height < 0.33:
		return "coast"
	if height > 0.86:
		return "snowcap"
	if height > 0.72:
		return "highland"
	if temp < 0.25:
		return "tundra" if moisture < 0.5 else "boreal"
	if temp < 0.48:
		return "steppe" if moisture < 0.35 else "temperate"
	if temp < 0.72:
		if moisture < 0.3:
			return "desert"
		if moisture < 0.55:
			return "plains"
		return "swamp"
	if moisture < 0.3:
		return "badlands"
	if moisture < 0.6:
		return "plains"
	return "jungle"


func _build_atmosphere(province: Dictionary) -> String:
	if province["magic"] > 80:
		return "The trees grow wrong here; every wind smells of iron and rot."
	if province["danger"] > 70:
		return "Farmers bar their gates before dusk. Something hunts beyond torchlight."
	if province["stability"] < 25:
		return "Burned homes and barricaded roads mark a province near revolt."
	if province["faith"] > 75:
		return "Cathedral bells echo through crowded roads thick with pilgrims."
	if province["wealth"] > 75:
		return "Full markets and busy caravans keep the roads loud from dawn to dusk."
	return "Smoke rises from farmsteads and militia patrols keep the roads mostly clear."


func _severity_icon(severity: String) -> String:
	match severity:
		"critical":
			return "☠"
		"major":
			return "⚔"
		"moderate":
			return "🔥"
		_:
			return "•"


func _generate_province_name() -> String:
	return "%s%s" % [PROVINCE_PREFIX[rng.randi() % PROVINCE_PREFIX.size()], PROVINCE_SUFFIX[rng.randi() % PROVINCE_SUFFIX.size()]]


func _noise2d(x: float, y: float) -> float:
	var n := sin(x * 12.9898 + y * 78.233 + 37.719) * 43758.5453
	return fmod(abs(n), 1.0)
