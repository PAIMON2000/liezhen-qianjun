extends RefCounted

# 逻辑时间均用整数步。只允许在 step 内改变战局。
class Man:
	var id:int
	var unit:int
	var pos:Vector2
	var slot:Vector2
	var face:Vector2
	var hp:float
	var cool:int
	var melee_cool:int
	var hit:int = -100
	var swing:int = -100
	var swing_bash := false
	var burst_left := 0
	# Remaining ranged shots; -1 for melee/unlimited, 0 once finite ammo is spent.
	var ammo := -1
	var trampled_at := -100
	var died:int = -100
	var aim:int = -1
	var moving:bool
	var walking:float
	var pushed:Vector2
	var cell:int
	var link:int
	var run_up := 0.0
	var last_pos:Vector2
	var velocity := Vector2.ZERO
	# 被冲散后的短暂受冲速度（世界单位/秒），逐帧衰减，不是瞬移。
	var shove := Vector2.ZERO
	# >0 时用 SHOVE_RAMP 让初速从低到高，抵消冲击帧的突兀起速。
	var shove_warmup := 0
	var facing_at_start:Vector2
	var blocked_at := -100
	var move_from := Vector2.ZERO
	var stall_ticks := 0
	var hold_ticks := 0

class Order:
	var point:Vector2
	var target:int

	func _init(destination:Vector2, enemy:int = -1):
		point = destination
		target = enemy

	func destination(army:Array) -> Vector2:
		return army[target].center if target >= 0 else point

class Company:
	var concealed := false
	var reveal_until := 0
	var first:int = -1
	var touch:int = -1
	# Non-negative while out of combat. Only surviving soldiers can rally.
	var routed:int = -1
	var first_rout:int = -1
	var morale_base:int
	var early:int
	var first_dist:float
	var name:String
	var center:Vector2
	var axis:Vector2
	var target:int = -1
	var engaged:bool
	var men:Array[Man] = []
	var alive:int
	var total:int
	var speed:float
	var reach:float
	var power:float
	var interval:int
	var morale:float = 1.0
	# 每秒恢复的士气比例；0 由 never_rout 取代。never_rout 的部队不会溃退。
	var morale_recovery:float = 0.1
	var never_rout:bool = false
	var ranged:bool
	var kind:String
	var splash:float
	var orders:Array[Order] = []
	# A completed attack waypoint becomes a persistent focus until retasked.
	var focus := -1
	# A scattered company has no useful formation center to chase.
	var pursuit_man := -1
	var reached_enemy := -1
	var extent:float
	var slot_center := Vector2.ZERO
	var advance_dir := Vector2.ZERO
	var braced := false
	var can_brace := false
	var shield := 0.0
	var arrow_shield := 0.0
	var pass_company := false
	var cleave := 0.0
	var straight := false
	var pierce := 0
	var skirmish := false
	var evade_ticks := 0
	var safe_ticks := 0
	var fallback := false
	# Set by a manual move order on a fallback ranged unit; holds the drop point.
	var retreat_hold := false
	var can_evade := true
	var escape_dir := Vector2.ZERO
	var points := 0.0
	var charging := false
	var burst := 1
	var volley := 1
	var trample := false
	var spin := false
	var iaido := false
	var fury := false
	var stealth := false
	var max_hp := 0.0
	var armor := 0.0
	# 碰撞推力按此重量分配；骑兵冲锋和驻步另行乘姿态倍率。
	var weight := 1.0
	var cavalry_role := ""
	var ranged_evasion := 0.0
	var arrow_area := 0.0
	var ballistic_spread := 0.0
	# 成功冲穿时沿冲锋方向继续推进的剩余步数，以及不可回头的推进方向。
	var charge_through_ticks := 0
	var charge_through_dir := Vector2.ZERO
	var charge_turn_ticks := 0
	var charge_turn_dir := Vector2.ZERO
	var organization_base := 100.0
	var ammo_max := 0
	var out_of_ammo := false
	var last_known := PackedVector2Array()
	var searching := false
	var search_goal := Vector2.ZERO
	var organization := 100.0
	var regrouping := false
	var regroup_point := Vector2.ZERO
	var regroup_ticks := 0
	var regroup_ready_ticks := 0
	var last_fighting := -100

	func ammo_ratio() -> float:
		if ammo_max <= 0 or out_of_ammo or alive <= 0:
			return 0.0
		var sum := 0
		for m in men:
			if m.hp > 0:
				sum += maxi(0, m.ammo)
		return clampf(float(sum) / float(ammo_max * alive), 0.0, 1.0)

