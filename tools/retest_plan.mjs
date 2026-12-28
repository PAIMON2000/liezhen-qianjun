const CAMPAIGN_SUITES = [
    'campaign_arena_check',
    'campaign_economy_check',
    'campaign_roster_check',
    'campaign_battle_check',
    'campaign_rounds_check',
];
const TEST_GROUPS = { campaign_check: CAMPAIGN_SUITES };
const LOGIC_TIMEOUTS = { anvil_lesson_check: 180, route_preview_check: 180, campaign_rounds_check: 600 };

const logicNames = [
    'campaign_combat_check',
    'anvil_timeline_check',
    'archer_safety_check',
    'route_preview_check',
    'anvil_lesson_check',
    'cavalry_stability_check',
    'organization_check',
    'attack_check',
    'projectile_grid_check',
    'battle_residue_check',
    'rhine_check',
    'eastern_check',
    'northern_check',
    'rally_check',
    'flow_metrics_check',
    'faction_packs_check',
    'geometry_check',
    'unit_frames_check',
    'unit_scale_check',
    'unit_icons_check',
    'unit_fx_check',
    'interface_skin_check',
    'ui_layout_check',
    ...CAMPAIGN_SUITES,
    'standard_life_check',
    'battle_resume_check',
    'wildlife_check',
    'battle_stats_check',
    'deploy_panel_check',
    'deploy_rotation_check',
    'formation_experiment_check',
    'battle_draw_order_check',
    'overview_render_check',
    'comp_maps_check',
    'custom_maps_check',
    'custom_map_example_check',
    'realm_check',
    'realm_economy_probe',
    'realm_passives_check',
    'realm_lesson_check',
    'ember_check',
    'ember_march_check',
    'houses',
    'princes_play',
    'realm_coalition_check',
    'realm_store_check',
    'realm_muster_check',
    'realm_defense_check',
    'realm_territory_check',
    'game_sound_check',
    'music_bridge_check',
    'battle_audio_check',
    'realm_audio_check',
    'match_options_check',
    'bot_difficulty_check',
    'policy_economy_check',
    'policy_combat_check',
    'policy_sync_check',
    'policy_touch',
    'daily_replay_check',
    'honors_check',
    'faction_standards',
    'first_battle_check',
    'privacy_storage_check',
    'online_integrity_check',
    'versus_check',
    'career_check',
    'cloud_pause_check',
    'rank_sync_check',
];

function logicJob(name) {
    return { name, label: name, script: `tests/${name}.gd`, timeout: LOGIC_TIMEOUTS[name] ?? 120, args: [], graphical: false };
}

function graphicalJob(name, resolution, args = []) {
    const suffix = args.join(' ');
    return {
        name,
        label: `${name} ${resolution}${suffix ? ` ${suffix}` : ''}`,
        script: `tests/${name}.gd`,
        timeout: 180,
        resolution,
        args,
        graphical: true,
    };
}

export const LOGIC_JOBS = logicNames.map((name) => name === 'battle_residue_check'
    ? { ...logicJob(name), label: 'battle_residue_check pools', args: ['--checks-only'] }
    : logicJob(name));
export const REPLAY_JOB = { ...logicJob('check'), timeout: 180 };
export const MEASURE_JOB = { ...logicJob('measure'), timeout: 180 };
export const GRAPHICAL_JOBS = [
    graphicalJob('campaign_touch', '844x390'),
    graphicalJob('campaign_touch', '844x390', ['--golden-plain']),
    graphicalJob('difficulty_touch', '844x390'),
    graphicalJob('formation_experiment_touch', '844x390'),
    graphicalJob('organization_touch', '640x360'),
    graphicalJob('first_battle_touch', '640x360'),
    graphicalJob('rankings_touch', '640x360'),
    graphicalJob('honors_touch', '640x360'),
    graphicalJob('interface_skin_touch', '640x360'),
    graphicalJob('battle_flags', '640x360'),
    graphicalJob('daily_replay_touch', '640x360'),
    graphicalJob('battle_feedback_touch', '640x360'),
    graphicalJob('combat_presentation_check', '640x360'),
    graphicalJob('projectile_fx_touch', '640x360'),
    graphicalJob('battle_residue_check', '1280x720'),
    graphicalJob('oak_fx_touch', '1280x720'),
    graphicalJob('rider_feedback_touch', '640x360'),
    graphicalJob('battle_debug_touch', '640x360'),
    graphicalJob('unit_book_check', '640x360'),
    graphicalJob('match_book_check', '640x360'),
    graphicalJob('versus_header', '640x360'),
    graphicalJob('versus_roster', '640x360'),
    graphicalJob('result_hold_check', '640x360'),
    graphicalJob('comp_map_touch', '1280x720'),
    graphicalJob('custom_map_touch', '844x390'),
    graphicalJob('map_editor_check', '1280x720'),
    graphicalJob('new_maps', '1280x720'),
    graphicalJob('woodland', '1280x720'),
    graphicalJob('mobile_layout', '640x360'),
    graphicalJob('mobile_layout', '844x390'),
];

