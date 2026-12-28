extends SceneTree

const UILayout = preload("res://src/ui_layout.gd")
var failures := 0

func check(ok: bool, label: String) -> void:
	if not ok:
		push_error(label)
		failures += 1

func _initialize() -> void:
	check(UILayout.score_bounds(844) == Rect2(240, 0, 364, 60), "score bounds use explicit width")
	check(UILayout.ribbon_keys(true, false, true, false, null, true, true) == ["battle_stats", "book", "policies", "toggle_flags", "mini_map", "toggle_marks"], "draft ribbon keys")
	check(UILayout.ribbon_keys(false, true, true, false, null, true, true).is_empty(), "folded battle hides tools")
	check(UILayout.ribbon_keys(false, false, true, false, null, false, false) == ["battle_stats", "book", "toggle_marks"], "expanded battle keeps ordinary tools")
	check(UILayout.ribbon_keys(false, false, true, true, null, true, false) == ["battle_stats", "policies", "toggle_marks"], "replay hides unit book")
	check(UILayout.ribbon_keys(false, false, true, false, {}, false, false) == ["battle_stats", "book", "toggle_marks"], "no duel keeps book")
	var bounds = UILayout.soldiers_bounds(PackedVector2Array([Vector2(3, 4), Vector2(9, 12)]), 2.0)
	check(bounds.top == 4 and bounds.bottom == 12, "soldier bounds vertical range")
	check(bounds.rect == Rect2(1, 2, 10, 12), "soldier bounds include padding")
	check(UILayout.soldiers_bounds(PackedVector2Array(), 2.0).rect == Rect2(), "empty soldier bounds")
	print("UI layout failures ", failures)
	quit(int(failures > 0))