const CELL = 26
const ARRIVAL = 10.0
const REGROUP_SLOT_TOLERANCE = 8.0
const REGROUP_READY_SECONDS = 0.4
const REGROUP_MAX_SECONDS = 2.0
const MELEE_ORGANIZATION_DRAIN = 6.0
const ORGANIZATION_RECOVERY = 5.0
const REGROUP_ORGANIZATION_RECOVERY = 20.0
const CHARGE_ORGANIZATION_DAMAGE = 22.0
const REAR_CHARGE_ORGANIZATION_DAMAGE = 32.0
const SIDE_ORGANIZATION_DAMAGE = 5.0
const REAR_MELEE_ORGANIZATION_DAMAGE = 9.0
const DETACHMENT_RADIUS_SCALE = 72.0
const STALL_TRIGGER = 4
const STALL_HOLD_TICKS = 9
# 溃退前段受保护不可被攻击，时长取该值与完整恢复时间的较小者。
const ROUT_PROTECT_SECONDS = 5
# 溃逃后撤速度相对当前行军速度的比例上限，保证追击方能够逐步拉近。
const FLEE_SPEED_SCALE = 0.9
# Individual fleers run between (1-ROUT_SPEED_VARIANCE) and 1.0 of that cap.
const ROUT_SPEED_VARIANCE = 0.16
# 碰撞质量 = 兵种重量 × 姿态倍率。冲锋和驻步只改倍率，不覆盖重量差异。
const CHARGE_WEIGHT_BONUS = 1.6
const CHARGE_TURN_SPEED_SCALE = 0.7
const HOLD_WEIGHT_BONUS = 1.25
# 受冲速度每模拟帧保留的比例；衰减到微量后停止，交给正常阵位回拉收拢。
const SHOVE_DECAY = 0.94
const SHOVE_STOP = 0.04
const SHOVE_RAMP = [0.35, 0.7]
var bounds := Rect2(0,0,1200,620)
var stride: int
var neighbors: PackedInt32Array
var heads:PackedInt32Array
# 士兵按左军、右军依次编号。每格链表按编号递减，记录左军入口即可分段查敌。
var _left_heads: PackedInt32Array
var _first_right_id := 0
var army:Array[Company] = []
var men:Array[Man] = []
var missiles:Array = []
var events:Array = []
var rng = RandomNumberGenerator.new()
var tick:int
var hz:int
var limit:int
var seed_value:int
var result:String = ""
# -2 while the battle is undecided, -1 for a draw, otherwise the winning side.
var winner:int = -2
var contact:int = -1
var rout:int = -1
var counts = [0,0]
var diameter:float
var threshold:float
var shake:float
var pending:PackedFloat32Array
var live:Array[Man] = []
var split:int = 5
var team_count:int = 10
var campaign:bool = false

var features

func _init(r,plan:Dictionary):
	campaign = plan.has("companies")
	if campaign:
		bounds = plan.bounds
		split = plan.split
		team_count = plan.companies.size()
	seed_value = plan.seed
	rng.seed = seed_value
	hz = r.cfg.hz
	limit = int(r.cfg.timeout*hz)
	diameter = r.cfg.radius*2
	threshold = r.cfg.break_fraction
	shake = r.cfg.shake_fraction
	# One empty cell around the playable field keeps neighbor lookups in bounds.
	stride = ceili(bounds.size.x / CELL) + 2
	heads.resize(stride * (ceili(bounds.size.y / CELL) + 2))
	_left_heads.resize(heads.size())
	for row in range(-1,2):
		for col in range(-1,2):
			neighbors.append(row * stride + col)
	for k in team_count:
		var c = Company.new()
		var u = r.stats(k)
		c.name = u.name
		c.center = r.center(plan,k)
		c.axis = Vector2.RIGHT if k<split else Vector2.LEFT
		c.total = u.count
		c.alive = c.total
		c.morale_base = c.total
		c.morale_recovery = float(u.get("morale_recovery", 0.1))
		c.never_rout = bool(u.get("never_rout", false))
		if campaign:
			c.points = float(u.cost)/c.total
			c.can_brace = u.get("brace",false)
			c.shield = u.get("shield",0.0)
			c.arrow_shield = u.get("arrow_shield",c.shield)
			c.pass_company = u.get("pass_company",false)
			c.cleave = u.get("cleave",0.0)
			c.straight = u.get("straight",false)
			c.pierce = u.get("pierce",0)
			c.skirmish = u.get("skirmish",false)
			c.burst = int(u.get("burst",1))
			c.volley = int(u.get("volley",1))
			c.spin = u.get("spin",false)
			c.trample = u.get("trample",false)
			c.iaido = u.get("iaido",false)
			c.fury = u.get("fury",false)
			c.stealth = u.get("stealth",false)
			c.max_hp = u.hp
			c.organization_base = float(u.get("organization", 100.0))
			c.organization = c.organization_base
			c.armor = float(u.get("armor",0))
			c.weight = float(u.get("weight", 1.0))
			c.cavalry_role = u.get("cavalry_role","")
			c.ranged_evasion = float(u.get("ranged_evasion",0))
		c.speed = u.speed
		c.reach = r.reach(plan,k)
		c.kind = u.get("type",u.id) if campaign else r.roster()[k%5]
		c.ranged = c.reach>26 and c.kind!="thrower" if campaign else c.kind=="archer"
		c.ammo_max = int(u.get("ammo",0)) if (c.ranged or c.kind=="thrower") else 0
		c.splash = float(u.get("splash",0))
		c.arrow_area = float(u.get("arrow_area",18.0 if c.kind=="archer" or (c.kind=="reiter" and not c.straight) else 0.0))
		c.ballistic_spread = float(u.get("ballistic_spread",6.0 if c.straight else 0.0))
		c.power = u.power
		c.interval = roundi(u.interval*hz)
		army.append(c)
		for offset in r.offsets(plan,k):
			var m = Man.new()
			m.unit = k
			m.ammo = c.ammo_max if c.ammo_max > 0 else -1
			m.slot = offset
			m.id = men.size()
			m.pos = c.center + offset*c.axis.x
			m.last_pos = m.pos
			m.hp = u.hp
			m.face = c.axis
			men.append(m)
			c.men.append(m)
			if campaign: c.extent=maxf(c.extent,offset.length())
		counts[int(k>=split)] += c.total
		if k < split: _first_right_id = men.size()
	for c in army:
		c.last_known.resize(team_count)
		for j in team_count:
			c.last_known[j] = army[j].center
	pending.resize(men.size())

