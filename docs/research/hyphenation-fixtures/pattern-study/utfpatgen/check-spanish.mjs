import { readFileSync } from "node:fs";
import { applyPatterns, loadPatterns } from "../matcher.mjs";

const [cases, training, generated, upstream] = process.argv.slice(2);
const words = new Set(readFileSync(training, "utf8").split(/\r?\n/u).map((row) => row.replaceAll("-", "")));
const models = [generated, upstream].map((path) => loadPatterns(readFileSync(path, "utf8")));
const rows = readFileSync(cases, "utf8").trim().split(/\r?\n/u).slice(1);
const results = [];
for (const row of rows) {
  const [word, yes, no] = row.split("\t");
  if (!word.startsWith(yes) || !word.startsWith(no)) throw new Error("check point is not a prefix: " + row);
  if (words.has(word)) continue;
  const [allowed, forbidden] = [yes, no].map((prefix) => [...prefix].length);
  const [candidate, baseline] = models.map((model) => {
    const positions = applyPatterns(model, word, 2, 2);
    return { positions, fp: Number(positions.includes(forbidden)), fn: Number(!positions.includes(allowed)) };
  });
  results.push({ word, allowed, forbidden, candidate, baseline });
}
process.stdout.write(JSON.stringify(results, null, 2) + "\n");
