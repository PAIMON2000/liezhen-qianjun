// H5 rewarded video. Godot owns the confirmation screen and cosmetic reward.
window.LzqjSupport = (() => {
    const loadLimit = 15000;
    const closeLimit = 120000;
    let video;
    let active;

    function available() {
        return typeof window.LzqjHost?.createRewardedVideoAd === "function";
    }

    function finish(request, result) {
        if (request.done) return;
        request.done = true;
        clearTimeout(request.timer);
        if ((result === "failed" || result === "cancelled") && video) {
            // Close events have no request ID. Retire a failed/timed-out instance
            // before accepting another watch so its late events cannot pay out.
            const old = video;
            video = null;
            try {
                old.ad.offClose?.(old.close);
                old.ad.offError?.(old.error);
                old.ad.destroy?.();
            } catch { /* Older hosts may not support disposal. */ }
        }
        // Even a synchronous SDK exception must not re-enter the Godot caller.
        if (result === "cancelled") active = null;
        else Promise.resolve().then(() => {
            active = null;
            request.callback(result);
        });
    }

    function getAd() {
        if (video) return video.ad;
        const ad = window.LzqjHost.createRewardedVideoAd({orientation: "landscape"});
        const entry = video = {ad};
        entry.close = result => {
            if (video !== entry || !active?.showing) return;
            finish(active, result?.isEnded === true ? "earned" : "skipped");
        };
        entry.error = () => {
            if (video === entry && active) finish(active, "failed");
        };
        ad.onClose(entry.close);
        ad.onError(entry.error);
        return ad;
    }

    async function play(request) {
        const fail = () => finish(request, "failed");
        try {
            const deadline = Date.now() + loadLimit;
            request.timer = setTimeout(fail, loadLimit);
            const ad = getAd();
            if (request.done) return;
            await ad.load();
            // Background WebViews may delay the timeout until after load resolves.
            if (request.done || Date.now() >= deadline || window.document?.hidden) return fail();
            clearTimeout(request.timer);
            request.timer = setTimeout(fail, closeLimit);
            request.showing = true;
            await ad.show();
        } catch {
            fail();
        }
    }

    function show(callback) {
        if (active || !available() || typeof callback !== "function") return false;
        active = {callback};
        void play(active);
        return true;
    }

    function cancel() {
        if (!active || active.done || active.showing) return false;
        finish(active, "cancelled");
        return true;
    }

    return {available, show, cancel};
})();
