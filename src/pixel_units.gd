extends RefCounted

# Visible recruits use the same 64px cells as the battlefield at every zoom.
const FIELD_EXTENT = 9 # Shared by every regular unit. SMALL describes tactical atlas cells.
# Match the shared display scale of the current battle and recruit cells.
const CARD_EXTENT := 20.0
const FIELD_CELL_WORLD := 40.0
const SMALL = [9, 9, 9, 9, 13, 9, 11, 9, 9, 9, 10, 10, 13, 11, 12,
	10,10,10,10,11,14,13,16, 9,9,10,10,13,10,11,9, 14,
	9,10,10,11,13,11,12,15, 10,10,10,11,11,10,12,13,
	10,10,10,11,11,13,14,14, 10,10,13,13,14,11,14,15,
	10,10,10,14,11,13,14,14, 10,10,10,13,11,11,12,15,
	10,10,10,13,10,11,14,16, 10,10,10,10,11,14,12,16,
	10,10,10,10,11,11,12,12, 10,10,10,11,11,14,14,14,
	10,10,10,11,13,11,14,14, 10,10,10,13,11,11,12,15]
const FIRST = [0,7,15,23,32,40,48,56,64,72,80,88,96,104,112,120]
const LINEUPS = [[3,0,1,4],[8,7,10,12],[17,15,16,20],[25,23,24,27],[34,35,38,36],[42,40,43,47],
	[51,48,52,54],[57,56,59,63],[66,64,67,70],[74,73,78,79],
	[82,80,84,87],[90,88,94,95],[98,96,100,103],[106,104,109,110],
	[114,112,115,118],[121,120,126,127]]
# Faction palettes are shared by UI, policy art and offline animation baking.
enum { GAUL, RHINE, ZHENDAN, FUSANG, VICTORIA, NORTH_SEA, TSARDOM, KHANATE, SULTANATE, BYZANTIUM,
	PEACOCK, PHARAOH, JADE, CROWNS, COAST, HOLY_SEE }
const NAMES = ["橡泉铁骑", "铜砧佣兵", "照川禁军", "千羽刀众","白桅亲兵","鲸湾狂斧",
	"凛河近卫","苍原狼骑","月泉行商","暮钟边军",
	"莲华冠军","赤棘侍卫","青蔓翠卫","绛石方阵","曙港舰队","白烛卫队"]
const HOME = [
	["10206a","1044cb","216dfa","68baff"],
	["975318","e89a18","ffcf34","fff096"],
	["711525","ae2025","eb392c","ff7951"],
	["341851","592885","9643bf","d490ff"],
	["610d29","a71135","e32348","ff6580"],
	["063549","00678b","04aec6","78f1fc"],
	["243d7b","4b79b8","9acaff","e5f7ff"],
	["84330e","d3580b","ff9423","ffcd70"],
	["064532","09824a","25cd69","9dffab"],
	["551250","912584","d850c7","ffa7eb"],
	["00484f","007a76","09c5ac","96ffe2"],
	["172565","2844a5","486dff","a6baff"],
	["345319","668a13","a4d827","dfff77"],
	["6b1222","b92818","f84028","ff9571"],
	["803025","cf5533","ff835c","ffc09b"],
	["605980","a29ec2","dedff7","ffffff"],
]
const AWAY = [
	["83122a","cf2032","fc463d","ff8872"],
	["171622","393445","685e6a","b6a9a0"],
	["0a4140","117575","25bfad","afffe3"],
	["444759","919ab0","dae2ed","ffffff"],
	["253244","70869f","bfd6ed","ffffff"],
	["763119","bf5117","fc9024","ffdd85"],
	["600c21","9f2137","eb3945","ff9e83"],
	["153454","305e88","4dace1","abedff"],
	["612c18","9c512e","eb9947","ffde9e"],
	["202c46","3b6086","6fa3b1","c2f1ed"],
	["581955","922670","dd56ae","ffade9"],
	["783d12","cb701c","ffaa27","ffdd78"],
	["31234d","534482","8e81ed","ccc4ff"],
	["12456a","2478ad","69bef9","b2ecff"],
	["142658","33427c","637bd3","98beff"],
	["342135","592245","92295b","d14a75"],
]
const HOME_INK = [Color("76caff"),Color("ffda70"),Color("ff8769"),Color("d8acff"),Color("ff90ad"),Color("60edff"),Color("bfdfff"),Color("ffa447"),Color("65ee98"),Color("ff91e5"),
	Color("61ffda"),Color("92aaff"),Color("c8f566"),Color("ff8263"),Color("ffab89"),Color("f2f1ff")]
