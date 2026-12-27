import assert from "node:assert/strict";
import {readFileSync} from "node:fs";
import {test} from "node:test";
import {runInNewContext} from "node:vm";

const read = rel => readFileSync(new URL("../" + rel, import.meta.url), "utf8");
const guidance = "请联系当前版本的发布者";

test("privacy policy, data panel, report panel and fallback share the distributor contact guidance", () => {
    assert.ok(read("docs/privacy.md").includes(guidance));
    assert.ok(read("src/pixel_ui.gd").includes(guidance));
    assert.ok(read("src/online_panel.gd").includes(guidance));
    assert.ok(read("src/main_menu.gd").includes(guidance));
    assert.ok(!read("src/online_panel.gd").includes("客服联系方式见隐私政策"));
});

test("first-launch privacy buttons share their dimensions and typography", () => {
    const menu = read("src/main_menu.gd");
    const buttons = menu.split("\n").filter(line => /_a_button\(g, "privacy_(?:view|agree|decline)"/.test(line));
    assert.equal(buttons.length, 3);
    for (const button of buttons) {
        assert.match(button, /Rect2\([^)]*172, 52\)/);
        assert.match(button, /true, 15\)/);
    }
});

test("account cancellation guide has a real button and modal close handlers", () => {
    const ui = read("src/pixel_ui.gd");
    const cmd = read("src/campaign_commands.gd");
    assert.ok(ui.includes('"data_account"'));
    assert.ok(ui.includes('"account_close"'));
    assert.ok(cmd.includes('key == "data_account"'));
    assert.ok(cmd.includes('key in ["account_close", "data_back"]'));
    assert.ok(!ui.includes("再点一次确认：删云端副本"));
});

test("metrics controls appear only in optional builds after consent", () => {
    const shell = read("tools/web/shell.html");
    const block = shell.slice(shell.indexOf("window.LzqjPrivacy ="), shell.indexOf("window.LzqjLicenses ="));
    const checkbox = {};
    const choice = {hidden:true, querySelector: () => checkbox};
    const status = {hidden:true};
    const privacy = {querySelector: () => ({}), showModal() {}};
    const document = {getElementById(id) {
        return {privacy, "metrics-choice":choice, "metrics-status":status}[id];
    }};
    let consent = true, enabled = false;
    const window = {LzqjNotice:{privacySeen:() => consent}};
    runInNewContext(block, {document, window});
    window.LzqjPrivacy.open();
    assert.equal(choice.hidden, true);
    consent = false;
    window.LzqjMetrics = {enabled:() => enabled, setEnabled(on) { enabled = on; return true; }};
    window.LzqjPrivacy.open();
    assert.equal(choice.hidden, true);
    consent = true;
    window.LzqjPrivacy.open();
    assert.equal(choice.hidden, false);
    assert.equal(checkbox.checked, false);
    checkbox.checked = true;
    checkbox.onchange();
    assert.equal(enabled, true);
    assert.match(status.textContent, /下次/);
    checkbox.checked = false;
    checkbox.onchange();
    assert.equal(enabled, false);
    assert.match(status.textContent, /已停止/);
});
