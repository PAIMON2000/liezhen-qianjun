import assert from "node:assert/strict";
import {createHash, webcrypto} from "node:crypto";
import {readFileSync} from "node:fs";
import {test} from "node:test";
import {setTimeout as sleep} from "node:timers/promises";
import {runInNewContext} from "node:vm";

const source = readFileSync(new URL("../tools/web/leaderboard.js", import.meta.url), "utf8");
const boards = {total: "total1", pvp_0: "wins0", clear_2: "clear2", rate: "rate1",
    pvp_15: "wins15", clear_15: "clear15", clear_14: "clear14"};

function score(rank, value, id, name = "平台默认昵称") {
    const user = name === null ? {openid: id} : {name, openid: id};
    return {rank, score: value, user};
}

function makeHost(settings = {boards}, platform = true) {
    const state = {account: "first-player", submits: [], requests: [], rows: [], nick: "我的平台昵称"};
    const api = {
        loadCurrentPlayerLeaderboardScore({leaderboardId, collection, callback}) {
            state.requests.push([leaderboardId, collection]);
            const currentUserScore = state.account ? score(100, 44, state.account, state.nick) : null;
            if (currentUserScore && state.avatar) currentUserScore.user.avatar = state.avatar;
            callback.onSuccess({currentUserScore});
        },
        loadLeaderboardScores({leaderboardId, collection, maxSize, callback}) {
            state.requests.push([leaderboardId, collection, maxSize]);
            callback.onSuccess({scores: state.rows});
        },
        submitScores({scores, callback}) {
            state.submits.push(JSON.parse(JSON.stringify(scores)));
            const results = scores.map(s => ({leaderboardId: s.leaderboardId, openid: state.account}));
            callback.onSuccess({results});
        }
    };
    const LzqjHost = platform ? {getLeaderboardManager: () => api} : undefined;
    const window = {LzqjHost, crypto: webcrypto};
    const script = source.replace("/*@@RANKCONFIG@@*/{}", JSON.stringify(settings));
    runInNewContext(script, {window, TextEncoder, URL, clearTimeout, setTimeout});
    const ranks = window.LzqjRanks;
    async function next() {
        for (let i = 0; i < 200; i++) {
            const events = JSON.parse(ranks.poll());
            if (events.length) {
                assert.equal(events.length, 1);
                return events[0];
            }
            await sleep(2);
        }
        assert.fail("no event from LzqjRanks");
    }
    return {ranks, next, state, api, window};
}

test("TapTap avatar is cropped locally and a prior account cannot deliver a late portrait", async () => {
    const {ranks, state, window} = makeHost();
    const loads = [];
    window.Image = class {
        set src(value) { this.url = value; this.naturalWidth = 80; this.naturalHeight = 64; loads.push(this); }
    };
    window.document = {createElement() {
        return {getContext: () => ({drawImage() {}}), toDataURL: () => "data:image/png;base64,AAAA"};
    }};
    state.avatar = {smallUrl:"https://example.test/first.png"};
    ranks.init();
    const first = await collect(ranks, 1);
    assert.equal(first[0].type, "ready");
    assert.equal(loads.length, 1);
    state.account = "second-player";
    state.avatar = {smallUrl:"https://example.test/second.png"};
    ranks.init();
    const second = await collect(ranks, 1);
    assert.equal(second[0].type, "ready");
    assert.equal(loads.length, 2);
    loads[0].onload();
    assert.equal(ranks.poll(), "[]");
    loads[1].onload();
    assert.deepEqual(JSON.parse(ranks.poll()), [{type:"avatar", data:"AAAA"}]);
    assert.equal(state.submits.length, 0);
});

test("offline browser, empty config and inaccessible account never write scores", async () => {
    for (const [host, reason] of [
        [makeHost({boards}, false), "platform"],
        [makeHost({}), "config"],
        [makeHost(), "account"]
    ]) {
        host.state.account = null;
        host.ranks.init();
        assert.deepEqual(await host.next(), {type: "unavailable", reason});
        assert.equal(host.state.submits.length, 0);
        assert.equal(host.ranks.poll(), "[]");
        assert.equal(await host.ranks.verify(), false);
    }
});

