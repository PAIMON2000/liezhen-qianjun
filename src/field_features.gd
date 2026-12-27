extends RefCounted

# Independent of the renderer. Geometry uses campaign world coordinates.
# Each canopy is a union of overlapping ellipses, shared by art and vision.
const FORT_WOODS = [
	Rect2(728,392,228,115),Rect2(315,-355,332,172),Rect2(959,-230,327,151),
	Rect2(12,168,222,125),Rect2(995,779,325,181),
	Rect2(-550,110,334,192),Rect2(1440,300,345,165),
	Rect2(-1010,-565,373,174),Rect2(1780,-820,415,212),
	Rect2(-1340,865,414,198),Rect2(2120,948,375,192),
	Rect2(28,-920,424,209),Rect2(145,1200,376,207),
	Rect2(-590,702,325,168),Rect2(2200,-675,386,178),
	Rect2(-1624,-259,350,172),Rect2(2480,618,328,174),
	Rect2(450,-810,349,189),Rect2(957,1142,367,174),
	Rect2(-1530,98,312,151),Rect2(1527,774,265,153)]
const FORT_WALLS = [
	Rect2(554,-165,94,72),Rect2(-281,-395,129,92),Rect2(1460,-248,116,84),
	Rect2(634,923,129,83),Rect2(-982,276,133,96),Rect2(1940,228,129,91),
	Rect2(-1370,-686,142,99),Rect2(2423,-155,141,99),
	Rect2(-506,1075,131,94),Rect2(1684,1110,120,89),
	Rect2(-1492,609,106,76),Rect2(2256,396,106,76)]
# Transparent scenery regions shared by the autumn layout and renderer.
const AUTUMN_CROWN_SIZE := Vector2(191, 83)
const AUTUMN_WALL_SIZE := Vector2(213, 40)
const AUTUMN_WALL_ROWS := 2
# Keep 11 entries: daily challenge indexes MAP_NAMES by (_day * 7 + 1) % size.
# Competitive variants live outside this list at map_index 10 (Linbao) or 100 + base.
const MAP_NAMES = ["空地","林堡","绯樱山道","橡泉密林","照川山河","霜鸦峡湾","日轮遗迹","紫曜海岸","苍狼原野","莲华秘境","林堡·竞技"]
const COMP_DATA_PATH = "res://data/comp_maps.json"
# Lot art indices grouped by region art 0..7.
const REGION_LOT_POOL = [
	[16, 17, 0, 1],
	[3, 2],
	[18, 4, 5],
	[6, 7],
	[19, 9, 20, 8],
	[10, 11, 21],
	[13, 12, 22],
	[14, 23, 15],
]
const FORT_HOUSES = [0, 1, 13, 4, 2, 5, 4, 2, 5, 1, 7, 6]
const CustomMaps = preload("res://src/custom_maps.gd")

var map_index: int
var custom_name: String = ""
# Live maps keep terrain fixed at zero; offsets only serve coordinate adapters.
var origin_offset := Vector2.ZERO
var WOODS: Array
var WALLS: Array
var houses: Array
var lots: Array = []
var lanes: Array = []
var fields: Array = []
var ridges: Array = []
var _core_entry: Dictionary = {}

# Inner combat zone keeps only the sparse authored components; scenery outside this
# padded BOARD keeps the standard map's rich groves and settlements. Fixed seed-free
# geometry so host and guest build identical outer collision arrays.
const COMP_CORE_CLEAR := Rect2(-24.0, -24.0, 1248.0, 668.0)
const REGION_LOTS_DEFAULT = [
	[16, 17, 17, 0, 1, 16, 17, 1, 17],
	[3, 2, 2, 2, 3, 2, 2, 2, 2],
	[18, 4, 5, 5, 4, 18, 4, 5, 5, 4],
	[6, 7, 7, 7, 6, 7, 7, 7],
	[19, 9, 20, 8, 19, 9, 8, 20, 19, 9],
	[10, 11, 21, 11, 21, 21, 11, 21, 10, 11, 21, 11],
	[13, 12, 22, 12, 12, 13, 22, 12, 12, 12],
	[14, 23, 23, 15, 14, 15, 23, 14],
]
static var _outer_cache: Dictionary = {}

static func comp_index(base: int) -> int:
	return 10 if base == 1 else 100 + base

static func is_competitive(index: int) -> bool:
	return index == 10 or (index >= 100 and index <= 110)

static func is_custom_map(index: int) -> bool:
	return index >= CustomMaps.SLOT_MIN and index <= CustomMaps.SLOT_MAX

static func is_fixed_arena(index: int) -> bool:
	return is_competitive(index) or is_custom_map(index)

# Runtime registry of custom entries keyed by slot. Holds local edits before reload
# and peer-authored snapshots for online guests or saved replays.
static var _custom_cache: Dictionary = {}

static func register_custom_entry(entry: Dictionary) -> void:
	var e := CustomMaps.normalize_entry(entry)
	if not e.is_empty():
		_custom_cache[int(e["slot"])] = e

static func _custom_style(index: int) -> int:
	var e := _custom_entry_for(index)
	return clampi(int(e.get("style", 1)), 1, 9) if not e.is_empty() else 1

