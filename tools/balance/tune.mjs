import { mkdirSync, mkdtempSync, readFileSync, writeFileSync } from 'node:fs';
import { availableParallelism } from 'node:os';
import { join } from 'node:path';
import { parseArgs } from 'node:util';
import { fileURLToPath } from 'node:url';
import { createHash } from 'node:crypto';
import { snapshot, metadata, play } from './engine.mjs';
import { schedule } from './schedule.mjs';
import { summarize } from './stats.mjs';
import { renderReport } from './report.mjs';
import { combine } from './combine.mjs';
import { TUNER_DEFAULTS, initialScales, restoreScales, factionScores, evaluate, nextScales, applyScales, formatConfig } from './tuner.mjs';

const root = fileURLToPath(new URL('../../', import.meta.url));
const help = `用法  node tools/balance/tune.mjs [选项]
  --iterations 5       最多调整轮数，每轮均使用全部十六阵营换边对战
  --mode skirmish      战术单回合（默认）；tactics 为完整经济战术整局
  --maps 0,10          地图编号或中文名，默认空地与林堡·竞技
  --samples 3          每组阵营的换边对数，默认覆盖更多开局组合
  --seeds 2            每个候选的独立排程数，复测也使用相同数量
  --validation-samples 9  最终复测开局组合数；--iterations 0 可只复测 --resume
  --days 15            仅用于快速试验的比赛日数，默认完整循环
  --seed 1221          调参种子，独立复测会自动换种子
  --resume tuning.json 从上次 best.scales 继续，建议同时更换 --seed
  --active jade,holy_see  只调整指定阵营 ID，默认自动选择两端各两个
  --jobs 6             并行 Godot 进程数
  --apply              仅当独立复测全部达标后写回 data/campaign.json
  --strict             独立复测未全部达到 45%–55% 时返回 2
  --help               显示本说明`;

function integer(value, name, min, max) {
    if (!/^\d+$/.test(value) || Number(value) < min || Number(value) > max)
        throw new Error(name + ' 需要 ' + min + ' 至 ' + max + ' 之间的整数');
    return Number(value);
}

function selectedMaps(text, maps) {
    if (!text) return maps.map((_, index) => index);
    const values = text.split(',').map(part => maps.findIndex((name, index) => String(index) === part.trim() || name === part.trim()));
    if (values.includes(-1) || new Set(values).size !== values.length) throw new Error('地图未识别或重复 ' + text);
    return values;
}

function configHash(config) {
    return createHash('sha256').update(JSON.stringify(config)).digest('hex').slice(0, 16);
}

