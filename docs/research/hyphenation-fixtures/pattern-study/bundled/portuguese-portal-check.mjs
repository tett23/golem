import { createHash } from "node:crypto";
import { existsSync, readFileSync, readdirSync, writeFileSync } from "node:fs";
import { join } from "node:path";
import { loadPatterns, lower, positions } from "../matcher.mjs";
import { score } from "../learn.mjs";

const [pages, porlex, wiki, upstream, candidates, resultFile, checksFile, corpusFile, ...additionalExclusions] = process.argv.slice(2);
if (!checksFile) throw new Error("usage: portuguese-portal-check.mjs pages porlex.wlh wiki.wlh upstream candidates results.json checks.tsv [corpus.json] [additional-exclusions...]");
const known = new Set();
for (const path of [porlex, wiki, ...additionalExclusions]) {
  for (const row of readFileSync(path, "utf8").split(/\s+/u)) {
    known.add(lower(row.replaceAll("-", "").normalize("NFC")));
  }
}
const stripMarkup = (text) => text.replace(/<[^>]*>/gu, "").trim().normalize("NFC");
const counts = {};
const pagesRead = {};
const rows = new Map();
function count(key) {
  counts[key] = (counts[key] ?? 0) + 1;
}

const pageFiles = readdirSync(pages).filter((file) => /^[a-z](?:-\d+)?\.html$/u.test(file)).sort();
if (pageFiles.length === 0) throw new Error("no Portal pages found");
for (const file of pageFiles) {
  const label = file.slice(0, -5);
  const html = readFileSync(join(pages, file), "utf8");
  const page = [...html.matchAll(/<tr[^>]*><td title='Palavra'><b><a[^>]*>([^<]*)<\/a><\/b>[^\n]*?<td title='[^']*'>([^\n]*)/gu)];
  if (page.length === 0 || page.length > 100) throw new Error("unexpected size for Portal page " + label);
  pagesRead[label] = page.length;
  for (const [, spelling, markup] of page) {
    const word = lower(stripMarkup(spelling));
    if (!/^\p{Script=Latin}+$/u.test(word)) {
      count("notSingleWord");
      continue;
    }
    const gray = markup.includes("#aaaaaa");
    const division = lower(stripMarkup(markup
      .replace(/<span class=['"]?nobreaksyllable['"]?>&middot;<\/span>/gu, "")
      .replaceAll("&middot;", "-")));
    if (division.replaceAll("-", "") !== word) {
      count("unparsed");
      continue;
    }
    if (known.has(word)) {
      count("known");
      continue;
    }
    if (!rows.has(word)) rows.set(word, { divisions: new Set(), gray: false });
    else count("duplicate");
    const row = rows.get(word);
    row.divisions.add(division);
    row.gray ||= gray;
  }
}

const left = 2;
const right = 3;
const corpora = { black: [], gray: [] };
const digest = createHash("sha256");
for (const [word, { divisions, gray }] of [...rows].sort()) {
  if (divisions.size !== 1) {
    count("conflicting");
    continue;
  }
  const [division] = divisions;
  digest.update([word, division, gray].join("\t") + "\n");
  const expected = positions(division.split("-")).filter((point) => point >= left && point <= [...word].length - right);
  corpora[gray ? "gray" : "black"].push({ word, expected });
}

const names = process.env.GOLEM_PORTAL_MODELS?.split(",") ?? ["porlex", "wiki", "mixed"];
for (const name of names) {
  if (!/^[a-z][a-z0-9-]*$/u.test(name) || name === "baseline") throw new Error("invalid model " + name);
}
const readExceptions = (path) => existsSync(path)
  ? new Map(readFileSync(path, "utf8").trim().split(/\s+/u)
    .map((line) => [lower(line.replaceAll("-", "")), positions(line.split("-"))]))
  : undefined;
const models = [
  ["baseline", join(upstream, "hyph-pt")],
  ...names.map((name) => [name, join(candidates, name)]),
].map(([name, base]) => [name, loadPatterns(readFileSync(base + ".pat.txt", "utf8")), readExceptions(base + ".hyp.txt")]);
const results = {};
const checks = [];
for (const [group, words] of Object.entries(corpora)) {
  results[group] = {};
  for (const [name, model, exceptions] of models) {
    const baseline = name === "baseline";
    const { stats, predictions } = score(words, model, left, right, exceptions);
    results[group][name] = stats;
    words.forEach(({ word }, index) => {
      checks.push([baseline ? "pt" : name, baseline ? "upstream" : "generated",
        left, right, word, predictions[index].join(",")].join("\t"));
    });
  }
}
const rowsSha256 = digest.digest("hex");
writeFileSync(resultFile, JSON.stringify({ pagesRead, counts, rowsSha256, results }, null, 2) + "\n");
writeFileSync(checksFile, checks.join("\n") + "\n");
if (corpusFile) writeFileSync(corpusFile, JSON.stringify({ rowsSha256, corpora }) + "\n");
