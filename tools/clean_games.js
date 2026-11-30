#!/usr/bin/env node
/*
    tools/clean_games.js

    Strips developer-only entries from every game module and prunes the helper
    functions that only existed to feed them.

    Removed:
      * section blocks whose heading is a dev heading (Diagnostics, Manual
        remote tool, Manual Action, Tables, ...)
      * individual widgets whose label is a dev label (Dump Remotes, Show Stats,
        Log Remote Traffic, Copy Last Report, Test Attack Once, ...)
      * local functions that nothing references any more

    Kept: anything a player can actually use. The keep-list below protects the
    handful of names that contain a dev word but are real features.

    usage: node tools/clean_games.js [--dry]
*/

const fs = require('fs');
const path = require('path');
const luaparse = require(process.env.LUAPARSE || 'luaparse');

const GAMES_DIR = path.join(__dirname, '..', 'src', 'games');
const DRY = process.argv.includes('--dry');

const DEV = /(diagnost|debug|\blog\b|\blogs\b|logger|\bdump\b|\bremote|traffic|payload|report|inspector|\bstats?\b|list tables|scan plan|scan status|scan lot|under mouse|watch nearby|\btest\b|manual remote|manual action|fire action)/i;

const KEEP = [
  /only empty tables/i,
  /sit at best table/i,
  /auto manual pump/i,
  /cheapest worker stat/i,
  /max remotes/i,
  /remote farm/i,
];

const WIDGETS = new Set(['Button', 'Toggle', 'Label', 'Textbox', 'Dropdown', 'Slider', 'Keybind']);

// Luau allows a bare `continue` statement, luaparse does not. Swap it for
// `do end  ` - exactly eight characters, so every range luaparse reports still
// points at the right place in the original file.
function sanitize(src) {
  const out = src.split('');
  const n = src.length;
  let i = 0;

  const longBracket = (at) => {
    if (src[at] !== '[') return 0;
    let j = at + 1;
    let eq = 0;
    while (src[j] === '=') { eq += 1; j += 1; }
    if (src[j] !== '[') return 0;
    return j - at + 1; // includes both brackets
  };

  while (i < n) {
    const c = src[i];

    if (c === '-' && src[i + 1] === '-') {
      const eq = longBracket(i + 2);
      if (eq) {
        const close = src.indexOf(']' + '='.repeat(eq - 2) + ']', i + 2 + eq);
        i = close === -1 ? n : close + eq;
      } else {
        const nl = src.indexOf('\n', i);
        i = nl === -1 ? n : nl;
      }
      continue;
    }

    if (c === '"' || c === "'") {
      const quote = c;
      i += 1;
      while (i < n) {
        if (src[i] === '\\') { i += 2; continue; }
        if (src[i] === quote) { i += 1; break; }
        i += 1;
      }
      continue;
    }

    const lb = longBracket(i);
    if (lb) {
      const close = src.indexOf(']' + '='.repeat(lb - 2) + ']', i + lb);
      i = close === -1 ? n : close + lb;
      continue;
    }

    if (src.startsWith('continue', i)
      && !/[A-Za-z0-9_]/.test(src[i - 1] || '')
      && !/[A-Za-z0-9_]/.test(src[i + 8] || '')) {
      const swap = 'do end';
      for (let k = 0; k < 8; k += 1) out[i + k] = k < swap.length ? swap[k] : ' ';
      i += 8;
      continue;
    }

    i += 1;
  }

  return out.join('');
}

function parse(src) {
  return luaparse.parse(sanitize(src), { luaVersion: '5.3', locations: true, ranges: true, comments: false });
}

function walk(node, fn) {
  if (!node || typeof node !== 'object') return;
  if (Array.isArray(node)) { node.forEach((n) => walk(n, fn)); return; }
  if (node.type) fn(node);
  for (const key of Object.keys(node)) {
    if (key === 'type' || key === 'loc' || key === 'range') continue;
    walk(node[key], fn);
  }
}

function stringValue(node) {
  if (node.value != null) return node.value;
  const raw = node.raw || '';
  if (raw[0] === '"' || raw[0] === "'") {
    return raw.slice(1, -1).replace(/\\(.)/g, (m, c) => (c === 'n' ? '\n' : c === 't' ? '\t' : c));
  }
  return raw;
}

