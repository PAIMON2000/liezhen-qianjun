// Embedded inside LzqjLink. The SDK only permits frame input and stop during sync.
function hostTransport(s) {
    const LzqjHost = window.LzqjHost;
    const api = LzqjHost.getOnlineBattleManager();
    const bytes = text => new TextEncoder().encode(text).length;
    const live = () => !closed && current === s && !s.failed;
    const sideOf = id => id === self ? s.seat : id === peer ? 1 - s.seat : -1;
    let self, room, peer, earlyHello, closed = false;
    let offline = false, deadline, retry, stalled;
    let frames, round = 0, startPending = false;
    const sent = [], inbox = new Map();
    let received = 0, expected = null, flushed = 0;

    function call(name, data, obj = api) {
        return new Promise((resolve, reject) => {
            const timer = setTimeout(() => reject(Error("请求超时")), 8000);
            const done = fn => value => { clearTimeout(timer); fn(value); };
            try {
                obj[name]({...(data !== undefined && {data}), success:done(resolve), fail:done(reject)});
            } catch (e) { done(reject)(e); }
        });
    }
    function invalidRequest(e) {
        const text = e?.errMsg || e?.msg || e?.message || "";
        return Number(e?.errno ?? e?.code) === 101 || /failed to parse request/i.test(text);
    }
    async function joinRoom(id) {
        // Room IDs are opaque strings. Never round a long numeric ID or drop leading zeroes.
        const roomId = typeof id === "string" ? id : Number.isSafeInteger(id) && id > 0 ? String(id) : "";
        if (!/^[!-~]{1,128}$/.test(roomId)) throw Error("房间 ID 无效，请向房主核对");
        try {
            return await call("joinRoom", {roomId, playerCfg:{customStatus:0, customProperties:"{}"}});
        } catch (error) {
            // Only an explicit request-format rejection is safe to retry. The first
            // join may already have succeeded if its response merely timed out.
            if (!live() || !invalidRequest(error)) throw error;
        }
        try {
            return await call("joinRoom", {roomId});
        } catch (error) {
            if (!invalidRequest(error)) throw error;
            const code = Number(error?.errno ?? error?.code);
            const detail = Number.isInteger(code) ? " " + code : "";
            throw Error("平台 无法解析加入请求" + detail + "，请换另一方建房");
        }
    }
    function wait(text) {
        if (!live() || deadline) return;
        if (frames) frames.resumeAt = frames.next;
        status(s, "reconnecting", text);
        deadline = setTimeout(() => fail(s, "重连超时，本局已停止"), 45000);
    }
    function resume() {
        if (!deadline || offline || !live()) return;
        clearTimeout(deadline);
        deadline = null;
        status(s, "resumed", "已恢复对局");
        if (!frames) flush(flushed);
        if (startPending) {
            startPending = false;
            call("startFrameSync").catch(e => fail(s, e));
        }
    }
    function watchFrames() {
        clearTimeout(stalled);
        stalled = setTimeout(() => wait("等待同步恢复"), 4000);
    }
    function broadcast(msg) {
        return call("sendCustomMessage", {type:0, msg});
    }
    function flush(from) {
        for (const packet of sent.slice(from)) broadcast(packet).catch(onError);
        flushed = sent.length;
    }
    function probe(op) {
        return broadcast(JSON.stringify({roomType, op, seed:s.seed, sent:sent.length, received}));
    }
    function disconnected() {
        if (!live() || offline) return;
        if (!s.paired || !room || !peer) return fail(s, "连接已断开");
        offline = true;
        wait("正在重新连接");
        let delay = 500;
        async function reconnect() {
            if (!live()) return;
            try {
                const connected = await call("connect");
                if (!live()) return;
                if (String(connected.playerId) !== self) return fail(s, "重连身份不一致");
                if (frames) {
                    // Never join another room or supply an opponent's missing input.
                    // A retained session resumes only via its authenticated frame stream.
                    offline = false;
                    return;
                }
                const r = connected.roomInfo || (await joinRoom(room)).roomInfo;
                if (!live()) return;
                if (String(r?.id) !== room || String(r.ownerId) !== (s.seat ? peer : self)
                    || !r.players?.some(player => String(player.id) === peer))
                    return fail(s, "重连房间或对手已变更");
                offline = false;
                await probe("resume");
            } catch {
                if (!live()) return;
                offline = true;
                retry = setTimeout(reconnect, delay);
                delay = Math.min(delay * 2, 4000);
            }
        }
        retry = setTimeout(reconnect, delay);
    }
    function onError(e) {
        if ([5,108,109].includes(Number(e?.errno ?? e?.code)) || offline) disconnected();
        else fail(s, e?.errMsg || e?.msg || e?.message || "联机服务异常");
    }
    function ended(e) {
        if (e?.roomId && String(e.roomId) !== room) return;
        if (!s.paired && s.seat === 0 && String(e?.playerId) !== self) { peer = null; return; }
        fail(s, "对方已离开房间");
    }
    // Keep the order of room messages across a reconnect, including the peer's
    // last lock, deployment and result. A repeated sequence is never delivered twice.
    function onMessage(e) {
        const from = String(e.playerId ?? e.fromPlayerId ?? "");
        if (!live() || !from || from === self || (peer && from !== peer)) return;
        if (room && e.roomId && String(e.roomId) !== room) return;
        let m = e.msg ?? e.message;
        try { if (typeof m === "string") m = JSON.parse(m); } catch { return; }
        if (m?.roomType !== roomType) return;
        // matchRoom can notify the guest before the owner's request returns.
        if (!room) {
            if (s.matching && m.op === "hello") earlyHello = e;
            return;
        }
        if (!s.paired) {
            if (m.op !== (s.seat ? "begin" : "hello")) return;
            peer = from;
            return receive(s, m);
        }
        if (m.seed !== s.seed || frames || offline) return;
        if (m.op === "resume" || m.op === "resumed") {
            if (!Number.isInteger(m.received) || m.received < Math.max(0, sent.length - 8)
                || m.received > sent.length || !Number.isInteger(m.sent)
                || m.sent < received || m.sent > received + 8)
                return fail(s, "无法恢复房间消息");
            flush(m.received);
            if (m.op === "resume") probe("resumed").catch(onError);
            expected = m.sent;
        } else if (m.op === "packet") {
            if (!Number.isInteger(m.seq) || m.seq <= received) return;
            if (m.seq > received + 8) return fail(s, "房间消息序号异常");
            inbox.set(m.seq, m);
            while (inbox.has(received + 1)) {
                receive(s, inbox.get(++received));
                inbox.delete(received);
            }
            if (inbox.size && !deadline) {
                wait("正在补齐房间消息");
                probe("resume").catch(onError);
            }
        }
        if (expected !== null && received >= expected) {
            expected = null;
            resume();
        }
    }

    // A grant contains inputs for its first tick and seals the following
    // idle ticks. Use single-tick grants only during sustained extreme lag.
    const PERIOD = 4, WINDOW = 8, CATCH_UP = 2, BATCH_SIZE = 8;
    const MIN_BUFFER = 4, MAX_BUFFER = 14, LATE = 10, DEEP_BUFFER = 18;
    const STABLE_BATCHES = 15, FAST_STEP_BATCHES = 4, PROTECT_BATCHES = 180;
    // Retain enough ticks for playout plus the returning ACK. During a gap
    // either seat may need two ticks per callback until the clocks catch up.
    const RETAIN = 10 * PERIOD, RECOVERY_RETAIN = 2 * DEEP_BUFFER * CATCH_UP;
    const FAST_ECHO = 6, DEFER_TICKS = 2 * PERIOD, DEFER_BATCHES = 8;
    const STALLED_ACK = 6, REPAIR_INTERVAL = 3;
    // Slow seats can lend at most two positions to the next pure order.
    // Both players use the SDK broadcast clock, never local arrival time.
    const ADVANCE = 2, SINGLE_LEAD = PERIOD + 1;
    const cutoffAt = (f, tick) => f.origin + tick - 1 + DEEP_BUFFER;
    const wide = f => f.delivered < f.wideUntil;
    const singleTick = f => wide(f) && !f.defer;
    const ceiling = f => wide(f) ? DEEP_BUFFER : MAX_BUFFER;
    function started(event) {
        if (!live() || !s.started) return;
        if (event?.roomInfo && (String(event.roomInfo.id) !== room
            || String(event.roomInfo.ownerId) !== (s.seat ? peer : self)))
            return fail(s, "同步房间不一致");
        if (frames) {
            if (event?.frameSyncId !== frames.session) fail(s, "同步场次已变更");
            return;
        }
        round++;
        frames = {session:event?.frameSyncId, raw:-1, localStart:null, origin:null, period:0, id:0, delivered:0, ack:0,
            buffer:8, relaxAt:STABLE_BATCHES, fastAfter:STABLE_BATCHES, protectUntil:0, recovering:false,
            high:[0,0], ownLag:MAX_BUFFER, deferUntil:0, defer:0, wideUntil:0, draining:false,
            fastPeerUntil:0, barrier:[0,0], gaps:[], through:[0,0],
            seen:[new Map(), new Map()], remote:[new Map(), new Map()],
            out:[], next:1, repair:0, lastAck:null, pending:[new Map(), new Map()], commands:[], flushPending:false, stopAt:null};
        watchFrames();
        sync(s, "started");
    }
    function holdBuffer(f) {
        // Require two seconds of headroom before removing one frame. After a
        // late echo allow a whole retry period of headroom for eight seconds.
        f.relaxAt = f.delivered + (f.buffer > LATE ? 4 : 1) * STABLE_BATCHES;
    }
    function observeEcho(f, at, side) {
        const lag = f.raw - f.origin - (at - 1);
        // Exclude any deliberate wait before transmission from the estimate.
        if (side === s.seat) {
            const grant = f.out.find(g => g.at === at);
            if (grant) f.ownLag += (f.raw - grant.sent - f.ownLag) / 8;
        }
        // When the link is slower than the normal buffer, matching the
        // playout target may remain impossible without extra headroom.
        if (f.recovering && (lag > DEEP_BUFFER || f.raw - f.origin - f.id > DEEP_BUFFER + CATCH_UP)) {
            f.high[side] = 0;
            return;
        }
        f.high[side] = lag >= MAX_BUFFER ? f.high[side] + 1 : 0;
        if (f.high[side] >= 3) {
            f.wideUntil = f.delivered + PROTECT_BATCHES;
            if (side !== s.seat) f.deferUntil = f.delivered + DEFER_BATCHES;
            f.recovering = false;
        }
        if (f.recovering) return;
        const n = Math.ceil(at / PERIOD);
        // A single late seat cancels fast recovery. Wait for another two
        // seconds of delivered batches that fit inside the minimum buffer.
        if (lag >= MIN_BUFFER) {
            f.fastAfter = Math.max(f.fastAfter, n + STABLE_BATCHES);
            f.draining = false;
        }
        if (lag < f.buffer - (f.buffer > LATE ? PERIOD : 1)) return;
        if (lag >= LATE) f.protectUntil = f.delivered + PROTECT_BATCHES;
        f.buffer = Math.min(ceiling(f), Math.max(f.buffer, lag + 1));
        holdBuffer(f);
    }
    function ingest(f, item) {
        const side = sideOf(String(item.playerId));
        if (side < 0 || typeof item.data !== "string" || item.data.length > 512) return;
        let packet;
        try { packet = JSON.parse(item.data); } catch { return; }
        if (!Array.isArray(packet) || packet[0] !== s.seed || packet[1] !== round) return;
        const [, , receipt, first, payload] = packet;
        const ack = Array.isArray(receipt) ? receipt[0] : receipt;
        if (!Number.isSafeInteger(first) || first < 1 || !Number.isSafeInteger(ack) || ack < 0) return;
        // Report distances from the end of the observation window. Zero
        // is reserved for no witness, including at the latest possible tick.
        let until = ack;
        if (Array.isArray(receipt)) {
            if (receipt.length !== 4 || !receipt.every(Number.isSafeInteger)
                || receipt[1] < 0 || receipt[1] > RECOVERY_RETAIN) return;
            until += receipt[1];
            if (!Number.isSafeInteger(until + SINGLE_LEAD)) return;
            for (const distance of receipt.slice(2)) {
                const tick = until + SINGLE_LEAD - Math.abs(distance);
                if (distance && (tick < 1 || tick > ack + RECOVERY_RETAIN)) return;
            }
        }
        const peerStart = packet[5];
        let batches = payload, short = packet[6] ?? 0, offers = packet[7] ?? 0;
        if (Number.isInteger(payload)) {
            // A uniform window is just a count, optionally followed by the
            // index and contents of its only nonempty grant. Never pack tick 1.
            if (first === 1 || payload < -2 * WINDOW || payload > WINDOW || !payload
                || (packet.length !== 5 && packet.length !== 7)) return;
            const count = (Math.abs(payload) - 1) % WINDOW + 1;
            short = payload < 0 ? (1 << count) - 1 : 0;
            offers = payload < -WINDOW ? short : 0;
            batches = Array(count).fill([]);
            if (packet.length === 7) {
                const index = packet[5];
                if (!Number.isInteger(index) || index < 0 || index >= count) return;
                const data = packet[6];
                if (Array.isArray(data) && data.length === 4 && data.every(Number.isSafeInteger))
                    batches[index] = [["order", round, ...data, false, -1]];
                else if (Array.isArray(data) && data.length === 6 && typeof data[4] === "boolean"
                    && data.every((v,i) => i === 4 || Number.isSafeInteger(v)))
                    batches[index] = [["order", round, ...data]];
                else if (Array.isArray(data) && data.length === 2 && data.every(Number.isSafeInteger))
                    batches[index] = [["check", round, ...data]];
                else batches[index] = data;
                offers &= ~(1 << index);
            }
        }
        if (!Array.isArray(batches) || !batches.length || batches.length > WINDOW
            || ![short, offers].every(n => Number.isInteger(n) && n >= 0 && n < (1 << batches.length))
            || (offers & ~short)) return;
        const pending = f.pending[side];
        let at = first;
        for (let i = 0; i < batches.length; ++i) {
            const span = short & (1 << i) ? 1 : PERIOD;
            const end = at + span - 1;
            if (span === PERIOD && end % PERIOD) return;
            if (end > f.id + RECOVERY_RETAIN) break;
            const commands = batches[i];
            if (!Array.isArray(commands) || commands.length > BATCH_SIZE || !commands.every(Array.isArray)) return;
            const offer = !!(offers & (1 << i));
            if (offer && commands.length) return;
            const order = span === 1 && commands.length > 0 && commands.every(c => c[0] === "order");
            // A single authenticated broadcast must contain all the
            // offered predecessors and the pure order. A two-tick move
            // needs a later echo so a missing callback cannot leave two
            // unknown grants in the longer timing window.
            if (order) {
                for (let d = 1; d <= ADVANCE && i >= d && (offers & (1 << (i - d))); d++) {
                    const target = at - d;
                    const lead = cutoffAt(f, target) - f.raw;
                    if (target > f.id && lead >= 1 && lead <= (d === 1 ? SINGLE_LEAD : ADVANCE) && !f.seen[side].has(target))
                        f.seen[side].set(target, lead >= ADVANCE);
                }
            }
            if (at > f.id && !pending.has(at)) {
                if (at === 1 && side !== s.seat && Number.isSafeInteger(peerStart)
                    && peerStart >= 0 && peerStart <= f.raw) {
                    f.origin = Math.max(f.localStart, peerStart);
                }
                observeEcho(f, at, side);
                if (side !== s.seat && span === PERIOD && wide(f) && f.raw - f.origin - at + 1 < MAX_BUFFER)
                    f.fastPeerUntil = f.raw + 4 * PERIOD;
                const inputs = commands.map(command => ({playerId:item.playerId, data:JSON.stringify(command)}));
                pending.set(at, {inputs, offer, order});
                for (let t = at + 1; t <= end; t++) {
                    if (!pending.has(t)) pending.set(t, {inputs:[]});
                }
            }
            at = end + 1;
        }
        if (side === s.seat || ack >= f.next) return;
        if (ack > f.ack) {
            f.ack = ack;
            f.lastAck = f.raw;
            for (const seen of f.seen) for (const t of seen.keys()) if (t <= ack && t <= f.id) seen.delete(t);
        }
        // The first unacknowledged early order for each seat delimits
        // the preceding range with no early orders. Keep this evidence
        // separate from the ACK of frames actually delivered to the game.
        for (let n = 0; n < 2; n++) {
            // A negative position was only seen in the later part of the
            // window. Never let a reordered receipt erase earlier evidence.
            const mark = Array.isArray(receipt) ? receipt[n + 2] : 0;
            const t = mark ? until + SINGLE_LEAD - Math.abs(mark) : 0;
            f.through[n] = Math.max(f.through[n], t ? Math.min(until, t - 1) : until);
            if (t > f.id && t <= f.id + RECOVERY_RETAIN)
                f.remote[n].set(t, mark > 0 || f.remote[n].get(t) === true);
        }
    }
    // Close early if the preceding payload is in the trimmable half
    // of both retry windows. Use delivered history only, so reordered
    // packets cannot change the decision on either seat.
    function decisionLead(f, side, tick) {
        const age = tick - f.barrier[side];
        return age >= PERIOD && age + ADVANCE < WINDOW ? ADVANCE : 0;
    }
    function receiptFor(f) {
        if (!f.id) return 0;
        // Observations can advance even when a missing callback prevents
        // playout on both clients. Neither client must wait for the other ACK.
        const until = Math.max(f.id, Math.min(f.id + RECOVERY_RETAIN, f.raw - cutoffAt(f, 0) + 1));
        if (!f.seen[0].size && !f.seen[1].size && until <= f.id + CATCH_UP && !f.gaps.length) return f.id;
        return [f.id, until - f.id, ...f.seen.map(seen => {
            let first = 0;
            for (const tick of seen.keys()) if (tick > f.ack && (!first || tick < first)) first = tick;
            if (!first) return 0;
            const distance = until + SINGLE_LEAD - first;
            return seen.get(first) ? distance : -distance;
        })];
    }
    // Flat tuples omit only fields implied by the packet.
    // All other inputs use the original nested arrays without coercion.
    function packCommands(commands) {
        const c = commands[0];
        if (commands.length !== 1 || !Array.isArray(c) || c[1] !== round) return commands;
        if (c[0] === "order" && c.length === 8 && typeof c[6] === "boolean"
            && Number.isSafeInteger(c[7]) && c.slice(2, 6).every(Number.isSafeInteger))
            return c[6] === false && c[7] === -1 ? c.slice(2, 6) : c.slice(2);
        if (c[0] === "check" && c.length === 4 && c.slice(2).every(Number.isSafeInteger)) return c.slice(2);
        return commands;
    }
    function encodeWindow(f, ack, grants, pack = true) {
        const first = grants[0].at;
        const packet = [s.seed, round, ack, first];
        if (pack && first > 1 && (grants.length > 1 || !grants[0].commands.length)) {
            const index = grants.findIndex(g => g.commands.length);
            const offer = grants.some(g => g.offer);
            const uniform = grants.every((g, i) => g.span === grants[0].span &&
                (i === index || (!g.commands.length && g.offer === offer)));
            if (uniform) {
                // Positive counts cover four ticks each. Negative counts
                // cover one each, with -9..-16 reserving empty positions.
                const count = grants.length;
                packet.push(grants[0].span === PERIOD ? count : -count - (offer ? WINDOW : 0));
                if (index >= 0) packet.push(index, packCommands(grants[index].commands));
                return JSON.stringify(packet);
            }
        }
        packet.push(grants.map(g => g.commands));
        let short = 0, offers = 0;
        for (let i = 0; i < grants.length; i++) {
            if (grants[i].span === 1) short |= 1 << i;
            if (grants[i].offer) offers |= 1 << i;
        }
        if (first === 1 || short) packet.push(first === 1 ? f.localStart : null);
        if (short) packet.push(short);
        if (offers) packet.push(offers);
        return JSON.stringify(packet);
    }
    // Check the same closed interval of authoritative SDK broadcasts on
    // both seats. After a gap the peer can confirm timing, never supply the
    // other seat's input. Unknown decisions must wait for a repeated receipt.
    function promote(f, side, tick, slot) {
        if (!slot.offer || slot.applied) return true;
        const cutoff = cutoffAt(f, tick);
        if (f.raw < cutoff - 1) return false;
        const pending = f.pending[side];
        const next = pending.get(tick + 1);
        if (next && !next.offer && !next.order) return true;
        const order = next?.offer ? pending.get(tick + ADVANCE) : next;
        if (order && !order.order) return true;
        const lead = decisionLead(f, side, tick);
        const seen = f.seen[side].get(tick);
        if (seen === undefined || (lead && !seen)) {
            const last = cutoff - Math.max(lead, 1);
            // Across a gap longer than a full retry window, wait for
            // the next grant or receipt before draining the last slot.
            const reserve = !next && side !== s.seat && f.gaps.some(([lo, hi]) =>
                hi - lo + 1 > WINDOW && lo < cutoff && hi >= cutoff - ADVANCE);
            const first = cutoff - (next?.offer ? ADVANCE : SINGLE_LEAD);
            if (!reserve && !f.gaps.some(([lo, hi]) => lo <= last && hi >= first)) return true;
            const remote = f.remote[side].get(tick);
            if (lead && remote === false) return true;
            if (remote === undefined) {
                if (f.through[side] >= tick) return true;
                if (side === s.seat && !f.out.some(g => g.at > tick && g.at <= tick + ADVANCE && g.commands.length))
                    return true;
                return false;
            }
        }
        if (!order) return false;
        // Keep the original grant for ACK/retry but consume its inputs once.
        slot.inputs = order.inputs;
        order.inputs = [];
        order.order = false;
        slot.applied = true;
        return true;
    }
    function appendBatch(f) {
        const at = f.next;
        const elapsed = f.raw - f.origin - f.defer;
        const aligned = (at - 1) % PERIOD === 0;
        const fine = singleTick(f) || !aligned;
        // In regular mode a real command can borrow the next four-tick slot.
        const slot = f.commands.length ? f.period : f.period - 1;
        // Send the next single-tick order immediately only behind a
        // reserved idle grant with no earlier order awaiting ACK. This
        // keeps rapid taps on the normal cadence and bounds added traffic.
        const borrow = fine && at === elapsed + 2 && f.out.at(-1)?.offer && !f.recovering
            && f.commands.length && f.commands.every(c => c[0] === "order")
            && !f.out.some(g => g.commands.some(c => c[0] === "order"));
        const limit = fine ? elapsed + (borrow ? 2 : 1) : slot * PERIOD + 1 - f.defer;
        if (at > limit) return false;
        // After an interruption backfill aligned grants instead of sending
        // one packet for every missed SDK callback.
        const span = aligned && (!fine || at <= elapsed) ? PERIOD : 1;
        // Allow for a late opening ACK, then keep the ordinary eight batches
        // unless sustained delays require the larger retry buffer.
        let capacity = f.ack ? PERIOD * WINDOW : RETAIN;
        if (wide(f)) capacity = f.recovering ? RECOVERY_RETAIN : RETAIN;
        if (at + span - (f.out[0]?.at ?? at) > capacity) return false;
        // Only offer idle ticks after repeated evidence of unequal links.
        const canOffer = span === 1 && singleTick(f) && !f.recovering && f.ack > 0
            && f.raw < f.fastPeerUntil && f.ownLag >= LATE && at === elapsed + 1
            && f.buffer === DEEP_BUFFER && f.delivered + WINDOW < f.fastAfter;
        const min = f.commands.length ? 1 : 0;
        for (let count = Math.min(BATCH_SIZE, f.commands.length); count >= min; count--) {
            const commands = f.commands.slice(0, count);
            const grant = {at, span, sent:f.raw, commands, offer:canOffer && !count};
            // Even a repair with an advanced ACK and observations from
            // the next receive window must fit without relying on packing.
            const reserve = at + 2 * RECOVERY_RETAIN;
            const receipt = [reserve, RECOVERY_RETAIN, -reserve, -reserve];
            const packet = encodeWindow(f, receipt, [...f.out.slice(1 - WINDOW), grant], false);
            if (bytes(packet) > 512) continue;
            f.out.push(grant);
            f.next += span;
            f.commands.splice(0, count);
            return true;
        }
        if (!f.out.length) fail(s, "同步输入过长");
        return false;
    }
    function sendWindow(f, grants) {
        if (!grants.length) return;
        const data = encodeWindow(f, receiptFor(f), grants);
        if (bytes(data) > 512) return fail(s, "同步输入过长");
        call("sendFrameInput", data).catch(e => {
            if (f === frames && live()) onError(e);
        });
    }
    function transmit(f, regular = false) {
        const retire = Math.min(f.id, f.ack);
        while (f.out.length && f.out[0].at <= retire) f.out.shift();
        const added = appendBatch(f);
        if (!live() || !f.out.length || (!added && !regular)) return;
        const blocked = !added && f.next <= f.raw - f.origin - f.defer + 1;
        const stalledAck = f.lastAck !== null && f.raw - f.lastAck >= STALLED_ACK;
        // Cover a hole older than the newest packet without waiting another
        // round trip per eight grants. Reuse a send slot instead of bursting.
        if (blocked || (wide(f) && f.raw % REPAIR_INTERVAL === 0 && (f.recovering || stalledAck))) {
            const offset = Math.max(0, f.out.findIndex(g => g.at >= f.repair));
            const piece = f.out.slice(offset, offset + WINDOW);
            const last = piece[piece.length - 1];
            f.repair = last.at + last.span;
            sendWindow(f, piece);
        } else {
            // Empty history is cheap in a packed window. Only trim old
            // command payloads between the regular full retransmissions.
            const full = f.out.slice(-WINDOW);
            const trim = singleTick(f) && f.raw % PERIOD && full.slice(0, -PERIOD).some(g => g.commands.length);
            sendWindow(f, trim ? full.slice(-PERIOD) : full);
        }
    }
    function onFrame(raw) {
        const f = frames;
        if (!f || !live() || offline || f.stopping) return;
        let event;
        try { event = typeof raw === "string" ? JSON.parse(raw) : raw; } catch { return; }
        if (!Number.isSafeInteger(event?.id) || event.id <= f.raw) return;
        if (f.raw >= 0 && event.id > f.raw + 1) {
            f.gaps.push([f.raw + 1, event.id - 1]);
        }
        f.raw = event.id;
        if (f.localStart === null) f.localStart = f.origin = f.raw;
        // Backlog after an interruption is not a sample of current latency.
        const backlog = f.raw - f.origin - f.id;
        if (backlog > ceiling(f) + CATCH_UP) f.recovering = true;
        if (backlog <= f.buffer) f.recovering = false;
        if (f.recovering) {
            f.fastAfter = f.delivered + STABLE_BATCHES;
            f.draining = false;
        }
        if (Array.isArray(event.inputs)) for (const item of event.inputs) if (item) ingest(f, item);
        if (f.stopAt !== null && f.ack >= f.stopAt) {
            f.stopping = true;
            call("stopFrameSync").catch(onError);
            return;
        }
        // Align to the SDK epoch even after skipped callbacks. Backfill at
        // most one missing batch per callback, never a burst after reconnect.
        const elapsed = f.raw - f.origin;
        // Leave two slots open on a demonstrably faster link. Even with
        // this delay, its expected echo precedes playout by at least two ticks.
        const canDefer = wide(f) && f.buffer >= DEFER_TICKS + FAST_ECHO + 2
            && f.ownLag < FAST_ECHO && f.delivered < f.deferUntil && !f.recovering;
        f.defer = canDefer ? DEFER_TICKS : 0;
        const fine = singleTick(f);
        const period = Math.floor(elapsed / PERIOD) + 1;
        const regular = period > f.period;
        f.period = period;
        if (regular || fine || f.next <= elapsed - f.defer + 1) transmit(f, regular || fine);
        else if (f.delivered < f.protectUntil && elapsed % PERIOD === 1 && f.out.length) {
            // On a weak link repeat just the newest batch one frame later.
            // This copy has no new sequence number or command budget.
            sendWindow(f, f.out.slice(-1));
        }
        const fast = f.delivered >= f.fastAfter;
        if (fast) {
            if (wide(f)) f.draining = true;
            f.protectUntil = f.wideUntil = 0;
        }
        if (f.buffer > MIN_BUFFER && (fast || f.delivered >= f.relaxAt)) {
            f.buffer--;
            const step = f.draining ? 2 : FAST_STEP_BATCHES;
            f.fastAfter = Math.max(f.fastAfter, f.delivered + step);
            if (f.buffer === MIN_BUFFER) f.draining = false;
            holdBuffer(f);
        }
        const target = elapsed + 1 - f.buffer;
        let emitted = 0;
        while (f.id < target && emitted < CATCH_UP) {
            const tick = f.id + 1;
            const a = f.pending[0].get(tick), b = f.pending[1].get(tick);
            if (!a || !b || !promote(f, 0, tick, a) || !promote(f, 1, tick, b)) break;
            while (f.gaps.length && f.gaps[0][1] < cutoffAt(f, tick + 1) - SINGLE_LEAD) f.gaps.shift();
            if (!a.offer) f.barrier[0] = tick;
            if (!b.offer) f.barrier[1] = tick;
            if (tick <= f.ack) {
                f.seen[0].delete(tick);
                f.seen[1].delete(tick);
            }
            f.remote[0].delete(tick);
            f.remote[1].delete(tick);
            f.pending[0].delete(tick);
            f.pending[1].delete(tick);
            const inputs = [...a.inputs, ...b.inputs];
            if (f.id % PERIOD === 0) {
                f.delivered++;
                watchFrames();
                if (f.ack >= f.resumeAt) resume();
            }
            sync(s, "frame", {id:++f.id, inputs}, sideOf);
            emitted++;
        }
    }
    const listener = {
        onFrameSyncStarted:started, onFrameReceived:onFrame, onFrame,
        onFrameSyncStopped(e) {
            if (!frames || (e?.roomId && String(e.roomId) !== room)) return;
            if (e?.frameSyncId !== frames.session) return fail(s, "结束场次不一致");
            clearTimeout(stalled);
            frames = null;
            sync(s, "stopped");
            if (deadline && !offline) probe("resume").catch(onError);
        },
        onDisconnected:disconnected, onBattleServiceError:onError,
        onPlayerLeft:ended, onPlayerKicked:ended,
        onPlayerOffline(e) {
            if (!s.paired) return ended(e);
            if (String(e?.playerId) === self) return disconnected();
            if (String(e?.playerId) === peer) wait("等待对方重新连接");
        },
        onCustomMessageReceived:onMessage, onCustomMessage:onMessage
    };
    return {
        async connect() {
            await call("login", undefined, LzqjHost);
            if (!live()) return;
            api.registerListener(listener);
            const res = await call("connect");
            if (!res?.playerId) throw Error("无法确认玩家身份");
            self = String(res.playerId);
        },
        async list(type) {
            const request = {offset:0, limit:100};
            if (type !== null) request.roomType = type;
            const response = await call("getRoomList", request);
            const decode = value => {
                if (typeof value !== "string") return value;
                try { return JSON.parse(value); } catch { return null; }
            };
            const payload = decode(response);
            const listed = decode(payload?.rooms ?? payload);
            if (!Array.isArray(listed)) return [];
            return listed.map(item => {
                const r = decode(item);
                if (!r || typeof r !== "object") return r;
                const players = decode(r.players);
                const properties = decode(r.customProperties);
                return {...r,
                    players:players && typeof players === "object" && !Array.isArray(players)
                        ? Object.values(players) : players,
                    customProperties:properties && typeof properties === "object"
                        ? JSON.stringify(properties) : r.customProperties};
            });
        },
        async enter(id, roomCfg) {
            const {roomInfo:r} = roomCfg ? await call("createRoom", {roomCfg}) : await joinRoom(id);
            if (!live()) return;
            if (!r?.id) throw Error("未收到房间 ID");
            const nextRoom = String(r.id);
            if (id && (nextRoom !== String(id) || !r.ownerId || String(r.ownerId) === self))
                throw Error("加入的房间或房主身份异常");
            if (!id && (r.ownerId && String(r.ownerId) !== self || r.type && r.type !== roomCfg.type))
                throw Error("创建的房间与请求不一致");
            room = nextRoom;
            if (id) peer = String(r.ownerId);
            return r;
        },
        async match(cfg) {
            const roomCfg = {type:cfg.type + "-q", maxPlayerCount:2, matchParams:cfg.matchParams,
                customProperties:cfg.customProperties};
            const {roomInfo:r} = await call("matchRoom", {roomCfg});
            if (!live()) return;
            if (!r?.id || !r.ownerId || r.type !== roomCfg.type) throw Error("匹配房间异常");
            room = String(r.id);
            const seat = String(r.ownerId) === self ? 0 : 1;
            if (seat) peer = String(r.ownerId);
            else if (earlyHello) onMessage(earlyHello);
            earlyHello = null;
            return {roomInfo:r, seat};
        },
        rejectGuest() {
            api.kickRoomPlayer({playerId:peer, success:() => { peer = null; }, fail:onError});
        },
        send(msg) {
            const m = JSON.parse(msg);
            if (m.op !== "packet") return broadcast(msg);
            m.seq = sent.length + 1;
            const packet = JSON.stringify(m);
            if (bytes(packet) > 2048) throw Error("消息过长");
            sent.push(packet);
            if (!deadline && !offline) {
                flushed = sent.length;
                return broadcast(packet).catch(onError);
            }
        },
        start() {
            if (deadline || offline) startPending = true;
            else return call("startFrameSync");
        },
        input(data) {
            if (!frames || frames.commands.length >= 2 * BATCH_SIZE) throw Error("同步指令异常");
            const f = frames;
            f.commands.push(JSON.parse(data));
            if (f.flushPending) return;
            f.flushPending = true;
            Promise.resolve().then(() => {
                if (f !== frames || !f.flushPending) return;
                f.flushPending = false;
                // Keep early commands (including go) until the first SDK ID is known.
                if (live() && !offline && f.localStart !== null && !f.stopping && f.commands.length) transmit(f);
            });
        },
        stop() {
            // Do not let the host stop before the guest receives the final batch.
            if (frames) frames.stopAt = frames.id;
        },
        async report({reason, seed, round, summary}) {
            if (!self || !peer || !room || seed !== s.seed || !Number.isInteger(round) || round < 1
                || round > 12 || !["cheating","abuse","stalling","other"].includes(reason))
                throw Error("举报信息不完整");
            const record = {version:1, channel:"remote", ruleset:roomType, roomId:room,
                reporterId:self, opponentId:peer, seed, round, reason,
                summary:String(summary || "").slice(0, 256), createdAt:new Date().toISOString()};
            return sendHostReport(record, text => call("setClipboardData", text, LzqjHost));
        },
        close() {
            if (closed) return;
            closed = true;
            clearTimeout(deadline);
            clearTimeout(stalled);
            clearTimeout(retry);
            api.unregisterListener?.(listener);
            const disconnect = () => {
                if (!current || current === s) api.disconnect?.({fail:() => {}});
            };
            if (!frames && room) call("leaveRoom").then(disconnect, disconnect);
            else disconnect();
        }
    };
}

