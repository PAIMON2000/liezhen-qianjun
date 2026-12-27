import assert from "node:assert/strict";
import {readFileSync} from "node:fs";
import {test} from "node:test";
import {runInNewContext} from "node:vm";

const html = readFileSync(new URL("../tools/web/save_transfer.html", import.meta.url), "utf8");
const source = html.split("<script>")[1].split("</script>")[0];
const maps = JSON.stringify({version: 1, maps: []});
const campaign = JSON.stringify({version: 6, ember: true, owner: [0, 1], armies: [], state: "1234567890"});
function boot() {
    const storage = new Map([
        ["lzqj.career.v1.realm-0", campaign], ["lzqj.customMaps.v1", maps],
        ["lzqj.privacy.v7", "1"], ["lzqj_reports_v1", "[]"], ["other.key", "secret"]
    ]);
    const reads = [];
    const sandbox = {
        document: {getElementById: () => ({})},
        localStorage: {
            getItem(key) { reads.push(key); return storage.get(key) ?? null; },
            setItem: (k, v) => storage.set(k, v)
        }
    };
    runInNewContext(source, sandbox);
    return {storage, reads, backup: sandbox.backup, restore: sandbox.restore};
}

test("manual offline backup only reads a fixed set of offline saves after the owner chooses a source", () => {
    const {storage, reads, backup, restore} = boot();
    assert.deepEqual(reads, []);
    assert.equal(backup(false).entries.length, 0);
    const data = backup(true);
    assert.equal(data.entries.length, 2);
    assert.equal(reads.some(key => /privacy|reports|other/.test(key)), false);
    storage.set("lzqj.public.customMaps.v1", "existing maps");
    assert.equal(restore(data), 1);
    assert.equal(storage.get("lzqj.public.career.v1.realm-0"), campaign);
    assert.equal(storage.get("lzqj.public.customMaps.v1"), "existing maps");
    assert.equal(storage.get("lzqj.career.v1.realm-0"), campaign);
    assert.equal(restore(data), 0);
});

test("restore rejects unknown fields, duplicate slots and malformed records before writing anything", () => {
    for (const item of [["privacy.v7", "1"], ["customMaps.v1", maps], ["__proto__", "{}"],
        ["career.v1.realm-1", "{}"], ["career.v1.realm-2", "not JSON"], ["reports.v1", "{}"]]) {
        const {storage, backup, restore} = boot();
        const original = new Map(storage);
        const data = backup(true);
        data.entries.push(item);
        assert.throws(() => restore(data));
        assert.deepEqual(storage, original);
    }
});
