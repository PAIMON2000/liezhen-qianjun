extends RefCounted

const AT = preload("res://src/ui_a_theme.gd")

# Offline AI and daily battles are deterministic: the fixed opening plus accepted
# orders rebuild the exact battlefield at tick T. PVE city battles keep their own
# pre-battle realm checkpoint because settlement writes back into world.r.
const Model = preload("res://src/campaign_model.gd")
const Terrain = preload("res://src/field_features.gd")
const Wildlife = preload("res://src/battle_wildlife.gd")
const Policies = preload("res://src/policy_state.gd")
const Storage = preload("res://src/local_record.gd")
const RealmStore = preload("res://src/realm_store.gd")
const RealmView = preload("res://src/realm_view.gd")
const INTERVAL := 8.0
const FORMAT := 1

class ResumeGame extends Model:
	var replay_mode := true
	var resume_seed := 0
	var inputs: Array = []
	var cursor := 0
	var input_error := false

	func _battle_seed() -> int:
		return resume_seed

	func order(_side: int, _id: int, _destination: Vector2, _append: bool = false, _enemy_id: int = -1, _guard := false) -> bool:
		if replay_mode:
			return false
		return super.order(_side, _id, _destination, _append, _enemy_id, _guard)

	func apply_inputs() -> void:
		while cursor < inputs.size() and int(inputs[cursor][0]) == tick:
			var a: Array = inputs[cursor]
			if not super.order(int(a[1]), int(a[2]), Vector2(a[3], a[4]), bool(a[5]), int(a[6]), a.size() == 8):
				input_error = true
			cursor += 1

	func step() -> void:
		if replay_mode:
			if phase == "battle":
				super.step()
				if phase == "battle":
					apply_inputs()
		else:
			super.step()

class PveResumeGame extends "res://src/realm_battle.gd":
	var replay_mode := true
	var resume_seed := 0
	var inputs: Array = []
	var cursor := 0
	var input_error := false

	func _battle_seed() -> int:
		return resume_seed

	func order(_side: int, _id: int, _destination: Vector2, _append: bool = false, _enemy_id: int = -1, _guard := false) -> bool:
		if replay_mode:
			return false
		return super.order(_side, _id, _destination, _append, _enemy_id, _guard)

	func apply_inputs() -> void:
		while cursor < inputs.size() and int(inputs[cursor][0]) == tick:
			var a: Array = inputs[cursor]
			if not super.order(int(a[1]), int(a[2]), Vector2(a[3], a[4]), bool(a[5]), int(a[6]), a.size() == 8):
				input_error = true
			cursor += 1

	func step() -> void:
		if replay_mode:
			if phase == "battle":
				super.step()
				if phase == "battle":
					apply_inputs()
		else:
			super.step()

const DAMAGED := "旧版战斗存档已损坏，无法续玩"
var damaged_notice := false
var prompt_open := false
var world_store: RealmStore = null
var fast_forwarding := false
var last_error := ""
var _store: Storage
var _diag
var _pending: Dictionary = {}
var _pending_realm_checked := false
var _ctx: Dictionary = {}
var _built_world = null
var _target_tick := 0
var _live_model_id := 0
var _last_saved_tick := -1
var _cooldown := 0.0

func _init(path: String) -> void:
	_store = Storage.new(path)
	if OS.has_feature("web"):
		_diag = JavaScriptBridge.get_interface("LzqjDiag")
	if not path.is_empty():
		var data := _store.read_data()
		if _valid_row(data):
			_pending = data
			prompt_open = true
		elif Storage.whole(data.get("max_life"), 1, 50) and int(data.max_life) in [20, 50]:
			last_error = "checkpoint_invalid"
			damaged_notice = true

func has_pending() -> bool:
	return not _pending.is_empty() or prompt_open

func can_track(g) -> bool:
	if g.game == null or g.game.phase != "battle" or g.duel != null:
		return false
	if g.flow.replaying or g.tutorial.lesson or g.tutorial.uses_overlay():
		return false
	if g.world == null:
		return not g.game.has_method("realm_result")
	return g.game.has_method("realm_result") and not g.game.get("editing") \
		and int(g.world.slot) in range(RealmStore.SLOTS) and int(g.world.r.source) >= 0