static func _custom_entry_for(slot: int) -> Dictionary:
	if _custom_cache.has(slot):
		return _custom_cache[slot]
	return CustomMaps.get_entry(slot)

static func base_index(index: int) -> int:
	if is_custom_map(index):
		return _custom_style(index)
	if index == 10:
		return 1
	if index >= 100 and index <= 110:
		return index - 100
	return index

static func is_valid_map_index(index: int) -> bool:
	return (index >= 0 and index <= 10) or (index >= 100 and index <= 110) or is_custom_map(index)

static func map_title(index: int) -> String:
	if is_custom_map(index):
		var e := _custom_entry_for(index)
		return String(e.get("name", "自建地图")) if not e.is_empty() else "自建地图"
	var b := clampi(base_index(index), 0, MAP_NAMES.size() - 1)
	if is_competitive(index):
		return str(MAP_NAMES[b]) + "·竞技"
	return str(MAP_NAMES[b])

static func is_fort(index: int) -> bool:
	return base_index(index) == 1

static func from_spec(spec: Dictionary, slot: int) -> RefCounted:
	var e := CustomMaps.spec_to_entry(spec, slot)
	var self_script = load("res://src/field_features.gd")
	var f = self_script.new(slot)
	f._assign_entry_arrays(e)
	f.custom_name = String(e["name"])
	_custom_cache[int(e["slot"])] = e
	return f

func reload_custom(entry: Dictionary) -> void:
	var e := CustomMaps.normalize_entry(entry)
	if e.is_empty():
		return
	_assign_entry_arrays(e)
	custom_name = String(e["name"])
	_custom_cache[int(e["slot"])] = e

func to_spec() -> Dictionary:
	# Only serialize the core layout for custom maps; outer scenery is deterministic from style.
	if is_custom_map(map_index) and not _core_entry.is_empty():
		return {
			"n": custom_name if custom_name != "" else String(_core_entry.get("name", map_title(map_index))),
			"b": clampi(int(_core_entry.get("style", base_index(map_index))), 1, 9),
			"w": _core_entry.get("woods", []).duplicate(true),
			"r": _core_entry.get("walls", []).duplicate(true),
			"k": _core_entry.get("houses", []).duplicate(true),
			"l": _core_entry.get("lots", []).duplicate(true),
		}
	var w_arr: Array = []
	for r: Rect2 in WOODS:
		w_arr.append([int(roundf(r.get_center().x)), int(roundf(r.get_center().y)), int(roundf(r.size.x)), int(roundf(r.size.y))])
	var r_arr: Array = []
	for r: Rect2 in WALLS:
		r_arr.append([int(roundf(r.position.x)), int(roundf(r.position.y)), int(roundf(r.size.x)), int(roundf(r.size.y))])
	return {
		"n": custom_name if custom_name != "" else map_title(map_index),
		"b": clampi(base_index(map_index), 1, 9),
		"w": w_arr,
		"r": r_arr,
		"k": houses.duplicate(),
		"l": lots.duplicate(),
	}

func _init(index: int = 1):
	map_index = index
	var b := base_index(index)
	_init_standard(b)
	if is_custom_map(index):
		var e := _custom_entry_for(index)
		if e.is_empty():
			e = CustomMaps.spec_to_entry(to_spec(), index)
		_assign_entry_arrays(e)
		custom_name = String(e.get("name", "自建地图"))
	elif is_competitive(index):
		_apply_competitive_layout(b)

