import { readFileSync } from "node:fs";
import { lower, positions } from "../matcher.mjs";

export const left = 2;
export const right = 3;
export const official = readFileSync(new URL("./portuguese-base-xx.tsv", import.meta.url), "utf8").trimEnd()
  .split("\n").slice(1).map((line) => {
    const [word, example, kind, forbidden] = line.split("\t");
    const parts = example.split("-");
    if (parts.join("") !== word) throw new Error("invalid Base XX entry: " + line);
    return {
      word, kind, forbidden: forbidden && forbidden !== "-" ? Number(forbidden) : undefined,
      expected: positions(parts).filter((point) => point >= left && point <= word.length - right),
    };
  });
export const reserved = new Set(official.map(({ word }) => word));

export function loadWords(path, minimum = 6, maximum = 50) {
  const rows = new Map();
  for (const line of readFileSync(path, "utf8").split(/\r?\n/u)) {
    const parts = lower(line.trim().normalize("NFC")).split("-");
    if (!parts.every((part) => /^[a-záàâãéêíóôõúüç]+$/u.test(part))) continue;
    const word = parts.join("");
    if (word.length < minimum || word.length > maximum) continue;
    const expected = positions(parts).filter((point) => point >= left && point <= word.length - right);
    if (!rows.has(word)) rows.set(word, expected);
    else if (rows.get(word)?.join() !== expected.join()) rows.set(word, null);
  }
  return rows;
}