test("public rows and self use platform nicknames with alias fallback, stable profile and zero wins", async () => {
    const {ranks, next, state} = makeHost();
    ranks.init();
    const user = await next();
    assert.equal(user.type, "ready");
    assert.deepEqual(user.keys, Object.keys(boards));
    assert.equal(user.nick, "我的平台昵称");
    assert.match(user.profile, /^[a-f0-9]{32}$/);
    assert.match(user.name, /^[\u4e00-\u9fff]{4} \d{4}$/);
    assert.equal(await ranks.verify(user.profile), true);
    assert.equal(await ranks.verify("wrong-profile"), false);
    state.rows = [
        score(1, 100, state.account, "我的平台昵称"),
        score(2, 90, "rival-a", "隔壁老李"),
        score(3, 80, "rival-b", null),
        score(4, 0, "unranked"),
        score(5, 1.1, "broken")
    ];
    ranks.load("total");
    const board = await next();
    assert.equal(board.type, "board");
    assert.equal(board.key, "total");
    assert.deepEqual(board.rows.slice(0, 2), [
        {rank: 1, score: 100, name: "我的平台昵称"},
        {rank: 2, score: 90, name: "隔壁老李"}
    ]);
    assert.equal(board.rows.length, 3);
    assert.match(board.rows[2].name, /^[\u4e00-\u9fff]{4} \d{4}$/);
    assert.deepEqual(board.me, {rank: 100, score: 44, name: "我的平台昵称"});
    assert.equal(ranks.poll(), "[]");
    assert.deepEqual(state.requests.at(-2), ["total1", "public", 50]);
    ranks.init();
    assert.deepEqual(await next(), user);
    assert.equal(state.submits.length, 0);
});

test("omitted platform names fall back and refreshIdentity pulls later nickname updates", async () => {
    const {ranks, next, api, state} = makeHost();
    state.nick = null;
    ranks.init();
    const user = await next();
    assert.equal(user.nick, "");

    state.nick = "同步到的昵称";
    state.rows = [score(1, 20, state.account, "同步到的昵称")];
    ranks.load("total");
    const [board, identity] = await collect(ranks, 2);
    assert.equal(board.type, "board");
    assert.equal(board.me.name, "同步到的昵称");
    assert.deepEqual(identity, {type: "identity", name: "同步到的昵称"});
    assert.equal(ranks.poll(), "[]");

    state.nick = "手动刷新昵称";
    ranks.refreshIdentity();
    assert.deepEqual(await next(), {type: "identity", name: "手动刷新昵称"});

    api.loadCurrentPlayerLeaderboardScore = ({callback}) => callback.onSuccess({
        currentUserScore: {rank: 1, score: 5, user: {openid: state.account, name: "  阿\u202e里\n\u200b\t明  "}}
    });
    ranks.refreshIdentity();
    assert.deepEqual(await next(), {type: "identity", name: "阿里明"});

    api.loadCurrentPlayerLeaderboardScore = ({callback}) => callback.onSuccess({
        currentUserScore: {rank: 1, score: 5, user: {openid: state.account, name: "😀".repeat(30)}}
    });
    ranks.refreshIdentity();
    const capped = await next();
    assert.equal([...capped.name].length, 24);
    assert.equal(capped.name.length, 48);

    api.loadCurrentPlayerLeaderboardScore = ({callback}) => callback.onFailure(500001);
    ranks.refreshIdentity();
    assert.deepEqual(await next(), {type: "identity_error"});
});

test("an unranked player can use an explicitly enabled zero probe only on the total board", async () => {
    const {ranks, next, api, state} = makeHost({boards, allowZeroProbe: true});
    state.account = null;
    const submit = api.submitScores;
    api.submitScores = request => {
        state.account = "new player";
        submit(request);
    };
    ranks.init();
    const user = await next();
    assert.equal(user.type, "ready");
    assert.equal(await ranks.verify(user.profile), true);
    assert.deepEqual(state.submits, [[{leaderboardId: boards.total, score: 0}]]);
    api.loadCurrentPlayerLeaderboardScore = ({callback}) => callback.onFailure(500001);
    ranks.init();
    assert.deepEqual(await next(), {type: "unavailable", reason: "account"});
    assert.equal(state.submits.length, 1);
});

