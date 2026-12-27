extends RefCounted

const Behavior = preload("res://src/unit_behavior.gd")

static func run(suite) -> void:
	_alias_battles(suite)
	_skirmish_routes(suite)
	_route_sync(suite)
	var counts := {}
	var cfg: Dictionary = suite.catalog.cfg
	for row in cfg.units:
		var action := Behavior.behavior(cfg, row)
		counts[action] = counts.get(action, 0) + 1
	suite.check(counts == {"melee":63, "rider":23, "archer":17, "skirmish":7,
		"direct":4, "lob":4, "musket":4, "cannon":4, "thrower":2}, "all nine behavior families")
	var fixture := {
		"behavior_profiles":{"base":{"behavior":"melee", "skills":["default"]}},
		"skill_profiles":{"default":{"brace":true, "shield":1.0}, "light":{"shield":0.5}},
		"units":[{"id":"base"}, {"id":"alt", "type":"base", "skills":["light"]},
			{"id":"off", "type":"base", "skills":["light"], "brace":false, "shield":0.0}]}
	Behavior.expand(fixture)
	suite.check(fixture.units[0].shield == 1.0 and fixture.units[1].shield == 0.5, "skill overrides stay local")
	suite.check(not fixture.units[2].brace and fixture.units[2].shield == 0.0, "explicit zero and false take priority")
	for kind in cfg.units.size():
		if Behavior.behavior(cfg, cfg.units[kind]) in ["lob", "cannon"]:
			_compare_siege(suite, kind)

static func _compare_siege(suite, kind: int) -> void:
	var normal = suite.attack_fixture(kind)
	var siege = suite.attack_fixture(kind)
	var a = normal.army[0].men[0]
	var b = siege.army[0].men[0]
	var target = normal.army[1].men[0]
	target.pos = a.pos + Vector2.RIGHT * 90
	var label: String = suite.catalog.unit(kind).id
	for ammo in [1, 0]:
		a.ammo = ammo
		b.ammo = ammo
		normal._strike(a, target, normal.army[0], 90)
		siege.strike_structure(b, {"pos":target.pos}, siege.army[0], 90)
		suite.check(a.cool == b.cool and a.ammo == b.ammo and a.swing == b.swing, label + " shared shot cooldown")
		suite.check(normal.missiles.size() == siege.missiles.size() and not siege.missiles.is_empty(), label + " shared projectile count")
		suite.check(normal.rng.state == siege.rng.state, label + " identical random consumption")
		for i in mini(siege.missiles.size(), normal.missiles.size()):
			var first = normal.missiles[i]
			var second = siege.missiles[i]
			suite.check(first.goal == second.goal and first.arrival == second.arrival and first.power == second.power, label + " equivalent launch")
		normal.tick = a.cool
		siege.tick = b.cool

# Only the test catalogue contains these aliases. A different source name or
# a reach crossing the old 26-unit threshold must not change the action.
static func _alias_battles(suite) -> void:
	var catalog = suite.catalog
	var defender: int = catalog.cfg.units.find_custom(func(u): return u.get("brace", false))
	for action in ["melee", "archer", "thrower", "rider", "lob", "cannon", "musket", "skirmish", "direct"]:
		var game = suite.Model.new(42)
		var kind: int = game.cfg.units.find_custom(func(u): return Behavior.behavior(game.cfg, u) == action)
		var source: Dictionary = game.unit(kind)
		var name := "probe_" + str(action)
		var profile: Dictionary = game.cfg.behavior_profiles[source.get("type", source.id)].duplicate(true)
		game.cfg.behavior_profiles[name] = profile
		source.type = name
		if action == "melee": source.reach = 32
		if action == "archer": source.reach = 24
		game.versus = true
		game.factions = [suite.faction_for(kind), suite.faction_for(defender)]
		game.phase = "deploy"
		game.tiers = [3, 3]
		game.gold = [3000, 3000]
		if game.buy(0, kind, Vector2i(12, 6)) != "" or game.buy(1, defender, Vector2i(2, 6)) != "" or not game.start():
			suite.check(false, name + " starts")
			continue
		var sim = game.sim
		var c = sim.army[0]
		var e = sim.army[1]
		var ranged: bool = action in ["archer", "lob", "cannon", "musket", "skirmish", "direct"]
		suite.check(source.type == name and sim.behavior_of(c) == action, name + " preserves catalogue identity and action")
		suite.check(c.ranged == ranged, name + " movement follows behavior")
		var ammo: int = int(source.get("ammo", 0))
		suite.check(c.ammo_max == ammo and c.men[0].ammo == (ammo if ammo > 0 else -1), name + " ammunition initialized")
		suite.check(game.PolicyCombatRules.is_siege_engine(c) == (action in ["lob", "cannon"]), name + " siege classification")
		if action == "rider":
			e.center = c.center + Vector2.RIGHT * 90
			sim._orders()
			suite.check(e.braced, name + " triggers automatic brace")
		if action == "thrower":
			c.men[0].ammo = 0
			sim._strike(c.men[0], e.men[0], c, 50)
			suite.check(c.men[0].swing < 0 and sim.missiles.is_empty(), name + " empty thrower cannot throw")

