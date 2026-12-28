extends "res://tests/campaign_check.gd"

func _init():
	print("Campaign suite: roster")
	check_opening_presets()
	check_roster_and_placement()
	finish()