func handle(g, key: String) -> bool:
	if fast_forwarding:
		return true
	if not prompt_open:
		return false
	if not _prompt_allowed(g):
		return false
	if key == "resume_battle_go":
		_begin_resume(g)
	elif key == "resume_battle_drop":
		_clear_saved()
		prompt_open = false
		g._cancel_gesture()
	g.queue_redraw()
	return true

func tick(g, delta: float) -> bool:
	if prompt_open and not _pending_realm_checked:
		_pending_realm_checked = true
		var slot := int(_pending.get("realm_slot", -1))
		if slot >= 0:
			var saves := world_store if world_store else RealmStore.new()
			if saves.read_slot(slot).status == "retired":
				_clear_saved()
				prompt_open = false
				damaged_notice = true
	if damaged_notice and g.game.phase == "opening" and g.dialog == "" and _prompt_allowed(g):
		damaged_notice = false
		g._notify(DAMAGED)
	if fast_forwarding:
		g.paused = true
		var started := Time.get_ticks_usec()
		while g.game.tick < _target_tick and g.game.phase == "battle":
			g.game.step()
			if Time.get_ticks_usec() - started > 16000:
				break
		g.queue_redraw()
		if g.game.tick >= _target_tick or g.game.phase != "battle":
			_complete_resume(g)
		return true
	if can_track(g):
		var mid: int = g.game.get_instance_id()
		if _live_model_id != 0 and mid != _live_model_id:
			_clear_saved()
			_last_saved_tick = -1
		_live_model_id = mid
		_cooldown += delta
		if _cooldown >= INTERVAL and g.game.tick > _last_saved_tick + 10:
			save_now(g)
			_cooldown = 0.0
	elif _live_model_id != 0:
		_clear_saved()
		_live_model_id = 0
		_last_saved_tick = -1
		_cooldown = 0.0
	return false

func save_now(g) -> bool:
	if fast_forwarding or not can_track(g) or g.game.tick < 15:
		return false
	if _live_model_id == g.game.get_instance_id() and g.game.tick <= _last_saved_tick:
		return false
	var row := _make_row(g)
	if not _valid_row(row):
		last_error = "checkpoint_invalid"
		return false
	var ok := _store.write_data(row)
	if ok:
		_last_saved_tick = g.game.tick
		_live_model_id = g.game.get_instance_id()
		last_error = ""
		if _diag:
			_diag.beatBattle("battle:%s" % str(row.mode), int(g.game.tick))
	else:
		last_error = "checkpoint_storage_failed"
	return ok

func draw(g) -> void:
	if last_error == "checkpoint_invalid" and g.notice == DAMAGED and g.notice_time > 0 and g.game.phase == "opening" and _prompt_allowed(g):
		AT.tc(g, g.w / 2, g.h - 15, g.notice, 14, g.GOLD)
	if fast_forwarding:
		g.buttons.clear()
		g.draw_rect(Rect2(0, 0, g.w, g.h), Color(0.02, 0.05, 0.09, 0.55))
		var x = g.w / 2.0 - 210
		var y = g.h / 2.0 - 55
		AT.chamfer(g, Rect2(x, y, 420, 110), 8.0, Color(5/255.0, 15/255.0, 25/255.0, 0.96), AT.CARD_BORDER, AT.BUTTON_HIGHLIGHT)
		var pct := 100 if _target_tick <= 0 else clampi(int(100.0 * g.game.tick / _target_tick), 0, 100)
		g._text(x, y + 48, 420, "正在恢复战场 · %d%%" % pct, 20, g.GOLD)
		g._text(x, y + 80, 420, "按自动存档快进至中断前的时刻", 14, g.DIM)
		return
	if not prompt_open or not _prompt_allowed(g):
		return
	g.buttons.clear()
	g.renderer.page_ground(g)
	g.draw_rect(Rect2(0, 0, g.w, g.h), Color(3/255.0, 11/255.0, 18/255.0, 0.72))
	var x = g.w / 2.0 - 230
	var y = g.h / 2.0 - 125
	AT.chamfer(g, Rect2(x - 22, y - 18, 504, 246), 8.0, Color(5/255.0, 15/255.0, 25/255.0, 0.95), AT.CARD_BORDER, AT.BUTTON_HIGHLIGHT)
	g._text(x, y + 52, 460, "发现未完成的战役战斗" if int(_pending.get("realm_slot", -1)) >= 0 else "发现未完成的单机战斗", 22, g.GOLD)
	var sec := float(_pending.get("tick", 0)) / Model.HZ
	g._text(x + 24, y + 96, 412, "上次战斗已自动保存到 %.1f 秒，可从这里接着打。" % sec, 15, g.WHITE)
	g._text(x + 24, y + 126, 412, "恢复后会先暂停，点击「继续」即可接着指挥。", 13, g.DIM)
	AT.labeled_button(g, "resume_battle_go", Rect2(x + 24, y + 172, 262, 52), "恢复战斗（%.0f 秒）" % sec, true, true, 16)
	AT.labeled_button(g, "resume_battle_drop", Rect2(x + 298, y + 172, 138, 52), "放弃存档", false, true, 15)

