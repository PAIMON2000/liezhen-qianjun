// Embedded in the Godot Web shell. LAN transport is supplied only by lan.cjs.
window.LzqjLink = (() => {
    const roomType = "lzqj-@@RULESET@@";
    const buildId = "@@BUILD@@";
    const releaseVersion = "@@VERSION@@";
    let current, queue = [], refreshTimer = null, listSeq = 0;
    const panel = document.querySelector("#lzqj");
    const $ = selector => panel.querySelector(selector);
    const maps = ["空地","林堡","绯樱山道","橡泉密林","照川山河","霜鸦峡湾","日轮遗迹","紫曜海岸","苍狼原野","莲华秘境","林堡·竞技"];
    const CUSTOM_MAP_MIN = 1000, CUSTOM_MAP_MAX = 9999;
    function isCustomMapCode(m) { return Number.isInteger(m) && m >= CUSTOM_MAP_MIN && m <= CUSTOM_MAP_MAX; }
    function customLibraryEntries() {
        try {
            const raw = window.LzqjCustomMaps ? window.LzqjCustomMaps.load() : "";
            const data = JSON.parse(raw || "{}");
            if (!data || !Array.isArray(data.maps)) return [];
            return data.maps.filter(e => e && isCustomMapCode(Number(e.slot)) && Array.isArray(e.woods) && Array.isArray(e.walls));
        } catch { return []; }
    }
    function compactSpecFromEntry(e) {
        if (!e) return null;
        const toRect = w => Array.isArray(w) && w.length === 4 ? w.map(v => Math.round(Number(v) || 0)) : [0,0,0,0];
        const spec = {
            n: clean(e.name || "自建地图", 14) || "自建地图",
            b: Math.max(1, Math.min(9, Math.round(Number(e.style) || 1))),
            w: e.woods.slice(0, 32).map(toRect),
            r: e.walls.slice(0, 32).map(toRect).filter(w => w[2] >= 16 && w[3] >= 16),
            k: [], l: []
        };
        for (let i = 0; i < spec.r.length; i++) {
            spec.k.push(Math.max(0, Math.min(5, Math.round(Number((e.houses || [])[i]) || 0))));
            spec.l.push(Math.max(0, Math.min(23, Math.round(Number((e.lots || [])[i]) || 0))));
        }
        return sanitizeMapSpec(spec);
    }
    function validWireRect(v) {
        if (!Array.isArray(v) || v.length !== 4) return false;
        for (const x of v) if (typeof x !== "number" || !Number.isFinite(x) || Math.abs(x) > 3000) return false;
        return v[2] >= 16 && v[2] <= 500 && v[3] >= 16 && v[3] <= 500;
    }
    function sanitizeMapSpec(raw) {
        if (!raw || typeof raw !== "object" || Array.isArray(raw)) return null;
        if (typeof raw.n !== "string" || !Array.isArray(raw.w) || !Array.isArray(raw.r)) return null;
        if (raw.w.length > 32 || raw.r.length < 1 || raw.r.length > 32) return null;
        if (!raw.w.every(validWireRect) || !raw.r.every(validWireRect)) return null;
        const b = Math.round(Number(raw.b));
        if (!Number.isInteger(b) || b < 1 || b > 9) return null;
        const k = [], l = [];
        for (let i = 0; i < raw.r.length; i++) {
            const kv = Array.isArray(raw.k) ? Number(raw.k[i]) : 0;
            const lv = Array.isArray(raw.l) ? Number(raw.l[i]) : 0;
            k.push(Number.isFinite(kv) ? Math.max(0, Math.min(5, Math.round(kv))) : 0);
            l.push(Number.isFinite(lv) ? Math.max(0, Math.min(23, Math.round(lv))) : 0);
        }
        const name = clean(raw.n, 14) || "自建地图";
        const w = raw.w.map(v => v.map(x => Math.round(x)));
        const r = raw.r.map(v => v.map(x => Math.round(x)));
        return {n:name, b, w, r, k, l};
    }
    function mapLabel(m, specOrName) {
        if (maps[m]) return maps[m];
        if (isCustomMapCode(m)) {
            const nm = typeof specOrName === "string" ? specOrName : (specOrName && typeof specOrName.n === "string" ? specOrName.n : "");
            return clean(nm, 14) || "自建地图";
        }
        return "未知地图";
    }
    const factions = /*@@FACTIONS@@*/[];
    const live = s => s===current && !s.failed && !s.paired;
    const versionLabel = () => releaseVersion+" · 联机版 "+roomType.slice(5)+" · 包 "+buildId;
    function stopRefresh() {
        clearTimeout(refreshTimer);
        refreshTimer = null;
    }
    function scheduleRefresh(s) {
        stopRefresh();
        if (s.mode !== "remote") return;
        refreshTimer = setTimeout(() => {
            refreshTimer = null;
            if (!live(s) || $("#hall").hidden) return;
            if (document.hidden) return scheduleRefresh(s);
            list(s, true);
        }, 3000);
    }
    function view(id, title, notice="") {
        if (id !== "hall") stopRefresh();
        for (const el of panel.querySelectorAll("section,form")) el.hidden = el.id!==id;
        if (title) $("#lobby-title").textContent = title;
        // A single fixed row holds either the current hint or a validation error.
        if (id === "hall") $("#hint").textContent = "大厅仅显示公开房间";
        else if (id === "create") $("#hint").textContent = roomHint(current.private);
        else $("#hint").textContent = "";
        $("#notice").textContent = notice;
        $("#notice").scrollTop = 0;
        $("#lzqj-exit").textContent = id==="waiting" ? "解散房间" : "返回";
        if (title) $("#" + id).scrollTop = 0;
    }
    function roomHint(hidden) {
        return hidden ? "仅凭 8 位代号加入，可修改代号" : "所有玩家都可在大厅查看并加入";
    }
    // Replace a prefilled value in one press, keeping leading zeroes in invite codes.
    for (const input of panel.querySelectorAll("#create input")) {
        input.onfocus = () => { if (!input.readOnly) input.select(); };
    }
    panel.addEventListener("input", () => { $("#notice").textContent = ""; });
    function show(text) {
        view("progress");
        $("#progress").textContent = text;
    }
    function close() {
        const s = current;
        current = null;
        queue = [];
        stopRefresh();
        keepScreen.set(false);
        panel.close();
        if (s) {
            clearTimeout(s.timer);
            s.transport?.close();
        }
        // A WebView can reject focus while dismissing its software keyboard.
        try { document.querySelector("#canvas").focus({preventScroll:true}); } catch {}
    }
    function cancel() {
        if (!$("#faction-picker").hidden) return closePicker(current);
        close();
        queue.push({type:"close"});
    }
    panel.querySelector("#lzqj-exit").onclick = cancel;
    panel.oncancel = e => { e.preventDefault(); cancel(); };
    function fail(s, err) {
        if (current !== s || s.failed) return;
        s.failed = true;
        clearTimeout(s.timer);
        const reason = String(err?.errMsg || err?.message || err || "连接中断");
        if (s.started) queue.push({type:"error",reason:reason.slice(0,32)});
        else show(reason + "，请返回后重试");
        s.transport?.close();
    }
    function status(s, kind, text) {
        if (s !== current || s.failed) return;
        if (kind === "ended") {
            if (!s.started) return fail(s, text);
            s.ended = true;
            queue.push({type:"error", reason:text});
            return;
        }
        if (s.ended) return;
        if (s.started) queue.push({type:kind, reason:text});
        else {
            s.interrupted = kind === "resumed" ? "" : text;
            $("#notice").textContent = s.interrupted;
            if (s.room && !$("#ready-room").hidden) drawRoom(s);
            if (s.awaitingEntry || s.room?.pending) waitForPeer(s);
        }
    }
    async function verify(round, digest) {
        const s = current;
        if (!s?.started || s.failed || s.ended) return;
        let error = "";
        try {
            const ok = await s.transport.verify({round, digest, seed:s.seed});
            if (ok !== true) error = "房间战果校验失败";
        } catch (e) { error = e.message || "房间战果校验失败"; }
        if (current === s && !s.ended && !s.failed) queue.push({type:"verification", round, digest, error});
    }
    async function report(reason, round, summary) {
        const s = current;
        if (!s?.started || s.reporting) return;
        s.reporting = true;
        try {
            if (s.mode === "lan" && window.LzqjLANReports !== true)
                throw Error("房主未开启举报接收，尚未提交");
            const result = await s.transport.report({reason, seed:s.seed, round, summary});
            const manual = typeof result === "string" && result.includes("尚未提交");
            if (result !== true && typeof result !== "string") throw Error("未收到举报确认，请重试");
            if (current === s) queue.push({type:"reported", ok:!manual, manual,
                text:typeof result === "string" ? result : "举报已保存至房主设备"});
        } catch (e) {
            if (current === s) queue.push({type:"reported", ok:false, text:e.message || "提交失败，请重试"});
        } finally { s.reporting = false; }
    }
    function sync(s, kind, raw, sideOf=Number) {
        if (s!==current || s.failed || !s.started) return;
        if (kind==='started') {
            if (s.syncing) return;
            s.syncing=true;
            queue.push({type:'started'});
        } else if (kind==='stopped') {
            s.syncing=false;
            queue.push({type:'stopped'});
        } else if (s.syncing && kind==='frame') {
            if (queue.length>=900) return fail(s,'积压帧过多，请重新建房');
            let frame;
            try { frame=typeof raw==='string'?JSON.parse(raw):raw; }
            catch {return fail(s,'无法解析同步帧');}
            if (!Number.isSafeInteger(frame?.id)) return fail(s,'没有有效帧号');
            const inputs=[];
            for (const item of frame.inputs || []) {
                const side=sideOf(String(item.playerId));
                if (side!==0 && side!==1) continue;
                try { inputs.push([side,JSON.parse(item.data)]); } catch { /* ignore malformed command */ }
            }
            queue.push({type:'frame',id:frame.id,inputs});
        }
    }
    function runSync(method,data) {
        const s=current;
        if (!s || s.failed || s.ended) return;
        Promise.resolve().then(()=>s.transport[method](data)).catch(e=>fail(s,e));
    }
    /*@@HOSTTRANSPORT@@*/
    /*@@READYROOM@@*/
    /*@@KEEPSCREEN@@*/
    const keepScreen = createKeepScreen();
    function crest(icon, id, away = false) {
        const index = factions[id].crest;
        const row = Math.floor(index / 4) + (away ? 4 : 0);
        icon.style.backgroundPosition = (index % 4 * 100 / 3) + "% " + (row * 100 / 7) + "%";
    }
    function drawRoom(s) {
        const r = s.room;
        const mine = r.ready[s.seat];
        const busy = r.pending || !!s.interrupted;
        for (const [seat, key] of ["host", "guest"].entries()) {
            const box = $("#" + key + "-seat");
            const id = r.factions[seat];
            box.classList.toggle("mine", seat === s.seat);
            box.querySelector("b").textContent = (seat ? "客方" : "房主") + (seat === s.seat ? " · 我方" : "");
            box.querySelector("strong").textContent = factions[id].name;
            box.querySelector(".bonus").textContent = factions[id].bonus;
            crest(box.querySelector(".crest"), id, seat === 1 && r.factions[0] === r.factions[1]);
            const vote = box.querySelector(".vote");
            vote.classList.toggle("ready", r.ready[seat]);
            vote.textContent = r.ready[seat] ? "已准备" : "未准备";
        }
        $("#change-faction").disabled = $("#room-ready").disabled = busy;
        $("#room-ready").textContent = mine ? "取消准备" : "确认准备";
        $("#room-ready").classList.toggle("main", !mine);
        $("#room-start").hidden = s.seat === 1;
        $("#room-start").disabled = busy || !r.bothReady || s.seat !== 0;
        let hint = "核对双方阵营后点「确认准备」，双方准备后由房主开始";
        if (r.lineup && !mine) hint = "阵营已更换，请重新确认双方阵营";
        if (mine) hint = "已准备，等待对方确认阵营";
        if (r.bothReady) hint = s.seat ? "双方已准备，等待房主开始对战" : "双方已准备，点「开始对战」选择初始军团";
        if (r.pending) hint = "正在确认双方阵营…";
        $("#hint").textContent = hint;
    }
    function showRoom(s) {
        view("ready-room", "会战房间", s.interrupted);
        $("#lzqj-exit").textContent = s.seat ? "离开房间" : "解散房间";
        $("header small").textContent = mapLabel(s.map, s.mapSpec) + (s.quick ? "　·　快速 7 回合　·　5 生命" : "　·　经典 12 回合　·　10 生命");
        drawRoom(s);
    }
    function closePicker(s) {
        if (s.room) return showRoom(s);
        view("waiting", s.code ? "代号房间" : "多人大厅");
        $("#waiting-change").textContent = "更换阵营 · " + factions[s.faction].name;
        $("header small").textContent = s.mode === "remote" ? versionLabel() : "本地联机";
    }
    function openPicker() {
        const s = current;
        if (!s || s.failed || s.started || s.interrupted || s.room?.pending) return;
        // Don't let the host start while the guest is choosing.
        if (s.room?.ready[s.seat]) s.room.toggle();
        const id = s.room ? s.room.factions[s.seat] : s.faction;
        view("faction-picker", "选择我方阵营");
        $("header small").textContent = "当前 · " + factions[id].name;
        $("#hint").textContent = "更换阵营后，双方需要重新准备";
        for (const button of $("#faction-picker").children)
            button.setAttribute("aria-pressed", Number(button.dataset.faction) === id);
    }
    for (const [id, faction] of Object.entries(factions).sort((a,b) => a[1].crest - b[1].crest)) {
        const button = document.createElement("button");
        button.dataset.faction = id;
        const icon = document.createElement("i");
        icon.className = "crest";
        crest(icon, id);
        button.append(icon, faction.name);
        button.onclick = () => {
            const s = current;
            if (!s || s.failed || s.interrupted || $("#faction-picker").hidden) return;
            if (s.room) s.room.choose(Number(id));
            else s.faction = Number(id);
            closePicker(s);
        };
        $("#faction-picker").append(button);
    }
    $("#change-faction").onclick = $("#waiting-change").onclick = openPicker;
    $("#room-ready").onclick = () => {
        current.room.toggle();
        drawRoom(current);
    };
    $("#room-start").onclick = () => {
        const s = current;
        s.room.start();
        if (s.room.pending) waitForPeer(s);
        drawRoom(s);
    };
    function waitForPeer(s) {
        clearTimeout(s.timer);
        if (!s.interrupted) s.timer = setTimeout(() => fail(s, "对方未响应"), 15000);
    }
    function enterRoom(s, other) {
        clearTimeout(s.timer);
        s.paired = true;
        const pair = s.seat ? [other, s.faction] : [s.faction, other];
        const packet = data => send(s, {roomType, op:"packet", seed:s.seed, data});
        s.room = new ReadyRoom(s.seat, pair, factions.length, packet);
        // begin is unnumbered on platform. Wait for the guest's first ordered
        // packet before the host can send changes that might overtake begin.
        if (s.seat === 0) {
            s.awaitingEntry = true;
            show("正在同步双方阵营…");
            waitForPeer(s);
        } else {
            packet({op:"entered"});
            showRoom(s);
        }
    }
    function roomPacket(s, data) {
        if (s.awaitingEntry) {
            if (data?.op !== "entered") return;
            s.awaitingEntry = false;
            clearTimeout(s.timer);
            showRoom(s);
            return;
        }
        s.room.receive(data);
        if (!s.room.started) {
            if (data?.op === "confirm" && !s.room.pending) clearTimeout(s.timer);
            if (!$("#ready-room").hidden) drawRoom(s);
            return;
        }
        clearTimeout(s.timer);
        s.started = true;
        const [host, guest] = s.room.factions;
        const startEvent = {type:"start", seat:s.seat, seed:s.seed, map:s.map, quick:s.quick, relay:s.mode === "lan", host, guest};
        if (s.mapSpec) startEvent.mapSpec = s.mapSpec;
        queue.push(startEvent);
        if (s.interrupted) queue.push({type:"reconnecting", reason:s.interrupted});
        panel.close();
        document.querySelector("#canvas").focus();
    }
    function send(s, obj) {
        if (!s || current !== s || s.failed || s.ended) return;
        const msg = JSON.stringify(obj);
        if (new TextEncoder().encode(msg).length > 2048) return fail(s,"消息过长");
        Promise.resolve().then(()=>s.transport.send(msg)).catch(e=>fail(s,e));
    }
    function receive(s, raw) {
        if (current !== s || s.failed || s.ended) return;
        let m;
        try { m = typeof raw === "string" ? JSON.parse(raw) : raw; } catch { return; }
        if (m?.roomType !== roomType) return;
        // A welcome message may arrive before matchRoom resolves on the owner.
        if (s.seat === null) {
            if (s.matching && m.op === "hello") s.hello = m;
            return;
        }
        if (!s.paired) {
            if (m.op !== (s.seat ? "begin" : "hello") || !Number.isInteger(m.faction) || !factions[m.faction]) return;
            if (!s.seat) {
                if (s.code !== m.code) {
                    if (s.transport.rejectGuest) s.transport.rejectGuest();
                    else fail(s,"代号校验失败");
                    return;
                }
                s.seed = crypto.getRandomValues(new Uint32Array(1))[0] & 0x7fffffff;
                const beginMsg = {roomType, op:"begin", faction:s.faction, seed:s.seed, map:s.map, quick:s.quick};
                if (s.mapSpec && isCustomMapCode(s.map)) beginMsg.mapSpec = s.mapSpec;
                send(s, beginMsg);
            } else {
                if (!Number.isInteger(m.seed) || m.seed<0 || m.seed>2147483647) return;
                if (m.map!==s.map || m.quick!==s.quick) return fail(s,"地图或规则不一致，请重新加入");
                if (isCustomMapCode(m.map)) {
                    const spec = sanitizeMapSpec(m.mapSpec);
                    if (!spec) return fail(s,"自建地图数据无效，请让房主重新创建房间");
                    s.mapSpec = spec;
                } else {
                    s.mapSpec = null;
                }
                s.seed = m.seed;
            }
            enterRoom(s, m.faction);
        } else if (m.op==="packet" && m.seed===s.seed) {
            if (!s.started) return roomPacket(s, m.data);
            if (queue.length>=900) return fail(s,"联机消息异常");
            queue.push({type:"message",data:m.data});
        }
    }
    function privateType(s,code) {
        const request={value:roomType+"/"+code};
        s.tag(request);
        if (!request.tag) throw Error("无法生成房间代号");
        return roomType+"-i"+request.tag;
    }
    function clean(str,n) {
        return typeof str==="string" ? str.replace(/[\u0000-\u001f\u202a-\u202e\u2066-\u2069]/g,"").trim().slice(0,n) : "";
    }
    async function rooms(s,type,allVersions=false) {
        const result=[];
        const rejected={shape:0,properties:0,label:0};
        const listed=await s.transport.list(allVersions ? null : type);
        for (const r of listed) {
            const compatible=allVersions ? r?.type===type : r?.type===undefined || r?.type===type;
            const other=allVersions && type===roomType && /^lzqj-[0-9a-f]{10}$/.test(r?.type) && r.type!==type;
            const occupancy=Array.isArray(r?.players) ? r.players.length : r?.playerCount;
            if (!r?.id || (!compatible && !other)
                || (occupancy!==undefined && (!Number.isInteger(occupancy) || occupancy<0 || occupancy>2))) {
                rejected.shape++;
                continue;
            }
            let info;
            try { info=JSON.parse(r.customProperties); } catch { rejected.properties++; continue; }
            if (!Number.isInteger(info?.map) || (!maps[info.map] && !isCustomMapCode(info.map))) { rejected.properties++; continue; }
            if (s.mode==="remote") {
                if (typeof info.host!=="string" || !/^指挥官\d{4}$/.test(info.host)
                    || r.name!==(type.includes("-i") ? "代号房间" : "会战 "+info.host.slice(-4))) {
                    rejected.label++;
                    continue;
                }
            }
            result.push({id:String(r.id),name:clean(r.name,12),host:clean(info.host,8),
                map:info.map,mapName:isCustomMapCode(info.map) ? clean(info.mapName,14) : "",quick:info.quick===true,count:[1,2].includes(occupancy) ? occupancy : null,
                compatible,version:r.type?.split("-i")[0].slice(5) || type.slice(5),build:clean(info.build,10)});
        }
        s.roomScan={received:listed.length,visible:result.length,rejected};
        return result.sort((a,b)=>Number(b.compatible)-Number(a.compatible) || (a.count??0)-(b.count??0));
    }
    function createView(s) {
        view("create","创建房间");
        function visibility(hidden) {
            s.private=hidden;
            $("#public").setAttribute("aria-pressed",!hidden);
            $("#private").setAttribute("aria-pressed",hidden);
            $("#name-field").hidden=hidden;
            $("#invite-field").hidden=!hidden;
            $("#hint").textContent = roomHint(hidden);
            $("#notice").textContent="";
        }
        const choices = document.querySelectorAll("#lzqj .map button");
        const customSelect = $("#custom-map-select");
        if (customSelect) {
            customSelect.innerHTML = "";
            const baseOpt = document.createElement("option");
            baseOpt.value = "";
            baseOpt.textContent = "官方地图（选下方）";
            customSelect.append(baseOpt);
            for (const entry of customLibraryEntries()) {
                const opt = document.createElement("option");
                opt.value = String(entry.slot);
                opt.textContent = "自建 · " + mapLabel(Number(entry.slot), String(entry.name || "自建地图"));
                customSelect.append(opt);
            }
            customSelect.value = "";
            customSelect.onchange = () => {
                const slot = Number(customSelect.value);
                if (!slot) return;
                const entry = customLibraryEntries().find(e => Number(e.slot) === slot);
                const spec = compactSpecFromEntry(entry);
                if (!entry || !spec) {
                    customSelect.value = "";
                    $("#notice").textContent = "这张自建地图数据不完整，请先在游戏内重新保存";
                    return;
                }
                s.map = Number(entry.slot);
                s.mapSpec = spec;
                choices.forEach(b => b.setAttribute("aria-pressed", "false"));
                $("#notice").textContent = "已选用自建地图「" + spec.n + "」";
            };
        }
        function terrain(map) {
            s.map=map;
            s.mapSpec=null;
            if (customSelect) customSelect.value = "";
            choices.forEach((button,i)=>button.setAttribute("aria-pressed",map===i));
        }
        function format(quick) {
            s.quick=quick;
            $("#classic-match").setAttribute("aria-pressed",!quick);
            $("#short-match").setAttribute("aria-pressed",quick);
        }
        $("#classic-match").onclick=()=>format(false);
        $("#short-match").onclick=()=>format(true);
        format(false);
        visibility(false);
        terrain(1);
        const digits=String(crypto.getRandomValues(new Uint32Array(1))[0]%100000000).padStart(8,"0");
        const remote=s.mode==="remote";
        // Keep public labels independent of the private invite code.
        const suffix=String(crypto.getRandomValues(new Uint32Array(1))[0]%10000).padStart(4,"0");
        s.host="指挥官"+suffix;
        s.name="会战 "+suffix;
        $("#alias").readOnly=$("#room-name").readOnly=remote;
        $("#alias").value=s.host;
        $("#room-name").value=s.name;
        $("#invite").value=digits;
        $("#public").onclick=()=>visibility(false);
        $("#private").onclick=()=>visibility(true);
        choices.forEach((button,i)=>button.onclick=()=>terrain(i));
    }
    function codeView() {
        $("#digits").value="";
        view("code","代号加入");
    }
    async function enter(s,origin,target) {
        if (!live(s) || $("#"+origin).hidden) return;
        const create=origin==="create";
        const code=origin==="code" ? $("#digits").value.trim() :
            create && s.private ? $("#invite").value.trim() : "";
        const retry=message=>view(origin,null,message);
        if ((origin==="code" || create && s.private) && !/^\d{8}$/.test(code))
            return retry("请输入 8 位数字代号");
        const name=code ? "代号房间" : s.mode==="remote" ? s.name : clean($("#room-name").value,12);
        const host=s.mode==="remote" ? s.host : clean($("#alias").value,8);
        if (create && (!host || !name)) return retry("请填写房间名称和房主称呼");
        if (target?.compatible===false) return retry("双方版本不同，无法加入；请更新到同一资源包");
        show(create?"正在创建房间…":"正在加入房间…");
        try {
            const type=code ? privateType(s,code) : roomType;
            if (code) {
                const matches=await rooms(s,type);
                if (!live(s)) return;
                if (create && matches.length) return retry("此代号已被占用，请换一个");
                if (!create) {
                    if (!matches.length) return retry("未找到房间，请核对代号和游戏版本");
                    if (matches.length>1) return retry("代号重复，请让房主更换代号");
                    target=matches[0];
                    if (target.count===2) return retry("该房间已满");
                }
            }
            s.seat=create ? 0 : 1;
            s.code=code;
            if (!create) { s.map=target.map; s.quick=target.quick; s.mapSpec=null; }
            const props = {host,map:s.map,quick:s.quick,build:buildId};
            if (s.mapSpec && isCustomMapCode(s.map)) props.mapName = s.mapSpec.n;
            const cfg={type,name,maxPlayerCount:2,customProperties:JSON.stringify(props),
                matchParams:{level:"1",score:"0"}};
            await s.transport.enter(target?.id,create ? cfg : undefined);
            if (!live(s)) return;
            if (!create) {
                show("正在同步双方阵营…");
                s.timer=setTimeout(()=>fail(s,"房主未响应"),15000);
                send(s,{roomType,op:"hello",faction:s.faction,code});
                return;
            }
            $("#waiting-change").hidden = false;
            closePicker(s);
            $("#waiting b").textContent=code?"房间代号":name;
            $("#waiting strong").hidden=!code;
            $("#waiting strong").textContent=code;
            $("#waiting p").textContent="房主 "+host+"　·　"+mapLabel(s.map, s.mapSpec)+(s.quick?"　·　快速 7 回合":"　·　经典 12 回合")+"　·　1/2";
            $("#waiting small").textContent=code?"等待好友选择「代号加入」并输入上方代号":"已在多人大厅公开，等待对手加入…";
        } catch(e) {
            if (!live(s)) return;
            s.seat=null;
            if (e?.message==="请求超时") return fail(s,e);
            retry(e?.errMsg || e?.message || "房间不可用，请刷新后重试");
        }
    }
    async function matchOpponent(s) {
        s.matching = true;
        s.map = 10;
        s.quick = true;
        s.code = "";
        const number = String(crypto.getRandomValues(new Uint32Array(1))[0] % 10000).padStart(4, "0");
        const host = "指挥官" + number;
        view("waiting", "快速匹配");
        $("#lzqj-exit").textContent = "取消匹配";
        $("#waiting b").textContent = "正在寻找对手…";
        $("#waiting strong").hidden = true;
        $("#waiting p").textContent = "林堡·竞技　·　快速 7 回合";
        $("#waiting-change").hidden = true;
        $("#waiting small").textContent = "匹配后可更换阵营，双方准备后由房主开始";
        const result = await s.transport.match({type:roomType, name:"会战 " + number, maxPlayerCount:2,
            customProperties:JSON.stringify({host, map:s.map, quick:s.quick, build:buildId}), matchParams:{level:"1", score:"0"}});
        if (!live(s)) return;
        s.seat = result.seat;
        if (s.seat === 0) {
            if (s.hello) receive(s, s.hello);
        } else {
            $("#waiting b").textContent = "找到对手，正在同步阵营…";
            s.timer = setTimeout(() => fail(s, "房主未响应"), 15000);
            send(s, {roomType, op:"hello", faction:s.faction, code:""});
        }
    }
    async function list(s, quiet = false) {
        const ticket = ++listSeq;
        stopRefresh();
        if (!quiet) {
            view("progress","多人大厅");
            show("正在查找房间…");
        }
        const table=$("#list");
        if (!quiet) table.replaceChildren();
        $("#quick").disabled=true;
        try {
            const all=await rooms(s,roomType,s.showOther);
            if (!live(s) || ticket !== listSeq) return;
            if (!quiet) view("hall","多人大厅");
            $("#same-version").hidden=s.mode!=="remote";
            $("#same-version").setAttribute("aria-pressed",!s.showOther);
            if (s.mode==="remote") $("header small").textContent=versionLabel();
            if (quiet) table.replaceChildren();
            if (!all.length) {
                const scan=s.roomScan;
                const p=document.createElement("p");
                p.textContent=scan?.received ? "服务返回 "+scan.received+" 个房间，全部不可见" :
                    "暂无公开房间，可以创建房间或用代号加入";
                table.append(p);
                if (scan?.received && !quiet) {
                    const r=scan.rejected;
                    $("#notice").textContent="未显示  字段 "+r.shape+" · 配置 "+r.properties+" · 房名 "+r.label;
                }
            }
            for (const r of all) {
                const row=document.createElement("div");
                row.className="row";
                row.title="联机版 "+r.version+" · 包 "+(r.build||"未知");
                for (const text of [(r.compatible?"":"[其他版本] ")+(r.quick?"[快速] ":"[经典] ")+r.name,
                    r.host,mapLabel(r.map, r.mapName),r.count===null?"?/2":r.count+"/2"]) {
                    const cell=document.createElement("span");
                    cell.textContent=text;
                    row.append(cell);
                }
                const join=document.createElement("button");
                join.disabled=r.compatible && r.count===2;
                join.className=join.disabled?"":"main";
                join.textContent=!r.compatible?"版本不同":join.disabled?"对战中":"加入";
                join.onclick=()=>r.compatible ? enter(s,"hall",r) :
                    $("#notice").textContent="双方版本不同，无法加入；请更新到同一资源包（房主包 "+(r.build||"未知")+"）";
                row.append(join);
                table.append(row);
            }
            const compatible=all.filter(r=>r.compatible);
            $("#quick").disabled=!compatible.length || compatible[0].count===2;
            $("#quick").onclick=()=>enter(s,"hall",compatible[0]);
        } catch(e) {
            if (live(s) && ticket === listSeq && !quiet) view("hall","多人大厅","获取列表失败，请刷新重试");
        } finally {
            if (live(s) && ticket === listSeq && !$("#hall").hidden) scheduleRefresh(s);
        }
    }
    $("#refresh").onclick=$("#to-hall").onclick=()=>list(current);
    $("#same-version").onclick=()=>{ current.showOther=!current.showOther; list(current); };
    $("#new-room").onclick=()=>createView(current);
    $("#by-code").onclick=codeView;
    for (const form of panel.querySelectorAll("form")) {
        form.onsubmit=e=>{e.preventDefault();enter(current,form.id)};
    }
    function available(mode) {
        if (mode==="lan") return typeof window.LzqjLAN==="function";
        return mode==="remote" && typeof window.LzqjHost?.getOnlineBattleManager==="function" && typeof window.LzqjHost?.login==="function";
    }
    async function open(mode, action, faction, title, tag) {
        queue = [];
        const s = current = {mode,faction,tag,seat:null};
        $("#lobby-title").textContent = {create:"创建房间",join:"多人大厅",code:"代号加入",match:"快速匹配"}[action];
        $("header small").textContent = (mode==="lan"?"本地联机":"远程联机")+"   /   "+title;
        show("正在连接…");
        panel.showModal();
        try {
            if (!available(mode)) throw Error("当前环境无法使用此联机方式");
            keepScreen.set(true);
            s.transport = mode==="lan" ? window.LzqjLAN(msg=>receive(s,msg),err=>fail(s,err),
                (kind,frame)=>sync(s,kind,frame), (kind,text)=>status(s,kind,text)) : hostTransport(s);
            await s.transport.connect();
            if (current!==s || s.failed) return;
            if (action==="match") await matchOpponent(s);
            else if (action==="create") createView(s);
            else if (action==="code") codeView();
            else await list(s);
        } catch(e) { fail(s,e); }
    }
    return {open,close,available,report,verify,lanReportsEnabled:()=>window.LzqjLANReports === true,poll:()=>queue.length?JSON.stringify(queue.shift()):"",
        beginSync:()=>runSync("start"),input:data=>runSync("input",data),finishSync:()=>runSync("stop"),
        send:data=>send(current,{roomType,op:"packet",seed:current.seed,data:JSON.parse(data)})};
})();
