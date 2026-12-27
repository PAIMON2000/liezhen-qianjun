extends RefCounted

# A tapped handle arms exactly one enemy pick for this particular route.
# Store the tail itself so an expired or replaced route cannot redirect a tap.
var _pursuit_tail = null
var _pursuit_target := -1
var _drag_tail = null

func picking_pursuit(g) -> bool:
	if _pursuit_tail == null: return false
	var f: Dictionary = g.game.fighter(g.selected_id)
	if can_guard(g,f): return f.company == _pursuit_tail
	return can_pursue_route(g,f) and f.company.orders.back() == _pursuit_tail

func can_guard(g, f: Dictionary) -> bool:
	if g.game.phase != "battle" or g.flow.replaying or g.tutorial.lesson or f.is_empty(): return false
	return f.side == g._my_side() and f.company.can_brace and f.company.routed < 0 and f.get("special", "") != "mirage"

# A ground route can be extended by any controllable company.
func can_extend_route(g, f: Dictionary) -> bool:
	if g.game.phase != "battle" or g.flow.replaying or g.tutorial.lesson or f.is_empty(): return false
	if f.side != g._my_side() or f.company.routed >= 0 or f.company.alive <= 0 or f.get("special", "") == "mirage": return false
	var orders: Array = f.company.orders
	if orders.is_empty() or orders.back().target >= 0: return false
	if g.game.sim.policy and g.game.sim.policy.locked_structure(f.unit) >= 0: return false
	return g.game.wildlife.locked_target(g.game, f.id).is_empty()

func can_pursue_route(g, f: Dictionary) -> bool:
	return can_extend_route(g, f) and f.company.kind == "rider"

func route_tail_at(g, f: Dictionary, local: Vector2) -> bool:
	if not can_extend_route(g, f) or not can_drop_unit(g, local): return false
	var tail: Vector2 = g.project(f.company.orders.back().point)
	if not g.renderer.unit_view(g).has_point(tail): return false
	# Keep the original flag hit area; the larger touch margin yields to
	# existing unit targets so a nearby formation can still be commanded.
	var core := Rect2(tail - Vector2(22, 26), Vector2(44, 44))
	if core.has_point(local): return true
	if not core.grow(10).has_point(local): return false
	return unit_at(g, local, g._my_side()) < 0 and unit_at(g, local, 1 - g._my_side()) < 0

func appending_route(g) -> bool:
	return g.pressed_key in ["route_append", "route_tail"]

func tail_drag_valid(g, f: Dictionary) -> bool:
	return can_extend_route(g, f) and f.company.orders.back() == _drag_tail

func drag_target(g, local: Vector2) -> int:
	# The endpoint is a movement tool, even if a unit crosses the destination.
	return -1 if g.pressed_key == "route_tail" else attack_at(g, local)

func drag_rot(g) -> int:
	if g.moving_id >= 0:
		var company: Dictionary = g.game.find_company(g._my_side(), g.moving_id)
		if not company.is_empty(): return int(company.get("rot", 0))
	return g.placement_rot

func drag_density(g) -> int:
	if g.moving_id >= 0:
		var company: Dictionary = g.game.find_company(g._my_side(), g.moving_id)
		if not company.is_empty(): return int(company.get("density", 0))
	return g.placement_density

func drop_cell(g, local: Vector2) -> Vector2i:
	# During a deployment drag the battlefield owns the drop, even if a HUD
	# control is drawn over it. Ordinary taps still respect the UI hit areas.
	if not g._dragging_card() and (button_at(g, local) != "" or g.renderer.disabled_tool_at(local) or g.renderer.panel_at(local)): return g.NO_CELL
	var me: int = g._my_side()
	var point = g.unproject(local)
	if not g.field.has_point(local) or not g.game.zone(me).has_point(point): return g.NO_CELL
	if g.moving_id >= 0: point += g.grab_delta
	return g.game.snap_cell(me,g.selected_kind,point,drag_rot(g),drag_density(g))

func deploy_pick(g, local: Vector2, side: int) -> int:
	var closest := -1
	var best := INF
	for tag_id in g.deploy_tags:
		var entry = g.deploy_tags[tag_id]
		var box: Rect2 = entry[1]
		if entry[0] != side or not box.grow(2).has_point(local): continue
		var d := box.get_center().distance_squared_to(local)
		if d < best:
			closest = tag_id
			best = d
	if closest >= 0: return closest
	# The ends of a visual rank can extend beyond its placement cells.
	for entry in g.renderer.oak_pick_points:
		if entry[0] != side: continue
		for point in entry[2]:
			var d := local.distance_squared_to(point)
			if d < best and d <= entry[3]*entry[3]:
				closest = entry[1]
				best = d
	return closest if closest >= 0 else g.game.company_at(side,g.unproject(local))

