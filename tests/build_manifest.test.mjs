import assert from "node:assert/strict";
import {execFileSync} from "node:child_process";
import {test} from "node:test";

const script = `
import hashlib
import importlib.util
from pathlib import Path
import shutil
import tempfile

root = Path.cwd()
spec = importlib.util.spec_from_file_location("lzqj_build", root / "tools/web/build.py")
build = importlib.util.module_from_spec(spec)
spec.loader.exec_module(build)
assert build.EXPECTED_GODOT == "4.6.2.stable.official.71f334935"
with tempfile.TemporaryDirectory() as folder:
    project = Path(folder)
    for rel in build.RULESET_SOURCES:
        target = project / rel
        target.parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(root / rel, target)
    (project / "project.godot").parent.mkdir(parents=True, exist_ok=True)
    shutil.copyfile(root / "project.godot", project / "project.godot")
    original = build.source_fingerprint(project)
    (project / "ignored.gd.import").write_text("import metadata", encoding="utf-8")
    (project / ".godot").mkdir()
    (project / ".godot/cache").write_text("cache", encoding="utf-8")
    assert build.source_fingerprint(project) == original
    page = b"<html>build</html>"
    assets = {"index.html": page, "index-0123456789abcdef.pck": b"pck", "index-fedcba9876543210.wasm": b"wasm"}
    manifest = build.make_build_manifest(project, build.EXPECTED_GODOT, page, assets)
    assert manifest["engine"] == build.EXPECTED_GODOT
    assert manifest["version"] == "0.1.1"
    assert manifest["source"]["fingerprint"] == original
    assert manifest["ruleset"] == build.ruleset_id(project)
    assert manifest["page_sha256"] == hashlib.sha256(page).hexdigest()
    assert manifest["assets"]["index.html"]["size"] == len(page)
    assert manifest["assets"]["index-0123456789abcdef.pck"]["sha256"] == hashlib.sha256(b"pck").hexdigest()
    (project / "data/campaign.json").write_text(" ", encoding="utf-8")
    assert build.source_fingerprint(project) != original
print("build manifest OK")
`;

test("build manifest identifies exact engine, source and asset hashes", () => {
    const output = execFileSync("python", ["-c", script], {encoding:"utf8"});
    assert.match(output, /build manifest OK/);
});