func _init_standard(index: int) -> void:
	if index == 1:
		WOODS = FORT_WOODS
		WALLS = FORT_WALLS.duplicate()
		houses = FORT_HOUSES.duplicate()
		_house(0,600,310)
		return
	# Each lane and grove is authored in battlefield coordinates, on both sides of the field.
	match index:
		2: # 绯樱山道
			_house(2,1070,-380)
			_house(0,775,-350)
			_house(0,582,161)
			_house(3,-580,855)
			_house(1,-920,904)
			_house(2,145,1020)
			_house(0,1980,480)
			_house(0,2230,-565)
			_groves([
				[-1360,-430,860,445],[-890,-269,550,320],[-630,-120,410,430],[-360,30,500,285],
				[-42,65,280,172],[221,-91,402,218],[340,-325,195,300],[980,555,401,205],
				[1210,638,380,247],[1315,792,580,285],[1590,933,359,465],[1850,1090,550,307],
				[2320,770,385,635],[2490,590,420,254],[1860,-390,548,412],[1660,-212,360,288],
				[-1140,537,505,251],[-1250,312,221,382],[-307,1300,699,254],[100,599,314,204]])
			_lane([-1820,1160,-910,953,-580,898,-223,556,324,387,582,199,775,-309,1070,-305,1483,-93,2230,-520,2950,-945])
			_lane([-223,556,-378,353,-921,68,-1800,-112])
			_lane([324,387,391,548,145,1105,410,1540])
			_lane([582,199,823,325,1397,320,1980,514,2273,302,3010,210])
			fields = [Vector2(-424,960),Vector2(-238,888),Vector2(-93,850),Vector2(1957,310),Vector2(2091,234)]
			ridges = [Vector3(-1655,-700,740),Vector3(-1145,-690,455),Vector3(-600,-690,552),Vector3(-330,-588,340),
				Vector3(1880,-830,550),Vector3(2570,-245,770),Vector3(2830,49,507),Vector3(-1690,445,483),
				Vector3(1110,1320,620),Vector3(1690,1420,790),Vector3(2150,1340,532)]
		3: # 橡泉密林
			_house(2,-603,-326)
			_house(1,-895,-170)
			_house(3,-375,-371)
			_house(1,1480,970)
			_house(2,1770,876)
			_house(1,2035,771)
			_house(1,2410,-110)
			_house(1,43,998)
			_groves([
				[-1460,-635,650,430],[-1110,-669,655,327],[-392,-757,767,250],[5,-527,447,591],
				[321,-390,588,226],[1118,-442,655,489],[1420,-163,361,535],[1640,10,526,280],
				[1912,-142,470,232],[2223,-377,639,400],[2544,-578,700,467],[-1550,-23,452,602],
				[-1294,222,595,315],[-920,420,365,387],[-687,574,460,248],[-129,536,467,290],
				[177,407,451,282],[403,316,340,277],[692,192,459,252],[928,151,314,205],
				[1040,293,325,267],[1151,460,396,213],[100,954,342,582],[698,1094,523,362],
				[1129,1228,728,300],[-888,1193,965,308],[-1230,935,427,448],[2620,930,582,741],
				[2283,1230,520,300]])
			_lane([-1830,-425,-895,-110,-603,-251,-375,-312,137,34,448,29,886,453,1480,1032,1770,951,2035,823,2495,432,3010,190])
			_lane([448,29,795,-304,661,-980])
			_lane([-603,-251,-362,205,-534,869,43,1054,170,1560])
			_lane([1480,1032,1849,336,2410,-44,2980,-53])
			fields = [Vector2(-970,-382),Vector2(-721,-514),Vector2(-430,-566),Vector2(1653,1060),Vector2(1880,1131),Vector2(2085,1034),Vector2(2313,-683),Vector2(2368,-528),Vector2(-381,1077)]
		4: # 照川山河
			_house(2,-733,-103)
			_house(1,-436,51)
			_house(3,150,-350)
			_house(0,600,310)
			_house(1,937,970)
			_house(2,1272,1000)
			_house(1,1626,813)
			_house(1,-510,949)
			_house(3,1957,-171)
			_house(1,2203,-70)
			_groves([
				[-1496,-370,519,364],[-1250,-285,380,221],[-955,432,628,328],[-725,556,323,418],
				[-510,598,276,205],[-171,729,628,168],[189,793,350,224],[336,675,208,290],
				[40,-30,248,310],[440,-520,300,235],[905,68,316,194],[1060,-87,402,300],
				[1323,-203,473,208],[1605,329,287,357],[1786,499,384,248],[2030,583,485,212],
				[2371,395,520,325],[2386,1270,643,352],[-1069,1355,630,287]])
			_lane([-1800,154,-733,-26,-436,104,-184,240,255,200,600,350,1058,580,1272,1079,1626,865,1940,815,2950,884])
			_lane([255,200,150,-136,-56,-519,-250,-932])
			_lane([600,350,567,657,937,1027,1120,1530])
			_lane([1058,580,1348,262,1957,-116,2203,-12,3030,23])
			_lane([-184,240,-308,526,-510,1004,-810,1530])
			ridges = [Vector3(-1714,-609,657),Vector3(-1200,-735,562),Vector3(-870,-761,361),Vector3(638,-785,705),
				Vector3(910,-734,416),Vector3(2571,-492,771),Vector3(2940,-185,634),Vector3(-1550,921,788),
				Vector3(-1380,1344,450),Vector3(240,1395,605),Vector3(649,1450,485),Vector3(2803,1156,536)]
		5: # 霜鸦峡湾
			_house(2,-870,344)
			_house(1,-1262,425)
			_house(1,-568,471)
			_house(0,593,481)
			_house(2,1230,-380)
			_house(1,1534,-271)
			_house(1,2000,642)
			_groves([
				[-1450,-496,520,632],[-1072,-274,748,430],[-691,-56,511,218],[-434,-198,397,348],
				[-130,-197,327,248],[191,26,356,406],[325,141,307,168],[632,-294,375,408],
				[882,-536,516,353],[1134,-601,531,198],[1753,-223,244,507],[2012,49,591,300],
				[2223,253,323,417],[950,719,288,512],[1074,609,515,254],[1390,622,428,211],
				[1521,790,336,291],[-376,827,707,233],[-659,952,369,284],[2637,819,685,323]])
			_lane([-1800,722,-1262,482,-870,423,-568,524,-91,362,411,340,712,147,1230,-304,1534,-210,1677,-710,1893,-980])
			_lane([411,340,593,518,538,966,215,1035,-133,984])
			_lane([712,147,1371,293,2000,695,2470,559,3010,86])
			ridges = [Vector3(-1523,-750,640),Vector3(-854,-724,776),Vector3(-386,-601,426),Vector3(75,-615,679),
				Vector3(940,-896,492),Vector3(2228,-450,823),Vector3(2621,-151,596),Vector3(2928,266,516),
				Vector3(-1664,30,417)]
		6: # 日轮遗迹
			_house(2,-880,-277)
			_house(5,-1120,-76)
			_house(1,-622,-71)
			_house(0,585,82)
			_house(2,1170,1000)
			_house(1,1359,970)
			_house(0,1590,776)
			_house(1,2030,231)
			_house(2,2266,-430)
			_groves([
				[-1220,693,580,341],[-913,819,290,234],[-190,-407,486,218],[163,473,321,152],
				[415,644,230,182],[901,57,343,174],[1104,-73,259,192],[1670,-367,422,231],
				[1965,936,534,261],[2212,1090,330,243]])
			_lane([-1800,196,-1120,-12,-880,-196,-622,-9,-56,233,585,122,773,347,1148,393,1636,445,2030,292,2485,413,3060,67])
			_lane([1148,393,1359,1023,1170,1083,450,1331,264,1550])
			_lane([2030,292,1899,-96,2266,-357,2488,-967])
			_lane([-56,233,-459,642,-778,1060,-1566,1560])
			ridges = [Vector3(-1570,-688,675),Vector3(-1189,-778,360),Vector3(515,-791,516),Vector3(787,-600,380),
				Vector3(2636,-669,366),Vector3(2918,-364,744),Vector3(-1716,1140,580),Vector3(-900,1507,467),
				Vector3(83,1138,464),Vector3(2569,1345,650),Vector3(2790,950,382)]
		7: # 紫曜海岸
			_house(2,-732,685)
			_house(1,-390,752)
			_house(1,-79,970)
			_house(1,187,970)
			_house(3,596,458)
			_house(0,617,130)
			_house(1,947,-350)
			_house(1,1232,-350)
			_house(2,1697,-95)
			_house(1,1982,75)
			_house(1,2124,303)
			_groves([
				[-1510,15,545,550],[-1200,198,464,349],[-908,246,304,233],[-605,-67,417,248],
				[-289,-190,529,326],[103,55,406,178],[250,-11,249,287],[411,943,325,339],
				[647,868,359,193],[944,644,416,267],[1301,567,358,229],[1516,620,458,250],
				[1910,883,527,311],[2164,741,402,328],[2650,149,528,543]])
			_lane([-1790,791,-1190,619,-732,765,-390,810,-79,1026,187,1035,596,518,617,170,947,-290,1232,-299,1697,-16,1982,123,2124,364,2618,520,3030,437])
			_lane([617,170,281,386,-257,331,-732,765])
			_lane([588,518,1120,318,1697,-16])
			_lane([2124,364,2456,810,2337,1550])
			fields = [Vector2(-358,975),Vector2(-184,939),Vector2(4,910),Vector2(1633,291),Vector2(1751,362)]
			ridges = [Vector3(-1455,1273,716),Vector3(-989,1303,574),Vector3(-604,1444,543),Vector3(956,1304,647),
				Vector3(1384,1173,476),Vector3(1706,1410,590),Vector3(2900,940,490)]
		8: # 苍狼原野
			_house(2,-575,740)
			_house(1,-860,713)
			_house(1,-435,920)
			_house(0,-312,667)
			_house(1,569,-350)
			_house(2,1746,46)
			_house(1,1971,-31)
			_house(1,1774,301)
			_house(0,2250,837)
			_groves([
				[-1409,-321,536,204],[-1016,-156,467,218],[-675,4,459,160],[-402,148,321,181],
				[182,-600,264,194],[319,599,499,165],[477,1200,337,214],[917,64,421,149],
				[1091,-95,230,192],[1349,1062,812,153],[1788,952,503,160],[2175,593,390,175],
				[2331,441,304,218]])
			_lane([-1810,246,-1309,539,-575,815,-312,713,13,502,683,270,1317,354,1746,121,1971,22,2606,-275,3010,-920])
			_lane([-312,713,-435,974,-106,1530])
			_lane([683,270,569,-314,405,-508,-365,-940])
			_lane([1317,354,1774,359,2034,772,2250,878,3040,1226])
			ridges = [Vector3(-1284,-643,765),Vector3(-814,-710,430),Vector3(103,-691,495),Vector3(1420,-670,770),
				Vector3(1961,-714,562),Vector3(-1286,1170,644),Vector3(837,1391,536),Vector3(2700,161,748),
				Vector3(2450,1309,541)]
		9: # 莲华秘境
			_house(2,1030,-380)
			_house(3,763,-350)
			_house(0,600,310)
			_house(1,-410,222)
			_house(2,-794,940)
			_house(1,-478,1001)
			_house(3,1644,486)
			_house(2,2180,1060)
			_groves([
				[-1450,-706,676,435],[-1110,-380,656,469],[-775,-149,355,430],[-431,-164,502,254],
				[-47,-62,344,312],[230,105,428,203],[404,178,215,184],[449,-524,742,288],
				[752,-684,356,330],[1277,-12,410,269],[1515,112,477,333],[1856,-24,469,432],
				[2174,-251,557,328],[2564,-236,436,480],[2437,76,473,281],[-1414,296,403,682],
				[-987,505,545,322],[-603,597,464,317],[-213,629,337,375],[123,568,439,224],
				[262,781,251,427],[655,1117,791,253],[912,890,386,403],[912,532,476,262],
				[1083,355,315,225],[1368,686,474,244],[1785,883,313,419],[2448,1083,541,379],
				[2644,697,543,357]])
			_lane([-1800,-390,-997,47,-410,276,112,335,605,324,745,78,1030,-305,1380,-360,1704,-940])
			_lane([112,335,-226,436,-368,759,-478,1053,-794,1014,-1546,1551])
			_lane([745,78,1146,209,1644,543,1933,457,2180,1138,3050,1346])
			_lane([1933,457,2380,315,3040,-60])
			ridges = [Vector3(-1640,-210,633),Vector3(-430,-634,487),Vector3(1245,-745,624),Vector3(2736,-674,623),
				Vector3(-1425,870,544),Vector3(-1106,1267,649),Vector3(141,1412,735),Vector3(1246,1304,647),
				Vector3(2870,276,622)]
	if index == 9:
		for i in WOODS.size():
			var rect: Rect2 = WOODS[i]
			WOODS[i] = Rect2(rect.get_center() - rect.size * 0.4, rect.size * 0.8)
	if index in [2, 3, 5, 6, 7, 8]:
		_house(0,600,310)

