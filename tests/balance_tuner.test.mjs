import assert from 'node:assert/strict';
import test from 'node:test';
import { initialScales, restoreScales, factionScores, evaluate, nextScales, applyScales, formatConfig, scalesChanged } from '../tools/balance/tuner.mjs';

const factions = [{ id: 'weak' }, { id: 'strong' }];
const summary = { factions: [
    { index: 0, games: 30, wins: 6, draws: 0, score: 0.2 },
    { index: 1, games: 30, wins: 24, draws: 0, score: 0.8 }
] };

test('自动调参按配对得分调整强弱阵营并限制单轮幅度', () => {
    const scales = initialScales(factions);
    const scores = factionScores(summary, factions);
    const next = nextScales(factions, scales, scores);
    assert.equal(next.weak, 1.05);
    assert.equal(next.strong, 0.95);
    assert.deepEqual(scalesChanged(scales, next), { weak: 1.05, strong: 0.95 });
    const targeted = nextScales(factions, scales, scores, { active: ['weak'] });
    assert.deepEqual(targeted, { weak: 1.05, strong: 1 });
});

test('倍率始终有上下限，并按基础配置生成无引用候选', () => {
    const config = {
        factions: [{ id: 'weak', recruits: [0, 1] }, { id: 'strong', recruits: [2, 3] }],
        units: [{ hp: 100, power: 10 }, { hp: 200, power: 20 }, { hp: 300, power: 30 }, { hp: 400, power: 40 }]
    };
    const tuned = applyScales(config, { weak: 1.1, strong: 0.9 });
    assert.deepEqual(tuned.units.map(unit => unit.hp), [110, 220, 270, 360]);
    assert.deepEqual(tuned.units.map(unit => unit.power), [11, 22, 27, 36]);
    assert.equal(config.units[0].hp, 100);
    assert.notEqual(tuned.units, config.units);
    const reversed = { factions: [
        { ...summary.factions[1], index: 0 },
        { ...summary.factions[0], index: 1 }
    ] };
    const extreme = nextScales(factions, { weak: 0.75, strong: 1.35 }, factionScores(reversed, factions));
    assert.equal(extreme.weak, 0.75);
    assert.equal(extreme.strong, 1.35);
});

test('写回配置只替换生命和攻击并保留原始排版', () => {
    const text = '{\n  "units": [\n    {"id":"a","hp":100,"power":10,"reach":20},\n    {"id":"b","hp":200,"power":20,"reach":30}\n  ]\n}\n';
    const candidate = { units: [{ hp: 110, power: 11.5 }, { hp: 180, power: 19 }] };
    assert.equal(formatConfig(text, candidate),
        '{\n  "units": [\n    {"id":"a","hp":110,"power":11.5,"reach":20},\n    {"id":"b","hp":180,"power":19,"reach":30}\n  ]\n}\n');
    assert.throws(() => formatConfig(text, { units: [{ hp: 1, power: 1 }] }), /数量不一致/);
});

test('续测读取最佳倍率并拒绝缺失或越界配置', () => {
    assert.deepEqual(restoreScales(factions, { best: { scales: { weak: 1.1, strong: 0.9 } } }), { weak: 1.1, strong: 0.9 });
    assert.throws(() => restoreScales(factions, { best: { scales: { weak: 1.1 } } }), /缺失或越界/);
    assert.throws(() => restoreScales(factions, { weak: 2, strong: 1 }), /缺失或越界/);
});

test('全部阵营达到样本量和双边阈值才判定平衡', () => {
    const scores = {
        weak: { games: 30, score: 0.45, winRate: 0.45 },
        strong: { games: 30, score: 0.55, winRate: 0.55 }
    };
    assert.equal(evaluate(scores).balanced, true);
    assert.equal(evaluate({ ...scores, weak: { ...scores.weak, games: 22 } }).balanced, false);
    assert.equal(evaluate({ ...scores, weak: { ...scores.weak, score: 0.44 } }).balanced, false);
    assert.equal(evaluate({ ...scores, weak: { ...scores.weak, score: 0.5, winRate: 0.4 } }).balanced, false);
});

test('兵种写回跳过奇观和技能表内的同名属性', () => {
    const cfg = {factions:[{openings:[{units:[[1,2]]}]}], special_units:{saint:{hp:450,power:15}}, units:[{id:'a',book:{lines:[']']},hp:10,power:5}], extra:{hp:20}};
    const updated = formatConfig(JSON.stringify(cfg), {units:[{hp:12,power:7}]});
    Object.assign(cfg.units[0], {hp:12,power:7});
    assert.deepEqual(JSON.parse(updated), cfg);
});