test("a host that hides zero scores still permits a first win, with shared checks and no old account writes", async () => {
    const {ranks, next, api, state} = makeHost({boards, allowZeroProbe: true});
    api.loadCurrentPlayerLeaderboardScore = ({callback}) => callback.onSuccess({currentUserScore: null});
    ranks.init();
    const user = await next();
    assert.deepEqual(await Promise.all([ranks.verify(user.profile), ranks.verify(user.profile)]), [true, true]);
    assert.equal(state.submits.length, 2);
    ranks.submit('{"total":1}');
    assert.deepEqual(await next(), {type: "saved"});
    state.account = "switched";
    ranks.submit('{"total":2}');
    assert.deepEqual(await next(), {type: "unavailable", reason: "account"});
    assert.deepEqual(state.submits.map(batch => batch[0].score), [0, 0, 0, 1, 0]);
});

test("the Godot fallback on hosts without SubtleCrypto produces identical profiles and display names", async () => {
    const {ranks, next, window} = makeHost();
    ranks.init();
    const user = await next();
    delete window.crypto;
    ranks.init(request => {
        request.hash = createHash("sha256").update(request.value).digest("hex");
    });
    assert.deepEqual(await next(), user);
});

test("missing personal entry is unranked and a 0% qualifying rate is still valid", async () => {
    const {ranks, next, state, api} = makeHost();
    ranks.init();
    await next();
    state.rows = [score(1, 0, "another player")];
    api.loadCurrentPlayerLeaderboardScore = ({callback}) => callback.onSuccess({currentUserScore: null});
    ranks.load("rate");
    const board = await next();
    assert.deepEqual(board.me, {});
    assert.equal(board.rows[0].score, 0);
    ranks.load("clear_0");
    assert.deepEqual(await next(), {type: "error", key: "clear_0"});
    api.loadLeaderboardScores = ({callback}) => callback.onFailure(500002);
    ranks.load("rate");
    assert.deepEqual(await next(), {type: "error", key: "rate"});
});

test("cumulative values are passed unchanged, in groups of five or fewer, including zero rate", async () => {
    const {ranks, next, state} = makeHost();
    ranks.init();
    await next();
    const values = {total: 21, pvp_0: 11, clear_2: 3, rate: 0, pvp_15: 10, clear_15: 13};
    ranks.submit(JSON.stringify(values));
    assert.deepEqual(await next(), {type: "saved"});
    assert.deepEqual(state.submits.map(batch => batch.length), [5, 1]);
    assert.deepEqual(state.submits.flat(), Object.entries(values).map(([key, value]) => ({
        leaderboardId: boards[key], score: value
    })));
    for (const invalid of [{total: 0}, {pvp_0: -1}, {rate: 10001}, {total: 1.5}, {clear_16: 2}]) {
        ranks.submit(JSON.stringify(invalid));
        assert.deepEqual(await next(), {type: "failed"});
    }
    assert.equal(state.submits.length, 2);
});

test("daily board loads and submits positive scores and rejects zero", async () => {
    const {ranks, next, state} = makeHost({boards: {...boards, daily: "daily1"}});
    ranks.init();
    await next();
    state.rows = [score(1, 1420, "rival")];
    ranks.load("daily");
    const board = await next();
    assert.equal(board.key, "daily");
    assert.equal(board.rows[0].score, 1420);
    ranks.submit(JSON.stringify({daily: 1380}));
    assert.deepEqual(await next(), {type: "saved"});
    assert.deepEqual(state.submits, [[{leaderboardId: "daily1", score: 1380}]]);
    ranks.submit(JSON.stringify({daily: 0}));
    assert.deepEqual(await next(), {type: "failed"});
});

test("failed batch and account change before a write never report success", async () => {
    const {ranks, next, state, api} = makeHost();
    ranks.init();
    const user = await next();
    api.submitScores = ({callback}) => callback.onSuccess({results: []});
    ranks.submit('{"total":1}');
    assert.deepEqual(await next(), {type: "failed"});
    state.account = "different-player";
    ranks.submit('{"total":2}');
    assert.deepEqual(await next(), {type: "unavailable", reason: "account"});
    assert.equal(state.submits.length, 0);
    assert.equal(await ranks.verify(user.profile), false);
    ranks.init();
    assert.notEqual((await next()).profile, user.profile);
});

