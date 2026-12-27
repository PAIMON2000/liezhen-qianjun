extends RefCounted

signal effect_requested(key: String)

const Realm = preload("res://src/realm.gd")
const Store = preload("res://src/realm_store.gd")
const UI = preload("res://src/pixel_ui.gd")
const AT = preload("res://src/ui_a_theme.gd")
const Chart = preload("res://skins/realm_chart.gd")
const EmberMap = preload("res://src/ember_map.gd")
var atlas
var preview_session := false
var civil_flags := {}

func map_size() -> Vector2:
	return EmberMap.SIZE

func _atlas():
	if not atlas: atlas = EmberMap.new()
	return atlas

func _local_flag(g, faction: int, center: Vector2, height: float) -> void:
	if faction == 18: return
	if faction >= Realm.FIRST_BRANCH:
		if not civil_flags.has(faction):
			var crest: int = r.ROSTER[r.homeland(faction)]
			var dye: Color = _atlas().dyes[faction]
			var thread := Color("ffebae") if r.branch_id(faction)==1 else Color("38211e")
			civil_flags[faction]=ImageTexture.create_from_image(g.room.dyed_banner(crest,dye,thread))
		var dims := Vector2(height*44.0/54,height)
		g.draw_texture_rect(civil_flags[faction],Rect2(center-dims/2,dims),false)
		return
	var nation: int = r.ROSTER[r.player]
	var key := nation * 100 + faction
	if not civil_flags.has(key):
		var thread := Color("a41616") if faction == 17 else Color("1b1918")
		civil_flags[key] = ImageTexture.create_from_image(g.room.dyed_banner(nation,Color("fff9e8"),thread))
	var size := Vector2(height * 44.0/54.0,height)
	g.draw_texture_rect(civil_flags[key],Rect2(center-size/2,size),false)

func _crest(g, faction: int, center: Vector2, height: float) -> void:
	if faction >= 16: _local_flag(g,faction,center,height)
	else: g.room._emblem(g,faction,center,height)

func _opening_title(i: int) -> String:
	return r.sites[r.capitals[i]][0]

const MAP = "res://data/ember/paper.png"
const HEADER = UI.CORNER_SIZE.y
const FOOTER = 64.0
const RAIL = 52.0
const SEA = Color("185174")
const SHADOW = Color("081423dc")
var chart = load(MAP) if ResourceLoader.exists(MAP) else ImageTexture.create_from_image(Image.load_from_file(MAP))
var r = Realm.new()
var zoom = 1.0
var offset = Vector2.ZERO
var confirm = false
var replenish := {}
var names = true
const Intel = preload("res://src/realm_intel.gd")
var intel := false
var incoming := false
const AutoBattle=preload("res://src/realm_auto.gd")
var auto_battle=null
var auto_report:=""
var movement = preload("res://src/realm_march.gd").new()
var occupied = []
var banners = {}
const ARMY_FLAG_HEIGHT := 30.0
var labels = {}
var preview = -1
var store: Store
var slot := 0
var save_slots := []
var choosing_slot := false
var overwrite := false
var difficulty := 1
var save_failed := false
var slot_error := ""

func _init(storage: Store = null) -> void:
	# Scripts instantiating a preview or a test scene must not mutate user saves.
	var tree := Engine.get_main_loop() as SceneTree
	var path := Store.PATH if tree and tree.current_scene else ""
	store = storage if storage else Store.new(path)
	for i in Store.SLOTS:
		save_slots.append(store.read_slot(i))
	choosing_slot = save_slots.any(func(item): return item.status != "empty")
	r.configure_map(true)

func checkpoint(effect: String = "") -> bool:
	if r.player < 0:
		return false
	# A persistent storage error must not mask every subsequent map action.
	var warn := not save_failed or effect == "save"
	save_failed = save_slots[slot].status == "unavailable" or not store.save(slot, r)
	if save_failed and warn and effect not in ["victory", "defeat"]:
		effect_requested.emit("error")
	elif effect != "":
		effect_requested.emit(effect)
	return not save_failed

func save_edit() -> void:
	checkpoint("save")

func _map_change(effect: String) -> void:
	# A campaign result takes precedence over the move that triggered it.
	if r.end != "":
		effect = "defeat"
	elif r.milestone:
		effect = "victory"
	checkpoint(effect)

func settle(outcome: int, forfeited: bool = false, battle = null) -> void:
	var attacking: bool = r.owner[r.source] == r.player
	var survivors: Array = battle.realm_result() if battle else []
	if survivors.size() == 2:
		var side := 0 if attacking else 1
		var troops: Array = survivors[side].troops
		var alive: Array = survivors[side].get("alive", [])
		var cost: int = r.replenish_quote(troops, alive)
		if cost > 0:
			var hurt := 0
			for j in troops.size():
				var full := int(r.catalog.unit(troops[j]).count)
				hurt += full - (int(alive[j]) if j < alive.size() else full)
			replenish = {"troops": troops.duplicate(), "cost": cost, "hurt": hurt,
				"source": r.source, "dest": r.dest}
	_finish_settle(outcome, forfeited, survivors, attacking)

func _finish_settle(outcome: int, forfeited: bool, survivors: Array, attacking: bool) -> void:
	r.resolve(-1 if outcome < 0 else (r.player if outcome == 0 else r.enemy()), forfeited, survivors)
	if auto_report: r.news=auto_report
	var effect := "capture" if outcome == 0 and attacking else "move"
	_map_change("alert" if outcome > 0 else effect)

# Paid reinforcement musters every survivor at once and may overdraw the
# treasury. Declining keeps the wounds; they heal a little each day instead.
func _replenish_choice(accept: bool) -> void:
	var offer := replenish
	replenish = {}
	if accept:
		r.money[r.player] -= int(offer.cost)
		# Survivors hold the captured or defended city, stay put after a truce,
		# or wait in the capital reserve after a retreat.
		var healed := false
		for site in [offer.dest, offer.source, r.capitals[r.player]]:
			if site >= 0 and r.owner[site] == r.player and r.army[site] == offer.troops:
				r.strength[site] = r.full_strength(offer.troops)
				healed = true
				break
		if not healed:
			for entry in r.reserves[r.player]:
				if entry.troops == offer.troops:
					entry.strength = r.full_strength(offer.troops)
					break
	r.news = ("补员 −%d 金 · 伤兵满编归队" % offer.cost) if accept else "伤兵带伤休整 · 每日恢复一成"
	if auto_report:
		r.news=auto_report
		auto_report=""
	checkpoint("coin" if accept else "move")