function widgetCalls(ast) {
  const out = [];
  walk(ast, (node) => {
    if (node.type !== 'CallExpression') return;
    const callee = node.callee || node.base;
    const args = node.arguments || (node.callee && node.callee.arguments);
    if (!callee || callee.type !== 'MemberExpression' || !args) return;
    const obj = callee.base || callee.object;
    const prop = callee.identifier || callee.property;
    if (!obj || obj.type !== 'Identifier' || obj.name !== 'elements') return;
    if (!prop || prop.type !== 'Identifier' || !WIDGETS.has(prop.name)) return;
    const first = args[0];
    if (!first || first.type !== 'StringLiteral') return;
    out.push({
      kind: prop.name,
      name: stringValue(first),
      start: node.range[0],
      end: node.range[1],
      line: node.loc.start.line,
    });
  });
  return out.sort((a, b) => a.start - b.start);
}

function isDevLabel(name) {
  for (const keep of KEEP) if (keep.test(name)) return false;
  return DEV.test(name);
}

// a heading is a short label without a trailing full stop
function isHeading(stmt) {
  if (stmt.kind !== 'Label') return false;
  const text = stmt.name.trim();
  if (text.length > 60) return false;
  if (text.endsWith('.')) return false;
  return true;
}

// a dev block that runs to the end of the file must stop before the module
// function's own closing `end`, or the module stops compiling
function moduleLimit(ast) {
  const body = ast.body || [];
  for (let i = body.length - 1; i >= 0; i -= 1) {
    const stmt = body[i];
    if (stmt.type !== 'ReturnStatement' || !stmt.arguments || !stmt.arguments[0]) continue;
    const fn = stmt.arguments[0];
    if (fn.type !== 'FunctionDeclaration') continue;
    return Math.max(fn.range[0], fn.range[1] - 'end'.length);
  }
  return null;
}

function planRemovals(statements, limit, srcLength) {
  const removals = [];
  const headings = statements.filter(isHeading);
  const end = Math.min(limit || srcLength, srcLength);

  headings.forEach((head, index) => {
    if (!isDevLabel(head.name)) return;

    const next = headings[index + 1];
    const boundary = next ? Math.min(next.start, end) : end;

    // stop after the last widget in the block: code that follows a dev section
    // (event wiring, state setup) is not ours to delete
    let blockEnd = head.end;
    for (const stmt of statements) {
      if (stmt.start >= head.end && stmt.start < boundary && stmt.end > blockEnd) {
        blockEnd = stmt.end;
      }
    }

    removals.push({ start: head.start, end: blockEnd, why: 'dev block: ' + head.name });
  });

  const covered = (pos) => removals.some((r) => pos >= r.start && pos < r.end);

  for (const stmt of statements) {
    if (stmt.kind === 'Label' && isHeading(stmt)) continue;
    if (covered(stmt.start)) continue;
    if (isDevLabel(stmt.name)) {
      removals.push({ start: stmt.start, end: stmt.end, why: 'dev widget: ' + stmt.name });
    }
  }

  return removals;
}

function expandToComments(src, start) {
  // pull in the comment lines that sit directly above a removed statement
  let pos = start;
  for (;;) {
    const lineStart = src.lastIndexOf('\n', pos - 2) + 1;
    if (lineStart >= pos) break;
    const line = src.slice(lineStart, pos).trim();
    if (line === '' || line.startsWith('--')) {
      pos = lineStart;
      if (line === '' && src.slice(lineStart - 1, lineStart) === '\n') {
        // keep swallowing blank lines only while comments follow
        const prevStart = src.lastIndexOf('\n', lineStart - 2) + 1;
        const prev = src.slice(prevStart, lineStart).trim();
        if (!prev.startsWith('--')) break;
      }
      continue;
    }
    break;
  }
  return pos;
}

