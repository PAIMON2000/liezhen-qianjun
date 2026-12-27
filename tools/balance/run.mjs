import { existsSync, mkdirSync, mkdtempSync, readFileSync, writeFileSync } from 'node:fs'
import { availableParallelism } from 'node:os'
import { join, resolve } from 'node:path'
import { parseArgs } from 'node:util'
import { fileURLToPath } from 'node:url'
import { snapshot, metadata, play } from './engine.mjs'
import { schedule } from './schedule.mjs'
import { summarize } from './stats.mjs'
import { combine } from './combine.mjs'
import { renderReport } from './report.mjs'

const root = fileURLToPath(new URL('../../', import.meta.url))
const help = `用法  node tools/balance/run.mjs [选项]
  --mode opening|skirmish|match|tactics  开局、战术单回合、招募整局或战术整局
  --factions gaul,rhine  只测所列阵营，可用 ID 或中文名
  --maps 0,10            限定地图编号，0 空地，1 模拟林堡，10 竞技林堡，默认全部轮换
  --seed 1221            排程和战斗的随机种子
  --samples 1            每组阵营的换边对数
  --days 1               每轮只测前几个比赛日，偶数个阵营每天各遇一个对手
  --pair 1               仅重跑完整排程中的指定组
  --jobs 6               并行 Godot 进程上限
  --merge 结果文件       可重复传入，合并同版本不同种子的完整循环
  --limits 路径          用自定义 JSON 替换 tools/balance/limits.json
  --strict               告警时返回退出码 2
  --help                 显示本说明`

function integer(value, name, min, max) {
    if (!/^\d+$/.test(value) || Number(value) < min || Number(value) > max)
        throw new Error(name + ' 需要 ' + min + ' 至 ' + max + ' 之间的整数')
    return Number(value)
}

function select(text, list, matches, label) {
    if (text === undefined) return list.map((_, i) => i)
    const values = text.split(',').map(part => list.findIndex((entry, i) => matches(entry, i, part.trim())))
    if (values.includes(-1) || new Set(values).size !== values.length)
        throw new Error(label + ' 未识别或重复 ' + text)
    return values
}

function loadLimits(file) {
    const limits = JSON.parse(readFileSync(file, 'utf8').replace(/^\uFEFF/, ''))
    if (!Number.isSafeInteger(limits.minPairs) || limits.minPairs < 1) throw new Error('minPairs 必须是正整数')
    if ('minFactionWinRate' in limits && (!Number.isFinite(limits.minFactionWinRate) ||
            limits.minFactionWinRate < 0 || limits.minFactionWinRate > 0.5))
        throw new Error('minFactionWinRate 需要 0 至 0.5 之间的数字')
    for (const key of ['factionDeviation', 'sideDeviation', 'timeoutRate', 'noAttackRate']) {
        const max = key.endsWith('Deviation') ? 0.5 : 1
        if (!Number.isFinite(limits[key]) || limits[key] < 0 || limits[key] > max)
            throw new Error(key + ' 需要 0 至 ' + max + ' 之间的数字')
    }
    return limits
}

function outputFolder(mode) {
    const work = resolve(root, '.work')
    mkdirSync(join(work, 'balance'), { recursive: true })
    if (!existsSync(join(work, '.gdignore'))) writeFileSync(join(work, '.gdignore'), '')
    const dir = mkdtempSync(join(work, 'balance', mode + '-'))
    console.log('测试目录 ' + dir)
    return dir
}

async function simulate(opts, limits) {
    const mode = opts.mode ?? 'opening'
    if (!['opening', 'skirmish', 'match', 'tactics'].includes(mode)) throw new Error('--mode 只支持 opening、skirmish、match 或 tactics')
    const seed = integer(opts.seed ?? '1221', '--seed', 0, 4294967295)
    const samples = integer(opts.samples ?? '1', '--samples', 1, 1000)
    const jobs = integer(opts.jobs ?? Math.min(6, Math.ceil(availableParallelism() / 2)), '--jobs', 1, 32)
    const engine = process.env.GODOT || 'godot'
    const dir = outputFolder(mode)
    const project = join(dir, 'project')
    const version = snapshot(root, project)
    const meta = await metadata(engine, project)
    meta.unitNames = JSON.parse(readFileSync(join(project, 'data/campaign.json'), 'utf8')).units.map(u => u.name)
    const entries = select(opts.factions, meta.factions, (f, i, s) => f.id === s || f.name === s, '阵营')
    const maps = select(opts.maps, meta.maps, (m, i, s) => String(i) === s || m === s, '地图')
    if (entries.length < 2) throw new Error('请至少选择两个不同阵营')
    const options = { seed, samples, entries, maps }
    if (opts.days !== undefined) {
        if (opts.pair !== undefined) throw new Error('--pair 和 --days 请只使用一个')
        options.days = integer(opts.days, '--days', 1, entries.length - 1 + entries.length % 2)
    }
    let plan = schedule(meta, options)
    if (opts.pair !== undefined) {
        options.pair = integer(opts.pair, '--pair', 1, plan.length / 2)
        plan = plan.filter(g => g.id === options.pair)
    }
    const report = { ...meta, version, mode, seed, samples, options, limits, created: new Date().toISOString() }
    writeFileSync(join(dir, 'plan.json'), JSON.stringify({ ...report, plan }))
    console.log([meta.engine, version, mode, plan.length / 2 + ' 对', plan.length + ' 局'].join(' · '))
    report.games = await play(engine, project, meta, mode, plan, jobs, (n, total) => {
        if (n === total || n % Math.max(1, Math.ceil(total / 20)) === 0) console.log(n + ' / ' + total)
    })
    return { dir, report }
}

function merge(opts, limits) {
    if (Object.keys(opts).some(k => !['merge', 'limits', 'strict'].includes(k)))
        throw new Error('--merge 只可搭配 --limits 和 --strict')
    const report = combine(opts.merge.map(file => JSON.parse(readFileSync(file, 'utf8'))))
    return { dir: outputFolder('merged'), report: { ...report, limits, created: new Date().toISOString() } }
}

async function main() {
    const str = { type: 'string' }, flag = { type: 'boolean' }
    const { values: opts } = parseArgs({ options: {
        mode: str, seed: str, samples: str, jobs: str, maps: str, factions: str,
        limits: str, pair: str, days: str, strict: flag, help: flag, merge: { ...str, multiple: true }
    } })
    if (opts.help) return console.log(help)
    const limits = loadLimits(opts.limits ?? join(import.meta.dirname, 'limits.json'))
    const { dir, report } = opts.merge ? merge(opts, limits) : await simulate(opts, limits)
    report.summary = summarize(report, limits)
    writeFileSync(join(dir, 'results.json'), JSON.stringify(report, null, 2))
    const page = renderReport(report)
    writeFileSync(join(dir, 'report.html'), page)
    if (!process.argv.slice(2).length) writeFileSync(join(dir, '..', 'latest.html'), page)
    const { overall, alerts } = report.summary
    console.log(overall.games + ' 局，' + overall.rounds + ' 回合，超时 ' + overall.timeouts + '，无首攻 ' + overall.noAttack)
    console.log('报告 ' + join(dir, 'report.html'))
    for (const message of alerts) console.log('提醒 ' + message)
    if (alerts.length && opts.strict) process.exitCode = 2
}

main().catch(error => {
    console.error(error.code === 'ENOENT' && error.syscall?.startsWith('spawn') ?
        '找不到 Godot，请使用平衡测试.cmd 或设置 GODOT 环境变量。' : error.message)
    process.exitCode = 1
})
