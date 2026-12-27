extends SceneTree

class FakeSim:
	extends RefCounted
	var winner = -2

var failures = 0

func check(condition: bool, message: String) -> void:
	if condition:
		print("PASS: ", message)
	else:
		failures += 1
		push_error("FAIL: " + message)

func make_model(life_a: int, life_b: int):
	var model = preload("res://src/campaign_model.gd").new(42)
	model.life = [life_a, life_b]
	model.wins = [0, 0]
	model.round_no = 1
	model.fighters = []
	model.match_winner = -1
	model.sim = null
	model.cfg.rounds = 100
	return model

func fighter(side: int, alive: int = 1, special: bool = false) -> Dictionary:
	var result = {
		"side": side,
		"kind": 0,
		"company": {"alive": alive, "total": 10},
	}
	if special:
		result["special"] = true
	return result

func force_winner(model, winner: int) -> void:
	model.sim = FakeSim.new()
	model.sim.winner = winner

func _init() -> void:
	const Options = preload("res://src/match_options.gd")

	# 初始生命：经典 10、快速 5；普通配置和 AI 配置一致。
	var model = make_model(50, 50)
	Options.configure(model, false)
	check(model.cfg.life == 10 and model.life == [10, 10], "configure classic life = 10")

	model = make_model(50, 50)
	Options.configure(model, true)
	check(model.cfg.life == 5 and model.life == [5, 5], "configure quick life = 5")

	model = make_model(50, 50)
	Options.configure_ai(model, false)
	check(model.cfg.life == 10 and model.life == [10, 10], "configure_ai classic life = 10")

	model = make_model(50, 50)
	Options.configure_ai(model, true)
	check(model.cfg.life == 5 and model.life == [5, 5], "configure_ai quick life = 5")

	# 多支存活部队、特殊部队和阶级都不改变固定扣 1；保留 survivors_by_tier。
	model = make_model(10, 10)
	model.fighters = [
		fighter(0, 10),
		fighter(0, 5),
		fighter(0, 8, true),
		fighter(1, 1),
	]
	force_winner(model, 0)
	model._finish()

	var tier = int(model.unit(0).tier)
	check(model.outcome == 0, "sim winner determines outcome")
	check(model.life == [10, 9], "multiple surviving armies still deal exactly 1")
	check(model.damage == 1, "result damage is 1")
	check(model.wins == [1, 0], "winner wins count is retained")
	check(model.survivors_by_tier.get(tier, 0) == 2,
		"survivors_by_tier counts only living non-special winners")

	# 平局不扣命、不增加胜场。
	model = make_model(10, 5)
	force_winner(model, -1)
	model._finish()
	check(model.outcome == -1, "draw outcome")
	check(model.life == [10, 5], "draw does not reduce life")
	check(model.wins == [0, 0], "draw does not increase wins")
	check(model.damage == 0 and model.survivors_by_tier.is_empty(),
		"draw has no damage or survivor statistics")

	# 生命降到零即终局，且不会扣成负数。
	model = make_model(7, 1)
	model.fighters = [fighter(1, 1)]
	force_winner(model, 1)
	model._finish()
	check(model.life == [6, 1], "winner loses no life")
	check(not model.match_over, "round remains non-terminal when both sides have life")

	model = make_model(1, 4)
	force_winner(model, 1)
	model._finish()
	check(model.life == [0, 4], "losing last life reaches zero")
	check(model.match_over and model.match_winner == 1, "zero life ends match with correct winner")
	check(model.phase == "result", "result phase is set")

	# 回合上限和原终局 winner 判定仍保留。
	model = make_model(3, 2)
	model.cfg.rounds = model.round_no
	force_winner(model, -1)
	model._finish()
	check(model.match_over and model.match_winner == 0, "round limit still ends match")

	print("Tests finished: ", failures, " failure(s)")
	quit(0 if failures == 0 else 1)