func rotate_preview(g) -> void:
	if not g.game.supports_rotation or (g.duel and g.duel.locked): return
	var me: int = g._my_side()
	var old_center: Vector2 = g.preview_point if g.options.standard_ai(g) else g.game.center(me, g.selected_kind, g.preview, g.placement_rot, g.placement_density)
	g.placement_rot = posmod(g.placement_rot + 1, 2)
	g.preview = g.game.snap_cell(me, g.selected_kind, old_center, g.placement_rot, g.placement_density)
	if not g.options.standard_ai(g): g.preview_point = g.game.center(me, g.selected_kind, g.preview, g.placement_rot, g.placement_density)
	g.sound.play_effect("select")

func density_preview(g) -> void:
	if not g.game.supports_rotation or (g.duel and g.duel.locked): return
	var me: int = g._my_side()
	var old_center: Vector2 = g.preview_point if g.options.standard_ai(g) else g.game.center(me, g.selected_kind, g.preview, g.placement_rot, g.placement_density)
	g.placement_density = 1 - g.placement_density
	g.preview = g.game.snap_cell(me, g.selected_kind, old_center, g.placement_rot, g.placement_density)
	if not g.options.standard_ai(g): g.preview_point = g.game.center(me, g.selected_kind, g.preview, g.placement_rot, g.placement_density)
	g.sound.play_effect("select")

func plan(g, local: Vector2):
	var me: int = g._my_side()
	var previous = g.inspected_enemy
	var point = g.unproject(local)
	if g.preview != g.NO_CELL:
		var area: Rect2i = g.game.deployment_rect(g.selected_kind, g.preview, g.placement_rot, g.placement_density)
		var cell_under := Vector2i(((point - g.game.zone(me).position) / g.game.PITCH).floor())
		if area.has_point(cell_under):
			rotate_preview(g)
			return
	var own = deploy_pick(g,local,me)
	if own >= 0:
		var repeat_tap: bool = g.selected_id == own and g.preview == g.NO_CELL
		g._clear_selection()
		g.selected_id = own
		var company: Dictionary = g.game.find_company(me, own)
		if repeat_tap and not company.is_empty() and g.game.can_rotate_company(me, company):
			var before: Dictionary = g.options.capture_edit(g, "旋转")
			var error: String = g.game.rotate_company(me, own)
			if error == "":
				g.options.record_edit(g, before)
				g.sound.play_effect("place")
				var tiles: Vector2i = g.game.deployment_tiles(company.kind, company.get("rot", 0), company.get("density", 0))
				g._notify("%s · 已旋转 · 当前 %d×%d格" % [g.game.unit(company.kind).name, tiles.x, tiles.y])
			else:
				g._deny("%s · %s" % [g.game.unit(company.kind).name, error])
		else:
			g.sound.play_effect("select")
			if not company.is_empty(): g._notify(g.game.unit(company.kind).name)
		return
	g._clear_selection()
	var cell = drop_cell(g, local)
	if cell == g.NO_CELL:
		var enemy = deploy_pick(g,local,1 - me)
		if enemy >= 0 and enemy != previous:
			g.inspected_enemy = enemy
			g.sound.play_effect("select")
			var company: Dictionary = g.game.find_company(1 - me, enemy)
			if not company.is_empty(): g._notify(g.game.unit(company.kind).name)
		return
	if not g.game.unlocked(me,g.selected_kind):
		g._deny(g.game.mobilization_requirement(g.selected_kind))
	elif g.game.gold[me] < g.game.price(me,g.selected_kind):
		g._deny("金币不足，请选择其他兵种")
	elif g.game.armies[me].size() >= g.game.MAX_COMPANIES:
		g._deny("军团已满，请先出售")
	else:
		g.preview_point = point
		g.preview = g.game.snap_cell(me, g.selected_kind, point, g.placement_rot, g.placement_density)
		g.sound.play_effect("select")

func tap_card(g) -> void:
	g._command(g.pressed_key)

func drop_card(g, local: Vector2):
	var me: int = g._my_side()
	var cell = drop_cell(g, local)
	var moving: bool = g.moving_id >= 0
	if cell == g.NO_CELL:
		if g.options.standard_ai(g):
			g._notify("已取消移位" if moving else "已取消招募，未扣金")
		return
	var before: Dictionary = g.options.capture_edit(g, "移位" if moving else "招募")
	var message = g.game.reposition(me,g.moving_id,cell) if moving else g.game.buy(me,g.selected_kind,cell,g.placement_rot,g.placement_density)
	if message != "": g._deny(message)
	else:
		g.options.record_edit(g, before)
		g.sound.play_effect("place" if moving else "recruit")
		if not moving and not g.game.armies[me].is_empty():
			g.metrics.action(g, "first_recruit")
			var company: Dictionary = g.game.armies[me].back()
			g.preview = g.NO_CELL
			if not g.options.direct_recruit(g) and g.game.can_rotate_company(me, company):
				g._notify("已部署 · 点选部队，再点旋转")

func _direct_flag(g, local: Vector2) -> int:
	var closest := -1
	var best := INF
	for id in g.flags:
		var box: Rect2 = g.flags[id]
		if not box.has_point(local): continue
		var d := box.get_center().distance_squared_to(local)
		if d < best:
			best = d
			closest = id
	return closest

