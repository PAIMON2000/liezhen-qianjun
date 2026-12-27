"""Build the campaign in an isolated staging directory. No platform login or upload."""
import argparse
from base64 import b64encode
import gzip
import hashlib
import html
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import tempfile
from urllib.parse import urlsplit
import zipfile

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
VENDOR = HERE / "vendor"
MUSIC_CREDITS = ROOT / "audio/music/CREDITS.txt"
OUT = ROOT / "exports/project_LZQJ"
H5_LIMIT = 300 * 1024 * 1024
SOURCES = [
    "src/battle_deck.gd", "src/draft_deck.gd", "src/deck_input.gd", "src/command_glyphs.gd", "src/battle_helmets.gd", "src/round_type.gd", "src/life_loss_fx.gd",
    "skins/golden_plain.tscn", "skins/golden_plain.gd", "skins/landmarks.gd",
    "skins/studio_mark.svg", "skins/fort_foliage.gd", "skins/oak_trial.gd",
    "skins/autumn/fort.gd", "skins/autumn/wind.gd",
    "skins/region_art.gd", "skins/harvest/field.gd", "skins/harvest/slices.gd", "skins/harvest/depth.gd",
    "skins/meadow.gd", "skins/fort_landscape.gd", "skins/fort_buildings.gd", "skins/realm_chart.gd", "src/paint.gd", "src/field_features.gd",
    "src/main_menu.gd", "src/main_menu_a.gd", "src/ui_a_theme.gd", "src/interface_art.gd", "src/settings_a.gd", "src/settings_data_a.gd", "src/support_panel.gd", "src/realm.gd", "src/realm_view.gd", "src/realm_battle.gd",
    "src/realm_coalition.gd", "src/ember_opening.gd", "src/ember_map.gd",
    "src/realm_lesson.gd", "src/realm_intel.gd", "src/realm_auto.gd", "src/realm_march.gd", "src/realm_defense.gd",
    "data/ember/chart.json", "data/ember/houses.json", "data/ember/realms.json", "data/ember/scenery.json",
    "src/lockstep.gd", "src/online_panel.gd", "src/first_battle.gd", "src/first_battle_view.gd",
    "src/policy_cards.gd", "src/policy_art.gd", "src/policy_book.gd", "src/policy_view.gd",
    "src/policy_actors.gd", "src/policy_sites.gd",
    "src/policy_field.gd", "src/policy_state.gd", "src/policy_economy.gd",
    "src/policy_combat.gd", "src/policy_siege.gd",
    "project.godot", "campaign.tscn", "data/campaign.json", "data/comp_maps.json", "src/campaign.gd",
    "src/custom_maps.gd", "src/custom_map_editor.gd",
    "src/campaign_commands.gd", "src/campaign_input.gd",
    "src/battle_ribbon.gd", "src/campaign_renderer.gd", "src/field_marks.gd", "src/campaign_camera.gd", "src/campaign_online.gd",
    "src/march_dust.gd", "src/battle_wildlife.gd", "src/wildlife_view.gd",
    "src/campaign_model.gd", "src/bot_brain.gd", "src/battle.gd", "src/campaign_battle_rules.gd",
    "src/unit_behavior.gd", "src/campaign_combat.gd", "src/pixel_units.gd", "src/unit_frames.gd", "src/war_room.gd", "src/war_room_a.gd", "src/opening_a.gd", "src/result_a.gd", "src/versus.gd",
    "src/unit_book.gd", "src/unit_icons.gd", "src/unit_counters.gd", "src/pixel_ui.gd", "src/game_sound.gd", "src/battle_audio.gd",
    "src/career.gd", "src/rankings.gd", "src/rank_sync.gd",
    "src/realm_store.gd", "src/honors.gd", "src/honors_view.gd",
    "src/daily_challenge.gd", "src/battle_archive.gd", "src/local_record.gd",
    "src/match_options.gd", "src/session_flow.gd", "src/flow_metrics.gd", "src/battle_resume.gd", "src/battle_feedback.gd", "src/battle_debug.gd", "src/battle_timeline.gd", "src/battle_review.gd", "src/net_interpolation.gd",
    "src/projectile_fx.gd", "src/oak_fx.gd", "src/battle_residue.gd", "src/damage_ring.gd",
    "src/unit_motion.gd", "src/infantry_frames.gd", "src/engine_frames.gd", "src/mounted_frames.gd",
]
BOOT_LOGO = "skins/boot_logo.png"
RULESET_SOURCES = [
    "data/campaign.json", "data/comp_maps.json", "src/custom_maps.gd", "src/battle.gd", "src/campaign_model.gd", "src/bot_brain.gd",
    "src/unit_behavior.gd", "src/campaign_combat.gd", "src/campaign_battle_rules.gd", "src/field_features.gd",
    "src/lockstep.gd", "src/battle_wildlife.gd", "src/match_options.gd", "src/pixel_units.gd", "src/versus.gd",
    "src/policy_book.gd", "src/policy_combat.gd", "src/policy_economy.gd",
    "src/policy_siege.gd", "src/policy_sites.gd", "src/policy_state.gd",
]
RULESET_SCRIPTS = ["keep_screen.js", "ready_room.js", "host_transport.js", "versus.js"]