func _mirror_rect(rect: Rect2) -> Rect2:
	return Rect2(1200.0 - rect.end.x, rect.position.y, rect.size.x, rect.size.y)

const COMP_HOUSE_SIZES = [Vector2(94,80),Vector2(129,92),Vector2(193,146),Vector2(116,84),Vector2(129,83),Vector2(159,111)]
# Hand-authored competitive skeletons. Woods are [cx, cy, w, h] ellipse bounds;
# houses are [cx, cy, kind]. Left/right pairs share approximate x positions around
# x=600 but deliberately use different shapes and building kinds (no mirror clones).
# Layout coords account for the default deploy camera window (x ~165..1035, y ~110..600).
const COMP_SKELETONS = [
	{ # Upper pair of groves in view, offset sizes; two corridor cover huts staggered up/down.
		"woods": [[248,214,142,96],[952,244,166,88],[232,430,120,84],[974,412,140,90]],
		"inner": [[600,198,80,62,0],[600,428,74,56,3]],
		"outer": [[226,664,96,66,4],[984,-38,96,64,1]],
	},
	{ # Mid-flank single groves on visible edges; two corridor buildings closer together.
		"woods": [[246,302,144,104],[954,328,166,94]],
		"inner": [[600,238,78,58,4],[596,350,72,54,0]],
		"outer": [[212,668,104,70,2],[1016,-40,88,62,3]],
	},
	{ # Two compact grove pairs and two cover huts near upper corridor.
		"woods": [[238,188,132,90],[966,212,152,96],[244,438,136,92],[956,424,118,86]],
		"inner": [[604,228,80,58,1],[598,414,76,60,5]],
		"outer": [[236,662,108,72,5],[1006,-36,92,62,4]],
	},
]

