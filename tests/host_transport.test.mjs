import assert from "node:assert/strict";
import {readFileSync} from "node:fs";
import {test} from "node:test";
import {runInNewContext} from "node:vm";

const source = readFileSync(new URL("../tools/web/host_transport.js", import.meta.url), "utf8");
const roomType = "lzqj-1234567890";
const cfg = {type:roomType, name:"会战 1234", maxPlayerCount:2, matchParams:{score:"0", level:"1"},
    customProperties:JSON.stringify({host:"指挥官1234", map:1, quick:true})};
const roomInfo = {id:"r", ownerId:"host", players:[{id:"host"}, {id:"guest"}], type:roomType + "-q"};
const envelope = op => ({roomType, seed:42, op});

async function player(id, early) {
    const s = {seat:null, seed:42, matching:true};
    const p = {s, id, timers:new Set(), states:[], packets:[], messages:[], frames:[], inputs:[],
        joins:0, stops:0, leaves:0, connects:0};
    const api = {
        registerListener(listener) { p.listener = listener; },
        unregisterListener() { p.listener = null; },
        connect({success}) {
            p.connects++;
            success({playerId:p.id});
        },
        matchRoom({data, success}) {
            p.matchCfg = data.roomCfg;
            if (early) p.listener.onCustomMessageReceived(early);
            success({roomInfo});
        },
        joinRoom({data, success, fail}) {
            assert.equal(data.roomId, p.expectedRoomId ?? roomInfo.id);
            p.joins++;
            (p.joinData ||= []).push(data);
            if (p.joinHook) return p.joinHook({data, success, fail});
            success({roomInfo:p.rejoined || roomInfo});
        },
        createRoom({data, success}) {
            success({roomInfo:p.created || {...roomInfo, ownerId:p.id, type:data.roomCfg.type}});
        },
        getRoomList({data, success}) {
            p.listRequest = data;
            success(p.roomList || {rooms:[]});
        },
        sendCustomMessage({data, success}) {
            assert.ok(!s.syncing);
            assert.ok(Buffer.byteLength(data.msg) <= 2048);
            p.messages.push({playerId:id, message:data.msg});
            success({});
        },
        sendFrameInput({data, success}) {
            assert.ok(s.syncing);
            assert.ok(Buffer.byteLength(data) <= 512);
            p.inputs.push({playerId:id, data});
            success({});
        },
        stopFrameSync({success}) { p.stops++; success({}); },
        leaveRoom({success}) { p.leaves++; success({}); },
        disconnect() { p.disconnected = true; }
    };
    const LzqjHost = {
        getOnlineBattleManager:() => api,
        login({success}) { success({code:"never-send-this"}); },
        setStorageSync(key, text) { p.saved = text; },
        getStorageSync() { return p.saved; },
        setClipboardData({data, success}) { p.copied = data; success({}); }
    };
    const env = p.env = {
        window:{LzqjHost}, TextEncoder, AbortController, URL, current:s, roomType,
        setTimeout(fn, ms) {
            const timer = {fn, ms};
            p.timers.add(timer);
            return timer;
        },
        clearTimeout(timer) { p.timers.delete(timer); },
        fail(session, reason) { s.failed = String(reason); p.link.close(); },
        status(session, kind) { p.states.push(kind); },
        receive(session, msg) { p.packets.push(msg); },
        sync(session, type, raw, side) {
            if (type === "frame") {
                assert.equal(raw.id, p.frames.length + 1);
                p.frames.push(Array.from(raw.inputs, i => [side(i.playerId), JSON.parse(i.data)]));
            } else s.syncing = type === "started";
        }
    };
    p.fire = async ms => {
        const timer = [...p.timers].find(t => t.ms === ms);
        assert.ok(timer, "timer " + ms);
        p.timers.delete(timer);
        await timer.fn();
    };
    p.link = runInNewContext(source + "\nhostTransport(current)", env);
    await p.link.connect();
    s.seat = (await p.link.match(cfg)).seat;
    return p;
}

async function pair() {
    const [host, guest] = await Promise.all([player("host"), player("guest")]);
    host.listener.onCustomMessageReceived({playerId:"guest", message:envelope("hello")});
    guest.listener.onCustomMessageReceived({playerId:"host", message:envelope("begin")});
    for (const p of [host, guest]) {
        assert.equal(p.packets.length, 1);
        p.s.paired = true;
        p.s.started = true;
        p.packets.length = 0;
    }
    return [host, guest];
}

test("quick match uses the dedicated SDK queue and owner seat, cancellation leaves the room", async () => {
    for (const id of ["host","guest"]) {
        const p = await player(id);
        assert.equal(p.matchCfg.type, roomType + "-q");
        assert.equal(p.matchCfg.name, undefined);
        assert.equal(p.matchCfg.customProperties, cfg.customProperties);
        assert.equal(p.s.seat, id === "host" ? 0 : 1);
        p.link.close();
        p.link.close();
        assert.equal(p.leaves, 1);
        assert.equal(p.listener, null);
        assert.equal(p.timers.size, 0);
    }
});

test("room lists normalize native bridge containers to documented RoomInfo values", async () => {
    const p = await player("host");
    const nativeRoom = {...roomInfo, type:roomType,
        players:{host:{id:"host"}},
        customProperties:{host:"指挥官1234", map:1, quick:true}};
    p.roomList = JSON.stringify({rooms:JSON.stringify([JSON.stringify(nativeRoom)])});
    const rooms = await p.link.list(roomType);
    assert.equal(p.listRequest.roomType, roomType);
    assert.equal(p.listRequest.offset, 0);
    assert.equal(p.listRequest.limit, 100);
    assert.equal(rooms.length, 1);
    assert.equal(rooms[0].players.length, 1);
    assert.equal(rooms[0].players[0].id, "host");
    assert.deepEqual(JSON.parse(rooms[0].customProperties), nativeRoom.customProperties);
    p.roomList = {rooms:[roomInfo]};
    assert.equal((await p.link.list(roomType))[0].players.length, 2);
    await p.link.list(null);
    assert.equal("roomType" in p.listRequest, false);
});

