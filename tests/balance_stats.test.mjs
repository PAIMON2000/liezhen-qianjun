import assert from 'node:assert/strict';
import test from 'node:test';
import { readFileSync } from 'node:fs';
import { summarize } from '../tools/balance/stats.mjs';

const limits = {
    minPairs: 2, factionDeviation: 0.15, sideDeviation: 0.10,
    timeoutRate: 0.25, noAttackRate: 0
};

function report(games) {
    return {
        hz: 15, games, maps: ['空地', '林堡'],
        factions: ['甲', '乙', '丙', '丁'].map(name => ({ name, openings: ['一', '二', '三'] }))
    };
}

function pair(id, winner, reverseWinner, map = 1) {
    return [winner, reverseWinner].map((result, seat) => ({
        id, map, left: seat ? 3 : 1, right: seat ? 1 : 3,
        lo: seat ? 2 : 0, ro: seat ? 0 : 2, winner: result,
        rounds: [{ tick: 15, timeout: false, noAttack: false, winner: result }]
    }));
}

test('换边后按原始下标归属阵营与开局，平局各记半分', () => {
    const summary = summarize(report(pair(7, 1, -1)), limits);
    const left = {
        games: 2, wins: 0, losses: 1, draws: 1, rounds: 2,
        timeouts: 0, noAttack: 0, score: 0.25, seconds: 2
    };
    const right = { ...left, wins: 1, losses: 0, score: 0.75 };
    assert.deepEqual(summary.overall, left);
    assert.deepEqual(summary.maps, [{ index: 1, ...left }]);
    assert.deepEqual(summary.factions, [{ index: 1, ...left }, { index: 3, ...right }]);
    assert.deepEqual(summary.openings, [
        { index: 1, opening: 0, ...left }, { index: 3, opening: 2, ...right }
    ]);
    assert.deepEqual(summary.alerts, []);
});

test('多回合局按整局赢家计分，超时和无首攻按回合计数', () => {
    const games = pair(4, 0, 1);
    games[0].rounds = [
        { tick: 7, winner: 1, timeout: false, noAttack: false },
        { tick: 1350, winner: 0, timeout: true, noAttack: false }
    ];
    games[1].rounds = [{ tick: 1350, winner: 1, timeout: true, noAttack: true }];
    const s = summarize(report(games), limits);
    assert.equal(s.factions[0].wins, 2);
    assert.equal(s.overall.rounds, 3);
    assert.equal(s.overall.seconds, 2707 / 15);
    assert.equal(s.overall.timeouts, 2);
    assert.equal(s.overall.noAttack, 1);
    assert.equal(s.alerts.length, 2);
    assert.match(s.alerts[0], /超时率 66\.7%.*2\/3 回合/);
    assert.match(s.alerts[1], /无首攻率 33\.3%.*1\/3 回合/);
});

test('阵营偏差达到最小配对数才提示，左右总体平衡', () => {
    const s = summarize(report([...pair(0, 0, 1), ...pair(1, 0, 1)]), limits);
    assert.equal(s.alerts.length, 2);
    assert.match(s.alerts[0], /乙得分率 100\.0%.*2 对，4 局/);
    assert.match(s.alerts[1], /丁得分率 0\.0%/);
});

test('分地图的左右偏差不会被总得分抵消', () => {
    const s = summarize(report([
        ...pair(0, 1, 1), ...pair(1, 1, 1),
        ...pair(2, 0, 0, 0), ...pair(3, 0, 0, 0)
    ]), limits);
    assert.equal(s.overall.score, 0.5);
    assert.equal(s.alerts.length, 2);
    assert.match(s.alerts[0], /空地左侧得分率 100\.0%/);
    assert.match(s.alerts[1], /林堡左侧得分率 0\.0%/);
});

test('得分偏差与超时率恰等于阈值时不告警', () => {
    const games = [
        ...pair(0, 0, 1), ...pair(1, -1, 1), ...pair(2, 0, 0),
        ...pair(3, 1, 1), ...pair(4, 1, 1)
    ];
    games[0].rounds[0].timeout = true;
    const s = summarize(report(games), { ...limits, timeoutRate: 0.1, sideDeviation: 0.15 });
    assert.equal(s.factions[0].score, 0.65);
    assert.equal(s.overall.score, 0.35);
    assert.deepEqual(s.alerts, []);
});

test('默认阵营阈值包含 45% 和 55%，再多输一局即告警', () => {
    const defaults = JSON.parse(readFileSync(new URL('../tools/balance/limits.json', import.meta.url)));
    const games = Array.from({ length: 20 }, (_, i) => i < 9 ? pair(i, 0, 1) : pair(i, 1, 0)).flat();
    const balanced = summarize(report(games), defaults);
    assert.deepEqual(balanced.factions.map(f => f.score), [0.45, 0.55]);
    assert.deepEqual(balanced.alerts, []);
    games[0].winner = 1;
    const alerts = summarize(report(games), defaults).alerts;
    assert.equal(alerts.length, 2);
    assert.match(alerts[0], /42\.5%/);
    assert.match(alerts[1], /57\.5%/);
});

test('平局只计入得分，无法补足最低胜率', () => {
    const defaults = JSON.parse(readFileSync(new URL('../tools/balance/limits.json', import.meta.url)));
    const games = Array.from({ length: 20 }, (_, i) => i < 8 ? pair(i, 0, 1)
        : i < 10 ? pair(i, -1, -1) : pair(i, 1, 0)).flat();
    const s = summarize(report(games), defaults);
    assert.equal(s.factions[0].score, 0.45);
    assert.equal(s.alerts.length, 1);
    assert.match(s.alerts[0], /乙胜率 40\.0%.*低于 45\.0%/);
    assert.deepEqual(summarize(report(games), { ...defaults, minPairs: 21 }).alerts, []);
});
