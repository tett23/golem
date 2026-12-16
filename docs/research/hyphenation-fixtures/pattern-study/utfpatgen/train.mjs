import { readFileSync, writeFileSync } from "node:fs";
import { spawn } from "node:child_process";
import { join } from "node:path";

export function decodePatterns(path) {
  const encoded = readFileSync(path);
  const bytes = [];
  for (let i = 0; i < encoded.length; i++) {
    if (encoded[i] === 0xfe) {
      const weight = encoded[++i];
      if (!(weight >= 1 && weight <= 9)) throw new Error("invalid pattern level " + weight);
      bytes.push(0x30 + weight);
    } else {
      bytes.push(encoded[i]);
    }
  }
  return Buffer.from(bytes).toString("utf8");
}

export function writeInput(rows, directory, left, right) {
  const alphabet = new Set();
  const words = [];
  for (const { word, expected } of rows) {
    const letters = [...word];
    letters.forEach((letter) => alphabet.add(letter));
    words.push(letters.map((letter, i) => (expected.includes(i) ? "-" : "") + letter).join(""));
  }
  writeFileSync(join(directory, "words"), words.join("\n") + "\n");
  const header = String(left).padStart(2) + String(right).padStart(2) + "\n";
  writeFileSync(join(directory, "translate"), header + [...alphabet].sort().map((letter) => " " + letter + " ").join("\n") + "\n");
  writeFileSync(join(directory, "empty"), "");
}

export async function build(bin, profile, settings, directory) {
  const file = join(directory, profile + ".raw");
  const input = ["1 " + settings.length, ...settings.flatMap(([min, max, good, bad, threshold]) =>
    [min + " " + max, good + " " + bad + " " + threshold]), "n", ""].join("\n");
  await new Promise((done, fail) => {
    const proc = spawn(bin, ["words", "empty", file, "translate"], { cwd: directory });
    let log = "";
    proc.stdout.on("data", (chunk) => { log += chunk; });
    proc.stderr.on("data", (chunk) => { log += chunk; });
    proc.on("error", fail);
    proc.on("close", (code) => {
      writeFileSync(join(directory, profile + ".log"), log);
      if (code === 0 && !/unknown letter|bad input|could not|error:/iu.test(log)) done();
      else fail(new Error(profile + ": " + log.slice(-700)));
    });
    proc.stdin.on("error", fail);
    proc.stdin.end(input);
  });
  return decodePatterns(file);
}

