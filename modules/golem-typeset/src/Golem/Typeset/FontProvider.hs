{- | The font provider backed by golem-font (HarfBuzz and FreeType): the
font roles of style.toml that the PDF uses, their Japanese and Latin
faces, shaping, subsetting and the PDF font descriptions (golem-driver
ADR 0002 and 0003, golem-font ADR 0001 and 0002).
-}
module Golem.Typeset.FontProvider
  ( golemFontProvider,
    cffFontProgram,
    pdfFontDiagnostics,
    toUnicodeOf,
    actualTextOf,
  )
where

import Control.Applicative ((<|>))
import Data.ByteString qualified as BS
import Data.Containers.ListUtils (nubOrd, nubOrdOn)
import Data.Function (on)
import Data.Functor ((<&>))
import Data.List (find, groupBy, mapAccumL, nub)
import Data.Map.Strict qualified as Map
import Data.Maybe (catMaybes, fromMaybe, isJust)
import Data.Ratio ((%))
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Golem.Font
import Golem.Font.Cff (CffCheck (..), CffResult (..), SeacError (..), checkCffReferences)
import Golem.Layout.Japanese (CharClass (..), charClass, isExtending, isVariationSelector)
import Golem.Layout.Orientation (turnsInVertical)
import Golem.Pdf qualified as P
import Golem.Project.Feature (normalFeatureTexts)
import Golem.Project.Files (Files (..))
import Golem.Project.Paths (PathError (..), pathErrorMessage)
import Golem.Project.Style.Types (FontRole (..), Style (..), UnicodeFontRule (..))
import Golem.Syntax
import Golem.Typeset (FontProvider (..), LoadedFonts (..), Shaped (..), Shaping (..), bodyFontDiagnostics, bodyRole, normalTexts, usedRoles)
import Golem.Typeset.Memo (fromShapingTextKey, memoWith, shapingTextKey)
import Golem.Typeset.TextLayer (ClusterPart (..), actualTextOf, toUnicodeOf)
import Golem.Unicode.CharClass (isDualCharacter)
import Golem.Unicode.FontMatch (UnicodeFontMatch, isEmojiCluster, matchesUnicodeFont)
import Golem.Unicode.Grapheme (graphemeClusters)
import Numeric (showFFloat)
import Text.Printf (printf)

