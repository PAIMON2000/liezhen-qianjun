extends RefCounted

const Pixels = preload("res://src/pixel_units.gd")
const BotBrain = preload("res://src/bot_brain.gd")
const UI = preload("res://src/pixel_ui.gd")
const RoomA = preload("res://src/war_room_a.gd")
const Features = preload("res://src/field_features.gd")
const CustomMaps = preload("res://src/custom_maps.gd")
const CustomMapEditor = preload("res://src/custom_map_editor.gd")
var plain: Texture2D
var MAPS = ["空地"]
var previews = []
var panorama_map: Texture2D
const TACTICS = ["平原 · 正面交锋","古堡 · 随机战区","绯岬 · 曲径穿关","银栎 · 林缘设伏","照川 · 柳岸绕行","鲸湾 · 松林侧击","日冕 · 绿洲争夺","紫曜 · 石廊穿行","逐日 · 旷野驰骋","莲华 · 密林穿插","古堡 · 疏朗竞技"]
var available = range(Pixels.NAMES.size())
var active = true
var picker = ""
var map_index = 0
var _confirmed_map := -1
var map_tab := 1
var comp_previews := {}
var comp_thumbs := {}
var std_thumbs := {}
var cme = CustomMapEditor.new()
var custom_page := 0
var custom_del_arm := false
var _ui_g_ref: WeakRef = null
var meadow = _landscape()
const CIVILIZATIONS = [
	"白桅亲兵", "橡泉铁骑", "铜砧佣兵", "凛河近卫",
	"鲸湾狂斧", "照川禁军", "千羽刀众", "苍原狼骑",
	"月泉行商", "暮钟边军", "莲华冠军", "赤棘侍卫",
	"青蔓翠卫", "绛石方阵", "曙港舰队", "白烛卫队"]

# 徽记也走同一面布质军旗：图鉴、房间、地图与榜单不再另画一幅扁平 Logo。
func _emblem(g, index:int, center:Vector2, size:float, tint=Color.WHITE):
	if index < 0 or index >= CIVILIZATIONS.size():
		return
	var id: int = Pixels.NAMES.find(CIVILIZATIONS[index])
	if id < 0:
		return
	standard(g, id, Vector2(center.x, center.y - size * 0.5), size * 44.0 / 54.0, false, false, tint.v >= 0.9)

# All faction banners use the approved painted standards atlas.
func standard(g, id: int, at: Vector2, width: float, away := false, selected := false, enabled := true) -> void:
	if id < 0 or id >= Pixels.MOTIFS.size(): return
	var key := id + (Pixels.MOTIFS.size() if away else 0)
	if not _standards.has(key):
		_standards[key] = ImageTexture.create_from_image(banner_image(id, away))
	_hang(g, key, at, width, selected, enabled)

static func banner_image(id: int, away := false) -> Image:
	if id < 0 or id >= Pixels.MOTIFS.size(): return null
	if not away: return _home_banner(id)
	var thread := Color("eed598") if id in [1, 15] else Color.TRANSPARENT
	return dyed_banner(id, Color(Pixels.AWAY[id][1]), thread)

const FACTION_STANDARDS = "res://skins/faction_standards.png"
static var _faction_atlas: Image

static func _home_banner(id: int) -> Image:
	if _faction_atlas == null:
		if ResourceLoader.exists(FACTION_STANDARDS):
			_faction_atlas = load(FACTION_STANDARDS).get_image()
		else:
			_faction_atlas = Image.load_from_file(FACTION_STANDARDS)
	return _faction_atlas.get_region(Rect2i(id % 4 * 44, int(id / 4) * 54, 44, 54))

# Match the cloth palette of each painted flag, keeping the heraldic artwork and silhouette.
const CLOTH_HUES = [0.63, 0.10, 0.0, 0.80, 0.97, 0.53, 0.58, 0.03, 0.37, 0.95, 0.48, 0.63, 0.17, 0.98, 0.03, 0.80]

