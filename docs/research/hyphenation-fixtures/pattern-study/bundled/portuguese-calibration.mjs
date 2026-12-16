import { createHash } from "node:crypto";
import { mkdirSync, readFileSync, writeFileSync } from "node:fs";
import { join, resolve } from "node:path";
import { score } from "../learn.mjs";
import { applyPatterns, loadPatterns, lower, positions } from "../matcher.mjs";
import { build, writeInput } from "../utfpatgen/train.mjs";
import { left, loadWords, official, reserved, right } from "./portuguese-words.mjs";

const [bin, porlexPath, wikiPath, upstream, portalFile, out] = process.argv.slice(2).map((arg) => resolve(arg));
if (!out) throw new Error("usage: portuguese-calibration.mjs utfpatgen porlex wiki upstream portal.json output");
const read = (path) => readFileSync(path, "utf8");
const fileDigest = (path) => createHash("sha256").update(readFileSync(path)).digest("hex");
const porlex = loadWords(porlexPath, 5);
const wiki = loadWords(wikiPath, 5);
const baseline = loadPatterns(read(join(upstream, "hyph-pt.pat.txt")));
const exceptionsText = read(join(upstream, "hyph-pt.hyp.txt"));
const exceptions = new Map(exceptionsText.trim().split(/\s+/u)
  .map((line) => [lower(line.replaceAll("-", "")), positions(line.split("-"))]));
const { rowsSha256: portalDigest, corpora: portal } = JSON.parse(read(portalFile));
const settings = {
  strict9: [
    [1, 4, 1, 22, 4], [2, 5, 1, 2, 2], [2, 6, 1, 24, 5], [2, 7, 3, 1, 2], [3, 8, 1, 10, 3],
    [3, 9, 3, 1, 2], [3, 10, 1, 6, 3], [3, 11, 3, 1, 2], [4, 12, 1, 3, 3],
  ],
  compact9: [
    [1, 4, 1, 15, 3], [2, 5, 1, 2, 2], [2, 6, 1, 12, 3], [2, 7, 2, 1, 2], [3, 8, 1, 6, 2],
    [3, 9, 2, 1, 2], [3, 10, 1, 4, 2], [3, 11, 2, 1, 2], [4, 12, 1, 2, 2],
  ],
  permissive9: [
    [1, 4, 1, 3, 2], [2, 5, 1, 1, 2], [2, 6, 1, 5, 2], [2, 7, 2, 1, 2], [3, 8, 1, 3, 2],
    [3, 9, 2, 1, 2], [3, 10, 1, 3, 2], [3, 11, 2, 1, 2], [4, 12, 1, 2, 2],
  ],
};

function hash(salt, word) {
  return createHash("sha256").update(salt + "\0" + word).digest()[0];
}

const groups = {};
const train = [];
let sharedTrainingWords = 0;
for (const [name, rows, other] of [["porlex", porlex, wiki], ["wiki", wiki, porlex]]) {
  const old = [];
  const fresh = [];
  const validation = [];
  const short = [];
  for (const [word, expected] of rows) {
    if (expected === null || reserved.has(word)) continue;
    const row = { word, expected };
    if (other.has(word)) {
      if (name === "porlex" && word.length >= 6 && other.get(word)?.join() === expected.join()) {
        train.push(row);
        sharedTrainingWords++;
      }
      continue;
    }
    const oldPartition = hash("golem-pt-transfer-v1", word);
    if (word.length === 5) short.push(row);
    else if (oldPartition >= 207) old.push(row);
    else if (oldPartition >= 176) validation.push(row);
    else if (hash("golem-pt-sol-v1", word) < 40) fresh.push(row);
    else train.push(row);
  }
  groups[name] = { old, fresh, validation, short };
}

function contexts(padded, point, callback) {
  for (let before = 1; before <= Math.min(7, point); before++) {
    for (let after = 1; after <= Math.min(7, padded.length - point) && before + after <= 10; after++) {
      callback(padded.slice(point - before, point) + "|" + padded.slice(point, point + after));
    }
  }
}

function collectCorrections(rows) {
  const candidates = new Map();
  const prepared = rows.map(({ word, expected }) => ({
    word, expected, found: applyPatterns(baseline, word, left, right, exceptions),
  }));
  for (const { word, expected, found } of prepared) {
    for (let point = left; point <= word.length - right; point++) {
      if (expected.includes(point) === found.includes(point)) continue;
      contexts("." + word + ".", point + 1, (key) => {
        if (!candidates.has(key)) candidates.set(key, { add: [], remove: [], addBad: 0, removeBad: 0 });
      });
    }
  }
  for (const [id, { word, expected, found }] of prepared.entries()) {
    for (let point = left; point <= word.length - right; point++) {
      contexts("." + word + ".", point + 1, (key) => {
        const candidate = candidates.get(key);
        if (!candidate) return;
        const occurrence = id + ":" + point;
        if (expected.includes(point)) {
          if (found.includes(point)) candidate.removeBad++;
          else candidate.add.push(occurrence);
        } else {
          if (found.includes(point)) candidate.remove.push(occurrence);
          else candidate.addBad++;
        }
      });
    }
  }
  return candidates;
}

