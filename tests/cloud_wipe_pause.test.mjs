import assert from "node:assert/strict";
import {readFileSync} from "node:fs";
import {test} from "node:test";
import {setImmediate as idle} from "node:timers/promises";
import {runInNewContext} from "node:vm";

const source = readFileSync(new URL("../tools/web/career_cloud.js", import.meta.url), "utf8");
const name = "lzqj_public_career_v1";
const snapshot = wins => ({version: 1, factions: {gaul: {wins}}, recent: []});

function host(existing = true) {
    let time = 1700000000000;
    const files = new Map();
    const jobs = new Set();
    const storage = new Map();
    const state = {
        account: "alice", reads: 0, uploads: [], deletions: [],
        payload: {profile: "alice", data: snapshot(5)},
        slot: existing ? {name, uuid: "primary", fileId: "former"} : null
    };
    const fs = {
        readFile(op) { op.success({data: files.get(op.filePath)}); },
        writeFile(op) { files.set(op.filePath, op.data); op.success(); }
    };
    function upload(op) {
        const uuid = op.archiveUUID || "created";
        const payload = JSON.parse(files.get(op.archiveFilePath));
        state.uploads.push({name: op.archiveMetaData.name, uuid, payload});
        state.payload = payload;
        state.slot = {name, uuid, fileId: "file-" + state.uploads.length};
        op.success({uuid, fileId: state.slot.fileId});
    }
    const api = {
        getArchiveList(op) {
            state.reads++;
            op.success({saves: state.slot ? [state.slot] : []});
        },
        getArchiveData(op) {
            files.set("hostfile://tmp", JSON.stringify(state.payload));
            op.success({filePath: "hostfile://tmp"});
        },
        deleteArchive(op) {
            state.deletions.push(op.archiveUUID);
            state.slot = null;
            op.success({});
        },
        createArchive: upload,
        updateArchive: upload
    };
    const window = {
        localStorage: {
            getItem: k => storage.get(k) ?? null,
            setItem: (k, v) => storage.set(k, String(v)),
            removeItem: k => storage.delete(k)
        },
        LzqjHost: {getCloudSaveManager: () => api, getFileSystemManager: () => fs, env: {USER_DATA_PATH: "hostfile://usr"}},
        LzqjRanks: {verify: async profile => state.account === profile}
    };
    runInNewContext(source, {
        window,
        Date: {now: () => time},
        setTimeout(fn, ms) {
            const task = {fn, at: time + ms};
            jobs.add(task);
            return task;
        },
        clearTimeout(task) { jobs.delete(task); }
    });
    const cloud = window.LzqjCloud;
    async function advance(ms = 0) {
        const end = time + ms;
        await idle();
        while (jobs.size) {
            const job = [...jobs].sort((a, b) => a.at - b.at)[0];
            if (job.at > end) break;
            time = job.at;
            jobs.delete(job);
            job.fn();
            await idle();
        }
        time = end;
        return JSON.parse(cloud.poll());
    }
    return {cloud, state, advance, window};
}

test("wiping cloud pauses auto sync across restarts so local data cannot recreate it", async () => {
    const {cloud, state, advance} = host(true);
    cloud.start("alice");
    await advance();
    cloud.wipe("alice");
    assert.deepEqual(await advance(), []);
    assert.equal(cloud.wipeStatus(), "done");
    assert.equal(cloud.paused("alice"), true);
    assert.equal(cloud.paused("bob"), false);
    assert.equal(state.slot, null);

    const readsBefore = state.reads;
    cloud.start("alice");
    const events = await advance();
    assert.deepEqual(events, [{type: "cloud_paused", profile: "alice"}]);
    assert.equal(state.reads, readsBefore, "paused start must not list cloud archives");

    cloud.save("alice", JSON.stringify(snapshot(9)));
    await advance(61000);
    assert.equal(state.uploads.length, 0, "paused session must never create/update archives");
    assert.equal(state.slot, null);
});

test("resume clears pause and synchronizes again only after user action", async () => {
    const {cloud, state, advance} = host(true);
    cloud.wipe("alice");
    await advance();
    assert.equal(cloud.wipeStatus(), "done");
    cloud.start("alice");
    await advance();
    assert.equal(state.reads, 1, "initial archive list before pause only");

    cloud.resume("alice");
    assert.equal(cloud.paused("alice"), false);
    assert.deepEqual(await advance(), [{type: "remote", profile: "alice", data: {}}]);
    cloud.save("alice", JSON.stringify(snapshot(7)));
    await advance();
    assert.equal(state.uploads.length, 1, "resumed sync uploads normally");
    assert.equal(state.slot !== null, true);
});

test("cloud wipe must not delete after switching accounts", async () => {
    const {cloud, state, advance} = host(true);
    cloud.start("alice");
    await advance();
    state.account = "bob";
    cloud.wipe("alice");
    await advance();
    assert.equal(cloud.wipeStatus(), "error");
    assert.deepEqual(state.deletions, []);
});

for (const failure of ["blocked", "missing", "silent"]) {
    test("cloud wipe refuses deletion without durable pause: " + failure, async () => {
        const {cloud, state, advance, window} = host(true);
        if (failure === "missing") delete window.localStorage;
        else window.localStorage.setItem = () => {
            if (failure === "blocked") throw new Error("storage unavailable");
        };
        cloud.wipe("alice");
        await advance();
        assert.equal(cloud.wipeStatus(), "storage");
        assert.ok(state.slot);
        assert.deepEqual(state.deletions, []);
        assert.equal(state.uploads.length, 0);
    });
}
