#!/usr/bin/env node
// Reproduce the 2026-12-05 Italian/Portuguese extra lexica.
// Input and derived dictionary text: Wiktionary contributors, CC BY-SA 4.0.
// Italian extraction: Kaikki / Wiktextract, itwiktionary 2026-11-01 dump.
// Portuguese source: ptwiktionary 2026-12-01 pages-articles XML dump.
// See README.md for attribution and source hashes.
import { createReadStream } from 'node:fs';
import { readFile, writeFile } from 'node:fs/promises';
import { createGunzip } from 'node:zlib';
import { createInterface } from 'node:readline';
import { spawn } from 'node:child_process';
import { createHash } from 'node:crypto';
import { join } from 'node:path';

const [root, benchmark, mode = '--write'] = process.argv.slice(2);
if (!root || !benchmark || !['--check', '--write'].includes(mode)) {
  throw new Error('usage: node romance.mjs input-directory pat-gen-opt-directory [--check|--write]');
}
const oldRoot = join(benchmark, 'data');
const expected = {
  it: '6f0b6eee20affd6aaebf22bf880eb038959031315b216617e08febe2d861b40b',
  pt: 'd7735ae44789a3818a7b39d6c239b37d94e3e2419969f11d6348742cf3cd754c',
};
// Exactly the alphabetic codepoints whose Unicode name contains LATIN in
// Python 3.15.2 unicodedata, used by the original extraction. Script=Latin
// differs (for example, modifier letters), so do not substitute that property.
const latin = /^[\u{41}-\u{5a}\u{61}-\u{7a}\u{c0}-\u{d6}\u{d8}-\u{f6}\u{f8}-\u{2af}\u{1d00}-\u{1d25}\u{1d62}-\u{1d65}\u{1d6b}-\u{1d77}\u{1d79}-\u{1d9a}\u{1e00}-\u{1eff}\u{2071}\u{207f}\u{2090}-\u{209c}\u{2184}\u{2c2e}\u{2c5e}\u{2c60}-\u{2c7c}\u{2c7e}-\u{2c7f}\u{a722}-\u{a76f}\u{a771}-\u{a787}\u{a78b}-\u{a7dc}\u{a7f5}-\u{a7f7}\u{a7fa}-\u{a7ff}\u{ab30}-\u{ab5a}\u{ab60}-\u{ab64}\u{ab66}-\u{ab68}\u{fb00}-\u{fb06}\u{ff21}-\u{ff3a}\u{ff41}-\u{ff5a}\u{1df00}-\u{1df1e}\u{1df25}-\u{1df2a}]+$/u;
const whitespace = '[\\u0009-\\u000d\\u001c-\\u0020\\u0085\\u00a0\\u1680\\u2000-\\u200a\\u2028\\u2029\\u202f\\u205f\\u3000]';
const strip = s => s.replace(new RegExp(`^${whitespace}+|${whitespace}+$`, 'g'), '');
const norm = s => s.normalize('NFC').toLowerCase();
const sha = s => createHash('sha256').update(s).digest('hex');
const count = (s, c) => [...s].filter(x => x === c).length;
const compare = (a, b) => {
  const x = [...a], y = [...b];
  for (let i = 0; i < Math.min(x.length, y.length); i++) {
    const d = x[i].codePointAt(0) - y[i].codePointAt(0);
    if (d) return d;
  }
  return x.length - y.length;
};
const add = (values, word, value) => {
  if (!values.has(word)) values.set(word, new Set());
  values.get(word).add(value);
};
const oldWords = async lang => {
  const name = lang === 'it' ? 'it_wiktionary.wlh_dis.wlh' : 'pt_enwiktionary.wlh_dis.wlh';
  const text = await readFile(join(oldRoot, lang, 'wiktionary', name), 'utf8');
  return new Set(text.split(/\r?\n/).filter(Boolean).map(s => norm(strip(s).replaceAll('-', ''))));
};

async function italian() {
  const values = new Map();
  const accentMap = Object.fromEntries([...'àèéìòóù'].map((c, i) => [c, 'aeeioou'[i]]));
  const unaccent = s => [...s].map(c => accentMap[c] ?? c).join('');
  const input = createReadStream(join(root, 'it-native.jsonl.gz')).pipe(createGunzip());
  const lines = createInterface({ input, crlfDelay: Infinity });
  for await (const line of lines) {
    const record = JSON.parse(line);
    if (record.lang_code !== 'it') continue;
    const word = norm(record.word);
    if (!latin.test(word)) continue;
    const letters = [...word];
    for (const h of record.hyphenations ?? []) {
      const parts = (h.parts ?? []).map(norm);
      const joined = parts.join('');
      if (!parts.length || parts.some(p => !p.length) || letters.length !== [...joined].length || unaccent(word) !== unaccent(joined)) continue;
      if ([...joined].some((c, i) => c !== letters[i] && !'aeiou'.includes(letters[i]))) continue;
      let start = 0;
      const restored = parts.map(p => {
        const end = start + [...p].length;
        const result = letters.slice(start, end).join('');
        start = end;
        return result;
      });
      add(values, word, restored.join('-'));
    }
  }
  return { values, ambiguous: new Set() };
}

