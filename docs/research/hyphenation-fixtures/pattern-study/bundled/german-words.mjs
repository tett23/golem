import { createHash } from "node:crypto";
import { readFileSync } from "node:fs";
import { lower, positions } from "../matcher.mjs";

export const left = 2;
export const right = 2;

export function readBoundaryCases(name) {
  return readFileSync(new URL("./" + name, import.meta.url), "utf8").trimEnd().split("\n").slice(1).map((line) => {
    const [word, rule, allowed, discouraged] = line.split("\t");
    return {
      word,
      rule,
      expected: allowed.split(",").map(Number),
      discouraged: discouraged === "-" ? [] : discouraged.split(",").map(Number),
    };
  });
}

export function readWords(path, separator) {
  const rows = new Map();
  for (const line of readFileSync(path, "utf8").split(/\r?\n/u)) {
    const parts = lower(line.normalize("NFC")).split(separator);
    if (!parts.every((part) => /^[a-zäöüß]+$/u.test(part))) continue;
    const word = parts.join("");
    if (word.length < left + right + 1) continue;
    const expected = positions(parts).filter((point) => point >= left && point <= word.length - right);
    const previous = rows.get(word);
    if (previous === undefined) rows.set(word, expected);
    else if (previous !== null && previous.join() !== expected.join()) rows.set(word, null);
  }
  return rows;
}

export function split(rows, other) {
  const buckets = { train: [], validation: [], test: [] };
  for (const [word, expected] of rows) {
    if (expected === null || other.has(word)) continue;
    const digest = createHash("sha256").update("golem-de-transfer-v1\0" + word).digest();
    const bucket = digest[0] < 204 ? "train" : digest[0] < 230 ? "validation" : "test";
    buckets[bucket].push({ word, expected, digest });
  }
  for (const bucket of Object.values(buckets)) {
    bucket.sort((a, b) => Buffer.compare(a.digest, b.digest));
  }
  return buckets;
}