func _start(g) -> void:
	r.start_ember(preview, difficulty)
	zoom = 4.8
	focus(g, r.selected)
	checkpoint("move")

func _choose(g, key: String) -> void:
	if overwrite:
		if key == "realm_overwrite":
			overwrite = false
			_start(g)
		elif key in ["realm_exit", "realm_cancel"]:
			overwrite = false
		return
	if key == "realm_exit":
		if not choosing_slot and save_slots.any(func(item): return item.status != "empty"):
			choosing_slot = true
		else:
			g._leave_world()
		return
	if choosing_slot:
		if key.begins_with("realm_new_") or key.begins_with("realm_resume_"):
			var i := int(key.get_slice("_", 2))
			if i not in range(Store.SLOTS):
				return
			slot = i
			if key.begins_with("realm_resume_"):
				if not store.restore(slot, r):
					slot_error = "读取失败，请退出后重试"
					effect_requested.emit("error")
					return
				zoom = 4.8
				focus(g, r.selected)
				effect_requested.emit("move")
				if r.source >= 0:
					g._encounter()
			else:
				preview = -1
				difficulty = 1
			choosing_slot = false
			slot_error = ""
		return
	if key == "realm_slots":
		choosing_slot = true
	elif key == "realm_level":
		difficulty = (difficulty + 1) % Realm.DIFFICULTIES.size()
	elif key.begins_with("realm_pick_"):
		preview = int(key.get_slice("_", 2))
		effect_requested.emit("select")
	elif key == "realm_begin" and preview in range(r.ROSTER.size()):
		if save_slots[slot].status in ["empty", "retired"]:
			_start(g)
		else:
			overwrite = true

func area(g) -> Rect2:
	# Leave the entire control rail outside the map, including at maximum pan.
	var bounds := UI.content_bounds(g.w)
	return Rect2(bounds.position.x, HEADER, bounds.size.x - RAIL, g.h - HEADER - FOOTER)

func factor(g) -> float:
	var bounds = area(g).size
	return minf(bounds.x / map_size().x, bounds.y / map_size().y) * zoom

func map_rect(g) -> Rect2:
	var extent = map_size() * factor(g)
	return Rect2(area(g).get_center() + offset - extent / 2, extent)

func can_navigate() -> bool:
	return auto_battle==null and not intel and not incoming and movement.dest<0 and r.player >= 0 and not confirm and replenish.is_empty() and not r.milestone and not r.strategy_due and r.end.is_empty()

func _clamp_offset(g, proposed: Vector2, manual := false) -> Vector2:
	var limit = ((map_size() * factor(g) - area(g).size) / 2).max(Vector2.ZERO)
	# Keep the pinch anchor stable as a letterboxed map starts filling the view.
	# The ocean layer fills this narrow allowance. Full overview stays centered.
	var inset := clampf((zoom - 1.0) * 12.0, 0.0, 16.0)
	if manual: limit += Vector2.ONE * inset
	return proposed.clamp(-limit, limit)

func pan(g, delta: Vector2) -> void:
	if can_navigate():
		offset = _clamp_offset(g, offset + delta, true)

func magnify(g, k: float, at: Vector2, drag: Vector2 = Vector2.ZERO) -> void:
	if not can_navigate():
		return
	var old = zoom
	zoom = clampf(zoom * k, 1, 8.0)
	# Clamp once, after combining finger separation and midpoint motion.
	pan(g, (at - area(g).get_center() - offset) * (1 - zoom / old) + drag)

func pos(g, i: int) -> Vector2:
	return area(g).get_center() + offset + (_atlas().site(i) - map_size() / 2) * factor(g)

func focus(g, i: int) -> void:
	if i >= 0:
		offset = _clamp_offset(g, offset + area(g).get_center() - pos(g, i))

func _city_at(g, point: Vector2) -> int:
	# A painted banner takes priority over a neighbouring site's generous tap radius.
	var hit := -1
	var nearest := INF
	for i in banners:
		var flag: Rect2 = banners[i]
		if not flag.has_point(point): continue
		var d := flag.get_center().distance_squared_to(point)
		if d < nearest:
			hit = i
			nearest = d
	if hit<0:
		for i in movement.hitboxes:
			for box in movement.hitboxes[i]:
				if box.has_point(point):
					hit = i
					nearest = point.distance_squared_to(box.get_center())
					break
			if hit>=0: break
	if hit >= 0:
		for i in occupied.size():
			if occupied[i].has_point(point) and pos(g,i).distance_squared_to(point) < nearest:
				hit = i
				nearest = pos(g,i).distance_squared_to(point)
		return hit
	for i in labels:
		if labels[i].has_point(point): return i
	var best = -1
	var radius = clampf(zoom * 12, 14, 22)
	for i in r.owner.size():
		var distance = point.distance_to(pos(g, i))
		if distance < radius:
			best = i
			radius = distance
	return best

func tap(g, point: Vector2) -> void:
	if not can_navigate() or not area(g).has_point(point):
		return
	var best = _city_at(g, point)
	if zoom < EmberMap.REGION and best >= 0:
		if not _atlas().overview_site(r,best):
			zoom = 2.4
			focus(g,best)
			return
	r.news = ""
	if best>=0 and r.owner[best]!=r.player and r.owner[r.selected]==r.player:
		r.target=best
		intel=true
		effect_requested.emit("select")
		return
	if best>=0 and r.owner[r.selected]==r.player and r.army[r.selected]:
		var path = r.route(r.selected,best)
		if best!=r.selected and path.is_empty():
			if best in r.paths[r.selected] and not r.can_enter(r.selected,best): r.news = "第6日开放外战"
			elif r.owner[best]==r.player and r.army[best]: r.news = "此处已有我军驻守"
			else: r.news = "路线不通 · 须经己方领地或渡口"
		if path.size()>1 and r.remaining(r.selected)<r.move_cost(path[1]):
			movement.warn(r.selected)
			r.target = -1
			effect_requested.emit("error")
			r.news = "行动点不足 · 本段需要 %d 点" % r.move_cost(path[1])
			return
	if best>=0 and r.owner[best]==r.player and r.army[best] and r.remaining(best)==0:
		movement.warn(best)
	if best < 0 or best == r.selected:
		if r.target >= 0 or best >= 0:
			effect_requested.emit("select")
		r.target = -1
	elif r.owner[r.selected] == r.player and r.valid(r.selected, best):
		r.target = best
		effect_requested.emit("order")
	elif r.owner[r.selected] == r.player and r.route(r.selected,best).size() > 1 and not r.spent[r.selected]:
		r.target = best
		effect_requested.emit("order")
	else:
		r.selected = best
		r.target = -1
		effect_requested.emit("select")