def read(path):
    return path.read_text(encoding="utf-8-sig")


def write(path, text):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(text, encoding="utf-8", newline="\n")


def leaderboard_script():
    # Only public SDK IDs are embedded. Empty IDs keep individual boards offline.
    config = json.loads(read(HERE / "leaderboards.json"))
    expected = {"total", "rate", "daily"} | {f"{kind}_{i}" for kind in ("clear", "pvp") for i in range(16)}
    probe = config.pop("allowZeroProbe", False)
    if set(config) != expected or type(probe) is not bool:
        raise ValueError("Review the platform leaderboard keys and allowZeroProbe")
    boards = {}
    for key, value in config.items():
        if value == "":
            continue
        if not isinstance(value, str) or not re.fullmatch(r"[a-z0-9]{18}", value) or value in boards.values():
            raise ValueError(f"Expected a unique public platform leaderboard ID for {key}")
        boards[key] = value
    settings = json.dumps({"boards": boards, "allowZeroProbe": probe})
    return read(HERE / "leaderboard.js").replace("/*@@RANKCONFIG@@*/{}", settings)


def base_font_chars():
    chars = {chr(c) for c in range(32, 127)}
    # Player and map names accept arbitrary Chinese, which mobile.ttf must draw.
    for hi in range(0x81, 0xFF):
        for lo in range(0x40, 0xFF):
            if lo == 0x7F:
                continue
            try:
                ch = bytes([hi, lo]).decode("gbk")
            except UnicodeDecodeError:
                continue
            if ch.isprintable() and ch != "\u2252":  # U+2252 is absent from Noto Sans SC.
                chars.add(ch)
    return chars


def font_chars(project):
    chars = base_font_chars()
    for script in ("leaderboard.js", "versus.js", "host_transport.js", "lan_transport.cjs", "lan_relay.cjs"):
        chars.update(c for c in read(HERE / script) if not c.isascii() and c.isprintable())
    for rel in SOURCES:
        src = read(project / rel)
        # Ignore pure GDScript comments. Include all runtime strings and JSON.
        if rel.endswith(".gd"):
            src = re.sub(r'(?m)^\s*#.*$', '', src)
        chars.update(c for c in src if c.isprintable())
    return chars


def refresh_subset(font, chars):
    # Optional. Regular builds use the already subsetted font in vendor/.
    chars = set(chars).union(base_font_chars())
    from fontTools.ttLib import TTFont
    from fontTools import subset
    from fontTools.varLib.instancer import instantiateVariableFont
    tt = TTFont(font)
    family = tt["name"].getDebugName(16) or tt["name"].getDebugName(1)
    if family != "Noto Sans SC" or "fvar" not in tt:
        raise ValueError("Expected the Noto Sans SC variable font")
    missing = chars.difference(map(chr, tt.getBestCmap()))
    if missing:
        raise ValueError(f"Glyphs not in the font: {sorted(missing)}")
    opts = subset.Options()
    opts.name_IDs = [0, 1, 2, 3, 4, 5, 6, 13, 14]
    sub = subset.Subsetter(options=opts)
    sub.populate(text="".join(sorted(chars)))
    sub.subset(tt)
    tt = instantiateVariableFont(tt, {"wght": 600}, inplace=True)
    tt.save(VENDOR / "mobile.ttf")
    write(VENDOR / "glyphs.txt", "".join(sorted(chars)))


