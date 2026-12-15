import { createHash } from "node:crypto";
import { mkdirSync, readdirSync, readFileSync, writeFileSync } from "node:fs";
import { join, resolve } from "node:path";
import { loadPatterns, lower, positions } from "../matcher.mjs";
import { score } from "../learn.mjs";
import { spanishRules } from "./spanish.mjs";
import { build, writeInput } from "./train.mjs";

const [bin, wikiFile, benchmark, mobyFile, lexiqueFile, upstream, frozenFile, output] = process.argv.slice(2).map((path) => resolve(path));
if (!output) throw new Error("usage: run.mjs utfpatgen wiki.jsonl pat-gen-opt mhyph.txt Lexique382.tsv upstream-txt gold.json output");

const sourcePaths = {
  cs: "data/cs/cshyphen_ujc/cs-lemma-ujc-1.wlh",
  de: "data/de/wortliste/wortliste.wlh",
  is: "data/is/hyphenation-is/hyph_is_list.wlh",
};
const defaultLanguages = ["cs", "de", "en", "es", "fr", "is", "it", "nl", "pl", "pt", "ru", "tr", "uk"];
const languages = process.env.GOLEM_HYPH_LANGUAGES?.split(",") ?? defaultLanguages;
const limit = Number(process.env.GOLEM_HYPH_TRAINING_LIMIT ?? 200_000);
const germanSource = process.env.GOLEM_HYPH_GERMAN_SOURCE ?? "wortliste";
const confirmationPatterns = process.env.GOLEM_HYPH_CONFIRM_PATTERNS;
if (!Number.isSafeInteger(limit) || limit < 1 || languages.some((code) => !defaultLanguages.includes(code))
    || !["wortliste", "wiktionary"].includes(germanSource)) throw new Error("invalid experiment options");
const alphabetic = /^\p{L}+$/u;
const seed = "golem-hyphenation-2026-12-05\0";
const hash = (word) => createHash("sha256").update(seed).update(word).digest();
const makeExample = (parts) => {
  const joined = parts.join("");
  const word = lower(joined);
  if (!alphabetic.test(word) || parts.some((part) => !part)) return;
  if (joined !== joined.normalize("NFC") || [...word].length > 64) return;
  return { word, expected: positions(parts) };
};

function insert(rows, item) {
  if (!item) return;
  if (!rows.has(item.word)) {
    rows.set(item.word, item);
  } else if (rows.get(item.word) && String(rows.get(item.word).expected) !== String(item.expected)) {
    rows.set(item.word, null);
  }
}

function readList(language) {
  if (language === "fr") {
    const [head, ...lines] = readFileSync(lexiqueFile, "utf8").trim().split(/\r?\n/u);
    const column = head.split("\t").indexOf("orthosyll");
    if (column < 0) throw new Error("Lexique is missing orthosyll");
    return lines.flatMap((line) => {
      const row = line.split("\t");
      const parts = row[column]?.split("-");
      return parts?.join("") === row[0] ? [parts] : [];
    });
  }
  if (language === "en") {
    const text = readFileSync(mobyFile).toString("latin1");
    return text.trim().split(/\r?\n/u).map((line) => line.split("\xa5"));
  }
  let file = language === "de" && germanSource === "wiktionary" ? undefined : sourcePaths[language];
  if (!file) {
    const directory = join(benchmark, "data", language, "wiktionary");
    const choices = readdirSync(directory).filter((file) => file.endsWith(".wlh"));
    if (choices.length !== 1) throw new Error("expected one word list in " + directory);
    file = join("data", language, "wiktionary", choices[0]);
  }
  return readFileSync(join(benchmark, file), "utf8").trim().split(/\r?\n/u)
    .map((line) => line.trim().normalize("NFC").split("-"));
}

const profiles = {
  compact: [[1,4,1,15,3],[2,5,1,2,2],[2,6,1,12,3],[2,7,2,1,2]],
  balanced: [[1,4,1,5,2],[2,5,1,2,2],[2,7,1,4,2],[3,8,1,1,2],[3,9,1,3,2],[4,9,1,1,2]],
  conservative: [[1,4,1,12,4],[2,5,1,2,2],[2,6,1,15,5],[2,7,2,1,2],[3,8,1,12,4],[4,9,2,1,2]],
};

function baseline(tag) {
  const model = loadPatterns(readFileSync(join(upstream, "hyph-" + tag + ".pat.txt"), "utf8"));
  let exceptions = new Map();
  if (readdirSync(upstream).includes("hyph-" + tag + ".hyp.txt")) {
    exceptions = new Map(readFileSync(join(upstream, "hyph-" + tag + ".hyp.txt"), "utf8").trim().split(/\s+/u)
      .filter(Boolean).map((row) => [lower(row.replaceAll("-", "")), positions(row.split("-"))]));
  }
  return { model, exceptions };
}

