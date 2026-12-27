extends "res://tests/battle_feedback_touch.gd"

# Focused check for the view-only charge and brace presentation. The regular
# feedback touch test also calls this through _check_wonders().
func run() -> void:
	_check_combat_presentation()
	print("Combat presentation failures ", failures)
	quit(int(failures > 0))
