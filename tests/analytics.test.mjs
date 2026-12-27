import test from "node:test";
import assert from "node:assert/strict";
import vm from "node:vm";
import {readFileSync} from "node:fs";

test("the default web build provides an inert metrics interface without a host", () => {
    const build = readFileSync(new URL("../tools/web/build.py", import.meta.url), "utf8");
    const script = build.match(/"ANALYTICS": [^\n]+ if analytics else\s+"([^"]+)"/)?.[1];
    assert.ok(script, "expected an explicit opt-out when analytics is disabled");
    const window = {};
    vm.runInNewContext(script, {window});
    assert.equal(window.LzqjMetrics.start("0.1.1"), false);
    assert.doesNotThrow(() => window.LzqjMetrics.loaded());
    assert.deepEqual(Object.keys(window), ["LzqjMetrics"]);
});

function fixture(consent, manager, host = {}) {
    const window = {localStorage: {getItem: () => "1"}, ...host, LzqjNotice: {privacySeen: () => consent}};
    if (manager) window.LzqjHost = {getAnalyticsManager: () => manager};
    vm.runInNewContext(readFileSync(new URL("../tools/web/analytics.js", import.meta.url), "utf8"), {window});
    return window.LzqjMetrics;
}

test("battle windows, hidden tabs, reconnects, result delay and wipe", () => {
    let time = 1200, visibility;
    const sent = [];
    const document = {
        hidden: false,
        addEventListener(name, callback) { visibility = callback; },
        removeEventListener() { visibility = null; }
    };
    const api = fixture(true, {
        initialize(options) { options.success(); },
        logEvent({properties}) { sent.push(properties); }
    }, {document, performance: {now: () => time}});
    api.loaded();
    assert.equal(sent.length, 0);
    api.start("1");
    api.beginSample("battle", "ai", 3, 180);
    for (let i = 1; i <= 500; i++) {
        time += 20;
        api.sample(Math.floor(i / 5), 2300, 4000, 2);
    }
    assert.equal(sent[0].lz_step, "perf1_load_1200");
    assert.equal(sent[1].lz_step, "perf1_battle_part_180_100_10000_50_50_20_20_0_2_4_2_100");
    assert.equal(sent[1].lz_round, 3);
    document.hidden = true;
    visibility();
    time += 20000;
    api.sample(101, 0, 0, 0);
    document.hidden = false;
    visibility();
    time += 150;
    api.sample(102, 1000, 0, 0);
    api.endSample("end", 7000, 0, 103);
    time += 1100;
    api.record("settled", "ai", 3, 31);
    api.record("online_reconnecting", "remote", 0, 31);
    time += 650;
    api.record("online_resumed", "remote", 0, 32);
    assert.equal(sent[4].lz_step, "perf1_battle_end_180_103_150_7_-1_150_150_1_7_0_0_150");
    assert.equal(sent[6].lz_step, "perf1_wait_1100");
    assert.equal(sent.at(-1).lz_step, "perf1_reconnect_650");
    api.stop();
    assert.equal(visibility, null);
});

test("no initialization before consent or on unsupported hosts", () => {
    let calls = 0;
    const api = fixture(false, {initialize() { calls++; }});
    assert.equal(api.start("1"), false);
    assert.equal(calls, 0);
    assert.equal(fixture(true).start("1"), false);
});

test("ordered initialization, flat properties and stop on wipe", () => {
    let init;
    const sent = [];
    const api = fixture(true, {initialize(o) { init = o; }, logEvent(o) { sent.push(o); }});
    assert.ok(api.start("1"));
    api.record("notice", "system", 0, 0);
    api.record("shield", "tutorial", 0, 2);
    assert.equal(sent.length, 0);
    init.success();
    api.record("deploy", "ai", 1, 39);
    api.stop();
    api.record("battle", "ai", 1, 45);
    assert.deepEqual(sent.map(o => o.properties.lz_step), ["notice", "shield", "deploy"]);
    assert.equal(sent[0].eventName, "lz_flow");
    assert.deepEqual(Object.keys(sent[0].properties), ["lz_step", "lz_mode", "lz_round", "lz_seconds"]);
});

test("late callback after wipe and host errors are harmless", () => {
    let init, count = 0;
    const api = fixture(true, {initialize(o) { init = o; }, logEvent() { count++; }});
    api.start("1");
    api.record("notice", "system", 0, 0);
    api.stop();
    init.success();
    assert.equal(count, 0);
    assert.equal(fixture(true, {initialize() { throw Error(); }}).start("1"), false);
});

test("metrics require a separate opt-in and stop immediately on withdrawal", () => {
    const preferences = new Map();
    const localStorage = {
        getItem: k => preferences.get(k),
        setItem(k,v) { preferences.set(k,v); }
    };
    let calls = 0;
    const manager = {initialize(o) { o.success(); }, logEvent() { calls++; }};
    const before = fixture(false, manager, {localStorage});
    assert.equal(before.setEnabled(true), false);
    assert.equal(preferences.size, 0);
    const metrics = fixture(true, manager, {localStorage});
    assert.equal(metrics.start("1"), false);
    assert.equal(metrics.setEnabled(true), true);
    const restarted = fixture(true, manager, {localStorage});
    assert.ok(restarted.start("1"));
    restarted.record("notice", "system", 0, 0);
    assert.equal(calls, 1);
    assert.ok(restarted.setEnabled(false));
    restarted.record("notice", "system", 0, 1);
    assert.equal(calls, 1);
    assert.equal(fixture(true, manager, {localStorage}).start("1"), false);
});

test("analytics drops queued events if consent is removed before initialization", () => {
    let initialize, allowed = true;
    const sent = [];
    const api = fixture(true, {
        initialize(o) { initialize = o; }, logEvent(o) { sent.push(o); }
    }, {localStorage:{getItem:() => allowed ? "1" : null}});
    assert.ok(api.start("1"));
    api.record("notice", "system", 0, 0);
    allowed = false;
    initialize.success();
    assert.equal(sent.length, 0);
});
