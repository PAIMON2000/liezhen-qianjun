import { spawn } from 'node:child_process'
import { createHash } from 'node:crypto'
import { copyFileSync, mkdirSync, readFileSync, writeFileSync } from 'node:fs'
import { dirname, join } from 'node:path'
import { createInterface } from 'node:readline'

// Workers must all run the same rules, even if a designer edits the project mid-run.
export function snapshot(root, dir) {
    const hash = createHash('sha256')
    for (const sub of ['src', 'tests', 'data']) mkdirSync(join(dir, sub), { recursive: true })
    const files = new Set(['project.godot', 'data/campaign.json', 'tests/balance_worker.gd'])
    for (const file of files) {
        const data = readFileSync(join(root, file), 'utf8').replaceAll('\r\n', '\n')
        // Import the same transitive script dependencies as the headless worker.
        if (file.endsWith('.gd')) {
            for (const match of data.matchAll(/(?:preload\(\s*|extends\s+)["']res:\/\/(src\/[\w-]+\.gd)["']/g))
                files.add(match[1])
        }
        writeFileSync(join(dir, file), data)
        if (file === 'project.godot') {
            const splash = data.match(/^boot_splash\/image="res:\/\/([^"]+)"$/m)
            if (splash) {
                const target = join(dir, splash[1])
                mkdirSync(dirname(target), { recursive: true })
                copyFileSync(join(root, splash[1]), target)
            }
        }
        hash.update(file).update('\0').update(data).update('\0')
    }
    return hash.digest('hex').slice(0, 16)
}

function run(engine, dir, name, input, onRecord) {
    const args = ['--headless', '--quit-after', '1', '--path', dir, '--log-file', join(dir, name + '.log'),
        '--script', 'res://tests/balance_worker.gd', '--', input]
    return new Promise((resolve, reject) => {
        const child = spawn(engine, args, { windowsHide: true, stdio: ['ignore', 'pipe', 'pipe'] })
        let errors = '', failure
        child.once('error', reject)
        child.stderr.setEncoding('utf8').on('data', data => { errors += data })
        const lines = createInterface({ input: child.stdout })
        lines.on('line', line => {
            if (line.includes('ERROR:')) errors += line + '\n'
            if (failure || !line.startsWith('BALANCE ')) return
            try { onRecord(JSON.parse(line.slice(8))) }
            catch (e) { failure = e }
        })
        child.once('close', code => {
            if (failure) reject(failure)
            else if (code !== 0 || /ERROR:/.test(errors))
                reject(new Error(name + ' Godot 运行失败 (' + code + ') ' + errors.slice(-1500)))
            else resolve()
        })
    })
}

export async function metadata(engine, dir) {
    let result
    await run(engine, dir, 'meta', 'meta', value => { result = value })
    if (!result?.factions?.length || !result.maps?.length) throw new Error('读取竞技配置失败，请检查 Godot 日志')
    return result
}

export function validateGame(spec, game, meta, mode) {
    const validWinner = w => [-1, 0, 1].includes(w)
    if (!game || Object.keys(spec).some(k => game[k] !== spec[k]) ||
            !validWinner(game.winner) || !Array.isArray(game.rounds) || !game.rounds.length ||
            game.rounds.length > meta.maxRounds ||
            (['opening', 'skirmish'].includes(mode) && (game.rounds.length !== 1 || game.winner !== game.rounds[0].winner)) ||
            (['skirmish', 'tactics'].includes(mode) && game.rounds.some(r => !Array.isArray(r.orders) || r.orders.length !== 2 ||
                r.orders.some(n => !Number.isInteger(n) || n < 0)))) {
        throw new Error('赛果与排程不符 ' + JSON.stringify(spec))
    }
    for (const r of game.rounds) {
        if (!Number.isInteger(r.tick) || r.tick < 1 || r.tick > meta.limit ||
                !validWinner(r.winner) || typeof r.timeout !== 'boolean' ||
                typeof r.noAttack !== 'boolean' || !Number.isInteger(r.battleSeed) ||
                !Array.isArray(r.units) || r.units.length !== 2 || !r.units.every(army =>
                    Array.isArray(army) && army.length && army.every(k => Number.isInteger(k) && k >= 0 &&
                        (!meta.unitNames || k < meta.unitNames.length))) ||
                ![r.gold, r.life, r.alive, r.tiers].every(a => Array.isArray(a) && a.length === 2 &&
                    a.every(n => Number.isInteger(n) && n >= 0))) {
            throw new Error('回合记录异常 #' + spec.id)
        }
        // Routed survivors stay in alive, so a mutual rout can end a non-timeout round early.
        const validTimeout = meta.stalemateTicks === undefined
            ? r.timeout === (r.tick === meta.limit)
            : (!r.timeout || (r.tick >= meta.stalemateTicks && r.tick % meta.hz === 0))
        if (!validTimeout) {
            throw new Error('回合记录异常 #' + spec.id)
        }
    }
    if (['match', 'tactics'].includes(mode) && game.rounds.length < meta.maxRounds && !game.rounds.at(-1).life.includes(0))
        throw new Error('对局提前中断 #' + spec.id)
}

export function validateMirror(first, second) {
    for (const [i, round] of second.rounds.entries()) {
        const opposite = first.rounds[i]
        if (opposite && opposite.battleSeed !== round.battleSeed)
            throw new Error('换边种子不一致 #' + second.id)
    }
    // Later AI purchases can diverge as a result of different remaining life.
    const before = first.rounds[0], after = second.rounds[0]
    for (const side of [0, 1]) {
        if (before.gold[side] !== after.gold[1 - side] || before.tiers[side] !== after.tiers[1 - side] ||
                before.units[side].join() !== after.units[1 - side].join())
            throw new Error('换边首回合阵容或经济不一致 #' + second.id)
    }
}

// Neither test strategy sells troops. The whole starting budget and all income
// must still be present as companies, upgrades or unspent gold in every round.
export function validatePurchases(game, config) {
    for (const side of [0, 1]) {
        const faction = config.factions[side ? game.right : game.left]
        const opening = faction.openings[side ? game.ro : game.lo].units
        if (opening.some(([kind], i) => game.rounds[0].units[side][i] !== kind))
            throw new Error('初始军团与排程不一致 #' + game.id)
        const presetCounts = new Map()
        for (const [kind] of opening) presetCounts.set(kind, (presetCounts.get(kind) || 0) + 1)
        let budget = config.initial_gold
        for (const [index, round] of game.rounds.entries()) {
            if (index > 0) budget += config.round_income[index - 1]
            const tier = round.tiers[side]
            const army = round.units[side]
            // Presets may showcase one higher-tier unit without raising mobilization.
            const remaining = new Map(presetCounts)
            const locked = army.some(k => {
                if (!faction.recruits.includes(k)) return true
                if (config.units[k].tier <= tier) return false
                const left = (remaining.get(k) || 0) - 1
                remaining.set(k, left)
                return left < 0
            })
            if (tier < 1 || tier > config.upgrade_costs.length + 1 || locked)
                throw new Error('存在未解锁兵种或异常等级 #' + game.id)
            const upgrades = config.upgrade_costs.slice(0, tier - 1).reduce((sum, cost) => sum + cost, 0)
            const spent = army.reduce((sum, k) => sum + config.units[k].cost, upgrades)
            if (spent + round.gold[side] !== budget)
                throw new Error('金币收支不符 #' + game.id + ' 第 ' + (index + 1) + ' 回合')
        }
    }
}

export async function play(engine, dir, meta, mode, plan, jobs, progress) {
    const config = JSON.parse(readFileSync(join(dir, 'data/campaign.json'), 'utf8'))
    const games = []
    let cursor = 0, count = 0, failed
    // Keep mirrored games together. Smaller batches near the end reduce idle time.
    async function worker() {
        while (!failed && cursor < plan.length) {
            const start = cursor
            const size = mode === 'match' ? 1 : Math.min(5, Math.ceil((plan.length - start) / (jobs * 4)))
            const batch = plan.slice(start, start + 2 * size)
            cursor += batch.length
            const name = 'batch-' + batch[0].id
            const file = join(dir, name + '.json')
            writeFileSync(file, JSON.stringify({ mode, games: batch }))
            let received = 0
            await run(engine, dir, name, file, game => {
                validateGame(batch[received], game, meta, mode)
                validatePurchases(game, config)
                const index = start + received++
                games[index] = game
                if (index % 2) validateMirror(games[index - 1], game)
                progress(++count, plan.length)
            })
            if (received !== batch.length) throw new Error(name + ' 赛果不完整')
        }
    }
    await Promise.all(Array.from({ length: jobs }, () => worker().catch(e => { failed ??= e })))
    if (failed) throw failed
    return games
}
