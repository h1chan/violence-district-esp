# How it works

This is for whoever edits the code, or is debugging "why is nothing outlined".
It covers the script only — no anti-cheat discussion.

## The big picture

The script sends nothing and changes nothing. It reads state the Roblox client
already holds in memory and draws over the frame. Three independent layers:

```
┌─────────────────────────────────────────────────────────┐
│ 1. Discovery (scanWorld, every 2s)                      │
│    Workspace:GetDescendants() → generators, NPC killer  │
├─────────────────────────────────────────────────────────┤
│ 2. Classification (every frame)                         │
│    Players → killer / teammate / hidden                 │
├─────────────────────────────────────────────────────────┤
│ 3. Rendering (every frame)                              │
│    CFrame → WorldToViewportPoint → Drawing / Highlight  │
└─────────────────────────────────────────────────────────┘
```

The layers know nothing about each other. If discovery breaks, classification
and rendering keep working on whatever was already found, and vice versa.

## 1. Discovery

`Workspace:GetDescendants()` is a flat list of every object in the world. It is
walked once per `CONFIG.ScanInterval` seconds rather than every frame: the list
is large and generators do not move.

A generator is caught by two independent signals:

1. **Object name** (`Model` or `BasePart`) contains one of
   `GeneratorPatterns` — `generator`, `fusebox`, `powerbox`, and so on.
2. **`ProximityPrompt`** — the object has an interaction prompt and its
   `ActionText`/`ObjectText` contains a word from `PromptKeywords` (`repair`,
   `fix`, `power`…).

The second signal matters more. The developer can name the object anything
(`Model`, `Part`, `Thing47`), but he *has* to fill the prompt with meaningful
text, otherwise the player has no idea what he is pressing. This is the only
place in the script that relies on human behaviour instead of engine structure,
and that is exactly why it usually survives patches.

Duplicate protection is included: if a `Generator` model is found, the parts
inside it are not added separately. There is also an `isInCharacter` filter so
that a `Tool` named `Generator` in somebody's hands does not get outlined.

## 2. Player classification

Order of checks inside `isKillerPlayer`:

1. `Player.Team.Name` contains a word from `KillerTeamNames`.
2. Player attributes: `Role`, `IsKiller`, `Type`, `Class`, and so on.
3. The same attributes on `Player.Character`.

Attributes are plain `Instance:GetAttribute` values that the game hangs on
objects. A lot of games mark roles exactly this way, because it is cheaper than
building a separate tag system.

If nothing matches, the player is treated as a teammate. Consequence: if
`KillerTeamNames` does not know the killer team name in a specific game, the
killer shows up blue. That is not a broken mechanic, it is an unfilled config —
one line fixes it.

An NPC killer (when the killer is a world model rather than a player) is found
separately via `KillerModelPatterns`, with a check that the model is not a
player character.

## 3. Rendering

**Outlines.** `Highlight` is a built-in Roblox post-processing object.
`DepthMode = AlwaysOnTop` draws the contour over geometry, i.e. through walls.
`FillTransparency = 1` would leave only the contour, but a light fill (0.75)
makes the silhouette easier to read. A `Highlight` is created once per object
and reused — recreating it every frame is expensive.

**Box.** The task is to turn a 3D box into a 2D rectangle. The script takes the
8 corners of the oriented box (`CFrame * ±Size/2`), projects each one through
`Camera:WorldToViewportPoint`, and builds the minimal enclosing rectangle from
the resulting points. If more than two corners land behind the camera
(`Z <= 0`), the box is not drawn — otherwise you would get a garbage rectangle
stretched across the whole screen.

Why not "size ÷ distance": that formula lies when the camera rotates and for
objects of irregular shape. Corner projection is honest and costs almost
nothing.

**Object pool.** `Drawing` objects are not created and destroyed every frame.
There is a `visuals` table keyed by player or world object. During a frame an
entity is marked as "seen"; if it was not seen for a frame it is hidden, and if
it was not seen for 2 seconds it is destroyed. No memory leak on respawns, no
FPS stutter.

## Why a game update does not break this

| What may change | Consequence | Fix |
|---|---|---|
| Generator name | not outlined | `_G.VD.debug("gen")` → append pattern |
| `ProximityPrompt` text | not outlined | `_G.VD.prompts()` → append to `PromptKeywords` |
| Killer team name | killer is blue | append to `KillerTeamNames` |
| Killer becomes an NPC, or the reverse | one branch does not fire | append to `KillerModelPatterns` |
| `Highlight`/`Drawing` API changes | rendering breaks | engine-level, changes extremely rarely and globally |

None of the first four rows crashes the script: an unknown name is simply the
absence of a match, and the loop keeps running. A failure on one object does not
kill the frame either: every `Drawing` access goes through `pcall`, and
`Highlight` creation is checked.

## Scope limits

- The script only sees what the client already knows. If the server does not
  tell the client who the killer is until a certain moment, there will be no
  outline before that moment — and no visual script can work around that.
- `Highlight` has a rendering cost. With 300+ simultaneously outlined objects,
  weak hardware will dip; hence `MaxEntities`.
- `Drawing` is not available in every executor. Without it only outlines work —
  the code detects that itself and does not crash.
