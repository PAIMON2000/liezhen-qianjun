import assert from "node:assert/strict";
import {readFileSync} from "node:fs";
import {test} from "node:test";
import {runInNewContext} from "node:vm";

const source = readFileSync(new URL("../tools/web/keep_screen.js", import.meta.url), "utf8");

function eventTarget(extra = {}) {
    const listeners = new Map();
    return {
        ...extra,
        addEventListener(type, fn) {
            if (!listeners.has(type)) listeners.set(type, []);
            listeners.get(type).push(fn);
        },
        dispatch(type, event = {}) {
            for (const fn of listeners.get(type) || []) fn(event);
        },
    };
}

function fakeSentinel() {
    const target = eventTarget({
        released: false,
        releaseCalls: 0,
        release() {
            this.releaseCalls++;
            if (this.released) return Promise.resolve();
            this.released = true;
            this.dispatch("release");
            return Promise.resolve();
        },
    });
    return target;
}

function harness({LzqjHost = true, wake = true, hostThrows = false, hostFails = false, rejectWake = false} = {}) {
    const state = {
        hidden: false,
        visibilityState: "visible",
        hostCalls: [],
        wakeCalls: [],
        pendingWake: [],
        sentinels: [],
    };
    const win = eventTarget();
    if (LzqjHost) {
        win.LzqjHost = {
            setKeepScreenOn(opts) {
                if (hostThrows) throw Error("unsupported");
                state.hostCalls.push(opts.keepScreenOn);
                if (hostFails) opts.fail?.({errMsg: "unsupported"});
            },
        };
    }
    const doc = eventTarget();
    Object.defineProperties(doc, {
        hidden: {get: () => state.hidden},
        visibilityState: {get: () => state.visibilityState},
    });
    const nav = wake ? {
        wakeLock: {
            request(type) {
                state.wakeCalls.push(type);
                if (rejectWake) return Promise.reject(Error("denied"));
                return new Promise(resolve => state.pendingWake.push(resolve));
            },
        },
    } : {};
    const sandbox = {window: win, document: doc, navigator: nav};
    const createKeepScreen = runInNewContext(source + "\ncreateKeepScreen", sandbox);
    function setHidden(hidden) {
        state.hidden = hidden;
        state.visibilityState = hidden ? "hidden" : "visible";
        doc.dispatch("visibilitychange");
    }
    async function flush() {
        await new Promise(resolve => setImmediate(resolve));
    }
    async function resolveNextWake() {
        const resolve = state.pendingWake.shift();
        assert.ok(resolve, "expected a pending wake lock request");
        const sentinel = fakeSentinel();
        state.sentinels.push(sentinel);
        resolve(sentinel);
        await flush();
        return sentinel;
    }
    return {win, doc, state, setHidden, flush, resolveNextWake, make: () => createKeepScreen()};
}

test("enables both platform and browser keep-on during a session and releases both on close", async () => {
    const h = harness();
    const keep = h.make();
    assert.equal(keep.active(), false);
    keep.set(true);
    assert.equal(keep.active(), true);
    assert.deepEqual(h.state.hostCalls, [true]);
    assert.deepEqual(h.state.wakeCalls, ["screen"]);
    const lock = await h.resolveNextWake();
    assert.equal(lock.released, false);

    keep.set(false);
    await h.flush();
    assert.equal(keep.active(), false);
    assert.deepEqual(h.state.hostCalls, [true, false]);
    assert.equal(lock.released, true);
});

test("repeated enable is idempotent and never stacks wake lock requests", async () => {
    const h = harness();
    const keep = h.make();
    keep.set(true);
    keep.set(true);
    assert.equal(h.state.hostCalls.length, 1);
    assert.equal(h.state.wakeCalls.length, 1);
    const lock = await h.resolveNextWake();
    keep.set(true);
    h.win.dispatch("focus");
    assert.equal(h.state.hostCalls.length, 1);
    assert.equal(h.state.wakeCalls.length, 1);
    assert.equal(lock.releaseCalls, 0);
});

test("a wake lock resolving after close is released immediately instead of sticking on", async () => {
    const h = harness();
    const keep = h.make();
    keep.set(true);
    keep.set(false);
    const lock = await h.resolveNextWake();
    assert.equal(lock.released, true);
    assert.equal(lock.releaseCalls, 1);
    assert.deepEqual(h.state.hostCalls, [true, false]);
});

