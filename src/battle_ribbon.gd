extends RefCounted

const AT = preload("res://src/ui_a_theme.gd")

const WIDTH := 74
const COLUMN_GAP := 8.0
const ROW_GAP := 4.0
const TOOL_GROUPS := [["toggle_flags", "mini_map", "toggle_marks"], ["battle_stats", "policies", "book"]]
const LABELS := {"settings": "设置", "menu": "菜单", "book": "图鉴", "policies": "国策", "battle_stats": "统计", "toggle_flags": "军旗", "toggle_marks": "标记", "mini_map": "地图", "tools_fold": "折叠", "tools_unfold": "展开"}
# Four tones of antiqued brass with red sealing wax.
const COLOURS := {"s": "764729", "b": "b88143", "g": "dfb46b", "h": "fff0b9", "r": "b23b23", "p": "ff9976"}
const GOLD_TONES := {"h": "fff3a1", "g": "ffc432", "b": "cc731d", "s": "773a13"}
const CHEVRON_GOLD := {"w":"fffbd0", "h":"ffe888", "g":"ffc044", "b":"d78223", "s":"783812"}
const CHEVRON_GREY := {"w":"e2e1d9", "h":"c3c2bc", "g":"a1a19f", "b":"757575", "s":"393735"}
const MOTIFS := {
	"battle_stats": [
		"...........sss.",
		"...........hgb.",
		"...........ggb.",
		"......sss..ggb.",
		"......hgb..ggb.",
		"......ggb..ggb.",
		".sss..ggb..ggb.",
		".hgb..ggb..ggb.",
		".ggb..ggb..ggb.",
		".ggb..ggb..ggb.",
		".ggb..ggb..ggb.",
		".sss..sss..sss.",
		"sssssssssssssss",
		"hgggggggggggggb",
		"sssssssssssssss"],
	"gold": [
		"...............",
		".......shhhhs..",
		"......hggggggh.",
		"......ghhhhggb.",
		"......bhgggbbs.",
		"..shhhhsbbbbbs.",
		".hgggggghhgggb.",
		".ghhhhggbggbbs.",
		".bhgggbbsshhhs.",
		".sbbbbbshgggggh",
		".ghhhggbghhhggb",
		".bhgggbbbhggbbs",
		".sbbbbbbsbbbbs.",
		"..ssssss.......",
		"..............."],
	"upgrade": [
		"...............",
		".......w.......",
		"......whh......",
		".....whhgh.....",
		"....whhgggh....",
		"...whhgggbgh...",
		"..whhgggbbbgh..",
		".whhggbsbbbbgh.",
		"whhggbs.sbbbbgh",
		"hgggbs.w.sbbbgb",
		"gbbbs.whg.sbbbs",
		"ssss..hgb..ssss",
		".......b.......",
		".......s.......",
		"..............."],
	"ranks": [
		".......h.......",
		"......hgg......",
		"..hhhhhhhhhhh..",
		"hgghgggggggbggh",
		"gb.hghgggggb.bg",
		".bgghhggggbbgb.",
		"..sbggggggbbs..",
		"....bgggggb....",
		".....sbgbs.....",
		"......bgb......",
		"......hgb......",
		".....hgggb.....",
		"...hhhhhhggb...",
		"...gbbgggbbb...",
		"...sssssssss..."],
	"history": [
		".....ghhhg.....",
		"..h.hggggggb...",
		".ghggb....ggb..",
		".hggb......ggb.",
		".ggggg......gb.",
		".bbbbb.h....ggb",
		".......hhg..ggb",
		".......hggg.ggb",
		".......hgg..ggb",
		"..hg...b....gb.",
		"..hgg......ggb.",
		"...hgg....ggb..",
		"....hggggggb...",
		".....bbbbbs....",
		"..............."],
	"home_privacy": [
		".......h.......",
		"....ghhhhhg....",
		".ghhggggggghhg.",
		".hgbsssssssbgbs",
		".hgbs.hhh.sbgbs",
		".hgbs.h.g.sbgbs",
		".hgbshhhhhssgbs",
		".ggbsggsggssgbs",
		"..ggsggsggsgbs.",
		"..hgsbbbbbsbbs.",
		"...ggbssssgbs..",
		"....ggbbbgbs...",
		".....hgggbs....",
		"......ggbs.....",
		".......bs......"],
	"menu": [
		"......ggg......",
		"..g...ghb...g..",
		".ghggggggggggb.",
		"..ggghhhhhggb..",
		"..gghggggbggb..",
		"..ghgb...sbgb..",
		"ggghb.....bgggg",
		"ghghb.....ggggb",
		"bbbgb.....bgbbb",
		"..bgbs...bggb..",
		"..bggbbbbghgb..",
		"..bbggggggggb..",
		".ggbbbbbbbbggb.",
		"..b...bgb...b..",
		"......bbb......"],
	"back": [
		"...............",
		"...............",
		".......h.......",
		"......hg.......",
		".....hgg.......",
		"....hggggggbb..",
		"...gggggggggb..",
		"..ggggggggggb..",
		"...gggggggggb..",
		"....gggggggbb..",
		".....ggb.......",
		"......gb.......",
		".......b.......",
		"...............",
		"..............."],
	"book": [
		"...............",
		"..hhhg...ghhh..",
		".hggggh.hhgggh.",
		"bghhhggggghhhgb",
		"bggbbbgsggbbbgb",
		"bghhhhgsghhhhgb",
		"bggbbggsgggbbgb",
		"bghhhhgsghhhhgb",
		"bggbbbgsghgbbgb",
		"bggggggsggggggb",
		"bhhhhggsgghhhhb",
		"bs...bgggb...sb",
		"bbbbbbssbbbbbbb",
		"......bbb......",
		"..............."],
	"policies": [
		"..ghhhhhhhhhhg.",
		".hgghggggggggbh",
		".bbghgbbbbbbbbb",
		"...ghgggggggb..",
		"...ggbbbbbggb..",
		"...ghgggggggb..",
		"...ggbbbggggb..",
		"...ghgggggrrr..",
		"...ggggggrprrr.",
		".ghhhhhggrrgrr.",
		"hgghgggggrrrrr.",
		"gbbgbbbbbbrbr..",
		".bbbbbbbbrr.rr.",
		".........r...r.",
		"..............."],
	"toggle_flags": [
		"..h.......h....",
		".ghg.....ghg...",
		"..bggg....b....",
		"..bhhhggg.b....",
		"..bggghhg.bgggg",
		"..bggggg..bhhg.",
		"..bhhgggg.bgg..",
		"..b..bbgg.bggg.",
		"..b.......b..bg",
		"..b.......b....",
		"..b.......b....",
		"..g.......g....",
		"..g.......g....",
		"..b.......b....",
		"..............."],
	"mini_map": [
		"...............",
		"....gh....g....",
		"..ghhgbb..hgg..",
		"ghhggbggbbhgghg",
		"gggggbggggbgrgg",
		"gbbbgbggggbrrrg",
		"ggbggbggbgbgrgg",
		"gggggbgbggbbggg",
		"ggggbbggggbgggg",
		"ggrggbggggbbbgg",
		"grrrgbggggbggbg",
		"ggrghbggggbhggg",
		"ggghh.ggggb.ggg",
		"gh.....bggb...g",
		"..............."],
	"tools_fold": [
		"...............",
		"...............",
		".......hg....hg",
		"......hg....hg.",
		".....hg....hg..",
		"....hg....hg...",
		"...gg....gg....",
		"..bg....bg.....",
		"...bb....bb....",
		"....bb....bb...",
		".....bb....bb..",
		"......bb....bb.",
		".......bb....bb",
		"...............",
		"..............."],
	"tools_unfold": [
		"...............",
		"...............",
		"gh....gh.......",
		".gh....gh......",
		"..gh....gh.....",
		"...gh....gh....",
		"....gg....gg...",
		".....gb....gb..",
		"....bb....bb...",
		"...bb....bb....",
		"..bb....bb.....",
		".bb....bb......",
		"bb....bb.......",
		"...............",
		"..............."]
}

