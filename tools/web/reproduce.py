"""Build the Web release twice and require byte-identical outputs."""
import argparse
from pathlib import Path
import shutil
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[2]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--godot", required=True, help="Godot 4.6.2 console executable")
    parser.add_argument("--output-dir", type=Path, default=ROOT / "exports/project_LZQJ")
    parser.add_argument("--max-initial-gzip-bytes", type=int)
    args = parser.parse_args()
    first = args.output_dir.resolve()
    second = ROOT / ".work/web-rebuild"
    if second.exists():
        shutil.rmtree(second)
    second.mkdir(parents=True)
    for output in (first, second):
        command = [sys.executable, str(ROOT / "tools/web/build.py"), "--godot", args.godot,
                   "--output-dir", str(output)]
        if args.max_initial_gzip_bytes is not None:
            command += ["--max-initial-gzip-bytes", str(args.max_initial_gzip_bytes)]
        subprocess.run(command, cwd=ROOT, check=True)
    first_name = (first / "latest-build.txt").read_text(encoding="utf-8")
    second_name = (second / "latest-build.txt").read_text(encoding="utf-8")
    if first_name != second_name:
        raise ValueError(f"Build name differs: {first_name.strip()} != {second_name.strip()}")
    for name in (first_name.strip(), "build-manifest.json", "build-performance.json"):
        a = (first / name).read_bytes()
        b = (second / name).read_bytes()
        if a != b:
            raise ValueError(f"Build is not reproducible: {name}")
    print(f"Reproducible Web build: {first_name.strip()}, build-manifest.json and build-performance.json are byte-identical")


if __name__ == "__main__":
    main()