func record_event(k:int,what:String):
	events.push_front([tick,k,what])

func _update_pursuit(c: Company) -> void:
	if not campaign or c.target < 0 or (not c.orders.is_empty() and c.orders[0].target != c.target):
		c.pursuit_man = -1
		return
	var enemy := army[c.target]
	if enemy.routed < 0 or enemy.concealed or enemy.alive <= 0:
		c.pursuit_man = -1
		return
	if c.pursuit_man >= 0:
		var locked := men[c.pursuit_man]
		if locked.unit == c.target and locked.hp > 0:
			return
	c.pursuit_man = -1
	var best := INF
	for m in enemy.men:
		if m.hp <= 0: continue
		var distance := c.center.distance_squared_to(m.pos)
		if distance < best:
			best = distance
			c.pursuit_man = m.id

func movement_goal(c: Company) -> Vector2:
	if c.pursuit_man >= 0 and (c.orders.is_empty() or c.orders[0].target == c.target):
		var locked := men[c.pursuit_man]
		if locked.hp > 0 and locked.unit == c.target and army[locked.unit].routed >= 0:
			return locked.pos
	if not c.orders.is_empty(): return c.orders[0].destination(army)
	if c.target >= 0: return army[c.target].center
	return c.search_goal

func _orders():
	# 接战前以阵心与朝向维持队列。原目标溃退后重新寻找最近的阵线。
	for k in team_count:
		var c = army[k]
		if c.routed>=0:
			c.pursuit_man = -1
			continue
		var start = split if k<split else 0
		var end = team_count if k<split else split
		for j in range(start,end):
			if army[j].alive > 0 and not army[j].concealed:
				c.last_known[j] = army[j].center
		var score = INF
		var target = -1
		var watch = -1
		var rider_dist = 125.0 * 125.0
		for j in range(start,end):
			if not targetable(army[j]) or army[j].concealed: continue
			var d = army[j].center-c.center
			if c.can_brace and army[j].routed < 0 and army[j].kind == "rider" and d.length_squared() < rider_dist:
				watch = j
				rider_dist = d.length_squared()
			var cost = d.x*d.x+3.2*d.y*d.y
			# 自动索敌时优先攻击仍能还手的敌军；锁定指令仍会追击溃兵。
			if army[j].routed>=0: cost*=2.5
			if j==c.target: cost*=0.85
			if cost<score:
				score=cost
				target=j
		if c.focus >= 0:
			var focused = army[c.focus]
			if focused.concealed:
				c.focus = -1
			elif focused.alive > 0:
				# Protected routers remain a chase target but cannot be aimed at or hit.
				target = c.focus
		elif not c.orders.is_empty() and c.orders[0].target >= 0 and army[c.orders[0].target].alive > 0: target = c.orders[0].target
		elif watch >= 0 and c.orders.is_empty(): target = watch
		c.target=target
		_update_pursuit(c)
		c.searching=false
		if target<0:
			c.engaged=false
			c.braced=false
			if c.orders.is_empty():
				# Without visible targets, march to the nearest enemy's last known position.
				if c.routed < 0 and not c.regrouping and c.focus < 0:
					var best_d2 := INF
					var search_idx := -1
					for j in range(start,end):
						if army[j].alive <= 0: continue
						var d2: float = c.center.distance_squared_to(c.last_known[j])
						if d2 > 18.0*18.0 and d2 < best_d2:
							best_d2 = d2
							search_idx = j
					if search_idx >= 0:
						c.searching = true
						c.search_goal = c.last_known[search_idx]
						var search_bend: Vector2 = c.search_goal
						if features: search_bend = features.bend(c.center,search_bend,clampf(c.extent+14,18,90))
						var sdir: Vector2 = c.center.direction_to(search_bend)
						if sdir.length_squared() > 0.0001:
							c.advance_dir = sdir
							c.axis = c.axis.rotated(clampf(c.axis.angle_to(sdir),-0.06,0.06)).normalized()
				continue
		var goal = movement_goal(c)
		if features: goal = features.bend(c.center,goal,clampf(c.extent+14,18,90))
		var dir = c.center.direction_to(goal)
		# Stop within contact distance instead of orbiting a caught runner.
		if c.pursuit_man >= 0 and c.center.distance_to(goal) <= diameter:
			dir = Vector2.ZERO
		c.advance_dir = dir
		if dir != Vector2.ZERO:
			c.axis=c.axis.rotated(clampf(c.axis.angle_to(dir),-0.06,0.06)).normalized()
		c.braced = watch >= 0 and c.orders.is_empty() and c.focus < 0 and c.axis.dot(dir) >= 0.94
		c.engaged=target>=0 and c.center.distance_to(movement_goal(c) if c.pursuit_man >= 0 else army[target].center)<125+c.reach
		if campaign and c.charge_through_ticks > 0 and c.charge_through_dir.length_squared() > 0.0001:
			c.axis = c.charge_through_dir
			c.advance_dir = c.charge_through_dir

