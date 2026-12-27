import {test} from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {expandRoster} from '../tools/unit_behavior.cjs';
import {formatConfig} from '../tools/balance/tuner.mjs';

const text = readFileSync(new URL('../data/campaign.json', import.meta.url), 'utf8');
const cfg = JSON.parse(text);

test('兵种行为与全部技能可展开且不改原表', () => {
    const raw = structuredClone(cfg);
    const rows = expandRoster(cfg);
    assert.equal(rows.length, 128);
    assert.deepEqual(cfg, raw);
    assert.deepEqual(new Set(rows.map(row => row.type ?? row.id)), new Set(Object.keys(cfg.behavior_profiles)));
    assert.equal(rows.filter(row => row.skirmish).length, 7);
    assert.ok(rows[93].stealth && rows[93].skirmish && !rows[93].straight);
    assert.equal(rows[69].burst, 2);
    assert.ok(!rows[69].stealth && rows[69].skirmish);
    assert.ok(rows[12].pass_company && !rows[109].pass_company);
    assert.ok(rows[19].brace && rows[19].cleave);
    assert.ok(rows[124].brace && rows[124].cleave);
    assert.ok(rows.every(row => !Object.hasOwn(row, 'skills')));
});

test('显式零值优先，未知类型或技能被拒绝', () => {
    const fixture = {...cfg, units:[{id:'blade',skills:['brace','shield'],brace:false,shield:0}]};
    assert.deepEqual(expandRoster(fixture), [{id:'blade',brace:false,shield:0}]);
    assert.throws(() => expandRoster({...cfg, units:[{id:'unknown'}]}), /未知类型/);
    assert.throws(() => expandRoster({...cfg, units:[{id:'blade',skills:['unknown']}]}), /未知技能/);
});

test('调参工具对新表无改动往返，奇观和开局不被误写', () => {
    assert.deepEqual(JSON.parse(formatConfig(text, cfg)), cfg);
});