const AWAY_INK = [Color("ff9384"),Color("e5d5ef"),Color("69efcc"),Color("effaff"),Color("e5f3ff"),Color("ffc570"),Color("ff8890"),Color("78dfff"),Color("ffcf92"),Color("bcefff"),
	Color("ff9fe6"),Color("ffc361"),Color("c0adff"),Color("8cd8ff"),Color("9fbaff"),Color("ff9ac6")]
# 浮泉
const SPRING = [
	".....#.....",
	".#..###..#.",
	"..#.#.#.#..",
	"#...###...#",
	".##..#..##.",
	"..##...##..",
	"#..##.##..#",
	".##.....##.",
	"..##...##..",
	"...##.##...",
	"....###....",
]
# 悬砧
const ANVIL = [
	"........##.",
	".......##..",
	"......#....",
	"###########",
	".#########.",
	"..#######..",
	"...####....",
	"....##.....",
	"...####....",
	"..#######..",
	".#########.",
]
# 折流
const RIVER = [
	"...#######.",
	"..#######..",
	".##......#.",
	"##..###.###",
	"..####...#.",
	"...........",
	".#...####..",
	"###.###..##",
	".#......##.",
	"..#######..",
	".#######...",
]
# 叠羽
const PLUME = [
	"........###",
	"......#####",
	".....#####.",
	"...###..##.",
	"..###..##..",
	".##...###..",
	".#..####...",
	"...####....",
	"..###......",
	".##........",
	"#..........",
]
# 双帆
const SAILS = [
	".....#.....",
	"....##.##..",
	"...###.....",
	"..#.##.#...",
	".#..##.##..",
	"...###.###.",
	"..####.####",
	"...........",
	"###########",
	".#########.",
	"....###....",
]
# 回潮
const TIDE = [
	"...#####...",
	"..#######..",
	".###...##..",
	".##...#....",
	"##....##...",
	"##...#####.",
	".##..######",
	".###.....##",
	"..####..##.",
	"...######..",
	".....###...",
]
# 裂冰
const ICE = [
	".....#.....",
	"..#.##..#..",
	".##.###.#..",
	".#####.###.",
	"####.######",
	"...........",
	"######.####",
	".###.#####.",
	"..#.###.##.",
	"....##..#..",
	".....#.....",
]
# 双岭
const RIDGE = [
	"...........",
	"...#.......",
	"..###......",
	"..###..#...",
	".####.###..",
	".##.#####..",
	"##.#.#####.",
	"###.#.##.##",
	"#.##..###.#",
	".##..#.##..",
	"...........",
]
# 月井
const WELL = [
	"...#####...",
	"..#######..",
	".##.....##.",
	".#.#.#.#.#.",
	"##.###.#.##",
	"##.#.#.#.##",
	"##.#.###.##",
	".#.#.#.#.#.",
	".##.....##.",
	"..#######..",
	"...#####...",
]
# 暮铃
const BELL = [
	".....#.....",
	"....###....",
	".#...#...#.",
	"##..#.#..##",
	"#..##.##..#",
	"#.#.#.#.#.#",
	"..###.###..",
	"...........",
	".#########.",
	"###########",
	"....###....",
]
# 雨阶
const RAIN = [
	"..#...#....",
	".##..##..#.",
	"##...#..##.",
	"#...#...#..",
	"...#...#...",
	"..##..##...",
	".##...#....",
	".#...#...##",
	"#...#...##.",
	"...#...##..",
	"......##...",
]
# 弯棘
const THORN = [
	".........##",
	".......###.",
	".....#.##..",
	"....##.#...",
	"...##.###..",
	"..####..##.",
	".#####.....",
	"#####.##...",
	".###.##....",
	"..###......",
	".##........",
]
# 卷芽
const VINE = [
	".......####",
	".....######",
	"....######.",
	"....#.###..",
	"#...##.....",
	"###.##.....",
	"######.....",
	".#####.....",
	"..#####....",
	"....###....",
	".....##....",
]
# 错石
const STONE = [
	"....###....",
	"..##...##..",
	"##...#...##",
	"..##...##..",
	"#...###...#",
	"#.#..#..#.#",
	"#.##...##.#",
	"#.##.#.##.#",
	"##...#...##",
	"..##.#.##..",
	"....###....",
]
# 晨港
const HARBOR = [
	".....#.....",
	"..#.###.#..",
	".#..###..#.",
	"....###....",
	"#.####.##.#",
	"...........",
	"###########",
	".#########.",
	"...........",
	"..#######..",
	"...#####...",
]
# 烛芯
const WICK = [
	".....#.....",
	".#..##...#.",
	"##.####..##",
	"#..##.##..#",
	"...#..##...",
	".#...#...#.",
	"..#..#..#..",
	"..#######..",
	"...........",
	"...#####...",
	"....###....",
]
const MOTIFS = [SPRING, ANVIL, RIVER, PLUME, SAILS, TIDE, ICE, RIDGE,
	WELL, BELL, RAIN, THORN, VINE, STONE, HARBOR, WICK]
