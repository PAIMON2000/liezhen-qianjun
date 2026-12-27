function counters(keys = {}) {
    return {
        ...keys, games: 0, wins: 0, losses: 0, draws: 0,
        rounds: 0, timeouts: 0, noAttack: 0, ticks: 0
    };
}

function record(stats, game, seat) {
    stats.games++;
    if (game.winner === -1) stats.draws++;
    else if (game.winner === seat) stats.wins++;
    else stats.losses++;
    for (const round of game.rounds) {
        stats.rounds++;
        stats.ticks += round.tick;
        if (round.timeout) stats.timeouts++;
        if (round.noAttack) stats.noAttack++;
    }
}

function checkLimits(summary, report, limits) {
    const alerts = [];
    const percent = rate => (100 * rate).toFixed(1) + '%';
    function checkScore(stats, label, deviation) {
        // Every scenario is played on both sides. Count pairs, not individual games.
        if (stats.games < 2 * limits.minPairs) return;
        if (Math.abs(stats.wins - stats.losses) / (2 * stats.games) > deviation) {
            alerts.push(`${label}得分率 ${percent(stats.score)}（${stats.games / 2} 对，${stats.games} 局），偏离 50% 超过 ${(100 * deviation).toFixed(1)} 个百分点`);
        }
    }
    for (const f of summary.factions) {
        const name = report.factions[f.index].name;
        // A draw is half a point, but it cannot satisfy the minimum win rate.
        if (f.games >= 2 * limits.minPairs && f.wins / f.games < (limits.minFactionWinRate ?? 0)) {
            alerts.push(`${name}胜率 ${percent(f.wins / f.games)}（${f.wins} 胜，${f.draws} 平，${f.games} 局），低于 ${percent(limits.minFactionWinRate)}`);
        } else {
            checkScore(f, name, limits.factionDeviation);
        }
    }
    checkScore(summary.overall, '全局左侧', limits.sideDeviation);
    for (const m of summary.maps) {
        checkScore(m, report.maps[m.index] + '左侧', limits.sideDeviation);
    }

    const { rounds, timeouts, noAttack } = summary.overall;
    function checkRate(count, label, limit) {
        if (rounds && count / rounds > limit) {
            alerts.push(`${label} ${percent(count / rounds)}（${count}/${rounds} 回合），超过 ${percent(limit)}`);
        }
    }
    checkRate(timeouts, '超时率', limits.timeoutRate);
    checkRate(noAttack, '无首攻率', limits.noAttackRate);
    return alerts;
}

export function summarize(report, limits) {
    const overall = counters();
    const factions = report.factions.map((_, index) => counters({ index }));
    const openings = report.factions.map((f, index) =>
        f.openings.map((_, opening) => counters({ index, opening })));
    const maps = report.maps.map((_, index) => counters({ index }));

    for (const game of report.games) {
        record(overall, game, 0);
        record(maps[game.map], game, 0);
        record(factions[game.left], game, 0);
        record(factions[game.right], game, 1);
        record(openings[game.left][game.lo], game, 0);
        record(openings[game.right][game.ro], game, 1);
    }

    function finish({ ticks, ...stats }) {
        const score = stats.games ? (stats.wins + stats.draws / 2) / stats.games : 0;
        return { ...stats, score, seconds: ticks / report.hz };
    }
    const played = rows => rows.filter(row => row.games).map(finish);
    const summary = {
        overall: finish(overall), factions: played(factions),
        openings: played(openings.flat()), maps: played(maps)
    };
    return { ...summary, alerts: checkLimits(summary, report, limits) };
}
