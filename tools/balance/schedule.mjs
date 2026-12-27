// Circle schedule: each active faction plays once per day (or takes a bye).
// Assign maps in complete cycles first, then spread the remainder evenly.
export function schedule({ factions }, { entries, maps, samples, seed, days: selectedDays }) {
    let state = seed
    function next() {
        state = (Math.imul(1664525, state) + 1013904223) >>> 0
        return state
    }
    function shuffle(items) {
        for (let i = items.length - 1; i > 0; i--) {
            const j = Math.floor(next() / 4294967296 * (i + 1))
            ;[items[i], items[j]] = [items[j], items[i]]
        }
        return items
    }
    const ring = shuffle([...entries])
    if (ring.length % 2) ring.push(null)
    const days = ring.length - 1
    const gamesPerDay = Math.floor(entries.length / 2)
    const fields = shuffle([...maps])
    const picks = new Map(entries.map(f => [f, shuffle(
        Array.from({ length: entries.length - 1 }, (_, i) => i % factions[f].openings.length)
    )]))
    const pairs = []
    for (let day = 0; day < days; day++) {
        let slot = 0
        for (let k = 0; k < ring.length / 2; k++) {
            const a = ring[k], b = ring.at(-1 - k)
            if (a == null || b == null) continue
            const mapSlot = day < days - days % maps.length ? day : day * gamesPerDay + slot
            pairs.push({ a, b, mapSlot, ao: picks.get(a).pop(), bo: picks.get(b).pop() })
            slot++
        }
        ring.splice(1, 0, ring.pop())
    }

    const games = []
    for (let s = 0; s < samples; s++) {
        for (const [index, { a, b, mapSlot, ao, bo }] of pairs.entries()) {
            const na = factions[a].openings.length, nb = factions[b].openings.length
            // With three openings, nine passes cover all nine pairings.
            const lo = (ao + s) % na, ro = (bo + s + Math.floor(s / na)) % nb
            const common = { id: s * pairs.length + index + 1, seed: next(), map: fields[(mapSlot + s) % fields.length] }
            // A short run must be an exact subset of the full schedule, including seeds.
            if (selectedDays && index >= selectedDays * gamesPerDay) continue
            games.push({ ...common, left: a, right: b, lo, ro },
                                  { ...common, left: b, right: a, lo: ro, ro: lo })
        }
    }
    return games
}
