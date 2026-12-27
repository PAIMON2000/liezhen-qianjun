// Embedded verbatim in the offline report. Keep all report data in text nodes.
function dashboard({mode, seed, version, engine, created, factions, maps, games, hz, summary, limits, unitNames}) {
    const byId = id => document.getElementById(id);
    function add(parent, tag, text = '', cls = '') {
        const node = document.createElement(tag);
        node.className = cls;
        node.textContent = text;
        parent.append(node);
        return node;
    }
    function row(table, values, header = false) {
        const tr = table.insertRow();
        for (const value of values) add(tr, header ? 'th' : 'td', value);
        return tr;
    }
    const pct = x => (100 * x).toFixed(1) + '%';
    const score = s => s?.games ? pct(s.score) : '—';
    const record = s => [s.wins, s.draws, s.losses].join(' / ');
    const duration = s => s.rounds ? (s.seconds / s.rounds).toFixed(1) + ' 秒' : '—';
    const side = winner => ['平局', '左胜', '右胜'][winner + 1];
    function bar(cell, s) {
        if (!s.games) return;
        const track = add(cell, 'span', '', 'track');
        const fill = add(track, 'span', '', s.score < .5 ? 'low' : 'high');
        fill.style.left = pct(Math.min(.5, s.score));
        fill.style.width = pct(Math.abs(s.score - .5));
    }

    byId('mode').textContent = mode === 'opening' ? '开局单回合' : '完整对局';
    byId('params').textContent = '排程种子 ' + [seed].flat().join('、') + '　' + (games.length / 2) + ' 组，每组换边打 2 局　' + new Date(created).toLocaleString('zh-CN');
    byId('scope').textContent = mode === 'opening'
        ? '仅用初始军团打一个回合，开局花费可能不同，剩余金币不用于增兵。'
        : '双方使用同一套 AI 规则升本和招募，按整局胜负计分。';
    byId('version').textContent = '引擎 ' + engine + '　规则指纹 ' + version;
    const s = summary.overall;
    for (const [label, value] of [
        ['对局总数', s.games], ['左侧得分率', score(s)], ['左胜 / 平 / 右胜', record(s)],
        ['每回合用时', duration(s)], ['超时 / 总回合', s.timeouts + ' / ' + s.rounds], ['无首攻回合', s.noAttack],
    ]) {
        const stat = add(byId('stats'), 'div');
        add(stat, 'span', label);
        add(stat, 'strong', value);
    }
    const alerts = byId('alerts');
    add(alerts, 'summary', summary.alerts.length ? '需复核 · ' + summary.alerts.length + ' 项' : '未触发告警');
    alerts.open = !!summary.alerts.length;
    const list = add(alerts, 'ul');
    for (const line of summary.alerts) add(list, 'li', line);
    if (limits && summary.factions.some(f => f.games < 2 * limits.minPairs))
        add(byId('scope'), 'span', ' 部分阵营不足 ' + limits.minPairs + ' 组，未判断其胜率和得分偏差。');

    const ranking = byId('ranking');
    const roster = [...summary.factions].filter(x => x.games).sort((a, b) => b.score - a.score || a.index - b.index);
    const openings = Array.from({length: Math.max(0, ...roster.map(x => factions[x.index].openings.length))}, (_, i) => i);
    row(ranking, ['阵营', '局数', '胜 / 平 / 负', '胜率', '得分率', ...openings.map(i => '开局 ' + (i + 1))], true);
    for (const stats of roster) {
        const f = factions[stats.index];
        const tr = row(ranking, [f.name, stats.games, record(stats), pct(stats.wins / stats.games), score(stats)]);
        bar(tr.cells[4], stats);
        for (const i of openings) {
            const stat = summary.openings.find(x => x.index === stats.index && x.opening === i);
            const cell = add(tr, 'td', f.openings[i] || '—');
            if (f.openings[i]) add(cell, 'small', score(stat) + ' · ' + (stat?.games ?? 0) + ' 局');
        }
    }
    const terrain = byId('terrain');
    row(terrain, ['地图', '局数', '左胜 / 平 / 右胜', '左侧得分率', '回合数', '每回合用时', '超时回合', '无首攻回合'], true);
    for (const m of summary.maps) {
        if (!m.games) continue;
        const tr = row(terrain, [maps[m.index], m.games, record(m), score(m), m.rounds, duration(m), m.timeouts, m.noAttack]);
        bar(tr.cells[3], m);
    }
    if (mode === 'match') {
        const tempo = byId('tempo');
        tempo.hidden = false;
        const table = add(add(tempo, 'div', '', 'scroll'), 'table');
        row(table, ['回合', '到达局数', '平均用时', '超时回合', '超时率', '无首攻回合'], true);
        const count = games.reduce((max, g) => Math.max(max, g.rounds.length), 0);
        for (let i = 0; i < count; i++) {
            const rounds = games.map(g => g.rounds[i]).filter(Boolean);
            const seconds = rounds.reduce((sum, r) => sum + r.tick, 0) / hz;
            const timeouts = rounds.filter(r => r.timeout).length;
            row(table, [i + 1, rounds.length, (seconds / rounds.length).toFixed(1) + ' 秒',
                timeouts, pct(timeouts / rounds.length), rounds.filter(r => r.noAttack).length]);
        }
    }

    // Both seats contribute to the same matchup. The row faction is the reference.
    const pairs = new Map();
    const key = (a, b) => Math.min(a, b) + '-' + Math.max(a, b);
    for (const g of games) {
        const k = key(g.left, g.right);
        if (!pairs.has(k)) pairs.set(k, []);
        pairs.get(k).push(g);
    }
    const panel = byId('detail');
    let selected;
    function select(button, pair) {
        selected?.setAttribute('aria-pressed', 'false');
        selected = button;
        button.setAttribute('aria-pressed', 'true');
        panel.replaceChildren();
        add(panel, 'h3', button.title);
        for (const g of pair) {
            const box = add(panel, 'details');
            box.open = pair.length <= 2;
            const left = factions[g.left], right = factions[g.right];
            add(box, 'summary', maps[g.map] + ' · ' + left.name + ' / ' + right.name + ' · ' + side(g.winner));
            add(box, 'p', '排程 ' + (g.runSeed ?? seed) + ' · 第 ' + (g.originalId ?? g.id) + ' 组 · 对局种子 ' + g.seed);
            add(box, 'p', left.openings[g.lo] + ' / ' + right.openings[g.ro]);
            const table = add(box, 'table');
            row(table, ['回合', '结果', '秒', '生命', '金币', '存活', '等级'], true);
            g.rounds.forEach((r, i) => row(table, [
                i + 1, side(r.winner) + (r.timeout ? ' 超时' : '') + (r.noAttack ? ' 无首攻' : ''),
                (r.tick / hz).toFixed(1), r.life.join('/'), r.gold.join('/'), r.alive.join('/'), r.tiers.join('/'),
            ]));
            if (unitNames) {
                const rosters = add(box, 'details');
                add(rosters, 'summary', '查看出战兵种');
                for (const [i, r] of g.rounds.entries()) {
                    add(rosters, 'strong', '第 ' + (i + 1) + ' 回合');
                    r.units.forEach((army, seat) => add(rosters, 'p',
                        (seat === 0 ? left.name : right.name) + '　' + army.map(k => unitNames[k]).join('、')));
                }
            }
        }
        panel.scrollTop = 0;
    }
    const grid = byId('grid');
    const name = x => factions[x.index].name;
    row(grid, ['得分 %', ...roster.map(name)], true);
    for (const a of roster) {
        const tr = row(grid, [name(a)]);
        for (const b of roster) {
            const pair = pairs.get(key(a.index, b.index));
            const td = add(tr, 'td');
            if (!pair) { td.textContent = '·'; continue; }
            const wins = pair.filter(g => g.winner === (g.left === a.index ? 0 : 1)).length;
            const draws = pair.filter(g => g.winner === -1).length;
            const fraction = (wins + draws / 2) / pair.length;
            const button = add(td, 'button', (fraction * 100).toFixed(0));
            button.className = ['cold', 'cool', 'even', 'warm', 'hot'][Math.round(fraction * 4)];
            button.title = name(a) + ' 对 ' + name(b) + ' · ' + pct(fraction) + ' · ' + wins + ' 胜 ' + draws + ' 平 ' + (pair.length - wins - draws) + ' 负';
            button.setAttribute('aria-label', button.title);
            button.setAttribute('aria-pressed', 'false');
            button.onclick = () => select(button, pair);
            if (!selected) button.click();
        }
    }
}

