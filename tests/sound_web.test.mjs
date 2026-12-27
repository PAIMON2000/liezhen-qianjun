import assert from "node:assert/strict";
import {readFileSync} from "node:fs";
import {test} from "node:test";
import {setImmediate as idle} from "node:timers/promises";
import {runInNewContext} from "node:vm";

const shell = readFileSync(new URL("../tools/web/shell.html", import.meta.url), "utf8");
const script = shell.slice(shell.indexOf("window.LzqjSound ="), shell.indexOf("GODOT_CONFIG.ensureCrossOrigin"));
const pcm = Buffer.from([0, 128, 0, 64, 255, 127]).toString("base64");

// Resolve individual decodes on demand to exercise rapid scene changes.
function host({secure = false, storage = new Map(), audio = true, ios = false} = {}) {
    const events = {};
    const addEventListener = (event, handler) => { events[event] = handler; };
    const document = {hidden: false, addEventListener};
    const decodes = [], sources = [], contexts = [];
    const timers = new Map();
    let timerSerial = 0;
    const setTimeout = (handler, delay = 0) => {
        const id = ++timerSerial;
        timers.set(id, {handler, delay});
        return id;
    };
    const clearTimeout = id => timers.delete(id);
    class AudioNode {
        connect(output) { this.output = output; }
        disconnect() { this.output = null; }
    }
    class Context {
        currentTime = 1;
        state = "suspended";
        destination = {};
        resumeCalls = 0;
        failResume = false;
        constructor() { contexts.push(this); }
        get audioWorklet() { return {}; }
        async resume() {
            this.resumeCalls++;
            if (this.failResume) throw Error("interrupted");
            this.state = "running";
            this.onstatechange?.();
        }
        async suspend() {
            this.state = "suspended";
            this.onstatechange?.();
        }
        createGain() {
            const node = new AudioNode();
            node.gain = {value: 1, setTargetAtTime(target) { this.target = target; }};
            return node;
        }
        createBuffer(channels, length, rate) {
            const samples = new Float32Array(length);
            return {channels, rate, getChannelData: () => samples};
        }
        createBufferSource() {
            const node = new AudioNode();
            node.playbackRate = {};
            node.start = () => sources.push(node);
            node.stop = (at = this.currentTime) => { node.stopAt = at; };
            return node;
        }
        decodeAudioData(data) {
            return new Promise((resolve, reject) => decodes.push({data, resolve, reject}));
        }
    }
    const window = {
        isSecureContext: secure,
        AudioWorkletNode: class {},
        addEventListener,
        navigator: ios
            ? {userAgent: "iPhone", platform: "iPhone", maxTouchPoints: 5}
            : {userAgent: "TestBrowser", platform: "", maxTouchPoints: 0}
    };
    if (audio) window.AudioContext = Context;
    const config = {args: ["--golden-plain"]};
    const localStorage = {
        getItem: key => storage.get(key) ?? null,
        setItem: (key, value) => storage.set(key, value)
    };
    runInNewContext(script, {window, document, localStorage, GODOT_CONFIG: config, atob, setTimeout, clearTimeout});
    return {
        sound: window.LzqjSound, events, config, sources, decodes, document, contexts, timers,
        runNextTimer() {
            const [id, timer] = timers.entries().next().value;
            timers.delete(id);
            timer.handler();
            return timer.delay;
        }
    };
}

test("secure contexts keep the Godot effects driver, preferences survive reload and blocked storage", () => {
    const storage = new Map([["lzqj.public.cinematic", "1"]]);
    const {sound, events, config} = host({secure: true, storage});
    assert.equal(sound.fallback, false);
    assert.deepEqual(config.args, ["--golden-plain"]);
    assert.equal(typeof events.pointerdown, "function");
    assert.ok(!sound.muted() && sound.cinematic() && sound.effectsEnabled() && sound.musicEnabled());
    sound.save(true, false, true, false);
    const restored = host({storage}).sound;
    assert.ok(restored.muted() && !restored.cinematic() && restored.musicEnabled() && !restored.effectsEnabled());
    const silent = host({audio: false, storage: null}).sound;
    silent.save(false, true, false, true);
    silent.music("menu", "AQ==", 0.3);
    silent.effect("click", pcm);
    assert.ok(silent.cinematic() && !silent.musicEnabled());
});

for (const secure of [true, false]) {
    test(`music remains at 1x across speed cues and pause on ${secure ? "secure pages" : "LAN"}`, async () => {
        const {sound, events, sources, decodes} = host({secure});
        sound.music("battle", "AQ==", 0.32);
        events.pointerdown();
        assert.equal(decodes.length, 1);
        decodes[0].resolve("battle");
        await idle();
        const song = sources[0];
        for (const speed of [2, 4, 1]) {
            sound.effect("speed", pcm);
            sound.effect("clash", pcm, 1.07);
            sound.music("battle", "", 0.14);
            assert.equal(song.output.gain.target, 0.14);
            sound.music("battle", "", 0.32);
            assert.equal(song.output.gain.target, 0.32);
            assert.equal(song.playbackRate.value, 1, `music rate at ${speed}x`);
            assert.equal(song.stopAt, undefined);
        }
        assert.equal(decodes.length, 1);
        assert.equal(sources.filter(source => source.loop).length, 1);
        assert.equal(sources.length, secure ? 1 : 7);
    });
}

