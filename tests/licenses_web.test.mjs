import assert from "node:assert/strict";
import {readFileSync} from "node:fs";
import {test} from "node:test";
import {runInNewContext} from "node:vm";

const shell = readFileSync(new URL("../tools/web/shell.html", import.meta.url), "utf8");
const credits = readFileSync(new URL("../audio/music/CREDITS.txt", import.meta.url), "utf8");
const menu = readFileSync(new URL("../src/main_menu.gd", import.meta.url), "utf8");
const build = readFileSync(new URL("../tools/web/build.py", import.meta.url), "utf8");

test("license credits dialog is a real scrollable dialog with wrapping text", () => {
    assert.ok(!shell.includes('<template id="licenses">'));
    assert.ok(shell.includes('<dialog id="licenses"'));
    assert.ok(shell.includes('<div class="studio-credit">'));
    assert.ok(shell.includes('<strong>Link-稚子工作室</strong>'));
    assert.ok(shell.includes('<pre>@@LICENSES@@</pre>'));
    assert.ok(shell.includes("white-space: pre-wrap; word-break: break-word;"));
});

test("studio credits use the Link-稚子工作室 mark in native and web dialogs", () => {
    assert.ok(menu.includes('"Link-稚子工作室"'));
    assert.ok(menu.includes('preload("res://skins/studio_mark.svg")'));
    assert.ok(build.includes('"skins/studio_mark.svg"'));
    assert.ok(build.includes('"STUDIOMARK"'));
});

test("LzqjLicenses opens modal and returns focus to canvas on close", () => {
    const source = shell.slice(shell.indexOf("window.LzqjLicenses ="), shell.indexOf("window.LzqjWipe ="));
    assert.ok(source.startsWith("window.LzqjLicenses =") && !source.includes("</script>"));
    const calls = [];
    const button = {onclick: null};
    const dialog = {
        onclose: null,
        querySelector: () => button,
        showModal() { calls.push("show"); },
        close() { calls.push("close"); this.onclose?.(); }
    };
    const canvas = {focus() { calls.push("focus"); }};
    const document = {getElementById: id => id === "licenses" ? dialog : canvas};
    const window = {};
    runInNewContext(source, {window, document});
    window.LzqjLicenses.open();
    assert.deepEqual(calls, ["show"]);
    button.onclick();
    assert.deepEqual(calls, ["show", "close", "focus"]);
});

test("music credits keep all four tracks, CC BY license URL and modification notes", () => {
    for (const title of ["Adventure Awaits", "Celtic Atmosphere", "Blacksmith", "The Great Battle"]) {
        assert.ok(credits.includes(title), title);
    }
    assert.ok(credits.includes("Alexander Nakarada"));
    assert.ok(credits.includes("https://creativecommons.org/licenses/by/4.0/"));
    assert.ok(credits.includes("Game edits to all four recordings"));
    const ui = readFileSync(new URL("../src/pixel_ui.gd", import.meta.url), "utf8");
    assert.ok(ui.includes('"settings_licenses"'));
    assert.ok(!ui.includes("音乐 Alexander Nakarada"), "music attribution stays inside the credits dialog");
});