static func read_comp_table() -> Dictionary:
	if not FileAccess.file_exists(COMP_DATA_PATH):
		return {}
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(COMP_DATA_PATH))
	return parsed if parsed is Dictionary else {}

static func write_comp_table(table: Dictionary) -> bool:
	var file := FileAccess.open(COMP_DATA_PATH, FileAccess.WRITE)
	if file == null:
		return false
	file.store_string(JSON.stringify(table, "  "))
	file.close()
	return true

# JSON schema per base key ("1".."9"): woods = [[center_x, center_y, w, h]],
# walls = [[left_x, top_y, w, h]], houses = [kind 0..5], lots = [region atlas cell].
func _apply_competitive_layout(base: int) -> void:
	var entry = read_comp_table().get(str(base), null)
	if entry == null or not (entry is Dictionary):
		entry = default_comp_layout(base, 0)
	_assign_entry_arrays(entry, base)
	if map_index == 10:
		for i in WALLS.size():
			var wall: Rect2 = WALLS[i]
			var source := AUTUMN_CROWN_SIZE if i == 0 else AUTUMN_WALL_SIZE * Vector2(1, AUTUMN_WALL_ROWS)
			# Keep authored width and ground contact; depth follows the art.
			var depth := wall.size.x * source.y / source.x
			WALLS[i] = Rect2(wall.position.x, wall.end.y - depth, wall.size.x, depth)

# Builds the outer scenic layer from the untouched standard map (style 1..9).
static func _outer_scenery(base: int) -> Dictionary:
	base = clampi(base, 1, 9)
	if _outer_cache.has(base):
		return _outer_cache[base]
	var self_script = load("res://src/field_features.gd")
	var tmp = self_script.new(0)
	tmp._init_standard(base)
	var o_woods: Array = []
	for r: Rect2 in tmp.WOODS:
		if not COMP_CORE_CLEAR.intersects(r):
			o_woods.append(r)
	var o_walls: Array = []
	var o_houses: Array = []
	var o_lots: Array = []
	var region_lots: Array = REGION_LOTS_DEFAULT[posmod(base - 2, REGION_LOTS_DEFAULT.size())] if base >= 2 else []
	for i in tmp.WALLS.size():
		var wall: Rect2 = tmp.WALLS[i]
		if not COMP_CORE_CLEAR.intersects(wall):
			o_walls.append(wall)
			o_houses.append(int(tmp.houses[i]))
			if not region_lots.is_empty():
				o_lots.append(int(region_lots[i % region_lots.size()]))
	var data := {"woods": o_woods, "walls": o_walls, "houses": o_houses, "lots": o_lots}
	_outer_cache[base] = data
	return data

