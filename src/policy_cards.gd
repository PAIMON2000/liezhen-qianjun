extends RefCounted

const UI = preload("res://src/pixel_ui.gd")
const Pixels = preload("res://src/pixel_units.gd")
const Art = preload("res://src/policy_art.gd")
const Actors = preload("res://src/policy_actors.gd")
const Sites = preload("res://src/policy_sites.gd")
const Book = preload("res://src/policy_book.gd")
const AT = preload("res://src/ui_a_theme.gd")
const LABELS = ["奇观", "经济", "战术"]
const ACCENTS = [UI.AQUA, UI.GOLD, Color("85caff")]
const DRAG_DISTANCE = 7.0
const CARD_LIFT = 8
const CARD_TOP = UI.CORNER_SIZE.y + CARD_LIFT + 2

var selected := -1
var _held := -1
var _dragging := false
var _confirming := false
var _origin := Vector2.ZERO
var _pointer := Vector2.ZERO
var _dealt := false
var _progress := 1.0
var _deal: Tween
var preview := Pixels.Frames.Preview.new()
var _ground_bounds := {}
var _actor_bounds := {}
var _shadow_texture: Texture2D

func reset() -> void:
	cancel()
	selected = -1
	_dealt = false
	if _deal and _deal.is_valid():
		_deal.kill()
	_progress = 1.0
	preview = Pixels.Frames.Preview.new()

func cancel() -> void:
	_held = -1
	_confirming = false
	_dragging = false

func _width(g) -> float:
	return floorf(UI.content_bounds(g.w).size.x)

func _height(g) -> float:
	return minf(g.h, 432)

func rect(g, slot: int) -> Rect2:
	var span = _width(g)
	var width = floorf((span - 24) / 3)
	var height = _height(g) - CARD_TOP - 65
	var center = g.w / 2.0 + (slot - 1) * (width + 12)
	var y = (g.h - _height(g)) / 2.0 + CARD_TOP - (5 if slot == 1 else 0)
	return Rect2(roundf(center - width / 2), roundf(y), width, height)

func confirm_rect(g) -> Rect2:
	return Rect2(roundf(g.w / 2 - 105), floorf((g.h + _height(g)) / 2) - 54, 210, 46)

func _card_at(g, pos: Vector2) -> int:
	for i in 3:
		# Keep the original lower edge active while the face is raised.
		var extra = CARD_LIFT + 1 if i == selected or i == _held else 0
		if rect(g, i).grow_individual(0, extra, 0, 0).has_point(pos):
			return i
	return -1

func press(g, pos: Vector2) -> void:
	cancel()
	_origin = pos
	_pointer = pos
	_held = _card_at(g, pos)
	_confirming = selected >= 0 and confirm_rect(g).has_point(pos)
	g.queue_redraw()

func motion(g, pos: Vector2) -> void:
	if _held < 0 and not _confirming:
		return
	_pointer = pos
	if _held >= 0 and pos.distance_to(_origin) >= DRAG_DISTANCE:
		_dragging = true
	g.queue_redraw()

func release(g, pos: Vector2) -> int:
	var result = -1
	var in_target = confirm_rect(g).has_point(pos)
	if _confirming and in_target:
		result = selected
	elif _held >= 0:
		if _dragging and in_target:
			result = _held
		elif not _dragging and _card_at(g, pos) == _held:
			selected = _held
			preview.replay()
			g.sound.play_effect("click")
	cancel()
	g.queue_redraw()
	return result

func _animate(value: float, g) -> void:
	_progress = value
	g.queue_redraw()