function applyRemovals(src, removals) {
  const sorted = removals.slice().sort((a, b) => b.start - a.start);
  let out = src;
  const applied = [];
  const skipped = [];

  for (const r of sorted) {
    const start = expandToComments(out, r.start);
    const next = out.slice(0, start) + out.slice(r.end);

    // a single bad range must never take the whole file down with it
    let valid = true;
    try {
      parse(next);
    } catch (e) {
      valid = false;
    }

    if (valid) {
      out = next;
      applied.push(r);
    } else {
      skipped.push(r);
    }
  }

  out = out.replace(/[ \t]+$/gm, '');
  out = out.replace(/\n{3,}/g, '\n\n');
  return { src: out, applied, skipped };
}

function unusedFunctions(src) {
  const ast = parse(src);
  const declared = [];
  const refs = new Map();

  walk(ast, (node) => {
    if (node.type === 'FunctionDeclaration' && node.isLocal) {
      declared.push({ name: node.identifier.name, start: node.range[0], end: node.range[1], line: node.loc.start.line });
    }
    if (node.type === 'LocalStatement') {
      for (const v of node.variables) {
        const init = node.init[0];
        if (v.type === 'Identifier' && init && init.type === 'FunctionExpression' && node.init.length === 1) {
          declared.push({ name: v.name, start: node.range[0], end: node.range[1], line: node.loc.start.line });
        }
      }
    }
    if (node.type === 'Identifier') {
      refs.set(node.name, (refs.get(node.name) || 0) + 1);
    }
  });

  return declared.filter((decl) => {
    const ast2 = parse(src);
    let count = 0;
    walk(ast2, (node) => {
      if (node.type === 'Identifier' && node.name === decl.name) count += 1;
    });
    // one reference = the declaration itself
    return count <= 1;
  });
}

function cleanFile(file) {
  const original = fs.readFileSync(file, 'utf8');
  let src = original;
  const report = { file: path.basename(file), removed: [], skipped: [] };

  const tryParse = (text) => {
    try { return { ast: parse(text) }; } catch (e) { return { error: e.message }; }
  };

  // first parse: if the file is not valid to begin with, leave it alone
  const initial = tryParse(src);
  if (initial.error) {
    report.error = 'parse failed: ' + initial.error;
    return report;
  }

  for (let pass = 0; pass < 3; pass += 1) {
    const parsed = tryParse(src);
    if (parsed.error) {
      report.error = 'broke syntax, left untouched: ' + parsed.error;
      return report;
    }

    const statements = widgetCalls(parsed.ast);
    const removals = planRemovals(statements, moduleLimit(parsed.ast), src.length);

    if (removals.length) {
      const result = applyRemovals(src, removals);
      result.applied.forEach((r) => report.removed.push(r.why));
      result.skipped.forEach((r) => report.skipped.push(r.why));
      if (result.src === src) break;
      src = result.src;
      continue; // re-plan against the cleaned source
    }

    const dead = unusedFunctions(src);
    if (!dead.length) break;

    const result = applyRemovals(src, dead.map((d) => ({ start: d.start, end: d.end, why: 'dead helper: ' + d.name })));
    if (result.src === src) break;
    result.applied.forEach((r) => report.removed.push(r.why));
    result.skipped.forEach((r) => report.skipped.push(r.why));
    src = result.src;
  }

  if (src !== original && !DRY) fs.writeFileSync(file, src);
  return report;
}

const files = fs.readdirSync(GAMES_DIR).filter((f) => f.endsWith('.lua')).sort();
let total = 0;
let changed = 0;
const errors = [];

for (const f of files) {
  const report = cleanFile(path.join(GAMES_DIR, f));
  if (report.error) {
    errors.push(report.file + ': ' + report.error);
    continue;
  }
  if (report.removed.length) {
    changed += 1;
    total += report.removed.length;
    console.log('\n' + report.file);
    report.removed.forEach((r) => console.log('  - ' + r));
    report.skipped.forEach((r) => console.log('  ! skipped (would break syntax): ' + r));
  }
}

console.log(`\n${DRY ? '[dry run] ' : ''}${changed} files touched, ${total} entries removed`);
if (errors.length) {
  console.log('\nERRORS:');
  errors.forEach((e) => console.log('  ' + e));
  process.exit(1);
}