func unit_at(g, local: Vector2, side = 0) -> int:
	var direct := _direct_flag(g, local)
	if direct >= 0:
		var hit = g.game.fighter(direct)
		return direct if hit.side == side and (side == g._my_side() or not hit.company.concealed) else -1
	var closest = -1
	var distance = INF
	for id in g.flags:
		var tag = g.flags[id]
		# Keep a 44-pixel touch height without letting padding cover a nearby flag.
		if not tag.grow(g._flag_padding(tag.size.y)).has_point(local): continue
		var target = g.game.fighter(id)
		if target.side != g._my_side() and target.company.concealed: continue
		if target.side != side: continue
		var d = tag.get_center().distance_to(local)
		if d < distance:
			closest = id
			distance = d
	if closest >= 0: return closest
	distance = 12.0
	for m in g.game.sim.men:
		if g.game.fighters[m.unit].side != side or (side != g._my_side() and g.game.sim.army[m.unit].concealed): continue
		if m.hp <= 0 or g.game.sim.army[m.unit].routed >= 0: continue
		var d = g.project(g._man_pos(m)).distance_to(local)
		if d < distance:
			closest = g.game.fighters[m.unit].id
			distance = d
	return closest

func attack_at(g, local: Vector2) -> int:
	# Keep the empty ground behind a formation clickable even at full zoom-out.
	var direct := _direct_flag(g, local)
	if direct >= 0:
		var hit = g.game.fighter(direct)
		return direct if hit.side != g._my_side() and not hit.company.concealed else -1
	var selected = g.game.fighter(g.selected_id)
	if not selected.is_empty() and selected.company.kind in ["catapult", "cannon"] and g.game.sim.policy:
		for s in g.game.sim.policy.structures:
			if not s.alive or s.side == g._my_side(): continue
			var a: Vector2 = g.project(s.rect.position)
			var b: Vector2 = g.project(s.rect.end)
			if Rect2(a, b - a).abs().grow(6.0).has_point(local):
				return g.game.sim.policy.target_for_structure(int(s.id))
	var closest = -1
	var best = maxf(4.0, 12.0 * g._battle_scale())
	for f in g.game.fighters:
		if not g.game.sim.targetable(f.company) or (f.side != g._my_side() and f.company.concealed): continue
		var d = g.project(g._company_pos(f)).distance_to(local)
		for m in f.company.men:
			if m.hp > 0: d = minf(d,g.project(g._man_pos(m)).distance_to(local))
		if d < best:
			best = d
			closest = f.id if f.side != g._my_side() else -1
	var sheep_id: int = preload("res://src/wildlife_view.gd").pick(g, local, best)
	return sheep_id if sheep_id >= 0 else closest

func issue(g, local: Vector2, enemy_id: int, pursuit := false):
	if g.tutorial.lesson and g.tutorial.lesson.stage == "charge":
		if not g.tutorial.coach_check_drop(g, g.selected_id, g.unproject(local), enemy_id):
			return
	var f = g.game.fighter(g.selected_id)
	if f.is_empty() or f.company.routed >= 0: return
	var guard: bool = pursuit and can_guard(g, f)
	if guard:
		var target: Dictionary = g.game.fighter(enemy_id)
		if target.is_empty() or target.company.kind != "rider" or target.company.routed >= 0:
			g._deny("请选择未溃退的近战骑队 · 未耗体力")
			return
	var append: bool = not guard and (pursuit or appending_route(g))
	if append and not (tail_drag_valid(g, f) if g.pressed_key == "route_tail" else can_pursue_route(g, f)):
		g._deny("原路线已结束 · 未耗体力")
		return
	if f.get("special", "") == "mirage":
		g._deny("幻象自动行动，无法指挥 · 未耗体力")
		return
	if enemy_id < 0 and g.game.sim.features and g.game.sim.features.blocked(g.unproject(local)):
		g._deny("建筑不可通行 · 未耗体力")
		return
	if enemy_id < 0 and not g.game.BATTLEFIELD.has_point(g.unproject(local)):
		g._deny("超出战场边界 · 未耗体力")
		return
	if f.company.evade_ticks > 0 and not f.company.skirmish:
		g._deny("自动撤离中 · 未耗体力")
		return
	# Network orders are judged against the agreed application tick in Model.order.
	if not g.duel and enemy_id < 0 and g.game.sim.will_drop_move(f.unit):
		g._deny("近敌威胁，暂不能移动 · 未耗体力")
		return
	var structure_target: bool = g.game.is_structure_target(enemy_id)
	if structure_target:
		var s: Dictionary = g.game.sim.policy.from_target(enemy_id)
		if f.company.kind not in ["catapult", "cannon"]:
			g._deny("仅工程器械可锁定国策建筑 · 未耗体力")
			return
		if s.is_empty() or not s.alive or s.side == f.side:
			g._deny("建筑已被摧毁 · 未耗体力")
			return
	elif enemy_id >= 0 and g.game.wildlife.animal(enemy_id).is_empty() and not g.game.sim.targetable(g.game.fighter(enemy_id).company):
		var ec = g.game.fighter(enemy_id).company
		g._deny("目标溃退保护中 · 未耗体力" if ec.routed >= 0 and ec.alive > 0 else "目标已退场 · 未耗体力")
		return
	if g.duel:
		if not g.duel.clock.can_order():
			g._deny("等待同步开战")
			return
		g.metrics.action(g, "first_order_request")
		g.duel.clock.submit(g.link, g.selected_id, g.unproject(local), append, enemy_id, guard)
		return
	var previous_run_up: Array = []
	for m in f.company.men:
		previous_run_up.append(m.run_up)
	var previous = {"id":g.selected_id,"orders":f.company.orders.duplicate(),"focus":f.company.focus,"guard_target":g.game.sim.guard_target(f.company),
		"retreat_hold":f.company.retreat_hold,"structure":g.game.sim.policy.locked_structure(f.unit) if g.game.sim.policy else -1,
		"regrouping":f.company.regrouping,"regroup_point":f.company.regroup_point,"regroup_ticks":f.company.regroup_ticks,"regroup_ready_ticks":f.company.regroup_ready_ticks,
		"charge_through_ticks":f.company.charge_through_ticks,"charge_through_dir":f.company.charge_through_dir,
		"charge_turn_ticks":f.company.charge_turn_ticks,"charge_turn_dir":f.company.charge_turn_dir,
		"charging":f.company.charging,"run_up":previous_run_up}
	if g.game.order(0, g.selected_id, g.unproject(local), append, enemy_id, guard):
		g.metrics.action(g, "first_order")
		g.sound.play_effect("target" if enemy_id >= 0 else "order")
		if g.paused: g.undo_orders.append(previous)
		g.notice_time = 0
	else:
		g._deny("体力不足 · 回复中" if g.game.cp[0] <= 0 else ("已锁定该目标" if enemy_id >= 0 else "目标过近"))