func _select(g, city: int) -> void:
	r.selected = city
	r.target = -1
	r.news = ""
	focus(g, city)

func _find_army(g) -> void:
	# Cycle through ready armies first, then spent armies if no army can march.
	for pass_id in 2:
		for k in r.owner.size():
			var i = (r.selected + k + 1) % r.owner.size()
			if r.owner[i] == r.player and r.army[i] and (pass_id == 1 or not r.spent[i]):
				_select(g, i)
				return
	_select(g, r.capitals[r.player])

func _begin_auto(g):
	if r.player<0 or r.end or r.strategy_due or r.milestone: return
	if intel:
		if r.source>=0 or r.selected<0 or r.target<0 or Intel.blocked(r,r.selected,r.target): return
		if r.target not in r.paths[r.selected] or not r.guarded(r.target): return
		if not r.march_toward(r.selected,r.target): return
		intel=false
		checkpoint()
	elif not incoming or r.source<0 or r.owner[r.dest]!=r.player: return
	incoming=false
	var seed_value:int=hash([r.rng.seed,r.day,r.source,r.dest,r.remaining(r.source)])
	auto_battle=AutoBattle.new(seed_value)
	if not auto_battle.begin(r,Chart.BATTLEFIELDS[r.homes[r.dest]]):
		auto_battle=null
		g._encounter()

func advance_auto(g):
	if not auto_battle.advance(): return
	var battle=auto_battle
	auto_battle=null
	auto_report=battle.report()
	settle(battle.outcome,false,battle)
	if not replenish: auto_report=""
	if r.selected>=0: focus(g,r.selected)

func command(g, key: String) -> void:
	if auto_battle!=null: return
	if key=="realm_auto":
		_begin_auto(g)
		return
	var p = r.player
	if incoming:
		if key=="realm_defend":
			incoming=false
			g._encounter()
		return
	if intel:
		if key in ["realm_exit","realm_stay","realm_cancel"]:
			intel=false
			r.target=-1
			effect_requested.emit("select")
			return
		if key=="realm_move":
			if Intel.blocked(r,r.selected,r.target)!="": return
		elif key=="realm_enlist":
			if r.owner[r.target]!=16 or r.remaining(r.selected)<1 or r.money[p]<r.Opening.price(r): return
		else: return
		intel=false
	elif key=="realm_move" and r.target>=0 and r.owner[r.target]!=p:
		intel=true
		return
	if p < 0:
		_choose(g, key)
		return
	if not replenish.is_empty():
		if key == "realm_replenish_yes": _replenish_choice(true)
		elif key == "realm_replenish_no": _replenish_choice(false)
		return
	if r.milestone:
		if key in ["realm_continue", "realm_exit"]:
			r.milestone = 0
			checkpoint()
		elif key == "realm_finish" and checkpoint("victory"):
			g._leave_world()
		return
	if r.strategy_due:
		if key.begins_with("realm_strategy_"):
			var kind := int(key.get_slice("_",2))
			if r.choose_strategy(kind): checkpoint("select")
		return
	if confirm:
		if key == "realm_stay":
			confirm = false
		elif key == "realm_confirm" and checkpoint("save"):
			g._leave_world()
		elif key == "realm_abandon" and save_failed:
			g._leave_world()
		return
	if key == "realm_exit":
		if r.end != "":
			checkpoint()
			g._leave_world()
		else:
			checkpoint()
			confirm = true
		return
	if not can_navigate():
		return
	match key:
		"realm_build":
			var site = r.target if r.target >= 0 else r.selected
			if site >= 0 and r.owner[site] == p:
				if not r.army[site] and r.forces(p) >= r.LIMIT:
					r.news = "最多五支军团"
					r.target = -1
					effect_requested.emit("error")
				else:
					g._encounter(site)
			return
		"realm_rotate":
			r.rotate(p)
			_select(g, r.capitals[p])
			checkpoint("move")
		"realm_home":
			_select(g, r.capitals[p])
			effect_requested.emit("select")
		"realm_names":
			names = not names
		"realm_enlist":
			if r.enlist_guard(): _map_change("capture")
		"realm_move":
			var path: Array = r.route(r.selected,r.target)
			if r.owner[r.selected] == p and path.size() > 1 and r.valid(r.selected,path[1]):
				var cities: int = r.owner.count(p)
				var from_site:int = r.selected
				var points:int = r.remaining(from_site)
				r.march_toward(r.selected,r.target)
				if r.source<0 and r.army[path[1]] and not r.strategy_due and not r.milestone and not r.end:
					movement.begin(g,self,from_site,path[1],points)
				_map_change("capture" if r.owner.count(p) > cities else "move")
			else:
				checkpoint("error")
		"realm_cancel":
			r.target = -1
		"realm_day":
			var cities: int = r.owner.count(p)
			var shortfall: bool = r.money[p] + r.income(p) < r.upkeep(p)
			r.next_day()
			var danger: bool = shortfall or r.source >= 0 or r.owner.count(p) < cities
			_map_change("alert" if danger else "coin")
		"realm_plus":
			magnify(g, 1.45, area(g).get_center())
		"realm_minus":
			magnify(g, 1 / 1.45, area(g).get_center())
		"realm_find":
			_find_army(g)
			effect_requested.emit("select")
	if r.source >= 0:
		if r.owner[r.dest]==p:
			incoming=true
			focus(g,r.dest)
		else: g._encounter()
	elif key=="realm_day" and r.target>=0 and r.owner[r.target]!=p:
		intel=true
	elif movement.dest<0 and r.selected >= 0 and key == "realm_move":
		focus(g, r.selected)

