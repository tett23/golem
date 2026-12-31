#!/bin/sh
# root ADR 0679: verify manuscript conversion model invariants and 4-dialect
# correspondence in Lean (root_adr0679_i1_partition, root_adr0679_i2_raw,
# root_adr0679_i3_preamble, and 4-dialect recognizer trace matching).
set -eu

here=$(cd "$(dirname "$0")" && pwd)
lean=${LEAN:-lean}
tmp=$(mktemp -d "${TMPDIR:-/tmp}/manuscript-conversion-model.XXXXXX")
trap 'rm -rf "$tmp"' EXIT HUP INT TERM

(cd "$here" && LEAN_PATH="$tmp" "$lean" -o "$tmp/Conversion.olean" Conversion.lean)

cat <<'LEAN' > "$tmp/ModelCheck.lean"
import Conversion
open ManuscriptConversion

def toBytes (s : String) : Bytes :=
  s.toUTF8.data.toList

def expect (label : String) (cond : Bool) : IO Unit := do
  if cond then
    IO.println s!"ok: {label}"
  else
    throw (IO.userError s!"NG: {label}")

def listRecognizer (steps : List (Kind × Nat)) : Recognizer :=
  fun _d s =>
    -- Match the step whose byte length fits or is tested directly by prefix.
    -- For deterministic trace replay, we index by remaining byte length.
    steps.find? (fun (_, n) => n ≤ s.length)

def replayRecognizer (table : List (Bytes × Option (Kind × Nat))) : Recognizer :=
  fun _d s =>
    match table.find? (fun (pref, _) => pref == s) with
    | some (_, res) => res
    | none => none

def testPartition : IO Unit := do
  -- 1. Empty input
  let rConstZero : Recognizer := fun _ _ => some (.paragraph, 0)
  let emptyRes := scan rConstZero .gfm 0 []
  expect "root_adr0679_i1_partition: empty input" (emptyRes == [] && sourceOf emptyRes == [])

  -- 2. Zero-length consumption falls back to raw of entire remaining input
  let inp := toBytes "abc\r\ndef"
  let zeroRes := scan rConstZero .gfm inp.length inp
  expect "root_adr0679_i1_partition: zero length -> raw whole"
    (zeroRes == [⟨.raw, inp⟩] && sourceOf zeroRes == inp && zeroRes.length ≤ inp.length)

  -- 3. Exact length consumption consumes entire input in one piece
  let rExact : Recognizer := fun _ s => some (.paragraph, s.length)
  let exactRes := scan rExact .zenn inp.length inp
  expect "root_adr0679_i1_partition: exact length -> full consume"
    (exactRes == [⟨.paragraph, inp⟩] && sourceOf exactRes == inp)

  -- 4. Exceeding length (s.length + 1) falls back to raw of entire remaining input
  let rOver : Recognizer := fun _ s => some (.paragraph, s.length + 1)
  let overRes := scan rOver .latex inp.length inp
  expect "root_adr0679_i1_partition: over length -> raw whole"
    (overRes == [⟨.raw, inp⟩] && sourceOf overRes == inp)

  -- 5. CRLF multi-step scan preserves exact bytes
  let line1 := toBytes "hello\r\n"
  let line2 := toBytes "world\r\n"
  let crlf := line1 ++ line2
  let rCrlf := replayRecognizer [(crlf, some (.paragraph, line1.length)), (line2, some (.paragraph, line2.length))]
  let crlfRes := scan rCrlf .gfm crlf.length crlf
  expect "root_adr0679_i1_partition: CRLF multi-step"
    (crlfRes == [⟨.paragraph, line1⟩, ⟨.paragraph, line2⟩] && sourceOf crlfRes == crlf)

def testRaw : IO Unit := do
  -- Astral plane character (U+1D11E MUSICAL SYMBOL G CLEF: 4 UTF-8 bytes) next to unknown command and unclosed Zenn fence
  let prefixBytes := toBytes "𝄞 "
  let unknownBytes := toBytes "\\unknowncmd[a]{b}"
  let unclosedBytes := toBytes ":::message\nunclosed"
  let full := prefixBytes ++ unknownBytes ++ unclosedBytes
  let r := replayRecognizer [
    (full, some (.paragraph, prefixBytes.length)),
    (unknownBytes ++ unclosedBytes, some (.raw, unknownBytes.length)),
    (unclosedBytes, none)
  ]
  let ps := scan r .zenn full.length full
  let enc : Encoder := fun _ p =>
    match p.kind with
    | .paragraph => toBytes "OUT_PARA:" ++ p.source
    | _ => p.source
  let out := output enc .zenn ps
  let expected := (toBytes "OUT_PARA:" ++ prefixBytes) ++ mark unknownBytes ++ mark unclosedBytes
  expect "root_adr0679_i2_raw, root ADR 0834 I1: astral char + unknown cmd + unclosed fence are marks at offset"
    (ps.length == 3 && sourceOf ps == full && out == expected)
  -- the values read back with their newlines as LF, whatever the literal escapes
  let awkward := ["\\foo[a]{b|c}", "\"\\\"", "a\r\nb\rc\n", "```\n", "", "𝄞\\"].map toBytes
  let values := awkward.map (fun s => readMark (mark s ++ toBytes "後"))
  expect "root ADR 0834 I1: the value of a mark reads back as its source, newlines as LF"
    (values == awkward.map (fun s => some (lf s, markClose ++ toBytes "後")) &&
      lf (toBytes "a\r\nb\rc\n") == toBytes "a\nb\nc\n")