func _prompt_allowed(g) -> bool:
	return not g.home.notice_open and not g.home.privacy_doc and not g.settings_open \
		and g.tutorial.lesson == null and not g.tutorial.uses_overlay()

func _begin_resume(g) -> void:
	var game = _build_game(_pending)
	if game == null:
		_clear_saved()
		prompt_open = false
		_pending = {}
		g._notify("战役存档已变化，旧战斗断点已清除" if last_error == "realm_mismatch" else "自动存档无法读取，已清除")
		return
	_ctx = {
		"versus": bool(_pending.get("versus", false)),
		"room_active": bool(_pending.get("room_active", false)),
		"home_mode": str(_pending.get("home_mode", "ai")),
		"daily": bool(_pending.get("daily", false)),
		"rng_seed": str(_pending.get("model_rng_seed", "0")).to_int(),
		"rng_state": str(_pending.get("model_rng_state", "0")).to_int(),
		"bot_tech": int(_pending.get("bot_tech_round", game.bot_tech_round)),
		"bot_saving": bool(_pending.get("bot_saving", false)),
	}
	_target_tick = int(_pending.tick)
	g.world = _built_world
	_built_world = null
	if g.world != null:
		var bw = _pending.get("before_world", [])
		g.before_world = _ints(bw) if bw is Array and bw.size() == 2 else [0, 0]
		g.world.effect_requested.connect(g.sound.play_effect)
		g.world.r.conquered.connect(g._record_conquest.bind(g.career.profile), CONNECT_ONE_SHOT)
	else:
		g.before_world = []
	g.game = game
	if _ctx.home_mode == "ai" and not _ctx.daily:
		g.options.difficulty = game.ai_difficulty
		g.options.quick = int(game.cfg.rounds) == g.options.QUICK_ROUNDS
		g.room.map_index = int(_pending.map)
		g._entered_ai = true
		g.options.restore_opening(game, _pending.get("ai_opening", -1))
	g.room.active = bool(_ctx.room_active)
	g.home.mode = str(_ctx.home_mode)
	g.flow.daily_active = bool(_ctx.daily)
	g.dialog = ""
	g.settings_open = false
	g.paused = true
	g.debt = 0.0
	g.speed = 1
	g.undo_orders.clear()
	g.effects.reset()
	g._clear_selection()
	g.pixels.matchup(game.factions[0], game.factions[1])
	g.policies.reset()
	prompt_open = false
	fast_forwarding = true
	g._fit(g._initial_zoom(), true)
	g._layout()
	g.queue_redraw()

