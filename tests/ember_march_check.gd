extends "res://tests/campaign_touch.gd"

const ROUTE = [69,29,135,165]
const STEPS = [10,12,11]
var v
var r
var frame_index := 0
var capture := false
var sample: Rect2i

func frame(site:int,tag:String=""):
	g.queue_redraw()
	await process_frame
	await process_frame
	if capture:
		await RenderingServer.frame_post_draw
		var image = root.get_texture().get_image()
		image.convert(Image.FORMAT_RGB8)
		check(image.get_size()==Vector2i(1280,720),"viewport")
		if tag!="": image.save_png("res://.work/"+tag+".png")
		image.get_region(sample).save_png("res://.work/frames/%03d.png"%frame_index)
	frame_index+=1
	check(v.banners.has(site) and v.banners.keys().filter(func(i):return r.owner[i]==0).size()==1,"single army marker")
	if not v.banners.has(site): return
	var flag:Rect2=v.banners[site]
	check(is_equal_approx(flag.size.y,30.0),"fixed flag height")
	check(is_equal_approx(v.movement.hitboxes[site][0].get_center().x,flag.get_center().x),"pips follow flag")
	if v.movement.dest<0:
		check(is_equal_approx(flag.get_center().x,v.occupied[site].get_center().x),"docked flag centered")
	elif v.movement.progress>0.3 and v.movement.progress<0.7:
		check(flag.get_center().distance_to(v.movement.position(v,site))<50,"marching flag follows soldier")

func run():
	capture = "--shots" in OS.get_cmdline_user_args()
	g=load("res://skins/golden_plain.tscn").instantiate()
	g.sound.path="user://isolated_march.cfg"
	g.sound.muted=true
	root.add_child(g)
	g._init_memory_placeholders()
	await process_frame
	await process_frame
	for cmd in ["mode_pve","realm_pick_0","realm_begin"]:
		g._command(cmd)
		await process_frame
	v=g.world
	r=v.r
	check(v.store._path.is_empty() and r.selected==69,"isolated White Mast")
	# Exercise actual map input on a unified island, with a deterministic animation clock.
	g.set_process(false)
	for i in r.owner.size():
		if r.homes[i]==0:
			r.owner[i]=0
			if i!=69:
				r.army[i]=[]
				r.strength[i]=[]
	r.day=6
	r.Opening._finish(r)
	r._victory()
	while r.strategy_due: r.choose_strategy(0)
	r.news=""
	v.zoom=5.4
	v.focus(g,69)
	v.offset+=(v.pos(g,69)-v.pos(g,165))*.5
	var center=g.to_global((v.pos(g,69)+v.pos(g,165))*.5)
	sample=Rect2i(Vector2i(center)-Vector2i(308,232),Vector2i(616,424))
	if capture: DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://.work/frames"))
	for i in 4:
		var a=ROUTE[i]
		check(r.remaining(a)==3-i,"remaining movement")
		for j in (10 if capture else 1):
			v.movement.advance(.09)
			await frame(a,"ap%d"%(3-i) if j==0 else "")
		if i==3: break
		var b=ROUTE[i+1]
		v.tap(g,v.pos(g,b))
		check(r.target==b,"next stop selected")
		g._command("realm_move")
		check(v.movement.dest==b and v.movement.before==3-i and not v.can_navigate(),"order locked during march")
		for j in STEPS[i]:
			await frame(b,"walk" if i==0 and j==4 else "")
			v.movement.advance(v.movement.seconds/STEPS[i]+.00001)
		check(v.can_navigate() and r.selected==b,"order complete")
	v.tap(g,v.pos(g,135))
	check(v.movement.warning==165 and r.target==-1 and r.remaining(165)==0,"fourth order rejected")
	for j in (15 if capture else 1):
		await frame(165,"empty" if j==4 else "")
		v.movement.advance(.09)
	g.queue_free()
	await process_frame
	print("March failures ",failures)
	quit(failures)
