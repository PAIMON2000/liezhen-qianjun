extends RefCounted

const RADIUS = 4.6
const Behavior = preload("res://src/unit_behavior.gd")
const Economy = preload("res://src/policy_economy.gd")
var cfg = {"hz":15, "timeout":0, "radius":RADIUS, "break_fraction":0.26, "shake_fraction":0.50}
var campaign
var companies:Array
var split: int
var _stats: Array[Dictionary] = []

# Extra formations exist only in the simulation. Their IDs are stable across
# peers and replays, independent of how many purchases have been undone.
const SPECIAL_ID = 10000

static func combat_roster(model) -> Array:
	if not model.policies_enabled:
		return model.armies[0] + model.armies[1]
	var roster: Array = []
	for side in 2:
		var troops: Array = model.armies[side].duplicate()
		if model.policy[side] == Economy.WONDER and not troops.is_empty():
			_add_wonder(model, side, troops)
		roster.append_array(troops)
	return roster

static func _extra(side: int, kind: int, special: String, pos: Vector2, index := 0, rot := 0, density := 0) -> Dictionary:
	var entry := {"side":side, "kind":kind, "id":SPECIAL_ID + side * 10 + index,
		"special":special, "pos":pos}
	if rot != 0:
		entry.rot = rot
	if density != 0:
		entry.density = density
	return entry

# Preview and combat share the same distance and roster-order tie break.
static func nearest_to_marker(model, troops: Array, marker: Vector2, mounted: bool) -> int:
	var best := INF
	var result := -1
	for i in troops.size():
		var entry = troops[i]
		var u = model.unit(entry.kind)
		if mounted and not Economy.mounted(model.cfg, u):
			continue
		var distance := marker.distance_squared_to(model.center(entry.side, entry.kind, entry.cell, int(entry.get("rot", 0)), int(entry.get("density", 0))))
		if distance < best:
			result = i
			best = distance
	return result

static func _shadow_position(model, source: Dictionary, troops: Array) -> Vector2:
	var size: Vector2i = model.company_size(source)
	var occupied: Array[Rect2i] = []
	for c in troops:
		occupied.append(model.company_rect(c))
	var best := INF
	var slot: Vector2i = source.cell
	var rot := int(source.get("rot", 0))
	var density := int(source.get("density", 0))
	# Resolve tied distances toward the owner's rear, regardless of map side.
	for depth in range(model.COLS - size.x + 1):
		var x: int = depth if source.side == 0 else model.COLS - size.x - depth
		for y in range(model.ROWS - size.y + 1):
			var cell := Vector2i(x, y)
			if model.layout_revision >= model.EXPANDED_LAYOUT and model.align_deployment_cell(source.kind, Vector2(cell), rot, density) != cell: continue
			var distance := Vector2(cell - source.cell).length_squared()
			if distance >= best:
				continue
			var area: Rect2i = model.deployment_rect(source.kind, cell, rot, density) if model.layout_revision >= model.EXPANDED_LAYOUT else Rect2i(cell, size)
			if not model.deployment_area_clear(source.side, area): continue
			if not occupied.any(func(rect): return rect.intersects(area)):
				slot = cell
				best = distance
	return model.center(source.side, source.kind, slot, rot, density)

static func _add_wonder(model, side: int, troops: Array) -> void:
	var faction: String = model.faction_id(side)
	var zone: Rect2 = model.zone(side)
	if faction == "sultanate":
		# Three short-lived decoys, even if the real army has only one company.
		var count := troops.size()
		for i in 3:
			var pos := Vector2(zone.end.x - 32 if side == 0 else zone.position.x + 32,
				zone.position.y + zone.size.y * (i + 1) / 4.0)
			var source = troops[i % count]
			var profile: Dictionary = model.cfg.special_units.mirage.get("source_overrides", {}).get(model.unit(source.kind).id, {})
			if profile.has("group_radius"):
				var center: Vector2 = model.center(side, source.kind, source.cell, int(source.get("rot", 0)), int(source.get("density", 0)))
				pos.y = clampf(center.y + (i - 1) * float(profile.group_radius), zone.position.y + 32, zone.end.y - 32)
			troops.append(_extra(side, source.kind, "mirage", pos, i, 0, int(source.get("density", 0))))
		return
	if model.sites[side].is_empty():
		return
	var marker: Vector2 = zone.position + (Vector2(model.sites[side][0]) +
		Vector2(model.site_size(side)) * 0.5) * model.PITCH
	match faction:
		"gaul":
			troops.append(_extra(side, model.recruits(side)[0], "saint", marker))
		"peacock":
			troops.append(_extra(side, model.recruits(side).back(), "elephant", marker))
		"fusang":
			var source = troops[nearest_to_marker(model, troops, marker, false)]
			troops.append(_extra(side, source.kind, "shadow", _shadow_position(model, source, troops), 0, int(source.get("rot", 0)), int(source.get("density", 0))))
		"khanate":
			var i := nearest_to_marker(model, troops, marker, true)
			if i < 0:
				return
			# Stay on our half even if both sides pick the same flank.
			var x: float = model.board.position.x + (560.0 if side == 0 else 640.0)
			var y := zone.position.y - 64 if marker.y < zone.get_center().y else zone.end.y + 64
			var pos := Vector2(x, y)
			if model.features:
				pos = model.features.constrain(pos)
			troops[i] = troops[i].duplicate()
			troops[i].pos = pos