export function renderReport(report) {
    const json = JSON.stringify(report).replaceAll('<', '\\u003c');
    return `<!doctype html>
<html lang="zh-CN"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">
<title>列阵千军 · 平衡性测试</title>
<style>
*{box-sizing:border-box}
body{margin:0;color:#1d363c;background:#f3f5f4;font:14px/1.55 system-ui,sans-serif;font-variant-numeric:tabular-nums}
header{background:#15373e;color:white;border-top:4px solid #d6ac65}
main,.wrap{width:min(96%,1440px);margin:auto}
.wrap{display:flex;align-items:center;justify-content:space-between;gap:14px;flex-wrap:wrap;padding:24px 0}
h1,h2,h3,p{margin:0}h1{font-size:25px}h2{font-size:19px}h3{font-size:15px}
#mode{color:#ffdc98;font-size:14px;padding-left:14px}#params{color:#c0d5d3;margin-top:5px}
a{color:#d6e8e5;text-decoration:none;margin-right:18px}a:hover{text-decoration:underline}
#stats{display:grid;grid-template-columns:repeat(auto-fit,minmax(155px,1fr));padding:18px 0;gap:15px}
#stats div{padding-left:16px;border-left:2px solid #b2c8c5;color:#506468}
strong{display:block;font-size:22px;color:#15373e}
summary,button{cursor:pointer}summary{font-weight:600}
#alerts{background:#e3f1ed;color:#20594c;padding:12px 20px}
#alerts:has(li){background:#fff1d9;color:#774518}
#alerts:not(:has(li)) summary{list-style:none;pointer-events:none}
ul{margin:6px 0 0;padding-left:24px;max-height:130px;overflow:auto}
section{background:white;border:1px solid #dee6e5;margin:18px auto;padding:20px;scroll-margin:12px}
p,footer,small{font-size:13px;color:#526b71}p{margin:4px 0 14px}
footer{overflow-wrap:anywhere;margin-bottom:24px}
.scroll{overflow:auto}table{width:100%;border-collapse:collapse;text-align:right;white-space:nowrap}
td,th{padding:8px 12px;border-bottom:1px solid #e8eeed}
th{background:#edf3f2;color:#51686e;font-size:13px}
tr:hover{background:#faf7ef}td:first-child,th:first-child{text-align:left;font-weight:600}
small{display:inline-block;min-width:100px;margin-left:8px}
.track{display:inline-block;position:relative;margin-left:12px;background:#e9eeed;width:95px;height:8px;vertical-align:middle}
.track span{position:absolute;height:100%}.track:after{content:"";position:absolute;background:#36545b;left:50%;height:14px;top:-3px;width:1px}
.high,.hot{background:#126b68;color:white}.low,.cold{background:#a75425;color:white}
.warm{background:#a8d8d1}.even{background:#edf1ee}.cool{background:#f5cfab}
.matrix{display:grid;grid-template-columns:minmax(0,1fr) minmax(360px,34%);gap:20px}
#grid{text-align:center;border-collapse:separate;border-spacing:2px}
#grid td,#grid th{padding:0;border:none}#grid th:not(:first-child){writing-mode:vertical-rl;padding:7px 0;letter-spacing:1px}
#grid tr>:first-child{position:sticky;left:0;background:white;padding:0 5px}
button{border:none;min-width:32px;width:100%;padding:8px 3px;font:inherit;font-size:13px;color:inherit}
button:hover,button[aria-pressed=true],button:focus-visible{outline:2px solid #142c33;outline-offset:-2px;box-shadow:inset 0 0 0 3px white}
#detail{overflow:auto;max-height:660px;background:#f6f9f8;padding:14px}
#detail details{margin-top:14px;padding-top:12px;border-top:1px solid #cfdcda}
#detail strong{font-size:13px;margin-top:8px}
#detail td,#detail th{font-size:12px;padding:5px 4px}
@media(max-width:1080px){.matrix{grid-template-columns:100%}#detail{max-height:400px}}
@media print{body{background:white}*{print-color-adjust:exact}nav{display:none}.scroll,ul,#detail{overflow:visible;max-height:none}.matrix{display:block}section{break-inside:avoid}table{font-size:11px}td,th{padding:3px}small{display:block}}
</style></head><body>
<header><div class="wrap"><div><h1>列阵千军 · 平衡性测试<span id="mode"></span></h1><div id="params"></div></div>
<nav><a href="#ranks">阵营与开局</a><a href="#pairs">对阵热图</a><a href="#maps">地图</a></nav></div></header>
<main><noscript>请在浏览器中启用 JavaScript 后查看本地报告。</noscript>
<div id="stats"></div><details id="alerts"></details>
<section id="ranks"><h2>阵营与开局</h2>
<p><span id="scope"></span>双方均不下达手动指令。小样本结果仅供筛查。<br>
胜率为胜局数除以总局数。得分率按胜 1 分、平 0.5 分、负 0 分计算，竖线标记 50%。各开局列显示得分率和局数。</p>
<div class="scroll"><table id="ranking"></table></div></section>
<section id="pairs"><h2>对阵热图</h2>
<p>行阵营对列阵营的得分率，青色偏高，橙色偏低。悬停查看战绩，点击查看每局明细。明细中的数据按左 / 右排列。</p>
<div class="matrix"><div class="scroll"><table id="grid"></table></div><div id="detail" aria-live="polite"></div></div></section>
<section id="maps"><h2>地图与左右侧表现</h2>
<p>每组在同一地图使用相同种子交换左右侧。超时统计包括长期僵持的回合，按双方剩余战力判定胜负。</p>
<div class="scroll"><table id="terrain"></table></div></section>
<section id="tempo" hidden><h2>各回合用时</h2><p>只统计打到该回合的对局。提前结束的对局不会计入后续回合。</p></section>
<footer id="version"></footer></main>
<script type="application/json" id="data">${json}</script>
<script>(${dashboard})(JSON.parse(document.getElementById('data').textContent))</script>
</body></html>`;
}
