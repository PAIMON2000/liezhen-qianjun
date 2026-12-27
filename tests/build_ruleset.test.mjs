import assert from "node:assert/strict";
import {execFileSync} from "node:child_process";
import {test} from "node:test";

const script = `
import importlib.util
from pathlib import Path
import shutil
import tempfile

root = Path.cwd()
spec = importlib.util.spec_from_file_location("lzqj_build", root / "tools/web/build.py")
build = importlib.util.module_from_spec(spec)
spec.loader.exec_module(build)
with tempfile.TemporaryDirectory() as folder:
    project = Path(folder)
    for rel in build.RULESET_SOURCES:
        target = project / rel
        target.parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(root / rel, target)
    shutil.copyfile(root / "project.godot", project / "project.godot")
    assert build.release_version(project) == "0.1.1"
    original = build.ruleset_id(project)
    (project / "index.pck").write_bytes(b"first export")
    (project / "src/main_menu.gd").write_text("render only", encoding="utf-8")
    assert build.ruleset_id(project) == original
    (project / "index.pck").write_bytes(b"rebuilt export")
    assert build.ruleset_id(project) == original
    with (project / "data/campaign.json").open("a", encoding="utf-8") as file:
        file.write(" ")
    assert build.ruleset_id(project) != original
print("ruleset OK")
`;

test("ruleset ignores export and rendering changes but tracks simulation sources", () => {
    const output = execFileSync("python", ["-c", script], {encoding:"utf8"});
    assert.match(output, /ruleset OK/);
});

const fontScript = String.raw`
import bisect
import importlib.util
import struct
from pathlib import Path

root = Path.cwd()
spec = importlib.util.spec_from_file_location("lzqj_build", root / "tools/web/build.py")
build = importlib.util.module_from_spec(spec)
spec.loader.exec_module(build)

data = (root / "tools/web/vendor/mobile.ttf").read_bytes()
num_tables = struct.unpack_from(">H", data, 4)[0]
tables = {}
for i in range(num_tables):
    tag, _, offset, length = struct.unpack_from(">4sIII", data, 12 + i * 16)
    tables[tag.decode("ascii")] = offset

cmap = tables["cmap"]
_, count = struct.unpack_from(">HH", data, cmap)
subtables = [cmap + struct.unpack_from(">I", data, cmap + 4 + i * 8 + 4)[0] for i in range(count)]
sub = next((s for s in subtables if struct.unpack_from(">H", data, s)[0] == 4), None)
assert sub is not None, "Expected a format 4 cmap subtable"
seg_count = struct.unpack_from(">H", data, sub + 6)[0] // 2
end_base = sub + 14
start_base = end_base + seg_count * 2 + 2
delta_base = start_base + seg_count * 2
ro_base = delta_base + seg_count * 2
ends = [struct.unpack_from(">H", data, end_base + i * 2)[0] for i in range(seg_count)]
starts = [struct.unpack_from(">H", data, start_base + i * 2)[0] for i in range(seg_count)]
deltas = [struct.unpack_from(">H", data, delta_base + i * 2)[0] for i in range(seg_count)]
ros = [struct.unpack_from(">H", data, ro_base + i * 2)[0] for i in range(seg_count)]

def has_char(code):
    if code > 0xFFFF:
        return False
    i = bisect.bisect_left(ends, code)
    if i >= seg_count or code < starts[i]:
        return False
    if ros[i] == 0:
        return ((code + deltas[i]) & 0xFFFF) != 0
    addr = ro_base + i * 2 + ros[i] + (code - starts[i]) * 2
    glyph = struct.unpack_from(">H", data, addr)[0]
    return glyph != 0 and ((glyph + deltas[i]) & 0xFFFF) != 0

base = build.base_font_chars()
glyphs = (root / "tools/web/vendor/glyphs.txt").read_text(encoding="utf-8")
missing_glyphs = [c for c in base if c not in glyphs]
missing_font = [c for c in base if not has_char(ord(c))]
assert not missing_glyphs, f"base characters missing from glyphs.txt: {missing_glyphs[:20]}"
assert not missing_font, f"base characters missing from mobile.ttf: {missing_font[:20]}"
for name in ("测试名", "李刘陈杨赵吴孙周郑王", "彧堃翀祎垚"):
    assert all(c in glyphs and has_char(ord(c)) for c in name), name
print("font subset OK:", len(base))
`;

test("bundled font covers common and rare Chinese player names", () => {
    const output = execFileSync("python", ["-c", fontScript], {encoding:"utf8"});
    assert.match(output, /font subset OK/);
});
