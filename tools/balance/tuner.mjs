export const TUNER_DEFAULTS = Object.freeze({
    target: 0.5,
    tolerance: 0.05,
    minWinRate: 0.45,
    minPairs: 12,
    minScale: 0.75,
    maxScale: 1.35,
    maxStep: 0.05,
    response: 0.8,
    fullPairs: 30
});

const clamp = (value, low, high) => Math.max(low, Math.min(high, value));
const rounded = value => Math.round(value * 10000) / 10000;

export function initialScales(factions) {
    return Object.fromEntries(factions.map(f => [f.id, 1]));
}

export function restoreScales(factions, saved, options = {}) {
    const limits = { ...TUNER_DEFAULTS, ...options };
    const values = saved?.best?.scales ?? saved?.scales ?? saved;
    if (!values || typeof values !== 'object') throw new Error('续测文件缺少阵营倍率');
    return Object.fromEntries(factions.map(faction => {
        const value = values[faction.id];
        if (!Number.isFinite(value) || value < limits.minScale || value > limits.maxScale)
            throw new Error('续测倍率缺失或越界 ' + faction.id);
        return [faction.id, value];
    }));
}

export function factionScores(summary, factions) {
    return Object.fromEntries(factions.map((faction, index) => {
        const stats = summary.factions.find(row => row.index === index);
        const games = stats?.games ?? 0;
        return [faction.id, {
            index, games,
            wins: stats?.wins ?? 0,
            draws: stats?.draws ?? 0,
            score: stats?.score ?? 0.5,
            winRate: games ? (stats?.wins ?? 0) / games : 0.5
        }];
    }));
}

export function evaluate(scores, options = {}) {
    const limits = { ...TUNER_DEFAULTS, ...options };
    const rows = Object.values(scores);
    const deviations = rows.map(row => Math.abs(row.score - limits.target));
    const sufficient = rows.every(row => row.games >= 2 * limits.minPairs);
    const balanced = sufficient && rows.every(row =>
        Math.abs(row.score - limits.target) <= limits.tolerance + 1e-9 && row.winRate >= limits.minWinRate);
    return {
        balanced,
        sufficient,
        maxDeviation: Math.max(...deviations),
        meanDeviation: deviations.reduce((sum, value) => sum + value, 0) / Math.max(1, rows.length)
    };
}

export function nextScales(factions, scales, scores, options = {}) {
    const limits = { ...TUNER_DEFAULTS, ...options };
    const next = {};
    for (const faction of factions) {
        if (limits.active && !limits.active.includes(faction.id)) {
            next[faction.id] = scales[faction.id];
            continue;
        }
        const row = scores[faction.id];
        const reliability = Math.min(1, row.games / (2 * limits.fullPairs));
        const delta = clamp((limits.target - row.score) * limits.response * reliability,
            -limits.maxStep, limits.maxStep);
        next[faction.id] = rounded(clamp(scales[faction.id] * (1 + delta), limits.minScale, limits.maxScale));
    }
    return next;
}

export function applyScales(baseConfig, scales) {
    const config = structuredClone(baseConfig);
    for (const faction of config.factions) {
        const scale = scales[faction.id];
        if (!Number.isFinite(scale)) throw new Error('缺少阵营倍率 ' + faction.id);
        for (const kind of new Set(faction.recruits)) {
            const unit = config.units[kind];
            unit.hp = Math.max(1, Math.round(baseConfig.units[kind].hp * scale));
            unit.power = Math.max(0.01, Math.round(baseConfig.units[kind].power * scale * 100) / 100);
        }
    }
    return config;
}

export function formatConfig(baseText, candidate) {
    // Only edit the recruit array. A special unit can also have hp/power.
    const tokens = /"(?:\\.|[^"\\])*"|[{}\[\]]/g;
    let depth = 0, start = -1, end = -1;
    for (const match of baseText.matchAll(tokens)) {
        const token = match[0];
        if (depth === 1 && token === '"units"') start = match.index;
        if (token === '{' || token === '[') depth++;
        if (token === '}' || token === ']') depth--;
        if (start >= 0 && token === ']' && depth === 1) {
            end = match.index + 1;
            break;
        }
    }
    if (end < 0) throw new Error('缺少兵种列表');
    let recruits = baseText.slice(start, end);
    for (const field of ['hp', 'power']) {
        let index = 0;
        const pattern = new RegExp('"' + field + '":\\s*[0-9.]+', 'g');
        recruits = recruits.replace(pattern, () => {
            if (index >= candidate.units.length) throw new Error('候选兵种数量不一致');
            return '"' + field + '":' + candidate.units[index++][field];
        });
        if (index !== candidate.units.length) throw new Error('基础兵种数量不一致');
    }
    return baseText.slice(0, start) + recruits + baseText.slice(end);
}

export function scalesChanged(before, after) {
    return Object.fromEntries(Object.keys(after).filter(id => before[id] !== after[id]).map(id => [id, after[id]]));
}
