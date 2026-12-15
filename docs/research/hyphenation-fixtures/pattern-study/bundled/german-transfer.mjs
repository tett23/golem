import { mkdirSync, readFileSync, writeFileSync } from "node:fs";
import { join, resolve } from "node:path";
import { score, train } from "../learn.mjs";
import { applyPatterns, loadPatterns } from "../matcher.mjs";
import { build, writeInput } from "../utfpatgen/train.mjs";
import { left, readWords, right, split } from "./german-words.mjs";

const [wortlistePath, wikiPath, upstreamPath, out, utfpatgen] = process.argv.slice(2).map((path) => resolve(path));
const reuse = process.env.GOLEM_DE_REUSE === "1";
const expanded = process.env.GOLEM_DE_EXPANDED === "1";
if (expanded && !utfpatgen && !reuse) throw new Error("expanded training requires UTFPatgen");

const wortliste = readWords(wortlistePath, "-");
const wiki = readWords(wikiPath, "·");
const datasets = { wortliste: split(wortliste, wiki), wiki: split(wiki, wortliste) };
const baseline = loadPatterns(readFileSync(upstreamPath, "utf8"));
const validation = Object.values(datasets).flatMap((set) => set.validation.slice(0, 2000));
const counts = Object.fromEntries(Object.entries(datasets).map(([name, set]) => [
  name, Object.fromEntries(Object.entries(set).map(([bucket, words]) => [bucket, words.length])),
]));
const candidates = {};
mkdirSync(out, { recursive: true });
const stratumSize = expanded ? 100000 : 32000;
const mixedStratumSize = expanded ? 50000 : 16000;
for (const [name, words] of Object.entries({
  wortliste: datasets.wortliste.train.slice(0, stratumSize),
  wiki: datasets.wiki.train.slice(0, stratumSize),
  mixed: [
    ...datasets.wortliste.train.slice(0, mixedStratumSize),
    ...datasets.wiki.train.slice(0, mixedStratumSize),
  ],
})) {
  const destination = join(out, name + ".pat.txt");
  if (reuse) {
    candidates[name] = loadPatterns(readFileSync(destination, "utf8"));
    continue;
  }
  let patterns;
  let profile = "utfpatgen";
  if (utfpatgen) {
    const directory = join(out, name);
    mkdirSync(directory, { recursive: true });
    writeInput(words, directory, left, right);
    const settings = [
      [1, 4, 1, 15, 3], [2, 5, 1, 2, 2], [2, 6, 1, 12, 3], [2, 7, 2, 1, 2],
    ];
    if (expanded) settings.push([3, 8, 1, 10, 4], [3, 8, 2, 1, 2]);
    patterns = await build(utfpatgen, profile, settings, directory);
  } else {
    const candidate = train(words, validation, left, right);
    patterns = candidate.patterns.join("\n") + "\n";
    profile = candidate.profile;
  }
  candidates[name] = loadPatterns(patterns);
  writeFileSync(destination, patterns);
  console.error(name, words.length, profile, candidates[name].table.size);
}

const results = {};
const checks = [];
const testStart = expanded ? 6000 : 0;
for (const [source, set] of Object.entries(datasets)) {
  const tests = set.test.slice(testStart, testStart + 6000);
  const models = { baseline, ...candidates };
  results[source] = {};
  for (const [name, model] of Object.entries(models)) {
    const { stats, predictions } = score(tests, model, left, right);
    results[source][name] = stats;
    const file = name === "baseline" ? "de-1996" : name;
    const origin = name === "baseline" ? "upstream" : "generated";
    tests.forEach(({ word }, index) => {
      checks.push([file, origin, left, right, word, predictions[index].join(",")].join("\t"));
    });
  }
  for (const vote of [1, 2, 3]) {
    let fp = 0;
    let fn = 0;
    for (const { word, expected } of tests) {
      const marks = new Map();
      for (const model of Object.values(candidates)) {
        for (const point of applyPatterns(model, word, left, right)) {
          marks.set(point, (marks.get(point) ?? 0) + 1);
        }
      }
      fp += [...marks].filter(([point, votes]) => votes >= vote && !expected.includes(point)).length;
      fn += expected.filter((point) => (marks.get(point) ?? 0) < vote).length;
    }
    results[source]["votes" + vote] = { fp, fn };
  }
}
writeFileSync(join(out, "results.json"), JSON.stringify({ counts, results }, null, 2) + "\n");
writeFileSync(join(out, "checks.tsv"), checks.join("\n") + "\n");
