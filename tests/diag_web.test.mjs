import assert from "node:assert/strict";
import {readFileSync} from "node:fs";
import {test} from "node:test";
import {runInNewContext} from "node:vm";

const shell = readFileSync(new URL("../tools/web/shell.html", import.meta.url), "utf8");
const block = shell.slice(shell.indexOf("window.LzqjDiag ="), shell.indexOf("const msg = document.querySelector('#message');"));

function boot(storage = new Map(), startNow = 1_000_000, consent = true) {
    const timers = [];
    const intervals = [];
    const docListeners = new Map();
    const winListeners = new Map();
    const canvases = new Map();
    let now = startNow;
    let reloads = 0;
    const canvas = {
        listeners: {},
        addEventListener(type, fn) { this.listeners[type] = fn; }
    };
    canvases.set("canvas", canvas);
    const document = {
        hidden: false,
        listeners: docListeners,
        body: {
            children: [],
            appendChild(el) { this.children.push(el); el.parent = this; }
        },
        addEventListener(type, fn) { docListeners.set(type, fn); },
        createElement() {
            const el = {
                textContent: "",
                style: {},
                listeners: {},
                addEventListener(type, fn) { this.listeners[type] = fn; },
                remove() {
                    if (el.removed) return;
                    el.removed = true;
                    const i = document.body.children.indexOf(el);
                    if (i >= 0) document.body.children.splice(i, 1);
                }
            };
            return el;
        },
        getElementById(id) { return canvases.get(id) || null; }
    };
    const window = {
        listeners: winListeners,
        LzqjNotice: {privacySeen: () => consent},
        addEventListener(type, fn) { winListeners.set(type, fn); }
    };
    const localStorage = {
        getItem: k => storage.has(k) ? storage.get(k) : null,
        setItem: (k, v) => storage.set(k, String(v))
    };
    const location = {reload() { reloads++; }};
    const context = {
        window, document, localStorage, location,
        Date: {now: () => now},
        setTimeout(fn) { timers.push(fn); return timers.length; },
        setInterval(fn) { intervals.push(fn); return intervals.length; }
    };
    runInNewContext(block, context);
    return {
        diag: window.LzqjDiag, storage, document, window, canvas, timers, intervals,
        advance(ms) { now += ms; },
        get reloads() { return reloads; },
        runTimers() { while (timers.length) timers.shift()(); }
    };
}

test("diagnostics classifies abnormal foreground termination vs clean unload and background", () => {
    const storage = new Map();
    const first = boot(storage);
    assert.equal(first.diag.reason(), "first");
    assert.equal(first.document.body.children.length, 0);
    first.diag.beatBattle("battle:人机", 420);
    const stored = JSON.parse(storage.get("lzqj.public.diag.beat.v1"));
    assert.equal(stored.phase, "battle:人机");
    assert.equal(stored.tick, 420);

    // No unload/visibility callback ran: simulated WebContent process kill.
    const killed = boot(storage, 1_030_000);
    assert.equal(killed.diag.reason(), "process_killed");
    assert.equal(killed.document.body.children.length, 1);
    assert.match(killed.document.body.children[0].textContent, /内存超限|进程异常/);
    killed.document.body.children[0].listeners.pointerdown();
    assert.equal(killed.document.body.children.length, 0);
    const last = JSON.parse(killed.storage.get("lzqj.public.diag.last.v1"));
    assert.equal(last.reason, "process_killed");

    // Clean refresh / page close writes unload synchronously.
    killed.window.listeners.get("pagehide")({persisted: false});
    const unloaded = boot(storage, 1_040_000);
    assert.equal(unloaded.diag.reason(), "unload");
    assert.equal(unloaded.document.body.children.length, 0);

    // Backgrounded page writes hidden and later gets reclaimed by the OS.
    unloaded.document.hidden = true;
    unloaded.document.listeners.get("visibilitychange")();
    const reclaimed = boot(storage, 1_070_000);
    assert.equal(reclaimed.diag.reason(), "background");
});

test("WebGL context loss bypasses alert, reloads once and guards against reload loops", () => {
    const first = boot();
    assert.equal(first.diag.reason(), "first");
    first.canvas.listeners.webglcontextlost({preventDefault() {}});
    first.diag.glLost(); // duplicate call from loader patch must be a no-op
    first.runTimers();
    assert.equal(first.reloads, 1);

    const reloaded = boot(first.storage, 1_000_500);
    assert.equal(reloaded.diag.reason(), "gl_lost");
    // Second loss within 90s shows a manual recovery button instead of auto-looping.
    const timersBefore = reloaded.timers.length;
    reloaded.diag.glLost();
    assert.equal(reloaded.timers.length, timersBefore); // persistent banner adds no timer
    assert.equal(reloaded.reloads, 0);
    const banner = reloaded.document.body.children.at(-1);
    assert.match(banner.textContent, /点击这里重新载入/);
    banner.listeners.pointerdown();
    assert.equal(reloaded.reloads, 1);
});

test("diagnostics wait for consent and never recreate data during a wipe", () => {
    const storage = new Map([["lzqj.public.diag.beat.v1", '{"st":"hidden"}']]);
    const page = boot(storage, 1_000_000, false);
    assert.equal(page.diag.reason(), "first");
    page.diag.beatBattle("battle", 42);
    page.intervals[0]();
    page.window.listeners.get("beforeunload")();
    page.diag.glLost();
    page.runTimers();
    assert.equal(page.reloads, 0, "no reload loop without a persistent guard");
    assert.deepEqual([...storage], [["lzqj.public.diag.beat.v1", '{"st":"hidden"}']]);
    page.window.LzqjNotice.privacySeen = () => true;
    page.intervals[0]();
    assert.equal(JSON.parse(storage.get("lzqj.public.diag.beat.v1")).st, "running");
    page.window.LzqjWipe = {clearing: true};
    storage.clear();
    page.window.listeners.get("pagehide")({persisted:false});
    page.window.listeners.get("beforeunload")();
    page.intervals[0]();
    assert.equal(storage.size, 0);
});