func _init(model, roster:Array):
	campaign=model
	companies=roster
	for entry in roster:
		if entry.side == 0:
			split += 1
		var u = model.unit(entry.kind).duplicate()
		u.interval = u.period
		u.organization = model.organization(entry.side, entry.kind)
		if model.passives_active():
			_apply_stats(u, entry)
		if int(entry.get("density", 0)) == 1:
			u.hp *= 0.8
		# Realm companies can take the field understrength after a hard battle.
		if entry.has("strength"):
			u.count = maxi(1, mini(int(entry.strength), int(u.count)))
		_stats.append(u)

func _apply_stats(u: Dictionary, entry: Dictionary) -> void:
	var faction: String = campaign.faction_id(entry.side)
	var action := Behavior.behavior(campaign.cfg, u)
	var foot := action not in ["rider", "skirmish", "lob", "cannon"]
	u.reach = campaign.effective_reach(entry.side, entry.kind)
	match faction:
		"gaul":
			if action == "rider": u.hp *= 1.08
		"fusang":
			if action == "melee": u.speed *= 1.08
		"khanate":
			if action in ["rider", "skirmish"]: u.speed *= 1.08
		"byzantium":
			if u.get("shield", 0) > 0: u.hp *= 1.08
		"jade":
			if foot: u.speed *= 1.06
	if campaign.policies_enabled and campaign.policy[entry.side] == Economy.TACTICS:
		match faction:
			"victoria":
				if action == "archer":
					u.interval *= 1.6
					u.burst = 2
			"rhine":
				if action == "melee": u.power *= 1.18
			"tsardom":
				if foot: u.hp *= 1.20
			"khanate":
				if action == "skirmish": u.interval *= 0.75
			"sultanate":
				if u.tier == 2:
					u.hp *= 1.12
					u.power *= 1.12
			"peacock":
				if u.tier == 3:
					u.hp *= 1.15
					u.power *= 1.15
				if u.get("trample", false): u.cleave = maxf(u.get("cleave", 0.0), 18.0)
			"pharaoh":
				u.hp *= 1.12
			"crowns":
				if action in ["musket", "cannon"] or (action == "skirmish" and u.get("cavalry_role") == "gun"):
					u.interval *= 0.8
			"coast":
				if u.tier == 2: u.power *= 1.20
	if campaign.policies_enabled and entry.has("special"):
		apply_special(campaign.cfg, u, entry.special)

# Battle and the codex both transform an expanded donor. Clear skills before
# applying overrides so decoys cannot evade projectiles like their source.
static func apply_special(config: Dictionary, unit: Dictionary, special: String) -> void:
	var spec: Dictionary = config.special_units[special]
	var profile: Dictionary = spec.get("source_overrides", {}).get(unit.id, {})
	for field in spec.get("clear", []):
		unit.erase(field)
	unit.merge(spec.set, true)
	unit.merge(profile.get("set", {}), true)
	var scale: Dictionary = spec.get("scale", {}).duplicate()
	scale.merge(profile.get("scale", {}), true)
	for field in scale:
		unit[field] *= scale[field]
	if spec.set.has("count"):
		unit.count = int(unit.count)

func stats(k:int) -> Dictionary:
	return _stats[k]

func center(_plan:Dictionary,k:int) -> Vector2:
	var company=companies[k]
	if company.has("pos"):
		return company.pos
	return campaign.center(company.side,company.kind,company.cell,int(company.get("rot",0)),int(company.get("density",0)))

func offsets(_plan:Dictionary,k:int) -> PackedVector2Array:
	if _stats[k].count == 1:
		return PackedVector2Array([Vector2.ZERO])
	var points: PackedVector2Array = campaign.formation_offsets(companies[k].kind,int(companies[k].get("rot",0)),int(companies[k].get("density",0)),companies[k].side)
	if companies[k].has("strength"):
		var count := clampi(int(companies[k].strength), 1, points.size())
		if count < points.size():
			return points.slice(0, count)
	return points

func reach(_plan:Dictionary,k:int) -> float:
	return _stats[k].reach
