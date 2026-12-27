extends "res://src/campaign_renderer.gd"
# Shared command deck. Guided lessons use the same HUD with restricted input.
const CAP := 8
const PITCH := 46
const CONTROL_WIDTH := 148
const ROW_STEP := 58
const TOOL_WIDTH := 74
var spread_rows: Array[Rect2] = []
var open_id := -1
var glyphs := preload("res://src/command_glyphs.gd").new()

func replay_deck(g) -> bool:
	return AT.mist(g) and g.flow.replaying and g.game.phase == "battle"

func active(g) -> bool:
	return AT.mist(g) and not g.flow.replaying and (not g.tutorial.lesson or g.tutorial.uses_battle_hud()) and g.game.phase in ["battle", "result"]

func close_stack():
	open_id = -1
	spread_rows.clear()

func consume(g, key: String) -> bool:
	if not active(g) or g.game.phase != "battle": return false
	if key.begins_with("unit_name_"): return true
	if key.begins_with("stack_"):
		var token := key.get_slice("_", 1).to_int()
		var was_open := open_id == token
		close_stack()
		if key == "stack_types":
			page += 1
		elif not was_open:
			g.battle_tools_folded = true
			open_id = token
		g.queue_redraw()
		return true
	close_stack()
	return false

const RoundType = preload("res://src/round_type.gd")
var letters := RoundType.new()
var helmets := preload("res://src/battle_helmets.gd").new()
const CUT := Color("ec3324")
const SHADE := Color("84766dd5")
const LifeLossFx = preload("res://src/life_loss_fx.gd")
var _life_fx_sim := 0
var _life_fx_view := Vector2.ZERO
var _life_fx_points := PackedVector2Array()

func _caption(g) -> String:
	if g.game.phase == "deploy" and (g.options.standard_ai(g) or g.duel):
		return RoundType.title(g.game.round_no)
	return super(g)

func _battle_header(g) -> void:
	if replay_deck(g):
		_rail(g,53)
		AT.menu(g,"menu",false,true)
		for side in 2:
			_battle_flag(g,side,Vector2(g.w/2+(side*2-1)*102,11),28,side==1 and g.pixels.factions[0]==g.pixels.factions[1])
		battle_text(g,g.w/2,26,162,"回放 · "+RoundType.title(g.game.round_no),17,WHEAT)
		battle_text(g,g.w/2,44,162,_stage(g),12)
		return
	if g.game.phase == "result" and (g.duel or g.options.standard_ai(g)) and not g.flow.replaying:
		_round_strip(g, [])
		return
	if not active(g):
		super(g)
		return
	_round_strip(g, _battle_controls(g))
	if g.tutorial.uses_battle_hud() and g.tutorial.lesson.stage in ["observe", "review"]:
		AT.labeled_button(g, "lesson_exit", AT.menu_box(g), "跳过教学", false, true, 13)

