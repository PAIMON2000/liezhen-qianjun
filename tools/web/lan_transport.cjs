// Inlined into the LAN page by lan.cjs. Keep all dependencies inside the function.
// Sequence numbers span the whole connection, independently of battle frame IDs.
module.exports = function lanTransport(receive, fail, sync, status) {
    const url = 'ws://' + location.host + location.pathname;
    const pending = new Map();
    const outbox = new Map();
    let ws, token, resolveConnect, rejectConnect, retry, deadline, lastMessage;
    let active = false, connected = false, closed = false, reviewing = false, sent = 0, received = 0;
    const watchdog = setInterval(() => {
        if (Date.now() - lastMessage > 8000) disconnect(ws);
    }, 2000);

    function close(error) {
        if (closed) return;
        closed = true;
        clearInterval(watchdog);
        clearTimeout(retry);
        clearTimeout(deadline);
        window.removeEventListener('pagehide', leave);
        ws?.close();
        rejectConnect?.(error);
        for (const call of pending.values()) call.reject(error);
        pending.clear();
        outbox.clear();
    }

    function leave() {
        if (closed) return;
        if (connected) ws.send(JSON.stringify({op: 'leave'}));
        else if (active) {
            // The owner may cancel while waiting to reconnect.
            const exit = new WebSocket(url);
            const timeout = setTimeout(() => exit.close(), 3000);
            exit.onopen = () => {
                clearTimeout(timeout);
                exit.send(JSON.stringify({op: 'leave', token}));
                exit.close();
            };
        }
        close(Error('已退出联机'));
    }

    function abort(reason) {
        if (closed) return;
        const notify = Boolean(token);
        close(Error(reason));
        if (notify) fail(reason);
    }

    function disconnect(socket) {
        if (closed || !socket || socket !== ws) return;
        ws = null;
        connected = false;
        socket.close();
        if (reviewing) return close(Error('举报窗口已关闭'));
        if (!active) return abort('局域网连接已断开');
        if (!deadline) {
            deadline = setTimeout(() => abort('重连超时，本局已结束'), 45000);
            status?.('reconnecting', '连接中断，正在重连…');
        }
        retry = setTimeout(open, 600);
    }

    function onMessage(m) {
        if (m.error) return abort(m.error);
        if (m.pulse) {
            ws.send(JSON.stringify({op: 'ack', received}));
            return;
        }
        if (m.ack !== undefined) {
            for (const n of outbox.keys()) if (n <= m.ack) outbox.delete(n);
            if (m.token) {
                token = m.token;
                connected = true;
                clearTimeout(deadline);
                deadline = null;
                for (const data of outbox.values()) ws.send(data);
                resolveConnect();
                rejectConnect = null;
            }
            return;
        }
        if (m.status === 'ended') {
            if (!status) return abort(m.text);
            reviewing = true;
        }
        if (m.status) return status?.(m.status, m.text);
        if (m.seq <= received) return;
        if (m.seq !== received + 1) return abort('联机消息缺失，请重新建房');
        received = m.seq;
        if (m.sync) return sync(m.sync, m.frame);
        if (m.msg) return receive(m.msg);
        const call = pending.get(m.request);
        if (!call) return;
        pending.delete(m.request);
        if (m.refused) return call.reject(Error(m.refused));
        if (call.op === 'enter' || call.op === 'match') active = true;
        call.resolve(m.reply);
    }

    function open() {
        if (closed) return;
        lastMessage = Date.now();
        const socket = ws = new WebSocket(url);
        socket.onopen = () => {
            if (socket !== ws || closed) return;
            socket.send(JSON.stringify(token ? {op: 'resume', token, received} : {op: 'connect'}));
        };
        socket.onclose = () => disconnect(socket);
        socket.onmessage = e => {
            if (socket !== ws || closed) return;
            lastMessage = Date.now();
            onMessage(JSON.parse(e.data));
        };
    }

    function send(op, fields) {
        if (closed) return;
        if (outbox.size >= 128) return abort('待确认的操作过多，请重新建房');
        const data = JSON.stringify({op, seq: ++sent, ...fields});
        outbox.set(sent, data);
        if (connected) ws.send(data);
    }

    function request(op, fields) {
        return new Promise((resolve, reject) => {
            if (closed) return reject(Error(reviewing ? '举报窗口已关闭' : '已退出联机'));
            pending.set(sent + 1, {op, resolve, reject});
            send(op, fields);
        });
    }

    return {
        connect: () => new Promise((resolve, reject) => {
            resolveConnect = resolve;
            rejectConnect = reject;
            window.addEventListener('pagehide', leave);
            open();
        }),
        list: type => request('list', {type}),
        enter: (id, cfg) => request('enter', {id, cfg}),
        match: cfg => request('match', {cfg}),
        verify: data => request('verify', {data}),
        report: data => request('report', {data}),
        send: msg => send('message', {msg}),
        start: () => send('start'),
        input: data => send('input', {data}),
        stop: () => send('stop'),
        close: leave
    };
};
