extends "res://tests/campaign_check.gd"

func _init():
	print("Campaign suite: battle")
	check_attack_orders()
	check_routes()
	finish()