func _a_button(g, key: String, area: Rect2, title: String, primary := false, enabled := true, size := 15, _tab := false, _switching := false) -> void:
	AT.labeled_button(g, key, area, title, primary, enabled, size)


func draw(g) -> void:
	if auto_battle!=null:
		g.draw_rect(Rect2(0,0,g.w,g.h),SEA)
		Intel.draw(g,self)
		return
	if r.player < 0:
		if choosing_slot:
			_slot_page(g)
		else:
			_picker(g)
			if overwrite:
				_overwrite_dialog(g)
		return
	offset = _clamp_offset(g, offset)
	var screen := Rect2(0, 0, g.w, g.h)
	var box = map_rect(g)
	if not box.encloses(screen):
		_ocean(g, screen, box)
	_atlas().draw(g,self,box)
	occupied.clear()
	banners.clear()
	movement.hitboxes.clear()
	labels.clear()
	for i in r.owner.size():
		_city(g, i)
	for i in r.owner.size():
		if r.army[i]:
			_banner(g, i)
	for i in banners:
		if r.owner[i]==r.player: movement.draw(g,self,i)
	if names and zoom >= EmberMap.DETAIL:
		for i in r.owner.size():
			if r.settlements[i] == r.Settlement.CITY: _label(g,i)
	_hud(g)
	if intel or incoming:
		Intel.draw(g,self)
	elif not replenish.is_empty():
		_replenish_modal(g)
	elif r.milestone or r.strategy_due or confirm or r.end != "":
		_modal(g)


func _replenish_modal(g) -> void:
	g.buttons.clear()
	g.draw_rect(Rect2(0, 0, g.w, g.h), SHADOW)
	var x: float = g.w / 2 - 214
	var y: float = g.h / 2 - 112
	AT.chamfer(g, Rect2(x, y, 428, 224), 8.0, Color(5/255.0, 15/255.0, 25/255.0, 0.95), AT.CARD_BORDER, AT.BUTTON_HIGHLIGHT)
	g._text(x, y + 42, 428, auto_report if auto_report else "伤兵补员", 15 if auto_report else 23, g.GOLD)
	g._text(x, y + 74, 428, "%d 名伤兵 · 立即补满 %d 金（国库可透支）" % [replenish.hurt, replenish.cost], 15)
	g._text(x, y + 100, 428, "拒绝则带伤上阵，每日恢复一成", 13, g.DIM)
	g._text(x, y + 122, 428, "维护费按实际人数计，补员价按缺员军饷折算", 13, g.DIM)
	_a_button(g, "realm_replenish_no", Rect2(x + 20, y + 156, 180, 48), "带伤休整", false, true, 15)
	_a_button(g, "realm_replenish_yes", Rect2(x + 216, y + 156, 192, 48), "补员 −%d 金" % replenish.cost, true, true, 15)

func _ocean(g, bounds: Rect2, box: Rect2) -> void:
	g.draw_texture_rect(_atlas().ocean, bounds, true)
	for y in range(int(bounds.position.y + 4), int(bounds.end.y), 12):
		for x in range(4 + (y * 13) % 23, int(bounds.end.x), 23):
			if not box.has_point(Vector2(x, y)) and (x+y)%4==0:
				var wave := Color("95dce833") if (x + y) % 3 else Color("12395580")
				g.draw_rect(Rect2(x, y + (x * 17) % 5, 2 + (x + y) % 4, 0.6), wave)
	# The meadow's compass fits in the open sea on wide screens.
	if box.position.x < 48:
		return
	var center := Vector2(box.position.x * 0.5, bounds.get_center().y)
	var brass := Color("ffe4a583")
	for radius in [14, 16]:
		g.draw_arc(center, radius, 0, TAU, 48, brass, 0.6, true)
	for i in 8:
		var dir := Vector2.UP.rotated(i * PI / 4)
		var flank := dir.orthogonal() * 3
		var tip := center + dir * (21 if i % 2 == 0 else 10)
		g.draw_colored_polygon([center, center + flank, tip], Color("ffe4a5b0"))
		g.draw_colored_polygon([center, center - flank, tip], Color("ffe4a53a"))

func _wings(g, center: Vector2, gap: float, length: float) -> void:
	for sign_x in [-1, 1]:
		var p = center + Vector2(gap * sign_x, 0)
		g.draw_line(p, p + Vector2(length * sign_x, 0), UI.BRASS, 1)
		g.draw_rect(Rect2(p - Vector2(4, 2), Vector2(8, 4)), g.GOLD)
		g.draw_rect(Rect2(p - Vector2(2, 4), Vector2(4, 8)), g.GOLD)

