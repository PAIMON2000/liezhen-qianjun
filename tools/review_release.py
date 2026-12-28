"""Review tracked files and the assembled public site without printing private values."""
from pathlib import Path
import csv
import hashlib
import json
import re
import struct
import subprocess
import sys
import zlib
from web.play_files import is_play_file

ROOT = Path(__file__).resolve().parents[1]
MEDIA = {".png", ".svg", ".wav", ".ttf"}
TEXT = {".js", ".mjs", ".cjs", ".json", ".gd", ".uid", ".tscn", ".godot", ".md",
        ".txt", ".html", ".py", ".csv", ".cfg", ".yml", ".yaml"}
ROOT_FILES = {"LICENSE", ".editorconfig", ".gitattributes", ".gitignore", "docs/.gdignore"}
CHECKS = [
    ("private key", r"-----BEGIN (?:[A-Z0-9]+ )*PRIVATE KEY-----"),
    ("credential", r"\b(?:gh[pousr]_[A-Za-z0-9]{30,}|github_pat_[A-Za-z0-9_]{30,}|AKIA[0-9A-Z]{16}|sk-[A-Za-z0-9_-]{28,})\b"),
    ("embedded credentials", r"https?://[^/@\s:]+:[^/@\s]+@"),
    ("personal path", r"(?i)(?:[A-Z]:[/\\]+users[/\\]+|/(?:users|home)/)[^/\\\s]+[/\\]"),
    ("private contact", r"(?<![\w.])1[3-9]\d{9}(?![\w.])"),
    ("control character", r"[\x00\u202a-\u202e\u2066-\u2069]"),
]
# A specific, reviewed original keeps its embedded source credential.
ORIGINAL = "src/round_gold.png"
ORIGINAL_SHA256 = "3d0f324150ce25b5ce70254765e3e69037db29a182a169eea50b8d1cfa167854"


def check_png(name, data):
    if not data.startswith(b"\x89PNG\r\n\x1a\n"):
        raise ValueError("invalid PNG signature")
    pos = 8
    while pos + 12 <= len(data):
        n = int.from_bytes(data[pos:pos + 4], "big")
        end = pos + 8 + n
        kind = data[pos + 4:pos + 8]
        if end + 4 > len(data) or zlib.crc32(data[pos + 4:end]) != struct.unpack_from(">I", data, end)[0]:
            raise ValueError("invalid PNG length or checksum")
        if kind == b"caBX":
            if name != ORIGINAL or hashlib.sha256(data).hexdigest() != ORIGINAL_SHA256:
                raise ValueError("review embedded provenance and approve the exact file")
        elif kind not in {b"IHDR", b"IDAT", b"IEND", b"PLTE", b"tRNS", b"sRGB"}:
            raise ValueError("unreviewed PNG metadata")
        pos = end + 4
        if kind == b"IEND" and n == 0 and pos == len(data):
            return
    raise ValueError("missing PNG end or trailing content")


def manifest():
    with (ROOT / "docs/asset-rights.csv").open(encoding="utf-8-sig", newline="") as file:
        records = list(csv.DictReader(file))
    approved = {row["path"]: row["sha256"] for row in records}
    if not approved or len(records) != len(approved):
        raise ValueError("empty or duplicate approval")
    with (ROOT / "docs/assets.csv").open(encoding="utf-8-sig", newline="") as file:
        rows = list(csv.reader(file))[1:]
    if [(r[2], r[8], r[7]) for r in rows] != [(r["path"], r["sha256"], r["license"]) for r in records]:
        raise ValueError("catalog and approvals disagree")
    return approved


