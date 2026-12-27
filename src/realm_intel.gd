extends RefCounted

const AT=preload("res://src/ui_a_theme.gd")
const Frames=preload("res://src/unit_frames.gd")

static func blocked(r,a:int,b:int) -> String:
	if r.owner[a]!=r.player or not r.army[a]: return "请先选择我方军团"
	if r.owner[b]==r.player: return "目标已归我方"
	if not r.can_enter(a,b): return "保护期内不能跨境，第 6 日开放外战"
	var route:Array=r.route(a,b)
	if route.size()<2: return "路线不通，请经己方领地或相连渡口"
	var cost:int=r.move_cost(route[1],a)
	if r.remaining(a)<cost: return "行动点不足 · 需要 %d 点，当前 %d 点" % [cost,r.remaining(a)]
	if not r.valid(a,route[1]): return "目标已变化，请重新选择"
	return ""

static func forces(r,site:int,defender:bool) -> Dictionary:
	var troops:Array=r.army[site]
	var values:Array=r.strength[site]
	var total:=0
	var kinds:={}
	for i in troops.size():
		var k:int=troops[i]
		kinds[k]=kinds.get(k,0)+1
		total+=int(values[i]) if i<values.size() else int(r.catalog.unit(k).count)
	var local:=0
	var reserve:=0
	if defender:
		for guard in r.defense.roster(r,site):
			kinds[guard.kind]=kinds.get(guard.kind,0)+1
			total+=guard.alive
			if guard.slot<0: reserve+=1
			else: local+=1
	return {"field":troops.size(),"local":local,"reserve":reserve,"men":total,"kinds":kinds}

static func column(g,v,site:int,defender:bool,box:Rect2):
	var r=v.r
	var stats:=forces(r,site,defender)
	var x:=box.position.x
	var y:=box.position.y
	var width:=box.size.x
	var n:int=r.owner[site]
	var nation:int=r.ROSTER[r.player if r.local_actor(n) else r.homeland(n)]
	var accent:Color=g.GOLD if n==r.player else g.RED
	g.draw_rect(box,Color("162733"))
	g.draw_rect(Rect2(x,y,width,2),accent)
	v._crest(g,n,Vector2(x+26,y+32),38)
	g._text(x+46,y+25,width-54,("守方  " if defender else "攻方  ")+r.house_title(n),16,accent)
	g._text(x+46,y+49,width-54,"%d 队   ·   %d 人" % [stats.field+stats.local+stats.reserve,stats.men],16)
	var detail:="野战军 %d 队" % stats.field
	if defender:
		detail="驻军 %d  ＋  守军 %d" % [stats.field,stats.local]
		if stats.reserve>0: detail+="  ＋  援军 %d" % stats.reserve
	g._text(x,y+72,width,detail,13,g.DIM)
	if not stats.kinds:
		g._text(x,y+132,width,"无守军，可直接占领" if defender else "请选择我方军团",15,g.GOLD)
		return
	var single:bool=stats.kinds.size()<=4
	var j:=0
	for k in stats.kinds:
		var span:=(width-10)/4
		var offset:float=(4-stats.kinds.size())*span/2 if single else 0.0
		var cell:=Vector2(x+5+offset+(j%4)*span,y+79+(j/4)*51)
		var slot:int=g.pixels.unit_row(k,nation)
		var size:=60 if single else 38
		g.draw_rect(Rect2(cell,Vector2(span-2,99 if single else 49)),Color("0c1921"))
		if slot>=0:
			var sheet=g.pixels.animation(nation,false)
			g.draw_texture_rect_region(sheet,Rect2(cell+Vector2((span-size)/2-1,3 if single else -1),Vector2(size,size)),Rect2(Frames.IDLE*64,slot*64,64,64))
		if single: g._text(cell.x,cell.y+69,span-2,r.catalog.unit(k).name,11)
		g._text(cell.x,cell.y+(89 if single else 45),span-2,"%s  ×%d"%[["Ⅰ","Ⅱ","Ⅲ"][int(r.catalog.unit(k).tier)-1],stats.kinds[k]],12,g.GOLD)
		j+=1

static func draw(g,v):
	var r=v.r
	var busy:bool=v.auto_battle!=null
	var incoming:bool=v.incoming or (busy and r.owner[r.dest]==r.player)
	var a:int=r.source if incoming or busy else r.selected
	var b:int=r.dest if incoming or busy else r.target
	g.buttons.clear()
	g.draw_rect(Rect2(0,0,g.w,g.h),v.SHADOW)
	var x:float=floor((g.w-590)/2)
	var y:float=floor((g.h-332)/2)
	AT.chamfer(g,Rect2(x,y,590,332),9,Color("0b151efc"),AT.CARD_BORDER,AT.BUTTON_HIGHLIGHT)
	g._text(x+12,y+30,566,("敌军来袭  ·  " if incoming else "战前军情  ·  ")+r.report_site(b),20,g.GOLD)
	column(g,v,a,false,Rect2(x+15,y+43,273,187))
	column(g,v,b,true,Rect2(x+302,y+43,273,187))
	if busy:
		g._text(x,y+267,590,"自动结算中  ·  双方按当前阵容交战",16,g.GOLD)
		g._text(x,y+301,590,"战斗时间  %d 秒" % (v.auto_battle.tick/v.auto_battle.HZ),14,g.DIM)
		return
	if incoming:
		var hint:="防守不消耗行动点  ·  本地守军战后留城"
		if r.defense.last_stand(r,b): hint="防守不扣点  ·  援军在 5 秒后补位，同时最多 24 队"
		g._text(x,y+256,590,hint,14,g.DIM)
		v._a_button(g,"realm_auto",Rect2(x+64,y+272,216,46),"自动结算",false,true,16)
		v._a_button(g,"realm_defend",Rect2(x+310,y+272,216,46),"布阵迎敌",true,true,16)
		return
	var reason:=blocked(r,a,b)
	var route:Array=r.route(a,b)
	var cost:int=r.move_cost(route[1],a) if route.size()>1 else 0
	var action:="攻击" if r.guarded(b) else "占领"
	var hint:="确认后剩余 %d / 3 点    ·    返回不消耗行动点"%[r.remaining(a)-cost]
	if route.size()>2:
		action="行军"
		hint="先到%s  ·  共 %d 段，接敌前再次确认"%[r.report_site(route[1]),route.size()-1]
	g._text(x+10,y+256,570,reason if reason else hint,14,g.RED if reason else g.DIM)
	var recruit:bool=r.owner[b]==16 and b==r.guard and r.owner[a]==r.player
	var can_auto:bool=r.guarded(b) and b in r.paths[a] and r.owner[b]!=18
	var compact:bool=recruit and can_auto
	v._a_button(g,"realm_cancel",Rect2(x+18,y+271,128 if compact else 170,46),"返回地图",false,true,15)
	if recruit:
		var price:int=r.Opening.price(r)
		v._a_button(g,"realm_enlist",Rect2(x+(159 if compact else 209),y+271,128 if compact else 170,46),"招抚 %d 金"%price,false,r.money[r.player]>=price and r.remaining(a)>=1 and b in r.paths[a],14)
	if can_auto:
		v._a_button(g,"realm_auto",Rect2(x+(300 if compact else 209),y+271,128 if compact else 170,46),"自动结算 · %d 点"%cost if cost>0 else "自动结算",false,reason.is_empty(),14)
	v._a_button(g,"realm_move",Rect2(x+(441 if compact else 399),y+271,131 if compact else 173,46),action+" · %d 点"%cost if cost>0 else action,true,reason.is_empty(),15)
