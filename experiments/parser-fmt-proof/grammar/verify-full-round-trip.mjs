import assert from 'node:assert/strict';
import { copyFileSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';
import { spawnSync } from 'node:child_process';

const expectedTheorems = [
  'FullRoundTrip.I1_I2_render_round_trip',
  'FullRoundTrip.I2_expr_comment_preserved',
  'FullRoundTrip.I3_expr_format_idempotent',
  'FullRoundTrip.I3_table_format_idempotent',
  'FullRoundTrip.I5_expr_eval_preserved',
  'FullRoundTrip.I6_I8_argument_diagnostics_ordered',
  'FullRoundTrip.I9_I10_table_round_trip',
];

const allowedAxioms = new Set(['propext', 'Classical.choice', 'Quot.sound']);

export function verifyFullRoundTrip({ here, work, lean, growthEnv }) {
  const compile = (name, output = false) => {
    const file = join(work, name + '.lean');
    const result = spawnSync(lean, output ? ['-o', join(work, name + '.olean'), file] : [file],
      { ...growthEnv, cwd: work, env: { ...growthEnv.env, LEAN_PATH: work } });
    const text = result.stdout + result.stderr;
    assert.equal(result.status, 0, `${name} failed:\n${text}`);
    assert.doesNotMatch(text, /sorryAx|declaration uses 'sorry'/, `${name} must not use sorry`);
    return text;
  };

  for (const [dir, name] of [
    ['../arguments', 'Arguments'],
    ['../eval', 'Eval'],
    ['../tables', 'Table'],
    ['.', 'FullRoundTrip'],
  ]) {
    copyFileSync(join(here, dir, name + '.lean'), join(work, name + '.lean'));
    compile(name, true);
  }

  const checkSource = [
    'import FullRoundTrip',
    ...expectedTheorems.map(thm => `#print axioms ${thm}`),
    '',
  ].join('\n');
  writeFileSync(join(work, 'FullRoundTripAxioms.lean'), checkSource);
  const axiomOutput = compile('FullRoundTripAxioms', false);

  for (const thm of expectedTheorems) {
    const match = axiomOutput.match(new RegExp(`'${thm.replaceAll('.', '\\.')}' depends on axioms: \\[(.*)\\]`));
    assert.ok(match, `missing axiom report for ${thm}:\n${axiomOutput}`);
    const axioms = match[1].split(',').map(s => s.trim()).filter(Boolean);
    for (const ax of axioms) {
      assert.ok(allowedAxioms.has(ax), `${thm} depends on disallowed axiom ${ax}`);
    }
  }

  return { modules: 1, theorems: expectedTheorems.length };
}
