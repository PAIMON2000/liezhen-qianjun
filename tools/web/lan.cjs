// Private two-phone test. Serves a single build and an in-memory room relay.
const fs = require('node:fs');
const path = require('node:path');
const http = require('node:http');
const os = require('node:os');
const {randomBytes} = require('node:crypto');
const lanTransport = require('./lan_transport.cjs');
const attachRelay = require('./lan_relay.cjs');
const h5Assets = require('./h5_assets.cjs');
const root = path.join(__dirname,'../..');
const {WebSocketServer} = require('ws');
const qr = require('qrcode');
const dir = path.join(root,'exports/project_LZQJ');
const file = fs.readFileSync(path.join(dir,'latest-build.txt'),'utf8').trim();
if (!/^project_LZQJ-(?:[0-9A-Za-z][0-9A-Za-z._-]{0,31}-)?[a-f0-9]{12}\.zip$/.test(file)) throw Error('Invalid build');
const testRoute = process.argv.includes('--test-route');
const args = process.argv.slice(2).filter(arg => !['--show', '--test-reports', '--test-route'].includes(arg));
const host = args[0] || Object.values(os.networkInterfaces()).flat()
    .find(a=>a.family==='IPv4' && /^(192\.168\.|10\.|172\.(1[6-9]|2\d|3[01])\.)/.test(a.address))?.address;
if (!host || !/^(192\.168\.|10\.|172\.(1[6-9]|2\d|3[01])\.|127\.0\.0\.1$)/.test(host))
    throw Error('Pass the private IPv4 address of this computer as the first argument');
let port = Number(args[1] || 8732);
const route = testRoute && host === '127.0.0.1' ? '/' : '/'+randomBytes(12).toString('hex');
let url;

const testReports = process.argv.includes('--test-reports');
const page = Buffer.from(fs.readFileSync(path.join(dir,file.replace('.zip','.html')),'utf8')
    .replace('</head>',()=>'<script>window.LzqjLANReports='+testReports+';window.LzqjLAN='+lanTransport.toString()+'</script></head>'));
const assets = h5Assets(page.toString('utf8'));
for (const name of fs.readdirSync(dir).filter(name => /^faction-\d{2}\.pck$/.test(name)))
    assets['/'+name] = 'application/octet-stream';
const server = http.createServer((req,res)=>{
    const pathname = new URL(req.url, 'http://localhost').pathname;
    if (req.method==='GET' && Object.hasOwn(assets, pathname)) {
        const name = pathname.slice(1);
        const headers = {'Content-Type': assets[pathname], 'Cache-Control': 'no-store'};
        // Exercise Pages-style compression for on-demand packs in browser tests.
        const compressed = testRoute && name.startsWith('faction-') &&
            /\bgzip\b/.test(req.headers['accept-encoding'] || '') && fs.existsSync(path.join(dir, name + '.gz'));
        if (compressed) headers['Content-Encoding'] = 'gzip';
        res.writeHead(200, headers);
        fs.createReadStream(path.join(dir, compressed ? name + '.gz' : name)).pipe(res);
        return;
    }
    if (pathname!==route || req.method!=='GET') return res.writeHead(404).end();
    res.writeHead(200,{'Content-Type':'text/html; charset=utf-8','Cache-Control':'no-store',
        'Referrer-Policy':'no-referrer','Content-Length':page.length});
    res.end(page);
});
const ws = new WebSocketServer({server,path:route,maxPayload:4096,verifyClient:info=>info.origin===new URL(url).origin});
attachRelay(ws, testReports ? {reportFile: path.join(root, '.work/reports/lan-test.jsonl')} : {});
if (testReports) console.warn('仅供自测。请先告知参与者，举报记录将保存在房主的 .work/reports/lan-test.jsonl，测试结束后请删除。');
server.listen(port,host,async()=>{
    port = server.address().port;
    url = 'http://'+host+':'+port+route;
    await qr.toFile(path.join(dir,'LAN-'+port+'.png'),url,{width:400,margin:3});
    console.log(url);
    console.log('LAN-'+port+'.png / '+file);
    if (process.argv.includes('--show')) {
        console.log('两部手机连同一 Wi-Fi，横屏扫码。此窗口关闭或两小时后，连接将停止。');
        const {spawn} = require('node:child_process');
        spawn('powershell.exe',['-NoProfile','-Command',
            "Invoke-Item -LiteralPath 'exports/project_LZQJ/LAN-"+port+".png'"],{windowsHide:true});
    }
});
setTimeout(()=>process.exit(0),2*60*60*1000).unref();
