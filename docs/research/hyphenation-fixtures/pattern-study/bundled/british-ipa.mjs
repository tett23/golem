import { createHash } from 'node:crypto';
import { mkdirSync, readFileSync, writeFileSync } from 'node:fs';
import { join, resolve } from 'node:path';
import { applyPatterns, loadPatterns, positions } from '../matcher.mjs';
import { build, writeInput } from '../utfpatgen/train.mjs';

const [repo, source, trainer, output] = process.argv.slice(2).map((path) => resolve(path));
if (!output) throw new Error('usage: british-ipa.mjs repository dataset.jsonl utfpatgen output');
const study = join(repo, 'docs/research/hyphenation-fixtures/pattern-study');
const upstream = join(repo, 'modules/golem-layout/data/hyphenation');
const input = readFileSync(source, 'utf8');
const digest = (value) => createHash('sha256').update(value).digest('hex');
const read = (path) => readFileSync(path, 'utf8');
const left = 2;
const right = 3;

const spellingCode = (value) => value.replace(/tch|ch/g, 'Č').replace(/sh/g, 'Š')
  .replace(/ph/g, 'f').replace(/th/g, 'Θ').replace(/ng/g, 'Ŋ').replace(/ck|[cq]/g, 'k')
  .replace(/x/g, 'ks').replace(/([b-df-hj-np-tv-z])\1+/g, '$1').replace(/[aeiouy]+/g, 'V');
const pronunciationCode = (value) => value.replace(/t͡?ʃ/g, 'Č').replace(/d͡?ʒ/g, 'j')
  .replace(/ʃ/g, 'Š').replace(/[θð]/g, 'Θ').replace(/ŋ/g, 'Ŋ').replace(/[ɹɻ]/g, 'r')
  .replace(/ɡ/g, 'g').replace(/ɫ/g, 'l').replace(/[aeiouɑɒæəɐɛʌɜɞʊɪɔɨøœʉɚɝː]+/g, 'V');

function project(word, groups) {
  const targets = groups.map(pronunciationCode);
  if (targets.some((group) => !group.includes('V'))) return [];
  const matches = [];
  function search(start, group, cuts) {
    if (group === targets.length - 1) {
      if (spellingCode(word.slice(start)) === targets[group]) matches.push(cuts);
      return;
    }
    const last = word.length - targets.length + group + 1;
    for (let end = start + 1; end <= last; end++) {
      if (spellingCode(word.slice(start, end)) === targets[group]) search(end, group + 1, [...cuts, end]);
    }
  }
  search(0, 0, []);
  return matches;
}

const lines = input.trim().split('\n');
const counts = { rows: lines.length, tagged: 0, ascii: 0, separated: 0, projected: 0 };
const spellings = new Map();
const observed = new Map();
for (const line of lines) {
  const { word, ipa, ipa_tags: tags } = JSON.parse(line);
  if (!tags?.some((tag) => ['UK', 'Received-Pronunciation'].includes(tag))) continue;
  counts.tagged++;
  if (!/^[a-z]{5,}$/i.test(word) || !/^[^()\s,;/]+$/u.test(ipa)) continue;
  counts.ascii++;
  const groups = ipa.replace(/[ˈˌ]/g, '.').split(/\.+/).filter(Boolean);
  if (groups.length < 2) continue;
  counts.separated++;
  const lower = word.toLowerCase();
  if (!observed.has(lower)) observed.set(lower, new Set());
  observed.get(lower).add(ipa);
  const candidates = project(lower, groups);
  if (candidates.length !== 1) continue;
  counts.projected++;
  if (!spellings.has(lower)) spellings.set(lower, new Set());
  spellings.get(lower).add(candidates[0].join(','));
}

const typography = read(join(study, 'bundled/british-typography.tsv')).trim().split('\n').slice(1)
  .map((row) => {
    const [source, word, kind, point] = row.split('\t');
    return { source, word, kind, point: Number(point) };
  });
const edgeCases = ['adventure', 'aborigine', 'pristine', 'legend', 'colour', 'colonel',
  'borough', 'queueing', 'choir', 'every', 'wednesday'];
