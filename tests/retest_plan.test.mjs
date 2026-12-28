import test from 'node:test';
import assert from 'node:assert/strict';
import { readdirSync, readFileSync } from 'node:fs';
import { fullJobs, jobsForChangedFiles, parseArguments } from '../tools/retest_plan.mjs';

function names(jobs) {
    return [...new Set(jobs.map((job) => job.name))];
}

test('完整清单覆盖无头与图形测试', () => {
    const headless = fullJobs('headless');
    const full = fullJobs('full');
    assert.ok(names(headless).includes('ember_check'));
    assert.ok(names(headless).includes('standard_life_check'));
    assert.equal(new Set(headless.map(job => job.name)).size, headless.length);
    assert.deepEqual(full.filter(job => !job.graphical), headless);
    assert.ok(full.some(job => job.graphical));
    assert.equal(fullJobs('refresh').at(-2).name, 'measure');
    assert.equal(fullJobs('refresh').at(-1).name, 'check');
    assert.ok(fullJobs('full').every((job) => job.name !== 'measure'));
});

test('所有独立 Godot 测试都纳入清单，只排除显式辅助工具', () => {
    // The autumn preview writes art review PNGs and timing samples. Run it separately.
    const auxiliary = new Set(['silent_stream.gd', 'balance_worker.gd', 'campaign_balance.gd', 'campaign_check.gd', 'measure.gd', 'region_art.gd', 'autumn_environment.gd', 'economy_playthrough_check.gd']);
    // Full economy simulations can be long; run the explicit probe separately.
    const listed = new Set(fullJobs('full').map((job) => job.script.split('/').pop()));
    const attacks = readFileSync(new URL('attack_check.gd', import.meta.url), 'utf8');
    for (const file of ['unit_behavior_cases.gd', 'unit_skill_cases.gd', 'unit_variant_cases.gd']) {
        assert.ok(attacks.includes('preload("res://tests/' + file + '").run(self)'));
        assert.deepEqual(names(jobsForChangedFiles(['tests/' + file]).jobs), ['attack_check']);
        listed.add(file);
    }
    const omitted = readdirSync(new URL('.', import.meta.url))
        .filter((file) => file.endsWith('.gd') && !listed.has(file) && !auxiliary.has(file));
    assert.deepEqual(omitted, []);
});

test('only 接受脚本路径并保留同一测试的全部分辨率和参数', () => {
    assert.deepEqual(names(parseArguments(['--only', 'tests\\campaign_check.gd']).jobs), [
        'campaign_arena_check', 'campaign_economy_check', 'campaign_roster_check',
        'campaign_battle_check', 'campaign_rounds_check',
    ]);
    assert.equal(parseArguments(['--only', 'campaign_rounds_check']).jobs[0].timeout, 600);
    assert.deepEqual(names(jobsForChangedFiles(['tests/campaign_check.gd']).jobs), [
        'campaign_arena_check', 'campaign_economy_check', 'campaign_roster_check',
        'campaign_battle_check', 'campaign_rounds_check',
    ]);
    const layouts = parseArguments(['--only', 'mobile_layout']).jobs;
    assert.deepEqual(layouts.map((job) => job.resolution), ['640x360', '844x390']);
    const touches = parseArguments(['--only', 'campaign_touch']).jobs;
    assert.equal(touches.length, 2);
    assert.deepEqual(touches[1].args, ['--golden-plain']);
});

test('核心规则改动选择核心无头测试', () => {
    const result = jobsForChangedFiles(['src/battle.gd', 'tests/attack_check.gd']);
    assert.deepEqual(names(result.jobs), ['campaign_combat_check', 'cavalry_stability_check', 'attack_check', 'rally_check', 'check']);
    assert.deepEqual(result.unmapped, []);
});

test('改动关联测试默认跳过图形项，需要时显式加入', () => {
    const files = ['src/campaign.gd', 'tests/mobile_layout.gd'];
    const fast = jobsForChangedFiles(files);
    assert.ok(fast.jobs.every((job) => !job.graphical));
    assert.deepEqual(fast.skippedGraphical, ['campaign_touch', 'mobile_layout']);
    const withUi = jobsForChangedFiles(files, true);
    assert.equal(withUi.jobs.filter((job) => job.graphical).length, 4);
    assert.deepEqual(withUi.skippedGraphical, []);
});

test('多文件选择按完整清单顺序去重，未映射源码单独报告', () => {
    const result = jobsForChangedFiles(['src/new_feature.gd', 'README.md', 'tools/retest.mjs', 'src/rules.gd', 'src/battle.gd']);
    assert.deepEqual(result.unmapped, ['src/new_feature.gd']);
    assert.equal(new Set(result.jobs.map((job) => job.label)).size, result.jobs.length);
    assert.deepEqual(names(result.jobs), ['campaign_combat_check', 'cavalry_stability_check', 'attack_check', 'rally_check', 'check']);
});

test('AI 和伤害来源改动覆盖对应回归', () => {
    assert.ok(names(jobsForChangedFiles(['src/bot_brain.gd']).jobs).includes('bot_difficulty_check'));
    assert.ok(names(jobsForChangedFiles(['src/realm.gd']).jobs).includes('realm_economy_probe'));
    assert.ok(names(jobsForChangedFiles(['data/campaign.json']).jobs).includes('realm_economy_probe'));
    for (const source of ['campaign_combat', 'policy_combat', 'policy_siege']) {
        assert.ok(names(jobsForChangedFiles([`src/${source}.gd`]).jobs).includes('battle_stats_check'));
    }
});

test('项目级改动覆盖全部无头测试', () => {
    assert.equal(jobsForChangedFiles(['project.godot']).jobs.length, fullJobs('headless').length);
});

test('非法参数和 refresh 组合会被拒绝', () => {
    for (const args of [
        ['--refresh', '--headless'],
        ['--changed', '--refresh'],
        ['--changed', '--headless'],
        ['--only'],
        ['--only', 'not_a_test'],
        ['--unknown'],
    ]) {
        assert.throws(() => parseArguments(args));
    }
});