function merge(corrections) {
  const table = new Map(baseline.table);
  for (const [key, weights] of loadPatterns(corrections.join("\n")).table) {
    const oldWeights = table.get(key);
    table.set(key, oldWeights ? weights.map((weight, index) => Math.max(weight, oldWeights[index])) : weights);
  }
  return [...table].map(([key, weights]) =>
    [...key].map((letter, index) => (weights[index] || "") + letter).join("") + (weights.at(-1) || "")
  ).join("\n") + "\n";
}

function selectCorrections(candidates, sets) {
  const cache = new Map();
  const trials = [];
  const baselineScores = sets.map((rows) => score(rows, baseline, left, right, exceptions).stats);
  for (const minimum of [2, 3, 4, 5, 7, 10, 12]) {
    for (const penalty of [1, 2, 4, 8, 10000]) {
      const ranked = [...candidates].flatMap(([key, row]) => [
        { pattern: key.replace("|", "7"), good: row.add, bad: row.addBad * penalty },
        { pattern: key.replace("|", "8"), good: row.remove, bad: row.removeBad * penalty },
      ]).filter(({ good, bad }) => good.length - bad >= minimum).sort((a, b) =>
        (b.good.length - b.bad) - (a.good.length - a.bad) || a.pattern.length - b.pattern.length ||
        (a.pattern < b.pattern ? -1 : 1)
      );
      for (const budget of [5, 10, 20, 40, 100]) {
        const selected = [];
        const covered = new Set();
        for (const { pattern, good, bad } of ranked) {
          if (good.filter((key) => !covered.has(key)).length - bad < minimum) continue;
          good.forEach((key) => covered.add(key));
          selected.push(pattern);
          if (selected.length >= budget) break;
        }
        const key = selected.join("\n");
        if (!cache.has(key)) {
          const model = loadPatterns(merge(selected));
          cache.set(key, sets.map((rows) => score(rows, model, left, right, exceptions).stats));
        }
        const validation = cache.get(key);
        const loss = validation.reduce((sum, { fp, fn }, index) =>
          sum + 5 * (fp - baselineScores[index].fp) + (fn - baselineScores[index].fn), 0);
        trials.push({ minimum, penalty, budget, selected, validation, loss });
      }
    }
  }
  return trials.sort((a, b) => a.loss - b.loss || a.selected.length - b.selected.length || b.penalty - a.penalty)[0];
}

const models = { baseline };
for (const [profile, config] of Object.entries(settings)) {
  const file = join(out, profile + ".pat.txt");
  if (process.env.GOLEM_PT_CALIBRATION_REUSE !== "1") {
    const directory = join(out, profile);
    mkdirSync(directory, { recursive: true });
    writeInput(train, directory, left, right);
    writeFileSync(file, await build(bin, profile, config, directory));
  }
  models[profile] = loadPatterns(read(file));
}
const { selected, ...selection } = selectCorrections(
  collectCorrections(train), Object.values(groups).map((group) => group.validation),
);
const merged = merge(selected);
writeFileSync(join(out, "overlay.pat.txt"), merged);
writeFileSync(join(out, "overlay.hyp.txt"), exceptionsText);
models.overlay = loadPatterns(merged);
const sets = {
  ...Object.fromEntries(Object.entries(groups).flatMap(([source, group]) =>
    Object.entries(group).map(([partition, words]) => [source + "/" + partition, words]))),
  ...Object.fromEntries(Object.entries(portal).map(([group, words]) => ["portal/" + group, words])),
};
const checks = [];
const scores = {};
for (const [name, model] of Object.entries(models)) {
  const modelExceptions = name === "baseline" || name === "overlay" ? exceptions : undefined;
  scores[name] = {};
  for (const [group, words] of Object.entries(sets)) {
    const { stats, predictions } = score(words, model, left, right, modelExceptions);
    scores[name][group] = stats;
    if (name === "overlay") {
      for (const [index, { word }] of words.entries()) {
        checks.push([name, "generated", left, right, word, predictions[index].join()].join("\t"));
      }
    }
  }
  const baseXX = { words: official.length, fp: 0, fn: 0 };
  for (const { word, expected, kind, forbidden } of official) {
    const found = applyPatterns(model, word, left, right, modelExceptions);
    baseXX.fp += kind === "only"
      ? found.filter((point) => !expected.includes(point)).length : Number(found.includes(forbidden));
    baseXX.fn += expected.filter((point) => !found.includes(point)).length;
  }
  scores[name].baseXX = baseXX;
}
writeFileSync(join(out, "checks.tsv"), checks.join("\n") + "\n");
writeFileSync(join(out, "results.json"), JSON.stringify({
  porlexDigest: fileDigest(porlexPath), wikiDigest: fileDigest(wikiPath), portalDigest,
  trainingWords: train.length, sharedTrainingWords, selection: { ...selection, patterns: selected.length }, scores,
}, null, 2) + "\n");