func _index():
	live.clear()
	heads.fill(-1)
	_left_heads.fill(-1)
	for m: Man in men:
		if m.hp<=0: continue
		if not targetable(army[m.unit]): continue
		if campaign:
			# Track actual post-separation progress so jammed infantry can plant instead of shoving.
			# Cavalry keeps mass-driven pushing so brief contact does not reset charge run-up.
			if m.hold_ticks > 0: m.hold_ticks -= 1
			if m.pushed.length_squared() > 0.25 and m.hold_ticks == 0 and army[m.unit].kind != "rider":
				var moved := m.pos - m.move_from
				if moved.dot(m.pushed) < 0.2 * m.pushed.length_squared():
					m.stall_ticks += 1
				else:
					m.stall_ticks = maxi(0, m.stall_ticks - 2)
				if m.stall_ticks >= STALL_TRIGGER:
					m.hold_ticks = STALL_HOLD_TICKS + m.id % 4
					m.stall_ticks = 0
			m.move_from = m.pos
		m.pushed=Vector2.ZERO
		var local := m.pos - bounds.position
		m.cell = stride * (1 + int(local.y / CELL)) + 1 + int(local.x / CELL)
		m.link=heads[m.cell]
		heads[m.cell]=m.id
		if m.id < _first_right_id: _left_heads[m.cell] = m.id
		live.append(m)

func _nearest(m:Man,c:Company) -> int:
	# 远程就绪时逐兵检查射程。近战保留追击目标，近邻由空间网格逐步纠正。
	var chosen := -1
	var best := INF
	var start := split if m.unit < split else 0
	var end := team_count if m.unit < split else split
	var pos := m.pos
	# 优先检查目标军团，再按原编号遍历其余敌军，保留等距时的选择顺序。
	var first := c.target if campaign else -1
	for index: int in range(start - int(first >= 0), end):
		if index == first: continue
		var j := first if index < start else index
		if c.focus >= 0 and not c.fallback and j != c.focus: continue
		var other: Company = army[j]
		if not targetable(other) or other.concealed: continue
		var distance := other.center.distance_to(pos)
		if j != c.target and distance > c.reach + 125: continue
		if campaign and maxf(0, distance - other.extent - diameter) ** 2 >= best: continue
		for n: Man in other.men:
			if n.hp<=0: continue
			var d := n.pos.distance_squared_to(pos)
			if d<best:
				best=d
				chosen=n.id
	return chosen

func _strike(m:Man,n:Man,c:Company,distance:float):
	if c.first<0:
		c.first=tick
		c.first_dist=distance
		record_event(m.unit,"首攻")
	m.cool=tick+c.interval+rng.randi_range(-2,2)
	m.swing=tick
	var amount=c.power*rng.randf_range(0.87,1.13)
	if c.ranged:
		missiles.append([tick,tick+maxi(2,roundi(distance*hz/430)),m.pos,n.id,amount,m.unit])
	else:
		pending[n.id]+=amount

func detachment_radius(c: Company) -> float:
	if not campaign or c.organization_base >= 100.0:
		return 0.0
	return DETACHMENT_RADIUS_SCALE * (1.0 - clampf(c.organization / maxf(c.organization_base, 1.0), 0.0, 1.0))

func _can_pursue(c: Company, target: Man, station: Vector2, closest: int) -> bool:
	if c.fallback:
		return true
	if not campaign:
		return c.first >= 0 or closest >= 0 or c.center.distance_to(army[c.target].center) < 100
	if c.regrouping or c.braced or c.organization_base >= 100.0:
		return false
	return station.distance_to(target.pos) <= c.reach + detachment_radius(c)

func damage_organization(c: Company, amount: float) -> void:
	if not campaign or c.organization_base >= 100.0 or c.alive <= 0:
		return
	c.organization = maxf(c.organization_base * 0.35, c.organization - amount)

func _update_organization(c: Company) -> void:
	if not campaign or c.organization_base >= 100.0:
		c.organization = 100.0
		return
	if c.regrouping:
		c.organization += REGROUP_ORGANIZATION_RECOVERY / hz
	elif tick - c.last_fighting <= hz:
		c.organization -= MELEE_ORGANIZATION_DRAIN / hz
	elif tick - c.last_fighting >= 2 * hz:
		c.organization += ORGANIZATION_RECOVERY / hz
	c.organization = clampf(c.organization, c.organization_base * 0.35, c.organization_base)

func _update_regroup(k: int, c: Company) -> void:
	if not c.regrouping:
		return
	if not c.orders.is_empty():
		c.regroup_ticks = 0
		c.regroup_ready_ticks = 0
		return
	c.regroup_ticks += 1
	var assembled := 0
	for m in c.men:
		if m.hp <= 0:
			continue
		var slot := m.slot - c.slot_center
		var station := c.regroup_point + c.axis * slot.x - c.axis.orthogonal() * slot.y
		if m.pos.distance_to(station) <= REGROUP_SLOT_TOLERANCE:
			assembled += 1
	if assembled >= ceili(c.alive * 0.8):
		c.regroup_ready_ticks += 1
	else:
		c.regroup_ready_ticks = 0
	if c.regroup_ready_ticks < roundi(REGROUP_READY_SECONDS * hz) and c.regroup_ticks < roundi(REGROUP_MAX_SECONDS * hz):
		return
	c.regrouping = false
	record_event(k, "整队完毕")