static func dyed_banner(id: int, dye: Color, thread := Color.TRANSPARENT) -> Image:
	var image := _home_banner(id)
	for y in range(6, 54):
		for x in 44:
			var pixel := image.get_pixel(x, y)
			if pixel.a == 0: continue
			var distance := absf(pixel.h - CLOTH_HUES[id])
			var cloth := minf(distance, 1.0 - distance) < 0.085 and pixel.s > 0.43
			if id == 15:
				cloth = pixel.v > 0.35 and pixel.s > 0.12 and pixel.h > 0.72
			if cloth:
				var value := clampf(dye.v * (0.55 + pixel.v * 0.95), 0.0, 1.0)
				image.set_pixel(x, y, Color.from_hsv(dye.h, dye.s, value, pixel.a))
			elif thread.a > 0:
				var light_mark := pixel.v > 0.68 and pixel.s < 0.45
				var dark_mark := id in [1, 15] and x >= 9 and x < 35 and y >= 12 and y < 42 and pixel.v < 0.36
				if light_mark or dark_mark:
					image.set_pixel(x, y, thread.darkened((1.0 - pixel.v) * 0.45))
	return image

# 4x8 atlas in CIVILIZATIONS order: rows 0..3 home, rows 4..7 away. Each 88x108
# (2x nearest) banner sits in a 110x135 transparent cell so CSS background-size
# 400% 800% and aspect-ratio 110/135 align without sampling neighbours.
static func banner_atlas() -> Image:
	var atlas := Image.create(110 * 4, 135 * 8, false, Image.FORMAT_RGBA8)
	for crest in CIVILIZATIONS.size():
		var id: int = Pixels.NAMES.find(CIVILIZATIONS[crest])
		for half in 2:
			var banner := banner_image(id, half == 1)
			banner.convert(Image.FORMAT_RGBA8)
			banner.resize(88, 108, Image.INTERPOLATE_NEAREST)
			var origin := Vector2i((crest % 4) * 110 + 11, (int(crest / 4) + half * 4) * 135 + 13)
			atlas.blit_rect(banner, Rect2i(Vector2i.ZERO, Vector2i(88, 108)), origin)
	return atlas

const DYES := ["284976", "b37b2c", "913724", "614068", "862436", "246073",
	"657387", "a25127", "285640", "6c3454", "24605a", "303f69", "606932", "80342c", "a04a32", "857468"]
var _standards := {}
var _hall: Texture2D

static func _weave_player_honor(id: int, dye: Color, thread: Color, motif: Array) -> Texture2D:
	var image := Image.create(44, 54, false, Image.FORMAT_RGBA8)
	var brass := Color("c5944b")
	var hem := dye.lerp(brass, 0.8)
	var rng := RandomNumberGenerator.new()
	rng.seed = 2600 + id
	for x in range(4, 40):
		var edge := mini(x - 4, 39 - x)
		var end := 49
		match id % 4:
			0: end = 51 - mini(edge, 7)
			1: end = 51 - edge / 2
			2: end = 43 + edge / 2
			3: end -= (x + 1) % 3
		if rng.randf() < 0.14: end -= rng.randi_range(1, 3)
		for y in range(5, end):
			var colour := dye
			var weave := x + roundi(sin(y * 0.105 + id) * 0.65)
			var fold := 0.94 + 0.12 * sin(weave * 0.55) + 0.09 * sin(weave * 1.12)
			if y < 10: fold *= 0.67 + (y - 5) * 0.07
			if edge == 0 or y == end - 1: colour = dye.darkened(0.45)
			elif edge == 2 or y == 10 or y == end - 4: colour = hem
			elif edge == 4 and y % 6 == 2: colour = brass
			elif y in [38, 40] and edge > 5: colour = hem
			elif y == 39 and edge > 5 and x % 4 < 2: colour = brass
			elif x >= 11 and x < 33 and y >= 14 and y < 36:
				var row := (y - 14) * motif.size() / 22
				var col := (x - 11) * motif.size() / 22
				if motif[row][col] == "#": colour = thread
			# Five cloth values per dye. Preserve the seeded draw order and frayed silhouette.
			var value := clampf(snappedf(fold * rng.randf_range(0.94, 1.05),0.125),0.625,1.125)
			image.set_pixel(x, y, colour * Color(value, value, value))
	# Oak crossbar, bronze ferrules and sewn loops.
	image.fill_rect(Rect2i(1, 2, 42, 4), Color("241713"))
	image.fill_rect(Rect2i(1, 3, 42, 1), Color("ba8b52"))
	image.fill_rect(Rect2i(1, 4, 42, 1), Color("74411e"))
	for x in [0, 40]:
		image.fill_rect(Rect2i(x, 1, 4, 6), Color("513520"))
		image.fill_rect(Rect2i(x, 2, 4, 3), brass)
		image.fill_rect(Rect2i(x + 1, 1, 2, 2), Color("ffdf8b"))
	for x in [5, 14, 25, 34]:
		image.fill_rect(Rect2i(x, 1, 5, 6), dye.darkened(0.35))
		image.fill_rect(Rect2i(x, 2, 4, 3), dye.lightened(0.18))
	return ImageTexture.create_from_image(image)