test("joinRoom keeps string IDs and retries without playerCfg only on explicit parse rejection", async () => {
    const p = await player("guest");
    const target = "00123456789012345678";
    p.expectedRoomId = target;
    p.joinHook = ({data, success, fail}) => {
        if (data.playerCfg) return fail({errno:101, errMsg:"failed to parse request"});
        success({roomInfo:{...roomInfo, id:target, ownerId:"host"}});
    };
    const entered = await p.link.enter(target);
    assert.equal(entered.id, target);
    assert.equal(p.joins, 2);
    assert.equal(p.joinData[0].playerCfg.customStatus, 0);
    assert.equal(p.joinData[0].playerCfg.customProperties, "{}");
    assert.equal("playerCfg" in p.joinData[1], false);

    const q = await player("guest");
    q.joinHook = ({fail}) => fail(Object.assign(Error("请求超时"), {errno:500}));
    await assert.rejects(q.link.enter(roomInfo.id), /请求超时/);
    assert.equal(q.joins, 1);

    const r = await player("guest");
    r.joinHook = ({fail}) => fail({errno:101, errMsg:"failed to parse request"});
    await assert.rejects(r.link.enter(roomInfo.id), /平台 无法解析加入请求 101/);
    assert.equal(r.joins, 2);
    assert.equal(r.s.failed, undefined);
});

test("enter validates room ID, owner identity and created room type", async () => {
    const missing = await player("guest");
    missing.joinHook = ({success}) => success({roomInfo:null});
    await assert.rejects(missing.link.enter(roomInfo.id), /未收到房间 ID/);

    const wrongRoom = await player("guest");
    wrongRoom.joinHook = ({success}) => success({roomInfo:{...roomInfo, id:"other-room"}});
    await assert.rejects(wrongRoom.link.enter(roomInfo.id), /房主身份异常/);

    const selfOwned = await player("host");
    await assert.rejects(selfOwned.link.enter(roomInfo.id), /房主身份异常/);

    const badCreate = await player("host");
    badCreate.created = {...roomInfo, ownerId:"host", type:"wrong-type"};
    await assert.rejects(badCreate.link.enter(null, cfg), /不一致/);
    assert.equal(badCreate.s.failed, undefined);
});

test("only an early hello from the selected room is handed to the lobby", async () => {
    for (const id of ["r","another-room"]) {
        const early = {roomId:id, playerId:"guest", msg:JSON.stringify(envelope("hello"))};
        const p = await player("host", early);
        assert.equal(p.packets.length, id === roomInfo.id ? 1 : 0);
    }
});

test("room reconnect replays only missing packets in order and flushes both offline outboxes", async () => {
    const [a, b] = await pair();
    const send = (p, op) => p.link.send(JSON.stringify({...envelope("packet"), data:{op}}));
    const deliver = (from, to) => from.messages.splice(0).forEach(m => to.listener.onCustomMessageReceived(m));
    await send(a, "lock");
    deliver(a, b);
    await send(a, "plan");
    const delayed = a.messages.pop();
    b.listener.onDisconnected();
    a.listener.onPlayerOffline({playerId:b.id});
    await send(b, "lock");
    assert.equal(b.messages.length, 0);
    await b.fire(500);
    assert.equal(b.joins, 1);
    deliver(b, a);
    deliver(a, b);
    deliver(b, a);
    b.listener.onCustomMessageReceived(delayed);
    b.listener.onCustomMessageReceived({...delayed, playerId:"stranger"});
    assert.deepEqual(a.packets.map(m => m.data.op), ["lock"]);
    assert.deepEqual(b.packets.map(m => m.data.op), ["lock","plan"]);
    for (const p of [a,b]) {
        assert.deepEqual(p.states, ["reconnecting","resumed"]);
        assert.equal(p.timers.size, 0);
    }
});

test("rejoining cannot switch account, room owner or opponent, and waiting is bounded", async () => {
    const [a, b] = await pair();
    a.id = "new-account";
    b.rejoined = {...roomInfo, ownerId:"visitor"};
    for (const p of [a,b]) {
        p.listener.onDisconnected();
        await p.fire(500);
        assert.match(p.s.failed, /身份|房间/);
        assert.equal(p.listener, null);
    }
    const [c] = await pair();
    c.listener.onPlayerOffline({playerId:"guest"});
    await c.fire(45000);
    assert.match(c.s.failed, /超时/);
});

test("SDK frame echoes tolerate 200 ms delay, packet loss, duplication and a three-second outage", async () => {
    const [a,b] = await pair();
    const peers = [a,b];
    const start = {frameSyncId:33, roomInfo};
    for (const p of peers) p.listener.onFrameSyncStarted(start);
    const pipeline = [];
    let id = 0;
    function run(count, drop) {
        for (let n = 0; n < count; ++n) {
            pipeline.push([...a.inputs.splice(0), ...b.inputs.splice(0)]);
            const inputs = pipeline.length >= 6 ? pipeline.shift() : [];
            const frame = JSON.stringify({id:++id, inputs});
            for (const p of peers) {
                if (drop?.(p, id)) continue;
                p.listener.onFrameReceived(frame);
                p.listener.onFrameReceived(frame);
            }
        }
    }
    a.link.input('["go",1]');
    run(100);
    const order = ["order",1,1,1234,234,333,false,-1];
    b.link.input(JSON.stringify(order));
    run(200, (p, tick) => p === a && tick >= 102 && tick < 109);
    assert.ok(a.frames.length > 280);
    run(30);
    assert.equal(a.frames.filter(f => f.length).length, 2);
    assert.deepEqual(a.frames.flat().at(-1), [1, order]);
    const before = a.frames.length;
    b.listener.onDisconnected();
    a.listener.onPlayerOffline({playerId:"guest"});
    b.link.input('["ready",1]');
    run(90, p => p === b);
    assert.ok(a.frames.length - before < 32);
    assert.equal(a.states.at(-1), "reconnecting", "a buffered batch cannot prove peer reconnect");
    await b.fire(500);
    b.listener.onFrameSyncStarted(start);
    assert.equal(b.joins, 0, "no room calls during sync");
    run(120);
    for (const p of peers) {
        assert.ok(!p.s.failed);
        assert.ok(p.frames.length > before + 90);
        assert.equal(p.states.at(-1), "resumed");
        assert.deepEqual(p.frames.flat().at(-1), [1, ["ready",1]]);
    }
    const common = Math.min(a.frames.length, b.frames.length);
    assert.deepEqual(a.frames.slice(0,common), b.frames.slice(0,common));
    a.link.stop();
    run(60);
    assert.equal(a.stops, 1);
    for (const p of peers) {
        p.listener.onFrameSyncStopped(start);
        assert.equal(p.timers.size, 0);
    }
});

