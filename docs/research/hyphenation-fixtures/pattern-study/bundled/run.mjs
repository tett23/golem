import { createHash } from "node:crypto";
import { existsSync, mkdirSync, readFileSync, writeFileSync } from "node:fs";
import { join, resolve } from "node:path";
import { loadPatterns, lower, positions } from "../matcher.mjs";
import { score } from "../learn.mjs";
import { build, decodePatterns, writeInput } from "../utfpatgen/train.mjs";

const [bin, previous, confirmation, frozen, upstream, extraDir, output] = process.argv.slice(2).map((path) => resolve(path));
if (!output) throw new Error("usage: run.mjs utfpatgen previous-run confirmation-run frozen-gold upstream-txt extra-wlh output");
const allTags = ["en-us", "en-gb", "de", "fr", "it", "nl", "pt"];
const tags = process.env.GOLEM_BUNDLED_TAGS?.split(",") ?? allTags;
const reuse = process.env.GOLEM_BUNDLED_REUSE;
if (tags.some((tag) => !allTags.includes(tag))) throw new Error("unexpected bundled tag");
const previousResults = readJSON(join(previous, "results.json")).languages;
const frozenGold = readJSON(frozen);
const profiles = {
  compact: [[1, 4, 1, 15, 3], [2, 5, 1, 2, 2], [2, 6, 1, 12, 3], [2, 7, 2, 1, 2]],
  strict: [[1, 4, 1, 22, 4], [2, 5, 1, 2, 2], [2, 6, 1, 24, 5], [2, 7, 3, 1, 2],
    [3, 8, 1, 18, 5], [4, 8, 2, 1, 2]],
};
const sha = (value) => createHash("sha256").update(value).digest("hex");
const rank = (word) => sha("golem-bundled-word-corpora-2026-12-05\0" + word);

function readJSON(path) {
  return JSON.parse(readFileSync(path, "utf8"));
}

function readWords(path) {
  const rows = new Map();
  for (const line of readFileSync(path, "utf8").split(/\r?\n/u)) {
    const parts = line.trim().normalize("NFC").split("-");
    const word = lower(parts.join(""));
    if (!/^\p{L}{4,64}$/u.test(word) || parts.some((piece) => !piece)) continue;
    const points = positions(parts);
    if (!rows.has(word)) rows.set(word, { word, expected: points });
    else if (rows.get(word) && String(rows.get(word).expected) !== String(points)) rows.set(word, null);
  }
  return rows;
}

function cap(rows, n) {
  return rows.map((row) => [rank(row.word), row]).sort(([a], [b]) => a < b ? -1 : a > b ? 1 : 0)
    .slice(0, n).map(([, row]) => row);
}

function filtered(item, left, right) {
  const length = [...item.word].length;
  return { word: item.word, expected: item.expected.filter((p) => p >= left && p <= length - right) };
}

function modelOf(path, exceptionsPath) {
  const model = loadPatterns(readFileSync(path, "utf8"));
  const exceptions = new Map();
  if (exceptionsPath && existsSync(exceptionsPath)) {
    for (const row of readFileSync(exceptionsPath, "utf8").trim().split(/\s+/u).filter(Boolean)) {
      exceptions.set(lower(row.replaceAll("-", "")), positions(row.split("-")));
    }
  }
  return { model, exceptions };
}

