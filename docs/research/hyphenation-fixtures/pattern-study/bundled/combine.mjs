import { createHash } from "node:crypto";
import { existsSync, mkdirSync, readFileSync, writeFileSync } from "node:fs";
import { join } from "node:path";
import { applyPatterns, loadPatterns, lower, positions } from "../matcher.mjs";
import { decodePatterns } from "../utfpatgen/train.mjs";

const [tag, previous, frozen, study, extra, upstream, output] = process.argv.slice(2);
const threshold = { nl: 1, it: 4 }[tag];
if (!threshold) throw new Error("expected nl or it");
const offset = Number(process.env.GOLEM_HYPH_BLIND_OFFSET ?? 0);
if (!Number.isSafeInteger(offset) || offset < 0) throw new Error("invalid blind offset");
const left = 2, right = 2;
const rank = (word) => createHash("sha256").update("golem-bundled-word-corpora-2026-12-05\0" + word).digest("hex");
const old = JSON.parse(readFileSync(join(previous, "results.json"), "utf8")).languages.find((x) => x.language === tag);
const validation = JSON.parse(readFileSync(frozen, "utf8")).find((x) => x.language === tag).validation;
const trials = JSON.parse(readFileSync(join(study, tag + ".trials.json"), "utf8"));
const reserved = new Set([...validation, ...trials.flatMap((trial) => trial.words)].map((item) => item.word));
const trained = new Set();
const names = ["local", "mixed", "mixed-strict"];
for (const file of [
  join(previous, "work", tag, old.selected, "words"),
  ...names.map((name) => join(study, "work", tag, name, "words")),
]) {
  for (const line of readFileSync(file, "utf8").split(/\r?\n/u)) trained.add(lower(line.trim().replaceAll("-", "")));
}

const eligible = new Map();
for (const line of readFileSync(extra, "utf8").split(/\r?\n/u)) {
  const parts = line.trim().normalize("NFC").split("-");
  const word = lower(parts.join(""));
  if (!/^\p{L}{4,64}$/u.test(word) || parts.some((piece) => !piece) || reserved.has(word) || trained.has(word)) continue;
  const digest = rank(word);
  if (Number.parseInt(digest.slice(0, 8), 16) % 10 !== 0) continue;
  const expected = positions(parts).filter((p) => p >= left && p <= [...word].length - right);
  if (!eligible.has(word)) eligible.set(word, { word, expected, digest });
  else if (eligible.get(word) && String(eligible.get(word).expected) !== String(expected)) eligible.set(word, null);
}
const confirmation = [...eligible.values()].filter(Boolean).sort((a, b) => a.digest < b.digest ? -1 : a.digest > b.digest ? 1 : 0)
  .slice(offset, offset + 4_000);
const sources = [["prior", readFileSync(join(previous, "patterns", tag + ".pat.txt"), "utf8")],
  ...names.map((name) => [name, decodePatterns(join(study, "work", tag, name, name + ".raw"))])];
const models = sources.map(([name, source]) => [name, loadPatterns(source)]);
const base = loadPatterns(readFileSync(join(upstream, "hyph-" + tag + ".pat.txt"), "utf8"));
const exceptionPath = join(upstream, "hyph-" + tag + ".hyp.txt");
const exceptions = new Map();
if (existsSync(exceptionPath)) {
  for (const line of readFileSync(exceptionPath, "utf8").trim().split(/\s+/u).filter(Boolean)) {
    exceptions.set(lower(line.replaceAll("-", "")), positions(line.split("-")));
  }
}
mkdirSync(join(output, "patterns"), { recursive: true });
for (const [name, source] of sources) writeFileSync(join(output, "patterns", tag + "-" + name + ".pat.txt"), source);

const checks = [];
const comparisons = [];
function compare(expected, actual, tally) {
  tally.fp += actual.filter((p) => !expected.includes(p)).length;
  tally.fn += expected.filter((p) => !actual.includes(p)).length;
}
for (const { corpus, words } of [...trials, { corpus: "blind-remainder", words: confirmation }]) {
  if (!words.length) continue;
  const baseline = { fp: 0, fn: 0 };
  const combination = { fp: 0, fn: 0 };
  for (const { word, expected } of words) {
    const known = applyPatterns(base, word, left, right, exceptions);
    checks.push([tag, "upstream", left, right, word, known.join(",")].join("\t"));
    compare(expected, known, baseline);
    const votes = new Map();
    for (const [name, model] of models) {
      const points = applyPatterns(model, word, left, right);
      checks.push([tag + "-" + name, "generated", left, right, word, points.join(",")].join("\t"));
      for (const point of points) votes.set(point, (votes.get(point) ?? 0) + 1);
    }
    const predicted = [...votes].filter(([, count]) => count >= threshold).map(([point]) => point);
    compare(expected, predicted, combination);
  }
  comparisons.push({ corpus, words: words.length, baseline, combination });
}
writeFileSync(join(output, tag + ".check.tsv"), checks.join("\n") + "\n");
writeFileSync(join(output, tag + ".json"), JSON.stringify({ tag, threshold, checks: checks.length, comparisons }, null, 2) + "\n");
writeFileSync(join(output, tag + ".blind.json"), JSON.stringify(confirmation) + "\n");