def testPreamble : IO Unit := do
  let inp := toBytes "\\documentclass{article}\n"
  let rPre : Recognizer := fun _ s => some (.preamble, s.length)
  let enc : Encoder := fun _ _ => toBytes "CONVERTED"
  let dialects : List Dialect := [.gfm, .zenn, .latex, .tikz]
  let results := dialects.map (fun d => (d, scan rPre d inp.length inp, output enc d (scan rPre d inp.length inp)))
  let okLatex := results.all (fun (d, ps, out) =>
    match d with
    | .latex => ps == [⟨.preamble, inp⟩] && out == mark inp
    | _ => ps == [⟨.raw, inp⟩] && out == mark inp)
  expect "root_adr0679_i3_preamble: preamble only in latex, a mark in all 4 dialects" okLatex

def testFourDialects : IO Unit := do
  -- 1. Markdown GFM: heading + paragraph
  let gfmH := toBytes "# Title\n\n"
  let gfmP := toBytes "Body text\n"
  let gfmAll := gfmH ++ gfmP
  let rGfm := replayRecognizer [(gfmAll, some (.heading, gfmH.length)), (gfmP, some (.paragraph, gfmP.length))]
  let psGfm := scan rGfm .gfm gfmAll.length gfmAll

  -- 2. Markdown Zenn: message + embed (raw)
  let zennMsg := toBytes ":::message\nhi\n:::\n\n"
  let zennEmbed := toBytes "@[youtube](dQw4w9WgXcQ)\n"
  let zennAll := zennMsg ++ zennEmbed
  let rZenn := replayRecognizer [(zennAll, some (.paragraph, zennMsg.length)), (zennEmbed, some (.raw, zennEmbed.length))]
  let psZenn := scan rZenn .zenn zennAll.length zennAll

  -- 3. LaTeX: preamble + section + unknown env (raw) + postamble
  let texPre := toBytes "\\documentclass{article}\n\\begin{document}\n"
  let texSec := toBytes "\\section{Intro}\n"
  let texRaw := toBytes "\\begin{customenv}\nx\n\\end{customenv}\n"
  let texPost := toBytes "\\end{document}\n"
  let texAll := texPre ++ texSec ++ texRaw ++ texPost
  let rTex := replayRecognizer [
    (texAll, some (.preamble, texPre.length)),
    (texSec ++ texRaw ++ texPost, some (.heading, texSec.length)),
    (texRaw ++ texPost, some (.raw, texRaw.length)),
    (texPost, some (.preamble, texPost.length))
  ]
  let psTex := scan rTex .latex texAll.length texAll

  -- 4. TikZ: tikzpicture + unknown env (raw)
  let tikzPic := toBytes "\\begin{tikzpicture}\n\\draw (0,0)--(1,1);\n\\end{tikzpicture}\n"
  let tikzRaw := toBytes "\\begin{unknown}\nx\n\\end{unknown}\n"
  let tikzAll := tikzPic ++ tikzRaw
  let rTikz := replayRecognizer [
    (tikzAll, some (.figure, tikzPic.length)),
    (tikzRaw, some (.raw, tikzRaw.length))
  ]
  let psTikz := scan rTikz .tikz tikzAll.length tikzAll

  let enc : Encoder := fun _ p =>
    match p.kind with
    | .raw => p.source
    | .preamble => p.source
    | _ => toBytes "[converted]"

  let okAll :=
    sourceOf psGfm == gfmAll &&
    sourceOf psZenn == zennAll &&
    output enc .zenn psZenn == (toBytes "[converted]" ++ mark zennEmbed) &&
    sourceOf psTex == texAll &&
    output enc .latex psTex == (mark texPre ++ toBytes "[converted]" ++ mark texRaw ++ mark texPost) &&
    sourceOf psTikz == tikzAll &&
    output enc .tikz psTikz == (toBytes "[converted]" ++ mark tikzRaw)

  expect "root_adr0679_a1_proofs: 4-dialect model correspondence" okAll

#eval do
  testPartition
  testRaw
  testPreamble
  testFourDialects
LEAN

(cd "$tmp" && LEAN_PATH="$tmp" "$lean" ModelCheck.lean)
