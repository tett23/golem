import { copyFileSync, mkdirSync, readFileSync, writeFileSync } from 'node:fs';
import { join, resolve } from 'node:path';
import { applyPatterns, loadPatterns, lower, positions } from '../matcher.mjs';
import { bucket, digest, fixedSeed, readDutchSources } from './dutch-sources.mjs';

const [repo, wiki, datasets, root, out] = process.argv.slice(2).map((path) => resolve(path));
if (!out) throw new Error('usage: dutch-tail-evaluation.mjs repository wiki datasets saved-runs output');
const study = join(repo, 'docs/research/hyphenation-fixtures/pattern-study');
const {sourcePaths, sources, inputDigests} = readDutchSources(wiki, datasets);

const eligible = (source, filter) => [...sources[source].values()].filter((row) =>
  row && !sources.loan.has(row.word) && bucket(row) === 0 && filter(row.word))
  .sort((a, b) => a.hash.localeCompare(b.hash));
const primary = {
  'Wiktionary-only': eligible('wiki', (word) => !sources.celex.has(word)),
  'CELEX-only': eligible('celex', (word) => !sources.wiki.has(word)),
  'Wiktionary-shared': eligible('wiki', (word) => sources.celex.get(word)),
};
const loanwords = [...sources.loan.values()].filter(Boolean);
const unusedWiki = primary['Wiktionary-only'].slice(12000);
const unusedShared = primary['Wiktionary-shared'].slice(12000);
const cases = {
  'Wiktionary-only': unusedWiki,
  'Wiktionary-shared': unusedShared,
  'CELEX-shared': unusedShared.map(({word}) => sources.celex.get(word)),
};
const oldWords = new Set([...Object.values(primary).flatMap((list) => list.slice(0, 12000)), ...loanwords].map(({word}) => word));
const native = [
  ['wiki-400k', 'workspace-400k', 'compact'],
  ['mixed-compact', 'workspace-400k-celex', 'compact'],
  ['mixed-extended', 'workspace-400k-celex-extended', 'extended'],
];
const exactOld = (path) => new Set(readFileSync(join(path, 'checks.tsv'), 'utf8')
  .trimEnd().split('\n').filter((row) => row.startsWith('nl\tupstream\t')).map((row) => row.split('\t')[4]));
function verifySameness(actual, expected, label) {
  if (actual.size !== expected.size) throw new Error(label + ': unequal spellings count ' + actual.size + ' / ' + expected.size);
  for (const word of actual) if (!expected.has(word)) throw new Error(label + ': unexpected spelling ' + word);
}
const newWords = new Set(Object.values(cases).flatMap((list) => list.map(({word}) => word)));
const validationWords = new Set(Object.keys(sourcePaths).flatMap((source) => [...sources[source].values()]
  .filter((row) => row && bucket(row) === 1).map(({word}) => word)));
for (const word of newWords) {
  if (oldWords.has(word) || validationWords.has(word)) throw new Error('held-out overlap: ' + word);
}
const trained = {};
const sha256 = {};
for (const [model, dir, profile] of native) {
  const path = join(root, dir);
  const results = JSON.parse(readFileSync(join(path, 'results.json'), 'utf8'));
  if (JSON.stringify(results.inputDigests) !== JSON.stringify(inputDigests)) throw new Error('input hashes differ for ' + model);
  verifySameness(exactOld(path), oldWords, model);
  const training = new Set(readFileSync(join(path, profile, 'words'), 'utf8')
    .trim().split(/\r?\n/u).map((line) => lower(line.normalize('NFC').replaceAll('-', ''))));
  for (const word of newWords) if (training.has(word)) throw new Error('training overlap ' + model + ': ' + word);
  if (training.size !== results.trainingWords) throw new Error('training count mismatch for ' + model);
  trained[model] = training.size;
  sha256[model] = digest(readFileSync(join(path, 'nl.pat.txt')));
  if (sha256[model] !== results.sha256) throw new Error('model hash mismatch for ' + model);
}
const upstream = join(repo, 'modules/golem-layout/data/hyphenation');
const exceptions = new Map(readFileSync(join(upstream, 'hyph-nl.hyp.txt'), 'utf8').trim().split(/\s+/u).map((line) => {
  const parts = line.split('-');
  return [lower(parts.join('')), positions(parts)];
}));
const generated = join(out, 'patterns');
mkdirSync(generated, {recursive: true});
const files = [
  ...['prior', 'local', 'mixed', 'mixed-strict'].map((source) =>
    ['nl-' + source, join(study, 'bundled/results/combination/patterns', 'nl-' + source + '.pat.txt')]),
  ...native.map(([name, dir]) => [name, join(root,dir,'nl.pat.txt')]),
];
for (const [tag, file] of files) copyFileSync(file, join(generated, tag + '.pat.txt'));
const predictors = [['nl', 'upstream', loadPatterns(readFileSync(join(upstream, 'hyph-nl.pat.txt'), 'utf8')), exceptions],
  ...files.map(([tag, path]) => [tag, 'generated', loadPatterns(readFileSync(path, 'utf8')), undefined])];
const checks = [];
const predictions = new Map();
for (const word of newWords) {
  const predictionsOfWord = Object.fromEntries(predictors.map(([tag, origin, model, known]) => {
    const points = applyPatterns(model, word, 2, 2, known);
    checks.push([tag, origin, 2, 2, word, points.join(',')].join('\t'));
    return [tag, points];
  }));
  predictionsOfWord.fourTable = Array.from(new Set(['prior', 'local', 'mixed', 'mixed-strict']
    .flatMap((suffix) => predictionsOfWord['nl-' + suffix]))).sort((a,b) => a-b);
  predictions.set(word, predictionsOfWord);
}
function tally(rows) {
  const keys = ['nl', 'fourTable', ...native.map(([name]) => name)];
  const measures = Object.fromEntries(keys.map((key) => [key, {fp:0, fn:0}]));
  let gold = 0;
  for (const {word, expected} of rows) {
    gold += expected.length;
    for (const key of keys) {
      const points = predictions.get(word)[key];
      measures[key].fp += points.filter((p) => !expected.includes(p)).length;
      measures[key].fn += expected.filter((p) => !points.includes(p)).length;
    }
  }
  return {words:rows.length, gold, measures};
}
const oldSeeds = ['golem-hyphenation-2026-12-05\0', 'golem-bundled-word-corpora-2026-12-05\0'];
const legacyUnseen = ({word}) => oldSeeds.every((seed) => Number.parseInt(digest(seed + word).slice(0, 8), 16) % 10 === 0);
const output = {
  fixedSeed, inputDigests, trained, sha256, oldUniqueWords: oldWords.size, newUniqueWords: newWords.size,
  inventory: {
    ...Object.fromEntries(Object.entries(primary).map(([key, list]) => [key, {eligible:list.length, previous:Math.min(12000,list.length), remaining:Math.max(0,list.length-12000)}])),
    loanwords: {eligible:loanwords.length, previous:loanwords.length, remaining:0},
  },
  sharedLabelDisagreementWords: unusedShared.filter(({word,expected}) => String(expected) !== String(sources.celex.get(word).expected)).length,
  results: Object.fromEntries(Object.entries(cases).map(([name, rows]) => [name, tally(rows)])),
  legacyUnseenSubset: Object.fromEntries(Object.entries(cases).map(([name, rows]) => [name, tally(rows.filter(legacyUnseen))])),
  checks: checks.length,
};
writeFileSync(join(out,'results.json'), JSON.stringify(output, null, 2) + '\n');
writeFileSync(join(out,'checks.tsv'), checks.join('\n') + '\n');
