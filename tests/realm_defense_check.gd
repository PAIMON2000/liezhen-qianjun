extends "res://tests/campaign_touch.gd"
const Realm=preload("res://src/realm.gd")
const Battle=preload("res://src/realm_battle.gd")
const Store=preload("res://src/realm_store.gd")
const Intel=preload("res://src/realm_intel.gd")

func fixture():
	var r=Realm.new()
	r.start_ember(0,1,true)
	r.day=6
	r.owner[28]=24
	r.army[28]=[]
	r.strength[28]=[]
	return r

func set_army(r,i,n):
	var list=[]
	for j in n: list.append(r.starter(r.owner[i])[j%4])
	r.army[i]=list
	r.strength[i]=r.full_strength(list)

func snapshot(tag):
	g.queue_redraw()
	await process_frame
	await process_frame
	if "--shots" in OS.get_cmdline_user_args():
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("res://.work/defense_"+tag+".png")

func run():
	var r=fixture()
	for home in 16:
		var sample=Realm.new()
		sample.start_ember(home,1)
		for site in sample.owner.size():
			if sample.local_actor(sample.owner[site]): continue
			var type:int=sample.settlements[site]
			var base:Array=sample.defense.base(sample,site)
			check(base.size()==(4 if type in [0,4] else 2),"guard count")
			for k in base: check(sample.catalog.unit(k).tier==(2 if type==0 else 1),"guard tiers")
	check(r.defense.roster(r,r.guard).is_empty() and r.defense.roster(r,r.rebel).is_empty(),"opening exempt")
	check(r.defense.roster(r,28).size()==4 and r.move_cost(28)==2,"ferry has local defense")
	check(r.move_cost(28,28)==1,"friendly movement")
	var store=Store.new("")
	r.march(69,28)
	check(r.source==69 and r.dest==28 and r.remaining(69)==1,"empty field still encounters guards")
	check(store.save(0,r) and store.restore(0,r),"pure guard encounter resumes")
	var atk=Battle.new()
	atk.prepare(r)
	check(atk.start() and atk.armies[1].size()==4,"defender mobilized")
	var d=atk.armies[1][0]
	atk.fighter(d.id).company.alive=0
	var survivors=atk.realm_result()
	check(survivors[1].troops.is_empty(),"no portable local companies")
	r.resolve(-1,false,survivors)
	check(r.defense.roster(r,28).size()==3 and not r.army[28],"preserve guard losses")
	check(store.save(1,r) and store.restore(1,r) and r.defense.roster(r,28).size()==3,"save casualties")
	r.action_points[69]=3
	r.spent[69]=false
	r.march(69,28)
	atk=Battle.new()
	atk.prepare(r)
	check(atk.start() and atk.armies[1].size()==3,"repeat assault without refill")
	r.resolve(-1,false,atk.realm_result())
	check(r.defense.roster(r,28).size()==3,"dead guards stay dead after second assault")
	r.defense.recover(r)
	check(r.defense.roster(r,28).size()==4,"recover one")
	r.spent[69]=false
	r.action_points[69]=3
	r.march(69,28)
	r.resolve(0)
	check(not r.defense.present(r,28) and r.army[28].size()==4,"no free troops on capture")
	r.defense.recover(r)
	check(r.defense.roster(r,28).size()==1,"one guard next day")
	r=fixture()
	r.owner[29]=0
	r.owner[32]=0
	r.owner[137]=24
	r.owner[103]=24
	set_army(r,28,5)
	set_army(r,69,20)
	r.march(28,69)
	check(r.defense.roster(r,69).size()==8 and r.defense.used==[0],"last city calls reserves")
	var defense=Battle.new()
	defense.prepare(r)
	check(defense.armies[0].size()==24 and defense.roster().size()==20,"20+4 deployed")
	check(defense.reserve_queue.size()==4,"four reserves")
	for c in defense.reserve_queue: check(defense.unit(c.kind).tier==3,"elite relief")
	check(defense.sell(0,defense.armies[0].back().id)!="","cannot disband")
	check(defense.start() and r.army[69].size()==20,"field only in save")
	check(defense.remaining()[0]==24 and defense.waiting.size()==4,"active cap")
	for t in 8: defense.step()
	for j in 4:
		var c=defense.fighter(defense.armies[0][j].id).company
		for man in c.men: man.hp=0
		c.alive=0
	while defense.tick<5*defense.HZ and defense.phase=="battle": defense.step()
	check(defense.waiting.is_empty() and defense.remaining()[0]==24,"second wave fills openings")
	for t in 5: defense.step()
	r.resolve(-1,false,defense.realm_result())
	check(not r.defense.last_stand(r,69) and r.army[69].size()==16,"one-time reserve never leaves")
	g=load("res://skins/golden_plain.tscn").instantiate()
	g.sound.path="user://isolated_defense.cfg"
	g.sound.muted=true
	root.add_child(g)
	g._init_memory_placeholders()
	await process_frame
	await process_frame
	for action in ["mode_pve","realm_pick_0","realm_begin"]:
		g._command(action)
		await process_frame
	var v=g.world
	check(v.store._path.is_empty(),"no user save")
	r=v.r
	r.day=6
	r.owner[28]=24
	set_army(r,28,3)
	v.zoom=4.8
	v.focus(g,69)
	await snapshot("before")
	v.tap(g,v.pos(g,28))
	await snapshot("attack")
	check(v.intel and g.buttons.has("realm_auto") and g.buttons.has("realm_move") and r.source==-1 and r.remaining(69)==3,"preview only")
	g._command("realm_cancel")
	check(r.source==-1 and r.remaining(69)==3 and not v.intel,"cancel free")
	r.action_points[69]=1
	v.tap(g,v.pos(g,28))
	await snapshot("blocked")
	g._command("realm_auto")
	check(v.auto_battle==null and r.source<0 and r.remaining(69)==1,"auto respects AP")
	g._command("realm_move")
	check(r.source==-1 and v.intel and r.remaining(69)==1,"cannot force a blocked attack")
	g._command("realm_cancel")
	r.action_points[69]=3
	v.tap(g,v.pos(g,28))
	g._command("realm_move")
	check(r.source==69 and r.remaining(69)==1 and g.game.phase=="deploy","confirm once")
	g.game.policies_enabled=false
	check(g.game.start(),"start previewed battle")
	var resume=preload("res://src/battle_resume.gd").new("")
	resume.world_store=v.store
	for t in 18: g.game.step()
	var row=resume._make_row(g)
	check(resume._valid_row(row),"valid midbattle guard save")
	var rebuilt=resume._build_game(row)
	check(rebuilt!=null and rebuilt._field(1).size()==3 and rebuilt.armies[1].size()==7,"restore guard identity")
	g.game=preload("res://src/campaign_model.gd").new()
	v.r=fixture()
	r=v.r
	r.owner[137]=24
	r.owner[103]=24
	set_army(r,28,5)
	r.march(28,69)
	v.incoming=true
	v.checkpoint()
	await snapshot("defend")
	check(g.buttons.has("realm_defend") and g.buttons.has("realm_auto"),"incoming preview")
	g._command("realm_defend")
	check(g.game.phase=="deploy" and g.game.armies[0].size()==8 and g.game.reserve_queue.size()==4,"defense preview matches deployment")
	g.game=preload("res://src/campaign_model.gd").new()
	v.r=fixture()
	r=v.r
	r.rng.seed=91
	r.target=28
	v.intel=true
	g._command("realm_auto")
	var battle=v.auto_battle
	check(battle!=null and r.source==69 and r.remaining(69)==1 and g._on_map(),"attack auto charges once")
	g._command("realm_auto")
	g._command("realm_day")
	check(v.auto_battle==battle and r.day==6 and r.remaining(69)==1,"block duplicate commands")
	while v.auto_battle!=null: v.advance_auto(g)
	check(r.source<0 and g._on_map() and r.news.contains("我损"),"attack auto settles")
	if v.replenish: g._command("realm_replenish_no")
	var saved=Realm.new()
	check(v.store.restore(v.slot,saved) and saved.owner==r.owner and saved.source<0,"auto saves result")
	v.r=fixture()
	r=v.r
	set_army(r,28,5)
	r.owner[103]=0 # Outside the one-city opening rescue.
	r.army[69]=[]
	r.strength[69]=[]
	r.cells[69]=[]
	r.march(28,69)
	v.incoming=true
	g._command("realm_auto")
	check(v.auto_battle!=null and g._on_map(),"pure guard auto defense")
	while v.auto_battle!=null: v.advance_auto(g)
	check(r.source<0 and not v.incoming and not v.replenish and r.news.contains("敌损"),"defense auto settles")
	check(r.owner[69]!=0 or r.army[69].is_empty(),"local defense never becomes mobile")
	g.queue_free()
	await process_frame
	print("Defense failures ",failures)
	quit(failures)