# Keep the matchup anchored when the draft gives way to combat.
func _round_strip(g, controls: Array) -> void:
	_rail(g, 53)
	for link in controls:
		var k: String = link[0]
		var box: Rect2 = link[1]
		g.buttons[k] = box
		var center := box.get_center()
		glyphs.draw(g, k, center - Vector2(18, 0), 17)
		battle_text(g, center.x + 9, center.y + 4, 39, link[2], 12, WHEAT if g.pressed_key == k else BONE)
	var cx: float = g.w / 2
	if g.world or g.flow.daily_active:
		var caption := _caption(g)
		var detail := ""
		if g.world:
			var r = g.world.r
			var site: int = g.game.city if g.game.editing else r.dest
			detail = "%s · 第%d日" % [r.sites[site][0], r.day]
			if not g.game.editing and g.game.phase=="deploy":
				var foe: int = r.dest if r.owner[r.source]==r.player else r.source
				detail += " · 敌阵%d队" % r.army[foe].size()
		else:
			detail = str(g.daily.title)
		for side in 2:
			if side==1 and g.world and g.game.editing: continue
			_battle_flag(g,side,Vector2(cx+(side*2-1)*126,11),28,side==1 and g.pixels.factions[0]==g.pixels.factions[1])
		battle_text(g,cx,25,200,caption,18,WHEAT)
		battle_text(g,cx,44,210,detail,12)
		return
	for side in 2:
		var dir := -1 if side == 0 else 1
		var away: bool = side == 1 and g.pixels.factions[0] == g.pixels.factions[1]
		var avatar: Vector2 = _round_avatar(g, side)
		if not g.tutorial.lesson:
			var flag := round_flag_box(g, side)
			g.room.standard(g, g.pixels.factions[side], Vector2(flag.get_center().x, flag.position.y), flag.size.x, away)
			_draw_player_avatar(g, side, avatar, away)
		else:
			g.room.standard(g, g.pixels.factions[side], Vector2(cx + dir * 145, 13), 26, away)
		var x := cx + dir * (88 if g.tutorial.lesson else 77)
		var limit := -1
		if g.tutorial.uses_battle_hud() and g.game.opening_life.size() == 2:
			limit = maxi(g.game.opening_life[side], g.game.life[side])
		if not g.tutorial.lesson and int(g.game.cfg.life) not in [5, 10]:
			battle_text(g, x, 35, 60, str(g.game.life[side]), 16)
		else:
			_lives(g, side, x, away, limit)
	if g.tutorial.uses_battle_hud():
		battle_text(g, cx, 23, 94, _caption(g), 15, WHEAT)
		battle_text(g, cx, 43, 94, "演练结束" if g.tutorial.lesson.stage == "review" else _stage(g), 11)
	else:
		letters.draw(g, RoundType.title(g.game.round_no), 30, 1.0)
	if g.in_result_hold() and g.life_loss_effect():
		_draw_life_loss(g)


func _round_avatar(g, side: int) -> Vector2:
	return Vector2(g.w * 0.5 + (2 * side - 1) * 121, 26)


func round_flag_box(g, side: int) -> Rect2:
	return Rect2(g.w * 0.5 + (2 * side - 1) * 146 - 11, 13, 22, 27)


func _draw_player_avatar(g, side: int, center: Vector2, away: bool) -> void:
	if g.in_result_hold() and g.life_loss_effect() and g.game.outcome == 1 - side:
		var since: float = g.life_loss_age() - LifeLossFx.IMPACT_AT
		if since >= 0.0 and since < 0.20:
			center.x += roundf(sin(since * 115.0) * (1.0 - since / 0.20) * 4.0)
	var area := Rect2(center - Vector2(11, 11), Vector2(22, 22))
	g.draw_rect(area.grow(1), Color("24180f"))
	var portrait: Texture2D = null
	if side == g._my_side() and g.ranks and g.ranks.sync:
		portrait = g.ranks.sync.player_avatar
	if portrait == null:
		portrait = helmets.icon(g, g.pixels.factions[side], away)
	g.draw_rect(area, Color("27302c"))
	if portrait: g.draw_texture_rect(portrait, area, false)
	g.draw_rect(area.grow(1), g.pixels.inks[side], false, 1.0)


func _draw_life_loss(g) -> void:
	var screen_size := Vector2(g.w, g.h)
	var sim = g.game.sim
	if _life_fx_sim != sim.get_instance_id() or _life_fx_view != screen_size:
		_life_fx_sim = sim.get_instance_id()
		_life_fx_view = screen_size
		_life_fx_points.clear()
		var window: Rect2 = unit_view(g)
		var rise: float = g.Pixels.FIELD_EXTENT * g._unit_scale() * 0.42
		for man in sim.men:
			if man.hp <= 0: continue
			var f: Dictionary = g.game.fighters[man.unit]
			if f.company.concealed and f.side != g._my_side(): continue
			var point: Vector2 = g.project(g._man_pos(man))
			if window.has_point(point): _life_fx_points.append(point - Vector2(0, rise))
	var age: float = g.life_loss_age()
	LifeLossFx.draw(g, _life_fx_points, _round_avatar(g, 1 - g.game.outcome), age, g.pixels.inks[g.game.outcome])

