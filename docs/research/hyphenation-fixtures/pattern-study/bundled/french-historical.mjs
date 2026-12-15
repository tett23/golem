import { mkdirSync, readFileSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';
import { applyPatterns, loadPatterns, positions } from '../matcher.mjs';

const [input, baselinePath, lexiqueTable, lexikTable, lexiqueWords, lexikWords, output] = process.argv.slice(2);
if (!output) throw new Error('usage: french-historical.mjs TSIv5n4.tex BASELINE LEXIQUE LEXIK LEXIQUE_WORDS LEXIK_WORDS OUTPUT');
const historical = readFileSync(input, 'latin1');
mkdirSync(output, {recursive: true});

const replacements = { "'": '\u0301', '`': '\u0300', '^': '\u0302', '"': '\u0308' };
const tagged = historical.split('\n').filter((line) => !line.startsWith('%')).join('\n').split('cor-rec-te-ment,')[0]
  .split('\n').map((line) => line.split('%')[0]).join('').split(',').filter(Boolean)
  .map((term) => term.replace(/\{\\(['`^"])(\\i|[a-zA-Z])\}/gu, (_, mark, base) => (base === '\\i' ? 'i' : base) + replacements[mark])
  .replaceAll('¼', 'œ').normalize('NFC').toLowerCase());
if (tagged.some((term) => !/^[a-zàâäæçéèêëîïôöœùûüÿ-]+$/u.test(term))) throw Error(tagged.filter((term) => !/^[a-zàâäæçéèêëîïôöœùûüÿ-]+$/u.test(term)));
const load = (path) => loadPatterns(readFileSync(path, 'utf8'));
const baseline = load(baselinePath);
const candidates = [lexiqueTable, lexikTable].map(load);
const training = [lexiqueWords, lexikWords].map((path) => new Set(readFileSync(path, 'utf8')
  .trim().split('\n').map((word) => word.replaceAll('-', ''))));
const apply = (table, word) => applyPatterns(table, word, 2, 2);
function inspect(term) {
  const parts = term.split('-');
  const word = parts.join('');
  const original = positions(parts);
  const gold = original.filter((pos) => pos >= 2 && pos <= word.length - 2);
  const current = apply(baseline, word);
  const [lexique, lexik] = candidates.map((table) => apply(table, word));
  const intersection = lexique.filter((pos) => lexik.includes(pos));
  const membership = training.map((set) => set.has(word));
  return { term, word, original, gold, current, intersection, membership };
}
const rows = tagged.map(inspect);
if (new Set(rows.map(({word}) => word)).size !== 499 || rows.length !== 499) {
  throw new Error('expected 499 unique test words before the later additions');
}
const count = (list, name) => ({
  words: list.length,
  referencePositions: list.reduce((sum, row) => sum + row.gold.length, 0),
  originalPositions: list.reduce((sum, row) => sum + row.original.length, 0),
  extra: list.reduce((sum, row) => sum + row[name].filter((pos) => !row.gold.includes(pos)).length, 0),
  missed: list.reduce((sum, row) => sum + row.gold.filter((pos) => !row[name].includes(pos)).length, 0),
  exact: list.filter((row) => String(row[name]) === String(row.gold)).length,
});
const results = {};
for (const [name, list] of Object.entries({ all: rows, neither: rows.filter(({membership}) => !membership.some(Boolean)), any: rows.filter(({membership}) => membership.some(Boolean)), both: rows.filter(({membership}) => membership.every(Boolean)), lexiqueOnly: rows.filter(({membership}) => membership[0] && !membership[1]), lexikOnly: rows.filter(({membership}) => membership[1] && !membership[0]) })) {
  results[name] = Object.fromEntries(['current', 'intersection'].map((model) => [model, count(list, model)]));
}
console.log(JSON.stringify({ unique: new Set(rows.map(({word})=>word)).size, results, president: inspect('pré-si-dent'), narrow: rows.filter(row => row.original.length !== row.gold.length).map(({term}) => term), correctement: inspect('cor-rec-te-ment') }, null, 2));
writeFileSync(join(output, 'historical.tsv'), ['reference\tword\toriginal_positions\tgold_positions\thyph_utf8\tintersection\tLexique_training\tLeXiK_training', ...rows.map(({ term, word, original, gold, current, intersection, membership }) => [term, word, original, gold, current, intersection, ...membership].join('\t'))].join('\n') + '\n');
