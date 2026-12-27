import assert from 'node:assert/strict';
import test from 'node:test';
import { snapshot, validateGame, validatePurchases } from '../tools/balance/engine.mjs';
import { mkdtempSync, readFileSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { renderReport } from '../tools/balance/report.mjs';
import { schedule } from '../tools/balance/schedule.mjs';
import { combine } from '../tools/balance/combine.mjs';

const factions = Array.from({ length: 16 }, () => ({ openings: ['甲', '乙', '丙'] }));
const setup = {
    entries: factions.map((_, i) => i),
    maps: Array.from({ length: 10 }, (_, i) => i),
    seed: 1221,
    samples: 1
};
const full = schedule({ factions }, setup);

test('16 阵营逐对换边，48 套开局各 10 局，10 图各 24 局', () => {
    assert.equal(full.length, 240);
    const pairs = new Set();
    for (let i = 0; i < full.length; i += 2) {
        const a = full[i];
        assert.notEqual(a.left, a.right);
        pairs.add([a.left, a.right].sort((x, y) => x - y).join(','));
        assert.deepEqual(full[i + 1], { ...a, left: a.right, right: a.left, lo: a.ro, ro: a.lo });
    }
    assert.equal(pairs.size, 120);
    for (const i of setup.entries) {
        for (const k of [0, 1, 2]) {
            assert.equal(full.filter(g => g.left === i && g.lo === k).length, 5);
        }
        assert.equal(new Set(full.filter(g => g.left === i).map(g => g.map)).size, 10);
    }
    for (const map of setup.maps) assert.equal(full.filter(g => g.map === map).length, 24);
});

test('短赛程沿用完整排程的组号和种子，增加采样保留原始首轮', () => {
    assert.deepEqual(full, schedule({ factions }, setup));
    assert.notDeepEqual(full, schedule({ factions }, { ...setup, seed: 1222 }));
    const all = schedule({ factions }, { ...setup, samples: 2 });
    assert.deepEqual(all.slice(0, full.length), full);
    const short = schedule({ factions }, { ...setup, samples: 2, days: 1 });
    assert.deepEqual(short, [...full.slice(0, 16), ...all.slice(240, 256)]);
    assert.equal(new Set(short.slice(0, 16).map(g => g.left)).size, 16);
});

test('三个非连续阵营轮空，每对九组覆盖全部开局组合', () => {
    const entries = [15, 1, 7];
    const games = schedule({ factions }, { ...setup, entries, samples: 9, maps: [3] });
    assert.equal(games.length, 54);
    assert.ok(games.every(g => g.map === 3));
    for (const left of entries) {
        for (const right of entries) {
            const cases = games.filter(g => g.left === left && g.right === right);
            assert.equal(new Set(cases.map(g => g.lo + '-' + g.ro)).size, left === right ? 0 : 9);
        }
    }
});

test('拒绝错位、超时标记异常、负金币和未结算记录', () => {
    const meta = { limit: 1350, maxRounds: 12 };
    const spec = full[0];
    const round = {
        tick: 1350, timeout: true, noAttack: false, winner: 0, battleSeed: 777,
        gold: [0, 0], alive: [5, 3], life: [50, 49], tiers: [1, 1], units: [[1], [2]]
    };
    const game = { ...spec, winner: 0, rounds: [round] };
    validateGame(spec, game, meta, 'opening');
    const longRun = { ...meta, limit: 54000, hz: 15, stalemateTicks: 2250 };
    assert.throws(() => validateGame(spec, game, longRun, 'opening'));
    const standoff = { ...round, tick: 3000 };
    validateGame(spec, { ...game, rounds: [standoff] }, longRun, 'opening');
    const elimination = { ...standoff, alive: [5, 0], timeout: false };
    validateGame(spec, { ...game, rounds: [elimination] }, longRun, 'opening');
    validateGame(spec, { ...game, rounds: [{ ...standoff, timeout: false }] }, longRun, 'opening');
    validateGame(spec, { ...game, rounds: [{ ...round, tick: 861, timeout: false }] }, longRun, 'opening');
    assert.throws(() => validateGame(spec, { ...game, rounds: [{ ...standoff, tick: 3001 }] }, longRun, 'opening'));
    assert.throws(() => validateGame(full[1], game, meta, 'opening'));
    assert.throws(() => validateGame(spec, game, meta, 'match'));
    for (const bad of [{ tick: 1351 }, { timeout: false }, { gold: [0, -1] }, { winner: 1 }]) {
        assert.throws(() => validateGame(spec, { ...game, rounds: [{ ...round, ...bad }] }, meta, 'opening'));
    }
});

test('战术模式逐回合保留双方 AI 指令数', () => {
    const meta = { limit: 54000, hz: 15, stalemateTicks: 2250, maxRounds: 12 };
    const round = {
        tick: 600, timeout: false, noAttack: false, winner: 0, battleSeed: 777,
        gold: [0, 0], alive: [5, 0], life: [50, 0], tiers: [1, 1], units: [[1], [2]], orders: [4, 3]
    };
    const game = { ...full[0], winner: 0, rounds: [round] };
    validateGame(full[0], game, meta, 'tactics');
    validateGame(full[0], game, meta, 'skirmish');
    for (const mode of ['skirmish', 'tactics']) {
        assert.throws(() => validateGame(full[0], { ...game, rounds: [{ ...round, orders: undefined }] }, meta, mode), /赛果与排程不符/);
        assert.throws(() => validateGame(full[0], { ...game, rounds: [{ ...round, orders: [4, -1] }] }, meta, mode), /赛果与排程不符/);
    }
});

test('合并时保留原始组号，拦截重复种子、版本差异、残缺数据和换边漂移', () => {
    function trial(seed) {
        const options = { ...setup, seed, entries: [0, 1] };
        const games = schedule({ factions }, options).map(g => ({
            ...g, winner: 0, rounds: [{
                tick: 600, timeout: false, noAttack: false, winner: 0, battleSeed: seed + 10,
                gold: [0, 0], alive: [5, 0], life: [50, 49], tiers: [1, 1], units: [[g.left], [g.right]]
            }]
        }));
        return { seed, options, games, factions, mode: 'opening', version: 'v1', limit: 1350, maxRounds: 12 };
    }
    const a = trial(1), b = trial(2);
    const report = combine([a, b]);
    assert.deepEqual(report.games.map(g => g.id), [1, 1, 2, 2]);
    assert.deepEqual(report.games.map(g => g.originalId), [1, 1, 1, 1]);
    assert.throws(() => combine([a, a]), /重复/);
    assert.throws(() => combine([a, { ...b, version: 'v2' }]), /version/);
    assert.throws(() => combine([a, { ...b, games: b.games.slice(1) }]), /不完整/);
    b.games[1].rounds[0].units[0] = [7];
    assert.throws(() => combine([a, b]), /阵容/);
    b.games[1].rounds[0].battleSeed++;
    assert.throws(() => combine([a, b]), /换边种子/);
});

test('离线报告中配置文字不能中断数据标签', () => {
    const data = { name: '</script><h1>测试</h1>' };
    const page = renderReport(data);
    assert.ok(!page.includes(data.name));
    assert.deepEqual(JSON.parse(page.match(/id="data">(.+?)<\/script>/)[1]), data);
});

test('规则快照保留启动图，避免 Godot 在后台运行时缺资源', () => {
    const root = fileURLToPath(new URL('../', import.meta.url));
    const dir = mkdtempSync(join(tmpdir(), 'lzqj-balance-snapshot-'));
    try {
        snapshot(root, dir);
        assert.deepEqual(readFileSync(join(dir, 'skins/boot_logo.png')), readFileSync(join(root, 'skins/boot_logo.png')));
    } finally {
        rmSync(dir, { recursive: true, force: true });
    }
});

function openingEconomy() {
    const config = JSON.parse(readFileSync(new URL('../data/campaign.json', import.meta.url)));
    const units = [0, 1].map(i => config.factions[i].openings[0].units.map(([kind]) => kind));
    const costs = units.map(army => army.reduce((sum, k) => sum + config.units[k].cost, 0));
    return { config, units, costs };
}

test('按竞技配置核对开局、兵种解锁、升级费用和跨回合收入', () => {
    const { config, units, costs } = openingEconomy();
    const gold = costs.map(n => config.initial_gold - n);
    const later = gold.map(n => n + config.round_income[0] - config.upgrade_costs[0]);
    const game = { left: 0, right: 1, lo: 0, ro: 0, rounds: [
        { units, tiers: [1, 1], gold }, { units: structuredClone(units), tiers: [2, 2], gold: later }
    ] };
    validatePurchases(game, config);
    later[1]++;
    assert.throws(() => validatePurchases(game, config), /金币/);
    later[1]--;
    game.rounds[1].units[1].push(units[0][0]);
    assert.throws(() => validatePurchases(game, config), /未解锁/);
    units[0][0] = -1;
    assert.throws(() => validatePurchases(game, config), /初始军团/);
});

test('预设展示的高阶兵种可保留，但未动员时不能额外招募同阶兵种', () => {
    const config = JSON.parse(readFileSync(new URL('../data/campaign.json', import.meta.url)));
    const fi = config.factions.findIndex(f => f.id === 'peacock');
    const lo = config.factions[fi].openings.findIndex(o => o.units.some(([k]) => config.units[k].tier > 1));
    assert.ok(lo >= 0);
    const army = config.factions[fi].openings[lo].units.map(([k]) => k);
    const showcase = army.find(k => config.units[k].tier > 1);
    const cost = army.reduce((s, k) => s + config.units[k].cost, 0);
    const game = { left: fi, right: fi, lo, ro: lo, rounds: [
        { units: [structuredClone(army), structuredClone(army)], tiers: [1, 1], gold: [550 - cost, 550 - cost] },
        { units: [structuredClone(army), structuredClone(army)], tiers: [1, 1], gold: [800 - cost, 800 - cost] },
    ] };
    validatePurchases(game, config);
    game.rounds[1].units[0].push(showcase);
    game.rounds[1].gold[0] -= config.units[showcase].cost;
    assert.throws(() => validatePurchases(game, config), /未解锁/);
});

test('按 12 回合收入表逐轮核对，拦截后期少发的金币', () => {
    const { config, units, costs } = openingEconomy();
    const budgets = [550, 800, 1070, 1360, 1680, 2030, 2420, 2850, 3320, 3830, 4380, 4980];
    assert.equal(config.rounds, budgets.length);
    assert.equal(config.round_income.length, config.rounds - 1);
    assert.equal(config.round_income.at(-1), 600);
    const rounds = budgets.map(budget => ({ units, tiers: [1, 1], gold: costs.map(cost => budget - cost) }));
    const game = { left: 0, right: 1, lo: 0, ro: 0, rounds };
    validatePurchases(game, config);
    rounds[6].gold[1] -= 10;
    assert.throws(() => validatePurchases(game, config), /金币收支不符.*第 7 回合/);
    rounds[6].gold[1] += 10;
    rounds.at(-1).gold[0] -= 100;
    assert.throws(() => validatePurchases(game, config), /金币收支不符.*第 12 回合/);
});
