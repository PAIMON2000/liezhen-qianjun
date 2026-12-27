extends RefCounted

const FOG_EDGE_DEPTH := 320.0

# View-only snapshots around local fixed steps. Rendering one tick behind
# (`sim.tick - 1 + debt`) keeps positions continuous across 15 Hz boundaries;
# never written back to simulation fields.
var local_sim := 0
var local_from_men := PackedVector2Array()
var local_to_men := PackedVector2Array()
var local_from_companies := PackedVector2Array()
var local_to_companies := PackedVector2Array()
var local_from_tick := -1
var local_to_tick := -1

func deploy_height(g) -> int:
	return 119 if g.duel and not g.renderer.compact_draft(g) else 94

func layout(g):
	var bottom = deploy_height(g) if g.game.phase == "deploy" else 68
	var top := 0 if (g.game.phase == "battle" and not g.tutorial.uses_overlay()) or g.tutorial.uses_battle_hud() else 44
	if g.game.phase == "deploy" and not g.tutorial.uses_overlay():
		# Reserve the full A header + its view toggles (ends at y=63) so the
		# top deployment row stays tappable at compact landscape heights.
		top = 64
	g.field = Rect2(0, top, g.w, g.h - top - bottom)
	if g.game.phase == "deploy" and g.deploy_center == Vector2.INF:
		g.deploy_center = g.game.board.get_center()
	if g.game.phase == "deploy":
		g.deploy_zoom = maxf(g.deploy_zoom, deploy_min_zoom(g))
	elif g.game.phase == "battle":
		g.zoom = maxf(g.zoom, battle_min_zoom(g))
	pan(g, Vector2.ZERO)
	g.queue_redraw()

# Deploy projects through the exact battle camera viewport so starting a battle
# does not reframe the world or resize the soldiers.
func view_rect(g) -> Rect2:
	if g.game.phase == "deploy" and not g.tutorial.uses_overlay():
		return Rect2(0, g.field.position.y, g.w, g.h - 68 - g.field.position.y)
	if (g.game.phase == "battle" and not g.tutorial.uses_overlay()) or g.tutorial.uses_battle_hud():
		return Rect2(0, 0, g.w, g.h - 68)
	return g.field

func deploy_base_scale(g) -> float:
	var view = view_rect(g)
	return minf(view.size.x / g.game.BOARD.size.x, view.size.y / g.game.BOARD.size.y)

func deploy_scale(g) -> float:
	return deploy_base_scale(g) * g.deploy_zoom

func default_deploy_zoom(g) -> float:
	if g.game.layout_revision < g.game.EXPANDED_LAYOUT or g.tutorial.uses_overlay():
		return g.START_DEPLOY_ZOOM
	var view_size := Vector2(g.w, g.h - 68.0 - 64.0)
	var base := minf(view_size.x / g.game.BOARD.size.x, view_size.y / g.game.BOARD.size.y)
	var span: Vector2 = g.game.zone(1).end - g.game.zone(0).position
	# Very wide screens still keep the three outer deployment edges out of the initial view.
	var needed := maxf(view_size.x / span.x, view_size.y / span.y) * 1.02 / maxf(base, 0.01)
	return maxf(g.START_DEPLOY_ZOOM, needed)

func deploy_min_zoom(g) -> float:
	return _fog_min_zoom(g, view_rect(g).size)

func battle_min_zoom(g) -> float:
	return _fog_min_zoom(g, view_rect(g).size)

func _fog_min_zoom(g, view_size: Vector2) -> float:
	if g.tutorial.uses_overlay(): return g.FULL_VIEW
	var base := minf(view_size.x / g.game.BOARD.size.x, view_size.y / g.game.BOARD.size.y)
	# Fit the full canvas inside the middle of the existing edge fog, including
	# the scenery underneath the HUD. On wide displays the longer axis wins.
	var inner: Rect2 = g.game.BATTLEFIELD.grow(-FOG_EDGE_DEPTH * 0.5)
	var cover := maxf(g.w / inner.size.x, g.h / inner.size.y)
	return clampf(cover / maxf(base, 0.001), g.FULL_VIEW, g.MAX_ZOOM)

func overview_pan(g) -> Vector2:
	if g.tutorial.uses_overlay(): return Vector2.ZERO
	return Vector2(g.w, g.h) * 0.5 - view_rect(g).get_center()

