import {createHash} from "node:crypto";
import assert from "node:assert/strict";
import {readFileSync} from "node:fs";
import test from "node:test";

const root = new URL("../", import.meta.url);
const read = path => readFileSync(new URL(path, root));

test("native and web builds use the official game icon", () => {
    const icon = read("skins/game_icon.png");
    assert.equal(icon.subarray(1, 4).toString(), "PNG");
    assert.equal(icon.readUInt32BE(16), 512);
    assert.equal(icon.readUInt32BE(20), 512);
    assert.notEqual(createHash("sha256").update(icon).digest("hex"), "fc22fb8b6e8470585f53b825bfaef0c2d155d754392759d438b515cc75c52d5d");

    const project = read("project.godot").toString("utf8");
    assert.ok(project.includes('config/icon="res://skins/game_icon.png"'));

    const build = read("tools/web/build.py").toString("utf8");
    assert.ok(build.includes('"game_icon.png","wordmark.png"'));
    assert.ok(build.includes('"ICON": b64encode((ROOT / "skins/game_icon.png").read_bytes()).decode("ascii")'));

    const shell = read("tools/web/shell.html").toString("utf8");
    assert.ok(shell.includes('<link rel="icon" type="image/png" href="data:image/png;base64,@@ICON@@">'));
});
