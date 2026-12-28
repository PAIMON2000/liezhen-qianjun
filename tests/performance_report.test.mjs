import assert from "node:assert/strict";
import {execFileSync} from "node:child_process";
import {test} from "node:test";

const script = `
import gzip
import importlib.util
import json
from pathlib import Path
import tempfile
import zipfile

root = Path.cwd()
spec = importlib.util.spec_from_file_location("web_performance", root / "tools/web/performance.py")
performance = importlib.util.module_from_spec(spec)
spec.loader.exec_module(performance)
with tempfile.TemporaryDirectory() as folder:
    output = Path(folder)
    assets = {"index.html": b"html", "index-0123456789abcdef.pck": b"pck", "index-fedcba9876543210.wasm": b"wasm"}
    archive = output / "game.zip"
    with zipfile.ZipFile(archive, "w", zipfile.ZIP_DEFLATED) as z:
        for name, data in assets.items():
            z.writestr("project_LZQJ/" + name, data)
    report = performance.write_performance_report(output, archive, assets, 1)
    assert report["initial_gzip_bytes"] > 1
    assert report["budget"]["within_budget"] is False
    for name, data in assets.items():
        assert gzip.decompress((output / (name + ".gz")).read_bytes()) == data
    saved = json.loads((output / "build-performance.json").read_text(encoding="utf-8"))
    assert saved == report
print("performance report OK")
`;

test("performance report writes deterministic gzip files and checks budgets", () => {
    const output = execFileSync("python", ["-c", script], {encoding:"utf8"});
    assert.match(output, /performance report OK/);
});