test("a full command budget plus checkpoint and signed-off digest fit in repeated frame inputs", async () => {
    const [a] = await pair();
    a.listener.onFrameSyncStarted({frameSyncId:1, roomInfo});
    const commands = [
        ...Array.from({length:4}, (_, i) => ["order",1,999996 + i,10010,-99999,-99999,false,10010]),
        ["check",1,1440,4294967295], ["done",1,1440,"a".repeat(64)]
    ];
    commands.forEach(cmd => a.link.input(JSON.stringify(cmd)));
    for (let id = 1; id <= 60; ++id) a.listener.onFrameReceived({id, inputs:[]});
    assert.equal(a.inputs.length, 15);
    assert.deepEqual(JSON.parse(a.inputs.at(-1).data)[4][0], commands);
    assert.equal(a.frames.length, 0, "no advance from one player alone");
    await a.fire(4000);
    await a.fire(45000);
    assert.match(a.s.failed, /超时/);
});

test("delayed batches catch up without accumulating lag and player commands flush immediately", async () => {
    const [a,b] = await pair();
    const peers = [a,b];
    const start = {frameSyncId:34, roomInfo};
    for (const p of peers) p.listener.onFrameSyncStarted(start);
    const pipeline = [];
    let id = 0;
    function run(count, drop = false) {
        for (let n = 0; n < count; ++n) {
            const outgoing = [...a.inputs.splice(0), ...b.inputs.splice(0)];
            if (!drop) pipeline.push(outgoing);
            const inputs = pipeline.length >= 6 ? pipeline.shift() : [];
            const frame = JSON.stringify({id:++id, inputs});
            for (const p of peers) p.listener.onFrameReceived(frame);
        }
    }
    run(80);
    const paced = id - a.frames.length;
    assert.ok(paced >= 0 && paced <= 8, "small steady-state jitter buffer");
    const order = ["order",1,1,1234,234,333,false,-1];
    a.link.input(JSON.stringify(order));
    await Promise.resolve();
    assert.ok(a.inputs.some(hasOrder), "command sends without waiting for the next period");
    run(20, true);
    const stalled = id - a.frames.length;
    assert.ok(stalled > paced, "fixture delays a required batch");
    run(100);
    const recovered = id - a.frames.length;
    assert.ok(recovered < stalled && recovered <= paced + 8,
        `delivery recovers without exhausting its jitter buffer: raw=${id}, delivered=${a.frames.length}, paced=${paced}`);
    run(40);
    assert.ok(id - a.frames.length <= recovered + 1, "steady delivery does not accumulate more lag");
    const common = Math.min(a.frames.length, b.frames.length);
    assert.deepEqual(a.frames.slice(0,common), b.frames.slice(0,common));
    assert.ok(a.frames.flat().some(item => item[0] === 0 && item[1][0] === "order"));
});

test("SDK replay from a different frame session stops the match", async () => {
    const [a] = await pair();
    a.listener.onFrameSyncStarted({frameSyncId:9, roomInfo});
    a.listener.onFrameSyncStarted({frameSyncId:10, roomInfo});
    assert.match(a.s.failed, /场次/);
});

test("report separates a confirmed HTTPS response from local evidence and excludes login data", async () => {
    const [a] = await pair();
    const report = {reason:"stalling", seed:42, round:2, summary:"short result"};
    await assert.rejects(a.link.report({...report, reason:"unknown"}));
    await assert.rejects(a.link.report({...report, seed:99}));
    const requests = [];
    a.env.fetch = async (url, opts) => {
        requests.push(opts);
        return {ok:true, json:async () => ({ok:requests.length > 1})};
    };
    a.env.window.LzqjReportURL = "http://example.invalid/test";
    assert.match(await a.link.report(report), /尚未提交/);
    assert.equal(requests.length, 0);
    assert.equal(JSON.parse(a.saved)[0].opponentId, "guest");
    assert.equal(JSON.parse(a.copied).reporterId, "host");
    a.env.window.LzqjReportURL = "https://example.invalid/test";
    assert.match(await a.link.report(report), /尚未提交/);
    assert.equal(JSON.parse(a.saved).length, 1);
    assert.match(await a.link.report(report), /已提交/);
    assert.equal(requests[1].credentials, "omit");
    assert.ok(!requests[1].body.includes("never-send-this"));
});

// One callback per SDK frame. Preserve the time slot of a lost transmission
// so that the next successful echo still has exactly the requested delay.
async function echoClock(delay) {
    const peers = await pair();
    for (const p of peers) p.listener.onFrameSyncStarted({frameSyncId:35, roomInfo});
    const queue = new Map();
    let id = 0;
    function tick(skip = false, lag = delay) {
        for (const [seat, p] of peers.entries()) {
            for (const packet of p.inputs.splice(0)) {
                const frames = typeof lag === "function" ? lag(seat, packet, id) : lag;
                if (!frames) continue; // Lost uplink: neither seat sees this copy.
                const due = id + frames;
                if (!queue.has(due)) queue.set(due, []);
                queue.get(due).push(packet);
            }
        }
        const inputs = queue.get(id + 1) ?? [];
        const frame = JSON.stringify({id:++id, inputs});
        queue.delete(id);
        for (const p of peers) {
            if (skip === true || skip === p) continue;
            const before = p.frames.length;
            p.listener.onFrameReceived(frame);
            assert.equal(p.s.failed, undefined);
            assert.ok(p.frames.length - before <= 2, "catch-up stays bounded");
        }
        return frame;
    }
    return {peers, tick};
}

