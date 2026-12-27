import assert from "node:assert/strict";
import {readFileSync} from "node:fs";
import {test} from "node:test";
import {setImmediate as idle} from "node:timers/promises";
import {runInNewContext} from "node:vm";

const source = readFileSync(new URL("../tools/web/career_cloud.js", import.meta.url), "utf8");
const name = "lzqj_public_career_v1";
const snapshot = wins => ({version: 1, factions: {gaul: {wins}}, recent: []});
const archive = {name, uuid: "primary", fileId: "former"};

function host(existing = false) {
    let time = 1700000000000;
    const files = new Map();
    const jobs = new Set();
    const state = {
        account: "alice", reads: 0, uploads: [],
        payload: {profile: "alice", data: snapshot(5)},
        slot: existing ? {...archive} : null
    };
    const fs = {
        readFile(op) { op.success({data: files.get(op.filePath)}); },
        writeFile(op) { files.set(op.filePath, op.data); op.success(); }
    };
    function upload(op) {
        const uuid = op.archiveUUID || "created";
        const payload = JSON.parse(files.get(op.archiveFilePath));
        state.uploads.push({name: op.archiveMetaData.name, uuid, payload, time});
        state.payload = payload;
        state.slot = {name, uuid, fileId: "file-" + state.uploads.length};
        op.success({uuid, fileId: state.slot.fileId});
    }
    const api = {
        getArchiveList(op) {
            state.reads++;
            const saves = [{name: "unrelated", uuid: "other", fileId: "untouched"}];
            if (state.slot) saves.push(state.slot);
            op.success({saves});
        },
        getArchiveData(op) {
            if (op.archiveUUID !== state.slot.uuid || op.archiveFileId !== state.slot.fileId) {
                return op.fail({errno: 400002});
            }
            files.set("hostfile://tmp", JSON.stringify(state.payload));
            op.success({filePath: "hostfile://tmp"});
        },
        createArchive: upload, updateArchive: upload
    };
    const window = {
        localStorage: {getItem: () => null},
        LzqjHost: {getCloudSaveManager: () => api, getFileSystemManager: () => fs, env: {USER_DATA_PATH: "hostfile://usr"}},
        LzqjRanks: {verify: async profile => state.account === profile}
    };
    // Keep the one-minute quota and 15-second callback timeouts deterministic.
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
    function save(n) {
        cloud.save("alice", JSON.stringify(snapshot(n)));
    }
    return {state, window, api, cloud, save, advance};
}

test("first save creates only our slot and successive snapshots coalesce to one update after 61s", async () => {
    const {cloud, state, save, advance} = host();
    cloud.start("alice");
    assert.deepEqual(await advance(), [{type: "remote", profile: "alice", data: {}}]);
    save(2);
    assert.deepEqual(await advance(), [{type: "stored", profile: "alice"}]);
    assert.equal(state.uploads[0].name, name);
    assert.equal(state.uploads[0].uuid, "created");
    assert.deepEqual(state.uploads[0].payload, {profile: "alice", data: snapshot(2)});
    save(3);
    save(4);
    assert.deepEqual(await advance(60999), []);
    assert.equal(state.uploads.length, 1);
    assert.deepEqual(await advance(1), [{type: "stored", profile: "alice"}]);
    assert.equal(state.uploads[1].uuid, "created");
    assert.equal(state.uploads[1].time - state.uploads[0].time, 61000);
    cloud.start("alice");
    assert.deepEqual(await advance(), [{type: "remote", profile: "alice", data: snapshot(4)}]);
});

test("read existing archive, then refuse to overwrite another device's changed, deleted or newly created slot", async () => {
    for (const changed of [null, {...archive, fileId: "changed"}, {...archive, uuid: "changed"}, archive]) {
        const existing = changed !== archive;
        const {cloud, state, save, advance} = host(existing);
        cloud.start("alice");
        assert.deepEqual(await advance(), [{type: "remote", profile: "alice", data: existing ? snapshot(5) : {}}]);
        state.slot = changed;
        save(6);
        assert.deepEqual(await advance(), [{type: "conflict", profile: "alice"}]);
        save(7);
        assert.deepEqual(await advance(80000), []);
        assert.equal(state.uploads.length, 0);
    }
});

test("unsupported host, malformed data and mismatched owner do not enable writes", async () => {
    for (const expected of ["cloud_off", "cloud_error", "conflict"]) {
        const {cloud, window, state, save, advance} = host(true);
        if (expected === "cloud_off") delete window.LzqjHost;
        if (expected === "cloud_error") state.payload.data = {version: 2};
        if (expected === "conflict") state.payload.profile = "bob";
        cloud.start("alice");
        assert.deepEqual(await advance(), [{type: expected, profile: "alice"}]);
        save(7);
        await advance();
        assert.equal(state.uploads.length, 0);
    }
});

test("recheck profiles before upload and cancel delayed writes when the active profile changes", async () => {
    const {cloud, state, save, advance} = host();
    cloud.start("alice");
    await advance();
    save(1);
    state.account = "bob";
    assert.deepEqual(await advance(), [{type: "cloud_error", profile: "alice"}]);
    assert.equal(state.uploads.length, 0);
    state.account = "alice";
    cloud.start("alice");
    await advance();
    save(2);
    await advance();
    save(3);
    state.account = "bob";
    state.slot = null;
    cloud.start("bob");
    assert.deepEqual(await advance(61000), [{type: "remote", profile: "bob", data: {}}]);
    assert.equal(state.uploads.length, 1);
});

test("a stalled cloud request times out, and a late response cannot restore a previous session", async () => {
    const {cloud, state, advance, api} = host();
    let finish;
    const original = api.getArchiveList;
    api.getArchiveList = op => { finish = op.success; };
    cloud.start("alice");
    assert.deepEqual(await advance(15000), [{type: "cloud_error", profile: "alice"}]);
    api.getArchiveList = original;
    state.account = "bob";
    cloud.start("bob");
    finish({saves: []});
    assert.deepEqual(await advance(), [{type: "remote", profile: "bob", data: {}}]);
});

test("platform quota errors retain only the latest data and retry once", async () => {
    const {cloud, state, save, advance, api} = host(true);
    cloud.start("alice");
    await advance();
    const original = api.updateArchive;
    api.updateArchive = op => op.fail({errno: 400001});
    save(8);
    assert.deepEqual(await advance(), []);
    save(9);
    api.updateArchive = original;
    assert.deepEqual(await advance(61000), [{type: "stored", profile: "alice"}]);
    assert.equal(state.uploads.length, 1);
    assert.deepEqual(state.payload, {profile: "alice", data: snapshot(9)});
});
