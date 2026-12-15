import { execFileSync } from "node:child_process";

const [file] = process.argv.slice(2);
if (!file) throw new Error("usage: node extract-porlex.mjs porlex-v3.xlsx");

function extract(path) {
  return execFileSync("unzip", ["-p", file, path], { encoding: "utf8", maxBuffer: 64 * 1024 * 1024 });
}

const strings = Array.from(extract("xl/sharedStrings.xml").matchAll(/<si>([\s\S]*?)<\/si>/gu), ([, entry]) =>
  Array.from(entry.matchAll(/<t(?: [^>]*)?>([^<>]*)<\/t>/gu), ([, text]) => text).join(""));
const sheet = extract("xl/worksheets/sheet2.xml");
const words = new Map();
for (const [, row] of sheet.matchAll(/<row\b[^>]*>([\s\S]*?)<\/row>/gu)) {
  const wordIndex = row.match(/<c\b(?=[^>]*\br="B\d+")(?=[^>]*\bt="s")[^>]*><v>(\d+)<\/v><\/c>/u)?.[1];
  const divisionIndex = row.match(/<c\b(?=[^>]*\br="P\d+")(?=[^>]*\bt="s")[^>]*><v>(\d+)<\/v><\/c>/u)?.[1];
  const word = strings[wordIndex]?.normalize("NFC");
  const division = strings[divisionIndex]?.normalize("NFC");
  if (word && /^\p{L}+$/u.test(word) && division?.replaceAll("-", "") === word) {
    const previous = words.get(word);
    if (previous && previous !== division) throw new Error("conflicting Porlex divisions for " + word);
    words.set(word, division);
  }
}
if (words.size !== 26963) throw new Error("unexpected number of Porlex entries: " + words.size);
for (const division of words.values()) console.log(division);