func _lives(g, side: int, x: float, away: bool, limit := -1):
	var nation: int = g.pixels.factions[side]
	var head := helmets.icon(g, nation, away)
	var total := int(g.game.cfg.life) if limit < 0 else limit
	var lost := clampi(total - int(g.game.life[side]), 0, total)
	var dir := 1 if side == 0 else -1
	var size := 16.0 if g.tutorial.lesson else 12.0
	var s: float = g.scale.x
	for i in total:
		var col := i % 5
		var row := floori(i / 5.0)
		var c := Vector2(x + dir * (col - (mini(total, 5) - 1) * 0.5)*(size+1), 30 if total <= 5 else 21 + row * 18)
		var area := Rect2(((c - Vector2.ONE * size/2)*s).round()/s, Vector2.ONE * roundf(size*s)/s)
		if side == 1: area.size.x *= -1
		var fresh: bool = g.in_result_hold() and g.game.damage > 0 and g.game.outcome == 1 - side and i >= maxi(0, lost - g.game.damage) and i < lost
		var t: float = g.RESULT_HOLD_SECONDS - g.result_hold_left if fresh else 1.0
		if fresh and g.life_loss_effect(): t = g.life_loss_age() - LifeLossFx.IMPACT_AT + 0.14
		var struck := i < lost and t >= 0.26
		g.draw_texture_rect(head, area, false, SHADE if struck else Color.WHITE)
		if i < lost and t > 0.14: _strike(g, c, size, t)

func _strike(g, c: Vector2, size: float, age: float):
	var unit := Vector2(0.39, -0.56) * size
	var start := c - unit
	var tip := start.lerp(c + unit, clampf((age - 0.14)/0.21, 0.0, 1.0))
	var glow := clampf(1.0 - absf(age - 0.32) / 0.22, 0.0, 1.0)
	var spread := Vector2(1.6, 0.85) * (1.0 + 0.55 * glow)
	g.draw_line(start, tip, Color("54131a"), 3.4)
	g.draw_colored_polygon(PackedVector2Array([start, (start+tip)/2 - spread, tip, (start+tip)/2 + spread]), CUT)
	g.draw_line(start, tip, Color("ff4636"), 1.55)
	if glow > 0.0:
		g.draw_line(tip - unit*glow, tip + unit*glow, Color("fff0bc", glow), 1.6)
		g.draw_line(tip - Vector2(3, 2)*glow, tip + Vector2(3, 2)*glow, Color("ffcc87", glow), 1.0)

func announce(g, time: float):
	var fade := 1.0 - smoothstep(1.03, g.ROUND_CUE, time)
	for line in 2:
		var t := time - line*0.17
		if t <= 0: continue
		var opacity := smoothstep(0.0, 0.09, t)*fade
		var scale_in := 1.0 + 0.36*(1.0 - smoothstep(0.0, 0.14, t)) - 0.05*sin(PI * clampf((t - 0.14)/0.12, 0.0, 1.0))
		var y := (151 if line == 0 else 201) - 5.0*(1.0 - fade)
		var phrase := RoundType.title(g.game.round_no) if line == 0 else "战前指挥"
		letters.draw(g, phrase, y, (3.0 if line == 0 else 2.0) * scale_in, opacity)

const BONE := Color("fff2d7")
const WHEAT := Color("ffdb95")
const KEYLINE := Color("261c17ed")
var page := 0

# Outline the letters in physical pixels. No backing surface covers the ground.
func battle_text(g, cx: float, base: float, width: float, phrase: String, size:=13, ink:=BONE):
	if phrase.is_empty(): return
	var face: Font = g.font
	var s: float = g.scale.x
	var px := roundi(size*s)
	var room_px := floori(width*s)
	while px>1 and face.get_string_size(phrase,HORIZONTAL_ALIGNMENT_LEFT,-1,px).x>room_px:
		px -= 1
	var at := (Vector2(cx-width/2,base)*s).round()
	g.draw_set_transform(Vector2.ZERO,0,Vector2.ONE/g.scale)
	g.draw_string_outline(face,at,phrase,HORIZONTAL_ALIGNMENT_CENTER,room_px,px,maxi(2,roundi(s*2)),Color(KEYLINE, KEYLINE.a * ink.a))
	g.draw_string(face,at,phrase,HORIZONTAL_ALIGNMENT_CENTER,room_px,px,ink)
	g.draw_set_transform(Vector2.ZERO)

