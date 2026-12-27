extends RefCounted

const Frames = preload("res://src/unit_frames.gd")
const HISTORY_SECONDS = 5
const MAX_EVENTS = 240

var enabled := false
var _sim_id := 0
var _tick_seen := -1
var _companies := {}
var _men := {}
var _left := {}
var _events: Array = []

func toggle() -> void:
	enabled = not enabled
	_sim_id = 0
	_tick_seen = -1
	_companies.clear()
	_men.clear()
	_left.clear()
	_events.clear()

func _event(tick: int, unit: int, message: String) -> void:
	_events.append([tick, unit, message])
	if _events.size() > MAX_EVENTS:
		_events.pop_front()

func recent_events(unit: int, tick: int, hz := 15, limit := 4) -> Array:
	var found: Array = []
	for i in range(_events.size() - 1, -1, -1):
		var event: Array = _events[i]
		if event[1] != unit or tick - int(event[0]) > HISTORY_SECONDS * hz:
			continue
		found.push_front(event)
		if found.size() >= limit:
			break
	return found

func observe(g) -> void:
	if not enabled:
		return
	var sim = g.game.sim
	if sim == null:
		return
	if _sim_id != sim.get_instance_id() or _tick_seen > sim.tick:
		_sim_id = sim.get_instance_id()
		_tick_seen = -1
		_companies.clear()
		_men.clear()
		_left.clear()
		_events.clear()
	if _tick_seen == sim.tick:
		return
	_tick_seen = sim.tick
	for k in sim.army.size():
		var c = sim.army[k]
		var old: Dictionary = _companies.get(k, {})
		if not old.is_empty():
			if c.charge_through_ticks > 0 and int(old.through) == 0:
				_event(sim.tick, k, "贯阵开始 %s" % _arrow(c.charge_through_dir))
			if c.charge_through_ticks == 0 and int(old.through) > 0:
				_event(sim.tick, k, "贯阵结束，进入转身")
			if c.charge_turn_ticks == 0 and int(old.turn) > 0:
				_event(sim.tick, k, "转身结束，恢复接战")
			if c.target != int(old.target):
				_event(sim.tick, k, "军团目标 #%d → #%d" % [int(old.target), c.target])
			if c.focus != int(old.focus):
				_event(sim.tick, k, "持续锁定 #%d → #%d" % [int(old.focus), c.focus])
		_companies[k] = {"through": c.charge_through_ticks, "turn": c.charge_turn_ticks,
			"target": c.target, "focus": c.focus}
		var flips := 0
		var aim_changes := 0
		var run_up_resets := 0
		for m in c.men:
			if m.hp <= 0:
				continue
			var old_man: Dictionary = _men.get(m.id, {})
			var left: bool = Frames.facing_left(m, c, int(k >= sim.split), _left.get(m.id, null))
			if _left.has(m.id) and left != bool(_left[m.id]):
				flips += 1
			_left[m.id] = left
			if not old_man.is_empty():
				if m.aim != int(old_man.aim):
					aim_changes += 1
				if float(old_man.run_up) > 0.5 and m.run_up <= 0.0:
					run_up_resets += 1
			_men[m.id] = {"aim": m.aim, "run_up": m.run_up}
		if flips > 0:
			_event(sim.tick, k, "朝向翻转 ×%d" % flips)
		if aim_changes > 0:
			_event(sim.tick, k, "个人目标切换 ×%d" % aim_changes)
		if run_up_resets > 0:
			_event(sim.tick, k, "助跑清零 ×%d" % run_up_resets)

func _arrow(direction: Vector2) -> String:
	if direction.length_squared() < 0.0001:
		return "·"
	var arrows := ["→", "↘", "↓", "↙", "←", "↖", "↑", "↗"]
	return arrows[posmod(roundi(direction.angle() / (PI / 4.0)), 8)]

func _company_label(sim, index: int) -> String:
	if index < 0:
		return "无"
	return "%s#%d" % [sim.army[index].name, index]

func _representative(c):
	for m in c.men:
		if m.hp > 0:
			return m
	return null

func _branch(sim, c, m) -> String:
	if c.routed >= 0:
		return "溃逃 / 自动重整：普通接战与指令被跳过"
	if c.charge_through_ticks > 0:
		return "贯阵：剩 %.1fs，锁定 %s，不攻击" % [c.charge_through_ticks / float(sim.hz), _arrow(c.charge_through_dir)]
	if c.charge_turn_ticks > 0:
		return "贯阵转身：剩 %.1fs，70%% 速度，逐帧转向" % (c.charge_turn_ticks / float(sim.hz))
	if c.skirmish and (c.evade_ticks > 0 or not c.orders.is_empty()):
		return "骑射移动射击：%s" % ("自动风筝" if c.evade_ticks > 0 else "执行移动指令")
	if c.evade_ticks > 0:
		return "远程撤离：沿 escape_dir 移动，不攻击"
	if c.safe_ticks > 0 and not c.fallback and c.orders.is_empty():
		return "远程恢复待机：连续安全 %.1fs" % (c.safe_ticks / float(sim.hz))
	if not c.orders.is_empty():
		return "玩家 / AI 指令：%s，接敌不取消目的地" % ("攻击目标" if c.orders[0].target >= 0 else "前往 waypoint")
	if c.regrouping:
		return "移动整队：向 regroup_point 收拢"
	if c.fallback:
		return "远程近战反击：使用独立近战冷却"
	if c.focus >= 0:
		var target = sim.army[c.focus]
		return "focus 追击：%s" % ("保护期只追不打" if not sim.targetable(target) else "只选锁定军团成员")
	if m != null and m.aim >= 0:
		var target = sim.men[m.aim]
		var distance: float = m.pos.distance_to(target.pos)
		if distance <= c.reach:
			return "近身接战：距离 %.1f ≤ reach %.1f，停下攻击" % [distance, c.reach]
		var slot: Vector2 = m.slot - c.slot_center
		var formation_center: Vector2 = c.regroup_point if c.regrouping and c.orders.is_empty() else c.center
		var station: Vector2 = formation_center + c.axis * slot.x - c.axis.orthogonal() * slot.y
		if sim._can_pursue(c, target, station, -1):
			return "个人追击：aim#%d，距离 %.1f" % [m.aim, distance]
		return "阵位推进接管：aim 距离 %.1f，超出可追范围" % distance
	if c.searching:
		return "搜索最后已知位置：不读取隐匿敌军实时坐标"
	if c.target >= 0:
		return "军团阵位推进：advance_dir + 槽位弹簧"
	return "待机：无可见目标、指令或搜索点"

