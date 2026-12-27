"""Render the reporting structure as a standalone HTML file."""
import argparse
import sys
from html import escape
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[4]))
from studio import DB, DEFAULT_ORG, STATE, connect, org


def hierarchy(team, parent=None):
    items = []
    for key, role in team.items():
        if role["parent"] == parent:
            children = hierarchy(team, key)
            items.append(f'<li><b>{escape(role["name"])}</b> <code>{escape(key)}</code>'
                         f'<p>{escape(role["job"])}</p>{children}</li>')
    return "<ul>" + "".join(items) + "</ul>" if items else ""


def page(title, body):
    return f"""<!doctype html><html lang="zh-CN"><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>{escape(title)}</title>
<style>
body{{max-width:960px;margin:4vw auto;padding:0 16px;color:#20343c;background:#f4f3eb;
font:16px/1.6 system-ui;overflow-wrap:anywhere}}
h1,h2,b{{color:#15564f}} ul{{padding-left:1em;border-left:2px solid #a2c5b1}}
li,article{{list-style:none;padding:12px 16px;margin:10px 0;background:white;border-radius:8px}}
p{{margin:4px 0}} code,small{{color:#80501e}} summary{{cursor:pointer}}
pre{{white-space:pre-wrap;font:inherit}}
</style><main><h1>{escape(title)}</h1>{body}</main></html>"""


def save(name, html):
    import tempfile
    import time
    STATE.mkdir(exist_ok=True)
    with tempfile.NamedTemporaryFile("w", dir=STATE, encoding="utf-8", delete=False) as tmp:
        tmp.write(html)
    path = STATE / name
    pending = Path(tmp.name)
    try:
        # Windows can briefly deny a second replace during concurrent refreshes.
        for attempt in range(6):
            try:
                pending.replace(path)
                break
            except PermissionError:
                if attempt == 5:
                    raise
                time.sleep(0.02 * 2 ** attempt)
    finally:
        pending.unlink(missing_ok=True)
    print(path)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("file", nargs="?")
    args = parser.parse_args()
    if args.file is None and DB.is_file():
        db = connect()
        try:
            team = {r["id"]: dict(r) for r in db.execute("SELECT * FROM team ORDER BY rowid")}
        finally:
            db.close()
    else:
        team = org(args.file or DEFAULT_ORG)
    save("organization.html", page("团队分工", hierarchy(team)))