def stage(project, font):
    for rel in SOURCES:
        src = read(ROOT / rel)
        if rel == "project.godot":
            # The HTML overlay covers the canvas until the first game frame.
            # Embed the logo once, before the engine and game data arrive.
            src = src.replace(f'boot_splash/image="res://{BOOT_LOGO}"', 'boot_splash/show_image=false')
        if rel == "src/campaign.gd":
            src = src.replace("var font = SystemFont.new()", 'var font = preload("res://mobile.ttf")')
            src = re.sub(r'^\tfont\.font_(names|weight) = .*\n', '', src, flags=re.M)
            if 'preload("res://mobile.ttf")' not in src:
                raise ValueError("Review the new campaign font initialization")
        write(project / rel, src)
    for name in ["faction_standards.png","biomes.png","fort_meadow.png","game_icon.png","wordmark.png"]:
        shutil.copyfile(ROOT / "skins" / name, project / "skins" / name)
    (project / "skins/ui_factions").mkdir(exist_ok=True)
    for faction in ("oak", "frost", "jade"):
        for suffix in (".png", "_cloth.png"):
            rel = f"skins/ui_factions/{faction}{suffix}"
            shutil.copyfile(ROOT / rel, project / rel)
    (project / "skins/wildlife").mkdir(exist_ok=True)
    rel = "skins/wildlife/sheep_motion.png"
    shutil.copyfile(ROOT / rel, project / rel)
    (project / "skins/harvest").mkdir(exist_ok=True)
    shutil.copyfile(ROOT / "skins/harvest/scenery.png", project / "skins/harvest/scenery.png")
    (project / "skins/oak_trial").mkdir(exist_ok=True)
    (project / "skins/autumn").mkdir(exist_ok=True)
    for layer in ("field.png", "scenery.png"):
        shutil.copyfile(ROOT / "skins/autumn" / layer, project / "skins/autumn" / layer)
    for layer in ["groups.png", *(f"field_{row}.png" for row in range(16))]:
        shutil.copyfile(ROOT / "skins/oak_trial" / layer, project / "skins/oak_trial" / layer)
    shutil.copyfile(ROOT / "src/battle_fx.png", project / "src/battle_fx.png")
    shutil.copyfile(ROOT / "src/damage_ring.png", project / "src/damage_ring.png")
    shutil.copyfile(ROOT / "src/unit_marks.png", project / "src/unit_marks.png")
    (project / "src/policy_pixels").mkdir(exist_ok=True)
    for name in ("cards", "walls", "sites", "saint", "elephant"):
        rel = f"src/policy_pixels/{name}.png"
        shutil.copyfile(ROOT / rel, project / rel)
    (project / "src/motion").mkdir()
    for faction in range(16):
        for color in ("home", "away"):
            rel = f"src/motion/{faction:02d}_{color}.png"
            shutil.copyfile(ROOT / rel, project / rel)
    for art in ("round_gold.png", "mist_symbols.png"):
        shutil.copyfile(ROOT / "src" / art, project / "src" / art)
    for asset in ("paper.png", "mainland.png", "regions.png", "settlements.png", "mast_coast.png", "mast_props.png", "mast_ridge.png", "provinces.png"):
        shutil.copyfile(ROOT / "data/ember" / asset, project / "data/ember" / asset)
    for pattern in ("music/*.mp3", "effects/*.wav"):
        for asset in (ROOT / "audio").glob(pattern):
            dest = project / asset.relative_to(ROOT)
            dest.parent.mkdir(exist_ok=True, parents=True)
            shutil.copyfile(asset, dest)
    chars = font_chars(project)
    for rel in SOURCES:
        src = read(project / rel)
        for ref in re.findall(r'res://([^"\s]+)', src):
            if ref in ("src/motion/%02d_%s.png", "src/policy_pixels/%s.png",
                       "skins/ui_factions/%s.png", "skins/autumn/"):
                continue  # All expanded paths are required by copyfile above.
            if ref in ("audio/music/%s.mp3", "audio/effects/%s.wav"):
                continue
            if not (project / ref).is_file() and ref != "mobile.ttf":
                raise ValueError(f"Review new resource and add to SOURCES: {ref}")
    if font:
        refresh_subset(font, chars)
    missing = chars.difference(read(VENDOR / "glyphs.txt"))
    if missing:
        raise ValueError(f"New characters {sorted(missing)}. Rebuild with --refresh-font PATH")
    shutil.copyfile(VENDOR / "mobile.ttf", project / "mobile.ttf")
    shutil.copyfile(HERE / "web.cfg", project / "export_presets.cfg")


