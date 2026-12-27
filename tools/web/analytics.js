// Embedded only in builds with the Analytics privacy supplement.
window.LzqjMetrics = (() => {
    let manager, ready = false, stopped = false;
    const choiceKey = "lzqj.public.analytics.v1";
    function enabled() {
        try {
            return !window.LzqjWipe?.clearing && window.LzqjNotice?.privacySeen() === true &&
                window.localStorage.getItem(choiceKey) === "1";
        } catch { return false; }
    }
    function setEnabled(on) {
        if (!on) stop();
        if (window.LzqjWipe?.clearing || !window.LzqjNotice?.privacySeen()) return false;
        try {
            window.localStorage.setItem(choiceKey, on ? "1" : "0");
            if (enabled() === on) return true;
        } catch { /* Fall back to a stopped session. */ }
        stop();
        return false;
    }
    function syncChoice() { if (!enabled()) stop(); }
    const waiting = [];
    let segment, started, loaded, resultAt, reconnectAt;
    const now = () => window.performance.now();
    const seconds = () => Math.floor((now() - started) / 1000);
    function record(lz_step, lz_mode, lz_round, lz_seconds) {
        if (!manager || stopped) return;
        const props = {lz_step, lz_mode, lz_round, lz_seconds};
        if (ready) send(props);
        else if (waiting.length < 64) waiting.push(props);
    }
    function reset(s) {
        s.last = s.lastTickAt = now();
        s.frames = [];
        s.recent = [];
        s.min = null;
        s.duration = s.maxWork = s.maxDraw = s.debt = s.gap = s.stalls = 0;
    }
    // Keep the four registered Analytics properties. The versioned step is a
    // compact window summary, never a frame stream or a device identifier.
    function flush(reason) {
        const s = segment;
        if (!s || !s.frames.length || s.duration <= 0) return;
        const times = s.frames.sort((a, b) => a - b);
        const values = [s.units, s.tick, s.duration, times.length * 1000 / s.duration,
            s.min ?? -1, times[Math.ceil(times.length * .95) - 1], times[times.length - 1],
            s.stalls, s.maxWork / 1000, s.maxDraw / 1000, s.debt, s.gap];
        record(['perf1', s.scene, reason, ...values.map(Math.round)].join('_'), s.mode, s.turn, seconds());
        reset(s);
    }
    function visibility() {
        if (stopped) return;
        if (window.document.hidden) {
            flush('hide');
            resultAt = null;
        }
        if (segment) reset(segment);
        record(window.document.hidden ? 'perf1_hidden' : 'perf1_visible',
            segment?.mode ?? 'system', segment?.turn ?? 0, seconds());
    }
    function stop() {
        stopped = true;
        segment = null;
        window.document?.removeEventListener('visibilitychange', visibility);
        window.removeEventListener?.("storage", syncChoice);
        waiting.length = 0;
    }
    function send(properties) {
        if (stopped) return;
        if (!enabled()) return stop();
        try {
            manager.logEvent({
                eventName: "lz_flow", properties,
                fail(err) { console.warn("Analytics event", err?.errno); }
            });
        } catch { stop(); }
    }
    return {
        enabled, setEnabled, stop,
        loaded() {
            loaded = Math.round(now());
            if (manager) record('perf1_load_' + loaded, 'system', 0, seconds());
        },
        start(gameVersion) {
            if (stopped || manager || !enabled()) return false;
            try {
                manager = window.LzqjHost?.getAnalyticsManager?.();
                if (!manager) return false;
                started = window.performance?.now() ?? 0;
                window.document?.addEventListener('visibilitychange', visibility);
                window.addEventListener?.("storage", syncChoice);
                manager.initialize({
                    gameVersion,
                    success() {
                        ready = true;
                        waiting.splice(0).forEach(send);
                    },
                    fail(err) {
                        stop();
                        console.warn("Analytics init", err?.errno);
                    }
                });
                if (loaded !== undefined) record('perf1_load_' + loaded, 'system', 0, seconds());
                return !stopped;
            } catch { stop(); return false; }
        },
        record(lz_step, lz_mode, lz_round, lz_seconds) {
            record(lz_step, lz_mode, lz_round, lz_seconds);
            if (stopped || !manager) return;
            if (lz_step === 'settled' && resultAt?.mode === lz_mode && resultAt.turn === lz_round) {
                record('perf1_wait_' + Math.round(now() - resultAt.time), lz_mode, lz_round, seconds());
                resultAt = null;
            }
            if (lz_step === 'online_reconnecting') reconnectAt ??= now();
            if (lz_step === 'online_resumed' && reconnectAt != null)
                record('perf1_reconnect_' + Math.round(now() - reconnectAt), lz_mode, lz_round, seconds());
            if (['online_resumed','online_start','online_error','online_close'].includes(lz_step)) reconnectAt = null;
        },
        beginSample(scene, mode, turn, units) {
            if (!manager || stopped) return;
            resultAt = null;
            segment = {scene, mode, turn, units, tick: 0};
            reset(segment);
        },
        sample(tick, work, draw, debt) {
            const s = segment;
            if (!s || window.document.hidden) return;
            const t = now();
            const dt = t - s.last;
            s.last = t;
            s.frames.push(dt);
            s.duration += dt;
            if (dt > 100) s.stalls++;
            while (s.recent.length && t - s.recent[0] >= 1000) s.recent.shift();
            if (s.duration >= 1000) s.min = Math.min(s.min ?? Infinity, s.recent.length + (dt >= 1000 ? 0 : 1));
            s.recent.push(t);
            s.maxWork = Math.max(s.maxWork, work);
            s.maxDraw = Math.max(s.maxDraw, draw);
            s.debt = Math.max(s.debt, debt);
            if (s.scene === 'battle') {
                s.gap = Math.max(s.gap, t - s.lastTickAt);
                if (tick !== s.tick) s.lastTickAt = t;
            }
            s.tick = tick;
            if (s.duration >= 10000) flush('part');
        },
        endSample(reason, work, draw, tick) {
            if (!segment) return;
            segment.maxWork = Math.max(segment.maxWork, work);
            segment.maxDraw = Math.max(segment.maxDraw, draw);
            if (tick != null) segment.tick = tick;
            if (reason === 'end') resultAt = {time: now(), mode: segment.mode, turn: segment.turn};
            flush(reason);
            segment = null;
        }
    };
})();
