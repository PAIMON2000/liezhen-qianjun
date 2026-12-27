import { isDeepStrictEqual } from 'node:util'
import { schedule } from './schedule.mjs'
import { validateGame, validateMirror } from './engine.mjs'

// Pool independent, complete round robins. Check the games against the original
// schedule rather than trusting totals, so partial and repeated trials cannot pass.
export function combine(runs) {
    if (runs.length < 2) throw new Error('至少需要两份不同种子的测试结果')
    const first = runs[0]
    const seeds = new Set()
    const games = []
    const sources = []
    for (const run of runs) {
        if (run.sources || !run.options || run.options.days || run.options.pair)
            throw new Error('请提供原始全循环结果，不能合并短赛程或汇总结果')
        for (const field of ['version', 'engine', 'mode', 'factions', 'maps', 'hz', 'limit', 'stalemateTicks', 'maxRounds', 'unitNames']) {
            if (!isDeepStrictEqual(first[field], run[field])) throw new Error('无法合并，两次测试的 ' + field + ' 不一致')
        }
        for (const field of ['entries', 'maps']) {
            if (!isDeepStrictEqual(first.options[field], run.options[field]))
                throw new Error('请使用相同的阵营和地图列表')
        }
        if (seeds.has(run.seed) || run.seed !== run.options.seed) throw new Error('排程种子重复或不一致')
        seeds.add(run.seed)
        const plan = schedule(run, run.options)
        if (!plan.length || plan.length !== run.games.length) throw new Error('原始测试不完整')
        sources.push({ seed: run.seed, samples: run.options.samples, created: run.created })
        for (const [i, spec] of plan.entries()) {
            const g = run.games[i]
            validateGame(spec, g, run, run.mode)
            if (i % 2) validateMirror(run.games[i - 1], g)
            games.push({ ...g, runSeed: run.seed, originalId: g.id, id: 1 + Math.floor(games.length / 2) })
        }
    }
    const { engine, version, mode, factions, maps, hz, limit, stalemateTicks, maxRounds, unitNames } = first
    return {
        engine, version, mode, factions, maps, hz, limit, stalemateTicks, maxRounds, unitNames, sources, games,
        seed: [...seeds], samples: sources.reduce((sum, s) => sum + s.samples, 0),
        options: { entries: first.options.entries, maps: first.options.maps }
    }
}
