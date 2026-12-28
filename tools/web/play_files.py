import re

FIXED_PLAY_FILES = {
    "index.html", "build-manifest.json", "FONT-LICENSE.txt", "MUSIC-CREDITS.txt",
    "LICENSE", "LICENSE-ASSETS.md", "NOTICE.md", "GODOT-COPYRIGHT.txt", "PAKO-LICENSE.txt",
}
VERSIONED_PLAY_FILE = re.compile(r"index-[0-9a-f]{16}\.(?:pck|wasm)")
FACTION_PLAY_FILE = re.compile(r"faction-[0-9]{2}\.pck")


def is_play_file(path):
    parts = path.split("/")
    return len(parts) == 2 and parts[0] == "play" and (
        parts[1] in FIXED_PLAY_FILES or VERSIONED_PLAY_FILE.fullmatch(parts[1]) is not None
        or FACTION_PLAY_FILE.fullmatch(parts[1]) is not None)
