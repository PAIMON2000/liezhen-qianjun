extends "res://tests/campaign_check.gd"

func _init():
	print("Campaign suite: economy")
	check_stamina()
	check_fallback_drag()
	check_settlement()
	check_round_income()
	check_final_recruits()
	check_sales()
	check_opening_upgrades()
	finish()