const wiki = new Map(languages.map((tag) => [tag, new Map()]));
for (const line of readFileSync(wikiFile, "utf8").trim().split("\n")) {
  const row = JSON.parse(line);
  if (wiki.has(row.language)) insert(wiki.get(row.language), makeExample(row.parts));
}
const frozen = new Map(JSON.parse(readFileSync(frozenFile, "utf8")).map((row) => [row.language, row]));
mkdirSync(join(output, "patterns"), { recursive: true });
mkdirSync(join(output, "work"), { recursive: true });

async function experiment(language) {
  const { left, right, tags, validation, trials } = frozen.get(language);
  const reserved = new Set([...validation, ...trials.flatMap((trial) => trial.words)].map((item) => item.word));
  const own = new Map();
  for (const parts of readList(language)) insert(own, makeExample(parts));
  const training = [];
  const fresh = [];
  const confirmation = [];
  const threshold = Math.min(1, limit / own.size);
  const testThreshold = Math.min(1, 40_000 / own.size);
  const eligible = (word) => [...word].length >= left + right && !reserved.has(word);
  const clamp = (item) => ({ ...item, expected: item.expected.filter((p) => p >= left && [...item.word].length - p >= right) });
  for (const [word, item] of own) {
    if (!item || !eligible(word)) continue;
    const digest = hash(word);
    const bucket = digest.readUInt32BE(0) % 10;
    const sample = digest.readUInt32BE(4) / 2 ** 32;
    if (bucket === 0 && sample < testThreshold) fresh.push(clamp(item));
    if (confirmationPatterns && bucket === 0 && sample >= testThreshold && sample < 2 * testThreshold) {
      confirmation.push(clamp(item));
    }
    if (bucket >= 2 && sample < threshold) training.push(clamp(item));
  }
  const enriched = training.slice();
  for (const [word, item] of wiki.get(language)) {
    if (!item || !eligible(word) || own.has(word) || hash(word).readUInt32BE(0) % 10 < 2) continue;
    enriched.push(clamp(item));
  }

  const configurations = [["compact", enriched], ["balanced", enriched], ["conservative", enriched]];
  if (language === "en" || language === "de") configurations.push(["curated", training]);
  const candidateScores = [];
  let selected;
  if (confirmationPatterns) {
    const source = readFileSync(join(confirmationPatterns, language + ".pat.txt"), "utf8");
    const model = loadPatterns(source);
    selected = { name: "frozen", source, model, patterns: model.table.size };
  }
  for (const [name, trainSet] of confirmationPatterns ? [] : configurations) {
    const directory = join(output, "work", language, name);
    mkdirSync(directory, { recursive: true });
    writeInput(trainSet, directory, left, right);
    const rawSource = await build(bin, name, profiles[name] ?? profiles.balanced, directory);
    if (!loadPatterns(rawSource).table.size) throw new Error(language + ": UTFPatgen generated an empty model");
    const source = language === "es" ? spanishRules(rawSource) : rawSource;
    const model = loadPatterns(source);
    if (!model.table.size) throw new Error(language + ": UTFPatgen generated an empty model");
    const { stats } = score(validation, model, left, right);
    const loss = 5 * stats.fp + stats.fn;
    const entry = { name, training: trainSet.length, patterns: model.table.size, validation: stats, loss };
    candidateScores.push(entry);
    if (!selected || loss < selected.loss || (loss === selected.loss && entry.patterns < selected.patterns)) {
      selected = { model, source, ...entry };
    }
  }
  writeFileSync(join(output, "patterns", language + ".pat.txt"), selected.source);
  const testTrials = confirmationPatterns
    ? [{ corpus: "confirmation", words: confirmation }]
    : [...trials, { corpus: "fresh", words: fresh }];
  writeFileSync(join(output, language + ".trials.json"), JSON.stringify(testTrials) + "\n");

  const comparisons = [];
  const cases = [];
  for (const { corpus, words } of testTrials) {
    if (!words.length) continue;
    const compare = (tag, origin, model, exceptions) => {
      const { stats, predictions } = score(words, model, left, right, exceptions);
      for (const [i, item] of words.entries()) cases.push([tag, origin, left, right, item.word, predictions[i].join(",")].join("\t"));
      return stats;
    };
    const generated = compare(language, "generated", selected.model);
    const baselines = tags.map((tag) => {
      const { model, exceptions } = baseline(tag);
      return { tag, ...compare(tag, "upstream", model, exceptions) };
    });
    comparisons.push({ corpus, generated, baselines });
  }
  writeFileSync(join(output, language + ".check.tsv"), cases.length ? cases.join("\n") + "\n" : "");
  process.stderr.write(language + " " + selected.name + " " + selected.patterns + "\n");
  return { language, left, right, selected: selected.name, candidates: candidateScores, comparisons };
}

const results = [];
for (let i = 0; i < languages.length; i += 4) {
  results.push(...await Promise.all(languages.slice(i, i + 4).map(experiment)));
}
writeFileSync(join(output, "results.json"), JSON.stringify({ profiles, languages: results }, null, 2) + "\n");
