import assert from "node:assert/strict";
import {test} from "node:test";
import {createRequire} from "node:module";

const require = createRequire(import.meta.url);
const {validRoomLabel, ugcBlocked, blockedTerm} = require("../tools/text_filter.cjs");

test("normal strategy room names and host labels pass", () => {
    for (const name of ["今夜会战", "橡泉守军", "北境骑兵", "林海雪原", "第7军团", "林堡快速", "星火同盟"]) {
        assert.equal(validRoomLabel(name, 12), true, name);
    }
    for (const host of ["老兵", "指挥员", "北辰", "小石头", "阿林"]) {
        assert.equal(validRoomLabel(host, 8), true, host);
    }
});

test("local rules normalize spacing, case and width without logging the match", () => {
    const {makeFilter} = require("../tools/text_filter.cjs");
    const rules = makeFilter(["蓝色样例", "demo"]);
    for (const phrase of ["蓝 色-样例", "蓝色样例", "Ｄｅｍｏ", "D.E-M O"]) {
        assert.equal(rules.blockedTerm(phrase), "restricted");
        assert.ok(rules.ugcBlocked(phrase));
        assert.ok(!rules.validRoomLabel(phrase, 20));
    }
    assert.throws(() => makeFilter({}), TypeError);
    assert.throws(() => makeFilter([null]), TypeError);
});

test("room labels reject links, contact patterns, controls and empty names", () => {
    for (const phrase of ["https://example.invalid", "a@example.invalid", "１２３４５６７８", "蓝\u200b方", "a\nb"]) {
        assert.ok(ugcBlocked(phrase));
        assert.ok(!validRoomLabel(phrase, 40));
    }
    for (const phrase of ["", "  ", "---", "过长的房间名称", null]) {
        assert.ok(!validRoomLabel(phrase, 4));
    }
    assert.equal(blockedTerm("林堡"), "");
});
