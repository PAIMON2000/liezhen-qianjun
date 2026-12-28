// 只读检查。可从任意目录运行 node <工程目录>/tools/check_project.mjs。
import { createHash } from 'node:crypto';
import { spawnSync } from 'node:child_process';
import { existsSync, readdirSync, readFileSync, statSync } from 'node:fs';
import { dirname, extname, join, posix } from 'node:path';
import { fileURLToPath } from 'node:url';
import filter from './text_filter.cjs';
const { blockedTerm } = filter;

const root = fileURLToPath(new URL('../', import.meta.url));
const skip = new Set(['exports', 'node_modules', 'vendor', '__pycache__']);
const godot = new Set(['.gd', '.gdshader', '.godot', '.tscn', '.tres']);
const report = 'data/results.json';
const counts = { json: 0, links: 0, resources: 0, hashes: 0, copy: 0 };
let failures = 0;

function error(location, message) {
    console.error(`${location}  ${message}`);
    failures++;
}

function checkCopy(file, text) {
    counts.copy++;
    for (const [index, line] of text.split(/\r?\n/).entries()) {
        if (file.endsWith('.gd') && line.trimStart().startsWith('#')) continue;
        const match = blockedTerm(line);
        if (match) error(`${file}:${index + 1}`, `请核查此处文案`);
    }
}

function checkMarkdown(file, lines) {
    let fence = '';
    for (const [index, line] of lines.entries()) {
        const marker = line.match(/^\s*(`{3,}|~{3,})/)?.[1];
        if (marker && !fence) {
            fence = marker;
            continue;
        }
        if (fence) {
            if (marker?.startsWith(fence)) fence = '';
            continue;
        }
        const prose = line.replace(/`[^`]*`/g, '');
        // 普通链接和图片，支持尖括号路径、标题和一层括号。
        for (const match of prose.matchAll(/\]\(\s*(?:<([^>]+)>|((?:[^()\s]|\([^()]*\))+))(?:\s+["'][^"']*["'])?\s*\)/g)) {
            const target = (match[1] ?? match[2]).split(/[?#]/)[0];
            if (!target || /^(?:[a-z][\w+.-]*:|\/\/)/i.test(target)) continue;
            const location = `${file}:${index + 1}`;
            const base = target.startsWith('/') ? root : join(root, dirname(file));
            counts.links++;
            try {
                if (!existsSync(join(base, decodeURIComponent(target)))) error(location, `链接不存在 ${target}`);
            } catch {
                error(location, `链接编码无效 ${target}`);
            }
        }
    }
}

function checkResources(file, lines) {
    for (const [index, line] of lines.entries()) {
        // 仅检查固定输入，跳过注释、拼接路径、格式字符串、截图和写入目标。
        for (const match of line.matchAll(/(["'])res:\/\/([^"'%{}]+)\1(?!\s*[+%])/g)) {
            const before = line.slice(0, match.index);
            const after = line.slice(match.index + match[0].length);
            const target = match[2];
            if (before.includes('#') || /^\s*;/.test(before) || target.endsWith('/')) continue;
            if (/^(?:\.work|exports)(?:\/|$)/.test(target) || /\b(?:save_\w+|ResourceSaver\.save)\s*\(/.test(before)) continue;
            if (/^\s*,\s*FileAccess\.WRITE/.test(after)) continue;
            counts.resources++;
            if (!statSync(join(root, target), { throwIfNoEntry: false })?.isFile()) {
                error(`${file}:${index + 1}`, `资源不存在 res://${target}`);
            }
        }
    }
}

function checkHashes(results) {
    // 与 tests/measure.gd 和 tests/check.gd 一致，直接计算文件原始字节。
    const inputs = { hash: 'data/rules.json', sim: 'src/battle.gd', geometry: 'src/rules.gd' };
    for (const [key, file] of Object.entries(inputs)) {
        const path = join(root, file);
        if (!existsSync(path)) {
            error(report, `缺少校验源文件 ${file}`);
            continue;
        }
        counts.hashes++;
        const hash = createHash('sha256').update(readFileSync(path)).digest('hex');
        if (results?.[key] !== hash) error(report, `${key} 与 ${file} 不一致，请用 tests/measure.gd 重新测量`);
    }
}

function scan(folder) {
    for (const entry of readdirSync(join(root, folder), { withFileTypes: true })) {
        const file = posix.join(folder, entry.name);
        if (entry.isDirectory() && (!entry.name.startsWith('.') || file === '.agents') && !skip.has(entry.name)) scan(file);
        const ext = extname(file).toLowerCase();
        const checkText = file === 'README.md' || (file.startsWith('.agents/skills/') && ext === '.md')
            || (file.startsWith('data/') && ext === '.json')
            || (godot.has(ext) && !/^(tests|tools)\//.test(file))
            || (['.html', '.js'].includes(ext) && /^(art_preview|tools\/web)\//.test(file));
        if (!entry.isFile() || !(checkText || godot.has(ext) || ext === '.md' || ext === '.json')) continue;
        try {
            const text = readFileSync(join(root, file), 'utf8');
            if (checkText) checkCopy(file, text);
            if (ext === '.json') {
                const data = JSON.parse(text);
                counts.json++;
                if (file === report) checkHashes(data);
            } else if (ext === '.md') {
                checkMarkdown(file, text.split(/\r?\n/));
            } else if (godot.has(ext)) {
                checkResources(file, text.split(/\r?\n/));
            }
        } catch (err) {
            error(file, err.message);
        }
    }
}

scan('.');
if (!existsSync(join(root, report))) error(report, '缺少重播战报基线');
const dataValidation = spawnSync('python', ['tools/validate_data.py'], { cwd: root, encoding: 'utf8' });
if (dataValidation.stdout) process.stdout.write(dataValidation.stdout);
if (dataValidation.stderr) process.stderr.write(dataValidation.stderr);
if (dataValidation.error || dataValidation.status !== 0) error('tools/validate_data.py', dataValidation.error?.message || '数据校验失败');
console.log(`项目检查  JSON ${counts.json}，本地链接 ${counts.links}，资源引用 ${counts.resources}，战报校验 ${counts.hashes}，文案文件 ${counts.copy}，错误 ${failures}`);
if (failures) process.exitCode = 1;