func honor_standard(g, box: Rect2, index: int, colors: Array, sigil: Array, locked: bool) -> void:
	var key := -1 - index
	if not _standards.has(key):
		var motif := []
		for bits in sigil:
			var row := ""
			for x in 7:
				row += "#" if int(bits) & (64 >> x) else "."
			motif.append(row)
		_standards[key] = _weave_player_honor(index, colors[0], colors[1], motif)
	var width := minf(box.size.x, box.size.y * 44 / 54)
	_hang(g, key, box.get_center() - Vector2(0, width * 27 / 44), width, false, not locked)

func _hang(g, key: int, at: Vector2, width: float, selected: bool, enabled: bool) -> void:
	var box := Rect2(at - Vector2(width * 0.5, 0), Vector2(width, width * 54 / 44))
	g.draw_texture_rect(_standards[key], Rect2(box.position + Vector2(2, 3), box.size), false, Color("130c09aa"))
	var tint := Color(1.23, 1.16, 1.04) if selected else Color.WHITE
	g.draw_texture_rect(_standards[key], box, false, tint if enabled else Color("77706a"))

func _stone_wall() -> Texture2D:
	var image := Image.create(384, 216, false, Image.FORMAT_RGB8)
	var rng := RandomNumberGenerator.new()
	rng.seed = 1367
	for row in 18:
		var left := 0
		while left < 384:
			var width := rng.randi_range(18, 35)
			var grey := rng.randf_range(0.85, 1.12)
			for x in range(left, mini(384, left + width)):
				for dy in 12:
					var y := row * 12 + dy
					var light := 0.43 + 0.35 * sin(PI * x / 384) + 0.06 * cos(y * 0.06)
					var stone := Color("4c4038").lerp(Color("28252b"), float(y) / 216)
					if x == left or dy == 11: stone = stone.darkened(0.38)
					elif dy == 0 or x == left + 1: stone = stone.lightened(0.042)
					var v := grey * light * rng.randf_range(0.9, 1.08)
					image.set_pixel(x, y, stone * Color(v, v, v))
			left += width
	return ImageTexture.create_from_image(image)