def embed_audio_worklets(loader, web):
    # Keep audio processors self-contained for offline and hosted exports.
    for suffix in (".audio.worklet.js", ".audio.position.worklet.js"):
        location = "return `${loadPath}" + suffix + "`;"
        if loader.count(location) != 1:
            raise ValueError(f"Check Godot Web audio loader for {suffix}")
        source = b64encode((web / ("index" + suffix)).read_bytes()).decode("ascii")
        loader = loader.replace(location, f'return "data:text/javascript;base64,{source}";')
    return loader


def patch_loader(loader):
    # One engine per page: a cloned response keeps a second, unread WASM stream.
    original = "new Response(response.clone().body,"
    updated = "new Response(response.body,"
    if loader.count(original) != 1:
        raise ValueError("Review Godot Web WASM stream handling")
    loader = loader.replace(original, updated)
    # A failed response stream must reject the consumer instead of leaving it waiting forever.
    source = "controller.close();\n\t\t\t\t});"
    if loader.count(source) != 1:
        raise ValueError("Review Godot Web response stream handling")
    loader = loader.replace(source, "controller.close();\n\t\t\t\t}).catch(error => controller.error(error));")
    # This Godot release nests three promises inside doInit without forwarding
    # their failures. Keep the engine's initialization order and wire up reject.
    start = loader.index("function doInit(promise)")
    end = loader.index("preloader.setProgressFunc(", start)
    init = loader[start:end]
    closing = re.compile(r"^([ \t]+)\}\);$", re.M)
    if init.count(".then(") != 3 or len(closing.findall(init)) != 4:
        raise ValueError("Review Godot Web initialization promises")
    patched = loader[:start] + closing.sub(r"\1}).catch(reject);", init, count=3) + loader[end:]
    patched = share_sample_audio_buffer(patched)
    return patch_webgl_loss(patched)


def patch_webgl_loss(loader):
    # The stock alert() can be suppressed by embedded WebViews and never recovers
    # the canvas. Hand recovery and reload loop guarding to window.LzqjDiag.
    alert_call = 'alert("WebGL context lost, please reload the page");'
    if loader.count(alert_call) != 1:
        raise ValueError("Check Godot Web WebGL context-loss handler before shipping")
    return loader.replace(alert_call, "(window.LzqjDiag&&window.LzqjDiag.glLost());")


def share_sample_audio_buffer(loader):
    # AudioBuffer is immutable after Sample registration. Deep-copying it per play
    # creates native PCM buffers faster than WebKit's GC collects them on iOS.
    original = "getAudioBuffer(){return this._duplicateAudioBuffer()}"
    shared = "getAudioBuffer(){return this._audioBuffer}"
    if loader.count(original) != 1:
        raise ValueError("Check Godot Web sample AudioBuffer sharing before shipping")
    return loader.replace(original, shared)