test("backgrounding releases the browser lock and foreground re-asserts both APIs", async () => {
    const h = harness();
    const keep = h.make();
    keep.set(true);
    const first = await h.resolveNextWake();

    h.setHidden(true);
    await h.flush();
    assert.equal(first.released, true);
    assert.deepEqual(h.state.hostCalls, [true]);

    h.setHidden(false);
    const second = await h.resolveNextWake();
    assert.equal(h.state.wakeCalls.length, 2);
    assert.deepEqual(h.state.hostCalls, [true, true], "re-assert platform switch on foreground");
    assert.equal(second.released, false);

    h.win.dispatch("pageshow");
    await h.flush();
    assert.equal(h.state.wakeCalls.length, 2, "pageshow does not double-request a held lock");
});

test("an unexpected browser release while visible re-acquires, but not after close or pagehide", async () => {
    const h = harness();
    const keep = h.make();
    keep.set(true);
    const first = await h.resolveNextWake();

    first.dispatch("release");
    assert.equal(h.state.wakeCalls.length, 2, "unexpected OS release re-acquires while active");
    const second = await h.resolveNextWake();

    h.win.dispatch("pagehide");
    await h.flush();
    assert.equal(second.released, true);
    second.dispatch("release");
    keep.set(false);
    assert.equal(h.state.wakeCalls.length, 2);
});

test("works with only platform API or only browser Wake Lock or neither without throwing", async () => {
    const hostOnly = harness({wake: false});
    const hostKeep = hostOnly.make();
    hostKeep.set(true);
    hostKeep.set(false);
    assert.deepEqual(hostOnly.state.hostCalls, [true, false]);

    const wakeOnly = harness({LzqjHost: false});
    const wakeKeep = wakeOnly.make();
    wakeKeep.set(true);
    await wakeOnly.resolveNextWake();
    wakeKeep.set(false);
    await wakeOnly.flush();

    const neither = harness({LzqjHost: false, wake: false});
    const bare = neither.make();
    bare.set(true);
    hHideAndShow(neither, bare);
    bare.set(false);

    const throwing = harness({hostThrows: true, rejectWake: true});
    const resilient = throwing.make();
    resilient.set(true);
    await throwing.flush();
    assert.equal(throwing.state.wakeCalls.length, 1);
    throwing.win.dispatch("focus");
    await throwing.flush();
    assert.equal(throwing.state.wakeCalls.length, 2, "rejected wake request can retry on focus");
    resilient.set(false);
});

function hHideAndShow(h, keep) {
    h.setHidden(true);
    h.setHidden(false);
    assert.equal(keep.active(), true);
}

test("platform fail callback does not break wake lock or block later retries", async () => {
    const h = harness({hostFails: true});
    const keep = h.make();
    keep.set(true);
    await h.resolveNextWake();
    assert.deepEqual(h.state.hostCalls, [true]);
    h.win.dispatch("focus");
    assert.deepEqual(h.state.hostCalls, [true, true], "failed platform call can retry on foreground");
    keep.set(false);
    assert.deepEqual(h.state.hostCalls, [true, true, false]);
});

test("versus.js and build.py inline keep_screen without leftover placeholders or syntax errors", () => {
    const versus = readFileSync(new URL("../tools/web/versus.js", import.meta.url), "utf8");
    const transport = readFileSync(new URL("../tools/web/host_transport.js", import.meta.url), "utf8");
    const readyRoom = readFileSync(new URL("../tools/web/ready_room.js", import.meta.url), "utf8");
    const buildPy = readFileSync(new URL("../tools/web/build.py", import.meta.url), "utf8");

    assert.match(buildPy, /versus\.replace\("\/\*@@KEEPSCREEN@@\*\/", read\(HERE \/ "keep_screen\.js"\)\)/);
    assert.match(buildPy, /RULESET_SCRIPTS = \[[^\]]*"keep_screen\.js"/);

    const assembled = versus
        .replace("/*@@HOSTTRANSPORT@@*/", transport)
        .replace("/*@@READYROOM@@*/", readyRoom)
        .replace("/*@@KEEPSCREEN@@*/", source)
        .replace("@@VERSION@@", "0.0.0-test")
        .replace("@@RULESET@@", "testrules")
        .replace("@@BUILD@@", "testbuild")
        .replace("/*@@FACTIONS@@*/[]", "[]");
    assert.doesNotMatch(assembled, /@@(KEEPSCREEN|HOSTTRANSPORT|READYROOM|VERSION|RULESET|BUILD|FACTIONS)@@/);
    new Function("window", "document", assembled);
    assert.match(versus, /keepScreen\.set\(true\);/);
    assert.match(versus, /keepScreen\.set\(false\);/);
});
