// node tools/web/report_inbox.cjs https://game.example [8733]
// Keep behind an HTTPS proxy. Origin is a browser policy, not proof of identity.
// Every record is an unverified claim for manual review. No read or penalty API.
const http = require("node:http");
const fs = require("node:fs");
const path = require("node:path");
const {createHash} = require("node:crypto");

const LIMIT = 4096;
const identifier = id => typeof id === "string" && /^[!-~]{1,128}$/.test(id);

function valid(r) {
    return r && typeof r === "object" && Object.keys(r).length === 11
        && r.version === 1 && r.channel === "remote"
        && typeof r.ruleset === "string" && /^lzqj-[a-f0-9]{10}$/.test(r.ruleset)
        && identifier(r.roomId) && identifier(r.reporterId) && identifier(r.opponentId)
        && r.reporterId !== r.opponentId
        && Number.isInteger(r.seed) && r.seed >= 0 && r.seed <= 2147483647
        && Number.isInteger(r.round) && r.round >= 1 && r.round <= 12
        && ["cheating", "abuse", "stalling", "other"].includes(r.reason)
        && typeof r.summary === "string" && r.summary.length <= 256
        && typeof r.createdAt === "string" && new Date(r.createdAt).toJSON() === r.createdAt;
}

function save(dir, report) {
    const key = JSON.stringify([report.roomId, report.reporterId]);
    const name = createHash("sha256").update(key).digest("hex") + ".json";
    const record = {...report, receivedAt:new Date().toISOString(), verified:false};
    fs.mkdirSync(dir, {recursive:true, mode:0o700});
    try {
        fs.writeFileSync(path.join(dir, name), JSON.stringify(record) + "\n", {flag:"wx", mode:0o600});
    } catch (e) {
        // A sender may retry after losing the HTTP response. Keep the first report.
        if (e.code !== "EEXIST") throw e;
    }
}

function startInbox(origin, port = 8733, root = path.resolve(__dirname, "../..")) {
    if (!origin?.startsWith("https://") || origin.includes("*") || new URL(origin).origin !== origin)
        throw Error("Expected the exact HTTPS game origin, e.g. https://game.example");
    const dir = path.join(root, ".work/reports/remote");
    const reporters = new Map();
    let reset = 0, attempts = 0;
    const server = http.createServer({headersTimeout:10000, requestTimeout:10000}, (req, res) => {
        res.setHeader("Vary", "Origin");
        res.setHeader("Cache-Control", "no-store");
        function reply(code) {
            if (code === 429) res.setHeader("Retry-After", "60");
            if (code === 413) res.setHeader("Connection", "close");
            res.writeHead(code, {"Content-Type":"application/json"});
            res.end(JSON.stringify({ok:code === 200}));
        }
        if (req.url !== "/reports") return reply(404);
        if (req.headers.origin !== origin) return reply(403);
        res.setHeader("Access-Control-Allow-Origin", origin);
        if (req.method === "OPTIONS") {
            res.writeHead(204, {"Access-Control-Allow-Methods":"POST", "Access-Control-Allow-Headers":"Content-Type"});
            return res.end();
        }
        if (req.method !== "POST") return reply(405);
        // Never trust forwarded IP headers for identity or quota.
        const now = Date.now();
        if (now >= reset) {
            reset = now + 60000;
            attempts = 0;
            reporters.clear();
        }
        if (++attempts > 120) return reply(429);
        if (req.headers["content-type"]?.split(";")[0].trim().toLowerCase() !== "application/json")
            return reply(415);
        if (Number(req.headers["content-length"]) > LIMIT) return reply(413);
        const chunks = [];
        let bytes = 0;
        req.on("data", chunk => {
            if (res.writableEnded) return;
            bytes += chunk.length;
            if (bytes > LIMIT) return reply(413);
            chunks.push(chunk);
        });
        req.on("end", () => {
            if (res.writableEnded) return;
            let report;
            try {
                report = JSON.parse(new TextDecoder("utf-8", {fatal:true}).decode(Buffer.concat(chunks)));
            } catch { return reply(400); }
            if (!valid(report)) return reply(400);
            const count = reporters.get(report.reporterId) || 0;
            if (count >= 3) return reply(429);
            reporters.set(report.reporterId, count + 1);
            try { save(dir, report); }
            catch { return reply(503); }
            reply(200);
        });
    });
    server.setTimeout(10000);
    return server.listen(port, "127.0.0.1");
}

module.exports = startInbox;
if (require.main === module) {
    const server = startInbox(process.argv[2], Number(process.argv[3] || 8733));
    server.on("listening", () => {
        console.log("http://127.0.0.1:" + server.address().port + "/reports");
        console.log("Unverified reports for manual review in .work/reports/remote/");
    });
}