def support_script(project):
    # Use the same switch as the exported game, even during concurrent edits.
    panel = read(project / "src/support_panel.gd")
    flag = re.search(r"^const ENABLED\s*=\s*(true|false)\s*$", panel, re.M)
    if not flag:
        raise ValueError("Missing boolean ENABLED in support_panel.gd")
    return read(HERE / "support.js") if flag[1] == "true" else ""


def report_endpoint(value):
    # This is public configuration embedded verbatim in the exported game.
    url = urlsplit(value)
    if (url.scheme != "https" or not url.hostname or url.username is not None
            or url.query or url.fragment or re.search(r'[\s<>"\\]', value)):
        raise argparse.ArgumentTypeError("Expected an HTTPS report URL without credentials, query or fragment")
    return value


def release_version(project):
    match = re.search(r'^config/version="([^"]+)"$', read(project / "project.godot"), re.M)
    if not match or not re.fullmatch(r"[0-9A-Za-z][0-9A-Za-z._-]{0,31}", match[1]):
        raise ValueError("Expected a simple application config/version")
    return match[1]


def ruleset_id(project):
    digest = hashlib.sha256(b"ready-room-v1\0")
    for rel in RULESET_SOURCES:
        digest.update(rel.encode("utf-8") + b"\0")
        digest.update(read(project / rel).encode("utf-8") + b"\0")
    for name in RULESET_SCRIPTS:
        digest.update(name.encode("utf-8") + b"\0")
        digest.update(read(HERE / name).encode("utf-8") + b"\0")
    return digest.hexdigest()[:10]


def _privacy_inline(text):
    escaped = html.escape(text, quote=False)
    return re.sub(r"\*\*(.+?)\*\*", r"<strong>\1</strong>", escaped)


def privacy_html(markdown_text):
    parts = []
    lines = markdown_text.splitlines()
    i = 0
    while i < len(lines):
        line = lines[i].strip()
        if not line:
            i += 1
            continue
        if line.startswith("# "):
            i += 1
        elif line.startswith("## "):
            parts.append(f"<h3>{_privacy_inline(line[3:])}</h3>")
            i += 1
        elif line.startswith("|"):
            rows = []
            while i < len(lines) and lines[i].strip().startswith("|"):
                cells = [c.strip() for c in lines[i].strip().strip("|").split("|")]
                if not all(re.fullmatch(r":?-{3,}:?", c) for c in cells):
                    rows.append(cells)
                i += 1
            if rows:
                body = []
                header = "".join(f"<th>{_privacy_inline(c)}</th>" for c in rows[0])
                body.append(f"<thead><tr>{header}</tr></thead><tbody>")
                for row in rows[1:]:
                    body.append("<tr>" + "".join(f"<td>{_privacy_inline(c)}</td>" for c in row) + "</tr>")
                body.append("</tbody>")
                parts.append('<div class="tw"><table>' + "".join(body) + "</table></div>")
        elif line.startswith("- "):
            items = []
            while i < len(lines) and lines[i].strip().startswith("- "):
                items.append(f"<li>{_privacy_inline(lines[i].strip()[2:])}</li>")
                i += 1
            parts.append("<ul>" + "".join(items) + "</ul>")
        else:
            para = [line]
            i += 1
            while i < len(lines):
                nxt = lines[i].strip()
                if not nxt or nxt.startswith(("# ", "## ", "|", "- ")):
                    break
                para.append(nxt)
                i += 1
            parts.append(f"<p>{_privacy_inline(''.join(para))}</p>")
    return "".join(parts)


def versioned_asset_names(web):
    names = {}
    for extension in ("pck", "wasm"):
        name = f"index.{extension}"
        with (web / name).open("rb") as stream:
            digest = hashlib.file_digest(stream, "sha256").hexdigest()[:16]
        names[name] = f"index-{digest}.{extension}"
    return names


def versioned_config(cfg, names):
    if cfg["executable"] != "index" or set(cfg["fileSizes"]) != set(names):
        raise ValueError("Review Godot Web export resource names")
    cfg["executable"] = names["index.wasm"].removesuffix(".wasm")
    cfg["mainPack"] = names["index.pck"]
    cfg["fileSizes"] = {names[name]: size for name, size in cfg["fileSizes"].items()}
    return cfg