export const ALL_JOBS = [...LOGIC_JOBS, REPLAY_JOB, ...GRAPHICAL_JOBS];
const allLogicNames = [...logicNames, REPLAY_JOB.name];

const RULES = [
    [/^src\/field_marks\.gd$/, ['campaign_touch', 'mobile_layout', 'policy_touch', 'first_battle_touch', 'route_preview_check', 'battle_flags', 'projectile_fx_touch']],
    [/^src\/geometry\.gd$/, ['geometry_check', 'campaign_touch', 'route_preview_check']],
    [/^src\/ui_layout\.gd$/, ['ui_layout_check', 'deploy_panel_check', 'campaign_touch', 'mobile_layout']],
    [/^src\/ui_hint\.gd$/, ['ui_layout_check', 'battle_flags', 'mobile_layout', 'campaign_touch']],
    [/^src\/(?:battle_wildlife|wildlife_view|campaign_model|campaign_input|campaign_renderer|battle_archive|battle_resume|lockstep|field_features)\.gd$|^skins\/wildlife\/sheep_motion\.png$|^data\/comp_maps\.json$/, ['wildlife_check']],
    [/^src\/unit_behavior\.gd$/, allLogicNames],
    [/^tests\/unit_(?:skill|variant|behavior)_cases\.gd$/, ['attack_check']],
    [/^(?:src\/(?:battle_timeline|battle_review|campaign_combat)|tools\/anvil_study)\.gd$/, ['anvil_timeline_check', 'archer_safety_check', 'anvil_lesson_check', 'route_preview_check']],
    [/^src\/(?:campaign_input|campaign_commands|campaign_renderer|battle_ribbon)\.gd$/, ['route_preview_check']],
    [/^src\/(?:campaign_input|campaign_commands|campaign_renderer|battle_ribbon|draft_deck|battle_deck)\.gd$|^skins\/golden_plain\.gd$/, ['deploy_panel_check']],
    [/^src\/first_battle(?:_view)?\.gd$/, ['anvil_lesson_check']],
    [/^src\/bot_brain\.gd$/, ['bot_difficulty_check', 'campaign_check']],
    [/^src\/(?:campaign_combat|policy_siege|policy_combat)\.gd$/, ['battle_stats_check', 'formation_experiment_check']],
    [/^project\.godot$/, allLogicNames],
    [/^(?:src\/(?:battle|rules)\.gd|data\/rules\.json)$/, ['campaign_combat_check', 'cavalry_stability_check', 'attack_check', 'rally_check', 'check']],
    [/^src\/campaign_(?:combat|battle_rules)\.gd$/, ['campaign_combat_check', 'cavalry_stability_check', 'attack_check', 'rally_check', 'campaign_check', 'check']],
    [/^(?:src\/campaign_model\.gd|data\/campaign\.json)$/, ['standard_life_check', 'campaign_check', 'campaign_combat_check', 'attack_check', 'rhine_check', 'eastern_check', 'northern_check', 'bot_difficulty_check', 'first_battle_check']],
    [/^src\/campaign\.gd$/, ['campaign_check', 'campaign_combat_check', 'first_battle_check', 'privacy_storage_check', 'campaign_touch', 'mobile_layout']],
    [/^src\/campaign_(?:commands|input|renderer|camera|online)\.gd$/, ['campaign_check', 'campaign_touch', 'mobile_layout', 'overview_render_check', 'unit_scale_check']],
    [/^src\/(?:draft_deck|battle_deck|deck_input|command_glyphs|round_type|match_options)\.gd$|^src\/(?:hidden_formation|muster_horn|mist_symbols|round_gold)\.png$/, ['match_options_check', 'campaign_touch', 'mobile_layout', 'match_book_check', 'versus_header', 'unit_scale_check']],
    [/^src\/battle_debug\.gd$/, ['cavalry_stability_check', 'battle_debug_touch', 'campaign_touch']],
    [/^src\/(?:versus|lockstep)\.gd$/, ['versus_check', 'online_integrity_check', 'versus_header', 'versus_roster']],
    [/^src\/battle_resume\.gd$/, ['battle_resume_check', 'campaign_touch']],
    [/^src\/unit_counters\.gd$/, ['battle_stats_check']],
    [/^src\/(?:battle_feedback|march_dust|unit_fx)\.gd$/, ['unit_fx_check', 'combat_presentation_check', 'battle_feedback_touch', 'rider_feedback_touch', 'battle_residue_check']],
    [/^(?:src\/(?:oak_fx\.gd|battle_fx\.png|oak_fx\.png)|tools\/bake_unit_frames\.gd|src\/motion\/00_(?:home|away)\.png|art_preview\/vfx\/(?:oak-spring\/(?:oak\.png|clips\.json)|grey-crown-r2\/(?:battle_fx\.png|clips\.json)))$/, ['unit_frames_check', 'oak_fx_touch', 'battle_feedback_touch', 'projectile_fx_touch']],
    [/^src\/(?:projectile_fx|battle_residue|damage_ring)\.gd$|^src\/damage_ring\.png$/, ['projectile_fx_touch', 'battle_residue_check']],
    [/^tools\/web\/.*\.(?:cjs|mjs|js|py|html)$/, ['versus_check', 'online_integrity_check', 'rank_sync_check']],
    [/^tools\/web\/pack_factions\.gd$/, ['faction_packs_check']],
    [/^(?:src\/(?:ember_.*|realm.*)\.gd|data\/ember\/.*)$/, ['ember_check', 'ember_march_check', 'houses', 'princes_play']],
    [/^src\/realm.*\.gd$/, ['realm_check', 'realm_passives_check', 'realm_coalition_check', 'realm_store_check', 'realm_muster_check', 'realm_defense_check', 'realm_territory_check']],
    [/^src\/(?:realm.*|campaign|campaign_commands|ember_opening|local_record)\.gd$/, ['realm_lesson_check', 'mobile_layout']],
    [/^src\/realm.*\.gd$|^data\/campaign\.json$/, ['realm_economy_probe']],
    [/^src\/.*policy.*\.gd$/, ['policy_economy_check', 'policy_combat_check', 'policy_sync_check', 'policy_touch']],
    [/^src\/(?:daily.*|battle_archive)\.gd$/, ['daily_replay_check', 'daily_replay_touch']],
    [/^src\/.*first_battle.*\.gd$/, ['first_battle_check', 'first_battle_touch']],
    [/^src\/.*honors.*\.gd$/, ['honors_check', 'honors_touch']],
    [/^src\/.*rank.*\.gd$/, ['rank_sync_check', 'cloud_pause_check', 'rankings_touch']],
    [/^src\/career.*\.gd$/, ['career_check', 'rank_sync_check', 'cloud_pause_check']],
    [/^src\/local_record\.gd$/, ['privacy_storage_check', 'daily_replay_check']],
    [/^src\/.*(?:unit_frames|unit_icons|pixel_units).*\.gd$|^src\/unit_marks\.png$/, ['unit_frames_check', 'unit_scale_check', 'cavalry_stability_check', 'unit_icons_check', 'attack_check']],
    [/^src\/unit_book\.gd$/, ['unit_book_check', 'unit_scale_check']],
    [/^src\/.*organization.*\.gd$/, ['organization_check', 'organization_touch']],
    [/^src\/.*formation.*\.gd$/, ['formation_experiment_check', 'formation_experiment_touch']],
    [/^src\/.*deploy.*\.gd$/, ['deploy_rotation_check', 'campaign_touch']],
    [/^src\/.*sound.*\.gd$|^audio\//, ['game_sound_check', 'music_bridge_check', 'battle_audio_check', 'realm_audio_check']],
    [/^src\/custom_maps\.gd$/, ['custom_maps_check', 'custom_map_example_check', 'custom_map_touch']],
    [/^examples\/custom_map\.json$/, ['custom_map_example_check']],
    [/^skins\/(?:harvest\/|autumn\/|oak_trial\.gd$|landmarks\.gd$|region_art\.gd$|golden_plain\.gd$)/, ['comp_maps_check', 'map_editor_check', 'custom_maps_check', 'new_maps', 'woodland']],
    [/^src\/field_features\.gd$|^data\/comp_maps\.json$|^map_editor\//, ['campaign_check', 'battle_draw_order_check', 'campaign_touch', 'comp_maps_check', 'comp_map_touch', 'map_editor_check', 'new_maps', 'woodland']],
    [/^src\/.*map.*\.gd$/, ['campaign_check', 'battle_draw_order_check', 'campaign_touch']],
    [/^src\/(?:war_room|realm_view)\.gd$|^skins\/faction_standards\.png$/, ['faction_standards']],
    [/^src\/(?:main_menu|opening).*|^src\/war_room.*|^skins\//, ['first_battle_check', 'interface_skin_check', 'campaign_touch', 'interface_skin_touch', 'mobile_layout']],
    [/^src\/(?:pixel_ui|ui_a_theme|interface_art)\.gd$/, ['interface_skin_check', 'interface_skin_touch', 'mobile_layout']],
    [/^data\/results\.json$/, ['check']],
];

export const USAGE = `用法：node tools/retest.mjs <Godot 可执行文件> [参数]
每个用例使用独立临时存档，启动前检查隔离范围，结束后清理。
  无参数                  完整无头与图形复测
  --headless              完整无头复测
  --refresh               重测并更新战报基线（会修改 data/results.json）
  --changed [--ui]        按未提交改动选择无头测试，--ui 包含关联图形测试
  --only 名称 [名称...]   只跑指定测试，图形测试按原分辨率运行
  --list                  列出可供 --only 使用的测试名称`;

export function fullJobs(mode) {
    if (mode === 'refresh') return [...LOGIC_JOBS, MEASURE_JOB, REPLAY_JOB];
    if (mode === 'headless') return [...LOGIC_JOBS, REPLAY_JOB];
    return [...LOGIC_JOBS, REPLAY_JOB, ...GRAPHICAL_JOBS];
}

export function normalizeTestName(value) {
    return value.replace(/\\/g, '/').replace(/^tests\//, '').replace(/\.gd$/, '');
}

export function parseArguments(args) {
    if (args.length === 0) return { mode: 'full', jobs: fullJobs('full') };
    if (args[0] === '--help' && args.length === 1) return { mode: 'help', jobs: [] };
    if (args[0] === '--list' && args.length === 1) return { mode: 'list', jobs: [] };
    if (args[0] === '--headless' && args.length === 1) return { mode: 'headless', jobs: fullJobs('headless') };
    if (args[0] === '--refresh' && args.length === 1) return { mode: 'refresh', jobs: fullJobs('refresh') };
    if (args[0] === '--changed') {
        const extra = args.slice(1);
        if (extra.length > 1 || (extra.length === 1 && extra[0] !== '--ui')) throw new Error(USAGE);
        return { mode: 'changed', includeGraphical: extra[0] === '--ui' };
    }
    if (args[0] === '--only') {
        if (args.length === 1) throw new Error(USAGE);
        const names = args.slice(1).map(normalizeTestName);
        const known = new Set([...ALL_JOBS.map((job) => job.name), ...Object.keys(TEST_GROUPS)]);
        const unknown = names.filter((name) => !known.has(name));
        if (unknown.length) throw new Error(`未知测试：${unknown.join(', ')}\n${USAGE}`);
        const selected = new Set(names.flatMap((name) => TEST_GROUPS[name] ?? [name]));
        return { mode: 'only', jobs: ALL_JOBS.filter((job) => selected.has(job.name)) };
    }
    throw new Error(USAGE);
}

function directTest(file) {
    const match = file.match(/^tests\/([a-z0-9_]+)\.gd$/);
    return match ? normalizeTestName(file) : '';
}

function needsMapping(file) {
    if (/^tools\/retest(?:_plan)?\.mjs$/.test(file)) return false;
    return /^(?:src|skins|data|audio|tools|map_editor)\//.test(file) || file === 'project.godot';
}

export function jobsForChangedFiles(files, includeGraphical = false) {
    const selected = new Set();
    const unmapped = [];
    for (const raw of new Set(files)) {
        const file = raw.replace(/\\/g, '/');
        const direct = directTest(file);
        if (direct && (ALL_JOBS.some((job) => job.name === direct) || TEST_GROUPS[direct])) {
            for (const name of TEST_GROUPS[direct] ?? [direct]) selected.add(name);
            continue;
        }
        let matched = false;
        for (const [pattern, names] of RULES) {
            if (!pattern.test(file)) continue;
            matched = true;
            for (const name of names) {
                for (const selectedName of TEST_GROUPS[name] ?? [name]) selected.add(selectedName);
            }
        }
        if (!matched && needsMapping(file)) unmapped.push(file);
    }
    const jobs = ALL_JOBS.filter((job) => selected.has(job.name) && (includeGraphical || !job.graphical));
    const skippedGraphical = [...new Set(ALL_JOBS
        .filter((job) => job.graphical && selected.has(job.name))
        .map((job) => job.name))];
    return { jobs, unmapped, skippedGraphical: includeGraphical ? [] : skippedGraphical };
}
