export const lower = (text) => Array.from(text, (char) => [...char.toLowerCase()][0]).join("");

export function positions(parts) {
  let offset = 0;
  return parts.slice(0, -1).map((part) => (offset += [...part].length));
}

export function loadPatterns(source) {
  const table = new Map();
  for (const pattern of source.trim().split(/\s+/u).filter(Boolean)) {
    const chars = [];
    const weights = [];
    let pending = 0;
    for (const char of pattern) {
      if (/^[0-9]$/u.test(char)) {
        pending = Number(char);
      } else {
        chars.push(char);
        weights.push(pending);
        pending = 0;
      }
    }
    weights.push(pending);
    table.set(chars.join(""), weights);
  }
  return { table, maxLength: Array.from(table.keys()).reduce((max, key) => Math.max(max, [...key].length), 0) };
}

export function applyPatterns(model, word, left, right, exceptions = new Map()) {
  const letters = [...lower(word)];
  const exception = exceptions.get(letters.join(""));
  if (exception) return exception;
  const padded = [".", ...letters, "."];
  const scores = new Uint8Array(padded.length + 1);
  for (let start = 0; start < padded.length; start++) {
    let key = "";
    for (let end = start; end < Math.min(start + model.maxLength, padded.length); end++) {
      key += padded[end];
      const weights = model.table.get(key);
      if (!weights) continue;
      for (let index = 0; index < weights.length; index++) {
        scores[start + index] = Math.max(scores[start + index], weights[index]);
      }
    }
  }
  const output = [];
  for (let point = left; point <= letters.length - right; point++) {
    if (scores[point + 1] % 2) output.push(point);
  }
  return output;
}
