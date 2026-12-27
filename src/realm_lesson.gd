extends "res://src/realm_view.gd"

# A separate map and store keep all campaign callbacks and checkpoints local.
enum Step { CAPITAL, GUARD, REBEL, BALANCE, MARCH, DONE }
var progress_saved := true
var step := Step.CAPITAL
var destination := -1
var balance := 0
var missed := false

func _init(g) -> void:
	super(Store.new(""))
	effect_requested.connect(g.sound.play_effect)
	r.rng.seed = 1221
	r.start_ember(0, 1, true)
	# Fund the guided negotiation independently from campaign difficulty.
	r.money[r.player] = maxi(r.money[r.player], r.Opening.price(r) + 100)
	zoom = 7.2
	focus(g, r.selected)

# Keep the highlighted sites within reach, even after a pinch or drag.
func pan(_g, _delta: Vector2) -> void:
	pass

func magnify(_g, _k: float, _at: Vector2, _drag: Vector2 = Vector2.ZERO) -> void:
	pass

func _goal() -> int:
	match step:
		Step.CAPITAL: return r.capitals[r.player]
		Step.GUARD: return r.guard
		Step.REBEL: return r.rebel
		Step.MARCH: return destination if r.target < 0 else -1
	return -1

func _target_box(g, site: int) -> Rect2:
	var box := Rect2(pos(g, site) - Vector2(24, 24), Vector2(48, 48))
	if banners.has(site):
		box = box.merge(banners[site].grow(4))
	if movement.hitboxes.has(site):
		box = box.merge(movement.hitboxes[site][0].grow(4))
	return box

func tap(g, point: Vector2) -> void:
	var site := _goal()
	if not can_navigate() or site < 0 or not area(g).has_point(point):
		return
	if not _target_box(g, site).has_point(point) and _city_at(g, point) != site:
		missed = true
		return
	missed = false
	if step == Step.CAPITAL:
		_select(g, site)
		step = Step.GUARD
		effect_requested.emit("select")
	else:
		# Banners, roofs and labels all refer to the same highlighted site.
		super.tap(g, pos(g, site))

func finished() -> bool:
	return step == Step.DONE and movement.dest < 0

func command(g, key: String) -> void:
	if auto_battle or step == Step.DONE:
		return
	if confirm:
		if key == "realm_stay":
			confirm = false
		elif key == "realm_lesson_home":
			g._leave_world()
		return
	if intel:
		if key in ["realm_cancel", "realm_exit"]:
			super.command(g, key)
		elif step == Step.GUARD and key == "realm_enlist":
			super.command(g, key)
			if r.owner[r.guard] == r.player:
				step = Step.REBEL
		elif step == Step.REBEL and key == "realm_auto":
			super.command(g, key)
		return
	if replenish or r.strategy_due:
		if key in ["realm_replenish_yes", "realm_replenish_no"] or key.begins_with("realm_strategy_"):
			super.command(g, key)
		return
	if key == "realm_exit":
		confirm = true
	elif step == Step.BALANCE and key == "realm_day":
		var before: int = r.money[r.player]
		super.command(g, key)
		balance = r.money[r.player] - before
		_prepare_march(g)
	elif step == Step.MARCH and r.target == destination and key in ["realm_cancel", "realm_move"]:
		super.command(g, key)
		if r.selected == destination:
			step = Step.DONE

func advance_auto(g):
	super.advance_auto(g)
	if not auto_battle:
		step = Step.BALANCE

func _prepare_march(g) -> void:
	# Even a total loss must leave a playable final exercise in the practice map.
	if r.forces(r.player) == 0:
		r.Opening._set_army(r, r.capitals[r.player], [r.starter(r.player)[0]])
	for site in r.owner.size():
		if r.owner[site] != r.player or r.remaining(site) == 0:
			continue
		for neighbor in r.paths[site]:
			if r.owner[neighbor] == r.player and r.valid(site, neighbor):
				_select(g, site)
				destination = neighbor
				offset += (pos(g, site) - pos(g, destination)) * 0.5
				step = Step.MARCH
				return

func draw(g) -> void:
	if intel or auto_battle:
		_briefing(g)
		return
	super.draw(g)
	if finished():
		_summary(g)

