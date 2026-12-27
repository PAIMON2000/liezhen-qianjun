// Holds the screen awake while an online session is open. platform's host switch
// works inside its WebView; plain browsers use the Screen Wake Lock API.
// Wake locks are dropped by the OS when backgrounded, so re-acquire on return.
function createKeepScreen() {
    let wanted = false, hostApplied = null, sentinel = null, requesting = false;

    const hidden = () => typeof document !== "undefined"
        && (document.hidden || document.visibilityState === "hidden");

    function applyHost(force = false) {
        const LzqjHost = typeof window !== "undefined" ? window.LzqjHost : null;
        if (typeof LzqjHost?.setKeepScreenOn !== "function") return;
        if (hostApplied === wanted && !force) return;
        hostApplied = wanted;
        try {
            LzqjHost.setKeepScreenOn({
                keepScreenOn: wanted,
                fail: () => { hostApplied = null; },
            });
        } catch {
            hostApplied = null;
        }
    }

    function releaseLock() {
        const current = sentinel;
        sentinel = null;
        if (current) {
            try { Promise.resolve(current.release()).catch(() => {}); } catch {}
        }
    }

    function acquireLock() {
        if (!wanted || sentinel || requesting || hidden()) return;
        if (typeof navigator === "undefined" || typeof navigator.wakeLock?.request !== "function") return;
        requesting = true;
        let pending;
        try {
            pending = navigator.wakeLock.request("screen");
        } catch {
            requesting = false;
            return;
        }
        Promise.resolve(pending).then(value => {
            requesting = false;
            if (!value || !wanted || hidden()) {
                try { value?.release?.(); } catch {}
                return;
            }
            releaseLock();
            sentinel = value;
            value.addEventListener?.("release", () => {
                if (sentinel !== value) return;
                sentinel = null;
                acquireLock();
            });
        }).catch(() => {
            requesting = false;
        });
    }

    function onVisible() {
        if (!wanted || hidden()) return;
        applyHost(true);
        acquireLock();
    }

    if (typeof document !== "undefined" && typeof document.addEventListener === "function") {
        document.addEventListener("visibilitychange", () => {
            if (hidden()) releaseLock();
            else onVisible();
        });
    }
    if (typeof window !== "undefined" && typeof window.addEventListener === "function") {
        window.addEventListener("pageshow", onVisible);
        window.addEventListener("focus", () => {
            if (!wanted || hidden()) return;
            applyHost();
            acquireLock();
        });
        window.addEventListener("pagehide", releaseLock);
    }

    return {
        set(next) {
            wanted = Boolean(next);
            if (wanted) {
                applyHost();
                acquireLock();
            } else {
                releaseLock();
                applyHost();
            }
        },
        active: () => wanted,
    };
}
