// Two seats per room. Sockets are replaceable, player identity and frame order are not.
const fs = require('node:fs');
const path = require('node:path');
const {randomBytes} = require('node:crypto');
const {validRoomLabel} = require('../text_filter.cjs');

const key = () => randomBytes(12).toString('hex');
const validDigest = v => typeof v === 'string' && /^[a-f0-9]{64}$/.test(v);
const online = room => room.players.every(p => p.socket?.readyState === 1);
const wire = (socket, data) => {
    if (socket?.readyState === 1) socket.send(JSON.stringify(data));
};
const roomInfo = room => ({...room.cfg, id: room.id, players: room.players.map(() => ({}))});

module.exports = function attachRelay(server, {reportFile, reconnectMs = 45000, verifyMs = 15000, reviewMs = 120000} = {}) {
    const rooms = new Map(), sessions = new Map();

    function end(player, reason, left = false) {
        const room = player.room;
        if (room) {
            rooms.delete(room.id);
            clearTimeout(room.timer);
            clearTimeout(room.check?.timer);
        }
        for (const p of room?.players || [player]) {
            clearTimeout(p.expiry);
            sessions.delete(p.token);
            // A departed opponent must not be able to prevent a complaint. Invalidate
            // both resume tokens and leave only the surviving socket's report API open.
            if (left && p !== player && room.seed !== undefined && p.socket?.readyState === 1) {
                p.reviewing = true;
                p.events.clear();
                wire(p.socket, {status: 'ended', text: reason});
                const request = room.check?.requests[p.seat];
                if (request && !room.check.done) answer(p, request, false, reason);
                p.expiry = setTimeout(() => p.socket?.close(), reviewMs);
                continue;
            }
            if (!left || p !== player) wire(p.socket, {error: reason});
            p.socket?.close();
            p.socket = null;
        }
    }

    // Hold only unacknowledged events. Numbering continues across rounds and resumes.
    function deliver(p, event) {
        if (p.events.size >= 900) return end(p, '联机消息积压过多');
        p.events.set(++p.sent, event);
        wire(p.socket, {seq: p.sent, ...event});
    }
    const answer = (p, request, reply, refused) => deliver(p, {request, reply, refused});
    const broadcast = (room, event) => room.players.forEach(p => deliver(p, event));

    function acknowledge(p, received) {
        if (!Number.isSafeInteger(received) || received < p.acked || received > p.sent) return false;
        while (p.acked < received) p.events.delete(++p.acked);
        return true;
    }

    function enter(p, {op, id, cfg, seq}) {
        const refuse = reason => answer(p, seq, null, reason);
        const matching = op === 'match';
        let room;
        if (!matching && id) {
            room = rooms.get(id);
            if (!room || room.matching || room.players.length !== 1 || !online(room))
                return refuse('房间已满或已关闭');
        } else {
            if (typeof cfg?.type !== 'string' || !/^lzqj-[0-9a-f]{10}(-i[0-9a-f]{14})?$/.test(cfg.type)
                || typeof cfg.name !== 'string' || typeof cfg.customProperties !== 'string')
                return refuse('房间参数无效');
            let info;
            try { info = JSON.parse(cfg.customProperties); } catch { return refuse('房间参数无效'); }
            if (!validRoomLabel(cfg.name, 12)) return refuse('请更换房间名称');
            if (!validRoomLabel(info?.host, 8)) return refuse('请更换房主称呼');
            const customMap = Number.isInteger(info.map) && info.map >= 1000 && info.map <= 9999;
            const knownMap = Number.isInteger(info.map) && info.map >= 0 && info.map <= 10;
            if ((!customMap && !knownMap) || typeof info.quick !== 'boolean')
                return refuse('地图或赛制无效');
            if (customMap && !validRoomLabel(info.mapName, 14))
                return refuse('地图名称需修改（1～14 字且不含违规词）');
            if (matching) {
                if (cfg.type.includes('-i') || info.map !== 10 || !info.quick)
                    return refuse('匹配仅支持林堡竞技快速赛制');
                // Reserve the oldest waiting seat in the same event loop turn.
                room = [...rooms.values()].find(r => r.matching && r.cfg.type === cfg.type
                    && r.players.length === 1 && online(r));
            } else if (cfg.type.includes('-i') && [...rooms.values()].some(r => r.cfg.type === cfg.type)) {
                return refuse('代号已占用，请更换');
            }
            if (!room) {
                room = {
                    id: key(), matching, players: [], round: 0, maxRounds: info.quick ? 7 : 12,
                    ruleset: cfg.type.split('-i')[0],
                    cfg: {type: cfg.type, name: cfg.name, customProperties: cfg.customProperties, maxPlayerCount: 2}
                };
                rooms.set(room.id, room);
            }
        }
        p.room = room;
        p.seat = room.players.length;
        room.players.push(p);
        const info = roomInfo(room);
        answer(p, seq, matching ? {roomInfo: info, seat: p.seat} : info);
    }

    // Both clients must commit the same result they sent to their peer for this round.
    function checkResults(room, error) {
        const check = room.check;
        if (!check || check.done) return;
        const [a, b] = check.digests;
        if (!error && check.reports.some((d, i) => check.digests[i] && d !== check.digests[i]))
            error = '战果摘要无效';
        if (!error && (!a || !b || !check.reports[0] || !check.reports[1])) return;
        if (!error && a !== b) error = '双方战果不一致';
        clearTimeout(check.timer);
        check.done = true;
        check.error = error;
        for (const p of room.players) {
            const request = check.requests[p.seat];
            if (request) answer(p, request, !error, error);
        }
    }

    function message(p, msg) {
        const room = p.room;
        if (typeof msg !== 'string' || Buffer.byteLength(msg) > 2048) return;
        let m;
        try { m = JSON.parse(msg); } catch { return; }
        // Invitation tags are for discovery only. All gameplay packets use the base ruleset.
        if (m?.roomType === room.ruleset) {
            if (p.seat === 0 && m.op === 'begin' && room.seed === undefined
                && Number.isInteger(m.seed) && m.seed >= 0 && m.seed <= 2147483647) room.seed = m.seed;
            if (m.op === 'packet' && m.seed === room.seed && m.data?.op === 'report'
                && m.data.round === room.round && room.check && !room.stream) {
                const digest = m.data.data;
                const reports = room.check.reports;
                if (!validDigest(digest) || (reports[p.seat] && reports[p.seat] !== digest))
                    checkResults(room, '战果摘要无效');
                else {
                    reports[p.seat] = digest;
                    checkResults(room);
                }
            }
        }
        deliver(room.players[1 - p.seat], {msg});
    }

    function armCheck(room) {
        const check = room.check;
        if (check && !check.done && !check.timer && check.requests.length && online(room))
            check.timer = setTimeout(() => checkResults(room, '战果校验超时'), verifyMs);
    }

    function verify(p, {data, seq}) {
        const room = p.room, check = room.check;
        const refuse = reason => answer(p, seq, false, reason);
        if (!check || room.stream || room.seed === undefined || data?.seed !== room.seed || data.round !== room.round)
            return refuse('对局或回合不符');
        if (check.done) return refuse(check.error || '本回合已校验');
        if (check.requests[p.seat]) return refuse('请等待战果校验');
        check.requests[p.seat] = seq;
        if (!validDigest(data.digest)) return checkResults(room, '战果摘要无效');
        check.digests[p.seat] = data.digest;
        checkResults(room);
        armCheck(room);
    }

    function report(p, {data, seq}) {
        const room = p.room;
        const refuse = reason => answer(p, seq, false, reason);
        if (!reportFile) return refuse('房主未开启举报接收，尚未提交');
        if (p.reported) return refuse('本局已举报');
        const next = !room.round || (room.check?.done && !room.check.error);
        if (room.seed === undefined || data?.seed !== room.seed || !Number.isInteger(data.round)
            || data.round < Math.max(1, room.round) || data.round > Math.min(room.maxRounds, room.round + (next ? 1 : 0))
            || !['cheating', 'abuse', 'stalling', 'other'].includes(data.reason)
            || typeof data.summary !== 'string' || data.summary.length > 256)
            return refuse('举报信息无效');
        const record = {
            time: new Date().toISOString(), room: room.id, ruleset: room.ruleset,
            reporter: p.id, opponent: room.players[1 - p.seat].id, seat: p.seat,
            seed: room.seed, round: data.round, reason: data.reason, summary: data.summary
        };
        if (room.round === data.round) {
            record.digests = [room.check.reports[0], room.check.reports[1]];
            record.verified = Boolean(room.check.done && !room.check.error);
        }
        try {
            fs.mkdirSync(path.dirname(reportFile), {recursive: true});
            fs.appendFileSync(reportFile, JSON.stringify(record) + '\n', {mode: 0o600});
        } catch { return refuse('举报记录保存失败，请重试'); }
        p.reported = true;
        answer(p, seq, true);
    }

    function runFrames(room) {
        const stream = room.stream;
        if (!stream || room.timer || !online(room)) return;
        let due = performance.now();
        function schedule() {
            due += 1000 / 30;
            room.timer = setTimeout(next, Math.max(1, due - performance.now()));
        }
        function next() {
            room.timer = null;
            if (!online(room)) return;
            // Keep the five-input budget per seat. Defer reconnect bursts instead of
            // dropping commands whose delivery has already been acknowledged.
            const inputs = [], quota = [5, 5];
            stream.inputs = stream.inputs.filter(item => {
                if (quota[item.playerId]-- <= 0) return true;
                inputs.push(item);
                return false;
            });
            broadcast(room, {sync: 'frame', frame: {id: ++stream.id, inputs}});
            if (online(room)) schedule();
        }
        schedule();
    }

    function canStart(room) {
        if (room.seed === undefined || room.round >= room.maxRounds) return false;
        // The simulated transport only exchanges peer reports. The LAN client also requests
        // explicit confirmation, which must complete before another round starts.
        const previous = room.check;
        if (!previous) return true;
        if (previous.error || (previous.requests.length && !previous.done)) return false;
        return previous.reports[0] && previous.reports[0] === previous.reports[1];
    }

    function control(p, m) {
        const room = p.room;
        if (m.op === 'input') {
            if (!room.stream || typeof m.data !== 'string' || Buffer.byteLength(m.data) > 512) return;
            const playerId = String(p.seat);
            if (room.stream.inputs.filter(i => i.playerId === playerId).length >= 32)
                return end(p, '帧指令过多', true);
            room.stream.inputs.push({playerId, data: m.data});
        } else if (p.seat === 0 && m.op === 'start' && !room.stream) {
            if (!canStart(room)) return end(p, '回合状态无效', true);
            room.round++;
            room.check = {reports: [], requests: [], digests: []};
            room.stream = {id: 0, inputs: []};
            broadcast(room, {sync: 'started'});
            runFrames(room);
        } else if (p.seat === 0 && m.op === 'stop' && room.stream) {
            clearTimeout(room.timer);
            room.timer = room.stream = null;
            broadcast(room, {sync: 'stopped'});
        }
    }

    function command(p, m) {
        if (m.op === 'ack') {
            if (!acknowledge(p, m.received)) return end(p, '消息确认异常');
            p.missed = 0;
            return;
        }
        if (m.op === 'leave') {
            if (p.reviewing) return p.socket.close();
            return end(p, '对方已退出联机', true);
        }
        if (!Number.isSafeInteger(m.seq) || m.seq > p.received + 1) return end(p, '操作序号异常');
        if (m.seq <= p.received) return wire(p.socket, {ack: p.received});
        wire(p.socket, {ack: ++p.received});
        if (p.reviewing && m.op !== 'report') return answer(p, m.seq, null, '本局已结束');
        if (!p.room) {
            if (m.op === 'list') return answer(p, m.seq, [...rooms.values()]
                .filter(r => !r.matching && (!m.type || r.cfg.type === m.type) && online(r)).map(roomInfo));
            if (m.op === 'enter' || m.op === 'match') return enter(p, m);
        } else if (p.room.players.length === 2) {
            if (m.op === 'message') return message(p, m.msg);
            if (m.op === 'report') return report(p, m);
            if (m.op === 'verify') return verify(p, m);
            if (['input', 'start', 'stop'].includes(m.op)) return control(p, m);
        }
        answer(p, m.seq, null, '当前操作不可用');
    }

    function detach(p) {
        if (p.reviewing) {
            clearTimeout(p.expiry);
            p.socket = null;
            return;
        }
        if (p.room?.players.length !== 2) return end(p, '连接已断开');
        const room = p.room;
        p.socket = null;
        clearTimeout(room.timer);
        room.timer = null;
        if (room.check) {
            clearTimeout(room.check.timer);
            room.check.timer = null;
        }
        p.expiry = setTimeout(() => end(p, '对方重连超时，本局已结束', true), reconnectMs);
        wire(room.players[1 - p.seat].socket, {status: 'reconnecting', text: '对方掉线，等待重连…'});
    }

    function attach(socket, m) {
        let p;
        if (m.op === 'connect' && sessions.size < 8) {
            p = {id: key(), token: randomBytes(24).toString('hex'), received: 0, sent: 0, acked: 0, events: new Map()};
            sessions.set(p.token, p);
        } else {
            p = sessions.get(m.token);
            if (p && m.op === 'leave') {
                end(p, '对方已退出联机', true);
                return socket.close();
            }
            if (!p || m.op !== 'resume' || p.room?.players.length !== 2 || !acknowledge(p, m.received)) {
                wire(socket, {error: m.op === 'connect' ? '连接人数已满' : '无法恢复对局，请重新建房'});
                return socket.close();
            }
            clearTimeout(p.expiry);
            p.socket?.terminate();
        }
        socket.player = p;
        p.socket = socket;
        p.missed = 0;
        wire(socket, {token: p.token, ack: p.received});
        for (const [seq, event] of p.events) wire(socket, {seq, ...event});
        if (p.room) {
            if (!online(p.room)) return wire(socket, {status: 'reconnecting', text: '等待对方重连…'});
            for (const peer of p.room.players) wire(peer.socket, {status: 'resumed', text: '连接已恢复'});
            runFrames(p.room);
            armCheck(p.room);
        }
    }

    server.on('connection', socket => {
        if (server.clients.size > 16) return socket.close();
        socket.on('error', () => socket.terminate());
        socket.on('message', raw => {
            let m;
            try { m = JSON.parse(raw); } catch { return socket.close(); }
            if (typeof m?.op !== 'string') return socket.close();
            if (!socket.player) return attach(socket, m);
            if (socket.player.socket === socket) command(socket.player, m);
        });
        socket.on('close', () => {
            if (socket.player?.socket === socket) detach(socket.player);
        });
    });
    const heartbeat = setInterval(() => {
        for (const socket of server.clients) {
            if (!socket.player) {
                if (socket.pendingHandshake) socket.terminate();
                else socket.pendingHandshake = true;
            } else if (++socket.player.missed > 2) socket.terminate();
            else wire(socket, {pulse: true});
        }
    }, 3000);
    heartbeat.unref();
    server.on('close', () => clearInterval(heartbeat));
};
