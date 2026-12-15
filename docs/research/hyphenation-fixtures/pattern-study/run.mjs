import { createHash } from "node:crypto";
import { mkdirSync, readdirSync, readFileSync, writeFileSync } from "node:fs";
import { join } from "node:path";
import { loadPatterns, lower, positions } from "./matcher.mjs";
import { score, train } from "./learn.mjs";

const [source, benchmark, upstream, output, checkCases, mode] = process.argv.slice(2);
if (!output) throw new Error("usage: node run.mjs wiktextract.jsonl pat-gen-opt hyph-utf8-patterns-txt output [check.tsv]");
const lookup = (language) => {
  if (!corpus.has(language)) corpus.set(language, new Map());
  return corpus.get(language);
};
const corpus = new Map();
const hash = (word) => createHash("sha256").update("golem-hyphenation-2026-12-05\0").update(word).digest();
const minima = { en: [2, 3], pt: [2, 3] };
const aliases = { de: ["de-1996"], en: ["en-us", "en-gb"] };
const alphabetic = /^\p{L}[\p{L}\p{M}]*$/u;
const graphemes = new Intl.Segmenter("und", { granularity: "grapheme" });

function example(parts) {
  const combined = parts.join("");
  if (combined !== combined.normalize("NFC")) return;
  const word = lower(combined);
  if (!alphabetic.test(word) || parts.some((part) => !part)) return;
  const expected = positions(parts);
  const boundaries = new Set(Array.from(graphemes.segment(word), ({ index }) => [...word.slice(0, index)].length));
  if (expected.every((point) => boundaries.has(point))) return { word, expected };
}

function add(language, item) {
  const rows = lookup(language);
  if (!rows.has(item.word)) rows.set(item.word, item);
  const previous = rows.get(item.word);
  if (previous && String(previous.expected) !== String(item.expected)) rows.set(item.word, null);
}

function readWordList(path, target, accept) {
  const lines = readFileSync(path, "utf8").trim().split(/\r?\n/u);
  const threshold = Math.min(2 ** 32, Math.ceil(2 ** 32 * target / lines.length));
  const forms = new Map();
  for (const line of lines) {
    const parts = line.trim().normalize("NFC").split("-");
    const word = lower(parts.join(""));
    if (!alphabetic.test(word)) continue;
    const digest = hash(word);
    if (digest.readUInt32BE(4) >= threshold || !accept(word, digest)) continue;
    const item = example(parts);
    if (!item) continue;
    if (!forms.has(word)) forms.set(word, item);
    const previous = forms.get(word);
    if (previous && String(previous.expected) !== String(item.expected)) forms.set(word, null);
  }
  return forms;
}

for (const line of readFileSync(source, "utf8").trim().split("\n")) {
  const row = JSON.parse(line);
  const item = example(row.parts);
  if (item) add(row.language, item);
}

const extraSources = [];
for (const language of ["cs", "de", "el", "es", "it", "nl", "pl", "pt", "ru", "tr", "uk", "is"]) {
  const directory = join("data", language, language === "is" ? "hyphenation-is" : "wiktionary");
  const filenames = readdirSync(join(benchmark, directory)).filter((name) => name.endsWith(".wlh"));
  if (filenames.length !== 1) throw new Error("expected one word list in " + directory);
  const path = join(directory, filenames[0]);
  const rows = readWordList(join(benchmark, path), 24_000, () => true);
  extraSources.push({ language, path, words: [...rows.values()].filter(Boolean).length });
  for (const [word, item] of rows) {
    if (item) add(language, item);
    else lookup(language).set(word, null);
  }
}

const clamp = (item, left, right) => ({
  ...item,
  expected: item.expected.filter((point) => point >= left && [...item.word].length - point >= right),
});
const baselineFiles = new Set(readdirSync(upstream));
const curated = {
  cs: "data/cs/cshyphen_ujc/cs-lemma-ujc-1.wlh",
  de: "data/de/wortliste/wortliste.wlh",
};

function readBaseline(tag) {
  const base = join(upstream, "hyph-" + tag);
  const model = loadPatterns(readFileSync(base + ".pat.txt", "utf8"));
  const exceptions = new Map();
  if (baselineFiles.has("hyph-" + tag + ".hyp.txt")) {
    for (const entry of readFileSync(base + ".hyp.txt", "utf8").trim().split(/\s+/u).filter(Boolean)) {
      const parts = entry.split("-");
      exceptions.set(lower(parts.join("")), positions(parts));
    }
  }
  return { model, exceptions };
}

mkdirSync(join(output, "patterns"), { recursive: true });
const counts = [];
const cases = [];
const comparisons = [];
const exported = [];
for (const language of [...corpus.keys()].sort()) {
  const [left, right] = minima[language] ?? [2, 2];
  const rows = corpus.get(language);
  const partitions = { train: [], validation: [], test: [] };
  for (const [word, item] of rows) {
    if (!item || [...word].length < left + right) continue;
    const bucket = hash(word).readUInt32BE(0) % 10;
    const partition = bucket === 0 ? "test" : bucket === 1 ? "validation" : "train";
    partitions[partition].push(clamp(item, left, right));
  }
  const { train: training, validation, test } = partitions;
  if (training.length < 20 || !validation.length || !test.length) continue;

  const tags = (aliases[language] ?? [language]).filter((tag) => baselineFiles.has("hyph-" + tag + ".pat.txt"));
  const trials = [{ corpus: "heldout", words: test }];
  if (curated[language]) {
    const rowsOutside = readWordList(join(benchmark, curated[language]), 3000, (word) => !rows.has(word));
    const words = [...rowsOutside.values()].filter((item) => item && [...item.word].length >= left + right)
      .map((item) => clamp(item, left, right));
    if (words.length) trials.push({ corpus: "curated", words });
  }
  if (mode === "--export-gold") {
    exported.push({ language, left, right, tags, validation, trials });
    continue;
  }
  const candidate = train(training, validation, left, right);
  const name = language + ".pat.txt";
  if (candidate.patterns.length) writeFileSync(join(output, "patterns", name), candidate.patterns.join("\n") + "\n");
  counts.push({ language, left, right, train: training.length, validation: validation.length,
    test: test.length, patterns: candidate.patterns.length, profile: candidate.profile });
  for (const trial of trials) {
    const generated = score(trial.words, candidate.model, left, right);
    for (const [i, { word }] of trial.words.entries()) {
      cases.push([language, "generated", left, right, word, generated.predictions[i].join(",")].join("\t"));
    }
    const baselines = tags.map((tag) => {
      const { model, exceptions } = readBaseline(tag);
      const baseline = score(trial.words, model, left, right, exceptions);
      for (const [i, { word }] of trial.words.entries()) {
        cases.push([tag, "upstream", left, right, word, baseline.predictions[i].join(",")].join("\t"));
      }
      return { tag, ...baseline.stats };
    });
    comparisons.push({ language, corpus: trial.corpus, generated: generated.stats, baselines });
  }
  process.stderr.write(language + " " + training.length + " " + candidate.patterns.length + "\n");
}
if (mode === "--export-gold") {
  writeFileSync(join(output, "gold.json"), JSON.stringify(exported) + "\n");
} else {
  writeFileSync(join(output, "results.json"), JSON.stringify({ extraSources, curated, counts, comparisons }, null, 2) + "\n");
}
if (checkCases) writeFileSync(checkCases, cases.join("\n") + "\n");
