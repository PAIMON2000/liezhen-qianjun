"""Add the current verified Web build to exports/pages/play without uploading."""
from pathlib import Path, PurePosixPath
import re
import shutil
import zipfile

import build as web_build
from play_files import is_play_file

ROOT = Path(__file__).resolve().parents[2]
BUILD = ROOT / "exports/project_LZQJ"
SITE = ROOT / "exports/pages"


def main():
    name = (BUILD / "latest-build.txt").read_text(encoding="utf-8").strip()
    if not re.fullmatch(r"project_LZQJ-[0-9A-Za-z][0-9A-Za-z._-]{0,31}-[a-f0-9]{12}\.zip", name):
        raise ValueError("Invalid build name")
    archive_path = BUILD / name
    with zipfile.ZipFile(archive_path) as archive:
        web_build.validate_h5_archive(archive)
        entries = [info for info in archive.infolist() if not info.is_dir()]
        for info in entries:
            relative = PurePosixPath(info.filename)
            if len(relative.parts) != 2 or relative.parts[0] != "project_LZQJ" or not is_play_file("play/" + relative.parts[1]):
                raise ValueError(f"Unsafe Pages path: {info.filename}")
        staging = SITE / ".play-new"
        if staging.exists():
            shutil.rmtree(staging)
        staging.mkdir(parents=True)
        try:
            for info in entries:
                destination = staging / PurePosixPath(info.filename).parts[1]
                destination.parent.mkdir(parents=True, exist_ok=True)
                destination.write_bytes(archive.read(info))
            play = SITE / "play"
            if play.exists():
                unexpected = [path for path in play.rglob("*")
                              if path.is_symlink() or (path.is_file() and not is_play_file(path.relative_to(SITE).as_posix()))]
                if unexpected:
                    raise ValueError(f"Review unexpected existing Pages files: {unexpected}")
                shutil.rmtree(play)
            shutil.copytree(staging, play)
        finally:
            if staging.exists():
                shutil.rmtree(staging)
    print(f"Pages play: {SITE / 'play'} <- {name}")


if __name__ == "__main__":
    main()
