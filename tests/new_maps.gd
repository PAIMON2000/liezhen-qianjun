extends SceneTree

func _init():
	call_deferred("run")

func check_layout(game,terrain) -> bool:
	var cover = [0,0]
	var front = [0,0]
	for side in 2:
		for x in game.COLS:
			for y in game.ROWS:
				var p = game.zone(side).position+(Vector2(x,y)+Vector2.ONE*0.5)*game.PITCH
				if terrain.forest(p):
					cover[side] += 1
					if (x if side else game.COLS-1-x)<8: front[side] += 1
	print("Deployment cover ",cover," / front ",front)
	var stats: Dictionary = game.arena_terrain_stats()
	assert(stats.buildings >= game.ARENA_MIN_BUILDINGS and stats.buildings <= game.ARENA_MAX_BUILDINGS)
	# The generator caps forest coverage over the original deployment ranks.
	# The HUD reports the full active grid, including the expanded edges.
	for side in 2:
		assert(is_equal_approx(stats.cover[side],float(cover[side]) / (game.COLS * game.ROWS)))
		var ranks: Rect2 = game._zone_at(game.board.position,side,true)
		var hidden := 0
		for x in game.ORIGINAL_GRID.x:
			for y in game.ORIGINAL_GRID.y:
				if terrain.forest(ranks.position+(Vector2(x,y)+Vector2.ONE*.5)*game.PITCH):
					hidden += 1
		assert(hidden <= game.ORIGINAL_GRID.x * game.ORIGINAL_GRID.y * game.ARENA_MAX_FOREST)
	for group in [terrain.WALLS,terrain.WOODS]:
		for r in group:
			assert(game.BATTLEFIELD.encloses(r))
			assert(r.get_center().x == game.BOARD.size.x / 2 or not group.has(Rect2(game.BOARD.size.x-r.end.x,r.position.y,r.size.x,r.size.y)))
	for r in terrain.WALLS:
		for other in terrain.WALLS:
			assert(r == other or not r.grow(12).intersects(other))
	return true

func run():
	var thumbs = Image.create(768,200,false,Image.FORMAT_RGBA8)
	for index in range(2,10):
		var g = load("res://skins/golden_plain.tscn").instantiate()
		g.game = g.Model.new(1221)
		root.add_child(g)
		for i in 4: await process_frame
		if g.buttons.has("mode_ai"): g._command("mode_ai")
		g._command("map")
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("res://.work/maps.png")
		g._command("map_pick_"+str(index))
		for i in 3: await process_frame
		var terrain = g.game.features
		assert(terrain.map_index == index and g.landscape.terrain == terrain)
		var photo = g.stamps.get_texture().get_image()
		photo.resize(960,496,Image.INTERPOLATE_LANCZOS)
		photo.save_png("res://.work/map%d.png" % index)
		photo.resize(192,100,Image.INTERPOLATE_LANCZOS)
		photo.convert(Image.FORMAT_RGBA8)
		thumbs.blit_rect(photo,Rect2i(0,0,192,100),Vector2i((index-2)%4*192,(index-2)/4*100))
		for r in terrain.WALLS:
			assert(terrain.blocked(r.get_center() + terrain.origin_offset))
			var world_rect := Rect2(r.position + terrain.origin_offset, r.size)
			# Terrain placement guarantees clearance for the original ranks.
			# Expanded deployment may reach a wall, where buying must be rejected.
			for side in 2:
				var ranks: Rect2 = g.game._zone_at(g.game.board.position,side,true)
				assert(not world_rect.grow(5).intersects(ranks))
				var zone: Rect2 = g.game.zone(side)
				if g.game.layout_revision>=g.game.EXPANDED_LAYOUT and zone.intersects(world_rect):
					var overlap := zone.intersection(world_rect)
					var cell := Vector2i(((overlap.get_center()-zone.position)/g.game.PITCH).floor())
					assert(not g.game.deployment_area_clear(side,Rect2i(cell,Vector2i.ONE)))
		for r in terrain.WOODS: assert(terrain.forest(r.get_center() + terrain.origin_offset))
		for side in 2:
			var duel = g.Versus.new(side,[0,0],123,index)
			assert(duel.draft().features.WALLS == terrain.WALLS)
			assert(duel.battle.features.WOODS == terrain.WOODS)
		g._command("room_continue")
		g._command("opening_0")
		g._command("start")
		g._command("commit_draft")
		assert(g.game.sim.features == terrain)
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("res://.work/start%d.png" % index)
		if not check_layout(g.game,terrain):
			quit(1)
			return
		print("OK ",g.room.MAPS[index]," ",terrain.WALLS.size()," buildings")
		g.queue_free()
		await process_frame
	thumbs.save_png("res://.work/regions.png")
	quit()