func _pose_name(index: int) -> String:
	if index < Frames.WALK:
		return "步行"
	if index == Frames.READY:
		return "预备"
	if index in [Frames.IDLE, Frames.IDLE + 1]:
		return "站立"
	if index in [Frames.HURT, Frames.BLOCK]:
		return "受击/格挡"
	if index >= Frames.FALL and index < Frames.MOBILE:
		return "倒地"
	if index >= Frames.WIND_UP and index < Frames.WIND_UP + Frames.WALK:
		return "举刀行军"
	if index >= Frames.MOBILE:
		return "移动攻击"
	return "攻击"

func _line(g, at: Vector2, width: float, value: String, size := 11, color := Color("e5eadf")) -> void:
	g.draw_string(g.font, at, value, HORIZONTAL_ALIGNMENT_LEFT, width, size, color)

func draw(g) -> void:
	if not enabled or g.game.phase != "battle" or g.tutorial.uses_overlay():
		return
	observe(g)
	var width := minf(590.0, g.w - 24.0)
	var selected: int = g.selected_id if g.selected_id >= 0 else g.inspected_enemy
	var fighter: Dictionary = g.game.fighter(selected) if selected >= 0 else {}
	var height := 286.0 if not fighter.is_empty() else 66.0
	height = minf(height, g.h - 84.0)
	var rect := Rect2(12, 72, width, height)
	g._panel(rect, Color("101815f2"), Color("607d6b"))
	var x := rect.position.x + 12
	var y := rect.position.y + 21
	if fighter.is_empty():
		_line(g, Vector2(x, y), width - 24, "决策透视 F9 · 点选一支军团查看本帧分支与近 5 秒事件", 12, Color("f0d69a"))
		_line(g, Vector2(x, y + 23), width - 24, "只读显示，不下令、不改模拟、不参与联机校验", 11, Color("a9bbb0"))
		return
	var sim = g.game.sim
	var c = fighter.company
	var m = _representative(c)
	_line(g, Vector2(x, y), width - 24, "决策透视 F9 · %s#%d · tick %d" % [c.name, fighter.unit, sim.tick], 13, Color("f0d69a"))
	y += 22
	_line(g, Vector2(x, y), width - 24, "分支：" + _branch(sim, c, m), 12, Color("a8e0b4"))
	y += 21
	var target_distance: float = c.center.distance_to(sim.army[c.target].center) if c.target >= 0 else -1.0
	_line(g, Vector2(x, y), width - 24, "target：%s · 阵心距 %.1f · reach %.1f" % [_company_label(sim, c.target), target_distance, c.reach])
	y += 20
	var focus_state := ""
	if c.focus >= 0:
		var focused = sim.army[c.focus]
		focus_state = "隐匿" if focused.concealed else ("溃退保护" if not sim.targetable(focused) else "可攻击")
	_line(g, Vector2(x, y), width - 24, "focus：%s · %s" % [_company_label(sim, c.focus), focus_state])
	y += 20
	if m != null:
		var aim_text := "无"
		if m.aim >= 0:
			aim_text = "#%d · 距离 %.1f" % [m.aim, m.pos.distance_to(sim.men[m.aim].pos)]
		_line(g, Vector2(x, y), width - 24, "士兵 #%d · aim：%s" % [m.id, aim_text])
		y += 20
		_line(g, Vector2(x, y), width - 24, "组织 %.1f/%.1f · 脱队半径 %.1f · run_up %.1f/%.0f" % [c.organization, c.organization_base, sim.detachment_radius(c), m.run_up, sim.RUN_UP])
		y += 20
		var memory: Dictionary = g.effects._poses.get(m.id, {})
		var pose_index := int(memory.get("pose", Frames.pose(m, c, sim.tick, sim.men)))
		_line(g, Vector2(x, y), width - 24, "moving=%s · face(%.2f, %.2f) · pose %d/%s" % [m.moving, m.face.x, m.face.y, pose_index, _pose_name(pose_index)])
		y += 22
	else:
		y += 62
	_line(g, Vector2(x, y), width - 24, "最近 5 秒事件", 11, Color("f0d69a"))
	var events := recent_events(fighter.unit, sim.tick, sim.hz)
	if events.is_empty():
		y += 20
		_line(g, Vector2(x, y), width - 24, "暂无记录", 11, Color("93a69b"))
	for event in events:
		y += 20
		_line(g, Vector2(x, y), width - 24, "%4.1fs  %s" % [float(event[0]) / sim.hz, event[2]], 11, Color("bac9bf"))
