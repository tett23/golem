import { createHash } from "node:crypto";
import { mkdirSync, readFileSync, writeFileSync } from "node:fs";
import { join, resolve } from "node:path";
import { applyPatterns, loadPatterns } from "../matcher.mjs";
import { build, writeInput } from "../utfpatgen/train.mjs";
import { left, readBoundaryCases, readWords, right, split } from "./german-words.mjs";

const [wortlistePath, wikiPath, upstreamPath, previous, utfpatgen, out] =
  process.argv.slice(2).map((path) => resolve(path));
if (!out) throw new Error("usage: german-shared-training.mjs wortliste wiki baseline previous utfpatgen output");
const keepShared = process.env.GOLEM_DE_SHARED_KEEP === "1";
const fileDigest = (file) => createHash("sha256").update(readFileSync(file)).digest("hex");

const wortliste = readWords(wortlistePath, "-");
const wiki = readWords(wikiPath, "·");
const datasets = { wortliste: split(wortliste, wiki), wiki: split(wiki, wortliste) };
const shared = [];
let sharedDisagree = 0;
for (const [word, expected] of wortliste) {
  if (!wiki.has(word)) continue;
  const other = wiki.get(word);
  if (expected === null || other === null || expected.join() !== other.join()) {
    sharedDisagree++;
    continue;
  }
  shared.push({ word, expected });
}
const candidateWords = [...shared,
  ...datasets.wortliste.train.slice(0, 130000),
  ...datasets.wiki.train.slice(0, 130000)];
const settings = [
  [1, 4, 1, 12, 3], [2, 5, 1, 2, 2], [2, 6, 1, 10, 3], [2, 7, 2, 1, 2],
  [3, 8, 1, 8, 3], [3, 8, 2, 1, 2], [4, 8, 1, 7, 3], [4, 8, 1, 1, 2],
];
const sharedDirectory = join(out, "shared");
mkdirSync(sharedDirectory, { recursive: true });
const sharedFile = join(out, "shared.pat.txt");
if (process.env.GOLEM_DE_SHARED_REUSE !== "1") {
  writeInput(candidateWords, sharedDirectory, left, right);
  const patterns = await build(utfpatgen, "shared", settings, sharedDirectory);
  writeFileSync(sharedFile, patterns);
}

const sources = {
  wortliste: join(previous, "wortliste.pat.txt"),
  wiki: join(previous, "wiki.pat.txt"),
  mixed: join(previous, "mixed.pat.txt"),
  shared: sharedFile,
};
const tables = Object.values(sources).map((file) => loadPatterns(readFileSync(file, "utf8")));
const baseline = loadPatterns(readFileSync(upstreamPath, "utf8"));
const sharedIndex = Object.keys(sources).indexOf("shared");
const sharedTable = tables[sharedIndex];
const dimension = 1 << 19;
const weights = new Float64Array(dimension);
const radius = 3;
const epochs = 5;
const featureCount = 4 + radius * radius;

function hash(text) {
  let value = 2166136261;
  for (let i = 0; i < text.length; i++) {
    value = Math.imul(value ^ text.charCodeAt(i), 16777619);
  }
  return value & (dimension - 1);
}

function features(word, point, patternVotes) {
  const leftSide = Math.min(point, radius);
  const rightSide = Math.min(word.length - point, radius);
  const keys = [0, hash("vote:" + patternVotes), hash("ends:" + leftSide + "," + rightSide)];
  const padded = "." + word + ".";
  const start = point + 1;
  for (let before = 1; before <= radius; before++) {
    for (let after = 1; after <= radius; after++) {
      const context = padded.slice(start - before, start) + "/" + padded.slice(start, start + after);
      keys.push(hash("ctx:" + context));
    }
  }
  keys.push(hash("vote-ctx:" + patternVotes + ":" + padded.slice(start - 2, start) + "/" + padded.slice(start, start + 2)));
  return keys;
}

function collect(words) {
  const size = words.reduce((sum, { word }) => sum + word.length - left - right + 1, 0);
  const vectors = new Uint32Array(size * featureCount);
  const targets = new Uint8Array(size);
  const reference = new Uint8Array(size);
  const votes = new Uint8Array(size);
  let index = 0;
  for (const { word, expected } of words) {
    const found = tables.map((table) => new Set(applyPatterns(table, word, left, right)));
    const upstream = new Set(applyPatterns(baseline, word, left, right));
    for (let point = left; point <= word.length - right; point++) {
      const signature = found.reduce((bits, table, id) => bits | (Number(table.has(point)) << id), 0);
      vectors.set(features(word, point, signature), index * featureCount);
      targets[index] = Number(expected.includes(point));
      reference[index] = Number(upstream.has(point));
      votes[index++] = signature;
    }
  }
  return { vectors, targets, reference, votes, words: words.length };
}

function estimate(data, index) {
  let linear = 0;
  for (let offset = index * featureCount; offset < (index + 1) * featureCount; offset++) {
    linear += weights[data.vectors[offset]];
  }
  return 1 / (1 + Math.exp(-linear));
}

