# NoctisHub

A liquid-blue Roblox script hub with a hand-written GUI, a small set of honest
tools, and per-game modules for the places this account actually plays.

No imported UI assets, no third-party libraries, no ads, no invite links.
The roster is **closed on purpose**: only the developer adds games.

```lua
loadstring(game:HttpGet("https://raw.githubusercontent.com/jannesf479-ship-it/NoctisHub/main/src/init.lua"))()
```

---

## What it looks like

A single 664×456 glass window, dark navy with drifting blue gradients:

| Tab | Contents |
| --- | --- |
| **Home** | build info, executor, place id, quick actions, about |
| **Player** | flight, noclip, infinite jump, walk speed, jump power, gravity, anti-AFK, fullbright, 3D-render toggle, kick-rejoin, teleports |
| **Game** | the module for the current place, or a "not supported" card |
| **Games** | searchable list of every supported place, one click to join |
| **Tools** | dumper: remotes, prompts, tools, your values |
| **Settings** | menu key, persistence, auto-execute block, config reset, unload |

The window can be dragged anywhere, minimised to a small glass pill (text only —
there is no image icon anywhere in the UI), and reopened with `RightShift`.

Every control is animated: buttons ripple, toggles slide, sliders track the
mouse, the window's gradient slowly drifts so the blue looks liquid rather than
flat.

---

## Features

### Universal (works in any place)

- **Flight** — camera-relative WASD, Space up, LeftCtrl down, adjustable speed,
  survives respawns.
- **Noclip** — clears `CanCollide` on your character every frame.
- **Infinite jump** — re-triggers the jump state on `JumpRequest`.
- **Walk speed / jump power / gravity** — sliders, walk speed re-applied on respawn.
- **Anti-AFK** — keeps you in the server without a macro.
- **Fullbright** — brightness, clock time, ambient and fog; everything restored
  when you switch it off or unload.
- **Hide 3D world** — `Set3dRenderingEnabled(false)` for a big FPS win while farming.
- **Rejoin when kicked** — watches `GuiService.ErrorMessageChanged`.
- **Teleport to spawn**, **copy position**, **copy place id**, **rejoin server**.

### Tools

The dumper is intentionally small. It reports what you actually need to write a
module, grouped and de-duplicated:

- header: place, job id, executor, detail level
- player: name, display name, user id, account age, team
- character: health, walk speed, jump power
- **remotes** — every `RemoteEvent`, `RemoteFunction` and `UnreliableRemoteEvent`
  under `ReplicatedStorage`, grouped by parent folder
- **proximity prompts** — action text, object text, hold duration, enabled state
- **tools** — backpack and equipped
- **your values** — leaderstats and player attributes (Full detail only)

`Compact` / `Standard` / `Full` control how far it walks the tree and how many
entries it lists. Output is written to `NoctisHub/dumps/<placeId>.txt` and copied
to your clipboard; the console only gets a one-line summary.

"Copy path under mouse" raycasts from the cursor and puts the full instance path
on your clipboard — the fastest way to find a part without scrolling a dump.

### Unload (the real one)

