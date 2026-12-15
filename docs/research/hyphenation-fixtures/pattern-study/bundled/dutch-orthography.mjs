import { mkdirSync, readFileSync, writeFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { applyPatterns, loadPatterns, lower, positions } from '../matcher.mjs';

const [upstream, out, ...candidates] = process.argv.slice(2);
if (!out) throw new Error('usage: dutch-orthography.mjs upstream output [tag:table:training-dictionary] ...');
const fixture = join(dirname(fileURLToPath(import.meta.url)), 'nl-orthography.tsv');
const read = (path) => readFileSync(path, 'utf8');
const lines = (text) => text.trimEnd().split(/\r?\n/u);
const exceptions = new Map(lines(read(join(upstream, 'hyph-nl.hyp.txt'))).filter(Boolean).map((value) => {
  const parts = value.split('-');
  return [lower(parts.join('')), positions(parts)];
}));
const tables = [{ tag: 'nl', origin: 'upstream', path: join(upstream, 'hyph-nl.pat.txt'), exceptions }];
for (const candidate of candidates) {
  const [tag, path, trainingPath] = candidate.split(':');
  const training = new Set(lines(read(trainingPath)).map((value) => lower(value.replaceAll('-', ''))));
  tables.push({ tag, origin: 'generated', path, training });
}

function splitPositions(word, examples) {
  if (examples === '—') return [];
  return [...new Set(examples.split(',').flatMap((example) => {
    const parts = example.split('-');
    if (parts.join('') !== word || parts.length < 2) throw new Error('invalid spelling: ' + example);
    return positions(parts);
  }))].sort((a, b) => a - b);
}

const cases = lines(read(fixture)).slice(1).map((row) => {
  const [source, word, allowed, avoid, rewrite] = row.split('\t');
  const wanted = splitPositions(word, allowed);
  const forbidden = splitPositions(word, avoid);
  if (forbidden.some((point) => wanted.includes(point))) throw new Error('overlap: ' + word);
  return { source, word, wanted, forbidden, rewrite };
});

mkdirSync(join(out, 'generated'), { recursive: true });
const predictions = ['model\tsource\tword\tin-training\tactual\tmissed\tforbidden\trewritten-lines'];
const checks = [];
const report = {};
const upstreamPredictions = new Map();
const counts = () => ({ words: 0, wanted: 0, forbidden: 0, missed: 0, unwanted: 0 });
function add(result, wanted, forbidden, missed, unwanted) {
  result.words++;
  result.wanted += wanted.length;
  result.forbidden += forbidden.length;
  result.missed += missed.length;
  result.unwanted += unwanted.length;
}

for (const { tag, origin, path, exceptions, training } of tables) {
  const raw = read(path);
  const model = loadPatterns(raw);
  if (origin === 'generated') writeFileSync(join(out, 'generated', tag + '.pat.txt'), raw);
  const total = counts();
  const outsideTraining = training && { candidate: counts(), upstream: counts() };
  for (const { source, word, wanted, forbidden, rewrite } of cases) {
    const actual = applyPatterns(model, word, 2, 2, exceptions);
    const missed = wanted.filter((point) => !actual.includes(point));
    const unwanted = forbidden.filter((point) => actual.includes(point));
    const trained = training?.has(word);
    if (origin === 'upstream') upstreamPredictions.set(word, { missed, unwanted });
    if (wanted.length + forbidden.length) {
      add(total, wanted, forbidden, missed, unwanted);
      if (outsideTraining && !trained) {
        const baseline = upstreamPredictions.get(word);
        add(outsideTraining.candidate, wanted, forbidden, missed, unwanted);
        add(outsideTraining.upstream, wanted, forbidden, baseline.missed, baseline.unwanted);
      }
    }
    predictions.push([tag, source, word, trained ?? '—', actual.join(',') || '—', missed.join(',') || '—',
      unwanted.join(',') || '—', rewrite].join('\t'));
    checks.push([tag, origin, 2, 2, word, actual.join(',')].join('\t'));
  }
  report[tag] = { total, outsideTraining };
}
writeFileSync(join(out, 'results.json'), JSON.stringify(report, null, 2) + '\n');
writeFileSync(join(out, 'predictions.tsv'), predictions.join('\n') + '\n');
writeFileSync(join(out, 'checks.tsv'), checks.join('\n') + '\n');
