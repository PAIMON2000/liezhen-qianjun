import assert from "node:assert/strict";
import {execFileSync} from "node:child_process";
import {test} from "node:test";

const script = `
import copy
import importlib.util
import json
from pathlib import Path

root = Path.cwd()
spec = importlib.util.spec_from_file_location("validate_data", root / "tools/validate_data.py")
module = importlib.util.module_from_spec(spec)
spec.loader.exec_module(module)
data = module.load(root / "data/campaign.json")
assert module.validate_campaign(data) == []
duplicate = copy.deepcopy(data)
duplicate["factions"][1]["id"] = duplicate["factions"][0]["id"]
assert any("duplicate" in error for error in module.validate_campaign(duplicate))
out_of_range = copy.deepcopy(data)
out_of_range["factions"][0]["recruits"][0] = 999
assert any("invalid unit index" in error for error in module.validate_campaign(out_of_range))
missing_skill = copy.deepcopy(data)
missing_skill["units"][0]["skills"] = ["missing_skill"]
assert any("unknown skill" in error for error in module.validate_campaign(missing_skill))
example = module.load(root / "examples/custom_map.json")
assert module.validate_map(example) == []
bad_map = copy.deepcopy(example)
bad_map["houses"] = []
assert any("length must equal walls" in error for error in module.validate_map(bad_map))
bad_rect = copy.deepcopy(example)
bad_rect["walls"][0][2] = 1
assert any("width and height" in error for error in module.validate_map(bad_rect))
library = {"version": 1, "next_slot": 1001, "maps": [example, copy.deepcopy(example)]}
assert any("duplicate" in error for error in module.validate_custom_library(library))
print("data schema OK")
`;

test("data schemas accept current data and reject duplicate IDs and invalid references", () => {
    const output = execFileSync("python", ["-c", script], {encoding:"utf8"});
    assert.match(output, /data schema OK/);
});
