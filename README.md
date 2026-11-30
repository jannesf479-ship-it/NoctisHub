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

One window in a single blue hue: every surface, border and label is a shade of the
same colour, so there is no white, no grey and no black anywhere. The hue, the
text colour and the size are all adjustable in Settings, and the same window runs
on a desktop monitor and on a phone:

| Tab | Contents |
| --- | --- |
| **Home** | build info, executor, place id, quick actions, about |
| **Player** | flight, noclip, infinite jump, walk speed, jump power, gravity, anti-AFK, fullbright, 3D-render toggle, kick-rejoin, teleports |
| **Game** | the module for the current place, or a "not supported" card |
| **Games** | searchable list of every supported place, one click to join |
| **Tools** | dumper: modes, per-section toggles, full-game scan |
| **Settings** | preset, GUI colour, text colour, UI scale, reload, menu key, persistence, config reset |

On a desktop the window can be dragged by its header anywhere, minimised to a
small pill (text
only — there is no image icon anywhere in the UI) and reopened with `RightShift`.
On a phone it fills the screen, the tab strip scrolls sideways under your thumb,
and the same pill is one tap away.

The palette is derived, not hand-picked per widget: you choose one accent colour
and `ui.lua` builds the whole ramp from its hue (deep blue window → lighter cards
→ pale ice-blue text). A *colour picker* in Settings gives you the saturation and
value square, the hue strip and a hex field for both the GUI colour and the text
colour; the four presets (Azure, Ocean, Indigo, Ice) are just starting points.

The look is deliberately flat: one radius, one hairline stroke per box, no glow
and no sweeping highlights — only the things you touch animate.

### Responsive by construction

Every measurement is authored in *design units* inside a root frame that carries
one `UIScale`. That single number is the whole scaling story, and it is derived
from the viewport instead of being hard-coded:

| | desktop / console | phone / tablet |
| --- | --- | --- |
| layout | sidebar on the left, floating 1000×660 window | fullscreen window, tab strip on top, action bar at the bottom |
| scale | `clamp(min(vpX/1280, vpY/720), 0.75, 1.35)` | `clamp(vpY/380, 0.85, 1.20)` |
| tabs | vertical list in the sidebar | horizontally scrolling chips |
| rows | 42 units | 46–48 units |

Sizes are percentage-based where a share of the parent is meant
(`UDim2.new(1, 0, 0, …)` for rows and cards) and offset-based only for borders,
radii and hit areas. Cards, section bodies and wrapped paragraphs use
`AutomaticSize`; scroll pages use `AutomaticCanvasSize` with a zero canvas — the
combination that actually works — so text that renders wider on another device
pushes the card taller instead of being clipped.

Rotating the phone or resizing the window re-derives the scale from
`CurrentCamera.ViewportSize`. *UI scale* in Settings pins a manual value
(0.55–1.6) and saves it; *Auto-fit to this screen* hands control back to the
viewport.

Using it with a thumb is not an afterthought:

- every control listens to `Activated`, which fires for touch, mouse **and**
  gamepad — never to `MouseButton1Click` alone; taps and drags both work on the
  slider and inside the colour picker
- every tappable row is at least 44 design units tall (≈44 real pixels at phone
  scale), and the drag strips are a full row high
- the ScreenGui requests `DeviceSafeInsets`, so notches, rounded corners and the
  home indicator cannot eat the close button
- nothing is hover-only: toasts, the tab strip and the minimised pill are all
  reachable by tap, and hover effects are switched off entirely on touch so a tap
  cannot leave a row stuck in its "hovered" look
- `getgenv().NoctisHubForceMobile = true` forces the touch layout, which is how
  it gets tested without a phone

Animation stays on the things you touch: the window grows in, sections fade in
stagger order, buttons ripple, toggles spring, the slider knob follows your
finger, and toasts slide in with a timer bar. No sheen, no drifting gradients.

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

The `X` in the header does a full teardown (there is no separate unload button):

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

The 65 modules under `src/games/` were audited in this change:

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

**1.5.11 — every setting is saved, including the ones you switch off**

