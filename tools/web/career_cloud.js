// One platform archive per account. Godot decides which career snapshot to keep.
window.LzqjCloud = (() => {
    const slot = "lzqj_public_career_v1";
    const interval = 61000;
    const queue = [];
    let active;
    let nextUpload = 0;

    function report(s, type, data) {
        if (active === s) queue.push({type, profile: s.profile, data});
    }

    function call(s, api, method, options = {}) {
        return new Promise((resolve, reject) => {
            if (s !== active) return reject();
            const timer = setTimeout(reject, 15000);
            const success = res => {
                clearTimeout(timer);
                if (s === active) resolve(res);
                else reject();
            };
            const fail = err => {
                clearTimeout(timer);
                reject(err);
            };
            try {
                api[method]({...options, success, fail});
            } catch (err) {
                fail(err);
            }
        });
    }

    // One-shot calls with no active session, used by the settings page wipe.
    function callFree(api, method, options = {}) {
        return new Promise((resolve, reject) => {
            const timer = setTimeout(reject, 15000);
            const success = res => {
                clearTimeout(timer);
                resolve(res);
            };
            const fail = err => {
                clearTimeout(timer);
                reject(err);
            };
            try {
                api[method]({...options, success, fail});
            } catch (err) {
                fail(err);
            }
        });
    }

    async function check(s) {
        if (s !== active || !await window.LzqjRanks.verify(s.profile) || s !== active) {
            throw Error("account");
        }
    }

    function version(archive) {
        if (!archive?.uuid || !archive.fileId) throw Error("invalid archive");
        return {uuid: archive.uuid, fileId: archive.fileId};
    }

    async function current(s) {
        const {saves} = await call(s, s.cloud, "getArchiveList");
        const slots = saves.filter(item => item.name === slot);
        if (slots.length > 1) throw Error("conflict");
        return slots[0] || null;
    }

    function validate(data) {
        if (data?.version !== 1 || !data.factions || typeof data.factions !== "object"
            || Array.isArray(data.factions) || !Array.isArray(data.recent)) throw Error("invalid data");
        return data;
    }

    function failed(s, err) {
        s.ready = false;
        report(s, err?.message === "conflict" || err?.errno === 400002 ? "conflict" : "cloud_error");
    }

    function pausedKey(profile) {
        return "lzqj.public.cloud.paused." + profile;
    }

    function isPaused(profile) {
        try { return !window.localStorage || window.localStorage.getItem(pausedKey(profile)) === "1"; }
        catch { return true; }
    }

    function setPaused(profile, value) {
        try {
            const storage = window.localStorage;
            if (!storage) return false;
            const key = pausedKey(profile);
            if (value) storage.setItem(key, "1");
            else storage.removeItem(key);
            return storage.getItem(key) === (value ? "1" : null);
        } catch { return false; }
    }

    async function start(profile) {
        clearTimeout(active?.timer);
        queue.length = 0;
        const s = active = {profile};
        const LzqjHost = window.LzqjHost;
        if (!LzqjHost?.getCloudSaveManager || !LzqjHost.getFileSystemManager || !LzqjHost.env?.USER_DATA_PATH) {
            return report(s, "cloud_off");
        }
        if (isPaused(profile)) return report(s, "cloud_paused");
        try {
            await check(s);
            s.cloud = LzqjHost.getCloudSaveManager();
            s.fs = LzqjHost.getFileSystemManager();
            s.path = LzqjHost.env.USER_DATA_PATH + "/" + slot + "_" + profile + ".json";
            const archive = await current(s);
            let data = {};
            if (archive) {
                s.base = version(archive);
                const {filePath} = await call(s, s.cloud, "getArchiveData", {
                    archiveUUID: s.base.uuid, archiveFileId: s.base.fileId
                });
                const file = await call(s, s.fs, "readFile", {filePath, encoding: "utf8"});
                const payload = JSON.parse(file.data);
                if (payload.profile !== profile) throw Error("conflict");
                data = validate(payload.data);
                // Also respect a recent upload after a reload or device change.
                const modified = Number(archive.modifiedTime) * 1000;
                if (modified > 0 && modified <= Date.now()) nextUpload = Math.max(nextUpload, modified + interval);
            }
            s.ready = true;
            report(s, "remote", data);
        } catch (err) {
            failed(s, err);
        }
    }

    function schedule(s) {
        if (s !== active || s.busy || !s.pending || !s.ready) return;
        clearTimeout(s.timer);
        s.timer = setTimeout(() => flush(s), Math.max(0, nextUpload - Date.now()));
    }

    async function flush(s) {
        if (s !== active || !s.ready) return;
        s.busy = true;
        const data = s.pending;
        s.pending = null;
        try {
            await check(s);
            await call(s, s.fs, "writeFile", {filePath: s.path, data, encoding: "utf8"});
            // platform updates by UUID, with no conditional write option. Re-read the
            // file ID just before uploading, including when we expect an empty slot.
            const [remote] = await Promise.all([current(s), check(s)]);
            if (remote) version(remote);
            if (remote?.uuid !== s.base?.uuid || remote?.fileId !== s.base?.fileId) throw Error("conflict");
            const params = {
                archiveFilePath: s.path,
                archiveMetaData: {name: remote?.name || slot, summary: "功勋录"}
            };
            if (s.base) params.archiveUUID = s.base.uuid;
            nextUpload = Date.now() + interval;
            const result = await call(s, s.cloud, s.base ? "updateArchive" : "createArchive", params);
            if (s.base && s.base.uuid !== result.uuid) throw Error("conflict");
            s.base = version(result);
            s.retried = false;
            if (!s.pending) report(s, "stored");
        } catch (err) {
            if (err?.errno === 400001 && !s.retried) {
                s.retried = true;
                s.pending = s.pending || data;
                nextUpload = Date.now() + interval;
            } else {
                failed(s, err);
            }
        } finally {
            s.busy = false;
            schedule(s);
        }
    }

    function save(profile, raw) {
        const s = active;
        if (!s?.ready || profile !== s.profile || isPaused(profile)) return;
        try {
            s.pending = JSON.stringify({profile, data: validate(JSON.parse(raw))});
            schedule(s);
        } catch (err) {
            failed(s, err);
        }
    }

    // The settings page delete entry. Stops the live session for the profile,
    // removes the cloud archive, pauses auto sync, and reports the result.
    let wipeResult = "";
    async function wipe(profile) {
        wipeResult = "wiping";
        if (active?.profile === profile) {
            clearTimeout(active.timer);
            active = null;
        }
        queue.length = 0;
        const LzqjHost = window.LzqjHost;
        if (!LzqjHost?.getCloudSaveManager) {
            wipeResult = "unsupported";
            return;
        }
        try {
            if (!profile || !await window.LzqjRanks.verify(profile)) throw Error("account");
            const cloud = LzqjHost.getCloudSaveManager();
            const {saves} = await callFree(cloud, "getArchiveList");
            const found = saves.filter(item => item.name === slot);
            if (found.length > 1 || (found.length && !found[0].uuid)) throw Error("conflict");
            if (!await window.LzqjRanks.verify(profile)) throw Error("account");
            // Never delete an archive if a restart could silently re-enable uploads.
            if (!setPaused(profile, true)) {
                wipeResult = "storage";
                return;
            }
            if (found.length && typeof cloud.deleteArchive === "function") {
                for (const item of found) {
                    await callFree(cloud, "deleteArchive", {archiveUUID: item.uuid});
                }
            } else if (found.length) {
                // Hosts without deleteArchive only accept an empty overwrite.
                if (!LzqjHost.getFileSystemManager || !LzqjHost.env?.USER_DATA_PATH) throw Error("unsupported");
                const path = LzqjHost.env.USER_DATA_PATH + "/" + slot + "_wipe.json";
                const empty = JSON.stringify({profile, data: {version: 1, factions: {}, recent: []}});
                await callFree(LzqjHost.getFileSystemManager(), "writeFile", {filePath: path, data: empty, encoding: "utf8"});
                const params = {archiveFilePath: path, archiveMetaData: {name: found[0]?.name || slot, summary: "功勋录"}};
                if (found[0]?.uuid) params.archiveUUID = found[0].uuid;
                if (!await window.LzqjRanks.verify(profile)) throw Error("account");
                await callFree(cloud, "updateArchive", params);
            }
            wipeResult = "done";
        } catch (err) {
            wipeResult = err?.message === "unsupported" ? "unsupported" : "error";
        }
    }

    return {
        start(profile) { void start(profile); },
        save,
        poll: () => JSON.stringify(queue.splice(0)),
        wipe(profile) { wipeResult = "wiping"; void wipe(profile); },
        wipeStatus: () => wipeResult,
        paused: profile => isPaused(profile),
        resume(profile) {
            setPaused(profile, false);
            return start(profile);
        }
    };
})();