func handle(key: String, pixels) -> void:
	if cme.handle_key(key, self, pixels):
		if key == "cme_save" and not cme.dirty and not CustomMaps.get_entry(map_index).is_empty():
			_confirmed_map = map_index
		return
	var g = _ui_g_ref.get_ref() if _ui_g_ref != null else null
	match key:
		"map":
			_confirmed_map = map_index
			picker = key
			custom_del_arm = false
			if Features.is_custom_map(map_index) or map_index == 0:
				map_tab = 2
			elif Features.is_competitive(map_index):
				map_tab = 1
			else:
				map_tab = 0
			if map_tab != 2 and g != null and g.has_method("_prepare_map_thumbnails"):
				g._prepare_map_thumbnails(map_tab == 1)
		"faction_0", "faction_1", "difficulty": picker = key
		"map_tab_std":
			map_tab = 0
			if g != null and g.has_method("_prepare_map_thumbnails"):
				g._prepare_map_thumbnails(false)
			custom_del_arm = false
			return
		"map_tab_comp":
			map_tab = 1
			if g != null and g.has_method("_prepare_map_thumbnails"):
				g._prepare_map_thumbnails(true)
			custom_del_arm = false
			return
		"map_tab_custom":
			map_tab = 2
			custom_del_arm = false
			_sync_custom_selection()
			return
		"custom_use":
			if map_index == 0:
				picker = ""
			elif Features.is_custom_map(map_index) and not CustomMaps.get_entry(map_index).is_empty():
				var ce := CustomMaps.get_entry(map_index)
				Features.register_custom_entry(ce)
				if g != null and g.get("game") != null:
					if g.game.features == null or int(g.game.features.map_index) != map_index:
						g.game.features = Features.new(map_index)
					elif g.game.features.has_method("reload_custom"):
						g.game.features.reload_custom(ce)
					if g.has_method("_refresh_map"):
						g._refresh_map()
				picker = ""
			return
		"custom_new":
			if g != null:
				var tbase := Features.base_index(map_index)
				if tbase < 1 or tbase > 9:
					tbase = 1
				var tpl := _entry_from_current_official() if map_index == 0 else _template_entry(tbase)
				var e := CustomMaps.preview_from_template(tpl, "我的地图 " + str(CustomMaps.list_maps().size() + 1), tbase)
				map_index = int(e["slot"])
				cme.open_editor(g, e)
			return
		"custom_copy_official":
			if g != null:
				var tpl := _entry_from_current_official()
				var name_hint := Features.map_title(map_index) + "·自建"
				var e2 := CustomMaps.preview_from_template(tpl, name_hint, int(tpl.get("style", 1)))
				if CustomMaps.commit_entry(e2):
					Features.register_custom_entry(e2)
					map_index = int(e2["slot"])
					map_tab = 2
					custom_del_arm = false
					cme.open_editor(g, e2)
			return
		"custom_edit":
			if g != null and Features.is_custom_map(map_index):
				var e := CustomMaps.get_entry(map_index)
				if not e.is_empty():
					cme.open_editor(g, e)
			return
		"custom_dup":
			if Features.is_custom_map(map_index):
				var dup := CustomMaps.duplicate_entry(CustomMaps.get_entry(map_index))
				if not dup.is_empty() and CustomMaps.commit_entry(dup):
					Features.register_custom_entry(dup)
					map_index = int(dup["slot"])
					custom_del_arm = false
			return
		"custom_rename":
			if g != null and Features.is_custom_map(map_index):
				cme.open_rename(g, "picker", map_index)
			return
		"custom_delete":
			if not Features.is_custom_map(map_index):
				return
			if not custom_del_arm:
				custom_del_arm = true
				return
			CustomMaps.delete_map(map_index)
			custom_del_arm = false
			_sync_custom_selection(true)
			return
		"custom_page_prev":
			custom_page = maxi(0, custom_page - 1)
			return
		"custom_page_next":
			custom_page += 1
			return
		"room_close":
			if picker == "map" and _confirmed_map >= 0:
				map_index = _confirmed_map
				if Features.is_custom_map(map_index) and CustomMaps.get_entry(map_index).is_empty():
					map_index = 0
			picker = ""
		"room_continue":
			if picker.is_empty(): active = false
		_:
			if key.begins_with("map_pick_") and picker == "map":
				var index = key.get_slice("_",2).to_int()
				if not Features.is_valid_map_index(index): return
				map_index = index
				custom_del_arm = false
				if map_tab == 2 and Features.is_custom_map(index):
					var ce := CustomMaps.get_entry(index)
					if not ce.is_empty():
						Features.register_custom_entry(ce)
					if g != null:
						g.queue_redraw()
					return
			elif key.begins_with("country_") and picker.begins_with("faction_"):
				var id = key.get_slice("_",1).to_int()
				if id not in available: return
				var ids = pixels.factions.duplicate()
				ids[picker.get_slice("_",1).to_int()] = id
				pixels.matchup(ids[0],ids[1])
			else: return
			picker = ""

func _sync_custom_selection(force_first := false) -> void:
	var list := CustomMaps.list_maps()
	if list.is_empty():
		map_index = 0
		return
	if force_first or CustomMaps.get_entry(map_index).is_empty():
		map_index = int(list[0]["slot"])
		Features.register_custom_entry(list[0])

func _template_entry(base: int) -> Dictionary:
	var table := Features.read_comp_table()
	if table.get(str(base)) is Dictionary:
		var t: Dictionary = table[str(base)].duplicate(true)
		t["style"] = base
		return t
	var fresh := Features.default_comp_layout(base, 0)
	fresh["style"] = base
	return fresh

