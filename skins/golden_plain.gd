extends "res://src/campaign.gd"

# Presentation only. Team colours, crests and all rules remain with the campaign.
const Marks = preload("res://src/field_marks.gd")
const Landscape = preload("res://skins/meadow.gd")
const Landmarks = preload("res://skins/landmarks.gd")
const BRASS = Color("c89e5b")
const IVORY = Color("ffedbc")
const INK = Color("101d26")
var land: SubViewport
var landscape
var stamps: SubViewport
const Features = preload("res://src/field_features.gd")
const MAP_WIDTH := 216.0
var chart_open = false
var chart_touch = -99
var _flags_battle = null
var _tools_match_id := 0
var _fort_override := ""
var _fort_thumbnails: Array[SubViewport] = []

func _ready():
	super()
	room.MAPS = Features.MAP_NAMES
	room.map_index = 10
	game.features = Features.new(room.map_index)
	stamps = SubViewport.new()
	stamps.size = Vector2i(1440,744) if OS.has_feature("web") else Vector2i(2880,1488)
	stamps.transparent_bg = true
	stamps.disable_3d = true
	stamps.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(stamps)

	land = SubViewport.new()
	land.size = stamps.size
	land.disable_3d = true
	land.render_target_update_mode = SubViewport.UPDATE_ONCE
	add_child(land)
	var canvas = Landscape.new()
	canvas.terrain = true
	canvas.scale = Vector2.ONE * land.size.y / 1520.0
	canvas.position.x = (land.size.x - 3200 * canvas.scale.x) / 2
	land.add_child(canvas)
	landscape = Landmarks.new()
	landscape.terrain = game.features
	landscape.oak_trial.select(_fort_faction())
	landscape.ground = land.get_texture()
	stamps.add_child(landscape)
	room.plain = land.get_texture()
	room.panorama_map = stamps.get_texture()
	for i in room.MAPS.size(): room.previews.append(Features.new(i))
	for base in range(1, 10): room.comp_previews[base] = Features.new(Features.comp_index(base))
	# The terrain texture is only valid after its first completed frame.
	await RenderingServer.frame_post_draw
	if is_inside_tree(): stamps.render_target_update_mode = SubViewport.UPDATE_ONCE

func _prepare_map_thumbnails(competitive: bool) -> void:
	var thumbnails: Dictionary = room.comp_thumbs if competitive else room.std_thumbs
	if not thumbnails.is_empty():
		return
	for base in range(1, 10):
		var viewport := SubViewport.new()
		viewport.size = Vector2i(480, 248)
		viewport.disable_3d = true
		viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
		add_child(viewport)
		var canvas = Landmarks.new()
		canvas.terrain = room.comp_previews[base] if competitive else room.previews[base]
		if base == 1:
			_fort_thumbnails.append(viewport)
			canvas.oak_trial.select(_fort_faction())
		viewport.add_child(canvas)
		thumbnails[base] = viewport.get_texture()
	if not RenderingServer.frame_post_draw.is_connected(queue_redraw):
		RenderingServer.frame_post_draw.connect(queue_redraw, CONNECT_ONE_SHOT)

func _initial_zoom():
	return _formation_zoom(START_DEPLOY_ZOOM)

func _soldier_scale():
	return 0.98

func _corners(box: Rect2, ink: Color, length: float):
	Marks.corners(self, box, Marks.soft(ink), length, 0.65)

func _panel(rect: Rect2, fill: Color, border: Color = Color.TRANSPARENT):
	if fill == Color("235f50"): fill = Color("10373192")
	super(rect, fill, border)

