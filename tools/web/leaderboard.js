// Embedded by build.py. Only the Godot screen and settlements explicitly request init().
window.LzqjRanks = (({boards = {}, allowZeroProbe = false}) => {
    const aliases = [
        "风林火山", "金戈铁马", "横槊赋诗", "沙场点兵",
        "气吞万里", "长风破浪", "运筹帷幄", "决胜千里",
        "奇正相生", "剑胆琴心", "乘风归去", "披星戴月",
        "振衣千仞", "壮志凌云", "大漠孤烟", "万里封侯"
    ];
    const keys = Object.keys(boards);
    const anchor = boards.total || boards[keys[0]];
    const queue = [];
    let active;
    let leadersInFlight = 0;

    // SDK callbacks may time out or arrive after another account has opened the game.
    function request(session, method, params) {
        return new Promise((resolve, reject) => {
            if (session !== active) return reject();
            const timer = setTimeout(reject, 10000);
            const callback = {
                onSuccess(data) {
                    clearTimeout(timer);
                    if (active === session) resolve(data);
                    else reject();
                },
                onFailure() {
                    clearTimeout(timer);
                    reject();
                }
            };
            try {
                session.api[method]({...params, callback});
            } catch {
                callback.onFailure();
            }
        });
    }

    function unavailable(session, reason) {
        if (session !== active) return;
        active = null;
        queue.length = 0;
        queue.push({type: "unavailable", reason});
    }

    // platform account nicknames come from leaderboard entries. Strip invisible/bidi
    // controls and cap by code point so long names fit the UI cleanly.
    function cleanNick(value) {
        if (typeof value !== "string") return "";
        const cleaned = value
            .replace(/[\u0000-\u001f\u007f-\u009f\u200b-\u200f\u202a-\u202e\u2066-\u2069\ufeff]/g, "")
            .replace(/\s+/g, " ")
            .trim();
        return [...cleaned].slice(0, 24).join("");
    }

    function avatarUrl(avatar) {
        const value = typeof avatar === "string" ? avatar : (avatar?.smallUrl || avatar?.mediumUrl || avatar?.url || avatar?.originalUrl || "");
        try {
            const url = new URL(value);
            return url.protocol === "https:" ? url.href : "";
        } catch { return ""; }
    }

    // A display-only portrait, cropped in memory. Missing/CORS-blocked images
    // leave the game portrait in place, with no additional login or modal.
    function loadAvatar(session, url) {
        if (session !== active || !session.profile || !url || session.avatarLoaded === url) return;
        if (typeof window.Image !== "function" || !window.document?.createElement) return;
        session.avatarLoaded = url;
        const image = new window.Image();
        image.crossOrigin = "anonymous";
        image.referrerPolicy = "no-referrer";
        image.onload = () => {
            if (session !== active || session.avatarLoaded !== url) return;
            try {
                const canvas = window.document.createElement("canvas");
                canvas.width = canvas.height = 64;
                const size = Math.min(image.naturalWidth, image.naturalHeight);
                if (!size) return;
                canvas.getContext("2d").drawImage(image, (image.naturalWidth-size)/2, (image.naturalHeight-size)/2, size, size, 0, 0, 64, 64);
                const data = canvas.toDataURL("image/png").split(",")[1];
                if (data?.length <= 32768) queue.push({type:"avatar", data});
            } catch { /* local faction portrait remains visible */ }
        };
        image.src = url;
    }

    // Pseudonym is only the fallback when the host omits user.name.
    async function identity(session, openid) {
        const value = "lzqj.public.rank.v1/" + openid;
        let profile;
        if (window.crypto?.subtle) {
            const digest = await window.crypto.subtle.digest("SHA-256", new TextEncoder().encode(value));
            profile = Array.from(new Uint8Array(digest, 0, 16), b => b.toString(16).padStart(2, "0")).join("");
        } else {
            // Some WebViews do not expose SubtleCrypto. Use the same digest in Godot.
            const request = {value};
            session.digest(request);
            if (!/^[\da-f]{64}$/.test(request.hash)) throw Error("invalid profile");
            profile = request.hash.slice(0, 32);
        }
        const alias = aliases[parseInt(profile.slice(0, 2), 16) % aliases.length];
        const suffix = String(parseInt(profile.slice(2, 6), 16) % 10000).padStart(4, "0");
        return {profile, name: alias + " " + suffix};
    }

    const mine = (session, leaderboardId) => request(session, "loadCurrentPlayerLeaderboardScore", {
        leaderboardId, collection: "public"
    });

    async function currentId(session) {
        const result = await mine(session, anchor);
        const user = result?.currentUserScore;
        const nick = cleanNick(user?.user?.name);
        if (nick) session.userName = nick;
        if (user?.user?.avatar) session.avatarUrl = avatarUrl(user.user.avatar);
        let id = user?.user?.openid;
        // Some hosts omit user data for unranked players. A zero on a best-value
        // lifetime wins board is neutral. Never write after SDK errors or on rate.
        if (!id && result && !user?.score && allowZeroProbe && boards.total) {
            const res = await request(session, "submitScores", {
                scores: [{leaderboardId: boards.total, score: 0}]
            });
            id = res?.results?.find(row => row.leaderboardId === boards.total)?.openid;
        }
        if (typeof id !== "string" || !id.trim()) throw Error("missing account");
        return id;
    }

    async function init(digest) {
        const session = active = {digest, userName: "", lastNick: "", leaderKeys: new Set(), leaderQueue: []};
        queue.length = 0;
        if (typeof window.LzqjHost?.getLeaderboardManager !== "function") return unavailable(session, "platform");
        if (!keys.length) return unavailable(session, "config");
        try {
            session.api = window.LzqjHost.getLeaderboardManager();
            session.id = await currentId(session);
            const user = await identity(session, session.id);
            if (session !== active) return;
            session.profile = user.profile;
            session.lastNick = session.userName;
            queue.push({type: "ready", keys, ...user, nick: session.userName});
            loadAvatar(session, session.avatarUrl);
        } catch {
            unavailable(session, "account");
        }
    }

    async function refreshIdentity() {
        const session = active;
        if (!session?.profile || session !== active) return;
        try {
            const result = await mine(session, anchor);
            if (active !== session) return;
            const entryUser = result?.currentUserScore?.user;
            if (entryUser?.openid && entryUser.openid !== session.id) return unavailable(session, "account");
            const nick = cleanNick(entryUser?.name);
            if (nick) session.userName = nick;
            session.lastNick = session.userName;
            queue.push({type: "identity", name: session.userName});
            if (entryUser?.avatar) loadAvatar(session, avatarUrl(entryUser.avatar));
        } catch {
            if (active === session) queue.push({type: "identity_error"});
        }
    }

    async function verify(profile = active?.profile) {
        const session = active;
        if (!profile || profile !== session?.profile) return false;
        try {
            // Some hosts keep returning an empty currentUserScore until the first win.
            // Share one in-flight identity check across simultaneous archive and rank calls.
            if (!session.checking) {
                session.checking = currentId(session).finally(() => { session.checking = null; });
            }
            if (await session.checking !== session.id) {
                unavailable(session, "account");
                return false;
            }
            return session === active;
        } catch {
            return false;
        }
    }

    function valid(key, score) {
        return keys.includes(key) && Number.isSafeInteger(score) &&
            (key === "rate" ? score >= 0 && score <= 10000 : score > 0);
    }

    async function row(session, key, entry) {
        if (!valid(key, entry?.score) || !Number.isSafeInteger(entry.rank) || entry.rank < 1) return null;
        const id = entry.user?.openid;
        const own = typeof id === "string" && id && id === session.id ? session.userName : "";
        const nick = cleanNick(entry?.user?.name) || own;
        const fallback = typeof id === "string" && id ? (await identity(session, id)).name : "无名氏";
        return {name: nick || fallback, rank: entry.rank, score: entry.score};
    }

    async function load(key) {
        const session = active;
        try {
            if (!session?.profile || !keys.includes(key)) throw Error("unavailable");
            const leaderboardId = boards[key];
            const [list, self] = await Promise.all([
                request(session, "loadLeaderboardScores", {leaderboardId, collection: "public", maxSize: 50}),
                mine(session, leaderboardId)
            ]);
            const listedMe = list.scores.find(entry => entry.user?.openid === session.id);
            const current = self?.currentUserScore || listedMe;
            const id = current?.user?.openid;
            if (id && id !== session.id) return unavailable(session, "account");
            const freshNick = cleanNick(current?.user?.name) || cleanNick(listedMe?.user?.name);
            if (freshNick) session.userName = freshNick;
            const currentRow = current && !current.user && listedMe ? {...current, user: listedMe.user} : current;
            const me = await row(session, key, currentRow) || {};
            const rows = (await Promise.all(list.scores.slice(0, 50).map(entry => row(session, key, entry)))).filter(Boolean);
            if (active === session) {
                queue.push({type: "board", key, rows, me});
                if (freshNick && freshNick !== session.lastNick) {
                    session.lastNick = freshNick;
                    queue.push({type: "identity", name: freshNick});
                }
            }
        } catch {
            if (active === session) queue.push({type: "error", key});
        }
    }

    async function loadLeader(session, key) {
        try {
            const {scores} = await request(session, "loadLeaderboardScores", {
                leaderboardId: boards[key], collection: "public", maxSize: 1
            });
            if (!Array.isArray(scores)) throw Error("invalid leader list");
            const best = await row(session, key, scores[0]);
            if (active === session) queue.push({type: "leader", key, row: best || {}});
        } catch {
            if (active === session) queue.push({type: "leader_error", key});
        } finally {
            session.leaderKeys.delete(key);
            leadersInFlight--;
            drainLeaders();
        }
    }

    // Rapid page turns share three slots. After a login change, old callbacks
    // release their slots, but only the active account's queue can start work.
    function drainLeaders() {
        while (active?.leaderQueue.length && leadersInFlight < 3) {
            leadersInFlight++;
            void loadLeader(active, active.leaderQueue.shift());
        }
    }

    function leaders(raw) {
        const session = active;
        let page;
        try { page = JSON.parse(raw); } catch { return; }
        if (!Array.isArray(page)) return;
        for (const key of page.slice(0, 8)) {
            if (typeof key !== "string" || session?.leaderKeys.has(key)) continue;
            if (!session?.profile || !keys.includes(key)) {
                queue.push({type: "leader_error", key});
                continue;
            }
            session.leaderKeys.add(key);
            session.leaderQueue.push(key);
        }
        drainLeaders();
    }

    async function submit(raw) {
        const session = active;
        try {
            const entries = Object.entries(JSON.parse(raw));
            if (!session?.profile || !entries.length || !entries.every(([key, score]) => valid(key, score))) {
                throw Error("invalid scores");
            }
            for (let i = 0; i < entries.length; i += 5) {
                const scores = entries.slice(i, i + 5).map(([key, score]) => ({leaderboardId: boards[key], score}));
                if (session !== active || !await verify(session.profile) || session !== active) throw Error("account");
                const {results} = await request(session, "submitScores", {scores});
                if (!scores.every(s => results.some(r => r.leaderboardId === s.leaderboardId && r.openid === session.id))) {
                    throw Error("incomplete scores");
                }
            }
            if (active === session) queue.push({type: "saved"});
        } catch {
            if (active === session) queue.push({type: "failed"});
        }
    }

    return {
        init(digest) { void init(digest); },
        load(key) { void load(key); },
        leaders,
        refreshIdentity() { void refreshIdentity(); },
        submit(raw) { void submit(raw); },
        verify,
        poll: () => JSON.stringify(queue.splice(0))
    };
})(/*@@RANKCONFIG@@*/{});