func _terrain_to_template(f, style_base: int) -> Dictionary:
	var ws: Array = []
	for r: Rect2 in f.WOODS:
		ws.append([int(roundf(r.get_center().x)), int(roundf(r.get_center().y)), int(roundf(r.size.x)), int(roundf(r.size.y))])
	var rs: Array = []
	for r: Rect2 in f.WALLS:
		rs.append([int(roundf(r.position.x)), int(roundf(r.position.y)), int(roundf(r.size.x)), int(roundf(r.size.y))])
	var b := clampi(style_base, 1, 9)
	return {"style": b, "woods": ws, "walls": rs, "houses": f.houses.duplicate(), "lots": f.lots.duplicate() if f.lots is Array and not f.lots.is_empty() else []}

func _entry_from_current_official() -> Dictionary:
	if Features.is_custom_map(map_index):
		return _template_entry(Features.base_index(map_index))
	if map_index == 10 or Features.is_competitive(map_index):
		return _template_entry(Features.base_index(map_index))
	var f = Features.new(map_index)
	return _terrain_to_template(f, Features.base_index(map_index))

var _clock := 0.0
var _glow := 0.0

var _hovered := ""

func hover(g, at: Vector2) -> void:
	var key := ""
	if active and g.home.mode == "ai" and g.game.phase == "opening" and picker.is_empty() and g.dialog == "" and not g.settings_open and g.touches.is_empty():
		var hit: String = g._button_at(at)
		if hit in ["map", "faction_0", "faction_1", "difficulty", "difficulty_prev", "difficulty_next", "room_continue"]: key = hit
	if key != _hovered:
		_hovered = key
		g.queue_redraw()

func _lit(g, key: String) -> bool:
	return (g.pressed_key == key and not g.moved) or (g.pressed_key == "" and _hovered == key and picker.is_empty())

# One mirrored pixel motif for choices, shared with UI.bracket_label across the game.
func _chevron(g, center: Vector2, direction: int, light: float, step := 1.0) -> void:
	UI.chevron(g, center, direction, light, step)

func _brackets(g, center: Vector2, radius: float, lit: bool) -> void:
	UI.brackets(g, center, radius, 1.0 if lit else 0.0, lit)

func tick_prompt(g, delta: float) -> void:
	_clock = fmod(_clock + delta, 3.6)
	var glow := snappedf(smoothstep(0.0, 0.55, 0.55 - absf(_clock - 2.4)), 0.05)
	if glow != _glow:
		_glow = glow
		g.queue_redraw()

func backdrop(g, index: int, chart := Rect2()) -> void:
	var field: Texture2D = panorama_map if index > 0 else plain
	if not field: field = meadow
	var size := field.get_size()
	var focus := Rect2(size * Vector2(0.33, 0.248 if index == 1 else 0.36), size * 0.34)
	var screen := Rect2(0, 0, g.w, g.h)
	UI.cover(g, field, screen, focus)
	g.renderer.field_shade(g)
	if not chart.has_area(): return
	if g.has_method("draw_chart_ground"):
		g.draw_chart_ground(chart)
	else:
		UI.cover(g, field, chart)
		g.draw_rect(chart, UI.BRASS, false, 1)
	var crop := UI.cover_source(focus, screen.size)
	var ratio := chart.size / size
	g.draw_rect(Rect2(chart.position + crop.position * ratio, crop.size * ratio), g.WHITE, false, 0.8)

func draw(g):
	_ui_g_ref = weakref(g)
	RoomA.draw(g, self)


func _difficulty(g, center_y: float, bottom: float) -> void:
	var cx: float = g.w / 2
	var height := 30.0 if g.h < 500 else 44.0
	center_y = minf(center_y, bottom - height * 0.5 - 2)
	var area := Rect2(cx - 91, center_y - height * 0.5, 182, height)
	g.buttons["difficulty"] = area
	g.buttons["difficulty_prev"] = Rect2(cx - 129, center_y - height * 0.5, 34, height)
	g.buttons["difficulty_next"] = Rect2(cx + 95, center_y - height * 0.5, 34, height)
	var lit := _lit(g, "difficulty")
	var ink: Color = g.WHITE if lit else g.GOLD
	g.renderer.inscription(g, area.position.x, center_y + 5, area.size.x, "难度 · " + BotBrain.title(g.options.difficulty), 14 if g.h < 500 else 15, ink)
	for item in [["difficulty_prev", -1], ["difficulty_next", 1]]:
		var key: String = item[0]
		var direction: int = item[1]
		var light := 1.0 if _lit(g, key) else 0.0
		_chevron(g, Vector2(cx + direction * 112, center_y), direction, light, 1.1)

