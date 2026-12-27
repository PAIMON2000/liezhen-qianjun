extends "res://src/campaign_model.gd"

var realm
var city = -1
var battlefield_city = -1
var editing = false
var _tech_before := 0
var _money_before := 0
var _formation_restored := true
var reserve_queue := []
var waiting := {}
var defense_side := -1

func _init(seed_value: int = -1, live_deployment: bool = false):
	super(seed_value, live_deployment)
	faction_passives_enabled = true

func company_limit(side:int) -> int:
	var limit := MAX_COMPANIES
	if side==0 and realm!=null and city>=0 and realm.ember and not realm.army[city] and realm.forces(realm.player)>=realm.LIMIT:
		limit=0
	return limit + armies[side].filter(func(c):return c.has("guard_slot") and not c.get("reserve",false)).size()

func _field(side:int) -> Array:
	return armies[side].filter(func(c):return not c.has("guard_slot"))

func _place_guards(side:int):
	if editing or not realm.ember: return
	defense_side=side
	for entry in realm.defense.roster(realm,realm.dest):
		var kind:int=entry.kind
		var sites:=deployment_cells(kind)
		if side==0: sites.reverse()
		var company={"id":next_id,"kind":kind,"side":side,"round":round_no,"guard_slot":entry.slot,
			"strength":entry.alive,"permanent":true}
		next_id+=1
		var free:=false
		for cell in sites:
			var box:=deployment_rect(kind,cell)
			if not deployment_area_clear(side,box): continue
			if not company.has("cell"): company.cell=cell
			if armies[side].any(func(c):return box.intersects(company_rect(c))): continue
			if reserve_queue.any(func(c):return box.intersects(company_rect(c))): continue
			company.cell=cell
			free=true
			break
		if not company.has("cell"): company.cell=sites[0]
		if (entry.slot<0 or not free or armies[side].size()>=realm.Defense.FIELD_CAP) and not armies[side].is_empty():
			company.reserve=true
			reserve_queue.append(company)
		else:
			armies[side].append(company)


func prepare(r, town = -1, map_index := -1):
	realm = r
	use_deployment_layout(CURRENT_LAYOUT)
	supports_rotation = false
	editing = town >= 0
	city = town if editing else (r.source if r.owner[r.source] == r.player else r.dest)
	battlefield_city = town if editing else r.dest
	if map_index >= 0:
		# A city keeps its deployment terrain while its formations are edited or restored.
		set_arena_seed(posmod(int(r.rng.seed) + (battlefield_city + 1) * 10007, 2147483646) + 1)
		features = Features.new(map_index) if map_index > 0 else null
	var opponent = r.player if editing else r.enemy()
	if r.local_actor(opponent): opponent = r.player
	factions = [r.ROSTER[r.player],r.ROSTER[r.homeland(opponent)]]
	tiers = [r.tech[r.player],r.tech[opponent]]
	gold = [r.money[r.player],0]
	_tech_before = r.tech[r.player]
	_money_before = r.money[r.player]
	phase = "deploy"
	_formation_restored = _restore(0,city)
	if not editing and city==r.dest: _place_guards(0)

# Cancelling an edit rolls back both the mobilization and its immediate payment.
func rollback():
	realm.tech[realm.player] = _tech_before
	realm.money[realm.player] = _money_before

func _formation_cells(side: int, kinds: Array, saved: Array) -> Array[Vector2i]:
	# Existing aligned positions are preferred. Old saves are moved to the
	# nearest free square. A packed retry keeps even a full 20-company army intact.
	for packed in [false, true]:
		var order := range(kinds.size())
		if packed:
			order.sort_custom(func(a, b): return deployment_tiles(kinds[a]).y > deployment_tiles(kinds[b]).y)
		var result: Array[Vector2i] = []
		result.resize(kinds.size())
		var occupied: Array[Rect2i] = []
		for i in order:
			var kind: int = kinds[i]
			var depth := 8 if unit(kind).reach > 30 else 2
			var preferred := Vector2i(COLS - footprints[kind].x - depth if side == 0 else depth, (ROWS - footprints[kind].y) / 2)
			if i < saved.size(): preferred = saved[i] + legacy_cell_offset(side)
			var best := INF
			var chosen := Vector2i(-1, -1)
			for cell in deployment_cells(kind):
				var area := deployment_rect(kind, cell)
				if not deployment_area_clear(side, area): continue
				if packed and area.position.y % area.size.y != 0: continue
				if occupied.any(func(other): return other.intersects(area)): continue
				var distance := Vector2(cell - preferred).length_squared()
				if distance < best:
					best = distance
					chosen = cell
			if chosen.x < 0: break
			result[i] = chosen
			occupied.append(deployment_rect(kind, chosen))
		if occupied.size() == kinds.size(): return result
	return []