func _clamp_overview_center(g, center: Vector2, scale: float) -> Vector2:
	var arena: Rect2 = g.game.BATTLEFIELD
	var half := Vector2(g.w, g.h) / (2.0 * scale)
	var offset := overview_pan(g) / scale
	return center.clamp(arena.position + half - offset, arena.end - half - offset)

func overview_deploy_zoom(g) -> float:
	var vc = view_rect(g).get_center()
	var avail_x = minf(vc.x - g.field.position.x, g.field.end.x - vc.x)
	var avail_y = minf(vc.y - g.field.position.y, g.field.end.y - vc.y)
	var scale_needed = minf(avail_x * 2.0 / g.game.deploy_bounds.size.x, avail_y * 2.0 / g.game.deploy_bounds.size.y) * 0.96
	return maxf(deploy_min_zoom(g), scale_needed / deploy_base_scale(g))

func deploy_home_center(g) -> Vector2:
	var left_x: float = g.game.board.position.x + g.game.DEPLOY_BOUNDS.position.x + g.game.ORIGINAL_GRID.x * g.game.PITCH.x / 0.71 * 0.5
	var x: float = left_x if g._my_side() == 0 else g.game.board.position.x + g.game.board.size.x - (left_x - g.game.board.position.x)
	return Vector2(x, g.game.board.get_center().y)

func deploy_enemy_center(g) -> Vector2:
	return Vector2(g.game.board.position.x + g.game.board.size.x - (deploy_home_center(g).x - g.game.board.position.x), g.game.board.get_center().y)

func deploy_view(g) -> Rect2:
	var scale = deploy_scale(g)
	var view = view_rect(g)
	return Rect2(g.deploy_center - view.size / (2 * scale), view.size / scale)

# Battle art and targeting share one scale. Full view may show margins on wide phones.
func battle_scale(g) -> float:
	var view = view_rect(g)
	return minf(view.size.x / g.game.BOARD.size.x, view.size.y / g.game.BOARD.size.y) * g.zoom

func project(g, point: Vector2) -> Vector2:
	if g.game.phase == "deploy":
		return view_rect(g).get_center() + (point - g.deploy_center) * deploy_scale(g)
	return view_rect(g).get_center() + g.camera_pan + (point - g.game.BATTLEFIELD.get_center()) * battle_scale(g)

func unproject(g, point: Vector2) -> Vector2:
	if g.game.phase == "deploy":
		return g.deploy_center + (point - view_rect(g).get_center()) / deploy_scale(g)
	return g.game.BATTLEFIELD.get_center() + (point - view_rect(g).get_center() - g.camera_pan) / battle_scale(g)

# Keep the deploy camera framing across the transition into battle so the view
# under the deployment grid is the exact picture combat starts on.
func begin_battle(g) -> void:
	if g.tutorial.uses_overlay() and not g.tutorial.uses_battle_hud():
		fit(g, g._initial_zoom(), true)
		return
	g.deploy_overview = false
	if g.tutorial.uses_overlay():
		g.zoom = maxf(g.deploy_zoom, battle_min_zoom(g))
		g.camera_pan = (g.game.BATTLEFIELD.get_center() - g.deploy_center) * battle_scale(g)
	else:
		# The deploy and battle viewports have different heights. Transfer the
		# actual projected scale (and screen centre) rather than the zoom number.
		var previous := Rect2(0, 64, g.w, g.h - 68 - 64)
		var current := view_rect(g)
		var deploy_base := minf(previous.size.x / g.game.BOARD.size.x, previous.size.y / g.game.BOARD.size.y)
		var battle_base := minf(current.size.x / g.game.BOARD.size.x, current.size.y / g.game.BOARD.size.y)
		g.zoom = clampf(g.deploy_zoom * deploy_base / maxf(battle_base, 0.001), battle_min_zoom(g), g.MAX_ZOOM)
		g.camera_pan = (g.game.BATTLEFIELD.get_center() - g.deploy_center) * battle_scale(g) + previous.get_center() - current.get_center()
	if g.options.standard_ai(g) and not g.battle_tools_folded:
		var bounds := formation_bounds(g)
		if bounds.has_area():
			var safe := command_frame(g)
			var projected := Rect2(project(g,bounds.position),bounds.size*battle_scale(g))
			if not safe.encloses(projected):
				fit(g, formation_zoom(g, g.zoom), true)
	g.queue_redraw()

