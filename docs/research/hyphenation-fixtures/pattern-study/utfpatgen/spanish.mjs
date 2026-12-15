import { loadPatterns } from "../matcher.mjs";

export function spanishRules(source) {
  const vowels = [..."aeiouáéíóúü"];
  const consonants = [..."bcdfgjklmnñpqrstvwxyz"];
  const rules = ["c8h", "l8l", "r8r", "q8u", "g8ue", "g8ui", "g8üe", "g8üi"];
  for (const vowel of vowels) {
    for (const after of vowels) rules.push(vowel + "8" + after);
    rules.push("x8" + vowel);
    for (const before of vowels) rules.push(before + "9x" + vowel);
    for (const after of consonants) rules.push(vowel + "x9" + after);
  }
  for (const prefix of ["ciber", "hiper", "inter", "super"]) {
    rules.push("." + prefix + "9r", "." + prefix.slice(0, -1) + "8rr");
  }
  for (const prefix of ["neo", "para", "pre", "pseudo", "seudo"]) {
    for (const onset of ["gn", "mn", "ps", "pt"]) {
      rules.push("." + prefix + "9" + onset, "." + prefix + onset[0] + "8" + onset[1]);
    }
  }
  // Combine positions before writing. Golem keeps one vector per letter key.
  const model = loadPatterns(source);
  for (const rule of rules) {
    const [[key, weights]] = loadPatterns(rule).table;
    const current = model.table.get(key) ?? weights.map(() => 0);
    model.table.set(key, weights.map((value, i) => Math.max(value, current[i])));
  }
  return [...model.table].sort(([a], [b]) => a < b ? -1 : a > b ? 1 : 0).map(([key, weights]) =>
    [...key].map((letter, i) => (weights[i] || "") + letter).join("") + (weights.at(-1) || "")
  ).join("\n") + "\n";
}
