extends "res://tests/campaign_check.gd"

func _init():
	print("Campaign suite: rounds")
	var fixture = check_roster_and_placement()
	check_campaign_rounds(fixture[0], fixture[1])
	finish()