func capture_step_start(g) -> void:
	var sim = g.game.sim
	if sim == null:
		return
	local_sim = sim.get_instance_id()
	local_from_men.resize(sim.men.size())
	for i in sim.men.size():
		local_from_men[i] = sim.men[i].pos
	local_from_companies.resize(sim.army.size())
	for i in sim.army.size():
		local_from_companies[i] = sim.army[i].center
	local_from_tick = sim.tick

func capture_step_end(g) -> void:
	var sim = g.game.sim
	if sim == null:
		return
	local_sim = sim.get_instance_id()
	local_to_men.resize(sim.men.size())
	for i in sim.men.size():
		local_to_men[i] = sim.men[i].pos
	local_to_companies.resize(sim.army.size())
	for i in sim.army.size():
		local_to_companies[i] = sim.army[i].center
	local_to_tick = sim.tick

func _local_alpha(g) -> float:
	if g.duel or g.game == null or g.paused or g.dialog != "" or g.settings_open:
		return 1.0
	if g.game.phase != "battle" or g.flow.seek_tick > 0:
		return 1.0
	var sim = g.game.sim
	if sim == null or local_sim != sim.get_instance_id():
		return 1.0
	if local_to_tick != sim.tick or local_from_tick != sim.tick - 1:
		return 1.0
	if local_to_men.size() != sim.men.size() or local_to_companies.size() != sim.army.size():
		return 1.0
	return clampf(float(g.debt), 0.0, 1.0)

# Continuous simulation tick for view-only animation curves (never written to sim).
func render_tick(g) -> float:
	if g.game == null or g.game.sim == null:
		return 0.0
	if g.duel and g.game.phase == "battle" and g.net_smooth.to_tick >= 0:
		return lerpf(float(g.net_smooth.from_tick), float(g.net_smooth.to_tick), float(g.net_smooth.alpha))
	return float(g.game.sim.tick - 1) + _local_alpha(g)

func man_pos(g, m) -> Vector2:
	if g.duel and g.game.phase == "battle" and g.net_smooth.to_tick >= 0:
		return g.net_smooth.man_pos(m.id)
	var alpha := _local_alpha(g)
	# External writes (tests, placement previews) snap straight to m.pos.
	if alpha < 1.0 and m.id >= 0 and m.id < local_to_men.size() and local_to_men[m.id].is_equal_approx(m.pos):
		return local_from_men[m.id].lerp(m.pos, alpha)
	return m.pos

func company_pos(g, f: Dictionary) -> Vector2:
	if g.duel and g.game.phase == "battle" and g.net_smooth.to_tick >= 0:
		return g.net_smooth.company_pos(f.unit)
	var alpha := _local_alpha(g)
	if alpha < 1.0 and f.unit >= 0 and f.unit < local_to_companies.size() \
			and local_to_companies[f.unit].is_equal_approx(f.company.center):
		return local_from_companies[f.unit].lerp(f.company.center, alpha)
	return f.company.center

func missile_progress(g, shot) -> float:
	if g.duel and g.game.phase == "battle" and g.net_smooth.to_tick >= 0:
		return g.net_smooth.missile_progress(shot)
	var sim = g.game.sim
	if sim == null:
		return shot.progress(0)
	# Continuous tick matching man_pos; with alpha == 1 this is exact sim.tick.
	var at := float(sim.tick - 1) + _local_alpha(g)
	return clampf((at - float(shot.launch)) / float(maxi(1, shot.arrival - shot.launch)), 0.0, 1.0)

func pan(g, delta: Vector2):
	if g.game.phase == "deploy":
		g.deploy_center -= delta / deploy_scale(g)
		if not g.tutorial.uses_overlay() and is_equal_approx(g.deploy_zoom, deploy_min_zoom(g)):
			g.deploy_center = _clamp_overview_center(g, g.deploy_center, deploy_scale(g))
		else:
			g.deploy_center.x = clampf(g.deploy_center.x, g.game.deploy_bounds.position.x, g.game.deploy_bounds.end.x)
			g.deploy_center.y = clampf(g.deploy_center.y, g.game.deploy_bounds.position.y, g.game.deploy_bounds.end.y)
		if not g.deploy_overview:
			var span_x = deploy_enemy_center(g).x - deploy_home_center(g).x
			g.deploy_shift = clampf(g.deploy_shift - delta.x / (deploy_scale(g) * span_x), 0.0, 1.0)
		g.queue_redraw()
		return
	if not g.tutorial.uses_overlay() and is_equal_approx(g.zoom, battle_min_zoom(g)):
		var scale := battle_scale(g)
		var center: Vector2 = g.game.BATTLEFIELD.get_center() - (g.camera_pan + delta) / scale
		g.camera_pan = (g.game.BATTLEFIELD.get_center() - _clamp_overview_center(g, center, scale)) * scale
		g.queue_redraw()
		return
	# At closer zooms, allow even a corner to be centered.
	var bound = g.game.BATTLEFIELD.size * battle_scale(g) / 2
	g.camera_pan = (g.camera_pan + delta).clamp(-bound, bound)
	g.queue_redraw()

