# Clicky Islands Mods

A hot-reloading mod loader for [Clicky Islands](https://store.steampowered.com/app/4178790/), plus the mods built on
it. Works on a stock install and on the Steam Deck — **no game file is modified**, so a Steam update can't undo it.

## Install

- **Steam Deck:** install *Clicky Islands Mods* from DeckyModManager.
- **Windows:** download `ClickyIslandsMods-<version>.zip` from
  [Releases](https://github.com/ZeldoKavira/ClickyIslandsMods/releases) and extract it next to `Clicky Islands.exe`
  (Steam → right click the game → Manage → Browse local files).

The window title ends in **(Modded)** when the loader is running. To uninstall, delete `override.cfg` and `mods/`.

## Mods

| | |
|---|---|
| **Settings tab** | A **Mods** tab in the game's own settings window (next to Credits) with every mod's options. Saved in `mod_settings.cfg` in the game's user folder (`%APPDATA%\Karrot Games\Clicky Islands`), so updates don't reset them. |
| **Game speed** | Runs the islands at 2x (1x-5x in the Mods tab): production, units, shipping, artifact timers. Keyboard camera panning stays at normal speed. The run clock and difficulty ramp still follow real time. |
| **Auto-sell** | Fills the ship and sends it whenever it's back in port, most valuable goods first, using the game's own port buttons (so task delivery and achievements behave as normal). Options: on/off, how full the hold must be (default 50%), how much of every good to keep, which goods to sell, and delivering items for current tasks first. Goods a building on your island consumes (amber with a Jeweler, barrels with a cider factory, ...) keep 100 back. Optionally (on by default) stops selling amber once the Scarecrow is unlocked on the island (it comes with the Village stage; placing it isn't needed). Leaves the ship alone while you have the port window open. |
| **Rep helper** | A **Rep** tab (laurel icon) in the island's side panel ranking the ways to gain reputation right now: the next island stage, tasks in progress and every rep-giving building you've unlocked (at today's build cost, houses including their residents). Each shows what it costs, what you have, and how long until you can afford it at your income over the last 3 minutes; ordered by rep per minute of waiting. |
| **Auto-assign workers** | Puts idle workers on open jobs you can see (buildings and resource nodes, nothing under fog) every couple of seconds, spread by need: a product scores (1 + staffed buildings that consume it + 0.5 food + 1 task item + 0.5 building material) divided by (1 + workers already on it), so workers don't all pile onto trees. Skips jobs whose inputs aren't in stock or being made; among equal jobs prefers large variants (Large Tree x1.5, Large Berry Bush x2, and spots boosted by nearby buildings), then the nearest; moves a worker from a normal node to an open large one of the same kind, never moves workers you placed, and leaves a building you empty yourself empty. **Food first** (on by default): while more jobs are open than there are free workers and the houses have room, food jobs are filled before anything else, since food recruits new workers. **Auto-recruit** (on by default) presses the recruit button whenever there's enough food and house space. Options: on/off, food first, auto-recruit, move to large variants, keep N idle, include ruins / monster nests / markets. |
| **Scarecrow autopilot** | While a Scarecrow is placed, spins the crow wheel in the background (same reels and paylines as the machine, one token per spin, every 2 s) and buys 5 tokens with amber whenever you run out and can afford it. Wins are added straight away (fish, 1000 rep, golem worker, fossil, chest loot); a blessing opens the normal picker so you choose. Pauses while the Scarecrow window is open. Options: on/off, buy tokens, seconds between spins. |

## How it works

Godot 4.5.2 game, GDScript, unencrypted pck (format 3). Godot reads `override.cfg` beside the exe, which registers the
autoload `res://mods/loader.gd` (`ClickyModLoader`); `res://` paths not in the pck resolve to real files beside the exe.

- `game/mods/loader.gd` loads every `mods/<name>/mod.gd`, logs to `mods/mods.log`, and polls `mods/` every 0.5 s:
  when any file in a mod's folder changes it compiles the new version and swaps it in (a mod that fails to compile
  keeps the old one running). New folders load, deleted ones unload.
- `game/mods/settings/` — the Mods tab (`mod.gd`) and shared settings file helper (`cfg.gd`). A mod adds options by
  defining `build_settings(ui, box)`; `ui.check/option/spin/label` build the controls.
- `game/mods/base/mod.gd` — the base mod and template. Contract: optional `var loader`, optional `mod_unload()` that
  undoes your changes; cope with loading mid-game. Player settings belong in `user://` (`%APPDATA%\Karrot Games\Clicky
  Islands`), since `mods/` is replaced on every update.

## Development

- `./deploy.sh [--log]` — hot-deploys `game/` to the Deck over SSH (address in `deck.env`). The running game reloads
  the changed mods within a second; only the first install or an `override.cfg` change needs a restart.
- `install.ps1 [-Uninstall]` — same for the PC install (run from PowerShell; safe while the game runs).
- `decompile.ps1` — recovers the game's project into `decomp/` (git-ignored) with GDRE.
- Release: push a tag `vX.Y.Z`; CI zips `game/` as `ClickyIslandsMods-X.Y.Z.zip` (layout `game-root`), and
  DeckyModManager picks it up.

Game autoloads (globals in mods): GodotSteam, GameSettings, SaveManager, GameUtils, GameResources, GameScenes, Game,
GameState, Buffs, SignalBus, AudioManager, ParticlesManager, SkillsStore, ArtifactStore, Global, Console, GameConsole,
TutorialsManager, AchievementsStore, StatsHistory, ..., KeybindsManager, CursorHandler, BeatManager.