func _slot_page(g) -> void:
	var screen := Rect2(0, 0, g.w, g.h)
	UI.cover(g, chart, screen)
	g.draw_rect(screen, Color(3/255.0, 11/255.0, 18/255.0, 0.68))
	var width := UI.content_bounds(g.w).size.x
	var x: float = (g.w - width) / 2
	UI.strip(g, Rect2(0, 0, g.w, HEADER), true)
	_a_button(g, "realm_exit", Rect2(x, 5, 80, 44), "返回")
	g._settings_button(Rect2(x + 86, 5, 44, 44))
	g._text(x, 34, width, "风云际会  ·  本机存档", 20, g.GOLD)
	UI.divider(g, Vector2(x + width - 65, 27), 59)
	var pitch := (width + 10) / Store.SLOTS
	var height := minf(g.h - HEADER - 48, 300)
	var top: float = (g.h + HEADER - height - 32) / 2
	for i in Store.SLOTS:
		var left := x + i * pitch
		var card := Rect2(left, top, pitch - 10, height)
		var data: Dictionary = save_slots[i]
		var ready: bool = data.status == "ready"
		AT.chamfer(g, card, 6.0, Color(5/255.0, 15/255.0, 25/255.0, 0.86 if ready else 0.58), AT.CARD_BORDER if ready else AT.BUTTON_BORDER, AT.BUTTON_HIGHLIGHT)
		var center := card.get_center().x
		var button_y := card.end.y - 58
		var title := "存档 %d" % (i + 1)
		if ready or data.status == "ended":
			title += " · 烬环海240"
		g._text(left, top + 25, card.size.x, title, 14, g.GOLD)
		if ready or data.status == "ended":
			var margin := height - 254
			g.room._emblem(g, data.player, Vector2(center, top + 59 + margin / 2), 48 + margin / 2)
			g._text(left, button_y - 92, card.size.x, g.room.CIVILIZATIONS[data.player], 17)
			var progress := "%s  ·  第 %d 日  ·  %d 城" % [
				Realm.DIFFICULTIES[data.difficulty], data.day, data.owner.count(data.player)
			]
			g._text(left, button_y - 69, card.size.x, progress, 13, g.DIM)
			if ready:
				var label := "继续战役" if data.source < 0 else "继续布阵"
				_a_button(g, "realm_resume_%d" % i, Rect2(left + 12, button_y - 52, pitch - 34, 46), label, true)
			else:
				g._text(left, button_y - 18, card.size.x, "战役已结束", 15, g.DIM)
		else:
			var empty: bool = data.status == "empty"
			var label := "空存档" if empty else ("存储不可用" if data.status == "unavailable" else "存档已损坏")
			var accent = g.DIM if empty else g.RED
			UI.icon(g, "pve", Vector2(center, top + height * 0.35), accent, 3.2)
			g._text(left, top + height * 0.55, card.size.x, label, 16, accent)
		_a_button(g, "realm_new_%d" % i, Rect2(left + 12, button_y, pitch - 34, 46), "新战役", data.status in ["empty", "retired"])
	var hint := "自动保存在本机  ·  战斗中断后从本场战前布阵继续"
	g._text(x, g.h - 12, width, hint if slot_error == "" else slot_error, 13, g.WHITE if slot_error == "" else g.RED)

func _overwrite_dialog(g) -> void:
	g.buttons.clear()
	g.draw_rect(Rect2(0, 0, g.w, g.h), SHADOW)
	var x: float = g.w / 2.0 - 218
	var y: float = g.h / 2.0 - 102
	AT.chamfer(g, Rect2(x, y, 436, 204), 8.0, Color(5/255.0, 15/255.0, 25/255.0, 0.95), AT.CARD_BORDER, AT.BUTTON_HIGHLIGHT)
	var data: Dictionary = save_slots[slot]
	var title := "覆盖存档 %d？" % (slot + 1)
	var detail := "现有存档无法读取，覆盖后无法恢复"
	var action := "覆盖并启程"
	if data.status in ["ready", "ended"]:
		detail = "%s第 %d 日的进度将被覆盖，无法恢复" % [g.room.CIVILIZATIONS[data.player], data.day]
	elif data.status == "unavailable":
		title = "本机存储不可用"
		detail = "本次战役无法保存，退出后进度丢失"
		action = "仍然启程"
	g._text(x, y + 54, 436, title, 21, g.GOLD)
	g._text(x, y + 96, 436, detail, 15)
	_a_button(g, "realm_cancel", Rect2(x + 20, y + 132, 192, 48), "取消", true)
	_a_button(g, "realm_overwrite", Rect2(x + 224, y + 132, 192, 48), action)

func _picker(g) -> void:
	var screen = Rect2(0, 0, g.w, g.h)
	UI.cover(g, chart, screen)
	g.draw_rect(screen, Color(3/255.0, 11/255.0, 18/255.0, 0.72))
	var width = UI.content_bounds(g.w).size.x
	var x = (g.w - width) / 2
	var step_y = minf(76, (g.h - HEADER - FOOTER - 10) / 4)
	var y = (g.h + HEADER - FOOTER - 4 * step_y + 6) / 2
	var step_x = (width + 6) / 4
	UI.strip(g, Rect2(0, 0, g.w, HEADER), true)
	_a_button(g, "realm_exit", Rect2(x, 5, 44, 44), "")
	g.renderer.ribbon.draw_icon(g, "back", Vector2(x + 22, 27))
	_a_button(g, "realm_slots", Rect2(x + 47, 5, 70, 44), "存档 %d" % (slot + 1), false, true, 14, false, true)
	_a_button(g, "realm_level", Rect2(x + 120, 5, 92, 44), "难度 %s" % Realm.DIFFICULTIES[difficulty], false, true, 14, false, true)
	g._settings_button(Rect2(x + 215, 5, 44, 44))
	g._text(x + 266, 34, 148, "烬环海 · 240 城", 16, g.GOLD)

	for i in r.ROSTER.size():
		var rect = Rect2(x + (i % 4) * step_x, y + (i / 4) * step_y, step_x - 6, step_y - 6)
		_faction_card(g, i, rect)
	var bottom = g.h - FOOTER
	UI.strip(g, Rect2(0, bottom, g.w, FOOTER), false)
	var cta = minf(236, width * 0.30)
	var summary = width - cta - 12
	var hint := "一城起兵 · 五日内战，第六日开境" if preview < 0 else "%s · %s · 一城起兵" % [g.room.CIVILIZATIONS[preview], _opening_title(preview)]
	g._text(x, bottom + 26, summary, hint, 15, g.GOLD)
	var rules := "开局 %d 金  ·  每军每日 3 点  ·  交战 2 点" % Realm.START_GOLD[difficulty]
	g._text(x, bottom + 49, summary, rules, 12, g.DIM)
	_a_button(g, "realm_begin", Rect2(x + width - cta, bottom + 9, cta, 46), "启程", true, preview >= 0, 18)

