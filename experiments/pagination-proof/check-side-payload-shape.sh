#!/bin/sh
# Tie fresh and reused payload construction to the modeled producer boundary:
# composeBeside, the round before (reusedBeside), the disk (reusedBesideDisk,
# BesideDisk.lean: the units it stops at are no paragraphs), and that nothing
# of the free placement with a wrapped figure is saved on the disk (its grid).
set -eu
root=$(CDPATH='' cd -- "$(dirname "$0")/../.." && pwd)
figures=${1:-$root/modules/golem-typeset/src/Golem/Typeset/Flow/Figures.hs}
build=${2:-$root/modules/golem-typeset/src/Golem/Typeset/Flow/Build.hs}
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT HUP INT TERM
awk '
  /^composeBeside fe widths unitAt i pf = go / { body = 1 }
  body && /^[ ]+c <- forceComposed / { capture = 1 }
  capture && /^[ ]+\| free,/ { exit }
  capture { sub(/--.*/, ""); print }
' "$figures" | tr -d '[:space:]' >"$tmp/fresh"
cat <<'EXPECTED' | tr -d '[:space:]' >"$tmp/expected-fresh"
c <- forceComposed (composeUnit fe widths (lineWidths !!) (fst . (lineCuts !!)) u)
((j, (c, offset)) :) <$> go (j + 1) (offset + length (cLines c)) (distance + fromIntegral (length (cLines c)) * unitPitch u)
EXPECTED
diff -u "$tmp/expected-fresh" "$tmp/fresh"
awk '
  /^buildFlowCached stages cacheDir globalKey inp geom fonts images prev assumed = do$/ { body = 1 }
  body && /^      reusedBeside i = do$/ { capture = 1 }
  capture && /^      mapper ::/ { exit }
  capture { sub(/--.*/, ""); print }
' "$build" | tr -d '[:space:]' >"$tmp/cached"
cat <<'EXPECTED' | tr -d '[:space:]' >"$tmp/expected-cached"
reusedBeside i = do
  p <- prev
  let before = cuBesides (bComposed p)
      js = besideParagraphs unitAt before i
      around = [k | k <- [i .. maybe (i + 1) (+ 1) (listToMaybe (reverse js))], k < length units]
  if all (`Set.member` unchanged) around then Just [(j, before Map.! j) | j <- js] else Nothing
reusedBesideDisk i =
  case Map.lookup i figures of
    Just _ ->
      let afterIds = takeWhile (\k -> maybe False (\u -> not (isFigure u) && not (isTable u) && not (isGap u)) (Map.lookup k unitAt)) [i + 1 ..]
          cached = [(j, v) | j <- afterIds, Just v <- [Map.lookup j diskBesides]]
       in if not (null cached) && length cached == length afterIds then Just cached else Nothing
    Nothing -> Nothing
isGap u = case uKind u of
  UGap _ -> True
  UBreak _ -> True
  USection {} -> True
  UPageControl _ -> True
  UBlank _ -> True
  UKeepNext _ -> True
  UHeldNeedLines {} -> True
  UMaster _ -> True
  UCode {} -> True
  UColumns _ -> True
  USetColumns {} -> True
  _ -> False
isFigure u = case uKind u of
  UFigure _ -> True
  UHide {} -> True
  _ -> False
isTable u = case uKind u of
  UTable {} -> True
  _ -> False
EXPECTED
diff -u "$tmp/expected-cached" "$tmp/cached"
awk '
  /^  forM_ cacheDir / { capture = 1 }
  capture { sub(/--.*/, ""); print }
  capture && /saveChapterFlowCache/ { exit }
' "$build" | tr -d '[:space:]' >"$tmp/saved"
cat <<'EXPECTED' | tr -d '[:space:]' >"$tmp/expected-saved"
forM_ cacheDir $ \dir ->
  if free && not (null jobs)
    then pure ()
    else forM_ (Map.elems diskMisses) $ \(key, docUnits) ->
      let relOf = Map.fromList (zip (map fst docUnits) [0 ..])
          cSingles = [(rel, v) | (absId, rel) <- Map.toList relOf, Just v <- [Map.lookup absId singles]]
          cBesides = [(rel, v) | (absId, rel) <- Map.toList relOf, Just v <- [Map.lookup absId besides]]
          cTables = [(rel, v) | (absId, rel) <- Map.toList relOf, Just v <- [Map.lookup absId tables]]
       in saveChapterFlowCache dir key (ChapterFlowCache cSingles cBesides cTables)
EXPECTED
diff -u "$tmp/expected-saved" "$tmp/saved"