def game_page(web, report_url=None, offline=False, analytics=False, names=None):
    base = read(web / "index.html")
    cfg = json.loads(re.search(r"const GODOT_CONFIG = (.+);", base)[1])
    if "const GODOT_THREADS_ENABLED = false;" not in base:
        raise ValueError("Single-threaded Godot Web template required")
    loader = embed_audio_worklets(read(web / "index.js"), web)
    safari = 'var currentSafariVersion=userAgent.includes("Safari/")'
    chromium = 'var currentSafariVersion=!userAgent.includes("Chrome/")&&!userAgent.includes("Chromium/")&&userAgent.includes("Safari/")'
    if loader.count(safari) != 1:
        raise ValueError("Check Emscripten browser detection before shipping")
    loader = patch_loader(loader.replace(safari, chromium))
    fetch = "return fetch(file).then("
    if loader.count(fetch) != 1:
        raise ValueError("Check Godot Web loader compatibility before shipping")
    if offline:
        loader = loader.replace(fetch, "return readGameAsset(file).then(")
    else:
        cfg = versioned_config(cfg, names or versioned_asset_names(web))
        loader = loader.replace(fetch, 'return fetch(file, new URLSearchParams(location.search).has("lzqj_boot_retry") ? {cache:"reload"} : {}).then(')
    # A local file has no service worker registration.
    loader = loader.replace('function _godot_js_pwa_cb(p_update_cb){if("serviceWorker"in navigator)',
                            'function _godot_js_pwa_cb(p_update_cb){if(location.protocol==="https:"&&"serviceWorker"in navigator)')
    credits = ["源码：github.com/PAIMON2000/liezhen-qianjun",
               "Godot Engine — https://godotengine.org/license/",
               read(VENDOR / "FONT-LICENSE.txt"), read(VENDOR / "PAKO-LICENSE.txt"),
               read(MUSIC_CREDITS), read(ROOT / "LICENSE"),
               read(ROOT / "LICENSE-ASSETS.md"), read(ROOT / "NOTICE.md"),
               read(web / "GODOT-COPYRIGHT.txt")]
    versus = read(HERE / "versus.js").replace("/*@@HOSTTRANSPORT@@*/", read(HERE / "host_transport.js"))
    versus = versus.replace("@@VERSION@@", release_version(web.parent / "game"))
    # Export metadata and rendering-only changes must not split compatible rooms.
    versus = versus.replace("@@RULESET@@", ruleset_id(web.parent / "game"))
    versus = versus.replace("@@BUILD@@", hashlib.sha256((web / "index.pck").read_bytes()).hexdigest()[:10])
    versus = versus.replace("/*@@READYROOM@@*/", read(HERE / "ready_room.js"))
    versus = versus.replace("/*@@KEEPSCREEN@@*/", read(HERE / "keep_screen.js"))
    versus = versus.replace("/*@@FACTIONS@@*/[]", read(web / "factions.json"))
    crests = b64encode((web / "crests.webp").read_bytes()).decode("ascii")
    if report_url:
        versus = "window.LzqjReportURL = " + json.dumps(report_url) + ";\n" + versus
    project = read(web.parent / "game/project.godot")
    title = re.search(r'^config/name="([^"]+)"$', project, re.M)
    if not title:
        raise ValueError("Missing project name in project.godot")
    policy = read(ROOT / "docs/privacy.md")
    shell = read(HERE / "shell.html")
    if analytics:
        if "隐私版本 v9" not in policy or shell.count("lzqj.public.privacy.v9") != 2:
            raise ValueError("Review Analytics consent version before building")
        policy = policy.replace("隐私版本 v9", "隐私版本 v10") + "\n\n" + read(ROOT / "docs/privacy-analytics.md")
        shell = shell.replace("lzqj.public.privacy.v9", "lzqj.public.privacy.v10")
    values = {
        "TITLE": html.escape(title[1]),
        "PAGESTAMP": "__LZQJ_PAGE_STAMP__",
        "ICON": b64encode((ROOT / "skins/game_icon.png").read_bytes()).decode("ascii"),
        "BOOTLOGO": b64encode((ROOT / BOOT_LOGO).read_bytes()).decode("ascii"),
        "STUDIOMARK": b64encode((ROOT / "skins/studio_mark.svg").read_bytes()).decode("ascii"),
        "CONFIG": json.dumps(cfg, ensure_ascii=False),
        "LICENSES": html.escape("\n\n".join(credits)),
        # Godot asks for this interface on consent. A missing interface logs
        # an engine error, so offline builds explicitly decline initialization.
        "ANALYTICS": read(HERE / "analytics.js") if analytics else
                     "window.LzqjMetrics = Object.freeze({start(){return false}, loaded(){}});",
        "PRIVACY": privacy_html(policy),
        "PAKO": read(VENDOR / "pako_inflate.min.js") if offline else "",
        "LOADER": loader,
        "LOBBY": read(HERE / "lobby.html").replace("@@CRESTS@@", crests),
        "CAREERCLOUD": read(HERE / "career_cloud.js"),
        "SUPPORT": support_script(web.parent / "game"),
        "LEADERBOARD": leaderboard_script(),
        "VERSUS": versus,
        "WASM": b64encode(gzip.compress((web / "index.wasm").read_bytes(), compresslevel=5, mtime=0)).decode() if offline else "",
        "PCK": b64encode((web / "index.pck").read_bytes()).decode() if offline else "",
    }
    page = re.sub(r"@@([A-Z]+)@@", lambda m: values[m[1]], shell)
    stamp = hashlib.sha256(page.encode("utf-8")).hexdigest()[:16]
    return page.replace("__LZQJ_PAGE_STAMP__", stamp, 1)