test("rapid orders and periodic checkpoints keep bounded delivery latency on both seats", async () => {
    const {peers, tick} = await echoClock(3);
    const expected = [[], []];
    const sent = [[], []];
    const waits = [[], []];
    for (let id = 1; id <= 1200; id++) {
        const before = peers.map(p => p.frames.length);
        tick();
        for (const [seat, p] of peers.entries()) {
            for (const inputs of p.frames.slice(before[seat])) {
                for (const [side, cmd] of inputs) {
                    if (cmd[0] === "order") waits[seat].push(id - sent[side][cmd[2] - 1]);
                }
            }
            function submit(cmd) {
                expected[seat].push(cmd);
                p.link.input(JSON.stringify(cmd));
            }
            for (let n = before[seat] + 1; id < 1140 && n <= p.frames.length; n++) {
                if (n % 60 === 0) submit(["check",1,n / 2,123456789]);
            }
            // Three separate input tasks, often spanning a batch boundary.
            if (id >= 60 && id < 1140 && (id + seat) % 61 < 3) {
                const seq = sent[seat].push(id);
                submit(["order",1,seq,seat,234,333,false,-1]);
            }
        }
        await Promise.resolve();
    }
    assert.deepEqual(peers[0].frames, peers[1].frames);
    for (const [seat, commands] of expected.entries()) {
        const actual = peers[0].frames.flat().filter(([side]) => side === seat).map(([, cmd]) => cmd);
        assert.deepEqual(actual, commands);
    }
    for (const times of waits) {
        assert.ok(times.length > 90);
        const p95 = times.sort((a, b) => a - b)[Math.ceil(times.length * 0.95) - 1];
        assert.ok(p95 <= 15, `orders queued for ${p95} frames at P95 with 100 ms echoes`);
    }
});

test("a lost early order is repeated on the regular cadence and applied exactly once", async () => {
    const {peers:[a, b], tick} = await echoClock(3);
    for (let i = 0; i < 80; i++) tick();
    const order = ["order",1,1,1234,234,333,false,-1];
    a.link.input(JSON.stringify(order));
    await Promise.resolve();
    assert.ok(a.inputs.splice(0).some(hasOrder), "drop the first host transmission");
    let repeated = false;
    for (let i = 0; i < 4; i++) {
        tick();
        if (a.inputs.some(hasOrder)) repeated = true;
    }
    assert.ok(repeated, "retry within one period even when the next batch was sent early");
    for (let i = 0; i < 80; i++) tick();
    assert.deepEqual(a.frames.flat(), [[0, order]]);
    assert.deepEqual(a.frames, b.frames);
});

test("steady 300 ms echoes settle into smooth delivery without alternating stalls and catch-up", async () => {
    const {peers:[a, b], tick} = await echoClock(9);
    for (let i = 0; i < 120; i++) tick();
    for (let i = 0; i < 360; i++) {
        const before = a.frames.length;
        tick();
        assert.equal(a.frames.length - before, 1, "one frame per steady callback");
    }
    assert.ok(480 - a.frames.length <= 15, "no more than half a second of buffering");
    assert.deepEqual(a.frames, b.frames);
});

test("large orders, checkpoint and done span multiple sends without losing or duplicating inputs", async () => {
    const {peers:[a, b], tick} = await echoClock(6);
    for (let i = 0; i < 80; i++) tick();
    const orders = Array.from({length:10}, (_, i) =>
        ["order",1,999990 + i,10010,-99999,-99999,false,10010]);
    const previous = orders.slice(0, 3);
    const burst = [
        ...orders.slice(3),
        ["check",1,1440,4294967295], ["done",1,1440,"b".repeat(64)]
    ];
    assert.ok(Buffer.byteLength(JSON.stringify([previous, burst])) > 512);
    for (const cmd of previous) a.link.input(JSON.stringify(cmd));
    await Promise.resolve();
    assert.ok(a.inputs.splice(0).length, "drop the first packet so earlier commands need retransmission");
    tick();
    for (const cmd of burst) a.link.input(JSON.stringify(cmd));
    await Promise.resolve();
    for (let i = 0; i < 120; i++) {
        for (const {data} of a.inputs) {
            assert.ok(Buffer.byteLength(data) <= 512);
            wireWindow({data});
        }
        tick();
    }
    assert.deepEqual(a.frames.flat(), [...previous, ...burst].map(cmd => [0, cmd]));
    assert.deepEqual(a.frames, b.frames);
});

test("repeated SDK callback gaps do not permanently shift the send clock", async () => {
    const {peers:[a, b], tick} = await echoClock(3);
    for (let i = 0; i < 80; i++) tick();
    // Drop five consecutive callbacks per second, including at least one send slot.
    for (let i = 0; i < 600; i++) tick(i % 30 < 5);
    for (let i = 0; i < 180; i++) tick();
    const lag = 860 - a.frames.length;
    assert.ok(lag <= 15, `still ${lag} frames behind after six seconds of stable echoes`);
    assert.deepEqual(a.frames, b.frames);
});