func _ground():
	# Continue the landscape outside the playable rectangle and under the HUD.
	var view = _view_rect()
	var arena = Rect2(project(game.BATTLEFIELD.position),project(game.BATTLEFIELD.end)-project(game.BATTLEFIELD.position))
	if game.features and landscape.oak_trial.active(game.features.map_index):
		draw_rect(Rect2(0, 0, w, h), landscape.oak_trial.grass())
	elif game.features and not Features.is_fort(game.features.map_index):
		landscape.regional.backdrop(self, arena, landscape.fort_meadow, Features.base_index(game.features.map_index) - 2)
	elif game.phase == "battle" and game.features and landscape and landscape.fort_meadow:
		# Outside BATTLEFIELD mirror-tile the same grass at arena's exact mapping (no seams, no dark bottom bar).
		var meadow: Texture2D = landscape.fort_meadow
		var screen := Rect2(0, 0, w, h)
		var first: Vector2 = ((screen.position - arena.position) / arena.size).floor()
		var last: Vector2 = ((screen.end - arena.position) / arena.size).floor()
		for ty in range(int(first.y), int(last.y) + 1):
			for tx in range(int(first.x), int(last.x) + 1):
				var tile := Rect2(arena.position + Vector2(tx, ty) * arena.size, arena.size)
				var flip := Vector2(-1.0 if posmod(tx, 2) != 0 else 1.0, -1.0 if posmod(ty, 2) != 0 else 1.0)
				var origin := Vector2(tile.end.x if flip.x < 0 else tile.position.x, tile.end.y if flip.y < 0 else tile.position.y)
				draw_set_transform(origin, 0, flip)
				draw_texture_rect(meadow, Rect2(Vector2.ZERO, tile.size), false, Color(1.16, 1.18, 0.99))
		draw_set_transform(Vector2.ZERO)
	else:
		draw_texture_rect(land.get_texture(), Rect2(0, 0, w, h), false, Color("82918b"))
	if not game.features:
		UI.cover(self, land.get_texture(), arena)
		return
	if not landscape.oak_trial.active(game.features.map_index):
		draw_texture_rect(stamps.get_texture(), arena, false)
	if Features.is_fort(game.features.map_index):
		if landscape.oak_trial.active(game.features.map_index):
			landscape.oak_trial.detail(self,game.features,arena)
	elif landscape.ground_cached:
		landscape.regional.detail(self, arena)
	# The same low-contrast wash extends under the HUD at every zoom.
	draw_rect(Rect2(0, 0, w, h), Color("0a232013"))
	if game.phase == "deploy":
		var cell = hover_cell if _dragging_card() else preview
		if cell != NO_CELL:
			landscape.draw_guide(self, false, project(game.center(_my_side(), selected_kind, cell)))
	elif game.phase == "battle" and gesture == "unit" and moved and field.has_point(drag_point):
		landscape.draw_guide(self, false, drag_point)

func _terrain():
	_ground()

func _unhandled_input(event):
	if input.deploy_drag_held(self):
		super(event)
		return
	if event is InputEventKey and event.pressed and not event.echo and event.keycode in [KEY_F6,KEY_F7,KEY_F8]:
		if game.features and landscape and landscape.oak_trial.active(game.features.map_index) and game.phase in ["deploy","battle"] and dialog == "" and not settings_open and not tutorial.lesson:
			var names: Array = room.CIVILIZATIONS
			var next := names.find(landscape.oak_trial.faction) + (1 if event.keycode == KEY_F7 else -1)
			_fort_override = "" if event.keycode == KEY_F8 else names[posmod(next,names.size())]
			_refresh_map()
			_notify(("林堡 · 跟随主队 " if _fort_override.is_empty() else "林堡 · ") + _fort_faction())
			return
	if (game.phase == "battle" or renderer.deployment_tools(self)) and dialog == "" and not settings_open and event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_M:
		_command("mini_map")
		return
	super(event)

func _grid():
	super()

func _zone_surface(rect,step,side,color,dragging,pending):
	super(rect, step, side, color, dragging, pending)
	if not renderer.compact_draft(self): _corners(rect.grow(-2),color,9)

func _hidden_army_box() -> Rect2:
	var ezone: Rect2 = game.zone(1 - _my_side())
	var zone := Rect2(project(ezone.position), ezone.size * _deploy_scale())
	var box := Rect2(Vector2.ZERO, Vector2(maxf(zone.size.x, 176), 40))
	box.position = zone.get_center() - box.size / 2
	return box

func _hidden_army():
	var box := _hidden_army_box()
	# The zone-anchored box stays untouched (campaign_touch asserts its geometry),
	# but the lettering itself must never sit on the 阵型 / 旋转 column or run off
	# screen once the player pans the deploy camera. Slide the drawn rect only.
	var draw := Rect2(box.position, box.size)
	var bounds := UI.content_bounds(w)
	var right := bounds.end.x - 82.0
	draw.size.x = minf(140.0, draw.size.x)
	draw.position.x = clampf(box.get_center().x - draw.size.x / 2, bounds.position.x, right - draw.size.x)
	draw.position.y = minf(draw.position.y, field.end.y - 68.0 - draw.size.y)
	renderer.inscription(self, draw.position.x, draw.get_center().y + 6, draw.size.x, "首回合敌阵隐藏", 17, IVORY)


func _encounter(town = -1):
	super(town)
	_fit()
	_layout()
	_refresh_map()