def single_page(web, report_url=None):
    return game_page(web, report_url, offline=True)


def h5_page(web, report_url=None, analytics=False, names=None):
    return game_page(web, report_url, analytics=analytics, names=names)


def validate_h5_archive(archive):
    prefix = "project_LZQJ/"
    page = archive.read(prefix + "index.html")
    cfg = json.loads(re.search(rb"const GODOT_CONFIG = (.+);", page)[1])
    pack = cfg.get("mainPack") or f"{cfg['executable']}.pck"
    wasm = f"{cfg['executable']}.wasm"
    expected = [prefix + name for name in ("FONT-LICENSE.txt", "MUSIC-CREDITS.txt", "LICENSE", "LICENSE-ASSETS.md", "NOTICE.md", "GODOT-COPYRIGHT.txt", "PAKO-LICENSE.txt", "index.html", pack, wasm)]
    if sorted(archive.namelist()) != sorted(expected) or archive.testzip():
        raise ValueError("Unexpected files or damaged archive")
    legacy = (pack, wasm) == ("index.pck", "index.wasm")
    for name, extension in ((pack, "pck"), (wasm, "wasm")):
        if not legacy:
            match = re.fullmatch(rf"index-([0-9a-f]{{16}})\.{extension}", name)
            if not match:
                raise ValueError(f"Invalid asset name: {name}")
            with archive.open(prefix + name) as stream:
                if hashlib.file_digest(stream, "sha256").hexdigest()[:16] != match[1]:
                    raise ValueError(f"Asset hash mismatch: {name}")
        if archive.getinfo(prefix + name).file_size != cfg["fileSizes"].get(name):
            raise ValueError(f"Asset size mismatch: {name}")
    return page