# One representative per tier, in the faction order used by PixelUnits.
const SHOWCASE = [
	[0,4,31], [8,11,13], [15,20,22], [24,28,30],
	[33,36,38], [41,42,47], [51,52,54], [57,59,63],
	[66,67,70], [73,76,79], [82,84,87], [88,91,95],
	[100,101,103], [107,108,110], [112,117,118], [121,124,127]]

func _team(g, box: Rect2, side: int):
	var key := "faction_%d" % side
	g.buttons[key] = box
	var down: bool = g.pressed_key == key and not g.moved
	var nation: int = g.pixels.factions[side]
	var cx := box.get_center().x
	var dir := 1 - 2 * side
	var top := box.position.y
	var label := "我方" if side == 0 else "敌方"
	g.renderer.inscription(g, cx - 94, top + 17, 188, label + " · " + Pixels.NAMES[nation], 18, g.WHITE if down else g.GOLD)
	var lit := _lit(g, key)
	var y := top + 200 + (2 if down else 0)
	_brackets(g, Vector2(cx, y), 41, lit)
	g.renderer.inscription(g, cx - 34, y + 5, 68, "切换阵营", 13, g.WHITE if lit else g.GOLD)
	standard(g, nation, Vector2(cx, top + 23), 132, side == 1 and g.pixels.factions[0] == nation, down)
	for i in 3:
		var kind: int = SHOWCASE[nation][i]
		var pos := Vector2(cx + dir * (i - 1) * 58, top + 184 + (2 if down else 0))
		g.draw_rect(Rect2(pos - Vector2(12, 2), Vector2(24, 3)), Color("19241199"))
		g.pixels.paint(g, pos - Pixels.foot_offset(kind, 32), kind, side, 32, side == 1)

func picker_entries() -> Array:
	var out: Array = []
	if map_tab == 2:
		out.append({"index": 0, "base": 0, "title": "空地", "tactic": "平原 · 自由布阵", "comp": false})
		for e in CustomMaps.list_maps():
			out.append({"index": int(e["slot"]), "base": int(e["style"]), "title": String(e["name"]), "tactic": "自建地图", "comp": false, "custom": true, "entry": e})
	elif map_tab == 1:
		for base in range(1, 10):
			var code: int = Features.comp_index(base)
			out.append({"index": code, "base": base, "title": Features.map_title(code), "tactic": "疏林掩体 · 异形对称", "comp": true})
	else:
		for i in MAPS.size():
			if i == 0 or Features.is_competitive(i):
				continue
			out.append({"index": i, "base": i, "title": str(MAPS[i]), "tactic": str(TACTICS[i]) if i < TACTICS.size() else "", "comp": false})
	return out

func draw_picker_thumb(g, box: Rect2, entry: Dictionary) -> void:
	var base := int(entry.get("base", 0))
	var competitive := bool(entry.get("comp", false))
	var rendered: Texture2D = (comp_thumbs if competitive else std_thumbs).get(base)
	if rendered != null:
		UI.cover(g, rendered, box)
		return
	# The base campaign scene has no terrain-rendering viewports.
	UI.cover(g, plain if plain else meadow, box)
	var terrain = null
	if base >= 0 and base < previews.size():
		terrain = previews[base]
	if terrain != null:
		var inner = g.game.BATTLEFIELD.size
		inner *= minf(box.size.x / inner.x, box.size.y / inner.y)
		draw_features(g, Rect2(box.get_center() - inner/2, inner), terrain)

func _options(g):
	# AI and network lobbies now share the same A-direction pickers. The legacy
	# specialist functions below remain unused for old saves/tests.
	g.buttons.clear()
	RoomA.draw(g, self)

