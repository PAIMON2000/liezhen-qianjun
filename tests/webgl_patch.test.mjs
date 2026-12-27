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

alert_call = 'alert("WebGL context lost, please reload the page");'
patched = build.patch_webgl_loss("function(ev){" + alert_call + "ev.preventDefault()}")
assert "alert(" not in patched
assert "window.LzqjDiag" in patched and "glLost()" in patched
assert "ev.preventDefault()" in patched
for bad in ("", alert_call + alert_call):
    try:
        build.patch_webgl_loss(bad)
        raise AssertionError("Expected ValueError")
    except ValueError:
        pass
assert '"src/battle_resume.gd"' in str(build.SOURCES) or "src/battle_resume.gd" in build.SOURCES
print("webgl patch OK")
`;

test("web loader routes WebGL context loss to LzqjDiag and ships battle_resume.gd", () => {
    const output = execFileSync("python", ["-c", script], {encoding:"utf8"});
    assert.match(output, /webgl patch OK/);
});
