# Liezhen Qianjun — English Quick Start

**Liezhen Qianjun** is a free pixel-art real-time tactics game built with Godot. Choose a faction, recruit and deploy companies, then issue orders during battle to flank enemies or protect your ranged line.

The open-source edition includes 16 factions, 128 unit types, skirmishes, the Ember Ring campaign, a map editor, and LAN multiplayer code. Public matchmaking, accounts, leaderboards, and analytics require a separate host adapter.

[Play the hosted open-source build](https://paimon2000.github.io/liezhen-qianjun/play/) after the maintainer publishes it with the `publish-play` workflow.

## Run with Godot

Use **Godot 4.6.2 standard edition**.

```sh
git clone https://github.com/PAIMON2000/liezhen-qianjun.git
cd liezhen-qianjun
godot --headless --path . --import
godot --path .
```

You can also import `project.godot` in the Godot editor and press **F5** after the first import.

## Build for the web

Install the matching Godot Web export templates, Python 3.11+, and Node.js 22+ (24 recommended).

```sh
python tools/web/build.py --godot godot
npm ci --ignore-scripts
npm run lan -- 127.0.0.1 8732
```

Open the generated URL in two separate browser sessions. Create a room in one and join it in the other. For two phones on the same trusted network, replace `127.0.0.1` with the host computer's private IPv4 address.

The build, launch page, and LAN QR code are written to `exports/project_LZQJ/`.

## Verify a change

Replace `<godot>` with the path to your Godot executable:

```sh
npm run check
npm test
node tools/retest.mjs <godot> --headless
python tools/catalog.py --pages
python tools/review_release.py
python tools/web/build.py --godot <godot>
```

Use the provided test runner so temporary saves and logs are isolated from real player data.

## Assets and licenses

- [Online asset catalog](https://paimon2000.github.io/liezhen-qianjun/)
- Project code, documentation, and development skills: [MIT](LICENSE)
- Original art and synthesized sound effects: [CC BY 4.0](LICENSE-ASSETS.md)
- Fonts and third-party components: [NOTICE](NOTICE.md)

Original attribution: **Link-稚子工作室**. Derivative works must identify their own publisher and must not imply endorsement by the original studio.

## Documentation

- [Full Chinese README](README.md)
- [Contributing guide](CONTRIBUTING.md)
- [Security reporting](SECURITY.md)
- [Open-source optimization plan](docs/OPEN_SOURCE_OPTIMIZATION_PLAN.md)
- [Public audit](docs/AUDIT.md)