func income_float(g, x: float, baseline: float) -> void:
	if g.income_left <= 0 or not g.income_current() or not g._cue_visible(): return
	var t: float = 1.0 - g.income_left / g.INCOME_SECONDS
	var alpha := 1.0 - smoothstep(0.60, 1.0, t)
	var rise := 18.0 + 21.0 * (1.0 - (1.0 - t) * (1.0 - t))
	battle_text(g, x, baseline - rise, 88, "+%d" % g.income_amount, 17, Color("ffdc77", alpha))

func _rail(g, y: float):
	var b: Rect2 = g.UI.content_bounds(g.w)
	var start := Vector2(b.position.x,y)
	var end := Vector2(b.end.x,y)
	g.draw_line(start+Vector2.DOWN,end+Vector2.DOWN,Color("24180f87"),1)
	g.draw_line(start,end,Color("efcd8c99"),1)
	for edge in [start+Vector2.RIGHT*3,end-Vector2.RIGHT*3]:
		var p: Vector2 = edge
		var diamond := PackedVector2Array([p+Vector2(-3,0),p+Vector2(0,-3),p+Vector2(3,0),p+Vector2(0,3),p+Vector2(-3,0)])
		g.draw_polyline(diamond,KEYLINE,2)
		g.draw_polyline(diamond,WHEAT,1)

func draw_orders(g, current: Dictionary):
	super(g,current)
	if not active(g) or g.flags_visible or g.tutorial.uses_battle_hud() or current.company.alive<=0 or current.company.routed>=0:
		return
	var center: Vector2 = g.project(g._company_pos(current))
	if not unit_view(g).has_point(center): return
	var top := center.y
	for man in current.company.men:
		if man.hp>0: top = minf(top,g.project(g._man_pos(man)).y)
	var head := Vector2(roundf(center.x),roundf(top)-32)
	if head.y<55 or head.y>g.h-91 or head.x<11 or head.x>g.w-11: return
	for box in battle_ribbon_layout(g).values():
		if box.intersects(Rect2(head-Vector2(11,0),Vector2(22,24))): return
	g.room.standard(g,g.pixels.factions[current.side],head,14)
	var arrow := PackedVector2Array([head+Vector2(-5,18),head+Vector2(0,22),head+Vector2(5,18)])
	g.draw_polyline(arrow,KEYLINE,4)
	g.draw_polyline(arrow,WHEAT,2)

func _portrait(g, f: Dictionary, center: Vector2, tint: Color):
	var extent := Pixels.CARD_EXTENT
	if g.policy_field.Actors.is_actor(f):
		var actor_extent: float = g.policy_field.Actors.extent_for(f.special, extent)
		g.policy_field.Actors.draw(g,f.special,center,actor_extent,false,g.policy_field.away(g.game, f.side),tint,g.policy_field.Actors.IDLE)
		return
	# Use the entire native frame, with the same extent for every kind.
	g.pixels.paint(g, center, f.kind, f.side, extent, false, tint, Pixels.Frames.IDLE)

func _card(g, f: Dictionary, box: Rect2):
	var key := "company_"+str(f.id)
	var enabled: bool = f.company.alive>0 and f.company.routed<0
	var selected: bool = enabled and g.selected_id==f.id
	var down: bool = g.pressed_key==key and not g.moved
	if enabled and (not g.tutorial.lesson or g.tutorial.can_drag_card(f.id)): g.buttons[key] = box
	elif not enabled and not g.tutorial.lesson: g.buttons["unit_name_"+str(f.id)] = box
	var x := box.get_center().x
	var y := box.position.y+(1 if down else (-4 if selected else 0))
	var gold := Color("ffe1a0") if selected else Color("c6aa79b0")
	# Narrow, individual swallowtail tabs. Keep the field visible between units.
	var outline := PackedVector2Array()
	for pt in [Vector2(-19,0),Vector2(19,0),Vector2(19,52),Vector2(0,48),Vector2(-19,52),Vector2(-19,0)]:
		outline.append(Vector2(x,y)+pt)
	g.draw_colored_polygon(outline,Color("98662ae6") if selected else Color("27374b9e") if enabled else Color("453e374d"))
	g.draw_polyline(outline,Color("261b15ac"),2)
	g.draw_polyline(outline,gold,2 if selected else 1)
	AT.Art.rule(g,x-18,y+2,36,gold)
	_portrait(g,f,Vector2(x,y+17),Color.WHITE if enabled else Color("aaa59b90"))
	var amount := str(f.company.alive) if enabled else ("溃" if f.company.alive else "灭")
	battle_text(g,x,y+45,33,amount,14,WHEAT if selected else BONE if enabled else Color("d5c6ad"))
	if selected:
		glyphs.draw(g,"check",Vector2(x+16,y+5),13)