static func _position(c, pos: Vector2) -> void:
	for m in c.men:
		m.pos += pos - c.center
		m.last_pos = m.pos
		m.hp = 10000
	c.center = pos

static func _skirmish_routes(suite) -> void:
	const Terrain = preload("res://src/field_features.gd")
	const Model = preload("res://src/campaign_model.gd")
	for side in 2:
		var sign_x := 1.0 if side == 0 else -1.0
		var forward := Vector2(sign_x, 0)
		var center := Vector2(560, 300)
		var game = Model.new(42)
		game.set_arena_offset(Vector2.ZERO)
		game.versus = true
		game.phase = "deploy"
		game.factions[side] = suite.faction_for(93)
		game.factions[1-side] = suite.faction_for(3)
		game.tiers = [3,3]
		game.gold = [3000,3000]
		game.buy(side,93,Vector2i(8,12))
		game.buy(1-side,3,Vector2i(8,12))
		game.buy(1-side,3,Vector2i(8,20))
		if not game.start():
			suite.check(false,"skirmish route starts")
			continue
		var sim = game.sim
		var k: int = 0 if side == 0 else sim.split
		var actor = game.fighters[k].id
		var c = sim.army[k]
		var first = sim.army[sim.split if side == 0 else 0]
		var second = sim.army[sim.split+1 if side == 0 else 1]
		_position(c,center)
		_position(first,center + forward*70)
		_position(second,center + forward*450)
		first.speed = 0
		second.speed = 0
		var dest := center - forward*110
		suite.check(game.order(side,actor,first.center) and game.order(side,actor,dest,true),"blocked point then safe point")
		for i in 140:
			game.step()
			if c.orders.is_empty(): break
		suite.check(sim.events.filter(func(e): return e[1] == k and e[2] == "绕行受阻").size() == 1,"occupied point reported once")
		suite.check(c.orders.is_empty() and c.center.distance_to(dest) <= sim.ARRIVAL and game.order_log.size() == 2,"queued retreat arrives without another command")
		_position(c,center)
		_position(first,center + forward*72)
		_position(second,center + forward*450)
		suite.check(game.order(side,actor,center + forward*190),"new route")
		sim._orders()
		var turn: Vector2 = c.advance_dir
		var flank := Vector2(0, signf(turn.y))
		_position(second,center + flank*85)
		sim._orders()
		suite.check(c.advance_dir.dot(flank) <= 0.01, "second threat blocks the initial detour")
		second.concealed = true
		sim._skirmish_routes.clear()
		sim._orders()
		suite.check(c.advance_dir.is_equal_approx(turn),"hidden flank does not influence route")
		var old_bounds = sim.bounds
		sim.bounds = Rect2(center - Vector2(500, 30 if flank.y < 0 else 470),Vector2(1000,500))
		sim._orders()
		suite.check(c.advance_dir.dot(flank) <= 0.01,"detour avoids field edge")
		sim.bounds = old_bounds
		sim.features = Terrain.new(0)
		sim.features.WALLS = [Rect2(center + Vector2(-100, 30 if flank.y > 0 else -60), Vector2(200,30))]
		sim._skirmish_routes.clear()
		sim._orders()
		suite.check(c.advance_dir.dot(flank) <= 0.01,"detour avoids wall")
		sim.features = null
		suite.check(game.order(side,actor,dest),"redirect during detour")
		sim._orders()
		suite.check(c.advance_dir.dot(forward) < -0.99,"replacing a waypoint clears detour memory")

static func _route_sync(suite) -> void:
	const Clock = preload("res://src/lockstep.gd")
	var first = suite.battle_for(93, 3)
	var second = suite.battle_for(93, 3)
	var a = Clock.new(first, 0)
	var b = Clock.new(second, 1)
	for game in [first,second]:
		var c = game.sim.army[0]
		var e = game.sim.army[1]
		_position(c,Vector2(460,300))
		_position(e,Vector2(570,300))
		suite.check(game.order(0,game.fighters[0].id,e.center + Vector2.RIGHT*70),"synchronized ground order")
	for i in 12:
		first.step()
		second.step()
		suite.check(a.fingerprint() == b.fingerprint(),"independent route progress agrees")
	var actor = second.sim.army[0]
	var route: Dictionary = second.sim._skirmish_routes[actor]
	route.since -= 1
	suite.check(a.fingerprint() != b.fingerprint(),"route timer divergence is visible before movement differs")
