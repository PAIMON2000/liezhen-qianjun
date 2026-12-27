extends SceneTree

const View = preload("res://src/realm_view.gd")
const Store = preload("res://src/realm_store.gd")

class Host:
	var w := 960.0
	var h := 540.0

	func _leave_world() -> void:
		pass

	func _encounter() -> void:
		pass

var host := Host.new()
var effects: Array[String] = []
var failures := 0

func _expect(keys: Array, action: String) -> void:
	if effects != keys:
		push_error("%s emitted %s, expected %s" % [action, effects, keys])
		failures += 1
	effects.clear()

func _initialize() -> void:
	var view := View.new(Store.new(""))
	view.effect_requested.connect(func(key: String): effects.append(key))
	view.command(host, "realm_pick_0")
	view.command(host, "realm_begin")
	_expect(["select", "move"], "start")
	var r = view.r
	r.rng.seed = 12
	r.money[r.player] = r.Opening.price(r) + 100
	var cap: int = r.selected
	view.magnify(host, 1.2, view.pos(host, cap))
	view.focus(host, cap)
	view.tap(host, Vector2(-1, -1))
	_expect([], "navigation and off-map taps")
	view.tap(host, view.pos(host, r.guard))
	_expect(["select"], "guard intelligence")
	view.command(host, "realm_cancel")
	_expect(["select"], "cancel intelligence")
	view.tap(host, view.pos(host, r.guard))
	view.command(host, "realm_enlist")
	_expect(["select", "capture"], "negotiate guard")
	view.tap(host, view.pos(host, r.rebel))
	view.command(host, "realm_move")
	_expect(["select", "move"], "attack rebel")
	view.settle(0)
	_expect(["capture"], "occupied after battle")
	r.strategy_due = 12
	view.command(host, "realm_strategy_0")
	_expect(["select"], "army strategy")
	view.save_edit()
	_expect(["save"], "formation")
	view.command(host, "realm_day")
	_expect(["coin"], "tax collection")
	view.command(host, "realm_exit")
	view.tap(host, view.pos(host, cap))
	_expect([], "modal blocks map tap")
	view.save_slots[0].status = "unavailable"
	view.command(host, "realm_confirm")
	_expect(["error"], "failed checkpoint")
	view.command(host, "realm_stay")
	view.command(host, "realm_exit")
	view.command(host, "realm_confirm")
	_expect(["error"], "manual retry repeats error")
	view.save_slots[0].status = "ready"
	view.command(host, "realm_confirm")
	_expect(["save"], "successful retry")
	view = View.new(Store.new(""))
	view.r.start_ember(0, 1)
	view.effect_requested.connect(func(key: String): effects.append(key))
	r = view.r
	cap = r.selected
	var enemy: int = r.guard
	r.owner[enemy] = 1
	r.army[enemy] = r.starter(1)
	r.strength[enemy] = r.full_strength(r.army[enemy])
	r.source = enemy
	r.dest = cap
	view.settle(1)
	_expect(["defeat"], "loss of last city")
	print("Realm audio failures ", failures)
	quit(failures)