func _expanded(g) -> bool:
	return not g.battle_tools_folded and not dragging_order(g)

# Use the previous header lettering and flags. Controls are drawn by the dock.
func _battle_controls(g) -> Array:
	if not active(g): return super(g)
	if g.tutorial.uses_battle_hud(): return []
	return [["menu",AT.menu_box(g),"菜单"]]

func battle_ribbon_layout(g) -> Dictionary:
	var draft := compact_draft(g)
	if not (draft or active(g) or replay_deck(g)): return super(g)
	if g.tutorial.uses_battle_hud(): return {}
	var boxes := {"menu": AT.menu_box(g)}
	var edge: float = g.UI.content_bounds(g.w).end.x-1
	var y: float = g.h-64
	if (draft and g._dragging_card()) or (not draft and not _expanded(g)): return boxes
	var keys: Array = ["toggle_flags"]
	if not replay_deck(g): keys.append("book")
	if draft or g.policies.can_view(g): keys.append("policies")
	if battle_stats_available(g): keys.append("battle_stats")
	keys.append("toggle_marks")
	if "chart_open" in g: keys.append("mini_map")
	# Deployment and combat share the complete display column and its anchors.
	var bottom := y - 4.0
	boxes.merge(ribbon.tool_grid(keys, edge, bottom, 46.0))
	if draft or replay_deck(g): return boxes
	# Reserve the row immediately above the two groups for contextual commands.
	var action_y: float = bottom - 3 * 46.0 - 2 * ribbon.ROW_GAP - 44.0 - 2.0
	if not g.duel and g.paused and not g.undo_orders.is_empty():
		boxes["undo"] = Rect2(edge - 2 * TOOL_WIDTH - ribbon.COLUMN_GAP, action_y, TOOL_WIDTH, 44)
	var f: Dictionary = g.game.fighter(g.selected_id)
	if g.input.can_guard(g,f) or g.input.can_pursue_route(g,f):
		boxes["route_append"] = Rect2(edge - TOOL_WIDTH, action_y, TOOL_WIDTH, 44)
	return boxes

func _battle_obstacles(g, tight := false) -> Array:
	var areas := super(g,tight)
	if g.game.phase=="battle" and active(g) and _expanded(g):
		var boxes := battle_ribbon_layout(g)
		for k in boxes:
			if k!="menu": areas.append(boxes[k])
	return areas

func _tools(g):
	var layout := battle_ribbon_layout(g)
	for key in layout:
		if key=="menu": continue
		var box: Rect2 = layout[key]
		g.buttons[key] = box
		var c := box.get_center()
		var down: bool = g.pressed_key==key and not g.moved
		if key=="route_append":
			var guard: bool = g.input.can_guard(g,g.game.fighter(g.selected_id))
			var action := "取消选敌" if g.input.picking_pursuit(g) else ("迎击骑队" if guard else "到点追击")
			battle_text(g,c.x,c.y+4,70,action,13,WHEAT)
			continue
		var name: String = {"undo":"撤回","toggle_flags":"军旗"}.get(key,ribbon.LABELS.get(key,""))
		var flags_shown: bool = g.deploy_flags_visible if compact_draft(g) else g.flags_visible
		var highlighted: bool = down or (key=="toggle_flags" and flags_shown) or (key=="toggle_marks" and g.damage_marks_visible) or (key=="mini_map" and "chart_open" in g and g.chart_open) or (key=="battle_stats" and g.battle_stats_open)
		var unavailable: bool = compact_draft(g) and ((key == "battle_stats" and not g.flow.has_previous_stats(g)) or (key == "policies" and not g.policies.can_view(g)))
		if key == "toggle_marks": ribbon.draw_mark_icon(g, c - Vector2(18, 0), g.damage_marks_visible)
		else: glyphs.draw(g,key,c-Vector2(18,0),20,Color("c5b8a6cf") if unavailable else Color.WHITE)
		var ink := WHEAT if highlighted or key=="undo" else Color("cec6b6") if unavailable else BONE
		battle_text(g,c.x+10,c.y+5,38,name,13,ink)

