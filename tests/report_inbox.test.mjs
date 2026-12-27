import assert from "node:assert/strict";
import {once} from "node:events";
import {mkdtempSync, readFileSync, readdirSync, rmSync, writeFileSync} from "node:fs";
import {tmpdir} from "node:os";
import {dirname, join, resolve} from "node:path";
import {test} from "node:test";
import startInbox from "../tools/web/report_inbox.cjs";

const origin = "https://game.example";
const report = {
    version:1, channel:"remote", ruleset:"lzqj-a123456789", roomId:"1234", reporterId:"one",
    opponentId:"two", seed:42, round:2, reason:"stalling", summary:'{"phase":"deploy"}',
    createdAt:"2026-01-01T00:00:00.000Z"
};

async function fixture(t) {
    const root = mkdtempSync(join(tmpdir(), "lzqj-inbox-"));
    const dir = join(root, ".work/reports/remote");
    let server, url;
    async function restart() {
        if (server) await new Promise(resolve => server.close(resolve));
        server = startInbox(origin, 0, root);
        await once(server, "listening");
        assert.equal(server.address().address, "127.0.0.1");
        url = "http://127.0.0.1:" + server.address().port;
    }
    t.after(async () => {
        if (server) await new Promise(resolve => server.close(resolve));
        assert.equal(dirname(root), resolve(tmpdir()));
        rmSync(root, {recursive:true, force:true});
    });
    await restart();
    const headers = {Origin:origin, "Content-Type":"application/json"};
    const request = (options, route = "/reports") => fetch(url + route, {headers, ...options});
    const post = (fields, options) => request({method:"POST", body:JSON.stringify({...report, ...fields}), ...options});
    const records = () => readdirSync(dir).map(file => JSON.parse(readFileSync(join(dir, file), "utf8")));
    return {request, post, records, restart, root};
}

test("loopback inbox allows only the configured HTTPS game origin and no read routes", async t => {
    for (const bad of [undefined, "*", "null", "https://*.example", "http://game.example", origin + "/page"])
        assert.throws(() => startInbox(bad, 0));
    const {request, post} = await fixture(t);
    for (const headers of [{}, {Origin:origin + ".invalid"}, {Origin:"null"}]) {
        const res = await post({}, {headers});
        assert.equal(res.status, 403);
        assert.equal(res.headers.get("access-control-allow-origin"), null);
    }
    const preflight = await request({method:"OPTIONS"});
    assert.equal(preflight.status, 204);
    assert.equal(preflight.headers.get("access-control-allow-origin"), origin);
    assert.equal(preflight.headers.get("access-control-allow-methods"), "POST");
    assert.equal(preflight.headers.get("access-control-allow-headers"), "Content-Type");
    assert.equal((await request({method:"GET"})).status, 405);
    assert.equal((await request({}, "/reports/anything.json")).status, 404);
});

test("room and reporter form a durable deduplication key, with no automatic verdict", async t => {
    const {post, restart, records} = await fixture(t);
    const result = await post();
    assert.equal(result.status, 200);
    assert.deepEqual(await result.json(), {ok:true});
    await restart();
    assert.equal((await post({reason:"abuse", round:3})).status, 200);
    const [entry] = records();
    assert.equal(entry.verified, false);
    assert.equal(entry.reason, report.reason);
    assert.equal(entry.round, report.round);
    assert.ok(Date.parse(entry.receivedAt));
    assert.equal((await post({reporterId:"two", opponentId:"one"})).status, 200);
    assert.equal(records().length, 2);
});

test("invalid data, extra fields, malformed UTF-8 and oversized streams are rejected", async t => {
    const {post} = await fixture(t);
    for (const bad of [
        {version:2}, {channel:"lan"}, {ruleset:"wrong"}, {roomId:""}, {reporterId:"two"},
        {opponentId:1}, {seed:-1}, {seed:2147483648}, {round:1.5}, {round:13},
        {reason:"made-up"}, {summary:"a".repeat(257)}, {createdAt:"bogus"}, {token:"private"}
    ]) assert.equal((await post(bad)).status, 400);
    assert.equal((await post({}, {body:Buffer.from([255])})).status, 400);
    assert.equal((await post({}, {headers:{Origin:origin, "Content-Type":"text/plain"}})).status, 415);
    assert.equal((await post({}, {body:"x".repeat(4097)})).status, 413);
    async function* chunks() {
        yield Buffer.alloc(3000);
        yield Buffer.alloc(2000);
    }
    assert.equal((await post({}, {body:chunks(), duplex:"half"})).status, 413);
});

test("limit repeated submissions and never confirm a failed disk write", async t => {
    const {post, root} = await fixture(t);
    writeFileSync(join(root, ".work"), "blocks the output directory");
    for (let i = 0; i < 3; i++) {
        const res = await post({roomId:String(i)});
        assert.equal(res.status, 503);
        assert.deepEqual(await res.json(), {ok:false});
    }
    const denied = await post();
    assert.equal(denied.status, 429);
    assert.equal(denied.headers.get("retry-after"), "60");
    assert.equal((await post({reporterId:"three"})).status, 503);
});
