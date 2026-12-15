import { readFileSync, writeFileSync } from "node:fs";
import { applyPatterns, loadPatterns, lower } from "../matcher.mjs";

const [tag, vocabulary, output] = process.argv.slice(2);
const minimumVotes = { nl: 1, it: 4 }[tag];
if (!minimumVotes || !output) throw new Error("usage: merged-combination.mjs nl|it corpus.wlh result.json");
const directory = new URL("./results/combination/patterns/", import.meta.url);
const models = ["prior", "local", "mixed", "mixed-strict"].map((name) => {
  const file = new URL(tag + "-" + name + ".pat.txt", directory);
  return loadPatterns(readFileSync(file, "utf8"));
});
const left = 2;
const right = 2;

const merged = new Map();
for (const [tableId, { table }] of models.entries()) {
  for (const [key, weights] of table) {
    if (!merged.has(key)) merged.set(key, []);
    merged.get(key).push({ tableId, weights });
  }
}
const maxLength = Math.max(...models.map(({ maxLength }) => maxLength));

const collapsed = {
  maxLength,
  table: new Map([...merged].map(([key, entries]) => [
    key, entries[0].weights.map((_, offset) => Math.max(...entries.map(({ weights }) => weights[offset]))),
  ])),
};

function lookups(paddedLength, maxDepth) {
  let result = 0;
  for (let start = 0; start < paddedLength; start++) {
    result += Math.min(maxDepth, paddedLength - start);
  }
  return result;
}

function voteSeparately(word) {
  const votes = new Map();
  for (const model of models) {
    for (const point of applyPatterns(model, word, left, right)) {
      votes.set(point, (votes.get(point) ?? 0) + 1);
    }
  }
  return [...votes].filter(([, count]) => count >= minimumVotes).map(([point]) => point).sort((a, b) => a - b);
}

function voteMerged(word) {
  const padded = [".", ...lower(word), "."];
  const scores = models.map(() => new Uint8Array(padded.length + 1));
  for (let start = 0; start < padded.length; start++) {
    let key = "";
    for (let end = start; end < Math.min(start + maxLength, padded.length); end++) {
      key += padded[end];
      const entries = merged.get(key);
      if (!entries) continue;
      for (const { tableId, weights } of entries) {
        const table = scores[tableId];
        for (let offset = 0; offset < weights.length; offset++) {
          table[start + offset] = Math.max(table[start + offset], weights[offset]);
        }
      }
    }
  }
  const result = [];
  for (let point = left; point <= padded.length - 2 - right; point++) {
    const votes = scores.filter((table) => table[point + 1] % 2 !== 0).length;
    if (votes >= minimumVotes) result.push(point);
  }
  return result;
}

const words = new Set();
for (const line of readFileSync(vocabulary, "utf8").split(/\r?\n/u)) {
  const word = lower(line.trim().replaceAll("-", "").normalize("NFC"));
  if (/^\p{L}{4,64}$/u.test(word)) words.add(word);
}
const result = {
  tag, words: words.size, threshold: minimumVotes,
  separateKeys: models.reduce((sum, { table }) => sum + table.size, 0), mergedKeys: merged.size,
  separateLookups: 0, mergedLookups: 0, mismatchMerged: 0, mismatchCollapsed: 0,
  firstCollapsedDifferences: [],
};
for (const word of words) {
  const paddedLength = [...word].length + 2;
  const expected = voteSeparately(word);
  const actual = voteMerged(word);
  const naive = applyPatterns(collapsed, word, left, right);
  result.separateLookups += models.reduce((sum, model) => sum + lookups(paddedLength, model.maxLength), 0);
  result.mergedLookups += lookups(paddedLength, maxLength);
  if (expected.join() !== actual.join()) result.mismatchMerged++;
  if (expected.join() !== naive.join()) {
    result.mismatchCollapsed++;
    if (result.firstCollapsedDifferences.length < 5) {
      result.firstCollapsedDifferences.push({ word, expected, naive });
    }
  }
}
writeFileSync(output, JSON.stringify(result, null, 2) + "\n");
if (result.mismatchMerged) throw new Error("combined score mismatch: " + result.mismatchMerged);
