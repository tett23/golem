import { readFileSync, existsSync } from "node:fs";
import { applyPatterns, loadPatterns, lower, positions } from "../matcher.mjs";
import { score } from "../learn.mjs";

const [format, source, generated, upstream, rightText, ...trainingFiles] = process.argv.slice(2);
const left = 2;
const right = Number(rightText);
const trained = new Set();
for (const path of trainingFiles) {
  for (const row of readFileSync(path, "utf8").split(/\r?\n/u)) trained.add(lower(row.trim().replaceAll("-", "")));
}
const normalize = (paths) => {
  const map = new Map();
  for (const form of paths) {
    const word = lower(form.replaceAll("-", "").normalize("NFC"));
    if (!/^\p{L}+$/u.test(word)) continue;
    const indices = positions(form.normalize("NFC").split("-"));
    if (!map.has(word)) map.set(word, indices);
    else if (map.get(word) && String(map.get(word)) !== String(indices)) map.set(word, null);
  }
  return map;
};
const baseline = loadPatterns(readFileSync(upstream, "utf8"));
const candidate = loadPatterns(readFileSync(generated, "utf8"));
const exceptionPath = upstream.replace(/\.pat\.txt$/u, ".hyp.txt");
const exceptions = existsSync(exceptionPath)
  ? normalize(readFileSync(exceptionPath, "utf8").trim().split(/\s+/u))
  : new Map();
const input = readFileSync(source, "utf8").trim().split(/\r?\n/u);

if (format === "wlh") {
  const words = normalize(input);
  const examples = [];
  for (const [word, expected] of words) {
    if (!expected || trained.has(word) || [...word].length < left + right) continue;
    examples.push({ word, expected: expected.filter((p) => p >= left && p <= [...word].length - right) });
  }
  process.stdout.write(JSON.stringify({
    count: input.length, evaluated: examples.length,
    baseline: score(examples, baseline, left, right, exceptions).stats,
    candidate: score(examples, candidate, left, right).stats,
  }, null, 2) + "\n");
} else if (format === "partial-tsv") {
  const checks = input.slice(1).map((row) => {
    const [word, yes, no, rule] = row.split("\t");
    const boundaries = (text) => text.split(",").filter(Boolean).map((prefix) => {
      if (!word.startsWith(prefix)) throw new Error("invalid marked prefix " + prefix);
      return [...prefix].length;
    });
    const required = boundaries(yes);
    const forbidden = boundaries(no);
    const results = (model, lexicon) => {
      const breaks = applyPatterns(model, word, left, right, lexicon);
      return { breaks, missed: required.filter((p) => !breaks.includes(p)),
        forbidden: forbidden.filter((p) => breaks.includes(p)) };
    };
    return { word, rule, required, forbidden, seen: trained.has(word),
      candidate: results(candidate), baseline: results(baseline, exceptions) };
  });
  process.stdout.write(JSON.stringify(checks, null, 2) + "\n");
} else {
  throw new Error("expected wlh or partial-tsv");
}
