import { spawnSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';
import path from 'node:path';
import { performance } from 'node:perf_hooks';
import { ALL_JOBS, USAGE, jobsForChangedFiles, parseArguments } from './retest_plan.mjs';

const root = fileURLToPath(new URL('../', import.meta.url));
const [engine, ...args] = process.argv.slice(2);

function seconds(started) {
    return ((performance.now() - started) / 1000).toFixed(2);
}

function changedFiles() {
    const commands = [
        ['diff', '--name-only', '-z'],
        ['diff', '--cached', '--name-only', '-z'],
        ['ls-files', '--others', '--exclude-standard', '-z'],
    ];
    const files = new Set();
    for (const args of commands) {
        const result = spawnSync('git', ['-c', 'core.quotepath=false', ...args], {
            cwd: root,
            encoding: 'utf8',
            windowsHide: true,
        });
        if (result.error || result.status !== 0) {
            throw new Error(`无法读取 Git 改动：${result.error?.message || result.stderr.trim()}`);
        }
        for (const file of result.stdout.split('\0')) if (file) files.add(file);
    }
    return [...files];
}

function runJob(job) {
    const godotArgs = ['--path', '.'];
    if (!job.graphical) godotArgs.push('--headless');
    if (job.resolution) godotArgs.push('--resolution', job.resolution);
    godotArgs.push('--script', job.script);
    if (job.args.length) godotArgs.push('--', ...job.args);
    const timeout = String(job.timeout);
    const started = performance.now();
    console.log(`\n[RUN] ${job.label}`);
    const result = spawnSync(process.execPath, [path.join(root, 'tools/run_test.mjs'), engine, timeout, ...godotArgs], {
        cwd: root,
        stdio: 'inherit',
        windowsHide: false,
    });
    const status = result.error ? 1 : (result.status ?? 1);
    console.log(`[${status === 0 ? 'PASS' : 'FAIL'}] ${job.label}  ${seconds(started)}s`);
    if (result.error) console.error(result.error.message);
    return status;
}

function main() {
    if (!engine) {
        console.error(USAGE);
        return 2;
    }
    let plan;
    try {
        plan = parseArguments(args);
    } catch (error) {
        console.error(error.message);
        return 2;
    }
    if (plan.mode === 'help') {
        console.log(USAGE);
        return 0;
    }
    if (plan.mode === 'list') {
        for (const name of new Set(ALL_JOBS.map((job) => job.name))) console.log(name);
        return 0;
    }
    let jobs = plan.jobs;
    if (plan.mode === 'changed') {
        let selection;
        try {
            selection = jobsForChangedFiles(changedFiles(), plan.includeGraphical);
        } catch (error) {
            console.error(error.message);
            return 1;
        }
        jobs = selection.jobs;
        if (selection.unmapped.length) {
            console.log(`未映射文件，请用 --only 补充测试：${selection.unmapped.join(', ')}`);
        }
        if (selection.skippedGraphical.length) {
            console.log(`图形测试默认跳过：${selection.skippedGraphical.join(', ')}；需要时运行 --changed --ui`);
        }
    }
    if (!jobs.length) {
        console.log('没有需要运行的已映射 Godot 测试。');
        return 0;
    }
    const started = performance.now();
    console.log(`准备运行 ${jobs.length} 项：${jobs.map((job) => job.label).join('、')}`);
    for (const [index, job] of jobs.entries()) {
        console.log(`进度 ${index + 1}/${jobs.length}`);
        const status = runJob(job);
        if (status !== 0) {
            console.error(`复测失败，共 ${seconds(started)}s；后续 ${jobs.length - index - 1} 项未运行。`);
            return status;
        }
    }
    console.log(`\n复测通过：${jobs.length} 项，共 ${seconds(started)}s。`);
    return 0;
}

process.exitCode = main();
