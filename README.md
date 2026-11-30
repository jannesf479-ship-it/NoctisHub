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

A single 760×540 glass window in one blue hue: every surface, border and label is
a shade of the same colour, so there is no white, no grey and no black anywhere.
The hue, the text colour and the size are all adjustable in Settings:

| Tab | Contents |
| --- | --- |
| **Home** | build info, executor, place id, quick actions, about |
| **Player** | flight, noclip, infinite jump, walk speed, jump power, gravity, anti-AFK, fullbright, 3D-render toggle, kick-rejoin, teleports |
| **Game** | the module for the current place, or a "not supported" card |
| **Games** | searchable list of every supported place, one click to join |
| **Tools** | dumper: modes, per-section toggles, full-game scan |
| **Settings** | preset, GUI colour, text colour, UI scale, reload, menu key, persistence, config reset, unload |

The window can be dragged anywhere, minimised to a small glass pill (text only —
there is no image icon anywhere in the UI), and reopened with `RightShift`.

The palette is derived, not hand-picked per widget: you choose one accent colour
and `ui.lua` builds the whole ramp from its hue (deep blue window → lighter cards
→ pale ice-blue text). A *colour picker* in Settings gives you the saturation and
value square, the hue strip and a hex field for both the GUI colour and the text
colour; the four presets (Azure, Ocean, Indigo, Ice) are just starting points.

The look is deliberately flat: one radius, one hairline stroke per box, no glow
and no sweeping highlights — only the things you touch animate.

Sizing is resolution independent: every measurement is authored against a 900px
design height and then scaled into a root frame with a `UIScale`, which never
shrinks below 1.0 — so type stays readable on a 720p laptop instead of turning
into 10px smudge. *UI scale* in Settings adjusts it live (1.0–1.5) and is saved.

Every control is animated: the window grows in, tabs slide sideways with their
sections fading in stagger order, buttons ripple and lift, toggles spring, the
slider knob follows the pointer, a light sheen sweeps across the window, the
background gradient drifts, and toasts slide in with a timer bar.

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

The dumper walks the live game and writes one plain-text report. Four modes pick
depth and budget; every section can be flipped on or off on top of the mode:

| Mode | What it scans |
| --- | --- |
| **Quick** | counts, remotes, prompts — the "what does this game use" pass |
| **Standard** | adds the workspace tree, tools, players and your own values |
| **Full** | adds `ReplicatedStorage`, scripts, guis, click detectors, services |
| **Everything** | unlimited depth, attributes on every instance, lighting, everything above |

What lands in the file:

- header: place, job id, executor, mode, timestamp
- summary: instances, parts, models, remotes, prompts, scripts, players, values
- **workspace** — the real instance tree with class names, `ValueBase` values,
  prompt text, part sizes and attributes
- **ReplicatedStorage** — the same tree, where the remotes usually live
- **remotes** — every `RemoteEvent`, `RemoteFunction` and `UnreliableRemoteEvent`
  (plus bindables), grouped by parent folder
- **prompts / click detectors** — action text, hold time, reach, enabled state
- **scripts** — every `Script`, `LocalScript` and `ModuleScript` path
- **PlayerGui / CoreGui**, **players** (name, id, team, distance, ping),
  **your values**, **tools**, **lighting**, **service tree**

Output is written to `NoctisHub/dumps/<placeId>.txt` and copied to your
clipboard; the console only gets a one-line summary. Long scans run off the UI
thread, so the window keeps responding while it walks a 50k-instance map.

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
7. deletes any `NoctisHub/blocked_<placeId>.flag` left by an older build

**Nothing is blocked.** Unload leaves no flag file, no per-place ban and no
locked global behind — paste the loader again and the hub is simply back. The
only thing it removes is the auto-execute entry it created itself.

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
    "menu_key": "RightShift",
    "ui_theme": "Azure",
    "ui_accent": "#40A0FF",
    "ui_text": "",
    "ui_scale": 1.2,
    "dump_mode": "Standard",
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
  and the teleport half of the unload is skipped, everything else works.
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

NoctisHub is derived from **BrainrotPolice** by esore/vaehz, published under the
Apache License 2.0 at
`github.com/idkgorapeme/Roblox`. The GUI, dumper, loader and the per-game cleanup
in this repository are new work; the upstream project's licence terms still apply
to the parts that came from it.

This is automation software for Roblox experiences. Using it may violate the
terms of the games it targets and can get your account banned. Use it on an
account you do not care about.

---

## Changelog

**1.4.0 — minimal flat pass**

- fixed: a dark *text colour* pick made every label invisible (the palette lifts
  a stored text colour until it is readable, and the picker snaps back to the
  readable version instead of saving black)
- fixed: *Preset* showed `none` when `Config.json` still held an old theme name;
  unknown presets now fall back to Azure
- flat design pass: one radius (12 for cards, 10 for rows), one 1px hairline for
  every box, no outer glow, no sweeping sheen, no stacked gradients, no accent
  bars on buttons; headlines are solid text again
- every interactive row (button, toggle, slider, textbox, dropdown, colour
  picker) now shares the same `UICorner` + `UIStroke` treatment

**1.3.0 — one blue hue and a colour picker**

- palette rewritten: the window is a single hue now — deep blue surfaces, lighter
  cards, ice-blue text. No white, no grey, no black anywhere
- new `Section:ColorPicker` widget: saturation/value square, hue strip, hex input,
  live preview swatch
- Settings → *Appearance*: preset dropdown, GUI colour picker, text colour picker,
  apply-and-reload and a reset to the default blue; both colours are stored in
  `Config.json`
- presets Azure (default), Ocean, Indigo, Ice

**1.2.0 — unload no longer blocks anything**

- removed the per-place block file completely: unloading tears the session down
  and stops there, running the loader again just works
- leftover `blocked_*.flag` files from older builds are deleted automatically
- the *Block auto-execute* setting and its notice panel are gone

**1.1.1 — the hub never fails silently**

- any failed start (fetch, compile, window build) shows the error on screen and
  writes `NoctisHub/last_error.txt`, instead of only a console line
- every fetch retries three times with a delay before giving up
- the dumper module is no longer fetched during boot; it loads when Tools needs
  it, so one slow request cannot hold up the window
- the window survives a nil `workspace.CurrentCamera` and re-binds when the
  camera appears

**1.1.0 — daylight UI and a real dumper**

- GUI rebuilt again: every size now derived from a 900px design height behind a
  `UIScale` (never below 1.0), so type and spacing stay proportional and legible
  at any resolution; window 760×540
- theme controls plus a live *UI scale* slider and a *Reload UI* button that
  restarts the hub in place
- new motion: window grow-in, staggered section fades, tab slides, ripples,
  spring toggles, swept sheen, drifting gradients, toasts with timer bars
- dumper rewritten: full-game scan (workspace tree, `ReplicatedStorage`, GUI,
  services, scripts, attributes, lighting) with four modes — Quick / Standard /
  Full / Everything — and per-section toggles
- text handling: labels truncate instead of squashing, wrapped paragraphs get
  the height they actually need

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
