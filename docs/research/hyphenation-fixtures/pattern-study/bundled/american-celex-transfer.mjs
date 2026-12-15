import { createHash } from 'node:crypto';
import { mkdirSync, readFileSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';
import { fit, left, loadExperiment, metrics, predictRows, right } from './american-context.mjs';

const [upstream, input, out] = process.argv.slice(2);
if (!out) throw new Error('usage: american-celex-transfer.mjs upstream input-directory output-directory');
mkdirSync(out, { recursive: true });
const { pat, exc, sets, inputDigests } = loadExperiment(upstream, input);
const names = Object.keys(sets);

function bucket(seed, word) {
  return createHash('sha256').update(seed + ':' + word).digest().readUInt32BE(0) % 10;
}

const previous = new Set();
const originalFitted = new Set();
for (const name of ['moby','gcide']) {
  for (const [word, gold] of sets[name]) {
    if (!gold) continue;
    if (bucket('golem-us-source-transfer-v1', word) < 2) previous.add(word);
    else originalFitted.add(word);
  }
}
for (const [word, gold] of sets.celex) {
  if (gold && !originalFitted.has(word)) previous.add(word);
}

const split = Object.fromEntries(['train','validation','test'].map(part => [
  part, Object.fromEntries(names.map((name) => [name, []])),
]));
const splitMap = new Map();
const newSeed = 'golem-us-source-transfer-celex-v2';
for (const name of names) {
  for (const [word, gold] of sets[name]) {
    if (!gold) continue;
    const code = bucket(newSeed, word);
    const part = code === 0 ? 'test' : code === 1 ? 'validation' : 'train';
    if (splitMap.has(word) && splitMap.get(word) !== part) throw new Error('exact-spelling overlap');
    splitMap.set(word, part);
    split[part][name].push([word, gold]);
  }
}
const {train, validation, test} = split;
const models = names.map((name) => fit(train[name], 8));
const predictions = (rows) => predictRows(rows, models, pat, exc);

const thresholds = [0.3, 0.4, 0.45, 0.5, 0.55, 0.6, 0.65, 0.7, 0.725, 0.75, 0.775,
  0.8, 0.825, 0.85, 0.875, 0.9, 0.925, 0.95, 0.975, 0.99];
const mixture = [];
for (let moby = 0; moby <= 4; moby++) {
  for (let gcide = 0; gcide <= 4 - moby; gcide++) mixture.push([moby / 4, gcide / 4, (4 - moby - gcide) / 4]);
}

function mix(weights, probabilities) {
  return weights.reduce((sum, weight, index) => sum + weight * probabilities[index], 0);
}

function classify({ weights, on, off }) {
  return (baseline, probabilities) => mix(weights, probabilities) >= (baseline ? on : off);
}

function histograms(rows, weights) {
  // Four rows for the baseline prediction and the reference label.
  const countsByLabel = Array.from({ length: 4 }, () => new Uint32Array(thresholds.length + 1));
  for (const [, scores] of rows) {
    for (const [baseline, truth, probabilities] of scores) {
      const value = mix(weights, probabilities);
      let start = 0;
      let end = thresholds.length;
      while (start < end) {
        const mid = (start + end) >> 1;
        if (thresholds[mid] <= value) start = mid + 1;
        else end = mid;
      }
      countsByLabel[2 * baseline + truth][start]++;
    }
  }
  return countsByLabel.map((counts) => {
    const totals = counts.slice();
    for (let i = 1; i < totals.length; i++) totals[i] += totals[i - 1];
    return totals;
  });
}
const validationPredictions = Object.fromEntries(names.map((name) => [name, predictions(validation[name])]));
const baselines = Object.fromEntries(names.map((name) => [name, metrics(validationPredictions[name], (b) => b)]));
const candidates = [];
for (const weights of mixture) {
  const bySource = Object.fromEntries(names.map((name) => [name, histograms(validationPredictions[name], weights)]));
  for (let on = 0; on < thresholds.length; on++) {
    for (let off = on; off < thresholds.length; off++) {
      const ratios = [];
      for (const name of names) {
        const [noNo, noYes, yesNo, yesYes] = bySource[name];
        const fp = noNo[thresholds.length] - noNo[off] + yesNo[thresholds.length] - yesNo[on];
        const fn = noYes[off] + yesYes[on];
        ratios.push(fp / baselines[name].fp, fn / baselines[name].fn);
      }
      candidates.push({
        weights, on: thresholds[on], off: thresholds[off], usesBaseline: on !== off,
        objective: Math.max(...ratios), mean: ratios.reduce((a, b) => a + b, 0) / ratios.length,
      });
    }
  }
}
candidates.sort((a, b) => a.objective - b.objective || a.mean - b.mean);
const selections = [candidates.find((item) => !item.usesBaseline), candidates.find((item) => item.usesBaseline)];
if (selections.some((item) => !item)) throw new Error('missing selector');
for (const config of selections) {
  config.validation = Object.fromEntries(names.map((name) => [name, metrics(validationPredictions[name], classify(config))]));
  const ratios = names.flatMap((name) =>
    [config.validation[name].fp / baselines[name].fp, config.validation[name].fn / baselines[name].fn]);
  if (Math.max(...ratios) !== config.objective) throw new Error('histogram scoring mismatch');
}
const frozen = { newSeed, baselines, selections, candidates: candidates.length };
writeFileSync(join(out, 'frozen.json'), JSON.stringify(frozen, null, 2) + '\n');
const report = {
  train: Object.fromEntries(names.map((name) => [name, train[name].length])),
  trainedUnique: new Set(Object.values(train).flat().map(([word]) => word)).size,
  frozen,
  test: {},
};

function compare(scores) {
  return {
    baseline: metrics(scores, (b) => b),
    candidates: selections.map((selection) => metrics(scores, classify(selection))),
  };
}

const checks = [];
for (const name of names) {
  const scores = predictions(test[name]);
  for (const [word, , baseline] of scores) {
    checks.push(['en-us', 'upstream', left, right, word, baseline.join(',')].join('\t'));
  }
  report.test[name] = {
    allNewSplit: compare(scores),
    neverPreviouslyScored: compare(scores.filter(([word]) => !previous.has(word))),
    previouslyScoredOrValidation: compare(scores.filter(([word]) => previous.has(word))),
    untouchedByPreviousExperiment: compare(scores.filter(([word]) => !previous.has(word) && !originalFitted.has(word))),
  };
}
writeFileSync(join(out, 'checks.tsv'), checks.join('\n') + '\n');
writeFileSync(join(out, 'results.json'), JSON.stringify({ ...report, inputDigests }, null, 2) + '\n');
const tsv = readFileSync(new URL('./usgs-typography.tsv', import.meta.url), 'utf8').trim().split(/\r?\n/u);
const named = (field) => field === '-' ? [] : field.split(',').map(Number);
const cases = tsv.slice(1).map((line) => {
  const [word, allow, forbid] = line.split('\t');
  const allowed = named(allow);
  const forbidden = named(forbid);
  const [, scores, actualBaseline] = predictions([[word, allowed]])[0];
  const actual = [actualBaseline, ...selections.map((selection) => {
    const match = classify(selection);
    return scores.flatMap(([baseline, , probabilities], index) => match(baseline, probabilities) ? [index + left] : []);
  })];
  const counts = actual.map((points) => ({
    breaks: points,
    failedAllowed: allowed.filter((point) => !points.includes(point)),
    failedForbidden: forbidden.filter((point) => points.includes(point)),
  }));
  const trainedBy = names.filter((name) => sets[name].get(word) && splitMap.get(word) === 'train');
  const [baseline, independent, assisted] = counts;
  return {
    word, allowed, forbidden, fit: trainedBy,
    partition: splitMap.get(word) ?? null, baseline, independent, assisted,
  };
});
const totals = Object.fromEntries(['baseline', 'independent', 'assisted'].map((name) => [
  name, {
    allowedMissed: cases.reduce((sum, row) => sum + row[name].failedAllowed.length, 0),
    forbiddenProduced: cases.reduce((sum, row) => sum + row[name].failedForbidden.length, 0),
  },
]));
writeFileSync(join(out, 'usgs-results.json'), JSON.stringify({ totals, cases }, null, 2) + '\n');