test("LAN caches first PCM, limits polyphony, drops disabled voices and resumes on visibility", () => {
    const {sound, events, config, sources, document} = host();
    assert.equal(sound.fallback, true);
    assert.deepEqual([...config.args], ["--golden-plain", "--audio-driver", "Dummy"]);
    sound.effect("hit", pcm);
    assert.equal(sources.length, 0);
    events.pointerup();
    for (let i = 0; i < 9; i++) sound.effect("hit", "", 1.03);
    const first = sources[0];
    assert.equal(first.buffer.rate, 24000);
    assert.equal(first.buffer.channels, 1);
    assert.deepEqual([...first.buffer.getChannelData(0)], [-1, 0.5, 32767 / 32768]);
    assert.equal(first.buffer, sources[8].buffer);
    assert.equal(first.playbackRate.value, 1.03);
    assert.equal(sources.filter(node => node.output).length, 8);
    assert.ok(first.stopAt);
    sources[1].onended();
    sound.save(false, false, true, false);
    assert.ok(sources.every(node => !node.output));
    sound.effect("hit", "");
    sound.save(false, false, true, true);
    document.hidden = true;
    events.visibilitychange();
    sound.effect("hit", "");
    assert.equal(sources.length, 9);
    document.hidden = false;
    events.visibilitychange();
    sound.effect("hit", "");
    assert.equal(sources.length, 10);
});

test("HTML lobby and replay buttons use game sounds", () => {
    const {sound, events} = host();
    const clicks = [];
    sound.onButton = back => clicks.push(back);
    for (const button of [null, {disabled: true}, {matches: () => true}, {matches: () => false}]) {
        events.click({target: {closest: () => button}});
    }
    assert.deepEqual(clicks, [true, false]);
});

test("queued song unlocks once, fades and ignores cancelled or out-of-order decodes", async () => {
    const {sound, events, sources, decodes, document} = host();
    sound.music("menu", "AQ==", 0.3);
    assert.equal(decodes.length, 0);
    events.keydown();
    sound.music("menu", "", 0.14);
    assert.equal(decodes.length, 1);
    decodes[0].resolve("menu");
    await idle();
    const menu = sources[0];
    assert.equal(menu.loop, true);
    assert.equal(menu.output.gain.target, 0.14);
    sound.music("deploy", "Ag==", 0.3);
    sound.music("battle", "Aw==", 0.3);
    decodes[2].resolve("battle");
    decodes[1].resolve("deploy");
    await idle();
    assert.deepEqual(sources.map(node => node.buffer), ["menu", "battle"]);
    assert.equal(menu.output.gain.target, 0);
    assert.ok(menu.stopAt > 1);
    menu.onended();
    assert.equal(menu.output, null);
    const bus = sources[1].output.output;
    sound.save(true);
    assert.equal(bus.gain.value, 0);
    sound.save(false);
    assert.equal(bus.gain.value, 1);
    sound.music("realm", "BA==", 0.2);
    document.hidden = true;
    events.visibilitychange();
    decodes[3].resolve("realm");
    await idle();
    assert.equal(sources.length, 2);
    document.hidden = false;
    events.visibilitychange();
    assert.equal(sources[2].buffer, "realm");
    sound.music("menu", "AQ==", 0.3);
    sound.music("", "", 0);
    decodes[4].resolve("menu");
    await idle();
    assert.equal(sources.length, 3);
    assert.equal(sources[2].stopAt, 1);
});

test("iOS uses bounded browser effects even when Godot AudioWorklet is available", () => {
    const {sound, config, events, sources} = host({secure: true, ios: true});
    assert.equal(sound.fallback, true);
    assert.deepEqual([...config.args], ["--golden-plain", "--audio-driver", "Dummy"]);
    events.pointerdown();
    for (let i = 0; i < 5000; i++) sound.effect("hit", pcm, 0.93 + i % 15 / 100);
    assert.ok(sources.filter(node => node.output).length <= 8);
    for (const source of sources) source.onended?.();
    assert.equal(sources.filter(node => node.output).length, 0);
});

test("music retries an interrupted resume and recreates an unexpectedly ended source", async () => {
    const {sound, events, sources, decodes, document, contexts, timers, runNextTimer} = host({secure: true, ios: true});
    sound.music("menu", "AQ==", 0.3);
    events.pointerdown();
    decodes[0].resolve("menu");
    await idle();
    const context = contexts[0];
    const song = sources[0];
    assert.equal(context.state, "running");

    document.hidden = true;
    events.visibilitychange();
    await idle();
    context.state = "interrupted";
    context.failResume = true;
    document.hidden = false;
    events.visibilitychange();
    await idle();
    assert.equal(context.state, "interrupted");
    assert.ok(timers.size > 0, "a rejected resume schedules another attempt");

    context.failResume = false;
    runNextTimer();
    await idle();
    assert.equal(context.state, "running");
    assert.equal(timers.size, 0);
    assert.equal(sources.filter(node => node.loop).length, 1);

    song.onended();
    await idle();
    assert.equal(sources.filter(node => node.loop).length, 2);
    assert.equal(sources[1].buffer, "menu");
    assert.equal(sources[1].output.gain.target, 0.3);

    context.state = "closed";
    events.pageshow();
    await idle();
    assert.equal(contexts.length, 2);
    assert.equal(contexts[1].state, "running");
    assert.equal(sources.filter(node => node.loop).length, 3);
    assert.equal(sources[2].buffer, "menu");
    assert.equal(decodes.length, 1, "a replacement context reuses decoded music");
});