func _complete_resume(g) -> void:
	fast_forwarding = false
	var game = g.game
	if game.input_error or game.cursor != game.inputs.size() or game.phase != "battle":
		_clear_saved()
		game.replay_mode = false
		game.versus = bool(_ctx.versus)
		g.world = null
		g.before_world = []
		g.game = g.Model.new(-1, true)
		g.options.configure(g.game, g.options.quick)
		g.room.active = true
		g.home.mode = ""
		g.flow.daily_active = false
		g.paused = true
		g.pixels.matchup(g.game.factions[0], g.game.factions[1])
		g._layout()
		_pending = {}
		g._notify("自动存档校验未通过，未恢复战斗")
		g.queue_redraw()
		return
	game.replay_mode = false
	game.versus = bool(_ctx.versus)
	game.merged_deployment = true
	game.rng.seed = int(_ctx.rng_seed)
	game.rng.state = int(_ctx.rng_state)
	game.bot_tech_round = int(_ctx.bot_tech)
	game.bot_saving = bool(_ctx.bot_saving)
	_pending = {}
	_live_model_id = game.get_instance_id()
	_last_saved_tick = game.tick
	_cooldown = 0.0
	g.debt = 0.0
	g.paused = true
	g.effects.reset()
	g._notify("已恢复到 %.1f 秒的自动存档" % (float(game.tick) / game.HZ))

func _build_game(row: Dictionary):
	last_error = ""
	_built_world = null
	var pve := int(row.get("realm_slot", -1)) >= 0
	var world_view = null
	if pve:
		world_view = RealmView.new(world_store)
		world_view.slot = int(row.realm_slot)
		world_view.choosing_slot = false
		if not world_view.store.restore(world_view.slot, world_view.r) \
				or int(world_view.r.source) != int(row.realm_source) or int(world_view.r.dest) != int(row.realm_dest) \
				or int(world_view.r.source) < 0 or _realm_digest(world_view.store, world_view.slot) != str(row.realm_digest):
			last_error = "realm_mismatch"
			return null
	var game = PveResumeGame.new(0) if pve else ResumeGame.new(0)
	game.use_deployment_layout(int(row.get("layout_revision", 0)))
	game.ai_difficulty = int(row.get("ai_difficulty", Model.BotBrain.DEFAULT_LEVEL))
	if pve:
		game.realm = world_view.r
		game.city = int(row.pve_city)
		game.editing = false
	game.resume_seed = int(row.seed)
	game.inputs = row.orders.duplicate(true)
	game.versus = true
	game.phase = "deploy"
	game.round_no = int(row.round)
	if row.has("arena_seed"):
		game.set_arena_seed(int(row.arena_seed))
	else:
		game.set_arena_offset(Vector2.ZERO)
	game.cfg.rounds = int(row.rounds)
	game.cfg.life = int(row.max_life)
	game.cfg.command_points = int(row.points)
	if game.get("stamina_enabled") != null:
		game.set("stamina_enabled", bool(row.get("stamina", false)))
	if game.get("extra_cp_limit") != null:
		game.set("extra_cp_limit", int(row.get("cp_bonus", 0)))
	for key in ["life", "gold", "tiers", "factions", "wins"]:
		game[key] = _ints(row[key])
	if _rules(game, row.roster) != int(row.rules):
		return null
	if not Policies.restore(game, row):
		return null
	var areas := [[], []]
	var locals:Dictionary=row.get("defenders",{})
	var expected:Array=[]
	if pve and row.has("defenders"):
		expected=game.realm.defense.roster(game.realm,game.realm.dest)
		if expected.size()!=locals.size(): return null
	var field_index:=[0,0]
	for c in row.roster:
		var side := int(c[0])
		var kind := int(c[2])
		var cell := Vector2i(int(c[3]), int(c[4]))
		var rot := int(c[6]) if c.size() > 6 else 0
		var density := int(c[7]) if c.size() > 7 else 0
		var box: Rect2i = game.recorded_deployment_rect(kind, cell, rot, density)
		if kind not in game.recruits(side) or not game.recorded_deployment_valid(kind, cell, rot, density):
			return null
		var key:=str(int(c[1]))
		var local:Array=locals.get(key,[])
		if not local or not local[1]:
			for other in areas[side]:
				if box.intersects(other): return null
			areas[side].append(box)
		var entry := {"side": side, "id": int(c[1]), "kind": kind, "cell": cell, "round": int(c[5])}
		if rot != 0: entry.rot = rot
		if density != 0: entry.density = density
		if local:
			if not pve or side!=(0 if game.city==game.realm.dest else 1): return null
			var index:=expected.find({"kind":kind,"slot":int(local[0]),"alive":int(local[2])})
			if index<0: return null
			expected.remove_at(index)
			entry.guard_slot=int(local[0])
			entry.reserve=local[1]
			entry.strength=int(local[2])
			entry.permanent=true
		elif pve:
			var site:int=game.city if side==0 else (game.realm.dest if game.city==game.realm.source else game.realm.source)
			var j:int=field_index[side]
			if j<game.realm.strength[site].size() and game.realm.army[site][j]==kind:
				entry.strength=int(game.realm.strength[site][j])
			field_index[side]+=1
		game.armies[side].append(entry)
		game.next_id = maxi(game.next_id, int(c[1]) + 1)
	if int(row.map) != 0:
		if row.get("map_spec") is Dictionary and Terrain.CustomMaps.is_valid_spec(row["map_spec"]):
			game.features = Terrain.from_spec(row["map_spec"], int(row.map))
		else:
			game.features = Terrain.new(int(row.map))
	if not game.start():
		return null
	game.apply_inputs()
	_built_world = world_view
	return game

