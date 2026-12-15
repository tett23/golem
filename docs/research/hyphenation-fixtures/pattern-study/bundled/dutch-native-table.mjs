import { mkdirSync, readFileSync, writeFileSync } from 'node:fs';
import { join, resolve } from 'node:path';
import { applyPatterns, loadPatterns, lower, positions } from '../matcher.mjs';
import { build, writeInput } from '../utfpatgen/train.mjs';
import { bucket, digest, fixedSeed, readDutchSources } from './dutch-sources.mjs';

const [repo, wiki, datasets, trainer, out] = process.argv.slice(2).map((path) => resolve(path));
if (!out) throw new Error('usage: dutch-native-table.mjs repository wiki datasets utfpatgen output');
const study = join(repo, 'docs/research/hyphenation-fixtures/pattern-study');
const {sources, inputDigests} = readDutchSources(wiki, datasets);
const cap = (rows, limit) => rows.sort((a, b) => a.hash.localeCompare(b.hash)).slice(0, limit);
const includeCelex = process.env.GOLEM_NL_CELEX_UNION === '1';
const eligible = (source, within) => [...sources[source].values()].filter((row) =>
  row && !sources.loan.has(row.word) && within(bucket(row)));
const wikiTraining = cap(eligible('wiki', (id) => id > 1), Number(process.env.GOLEM_NL_TRAIN_CAP ?? 70000));
const celexTraining = includeCelex
  ? cap(eligible('celex', (id) => id > 1), Number(process.env.GOLEM_NL_CELEX_CAP ?? 40000))
  : [];
const trainingWords = new Set([...wikiTraining, ...celexTraining].map(({word}) => word));
const training = [...trainingWords].map((word) => {
  const sourceRows = includeCelex ? [sources.wiki.get(word), sources.celex.get(word)] : [sources.wiki.get(word)];
  const labels = sourceRows.filter(Boolean).map(({expected}) => expected);
  const expected = [...new Set(labels.flat())].sort((a, b) => a - b);
  return {word, expected, labels};
});
const validation = cap(eligible('wiki', (id) => id === 1), 12000);
const validationCelex = includeCelex ? cap(eligible('celex', (id) => id === 1), 12000) : [];
const tests = process.env.GOLEM_NL_TRAIN_ONLY === '1' ? {} : {
  'Wiktionary-only': cap([...sources.wiki.values()].filter((row) =>
    row && !sources.celex.has(row.word) && !sources.loan.has(row.word) && bucket(row) === 0), 12000),
  'CELEX-only': cap([...sources.celex.values()].filter((row) =>
    row && !sources.wiki.has(row.word) && !sources.loan.has(row.word) && bucket(row) === 0), 12000),
  'Wiktionary-shared': cap([...sources.wiki.values()].filter((row) =>
    row && sources.celex.get(row.word) && !sources.loan.has(row.word) && bucket(row) === 0), 12000),
  'loanwords': [...sources.loan.values()].filter(Boolean),
};
if (process.env.GOLEM_NL_LEGACY_SUBSET === '1') {
  const olderSeeds = ['golem-hyphenation-2026-12-05\0', 'golem-bundled-word-corpora-2026-12-05\0'];
  for (const name of Object.keys(tests)) {
    tests[name] = tests[name].filter(({ word }) => olderSeeds.every((seed) =>
      Number.parseInt(digest(seed + word).slice(0, 8), 16) % 10 === 0));
  }
}
if (tests['Wiktionary-shared']) tests['CELEX-shared'] = tests['Wiktionary-shared'].map(({ word }) => sources.celex.get(word));
const validationKeys = new Set([...validation, ...validationCelex].map(({word}) => word));
for (const word of validationKeys) {
  if (trainingWords.has(word)) throw new Error('validation leakage: ' + word);
}
for (const words of Object.values(tests)) for (const {word} of words) {
  if (trainingWords.has(word) || validationKeys.has(word)) throw new Error('split leakage: ' + word);
}
const upstream = join(repo, 'modules/golem-layout/data/hyphenation');
const comparisonPatterns = join(study, 'bundled/results/combination/patterns');
const baseline = loadPatterns(readFileSync(join(upstream, 'hyph-nl.pat.txt'), 'utf8'));
const exceptions = new Map(readFileSync(join(upstream, 'hyph-nl.hyp.txt'), 'utf8')
  .trim().split(/\s+/u).filter(Boolean).map((row) => {
    const parts = row.split('-');
    return [lower(parts.join('')), positions(parts)];
  }));
