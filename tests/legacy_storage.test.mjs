import assert from "node:assert/strict";
import {readFileSync} from "node:fs";
import {test} from "node:test";
import {runInNewContext} from "node:vm";

const shell = readFileSync(new URL("../tools/web/shell.html", import.meta.url), "utf8");

function memoryStorage(initial = new Map()) {
    const map = new Map(initial);
    return {
        map,
        getItem: key => map.has(key) ? map.get(key) : null,
        setItem: (key, value) => map.set(key, String(value)),
        removeItem: key => map.delete(key)
    };
}

function loadBridge(initial = new Map()) {
    const source = shell.slice(shell.indexOf("window.LzqjCareerStore ="), shell.indexOf("window.LzqjPrivacy ="));
    const localStorage = memoryStorage(initial);
    const window = {};
    runInNewContext(source, {window, localStorage});
    return {store: window.LzqjCareerStore, notice: window.LzqjNotice, localStorage};
}

test("browser progress, notices and consent never implicitly import old keys", () => {
    const old = new Map([
        ["lzqj.career.v1.offline", "old-career"], ["lzqj.career.v1.realm-1", "old-campaign"],
        ["lzqj.privacy.v4", "1"], ["lzqj.worldNotice.v1", "1"], ["lzqj.public.privacy.v6", "1"], ["lzqj.public.privacy.v7", "1"], ["lzqj.public.privacy.v8", "1"]
    ]);
    const {store, notice, localStorage} = loadBridge(old);
    assert.equal(notice.privacySeen(), false);
    assert.equal(notice.seen(), false);
    assert.equal(store.load("offline"), "");
    assert.equal(store.load("realm-1"), "");
    assert.deepEqual(localStorage.map, old);
    notice.confirmPrivacy();
    notice.confirm();
    assert.equal(notice.privacySeen(), true);
    assert.equal(notice.seen(), true);
    assert.equal(localStorage.getItem("lzqj.public.privacy.v9"), "1");
    assert.equal(store.save("realm-1", "new"), true);
    assert.equal(store.load("realm-1"), "new");
    for (const [key, value] of old) assert.equal(localStorage.getItem(key), value);
});

test("cloud ignores earlier deployments, including during deletion", async () => {
    const source = readFileSync(new URL("../tools/web/career_cloud.js", import.meta.url), "utf8");
    const used = [];
    const other = {name: "lzqj_career_v1", uuid: "other", fileId: "old"};
    const window = {
        localStorage: {
            getItem(key) { return this[key] ?? null; },
            setItem(key, value) { this[key] = value; }
        },
        LzqjRanks: {verify: async profile => profile === "alice"},
        LzqjHost: {
            getCloudSaveManager: () => ({
                getArchiveList(op) { op.success({saves: [other]}); },
                getArchiveData(op) { used.push("read"); op.fail(); },
                deleteArchive(op) { used.push("delete"); op.fail(); }
            }),
            getFileSystemManager: () => ({}),
            env: {USER_DATA_PATH: "hostfile://usr"}
        }
    };
    runInNewContext(source, {window, setTimeout, clearTimeout});
    const api = window.LzqjCloud;
    api.start("alice");
    await new Promise(resolve => setImmediate(resolve));
    assert.deepEqual(JSON.parse(api.poll()), [{type: "remote", profile: "alice", data: {}}]);
    api.wipe("alice");
    await new Promise(resolve => setImmediate(resolve));
    assert.equal(api.wipeStatus(), "done");
    assert.deepEqual(used, []);
});