# Only the next press in the former purchase slot can be a repeated tap.
var _buy_until := 0
var _buy_area := Rect2()

func button_at(g, local: Vector2) -> String:
	for key in g.buttons:
		if g.buttons[key].has_point(local): return key
	return ""

func _book_swipe(g, local: Vector2) -> bool:
	var delta: Vector2 = local - g.origin
	if absf(delta.x) < 34.0 or absf(delta.x) < absf(delta.y) * 1.4:
		return false
	if g.book.turn_page(-1 if delta.x > 0.0 else 1):
		g._command("book_page_%d" % g.book.page)
	return true

func can_drop_unit(g, local: Vector2) -> bool:
	if g.game.phase != "battle" or not g.renderer.unit_view(g).has_point(local): return false
	if g.renderer.panel_at(local): return false
	var key = button_at(g, local)
	# A quick drag may end before the hidden ribbon has redrawn.
	return key == "" or (g.renderer.dragging_order(g) and key in ["book", "policies", "battle_stats", "toggle_flags", "mini_map", "toggle_marks", "tools_fold", "tools_unfold"])

func cancel(g):
	_drag_tail = null
	_pursuit_tail = null
	_pursuit_target = -1
	g.renderer.ribbon.reset()
	g.policies.cancel()
	g.touches.clear()
	g.moving_id = -1
	g.hover_cell = g.NO_CELL
	g.gesture = ""
	g.pressed_key = ""
	g.pressed_unit = -1
	g.moved = false
	g.queue_redraw()

func deploy_drag_held(g) -> bool:
	return g.game.phase == "deploy" and not g.touches.is_empty() and g.gesture in ["card", "reposition"]