func draw(g) -> void:
	if not _dealt:
		_dealt = true
		if g.is_inside_tree():
			_deal = g.create_tween()
			_deal.tween_method(_animate.bind(g), 0.0, 1.0, 0.25)
			_progress = 0.0
	var me: int = g._my_side()
	var nation: int = g.game.factions[me]
	var id: String = g.game.cfg.factions[nation].id
	var quick = int(g.game.cfg.rounds) == 7
	var width = _width(g)
	var x = (g.w - width) / 2.0
	var top = (g.h - _height(g)) / 2.0
	var cx = g.w / 2.0
	g.renderer.page_ground(g)
	g.draw_rect(Rect2(0, 0, g.w, g.h), Color(3/255.0, 11/255.0, 18/255.0, 0.72))
	AT.header(g, "选择国策 · 本局锁定", "menu", "菜单")
	var ox: float = (g.w - 640.0) * 0.5
	var faction_name: String = Pixels.NAMES[nation]
	var name_w := AT.measure(g, faction_name, 13)
	AT.right_text(g, 486 + ox, 27, faction_name, 13, g.pixels.inks[me])
	AT.banner(g, nation, 486 + ox - name_w - 16, 8, 22)
	AT.right_text(g, 486 + ox, 44, "第 %d 回合" % g.game.round_no, 11, AT.MUTED)
	for slot in 3:
		var chosen = slot == selected
		var raised = slot == _held or (chosen and _held < 0)
		var box = rect(g, slot)
		# A short stagger unfolds the hand. Text keeps the game's pixel-aligned
		# drawing transform at all times, including on narrow landscape screens.
		var t = 1.0 - smoothstep(0.1 * slot, 0.8 + 0.1 * slot, _progress)
		box.position += Vector2(roundf((1 - slot) * 19 * t), roundf(t * 10) - (CARD_LIFT if raised else 0))
		_face(g, box, id, slot, quick, chosen, raised)
		if _dragging and _held == slot:
			g.draw_rect(box.grow(-3), Color("0a102685"))
	var target = confirm_rect(g)
	var ready = _held if _dragging else selected
	var down = (_dragging or _confirming) and target.has_point(_pointer)
	var prompt = "选牌后确认"
	if ready >= 0:
		prompt = ("松手确认" if _dragging else "确认") + " · " + Book.title_for(id, ready)
	AT.Art.surface(g, UI.skin(g), target, "action", down, ready >= 0)
	var prompt_size := 15
	while prompt_size > 10 and AT.measure(g, prompt, prompt_size) > target.size.x - 14.0:
		prompt_size -= 1
	AT.tc(g, target.get_center().x, target.get_center().y + prompt_size * 0.34, prompt, prompt_size, AT.primary_ink(g) if ready >= 0 else AT.MUTED)
	var hint_w = target.position.x - x - 8
	AT.tl(g, x, target.get_center().y + 4, "三选一，确认生效" if ready < 0 else "未确认可改选", 11, Color("a99a83"), hint_w)
	var tip := "也可拖至确认区"
	if ready == 0 and g.game.Economy.SITES.has(id):
		tip = "确认后需布置 %d 处" % g.game.Economy.SITES[id][0]
	elif ready == g.game.Economy.ECONOMY:
		var example := _recruit_example(g, me)
		if example != "": tip = example
	AT.tl(g, target.end.x + 8, target.get_center().y + 4, tip, 11, AT.IVORY, hint_w)
	if _dragging:
		_drag_preview(g, id, down)


func _recruit_example(g, side: int) -> String:
	var locked := ""
	for kind in g.game.recruits(side):
		var before: int = g.game.price(side, kind)
		var after: int = g.game.Economy.price(g.game, side, kind, g.game.Economy.ECONOMY)
		if after >= before: continue
		var example := "%s %d→%d金" % [g.game.unit(kind).name, before, after]
		if g.game.unlocked(side, kind): return example
		if locked.is_empty(): locked = "解锁后 " + example
	return locked