func _move():
	# Snapshot at the start of the tick: a rider who lands its first hit during
	# this pass still finishes the whole simultaneous impact before the
	# breakthrough state starts forcing movement next tick.
	var overrunning := []
	var turning := []
	if campaign:
		for c in army:
			overrunning.append(c.charge_through_ticks > 0)
			turning.append(c.charge_turn_ticks > 0)
	for m: Man in live:
		var c: Company = army[m.unit]
		if c.routed>=0: continue
		if campaign and overrunning[m.unit]:
			m.aim = -1
			m.face = c.charge_through_dir if c.charge_through_dir.length_squared() > 0.0001 else m.face
			m.moving = true
			m.pushed = m.face * c.speed / hz
			continue
		if campaign and turning[m.unit]:
			m.aim = -1
			m.face = c.advance_dir if c.advance_dir.length_squared() > 0.0001 else c.charge_turn_dir
			m.moving = true
			m.pushed = m.face * c.speed * CHARGE_TURN_SPEED_SCALE / hz
			continue
		if c.target < 0 and c.orders.is_empty() and not c.regrouping and not c.searching:
			m.aim = -1
			m.moving = false
			continue
		var dest: Vector2
		var station := m.pos
		if campaign:
			if c.skirmish and (c.evade_ticks > 0 or not c.orders.is_empty()):
				# Fire on the normal reload timer without stopping or turning the movement vector.
				var heading = c.escape_dir if c.evade_ticks > 0 else c.advance_dir
				m.moving = true
				m.pushed = heading * c.speed / hz
				m.face = heading
				if tick >= m.cool:
					m.aim = _nearest(m,c)
					if m.aim >= 0:
						var enemy = men[m.aim]
						var distance = m.pos.distance_to(enemy.pos)
						if distance <= c.reach:
							m.face = m.pos.direction_to(enemy.pos)
							_strike(m,enemy,c,distance)
				continue
			if c.evade_ticks > 0:
				m.aim = -1
				m.face = c.escape_dir
				m.moving = true
				m.pushed = c.escape_dir * c.speed / hz
				continue
			if c.safe_ticks > 0 and not c.fallback and c.orders.is_empty():
				m.aim = -1
				m.moving = false
				continue
			# A turn or a missing rank must not reverse the march direction.
			var slot := m.slot - c.slot_center
			var formation_center := c.regroup_point if c.regrouping and c.orders.is_empty() else c.center
			station = formation_center + c.axis * slot.x - c.axis.orthogonal() * slot.y
			var travel := c.speed / hz
			if c.regrouping and c.orders.is_empty():
				dest = station
			else:
				var slot_spring := 0.08 + 0.62 * clampf(c.organization / 100.0, 0.0, 1.0)
				var advance_distance := travel
				if c.pursuit_man >= 0:
					advance_distance = minf(travel, maxf(0.0, c.center.distance_to(movement_goal(c)) - diameter))
				dest = m.pos + c.advance_dir*advance_distance + (station - m.pos).limit_length(travel*slot_spring)
		else:
			dest = c.center+c.axis*m.slot.x-c.axis.orthogonal()*m.slot.y+c.axis*5
		var closest := -1
		var best := float(CELL * CELL)
		var preferred := -1
		var reach := 13.0 if c.fallback else c.reach
		if c.kind == "thrower" and m.ammo <= 0: reach = 14.0
		var preferred_dist := reach * reach
		var priority := c.target if not c.orders.is_empty() and not c.ranged else c.focus
		var left := m.id < _first_right_id
		var enemy_heads := heads if left else _left_heads
		var first_enemy := _first_right_id if left else 0
		var cell := m.cell
		var pos := m.pos
		for offset: int in neighbors:
			var i := enemy_heads[cell + offset]
			while i >= first_enemy:
				var n: Man = men[i]
				if not army[n.unit].concealed:
					var d := n.pos.distance_squared_to(pos)
					if n.unit == priority and d <= preferred_dist:
						preferred = i
						preferred_dist = d
					if d < best:
						best = d
						closest = i
				i = n.link
		var contact_range = 13.0 if c.ranged else (14.0 if c.kind == "thrower" else c.reach)
		var touching = closest >= 0 and best <= contact_range * contact_range
		if touching:
			if c.kind == "thrower" and m.ammo > 0:
				m.ammo = 0
				reach = contact_range
				preferred = closest
				preferred_dist = best
			if contact<0:
				contact=tick
				record_event(m.unit,"近身接触")
			if c.touch<0: c.touch=tick
			var opposing=army[men[closest].unit]
			if opposing.touch<0: opposing.touch=tick
			if not c.ranged or c.fallback:
				c.last_fighting = tick
			if not opposing.ranged or opposing.fallback:
				opposing.last_fighting = tick
			# Melee fallback keeps manual retreat orders through point-blank contact.
			if c.ranged and not c.skirmish and not c.fallback: c.orders.clear()
			if opposing.ranged and not opposing.skirmish and not opposing.fallback: opposing.orders.clear()
		var ready = tick >= (m.melee_cool if c.fallback else m.cool) and (c.fallback or c.safe_ticks == 0)
		if not c.orders.is_empty():
			# Melee formations strike in passing without losing the destination.
			m.aim = -1
			if preferred >= 0:
				if c.orders[0].target == priority: c.reached_enemy = priority
				if ready: _strike(m,men[preferred],c,sqrt(preferred_dist))
			elif touching and ready: _strike(m,men[closest],c,sqrt(best))
			# Step past a body directly ahead instead of pushing it all the way
			# to the next rank. Keep the same speed, collision and attack timers.
			if touching and best < (diameter + 2*c.speed/hz)**2:
				var blocker = men[closest].pos - m.pos
				if blocker.dot(c.advance_dir) > 0:
					var side = c.advance_dir.orthogonal()
					if blocker.dot(side) > 0: side = -side
					dest = m.pos + (c.advance_dir + side)*c.speed/hz
		elif c.fallback:
			# Melee fallback hunts its pursuer even outside the neighbor cells,
			# unless a paid retreat already parked it at a chosen drop point.
			if c.retreat_hold or closest >= 0:
				m.aim = closest
			elif m.aim < 0 or men[m.aim].hp <= 0 or not targetable(army[men[m.aim].unit]) or (tick+m.id)%9 == 0:
				m.aim = _nearest(m,c)
		elif c.focus >= 0 and not c.fallback:
			if preferred >= 0: m.aim = preferred
			elif m.aim < 0 or men[m.aim].unit != c.focus or men[m.aim].hp <= 0 or (tick+m.id)%9 == 0:
				m.aim = _nearest(m,c)
		elif closest>=0:
			m.aim=closest
		elif c.engaged or c.first>=0:
			if m.aim<0 or men[m.aim].hp<=0 or not targetable(army[men[m.aim].unit]) or (tick+m.id)%9==0 or (c.ranged and tick>=m.cool and not campaign):
				var candidate := _nearest(m,c)
				if candidate >= 0 and (not campaign or men[candidate].pos.distance_to(station) <= c.reach + detachment_radius(c)):
					m.aim = candidate
		else:
			m.aim=-1
		var advance=true
		if m.aim>=0:
			var target=men[m.aim]
			var dist=m.pos.distance_to(target.pos)
			if dist<=reach:
				m.face=m.pos.direction_to(target.pos)
				advance=false
				if ready: _strike(m,target,c,dist)
			elif _can_pursue(c, target, station, closest):
				dest=features.bend(m.pos,target.pos,7) if features else target.pos
			else:
				m.aim = -1
		if c.braced: advance = false
		if c.retreat_hold and c.orders.is_empty(): advance = false
		if c.fallback and m.aim < 0 and c.orders.is_empty(): advance = false
		# Jammed units stop walking and brace briefly instead of oscillating; strikes above still run.
		if campaign and advance and m.hold_ticks > 0 and c.orders.is_empty(): advance = false
		m.moving=advance
		if advance:
			if features and (c.target >= 0 or c.searching):
				var goal = movement_goal(c)
				dest = features.steer(m.pos,dest,goal)
			if c.pursuit_man >= 0 and m.pos.is_equal_approx(dest):
				m.moving = false
			else:
				m.face=m.pos.direction_to(dest)
				var step_size=c.speed/hz
				m.pushed=m.face*minf(step_size,m.pos.distance_to(dest))
				if not campaign: m.walking+=step_size*0.16
		if c.braced: m.face = c.axis
		elif c.shield > 0:
			var turn = clampf(m.facing_at_start.angle_to(m.face),-0.12,0.12)
			m.face = m.facing_at_start.rotated(turn)
	for m in live:
		m.pos+=m.pushed

