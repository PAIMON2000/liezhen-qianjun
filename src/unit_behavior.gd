extends RefCounted

# Only these behavior families need a specific legacy tag for the base
# simulation, timeline and policy effects. Keep the source type on the card.
const ENGINE_TAG := {
	"rider":"rider", "skirmish":"reiter", "thrower":"thrower", "archer":"archer",
	"lob":"catapult", "cannon":"cannon", "musket":"musket"
}

static func ranged(action: String) -> bool:
	return action in ["archer", "skirmish", "direct", "musket", "lob", "cannon"]

static func base_speed(cfg: Dictionary, unit: Dictionary) -> int:
	var action := behavior(cfg, unit)
	var speed := maxi(4, ceili(float(unit.speed) / 4.0) * 4)
	if action == "skirmish":
		speed = maxi(int(cfg.skirmish_movement.min_speed), speed)
	elif ranged(action) or action == "thrower":
		# Preserve the original march-speed cap before applying the increase.
		speed = mini(8, speed)
	return roundi(speed * float(cfg.movement_speed_scale[action]))

# Apply after super() and all special-unit conversions, before first orders.
# Battle's legacy constructor infers ranged mode and ammo from raw reach.
static func bind_army(adapter, army: Array) -> void:
	var cfg: Dictionary = adapter.campaign.cfg
	for index in army.size():
		var company = army[index]
		var unit: Dictionary = adapter.stats(index)
		var action := behavior(cfg, unit)
		company.kind = ENGINE_TAG.get(action, company.kind)
		company.ranged = ranged(action)
		company.skirmish = action == "skirmish" and unit.get("skirmish", true)
		var ammo := int(unit.get("ammo", 0)) if company.ranged or action == "thrower" else 0
		if ammo != company.ammo_max:
			company.ammo_max = ammo
			for soldier in company.men:
				soldier.ammo = ammo if ammo > 0 else -1

# The role decides how a company fights. Skills supply independent capabilities
# to the existing simulation, policy, preview and replay consumers.
static func behavior_for_kind(cfg: Dictionary, kind: String) -> String:
	return cfg.behavior_profiles[kind].behavior

static func behavior(cfg: Dictionary, unit: Dictionary) -> String:
	return behavior_for_kind(cfg, unit.get("type", unit.id))

static func expand(cfg: Dictionary) -> void:
	# Resolve only the source roster, before speed normalization or special
	# transformations. An illusion must never inherit its donor's skills again.
	for unit in cfg.units:
		var profile: Dictionary = cfg.behavior_profiles[unit.get("type", unit.id)]
		var defaults := {}
		for skill in profile.skills:
			defaults.merge(cfg.skill_profiles[skill], true)
		for skill in unit.get("skills", []):
			defaults.merge(cfg.skill_profiles[skill], true)
		# Explicit per-unit values, including false and zero, always win.
		unit.merge(defaults, false)
		unit.erase("skills")