function fit(data) {
  for (let epoch = 0; epoch < epochs; epoch++) {
    const rate = 0.08 / (1 + epoch * 0.4);
    // Both sources are interleaved before collection; alternate traversal
    // direction to reduce the effect of the final examples in each epoch.
    for (let order = 0; order < data.targets.length; order++) {
      const index = epoch % 2 === 0 ? order : data.targets.length - 1 - order;
      const step = rate * (data.targets[index] - estimate(data, index));
      for (let offset = index * featureCount; offset < (index + 1) * featureCount; offset++) {
        const feature = data.vectors[offset];
        weights[feature] = weights[feature] * (1 - rate * 0.002) + step;
      }
    }
  }
}

function measure(data, predict) {
  let fp = 0;
  let fn = 0;
  for (let i = 0; i < data.targets.length; i++) {
    const truth = data.targets[i];
    const got = predict(i);
    fp += Number(got && !truth);
    fn += Number(!got && truth);
  }
  return { fp, fn };
}

function calibrated(data, index, threshold) {
  return (keepShared && Boolean((data.votes[index] >> sharedIndex) & 1)) || estimate(data, index) >= threshold;
}

const trainingWords = [];
for (let index = 2000; index < 7000; index++) {
  for (const set of Object.values(datasets)) trainingWords.push(set.validation[index]);
}
fit(collect(trainingWords));
const thresholds = Array.from({ length: 39 }, (_, index) => (index + 1) / 40);
const selectionSets = Object.values(datasets).map((set) => collect(set.validation.slice(7000, 10000)));
const selectionBaseline = selectionSets.map((data) => measure(data, (i) => data.reference[i]));
const selection = new Map();
for (const threshold of thresholds) {
  const losses = selectionSets.flatMap((data, index) => {
    const reference = selectionBaseline[index];
    const candidate = measure(data, (i) => calibrated(data, i, threshold));
    return [candidate.fp / Math.max(1, reference.fp), candidate.fn / Math.max(1, reference.fn)];
  });
  selection.set(threshold, Math.max(...losses));
}
const threshold = [...selection].sort((a, b) => a[1] - b[1])[0][0];
const checks = [];

function compareShared(data) {
  const counts = { fpRemoved: 0, fpAdded: 0, fnRemoved: 0, fnAdded: 0 };
  for (let index = 0; index < data.targets.length; index++) {
    const shared = (data.votes[index] >> sharedIndex) & 1;
    const upstream = data.reference[index];
    if (shared === upstream) continue;
    if (data.targets[index]) {
      if (shared) counts.fnRemoved++;
      else counts.fnAdded++;
    } else if (shared) counts.fpAdded++;
    else counts.fpRemoved++;
  }
  return counts;
}

function checkSlice(start, end) {
  const results = {};
  for (const [source, set] of Object.entries(datasets)) {
    const testWords = set.test.slice(start, end);
    const data = collect(testWords);
    const report = { words: data.words, baseline: measure(data, (i) => data.reference[i]) };
    for (const [id, name] of Object.keys(sources).entries()) {
      report[name] = measure(data, (i) => (data.votes[i] >> id) & 1);
    }
    report.calibrated = measure(data, (i) => calibrated(data, i, threshold));
    report.sharedComparedToBaseline = compareShared(data);
    for (const { word } of testWords) {
      checks.push(["shared", "generated", left, right, word, applyPatterns(sharedTable, word, left, right).join()].join("\t"));
      checks.push(["de-1996", "upstream", left, right, word, applyPatterns(baseline, word, left, right).join()].join("\t"));
    }
    results[source] = report;
  }
  return results;
}

const results = checkSlice(12000, 18000);
const confirmation = checkSlice(18000, 20500);
const fresh = keepShared ? checkSlice(20500, 26500) : undefined;
const trainingSpellings = new Set(candidateWords.map(({ word }) => word));

function examples(file) {
  return readBoundaryCases(file).map(({ word, rule, expected, discouraged }) => {
    const data = keepShared ? collect([{ word, expected }]) : undefined;
    const calibratedPositions = data ? Array.from(data.targets, (_, index) => index)
      .filter((index) => calibrated(data, index, threshold)).map((index) => index + left) : undefined;
    return {
      word, rule, allowed: expected.join(), discouraged: discouraged.join() || "-",
      inPatternTraining: trainingSpellings.has(word),
      baseline: applyPatterns(baseline, word, left, right),
      shared: applyPatterns(sharedTable, word, left, right),
      calibrated: calibratedPositions,
    };
  });
}

const official = examples("german-rechtschreibrat.tsv");
const duden = keepShared ? examples("german-duden.tsv") : undefined;
writeFileSync(join(out, "checks.tsv"), checks.join("\n") + "\n");
writeFileSync(join(out, "results.json"), JSON.stringify({
  inputDigests: {
    wortliste: fileDigest(wortlistePath), wiki: fileDigest(wikiPath), upstream: fileDigest(upstreamPath),
    patterns: Object.fromEntries(Object.entries(sources).map(([name, file]) => [name, fileDigest(file)])),
  },
  sharedAgreement: shared.length, sharedDisagreeOrAmbiguous: sharedDisagree,
  patternTrainingWords: candidateWords.length, calibrationWords: trainingWords.length,
  thresholdWords: 6000, threshold, validationWorstRatio: selection.get(threshold), results, confirmation, official, fresh, duden,
}, null, 2) + "\n");