func _assign_entry_arrays(entry: Dictionary, style_base: int = 0) -> void:
	var base := style_base if style_base >= 1 else int(entry.get("style", base_index(map_index)))
	if base < 1 or base > 9:
		base = 1
	var next_woods: Array = []
	for item in entry.get("woods", []):
		if item.size() == 4:
			var c := Vector2(float(item[0]), float(item[1]))
			var sz := Vector2(float(item[2]), float(item[3]))
			next_woods.append(Rect2(c - sz * 0.5, sz))
	var next_walls: Array = []
	var next_houses: Array = []
	var next_lots: Array = []
	var pool: Array = REGION_LOT_POOL[posmod(base - 2, REGION_LOT_POOL.size())] if base >= 2 else [0, 1, 4, 2, 5]
	var entry_houses: Array = entry.get("houses", [])
	var entry_lots: Array = entry.get("lots", [])
	for item in entry.get("walls", []):
		var idx := next_walls.size()
		if item.size() != 4:
			continue
		next_walls.append(Rect2(float(item[0]), float(item[1]), float(item[2]), float(item[3])))
		next_houses.append(clampi(int(entry_houses[idx]) if idx < entry_houses.size() else 0, 0, 5))
		next_lots.append(clampi(int(entry_lots[idx]) if idx < entry_lots.size() else int(pool[idx % pool.size()]), 0, 23))
	_core_entry = {
		"style": base,
		"woods": entry.get("woods", []).duplicate(true),
		"walls": entry.get("walls", []).duplicate(true),
		"houses": entry_houses.duplicate(true),
		"lots": entry_lots.duplicate(true),
	}
	# Surround the sparse combat core with the standard map's outer groves and towns.
	var outer := _outer_scenery(base)
	for r in outer["woods"]:
		next_woods.append(r)
	for i in outer["walls"].size():
		next_walls.append(outer["walls"][i])
		next_houses.append(outer["houses"][i])
		next_lots.append(int(outer["lots"][i]) if i < outer["lots"].size() else int(pool[i % pool.size()]))
	WOODS = next_woods
	WALLS = next_walls
	houses = next_houses
	lots = next_lots

static func default_comp_layout(base: int, variant: int = 0) -> Dictionary:
	var skel: Dictionary = COMP_SKELETONS[posmod(base, COMP_SKELETONS.size())]
	var rng := RandomNumberGenerator.new()
	rng.seed = variant * 7919 + base * 104729 + 17
	var woods: Array = []
	for w in skel.woods:
		var jx := 0.0 if variant == 0 else rng.randf_range(-24.0, 24.0)
		var jy := 0.0 if variant == 0 else rng.randf_range(-22.0, 22.0)
		var sw := 1.0 if variant == 0 else rng.randf_range(0.86, 1.14)
		var sh := 1.0 if variant == 0 else rng.randf_range(0.86, 1.14)
		woods.append([roundf(float(w[0]) + jx), roundf(float(w[1]) + jy), roundf(float(w[2]) * sw), roundf(float(w[3]) * sh)])
	var walls: Array = []
	var houses: Array = []
	var pool: Array = REGION_LOT_POOL[posmod(base - 2, REGION_LOT_POOL.size())] if base >= 2 else [0, 1, 4, 2, 5]
	var lots: Array = []
	for h in skel.inner:
		_append_comp_house(h, false, 0 if variant == 0 else variant, rng, walls, houses, lots, pool)
	for h in skel.outer:
		_append_comp_house(h, true, 0 if variant == 0 else variant, rng, walls, houses, lots, pool)
	return {"woods": woods, "walls": walls, "houses": houses, "lots": lots}

static func _append_comp_house(h: Array, outer: bool, variant: int, rng: RandomNumberGenerator, walls: Array, houses: Array, lots: Array, pool: Array) -> void:
	var kind := clampi(int(h[4]), 0, 5)
	var jx := 0.0 if variant == 0 else rng.randf_range(-8.0, 8.0)
	var jy := 0.0 if variant == 0 else rng.randf_range(-10.0, 10.0)
	var w := roundf(float(h[2]))
	var ht := roundf(float(h[3]))
	var y0 := float(h[1]) + jy - ht * 0.5
	if outer:
		# Outer scenery sits strictly outside BOARD (y < 0 or y > 620) so it never adds battle obstacles.
		y0 = (632.0 if float(h[1]) > 310.0 else -10.0 - ht) + (0.0 if variant == 0 else jy)
	walls.append(_fit_comp_wall(float(h[0]) + jx - w * 0.5, y0, w, ht, walls, outer))
	houses.append(kind)
	lots.append(int(pool[lots.size() % pool.size()]))