# 兵种小盾与界面小图标使用的 11×11 像素盾徽（按 Pixels.NAMES 编号）。
# 小盾像素表面用这个简版；军旗纹样见 war_room.gd 的布面 MOTIFS。
const CRESTS = [
	[".....#.....", ".....#.....", "....###....", ".#..#.#..#.", ".##.###.##.",
		"..##.#.##..", "...#####...", "..###.###..", ".##.....##.", ".#.......#.", "..........."],
	["...........", "....###....", "..#..#..#..", "...#####...", "..#######..",
		"..#######..", "....###....", ".....#.....", "....###....", "...#####...", "..........."],
	["...........", "..#######..", ".##.....##.", ".##........", "..######...",
		"....#####..", ".......##..", ".##....##..", ".##...##...", "..######...", "..........."],
	[".........##", "........##.", ".......###.", "......###..", ".....###...",
		"....####...", "...###.#...", "..###......", ".###.......", "##.........", "..........."],
	[".....#.....", "....##.....", "...#.#..#..", "..#..#..##.", ".#...#..##.",
		"#....#...#.", "###########", "...........", "###########", ".#########.", "....###...."],
	["...####....", "..##...##..", ".##..#..##.", ".#..###..#.", "##.##.##.##",
		"##.#...#.##", ".#..###..#.", ".##.....##.", "..##...##..", "...#####...", "..........."],
	[".....#.....", "....##.....", "...#.#.....", "..#..#..#..", ".##..#.##..",
		"###########", "..#.#.#.#..", "...#.#.#...", "..#..#..#..", ".....#.....", "..........."],
	["...........", ".....#.....", "....###....", "...#.#.#...", "..#..#..#..",
		"..#..#..#..", ".##..#..##.", ".##.....##.", "###########", ".#########.", "..........."],
	["...####....", "..###..##..", ".###.....#.", ".##..##....", "##..####...",
		"##..#..#...", "##..#..#...", ".##..##....", ".###.....#.", "..###..##..", "...####...."],
	[".....#.....", ".....#.....", "....###....", "...#.#.#...", "..##.#.##..",
		"..#..#..#..", ".##..#..##.", "###########", ".#########.", "....###....", "..........."],
	[".#.......#.", "..#..#..#..", "..##.#.##..", "...#.#.#...", ".###.#.###.",
		".#..#.#..#.", "....###....", ".....#.....", "....###....", ".....#.....", "..........."],
	[".........##", "........##.", ".......##..", "......###..", ".#...###...",
		".##.###....", "..#####....", "...###.....", "..###......", ".##........", "#.........."],
	["......#....", "..#...#..#.", ".###..#.##.", ".##.##.#.#.", "..#..#..#..",
		"...###.#...", "....##.....", "....#......", "...#.#.....", "..#...#....", "..........."],
	["....###....", "..##...##..", ".##..#..##.", "##..###..##", "#..#.#.#..#",
		"#..#.#.#..#", "##..###..##", ".##..#..##.", "..##...##..", "....###....", "..........."],
	["..#..#..#..", "...#...#...", ".....#.....", "..#######..", ".#.#####.#.",
		"##.#####.##", "###########", "...........", ".#########.", "..#######..", "..........."],
	[".....#.....", ".....##....", "....###....", "....####...", "...##.##...",
		"...#...#...", "...#.#.#...", "...#...#...", "....###....", "...#####...", "..........."],
]