`Unload NoctisHub` (sidebar, Settings, or the window's `x`) does a full teardown:

1. cancels every thread the hub spawned, so farm loops stop dead
2. disconnects every signal it connected
3. clears the globals modules rely on (`noctisFly`, `noctisWalk`, …)
4. destroys the ScreenGui
5. restores gravity, lighting, 3D rendering and the paused-notification flag,
   and strips any body movers off your character
6. clears `queue_on_teleport`, so it does not come back after a teleport
7. writes `NoctisHub/blocked_<placeId>.flag`, so the **auto-execute** copy stays
   quiet when you rejoin that place

To allow loading in that place again:

```lua
delfile("NoctisHub/blocked_" .. tostring(game.PlaceId) .. ".flag")
```

The block is per place, so unloading in one game does not disable the hub
everywhere. Turning off *Block auto-execute when unloading* in Settings skips
step 7 while keeping every other part of the teardown.

---

## Project layout

```
src/
  init.lua       loader, shared state, config, unload
  ui.lua         the GUI library (window, tabs, sections, every widget)
  elements.lua   the widget API game modules call
  app.lua        the actual tabs and universal features
  dumper.lua     the report builder
  games.json     the roster: one entry per supported place
  games/
    <placeId>.lua  one module per supported place
notes/           per-game protocol research (mapping notes, not shipped code)
tools/           maintenance scripts (game cleanup, syntax checks)
```

`ui.lua` and `app.lua` are fetched once per session; game modules reuse the
already-loaded widget API through `getgenv().elements` instead of re-downloading
`elements.lua` per module.

---

## Adding a game (developer only)

There is no in-app "add your own module" path any more — no workspace folder
scan, no `FileScripts`, no user script tab. The roster is `src/games.json` and
the code in `src/games/`.

**1. Create `src/games/<placeId>.lua`**

```lua
-- My Game

return function(section, data)
    local elements = getgenv().elements
    local setdata = data[tostring(game.PlaceId)] or {}
    data[tostring(game.PlaceId)] = setdata

    elements:Label("My Game", section)

    elements:Toggle("Auto Collect", section, setdata.collect, function(on)
        setconfig("collect", on)          -- persists under the place id
        getgenv().MyCollect = on
        while getgenv().MyCollect do
            -- do the thing
            task.wait(0.5)
        end
    end)

    elements:Button("Collect once", section, function()
        -- one shot
    end)
end
```

**2. Add it to `src/games.json`**

```json
{ "id": "1234567890", "name": "My Game" }
```

That is the whole registration: if the place id is in `games.json`, the Game tab
loads `src/games/<placeId>.lua`; if it is not, the tab shows a "not supported"
card and the universal features stay available.

### Module API

| Call | Notes |
| --- | --- |
| `elements:Toggle(text, section, default, cb)` | `cb(true/false)`, also fires once on creation |
| `elements:Button(text, section, cb)` | runs on a tracked thread |
| `elements:Label(text, section)` | plain row |
| `elements:Paragraph(text, section)` | wrapped smaller text |
| `elements:Headline(text, section, subtitle)` | gradient title |
| `elements:Divider(section)` | one-pixel rule |
| `elements:Textbox(text, section, default, cb)` | `cb(text)` on focus loss |
| `elements:Dropdown(text, section, options, default, cb, multi)` | `multi=true` → `cb(table)` |
| `elements:Slider(text, section, min, max, default, cb)` | `cb(value)` on release |
| `elements:Keybind(text, section, default, cb)` | `cb(Enum.KeyCode)` |

Helpers available inside a module: `setconfig(key, value)` (writes under the
current place id), `getgitpath("games")`, `gitfetch(url)`.

---

## Config

`NoctisHub/Config.json`

```json
{
  "settings": {
    "persist": false,
    "block_autoexec": true,
    "menu_key": "RightShift",
    "dump_detail": "Standard",
    "dump_services": false,
    "hide_3d": false,
    "rejoin_on_kick": false
  },
  "1234567890": {
    "collect": true
  }
}
```

`settings` is hub-wide; each place id key holds that module's own toggles.
*Reset saved settings* in the Settings tab wipes the file.

---

## Requirements

- An executor with `loadstring`, `game:HttpGet`, `getgenv`, `gethui` (falls back
  to CoreGui, then PlayerGui), `writefile` / `readfile` / `isfile` / `isfolder`.
- `queue_on_teleport` is optional; without it, "Stay loaded after teleporting"
  and the teleport half of the unload block are skipped, everything else works.
- No other dependency. The UI never touches Roblox assets, so it cannot break
  because a model was moderated or renamed.

---

## Notes on the game modules

The 63 modules under `src/games/` were audited in this change:

- every developer/diagnostic entry was removed — diagnostics sections, remote
  loggers, traffic and payload copies, "dump remotes / modules / state",
  manual remote tools, debug toggles, stats read-outs, "test once" buttons
- helper functions that only existed to feed those entries were pruned
- everything a player can actually use stayed: farms, auto-buy, auto-rebirth,
  reward claims, teleports, upgrades
- console prefixes, config paths and body-mover names were rebranded to NoctisHub

`tools/clean_games.js` is the audit script; it parses each module, removes dev
blocks and dead helpers, and refuses to write a file that no longer compiles.

---

## License and credits

Apache-2.0 — see `LICENSE`.

NoctisHub is derived from **BrainrotPolice** by esore/vaehz (Apache-2.0). The
upstream notice is preserved in `NOTICE`; the GUI, dumper, loader and the
per-game cleanup in this repository are new work.

This is automation software for Roblox experiences. Using it may violate the
terms of the games it targets and can get your account banned. Use it on an
account you do not care about.

---

## Changelog

**1.0.0 — NoctisHub rewrite**

- rebranded from BrainrotPolice to NoctisHub throughout (files, globals, config,
  folders, console output)
- new GUI written from scratch in Lua: liquid-blue theme, animated gradients,
  ripples, sliding toggles, floating dropdowns, toast notifications, minimised
  pill without an image icon
- custom-game loading removed: the roster is `src/games.json`, developer only
- working unload: threads, signals, globals, GUI, game state, teleport queue and
  a per-place auto-execute block
- dumper rebuilt around remotes, prompts, tools and your own values
- universal tab gained anti-AFK, fullbright, FPS mode, gravity, kick-rejoin and
  teleports
- 63 game modules cleaned of every debug/diagnostic entry (83 removals) and
  rebranded
```
