# Changelog

Format: [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
versioning: [SemVer](https://semver.org/).

## [1.0.0] — 2026-11-27

First public release.

### Added
- ESP for three categories: generators (green), teammates (blue),
  killer (red).
- 3D outline via `Highlight` with `AlwaysOnTop` — visible through walls.
- 2D box, name, distance and optional tracers via `Drawing`.
- Generator discovery by object name and by `ProximityPrompt` text.
- Killer resolution by team, by player/character attributes, and by a
  world NPC model.
- World re-scan every 2 seconds with stale outline cleanup.
- `Drawing` object pool: hide instead of recreate, destroy after 2 seconds
  of being unseen.
- Safe wrappers around `Drawing`/`Highlight`: an unsupported property does
  not take down the render loop.
- Missing `Drawing` is detected automatically — outlines still work.
- HUD status: version, state, generator count, NPC killer count.
- `_G.VD` API: `toggle`, `enable`, `disable`, `unload`, `rescan`,
  `debug`, `prompts`, live `config`.
- Single-file `dist/` build via `build.sh` with a syntax check.
