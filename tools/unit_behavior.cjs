// Same precedence as src/unit_behavior.gd. Preserve the source rows for editors.
function skillsFor(config, row) {
    const profile = config.behavior_profiles[row.type ?? row.id];
    if (!profile) throw new Error('未知类型 ' + row.id);
    return [...profile.skills, ...(row.skills ?? [])];
}

function expandRoster(config) {
    return config.units.map(row => {
        const resolved = {};
        for (const name of skillsFor(config, row)) {
            if (!Object.hasOwn(config.skill_profiles, name)) throw new Error('未知技能 ' + name);
            Object.assign(resolved, config.skill_profiles[name]);
        }
        Object.assign(resolved, row);
        delete resolved.skills;
        return resolved;
    });
}

module.exports = {expandRoster, skillsFor};