func _faction_card(g, i: int, rect: Rect2) -> void:
	var active = preview == i
	var key = "realm_pick_%d" % i
	AT.chamfer(g, rect, 6.0, Color(8/255.0, 24/255.0, 38/255.0, 0.94) if active else Color(5/255.0, 15/255.0, 25/255.0, 0.80), AT.CARD_BORDER if active else AT.BUTTON_BORDER, AT.BUTTON_HIGHLIGHT)
	g.buttons[key] = rect
	if g.pressed_key == key and not g.moved:
		g.draw_rect(rect.grow(-2), Color("ffffff22"))
	var crest = minf(rect.size.y - 4, 56)
	var left = rect.position.x + crest + 8
	var center = rect.get_center().y
	g.room.standard(g, r.ROSTER[i], Vector2(rect.position.x + crest / 2 + 5, center - crest * 0.48), crest * 0.78, false, active)
	g._text(left, center - 2, rect.end.x - left - 13, g.room.CIVILIZATIONS[i], 15, g.WHITE)
	g._text(left, center + 15, rect.end.x - left - 13, "首都 " + _opening_title(i), 11, g.GREEN if active else g.DIM)
	if active:
		UI.icon(g, "check", Vector2(rect.end.x - 13, rect.position.y + 12), g.GREEN, 1.0)

func _modal(g) -> void:
	g.buttons.clear()
	g.draw_rect(Rect2(0, 0, g.w, g.h), SHADOW)
	if r.strategy_due and not r.milestone and r.end == "":
		_strategy_modal(g)
		return
	var x = g.w / 2 - 194
	var y = g.h / 2 - 117
	AT.chamfer(g, Rect2(x, y, 388, 234), 8.0, Color(5/255.0, 15/255.0, 25/255.0, 0.95), AT.CARD_BORDER, AT.BUTTON_HIGHLIGHT)
	_wings(g, Vector2(g.w / 2, y + 46), 50, 100)
	g.room._emblem(g, r.player, Vector2(g.w / 2, y + 46), 72)
	if confirm:
		AT.labeled_button(g, "settings", Rect2(x + 16, y + 16, 70, 44), "设置", false, true, 13)
	var title = "战役菜单" if confirm else r.end
	var detail = "本机存档 %d  ·  %s  ·  第 %d 日已保存" % [slot + 1, Realm.DIFFICULTIES[r.difficulty], r.day] if confirm else "第 %d 日  ·  战役结束" % r.day
	if confirm and preview_session: detail = "观战试玩 · 本局仅在当前窗口内保留"
	if confirm and save_failed:
		title = "保存失败"
		detail = "退出将丢失未保存的进度"
	if r.milestone:
		title = "半壁江山 · 战役胜利" if r.milestone == 50 else "天下一统 · 全境胜利"
		detail = "第 %d 日    ·    %d / %d 城    ·    占领 %d%%" % [r.day, r.owner.count(r.player), r.sites.size(), r.milestone]
	g._text(x, y + 112, 388, title, 23, g.GOLD)
	if r.milestone == 50:
		g._text(x, y + 135, 388, detail, 14)
		var interval: int = Realm.Coalition.INTERVAL[r.difficulty]
		g._text(x, y + 156, 388, "包围网 · 每 %d 日边境增援 · 40 城以下瓦解" % interval, 13, g.RED)
	else:
		g._text(x, y + 145, 388, detail, 15, g.RED if save_failed else g.WHITE)
	if confirm and save_failed:
		_a_button(g, "realm_stay", Rect2(x + 12, y + 168, 112, 46), "返回", true)
		_a_button(g, "realm_confirm", Rect2(x + 132, y + 168, 120, 46), "重试并退出")
		_a_button(g, "realm_abandon", Rect2(x + 260, y + 168, 116, 46), "放弃并退出")
	elif confirm:
		_a_button(g, "realm_stay", Rect2(x + 20, y + 168, 168, 46), "继续战役", true)
		_a_button(g, "realm_confirm", Rect2(x + 200, y + 168, 168, 46), "退出试玩" if preview_session else "保存并退出")
	elif r.milestone == 50:
		_a_button(g, "realm_finish", Rect2(x + 20, y + 168, 168, 46), "完成战役", true)
		_a_button(g, "realm_continue", Rect2(x + 200, y + 168, 168, 46), "挑战 %d 城" % r.sites.size())
	elif r.milestone:
		_a_button(g, "realm_finish", Rect2(x + 74, y + 168, 240, 46), "完成战役", true)
	else:
		_a_button(g, "realm_exit", Rect2(x + 74, y + 168, 240, 46), "返回主菜单", true)

func _strategy_modal(g) -> void:
	var width := minf(UI.CONTENT_WIDTH, g.w-32)
	var height := 258.0
	var x: float = (g.w-width)/2
	var y: float = (g.h-height)/2
	AT.chamfer(g, Rect2(x, y, width, height), 8.0, Color(5/255.0, 15/255.0, 25/255.0, 0.95), AT.CARD_BORDER, AT.BUTTON_HIGHLIGHT)
	g._text(x,y+40,width,"军略抉择 · %d 城" % r.strategy_due,23,g.GOLD)
	g._text(x,y+65,width,"选择一项，本局持续生效；相同军略可以叠加",13,g.DIM)
	var pitch := (width-32)/3
	for i in Realm.STRATEGY_NAMES.size():
		var left: float = x+16+i*pitch
		var card := Rect2(left,y+82,pitch-10,108)
		AT.chamfer(g, card, 6.0, Color(5/255.0, 15/255.0, 25/255.0, 0.82), AT.BUTTON_BORDER, AT.BUTTON_HIGHLIGHT)
		g._text(left,card.position.y+30,card.size.x,Realm.STRATEGY_NAMES[i],18,g.GOLD)
		g._text(left,card.position.y+61,card.size.x,Realm.STRATEGY_DETAILS[i],13,g.WHITE)
		g._text(left,card.position.y+86,card.size.x,"已选 %d 级" % r.strategy_count(i),12,g.DIM)
		_a_button(g, "realm_strategy_%d" % i,Rect2(left,y+202,pitch-10,44),"选择",true,true,15)