func _face(g, box: Rect2, id: String, slot: int, quick: bool, chosen: bool, raised: bool) -> void:
	var accent = ACCENTS[slot]
	var x = box.position.x
	var y = box.position.y
	var width = box.size.x
	var cx = box.get_center().x
	var rim: Color = AT.CARD_BORDER if chosen else (Color(accent, 0.58) if raised else AT.BUTTON_BORDER)
	var fill := Color(8/255.0, 24/255.0, 38/255.0, 0.95 if raised else 0.86)
	AT.chamfer(g, box, 8.0, fill, rim, AT.BUTTON_HIGHLIGHT)
	if raised:
		g.draw_line(Vector2(cx - 18, y + 1.5), Vector2(cx + 18, y + 1.5), Color(240/255.0, 210/255.0, 150/255.0, 0.62), 1.0)
	AT.tc(g, cx, y + 24, LABELS[slot], 13, accent)
	var scene = Rect2(x + 9, y + 33, width - 18, box.size.y - 131)
	_vignette(g, scene, id, slot)
	if chosen:
		var tag = Rect2(scene.end.x - 23, scene.position.y, 23, 23)
		g.draw_rect(tag, AT.ICON_GOLD)
		UI.icon(g, "check", tag.get_center(), UI.INK, 1.5)
	AT.tc(g, cx, box.end.y - 73, Book.title_for(id, slot), 20, AT.TITLE if chosen else AT.IVORY, true)
	AT.ornament(g, cx, box.end.y - 64, width * 0.35, Color(accent, 0.62))
	var lines = Book.lines(id, slot, quick)
	for i in lines.size():
		var baseline = box.end.y - 29 + 18 * (i - (lines.size() - 1) * 0.5)
		g._text(x + 9, baseline, width - 18, lines[i], 13, AT.IVORY)

func _contact_shadow(g, foot: Vector2, half_width: float, opacity := 1.0) -> void:
	# Translucent radial falloff leaves the texture of the ground visible.
	if _shadow_texture == null:
		var image := Image.create(32, 16, false, Image.FORMAT_RGBA8)
		for y in 16:
			for x in 32:
				var delta := (Vector2(x + 0.5, y + 0.5) - Vector2(16, 8)) / Vector2(16, 8)
				var weight := maxf(0.0, 1.0 - delta.length_squared())
				image.set_pixel(x, y, Color(0.15, 0.13, 0.16, 0.38 * weight * weight))
		_shadow_texture = ImageTexture.create_from_image(image)
	var height := clampf(half_width * 0.42, 3.0, 8.0)
	var size := Vector2(half_width * 2.0, height)
	g.draw_texture_rect(_shadow_texture, Rect2(foot + Vector2(0, 0.5) - size * 0.5, size), false, Color(1, 1, 1, opacity))

func _center_picture(g, texture: Texture2D, center: Vector2, tile: float, shadow_ratio := 0.0, reference: Texture2D = null) -> void:
	var stable := reference if reference != null else texture
	var key := stable.get_instance_id()
	if not _ground_bounds.has(key):
		_ground_bounds[key] = Rect2(stable.get_image().get_used_rect())
	var bounds: Rect2 = _ground_bounds[key]
	if not bounds.has_area():
		return
	var scale := tile / maxf(bounds.size.x, bounds.size.y)
	var size := bounds.size * scale
	var origin := (center - bounds.get_center() * scale).round()
	if shadow_ratio > 0.0:
		_contact_shadow(g, Vector2(center.x, center.y + size.y * 0.5), size.x * shadow_ratio)
	# Use the idle pose for centering and scale so animated flags cannot jump.
	g.draw_texture_rect(texture, Rect2(origin, Vector2(texture.get_size()) * scale), false)