var teams: Array[Texture2D] = []
var factions = [GAUL,GAUL]
var inks: Array[Color] = []
var cache = {}
const Frames = preload("res://src/unit_frames.gd")
const FactionPacks = preload("res://src/faction_packs.gd")
var motion = {}
var actor_poses := {}
var poses: Array[Texture2D] = []
var mounted_rows = {}
var ground_contacts := {}

func _init(load_motion: bool = true):
	for first in FIRST:
		mounted_rows.merge(Frames.mobile_rows(first))
	if load_motion:
		matchup(GAUL, GAUL)

func kit(id: int, away: bool) -> Texture2D:
	var key = Vector2i(id,int(away))
	if not cache.has(key):
		# Pixels.new(false) defers the initial matchup, including in Campaign.
		# Build the compact portrait texture from the eight native idle cells.
		var sheet = animation(id, away)
		if sheet == null:
			return ImageTexture.create_from_image(Image.create(1, 1, false, Image.FORMAT_RGBA8))
		var atlas := sheet.get_image()
		var full := Image.create(4 * Frames.TILE, 2 * Frames.TILE, false, Image.FORMAT_RGBA8)
		for row in 8:
			var idle := Frames.region(row, Frames.IDLE, false, 32)
			full.blit_rect(atlas, idle, _portrait_origin(row))
			var kind := Frames._kind(FIRST[id], row)
			if not ground_contacts.has(kind):
				ground_contacts[kind] = _measure_ground_contact(atlas, idle, kind)
		cache[key] = ImageTexture.create_from_image(full)
	return cache[key]

static func _portrait_origin(row: int) -> Vector2i:
	return Vector2i(row % 4 * Frames.TILE, row / 4 * Frames.TILE)

# Native idle ground lines, measured in the 64px cell. The little mounted
# scout 118 shares the infantry baseline. Never change the size per unit.
static func foot_y(kind: int) -> int:
	match kind:
		4: return 52
		6: return 49
		22, 95: return 50
		31: return 55
		87: return 57
		118: return 46
	if kind in Frames.EngineFrames.WHEELS:
		return 50
	return 54 if kind in Frames.Mounted.MOUNTS else 46

static func foot_offset(kind: int, extent: float) -> Vector2:
	return Vector2(0.0, (foot_y(kind) - 32) * extent / 32.0)

static func frame_pixels(extent: float, density: float) -> int:
	return maxi(4, roundi(extent * density))

# Measure the support pixels from the already decoded, native idle cell.
# Source anchors stay stable during walk and attack frames.
static func _measure_ground_contact(atlas: Image, cell: Rect2i, kind: int) -> Vector2i:
	var left := Frames.TILE
	var right := 0
	for y in range(foot_y(kind) - 4, foot_y(kind) + 1):
		for x in Frames.TILE:
			if atlas.get_pixel(cell.position.x + x, cell.position.y + y).a >= 0.5:
				left = mini(left, x)
				right = maxi(right, x + 1)
	return Vector2i(left, right) if right > left else Vector2i(21, 43)

func ground_contact(kind: int) -> Vector2i:
	return ground_contacts.get(kind, Vector2i(21, 43))

# Tactical minis come from the detailed 32px portrait, never the legacy 9px strip.
# Keep a single 8-connected body so downsampling never leaves floating pixels.
static func mini_portrait(portrait: Image, size: int) -> Image:
	var tile := portrait.duplicate() as Image
	tile.convert(Image.FORMAT_RGBA8)
	tile.generate_mipmaps()
	tile.resize(size,size,Image.INTERPOLATE_TRILINEAR)
	tile.clear_mipmaps()
	var mask := {}
	for y in size:
		for x in size:
			var c := tile.get_pixel(x,y)
			if c.a >= 0.28:
				tile.set_pixel(x,y,Color(c,1))
				mask[Vector2i(x,y)] = true
			else:
				tile.set_pixel(x,y,Color.TRANSPARENT)
	var best: Array[Vector2i] = []
	var seen := {}
	for start: Vector2i in mask:
		if seen.has(start): continue
		var stack: Array[Vector2i] = [start]
		seen[start] = true
		var group: Array[Vector2i] = []
		while not stack.is_empty():
			var p: Vector2i = stack.pop_back()
			group.append(p)
			for dy in range(-1,2):
				for dx in range(-1,2):
					var q := p + Vector2i(dx,dy)
					if mask.has(q) and not seen.has(q):
						seen[q] = true
						stack.append(q)
		if group.size() > best.size(): best = group
	var keep := {}
	for p in best: keep[p] = true
	for p: Vector2i in mask:
		if not keep.has(p): tile.set_pixelv(p,Color.TRANSPARENT)
	return tile