- the Player tab used to keep only a handful of values: Flight, Noclip, Infinite
  jump, Anti AFK, Fullbright, Walk speed, Jump power and Gravity were gone after
  the next load. All of them are stored now, and their **off** state is stored
  too, so a feature you disabled stays disabled
- restoring is automatic: toggles hand their callback the stored value when they
  are created, so Flight/Noclip/Anti AFK/Fullbright/Hide 3D/Rejoin come back on
  their own, and the sliders (walk speed, jump power, gravity) are applied once
  after the window is built and again on every respawn
- the window position is written when you drop it (and the pill position too) and
  put back on the next load
- `saveConfig` now says something when the executor cannot write
  `NoctisHub/Config.json` instead of losing the settings silently, `Noctis.save`
  is exposed for a forced write, and the unload routine writes one last time
- `DEFAULTS` grew: `flight`, `noclip`, `infinite_jump`, `anti_afk`, `fullbright`
  plus the keys that were already there, so "reset saved settings" gives a clean,
  fully populated config

**1.5.10 — auto throw and auto train rebuilt around real input (120219252362013)**

- the throw used to be `mouse1press`/`mouse1release` only. Plenty of executors do
  not expose those, so nothing happened. Input is now tried in layers and the
  first one that does not error wins: `VirtualInputManager` mouse button events,
  then `mouse1press`/`mouse1release`, then `mouse1click`. The button-up is always
  sent with the backend that pressed
- the click no longer lands blindly on the cursor: the module first looks for the
  game's own throw button in `PlayerGui` (keywords `throw,werfen,yeet`), clicks
  its centre, and only falls back to a click point — a textbox in screen pixels,
  empty = centre of the viewport
- the cycle line under the stats shows what the loop is doing right now
  (`throw`, `waiting for the throw`, `idle`) and which input backend is in use,
  so a dead loop is visible instead of silent
- auto train is rebuilt on the same throwing core: go to the spot (teleport or
  walk), throw, wait for `Throw_MeterRevealed`, repeat — and the wait now gives up
  after 2 s when `Throw_MeterStarted` never arrives, instead of sitting out the
  full timeout
- the console reports input backend, how many throw buttons were found and
  whether the place exposes the throw events when the toggles go on
- one-shot buttons run on their own thread, so "Throw once" and "Buy once now"
  cannot stall the widget callback
- new settings: `preferButton`, `throwKeywords`, `clickPoint`

**1.5.9 — auto train waits for the throw, teleport or walk to the spot (120219252362013)**

- the throw loop is now one cycle per throw: go to the spot, throw, then wait until
  the game itself reports the throw as finished before the next one. That signal
  is `Throw_MeterRevealed` (and `Throw_SuperGranted`), both server-to-client, so
  the module only listens; a "max wait" textbox (default 10 s) keeps it moving if
  the answer never comes, and if the place has neither event the old fixed pause
  is used instead
- "How to get there" dropdown: **Teleport** keeps the CFrame jump, **Walk** sends
  `Humanoid:MoveTo` until the character is within 3 studs of the spot, with a walk
  timeout (default 20 s) and a stop call once it arrives
- the toggle is now "Go to the throw spot first" and the button "Go to the throw
  spot now"; both follow the selected mode
- new settings: `moveMode`, `throwWait`, `arriveTimeout` (old `teleportThrow` is
  still understood)

**1.5.8 — auto throw teleports to the throw spot first (120219252362013)**

- the throw loop now walks the character to a saved spot before every throw, so
  auto train works from wherever you are: default `0, 5.539999485015869, -45`,
  editable in a textbox, switchable off, plus a "Teleport to the throw spot now"
  button
- the typed spot is stored verbatim: Roblox prints floats with 14 digits, and
  reformatting would have rounded the y of a saved CFrame
- a spot that is not three numbers is rejected with a console note instead of
  moving the character somewhere random; facing is kept, and if the character
  has no `HumanoidRootPart` yet the teleport just waits for the next attempt
- the spot and the toggle are saved per place like every other setting

**1.5.7 — auto train, a 20 throw limit and auto buy best (120219252362013)**

- "Auto train" is one master switch for the throw loop: it throws, claims the
  training bonus and keeps the best base skin in a single pass
- the throw loop now stops after 20 throws by default: the counter is visible in
  the status row (`Throws 20/20`), the limit is a textbox (`0` = unlimited) and
  "Reset throw counter" starts the next run