func _city(g, i: int) -> void:
	# The landmark belongs to the terrain. Only the army, crest and capital move.
	var p := pos(g, i)
	var radius: float = _atlas().width(i, r) * factor(g) * 0.5
	var box := Rect2(p - Vector2(radius, radius * 1.14), Vector2(radius * 2, radius * 2))
	var building: int = r.homes[i] if r.settlements[i] == r.Settlement.CITY else 15 + r.settlements[i]
	occupied.append(_atlas().building_rect(building,p,maxf(6.0,radius*2)))
	if not area(g).intersects(box.grow(6)):
		return
	if i == r.selected or i == r.target:
		var accent = g.RED if i == r.target and r.owner[i] != r.player else g.GOLD
		if r.homes[i] == 0:
			var frame: Rect2 = _atlas().building_rect(building,p,maxf(6.0,radius*2)).grow(2)
			var edge := clampf(radius*0.55,3,7)
			var hostile: bool = r.owner[i] != r.player
			var trim := Color("ff7650") if hostile else Color("ffe294")
			for dx in [-1,1]:
				for dy in [-1,1]:
					var corner := frame.get_center() + Vector2(dx,dy)*frame.size*0.5
					var points := PackedVector2Array([corner-Vector2(dx*edge,0),corner,corner-Vector2(0,dy*edge)])
					g.draw_polyline(points,Color("4b281c"),3.5,true)
					g.draw_polyline(points,trim,1.6,true)
					g.draw_circle(corner,1.3,trim)
			return
		var arm := clampf(radius * 0.48, 4, 7)
		for dx in [-1, 1]:
			for dy in [-1, 1]:
				var corner := box.get_center() + Vector2(dx, dy) * (radius + 1)
				var mark := [corner - Vector2(dx * arm, 0), corner, corner - Vector2(0, dy * arm)]
				g.draw_polyline(mark, UI.INK, 4)
				g.draw_polyline(mark, accent, 2)

func _roof_anchor(roof: Rect2) -> Vector2:
	return Vector2(roof.get_center().x,roof.position.y + minf(6.0,roof.size.y*0.26))


func _mast_rect(anchor: Vector2, height: float) -> Rect2:
	var width := height * 44.0 / 54.0
	return Rect2(anchor.x - width/2, anchor.y - height, width, height)


func _banner(g, i: int) -> void:
	var p = pos(g, i)
	if not area(g).grow(24).has_point(p) and i!=movement.dest:
		return
	var nation = r.ROSTER[r.player if r.local_actor(r.owner[i]) else r.homeland(r.owner[i])]
	var roof: Rect2 = occupied[i]
	var height := ARMY_FLAG_HEIGHT
	var anchor := _roof_anchor(roof)
	if i==movement.dest: anchor = movement.moving_anchor(g,self,anchor)
	var flag := _mast_rect(anchor,height)
	banners[i] = flag
	var flag_top := flag.position + Vector2(flag.size.x/2,0)
	g.draw_line(anchor-Vector2(0,height*0.48),anchor+Vector2(0,1),Color("573b25"),1.2)
	if r.owner[i] >= 16:
		_local_flag(g,r.owner[i],flag_top+Vector2(0,height/2),height)
	else:
		g.room.standard(g, nation, flag_top, height * 44 / 54)


func _city_caption(g, i: int, fs: int, length: int) -> Rect2:
	var atlas = _atlas()
	var rect: Rect2 = atlas.building_rect(r.homes[i], pos(g,i), maxf(6,atlas.width(i,r)*factor(g)))
	var span := fs * (length + 0.5)
	return Rect2(rect.get_center().x - span/2, rect.end.y + 2, span, fs + 2)


func _label(g, i: int) -> void:
	var p := pos(g, i)
	if not area(g).has_point(p):
		return
	var caption: String = r.sites[i][0]
	var fs := clampi(roundi(zoom * 2.5), 7, 14)
	var bounds := _city_caption(g,i,fs,caption.length())
	for other in banners.values():
		if bounds.intersects(other): return
	for other in labels.values():
		if bounds.grow(1).intersects(other): return
	var protected_area := bounds.grow(1)
	for other in occupied:
		if protected_area.has_point(other.get_center()): return
	labels[i] = bounds
	g._text(bounds.position.x, bounds.position.y + fs, bounds.size.x, caption, fs, Color("241c19cc"))


func _ledger(g, cities: int, forces: int) -> void:
	var p = r.player
	UI.strip(g, Rect2(0, 0, g.w, HEADER), true)
	AT.menu(g, "realm_exit", false, true)
	var anchor := AT.menu_box(g)
	g.room._emblem(g, p, Vector2(anchor.end.x + 30, 17), 25)
	g._text(anchor.end.x + 2, 45, 56, g.room.CIVILIZATIONS[p], 12, g.GOLD)
	var income: int = r.income(p)
	var upkeep: int = r.upkeep(p)
	var net := income - upkeep
	var shortfall: int = maxi(0, -net - r.money[p])
	var balance := "%d 金" % shortfall if shortfall > 0 else "%+d" % net
	var stats = [
		["保护期" if r.day <= 5 else Realm.DIFFICULTIES[r.difficulty], "第%d日" % r.day, g.WHITE, 0.16],
		[Realm.Coalition.STAGE_NAMES[r.coalition_stage] if r.coalition_stage > 0 else ("列国整军" if r.arms_race else "城邦"), "%d/%d" % [cities, r.sites.size()], g.GOLD, 0.15],
		["军团", "%d/%d" % [forces, r.LIMIT], g.WHITE, 0.12],
		["国库", str(r.money[p]), g.GOLD, 0.16],
		["收入", "+%d" % income, g.GREEN, 0.13],
		["维护", "−%d" % upkeep, g.RED, 0.13],
		["将欠饷" if shortfall > 0 else "日结余", balance, g.GREEN if net >= 0 else g.RED, 0.15],
	]
	var left := anchor.end.x + 60
	var available := UI.header_end(g.w, UI.content_bounds(g.w).end.x) - left
	for stat in stats:
		var width = available * stat[3]
		if not AT.mist(g): g.draw_rect(Rect2(left, 11, 1, 32), g.LINE)
		g._text(left, 20, width, stat[0], 11, g.DIM)
		g._text(left + 3, 41, width - 6, stat[1], 15, stat[2])
		left += width