func _realm_digest(store: RealmStore, slot: int) -> String:
	var data := store.read_slot(slot)
	if data.get("passive_recruit_day", []).all(func(day): return int(day) == 0):
		data.erase("passive_recruit_day")
	return str(JSON.stringify(data, "", true, true).hash())

func _make_row(g) -> Dictionary:
	var game = g.game
	var roster := []
	for team in game.armies:
		for c in team:
			var item := [c.side, c.id, c.kind, c.cell.x, c.cell.y, c.round]
			var density := int(c.get("density", 0)) if game.layout_revision >= Model.EXPANDED_LAYOUT else 0
			if int(c.get("rot", 0)) != 0 or density != 0: item.append(int(c.get("rot", 0)))
			if density != 0: item.append(density)
			roster.append(item)
	var stamina_on: bool = bool(game.get("stamina_enabled")) if game.get("stamina_enabled") != null else false
	var cp_bonus_val: int = int(game.get("extra_cp_limit")) if game.get("extra_cp_limit") != null else 0
	var is_pve: bool = g.world != null
	var city_val = game.get("city")
	var row := {
		"format": FORMAT, "mode": ("战役" if is_pve else ("每日" if g.flow.daily_active else "人机")).left(16),
		"date": Time.get_datetime_string_from_system(false, true).substr(5, 11),
		"seed": game.sim.seed_value, "arena_seed": game.arena_seed, "map": game.features.map_index if game.features else 0,
		"layout_revision": game.layout_revision,
		"seat": g._my_side(), "round": game.round_no, "rounds": int(game.cfg.rounds),
		"max_life": int(game.cfg.life), "points": int(game.cfg.command_points), "tiers": game.tiers.duplicate(),
		"stamina": stamina_on, "cp_bonus": cp_bonus_val,
		"wins": game.opening_wins.duplicate(), "life": game.opening_life.duplicate(),
		"gold": game.gold.duplicate(), "factions": game.factions.duplicate(), "roster": roster,
		"orders": game.order_log.duplicate(true), "rules": _rules(game, roster),
		"tick": game.tick, "contact": game.sim.contact, "outcome": game.outcome,
		"cp": game.cp.duplicate(), "damage": game.damage,
		"alive": Policies.regular_alive(game),
		"versus": bool(game.versus), "room_active": bool(g.room.active), "home_mode": str(g.home.mode),
		"daily": bool(g.flow.daily_active), "model_rng_seed": str(game.rng.seed), "model_rng_state": str(game.rng.state),
		"ai_difficulty": int(game.ai_difficulty), "bot_tech_round": int(game.bot_tech_round), "bot_saving": bool(game.bot_saving),
		"realm_slot": int(g.world.slot) if is_pve else -1,
		"realm_source": int(g.world.r.source) if is_pve else -1,
		"realm_dest": int(g.world.r.dest) if is_pve else -1,
		"pve_city": int(city_val) if city_val != null else -1,
		"realm_digest": _realm_digest(g.world.store, int(g.world.slot)) if is_pve else "",
		"before_world": (g.before_world.duplicate() if g.before_world is Array and g.before_world.size() == 2 else g.pixels.factions.duplicate()),
	}
	if is_pve:
		row.defenders={}
		for team in game.armies:
			for c in team:
				if c.has("guard_slot"):
					row.defenders[str(c.id)]=[c.guard_slot,c.get("reserve",false),c.strength]
	if not is_pve and not g.flow.daily_active and g.home.mode == "ai":
		row["ai_opening"] = g.options.previous_opening(game)
	if game.features and Terrain.is_custom_map(int(game.features.map_index)):
		row["map_spec"] = game.features.to_spec()
	if game.policies_enabled:
		row.policies = Policies.snapshot(game)
	if game.faction_passives_enabled:
		row.faction_passives = true
	return row