- "Auto buy best": the dump has no buy remote we can trust, so the default route
  is the game's own shop GUI — the module finds the buttons whose text matches
  the keyword list (default `buy,upgrade,purchase,unlock`), moves the real mouse
  onto the bottom-most match (shop lists normally climb in price) and clicks it.
  Type a remote name in the optional box and it is fired instead, still
  throttled to 0.35 s and still without arguments
- auto buy waits while the hub is open, for the same reason the throw loop does:
  a click that lands on the window only toggles a widget
- new settings, all saved per place: auto train, throw limit, buy keywords, buy
  remote and buy delay

**1.5.6 — a module for the throw trainer place (120219252362013)**

- new game module `src/games/120219252362013.lua`, listed as "Ugc (throw trainer)":
  one live line with money, income per second, best income, throw power, the cash
  multiplier, the plot index and the equipped base skin
- auto throw replays your own mouse press with an adjustable hold and pause, and
  it waits while the hub is open — a click that lands on this window would only
  toggle a button, never fill the meter
- auto equip best base skin walks the skins you own (or a settable id range) and
  keeps the one the game scores highest through `BaseSkinCashMultiplier`, then
  puts the old skin back when nothing beats it
- auto claim for the training bonus with its own delay, plus one-shot claims for
  the training bonus and the ring rush reward
- the server-to-client events (`Throw_*`, `Training_Bonus`, `RingRush_Reward`,
  `Notify`, `Shop_*`) are only ever received; `Dev_Action` and `AdminAbuse_*` are
  blocked, and every remote call is throttled to 0.35 s per remote
- settings (auto throw, hold, pause, skin range, bonus delay) are saved per place

**1.5.5 — a module for the keycap merge place (113823901734705)**

- new game module `src/games/113823901734705.lua`, listed as "Ugc (keycap merge)":
  one live line with keycaps, money, buy tier, balls, chests on the map, the next
  chest drop, the daily streak and whether a piñata is up
- auto claim for the daily reward, offline earnings, chests that are actually
  lying on the map and piñata hits, an optional auto rebirth with its own delay,
  and a paced index-reward claim over a from/to range — plus one-shot buttons for
  the gem upgrade, the keycap ball pickup, go home and a plinko drop
- the daily loop is latched on the game's own `DailyClaimedToday` flag and a chest
  is claimed once per model, so neither loop repeats a call the server has already
  answered
- `ChestUnlock` is the Robux purchase and is never fired; `AdminCommand`,
  `FilmCommand`, `AnalyticsPing`, `NiteTrack`, `NiteDataRemote` and
  `ExperienceRestart` are never fired either
- the module was written from the place's dump, so the claim remotes are fired
  without arguments and the server stays the judge of what is allowed
- every toggle is saved per place id, so the next visit starts where the last one
  left off

**1.5.4 — dragging that keeps up, a patient failure panel, a draggable pill**

- fixed: dragging felt laggy because the window's `Position` was rewritten from
  every mouse-move event — a 1000 Hz mouse meant a thousand property writes and a
  thousand re-layouts per second. The pointer now only records where the window
  *should* be, and one `RenderStepped` step per frame moves it, rounded to whole
  pixels. Fifty events inside one frame cost exactly one write, and the window
  still travels exactly as far as the pointer (the test counts the writes)
- fixed: the "NoctisHub could not start" panel appeared while the hub was still
  loading — a slow executor or a spurious module error was enough. Module warnings
  no longer raise it: a failed boot now drops its half-built window, retries twice
  in the background without saying anything, and only if the hub is *still* down
  15 s after the failure does it show the message. A boot that recovers inside
  that window never shows the panel at all
- the fetch retries five times with a growing pause instead of three quick tries,
  so a slow connection is a slow load rather than a failure
- fixed: two loader runs at the same time could both finish and leave two
  windows. Each ScreenGui the UI creates is registered in `getgenv().NoctisHubGuis`
  (a hidden folder can change between executes, so the name lookup alone was not
  enough), every boot clears that list, and a boot that discovers a newer run
  started while it was downloading stands down instead of fighting for the screen
