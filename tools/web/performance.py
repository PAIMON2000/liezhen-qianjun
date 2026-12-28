"""Generate deterministic gzip assets and a Web transfer-size report."""
import gzip
import json
from pathlib import Path
import zipfile


def write_performance_report(output, archive, assets, max_initial_gzip_bytes=None):
    names = ["index.html", *sorted(name for name in assets if not name.startswith("faction-") and name.endswith((".pck", ".wasm")))]
    files = {}
    initial_gzip_bytes = 0
    for name in names:
        data = assets[name]
        compressed = gzip.compress(data, compresslevel=9, mtime=0)
        (output / (name + ".gz")).write_bytes(compressed)
        files[name] = {"raw_bytes": len(data), "gzip_bytes": len(compressed)}
        initial_gzip_bytes += len(compressed)
    optional = {}
    for name, data in assets.items():
        if not name.startswith("faction-"):
            continue
        compressed = gzip.compress(data, compresslevel=9, mtime=0)
        (output / (name + ".gz")).write_bytes(compressed)
        optional[name] = {"raw_bytes": len(data), "gzip_bytes": len(compressed)}
    with zipfile.ZipFile(archive) as package:
        raw_bytes = sum(info.file_size for info in package.infolist())
    report = {
        "schema": 1,
        "archive": archive.name,
        "archive_bytes": archive.stat().st_size,
        "raw_bytes": raw_bytes,
        "initial_gzip_bytes": initial_gzip_bytes,
        "source_font_bytes": (Path(__file__).parent / "vendor/mobile.ttf").stat().st_size,
        "files": files,
        "optional_faction_packs": optional,
        "runtime_metrics": "measured separately by real-browser E2E",
    }
    if max_initial_gzip_bytes is not None:
        report["budget"] = {
            "max_initial_gzip_bytes": max_initial_gzip_bytes,
            "within_budget": initial_gzip_bytes <= max_initial_gzip_bytes,
        }
    (output / "build-performance.json").write_text(
        json.dumps(report, ensure_ascii=False, sort_keys=True, indent=2) + "\n", encoding="utf-8")
    print(f"Initial gzip: {initial_gzip_bytes} bytes; archive: {archive.stat().st_size} bytes")
    return report
