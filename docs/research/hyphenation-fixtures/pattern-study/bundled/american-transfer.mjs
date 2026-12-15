import { createHash } from 'node:crypto';
import { mkdirSync, readFileSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';
import { fit, left, loadExperiment, metrics, predictRows, right } from './american-context.mjs';

const [data, work, out] = process.argv.slice(2);
if (!out) throw new Error('usage: american-transfer.mjs upstream input-directory output-directory');
mkdirSync(out, { recursive: true });
const { pat, exc, sets, inputDigests } = loadExperiment(data, work);
const train = { moby: [], gcide: [] };
const validation = { moby: [], gcide: [] };
const test = { moby: [], gcide: [], celex: [] };
const seen = new Set();
for (const name of Object.keys(train)) {
  for (const [word, gold] of sets[name]) {
    if (!gold) continue;
    const part = createHash('sha256').update('golem-us-source-transfer-v1:' + word).digest().readUInt32BE(0) % 10;
    if (part === 0) test[name].push([word, gold]);
    else if (part === 1) {
      validation[name].push([word, gold]);
      seen.add(word);
    } else {
      train[name].push([word, gold]);
      seen.add(word);
    }
  }
}
for (const [word, gold] of sets.celex) {
  if (gold && !seen.has(word)) test.celex.push([word, gold]);
}
for (const rows of Object.values(test)) {
  for (const [word] of rows) {
    if (seen.has(word)) throw new Error('test leakage ' + word);
  }
}

const models = [fit(train.moby, 8), fit(train.gcide, 8)];
const predictions = (rows) => predictRows(rows, models, pat, exc);

const selectors = [];
const thresholds = [0, 0.15, 0.25, 0.35, 0.45, 0.5, 0.55, 0.6, 0.65, 0.7, 0.75, 0.8, 0.85, 0.9, 0.95, 1];
for (const mix of [0, 0.25, 0.5, 0.75, 1]) {
  for (const off of thresholds) {
    for (const on of thresholds) {
      if (on > off) continue;
      selectors.push({ mix, on, off, usesBaseline: on !== off });
    }
  }
}
const classify = ({ mix, on, off }) => (baseline, [moby, gcide]) =>
  mix * moby + (1 - mix) * gcide >= (baseline ? on : off);

const validationPredictions = Object.entries(validation).map(([name, rows]) => [name, predictions(rows)]);
const baselines = Object.fromEntries(validationPredictions.map(([name, rows]) => [name, metrics(rows, (b) => b)]));
const validated = selectors.map((config) => {
  const results = Object.fromEntries(validationPredictions.map(([name, rows]) => [name, metrics(rows, classify(config))]));
  const ratios = Object.entries(results).flatMap(([name, { fp, fn }]) =>
    [fp / baselines[name].fp, fn / baselines[name].fn]);
  return { config, results, objective: Math.max(...ratios), mean: ratios.reduce((a, b) => a + b, 0) / ratios.length };
}).sort((a, b) => a.objective - b.objective || a.mean - b.mean);
const frozen = {
  baselines,
  selections: [validated.find((item) => !item.config.usesBaseline), validated.find((item) => item.config.usesBaseline)],
};
writeFileSync(join(out, 'frozen.json'), JSON.stringify(frozen, null, 2) + '\n');
const report = {
  train: Object.fromEntries(Object.entries(train).map(([name, words]) => [name, words.length])),
  trainedUnique: new Set(Object.values(train).flat().map(([word]) => word)).size,
  validation: frozen,
  test: {},
};
const checks = [];
for (const [name, rows] of Object.entries(test)) {
  const scores = predictions(rows);
  report.test[name] = {
    baseline: metrics(scores, (b) => b),
    candidates: frozen.selections.map((selection) => metrics(scores, classify(selection.config))),
  };
  for (const [word, , baseline] of scores) {
    checks.push(['en-us', 'upstream', left, right, word, baseline.join(',')].join('\t'));
  }
}
const overlap = {};
const sourceNames = Object.keys(test);
for (let first = 0; first < sourceNames.length; first++) {
  for (const second of sourceNames.slice(first + 1)) {
    const firstName = sourceNames[first];
    const other = new Map(test[second]);
    const counts = { shared: 0, differing: 0, firstOnly: 0, secondOnly: 0 };
    for (const [word, gold] of test[firstName]) {
      const secondGold = other.get(word);
      if (!secondGold) continue;
      counts.shared++;
      counts.differing += Number(gold.join() !== secondGold.join());
      counts.firstOnly += gold.filter((point) => !secondGold.includes(point)).length;
      counts.secondOnly += secondGold.filter((point) => !gold.includes(point)).length;
    }
    overlap[firstName + '/' + second] = counts;
  }
}
writeFileSync(join(out, 'checks.tsv'), checks.join('\n') + '\n');
writeFileSync(join(out, 'results.json'), JSON.stringify({ ...report, inputDigests, overlap }, null, 2) + '\n');
