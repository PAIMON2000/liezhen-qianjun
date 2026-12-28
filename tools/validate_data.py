"""Validate public game data without third-party dependencies."""
import argparse
import json
import math
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]


def integer(value, low, high):
    return isinstance(value, int) and not isinstance(value, bool) and low <= value <= high


def text(value, limit=128):
    return isinstance(value, str) and 1 <= len(value) <= limit and all(ord(c) >= 32 for c in value)


def rect_errors(value, path):
    if not isinstance(value, list) or len(value) != 4:
        return [f"{path}: expected [x,y,width,height]"]
    if any(not isinstance(x, (int, float)) or isinstance(x, bool) or not math.isfinite(x) for x in value):
        return [f"{path}: expected finite numbers"]
    x, y, width, height = value
    errors = []
    if abs(x) > 3000 or abs(y) > 3000:
        errors.append(f"{path}: position outside +/-3000")
    if not 16 <= width <= 500 or not 16 <= height <= 500:
        errors.append(f"{path}: width and height must be 16..500")
    return errors


def validate_campaign(data):
    errors = []
    if not isinstance(data, dict):
        return ["$: expected object"]
    for key in ("rounds", "initial_gold", "command_points"):
        if not integer(data.get(key), 0, 10000):
            errors.append(f"/{key}: expected integer in supported range")
    for key in ("behavior_profiles", "skill_profiles"):
        if not isinstance(data.get(key), dict):
            errors.append(f"/{key}: expected object")
    factions = data.get("factions")
    units = data.get("units")
    if not isinstance(factions, list) or len(factions) != 16:
        errors.append("/factions: expected 16 entries")
        factions = []
    if not isinstance(units, list) or len(units) != 128:
        errors.append("/units: expected 128 entries")
        units = []
    ids = set()
    behaviors = data.get("behavior_profiles", {})
    skills = data.get("skill_profiles", {})
    for index, unit in enumerate(units):
        path = f"/units/{index}"
        if not isinstance(unit, dict):
            errors.append(path + ": expected object")
            continue
        unit_id = unit.get("id")
        if not text(unit_id):
            errors.append(path + "/id: invalid id")
        elif unit_id in ids:
            errors.append(path + f"/id: duplicate {unit_id}")
        else:
            ids.add(unit_id)
        kind = unit.get("type", unit_id)
        if kind not in behaviors:
            errors.append(path + f"/type: unknown behavior {kind}")
        for skill in unit.get("skills", []):
            if skill not in skills:
                errors.append(path + f"/skills: unknown skill {skill}")
    faction_ids = set()
    for index, faction in enumerate(factions):
        path = f"/factions/{index}"
        if not isinstance(faction, dict):
            errors.append(path + ": expected object")
            continue
        faction_id = faction.get("id")
        if not text(faction_id):
            errors.append(path + "/id: invalid id")
        elif faction_id in faction_ids:
            errors.append(path + f"/id: duplicate {faction_id}")
        else:
            faction_ids.add(faction_id)
        recruits = faction.get("recruits")
        if not isinstance(recruits, list) or not recruits:
            errors.append(path + "/recruits: expected non-empty array")
            recruits = []
        if len(set(recruits)) != len(recruits):
            errors.append(path + "/recruits: duplicate unit index")
        for kind in recruits:
            if not integer(kind, 0, len(units) - 1):
                errors.append(path + f"/recruits: invalid unit index {kind}")
        openings = faction.get("openings")
        if not isinstance(openings, list) or not openings:
            errors.append(path + "/openings: expected non-empty array")
            continue
        for opening_index, opening in enumerate(openings):
            opening_path = path + f"/openings/{opening_index}"
            if not isinstance(opening, dict) or not text(opening.get("name")):
                errors.append(opening_path + "/name: invalid name")
            rows = opening.get("units") if isinstance(opening, dict) else None
            if not isinstance(rows, list) or not rows:
                errors.append(opening_path + "/units: expected non-empty array")
                continue
            for row_index, row in enumerate(rows):
                if not isinstance(row, list) or len(row) != 3 or not integer(row[0], 0, len(units) - 1):
                    errors.append(opening_path + f"/units/{row_index}: expected [unit,x,y] with valid unit")
                elif not all(integer(value, -10000, 10000) for value in row[1:]):
                    errors.append(opening_path + f"/units/{row_index}: invalid coordinates")
    return errors


def validate_map(data, path="/", custom=True):
    errors = []
    if not isinstance(data, dict):
        return [path + ": expected object"]
    if custom and not integer(data.get("slot"), 1000, 9999):
        errors.append(path + "/slot: expected integer 1000..9999")
    if custom and not text(data.get("name"), 14):
        errors.append(path + "/name: expected 1..14 printable characters")
    if custom and not integer(data.get("style"), 1, 9):
        errors.append(path + "/style: expected integer 1..9")
    for key in ("woods", "walls"):
        rows = data.get(key)
        if not isinstance(rows, list) or len(rows) > 32:
            errors.append(path + f"/{key}: expected array with at most 32 entries")
            continue
        for index, rect in enumerate(rows):
            errors.extend(rect_errors(rect, path + f"/{key}/{index}"))
    walls = data.get("walls") if isinstance(data.get("walls"), list) else []
    for key in ("houses", "lots"):
        rows = data.get(key)
        if not isinstance(rows, list) or len(rows) != len(walls):
            errors.append(path + f"/{key}: length must equal walls")
            continue
        limit = 5 if key == "houses" else 23
        for index, value in enumerate(rows):
            if not integer(value, 0, limit):
                errors.append(path + f"/{key}/{index}: expected integer 0..{limit}")
    return errors


def validate_custom_library(data):
    errors = []
    if not isinstance(data, dict) or not isinstance(data.get("maps"), list):
        return ["/maps: expected array"]
    slots = set()
    for index, item in enumerate(data["maps"]):
        errors.extend(validate_map(item, f"/maps/{index}"))
        if isinstance(item, dict) and item.get("slot") in slots:
            errors.append(f"/maps/{index}/slot: duplicate {item['slot']}")
        if isinstance(item, dict):
            slots.add(item.get("slot"))
    return errors


def load(path):
    with path.open(encoding="utf-8-sig") as file:
        return json.load(file)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--campaign", type=Path, default=ROOT / "data/campaign.json")
    parser.add_argument("--comp-maps", type=Path, default=ROOT / "data/comp_maps.json")
    parser.add_argument("--custom-map", type=Path)
    args = parser.parse_args()
    errors = validate_campaign(load(args.campaign))
    comp = load(args.comp_maps)
    if not isinstance(comp, dict):
        errors.append("/comp_maps: expected object")
    else:
        for key, value in comp.items():
            if not key.isdigit():
                errors.append(f"/comp_maps/{key}: invalid numeric map id")
            errors.extend(validate_map({**value, "slot": int(key), "name": key, "style": 1}, f"/comp_maps/{key}", custom=False))
    if args.custom_map:
        errors.extend(validate_map(load(args.custom_map)))
    for error in errors:
        print(error)
    print(f"Data validation findings: {len(errors)}")
    return int(bool(errors))


if __name__ == "__main__":
    raise SystemExit(main())