test("late echoes trigger temporary protection and a stable link returns to normal traffic", async () => {
    const {peers:[a, b], tick} = await echoClock(3);
    for (let i = 0; i < 120; ++i) tick(false, 11);
    let weakSends = 0, stableSends = 0;
    for (let i = 0; i < 120; ++i) {
        const before = a.frames.length;
        tick(false, 11);
        weakSends += a.inputs.length;
        assert.equal(a.frames.length - before, 1);
    }
    assert.ok(weakSends > 30 && weakSends <= 60);
    // Fast new packets overtake the final slow copies. No input may be lost
    // or delivered twice, even if the original is the last one to arrive.
    const cmd = ["order",1,1,1234,234,333,false,-1];
    a.link.input(JSON.stringify(cmd));
    await Promise.resolve();
    tick(false, 11);
    for (let i = 0; i < 1800; ++i) {
        tick();
        if (i >= 1680) stableSends += a.inputs.length;
    }
    assert.equal(stableSends, 30, "only one packet per period on a stable link");
    assert.ok(2041 - a.frames.length <= 5, "no permanent latency penalty");
    assert.deepEqual(a.frames.flat(), [[0, cmd]]);
    assert.deepEqual(a.frames, b.frames);
});

test("a late first SDK callback cannot permanently queue either seat's orders", async () => {
    for (const late of [0, 1]) {
        const {peers, tick} = await echoClock(3);
        const [a, b] = peers;
        a.link.input('["go",1]');
        await Promise.resolve();
        // 37 is deliberately longer than the send window and off the batch boundary.
        for (let i = 0; i < 37; i++) tick(peers[late]);
        for (let i = 0; i < 180; i++) tick();
        for (const p of peers) assert.deepEqual(p.frames.flat(), [[0, ["go",1]]]);
        const sent = [[], []], waits = [];
        for (let i = 0; i < 480; i++) {
            const before = peers.map(p => p.frames.length);
            tick();
            for (const [seat, p] of peers.entries()) {
                for (const [side, cmd] of p.frames.slice(before[seat]).flat()) {
                    waits.push(i - sent[side][cmd[2] - 1]);
                }
                if (i < 400 && (i + seat) % 39 === 0) {
                    const seq = sent[seat].push(i);
                    p.link.input(JSON.stringify(["order",1,seq,seat,234,333,false,-1]));
                }
            }
            await Promise.resolve();
        }
        assert.equal(waits.length, 2 * (sent[0].length + sent[1].length));
        const common = Math.min(a.frames.length, b.frames.length);
        assert.deepEqual(a.frames.slice(0, common), b.frames.slice(0, common));
        assert.ok(Math.max(...waits) <= 15, `late seat ${late}, slowest order took ${Math.max(...waits)} frames`);
    }
});

test("a stable 100 ms link recovers its low latency budget within eight seconds", async () => {
    const {peers:[a, b], tick} = await echoClock(3);
    for (let i = 0; i < 240; i++) tick(false, 11);
    for (let i = 0; i < 240; i++) tick();
    const lag = 480 - a.frames.length;
    assert.ok(lag <= 5, `still buffering ${lag} frames after eight stable seconds`);
    assert.deepEqual(a.frames, b.frames);
});

test("a brief good spell followed by delayed and replayed echoes settles back into smooth delivery", async () => {
    const {peers:[a, b], tick} = await echoClock(11);
    for (let i = 0; i < 180; i++) tick();
    const order = ["order",1,1,1234,234,333,false,-1];
    a.link.input(JSON.stringify(order));
    await Promise.resolve();
    // A fast retry overtakes the original. The guest then receives older
    // callbacks after newer ones, as well as duplicate frame notifications.
    tick();
    for (let i = 0; i < 45; i += 3) {
        const delayed = tick(b, 3);
        const latest = tick(false, 3);
        const before = b.frames.length;
        b.listener.onFrameReceived(delayed);
        b.listener.onFrameReceived(latest);
        assert.equal(b.frames.length, before);
        tick(false, 3);
    }
    for (let i = 0; i < 240; i++) {
        const before = [a.frames.length, b.frames.length];
        tick();
        if (i >= 120) assert.deepEqual([a.frames.length - before[0], b.frames.length - before[1]], [1, 1]);
    }
    for (const p of [a, b]) assert.deepEqual(p.frames.flat(), [[0, order]]);
    const common = Math.min(a.frames.length, b.frames.length);
    assert.deepEqual(a.frames.slice(0, common), b.frames.slice(0, common));
});

test("the first batch keeps its SDK start ID across reconnect, retries and malformed timing hints", async () => {
    async function firstDelivery(peerStart) {
        const [host] = await pair();
        const start = {frameSyncId:36, roomInfo};
        host.listener.onFrameSyncStarted(start);
        host.link.input('["go",1]');
        await Promise.resolve();
        host.listener.onFrameReceived({id:100, inputs:[]});
        const [lost] = host.inputs.splice(0);
        assert.equal(JSON.parse(lost.data)[5], 100);
        host.listener.onDisconnected();
        await host.fire(500);
        host.listener.onFrameSyncStarted(start);
        for (let id = 101; id <= 125; id++) {
            const inputs = host.inputs.splice(0);
            for (const item of inputs) assert.equal(JSON.parse(item.data)[5], 100);
            // The duplicate claims a newer start while batch one is still pending.
            if (id === 103 || id === 107) inputs.push({
                playerId:"guest", data:JSON.stringify([42,1,0,1,[[]],id === 103 ? peerStart : 107])
            });
            host.listener.onFrameReceived({id, inputs});
            if (host.frames.length) {
                assert.deepEqual(host.frames.flat(), [[0, ["go",1]]]);
                return id;
            }
        }
        assert.fail("timing metadata blocked the opening order");
    }
    const baseline = await firstDelivery(100);
    assert.equal(await firstDelivery(103), baseline + 3);
    for (const bad of [999, 102.5, "103"]) assert.equal(await firstDelivery(bad), baseline);
});

function hasOrder(packet) {
    return wireWindow(packet).batches.some(batch => batch.some(c => c[0] === "order"));
}

