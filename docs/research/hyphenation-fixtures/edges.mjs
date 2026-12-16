// Generate deterministic, artificial cases for the word-level matcher.
import assert from "node:assert/strict";

const cases = [];
const add = (family, word, expected, options = {}) => {
  cases.push({
    family, word, expected, left: 1, right: 1,
    patterns: "", bundled: "", book: "", file: "", ...options,
  });
};

for (let first = 1; first <= 9; first++) {
  for (let second = 1; second <= 9; second++) {
    for (let third = 1; third <= 9; third++) {
      const expected = Math.max(first, second, third) % 2 ? ["a", "bc"] : ["abc"];
      const rules = [`.a${first}b`, `a${second}b`, `a${third}bc.`];
      add("weight-overlap", "abc", expected, { patterns: rules.join(" ") });
      add("weight-overlap", "abc", expected, { patterns: rules.toReversed().join(" ") });
    }
  }
}

for (let left = 1; left <= 5; left++) {
  for (let right = 1; right <= 5; right++) {
    const word = "abcde";
    const patterns = ".a1b1c1d1e.";
    const expected = [word.slice(0, left)];
    for (let index = left + 1; index <= word.length - right; index++) {
      expected.push(word.slice(index - 1, index));
    }
    if (left <= word.length - right) expected.push(word.slice(word.length - right));
    add("left-right-minima", word, left <= word.length - right ? expected : [word],
      { left, right, patterns });
    add("exception-bypasses-minima", word, ["a", "bcd", "e"],
      { left, right, patterns, bundled: "a-bcd-e" });
  }
}

for (const [word, parts] of [
  ["ÀBC", ["À", "BC"]], ["déjà", ["dé", "jà"]], ["ΑΒΓ", ["ΑΒ", "Γ"]],
  ["ЇЖА", ["Ї", "ЖА"]], ["𐐀𐐁𐐂", ["𐐀", "𐐁𐐂"]], ["a\u0301bc", ["a\u0301", "bc"]],
]) {
  const position = parts[0].length;
  const lower = word.toLowerCase();
  const patterns = `.${lower.slice(0, position)}9${lower.slice(position)}.`;
  add("case-and-codepoints", word, parts, { patterns });
  for (const [prefix, suffix] of [["x", ""], ["", "x"], ["x", "x"]]) {
    const padded = prefix + word + suffix;
    add("word-anchors", padded, [padded], { patterns });
  }
  add("exception-without-patterns", word, parts, { bundled: parts.join("-") });
  add("exception-suppresses-pattern", word, [word], { patterns, bundled: word });
}

for (const [book, file, expected] of [
  ["", "", ["ab", "c", "d"]], ["a-bcd", "", ["a", "bcd"]],
  ["xy-z", "", ["ab", "c", "d"]], ["a-bcd", "abcd", ["abcd"]],
  ["abcd", "abc-d", ["abc", "d"]], ["a-bcd", "x-yz", ["a", "bcd"]],
]) {
  add("exception-precedence", "abcd", expected,
    { patterns: "a1b", bundled: "ab-c-d x-y-z", book, file });
}

add("empty-word", "", [""], { patterns: ".a1b." });
add("single-letter", "a", ["a"], { patterns: ".a1." });
add("duplicate-pattern-key", "abcd", ["abcd"], { patterns: "a1b a2b" });
add("duplicate-pattern-key", "abcd", ["a", "bcd"], { patterns: "a2b a1b" });

for (const test of cases) {
  assert.equal(test.expected.join(""), test.word);
  process.stdout.write(JSON.stringify(test) + "\n");
}