func _vignette(g, scene: Rect2, id: String, slot: int) -> void:
	# Preview approved terrain at the same camera angle as the actors.
	var landscape = g.get("landscape")
	var background: Texture2D = null
	if landscape != null:
		background = landscape.oak_trial.policy_backdrop(Pixels.NAMES[g.game.factions[g._my_side()]])
	UI.cover(g, background if background != null else g.room.meadow, scene)
	# Every primary illustration occupies the same centered showcase square.
	var tile := minf(56, minf(scene.size.y * 0.66, scene.size.x * 0.52))
	var center := scene.get_center()
	var grounded := (slot == 0 and (id in Actors.SPECIAL or id in Sites.KEYS or id in ["zhendan", "fusang", "sultanate", "khanate", "coast"])) or (slot == 1 and id in ["victoria", "khanate", "sultanate", "north_sea", "coast"])
	var me: int = g._my_side()
	var nation: int = g.game.factions[me]
	if slot == 0 and id in Actors.SPECIAL:
		var special: String = Actors.SPECIAL[id]
		if not _actor_bounds.has(special):
			_actor_bounds[special] = Rect2(Actors.frame_image(special, Actors.IDLE, false).get_used_rect())
		var bounds: Rect2 = _actor_bounds[special]
		var actor_extent := tile * 32.0 / maxf(bounds.size.x, bounds.size.y)
		if id == "peacock":
			actor_extent *= 1.08
		var anchor := center - (bounds.get_center() - Vector2(32, 32)) * actor_extent / 32.0
		var foot_y := 46 if id == "gaul" else 55
		var foot_x := 37 if id == "gaul" else 29
		var foot := anchor + (Vector2(foot_x, foot_y) - Vector2(32, 32)) * actor_extent / 32.0
		_contact_shadow(g, foot, actor_extent * (0.44 if id == "peacock" else 0.20))
		Actors.draw(g, special, anchor, actor_extent, false, false, Color.WHITE, preview.pose())
	elif slot == 0 and id in ["fusang", "sultanate"]:
		var decoy := id == "sultanate"
		var kind: int = Pixels.LINEUPS[nation][1]
		var pose := preview.pose()
		if decoy and pose >= Pixels.Frames.READY and pose < Pixels.Frames.IDLE:
			pose -= Pixels.Frames.READY
		for index in ([-1, 1, 0] if decoy else [-1, 1]):
			var extent: float = tile * (0.41 if decoy else 0.48)
			var foot := Vector2(center.x + index * tile * 0.34, center.y + extent * 0.45)
			var tint := Actors.tint_for("mirage" if decoy else ("shadow" if index == 1 else ""))
			if not decoy and index == -1:
				_contact_shadow(g, foot, extent * 0.35)
			g.pixels.paint(g, foot - Pixels.foot_offset(kind, extent), kind, me, extent, false, tint, pose)
	elif slot == 0 and id == "byzantium":
		var wings: int = [0, 1, 2, 1][preview.tick / 2 % 4]
		_center_picture(g, Art.texture(id, slot, false, wings), center, tile, 0.0, Art.texture(id, slot))
	elif slot == 0 and id in Sites.KEYS:
		_center_picture(g, Sites._texture(id, false, preview.tick * 2), center, tile, 0.16 if id == "north_sea" else 0.36, Sites._texture(id, false, 0))
	elif grounded:
		var water := id == "coast" or (id == "north_sea" and slot == 1)
		_center_picture(g, Art.texture(id, slot), center, tile, 0.0 if water else 0.33)
	else:
		_center_picture(g, Art.texture(id, slot), center, tile)
	var span = minf(scene.size.x * 0.16, tile * 0.53)
	for i in 2:
		var unit = Pixels.LINEUPS[nation][i + 2 if slot == 2 else i]
		if id == "khanate":
			unit = 59 if slot == 2 else [58, 60][i]
		var center_x = center.x + (1 if i else -1) * (scene.size.x * 0.5 - span - 2)
		var foot = Vector2(center_x, scene.end.y - 6)
		var scale = span
		_contact_shadow(g, foot, scale * (0.50 if unit in Pixels.Frames.Mounted.MOUNTS else 0.26))
		g.pixels.paint(g, foot - Pixels.foot_offset(unit, scale), unit, me, scale, i == 1,
			Color.WHITE, preview.pose(slot * 2 + i))
	g.draw_rect(scene, UI.INK, false, 1)

func _drag_preview(g, id: String, down: bool) -> void:
	var area = Vector2(94, 94)
	var at = _pointer - Vector2(47, 106)
	at = at.clamp(Vector2(4, 4), Vector2(g.w, g.h) - area - Vector2(4, 4))
	var box = Rect2(at.round(), area)
	AT.chamfer(g, box, 6.0, Color(5/255.0, 15/255.0, 25/255.0, 0.96), AT.CARD_BORDER if down else Color(ACCENTS[_held], 0.65), AT.BUTTON_HIGHLIGHT)
	Art.draw(g, id, _held, Rect2(box.position + Vector2(15, 3), Vector2(64, 64)))
	g._text(box.position.x + 3, box.end.y - 9, box.size.x - 6, Book.title_for(id, _held), 13, AT.IVORY)