function wireWindow(packet) {
    const wire = JSON.parse(packet.data);
    const [, , receipt, first, payload] = wire;
    const ack = Array.isArray(receipt) ? receipt[0] : receipt;
    assert.ok(Buffer.byteLength(packet.data) <= 512);
    assert.ok(Number.isSafeInteger(ack) && ack >= 0 && Number.isSafeInteger(first) && first > 0);
    if (Array.isArray(receipt)) {
        assert.equal(receipt.length, 4);
        assert.ok(receipt.every(Number.isSafeInteger));
        assert.ok(receipt[1] >= 0 && receipt[1] <= 72);
        for (const mark of receipt.slice(2)) {
            const tick = ack + receipt[1] + 5 - Math.abs(mark);
            if (mark) assert.ok(tick > 0 && tick <= ack + 72);
        }
    }
    let batches = payload, shortMask = wire[6] ?? 0, offers = wire[7] ?? 0;
    if (Number.isInteger(payload)) {
        assert.ok(payload && payload <= 8 && payload >= -16 && first !== 1);
        const length = payload < -8 ? -payload - 8 : Math.abs(payload);
        batches = Array(length).fill([]);
        shortMask = payload < 0 ? (1 << length) - 1 : 0;
        offers = payload < -8 ? shortMask : 0;
        if (wire.length !== 5) {
            assert.equal(wire.length, 7);
            const index = wire[5];
            assert.ok(Number.isInteger(index) && index >= 0 && index < length);
            const data = wire[6];
            if (data.every(Number.isSafeInteger)) {
                assert.ok(data.length === 2 || data.length === 4);
                batches[index] = [data.length === 2 ? ["check",wire[1],...data] : ["order",wire[1],...data,false,-1]];
            } else if (data.length === 6 && typeof data[4] === "boolean") {
                assert.ok(data.every((v,i) => i === 4 || Number.isSafeInteger(v)));
                batches[index] = [["order",wire[1],...data]];
            } else batches[index] = data;
            offers &= ~(1 << index);
        }
    }
    assert.equal(offers & ~shortMask, 0);
    assert.ok(batches.length > 0 && batches.length <= 8 && batches.every(batch => batch.length <= 8));
    assert.ok(Number.isInteger(shortMask) && shortMask >= 0 && shortMask < (1 << batches.length));
    let last = first - 1;
    for (let i = 0; i < batches.length; i++) {
        if (offers & (1 << i)) assert.deepEqual(batches[i], []);
        const span = shortMask & (1 << i) ? 1 : 4;
        last += span;
        if (span === 4) assert.equal(last % 4, 0, "four-tick grants are aligned");
    }
    return {first, last, batches, shortMask, offers};
}

for (const delays of [[15, 15], [15, 3], [3, 15]]) {
    test(`jitter and 5% uplink loss at ${delays.join("/")} frames preserve orders and catch up`, async () => {
        const {peers, tick} = await echoClock(3);
        const sends = [0, 0], expected = [[], []];
        function network(seat, packet) {
            wireWindow(packet);
            const i = sends[seat]++;
            if (i % 20 === 0) return 0;
            return delays[seat] + [0, 2, -1, 1, -2, 0, 1][(i + 3 * seat) % 7];
        }
        for (let id = 1; id <= 900; id++) {
            tick(false, network);
            for (const [seat, p] of peers.entries()) {
                if (id < 90 || (id + seat) % 67 >= 3) continue;
                const order = ["order",1,expected[seat].length + 1,seat,234,333,false,-1];
                expected[seat].push(order);
                p.link.input(JSON.stringify(order));
            }
            await Promise.resolve();
        }
        const weakLag = 900 - Math.min(...peers.map(p => p.frames.length));
        for (let i = 0; i < 300; i++) tick();
        assert.deepEqual(peers[0].frames, peers[1].frames);
        for (const [seat, orders] of expected.entries()) {
            const received = peers[0].frames.flat().filter(([side]) => side === seat).map(([, cmd]) => cmd);
            assert.deepEqual(received, orders);
        }
        assert.ok(weakLag <= 32, `fell ${weakLag} frames behind after 30 seconds`);
        assert.ok(1200 - peers[0].frames.length <= 5, "stable link drains the backlog");
    });
}

test("an unacknowledged opening survives more than eight batches and the final ACK gates stop", async () => {
    const {peers:[a, b], tick} = await echoClock(3);
    const expected = [["go",1]];
    a.link.input(JSON.stringify(expected[0]));
    await Promise.resolve();
    let highest = 0;
    // Withhold every copy of the opening for 40 frames. Newer data must
    // never execute ahead of the missing first batch or evict its retry.
    for (let i = 0; i <= 40; i++) {
        tick(false, (seat, packet) => {
            const {first, last} = wireWindow(packet);
            if (seat === 0) highest = Math.max(highest, last);
            return seat === 0 && first === 1 ? 0 : 3;
        });
        if (i % 4 === 1) {
            const order = ["order",1,expected.length,0,234,333,false,-1];
            expected.push(order);
            a.link.input(JSON.stringify(order));
            await Promise.resolve();
        }
    }
    assert.equal(a.frames.length + b.frames.length, 0);
    for (let i = 0; i < 180; i++) tick();
    assert.deepEqual(a.frames.flat(), expected.map(cmd => [0, cmd]));
    assert.deepEqual(a.frames, b.frames);
    const done = ["done",1,120,"a".repeat(64)];
    a.link.input(JSON.stringify(done));
    await Promise.resolve();
    // Drop guest ACKs only after the frame carrying done has arrived.
    for (let i = 0; i < 24; i++) {
        tick();
        if (a.frames.flat().at(-1)?.[1][0] === "done") break;
    }
    assert.deepEqual(a.frames.flat().at(-1), [0, done]);
    a.link.stop();
    for (let i = 0; i < 10; i++) tick(false, seat => seat === 1 ? 0 : 3);
    assert.equal(a.stops, 0);
    for (let i = 0; i < 60; i++) tick();
    assert.equal(a.stops, 1);
    assert.deepEqual(a.frames.flat(), b.frames.flat());
    // Start a new round while delayed copies of the previous one are in flight.
    for (const p of [a, b]) {
        p.listener.onFrameSyncStopped({frameSyncId:35, roomInfo});
        p.frames.length = 0;
        p.listener.onFrameSyncStarted({frameSyncId:36, roomInfo});
    }
    a.link.input('["go",2]');
    await Promise.resolve();
    for (let i = 0; i < 80; i++) tick();
    assert.deepEqual(a.frames.flat(), [[0, ["go",2]]]);
    assert.deepEqual(a.frames, b.frames);
    assert.ok(highest > 32 && highest <= 40, "bounded extra headroom before the first ACK");
});