{- | Every file that cannot be loaded is reported, once per path (G08002,
G08003, G08004); G08005 is checked only when all are loaded. The
diagnostics are at the top of @fid@ (golem-driver ADR 0016).
-}
golemFontProvider :: FontProvider
golemFontProvider = FontProvider $ \files fid style locals ->
  let body = bodyRole style
      err code = diagnostic code Error (mkSpan fid 0 0)
      read' path = do
        r <- filesResolve files path
        case r of
          -- reported by the driver before the fonts are loaded; kept for a provider used alone
          Left Missing -> pure (Left (err "G08002" (T.pack ("フォントのファイルがありません: " <> path))))
          -- a path outside the project is its own cause (docs/adr/0421)
          Left e -> pure (Left (err "G03279" (T.pack (pathErrorMessage e <> ": " <> path))))
          Right rel -> Right <$> filesRead files rel
      -- a file at the instance of a role (Golem ADR 0358): Left of a file's diagnostic, or Right of why the instance is not in it
      load bytes path inst = do
        loaded <- loadFontAt inst bytes
        pure $ case loaded of
          Right f
            | fontIsCff2 f -> Left (Left (cff2Diagnostic fid path))
            | otherwise -> Right (bytes, f, path)
          Left Unreadable -> Left (Left (err "G08003" ("フォントを読み込めません: " <> T.pack path)))
          Left (EmbeddingRestricted t) -> Left (Left (err "G08004" ("ライセンスが埋め込みを禁じているフォントです（fsType " <> T.pack (printf "0x%04X" t) <> "）: " <> T.pack path)))
          Left (InstanceErrors es) -> Left (Right es)
   in case bodyFontDiagnostics fid style of
        -- reported by the driver before the fonts are loaded; kept for a provider used alone
        ds@(_ : _) -> pure (Left ds)
        [] -> do
          let roles = [(r, fr) | r <- usedRoles style locals, Just fr <- [Map.lookup r (stFonts style)]]
              basicKeys = [(p, roleInstance fr) | (_, fr) <- roles, Just p <- [frJa fr, frLatin fr]]
              ruleKeys = [(ufFont rule, defaultInstance) | (_, fr) <- roles, rule <- frUnicodeFonts fr]
              keys = nubOrd (basicKeys <> ruleKeys)
              paths = nubOrd (map fst keys)
          contents <- Map.fromList <$> mapM (\p -> (p,) <$> read' p) paths
          loadedKeys <-
            Map.fromList
              <$> mapM
                ( \k@(p, inst) ->
                    (k,) <$> case Map.lookup p contents of
                      Just (Right bytes) -> load bytes p inst
                      Just (Left d) -> pure (Left (Left d))
                      Nothing -> pure (Left (Right []))
                )
                keys
          let loadedFace inst p = either (const Nothing) Just =<< Map.lookup (p, inst) loadedKeys
              side f fr = f fr >>= loadedFace (roleInstance fr)
              roleFiles = [(r, fr, side frJa fr, side frLatin fr) | (r, fr) <- roles]
              ruleFiles fr = [(ufMatches rule, f) | rule <- frUnicodeFonts fr, Just f <- [loadedFace defaultInstance (ufFont rule)]]
              -- each file that cannot be loaded once, in the order of the files (G08002, G08003, G08004, G08019)
              fileErrors = nub [d | p <- paths, ((p', _), Left (Left d)) <- Map.toList loadedKeys, p' == p]
              -- the instances of each role and face (G08110, G08111, G08112; Golem ADR 0358)
              roleErrors = [d | (r, fr) <- roles, p <- nubOrd (catMaybes [frJa fr, frLatin fr]), Just (Left (Right es)) <- [Map.lookup (p, roleInstance fr) loadedKeys], d <- instanceDiagnostics fid r p es]
          pure $ case fileErrors <> roleErrors of
            ds@(_ : _) -> Left ds
            [] ->
              let -- faces in order: body Japanese, body Latin, then the other roles by name; the same bytes at the same coordinates are one face
                  ordered = concat [catMaybes [ja, la] | (_, _, ja, la) <- roleFiles] <> [f | (_, fr) <- roles, (_, f) <- ruleFiles fr]
                  faces = nubOrdOn faceKey ordered
                  faceKey (b, f, _) = (b, fontCoordinates f)
                  faceOf x = length (takeWhile (\y -> faceKey y /= faceKey x) faces)
                  roleFaces = Map.fromList [(r, (faceOf <$> ja, faceOf <$> la, normalFeatureTexts (frFeatures fr), frPunctuationProportional fr)) | (r, fr, ja, la) <- roleFiles]
                  ruleFaces = Map.fromList [(r, [(predicates, faceOf f) | (predicates, f) <- ruleFiles fr]) | (r, fr) <- roles, not (null (frUnicodeFonts fr))]
                  clashes =
                    [ (n, p1, p2)
                    | ((_, f1, p1), i) <- zip faces [0 :: Int ..],
                      ((_, f2, p2), j) <- zip faces [0 ..],
                      i < j,
                      let n = fontPostScriptName f1,
                      not (T.null n),
                      n == fontPostScriptName f2
                    ]
               in case clashes of
                    ((n, p1, p2) : _) -> Left [err "G08005" ("PostScript 名が同じ異なるフォントがあります: " <> n <> "（" <> T.pack p1 <> "、" <> T.pack p2 <> "）")]
                    [] -> Right (provide fid [(f, p) | (_, f, p) <- faces] body roleFaces ruleFaces)

{- | G08019 (golem-font ADR 0003): a font with CFF2 outlines cannot be
embedded in the PDF. At the top of @fid@, as the other font diagnostics.
-}
cff2Diagnostic :: FileId -> FilePath -> Diagnostic
cff2Diagnostic fid path =
  diagnostic "G08019" Error (mkSpan fid 0 0) ("CFF2 の輪郭のフォントは PDF に埋め込めません: " <> T.pack path <> "。CFF か TrueType の輪郭のフォントを使ってください")

{- | The diagnostics of the font files of the PDF, before it is laid out,
so that golem check reports them too: G08019 for each CFF2 font (golem-font
ADR 0003), then G08110, G08111 and G08112 for each role and face whose
instance is not in its font (Golem ADR 0358). The roles come with their
files that exist; a file that cannot be read or loaded is left to the font
provider (G08002, G08003, G08004).
-}
pdfFontDiagnostics :: Files -> FileId -> [(Text, FontRole)] -> IO [Diagnostic]
pdfFontDiagnostics files fid roles = do
  let paths = nubOrd ([p | (_, fr) <- roles, Just p <- [frJa fr, frLatin fr]] <> [ufFont rule | (_, fr) <- roles, rule <- frUnicodeFonts fr])
  loaded <- Map.fromList . catMaybes <$> mapM one paths
  pure $
    [cff2Diagnostic fid p | p <- paths, Just f <- [Map.lookup p loaded], fontIsCff2 f]
      <> [ d
         | (r, fr) <- roles,
           p <- nubOrd (catMaybes [frJa fr, frLatin fr]),
           Just f <- [Map.lookup p loaded],
           d <- instanceDiagnostics fid r p (fontInstanceErrors f (roleInstance fr))
         ]
  where
    one path = do
      r <- filesResolve files path
      case r of
        Left _ -> pure Nothing
        Right rel -> do
          loaded <- filesRead files rel >>= loadFont
          pure (either (const Nothing) (Just . (path,)) loaded)

-- | The instance a role names (Golem ADR 0358).
roleInstance :: FontRole -> FontInstance
roleInstance fr = FontInstance (frInstance fr) (frAxes fr)

{- | G08110, G08111 and G08112 for a face of a role, at the top of @fid@ as
the other font diagnostics (Golem ADR 0358).
-}
instanceDiagnostics :: FileId -> Text -> FilePath -> [InstanceError] -> [Diagnostic]
instanceDiagnostics fid role path = map $ \case
  UnknownInstance n -> at "G08110" ("可変フォントに名前付きインスタンスがありません: " <> key <> " の instance = \"" <> n <> "\"（" <> T.pack path <> "）")
  UnknownAxis t -> at "G08111" ("フォントにない軸です: " <> key <> " の axes の " <> t <> "（" <> T.pack path <> "）")
  AxisOutOfRange t v (lo, hi) -> at "G08112" ("軸の値がフォントの範囲の外にあります: " <> key <> " の axes の " <> t <> " = " <> number v <> "（" <> T.pack path <> " の " <> t <> " は " <> number lo <> " から " <> number hi <> "）")
  where
    at code = diagnostic code Error (mkSpan fid 0 0)
    key = "[fonts." <> role <> "]"
    -- an integer without a point; any other number in the shortest decimal that reads back
    number v
      | v == fromInteger (round v) = T.pack (show (round v :: Integer))
      | otherwise = T.pack (showFFloat Nothing v "")

-- | The form of a face for golem preflight (golem-cli ADR 0006, golem-font ADR 0003).
faceForm :: Font -> Text
faceForm f
  | fontIsCff2 f = "cff2"
  | fontIsCff f = "cff"
  | otherwise = "truetype"

data ClusterFace = ClusterFace
  { clusterSource :: !Text,
    clusterFace :: !Int,
    clusterFallback :: !Int,
    clusterEmoji :: !Bool
  }

{- | Fonts by face number; each role maps to its Japanese and Latin faces
and its OpenType features. A role that is not loaded is the body role.
The measures are kept by the shaping too: its features change them
(docs/adr/0020).
-}
provide :: FileId -> [(Font, FilePath)] -> Text -> Map.Map Text (Maybe Int, Maybe Int, [Text], Bool) -> Map.Map Text [([UnicodeFontMatch], Int)] -> LoadedFonts
provide fid faces body roles ruleFaces =
  LoadedFonts
    { lfAdvance = advance,
      -- the advances of the shaping of the word, from the same memo (docs/adr/0253)
      lfWordAdvance = \s t -> sum (map shAdvance (shaped s t)),
      -- the pair shaped together less the two shaped apart (docs/adr/0020)
      lfPairKern = \s a b -> pairKern (s, T.pack [a, b]),
      lfShape = shaped,
      lfUnicodeFont = if Map.null ruleFaces then Nothing else Just (\role -> isJust . ruleFace role),
      lfCode = glyphCid . fontAt,
      lfEmbed = embed,
      lfEmBoxCentral = \ix -> let f = fontAt ix in toInteger (fontEmBoxCentral f) % toInteger (fontUnitsPerEm f),
      lfCapHeight = \ix -> let f = fontAt ix; (_, _, cap) = fontExtents f in toInteger cap % toInteger (fontUnitsPerEm f),
      -- the path in style.toml and the form of a face (golem-cli ADR 0006)
      lfFaceFile = \ix -> let (f, p) = faceAt ix in (p, faceForm f),
      -- the ink box of a glyph from FreeType, in em (golem-driver ADR 0019)
      lfInkBox = \ix g ->
        let f = fontAt ix
            em v = toInteger v % toInteger (fontUnitsPerEm f)
         in (\m -> let (x0, y0, x1, y1) = gmBBox m in (em x0, em y0, em x1, em y1)) <$> glyphMetrics f g,
      lfRoleFeatures = \role -> let (_, _, fs, _) = roleOf role in fs,
      lfPunctuationProportional = \role -> let (_, _, _, allowed) = roleOf role in allowed,
      -- the feature list of GSUB and GPOS, of any script and language (docs/adr/0268)
      lfHasFeature = fontHasFeature . fontAt
    }
  where
    {- advances are asked for again and again while composing; they are
    remembered in a lazy trie, without state (docs/adr ADR 0034) -}
    advanceOf = memoWith key unkey (\(s, t) -> sum (map shAdvance (shapeText s t)))
    advance s c = advanceOf (s, T.singleton c)
    pairKern = memoWith key unkey (\(s, t) -> sum (map shAdvance (shapeText s t)) - sum [advance s c | c <- T.unpack t])
    {- the shaping of words and runs is remembered too, so that a text
    shaped in the composition is not shaped again when it is drawn, nor in
    the second round of the page references (docs/adr/0253) -}
    shapedOf = memoWith key unkey (uncurry shapeText)
    shaped = curry shapedOf
    -- the roles by their order in the table, a short key (docs/adr/0253)
    key = shapingTextKey (Map.keys roles)
    unkey = fromShapingTextKey (Map.keys roles)
    faceAt i = faces !! max 0 (min (length faces - 1) i)
    fontAt = fst . faceAt
    roleOf role = case Map.lookup role roles of
      Just (Nothing, Nothing, _, _) -> roleOf body
      Just r -> r
      Nothing -> fromMaybe (Just 0, Nothing, [], False) (Map.lookup body roles)
    -- a character of both scripts is Latin in a Latin span (docs/adr ADR 0187)
    latinIn dual c = charClass c == Western || (dual && isDualCharacter c)
    fontFor dual role c =
      let (ja, la, _, _) = roleOf role
       in fromMaybe 0 (if latinIn dual c then la <|> ja else ja <|> la)
    roleRules role = Map.findWithDefault [] role ruleFaces <> [rule | role /= body, rule <- Map.findWithDefault [] body ruleFaces]
    ruleFace role =
      let active = roleRules role
       in \cluster -> snd <$> find (any (\matcher -> matchesUnicodeFont matcher cluster) . fst) active
    -- a combining character stays with the character before it, variation selectors among them (golem-pdf ADR 0006, golem-driver ADR 0036)
    runs dual role t = [(fontFor dual role (T.head r), r) | r <- T.groupBy (\a b -> isExtending b || fontFor dual role a == fontFor dual role b) t, not (T.null r)]
    {- shaping a text in a role, with the features added after the role's
    (docs/adr/0020). In vertical text a cluster of a Japanese run whose
    glyphs vert leaves as they are, and whose first character is R or Tr in
    UAX #50, is turned: its horizontal glyphs and advances (golem-driver ADR
    0015). The clusters are numbered by character in the whole text. -}
    shapeText (Shaping role vertical extra dual) t =
      let (_, la, roleFeatures, _) = roleOf role
          -- the last value of each tag, in the normal form (docs/adr/0268)
          features = normalTexts (roleFeatures <> extra)
          shapeIn f r dir = shapeUnits f ((shapeRequest r) {srDirection = dir, srFeatures = features})
          em f u = toInteger u % toInteger (fontUnitsPerEm f)
          {- the offsets as HarfBuzz gives them in horizontal shaping; vertical
          shaping subtracts the vertical origin, added back here (golem-driver
          ADR 0020) -}
          glyph ix f r starts turned dir (g, c, (xa, ya, xo, yo)) =
            let (ox, oy) = if dir == Vertical then glyphVerticalOrigin f g else (0, 0)
             in Shaped ix g (em f (if dir == Vertical then negate ya else xa)) (clusterText r starts c) turned c (em f (xo + ox), em f (yo + oy)) ClusterWhole
          clusters gs = [(c, [x | x@(_, c', _) <- gs, c' == c]) | c <- nubOrd [c | (_, c, _) <- gs]]
          gids = map (\(g, _, _) -> g)
          run (ix, r) = withParts $ case () of
            _
              | not vertical -> let gs = shapeIn f r Horizontal in map (glyph ix f r (startsOf gs) False Horizontal) gs
              | latinRun -> let gs = shapeIn f r Vertical in map (glyph ix f r (startsOf gs) False Vertical) gs
              | otherwise ->
                  let across = Map.fromList (clusters (shapeIn f r Horizontal))
                      vgs = shapeIn f r Vertical
                      starts = startsOf vgs
                   in concat
                        [ case Map.lookup c across of
                            Just hs
                              | gids hs == gids vs,
                                maybe False (turnsInVertical . fst) (T.uncons (clusterText r starts c)) ->
                                  map (glyph ix f r starts True Horizontal) hs
                            _ -> map (glyph ix f r starts False Vertical) vs
                        | (c, vs) <- clusters vgs
                        ]
            where
              f = fontAt ix
              -- a run for which fontFor chose the Latin face
              latinRun = isJust la && maybe False (latinIn dual . fst) (T.uncons r)
          -- A matched ordinary cluster can share a shaping run with its
          -- neighbours. A missing HarfBuzz cluster moves any assigned
          -- graphemes it covers back to their original faces; reshape
          -- those runs so no old ligature or kerning crosses a new boundary.
          ordinary ps =
            let measured = map normalRun (groupBy ((==) `on` clusterFace) ps)
                repaired = concatMap snd measured
             in if map clusterFace ps == map clusterFace repaired
                  then map fst measured
                  else ordinary repaired
          normalRun [] = ((T.empty, []), [])
          normalRun ps@(p : _) =
            let r = T.concat (map clusterSource ps)
                shapedRun = run (clusterFace p, r)
                locate off q = (off + BS.length (TE.encodeUtf8 (clusterSource q)), (off, q))
                (end, located) = mapAccumL locate 0 ps
                starts = Set.toAscList (Set.fromList (map shCluster shapedRun))
                rightEdges = Map.fromList (zip starts (drop 1 starts <> [end]))
                missing = Map.filterWithKey (\start _ -> Set.member start missingStarts) rightEdges
                missingStarts = Set.fromList [shCluster g | g <- shapedRun, shGlyph g == 0]
                repair (off, q)
                  | clusterFace q /= clusterFallback q,
                    Just (_, right) <- Map.lookupLT (off + BS.length (TE.encodeUtf8 (clusterSource q))) missing,
                    off < right =
                      q {clusterFace = clusterFallback q}
                  | otherwise = q
                repaired = map repair located
             in ((r, shapedRun), repaired)
          -- Shape emoji with their full cluster and the default OpenType
          -- features. Identity-V adds its own origin (0.5, 0.88) em, so
          -- compensate when centring the horizontal glyph in a vertical cell.
          emoji p =
            let r = clusterSource p
                base = clusterFallback p
                draw ix gid horizontalAdvance dx dy =
                  let f = fontAt ix
                      offset
                        | vertical = (dx + 1 / 2 - horizontalAdvance / 2, dy + 38 / 100 - em f (fontEmBoxCentral f))
                        | otherwise = (dx, dy)
                   in Shaped ix gid (if vertical then 1 else horizontalAdvance) r False 0 offset ClusterWhole
                one ix =
                  let f = fontAt ix
                   in case shapeUnits f (shapeRequest r) of
                        [(g, _, (xa, _, xo, yo))]
                          | g /= 0,
                            Just metrics <- glyphMetrics f g,
                            gmHasOutline metrics ->
                              Just (draw ix g (em f xa) (em f xo) (em f yo))
                        _ -> Nothing
                missing = draw base 0 (maybe 1 (em (fontAt base) . gmAdvance) (glyphMetrics (fontAt base) 0)) 0 0
                selected = clusterFace p
             in (r, [fromMaybe missing (one selected <|> (if selected == base then Nothing else one base))])
          selectFace = ruleFace role
          plan r =
            let base = maybe 0 (fontFor dual role . fst) (T.uncons r)
                selected = selectFace r
             in (selected, ClusterFace r (fromMaybe base selected) base (isJust selected && isEmojiCluster r))
          selectedPlans = map plan (graphemeClusters t)
          -- Unmatched text keeps its original face-selection boundaries,
          -- even beside a grapheme that was assigned a different face.
          planned = concatMap carryLegacy (groupBy (on (==) (isJust . fst)) selectedPlans)
          carryLegacy ((Just _, p) : rest) = p : map snd rest
          carryLegacy rs =
            [ClusterFace r ix ix False | (ix, r) <- runs dual role (T.concat (map (clusterSource . snd) rs))]
          fragments
            | null (roleRules role) || not (any (isJust . fst) selectedPlans) =
                [(r, run (ix, r)) | (ix, r) <- runs dual role t]
            | otherwise = concatMap units (groupBy ((==) `on` clusterEmoji) planned)
          units ps@(p : _)
            | clusterEmoji p = map emoji ps
            | otherwise = ordinary ps
          units [] = []
          offsets = scanl (+) 0 (map (T.length . fst) fragments)
          -- Convert the byte offsets within a run to character indices in t.
          inText r start sh = sh {shCluster = start + T.length (TE.decodeUtf8Lenient (BS.take (shCluster sh) (TE.encodeUtf8 r)))}
       in concat [map (inText r start) gs | ((r, gs), start) <- zip fragments offsets]
    {- the text of a glyph for ToUnicode: its whole cluster, from its byte
    offset to the start of the next cluster of the run (golem-driver ADR
    0030), without variation selectors, so that a variant is found by its
    base character (golem-pdf ADR 0006) -}
    clusterText r starts c =
      let bytes = TE.encodeUtf8 r
          end = fromMaybe (BS.length bytes) (Set.lookupGT c starts)
       in T.filter (not . isVariationSelector) (TE.decodeUtf8Lenient (BS.take (end - c) (BS.drop c bytes)))
    -- the byte offsets of the clusters of a run
    startsOf gs = Set.fromList [c | (_, c, _) <- gs]
    {- the part of each glyph in its cluster: the only glyph, or the first or
    a later one of several, in glyph order (golem-driver ADR 0030) -}
    withParts gs = concat [parts grp | grp <- groupOn shCluster gs]
      where
        parts = \case
          [g] -> [g {shPart = ClusterWhole}]
          g : rest -> g {shPart = ClusterLead} : [x {shPart = ClusterRest} | x <- rest]
          [] -> []
        groupOn k = \case
          [] -> []
          x : xs -> let (same, rest) = span ((== k x) . k) xs in (x : same) : groupOn k rest
    {- IO: the subset is made as the PDF is written (docs/adr ADR 0034); a CFF
    font whose used references leave its CFF table is G08107 (Golem ADR
    0357), a glyph whose references cannot all be checked is G08108, a glyph
    used whose metrics FreeType cannot read is G08109 (Golem ADR 0390), a
    glyph whose seac is wrong is G08114 to G08117 (root ADR 0420), and
    a font without a CFF table is G08018 (golem-pdf ADR 0011) -}
    embed ix vertical used = do
      let (f, path) = faceAt ix
          upem = toInteger (fontUnitsPerEm f)
          per1000 v = fromInteger (round (toInteger v * 1000 % upem))
          gids = Map.keys (Map.fromList [(g, ()) | (g, _) <- used])
          cid = glyphCid f
          read' = [(g, glyphMetrics f g) | g <- gids]
          metrics = [(g, m) | (g, Just m) <- read']
          (asc, desc, cap) = fontExtents f
          name = subsetTag gids <> "+" <> (if T.null (fontPostScriptName f) then "GolemFont" else fontPostScriptName f)
          (bx0, by0, bx1, by1) = foldr (\(_, m) (a, b, c, d) -> let (x0, y0, x1, y1) = gmBBox m in (min a x0, min b y0, max c x1, max d y1)) (0, 0, 0, 0) metrics
          -- the used references of the CFF table, before the subset (Golem ADR 0357, Golem ADR 0390)
          checked = if fontIsCff f then checkCffReferences (fontBytes f) (0 : gids) else CffResult CffInTable [] [] []
          at = mkSpan fid 0 0
          glyphText g = T.pack path <> " のグリフ " <> T.pack (show g)
          errors =
            [diagnostic "G08107" Error at ("CFF の内部参照が表の範囲を外れています: " <> T.pack path) | cffCheck checked == CffOutOfTable]
              <> [diagnostic "G08108" Error at ("CFF の参照を確かめきれません: " <> glyphText g) | g <- cffUnverifiable checked]
              <> [diagnostic (seacCode e) Error at (seacMessage e <> glyphText g) | (g, e) <- cffSeac checked]
              <> [diagnostic "G08109" Error at ("フォントのグリフの寸法を読めません: " <> glyphText g) | (g, Nothing) <- read']
      if not (null errors)
        then pure (Left errors)
        else do
          program <- fromMaybe (fontBytes f) <$> subsetFont f gids
          pure $
            (if fontIsCff f then either (Left . pure) Right (cffFontProgram fid path program) else Right (P.TrueTypeProgram program)) <&> \fontProgram ->
              P.Font
                { P.fontName = name,
                  P.fontProgram = fontProgram,
                  P.fontVertical = vertical,
                  P.fontWidths = [(cid g, per1000 (gmAdvance m)) | (g, m) <- metrics],
                  P.fontVerticalAdvances = [(cid g, per1000 (gmVerticalAdvance m)) | vertical, (g, m) <- metrics],
                  P.fontAscent = per1000 asc,
                  P.fontDescent = per1000 desc,
                  P.fontCapHeight = per1000 cap,
                  P.fontStemV = 80,
                  P.fontBBox = (per1000 bx0, per1000 by0, per1000 bx1, per1000 by1),
                  P.fontItalicAngle = 0,
                  P.fontToUnicode = Map.toList (Map.fromListWith (\_ old -> old) [(cid g, t) | (g, t) <- used, g /= 0, not (T.null t)]),
                  P.fontCidSystemInfo = maybe ("Adobe", "Identity", 0) (\c -> (csiRegistry c, csiOrdering c, csiSupplement c)) (fontCidSystemInfo f)
                }

-- | The code of a wrong seac (root ADR 0420).
seacCode :: SeacError -> Text
seacCode = \case
  SeacArguments -> "G08114"
  SeacMissingComponent -> "G08115"
  SeacNested -> "G08116"
  SeacCidKeyed -> "G08117"

-- | The message of a wrong seac before the path and the glyph (root ADR 0420).
seacMessage :: SeacError -> Text
seacMessage = \case
  SeacArguments -> "CFF の seac の引数が誤っています: "
  SeacMissingComponent -> "CFF の seac の部品のグリフがフォントにありません: "
  SeacNested -> "CFF の seac の部品がまた seac を含みます: "
  SeacCidKeyed -> "CID-keyed の CFF で seac を使っています: "

{- | The program of a CFF font: its bare CFF table, embedded in FontFile3 with
the subtype CIDFontType0C (golem-pdf ADR 0011). PDFium takes the codes of a
CID-keyed CFF wrapped in OpenType as glyph IDs and draws no Japanese, so a
font whose CFF table cannot be taken out is G08018, at the top of @fid@, and
is not embedded as OpenType.
-}
cffFontProgram :: FileId -> FilePath -> BS.ByteString -> Either Diagnostic P.FontProgram
cffFontProgram fid path program = case sfntTable "CFF " program of
  Just cff | not (BS.null cff) -> Right (P.CffProgram cff)
  _ -> Left (diagnostic "G08018" Error (mkSpan fid 0 0) ("フォントから CFF の表を取り出せません: " <> T.pack path))

-- | The bytes of one table of an sfnt (OpenType) font.
sfntTable :: BS.ByteString -> BS.ByteString -> Maybe BS.ByteString
sfntTable tag font = go 0
  where
    numTables = u16 4
    u16 o = fromIntegral (BS.index font o) * 256 + fromIntegral (BS.index font (o + 1)) :: Int
    u32 o = u16 o * 65536 + u16 (o + 2)
    go i
      | BS.length font < rec + 16 || i >= numTables = Nothing
      | BS.take 4 (BS.drop rec font) == tag = Just (BS.take (u32 (rec + 12)) (BS.drop (u32 (rec + 8)) font))
      | otherwise = go (i + 1)
      where
        rec = 12 + 16 * i
