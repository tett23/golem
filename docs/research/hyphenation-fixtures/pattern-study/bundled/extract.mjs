import { readdirSync, readFileSync } from "node:fs";
import { join } from "node:path";
import { createInterface } from "node:readline";
import { lower } from "../matcher.mjs";

const [format, path] = process.argv.slice(2);
const forms = new Map();
const letters = /^\p{L}+$/u;
function add(word, pieces) {
  word = lower(word.normalize("NFC"));
  const parts = pieces.map((piece) => lower(piece.normalize("NFC")));
  if (!letters.test(word) || parts.some((part) => !part) || parts.join("") !== word) return;
  const value = parts.join("-");
  if (!forms.has(word)) forms.set(word, value);
  else if (forms.get(word) !== value) forms.set(word, null);
}

if (format === "gcide") {
  for (const name of readdirSync(path).filter((name) => /^CIDE\.[A-Z]$/.test(name)).sort()) {
    const dictionary = readFileSync(join(path, name), "latin1");
    for (const entry of dictionary.split("<p>")) {
      const word = entry.match(/<ent>([A-Za-z]+)<\/ent>/)?.[1];
      if (!word) continue;
      for (const [, form] of entry.matchAll(/<hw>([A-Za-z*"\x60]+)<\/hw>/g)) {
        const pieces = form.split(/[*"\x60]+/u).filter(Boolean);
        if (pieces.length) add(word, pieces);
      }
    }
  }
} else if (format === "de-jsonl" || format === "gb-jsonl") {
  const language = format === "de-jsonl" ? "de" : "en";
  for await (const line of createInterface({ input: process.stdin, crlfDelay: Infinity })) {
    if (!line.includes('"hyphenations"')) continue;
    const row = JSON.parse(line);
    if (row.lang_code !== language) continue;
    for (const reading of row.hyphenations ?? []) {
      if (format === "gb-jsonl" && (!reading.tags?.includes("UK") || reading.tags.includes("proscribed"))) continue;
      if (reading.parts?.length) add(row.word, reading.parts);
    }
  }
} else if (format === "fr-tsv") {
  for await (const line of createInterface({ input: process.stdin, crlfDelay: Infinity })) {
    const [word, code] = line.split("\t");
    if (!code || /[()]/u.test(code)) continue;
    add(word, code.replace(/[°²]/gu, "").split("."));
  }
} else if (format === "nl-xml") {
  let page = "";
  for await (const line of createInterface({ input: process.stdin, crlfDelay: Infinity })) {
    if (line.includes("<page>")) page = "";
    page += line + "\n";
    if (!line.includes("</page>")) continue;
    const title = page.match(/<title>([^<]+)<\/title>/u)?.[1];
    if (!title || !letters.test(title) || !page.includes("{{=nld=}}")) continue;
    for (const article of page.split("{{=nld=}}").slice(1)) {
      const dutch = article.split(/\{\{=[a-z-]+=\}\}/u)[0];
      if (dutch.includes("{{niet-GB")) continue;
      for (const section of dutch.split("{{-syll-}}").slice(1)) {
        const field = section.split(/\n\s*\{\{-/u)[0];
        for (const candidate of field.matchAll(/^\*\s*([\p{L}·‧]+)\s*$/gmu)) {
          add(title, candidate[1].split(/[·‧]/u));
        }
      }
    }
  }
} else {
  throw new Error("usage: extract.mjs gcide directory | de-jsonl | gb-jsonl | fr-tsv | nl-xml");
}
for (const word of [...forms.keys()].sort()) {
  const row = forms.get(word);
  if (row) process.stdout.write(row + "\n");
}