func _command(key: String):
	if key in ["mini_map", "toggle_flags", "tools_fold", "tools_unfold"]:
		var draft: bool = renderer.deployment_tools(self)
		if (game.phase != "battle" and not draft) or tutorial.lesson or settings_open or dialog != "": return
		if duel and online_panel.blocks(self): return
		if draft and (key in ["tools_fold", "tools_unfold"] or _dragging_card() or policies.pending(self)): return
		if not draft and battle_tools_folded and key in ["mini_map", "toggle_flags"]: return
		match key:
			"mini_map":
				chart_open = not chart_open
				if chart_open: battle_stats_open = false
			"toggle_flags":
				if draft: deploy_flags_visible = not deploy_flags_visible
				else: flags_visible = not flags_visible
			"tools_fold":
				battle_tools_folded = true
				chart_open = false
			"tools_unfold": battle_tools_folded = false
		sound.play_effect("ring")
		queue_redraw()
		return
	if key == "zoom_fit": chart_open = false
	var was_draft: bool = renderer.deployment_tools(self)
	var previous_game = game
	super(key)
	if was_draft and (game != previous_game or game.phase != "deploy" or _on_map()): chart_open = false
	if key == "battle_stats" and battle_stats_open: chart_open = false
	if game.phase == "opening" and room.picker != "map" and not duel and (not world or world.r.source < 0):
		if (game.features.map_index if game.features else 0) != room.map_index:
			game.features = Features.new(room.map_index) if room.map_index > 0 else null
	_refresh_map()

func _set_online_board(model):
	super(model)
	_refresh_map()

func _fort_faction() -> String:
	if not _fort_override.is_empty():
		return _fort_override
	return Pixels.NAMES[pixels.factions[0]]

func _refresh_map():
	if not landscape: return
	var changed: bool = landscape.oak_trial.select(_fort_faction())
	if changed:
		for viewport in _fort_thumbnails:
			var preview_land = viewport.get_child(0)
			preview_land.oak_trial.select(_fort_faction())
			preview_land.queue_redraw()
			viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	if not game.features: return
	var ground_only: bool = game.phase in ["deploy","battle"] and Features.base_index(game.features.map_index)>=2
	if landscape.terrain != game.features or landscape.ground_only != ground_only or (changed and landscape.oak_trial.active(game.features.map_index)):
		landscape.ground_only = ground_only
		landscape.terrain = game.features
		landscape.queue_redraw()
		stamps.render_target_update_mode = SubViewport.UPDATE_ONCE
		# A daily or online match can open on a new map in the same frame.
		# Draw the deployment overlay again once the stamp list has been rebuilt.
		if not RenderingServer.frame_post_draw.is_connected(queue_redraw):
			RenderingServer.frame_post_draw.connect(queue_redraw, CONNECT_ONE_SHOT)

func _flags_button() -> Rect2:
	return renderer.battle_ribbon_layout(self)["toggle_flags"]

func _chart_toggle() -> Rect2:
	return renderer.battle_ribbon_layout(self)["mini_map"]

func _reserved_overlay() -> Rect2:
	# Menu and tools are individual obstacles. Their bounding union would hide the battlefield.
	return _chart().grow(4) if _chart_visible() else Rect2()

func _chart() -> Rect2:
	var aspect: float = game.BATTLEFIELD.size.aspect()
	var stamina: Rect2 = renderer.stamina_bounds(self)
	var bottom := stamina.position.y - 8.0 if stamina.has_area() else field.end.y - (28.0 if flow.replaying else 8.0)
	var top := 64.0
	var height := minf(MAP_WIDTH / aspect, bottom - top)
	return Rect2(UI.content_bounds(w).position.x + 4, roundf((top + bottom - height) * 0.5), height * aspect, height)

func _chart_visible() -> bool:
	var draft: bool = renderer.deployment_tools(self) and not _dragging_card()
	return chart_open and (game.phase == "battle" or draft) and not renderer.dragging_order(self) and not tutorial.lesson and not (duel and online_panel.blocks(self))

func _mini(box: Rect2, p: Vector2) -> Vector2:
	return box.position + box.size * (p - game.BATTLEFIELD.position) / game.BATTLEFIELD.size

