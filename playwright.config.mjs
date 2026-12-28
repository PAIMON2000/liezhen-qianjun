import {defineConfig} from '@playwright/test';

export default defineConfig({
    testDir: './tests/e2e',
    outputDir: './.work/playwright',
    timeout: 180_000,
    expect: {timeout: 30_000},
    fullyParallel: false,
    workers: 1,
    reporter: 'list',
    use: {
        baseURL: 'http://127.0.0.1:8877/',
        headless: true,
        viewport: {width: 844, height: 390},
        actionTimeout: 30_000,
        screenshot: 'only-on-failure',
        trace: 'retain-on-failure',
    },
    projects: [
        {name: 'chromium', use: {browserName: 'chromium'}},
        {name: 'webkit', use: {browserName: 'webkit'}},
    ],
    webServer: {
        command: 'node tools/web/lan.cjs 127.0.0.1 8877 --test-route',
        url: 'http://127.0.0.1:8877/',
        timeout: 30_000,
        reuseExistingServer: false,
    },
});