func _valid_row(raw) -> bool:
	if not raw is Dictionary or int(raw.get("format", 0)) != FORMAT:
		return false
	if raw.has("faction_passives") and not raw.faction_passives is bool: return false
	var probe := Model.new(0)
	if not Storage.whole(raw.get("layout_revision", 0), 0, Model.CURRENT_LAYOUT): return false
	probe.use_deployment_layout(int(raw.get("layout_revision", 0)))
	if not Storage.whole(raw.get("map"), 0, 9999) or not Terrain.is_valid_map_index(int(raw.get("map"))): return false
	if Terrain.is_custom_map(int(raw.get("map"))) and raw.has("map_spec") and not Terrain.CustomMaps.is_valid_spec(raw["map_spec"]): return false
	if not Storage.whole(raw.get("tick"), 15, Model.LIMIT): return false
	var tick := int(raw.tick)
	if not Storage.whole(raw.get("seed"), 0, 4294967295): return false
	if not Storage.whole(raw.get("rounds"), 1, 100) or not Storage.whole(raw.get("round"), 1, int(raw.rounds)): return false
	if raw.has("arena_seed") and not Storage.whole(raw.arena_seed, 1, 2147483646): return false
	if not Storage.whole(raw.get("max_life"), 1, 50) or int(raw.max_life) not in [5, 10] or not _pair(raw.get("life"), 0, int(raw.max_life)): return false
	if not _pair(raw.get("gold"), 0, 1000000000) or not _pair(raw.get("wins"), 0, 100): return false
	if not _pair(raw.get("factions"), 0, 32) or not _pair(raw.get("tiers"), 1, 3): return false
	if not Storage.whole(raw.get("ai_difficulty", Model.BotBrain.DEFAULT_LEVEL), 1, Model.BotBrain.MAX_LEVEL): return false
	if not Storage.whole(raw.get("points"), 0, 32): return false
	if not raw.get("roster") is Array or not raw.get("alive") is Array or not raw.get("orders") is Array: return false
	var locals=raw.get("defenders",{})
	if not locals is Dictionary or locals.size()>8 or (locals and int(raw.get("realm_slot",-1))<0): return false
	var guards:=[0,0]
	if raw.roster.is_empty() or raw.roster.size() > 2 * probe.MAX_COMPANIES + locals.size() or raw.alive.size() != raw.roster.size(): return false
	var ids := {}
	var counts := [0, 0]
	for i in raw.roster.size():
		var c = raw.roster[i]
		if not c is Array or c.size() not in [6, 7, 8]: return false
		if c.size() >= 7 and not Storage.whole(c[6], 0, 1): return false
		if c.size() == 8 and (probe.layout_revision < Model.EXPANDED_LAYOUT or not Storage.whole(c[7], 0, 1)): return false
		if not Storage.whole(c[0], 0, 1) or not Storage.whole(c[1], 0, 100000) or not Storage.whole(c[2], 0, probe.cfg.units.size() - 1): return false
		if not Storage.whole(c[3], 0, probe.COLS - 1) or not Storage.whole(c[4], 0, probe.ROWS - 1) or not Storage.whole(c[5], 1, int(raw.round)): return false
		if ids.has(int(c[1])) or not Storage.whole(raw.alive[i], 0, 1000): return false
		ids[int(c[1])] = int(c[0])
		if locals.has(str(int(c[1]))):
			var local=locals[str(int(c[1]))]
			if not local is Array or local.size()!=3 or not local[1] is bool: return false
			if not Storage.whole(local[0],-1,3) or not Storage.whole(local[2],1,int(probe.unit(int(c[2])).count)): return false
			guards[int(c[0])]+=1
		counts[int(c[0])] += 1
	if counts.min()==0 or guards.max()!=locals.size() or guards.min()!=0: return false
	for side in 2:
		if counts[side]-guards[side]>probe.MAX_COMPANIES: return false
	var limits := [int(raw.points), int(raw.points)]
	if raw.has("policies"):
		var match_copy := Model.new(0)
		match_copy.use_deployment_layout(probe.layout_revision)
		match_copy.cfg.command_points = raw.points
		if not Policies.restore(match_copy, raw): return false
		Policies.register_extra_ids(match_copy, ids)
		for side in 2:
			limits[side] = match_copy.command_limit(side)
	if not Storage.whole(raw.get("cp_bonus", 0), 0, 16): return false
	limits[0] += int(raw.get("cp_bonus", 0))
	var max_orders: int = limits[0] + limits[1] + tick / 20 + 8
	if raw.orders.size() > max_orders: return false
	var previous := 0
	for a in raw.orders:
		if not a is Array or (a.size() != 7 and (a.size() != 8 or not a[7] is bool or not a[7])): return false
		if not Storage.whole(a[0], previous, tick) or not Storage.whole(a[1], 0, 1) or not Storage.whole(a[2], 0, 100000): return false
		var neutral := Storage.whole(a[6], Wildlife.TARGET_BASE, Wildlife.TARGET_BASE + Wildlife.COUNT - 1) and Wildlife.supports_map(int(raw.map))
		if ids.get(int(a[2])) != a[1] or not a[5] is bool or (not neutral and not Storage.whole(a[6], -1, 100000)): return false
		if neutral and (a[5] or a.size() != 7): return false
		if not neutral and a[6] >= 0 and ids.get(int(a[6])) != 1 - int(a[1]): return false
		for axis in [3, 4]:
			if not (a[axis] is int or a[axis] is float) or not is_finite(a[axis]) or absf(a[axis]) > 100000: return false
		previous = int(a[0])
	if not raw.get("model_rng_seed") is String or not raw.model_rng_seed.is_valid_int(): return false
	if not raw.get("model_rng_state") is String or not raw.model_rng_state.is_valid_int(): return false
	var realm_slot: int = int(raw.get("realm_slot", -1))
	if not Storage.whole(raw.get("realm_slot", -1), -1, RealmStore.SLOTS - 1): return false
	if realm_slot >= 0:
		if not Storage.whole(raw.get("realm_source"), 0, 512) or not Storage.whole(raw.get("realm_dest"), 0, 512) or not Storage.whole(raw.get("pve_city"), 0, 512): return false
		if not raw.get("realm_digest") is String or raw.realm_digest.length() > 16: return false
		if not raw.get("before_world") is Array or raw.before_world.size() != 2: return false
	return true

func _clear_saved() -> void:
	_pending = {}
	_store.write_data({})

func _rules(game: Model, roster: Array) -> int:
	var stats := {}
	for c in roster:
		stats[str(int(c[2]))] = game.unit(int(c[2]))
	return JSON.stringify(stats).hash()

func _ints(items: Array) -> Array:
	return items.map(func(n): return int(n))

func _pair(value: Variant, low: int, high: int) -> bool:
	return value is Array and value.size() == 2 and Storage.whole(value[0], low, high) and Storage.whole(value[1], low, high)
