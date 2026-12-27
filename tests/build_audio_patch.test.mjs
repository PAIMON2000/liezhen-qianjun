import assert from "node:assert/strict";
import {execFileSync} from "node:child_process";
import {test} from "node:test";

const script = `
import importlib.util
from pathlib import Path

root = Path.cwd()
spec = importlib.util.spec_from_file_location("lzqj_build", root / "tools/web/build.py")
build = importlib.util.module_from_spec(spec)
spec.loader.exec_module(build)

needle = "getAudioBuffer(){return this._duplicateAudioBuffer()}"
patched = build.share_sample_audio_buffer("prefix " + needle + " suffix")
assert "getAudioBuffer(){return this._audioBuffer}" in patched
assert "_duplicateAudioBuffer()" not in patched
for bad in ("none", needle + needle):
    try:
        build.share_sample_audio_buffer(bad)
        raise AssertionError("Expected ValueError")
    except ValueError:
        pass
print("audio patch OK")
`;

test("web loader shares immutable sample AudioBuffer and rejects drifted engine code", () => {
    const output = execFileSync("python", ["-c", script], {encoding:"utf8"});
    assert.match(output, /audio patch OK/);
});
