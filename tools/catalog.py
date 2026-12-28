"""Generate the offline index and optionally a self-contained GitHub Pages site."""
from pathlib import Path
from html import escape
import argparse
import csv
import hashlib
import json
import re
import shutil
from web.play_files import is_play_file
import struct
import wave

ROOT = Path(__file__).resolve().parents[1]
REPO = "https://github.com/PAIMON2000/liezhen-qianjun"
FONT_LICENSE = "tools/web/vendor/FONT-LICENSE.txt"
parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("--pages", action="store_true", help="Also stage the public site in exports/pages")
args = parser.parse_args()

def text(path):
    return (ROOT / path).read_text(encoding="utf-8")

game_version = re.search(r'config/version="([^"]+)"', text("project.godot"))[1]
version = game_version + "-20261228"
names = json.loads(re.search(r"const NAMES = (\[.*?\])", text("src/pixel_units.gd"), re.S)[1])
with (ROOT / "docs/asset-rights.csv").open(encoding="utf-8-sig", newline="") as file:
    approvals = {}
    for record in csv.DictReader(file):
        path = record["path"]
        if not path or path in approvals or not record["source"] or not record["credit"]:
            raise ValueError(f"Check source, credit and uniqueness: {path}")
        approvals[path] = record
rows = []
def add(section, title, path, usage):
    src = ROOT / path
    data = src.read_bytes()
    assert (ROOT / usage).is_file(), usage
    kind = src.suffix[1:].upper()
    if kind == "PNG":
        w, h = struct.unpack(">II", data[16:24])
        spec = f"{w} × {h}"
    elif kind == "WAV":
        with wave.open(str(src)) as clip:
            spec = f"{clip.getnframes()/clip.getframerate():.2f} 秒 · {clip.getframerate()//1000} kHz"
    elif kind == "SVG":
        spec = "矢量图"
    else:
        spec = "中文子集"
    approval = approvals.get(path)
    digest = hashlib.sha256(data).hexdigest()
    if src.is_symlink() or not approval or approval["sha256"] != digest:
        raise ValueError(f"Unreviewed asset or changed content: {path}")
    license_id = approval["license"]
    if (license_id, approval["credit"]) not in {
        ("CC BY 4.0", "Link-稚子工作室"), ("OFL-1.1", FONT_LICENSE)
    } or (license_id == "OFL-1.1") != (kind == "TTF"):
        raise ValueError(f"Review license and attribution for {path}")
    rows.append((section, title, path, kind, spec, len(data), usage, license_id, digest))

for i, name in enumerate(names):
    for team, key in [("主队", "home"), ("客队", "away")]:
        add("兵种动作", name + " · " + team, f"src/motion/{i:02}_{key}.png", "src/unit_frames.gd")
styles = {name:int(row) for name,row in re.findall(r'"([^"\n]+)": \[(\d+),',text("skins/oak_trial.gd"))}
for name in names:
    add("阵营战场", name + " · 地表", f"skins/oak_trial/field_{styles[name]}.png", "skins/oak_trial.gd")
for name, file, use in [
    ("村落与地物组合", "oak_trial/groups","skins/oak_trial.gd"),
    ("草甸底纹","fort_meadow","skins/meadow.gd"),
    ("地区远山","biomes","skins/landmarks.gd"),
    ("秋野地面与光照","autumn/field","skins/harvest/field.gd"),
    ("秋野草簇与边缘","autumn/scenery","skins/autumn/fort.gd"),
    ("丰收地物与建筑","harvest/scenery","skins/harvest/field.gd"),
    ("羊群动作","wildlife/sheep_motion","src/wildlife_view.gd")]:
    add("环境布景", name, "skins/"+file+".png", use)
for name,file,use in [
    ("战斗动效","battle_fx","oak_fx"),("伤害范围圈","damage_ring","damage_ring"),("兵种标识","unit_marks","unit_icons"),
    ("回合题字","round_gold","round_type"),("指令图标","mist_symbols","command_glyphs")]:
    add("战斗表现",name,"src/"+file+".png","src/"+use+".gd")
for key, name in zip("cards walls sites saint elephant".split(),"国策卡面 城防设施 国策地标 圣女 战象".split()):
    add("国策图鉴",name,"src/policy_pixels/"+key+".png","src/policy_art.gd")
for key, name in zip("paper mainland regions settlements mast_coast mast_props mast_ridge provinces".split(),
                      "纸纹底图 大陆轮廓 地区地物 城镇建筑 白桅海岸 白桅近景 白桅山林 辖区编号图".split()):
    add("烬环海",name,"data/ember/"+key+".png","src/ember_map.gd")
for key, name in [("oak","灰冠古道"),("frost","冰河灯渡"),("jade","林间果市")]:
    for suffix, label in [("", "场景"),("_cloth","帷幕")]:
        add("界面与标志", name+" · "+label, "skins/ui_factions/"+key+suffix+".png","src/ui_a_theme.gd")
for file, name, usage in [
    ("faction_standards.png","十六阵营军旗","src/war_room.gd"),
    ("game_icon.png","应用图标","project.godot"),("boot_logo.png","启动画面","project.godot"),
    ("wordmark.png","游戏题字","src/main_menu.gd"),("studio_mark.svg","工作室标志","src/main_menu.gd")]:
    add("界面与标志",name,"skins/"+file,usage)