test("a late response from the previous session cannot replace the current player's data", async () => {
    const {ranks, next, state, api} = makeHost();
    ranks.init();
    const first = await next();
    let resolve;
    api.loadLeaderboardScores = ({callback}) => { resolve = callback.onSuccess; };
    ranks.load("total");
    state.account = "second-player";
    ranks.init();
    assert.notEqual((await next()).profile, first.profile);
    resolve({scores: [score(1, 100, "first-player")]});
    await sleep(1);
    assert.equal(ranks.poll(), "[]");
});

async function collect(ranks, count) {
    const results = [];
    for (let i = 0; i < 250 && results.length < count; i++) {
        await sleep(2);
        results.push(...JSON.parse(ranks.poll()));
    }
    assert.equal(results.length, count);
    return results;
}

test("faction overview fetches only public leaders, keeps aliases and distinguishes empty boards from failures", async () => {
    const {ranks, next, state, api} = makeHost();
    ranks.init();
    const user = await next();
    state.requests.length = 0;
    state.rows = [score(1, 121, state.account, "榜首昵称"), score(2, 90, "other", "第二昵称")];
    ranks.leaders('["pvp_0"]');
    assert.deepEqual(await next(), {
        type: "leader", key: "pvp_0", row: {name: "榜首昵称", rank: 1, score: 121}
    });
    state.rows = [];
    ranks.leaders('["clear_2"]');
    assert.deepEqual(await next(), {type: "leader", key: "clear_2", row: {}});
    assert.deepEqual(state.requests, [["wins0", "public", 1], ["clear2", "public", 1]]);
    api.loadLeaderboardScores = ({callback}) => callback.onFailure(500002);
    ranks.leaders('["clear_2","clear_0"]');
    const errors = await collect(ranks, 2);
    assert.deepEqual(errors.sort((a, b) => a.key.localeCompare(b.key)), [
        {type: "leader_error", key: "clear_0"}, {type: "leader_error", key: "clear_2"}
    ]);
    assert.equal(state.submits.length, 0);
});

test("fast page changes share three leader requests and coalesce duplicate keys", async () => {
    const keys = Array.from({length: 8}, (_, i) => [`clear_${i}`, `pvp_${i}`]).flat();
    const {ranks, next, api} = makeHost({boards: Object.fromEntries(keys.map(k => [k, "id_" + k]))});
    ranks.init();
    await next();
    let busy = 0, peak = 0;
    const calls = [];
    api.loadLeaderboardScores = ({leaderboardId, collection, maxSize, callback}) => {
        calls.push([leaderboardId, collection, maxSize]);
        peak = Math.max(peak, ++busy);
        setTimeout(() => {
            busy--;
            if (leaderboardId === "id_clear_1") callback.onFailure(500002);
            else callback.onSuccess({scores: []});
        }, 3);
    };
    ranks.leaders(JSON.stringify(keys.slice(0, 8)));
    ranks.leaders(JSON.stringify(keys.slice(8)));
    ranks.leaders(JSON.stringify(keys.slice(0, 8)));
    const events = await collect(ranks, keys.length);
    assert.equal(peak, 3);
    assert.deepEqual(calls, keys.map(k => ["id_" + k, "public", 1]));
    assert.deepEqual(events.map(e => e.key).sort(), [...keys].sort());
    assert.deepEqual(events.filter(e => e.type === "leader_error"), [{type: "leader_error", key: "clear_1"}]);
});

test("a new session drops queued and in-flight leader results from the previous account", async () => {
    const {ranks, next, state, api} = makeHost();
    ranks.init();
    await next();
    const requests = [];
    api.loadLeaderboardScores = options => requests.push(options);
    ranks.leaders('["clear_2","pvp_0","clear_14","pvp_15"]');
    assert.equal(requests.length, 3);
    state.account = "second-player";
    ranks.init();
    const user = await next();
    ranks.leaders('["clear_2"]');
    assert.equal(requests.length, 3);
    requests[0].callback.onFailure(500002);
    requests[1].callback.onSuccess({scores: [score(1, 6, "first-player")]});
    requests[2].callback.onSuccess({scores: []});
    await sleep(2);
    assert.equal(requests.length, 4);
    assert.equal(requests[3].leaderboardId, boards.clear_2);
    requests[3].callback.onSuccess({scores: [score(1, 7, state.account, "榜首昵称")]});
    assert.deepEqual(await next(), {
        type: "leader", key: "clear_2", row: {name: "榜首昵称", rank: 1, score: 7}
    });
    assert.equal(ranks.poll(), "[]");
});