const names = ['prior', 'local', 'mixed', 'mixed-strict'];
const union = names.map((name) => [name, loadPatterns(readFileSync(join(comparisonPatterns, 'nl-' + name + '.pat.txt'), 'utf8'))]);
const compactProfile = [[1, 4, 1, 15, 3], [2, 5, 1, 2, 2], [2, 6, 1, 12, 3], [2, 7, 2, 1, 2]];
const profiles = {
  compact: compactProfile,
  balanced: [[1, 4, 1, 8, 3], [2, 5, 1, 2, 2], [2, 6, 1, 7, 3], [2, 7, 2, 1, 2],
    [3, 8, 1, 8, 3], [4, 8, 2, 1, 2], [4, 9, 1, 6, 3]],
};
if (process.env.GOLEM_NL_PROFILE === 'extended') {
  profiles.extended = [...compactProfile, [2, 8, 1, 6, 3], [3, 8, 2, 1, 2]];
}
function measure(rows, predict) {
  const result = { words: rows.length, fp: 0, fn: 0, gold: 0 };
  for (const {word, expected} of rows) {
    const actual = predict(word);
    result.fp += actual.filter((p) => !expected.includes(p)).length;
    result.fn += expected.filter((p) => !actual.includes(p)).length;
    result.gold += expected.length;
  }
  return result;
}

function compareSharedLabels(wiki, celex, models) {
  const labels = {words: wiki.length, disagreementWords: 0, wikiOnly: 0, celexOnly: 0, shared: 0};
  const predictions = Object.fromEntries(Object.keys(models).map((name) =>
    [name, {missedBoth: 0, extraForBoth: 0, acceptedByOneSource: 0}]));
  for (const [index, {word, expected: wikiPoints}] of wiki.entries()) {
    const celexRow = celex[index];
    if (celexRow.word !== word) throw new Error('shared evaluation rows do not match: ' + word);
    const celexPoints = celexRow.expected;
    const common = wikiPoints.filter((point) => celexPoints.includes(point));
    const either = new Set([...wikiPoints, ...celexPoints]);
    labels.shared += common.length;
    labels.wikiOnly += wikiPoints.length - common.length;
    labels.celexOnly += celexPoints.length - common.length;
    labels.disagreementWords += Number(either.size > common.length);
    for (const [name, predict] of Object.entries(models)) {
      const actual = predict(word);
      const tally = predictions[name];
      tally.missedBoth += common.filter((point) => !actual.includes(point)).length;
      tally.extraForBoth += actual.filter((point) => !either.has(point)).length;
      tally.acceptedByOneSource += actual.filter((point) => either.has(point) && !common.includes(point)).length;
    }
  }
  return {labels, predictions};
}

const nativePrediction = (model) => (word) => applyPatterns(model, word, 2, 2);
function winningConfidence(model) {
  const counts = new Map();
  for (const {word, labels} of training) {
    const letters = [...word];
    const padded = ['.', ...letters, '.'];
    const scores = new Array(letters.length).fill(null);
    for (let start = 0; start < padded.length; start++) {
      let key = '';
      for (let end = start; end < Math.min(padded.length, start + model.maxLength); end++) {
        key += padded[end];
        const weights = model.table.get(key);
        if (!weights) continue;
        for (let offset = 0; offset < weights.length; offset++) {
          const weight = weights[offset];
          const point = start + offset - 1;
          if (!weight || point < 2 || point > letters.length - 2) continue;
          const previous = scores[point];
          if (previous && previous.weight > weight) continue;
          const id = key + ':' + offset;
          if (previous?.weight === weight) previous.rules.push(id);
          else scores[point] = {weight, rules: [id]};
        }
      }
    }
    for (const [point, match] of scores.entries()) {
      if (!match || match.weight % 2 === 0) continue;
      for (const id of match.rules) {
        const tally = counts.get(id) ?? [0, 0];
        for (const expected of labels) {
          tally[Number(expected.includes(point))] += 1 / (match.rules.length * labels.length);
        }
        counts.set(id, tally);
      }
    }
  }
  return counts;
}

function prune(model, counts, threshold) {
  return [...model.table].flatMap(([key, weights]) => {
    const kept = weights.map((weight, offset) => {
      const [negative, positive] = counts.get(key + ':' + offset) ?? [0, 0];
      return weight % 2 && (positive + 1) / (positive + negative + 2) < threshold ? 0 : weight;
    });
    if (!kept.some(Boolean)) return [];
    return [...key].map((letter, offset) => (kept[offset] || '') + letter).join('') + (kept.at(-1) || '');
  }).join('\n') + '\n';
}

mkdirSync(out, { recursive: true });
const candidates = [];
const configs = Object.entries(profiles).filter(([name]) => !process.env.GOLEM_NL_PROFILE || process.env.GOLEM_NL_PROFILE === name);
for (const [name, profile] of configs) {
  const dir = join(out, name);
  mkdirSync(dir, { recursive: true });
  const rawPath = join(dir, 'native.pat.txt');
  if (process.env.GOLEM_NL_REUSE !== '1') {
    writeInput(training, dir, 2, 2);
    writeFileSync(rawPath, await build(trainer, name, profile, dir));
  }
  const rawTable = readFileSync(rawPath, 'utf8');
  const raw = loadPatterns(rawTable);
  const counts = winningConfidence(raw);
  for (const threshold of [0, .65, .75, .80, .85, .90, .95]) {
    const table = threshold ? prune(raw, counts, threshold) : rawTable;
    const model = loadPatterns(table);
    const tally = measure(validation, nativePrediction(model));
    const celex = includeCelex ? measure(validationCelex, nativePrediction(model)) : undefined;
    candidates.push({ name, profile, threshold, tally, celex, patterns: model.table.size, bytes: Buffer.byteLength(table), table });
  }
}
const positionLoss = ({fp, fn}) => 2 * fp + fn;
const validationLoss = ({tally, celex}) => celex
  ? positionLoss(tally) / tally.gold + positionLoss(celex) / celex.gold
  : positionLoss(tally);