# Only the four livery shades change. Preserve leather and metal.
static func away_colors(strip: Image, id: int) -> void:
	var dye := {}
	for i in 4:
		dye[Color(HOME[id][i]).to_rgba32()] = Color(AWAY[id][i])
	for y in strip.get_height():
		for x in strip.get_width():
			var rgba := strip.get_pixel(x, y).to_rgba32()
			if dye.has(rgba):
				strip.set_pixel(x, y, dye[rgba])

func animation(id: int, away: bool) -> Texture2D:
	var key = Vector2i(id, int(away))
	if not FactionPacks.is_ready(id):
		FactionPacks.ensure(id, func(ok):
			if not ok:
				push_error("无法加载阵营动作资源 %02d" % id)
				return
			motion.erase(key)
			cache.erase(key)
			matchup(factions[0], factions[1])
		)
		return null
	if not motion.has(key):
		# Keep the book and the match responsive without retaining 32 full atlases.
		if motion.size() >= 4:
			motion.erase(motion.keys()[0])
		var path = Frames.path(id, away)
		if ResourceLoader.exists(path):
			motion[key] = load(path)
		else:
			motion[key] = ImageTexture.create_from_image(Image.load_from_file(path))
	return motion[key]

func matchup(player: int, opponent: int):
	for id in [player, opponent]:
		if not FactionPacks.is_ready(id):
			FactionPacks.ensure(id, func(ok):
				if not ok:
					push_error("无法下载阵营资源包 %02d" % id)
					return
				matchup(player, opponent)
			)
			return
	factions = [player,opponent]
	teams.clear()
	poses.clear()
	inks.clear()
	for side in 2:
		var id = factions[side]
		var away = side == 1 and player == opponent
		inks.append(AWAY_INK[id] if away else HOME_INK[id])
		teams.append(kit(id,away))
		poses.append(animation(id, away))

static func unit_row(kind:int,nation:int) -> int:
	if kind == Frames.PALADIN: return 7 if nation == GAUL else -1
	var row = kind-FIRST[nation]
	return row if row >= 0 and row < (7 if nation == GAUL else 8) else -1

static func portrait_region(kind: int, nation: int) -> Rect2:
	if kind < 0 or kind >= SMALL.size() or nation < 0 or nation >= FIRST.size(): return Rect2()
	var slot = unit_row(kind,nation)
	if slot < 0: return Rect2()
	return Rect2(_portrait_origin(slot), Vector2i.ONE * Frames.TILE)

# Menu and challenge portraits need a faction without swapping the live teams.
func portrait(node: Node2D, nation: int, kind: int, at: Vector2, flip := false) -> void:
	var extent := roundf(Frames.TILE * node.scale.x)
	var start := (at * node.scale.x - Vector2.ONE * extent / 2).round() / node.scale.x
	var rect := Rect2(start, Vector2(-extent if flip else extent, extent) / node.scale.x)
	node.draw_texture_rect_region(kit(nation, false), rect, portrait_region(kind, nation))

func paint(node: Node2D, at: Vector2, kind: int, side: int, extent: float, left = false, tint = Color.WHITE, pose = -1):
	var density: float = node.scale.x
	var pixels := frame_pixels(extent, density)
	var corner := (at * density - Vector2.ONE * pixels).round() / density
	var size := Vector2(-pixels if left else pixels, pixels) * 2.0 / density
	var row = unit_row(kind, factions[side])
	if row < 0:
		return
	if pose >= 0 and poses.size() > side:
		var region = Rect2(Frames.region(row, pose, false, 32, mounted_rows.get(kind, 0)))
		node.draw_texture_rect_region(poses[side], Rect2(corner, size), region, tint)
	else:
		var region := portrait_region(kind, factions[side])
		node.draw_texture_rect_region(teams[side], Rect2(corner, size), region, tint)
