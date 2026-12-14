import { mkdirSync, readFileSync, writeFileSync } from "node:fs";
import { join } from "node:path";
import { applyPatterns, loadPatterns } from "../matcher.mjs";
import { left, readBoundaryCases, readWords, right, split } from "./german-words.mjs";

const [wortlistePath, wikiPath, upstreamPath, previous, shared, out] = process.argv.slice(2);
if (!out) throw new Error("usage: german-repair.mjs wortliste wiki upstream previous shared output");
mkdirSync(out, { recursive: true });
const wortliste = readWords(wortlistePath, "-");
const wiktionary = readWords(wikiPath, "·");
const tables = {
  upstream: upstreamPath,
  shared: join(shared, "shared.pat.txt"),
  wort: join(previous, "wortliste.pat.txt"),
  wiki: join(previous, "wiki.pat.txt"),
  mix: join(previous, "mixed.pat.txt"),
};
const models = Object.entries(tables).map(([name, source]) => [name, loadPatterns(readFileSync(source, "utf8"))]);
const combine = (a, b) => [...new Set([...a, ...b])].sort((x, y) => x - y);
const nearby = (points, point) => points.some((other) => Math.abs(other - point) === 1);
const votes = ({ wort, wiki, mix }, point) => [wort, wiki, mix].filter((points) => points.includes(point)).length;
const supported = (predictions) => combine(combine(predictions.wort, predictions.wiki), predictions.mix)
  .filter((point) => votes(predictions, point) >= 2);
const methods = {
  upstream: (points) => points.upstream,
  shared: (points) => points.shared,
  fallbackUpstream: ({ shared, upstream }) => shared.length ? shared : upstream,
  fallbackWort: ({ shared, wort }) => shared.length ? shared : wort,
  fallbackNativeVoting: (points) => points.shared.length ? points.shared : supported(points),
  clusterUpstream: ({ shared, upstream }) => combine(shared, upstream.filter((point) => !nearby(shared, point))),
  adjacentUpstream: ({ shared, upstream }) => combine(shared, upstream.filter((point) => nearby(shared, point))),
  unionUpstream: ({ shared, upstream }) => combine(shared, upstream),
  corroboratedUpstream: (points) => combine(points.shared, points.upstream.filter((point) => votes(points, point) >= 1)),
  twiceCorroboratedUpstream: (points) => combine(points.shared, points.upstream.filter((point) => votes(points, point) >= 2)),
  secondNative: (points) => combine(points.shared, supported(points)),
};
const predict = (word) => Object.fromEntries(models.map(([name, table]) => [name, applyPatterns(table, word, left, right)]));
const checks = [];

function evaluate(rows, recordChecks = false) {
  const counts = Object.fromEntries(Object.keys(methods).map((name) => [name, { fp: 0, fn: 0, missedAll: 0, added: 0 }]));
  for (const { word, expected, discouraged } of rows) {
    const predictions = predict(word);
    if (recordChecks) {
      checks.push(["de-1996", "upstream", left, right, word, predictions.upstream.join()].join("\t"));
      checks.push(["shared", "generated", left, right, word, predictions.shared.join()].join("\t"));
    }
    for (const [name, method] of Object.entries(methods)) {
      const found = method(predictions);
      const score = counts[name];
      score.fp += found.filter((point) => discouraged ? discouraged.includes(point) : !expected.includes(point)).length;
      score.fn += expected.filter((point) => !found.includes(point)).length;
      score.missedAll += Number(expected.length > 0 && !expected.some((point) => found.includes(point)));
      score.added += found.filter((point) => !predictions.shared.includes(point)).length;
    }
  }
  return { words: rows.length, counts };
}

const results = {};
for (const [name, source, other] of [["wort", wortliste, wiktionary], ["wiki", wiktionary, wortliste]]) {
  const rows = split(source, other);
  results[name] = {
    selection: evaluate(rows.validation.slice(7000, 10000)),
    first: evaluate(rows.test.slice(12000, 18000)),
    confirmation: evaluate(rows.test.slice(18000, 20500)),
    fresh: evaluate(rows.test.slice(20500, 26500), true),
    validationRemaining: evaluate(rows.validation.slice(10000)),
  };
}
const official = readBoundaryCases("german-rechtschreibrat.tsv");
const duden = readBoundaryCases("german-duden.tsv");
const sharedTraining = new Set(readFileSync(join(shared, "shared", "words"), "utf8").trimEnd().split("\n")
  .map((word) => word.replaceAll("-", "")));
results.official = evaluate(official, true);
results.officialDetails = official.map((row) => ({ ...row, ...predict(row.word) }));
results.duden = evaluate(duden, true);
results.dudenOutsideSharedTraining = evaluate(duden.filter(({ word }) => !sharedTraining.has(word)));
results.dudenDetails = duden.map((row) => ({ ...row, inSharedTraining: sharedTraining.has(row.word), ...predict(row.word) }));
writeFileSync(join(out, "results.json"), JSON.stringify(results, null, 2) + "\n");
writeFileSync(join(out, "checks.tsv"), checks.join("\n") + "\n");