const choice = process.env.GOLEM_NL_FIXED
  ? candidates.find(({name, threshold}) => name + ':' + threshold === process.env.GOLEM_NL_FIXED)
  : [...candidates].sort((a, b) => validationLoss(a) - validationLoss(b)
    || a.bytes - b.bytes)[0];
const basePrediction = (word) => applyPatterns(baseline, word, 2, 2, exceptions);
const unionPrediction = (word) => [...new Set(union.flatMap(([, model]) => nativePrediction(model)(word)))].sort((a,b) => a-b);
const validate = (rows) => ({hyphUtf8: measure(rows, basePrediction), fourTable: measure(rows, unionPrediction)});
const validateResults = includeCelex
  ? {Wiktionary: validate(validation), CELEX: validate(validationCelex)}
  : validate(validation);
const trainingBySource = includeCelex ? {
  sampledWiki: wikiTraining.length,
  sampledCELEX: celexTraining.length,
  matchedWiki: training.filter(({word}) => sources.wiki.get(word)).length,
  matchedCELEX: training.filter(({word}) => sources.celex.get(word)).length,
  agreed: training.filter(({labels}) => labels.length === 2 && String(labels[0]) === String(labels[1])).length,
  disagreed: training.filter(({labels}) => labels.length === 2 && String(labels[0]) !== String(labels[1])).length,
} : undefined;
const record = ({table, ...candidate}) => candidate;
const report = {
  fixedSeed, inputDigests, trainingWords: training.length,
  validationWords: includeCelex ? {wiki: validation.length, celex: validationCelex.length} : validation.length,
  trainingBySource,
  baselineCaveat: 'Reference training membership for fresh splits is unknown; only the native table split is verified.',
  validateResults, candidates: candidates.map(record), selected: record(choice), sha256: digest(choice.table)
};
writeFileSync(join(out, 'validation.json'), JSON.stringify(report, null, 2) + '\n');
writeFileSync(join(out, 'nl.pat.txt'), choice.table);
if (Object.keys(tests).length) {
  const chosen = nativePrediction(loadPatterns(choice.table));
  if (includeCelex) {
    const shared = compareSharedLabels(tests['Wiktionary-shared'], tests['CELEX-shared'],
      {hyphUtf8: basePrediction, singleTable: chosen});
    writeFileSync(join(out, 'shared-labels.json'), JSON.stringify(shared, null, 2) + '\n');
  }
  const fixed = candidates.find(({name, threshold}) => name === 'compact' && threshold === 0);
  const fixedPrediction = fixed && nativePrediction(loadPatterns(fixed.table));
  report.fixed = fixed && record(fixed);
  report.fixedSha256 = fixed && digest(fixed.table);
  const checks = [];
  const wordsToCheck = new Set(Object.values(tests).flatMap((rows) => rows.map(({word}) => word)));
  const generated = join(out, 'generated');
  mkdirSync(generated, {recursive:true});
  writeFileSync(join(generated, 'nl.pat.txt'), choice.table);
  if (fixed) writeFileSync(join(generated, 'nl-fixed.pat.txt'), fixed.table);
  for (const name of names) {
    const file = 'nl-' + name + '.pat.txt';
    writeFileSync(join(generated, file), readFileSync(join(comparisonPatterns, file)));
  }
  const predictionChecks = [['nl', 'upstream', basePrediction], ['nl', 'generated', chosen],
    ...union.map(([name, model]) => ['nl-' + name, 'generated', nativePrediction(model)])];
  if (fixed) predictionChecks.push(['nl-fixed', 'generated', fixedPrediction]);
  for (const word of wordsToCheck) for (const [name, origin, predict] of predictionChecks) {
    checks.push([name, origin, 2, 2, word, predict(word).join(',')].join('\t'));
  }
  report.test = Object.fromEntries(Object.entries(tests).map(([source, rows]) =>
    [source, {hyphUtf8: measure(rows, basePrediction), fourTable: measure(rows, unionPrediction), fixedCompact: fixed && measure(rows, fixedPrediction), singleTable: measure(rows, chosen)}]));
  report.checks = checks.length;
  writeFileSync(join(out, 'checks.tsv'), checks.join('\n') + '\n');
  writeFileSync(join(out, 'results.json'), JSON.stringify(report, null, 2) + '\n');
}