func _sync_battle_flags() -> void:
	if game.phase != "battle" or game.sim == null or tutorial.lesson != null:
		_flags_battle = null
		return
	if _flags_battle != game.sim:
		if renderer is BattleDeck:
			renderer.close_stack()
			renderer.page = 0
		_flags_battle = game.sim
		if flow.replaying and flow.keeping_view: return
		chart_open = false
		var match_id: int = game.get_instance_id() if options.standard_ai(self) else 0
		if match_id == 0 or _tools_match_id != match_id:
			flags_visible = false
			battle_tools_folded = renderer is BattleDeck and (renderer.active(self) or renderer.replay_deck(self))
		if not flow.replaying: _tools_match_id = match_id

func _board():
	_sync_battle_flags()
	super()
	if _chart_visible(): _draw_chart()
	if game.phase != "battle" or tutorial.lesson: return
	if battle_tools_folded or renderer.dragging_order(self): return
	buttons["toggle_flags"] = _flags_button()
	buttons["mini_map"] = _chart_toggle()

func draw_chart_ground(box: Rect2) -> void:
	draw_rect(box.grow(2), INK)
	var chart_ground: Texture2D = landscape.fort_meadow if game.features and Features.is_fort(game.features.map_index) else land.get_texture()
	draw_texture_rect(chart_ground,box,false,Color("b7c7ba"))
	if game.features: room.draw_features(self, box, game.features)
	renderer.minimap_fog(self, box)
	draw_rect(box.grow(1), Color(BRASS, 0.55), false, 1)

func _draw_chart() -> void:
	var box = _chart()
	draw_chart_ground(box)
	if game.phase == "deploy": renderer.deploy_panels.append(box.grow(3))
	for side in 2:
		var zone: Rect2 = game.zone(side)
		var zone_box := Rect2(_mini(box, zone.position), _mini(box, zone.end) - _mini(box, zone.position))
		draw_rect(zone_box, Color(Marks.soft(pixels.inks[side]), 0.06))
		Marks.box_edges(self, zone_box, Marks.soft(pixels.inks[side]), 0.35, box)
	var edge = _mini(box, unproject(field.position))
	var camera = Rect2(edge, _mini(box, unproject(field.end)) - edge).intersection(box)
	draw_rect(camera,Color("ffffff18"))
	Marks.corners(self, camera, Marks.RANGE_GOLD, 5.0, 0.85)
	if game.phase == "deploy":
		for side in 2:
			for company in game.armies[side]:
				var center: Vector2 = game.center(side, company.kind, company.cell, int(company.get("rot", 0)), int(company.get("density", 0)))
				var p := _mini(box, center)
				Marks.disc(self, p, 2, INK)
				Marks.disc(self, p, 1, pixels.inks[side])
				if company.id == selected_id: Marks.corners(self, Rect2(p - Vector2.ONE * 5, Vector2.ONE * 10), Marks.RANGE_GOLD, 2.0, 0.85)
		return
	for f in game.fighters:
		if f.company.alive<=0 or (f.side != _my_side() and f.company.concealed): continue
		var p = _mini(box, f.company.center)
		Marks.disc(self, p, 2, INK)
		Marks.disc(self, p, 1, pixels.inks[f.side])
		if f.id == selected_id: Marks.corners(self, Rect2(p - Vector2.ONE * 5, Vector2.ONE * 10), Marks.RANGE_GOLD, 2.0, 0.85)

func _travel_chart(local: Vector2):
	var box = _chart()
	if game.phase == "deploy":
		var uv = ((local-box.position)/box.size).clamp(Vector2.ZERO,Vector2.ONE)
		var world = game.BATTLEFIELD.position+uv*game.BATTLEFIELD.size
		_pan(_view_rect().get_center()-project(world))
		return
	# Avoid subpixel drift after converting a centre tap through viewport scaling.
	if local.distance_to(box.get_center()) < 0.5:
		_pan(-camera_pan)
		return
	var uv = ((local-box.position)/box.size).clamp(Vector2.ZERO,Vector2.ONE)
	var world = game.BATTLEFIELD.position+uv*game.BATTLEFIELD.size
	_pan(field.get_center()-project(world))

func _press(id: int, local: Vector2, right = false):
	if chart_touch != -99: return
	if not settings_open and dialog == "" and touches.is_empty() and _chart_visible() and _chart().grow(3).has_point(local):
		chart_touch = id
		_travel_chart(local)
		return
	super(id,local,right)

func _motion(id: int, local: Vector2):
	if id == chart_touch:
		_travel_chart(local)
		return
	super(id,local)

func _release(id: int, local: Vector2, canceled = false):
	if id == chart_touch:
		chart_touch = -99
		return
	super(id,local,canceled)

func _cancel_gesture():
	chart_touch = -99
	super()
