// 包装单次 Godot 测试进程：隔离日志到 .work/test-logs 并在超时后终止整棵进程树。
// 用法：node tools/run_test.mjs <engine> <timeout_sec> <godot_args...>
import { spawn, spawnSync } from 'node:child_process';
import { existsSync, mkdirSync, mkdtempSync, readdirSync, rmSync, statSync, writeFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import path from 'node:path';

const root = fileURLToPath(new URL('../', import.meta.url));
const [engine, timeoutArg, ...godotArgs] = process.argv.slice(2);
if (!engine || godotArgs.length === 0) {
    console.error('Usage: node tools/run_test.mjs <engine> <timeout_sec> <godot_args...>');
    process.exit(2);
}
const timeoutSec = Number(timeoutArg) > 0 ? Number(timeoutArg) : 120;

const logDir = path.join(root, '.work', 'test-logs');
mkdirSync(logDir, { recursive: true });
const gdignore = path.join(root, '.work', '.gdignore');
if (!existsSync(gdignore)) writeFileSync(gdignore, '');

const cutoff = Date.now() - 24 * 3600 * 1000;
const entries = [];
for (const name of readdirSync(logDir)) {
    if (!name.endsWith('.log')) continue;
    const full = path.join(logDir, name);
    try {
        const st = statSync(full);
        if (st.mtimeMs < cutoff) rmSync(full, { force: true });
        else entries.push({ full, mtime: st.mtimeMs });
    } catch { /* 其他并发测试持有的文件跳过 */ }
}
entries.sort((a, b) => a.mtime - b.mtime);
while (entries.length > 100) {
    const item = entries.shift();
    try { rmSync(item.full, { force: true }); } catch { break; }
}

const scriptIndex = godotArgs.indexOf('--script');
let label = scriptIndex >= 0 && godotArgs[scriptIndex + 1]
    ? path.basename(godotArgs[scriptIndex + 1], '.gd')
    : 'godot-run';
const extraIndex = godotArgs.indexOf('--');
if (extraIndex >= 0) label += '-' + godotArgs.slice(extraIndex + 1).join('-');
label = label.replace(/[^a-zA-Z0-9_.-]/g, '_').slice(0, 80);
const logPath = path.join(logDir, `${label}-${process.pid}-${Date.now().toString(36)}.log`);

// user:// 的基目录由操作系统决定，必须在引擎启动前指定。
const home = mkdtempSync(path.join(root, '.work', 'lzqj-test-'));
const env = { ...process.env, LZQJ_TEST_HOME: home, HOME: home, APPDATA: home, LOCALAPPDATA: home,
    XDG_DATA_HOME: home, XDG_CONFIG_HOME: home, XDG_CACHE_HOME: home };
const windows = process.platform === 'win32';

function killTree(child) {
    if (!child.pid || child.exitCode !== null) return;
    if (windows) {
        const result = spawnSync('taskkill', ['/PID', String(child.pid), '/T', '/F'],
            { stdio: 'ignore', windowsHide: true, timeout: 5000 });
        if (result.status === 0) return;
    } else {
        // detached 在 POSIX 创建独立进程组，负 PID 只选中该组。
        try { process.kill(-child.pid, 'SIGKILL'); return; } catch { /* 进程可能已退出 */ }
    }
    child.kill('SIGKILL');
}

function run(args) {
    return new Promise(resolve => {
        // -- 后面是测试脚本的参数，日志选项必须放在前面。
        const child = spawn(engine, ['--log-file', logPath.replace(/\\/g, '/'), ...args], {
            cwd: root, env, stdio: 'inherit', windowsHide: true, detached: !windows,
        });
        let forced = 0;
        function stop(code) {
            if (forced) return;
            forced = code;
            killTree(child);
        }
        const interrupt = () => stop(130);
        const terminate = () => stop(143);
        const timer = setTimeout(() => stop(124), timeoutSec * 1000);
        process.once('SIGINT', interrupt);
        process.once('SIGTERM', terminate);
        child.once('error', err => console.error(`无法启动 Godot: ${err.message}`));
        child.once('close', code => {
            clearTimeout(timer);
            process.off('SIGINT', interrupt);
            process.off('SIGTERM', terminate);
            if (forced === 124) console.error(`测试超过 ${timeoutSec} 秒: ${label}`);
            resolve(forced || (code ?? 1));
        });
    });
}

try {
    // 不支持上述目录变量时拒绝测试，避免回退到玩家的存档。
    const probe = await run(['--headless', '--quiet', '--path', '.', '--script', 'tools/retest_storage.gd']);
    let code = probe;
    if (probe === 0 && !existsSync(path.join(home, '.isolation'))) {
        console.error('未收到测试存档隔离确认，已停止复测。');
        code = 1;
    }
    if (code === 0) code = await run(godotArgs);
    if (code === 0) {
        rmSync(logPath, { force: true, maxRetries: 5 });
    } else {
        console.error(`测试退出码 ${code}: ${label}，日志保留在 ${logPath}`);
    }
    process.exitCode = code;
} finally {
    rmSync(home, { recursive: true, force: true, maxRetries: 5 });
}