var _icons := {}
var _hover := ""
var _mark_glyphs := preload("res://src/command_glyphs.gd").new()

func tool_grid(keys: Array, edge: float, bottom: float, height: float) -> Dictionary:
	var boxes := {}
	var top := bottom - 3 * height - 2 * ROW_GAP
	for column in TOOL_GROUPS.size():
		var x := edge - WIDTH - (1 - column) * (WIDTH + COLUMN_GAP)
		var shown: Array = TOOL_GROUPS[column].filter(func(key): return key in keys)
		for index in shown.size():
			# Display-toggle anchors stay fixed from deployment to battle.
			var row: int = 3 - shown.size() + index if column == 1 else TOOL_GROUPS[column].find(shown[index])
			boxes[shown[index]] = Rect2(x, top + row * (height + ROW_GAP), WIDTH, height)
	return boxes

func reset() -> void:
	_hover = ""

func available(g) -> bool:
	return (g.game.phase == "battle" or g.renderer.deployment_tools(g)) and g.dialog == "" and not g.settings_open and not g.tutorial.uses_overlay() and not (g.tutorial.lesson and g.tutorial.lesson.coach_step != "") and not (g.duel and g.online_panel.blocks(g))

func hover(g, local: Vector2) -> void:
	var key: String = g._button_at(local) if available(g) and g.touches.is_empty() else ""
	if key not in LABELS: key = ""
	if key == _hover: return
	_hover = key
	g.queue_redraw()