async function sendHostReport(record, copy) {
    const text = JSON.stringify(record);
    if (typeof window.LzqjReportURL === "string") {
        const controller = new AbortController();
        const timer = setTimeout(() => controller.abort(), 8000);
        try {
            const url = new URL(window.LzqjReportURL);
            if (url.protocol !== "https:" || url.username || url.password) throw Error();
            const res = await fetch(url, {
                method:"POST", headers:{"Content-Type":"application/json"}, body:text,
                credentials:"omit", redirect:"error", referrerPolicy:"no-referrer", signal:controller.signal
            });
            if (res.ok && (await res.json())?.ok === true) return "举报已提交";
        } catch { /* Keep local evidence if the moderator service is unavailable. */ }
        finally { clearTimeout(timer); }
    }
    const key = "lzqj.public.reports.v1";
    const LzqjHost = window.LzqjHost;
    let saved = false;
    try {
        const native = LzqjHost.getStorageSync && LzqjHost.setStorageSync;
        const read = k => native ? LzqjHost.getStorageSync(k) : localStorage.getItem(k);
        const previous = JSON.parse(read(key) || "[]");
        const rows = previous.filter(r => r.roomId !== record.roomId || r.seed !== record.seed);
        const data = JSON.stringify([...rows.slice(-7), record]);
        if (native) LzqjHost.setStorageSync(key, data);
        else localStorage.setItem(key, data);
        saved = true;
    } catch { /* Clipboard export can also work without persistent storage. */ }
    try {
        if (typeof LzqjHost.setClipboardData === "function") await copy(text);
        else await navigator.clipboard.writeText(text);
        return saved ? "已存本机并复制，请交发布者，尚未提交" : "仅复制凭证，请交发布者，尚未提交";
    } catch {
        throw Error(saved ? "凭证仅存本机，未确认提交，复制失败请重试" : "未确认提交，凭证保存与复制失败，请重试");
    }
}