func _restore(side: int, site: int) -> bool:
	var kinds: Array = realm.army[site]
	var cells := _formation_cells(side, kinds, realm.cells[site])
	if cells.size() != kinds.size():
		push_error("无法恢复完整军团阵型")
		return false
	# Existing companies muster regardless of the current tech tier; the tier
	# gate only applies to new purchases.
	var tech_before = tiers[side]
	tiers[side] = 3
	var balance: int = gold[side]
	var first_id: int = next_id
	for i in kinds.size():
		var kind: int = kinds[i]
		gold[side] += int(unit(kind).cost)
		if buy(side,kind,cells[i]) != "":
			armies[side].clear()
			gold[side] = balance
			next_id = first_id
			tiers[side] = tech_before
			push_error("无法恢复完整军团阵型")
			return false
		armies[side].back().permanent = true
		var alive: int = realm.strength[site][i] if i < realm.strength[site].size() else int(unit(kind).count)
		if alive < int(unit(kind).count):
			armies[side].back().strength = maxi(1, alive)
	gold[side] = balance
	tiers[side] = tech_before
	return true

func roster():
	return _field(0).map(func(c): return c.kind)

func save_formation():
	if not _formation_restored: return false
	var troops = roster()
	if troops and not realm.army[city] and realm.forces(realm.player) >= realm.LIMIT: return false
	if editing and troops != realm.army[city]: realm.spent[city] = true
	realm.army[city] = troops
	realm.strength[city] = _field(0).map(func(c): return int(c.get("strength", unit(c.kind).count)))
	realm.cells[city] = _field(0).map(func(c): return c.cell - legacy_cell_offset(0))
	if faction_passives_enabled and faction_id(0) == "crowns":
		for c in _field(0):
			if not c.get("permanent", false) and int(c.get("paid", unit(c.kind).cost)) < int(unit(c.kind).cost):
				realm.passive_recruit_day[realm.player] = realm.day
				break
	realm.money[realm.player] = gold[0]
	if editing: realm.fill_capital(realm.player)
	return true

func start() -> bool:
	if editing or phase != "deploy" or armies[0].is_empty(): return false
	if policies_enabled and not placement_complete(0): return false
	if not versus and not save_formation(): return false
	extra_cp_limit = realm.strategy_count(0)
	if not super(): return false
	# Allocate stable combat IDs up front. Benched men are absent from targeting,
	# morale, orders and victory counts until a reinforcement slot opens.
	for side in 2:
		for c in armies[side]:
			if not c.get("reserve",false): continue
			var f=fighter(c.id)
			var squad=f.company
			defense_side=side
			waiting[c.id]=squad.men[0].hp
			sim.counts[side]-=squad.alive
			squad.alive=0
			squad.routed=0
			for man in squad.men: man.hp=0
	return true

# Deployment may have changed since the reserves were assigned their cells.
# Pick a clear entry point on the home side without changing the replay roster.
func _arrival(record, squad, emergency:bool) -> bool:
	var cells:=deployment_cells(record.kind)
	if defense_side==1: cells.reverse()
	var best:float=-1
	var target:Vector2=squad.center
	for cell in cells:
		var area:=deployment_rect(record.kind,cell)
		if not deployment_area_clear(defense_side,area): continue
		var point:=center(defense_side,record.kind,cell)
		var distance:=INF
		for other in sim.army:
			if other.alive>0: distance=minf(distance,point.distance_squared_to(other.center))
		if distance>best:
			target=point
			best=distance
		if best>=6400: break
	if best<1600 and not emergency: return false
	for man in squad.men: man.pos+=target-squad.center
	squad.center=target
	return true