static func _fit_comp_wall(x: float, y: float, w: float, h: float, existing: Array, outer := false, _level := 0) -> Array:
	if _level > 4:
		return [roundf(x), roundf(y), w, h]
	var zones := [Rect2(136, 54, 384, 512).grow(32.0), Rect2(680, 54, 384, 512).grow(32.0)]
	for pass_no in 20:
		if outer:
			if y < 310.0 and y + h > -4.0:
				y = -10.0 - h
			if y > 310.0 and y < 624.0:
				y = 624.0
		var rect := Rect2(x, y, w, h)
		var moved := false
		for z: Rect2 in zones:
			if not z.intersects(rect):
				continue
			if outer:
				y = (z.end.y + 12.0) if float(rect.get_center().y) > 310.0 else (z.position.y - h - 12.0)
				moved = true
				continue
			if rect.get_center().y > 560.0:
				y = maxf(y, z.end.y + 2.0)
			elif rect.get_center().y < 60.0:
				y = minf(y, z.position.y - h - 2.0)
			elif rect.get_center().x < z.get_center().x and z.position.x < 300.0:
				w = minf(w, 90.0)
				x = clampf(x, 4.0, 96.0 - w)
			elif rect.get_center().x > z.get_center().x and z.position.x > 600.0:
				w = minf(w, 90.0)
				x = clampf(x, 1104.0, 1196.0 - w)
			else:
				w = minf(w, 82.0)
				x = clampf(x, 558.0, 644.0 - w)
			moved = true
		if moved:
			continue
		for prev in existing:
			var pr := Rect2(float(prev[0]), float(prev[1]), float(prev[2]), float(prev[3])).grow(14.0)
			if pr.intersects(rect):
				if outer and pr.end.y < 40.0:
					x = roundf(pr.end.x + 16.0)
				else:
					y = pr.end.y + 1.0
				moved = true
		if not moved:
			if outer:
				if y < 310.0 and y + h > -4.0:
					y = -10.0 - h
				elif y > 310.0 and y < 624.0:
					y = 624.0
			break
	return [roundf(x), roundf(y), w, h]

func _groves(clusters: Array):
	# Center and full diameters of overlapping patches.
	for g in clusters:
		var size = Vector2(g[2],g[3])
		WOODS.append(Rect2(Vector2(g[0],g[1])-size/2,size))

func _lane(xy: Array):
	var points = []
	for i in range(0,xy.size(),2):
		points.append(Vector2(xy[i],xy[i+1]))
	lanes.append(points)

func _house(kind:int,x:int,y:int):
	var size = [Vector2(94,80),Vector2(129,92),Vector2(193,146),Vector2(116,84),Vector2(129,83),Vector2(159,111)][kind]
	WALLS.append(Rect2(Vector2(x,y)-size/2,size))
	houses.append(kind)

const SIGHT = 110.0
const REVEAL = 3
const WALL_CELL = 256.0
const STEER_MARGIN = 15.0
const BLOCK_MARGIN = 5.0
var _wall_snapshot: Array = []
var _wall_cells: Dictionary[Vector2i, Array] = {}

# Soldiers in the same cell share a short list, in the original wall order.
# Compare by value because custom maps can replace a wall in place.
func _nearby_walls(cell: Vector2i) -> Array:
	if WALLS != _wall_snapshot:
		_wall_snapshot = WALLS if WALLS.is_read_only() else WALLS.duplicate()
		_wall_cells.clear()
	if not _wall_cells.has(cell):
		var area := Rect2(Vector2(cell) * WALL_CELL, Vector2.ONE * WALL_CELL)
		var nearby: Array[Rect2] = []
		for wall: Rect2 in WALLS:
			if wall.grow(STEER_MARGIN).intersects(area, true):
				nearby.append(wall)
		_wall_cells[cell] = nearby
	return _wall_cells[cell]

func _wall_cell(p: Vector2) -> Vector2i:
	return Vector2i((p / WALL_CELL).floor())

func forest(p: Vector2) -> bool:
	var local := p - origin_offset
	for r: Rect2 in WOODS:
		if r.has_point(local) and ((local-r.get_center())/r.size).length_squared() <= 0.25: return true
	return false

# The visibility guide and minimap use the same footprint as the map's forest
# implementation. Standard terrain retains the authored ellipse.
func forest_outline(index: int, segments := 64) -> PackedVector2Array:
	var rect: Rect2 = WOODS[index]
	var contour := PackedVector2Array()
	for i in segments:
		contour.append(rect.get_center() + Vector2.from_angle(i * TAU / segments) * rect.size * 0.5)
	return contour

func blocked(p: Vector2) -> bool:
	var local := p - origin_offset
	for r: Rect2 in _nearby_walls(_wall_cell(local)):
		if r.grow(BLOCK_MARGIN).has_point(local): return true
	return false

# World-space footprint used by the move destination check and its visual guide.
func blocked_area(wall: Rect2) -> Rect2:
	return Rect2(wall.position + origin_offset, wall.size).grow(BLOCK_MARGIN)

# Earliest intersection of a world-space segment with natural houses/walls.
# Pure geometry; used to stop direct-fire projectiles without touching movement.
func wall_hit(a: Vector2, b: Vector2) -> Dictionary:
	var la: Vector2 = a - origin_offset
	var lb: Vector2 = b - origin_offset
	var span: float = la.distance_squared_to(lb)
	var best_t := 1.0
	var found := false
	var best_local := lb
	if span > 0.0001:
		var bounds_rect := Rect2(la.min(lb), (lb - la).abs()).grow(4.0)
		for wall: Rect2 in WALLS:
			if not bounds_rect.intersects(wall):
				continue
			var hit = _hit(wall, la, lb)
			if hit == null:
				continue
			var t: float = (hit - la).dot(lb - la) / span
			if t >= 0.0 and t < best_t:
				best_t = t
				best_local = hit
				found = true
	return {"hit": found, "point": best_local + origin_offset, "dist": la.distance_to(best_local)}

