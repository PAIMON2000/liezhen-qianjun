import assert from "node:assert/strict";
import {execFileSync} from "node:child_process";
import {test} from "node:test";

const script = `
import importlib.util
from pathlib import Path
import tempfile

root = Path.cwd()
spec = importlib.util.spec_from_file_location("lzqj_build", root / "tools/web/build.py")
build = importlib.util.module_from_spec(spec)
spec.loader.exec_module(build)
with tempfile.TemporaryDirectory() as folder:
    project = Path(folder)
    (project / "src").mkdir()
    (project / "src/a.gd").write_text('const B = preload("res://src/b.gd")', encoding="utf-8")
    (project / "src/b.gd").write_text('const TEXTURE = "res://src/motion/%02d_%s.png"', encoding="utf-8")
    build.validate_resource_closure(project, ["src/a.gd", "src/b.gd"])
    (project / "src/b.gd").unlink()
    try:
        build.validate_resource_closure(project, ["src/a.gd"])
        raise AssertionError("Expected missing resource to fail")
    except ValueError as error:
        assert "src/b.gd" in str(error)
print("resource closure OK")
`;

test("Web staging validates static resource closure and dynamic exceptions", () => {
    const output = execFileSync("python", ["-c", script], {encoding:"utf8"});
    assert.match(output, /resource closure OK/);
});
