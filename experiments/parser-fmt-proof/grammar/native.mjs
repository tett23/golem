// peg-hs parse compiles a grammar without an environment only, so a grammar
// with %env (root ADR 0785, 0787) is parsed with its environment written in
// place: every _env becomes the literal, and nothing else changes. The default
// is the environment of a file whose project declares no delimiter.
import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import { createHash } from 'node:crypto';
import { mkdirSync, readFileSync, writeFileSync } from 'node:fs';
import { basename, join } from 'node:path';

export const undeclared = '(False, False, False)';

export function fixEnvironment(text, environment = undeclared) {
  if (!/^%env /m.test(text)) return text;
  const fixed = text.replace(/^%env \(Bool, Bool, Bool\)$/m, '').replace(/\b_env\b/g, environment);
  assert.doesNotMatch(fixed, /^%env /m, 'the type of the environment changed');
  return fixed;
}

// The arguments are those of peg-hs parse, ending with the grammar and the
// input. The options must set XDG_CACHE_HOME, where the grammar is written.
export function parseNative(args, options, environment = undeclared) {
  const grammar = args.at(-2);
  const text = readFileSync(grammar, 'utf8');
  const fixed = fixEnvironment(text, environment);
  let path = grammar;
  if (fixed !== text) {
    const directory = join(options.env.XDG_CACHE_HOME, 'fixed',
      createHash('sha256').update(fixed).digest('hex').slice(0, 16));
    mkdirSync(directory, { recursive: true });
    path = join(directory, basename(grammar));
    writeFileSync(path, fixed);
  }
  return spawnSync(process.env.PEG_HS ?? 'peg-hs', [...args.slice(0, -2), path, args.at(-1)], options);
}