func _push_mass(m: Man) -> float:
	var c: Company = army[m.unit]
	var mass: float = maxf(c.weight, 0.1)
	if c.kind == "rider" and c.charging:
		mass *= CHARGE_WEIGHT_BONUS
	elif not m.moving and c.routed < 0:
		mass *= HOLD_WEIGHT_BONUS
	return mass

# Breakthrough recoil is a real velocity: one small step per tick, damped
# until normal slot steering and separation pull the formation back together.
func _advance_shoves() -> void:
	var inner := bounds.grow(-5)
	for m: Man in live:
		if m.shove.length_squared() < SHOVE_STOP * SHOVE_STOP:
			m.shove = Vector2.ZERO
			m.shove_warmup = 0
			continue
		var lead: float = 1.0
		if m.shove_warmup > 0:
			lead = SHOVE_RAMP[SHOVE_RAMP.size() - m.shove_warmup]
			m.shove_warmup -= 1
		m.pos += m.shove * lead / hz
		m.pos = m.pos.clamp(inner.position, inner.end)
		if features:
			m.pos = features.constrain(m.pos)
		m.shove *= SHOVE_DECAY

func _separate():
	# 最大单步小于一个半径。相邻格成对投影，连续两遍减轻后排挤压。
	var threshold_sq := diameter * diameter
	var radius := 0.5 * diameter
	for m: Man in live:
		var pos := m.pos
		var cell := m.cell
		var id := m.id
		for offset: int in neighbors:
			var i := heads[cell + offset]
			while i > id:
				var n: Man = men[i]
				var delta := pos - n.pos
				var d := delta.length_squared()
				if d < threshold_sq:
					var push := delta * (radius / sqrt(d) - 0.5) if d > 0.0001 else Vector2(0, radius)
					if campaign:
						# Heavier units (charging cavalry) displace infantry instead
						# of being shoved back equally; pair overlap closure is unchanged.
						var m_mass := _push_mass(m)
						var n_mass := _push_mass(n)
						var share := n_mass / (m_mass + n_mass)
						pos += push * 2.0 * share
						n.pos -= push * 2.0 * (1.0 - share)
					else:
						pos += push
						n.pos -= push
				i = n.link
		m.pos = pos
	var inner := bounds.grow(-5)
	for m: Man in live:
		m.pos = m.pos.clamp(inner.position,inner.end)
		if features: m.pos = features.constrain(m.pos)