func _icon(key: String, lit: bool) -> Texture2D:
	var cache_key := key + ("_lit" if lit else "")
	if _icons.has(cache_key): return _icons[cache_key]
	var art := Image.create(15, 15, false, Image.FORMAT_RGBA8)
	var tones := GOLD_TONES if key == "gold" else COLOURS
	if key == "upgrade": tones = CHEVRON_GOLD if lit else CHEVRON_GREY
	for y in 15:
		var line: String = MOTIFS[key][y]
		for x in line.length():
			var code := line[x]
			if code == ".": continue
			var colour := Color(tones[code])
			if key != "upgrade" and key != "gold":
				colour = colour.lerp(Color("ffcd38"), 0.38).lightened(0.2) if lit else colour.darkened(0.12)
			art.set_pixel(x, y, colour)
	_icons[cache_key] = ImageTexture.create_from_image(art)
	return _icons[cache_key]

func draw_icon(g, key: String, center: Vector2, lit := false, extent := 23.0, tint := Color.WHITE) -> void:
	if AT.mist(g) and "glyphs" in g.renderer and g.renderer.glyphs.has_symbol(key):
		g.renderer.glyphs.draw(g,key,center,extent,tint)
		return
	var icon := _icon(key, lit)
	var side: float = roundf(extent * g.scale.x) / g.scale.x
	var start: Vector2 = ((center - Vector2.ONE * side / 2) * g.scale).round() / g.scale
	g.draw_texture_rect(icon, Rect2(start + Vector2(1, 1.5), Vector2.ONE * side), false, Color("100800"))
	g.draw_texture_rect(icon, Rect2(start, Vector2.ONE * side), false, tint)

func item_width(g, label: String, size := 14) -> float:
	var px := maxi(1, roundi(size * g.scale.x))
	var text_w: float = g.font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x / g.scale.x
	return 32.0 + text_w + 8.0

func draw_mark_icon(g, center: Vector2, checked: bool) -> void:
	_mark_glyphs.draw(g, "toggle_marks_on" if checked else "toggle_marks", center, 18)

func draw_item(g, key: String, label: String, lit := false, icon_key := "") -> void:
	var box: Rect2 = g.buttons[key]
	var down: bool = g.pressed_key == key and not g.moved
	var active: bool = lit or down or key == _hover
	var unavailable: bool = g.renderer.deployment_tools(g) and ((key == "battle_stats" and not g.flow.has_previous_stats(g)) or (key == "policies" and not g.policies.can_view(g)))
	if AT.mist(g):
		if active: AT.Art.ember(g, box.grow(-2))
	else:
		AT.button(g, box, active, false, down)
	if down: g.draw_rect(box.grow(-2), Color("ffda89", 0.1))
	var center := Vector2(box.position.x + 16, box.get_center().y + (2 if down else 0))
	var glyph := icon_key if not icon_key.is_empty() else ("menu" if key == "settings" else key)
	if key == "toggle_marks":
		draw_mark_icon(g, center, lit)
	elif AT.mist(g) and key in LABELS:
		draw_icon(g, key, center, active, 18, Color("c5b8a6cf") if unavailable else Color.WHITE)
	else:
		draw_icon(g, glyph, center, active, 23, Color("c5b8a6cf") if unavailable else Color.WHITE)
	var ink := AT.IVORY if active else Color("c5b8a6") if unavailable else Color("d9c7a6")
	g.renderer.inscription(g, box.position.x + 32, roundf(box.get_center().y + 14 * 0.34) + (2 if down else 0), maxf(0.0, box.size.x - 35), label, 14, ink, HORIZONTAL_ALIGNMENT_LEFT)

func draw(g, keys: Array, active: Array, grouped := false) -> void:
	if AT.mist(g) and not keys.is_empty() and not grouped:
		var frame: Rect2 = g.buttons[keys[0]]
		for key in keys: frame = frame.merge(g.buttons[key])
		AT.Art.veil(g, frame, 0.81)
		for i in range(1, keys.size()):
			var cell: Rect2 = g.buttons[keys[i]]
			AT.Art.rule(g, cell.position.x+4, cell.position.y-1, cell.size.x-8)
	for key in keys:
		draw_item(g, key, LABELS[key], key in active)