func _hud(g) -> void:
	_ledger(g, r.owner.count(r.player), r.forces(r.player))
	if finished():
		return
	var goal := _goal()
	if goal >= 0 and can_navigate():
		var box := _target_box(g, goal)
		var ink := Color("372616")
		g.draw_rect(box, ink, false, 5)
		g.draw_rect(box, g.GOLD, false, 3)
		var tip := Vector2(box.position.x - 5, box.get_center().y)
		var arrow := PackedVector2Array([tip, tip + Vector2(-12, -8), tip + Vector2(-12, 8), tip])
		g.draw_polyline(arrow, ink, 3)
		g.draw_colored_polygon(arrow.slice(0, 3), g.GOLD)
	var bounds := UI.content_bounds(g.w)
	var left := bounds.position.x + 8
	var top: float = g.h - FOOTER
	UI.Art.surface(g, UI.skin(g), Rect2(bounds.position.x, top, bounds.size.x, FOOTER), "panel")
	var slots := action_slots(g)
	var right := bounds.end.x - 8
	var title := ""
	var hint := ""
	match step:
		Step.CAPITAL:
			title = "战役教学 · 点金框内的首都，选中第一支军团"
			hint = "军旗上方的菱形是行动点，每军每天有 3 点。教学不占存档。"
		Step.GUARD:
			title = "点黑徽据点，查看守军"
			hint = "先平定家乡。黑徽守军欠饷，可以花金招抚，也可以交战。"
		Step.REBEL:
			title = "招抚成功！点红徽据点，查看叛军"
			hint = "已控制 %d 城。还剩 %d 点，够打一仗。第 3 日叛军会增援。" % [r.owner.count(r.player), r.remaining(r.selected)]
		Step.BALANCE:
			title = "已控制 %d 城 · 看日结余，点「下一日」" % r.owner.count(r.player)
			hint = "收入 %d 金 − 维护 %d 金，日结余 %+d 金。欠饷会减员。" % [r.income(r.player), r.upkeep(r.player), r.income(r.player) - r.upkeep(r.player)]
			right = slots[2].position.x - 6
			_a_button(g, "realm_day", slots[2], "下一日", true)
		Step.MARCH:
			title = "点金框内的我方空城" if r.target < 0 else "点「行军」，把军团调到邻城"
			hint = "国库 %+d 金。行动点已恢复到 3 点，行军花 1 点。" % balance
			if r.target >= 0:
				right = slots[1].position.x - 6
				_a_button(g, "realm_cancel", slots[1], "取消")
				_a_button(g, "realm_move", slots[2], "行军", true)
		Step.DONE:
			title = "军团正在行军"
			hint = "抵达后还可用 2 点发起一次交战。"
	g._text(left, top + 25, right - left, "%d / 5   ·   %s" % [mini(step + 1, 5), title], 16, g.GOLD)
	g._text(left, top + 48, right - left, "请点金框内的据点，其他位置不会消耗行动点。" if missed else hint, 13)

func _briefing(g) -> void:
	g.buttons.clear()
	g.draw_rect(Rect2(0, 0, g.w, g.h), SEA)
	var x: float = g.w / 2 - 250
	var y: float = g.h / 2 - 158
	var busy: bool = auto_battle != null
	var a: int = r.source if busy else r.selected
	var b: int = r.dest if busy else r.target
	var guard := step == Step.GUARD
	AT.chamfer(g, Rect2(x - 10, y - 8, 520, 332), 8, Color("0b151efc"), AT.CARD_BORDER, AT.BUTTON_HIGHLIGHT)
	g._text(x, y + 23, 500, "战前军情  ·  " + r.report_site(b), 18, g.GOLD)
	Intel.column(g, self, a, false, Rect2(x, y + 36, 246, 187))
	Intel.column(g, self, b, true, Rect2(x + 254, y + 36, 246, 187))
	if busy:
		g._text(x, y + 249, 500, "自动结算中  ·  已交战 %d 秒" % (auto_battle.tick / auto_battle.HZ), 15, g.GOLD)
		return
	var price: int = r.Opening.price(r)
	var tip := "招抚花 %d 金（守军价值两倍）和 1 点。" % price if guard else "红徽只能交战。这次花 2 点自动结算，正式战役也能手动布阵。"
	g._text(x, y + 249, 500, tip, 14)
	_a_button(g, "realm_cancel", Rect2(x + 24, y + 265, 208, 46), "返回地图")
	_a_button(g, "realm_enlist" if guard else "realm_auto", Rect2(x + 268, y + 265, 208, 46), "招抚 %d 金" % price if guard else "自动结算 · 2 点", true)

func _modal(g) -> void:
	if not confirm:
		super._modal(g)
		return
	g.buttons.clear()
	g.draw_rect(Rect2(0, 0, g.w, g.h), SHADOW)
	var x: float = g.w / 2 - 192
	var y: float = g.h / 2 - 88
	AT.chamfer(g, Rect2(x, y, 384, 176), 8, Color("0b151efc"), AT.CARD_BORDER, AT.BUTTON_HIGHLIGHT)
	g._text(x, y + 44, 384, "战役教学", 21, g.GOLD)
	g._text(x, y + 80, 384, "首次进入须完成教学。返回主菜单后需从头开始。", 14)
	_a_button(g, "realm_lesson_home", Rect2(x + 18, y + 110, 166, 46), "返回主菜单")
	_a_button(g, "realm_stay", Rect2(x + 200, y + 110, 166, 46), "继续教学", true)

func _summary(g) -> void:
	g.buttons.clear()
	g.draw_rect(Rect2(0, 0, g.w, g.h), SHADOW)
	var x: float = g.w / 2 - 218
	var y: float = g.h / 2 - 126
	AT.chamfer(g, Rect2(x, y, 436, 252), 8, Color("0b151efc"), AT.CARD_BORDER, AT.BUTTON_HIGHLIGHT)
	g._text(x, y + 40, 436, "战役教学完成", 22, g.GOLD)
	g._text(x, y + 73, 436, "第 2 日  ·  %d 城  ·  国库 %d 金" % [r.owner.count(r.player), r.money[r.player]], 16)
	g._text(x, y + 104, 436, "红徽叛军只守城，家乡须逐城平定。", 14)
	g._text(x, y + 130, 436, "第 6 日可跨境。夺下 120 城获胜，240 城一统。", 14)
	var hint := "教学已完成。正式启程后会自动保存战役。" if progress_saved else "教学记录保存失败，重启后可能需要重新教学。"
	g._text(x, y + 163, 436, hint, 13, g.DIM if progress_saved else g.RED)
	_a_button(g, "realm_lesson_continue", Rect2(x + 108, y + 186, 220, 46), "进入战役", true)