func _difficulties(g) -> void:
	var width := UI.content_bounds(g.w).size.x
	var height := minf(g.h - 16, 392)
	var x: float = (g.w - width) / 2
	var y: float = (g.h - height) / 2
	g._button("room_close", Rect2(x + 10, y + 8, 86, 40), "返回", false, true, 15)
	g._text(x, y + 36, width, "选择人机难度", 20, g.GOLD)
	g._text(x + 14, y + 57, width - 28, "仅改变 AI 决策能力，双方资源与兵种属性相同", 12, g.DIM)
	var top: float = y + 68
	var pitch := (height - 78) / BotBrain.MAX_LEVEL
	for level in range(1, BotBrain.MAX_LEVEL + 1):
		var area := Rect2(x + 12, top + (level - 1) * pitch, width - 24, pitch - 4)
		var key := "difficulty_pick_%d" % level
		var selected: bool = level == g.options.difficulty
		g._button(key, area, "", selected, true, 15)
		g._text(area.position.x + 12, area.get_center().y + 5, 126, BotBrain.title(level), 15, g.WHITE)
		g._text(area.position.x + 142, area.get_center().y + 5, area.size.x - 154, BotBrain.LEVEL_DETAILS[level], 12, g.GOLD if selected else g.DIM)

func draw_features(g, box: Rect2, terrain) -> void:
	var bounds = g.game.BATTLEFIELD
	var ratio = box.size/bounds.size
	for i in terrain.WOODS.size():
		var contour = PackedVector2Array()
		for local: Vector2 in terrain.forest_outline(i,20):
			var point: Vector2 = local+terrain.origin_offset
			contour.append((box.position+(point-bounds.position)*ratio).clamp(box.position,box.end))
		g.draw_colored_polygon(contour,Color("244630"))
	for r in terrain.WALLS:
		g.draw_rect(Rect2(box.position+(r.position+terrain.origin_offset-bounds.position)*ratio,r.size*ratio),Color("f3bb81"))

func _sconce(g, at: Vector2) -> void:
	for layer in range(24, 0, -1):
		g.draw_circle(at, layer * 3, Color(1.0, 0.48, 0.1, 0.036 * (1.0 - layer / 25.0)))
	g.draw_rect(Rect2(at + Vector2(-3, 5), Vector2(6, 17)), Color("211612"))
	g.draw_rect(Rect2(at + Vector2(-2, 5), Vector2(2, 16)), Color("955531"))
	for row in 4:
		g.draw_rect(Rect2(at + Vector2(row - 7, 5 + 2 * row), Vector2(14 - row * 2, 2)), [Color("f4bb69"), Color("673724"), Color("a26432"), Color("2d1914")][row])
	var fire := ["....r..", "...rr..", "...ro..", ".r.oo.r", ".rooorr", "roooyor", "royyyoo", "roywyyo", ".oywyo."]
	var colours := {"r": Color("bd4722"), "o": Color("f1852a"), "y": Color("ffd367"), "w": Color("fff5c2")}
	for row in fire.size():
		for col in 7:
			var key: String = fire[row][col]
			if key != ".": g.draw_rect(Rect2(at + Vector2(col * 2 - 7, row * 2 - 13), Vector2(2, 2)), colours[key])

func _seal(g, at: Vector2) -> void:
	g.draw_circle(at + Vector2(1, 2), 10, Color("120a06bf"))
	g.draw_circle(at, 10, Color("71221a"))
	g.draw_circle(at, 9, Color("bf4526"))
	g.draw_circle(at, 7, Color("6b1816"))
	g.draw_circle(at, 6, Color("a72a19"))
	g.draw_arc(at, 8.5, PI, TAU - 0.6, 12, Color("f69b55"), 1.2, true)
	UI.icon(g, "check", at, Color("ffe19b"), 1.15)