func press(g, id: int, local: Vector2, right = false):
	# The first pointer owns a recruitment or reposition gesture until release.
	# Do not let a second finger or mouse button turn it into a pinch or tap.
	if deploy_drag_held(g): return
	g.renderer.card_hint_left = 0.0
	g.renderer.ribbon.reset()
	g.effects.cancel_camera(g)
	g.touches[id] = local
	if g.touches.size() > 1:
		_drag_tail = null
		_pursuit_tail = null
		g.policies.cancel()
		g.gesture = "blocked"
		g.moving_id = -1
		g.pressed_key = ""
		if not g.renderer.disabled_tool_at(g.origin) and not g.renderer.disabled_tool_at(local) and g.touches.size() == 2 and g.dialog == "" and not g.settings_open and not g.tutorial.uses_overlay() and (g.tutorial.lesson == null or g.tutorial.lesson.coach_step == "") and not (g.duel and g.online_panel.blocks(g)):
			if g.game.phase in ["battle", "deploy"] and g.field.has_point(g.origin) and g.field.has_point(local):
				g.gesture = "pinch"
			elif g._on_map() and g.world.can_navigate() and g.world.area(g).has_point(g.origin) and g.world.area(g).has_point(local):
				g.gesture = "pinch"
		g.queue_redraw()
		return
	g.origin = local
	g.drag_point = local
	g.pressed_key = button_at(g, local)
	if right or g.pressed_key not in ["","route_append"] or not picking_pursuit(g):
		_pursuit_tail = null
	var repeated := Time.get_ticks_msec() < _buy_until and _buy_area.has_point(local)
	_buy_until = 0
	if repeated and g.pressed_key == "start":
		g.gesture = "blocked"
		g.pressed_key = ""
		g._notify("已部署，可撤销或继续招募")
		return
	if g.tutorial.uses_overlay():
		g.tutorial.press(g, local)
		g.queue_redraw()
		return
	if g.tutorial.lesson and g.tutorial.lesson.stage == "charge" and g.tutorial.coach_press(g, local):
		g.queue_redraw()
		return
	var locator = g._locator_at(local) if g.dialog == "" and g.game.phase == "battle" else -1
	if g.settings_open or g.dialog != "" or (g.duel and g.online_panel.blocks(g)):
		g.gesture = "button" if g.pressed_key != "" else "blocked"
	elif g.buttons.has("camp_menu") and g.home.a_menu.drawer and g.pressed_key == "":
		g.gesture = "dismiss_menu"
	elif g.pressed_key == "" and not g.policies.pending(g) and g.renderer.disabled_tool_at(local):
		g.gesture = "blocked"
		if not g.game.supports_rotation: g._deny("战役中阵型和朝向固定")
		elif g.duel and g.duel.locked: g._deny("阵容已锁定")
		elif g.tutorial.lesson: g._deny("教学中暂不可用")
		else: g._deny("请先预部署或选中本回合的新兵")
	elif g.pressed_key == "" and g.renderer.panel_at(local):
		g.gesture = "blocked"
	elif right:
		g.gesture = "pan" if g.field.has_point(local) and g.game.phase in ["battle", "deploy"] else "blocked"
	elif g.pressed_key == "menu":
		g.gesture = "button"
	elif g.pressed_key == "route_append" and can_guard(g, g.game.fighter(g.selected_id)):
		g.pressed_unit = g.selected_id
		g.gesture = "blocked" if picking_pursuit(g) else "guard_pick"
	elif g.pressed_key == "route_append" and can_pursue_route(g, g.game.fighter(g.selected_id)):
		g.pressed_unit = g.selected_id
		# Sliding off the cancel button must never send a paid order.
		g.gesture = "blocked" if picking_pursuit(g) else "unit"
	elif picking_pursuit(g) and can_drop_unit(g,local):
		_pursuit_target = unit_at(g,local,1-g._my_side())
		g.pressed_unit = unit_at(g,local,g._my_side())
		if _pursuit_target < 0 and g.pressed_unit >= 0 and g.game.fighter(g.pressed_unit).company.routed < 0:
			_pursuit_tail = null
			g.gesture = "unit"
		else:
			g.gesture = "pursuit"
	elif g.policies.pending(g):
		g.gesture = "policy"
		g.policies.cards.press(g,local)
	elif g.policies.editing and (g.field.has_point(local) or g.pressed_key == "site_token"):
		g.gesture = "site"
		g.policies.press(g,local)
	elif g.pressed_key != "":
		g.gesture = "card" if g.pressed_key.begins_with("kind_") else "button"
	elif g._on_map():
		g.gesture = "atlas" if g.world.can_navigate() and g.world.area(g).has_point(local) else "blocked"
	elif locator >= 0:
		g.pressed_unit = locator
		g.gesture = "locator"
	elif g.duel and (g.duel.failed != "" or (g.game.phase == "deploy" and g.duel.locked)):
		g.gesture = "spectate" if g.duel.failed == "" and g.field.has_point(local) and g.dialog == "" else "blocked"
	elif g.pressed_key == "" and route_tail_at(g, g.game.fighter(g.selected_id), local):
		g.pressed_unit = g.selected_id
		g.pressed_key = "route_tail"
		_drag_tail = g.game.fighter(g.selected_id).company.orders.back()
		g.gesture = "unit"
	elif g.dialog == "" and (g.field.has_point(local) or can_drop_unit(g, local) or (g.game.phase == "deploy" and g.deploy_tags.values().any(func(entry): return Rect2(entry[1]).has_point(local)))):
		if g.game.phase == "deploy":
			g.pressed_unit = deploy_pick(g,local,g._my_side())
			g.gesture = "reposition" if g.pressed_unit >= 0 else "place"
		elif g.game.phase == "battle":
			g.pressed_unit = -1 if g.flow.replaying else unit_at(g, local, g._my_side())
			g.gesture = "unit" if g.pressed_unit >= 0 else "ground"
			if g.pressed_unit >= 0 and g.game.fighter(g.pressed_unit).company.routed >= 0:
				g.gesture = "blocked"
				g._deny("重整后可指挥 · 未耗体力")
	g.queue_redraw()

