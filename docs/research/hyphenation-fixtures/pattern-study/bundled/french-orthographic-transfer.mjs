import { createHash } from 'node:crypto';
import { mkdirSync, readFileSync, writeFileSync } from 'node:fs';
import { join, resolve } from 'node:path';
import { applyPatterns, loadPatterns, positions } from '../matcher.mjs';
import { build, writeInput } from '../utfpatgen/train.mjs';

const [upstream, input, out, bin] = process.argv.slice(2).map((path) => resolve(path));
if (!bin) throw new Error('usage: french-orthographic-transfer.mjs upstream input output utfpatgen');
const read = (path) => readFileSync(path, 'utf8').trim().split(/\r?\n/u);
const rank = (word) => createHash('sha256').update('golem-fr-ortho-v1\0' + word).digest('hex');
const fixture = (name) => read(new URL('./' + name, import.meta.url)).slice(1).map((row) => row.split('\t'));
const allowed = [
  ...fixture('french-typography.tsv'),
  ...fixture('french-academie-typography.tsv').map(([word, point]) =>
    [word, [...word].slice(0, Number(point)).join(''), '', 'academie']),
  ...fixture('french-additional-typography.tsv'),
];
const external = new Set(allowed.map(([word]) => word));
const lexiqueFile = join(input, 'Lexique382.tsv');
const lexikFile = join(input, 'lexik-orthocode.tsv');
const lexique = read(lexiqueFile);
const column = lexique.shift().split('\t').indexOf('orthosyll');
if (column < 0) throw new Error('missing orthosyll');
const sources = {
  Lexique: lexique.map((row) => {
    const fields = row.split('\t');
    return [fields[0], fields[column]?.split('-')];
  }),
  LeXiK: read(lexikFile).map((row) => {
    const [word, code] = row.split('\t');
    const parts = code && !/[()]/u.test(code) ? code.replace(/[°²]/gu, '').split('.') : null;
    return [word, parts];
  }),
};

function split(rows) {
  const words = new Map();
  for (const [original, parts] of rows) {
    if (!parts?.length || parts.some((part) => !part)) continue;
    const word = original.toLowerCase().normalize('NFC');
    const pieces = parts.map((part) => part.toLowerCase().normalize('NFC'));
    if (!/^[a-zàâäæçéèêëîïôöœùûüÿ]{4,64}$/u.test(word) || pieces.join('') !== word || external.has(word)) continue;
    const expected = positions(pieces).filter((point) => point >= 2 && point <= word.length - 2);
    if (!words.has(word)) words.set(word, { word, expected });
    else if (words.get(word) && words.get(word).expected.join() !== expected.join()) words.set(word, null);
  }
  const sets = [[], [], []];
  for (const item of words.values()) {
    if (!item) continue;
    const digest = rank(item.word);
    const bucket = parseInt(digest.slice(0, 8), 16) % 10;
    sets[Math.min(bucket, 2)].push([digest.slice(8), item]);
  }
  return sets.map((entries, index) => entries
    .sort(([a], [b]) => a < b ? -1 : a > b ? 1 : 0)
    .slice(0, index === 2 ? 70000 : 4000)
    .map(([, row]) => row));
}

const sets = Object.fromEntries(Object.entries(sources).map(([name, rows]) => [name, split(rows)]));
const seen = new Set(Object.values(sets).flatMap(([, , train]) => train).map(({ word }) => word));
for (const [test, validation] of Object.values(sets)) {
  for (const { word } of [...test, ...validation]) {
    if (seen.has(word) || external.has(word)) throw new Error('split overlap: ' + word);
  }
}
const models = {};
const profile = [[1, 4, 1, 15, 3], [2, 5, 1, 2, 2], [2, 6, 1, 12, 3], [2, 7, 2, 1, 2]];
for (const [name, [, , train]] of Object.entries(sets)) {
  const dir = join(out, name);
  mkdirSync(dir, { recursive: true });
  const file = join(out, name + '.pat.txt');
  if (process.env.GOLEM_FR_ORTHOGRAPHIC_REUSE !== '1') {
    writeInput(train, dir, 2, 2);
    writeFileSync(file, await build(bin, name, profile, dir));
  }
  models[name] = loadPatterns(readFileSync(file, 'utf8'));
}
const baselineFile = join(upstream, 'hyph-fr.pat.txt');
models.baseline = loadPatterns(readFileSync(baselineFile, 'utf8'));
const isVowel = (letter) => Boolean(letter) && 'aàâäæeéèêëiîïoôöœuùûü'.includes(letter);
const prefix = /^(?:anti|archi|auto|bi|co|dé|extra|homo|méta|micro|mono|néo|para|poly|pré|pro|ré|semi|supra|télé|tri|ultra)$/u;
const masks = {
  y: (word, point) =>
    ![point - 1, point].some((index) => word[index] === 'y' && isVowel(word[index - 1]) && isVowel(word[index + 1])),
  silent2: (word, point) => !(word.length - point === 2 && /[bcdfghjklmnpqrstvwxyz]e$/u.test(word)),
  digraph: (word, point) => !['ch', 'ph', 'th', 'gn', 'qu'].includes(word.slice(point - 1, point + 1)),
  vowel: (word, point) => !(isVowel(word[point - 1]) && isVowel(word[point])) || prefix.test(word.slice(0, point)),
};
const variants = new Map();
const keys = Object.keys(masks);
for (const mode of ['Lexique', 'LeXiK', 'intersection', 'union']) {
  for (let mask = 0; mask < 2 ** keys.length; mask++) {
    const active = keys.filter((_, index) => mask & (1 << index));
    variants.set([mode, ...active].join('+'), { mode, active });
  }
}
const predictions = (word) => Object.fromEntries(Object.entries(models).map(([name, model]) =>
  [name, applyPatterns(model, word, 2, 2)]));