async function main() {
    const str = { type: 'string' }, flag = { type: 'boolean' };
    const { values: opts } = parseArgs({ options: {
        iterations: str, mode: str, maps: str, samples: str, seeds: str, 'validation-samples': str, days: str, seed: str, resume: str, active: str, jobs: str,
        apply: flag, strict: flag, help: flag
    } });
    if (opts.help) return console.log(help);
    const mode = opts.mode ?? 'skirmish';
    if (!['skirmish', 'tactics'].includes(mode)) throw new Error('--mode 只支持 skirmish 或 tactics');
    const iterations = integer(opts.iterations ?? '5', '--iterations', 0, 20);
    const seed = integer(opts.seed ?? '1221', '--seed', 0, 4294967295);
    const samples = integer(opts.samples ?? '3', '--samples', 1, 9);
    const seeds = integer(opts.seeds ?? '2', '--seeds', 1, 9);
    const validationSamples = integer(opts['validation-samples'] ?? '9', '--validation-samples', 1, 9);
    if (iterations === 0 && !opts.resume) throw new Error('--iterations 0 需要搭配 --resume');
    const jobs = integer(opts.jobs ?? Math.min(6, Math.ceil(availableParallelism() / 2)), '--jobs', 1, 32);
    const days = opts.days === undefined ? undefined : integer(opts.days, '--days', 1, 15);
    const engine = process.env.GODOT || 'godot';
    const limits = JSON.parse(readFileSync(join(import.meta.dirname, 'limits.json'), 'utf8'));
    const tunerLimits = { ...TUNER_DEFAULTS, minPairs: limits.minPairs, minWinRate: limits.minFactionWinRate,
        tolerance: limits.factionDeviation };
    const baseText = readFileSync(join(root, 'data/campaign.json'), 'utf8');
    const baseConfig = JSON.parse(baseText);
    const forcedActive = opts.active ? opts.active.split(',').map(id => id.trim()) : null;
    if (forcedActive && forcedActive.some(id => !baseConfig.factions.some(faction => faction.id === id)))
        throw new Error('未知阵营 ID ' + opts.active);
    mkdirSync(join(root, '.work/balance'), { recursive: true });
    const dir = mkdtempSync(join(root, '.work/balance/tune-'));
    console.log('调参目录 ' + dir);
    let scales = initialScales(baseConfig.factions);
    if (opts.resume) {
        scales = restoreScales(baseConfig.factions, JSON.parse(readFileSync(opts.resume, 'utf8')), tunerLimits);
        console.log('从 ' + opts.resume + ' 继续调参');
    }
    let best = null;
    if (iterations === 0)
        best = { config: applyScales(baseConfig, scales), scales: { ...scales }, quality: null };
    const history = [];
    const gameCache = new Map();

    async function evaluateCandidate(candidateScales, evaluationSeed, label) {
        const folder = join(dir, label);
        const project = join(folder, 'project');
        mkdirSync(folder, { recursive: true });
        const sourceVersion = snapshot(root, project);
        const config = applyScales(baseConfig, candidateScales);
        writeFileSync(join(project, 'data/campaign.json'), JSON.stringify(config, null, 2) + '\n');
        const meta = await metadata(engine, project);
        meta.unitNames = config.units.map(unit => unit.name);
        const maps = selectedMaps(opts.maps ?? '0,10', meta.maps);
        const runs = [];
        const runSamples = label === 'validation' ? validationSamples : samples;
        for (let replicate = 0; replicate < seeds; replicate++) {
            const runSeed = (evaluationSeed + replicate * 7919) >>> 0;
            const options = { seed: runSeed, samples: runSamples, entries: meta.factions.map((_, index) => index), maps };
            if (days !== undefined) options.days = Math.min(days, meta.factions.length - 1);
            const plan = schedule(meta, options);
            const report = { ...meta, version: sourceVersion + '-' + configHash(config), mode,
                seed: runSeed, samples: runSamples, options, limits, created: new Date().toISOString() };
            const runLabel = label + '/' + (replicate + 1);
            const keys = plan.map(spec => JSON.stringify([spec.left, spec.right, spec.lo, spec.ro, spec.map, spec.seed,
                candidateScales[baseConfig.factions[spec.left].id], candidateScales[baseConfig.factions[spec.right].id]]));
            const pending = [];
            const pendingKeys = [];
            for (let i = 0; i < plan.length; i += 2) {
                if (gameCache.has(keys[i]) && gameCache.has(keys[i + 1])) continue;
                pending.push(plan[i], plan[i + 1]);
                pendingKeys.push(keys[i], keys[i + 1]);
            }
            console.log([runLabel, configHash(config), plan.length / 2 + ' 对', plan.length + ' 局',
                '复用 ' + (plan.length - pending.length)].join(' · '));
            if (pending.length) {
                const played = await play(engine, project, meta, mode, pending, jobs, (n, total) => {
                    if (n === total || n % Math.max(1, Math.ceil(total / 10)) === 0)
                        console.log(runLabel + ' ' + n + ' / ' + total);
                });
                for (let i = 0; i < played.length; i++) gameCache.set(pendingKeys[i], played[i]);
            }
            report.games = keys.map(key => gameCache.get(key));
            report.summary = summarize(report, limits);
            const runFolder = join(folder, 'seed-' + runSeed);
            mkdirSync(runFolder, { recursive: true });
            writeFileSync(join(runFolder, 'results.json'), JSON.stringify(report, null, 2));
            runs.push(report);
        }
        let report;
        if (runs.length === 1) {
            report = runs[0];
        } else if (days === undefined) {
            report = combine(runs);
            report.limits = limits;
            report.summary = summarize(report, limits);
        } else {
            const games = [];
            for (const run of runs) {
                for (const game of run.games) games.push({ ...game, runSeed: run.seed,
                    originalId: game.id, id: 1 + Math.floor(games.length / 2) });
            }
            report = { ...runs[0], seed: runs.map(run => run.seed), games };
            report.summary = summarize(report, limits);
        }
        writeFileSync(join(folder, 'results.json'), JSON.stringify(report, null, 2));
        writeFileSync(join(folder, 'report.html'), renderReport(report));
        return { config, scales: { ...candidateScales }, report,
            scores: factionScores(report.summary, baseConfig.factions) };
    }

    for (let iteration = 1; iteration <= iterations; iteration++) {
        const current = await evaluateCandidate(scales, seed, 'iteration-' + String(iteration).padStart(2, '0'));
        const quality = evaluate(current.scores, tunerLimits);
        history.push({ iteration, scales: current.scales, quality, scores: current.scores,
            results: 'iteration-' + String(iteration).padStart(2, '0') + '/results.json' });
        if (!best || quality.maxDeviation + quality.meanDeviation < best.quality.maxDeviation + best.quality.meanDeviation)
            best = { ...current, quality };
        const ranked = Object.values(current.scores).sort((a, b) => a.score - b.score);
        console.log('第 ' + iteration + ' 轮：最低 ' + current.report.factions[ranked[0].index].name + ' ' +
            (ranked[0].score * 100).toFixed(1) + '%，最高 ' + current.report.factions[ranked.at(-1).index].name + ' ' +
            (ranked.at(-1).score * 100).toFixed(1) + '%');
        if (quality.balanced) {
            console.log('全部阵营已达到胜率与得分率阈值');
            break;
        }
        if (iteration < iterations) {
            const active = forcedActive ?? [...ranked.slice(0, 2), ...ranked.slice(-2)].map(row => baseConfig.factions[row.index].id);
            const roundLimits = { ...tunerLimits, maxStep: opts.resume || iteration > 3 ? 0.025 : 0.05, active };
            scales = nextScales(baseConfig.factions, scales, current.scores, roundLimits);
            console.log('定向调整 ' + active.join('、'));
        }
    }

    const validationSeed = (seed + seeds * 7919) >>> 0;
    const validation = await evaluateCandidate(best.scales, validationSeed, 'validation');
    const validationQuality = evaluate(validation.scores, tunerLimits);
    writeFileSync(join(dir, 'best-campaign.json'), JSON.stringify(best.config, null, 2) + '\n');
    const result = { mode, seed, seeds, validationSamples, resume: opts.resume ?? null, validationSeed, iterations: history.length, history,
        best: { scales: best.scales, quality: best.quality, scores: best.scores },
        validation: { quality: validationQuality, scores: validation.scores, results: 'validation/results.json' } };
    writeFileSync(join(dir, 'tuning.json'), JSON.stringify(result, null, 2));
    writeFileSync(join(dir, 'report.html'), readFileSync(join(dir, 'validation/report.html')));
    if (!process.argv.slice(2).length) writeFileSync(join(dir, '../latest-tune.html'), readFileSync(join(dir, 'report.html')));
    console.log('最佳候选 ' + join(dir, 'best-campaign.json'));
    console.log('调参报告 ' + join(dir, 'report.html'));
    console.log('独立复测 ' + Object.values(validation.scores).map(row =>
        validation.report.factions[row.index].name + ' ' + (row.score * 100).toFixed(1) + '%').join('，'));
    if (opts.apply && validationQuality.balanced) {
        writeFileSync(join(root, 'data/campaign.json'), formatConfig(baseText, best.config));
        console.log('已写回 data/campaign.json');
    } else if (opts.apply) {
        console.log('独立复测尚未全部达标，未写回当前配置');
    }
    if ((opts.strict || opts.apply) && !validationQuality.balanced) process.exitCode = 2;
}

main().catch(error => {
    console.error(error.code === 'ENOENT' && error.syscall?.startsWith('spawn') ?
        '找不到 Godot，请使用自动平衡.cmd 或设置 GODOT 环境变量。' : error.stack);
    process.exitCode = 1;
});