func stamina_bounds(g) -> Rect2:
	var area := super(g)
	if (active(g) or replay_deck(g)) and area.has_area():
		area.position = Vector2(g.w/2,g.h-80)-area.size/2
	return area

func draw_stamina_pips(g, center: Vector2, limit: int, cp_now: int, ratio: float) -> void:
	if not (active(g) or replay_deck(g)):
		super(g, center, limit, cp_now, ratio)
		return
	for i in limit:
		var at := center + Vector2((i-(limit-1)*0.5)*PIP_SPACING,0)
		if i>=cp_now:
			glyphs.draw(g,"stamina",at,14,Color(0.49,0.56,0.64,0.75))
			if i==cp_now and g.game.stamina_enabled:
				glyphs.draw(g,"stamina",at,14,Color.WHITE,ratio)
		else:
			glyphs.draw(g,"stamina",at,14)

func stamina_pips(g) -> void:
	# The campaign also calls this after the dock. Avoid a second copy on top.
	if not active(g): super(g)

# Draw a real, independently selectable company. The number is its stable
# position within this type, even when a neighbour is routed or lost.

func _squads(g) -> Array:
	var by_kind := {}
	for f in g.game.fighters:
		if f.side != g._my_side() or f.get("special", "") == "mirage": continue
		var key := "%s/%s"%[f.kind,f.get("special","")]
		if not by_kind.has(key): by_kind[key] = []
		by_kind[key].append(f)
	var groups := by_kind.values()
	if groups.size()<=CAP:
		page = 0
		return groups
	page = posmod(page,ceili(groups.size()/7.0))
	var shown := groups.slice(7*page,7*page+7)
	while shown.size()<7: shown.append([])
	shown.append(ceili(groups.size()/7.0))
	return shown

func _plate(g, x: float, y: float, active: bool, back: bool, width: float):
	var col := Color("94642be8") if active else Color("263346ef") if not back else Color("354456")
	var border := WHEAT if active else Color("d2b782")
	var pts := PackedVector2Array([Vector2(x-width,y),Vector2(x+width,y),Vector2(x+width,y+49),Vector2(x,y+46),Vector2(x-width,y+49),Vector2(x-width,y)])
	g.draw_colored_polygon(pts,col)
	g.draw_polyline(pts,KEYLINE,2.2)
	g.draw_polyline(pts,border,1.5 if active else 1)

func _stack(g, group: Array, box: Rect2):
	var token: int = group[0].id
	var k := "stack_"+str(token)
	g.buttons[k] = box
	var reveal := open_id==token and not dragging_order(g)
	var chosen := false
	var alive := 0
	for f in group:
		alive += f.company.alive
		if f.id==g.selected_id and f.company.alive>0: chosen = true
	var x := box.get_center().x
	var y := box.position.y+(1 if g.pressed_key==k else 0)
	if group.size()>2: _plate(g,x+3,y-4,false,true,17)
	_plate(g,x+1,y-2,false,true,17)
	_plate(g,x-1,y+1,chosen or reveal,false,17)
	_portrait(g,group[0],Vector2(x-1,y+19),Color.WHITE if alive else Color("998e82"))
	battle_text(g,x-1,y+45,34,str(alive),14,WHEAT if chosen else BONE)
	battle_text(g,x-10,y+10,25,"×%d"%group.size(),11,WHEAT)
	if chosen: glyphs.draw(g,"check",Vector2(x+14,y+6),12)
	if reveal: _fan(g,group,box)