const decodeXml = text => text.replace(/\r\n?/g, '\n').replace(/&(#x[0-9a-f]+|#\d+|amp|lt|gt|quot|apos);/gi, (_, entity) => {
  if (entity.startsWith('#x')) return String.fromCodePoint(parseInt(entity.slice(2), 16));
  if (entity.startsWith('#')) return String.fromCodePoint(parseInt(entity.slice(1), 10));
  return { amp: '&', lt: '<', gt: '>', quot: '"', apos: "'" }[entity];
});
const xmlElement = (page, tag) => {
  const match = page.match(new RegExp(`<${tag}(?:\\s[^>]*)?>([\\s\\S]*?)<\\/${tag}>`));
  return match ? decodeXml(match[1]) : '';
};
// The Wikimedia dump has escaped text (no literal <page> inside text).
// Bound memory by retaining only an unfinished page, not the full XML dump.
async function* pages() {
  const child = spawn('bzip2', ['-dc', join(root, 'pt-native.xml.bz2')], { stdio: ['ignore', 'pipe', 'pipe'] });
  let errors = '';
  child.stderr.setEncoding('utf8');
  child.stderr.on('data', s => { errors += s; });
  const completed = new Promise((resolve, reject) => {
    child.once('error', reject);
    child.once('close', code => code === 0 ? resolve() : reject(new Error(`bzip2 exited ${code}: ${errors}`)));
  });
  // Mark rejection handled immediately while the stdout iterator is active.
  completed.catch(() => {});
  child.stdout.setEncoding('utf8');
  let buffer = '';
  for await (const chunk of child.stdout) {
    buffer += chunk;
    let end;
    while ((end = buffer.indexOf('</page>')) !== -1) {
      const start = buffer.indexOf('<page>');
      if (start === -1 || start > end) throw new Error('Malformed XML page boundary');
      yield buffer.slice(start + 6, end);
      buffer = buffer.slice(end + 7);
    }
  }
  await completed;
  if (buffer.includes('<page>')) throw new Error('Truncated XML page');
}

async function portuguese() {
  const values = new Map(), ambiguous = new Set();
  const accepted = new Set(['oxítona', 'paroxítona', 'proparoxítona', 'monossílabo', 'monossílabo tônico', 'monossílabo átono']);
  const headingPattern = new RegExp(`^=(?!=)([^\\n]*?)=(?!=)${whitespace}*$`, 'gm');
  const templatePattern = new RegExp(`^${whitespace}*\\{\\{([^{}\\n]+)\\}\\}`, 'gm');
  for await (const page of pages()) {
    if (xmlElement(page, 'ns') !== '0') continue;
    const word = norm(xmlElement(page, 'title'));
    if (!latin.test(word)) continue;
    const text = xmlElement(page, 'text');
    const headings = [...text.matchAll(headingPattern)];
    for (let i = 0; i < headings.length; i++) {
      const m = headings[i];
      if (strip(m[1]) !== '{{-pt-}}') continue;
      const section = text.slice(m.index + m[0].length, headings[i + 1]?.index ?? text.length);
      for (const h of section.matchAll(templatePattern)) {
        const fields = h[1].split('|');
        const name = norm(strip(fields[0]));
        if (!accepted.has(name) && !name.includes('oxítona')) continue;
        if (!accepted.has(name)) { ambiguous.add(word); continue; }
        const args = [];
        let bad = false;
        for (const field of fields.slice(1)) {
          const x = strip(field);
          if (x.includes('=')) {
            if (x !== 'id=pt' && x !== 'lang=pt') bad = true;
          } else args.push(norm(x));
        }
        if (bad || !args.length || args.some(x => !/^\p{L}+$/u.test(x)) || args.join('') !== word) continue;
        add(values, word, args.join('-'));
      }
    }
  }
  return { values, ambiguous };
}

for (const [lang, extract] of [['it', italian], ['pt', portuguese]]) {
  const known = await oldWords(lang);
  const { values, ambiguous } = await extract();
  const lines = [...values].filter(([word, variants]) => variants.size === 1 && !known.has(word) && !ambiguous.has(word))
    .map(([, variants]) => [...variants][0]).sort(compare);
  const generated = lines.join('\n') + '\n';
  const actualSha = sha(generated);
  const output = join(root, `${lang}-native-extra.wlh`);
  const reference = await readFile(output, 'utf8').catch(e => { if (e.code === 'ENOENT' && mode === '--write') return null; throw e; });
  const actual = new Set(lines);
  const previous = new Set(reference?.split('\n').filter(Boolean) ?? []);
  const added = lines.filter(s => !previous.has(s));
  const removed = [...previous].filter(s => !actual.has(s));
  const result = { language: lang, words: lines.length, boundaries: lines.reduce((n, s) => n + count(s, '-'), 0), sha256: actualSha,
    expected_sha256: expected[lang], reference_sha256: reference === null ? null : sha(reference), added: added.length, removed: removed.length,
    byte_identical: reference === generated };
  if (actualSha !== expected[lang] || (mode === '--check' && reference !== generated)) {
    console.log(JSON.stringify({ ...result, added_examples: added.slice(0, 10), removed_examples: removed.slice(0, 10) }));
    process.exitCode = 1;
    continue;
  }
  if (mode === '--write') await writeFile(output, generated, 'utf8');
  console.log(JSON.stringify(result));
}