func _countries(g, side: int):
	var width := UI.content_bounds(g.w).size.x
	var height := minf(g.h - 12, 440)
	var x: float = (g.w - width) / 2
	var y: float = (g.h - height) / 2
	var screen := Rect2(0, 0, g.w, g.h)
	if not _hall: _hall = _stone_wall()
	UI.cover(g, _hall, screen)
	for dir in [-1, 1]: _sconce(g, Vector2(g.w / 2 + dir * 108, y + 19))
	g._button("room_close", Rect2(x, y, 86, 44), "返回", false, true, 15)
	g.renderer.inscription(g, x, y + 30, width, "选择我方阵营" if side == 0 else "选择敌方阵营", 20, g.GOLD)
	var pitch := Vector2(width / 8, (height - 54) / 2)
	var size := minf(pitch.x * 0.87, (pitch.y - 43) / 1.22)
	for i in CIVILIZATIONS.size():
		var id := Pixels.NAMES.find(CIVILIZATIONS[i])
		var selected: bool = id == g.pixels.factions[side]
		var enabled: bool = id in available
		var box := Rect2(Vector2(x, y + 54) + Vector2(i % 8, i / 8) * pitch, pitch).grow(-1)
		var key := "country_%d" % id
		if enabled: g.buttons[key] = box
		var down: bool = g.pressed_key == key and not g.moved
		var away: bool = side == 1 and id == g.pixels.factions[0]
		var center := box.get_center()
		var at := Vector2(center.x, center.y - size * 0.61 - 12)
		var active := selected or down
		var extent := size * (1.06 if active else 1.0)
		standard(g, id, at - Vector2(0, (extent - size) * 0.65), extent, away, active, enabled)
		var label_y := at.y + size * 1.22 + 23
		var label: String = CIVILIZATIONS[i]
		g.renderer.inscription(g, box.position.x, label_y, box.size.x, label, 16, g.GOLD if active else (Color("f1dfbb") if enabled else g.DIM))
		if selected:
			_seal(g, Vector2(center.x + size * 0.32, at.y + size * 1.02))
		elif not enabled:
			g._text(box.position.x, label_y + 14, box.size.x, "未开放", 11, g.DIM)

# Seeded title screen, independent of the selected terrain and the combat RNG.
static func _landscape() -> ImageTexture:
	var image = Image.create(400, 128, false, Image.FORMAT_RGB8)
	var rng = RandomNumberGenerator.new()
	rng.seed = 726
	for y in 91:
		var t = floorf(y/3.0)*3/90
		var color = Color("243458").lerp(Color("a86679"), t*t*1.7) if t < 0.75 else Color("a86679").lerp(Color("ffcf80"), (t-0.75)*4)
		image.fill_rect(Rect2i(0, y, 400, 1), color)
	for i in 110:
		image.set_pixel(rng.randi_range(0, 399), rng.randi_range(1, 45), Color("d6afa0"))
	for y in range(-15, 16):
		var span = roundi(sqrt(230 - y*y))
		image.fill_rect(Rect2i(200-span, 79+y, span*2+1, 1), Color("ffe69c"))
	for i in 24:
		var x = rng.randi_range(0, 369)
		var y = rng.randi_range(49, 77)
		for j in 4:
			var height = rng.randi_range(1, 3)
			image.fill_rect(Rect2i(x+j*5, y-height, 14, height), Color("efa581") if y>63 else Color("a06574"))
	for x in 400:
		var edge = absf(x-200)/200
		var far = roundi(91-22*edge + 5*sin(x*0.084) + 1.6*sin(x*0.34))
		var near = roundi(96-15*edge + 3*sin(x*0.092+1))
		var field = roundi(101-4*edge+sin(x*0.08))
		image.fill_rect(Rect2i(x, far, 1, 128-far), Color("755879"))
		image.fill_rect(Rect2i(x, near, 1, 128-near), Color("4a4562"))
		# Distant keep and stepped curtain walls on the ridge behind the armies.
		if x >= 183 and x <= 217:
			var dx := absi(x - 200)
			var roof := 93 - (2 if x % 4 < 2 else 0)
			if dx <= 4: roof = 74 + dx * 2
			elif dx >= 9 and dx <= 13: roof = 82 + absi(dx - 11) * 2
			elif dx < 9: roof -= 4
			if dx == 0: roof = 69
			image.fill_rect(Rect2i(x, roof, 1, 100 - roof), Color("574054"))
			if x in [198, 202, 189, 211]: image.fill_rect(Rect2i(x, 88 if dx > 4 else 84, 1, 2), Color("f8ba6b"))
			if x > 200 and x < 207: image.fill_rect(Rect2i(x, 70 + (x - 201) / 4, 1, 2), Color("923e39"))
		var trees = field-rng.randi_range(1, 4)-int(edge*edge*9)
		image.fill_rect(Rect2i(x, trees, 1, 128-trees), Color("29364d"))
		for y in range(field, 128):
			var t = clampf((y-field+sin(x*0.05)*2)/24.0, 0, 1)
			var color = Color("ac855b").lerp(Color("293047"), floorf(t*5)/5)
			if rng.randf() < 0.045: color = color.lightened(0.21)
			image.set_pixel(x, y, color)
	return ImageTexture.create_from_image(image)