def tracked():
    if (ROOT / ".git").exists():
        if subprocess.run(["git", "diff", "--quiet", "--"], cwd=ROOT).returncode:
            raise ValueError("Review unstaged changes before checking the release")
        if subprocess.check_output(["git", "ls-files", "--others", "--exclude-standard", "-z"], cwd=ROOT):
            raise ValueError("Review untracked files before checking the release")
        raw = subprocess.check_output(["git", "ls-files", "-z"], cwd=ROOT)
        return set(raw.decode("utf-8").rstrip("\0").split("\0"))
    # In a source archive audit the extracted files, skipping local build products.
    skipped = {".godot", ".work", "exports", "node_modules", "__pycache__", ".venv"}
    return {p.relative_to(ROOT).as_posix() for p in ROOT.rglob("*") if p.is_file()
            and not skipped.intersection(p.relative_to(ROOT).parts) and p.suffix != ".import"}


def main():
    errors = []
    assets = manifest()
    paths = tracked()
    for name in sorted(paths):
        path = ROOT / name
        if not path.is_file() or path.is_symlink() or ROOT not in path.resolve().parents:
            errors.append((name, "missing or unsafe path"))
            continue
        data = path.read_bytes()
        ext = path.suffix.lower()
        if ext in MEDIA:
            if assets.get(name) != hashlib.sha256(data).hexdigest():
                errors.append((name, "unapproved content"))
            if ext == ".png":
                try:
                    check_png(name, data)
                except ValueError as e:
                    errors.append((name, str(e)))
            if ext != ".svg":
                continue
        elif name not in ROOT_FILES and ext not in TEXT:
            errors.append((name, "unexpected file type"))
            continue
        if any(part in {".work", "exports", ".godot", ".env", "node_modules"} for part in Path(name).parts):
            errors.append((name, "local-only path"))
        try:
            text = data.decode("utf-8-sig")
        except UnicodeDecodeError:
            errors.append((name, "unexpected binary"))
            continue
        for label, pattern in CHECKS:
            match = re.search(pattern, text)
            if match:
                errors.append((name, f"{label} on line {text.count(chr(10), 0, match.start()) + 1}"))
    if not set(assets) <= paths:
        errors.append(("assets", "approved file absent"))
    boards = json.loads((ROOT / "tools/web/leaderboards.json").read_bytes())
    if boards.pop("allowZeroProbe", None) is not False or len(boards) != 35 or any(v != "" for v in boards.values()):
        errors.append(("leaderboards", "expected empty configuration"))
    site = ROOT / "exports/pages"
    if site.exists():
        expected = set(assets) | {"index.html", "LICENSE", ".nojekyll", "docs/assets.csv",
                                  "tools/web/vendor/FONT-LICENSE.txt"}
        files = {p.relative_to(site).as_posix() for p in site.rglob("*") if p.is_file() or p.is_symlink()}
        play_files = {name for name in files if name.startswith("play/")}
        expected |= play_files
        if files != expected or any(p.is_symlink() for p in site.rglob("*")):
            errors.append(("pages", "unexpected, missing or linked file"))
        if any(not is_play_file(name) for name in play_files):
            errors.append(("pages/play", "unexpected file name"))
        if play_files:
            try:
                play_manifest = json.loads((site / "play/build-manifest.json").read_bytes())
                published = set(play_manifest["assets"]) | {"build-manifest.json"}
                if {name.removeprefix("play/") for name in play_files} != published:
                    raise ValueError("published files differ from manifest")
                for name, record in play_manifest["assets"].items():
                    data = (site / "play" / name).read_bytes()
                    if len(data) != record["size"] or hashlib.sha256(data).hexdigest() != record["sha256"]:
                        raise ValueError(f"asset mismatch: {name}")
            except (KeyError, ValueError, OSError, json.JSONDecodeError) as error:
                errors.append(("pages/play", str(error)))
        for name in sorted((files & expected) - {"index.html", ".nojekyll"} - play_files):
            if (site / name).read_bytes() != (ROOT / name).read_bytes():
                errors.append((name, "site differs from source"))
    print(f"Files {len(paths)}, approved assets {len(assets)}, findings {len(errors)}")
    for name, message in errors:
        print(name, message, file=sys.stderr)
    return int(bool(errors))


if __name__ == "__main__":
    sys.exit(main())
