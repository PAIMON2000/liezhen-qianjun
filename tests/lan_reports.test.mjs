import test from "node:test";
import assert from "node:assert/strict";
import {EventEmitter} from "node:events";
import {runInNewContext} from "node:vm";
import {mkdtempSync, readFileSync, existsSync, rmSync} from "node:fs";
import {tmpdir} from "node:os";
import {join} from "node:path";
import attachRelay from "../tools/web/lan_relay.cjs";

function start(t, options) {
    const relay = new EventEmitter();
    relay.clients = new Set();
    attachRelay(relay, options);
    t.after(() => relay.emit("close"));
    function player() {
        const socket = new EventEmitter();
        const replies = [];
        socket.readyState = 1;
        socket.send = text => replies.push(JSON.parse(text));
        socket.close = () => {};
        relay.clients.add(socket);
        relay.emit("connection", socket);
        let seq = 0;
        function send(op, fields = {}) {
            socket.emit("message", JSON.stringify({op, seq:seq++, ...fields}));
            return replies.at(-1);
        }
        send("connect");
        return send;
    }
    const host = player(), guest = player();
    const roomType = "lzqj-1234567890", seed = 24;
    const cfg = {name:"测试", type:roomType, customProperties:JSON.stringify({host:"测试",quick:true,map:10})};
    host("match", {cfg});
    guest("match", {cfg});
    host("message", {msg:JSON.stringify({op:"begin",roomType,seed})});
    return () => host("report", {data:{seed, round:1, reason:"other", summary:"synthetic"}});
}

test("a default LAN relay declines even a direct report request", t => {
    const report = start(t);
    const response = report();
    assert.equal(response.reply, false);
    assert.match(response.refused, /未开启.*尚未提交/);
});

test("a test relay stores one report only on explicit request", t => {
    const dir = mkdtempSync(join(tmpdir(), "lzqj-reports-"));
    t.after(() => rmSync(dir, {recursive:true, force:true}));
    const reportFile = join(dir, "test.jsonl");
    const report = start(t, {reportFile});
    assert.equal(existsSync(reportFile), false);
    assert.equal(report().reply, true);
    assert.match(report().refused, /已举报/);
    const stored = JSON.parse(readFileSync(reportFile, "utf8"));
    assert.equal(stored.summary, "synthetic");
    assert.notEqual(stored.reporter, stored.opponent);
});

test("the browser never forwards reports when LAN recording is off or treats copies as sent", async () => {
    const source = readFileSync(new URL("../tools/web/versus.js", import.meta.url), "utf8");
    const report = source.slice(source.indexOf("async function report("), source.indexOf("function sync("));
    const queue = [];
    const window = {};
    let count = 0;
    const current = {mode:"lan", started:true, seed:24, transport:{
        report() { count++; return true; }
    }};
    const handler = runInNewContext("(" + report + ")", {current, queue, window});
    await handler("other", 1, "synthetic");
    assert.equal(count, 0);
    assert.equal(queue.shift().ok, false);
    window.LzqjLANReports = true;
    await handler("other", 1, "synthetic");
    assert.equal(count, 1);
    assert.ok(queue.shift().ok);
    current.mode = "remote";
    current.transport.report = () => "已存本机并复制，请交发布者，尚未提交";
    await handler("other", 1, "synthetic");
    const receipt = queue.shift();
    assert.equal(receipt.ok, false);
    assert.equal(receipt.manual, true);
});