async function run(tag) {
  const oldTag = tag.startsWith("en-") ? "en" : tag;
  const upstreamTag = tag === "de" ? "de-1996" : tag;
  const old = previousResults.find((x) => x.language === oldTag);
  const { left, right, validation } = frozenGold.find((x) => x.language === oldTag);
  const trials = [
    ...readJSON(join(previous, oldTag + ".trials.json")),
    ...readJSON(join(confirmation, oldTag + ".trials.json")),
  ];
  const reserved = new Set([...validation, ...trials.flatMap((t) => t.words)].map((x) => x.word));
  const priorRows = readWords(join(previous, "work", oldTag, old.selected, "words"));
  const prior = modelOf(join(previous, "patterns", oldTag + ".pat.txt"));
  const external = modelOf(join(upstream, "hyph-" + upstreamTag + ".pat.txt"), join(upstream, "hyph-" + upstreamTag + ".hyp.txt"));
  const file = join(extraDir, tag + ".wlh");
  if (!existsSync(file)) return { tag, upstreamTag, status: "missing additional word list" };

  const supplied = readWords(file);
  const splits = { train: [], development: [], novel: [] };
  for (const [word, item] of supplied) {
    if (!item || priorRows.has(word) || reserved.has(word) || [...word].length < left + right) continue;
    const bucket = Number.parseInt(rank(word).slice(0, 8), 16) % 10;
    const part = bucket === 0 ? "novel" : bucket === 1 ? "development" : "train";
    splits[part].push(filtered(item, left, right));
  }
  const training = cap(splits.train, 70_000);
  const development = cap(splits.development, 4_000);
  const novel = cap(splits.novel, 4_000);
  const priorTrain = cap([...priorRows.values()].filter(Boolean), 70_000);
  if (training.length < 100 || development.length < 20 || novel.length < 20) {
    return { tag, upstreamTag, status: "insufficient additional word list", supplied: supplied.size,
      training: training.length, development: development.length, novel: novel.length };
  }
  const validationSets = [validation, development];
  const candidates = [];
  function assess(name, option, trainingSize, source) {
    const sets = validationSets.map((words) => score(words, option.model, left, right).stats);
    const loss = sets.reduce((total, result) => total + (5 * result.fp + result.fn) / Math.max(1, result.gold), 0);
    const stats = { name, training: trainingSize, patterns: option.model.table.size, validation: sets, loss };
    candidates.push(stats);
    return { name, source, ...option, stats };
  }
  const oldSource = readFileSync(join(previous, "patterns", oldTag + ".pat.txt"), "utf8");
  const models = [assess("prior", prior, priorRows.size, oldSource)];
  for (const [name, words, settings] of [
    ["local", training, profiles.compact],
    ["mixed", [...priorTrain, ...training], profiles.compact],
    ["mixed-strict", [...priorTrain, ...training], profiles.strict],
  ]) {
    const dir = join(output, "work", tag, name);
    mkdirSync(dir, { recursive: true });
    writeInput(words, dir, left, right);
    const source = reuse
      ? decodePatterns(join(reuse, "work", tag, name, name + ".raw"))
      : await build(bin, name, settings, dir);
    const model = loadPatterns(source);
    if (!model.table.size) throw new Error(tag + ": no patterns from " + name);
    models.push(assess(name, { model }, words.length, source));
  }
  const [selected] = models.sort((a, b) => a.stats.loss - b.stats.loss || a.stats.patterns - b.stats.patterns);
  writeFileSync(join(output, "patterns", tag + ".pat.txt"), selected.source);
  const comparisons = [];
  const checks = [];
  for (const { corpus, words } of [...trials, { corpus: "novel", words: novel }]) {
    if (!words.length) continue;
    const baseline = score(words, external.model, left, right, external.exceptions);
    const retrained = score(words, selected.model, left, right);
    const original = score(words, prior.model, left, right);
    comparisons.push({ corpus, baseline: baseline.stats, prior: original.stats, selected: retrained.stats,
      alternatives: Object.fromEntries(models.filter((option) => option.name !== selected.name && option.name !== "prior")
        .map((option) => [option.name, score(words, option.model, left, right).stats])) });
    for (const [i, { word }] of words.entries()) {
      checks.push([tag, "generated", left, right, word, retrained.predictions[i].join(",")].join("\t"));
      checks.push([upstreamTag, "upstream", left, right, word, baseline.predictions[i].join(",")].join("\t"));
    }
  }
  writeFileSync(join(output, tag + ".check.tsv"), checks.join("\n") + "\n");
  writeFileSync(join(output, tag + ".trials.json"), JSON.stringify([...trials, { corpus: "novel", words: novel }]) + "\n");
  return { tag, upstreamTag, left, right, supplied: supplied.size, training: training.length,
    development: development.length, novel: novel.length, selected: selected.name, candidates, comparisons };
}

mkdirSync(join(output, "patterns"), { recursive: true });
const summaries = [];
for (let i = 0; i < tags.length; i += 3) {
  const summariesForGroup = await Promise.all(tags.slice(i, i + 3).map(async (tag) => {
    const result = await run(tag);
    writeFileSync(join(output, tag + ".result.json"), JSON.stringify(result, null, 2) + "\n");
    process.stderr.write(tag + " " + (result.status ?? result.selected) + "\n");
    return result;
  }));
  summaries.push(...summariesForGroup);
}
writeFileSync(join(output, "results.json"), JSON.stringify(summaries, null, 2) + "\n");