func _draw_cards(g, groups: Array, x: float, y: float):
	for i in groups.size():
		var box := Rect2(x+i*PITCH,y+6,PITCH,56)
		if groups[i] is int:
			g.buttons.stack_types = box
			glyphs.draw(g,"tools_unfold",box.get_center()-Vector2(0,10),16)
			battle_text(g,box.get_center().x,y+50,44,"%d/%d"%[page+1,groups[i]],12)
			continue
		var list: Array = groups[i]
		if list.size()==1: _card(g,list[0],box)
		elif list.size()>1: _stack(g,list,box)

func _choice(g, f: Dictionary, area: Rect2, order: int, small_group: bool):
	var x := area.get_center().x
	_plate(g,x,area.position.y+1,false,true,18)
	_card(g,f,area)
	var key := "company_"+str(f.id)
	var picked: bool = g.selected_id==f.id
	var held: bool = g.pressed_key==key and not g.moved
	var top := area.position.y+(-4 if picked else 0)
	battle_text(g,x-10,top+11,22,str(order),12,WHEAT)
	if f.company.alive<=0 or f.company.routed>=0: return
	if not (small_group or held or picked): return
	var at: Vector2 = g.project(g._company_pos(f))
	if at.y<70 or at.y>=g.h-96: return
	var mx := clampf(at.x+17,14,g.w-14)
	if at.x>=0 and at.x<g.w:
		battle_text(g,mx,at.y+3,25,str(order),13,WHEAT)

# Keep every dock and its hitboxes in place. Only the chosen type opens.
# First row is nearest the thumb. Each additional row grows upwards.
func _fan(g, group: Array, box: Rect2):
	var bounds: Rect2 = g.UI.content_bounds(g.w)
	var cols := mini(group.size(), CAP)
	var length := float(PITCH*cols)
	var x := clampf(box.get_center().x-length/2,bounds.position.x,bounds.end.x-length-1)
	var rows := ceili(group.size()/float(CAP))
	spread_rows.clear()
	for r in rows:
		var count := mini(CAP,group.size()-r*CAP)
		var y := box.position.y-(r+1)*ROW_STEP
		spread_rows.append(Rect2(x,y,count*PITCH,box.size.y))
	for i in group.size():
		var row := floori(i/float(CAP))
		var area := Rect2(x+(i%CAP)*PITCH,spread_rows[row].position.y,PITCH,box.size.y)
		_choice(g,group[i],area,i+1,group.size()<=4)

