import { createHash } from 'node:crypto';
import { mkdirSync, readFileSync, writeFileSync } from 'node:fs';
import { join, resolve } from 'node:path';
import { score } from '../learn.mjs';
import { applyPatterns, loadPatterns } from '../matcher.mjs';
import { build, writeInput } from '../utfpatgen/train.mjs';
import { left, loadExperiment, right } from './american-context.mjs';

const [upstream, input, out, trainer] = process.argv.slice(2).map((path) => resolve(path));
if (!trainer) throw new Error('usage: american-native-table.mjs upstream input-directory output-directory utfpatgen');
mkdirSync(out, { recursive: true });
const mobyOnly = process.env.GOLEM_US_NATIVE_MOBY_ONLY === '1';
const mobyGcide = process.env.GOLEM_US_NATIVE_MOBY_GCIDE === '1';
if (mobyOnly && mobyGcide) throw new Error('select a single training source configuration');
const excludedSource = (source) => (mobyOnly && source !== 'moby') || (mobyGcide && source === 'celex');
const { pat, exc, sets, inputDigests } = loadExperiment(upstream, input);
const sources = Object.keys(sets);
const official = readFileSync(new URL('./usgs-typography.tsv', import.meta.url), 'utf8')
  .trim().split(/\r?\n/u).slice(1).map((line) => {
    const [word, allowed, forbidden] = line.split('\t');
    const points = (field) => field === '-' ? [] : field.split(',').map(Number);
    return { word, allowed: points(allowed), forbidden: points(forbidden) };
  });
const excluded = new Set(official.flatMap(({ word }) => [word, word.replaceAll('-', ''), ...word.split('-')]));
const seed = 'golem-us-source-transfer-celex-v2';
const partitions = { train: {}, validation: {}, test: {} };
for (const source of sources) {
  for (const set of Object.values(partitions)) set[source] = [];
  for (const [word, expected] of sets[source]) {
    if (!expected) continue;
    const bucket = createHash('sha256').update(seed + ':' + word).digest().readUInt32BE(0) % 10;
    const partition = bucket === 0 ? 'test' : bucket === 1 ? 'validation' : 'train';
    if (partition === 'train' && (excluded.has(word) || excludedSource(source))) continue;
    partitions[partition][source].push({ word, expected });
  }
}

const labels = sources.map((source) =>
  new Map(partitions.train[source].map(({ word, expected }) => [word, expected])));
const training = [...new Set(labels.flatMap((rows) => [...rows.keys()]))].sort().map((word) => {
  const references = labels.map((rows) => rows.get(word)).filter(Boolean);
  const expected = [];
  for (let point = left; point <= word.length - right; point++) {
    const votes = references.filter((positions) => positions.includes(point)).length;
    if (2 * votes > references.length) expected.push(point);
  }
  return { word, expected };
});
const profile = [[1, 3, 1, 6, 2], [2, 4, 1, 2, 2], [2, 5, 1, 5, 2], [3, 5, 1, 1, 2]];
const rawFile = join(out, 'compact.pat.txt');
if (process.env.GOLEM_US_NATIVE_REUSE !== '1') {
  writeInput(training, out, left, right);
  writeFileSync(rawFile, await build(trainer, 'compact', profile, out));
}
const raw = loadPatterns(readFileSync(rawFile, 'utf8'));

function winningWeights(word) {
  const padded = '.' + word + '.';
  const hits = new Map();
  for (let start = 0; start < padded.length; start++) {
    for (let end = start + 1; end <= Math.min(padded.length, start + raw.maxLength); end++) {
      const key = padded.slice(start, end);
      const weights = raw.table.get(key);
      if (!weights) continue;
      for (const [offset, value] of weights.entries()) {
        const point = start + offset - 1;
        if (!value || point < left || point > word.length - right) continue;
        const previous = hits.get(point);
        if (previous && previous.value > value) continue;
        const id = key + ':' + offset;
        if (previous?.value === value) previous.rules.add(id);
        else hits.set(point, { value, rules: new Set([id]) });
      }
    }
  }
  return hits;
}

const labelWeight = mobyGcide ? [1, 1, 0] : [1, 1, 4];
const ruleScores = new Map();
for (const { word } of training) {
  for (const [point, { value, rules }] of winningWeights(word)) {
    if (value % 2 === 0) continue;
    for (const [index, lexicon] of labels.entries()) {
      const expected = lexicon.get(word);
      if (!expected) continue;
      const target = Number(expected.includes(point));
      for (const id of rules) {
        const counts = ruleScores.get(id) ?? [0, 0];
        counts[target] += labelWeight[index] / rules.size;
        ruleScores.set(id, counts);
      }
    }
  }
}

// Replay the choice frozen on the validation sets.
const minimumConfidence = mobyGcide ? 0.85 : 0.90;
const raiseEven = mobyOnly || mobyGcide;
let removedPositions = 0;
const retainedRules = [];
for (const [key, weights] of raw.table) {
  const retained = weights.map((weight, offset) => {
    if (weight % 2 === 0) return weight;
    const [negative, positive] = ruleScores.get(key + ':' + offset) ?? [0, 0];
    if ((positive + 1) / (positive + negative + 2) >= minimumConfidence) return weight;
    removedPositions++;
    return raiseEven ? weight + 1 : 0;
  });
  if (retained.some(Boolean)) {
    retainedRules.push([...key].map((letter, index) => (retained[index] || '') + letter).join('') +
      (retained.at(-1) || ''));
  }
}
const table = retainedRules.join('\n') + '\n';
writeFileSync(join(out, 'en-us.pat.txt'), table);
const model = loadPatterns(table);

function metrics(partition, patternTable, exceptions) {
  return Object.fromEntries(sources.map((source) => {
    const { words, gold, fp, fn, exact } = score(partitions[partition][source], patternTable, left, right, exceptions).stats;
    return [source, { words, gold, fp, fn, exact }];
  }));
}

function scoreOfficial(patternTable, exceptions) {
  const cases = official.map(({ word, allowed, forbidden }) => {
    const points = applyPatterns(patternTable, word, left, right, exceptions);
    return {
      word, points,
      allowedMissed: allowed.filter((point) => !points.includes(point)),
      forbiddenProduced: forbidden.filter((point) => points.includes(point)),
    };
  });
  return {
    cases,
    fn: cases.reduce((sum, row) => sum + row.allowedMissed.length, 0),
    fp: cases.reduce((sum, row) => sum + row.forbiddenProduced.length, 0),
  };
}

const wordsToCheck = new Set([
  ...Object.values(partitions.test).flat().map(({ word }) => word),
  ...official.map(({ word }) => word),
]);
const checks = [['upstream', pat, exc], ['generated', model, undefined]].flatMap(([origin, patterns, exceptions]) =>
  [...wordsToCheck].map((word) =>
    ['en-us', origin, left, right, word, applyPatterns(patterns, word, left, right, exceptions).join()].join('\t')));
writeFileSync(join(out, 'checks.tsv'), checks.join('\n') + '\n');
const report = {
  inputDigests, seed, profile, minimumConfidence, labelWeight, removedPositions,
  trainingWords: training.length,
  patterns: model.table.size, bytes: Buffer.byteLength(table),
  sha256: createHash('sha256').update(table).digest('hex'),
  baseline: { validation: metrics('validation', pat, exc), test: metrics('test', pat, exc), official: scoreOfficial(pat, exc) },
  candidate: { validation: metrics('validation', model), test: metrics('test', model), official: scoreOfficial(model) },
};
writeFileSync(join(out, 'results.json'), JSON.stringify(report, null, 2) + '\n');
