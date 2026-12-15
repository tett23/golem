import { createHash } from 'node:crypto';
import { readFileSync } from 'node:fs';
import { join } from 'node:path';
import { lower, positions } from '../matcher.mjs';

export const fixedSeed = 'golem-nl-native-2026-12-06-v1';
export const digest = (text) => createHash('sha256').update(text).digest('hex');
export const bucket = ({ hash }) => Number.parseInt(hash.slice(0, 8), 16) % 10;
const rank = (word) => digest(fixedSeed + '\0' + word);

export function readDutchSources(wiki, datasets) {
  const sourcePaths = {
    'wiki': wiki,
    'celex': join(datasets, 'dictionarywords.txt'),
    'loan': join(datasets, 'loanwords.txt'),
  };
  const inputDigests = {};
  function readWords(path, source) {
    const input = readFileSync(path, 'utf8');
    inputDigests[source] = digest(input);
    const result = new Map();
    for (const line of input.split(/\r?\n/u)) {
      const parts = line.trim().normalize('NFC').split('-');
      const word = lower(parts.join(''));
      if (!/^\p{L}{4,64}$/u.test(word) || parts.some((part) => !part)) continue;
      const expected = positions(parts).filter((point) => point >= 2 && point <= [...word].length - 2);
      if (!result.has(word)) result.set(word, { word, expected, hash: rank(word) });
      else if (result.get(word) && String(result.get(word).expected) !== String(expected)) result.set(word, null);
    }
    return result;
  }
  const sources = Object.fromEntries(Object.entries(sourcePaths).map(([name, path]) => [name, readWords(path, name)]));
  return {sourcePaths, sources, inputDigests};
}