func _reinforce(emergency:bool):
	if waiting.is_empty(): return
	var available:int=realm.Defense.FIELD_CAP-remaining()[defense_side]
	for id in waiting.keys():
		if available<=0: break
		var record=find_company(defense_side,id)
		if not emergency and (tick<5*HZ or (tick-5*HZ)%(HZ/2)!=0): return
		var f=fighter(id)
		var c=f.company
		if not _arrival(record,c,emergency): continue
		c.alive=c.total
		c.routed=-1
		c.orders.clear()
		for man in c.men:
			man.hp=waiting[id]
			man.died=-100
			man.last_pos=man.pos
			man.move_from=man.pos
		sim.counts[defense_side]+=c.alive
		sim.record_event(f.unit,"主城援军入场" if record.guard_slot<0 else "守军入场")
		waiting.erase(id)
		available-=1

func step():
	super.step()
	if phase=="battle" and not waiting.is_empty(): _reinforce(false)

func _finish():
	if not waiting.is_empty() and sim.winner!=defense_side and sim.counts[1-defense_side]>0:
		var before:=waiting.size()
		_reinforce(true)
		if before>waiting.size():
			sim.winner=-2
			sim.result=""
			return
	super._finish()

# Realm mobilization upgrades the whole faction and is paid immediately, so a
# cancelled edit needs rollback() to restore both the tier and the treasury.
func upgrade_cost(side: int) -> int:
	if side != 0: return 0
	return realm.upgrade_cost(realm.player)

func can_upgrade(side: int) -> bool:
	return side == 0 and phase == "deploy" and upgrade_cost(0) > 0 and gold[0] >= upgrade_cost(0)

func upgrade(side: int) -> bool:
	if not can_upgrade(side): return false
	gold[0] -= upgrade_cost(0)
	realm.tech[realm.player] += 1
	tiers[0] = realm.tech[realm.player]
	realm.money[realm.player] = gold[0]
	return true

func _survivors(side: int) -> Dictionary:
	var troops := []
	var positions := []
	var alive := []
	for company in _field(side):
		var f := fighter(company.id)
		if not f.is_empty() and f.company.alive <= 0: continue
		troops.append(company.kind)
		positions.append(company.cell - legacy_cell_offset(side))
		alive.append(int(unit(company.kind).count) if f.is_empty() else f.company.alive)
	return {"troops":troops,"cells":positions,"alive":alive}

func realm_result() -> Array:
	if fighters.is_empty():
		return [
			{"troops":realm.army[realm.source].duplicate(),"cells":realm.cells[realm.source].duplicate(),"alive":realm.strength[realm.source].duplicate()},
			{"troops":realm.army[realm.dest].duplicate(),"cells":realm.cells[realm.dest].duplicate(),"alive":realm.strength[realm.dest].duplicate()}
		]
	var attacker_side := 0 if realm.owner[realm.source] == realm.player else 1
	var defender_side:=1-attacker_side
	var defenders:=_survivors(defender_side)
	var local:Array=realm.defense.base(realm,realm.dest)
	if local:
		var survivors: Array=realm.defense.damaged.get(realm.dest,realm.full_strength(local)).duplicate()
		for c in armies[defender_side]:
			if c.get("guard_slot",-1)<0: continue
			survivors[c.guard_slot]=c.strength if waiting.has(c.id) else fighter(c.id).company.alive
		defenders.guards=survivors
	return [_survivors(attacker_side),defenders]

# A standoff in the realm ends in a truce unless one side clearly outlasts the
# other; the arena keeps its exact residual-value tie break.
func stalemate_draw(value: Array) -> bool:
	return absf(value[0] - value[1]) <= 0.15 * maxf(value[0], value[1])

func _bot_recruit():
	# No enemy companies exist in the deployment model before the battle starts.
	_restore(1,realm.dest if city == realm.source else realm.source)
	if city==realm.source: _place_guards(1)
	for c in reserve_queue: armies[c.side].append(c)
	reserve_queue.clear()

func sell_value(side: int, company: Dictionary) -> int:
	if company.get("permanent", false):
		return refund(company.kind, side) if faction_passives_enabled and faction_id(side) == "coast" and not company.has("guard_slot") else 0
	return super(side, company)

func sell(side: int,id: int) -> String:
	var company = find_company(side,id)
	if company.has("guard_slot"): return "本地守军不能遣散"
	if company.get("permanent",false):
		if phase != "deploy" or side != 0: return "只能在布阵时遣散"
		gold[side] += sell_value(side, company)
		armies[side].erase(company)
		return ""
	return super(side,id)