sounds = """alert 警示 back 返回 banner 战旗 capture 占领 clash 交锋 click 点击 coin 金币 confirm 确认
defeat 战败 draw 平局 drum 战鼓 error 提醒 fall 溃退 gallop 奔马 hit 命中 march 脚步 move 移动
open 打开 order 下令 page 翻页 pause 暂停 phoenix 金凤 place 布阵 rally 重整 recruit 招募
resume 继续 ring 金属回响 save 保存 select 选中 shot 发射 siege 攻城 speed 调速 start 开战
target 目标 upgrade 升级 vanish 退场 victory 胜利 volley 齐射 wind 风声""".split()
for key, name in zip(sounds[::2],sounds[1::2]):
    add("游戏音效",name,"audio/effects/"+key+".wav","src/game_sound.gd")
add("字体","中文界面字体","tools/web/vendor/mobile.ttf","tools/web/build.py")
paths = {r[2] for r in rows}
expected = {p.relative_to(ROOT).as_posix() for d in ("src","data","skins","audio/effects","tools/web/vendor")
            for p in (ROOT/d).rglob("*") if p.suffix.lower() in {".png",".webp",".jpg",".jpeg",".gif",".svg",".ttf",".otf",".wav",".ogg",".mp3"}}
if paths != expected or paths != set(approvals) or len(rows) != len(paths):
    raise ValueError(f"Review asset inventory: {(paths ^ expected) | (paths ^ set(approvals))}")
with (ROOT/"docs/assets.csv").open("w",encoding="utf-8-sig",newline="") as out:
    w=csv.writer(out,lineterminator="\n")
    w.writerow(["分类","名称","文件","格式","规格","字节","调用入口","许可","SHA-256"])
    w.writerows(rows)

def format_row(row, source_base):
    group,title,path,kind,spec,size,usage,lic,sha=row
    source = escape(approvals[path]["source"])
    link = FONT_LICENSE if lic == "OFL-1.1" else source_base+"LICENSE-ASSETS.md"
    if kind=="WAV":
        media=f'<button type="button" class="listen" data-src="{path}" aria-label="试听{title}">▶ 试听</button>'
    elif kind=="TTF":
        media=f'<button type="button" class="font" data-src="{path}" aria-label="预览中文字体">试排文字</button>'
    else:
        media=f'<a href="{path}" class="preview" aria-label="放大预览{title}"><img loading="lazy" decoding="async" src="{path}" alt="{title}"></a>'
    return f'''<tr data-cat="{group}" data-kind="{kind}"><td>{media}</td><td><small>{group}</small><strong><a class="title" href="{path}">{escape(title)}</a></strong>
<a class="path" href="{path}">{path}</a></td><td>{kind} · {spec}<small>{size/1024:,.1f} KiB</small></td>
<td><a href="{source_base}{usage}">{usage}</a><small><a class="license" href="{link}">{lic}</a></small><small>{source}</small></td>
<td><details><summary>{sha[:10]}</summary><code>{sha}</code></details></td>
<td><a class="download" href="{path}" download aria-label="下载{title} {kind}">下载 ↓</a></td></tr>'''
groups=list(dict.fromkeys(row[0] for row in rows))
tabs=''.join(f'<button data-group="{group}">{group} <b>{sum(r[0]==group for r in rows)}</b></button>' for group in groups)
def render(source_base=""):
    html=text("tools/catalog.template.html")
    values={"VERSION":version,"COUNT":len(rows),"TABS":tabs,"REPO":REPO,"SOURCE":source_base,
            "ROWS":"\n".join(format_row(r, source_base) for r in rows),
            "IMAGES":sum(r[3] in ["PNG","SVG"] for r in rows),"SOUNDS":len(sounds)//2}
    for token, value in values.items():
        html=html.replace("@@"+token+"@@",str(value))
    return html

(ROOT/"assets.html").write_text(render(),encoding="utf-8",newline="\n")
if args.pages:
    site = ROOT / "exports/pages"
    site.mkdir(parents=True, exist_ok=True)
    (site.parent / ".gdignore").touch()
    # Only the listed runtime files, licenses and catalog belong on this site.
    files = paths | {"docs/assets.csv", FONT_LICENSE, "LICENSE"}
    allowed = files | {"index.html", ".nojekyll"}
    unexpected = [p for p in site.rglob("*") if p.is_symlink() or
                  (p.is_file() and p.relative_to(site).as_posix() not in allowed
                   and not is_play_file(p.relative_to(site).as_posix()))]
    if unexpected:
        raise ValueError(f"Unexpected files in site output: {unexpected}")
    for path in sorted(files):
        target = site / path
        target.parent.mkdir(parents=True,exist_ok=True)
        shutil.copyfile(ROOT / path, target)
    (site / ".nojekyll").write_bytes(b"")
    (site / "index.html").write_text(render(f"{REPO}/blob/v{version}/"),encoding="utf-8",newline="\n")
    print("Pages site:", site)
print(f"v{version}: {len(rows)} files, {len(groups)} categories")
