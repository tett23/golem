import { readFileSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';

const [study, upstream, input, out, ukIpa, ukWords, usNative, usWords] = process.argv.slice(2);
if (!usWords) {
  throw new Error('usage: score <study> <upstream> <input> <out> <ukIpa> <ukWords> <usNative> <usWords>');
}
const { applyPatterns, loadPatterns, positions } = await import(join(study, 'matcher.mjs'));
const read = (path) => readFileSync(path, 'utf8');
const left = 2;
const right = 3;
const upstreamTable = (name) => ({
  tag: name, origin: 'upstream',
  model: loadPatterns(read(join(upstream, 'hyph-' + name + '.pat.txt'))),
  exceptions: new Map(read(join(upstream, 'hyph-' + name + '.hyp.txt')).trim().split(/\s+/u)
    .map((word) => [word.replaceAll('-', ''), positions(word.split('-'))])),
});
const generatedTable = (tag, path, words) => ({
  tag, origin: 'generated', model: loadPatterns(read(path)),
  trained: words ? new Set(read(words).trim().split(/\r?\n/u).map((word) => word.replaceAll('-', ''))) : undefined,
});
const methods = [upstreamTable('en-gb'), upstreamTable('en-us'),
  generatedTable('uk-ipa', ukIpa, ukWords),
  generatedTable('en', join(study, 'utfpatgen/generated/patterns/en.pat.txt')),
  generatedTable('us-native', usNative, usWords)];
const keys = new Set();
const observations = read(input).trimEnd().split('\n').slice(1).map((line) => {
  const [pdfPage, printPage, before, after] = line.split('\t');
  if (![before, after].every((part) => /^[a-z]+$/i.test(part))) throw Error(line);
  const word = (before + after).toLowerCase();
  const position = before.length;
  if (position < left || word.length - position < right) throw Error('outside limits: ' + line);
  const key = [word, position].join(':');
  if (keys.has(key)) throw Error('duplicate location: ' + line);
  keys.add(key);
  const predictions = Object.fromEntries(methods.map(({ tag, model, exceptions }) => [
    tag, applyPatterns(model, word, left, right, exceptions)
      .filter((cut) => cut >= left && cut <= word.length - right),
  ]));
  return { pdfPage: Number(pdfPage), printPage: Number(printPage), before, after, word, position,
    learnedBy: methods.filter(({ trained }) => trained?.has(word)).map(({ tag }) => tag), predictions };
});

const scores = Object.fromEntries(methods.map(({ tag, trained }) => {
  const groups = { all: observations };
  if (trained) groups.unseen = observations.filter(({ learnedBy }) => !learnedBy.includes(tag));
  const result = Object.fromEntries(Object.entries(groups).map(([name, group]) => [
    name, {
      positions: group.length,
      missed: group.filter(({ position, predictions }) => !predictions[tag].includes(position)).length,
      ukUpstreamMissed: group.filter(({ position, predictions }) => !predictions['en-gb'].includes(position)).length,
    },
  ]));
  return [tag, result];
}));
const checks = methods.flatMap(({ tag, origin }) => observations.map(({ word, predictions }) => [
  tag, origin, left, right, word, predictions[tag].join(','),
].join('\t')));
writeFileSync(join(out, 'results.json'), JSON.stringify({scores, observations}, null, 2) + '\n');
writeFileSync(join(out, 'checks.tsv'), checks.join('\n') + '\n');
console.log(JSON.stringify(scores));
