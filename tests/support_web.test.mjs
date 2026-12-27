import assert from "node:assert/strict";
import {readFileSync} from "node:fs";
import {test} from "node:test";
import {setImmediate as idle} from "node:timers/promises";
import {runInNewContext} from "node:vm";

const source = readFileSync(new URL("../tools/web/support.js", import.meta.url), "utf8");

function host() {
    const results = [];
    const ads = [];
    const timers = new Map();
    let time = 0;
    const window = {document: {hidden: false}, LzqjHost: {
        createRewardedVideoAd(options) {
            const ad = {
                options, shows: 0,
                onClose(fn) { assert.equal(this.close, undefined); this.close = fn; },
                onError(fn) { assert.equal(this.error, undefined); this.error = fn; },
                async load() {},
                async show() { this.shows++; },
                destroy() { this.destroyed = true; }
            };
            ads.push(ad);
            return ad;
        }
    }};
    runInNewContext(source, {
        window, Date: {now: () => time},
        setTimeout(fn, delay) {
            const id = {};
            timers.set(id, {fn, delay});
            return id;
        },
        clearTimeout(id) { timers.delete(id); }
    });
    const bridge = window.LzqjSupport;
    return {
        bridge, window, results, ads, timers,
        watch: () => bridge.show(result => results.push(result)),
        advance(ms, throttled = false) {
            time += ms;
            if (!throttled) {
                for (const {fn, delay} of timers.values()) if (delay <= ms) fn();
            }
        }
    };
}

test("capability probes and ordinary browsers never create or simulate ads", async () => {
    const h = host();
    assert.equal(h.bridge.available(), true);
    assert.equal(h.bridge.cancel(), false);
    assert.equal(h.bridge.show(null), false);
    delete h.window.LzqjHost;
    assert.equal(h.bridge.available(), false);
    assert.equal(h.watch(), false);
    await idle();
    assert.deepEqual(h.ads, []);
    assert.deepEqual(h.results, []);
});

test("one explicit watch at a time, only a fully watched close earns the reward", async () => {
    const h = host();
    for (const isEnded of [undefined, false, 1, "true", true]) {
        const before = h.results.length;
        assert.equal(h.watch(), true);
        const ad = h.ads[0];
        assert.deepEqual({...ad.options}, {orientation: "landscape"});
        assert.equal(h.watch(), false);
        ad.close({isEnded: true}); // A close during loading does not belong to this view.
        await idle();
        assert.equal(h.results.length, before);
        assert.equal(ad.shows, before + 1);
        assert.equal(h.bridge.cancel(), false);
        assert.equal(h.watch(), false);
        ad.close(isEnded === undefined ? undefined : {isEnded});
        ad.close({isEnded: true});
        ad.error({errCode: "1004"});
        assert.equal(h.results.length, before);
        await idle();
        assert.equal(h.timers.size, 0);
    }
    assert.equal(h.ads.length, 1);
    assert.deepEqual(h.results, ["skipped", "skipped", "skipped", "skipped", "earned"]);
});

test("exceptions, rejected promises and errors settle once, asynchronously", async () => {
    for (const method of ["create", "load", "show", "error"]) {
        const h = host();
        const create = h.window.LzqjHost.createRewardedVideoAd;
        h.window.LzqjHost.createRewardedVideoAd = options => {
            if (method === "create") throw Error("unavailable");
            const ad = create(options);
            if (method === "error") ad.load = () => ad.error({errCode: "1004"});
            else ad[method] = () => Promise.reject({errno: "2004"});
            return ad;
        };
        assert.equal(h.watch(), true);
        assert.equal(h.watch(), false);
        assert.deepEqual(h.results, []);
        await idle();
        h.ads[0]?.close({isEnded: true});
        await idle();
        assert.deepEqual(h.results, ["failed"]);
        assert.equal(h.timers.size, 0);
    }
});

test("cancelled, expired or background loads cannot open an ad later", async () => {
    for (const reason of ["cancel", "timeout", "throttled", "hidden"]) {
        const h = host();
        let resolve;
        const create = h.window.LzqjHost.createRewardedVideoAd;
        h.window.LzqjHost.createRewardedVideoAd = options => {
            const ad = create(options);
            ad.load = () => new Promise(done => { resolve = done; });
            return ad;
        };
        assert.equal(h.watch(), true);
        if (reason === "cancel") assert.equal(h.bridge.cancel(), true);
        else if (reason === "hidden") h.window.document.hidden = true;
        else h.advance(16000, reason === "throttled");
        resolve();
        await idle();
        assert.equal(h.ads[0].shows, 0);
        assert.equal(h.ads[0].destroyed, true);
        assert.equal(h.bridge.cancel(), false);
        assert.deepEqual(h.results, reason === "cancel" ? [] : ["failed"]);
        assert.equal(h.timers.size, 0);
    }
});

test("missing close times out and late SDK events cannot pay a subsequent watch", async () => {
    const h = host();
    h.watch();
    await idle();
    const old = h.ads[0];
    h.advance(120000);
    await idle();
    assert.deepEqual(h.results, ["failed"]);
    assert.equal(old.destroyed, true);
    assert.equal(h.watch(), true);
    await idle();
    old.close({isEnded: true});
    old.error({});
    h.ads[1].close({isEnded: false});
    await idle();
    assert.deepEqual(h.results, ["failed", "skipped"]);
    assert.equal(h.timers.size, 0);
});
