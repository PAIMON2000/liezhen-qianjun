// Keep deployment-specific terms outside the repository and the web build.
const fs = require('node:fs');

function compactText(text) {
    return text.normalize('NFKC').toLowerCase().replace(/[^\p{L}\p{N}]/gu, '');
}

function makeFilter(terms) {
    if (!Array.isArray(terms) || !terms.every(t => typeof t === 'string')) {
        throw new TypeError('Expected an array of text rules');
    }
    const patterns = [...new Set(terms.map(compactText).filter(Boolean))];
    function blockedTerm(text) {
        const compact = compactText(text);
        return patterns.some(term => compact.includes(term)) ? 'restricted' : '';
    }
    function ugcBlocked(text) {
        if (typeof text !== 'string' || blockedTerm(text)) return true;
        const compact = compactText(text);
        return /(?:https?|www|\d{7,})/iu.test(compact) ||
            /(?:@|:\/\/|[\p{Cc}\p{Cf}]|[a-z0-9-]+\.[a-z]{2,})/iu.test(text.normalize('NFKC'));
    }
    function validRoomLabel(text, limit) {
        return typeof text === 'string' && text.length <= limit &&
            !!compactText(text) && !ugcBlocked(text);
    }
    return {blockedTerm, validRoomLabel, ugcBlocked};
}

const file = process.env.GAME_WORDLIST;
module.exports = {...makeFilter(file ? JSON.parse(fs.readFileSync(file, 'utf8')) : []), makeFilter};