func motion(g, id: int, local: Vector2):
	if not g.touches.has(id): return
	var old: Vector2 = g.touches[id]
	g.touches[id] = local
	if g.gesture == "policy":
		g.policies.cards.motion(g,local)
		return
	if g.gesture == "site":
		g.moved = g.moved or local.distance_to(g.origin) >= g.TAP_SLOP
		g.policies.motion(g,local)
		return
	if g.gesture == "pinch":
		var other: Vector2 = g.touches.values()[1 if g.touches.keys()[0] == id else 0]
		var center = (old+other)/2
		var factor = local.distance_to(other) / maxf(old.distance_to(other), 1)
		if g._on_map():
			g.world.magnify(g, factor, center, (local - old) / 2)
			g.queue_redraw()
		else:
			g._zoom(factor, center)
			g._pan((local-old)/2)
		return
	if g.gesture == "button":
		# A horizontal drag in the book turns pages, even when it began on a
		# unit card. Consume it after the threshold so it cannot also pick.
		if not g.moved and g.dialog == "book" and _book_swipe(g, local):
			g.moved = true
			g.gesture = "book_swipe"
			g.queue_redraw()
			return
		# Permit finger drift inside a control, cancel permanently after sliding off.
		if not g.moved and button_at(g, local) != g.pressed_key:
			g.moved = true
			g.queue_redraw()
		return
	if g.gesture == "blocked" and g.dialog == "book":
		if _book_swipe(g, local):
			g.moved = true
			g.gesture = "book_swipe"
			g.queue_redraw()
		return
	if not g.moved and g.origin.distance_to(local) < g.TAP_SLOP: return
	if g.game.phase == "deploy" and g.gesture in ["place", "spectate"]:
		g.moved = true
		g.deploy_overview = false
		g._pan(local - old)
		return
	if g.gesture == "atlas" and g._on_map():
		g.moved = true
		g.world.pan(g,local-old)
		g.queue_redraw()
		return
	if not g.moved and g.gesture == "card":
		g._clear_selection()
		g.selected_kind = g.pressed_key.get_slice("_",1).to_int()
	if not g.moved and g.gesture == "reposition":
		g._clear_selection()
		var me: int = g._my_side()
		var company = g.game.find_company(me,g.pressed_unit)
		if company.is_empty() or company.round != g.game.round_no:
			g.gesture = "blocked"
			g._deny("旧部队位置已锁定")
		else:
			g.moving_id = g.pressed_unit
			g.selected_kind = company.kind
			g.grab_delta = g.game.center(me, company.kind, company.cell, drag_rot(g), drag_density(g)) - g.unproject(g.origin)
	g.moved = true
	g.drag_point = local
	match g.gesture:
		"card","reposition": g.hover_cell = drop_cell(g, local)
		"unit":
			g.inspected_enemy = -1
			g.selected_id = g.pressed_unit
		"pan","ground","locator","pursuit": g._pan(local-old)
	g.queue_redraw()

func release(g, id: int, local: Vector2, canceled = false):
	if not g.touches.has(id): return
	if canceled:
		cancel(g)
		return
	if g.gesture != "pinch" and not g.moved and local.distance_to(g.origin) >= g.TAP_SLOP: motion(g, id, local)
	g.touches.erase(id)
	if not g.touches.is_empty():
		g.gesture = "blocked"
		return
	if not g.moved and g.gesture in ["button", "card", "unit"] and button_at(g, local) == g.pressed_key:
		show_card_hint(g, local)
	var arm_tail = null
	match g.gesture:
		"dismiss_menu":
			if not g.moved and g.home.a_menu.drawer and button_at(g, local) == "": g._command("camp_menu")
		"lesson_drag":
			g.tutorial.release(g, local)
		"site":
			g.policies.release(g,local)
		"policy":
			g.policies.choose(g,g.policies.cards.release(g,local))
		"atlas":
			if not g.moved and g._on_map(): g.world.tap(g,local)
		"locator":
			var f = g.game.fighter(g.pressed_unit)
			if not g.moved and not f.is_empty() and f.company.alive > 0:
				g._pan(g.field.get_center()-g.project(g._company_pos(f)))
				g.sound.play_effect("select")
		"button","card":
			if g.gesture == "card" and g.moved: drop_card(g, local)
			elif g.gesture == "card" and button_at(g, local) == g.pressed_key: tap_card(g)
			elif not g.moved and button_at(g, local) == g.pressed_key:
				var buying: bool = g.pressed_key == "buy"
				var me: int = g._my_side() if buying else 0
				var count: int = g.game.armies[me].size() if buying else 0
				if buying: _buy_area = g.buttons.buy
				g._command(g.pressed_key)
				if buying and g.game.armies[me].size() > count:
					_buy_until = Time.get_ticks_msec() + 300
		"reposition":
			if g.moved: drop_card(g, local)
			else: plan(g, local)
		"place":
			if not g.moved: plan(g, local)
		"unit":
			g.inspected_enemy = -1
			if g.game.fighter(g.pressed_unit).company.routed >= 0:
				g.selected_id = -1
			elif g.moved:
				if can_drop_unit(g, local): issue(g, local, drag_target(g, local))
				else: g._deny("指令取消 · 未耗体力")
			elif g.pressed_key == "route_tail":
				pass # A tap on the endpoint keeps the route selected.
			elif g.pressed_key == "route_append":
				var rider: Dictionary = g.game.fighter(g.selected_id)
				if not can_pursue_route(g,rider):
					g._deny("原路线已结束 · 未耗体力")
				elif g.game.cp[g._my_side()] <= 0:
					g._deny("追击还需 1 点体力 · 原路线不变")
				else:
					g.notice_time = 0
					arm_tail = rider.company.orders.back()
			else:
				g.selected_id = -1 if g.selected_id == g.pressed_unit else g.pressed_unit
				g.sound.play_effect("select" if g.selected_id >= 0 else "back")
				g.notice_time = 0
				if g.selected_id >= 0:
					g._notify(g.game.fighter(g.selected_id).company.name)
		"guard_pick":
			var guard_unit: Dictionary = g.game.fighter(g.pressed_unit)
			if not g.moved and button_at(g,local) == "route_append" and can_guard(g,guard_unit):
				if g.game.cp[g._my_side()] <= 0:
					g._deny("迎击需要 1 点体力 · 回复中")
				else:
					g.notice_time = 0
					arm_tail = guard_unit.company
		"pursuit":
			if not g.moved and can_drop_unit(g,local):
				var enemy: Dictionary = g.game.fighter(_pursuit_target)
				if not picking_pursuit(g):
					g._deny("原路线已结束 · 未耗体力")
				elif enemy.is_empty():
					g._notify("已取消选敌 · 原指令不变")
				elif enemy.company.concealed or not g.game.sim.targetable(enemy.company):
					g._deny("目标不可用 · 未耗体力")
				else:
					issue(g,local,_pursuit_target,true)
		"ground":
			if not g.moved and g.field.has_point(local):
				var enemy = g.game.fighter(unit_at(g, local, 1 - g._my_side()))
				g.inspected_enemy = enemy.id if not enemy.is_empty() and enemy.company.routed < 0 and not enemy.company.concealed and enemy.id != g.inspected_enemy else -1
				g.notice_time = 0
				if g.inspected_enemy >= 0:
					g.selected_id = -1
					g.sound.play_effect("select")
					g._notify(enemy.company.name)
	cancel(g)
	_pursuit_tail = arm_tail

