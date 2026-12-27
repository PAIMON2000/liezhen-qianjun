import assert from "node:assert/strict";
import {readFileSync} from "node:fs";
import {test} from "node:test";
import {runInNewContext} from "node:vm";

const shell = readFileSync(new URL("../tools/web/shell.html", import.meta.url), "utf8");
const source = shell.slice(shell.indexOf("window.LzqjCareerStore ="), shell.indexOf("// Classify the previous page lifetime on boot"));

function boot({native = true, list = true, host = new Map(), browser = new Map()} = {}) {
    const state = {reloaded: 0, databases: []};
    const LzqjHost = native ? {
        getStorageSync: key => host.get(key),
        setStorageSync: (key, text) => host.set(key, text),
        removeStorageSync: key => host.delete(key),
        ...(list ? {getStorageInfoSync: () => ({keys: [...host.keys()]})} : {})
    } : undefined;
    const localStorage = {
        get length() { return browser.size; },
        key: i => [...browser.keys()][i],
        getItem: key => browser.get(key) ?? null,
        setItem: (key, text) => browser.set(key, text),
        removeItem: key => browser.delete(key)
    };
    const window = {LzqjHost};
    runInNewContext(source, {
        window, localStorage, location: {reload() { state.reloaded++; }},
        indexedDB: {deleteDatabase(name) { state.databases.push(name); }}
    });
    return {state, host, browser, LzqjHost, localStorage, wipe: window.LzqjWipe, store: window.LzqjCareerStore, maps: window.LzqjCustomMaps};
}

const foreign = [
    ["other.counter", "12"], ["lzqj.career.v1.offline", "not-public"],
    ["lzqj.publicity.v1", "unrelated"], ["lzqj_public", "unrelated"]
];

test("wipe removes only public host and browser entries and never opens shared Godot storage", () => {
    assert.match(shell, /GODOT_CONFIG\.persistentPaths\s*=\s*\[\]/);
    const host = new Map([...foreign, ["lzqj.public.reports.v1", "report"]]);
    const browser = new Map([...foreign, ["lzqj.public.privacy.v7", "1"], ["lzqj.public.sound.muted", "1"]]);
    const {wipe, store, maps, state} = boot({host, browser});
    store.save("offline", "career");
    store.save("honors.v1.offline", "honors");
    maps.save("map");
    assert.equal(wipe.local(), true);
    assert.deepEqual([...host], foreign);
    assert.deepEqual([...browser], foreign);
    assert.equal(wipe.clearing, true);
    assert.deepEqual(state, {reloaded: 1, databases: []});
});

test("browser-only wipe removes all adjacent keys and leaves other applications intact after reload", () => {
    const browser = new Map(foreign);
    const first = boot({native: false, browser});
    first.store.save("offline", "new");
    first.store.save("realm-1", "campaign");
    first.maps.save("map");
    assert.equal(first.wipe.local(), true);
    assert.deepEqual([...browser], foreign);
    const next = boot({native: false, browser});
    assert.equal(next.store.load("offline"), "");
    assert.equal(next.store.load("realm-1"), "");
    assert.equal(next.maps.load(), "");
});

test("without host enumeration a durable index tracks slots across restarts", () => {
    const host = new Map(foreign);
    const first = boot({host, list: false});
    first.store.save("realm-0", "world");
    first.store.save("a".repeat(64), "account");
    first.maps.save("maps");
    const next = boot({host, list: false});
    assert.equal(next.store.load("realm-0"), "world");
    assert.equal(next.wipe.local(), true);
    assert.deepEqual([...host], foreign);
});

test("missing or malformed key lists and failed host removals cannot report success", () => {
    for (const failure of [{getStorageInfoSync: () => ({})}, {removeStorageSync: null},
        {removeStorageSync: () => { throw Error("locked"); }}]) {
        const {LzqjHost, store, wipe, state} = boot();
        store.save("offline", "keep");
        Object.assign(LzqjHost, failure);
        assert.equal(wipe.local(), false);
        assert.equal(store.load("offline"), "keep");
        assert.equal(state.reloaded, 0);
    }
});

test("blocked browser storage returns failure and leaves unrelated data untouched", () => {
    const {browser, localStorage, wipe, state} = boot({browser: new Map([...foreign, ["lzqj.public.sound.music", "0"]])});
    localStorage.removeItem = () => { throw Error("locked"); };
    assert.equal(wipe.local(), false);
    assert.deepEqual([...browser].slice(0, foreign.length), foreign);
    assert.equal(state.reloaded, 0);
});

test("a malformed host index cannot authorize deletion of a different app's key", () => {
    const host = new Map([...foreign, ["lzqj.public.slots.v1", JSON.stringify([null, "other.counter"])]]);
    const {wipe, state} = boot({host, list: false});
    assert.equal(wipe.local(), false);
    assert.equal(state.reloaded, 0);
    assert.deepEqual([...host].slice(0, foreign.length), foreign);
});