func steer(p: Vector2,dest: Vector2,goal: Vector2) -> Vector2:
	return _steer_local(p - origin_offset, dest - origin_offset, goal - origin_offset) + origin_offset

func _steer_local(p: Vector2,dest: Vector2,goal: Vector2) -> Vector2:
	for r: Rect2 in _nearby_walls(_wall_cell(p)):
		if not r.grow(STEER_MARGIN).has_point(p): continue
		var heading = p.direction_to(dest)
		if _hit(r.grow(6),p,p+heading*12)==null: continue
		var pad = r.grow(4)
		var delta = p-pad.get_center()
		var side = delta/pad.size
		if absf(side.x)>absf(side.y):
			return p+Vector2(signf(delta.x)*0.3,1 if goal.y>pad.get_center().y else -1)
		return p+Vector2(1 if goal.x>pad.get_center().x else -1,signf(delta.y)*0.3)
	return dest

func constrain(p: Vector2) -> Vector2:
	return _constrain_local(p - origin_offset) + origin_offset

func _constrain_local(p: Vector2) -> Vector2:
	for r: Rect2 in _nearby_walls(_wall_cell(p)):
		var box = r.grow(4)
		if not box.has_point(p): continue
		var a = p-box.position
		var b = box.end-p
		var gap = minf(minf(a.x,a.y),minf(b.x,b.y))
		if gap == a.x: p.x = box.position.x-0.1
		elif gap == b.x: p.x = box.end.x+0.1
		elif gap == a.y: p.y = box.position.y-0.1
		else: p.y = box.end.y+0.1
		break
	return p

func _hit(box: Rect2,a: Vector2,b: Vector2):
	var lo = 0.0
	var hi = 1.0
	for axis in 2:
		var d = b[axis]-a[axis]
		if absf(d)<0.0001:
			if a[axis]<box.position[axis] or a[axis]>box.end[axis]: return null
			continue
		var u = (box.position[axis]-a[axis])/d
		var v = (box.end[axis]-a[axis])/d
		lo = maxf(lo,minf(u,v))
		hi = minf(hi,maxf(u,v))
		if lo>hi: return null
	return a.lerp(b,lo)

# Pick the shortest visible corner chain around the nearest obstruction.
func bend(a: Vector2,b: Vector2,margin: float) -> Vector2:
	return _bend_local(a - origin_offset, b - origin_offset, margin) + origin_offset

func _bend_local(a: Vector2,b: Vector2,margin: float) -> Vector2:
	var best = INF
	var box = Rect2()
	var candidates := WALLS
	if margin <= STEER_MARGIN and _wall_cell(a) == _wall_cell(b):
		candidates = _nearby_walls(_wall_cell(a))
	var low := a.min(b)
	var high := a.max(b)
	for r: Rect2 in candidates:
		var pad = r.grow(margin)
		if pad.has_point(a) or pad.has_point(b): pad = r.grow(5)
		# Keep edge contacts: _hit treats both ends as inclusive.
		if high.x < pad.position.x or low.x > pad.end.x or high.y < pad.position.y or low.y > pad.end.y:
			continue
		var hit = _hit(pad,a,b)
		if hit == null or pad.has_point(a) or pad.has_point(b): continue
		var distance = a.distance_squared_to(hit)
		if distance < best:
			box = pad
			best = distance
	if best == INF: return b
	var outer = box.grow(5)
	var corners = [outer.position,Vector2(outer.end.x,outer.position.y),outer.end,Vector2(outer.position.x,outer.end.y)]
	var goal = b
	best = INF
	for p in corners:
		if a.distance_to(p)<1 or _hit(box,a,p)!=null: continue
		for q in corners:
			if _hit(box,p,q)!=null or _hit(box,q,b)!=null: continue
			var length = a.distance_to(p)+p.distance_to(q)+q.distance_to(b)
			if length < best:
				goal = p
				best = length
	return goal

func refresh(sim):
	var any_concealed := false
	for k in sim.team_count:
		var c = sim.army[k]
		c.concealed = c.alive>0 and c.routed<0 and forest(c.center) and sim.tick>=c.reveal_until
		if not c.concealed: continue
		for j in range(sim.split if k<sim.split else 0,sim.team_count if k<sim.split else sim.split):
			var enemy = sim.army[j]
			if enemy.routed>=0: continue
			if c.center.distance_to(enemy.center)<=SIGHT+c.extent+enemy.extent:
				c.concealed = false
				break
		if c.concealed: any_concealed = true
	if not any_concealed: return
	for c in sim.army:
		if c.focus>=0 and sim.army[c.focus].concealed: c.focus = -1
		for i in range(c.orders.size()-1,-1,-1):
			var j = c.orders[i].target
			if j>=0 and sim.army[j].concealed: c.orders.remove_at(i)
		for m in c.men:
			if m.aim>=0 and sim.army[sim.men[m.aim].unit].concealed: m.aim = -1