func _resolve_missiles():
	for i in range(missiles.size()-1,-1,-1):
		var shot=missiles[i]
		if shot[1]<=tick:
			pending[shot[3]]+=shot[4]
			if army[shot[5]].splash>0:
				var hit=men[shot[3]]
				for other in live:
					if other.id!=hit.id and (other.unit<split)==(hit.unit<split) and other.pos.distance_to(hit.pos)<army[shot[5]].splash:
						pending[other.id]+=shot[4]*0.35
			missiles.remove_at(i)

func rally_seconds(c:Company) -> float:
	if c.morale_recovery <= 0.0: return 0.0
	return 1.0/c.morale_recovery

func protect_seconds(c:Company) -> float:
	return minf(ROUT_PROTECT_SECONDS,rally_seconds(c))

func rally_progress(c:Company) -> float:
	if c.routed < 0 or c.alive == 0: return 0.0
	return clampf(float(tick-c.routed)/maxf(1.0,rally_seconds(c)*hz),0.0,1.0)

func is_fleeing(c:Company) -> bool:
	return c.routed >= 0 and c.alive > 0 and tick-c.routed < roundi(protect_seconds(c)*hz)

func targetable(c:Company) -> bool:
	return c.alive > 0 and (c.routed < 0 or not is_fleeing(c))

func _break_ranks(k:int,c:Company):
	c.routed = tick
	c.orders.clear()
	c.focus = -1
	c.pursuit_man = -1
	c.reached_enemy = -1
	c.braced = false
	c.charging = false
	c.charge_through_ticks = 0
	c.charge_through_dir = Vector2.ZERO
	c.charge_turn_ticks = 0
	c.charge_turn_dir = Vector2.ZERO
	c.regrouping = false
	c.regroup_ticks = 0
	c.regroup_ready_ticks = 0
	c.target = -1
	c.searching = false
	# A rout interrupts safe time, but does not bypass ranged recovery.
	if not c.skirmish and (c.evade_ticks > 0 or c.safe_ticks > 0): c.fallback = true
	c.evade_ticks = 0
	c.safe_ticks = 0
	c.retreat_hold = false
	if c.alive == 0:
		record_event(k,"退场")
		return
	c.first_rout = tick
	if rout < 0: rout = tick
	record_event(k,"溃退")
	c.axis = Vector2.RIGHT if k < split else Vector2.LEFT
	# Reassign the survivors to a compact formation without moving them instantly.
	var files = ceili(sqrt(c.alive*2.0))
	var ranks = ceili(float(c.alive)/files)
	var i = 0
	c.slot_center = Vector2.ZERO
	for m in c.men:
		if m.hp <= 0: continue
		m.aim = -1
		m.run_up = 0
		m.stall_ticks = 0
		m.hold_ticks = 0
		var rank = floori(float(i)/files)
		var width = mini(files,c.alive-rank*files)
		m.slot = Vector2((ranks-1)*0.5-rank,i%files-(width-1)*0.5)*(diameter+2)
		c.slot_center += m.slot
		i += 1
	c.slot_center /= c.alive

# Deterministic per-soldier panic spread in [0,1] and [-1,1]; never uses sim.rng.
func _rout_profile(id: int, k: int) -> Vector2:
	var h: int = posmod(id * 73856093 + k * 19349663 + 83492791, 1048576)
	h = posmod((h ^ (h >> 7)) * 8191, 1048576)
	h = posmod((h ^ (h >> 11)) * 131071, 1048576)
	return Vector2(float(h & 255) / 255.0, float((h >> 8) & 255) / 127.5 - 1.0)

func _regroup(k:int,c:Company):
	var elapsed = tick-c.routed
	var inner = bounds.grow(-5)
	var home_dir := Vector2.LEFT if k < split else Vector2.RIGHT
	var threat_dir := home_dir
	var best_d2 := INF
	var start_idx := split if k < split else 0
	var end_idx := team_count if k < split else split
	# Flee from the nearest visible unbroken enemy company, never from hidden ones.
	for j in range(start_idx, end_idx):
		var other: Company = army[j]
		if other.alive <= 0 or other.routed >= 0 or other.concealed:
			continue
		var d2 := c.center.distance_squared_to(other.center)
		if d2 < best_d2:
			best_d2 = d2
			threat_dir = (c.center - other.center).normalized() if d2 > 0.01 else home_dir
	var side_dir := threat_dir.orthogonal()
	var avg = Vector2.ZERO
	for m in c.men:
		if m.hp <= 0: continue
		var prof := _rout_profile(m.id, k)
		var wobble := sin(float(tick) * 0.13 + float(m.id) * 2.39) * 0.28
		var dir := (threat_dir * 0.62 + home_dir * 0.48 + side_dir * (prof.y * 0.78 + wobble)).normalized()
		if dir.length_squared() < 0.0001:
			dir = home_dir
		var speed_scale: float = FLEE_SPEED_SCALE * (1.0 - ROUT_SPEED_VARIANCE * prof.x)
		var before: Vector2 = m.pos
		m.pos += dir * (c.speed * speed_scale / hz)
		m.pos = m.pos.clamp(inner.position,inner.end)
		if features: m.pos = features.constrain(m.pos)
		m.face = dir
		m.moving = m.pos != before
		m.velocity = (m.pos - before) * hz
		m.walking += before.distance_to(m.pos)*0.16
		m.last_pos = m.pos
		avg += m.pos
	c.center = avg/c.alive
	if elapsed < rally_seconds(c)*hz: return
	c.routed = -1
	c.morale_base = c.alive
	c.morale = 1.0
	c.extent = 0.0
	var slot_sum := Vector2.ZERO
	for m in c.men:
		if m.hp <= 0: continue
		c.extent = maxf(c.extent,m.pos.distance_to(c.center))
		slot_sum += m.slot
		m.face = c.axis
		m.run_up = 0
		m.shove = Vector2.ZERO
	c.slot_center = slot_sum / c.alive
	record_event(k,"重整归队")