const withheld = new Set([...edgeCases, ...typography.map(({word}) => word)]);
const partitions = { train: [], validation: [], test: [] };
for (const [word, labels] of [...spellings].sort()) {
  if (labels.size !== 1 || withheld.has(word)) continue;
  const [cuts] = labels;
  const expected = cuts.split(',').map(Number).filter((cut) => cut >= left && cut <= word.length - right);
  const bucket = Number.parseInt(digest('uk-ipa-v1:' + word).slice(0, 8), 16) % 10;
  partitions[bucket === 0 ? 'test' : bucket === 1 ? 'validation' : 'train'].push({ word, expected });
}

function measure(rows, predict) {
  const result = { fp: 0, fn: 0, positive: 0 };
  for (const {word, expected} of rows) {
    const predicted = predict(word);
    result.fp += predicted.filter((cut) => !expected.includes(cut)).length;
    result.fn += expected.filter((cut) => !predicted.includes(cut)).length;
    result.positive += expected.length;
  }
  return result;
}

const current = loadPatterns(read(join(upstream, 'hyph-en-gb.pat.txt')));
const exceptions = new Map(read(join(upstream, 'hyph-en-gb.hyp.txt')).trim().split(/\s+/u).filter(Boolean)
  .map((line) => [line.replaceAll('-', ''), positions(line.split('-'))]));
const legacyAmerican = loadPatterns(read(join(study, 'utfpatgen/generated/patterns/en.pat.txt')));
const currentPrediction = (word) => applyPatterns(current, word, left, right, exceptions)
  .filter((cut) => cut >= left && cut <= word.length - right);
const prediction = (model) => (word) => applyPatterns(model, word, left, right);

const generated = join(output, 'generated');
mkdirSync(generated, {recursive: true});
const candidates = [];
for (const mass of [1, 4, 8]) {
  const tag = 'p' + mass;
  const work = join(output, tag);
  mkdirSync(work, {recursive: true});
  writeInput(partitions.train, work, left, right);
  const raw = await build(trainer, tag, [[1, 4, 1, mass, 2], [2, 5, 1, mass, 2], [2, 6, 1, mass, 2]], work);
  writeFileSync(join(generated, tag + '.pat.txt'), raw);
  const model = loadPatterns(raw);
  const predict = prediction(model);
  candidates.push({tag, predict, validation: measure(partitions.validation, predict), patterns: model.table.size, sha256: digest(raw)});
}

const loss = ({validation}) => 5 * validation.fp + validation.fn;
const ranked = candidates.sort((a, b) => loss(a) - loss(b));
const selected = ranked[0];
const methods = [
  {tag: 'en-gb', origin: 'upstream', predict: currentPrediction},
  {tag: 'en', origin: 'generated', predict: prediction(legacyAmerican)},
  {...selected, origin: 'generated'},
];
writeFileSync(join(generated, 'en.pat.txt'), read(join(study, 'utfpatgen/generated/patterns/en.pat.txt')));

const checks = [];
const typographyResults = {};
const results = {};
for (const {tag, origin, predict} of methods) {
  results[tag] = {
    validation: measure(partitions.validation, predict),
    test: measure(partitions.test, predict),
  };
  typographyResults[tag] = {};
  for (const {source, word, kind, point} of typography) {
    const points = predict(word);
    const count = typographyResults[tag][source] ??= {fp: 0, fn: 0};
    if (kind === 'only') count.fp += points.filter((cut) => cut !== point).length;
    if (kind === 'forbid' && points.includes(point)) count.fp++;
    if (kind !== 'forbid' && !points.includes(point)) count.fn++;
  }
  const words = new Set([...partitions.validation.map(({word}) => word),
    ...partitions.test.map(({word}) => word), ...typography.map(({word}) => word)]);
  for (const word of words) checks.push([tag, origin, left, right, word, predict(word).join(',')].join('\t'));
}

const report = {
  sourceSha256: digest(input),
  input: {...counts, distinctSeparated: observed.size, distinctProjectable: spellings.size},
  partitions: Object.fromEntries(Object.entries(partitions).map(([name, rows]) => [name, rows.length])),
  candidates: ranked.map(({predict, ...candidate}) => candidate),
  selected: selected.tag,
  results,
  typography: typographyResults,
  checks: checks.length,
};
writeFileSync(join(output, 'results.json'), JSON.stringify(report, null, 2) + '\n');
writeFileSync(join(output, 'checks.tsv'), checks.join('\n') + '\n');
