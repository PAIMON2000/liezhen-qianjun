import {test, expect} from '@playwright/test';
import {writeFileSync} from 'node:fs';

async function boot(browser, baseURL) {
    const context = await browser.newContext();
    await context.addInitScript(() => {
        const NativeWebSocket = window.WebSocket;
        window.__sockets = [];
        window.WebSocket = class extends NativeWebSocket {
            constructor(...args) {
                super(...args);
                window.__sockets.push(this);
            }
        };
    });
    const page = await context.newPage();
    const errors = [];
    const packs = [];
    page.on('pageerror', error => errors.push(String(error)));
    page.on('console', message => {
        if (message.type() !== 'error') return;
        console.log(`[${test.info().project.name} console] ${message.text()}`);
        if (message.text().includes('无法加载阵营动作资源')) errors.push(message.text());
    });
    page.on('response', response => {
        if (response.url().endsWith('.pck')) {
            console.log(`[${test.info().project.name} pack] ${response.status()} ${response.url()}`);
            if (response.url().endsWith('/faction-01.pck') && response.status() === 200) packs.push(response);
        }
    });
    await page.goto(baseURL);
    await expect(page.locator('#status')).toBeHidden({timeout: 120_000});
    const privacy = page.locator('#privacy');
    if (await privacy.isVisible()) await privacy.locator('button').click();
    await page.locator('#canvas').click({position: {x: 421, y: 308}});
    await page.waitForTimeout(300);
    await page.locator('#canvas').click({position: {x: 421, y: 308}});
    await page.waitForTimeout(500);
    await page.evaluate(() => {
        const poll = window.LzqjLink.poll;
        window.__events = [];
        window.LzqjLink.poll = () => {
            const event = poll();
            if (event) window.__events.push(event);
            return event;
        };
    });
    await page.locator('#canvas').click({position: {x: 178, y: 22}});
    await page.waitForTimeout(300);
    await page.locator('#canvas').click({position: {x: 299, y: 166}});
    await page.waitForTimeout(300);
    await page.locator('#canvas').click({position: {x: 299, y: 122}});
    await page.waitForTimeout(300);
    return {context, page, errors, packs};
}

async function events(page, type) {
    return page.evaluate(kind => window.__events.map(JSON.parse).filter(event => event.type === kind), type);
}

test('two browser contexts create, join, start and resume a LAN room', async ({browser, baseURL}, testInfo) => {
    test.setTimeout(600_000);
    const startedAt = Date.now();
    const host = await boot(browser, baseURL);
    const guest = await boot(browser, baseURL);
    try {
        await host.page.locator('#canvas').click({position: {x: 242, y: 259}});
        // The third flag is 铜砧佣兵 (faction 01). The second is the built-in default.
        await host.page.waitForTimeout(300);
        await host.page.locator('#canvas').click({position: {x: 316, y: 138}});
        await expect.poll(() => host.packs.length, {timeout: 45_000}).toBeGreaterThan(0);
        await host.page.locator('#canvas').click({position: {x: 206, y: 332}});
        await expect(host.page.locator('#create')).toBeVisible();
        await host.page.locator('#room-name').fill('E2E 会战');
        await host.page.locator('#alias').fill('房主');
        await host.page.locator('#arena').click();
        await host.page.locator('#short-match').click();
        await host.page.locator('#create button[type="submit"]').click();
        await expect(host.page.locator('#waiting')).toBeVisible();

        await guest.page.locator('#canvas').click({position: {x: 422, y: 332}});
        await expect(guest.page.locator('#hall')).toBeVisible();
        await guest.page.locator('#list .row button.main').click();
        await expect(host.page.locator('#ready-room')).toBeVisible();
        await expect(guest.page.locator('#ready-room')).toBeVisible();
        await guest.page.locator('#room-ready').click();
        await host.page.locator('#room-ready').click();
        await expect(host.page.locator('#room-start')).toBeEnabled();
        await host.page.locator('#room-start').click();
        await expect(host.page.locator('#lzqj')).not.toBeVisible();
        await expect(guest.page.locator('#lzqj')).not.toBeVisible();
        await expect.poll(() => events(host.page, 'start')).toHaveLength(1);
        await expect.poll(() => events(guest.page, 'start')).toHaveLength(1);
        const firstInteractiveMs = Date.now() - startedAt;

        for (const page of [host.page, guest.page]) {
            await page.locator('#canvas').click({position: {x: 249, y: 186}});
            await page.waitForTimeout(300);
            await page.locator('#canvas').click({position: {x: 629, y: 330}});
        }
        await expect.poll(async () => {
            for (const page of [host.page, guest.page]) {
                await page.locator('#canvas').click({position: {x: 523, y: 262}});
            }
            return (await events(host.page, 'frame')).length + (await events(guest.page, 'frame')).length;
        }, {timeout: 45_000, intervals: [1_000, 2_000, 5_000]}).toBeGreaterThan(0);
        await expect.poll(() => events(host.page, 'frame')).not.toHaveLength(0);
        await expect.poll(() => events(guest.page, 'frame')).not.toHaveLength(0);
        for (const page of [host.page, guest.page]) {
            await page.locator('#canvas').click({position: {x: 577, y: 358}});
        }
        await host.page.evaluate(() => window.__sockets.forEach(socket => socket.close()));
        await expect.poll(() => events(host.page, 'resumed'), {timeout: 45_000}).not.toHaveLength(0);
        await expect.poll(() => events(host.page, 'verification'), {timeout: 300_000}).not.toHaveLength(0);
        await expect.poll(() => events(guest.page, 'verification'), {timeout: 300_000}).not.toHaveLength(0);
        await expect.poll(() => events(host.page, 'stopped')).not.toHaveLength(0);
        await expect.poll(() => events(guest.page, 'stopped')).not.toHaveLength(0);
        const metrics = {
            browser: testInfo.project.name,
            firstInteractiveMs,
            firstVerificationMs: Date.now() - startedAt,
            reconnectEvents: (await events(host.page, 'resumed')).length,
            verificationEvents: (await events(host.page, 'verification')).length + (await events(guest.page, 'verification')).length,
            stoppedEvents: (await events(host.page, 'stopped')).length + (await events(guest.page, 'stopped')).length,
        };
        await testInfo.attach('lzqj-e2e-metrics.json', {
            contentType: 'application/json',
            body: JSON.stringify(metrics),
        });
        writeFileSync(testInfo.outputPath('lzqj-e2e-metrics.json'), JSON.stringify(metrics, null, 2));
        expect(host.errors).toEqual([]);
        expect(guest.errors).toEqual([]);
    } finally {
        await host.context.close();
        await guest.context.close();
    }
});