test("repairs span multiple packets after one seat misses three seconds of 500 ms echoes", async () => {
    const {peers:[a, b], tick} = await echoClock(15);
    const orders = [];
    let shortPackets = 0;
    for (let id = 1; id <= 1000; id++) {
        tick(id > 400 && id <= 490 ? b : false, (seat, packet) => {
            if (wireWindow(packet).shortMask) shortPackets++;
            return 15;
        });
        if (id >= 360 && id <= 640 && id % 24 === 0) {
            const cmd = ["order",1,orders.length + 1,0,234,333,false,-1];
            orders.push(cmd);
            a.link.input(JSON.stringify(cmd));
            await Promise.resolve();
        }
        if (id === 790) {
            for (const p of [a, b]) assert.ok(id - p.frames.length <= 18, "caught up within ten seconds");
        }
    }
    assert.ok(shortPackets > 0);
    assert.deepEqual(a.frames.flat(), orders.map(cmd => [0, cmd]));
    assert.deepEqual(a.frames, b.frames);
});

test("switching the 500 ms and 100 ms paths mid-round keeps both seats responsive", async () => {
    const {peers, tick} = await echoClock(3);
    const expected = [[], []], sent = [[], []], waits = [[], []];
    for (let id = 1; id <= 1800; id++) {
        const slowSeat = id <= 900 ? 0 : 1;
        const before = peers.map(p => p.frames.length);
        tick(false, (seat, packet) => {
            wireWindow(packet);
            return seat === slowSeat ? 15 : 3;
        });
        for (const [seat, p] of peers.entries()) {
            for (const [side, cmd] of p.frames.slice(before[seat]).flat()) {
                const start = sent[side][cmd[2] - 1];
                const lag = id - start;
                assert.ok(lag <= 40, `seat ${side} waited ${lag} frames across the switch`);
                const phase = (start - 1) % 900;
                if (phase >= 180 && phase < 860) waits[side === slowSeat ? 0 : 1].push(lag);
            }
            if (id >= 60 && id <= 1740 && (id + seat) % 41 < 2) {
                const seq = sent[seat].push(id);
                const cmd = ["order",1,seq,seat,234,333,false,-1];
                expected[seat].push(cmd);
                p.link.input(JSON.stringify(cmd));
            }
        }
        await Promise.resolve();
    }
    assert.deepEqual(peers[0].frames, peers[1].frames);
    for (const [seat, orders] of expected.entries()) {
        assert.deepEqual(peers[0].frames.flat().filter(([side]) => side === seat).map(([, cmd]) => cmd), orders);
    }
    for (const [path, times] of waits.entries()) {
        assert.ok(times.length > 100);
        const p95 = times.sort((a, b) => a - b)[Math.ceil(times.length * 0.95) - 1];
        assert.ok(p95 <= (path === 0 ? 21 : 18), `path ${path} took ${p95} frames at P95`);
    }
});

test("a slow-seat order uses both offered ticks once, even if one client misses the deciding callback", async () => {
    for (const slow of [0, 1]) for (const skipped of [null, 0, 1, "both"]) {
        const {peers, tick} = await echoClock(3);
        // Initial jitter fills the 18-tick buffer before the timed order.
        const network = (seat, packet, at) => seat === slow ? (at < 180 ? 17 : 15) : 3;
        const order = ["order",1,1,slow,234,333,false,-1];
        const check = ["check",1,30,123456];
        let packed = 0, sent = 0;
        for (let id = 1; id <= 480; id++) {
            // Sent on callback 300, grant 301 first returns on 315.
            // Suppress both opportunities, including the fallback on 317.
            const skip = id >= 315 && id <= 317 && skipped !== null ? skipped === "both" || peers[skipped] : false;
            tick(skip, network);
            if (id === 300 || id === 340) {
                peers[slow].link.input(JSON.stringify(id === 300 ? order : check));
                await Promise.resolve();
            }
            for (const packet of peers[slow].inputs) {
                const {last, batches, offers} = wireWindow(packet);
                if (Number.isInteger(JSON.parse(packet.data)[4])) packed++;
                if (batches.at(-1).some(cmd => cmd[0] === "order")) {
                    assert.ok(offers);
                    sent = last;
                }
            }
        }
        assert.ok(packed > 300);
        assert.equal(sent, 301);
        const frames = peers[0].frames;
        assert.deepEqual(frames, peers[1].frames);
        assert.deepEqual(frames.flat(), [[slow, order], [slow, check]]);
        assert.deepEqual(frames[(skipped === "both" ? 301 : 299) - 1], [[slow, order]]);
        assert.deepEqual(frames[340], [[slow, check]], "checkpoints never move");
    }
});

test("malformed compressed windows cannot create grants or unlock the first tick", async () => {
    const [a] = await pair();
    a.listener.onFrameSyncStarted({frameSyncId:35, roomInfo});
    for (let id = 1; id <= 32; id++) {
        const bad = [[0,1,-2], [0,1,0], [0,1,[[]],1,0,1], [0,1,[[]],1,1,2],
            [[0,100,0,0],1,[[]]], [[0,0,-5,0],1,[[]]], [[0,-1,0,0],1,[[]]],
            [[0,72,1,0],1,[[]]], [0,5,9], [0,5,-17], [0,5,1,1,[["ready",1]]]];
        const inputs = bad.map(tail => ({playerId:"guest", data:JSON.stringify([42,1,...tail])}));
        a.listener.onFrameReceived({id, inputs:[...a.inputs.splice(0), ...inputs]});
    }
    assert.equal(a.frames.length, 0);
    assert.equal(a.s.failed, undefined);
});

