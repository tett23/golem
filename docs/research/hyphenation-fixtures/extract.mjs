// Read the raw English Wiktextract JSONL on stdin. Print candidate exceptions as JSONL.
import { createInterface } from "node:readline";
import { readFileSync } from "node:fs";

const registry = readFileSync(process.argv[2], "utf8");
const forTraining = process.argv[3] === "--training";
const languageCodes = new Map(registry.split(/^%%\r?$/m).flatMap((entry) => {
  if (!/^Type: language$/m.test(entry) || /^Scope: (collection|special)$/m.test(entry)) return [];
  const subtag = entry.match(/^Subtag: ([a-z]{2,3})$/m)?.[1];
  const preferred = entry.match(/^Preferred-Value: ([a-z]{2,3})$/m)?.[1];
  return subtag ? [[subtag, preferred ?? subtag]] : [];
}));
const graphemes = new Intl.Segmenter("und", { granularity: "grapheme" });
const forms = new Map();
const maxAnnotatedRows = 100_000;
let annotatedRows = 0;

function candidateParts(article) {
  if (article.hyphenations?.length) {
    return article.hyphenations.map(({ parts }) => parts);
  }
  return article.hyphenation?.map((text) => text.split(/[‧·•]/u)) ?? [];
}

for await (const line of createInterface({ input: process.stdin, crlfDelay: Infinity })) {
  if (!/"hyphenations?"\s*:/u.test(line)) continue;
  if (annotatedRows === maxAnnotatedRows) break;
  annotatedRows++;
  const article = JSON.parse(line);
  const word = article.word?.normalize("NFC");
  const language = languageCodes.get(article.lang_code);
  if (!word || !language || !/^\p{L}[\p{L}\p{M}]*$/u.test(word)) continue;

  const key = language + "\t" + word.toLowerCase();
  const boundaries = new Set(Array.from(graphemes.segment(word), ({ index }) => index));
  const variants = forms.get(key) ?? new Map();
  for (const parts of candidateParts(article)) {
    if (!parts?.length || parts.some((part) => !part)) continue;
    const normalized = parts.map((part) => part.normalize("NFC"));
    if (normalized.join("") !== word) continue;
    const breaks = [];
    let offset = 0;
    for (const part of normalized.slice(0, -1)) {
      offset += part.length;
      breaks.push(offset);
    }
    if (!breaks.every((point) => boundaries.has(point))) continue;
    const source = "https://en.wiktionary.org/wiki/" + encodeURIComponent(article.original_title ?? article.word)
      + "#" + encodeURIComponent(article.lang.replaceAll(" ", "_"));
    const record = { language, word, parts: normalized, source };
    const signature = normalized.map((part) => part.toLowerCase()).join("-");
    const existing = variants.get(signature);
    if (!existing || JSON.stringify(record) < JSON.stringify(existing)) {
      variants.set(signature, record);
    }
  }
  if (variants.size) forms.set(key, variants);
}

const emitted = new Map();
const maxPerLanguage = 128;
for (const key of [...forms.keys()].sort()) {
  const variants = forms.get(key);
  if (variants.size !== 1) continue;
  const [record] = variants.values();
  if (!forTraining && record.parts.length < 2) continue;
  const count = emitted.get(record.language) ?? 0;
  if (!forTraining && count >= maxPerLanguage) continue;
  process.stdout.write(JSON.stringify(record) + "\n");
  emitted.set(record.language, count + 1);
}
