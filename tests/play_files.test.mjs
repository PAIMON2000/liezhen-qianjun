import assert from "node:assert/strict";
import {execFileSync} from "node:child_process";
import {test} from "node:test";

const script = `
import importlib.util
from pathlib import Path
root = Path.cwd()
spec = importlib.util.spec_from_file_location("play_files", root / "tools/web/play_files.py")
module = importlib.util.module_from_spec(spec)
spec.loader.exec_module(module)
for path in ["play/index.html", "play/build-manifest.json", "play/index-0123456789abcdef.pck", "play/index-fedcba9876543210.wasm", "play/faction-01.pck"]:
    assert module.is_play_file(path), path
for path in ["index.html", "play/../secret", "play/index.pck", "play/test.js", "play/nested/index.html", "other/index.html"]:
    assert not module.is_play_file(path), path
print("play paths OK")
`;

test("Pages play only accepts license, manifest and versioned runtime files", () => {
    const output = execFileSync("python", ["-c", script], {encoding:"utf8"});
    assert.match(output, /play paths OK/);
});