- the minimised pill is now draggable too, with the same frame-limited maths; a
  tap (under 2 units of movement) still restores the window, a drag does not
- the ambient pulse skips its per-frame work while a drag is in progress, so
  nothing else writes to the window in the frame the drag owns

**1.5.3 — one hub at a time, and Retry tidies up after itself**

- fixed: retrying after a failed boot could leave the failure notice on screen
  next to a fresh window, and repeated failures stacked a second notice panel on
  top of the first. There is exactly one notice now: a new one replaces the old
- fixed: a boot that died half way through could leave its ScreenGui behind, so
  the next run showed two hubs. The loader now removes any `NoctisHub` ScreenGui
  it finds (gethui, then CoreGui, then PlayerGui) before it builds anything, and
  a failed boot clears the half-built window before it shows the notice
- *Retry* closes its own notice first, and cannot start twice from a double
  click (a latch in the retry path plus a 0.25 s debounce on the notice buttons)
- notice buttons use `Activated` (touch, mouse, gamepad) instead of
  `MouseButton1Click` alone, so Retry also works on a phone

**1.5.2 — drag that goes where your mouse goes, a calmer press effect, X only**

- fixed: dragging the window snapped it by half its size on the first pixel,
  because the frame was anchored at 0.5,0.5 while the drag maths worked from its
  top-left `AbsolutePosition`. The window is now anchored 0,0 and is positioned
  from its own size; dragging moves it exactly as far as the pointer moved and
  cannot push it off screen
- dragging starts from a dedicated header handle (everything left of the window
  controls), so pressing minimise or close never nudges the window
- new press feedback for buttons, header controls and tab chips: a short
  colour flash inside the row plus a 1.5 % dip, all clipped to the row. The old
  effect grew a bright rectangle past the button and over the neighbouring card
- removed the *Unload NoctisHub* button from the sidebar and from Settings; the
  `X` in the header is the single exit and performs the full teardown
- fixed: unloading from the X cancelled its own thread half way through, which
  could leave the GUI behind. The unload now skips the running thread
- touch: hover effects are no longer attached, so a tapped row does not stay lit

**1.5.1 — rounded panels and a close button you can actually hit**

- fixed: on desktop the sidebar and the content panel were sized with the height
  that had already been subtracted for the top bar, so both collapsed into a
  thin strip; the panels now use the space below the header
- fixed: the version chip sat on top of the minimise button; it now reserves the
  width the two header controls need before it is placed
- fixed: the close button could end up half outside the window — 1.4.0 mixed
  double-scaled frame sizes with single-scaled insets, so a 28 unit button
  overflowed the edge by 16. Positions are now derived from the button size, so
  it cannot be clipped, and the window itself is sized in plain design units
- the close button is bigger (30 units desktop, 44 touch), opaque, stroked and
  labelled `X`; minimise sits to its left with a real gap
- every surface is a rounded panel now: 18 unit window radius, and the sidebar,
  content area, tab strip and touch action bar are 14 unit panels inset by 8
  units; the header sits straight on the window gradient instead of adding
  another full-width band

**1.5.0 — responsive rebuild (mobile + PC)**

- `ui.lua` was rewritten from scratch around how Roblox UI actually scales: a
  root frame in design units plus one `UIScale` whose value comes from the
  viewport, instead of a fixed design height that shrank small screens into
  unreadable text
- two layouts from the same code: sidebar + floating window on desktop, and on
  touch a fullscreen window with a horizontally scrolling tab strip and an
  action bar at the bottom holding *Unload*
- touch first: `Activated` (touch + mouse + gamepad) instead of
  `MouseButton1Click`, 44-unit minimum tap targets, full-row drag strips for the
  slider and colour picker, one extra point of type on phone scale
- layout is content-driven: `AutomaticSize` cards and `AutomaticCanvasSize`
  scroll pages, so nothing clips when fonts render wider; dropdown and colour
  picker popovers clamp themselves inside the screen on all four edges
- device safe insets (`ScreenInsets`) so notches and rounded corners do not
  swallow the close button; minimised pill is tappable on touch
- Settings → Interface: scale slider now 0.55–1.6 plus *Auto-fit to this screen*,
  and a note that says which layout you are in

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