test("two early orders survive lost and reordered timing receipts without skipping the first decision", async () => {
    const {peers:[a, b], tick} = await echoClock(3);
    const expected = [1, 2].map(seq => ["order",1,seq,0,234,333,false,-1]);
    const copies = new Map();
    function network(seat, packet, at) {
        if (seat) return 3;
        const receipt = JSON.parse(packet.data)[2];
        if (Array.isArray(receipt) && receipt[2]) {
            const tick = receipt[0] + receipt[1] + 5 - Math.abs(receipt[2]);
            const n = (copies.get(tick) || 0) + 1;
            copies.set(tick, n);
            if (n === 1) return 0;
            if (n === 2) return 22;
        }
        return at < 180 ? 17 : 15;
    }
    for (let id = 1; id <= 640; id++) {
        tick([315,316,323,324].includes(id) ? b : false, network);
        if (id === 300 || id === 308) {
            a.link.input(JSON.stringify(expected[id === 300 ? 0 : 1]));
            await Promise.resolve();
        }
    }
    for (const [i, cmd] of expected.entries()) {
        const target = 299 + i * 8;
        assert.ok(copies.get(target) >= 3);
        assert.deepEqual(b.frames[target - 1], [[0, cmd]]);
    }
    assert.deepEqual(a.frames.flat(), expected.map(c => [0, c]));
    assert.deepEqual(a.frames, b.frames);
});

test("a late order falls back one tick, never crosses a checkpoint and expires at playout", async () => {
    for (const [delay, target] of [[15, 299], [16, 299], [17, 300], [18, 301]]) {
        for (const check of [false, true]) {
            const {peers, tick} = await echoClock(3);
            const order = ["order",1,12,7,-234,333,false,-1];
            const checkpoint = ["check",1,30,4294967295];
            let packed = false;
            for (let id = 1; id <= 430; id++) {
                tick(false, (seat, packet, at) => {
                    const wire = JSON.parse(packet.data);
                    if (!seat && Number.isInteger(wire[4]) && wire.length === 7 && hasOrder(packet)) {
                        assert.deepEqual(wire[6], order.slice(2,6));
                        packed = true;
                    }
                    return seat ? 3 : at < 180 ? 17 : delay;
                });
                if ((check && id === 299) || id === 300) {
                    peers[0].link.input(JSON.stringify(id === 299 ? checkpoint : order));
                    await Promise.resolve();
                    if (id === 300) assert.equal(peers[0].inputs.some(hasOrder), !check, "only borrow behind idle");
                }
            }
            const frames = peers[0].frames;
            assert.deepEqual(frames, peers[1].frames);
            assert.deepEqual(frames.flat(), check ? [[0,checkpoint],[0,order]] : [[0,order]]);
            if (check) assert.deepEqual(frames[299][0], [0,checkpoint]);
            else assert.ok(packed);
            const expected = check ? 301 : target;
            assert.deepEqual(frames[expected - 1].at(-1), [0,order]);
        }
    }
});

test("a gap over the last two-tick opportunity can recover a one-tick retry", async () => {
    for (const skip of [0, 1, "both"]) {
        const {peers, tick} = await echoClock(3);
        const cmd = ["order",1,15,0,234,333,true,7];
        for (let id = 1; id <= 430; id++) {
            tick(id === 315 || id === 316 ? skip === "both" || peers[skip] : false,
                (seat, packet, at) => seat ? 3 : at < 180 ? 17 : 15);
            if (id === 300) {
                peers[0].link.input(JSON.stringify(cmd));
                await Promise.resolve();
            }
        }
        assert.deepEqual(peers[0].frames, peers[1].frames);
        assert.deepEqual(peers[0].frames.flat(), [[0,cmd]]);
        assert.deepEqual(peers[0].frames[skip === "both" ? 299 : 298], [[0,cmd]]);
    }
});

test("three lost callbacks do not delay a known idle tick behind a trimmed checkpoint", async () => {
    const {peers:[a, b], tick} = await echoClock(3);
    const check = ["check",1,30,123456];
    for (let id = 1; id <= 450; id++) {
        // Grant 305 is known on 321. Miss the next three callbacks
        // and drop the packet due on 325, so no later grant is known.
        tick(id >= 322 && id <= 324 ? b : false, (seat, packet, at) =>
            seat ? 3 : at < 180 ? 17 : at === 309 ? 0 : 16);
        if (id === 300) {
            a.link.input(JSON.stringify(check));
            await Promise.resolve();
        }
        if (id === 321) assert.equal(b.frames.length, 303);
        if (id === 325) assert.equal(b.frames.length, 305, "both confirmed ticks can play on return");
        if (id === 327) assert.equal(b.frames.length, 309, "caught up without extending the gap");
    }
    assert.deepEqual(a.frames, b.frames);
    assert.deepEqual(a.frames[300], [[0,check]]);
});

test("unconfirmed reports use only this edition's eight most recent receipts", async () => {
    const [a] = await pair();
    const bridge = a.env.window.LzqjHost;
    const key = "lzqj.public.reports.v1";
    const rows = Array.from({length:8}, (_,i) => ({roomId:String(i), seed:i}));
    const reads = [];
    bridge.getStorageSync = k => { reads.push(k); return k === key ? JSON.stringify(rows) : null; };
    bridge.setStorageSync = (k,v) => { a.key = k; a.saved = JSON.parse(v); };
    const request = {reason:"stalling", seed:42, round:2, summary:"short result"};
    assert.match(await a.link.report(request), /存本机并复制.*尚未提交/);
    assert.deepEqual(reads, [key]);
    assert.equal(a.key, key);
    assert.equal(a.saved.length, 8);
    assert.equal(a.saved[0].roomId, "1");
    assert.deepEqual(a.saved.at(-1), JSON.parse(a.copied));
    bridge.setStorageSync = () => { throw Error("storage full"); };
    assert.match(await a.link.report(request), /仅复制凭证.*尚未提交/);
    bridge.setClipboardData = ({fail}) => fail({});
    await assert.rejects(a.link.report(request), /未确认提交/);
});