func _apply_pending(c:Company) -> void:
	for m in c.men:
		if m.hp<=0: continue
		if pending[m.id]>0:
			m.hp-=pending[m.id]
			m.hit=tick
			if m.hp<=0:
				m.died=tick
				c.alive-=1

func _resolve():
	_resolve_missiles()
	counts=[0,0]
	for k in team_count:
		var c=army[k]
		# 保护期内的溃兵不受伤害；保护期结束后可被追杀，但本身不还手。
		if c.routed>=0:
			if c.alive>0:
				if not is_fleeing(c): _apply_pending(c)
				if c.alive>0:
					_regroup(k,c)
					counts[int(k>=split)]+=c.alive
				else:
					record_event(k,"退场")
			continue
		_apply_pending(c)
		var avg=Vector2.ZERO
		var slot_sum=Vector2.ZERO
		var fighters=0
		for m in c.men:
			if m.hp<=0: continue
			if m.swing>=tick-2*hz: fighters+=1
			avg+=m.pos
			if campaign:
				slot_sum+=m.slot
				# Walk gait follows real displacement after separation, not intended push.
				m.walking += m.pos.distance_to(m.move_from) * 0.16
		if tick==c.first+3*hz and c.first>=0: c.early=fighters
		var fraction=float(c.alive)/c.morale_base
		counts[int(k>=split)]+=c.alive
		if c.alive>0: c.center=avg/c.alive
		if c.alive==0 or (c.first_rout<0 and not c.never_rout and fraction<=threshold):
			_break_ranks(k,c)
		else:
			if not c.never_rout and c.morale>shake and fraction<=shake: record_event(k,"动摇")
			if campaign:
				c.slot_center=slot_sum/c.alive
				var extent_squared=0.0
				for m in c.men:
					if m.hp>0: extent_squared=maxf(extent_squared,m.pos.distance_squared_to(c.center))
				c.extent=sqrt(extent_squared)
			_update_organization(c)
			_update_regroup(k,c)
		c.morale=1.0 if c.never_rout else fraction
	if campaign:
		for c in army:
			_finish_orders(c)
	# 溃兵只要存活就能在恢复后归队，因此一方兵力全部归零才判负。
	var defeated := [counts[0] == 0, counts[1] == 0]
	var timed_out := limit > 0 and tick >= limit
	if true in defeated or timed_out:
		if defeated[0] != defeated[1]:
			winner = 1 if defeated[0] else 0
		elif defeated[0]:
			winner = -1
		else:
			winner = 0 if counts[0] > counts[1] else (1 if counts[1] > counts[0] else -1)
		result = ("超时 · " if timed_out else "") + ("我方胜" if winner == 0 else ("敌方胜" if winner == 1 else "平局"))

func _finish_orders(c:Company):
	# 锁定目标溃退后仍持续追击，直到目标被歼灭才解除指令。
	if c.focus >= 0 and army[c.focus].alive <= 0: c.focus = -1
	if c.orders.is_empty(): return
	for i in range(c.orders.size()-1,-1,-1):
		var target = c.orders[i].target
		if target >= 0 and army[target].alive <= 0: c.orders.remove_at(i)
	while not c.orders.is_empty():
		var order = c.orders[0]
		if order.target >= 0:
			if c.reached_enemy != order.target: break
			if c.orders.size() == 1: c.focus = order.target
		elif c.center.distance_to(order.point) > ARRIVAL: break
		if c.regrouping and order.target < 0:
			c.regroup_point = order.point
			c.regroup_ticks = 0
			c.regroup_ready_ticks = 0
		c.orders.pop_front()
		if campaign and not c.ranged and not c.orders.is_empty():
			c.regrouping = c.orders[0].target < 0
			if c.regrouping:
				c.regroup_point = c.orders[0].point
			c.regroup_ticks = 0
			c.regroup_ready_ticks = 0
	c.reached_enemy = -1

func step():
	if result!="": return
	tick+=1
	pending.fill(0)
	_orders()
	_index()
	_move()
	_advance_shoves()
	_separate()
	_separate()
	_resolve()
	if features: features.refresh(self)

func summary() -> Dictionary:
	var teams=[]
	for c in army:
		teams.append({"first":c.first,"distance":snappedf(c.first_dist,0.01),"contact":c.touch,"early":c.early,"rout":c.first_rout,"left":c.alive})
	return {"tick":tick,"hz":hz,"seed":seed_value,"result":result,"counts":counts,"contact":contact,"rout":rout,"teams":teams}
