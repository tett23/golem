import { createHash } from "node:crypto";
import { existsSync, mkdirSync, readFileSync, writeFileSync } from "node:fs";
import { join } from "node:path";
import { applyPatterns, loadPatterns, lower, positions } from "../matcher.mjs";
import { score } from "../learn.mjs";
import { build, decodePatterns, writeInput } from "../utfpatgen/train.mjs";

const [tag, bin, previous, study, combinations, upstream, output, reuse] = process.argv.slice(2);
const threshold = { nl: 1, it: 4 }[tag];
if (!threshold || !output) throw new Error("usage: distill.mjs it|nl utfpatgen previous study combinations upstream output [raw-patterns]");
const dutchProfile = process.env.GOLEM_HYPH_DISTILL_NL_PROFILE ?? "strict";
const profiles = {
  strict: [[1,4,1,10,3],[2,5,1,2,2],[2,6,1,8,3],[2,7,2,1,2],[3,8,1,7,3],[4,8,2,1,2]],
  middle: [[1,4,1,7,2],[2,5,1,2,2],[2,7,1,6,2],[3,8,1,1,2],[3,8,1,5,2],[4,8,1,1,2]],
  italian: [[1,4,1,18,2],[2,5,1,2,2],[2,7,1,19,3],[3,8,2,1,2],[3,8,1,18,3],[4,8,2,1,2]],
};
const settings = profiles[tag === "nl" ? dutchProfile : "italian"];
if (!settings) throw new Error("unknown distillation profile");
const hash = (word) => createHash("sha256").update("golem-distill-2026-12-05\0" + word).digest("hex");
const readJSON = (path) => JSON.parse(readFileSync(path, "utf8"));
const models = ["prior", "local", "mixed", "mixed-strict"].map((name) =>
  loadPatterns(readFileSync(join(combinations, "patterns", tag + "-" + name + ".pat.txt"), "utf8"))
);
const words = new Set();
const old = readJSON(join(previous, "results.json")).languages.find((x) => x.language === tag);
for (const file of [join(previous, "work", tag, old.selected, "words"), join(study, "work", tag, "mixed", "words")]) {
  for (const line of readFileSync(file, "utf8").split(/\r?\n/u)) {
    const word = lower(line.trim().replaceAll("-", ""));
    if (/^\p{L}{4,64}$/u.test(word)) words.add(word);
  }
}
const trials = readJSON(join(study, tag + ".trials.json"));
trials.push({ corpus: "blind-remainder", words: readJSON(join(combinations, tag + ".blind.json")) });
for (const { words: trial } of trials) {
  for (const { word } of trial) {
    if (words.has(word)) throw new Error("training and test overlap: " + word);
  }
}
const labels = [...words].map((word) => [hash(word), word]).sort(([a], [b]) => a < b ? -1 : a > b ? 1 : 0)
  .slice(0, 145_000).map(([, word]) => {
    const votes = new Map();
    for (const model of models) {
      for (const p of applyPatterns(model, word, 2, 2)) votes.set(p, (votes.get(p) ?? 0) + 1);
    }
    return { word, expected: [...votes].filter(([, c]) => c >= threshold).map(([p]) => p) };
  });
mkdirSync(output, { recursive: true });
writeInput(labels, output, 2, 2);
const source = reuse ? decodePatterns(reuse) : await build(bin, "distilled", settings, output);
writeFileSync(join(output, tag + ".pat.txt"), source);
const candidate = loadPatterns(source);
const file = join(upstream, "hyph-" + tag);
const baseline = loadPatterns(readFileSync(file + ".pat.txt", "utf8"));
const exceptions = new Map();
if (existsSync(file + ".hyp.txt")) {
  for (const row of readFileSync(file + ".hyp.txt", "utf8").trim().split(/\s+/u)) {
    exceptions.set(lower(row.replaceAll("-", "")), positions(row.split("-")));
  }
}
const checks = [];
const comparisons = [];
for (const { corpus, words: trial } of trials) {
  const prior = score(trial, baseline, 2, 2, exceptions);
  const next = score(trial, candidate, 2, 2);
  comparisons.push({ corpus, baseline: prior.stats, candidate: next.stats });
  for (const [i, { word }] of trial.entries()) {
    checks.push([tag, "upstream", 2, 2, word, prior.predictions[i].join(",")].join("\t"));
    checks.push([tag, "generated", 2, 2, word, next.predictions[i].join(",")].join("\t"));
  }
}
writeFileSync(join(output, tag + ".check.tsv"), checks.join("\n") + "\n");
writeFileSync(join(output, tag + ".json"), JSON.stringify({
  tag, threshold, checks: checks.length, training: labels.length, patterns: candidate.table.size, comparisons,
}, null, 2) + "\n");
