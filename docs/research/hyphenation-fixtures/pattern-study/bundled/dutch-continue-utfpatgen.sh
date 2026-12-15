#!/bin/sh
set -eu

trainer_source=$(cd "${1:?UTFPatgen directory with tangled C and header}" && pwd)
seed_stage=$(cd "${2:?Four-stage compact directory}" && pwd)
output=${3:?New extended output directory}
repo=$(pwd)
mkdir -p "$output/extended"
work=$(cd "$output/extended" && pwd)
cd "$work"

cp "$trainer_source/utfpatgen.h" utfpatgen.h
node --input-type=module - "$trainer_source/utfpatgen.c" "$seed_stage/compact.raw" <<'JS'
import {readFileSync, writeFileSync} from 'node:fs';
const [source, patterns] = process.argv.slice(2);
const input = readFileSync(source, 'utf8');
const lineReader = 'bool read_line(FILE*stream,struct string_buffer*buf){\nreset_buffer(buf);\nchar c;';
if (!input.includes(lineReader)) throw new Error('unexpected UTFPatgen line reader');
writeFileSync('utfpatgen-seeded.c', input.replace(lineReader, lineReader.replace('char c;', 'int c;')));
const seed = readFileSync(patterns);
for (let index = 0; index < seed.length; index++) {
  if (seed[index] === 0x2e) seed[index] = 0xff;
}
writeFileSync('seed.raw', seed);
JS
cc -O2 -o utfpatgen-seeded utfpatgen-seeded.c
head -n 1000 "$seed_stage/words" > smoke-words
printf '%s\n' '5 1' 'n' | ./utfpatgen-seeded smoke-words seed.raw seeded-noop.raw "$seed_stage/translate" > seeded-noop.log 2>&1
cmp "$seed_stage/compact.raw" seeded-noop.raw
printf '%s\n' '5 6' '2 8' '1 6 3' '3 8' '2 1 2' 'n' |
  ./utfpatgen-seeded "$seed_stage/words" seed.raw extended.raw "$seed_stage/translate" > trainer.log 2>&1

cd "$repo"
node --input-type=module - "$work" <<'JS'
import {writeFileSync} from 'node:fs';
import {join} from 'node:path';
import {decodePatterns} from './docs/research/hyphenation-fixtures/pattern-study/utfpatgen/train.mjs';
const work = process.argv[2];
writeFileSync(join(work, 'native.pat.txt'), decodePatterns(join(work, 'extended.raw')));
JS
