import { applyPatterns, loadPatterns } from "./matcher.mjs";

const profiles = [
  { name: "strict", minimum: 5, positivePenalty: 12 },
  { name: "guarded", minimum: 4, positivePenalty: 7 },
  { name: "balanced", minimum: 3, positivePenalty: 4 },
];

function collect(words, model, level, left, right) {
  const support = new Map();
  const addsBreak = level % 2 === 1;
  const minLength = level === 1 ? 2 : 3;
  const maxLength = level === 1 ? 5 : 6;
  for (const { word, expected } of words) {
    const letters = [".", ...word, "."];
    const before = new Set(applyPatterns(model, word, left, right));
    const truth = new Set(expected);
    // Count each candidate at most once per word for each outcome.
    const inWord = new Map();
    for (let point = left; point <= letters.length - 2 - right; point++) {
      if (before.has(point) === addsBreak) continue;
      const target = point + 1;
      for (let start = Math.max(0, target - maxLength + 1); start < target; start++) {
        for (let end = Math.max(target + 1, start + minLength); end <= Math.min(letters.length, start + maxLength); end++) {
          if (start === 0 && end === letters.length) continue;
          const candidate = letters.slice(start, target).join("") + "#" + letters.slice(target, end).join("");
          const helps = truth.has(point) === addsBreak;
          inWord.set(candidate, (inWord.get(candidate) ?? 0) | (helps ? 1 : 2));
        }
      }
    }
    for (const [rule, outcomes] of inWord) {
      const tally = support.get(rule) ?? [0, 0];
      if (outcomes & 1) tally[0]++;
      if (outcomes & 2) tally[1]++;
      support.set(rule, tally);
    }
  }
  return support;
}

export function score(words, model, left, right, exceptions) {
  const stats = { words: words.length, gold: 0, predicted: 0, fp: 0, fn: 0, wordsFP: 0, wordsFN: 0, exact: 0 };
  const predictions = [];
  for (const { word, expected } of words) {
    const found = applyPatterns(model, word, left, right, exceptions);
    const fp = found.filter((point) => !expected.includes(point)).length;
    const fn = expected.filter((point) => !found.includes(point)).length;
    stats.gold += expected.length;
    stats.predicted += found.length;
    stats.fp += fp;
    stats.fn += fn;
    stats.wordsFP += Number(fp > 0);
    stats.wordsFN += Number(fn > 0);
    stats.exact += Number(fp + fn === 0);
    predictions.push(found);
  }
  return { stats, predictions };
}

function serialize(rules) {
  // Golem stores one weight vector per letter key. Combine all selected weights
  // for that key before serializing, including rules at different positions.
  const byKey = new Map();
  for (const rule of rules) {
    const offset = [...rule.split(/[1-3]/u)[0]].length;
    const weight = Number(rule.match(/[1-3]/u)[0]);
    const key = rule.replace(/[1-3]/u, "");
    const weights = byKey.get(key) ?? Array([...key].length + 1).fill(0);
    weights[offset] = Math.max(weights[offset], weight);
    byKey.set(key, weights);
  }
  return [...byKey.keys()].sort().map((key) => {
    const weights = byKey.get(key);
    return [...key].map((char, index) => (weights[index] || "") + char).join("") + (weights.at(-1) || "");
  });
}

export function train(words, validation, left, right) {
  let selected;
  const initial = collect(words, loadPatterns(""), 1, left, right);
  for (const profile of profiles) {
    const rules = [];
    for (const level of [1, 2, 3]) {
      const support = level === 1 ? initial : collect(words, loadPatterns(serialize(rules).join(" ")), level, left, right);
      const penalty = level === 2 ? 2 : profile.positivePenalty;
      for (const [rule, [good, bad]] of support) {
        if (good - penalty * bad >= profile.minimum) rules.push(rule.replace("#", String(level)));
      }
    }
    const patterns = serialize(rules);
    const model = loadPatterns(patterns.join(" "));
    const { stats } = score(validation, model, left, right);
    const loss = 5 * stats.fp + stats.fn;
    if (!selected || loss < selected.loss || (loss === selected.loss && patterns.length < selected.patterns.length)) {
      selected = { model, patterns, profile: profile.name, loss };
    }
  }
  return selected;
}
