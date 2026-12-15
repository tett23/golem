import { createHash } from 'node:crypto';
import { readFileSync } from 'node:fs';
import { join } from 'node:path';
import { applyPatterns, loadPatterns, positions } from '../matcher.mjs';

export const left = 2;
export const right = 3;
const sources = {
  moby: ['mhyph.txt', 'latin1', '\xa5'],
  gcide: ['gcide.wlh', 'utf8', '-'],
  celex: ['Englishdataset', 'utf8', '-'],
};

function normalize(text, sep) {
  const map = new Map();
  for (const line of text.split(/\r?\n/u)) {
    const segments = line.trim().toLowerCase().split(sep);
    if (segments.some((segment) => !/^[a-z]+$/.test(segment))) continue;
    const word = segments.join('');
    if (word.length < left + right) continue;
    const breaks = positions(segments).filter(p => p >= left && p <= word.length - right);
    if (!map.has(word)) map.set(word, breaks);
    else if (map.get(word) && map.get(word).join() !== breaks.join()) map.set(word, null);
  }
  return map;
}

export function loadExperiment(data, work) {
  const patternFile = join(data, 'hyph-en-us.pat.txt');
  const exceptionFile = join(data, 'hyph-en-us.hyp.txt');
  const pat = loadPatterns(readFileSync(patternFile, 'utf8'));
  const exc = new Map(readFileSync(exceptionFile, 'utf8').trim().split(/\s+/u).map((line) =>
    [line.replaceAll('-', ''), positions(line.split('-'))]));
  const sets = Object.fromEntries(Object.entries(sources).map(([name, [file, encoding, separator]]) =>
    [name, normalize(readFileSync(join(work, file), encoding), separator)]));
  const inputDigests = Object.fromEntries([
    ...Object.entries(sources).map(([name, [path]]) => [name, join(work, path)]),
    ['patterns', patternFile], ['exceptions', exceptionFile],
  ].map(([name, path]) => [name, createHash('sha256').update(readFileSync(path)).digest('hex')]));
  return { pat, exc, sets, inputDigests };
}

const BITS = 20;
const MASK = (1 << BITS) - 1;
const hash = (s) => {
  let h = 2166136261;
  for (let i = 0; i < s.length; i++) h = Math.imul(h ^ s.charCodeAt(i), 16777619);
  return h & MASK;
};
const cues = /[aeiouy]/g;
function features(word, p) {
  const w = '^' + word + '$';
  const i = p + 1;
  const out = [0];
  for (let a = 0; a <= 5 && i - a >= 0; a++) {
    for (let b = 0; b <= 5 && i + b <= w.length; b++) {
      if (a + b < 2 || a + b > 8) continue;
      out.push(hash(w.slice(i - a, i) + '|' + w.slice(i, i + b)));
    }
  }
  for (let a = 1; a <= 4; a++) {
    const lhs = w.slice(Math.max(0, i - a), i);
    const rhs = w.slice(i, i + a);
    out.push(hash('v' + lhs.replace(cues, '*') + '|' + rhs.replace(cues, '*')));
    out.push(hash('c' + lhs.replace(/[^aeiouy^$]/g, '*') + '|' + rhs.replace(/[^aeiouy^$]/g, '*')));
  }
  out.push(hash('i' + Math.min(p, 8) + ':' + Math.min(word.length - p, 8)));
  out.push(hash('l' + word.length));
  return out;
}
function sigmoid(value) {
  return 1 / (1 + Math.exp(-value));
}

export function fit(rows, passes) {
  const weights = new Float32Array(1 << BITS);
  const counts = new Float32Array(1 << BITS);
  const examples = rows.flatMap(([word, gold]) =>
    Array.from({ length: word.length - left - right + 1 }, (_, index) => {
      const point = index + left;
      return [features(word, point), Number(gold.includes(point))];
    }));
  let state = 13698165;
  for (let pass = 0; pass < passes; pass++) {
    for (let j = examples.length - 1; j > 0; j--) {
      state ^= state << 13;
      state ^= state >>> 17;
      state ^= state << 5;
      const k = (state >>> 0) % (j + 1);
      [examples[j], examples[k]] = [examples[k], examples[j]];
    }
    for (const [ids, target] of examples) {
      let linear = 0;
      for (const id of ids) linear += weights[id];
      const gradient = target - sigmoid(linear);
      for (const id of ids) {
        counts[id] += gradient * gradient;
        weights[id] += (0.33 * gradient - 0.00007 * weights[id]) / Math.sqrt(1 + counts[id]);
      }
    }
  }
  return weights;
}

export function predictRows(rows, models, pat, exc) {
  return rows.map(([word, gold]) => {
    const baseline = applyPatterns(pat, word, left, right, exc);
    const scores = Array.from({ length: word.length - left - right + 1 }, (_, index) => {
      const point = index + left;
      const ids = features(word, point);
      return [baseline.includes(point), gold.includes(point), models.map((weights) =>
        sigmoid(ids.reduce((sum, id) => sum + weights[id], 0)))];
    });
    return [word, scores, baseline];
  });
}
export function metrics(rows, match) {
  let fp = 0;
  let fn = 0;
  let exact = 0;
  let gold = 0;
  for (const [, scores] of rows) {
    let all = true;
    for (const [baseline, truth, probabilities] of scores) {
      const pred = match(baseline, probabilities);
      gold += truth;
      if (pred && !truth) fp++;
      if (!pred && truth) fn++;
      all &&= pred === truth;
    }
    exact += all;
  }
  return { words: rows.length, fp, fn, exact, gold };
}