func show_card_hint(g, local: Vector2) -> void:
	if g.dialog != "" or g.settings_open or g.pressed_key.is_empty(): return
	var key: String = g.pressed_key
	var name := ""
	if g.game.phase == "deploy" and key.begins_with("kind_"):
		name = g.game.unit(key.get_slice("_", 1).to_int()).name
	elif g.game.phase == "battle" and (key.begins_with("company_") or key.begins_with("unit_name_") or (key.begins_with("stack_") and key != "stack_types")):
		var f: Dictionary = g.game.fighter(key.get_slice("_", 2 if key.begins_with("unit_name_") else 1).to_int())
		if not f.is_empty(): name = g.policy_field.NAMES.get(f.get("special", ""), g.game.unit(f.kind).name)
	if not name.is_empty():
		g.renderer.show_card_hint(g, name, local, g.buttons[key])

func handle(g, event):
	if g.connecting or g.in_result_hold(): return
	if deploy_drag_held(g):
		if event is InputEventKey: return
		# Left and right mouse buttons share pointer ID -1. Only the left
		# release may finish a deployment drag; wheel zoom must wait as well.
		if event is InputEventMouseButton and event.button_index != MOUSE_BUTTON_LEFT: return
	if g.duel and g.online_panel.blocks(g):
		if event is InputEventKey:
			if event.pressed and event.keycode == KEY_ESCAPE and g.online_panel.opened: g._command("report_back")
			return
		if event is InputEventMouseButton and event.button_index != MOUSE_BUTTON_LEFT: return
	if event is InputEventScreenTouch:
		if event.pressed: g._press(event.index, g.to_local(event.position))
		else: g._release(event.index, g.to_local(event.position), event.canceled)
	elif event is InputEventScreenDrag:
		g._motion(event.index, g.to_local(event.position))
	elif event is InputEventMouse and event.device == InputEvent.DEVICE_ID_EMULATION:
		return
	elif event is InputEventMouseButton:
		var local = g.to_local(event.position)
		if event.button_index in [MOUSE_BUTTON_LEFT,MOUSE_BUTTON_RIGHT]:
			if event.pressed: g._press(-1, local, event.button_index == MOUSE_BUTTON_RIGHT)
			else: g._release(-1, local)
		elif event.pressed and g.dialog == "book":
			if event.button_index == MOUSE_BUTTON_WHEEL_UP and g.book.turn_page(-1):
				g._command("book_page_%d" % g.book.page)
			elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN and g.book.turn_page(1):
				g._command("book_page_%d" % g.book.page)
		elif event.pressed and not g.settings_open and g._on_map() and g.world.can_navigate():
			g.world.magnify(g,1.18 if event.button_index == MOUSE_BUTTON_WHEEL_UP else 1/1.18,local)
			g.queue_redraw()
		elif event.pressed and not g.settings_open and not g.tutorial.uses_overlay() and (g.tutorial.lesson == null or g.tutorial.lesson.coach_step == "") and g.game.phase in ["battle", "deploy"] and g.dialog == "" and g.field.has_point(local):
			g.effects.cancel_camera(g)
			if event.button_index == MOUSE_BUTTON_WHEEL_UP: g._zoom(1.15,local)
			elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN: g._zoom(1/1.15,local)
	elif event is InputEventMouseMotion:
		if not deploy_drag_held(g):
			g.renderer.ribbon.hover(g, g.to_local(event.position))
			g.room.hover(g, g.to_local(event.position))
		g._motion(-1, g.to_local(event.position))
	elif event is InputEventKey and event.pressed and not event.echo and g.touches.is_empty():
		if event.keycode == KEY_ESCAPE and picking_pursuit(g):
			cancel(g)
			return
		if g.tutorial.uses_overlay():
			if event.keycode == KEY_ESCAPE: g._command("close" if g.dialog == "upgrade" else "lesson_exit")
			elif event.keycode in [KEY_SPACE, KEY_ENTER, KEY_KP_ENTER]:
				if g.dialog == "upgrade": g._command("confirm_upgrade")
				elif g.tutorial.lesson.stage == "ready": g._command("lesson_start")
				elif g.tutorial.lesson.stage == "review": g._command("lesson_next")
				elif g.tutorial.lesson.stage == "upgrade": g._command("upgrade")
				elif g.tutorial.lesson.stage == "won": g._command("lesson_quick")
				elif g.tutorial.lesson.stage == "lost": g._command("lesson_exit")
			return
		if g.settings_open:
			if event.keycode == KEY_ESCAPE: g._command("settings_close")
			return
		if g.home.a_menu.name_action:
			if event.keycode == KEY_ESCAPE: g._command("home_name_cancel")
			return
		if g.dialog in ["policies", "replay_menu"]:
			if event.keycode == KEY_ESCAPE: g._command("close")
			return
		if g.buttons.has("camp_menu") and g.home.a_menu.drawer:
			if event.keycode == KEY_ESCAPE: g._command("camp_menu")
			return
		if g.home.notice_open:
			if event.keycode in [KEY_ENTER,KEY_KP_ENTER,KEY_SPACE]: g._command("notice_confirm")
			return
		if g.policies.pending(g) and g.dialog == "":
			if event.keycode in [KEY_1,KEY_2,KEY_3]:
				g.policies.cards.selected = event.keycode - KEY_1
				g.queue_redraw()
			elif event.keycode in [KEY_SPACE,KEY_ENTER,KEY_KP_ENTER]:
				g.policies.choose(g,g.policies.cards.selected)
			elif event.keycode == KEY_ESCAPE: g._command("menu")
			return
		if g.dialog == "book":
			if event.keycode in [KEY_ESCAPE,KEY_B]: g._command("book_close")
			elif event.keycode in [KEY_LEFT,KEY_A] and g.book.turn_page(-1):
				g._command("book_page_%d" % g.book.page)
			elif event.keycode in [KEY_RIGHT,KEY_D] and g.book.turn_page(1):
				g._command("book_page_%d" % g.book.page)
			elif event.keycode == KEY_TAB and not g.book.rules and not g.book.sites_mode and not g.book.choosing:
				g._command("book_swap")
			return
		if g.dialog in ["daily", "honors", "history", "support"]:
			if event.keycode == KEY_ESCAPE:
				g._command({"daily": "daily_back", "honors": "honor_back", "history": "history_back", "support": "support_close"}[g.dialog])
			return
		if g.dialog == "ranks":
			if event.keycode == KEY_ESCAPE: g._command("rank_back")
			return
		if g.dialog == "" and g.battle_stats_open and event.keycode == KEY_ESCAPE:
			g._command("battle_stats_close")
			return
		if g.flow.replaying and event.keycode == KEY_ESCAPE:
			g._command("replay_exit")
			return
		if g._on_map():
			if event.keycode == KEY_ESCAPE: g._command("realm_stay" if g.world.confirm else "realm_exit")
			return
		if event.keycode == KEY_F9 and OS.is_debug_build() and g.game.phase == "battle":
			g.renderer.debug_view.toggle()
			g.queue_redraw()
			return
		if event.keycode == KEY_B and g.dialog == "" and g.buttons.has("book"):
			g._command("book")
			return
		if event.keycode == KEY_R and g.dialog == "" and g.game.phase == "deploy" and not g.tutorial.lesson:
			g._command("rotate")
			return
		if event.keycode == KEY_D and g.dialog == "" and g.game.phase == "deploy" and not g.tutorial.lesson:
			g._command("density")
			return
		if g.game.phase == "opening":
			if event.keycode == KEY_ESCAPE:
				if not g.room.active: g._command("back_room")
				else: g._command("home" if g.room.picker.is_empty() else "room_close")
			elif event.keycode == KEY_SPACE and g.room.active and g.room.picker.is_empty():
				if g.home.mode == "": g._command("mode_ai")
				elif g.home.mode == "ai": g._command("room_continue")
			return
		if event.keycode == KEY_ESCAPE:
			if g.dialog != "": g._command("close")
			elif g.selected_id >= 0 or g.inspected_enemy >= 0 or g.preview != g.NO_CELL: g._command("cancel")
			else: g._command("menu")
		elif event.keycode == KEY_SPACE and g.dialog == "":
			if g.game.phase == "deploy": g._command("buy" if g.preview != g.NO_CELL else "start")
			elif g.game.phase == "battle" and not g.tutorial.coach_blocks_pause(g): g._command("pause")
			elif g.flow.daily_active: g._command("daily_retry")
			elif g.world and not g.game.match_over: g._command("next")
