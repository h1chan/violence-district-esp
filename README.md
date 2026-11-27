<div align="center">

# Violence District ESP

Three colors, three categories: generators, teammates, killer.

![version](https://img.shields.io/badge/version-1.0.0-00ff96)
![license](https://img.shields.io/badge/license-MIT-blue)
![platform](https://img.shields.io/badge/platform-Roblox%20executor-lightgrey)

</div>

The script only draws on top of your screen. It never writes into the game,
never touches `RemoteEvent`s, never moves your character and never shoots for
you — which is why it survives game updates as long as the game keeps the same
object names.

| Category    | Color | What you get                                      |
|-------------|-------|---------------------------------------------------|
| Generators  | green | outline through walls, box and distance           |
| Teammates   | blue  | same, with display name                           |
| Killer      | red   | same, tagged `[KILLER]`                           |

---

## Features

- 3D outline via `Highlight` — visible through walls, almost free on FPS.
- 2D box, name, distance in studs, optional tracers.
- Killer is resolved three ways: player team, attributes
  (`Role`, `IsKiller`, `Type`…), or a world model (NPC killer).
- Generators are found by object name **and** by `ProximityPrompt` — the second
  signal is far more reliable, because it is the exact thing the game itself
  uses for interaction.
- World is re-scanned every 2 seconds, so a used or destroyed generator removes
  itself from the ESP.
- Clean teardown: death, respawn, player leave, script disable, full unload.
- Runs without `Drawing` (outlines only) and never dies on an executor that is
  missing some specific property.
- Distance and entity caps so a full lobby does not turn into a slideshow.

---

## Installation

You need an executor with `Drawing` support: **Solara, Delta, Wave, Xeno,
Codex** and most modern ones. Older or mobile builds without `Drawing` still
run — just without the 2D boxes.

**Option 1 — load it directly:**

```lua
loadstring(game:HttpGet("https://raw.githubusercontent.com/h1chan/violence-district-esp/main/dist/violence-district-esp.lua"))()
```

**Option 2 — copy the file:**

Open [`dist/violence-district-esp.lua`](dist/violence-district-esp.lua), copy the
whole thing, paste it into the executor editor, hit `Execute`.

---

## Keybinds

| Key          | Action          |
|--------------|-----------------|
| `RightShift` | toggle ESP      |

Rebind in the config: `CONFIG.ToggleKey = Enum.KeyCode.F1`.

---

## Configuration

Everything lives in the `CONFIG` table at the top of the file, and is also
reachable at runtime through `_G.VD.config`.

```lua
MaxDistance = 700        -- stop drawing past this distance (studs)
MaxEntities = 400        -- hard cap on drawn entities per frame
ScanInterval = 2         -- seconds between world re-scans

Show = {
    Boxes      = true,   -- 2D bounding box
    Names      = true,   -- display name / label
    Distance   = true,   -- distance in studs
    Tracers    = false,  -- line from the bottom of the screen
    Highlights = true,   -- 3D outline through walls
}

Colors = {
    Generator = Color3.fromRGB(0, 255, 150),
    Teammate  = Color3.fromRGB(90, 190, 255),
    Killer    = Color3.fromRGB(255, 50, 50),
}

Highlight = {
    FillTransparency    = 0.75, -- fill opacity
    OutlineTransparency = 0,    -- 0 = solid outline
}

OnlySameTeamPlayers = false -- true: only your own team shows as blue
```

Changes apply immediately, no restart needed:

```lua
_G.VD.config.Colors.Killer = Color3.fromRGB(255, 0, 255)
```

---

## When the game updates

The mechanics do not break. What the developer *can* change is the **object
names**. When that happens the script does not crash — it just stops outlining
generators. Fixing it takes about a minute:

```lua
_G.VD.prompts()        -- every object with an interaction prompt
_G.VD.debug("gen")     -- object names containing "gen"
_G.VD.debug("")        -- literally everything (first 80)
```

Look at what the generators are called in the new build, then append:

```lua
table.insert(_G.VD.config.GeneratorPatterns, "newname")
_G.VD.rescan()         -- apply without restarting
```

Same idea for the killer — `CONFIG.KillerTeamNames` (team or attribute) and
`CONFIG.KillerModelPatterns` (NPC model).

---

## API

```lua
_G.VD.toggle()      -- flip on/off
_G.VD.enable()      -- turn on
_G.VD.disable()     -- turn off
_G.VD.unload()      -- full teardown: remove visuals, stop the loop
_G.VD.rescan()      -- re-scan the world right now
_G.VD.debug(word)   -- print Workspace objects whose name contains word
_G.VD.prompts()     -- print every ProximityPrompt with its text
_G.VD.config        -- live config table
_G.VD.version       -- version string
```

---

## How it works

Short version: every 2 seconds the script walks `Workspace` looking for
generators and an NPC killer, every frame it reads player characters, projects
everything to the screen with `WorldToViewportPoint`, and draws outlines with a
plain `Highlight` set to `AlwaysOnTop`.

The longer version, including why game patches do not break it and where its
limits are: [`docs/HOW_IT_WORKS.md`](docs/HOW_IT_WORKS.md).

---

## Repository layout

```
src/violence_district_esp.lua   source of truth
dist/violence-district-esp.lua  built single-file artifact
build.sh                        build + syntax check
docs/HOW_IT_WORKS.md            architecture and update resilience
CHANGELOG.md                    version history
```

## Building

```bash
./build.sh
```

Regenerates `dist/` from `src/` and runs `luac -p` for a syntax check. Only ever
edit `src/`; `dist/` is generated.

---

## Honest limitations

- **The default name patterns are an educated guess.** I cannot run the script
  inside a specific build of the game, so the generator and killer name lists
  are assembled from common naming conventions. If something is not outlined,
  that is a one-line config fix, not a malfunction — see above.
- **Anti-cheat.** ESP through `Highlight`/`Drawing` is the quietest variant
  (no requests to the server at all), but that is not a guarantee. The ban risk
  is on whoever runs it.
- **Visual only.** No aim assist, no server-side bypass, and no effect where
  the information physically is not on the client yet — for example if the
  server does not reveal who the killer is until a certain moment, there will
  be no outline before that moment.

---

## License

[MIT](LICENSE) © 2026 h1chan

Not affiliated with Roblox Corporation or the Violence District developers.