func _rail(g) -> void:
	var bounds = area(g)
	var x = bounds.end.x + 4
	var step = bounds.size.y / 3
	var y = bounds.position.y + (step - 44) / 2
	var style := UI.skin(g)
	if not AT.mist(g): g.draw_rect(Rect2(bounds.end.x, HEADER, RAIL, bounds.size.y), Color(style.bg, 0.76))
	_a_button(g, "realm_names", Rect2(x, y, 44, 44), "城名", names, true, 13)
	_a_button(g, "realm_home", Rect2(x, y + step, 44, 44), "首都", false, true, 13)
	var reserves = r.reserves[r.player].size()
	_a_button(g, "realm_rotate", Rect2(x, y + step * 2, 44, 44), "换防", false, reserves > 0, 13)
	if reserves > 0:
		var badge = Vector2(x + 28, y + step * 2 - 1)
		g.draw_rect(Rect2(badge, Vector2(16, 14)), g.GREEN)
		g._text(badge.x, badge.y + 11, 16, str(reserves + 1), 11, g.BG)

func action_slots(g) -> Array[Rect2]:
	# Never measure captions to place actions. Moving, fighting and waiting share a slot.
	var width := 282.0
	var x := UI.content_bounds(g.w).end.x - width - 8
	var y = g.h - FOOTER + 9
	var side = roundf((width - 12) * 0.37)
	return [
		Rect2(x, y, side, 46),
		Rect2(x + side + 6, y, width - side * 2 - 12, 46),
		Rect2(x + width - side, y, side, 46),
	]

func _hud(g) -> void:
	var p = r.player
	var count = r.forces(p)
	_ledger(g, r.owner.count(p), count)
	_rail(g)
	var y = g.h - FOOTER
	UI.strip(g, Rect2(0, y, g.w, FOOTER), false)
	if r.selected < 0:
		return
	var i = r.selected
	var j = r.target
	var site = j if j >= 0 else i
	var mine = r.owner[site] == p
	var build = mine and not r.army[site]
	var full = build and count >= r.LIMIT
	var slots = action_slots(g)
	if r.owner[site] == 16 and j == site and j in r.paths[i] and r.remaining(i)>0:
		var price: int = r.Opening.price(r)
		_a_button(g,"realm_enlist",slots[0],"招抚 %d金" % price,false,r.money[p]>=price,14)
	elif mine:
		var caption = "已满五军" if full else ("新建军团" if build else "整编军团")
		_a_button(g, "realm_build", slots[0], caption, false, not full, 14)
	else:
		g._text(slots[0].position.x, y + 37, slots[0].size.x, "敌方城邦", 14, g.RED)
	var faction: int = r.owner[site]
	var who: String = r.house_title(faction)
	var title = r.sites[site][0] + "  ·  " + who
	var hint = "行军 1 点  ·  交战 2 点"
	if j >= 0:
		title = r.sites[i][0] + "  →  " + title
		hint = "敌阵 %d 队 · 军饷 %d · 战前可增兵" % [r.army[j].size(),r.wage_at(j)] if r.army[j] else "道路畅通  ·  抵达后本日不能再移动"
		if r.route(i,j).size() > 2: hint = "连续行军 · 每日推进一段 · 遇敌停止"
		var path = r.route(i,j)
		if path.size()>1:
			var status := "驻军 %d 队" % r.army[j].size() if r.army[j] else "无驻军"
			if path.size()>2: status = "逐日续行"
			hint = "%s · 本段 %d 点 · 余 %d" % [status,r.move_cost(path[1]),r.remaining(i)-r.move_cost(path[1])]
		var action = "交战" if r.army[j] else ("行军" if mine else "占领")
		_a_button(g, "realm_cancel", slots[1], "取消", false, true, 14)
		_a_button(g, "realm_move", slots[2], action, true, true, 16)
	else:
		if not r.army[i]:
			title += "  ·  空城"
		elif mine:
			title = r.sites[i][0] + "  ·  %d 队  ·  日费 %d 金" % [r.army[i].size(), r.wage_at(i)]
			if i == r.capitals[p]:
				title = "首都 " + title
		else:
			title += "  ·  %d 队 · 军饷 %d" % [r.army[i].size(),r.wage_at(i)] if r.army[i] else "  ·  无驻军"
		if build:
			hint = "新军次日可出发  ·  每方最多五军"
		elif mine:
			hint = "今日已行动  ·  明日可继续行军" if r.spent[i] else "点相邻城行军  ·  双指缩放地图"
		if r.news != "":
			hint = r.news
		_a_button(g, "realm_find", slots[1], "定位", false, true, 14)
		_a_button(g, "realm_day", slots[2], "下一日", true, true, 16)
	if j < 0:
		var details := who
		if mine and r.army[site]:
			details = "%d队 日费%d" % [r.army[site].size(), r.wage_at(site)]
		elif r.army[site]:
			details += " %d队" % r.army[site].size()
		else:
			details += " 守军%d队" % r.defense.roster(r,site).size() if not r.local_actor(faction) else " 无驻军"
		title = "%s · 税%d · %s" % [r.sites[site][0], r.site_tax(site), details]
		if site == r.capitals[p]: title = "首都 " + title
		if not r.local_actor(faction) and not r.army[site] and not r.news:
			hint = "本地守军仅限守城 · 每日恢复一队"
		if mine and r.army[site] and not r.news:
			hint = "行动点 %d/3  ·  行军 1 点  ·  交战 2 点" % r.remaining(site)
	if j>=0 and faction>=19 and not title.contains(who): hint=who+" · "+hint
	if faction == 16: hint = "黑徽 · 招抚免战，强攻获胜得40金" if j>=0 else "先选可行动军团，再点黑徽据点"
	elif faction == 17: hint = "红徽 · 叛军驻军 %d 队 · 只守城" % r.army[site].size() if r.army[site] else "叛军领地 · 无驻军，可直接占领"
	elif r.day <= 5 and j < 0 and r.news == "" and r.army[site]:
		hint = "第6日开放外战 · " + ("逐城平定叛军" if r.Opening.pending(r) else "家乡统一，可调兵布防")
	var left := UI.content_bounds(g.w).position.x
	_crest(g, r.owner[site], Vector2(left + 31, y + 33), 46)
	var width = slots[0].position.x - left - 62
	g._text(left + 56, y + 27, width, title, 15, g.GOLD)
	g._text(left + 56, y + 49, width, "保存失败  ·  点击退出重试" if save_failed else hint, 13, g.RED if save_failed else g.DIM)
