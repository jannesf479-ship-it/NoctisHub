# tools

Maintenance scripts. They are not loaded by the hub at runtime.

## clean_games.js

Strips developer-only entries from `src/games/*.lua` and prunes the helper
functions that only fed them:

- removes section blocks whose heading is a dev heading (Diagnostics, Manual
  remote tool, Manual Action, Tables, ...)
- removes single widgets whose label is a dev label (Dump Remotes, Show Stats,
  Log Remote Traffic, Copy Last Report, ...)
- prunes local functions nothing references any more
- never writes a file that stops compiling: each deletion is re-parsed first

```bash
npm install luaparse            # or point LUAPARSE at an existing copy
node tools/clean_games.js --dry # report only
node tools/clean_games.js       # rewrite the modules
```

Keep-list: names that contain a dev word but are real features (for example
"Only empty tables", "Sit At Best Table", "Max Remotes / sec") are protected at
the top of the script.

## Syntax check

Any Lua 5.3 parser works, but the modules use Luau's `continue`, so translate it
first (`continue` → `do end`). The cleanup script does this internally.