func battle_bar(g):
	if not active(g):
		super(g)
		return
	if g.game.phase == "battle": super.stamina_pips(g)
	var b: Rect2 = g.UI.content_bounds(g.w)
	var y: float = g.h-64
	var edge := b.end.x-1
	var left := edge-CONTROL_WIDTH
	var friends := _squads(g)
	_rail(g,y)
	_draw_cards(g,friends,b.position.x,y)
	if g.tutorial.uses_battle_hud():
		# Keep the playback dock in its regular position. The lesson advances
		# playback itself and reserves this area for Next when required.
		if g.tutorial.lesson.stage != "review" and g.tutorial.lesson.coach_step != "stamina":
			var muted := Color(BONE, 0.60)
			battle_text(g,left+22,y+38,42,"%d×"%g.speed,16,muted)
			glyphs.draw(g,"play" if g.paused else "pause",Vector2(left+66,y+32),22 if g.paused else 20,muted)
			_toggle(g,edge,y,0,false)
		return
	if _expanded(g): _tools(g)
	if not dragging_order(g) and g.notice_time>0:
		battle_text(g,g.w/2,76,290,g.notice,12,WHEAT)
	elif dragging_order(g) and g.input.can_drop_unit(g,g.drag_point):
		if g.game.cp[g._my_side()]<=0: battle_text(g,g.w/2,76,160,"体力不足",12,WHEAT)
		elif _route_detail!="": battle_text(g,g.w/2,76,270,_route_detail,11)
	elif g.input.can_extend_route(g, g.game.fighter(g.selected_id)):
		battle_text(g,g.w/2,76,300,"拖路线末端 + 续令 · 每段 1 点体力",12,WHEAT)
	elif planning_orders(g) and g.game.round_no == 1:
		battle_text(g,g.w/2,76,300,"点 ▶ 开战 · 拖部队下令消耗体力",12,WHEAT)
	if g.duel:
		var clock = g.duel.clock
		var me: int = g._my_side()
		if clock.prep_left>0:
			var ready := Rect2(left,y+6,88,52)
			if clock.can_order() and clock.pending.is_empty(): g.buttons["ready"] = ready
			AT.Art.ember(g,ready.grow(-4))
			battle_text(g,left+44,y+37,86,"已准备" if clock.ready[me] else "准备开战",15,WHEAT)
			if clock.ready[1-me] and g.notice_time<=0: battle_text(g,g.w/2,76,180,"对方已准备",13,WHEAT)
		else:
			battle_text(g,left+44,y+37,86,"%.1f 秒" % (float(g.game.tick)/g.game.HZ) if clock.epoch>=0 else "同步中",14)
		if clock.prep_left>0 or clock.epoch<0:
			battle_text(g,g.w/2,96,190,_stage(g),13,WHEAT)
	else:
		g.buttons["speed"] = Rect2(left,y+6,44,52)
		g.buttons["pause"] = Rect2(left+44,y+6,44,52)
		battle_text(g,left+22,y+38,42,"%d×"%g.speed,16,WHEAT if g.pressed_key=="speed" else BONE)
		glyphs.draw(g,"play" if g.paused else "pause",Vector2(left+66,y+32),22 if g.paused else 20)
	_toggle(g,edge,y,friends.size()-CAP)

func playback(g, seeking: bool):
	var b: Rect2 = g.UI.content_bounds(g.w)
	var y: float = g.h-64
	var edge := b.end.x-1
	_rail(g,y)
	if _expanded(g): _tools(g)
	var items := [
		["replay_exit","退出回放","back",78],["zoom_fit","近景" if g._overview_centered() else "全景","mini_map",58],
		["replay_again","重播","history",58],["replay_jump","关键帧","hourglass",68]]
	var x := b.position.x
	for item in items:
		var area := Rect2(x,y+6,item[3],52)
		g.buttons[item[0]] = area
		glyphs.draw(g,item[2],area.get_center()-Vector2(0,10),18)
		battle_text(g,area.get_center().x,y+52,item[3],item[1],13)
		x = area.end.x
	var left := edge-CONTROL_WIDTH
	var info := "定位中" if seeking else str(g.effects.latest)
	if info!="": battle_text(g,(x+left)/2,y+37,left-x-4,info,12,WHEAT)
	g.buttons["speed"] = Rect2(left,y+6,44,52)
	g.buttons["pause"] = Rect2(left+44,y+6,44,52)
	battle_text(g,left+22,y+38,42,"%d×"%g.speed,16)
	glyphs.draw(g,"play" if g.paused else "pause",Vector2(left+66,y+32),20)
	_toggle(g,edge,y,0)

func _toggle(g, edge: float, y: float, overflow: int, enabled := true):
	var toggle := "tools_fold" if not g.battle_tools_folded else "tools_unfold"
	if enabled: g.buttons[toggle] = Rect2(edge-60,y+6,60,52)
	var more: bool = g.battle_tools_folded and overflow>0
	var ink := Color(BONE, 0.60) if not enabled else WHEAT if _expanded(g) else BONE
	var base := y+32
	g.draw_set_transform(Vector2(edge-47,base),-PI/2)
	glyphs.draw(g,toggle,Vector2.ZERO,15,Color.WHITE if enabled else Color(BONE, 0.60))
	g.draw_set_transform(Vector2.ZERO)
	battle_text(g,edge-21,base+(0 if more else 5),39,"展开" if g.battle_tools_folded else "收起",13,ink)
	if more: battle_text(g,edge-21,base+15,38,"+%d"%overflow,12,WHEAT)