def check_h5_size(entries):
    # platform CLI counts the files in the H5 directory before ZIP compression.
    size = sum(entry.file_size for entry in entries)
    if size > H5_LIMIT:
        raise ValueError(f"H5 preflight failed: {size} bytes exceeds {H5_LIMIT} bytes")
    return size


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--analytics", action="store_true", help="Enable Analytics with v10 privacy consent")
    ap.add_argument("--godot", default=os.getenv("GODOT", "godot"))
    ap.add_argument("--refresh-font", type=Path, help="Refresh bundled subset from NotoSansSC-VF.ttf")
    ap.add_argument("--report-url", type=report_endpoint, help="Optional public HTTPS endpoint for platform reports")
    ap.add_argument("--output-dir", type=Path, default=OUT, help="Isolated local build directory")
    args = ap.parse_args()
    exe = shutil.which(args.godot)
    if not exe:
        ap.error("Set GODOT or pass --godot with the Godot 4.6 console executable")
    version = subprocess.check_output([exe, "--version"], text=True).strip()
    if not version.startswith("4.6."):
        ap.error(f"Expected Godot 4.6, got {version}")
    output = args.output_dir.resolve()
    output.mkdir(exist_ok=True, parents=True)
    if output == OUT.resolve(): (OUT.parent / ".gdignore").touch()
    with tempfile.TemporaryDirectory(prefix="lzqj-", dir=output) as tmp:
        project, web = Path(tmp) / "game", Path(tmp) / "web"
        web.mkdir()
        stage(project, args.refresh_font)

        def run_step(step):
            run = subprocess.run([exe, "--headless", "--path", str(project), *step],
                                 capture_output=True, encoding="utf-8", errors="replace", timeout=180)
            if run.returncode or "ERROR:" in run.stderr or "SCRIPT ERROR" in run.stdout:
                raise RuntimeError(run.stdout + run.stderr)

        for step in [["--import"], ["--export-release", "Web", str(web / "index.html")],
                     ["--script", str(HERE / "room_assets.gd"), "--", str(web)]]:
            run_step(step)
            # HTTP LAN uses raw PCM from AudioStreamWAV.data. A compressed
            # import would be interpreted as loud noise by the Web Audio bridge.
            if step == ["--import"]:
                for sample in (project / "audio/effects").glob("*.wav"):
                    if "compress/mode=0" not in read(sample.with_suffix(".wav.import")):
                        raise ValueError(f"Expected uncompressed WAV import: {sample.name}")
        names = versioned_asset_names(web)
        page = h5_page(web, args.report_url, args.analytics, names).encode()
        assets = {
            "index.html": page,
            **{name: (web / original).read_bytes() for original, name in names.items()},
            "LICENSE": (ROOT / "LICENSE").read_bytes(),
            "LICENSE-ASSETS.md": (ROOT / "LICENSE-ASSETS.md").read_bytes(),
            "NOTICE.md": (ROOT / "NOTICE.md").read_bytes(),
            "GODOT-COPYRIGHT.txt": (web / "GODOT-COPYRIGHT.txt").read_bytes(),
            "PAKO-LICENSE.txt": (VENDOR / "PAKO-LICENSE.txt").read_bytes(),
            "FONT-LICENSE.txt": (VENDOR / "FONT-LICENSE.txt").read_bytes(),
            "MUSIC-CREDITS.txt": MUSIC_CREDITS.read_bytes(),
        }
        tag = hashlib.sha256(page).hexdigest()[:12]
        stem = "project_LZQJ-" + release_version(project) + "-" + tag
        archive = Path(tmp) / (stem + ".zip")
        with zipfile.ZipFile(archive, "w", zipfile.ZIP_DEFLATED, compresslevel=7) as z:
            for name, data in assets.items():
                item = zipfile.ZipInfo("project_LZQJ/" + name)
                z.writestr(item, data, compress_type=zipfile.ZIP_DEFLATED, compresslevel=7)
        with zipfile.ZipFile(archive) as z:
            h5_size = check_h5_size(z.infolist())
            validate_h5_archive(z)
            if any(z.read("project_LZQJ/" + name) != data for name, data in assets.items()):
                raise ValueError("Archive verification failed")
        (output / (stem + ".html")).write_bytes(page)
        for name in names.values():
            (output / name).write_bytes(assets[name])
        os.replace(archive, output / archive.name)
        write(output / "latest-build.txt", archive.name + "\n")
        print(f"H5 preflight: {h5_size} / {H5_LIMIT} bytes ({h5_size / H5_LIMIT:.1%})")
        print(version, archive.name, (output / archive.name).stat().st_size, "bytes")


if __name__ == "__main__":
    main()