func zoom(g, factor: float, at: Vector2):
	var world = unproject(g, at)
	if g.game.phase == "deploy":
		g.deploy_overview = false
		var minimum := deploy_min_zoom(g)
		var was_above: bool = g.deploy_zoom > minimum
		g.deploy_zoom = clampf(g.deploy_zoom * factor, minimum, g.MAX_ZOOM)
		if not g.tutorial.uses_overlay() and was_above and is_equal_approx(g.deploy_zoom, minimum):
			g.deploy_center = g.game.BATTLEFIELD.get_center() - overview_pan(g) / deploy_scale(g)
			g.queue_redraw()
			return
		pan(g, at - project(g, world))
		return
	var minimum := battle_min_zoom(g)
	var was_above: bool = g.zoom > minimum
	g.zoom = clampf(g.zoom * factor, minimum, g.MAX_ZOOM)
	if not g.tutorial.uses_overlay() and was_above and is_equal_approx(g.zoom, minimum):
		g.camera_pan = overview_pan(g)
		g.queue_redraw()
		return
	pan(g, at - project(g, world))

func initial_zoom(g):
	return formation_zoom(g, g.START_ZOOM)

func formation_bounds(g) -> Rect2:
	var bounds := Rect2()
	for f in g.game.fighters:
		if f.company.alive <= 0 or (f.side != g._my_side() and f.company.concealed): continue
		var radius = maxf(16.0, f.company.extent + 12.0)
		var box = Rect2(company_pos(g, f) - Vector2.ONE * radius, Vector2.ONE * radius * 2)
		bounds = bounds.merge(box) if bounds.has_area() else box
	return bounds

func command_frame(g) -> Rect2:
	var edge: float = g.UI.content_bounds(g.w).end.x - g.renderer.ribbon.WIDTH - 12
	var tools: Dictionary = g.renderer.battle_ribbon_layout(g)
	for key in tools:
		if key != "menu": edge = minf(edge, tools[key].position.x - 12.0)
	return Rect2(28, 58, edge-28, g.h-136)

func formation_zoom(g, limit: float) -> float:
	var bounds = formation_bounds(g)
	var minimum := battle_min_zoom(g)
	if not bounds.has_area(): return minimum
	# The battle bar may not have been laid out yet when starting a match.
	var field_size = Vector2(g.w, g.h - 68)
	var base = minf(field_size.x / g.game.BOARD.size.x, field_size.y / g.game.BOARD.size.y)
	# Reserve room for unit art, flags and the controls at the top and bottom.
	var available = field_size - Vector2(116, 112)
	if g.options.standard_ai(g) and not g.battle_tools_folded: available = command_frame(g).size
	var scale = minf(available.x / bounds.size.x, available.y / bounds.size.y)
	return clampf(scale / base, minimum, maxf(limit, minimum))

func fit(g, level = 1.0, framed = false):
	g.deploy_overview = false
	g.deploy_shift = 0.0
	g.deploy_zoom = default_deploy_zoom(g)
	g.deploy_center = g.game.board.get_center()
	g.zoom = maxf(level, battle_min_zoom(g)) if g.game.phase == "battle" else level
	g.camera_pan = Vector2.ZERO
	if g.game.phase == "battle" and is_equal_approx(g.zoom, battle_min_zoom(g)):
		g.camera_pan = overview_pan(g)
	if framed and g.game.phase == "battle" and g.zoom > battle_min_zoom(g):
		var bounds = formation_bounds(g)
		if bounds.has_area():
			var field_size = Vector2(g.w, g.h - 68)
			var scale = minf(field_size.x / g.game.BOARD.size.x, field_size.y / g.game.BOARD.size.y) * level
			g.camera_pan = (g.game.BATTLEFIELD.get_center() - bounds.get_center()) * scale
			if g.options.standard_ai(g) and not g.battle_tools_folded:
				g.camera_pan += command_frame(g).get_center() - field_size * 0.5
