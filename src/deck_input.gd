extends "res://src/campaign_input.gd"

# Rank actual formation centres, not the top-left cells. All alignment,
# occupied space, prices and limits are validated by the normal draft model.
func center_slot(g, kind: int) -> Vector2i:
	var me: int = g._my_side()
	var model = g.game
	var target: Vector2 = model.zone(me).get_center()
	var best := INF
	var slot: Vector2i = g.NO_CELL
	for cell in model.deployment_cells(kind):
		var point: Vector2 = model.center(me, kind, cell)
		var distance := point.distance_squared_to(target)
		if distance < best and model.placement_error(me, kind, cell).is_empty():
			best = distance
			slot = cell
	return slot

func tap_card(g) -> void:
	if g.duel and g.duel.locked: return
	if not g.options.direct_recruit(g) or g.dialog != "" or g.policies.pending(g):
		super(g)
		return
	var kind := int(g.pressed_key.get_slice("_", 1))
	var me: int = g._my_side()
	var model = g.game
	if kind not in model.recruits(me): return
	if not model.unlocked(me, kind) or model.gold[me] < model.price(me, kind):
		super(g) # Keep the original locked and short-budget explanations.
		return
	if model.armies[me].size() >= model.company_limit(me):
		g._deny("军团已满，请先腾出位置")
		return
	var cell := center_slot(g, kind)
	if cell == g.NO_CELL:
		g._deny("阵区没有足够空位，未扣金")
		return
	var before: Dictionary = g.options.capture_edit(g, "招募")
	var error: String = model.buy(me, kind, cell)
	if not error.is_empty():
		g._deny(error)
		return
	g.options.record_edit(g, before)
	g.metrics.action(g, "first_recruit")
	g.sound.play_effect("recruit")
	g._clear_selection()
	g.round_cue = 0.0
	g.selected_kind = kind
	g.placement_rot = 0
	g.placement_density = 0
	g.selected_id = model.armies[me].back().id
	# Preserve a usable camera. Return from the far side only if the new
	# formation is off screen or behind the tools.
	var point: Vector2 = model.center(me, kind, cell)
	var screen: Vector2 = g.project(point)
	if not g.field.grow(-18).has_point(screen) or g.renderer._tag_hits_tools(g, Rect2(screen - Vector2(18,18), Vector2(36,36))):
		g.deploy_overview = false
		g.deploy_shift = 0.0
		g.deploy_center = point
		g._pan(Vector2.ZERO)
	g.queue_redraw()

func press(g, id: int, local: Vector2, right = false):
	super(g, id, local, right)
	if not g.renderer.has_method("active") or not g.renderer.active(g) or g.game.phase != "battle": return
	if g.renderer.open_id >= 0 and not g.pressed_key.begins_with("stack_") and not g.pressed_key.begins_with("company_") and not g.pressed_key.begins_with("unit_name_"):
		if g.pressed_key.is_empty(): g.gesture = "blocked"
		g.renderer.close_stack()
		g.queue_redraw()
	if g.gesture != "button" or not g.pressed_key.begins_with("company_"): return
	var squad: Dictionary = g.game.fighter(g.pressed_key.get_slice("_", 1).to_int())
	if squad.is_empty() or squad.side != g._my_side() or squad.company.alive <= 0 or squad.company.routed >= 0:
		g.gesture = "blocked"
		return
	g.pressed_unit = squad.id
	g.gesture = "unit"

func can_drop_unit(g, local: Vector2) -> bool:
	if g.game.phase == "battle" and g.renderer.has_method("active") and g.renderer.active(g) and g.gesture == "unit":
		if local.y <= 60: return false
		if local.y >= g.h - 64:
			# The open gap between cards and playback is still terrain for flag drags.
			return not g.pressed_key.begins_with("company_") and super(g, local)
		if g.renderer.open_id >= 0 and g.pressed_key.begins_with("company_"):
			for row in g.renderer.spread_rows:
				if row.has_point(g.origin) and row.has_point(local): return false
		if g.moved and not g.battle_tools_folded:
			var key: String = button_at(g, local)
			if key.begins_with("company_") or key in ["undo", "route_append"]: return true
	return super(g, local)

func release(g, id: int, local: Vector2, canceled = false):
	var picked: bool = g.gesture == "unit" and g.pressed_key.begins_with("company_")
	var action: bool = g.pressed_key == "route_append" and g.gesture in ["guard_pick", "unit"]
	if picked:
		var squad: Dictionary = g.game.fighter(g.pressed_unit)
		if squad.is_empty() or squad.company.alive <= 0 or squad.company.routed >= 0:
			canceled = true
		elif not g.moved and local.distance_to(g.origin) < g.TAP_SLOP and button_at(g, local) != g.pressed_key:
			canceled = true
	super(g, id, local, canceled)
	if not canceled and (picked or action) and g.renderer.has_method("active") and g.renderer.active(g):
		g.renderer.close_stack()
		g.battle_tools_folded = true
		g.queue_redraw()
