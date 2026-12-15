import { createHash } from "node:crypto";
import { mkdirSync, readFileSync, writeFileSync } from "node:fs";
import { join, resolve } from "node:path";
import { score } from "../learn.mjs";
import { applyPatterns, loadPatterns, lower, positions } from "../matcher.mjs";
import { build, writeInput } from "../utfpatgen/train.mjs";
import { left, loadWords, official, reserved, right } from "./portuguese-words.mjs";

const [bin, porlexPath, wikiPath, upstream, out] = process.argv.slice(2, 7).map((arg) => resolve(arg));
const shortOnly = process.argv[7] === "--short-only";
const profiles = {
  compact: [[1, 4, 1, 15, 3], [2, 5, 1, 2, 2], [2, 6, 1, 12, 3], [2, 7, 2, 1, 2]],
  strict: [[1, 4, 1, 22, 4], [2, 5, 1, 2, 2], [2, 6, 1, 24, 5], [2, 7, 3, 1, 2]],
};

function split(rows, other) {
  const buckets = { train: [], validation: [], test: [] };
  for (const [word, expected] of rows) {
    if (expected === null || other.has(word) || reserved.has(word)) continue;
    const digest = createHash("sha256").update("golem-pt-transfer-v1\0" + word).digest();
    const bucket = digest[0] < 176 ? "train" : digest[0] < 207 ? "validation" : "test";
    buckets[bucket].push({ word, expected, digest });
  }
  for (const bucket of Object.values(buckets)) {
    bucket.sort((a, b) => Buffer.compare(a.digest, b.digest));
  }
  return buckets;
}

const porlex = loadWords(porlexPath);
const wiki = loadWords(wikiPath);
const datasets = { porlex: split(porlex, wiki), wiki: split(wiki, porlex) };
const baseline = loadPatterns(readFileSync(join(upstream, "hyph-pt.pat.txt"), "utf8"));
const exceptions = new Map(readFileSync(join(upstream, "hyph-pt.hyp.txt"), "utf8").trim().split(/\s+/u)
  .map((line) => [lower(line.replaceAll("-", "")), positions(line.split("-"))]));

if (shortOnly) {
  const shortPorlex = loadWords(porlexPath, 5, 5);
  const shortWiki = loadWords(wikiPath, 5, 5);
  const shortSets = { porlex: [shortPorlex, shortWiki], wiki: [shortWiki, shortPorlex] };
  const models = { baseline };
  for (const name of Object.keys(shortSets).concat("mixed")) {
    models[name] = loadPatterns(readFileSync(join(out, name + ".pat.txt"), "utf8"));
  }
  const result = {};
  for (const [source, [rows, other]] of Object.entries(shortSets)) {
    const tests = [...rows].filter(([word, expected]) => expected !== null && !other.has(word) && !reserved.has(word))
      .map(([word, expected]) => ({ word, expected }));
    result[source] = Object.fromEntries(Object.entries(models).map(([name, model]) => [
      name, score(tests, model, left, right, name === "baseline" ? exceptions : undefined).stats,
    ]));
  }
  writeFileSync(join(out, "short-words.json"), JSON.stringify(result, null, 2) + "\n");
  process.exit(0);
}

const validation = Object.values(datasets).map((set) => set.validation);
const counts = Object.fromEntries(Object.entries(datasets).map(([name, set]) => [
  name, Object.fromEntries(Object.entries(set).map(([bucket, words]) => [bucket, words.length])),
]));

const candidates = {};
const selected = {};
for (const [name, words] of Object.entries({
  porlex: datasets.porlex.train,
  wiki: datasets.wiki.train,
  mixed: [...datasets.porlex.train, ...datasets.wiki.train],
})) {
  const dir = join(out, name);
  mkdirSync(dir, { recursive: true });
  writeInput(words, dir, left, right);
  let best = Infinity;
  for (const [profile, settings] of Object.entries(profiles)) {
    const text = await build(bin, profile, settings, dir);
    const model = loadPatterns(text);
    const loss = validation.reduce((sum, set) => {
      const { stats } = score(set, model, left, right);
      return sum + (5 * stats.fp + stats.fn) / stats.gold;
    }, 0);
    if (loss < best) {
      best = loss;
      candidates[name] = model;
      selected[name] = { profile, loss, patterns: model.table.size };
      writeFileSync(join(out, name + ".pat.txt"), text);
    }
  }
  console.error(name, words.length, selected[name]);
}

const results = {};
for (const [source, { test }] of Object.entries(datasets)) {
  results[source] = Object.fromEntries(Object.entries({ baseline, ...candidates }).map(([name, model]) => [
    name, score(test, model, left, right, name === "baseline" ? exceptions : undefined).stats,
  ]));
}
writeFileSync(join(out, "results.json"), JSON.stringify({ counts, selected, results }, null, 2) + "\n");

const officialResults = {};
const officialRows = [];
for (const [name, model] of Object.entries({ baseline, ...candidates })) {
  const counts = { words: official.length, expected: 0, fp: 0, fn: 0 };
  for (const { word, expected, kind, forbidden } of official) {
    const found = applyPatterns(model, word, left, right, name === "baseline" ? exceptions : undefined);
    counts.expected += expected.length;
    counts.fn += expected.filter((point) => !found.includes(point)).length;
    counts.fp += kind === "only"
      ? found.filter((point) => !expected.includes(point)).length
      : Number(found.includes(forbidden));
    officialRows.push({ name, word, found });
  }
  officialResults[name] = counts;
}
writeFileSync(join(out, "base-xx.json"), JSON.stringify({ officialResults, officialRows }, null, 2) + "\n");