function predict({ word, pred }, { mode, active }) {
  let output = pred[mode];
  if (mode === 'union') output = [...new Set([...pred.Lexique, ...pred.LeXiK])];
  if (mode === 'intersection') output = pred.Lexique.filter((point) => pred.LeXiK.includes(point));
  return output.filter((point) => active.every((mask) => masks[mask](word, point))).sort((a, b) => a - b);
}

const withPred = (rows) => rows.map((row) => ({ ...row, pred: predictions(row.word) }));
function score(rows, candidate) {
  const counts = { words: rows.length, gold: 0, fp: 0, fn: 0 };
  for (const row of rows) {
    const guessed = predict(row, candidate);
    counts.gold += row.expected.length;
    counts.fp += guessed.filter((point) => !row.expected.includes(point)).length;
    counts.fn += row.expected.filter((point) => !guessed.includes(point)).length;
  }
  return counts;
}

const validation = Object.fromEntries(Object.entries(sets).map(([name, [, rows]]) => [name, withPred(rows)]));
const validationScores = [...variants].map(([name, candidate]) => {
  const scores = Object.fromEntries(Object.entries(validation).map(([source, rows]) => [source, score(rows, candidate)]));
  const loss = Object.values(scores).reduce((sum, { fp, fn, gold }) => sum + (5 * fp + fn) / gold, 0);
  return { name, ...candidate, loss, scores };
}).sort((a, b) => a.loss - b.loss || a.active.length - b.active.length || a.name.localeCompare(b.name));
const selected = validationScores[0];
const raw = validationScores.find((candidate) => !candidate.active.length);
const constrained = validationScores.find((candidate) => candidate.active.length);
const compare = {
  baseline: { mode: 'baseline', active: [] }, raw, constrained, selected,
  Lexique: variants.get('Lexique'), LeXiK: variants.get('LeXiK'),
  union: variants.get('union'), intersection: variants.get('intersection'),
};
const test = Object.fromEntries(Object.entries(sets).map(([name, [rows]]) => [name, withPred(rows)]));
const testScores = Object.fromEntries(Object.entries(compare).map(([name, candidate]) => [
  name, Object.fromEntries(Object.entries(test).map(([source, rows]) => [source, score(rows, candidate)])),
]));
const points = (prefixes) => prefixes.split(',').filter(Boolean).map((part) => [...part].length);
const cases = allowed.map(([word, positive, negative, source]) => {
  const row = { word, pred: predictions(word) };
  const required = points(positive);
  const forbidden = points(negative);
  const comparisons = Object.fromEntries(Object.entries(compare).map(([name, candidate]) => {
    const output = predict(row, candidate);
    return [name, {
      output,
      fp: forbidden.filter((point) => output.includes(point)),
      fn: required.filter((point) => !output.includes(point)),
    }];
  }));
  return { word, source, required, forbidden, comparisons };
});
const official = {};
for (const name of Object.keys(compare)) {
  for (const { source, comparisons } of cases) {
    const tally = (official[name] ??= {})[source] ??= { fp: 0, fn: 0 };
    tally.fp += comparisons[name].fp.length;
    tally.fn += comparisons[name].fn.length;
  }
}
const overlap = Object.fromEntries(['test', 'dev', 'train'].map((name, index) => {
  const words = new Set(sets.Lexique[index].map(({ word }) => word));
  return [name, sets.LeXiK[index].filter(({ word }) => words.has(word)).length];
}));
const inputDigests = Object.fromEntries([
  ['lexique', lexiqueFile], ['lexik', lexikFile], ['baseline', baselineFile],
].map(([name, path]) => [name, createHash('sha256').update(readFileSync(path)).digest('hex')]));
const result = {
  overlap,
  patterns: Object.fromEntries(Object.entries(models).map(([name, model]) => [name, model.table.size])),
  sizes: Object.fromEntries(Object.entries(sets).map(([name, partitions]) => [name, partitions.map((rows) => rows.length)])),
  selected: selected.name, raw: raw.name, constrained: constrained.name,
  validation: validationScores, test: testScores, official, cases, inputDigests,
};
writeFileSync(join(out, 'result.json'), JSON.stringify(result, null, 2) + '\n');
const checks = cases.flatMap(({ word }) => Object.entries(predictions(word)).map(([name, points]) =>
  [name === 'baseline' ? 'fr' : name, name === 'baseline' ? 'upstream' : 'generated', 2, 2, word, points.join(',')].join('\t')));
writeFileSync(join(out, 'checks.tsv'), checks.join('\n') + '\n');
writeFileSync(join(out, 'intersection.tsv'), cases.map(({ word, comparisons }) =>
  [word, comparisons.intersection.output.join(',')].join('\t')).join('\n') + '\n');
