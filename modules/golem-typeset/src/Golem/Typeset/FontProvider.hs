{- | The font provider backed by golem-font (sofel, root ADR 0581): the
font roles of style.toml that the PDF uses, their Japanese and Latin
faces, shaping, subsetting and the PDF font descriptions (golem-driver
ADR 0002 and 0003, golem-font ADR 0001 and 0002).
-}
module Golem.Typeset.FontProvider
  ( golemFontProvider,
    cffFontProgram,
    downgradedCffProgram,
    pdfFontDiagnostics,
    scopedCoordinates,
    webGlyphSupported,
    webInlineFontAxes,
    webInlineGlyphs,
    toUnicodeOf,
    actualTextOf,
  )
where

import Control.Applicative ((<|>))
import Control.Monad (foldM)
import Data.ByteString qualified as BS
import Data.Containers.ListUtils (nubOrd, nubOrdOn)
import Data.Either (fromLeft)
import Data.Function (on)
import Data.Functor ((<&>))
import Data.IntSet (IntSet)
import Data.IntSet qualified as IntSet
import Data.IORef (IORef, modifyIORef', newIORef, readIORef, writeIORef)
import Data.List (find, groupBy, mapAccumL, nub)
import Data.Map.Strict qualified as Map
import Data.Maybe (catMaybes, fromMaybe, isJust, isNothing, maybeToList)
import Data.Ratio ((%))
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Golem.Font
import Golem.Font.Cff (CffCheck (..), CffResult (..), SeacError (..), checkCffReferences)
import Golem.Font.CidKeyed (CidKeyedError (..), cidKeyedCff, seacComponents)
import Golem.Font.Vertical (verticalOrigins)
import Golem.Html (HtmlAxisResolver, HtmlGlyphRequest (..), HtmlGlyphResolver, htmlFontFamily)
import Golem.Layout.Japanese (CharClass (..), charClass, isExtending, isVariationSelector)
import Golem.Layout.Look (AxisSetting (..), InlineGlyph (..))
import Golem.Layout.NestedKagi (shortKagiCid)
import Golem.Layout.Orientation (turnsInVertical)
import Golem.Pdf qualified as P
import Golem.Project.Feature (normalFeatureTexts)
import Golem.Project.Files (Files (..))
import Golem.Project.Paths (PathError (..), pathErrorMessage)
import Golem.Project.Style.Local (LocalStyles)
import Golem.Project.Style.Types (Composition (..), FontEmbeddingSelection (..), FontRole (..), Style (..), UnicodeFontRule (..), fontSideInstance)
import Golem.Syntax
import Golem.Resident qualified as R
import Golem.Typeset (FontProvider (..), LoadedFonts (..), Shaped (..), Shaping (..), bodyFontDiagnostics, bodyRole, normalTexts, usedRoles)
import Golem.Typeset.ColourGlyph (colourDrawable)
import Golem.Typeset.Fonts (ColourFace (..), InlineFontCheck, bookFontControls)
import Golem.Typeset.Memo (fromShapingTextKey, memoCharacters, memoWith, shapingTextKey)
import Golem.Typeset.TextLayer (ClusterPart (..), actualTextOf, toUnicodeOf)
import Golem.Unicode.CharClass (ipaWords, isDualCharacter, isLatinClass)
import Golem.Unicode.FontMatch (UnicodeFontMatch, isEmojiCluster, matchesUnicodeFont)
import Golem.Unicode.Grapheme (graphemeClusters, isTieBar, joinTieBars)
import Golem.Unicode.Kana (dakutenBase)
import Golem.Unicode.Undecided (withQuestionMark, withQuestionMarks)
import Numeric (showFFloat)
import Text.Printf (printf)

{- | Every file that cannot be loaded is reported, once per path (G08002,
G08003, G08004); G08005 is checked only when all are loaded. The
diagnostics are at the top of @fid@ (golem-driver ADR 0016).
-}
golemFontProvider :: FontProvider
golemFontProvider =
  BookFontProvider
    (\files fid style locals -> fmap (fmap fst) (loadWithControls files fid style locals [] []))
    ( \files fid style locals book ->
        let (scopes, directRoles, glyphs) = bookFontControls book
            -- the nested kagi brackets of "short" are checked too (root ADR 0632)
            nested = compNestedKagiShort (stComposition style)
            keep (fonts, validate) = (fonts, if glyphs || nested || not (null scopes) then Just validate else Nothing)
         in fmap (fmap keep) (loadWithControls files fid style locals (nubOrd scopes) directRoles)
    )

{- | The fonts loaded by the build before, in a resident process (proof of
concept): what decided them, the bytes of their files, and the fonts, whose
shapings and subsets are kept with them.
-}
fontMemory :: IORef (Maybe (FontKey, (LoadedFonts, InlineFontCheck)))
fontMemory = R.newMemory Nothing
{-# NOINLINE fontMemory #-}

type FontKey = (FileId, Text, Map.Map Text FontRole, [Text], ([[AxisSetting]], [Text]), [(FilePath, Maybe BS.ByteString)])

loadWithControls :: Files -> FileId -> Style -> [LocalStyles] -> [[AxisSetting]] -> [Text] -> IO (Either [Diagnostic] (LoadedFonts, InlineFontCheck))
loadWithControls files fid style locals scopes directRoles = do
  resident <- R.keeps R.PartLayout
  if not resident || not (null (bodyFontDiagnostics fid style))
    then loadAnew files fid style locals scopes directRoles
    else do
      let scoped = maybe [] (Map.elems . fesScopeRoles) (stFontEmbeddingSelection style)
          names = nubOrd (usedRoles style locals <> directRoles <> scoped)
          paths = nubOrd ([p | n <- names, Just fr <- [Map.lookup n (stFonts style)], Just p <- [frJa fr, frLatin fr, frIpa fr]] <> [ufFont rule | n <- names, Just fr <- [Map.lookup n (stFonts style)], rule <- frUnicodeFonts fr])
      bytes <- mapM (\p -> (p,) <$> (filesResolve files p >>= either (const (pure Nothing)) (fmap Just . filesRead files))) paths
      let key = (fid, bodyRole style, stFonts style, names, (scopes, directRoles), bytes)
      before <- readIORef fontMemory
      case before of
        Just (key', made) | key == key' -> pure (Right made)
        _ -> do
          loaded <- loadAnew files fid style locals scopes directRoles
          case loaded of
            Left ds -> pure (Left ds)
            Right (fonts, check) -> do
              subsets <- newIORef Map.empty
              let embed face vertical glyphs = do
                    known <- readIORef subsets
                    case Map.lookup (face, vertical) known of
                      Just (glyphs', subset) | glyphs == glyphs' -> pure subset
                      _ -> do
                        subset <- lfEmbed fonts face vertical glyphs
                        modifyIORef' subsets (Map.insert (face, vertical) (glyphs, subset))
                        pure subset
                  made = (fonts {lfEmbed = embed}, check)
              writeIORef fontMemory (Just (key, made))
              pure (Right made)

loadAnew :: Files -> FileId -> Style -> [LocalStyles] -> [[AxisSetting]] -> [Text] -> IO (Either [Diagnostic] (LoadedFonts, InlineFontCheck))
loadAnew files fid style locals scopes directRoles =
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
          Right f -> Right (bytes, f, path)
          Left Unreadable -> Left (Left (err "G08003" ("フォントを読み込めません: " <> T.pack path)))
          Left (EmbeddingRestricted t) -> Left (Left (restrictedFontDiagnostic fid path t))
          Left (InstanceErrors es) -> Left (Right es)
   in case bodyFontDiagnostics fid style of
        -- reported by the driver before the fonts are loaded; kept for a provider used alone
        ds@(_ : _) -> pure (Left ds)
        [] -> do
          let scopedRoles = maybe [] (Map.elems . fesScopeRoles) (stFontEmbeddingSelection style)
              roles = [(r, fr) | r <- nubOrd (usedRoles style locals <> directRoles <> scopedRoles), Just fr <- [Map.lookup r (stFonts style)]]
              basicKeys = [key | (_, fr) <- roles, key <- map snd (roleFaceKeys fr) <> maybeToList (roleIpaKey fr)]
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
              side latin fr = case lookup latin (roleFaceKeys fr) of
                Just (path, inst) -> loadedFace inst path
                Nothing -> Nothing
              ipaSide fr = roleIpaKey fr >>= \(path, inst) -> loadedFace inst path
              roleFiles = [(r, fr, side False fr, side True fr, ipaSide fr) | (r, fr) <- roles]
              ruleFiles fr = [(ufMatches rule, f) | rule <- frUnicodeFonts fr, Just f <- [loadedFace defaultInstance (ufFont rule)]]
              -- each file that cannot be loaded once, in the order of the files (G08002, G08003, G08004)
              fileErrors = nub [d | p <- paths, ((p', _), Left (Left d)) <- Map.toList loadedKeys, p' == p]
              -- the instances of each role and face (G08110, G08111, G08112; Golem ADR 0358)
              roleErrors = [d | (r, fr) <- roles, key@(p, _) <- nubOrd (map snd (roleFaceKeys fr) <> maybeToList (roleIpaKey fr)), Just (Left (Right es)) <- [Map.lookup key loadedKeys], d <- instanceDiagnostics fid r p es]
          case fileErrors <> roleErrors of
            ds@(_ : _) -> pure (Left ds)
            [] ->
              let -- faces in order: body Japanese, body Latin, body IPA, then the other roles by name; the same bytes at the same coordinates are one face
                  ordered = concat [catMaybes [ja, la, ipa] | (_, _, ja, la, ipa) <- roleFiles] <> [f | (_, fr) <- roles, (_, f) <- ruleFiles fr]
                  faces = nubOrdOn faceKey ordered
                  faceKey (b, f, _) = (b, fontCoordinates f)
                  faceOf x = length (takeWhile (\y -> faceKey y /= faceKey x) faces)
                  roleFaces = Map.fromList [(r, (faceOf <$> ja, faceOf <$> la, faceOf <$> ipa, normalFeatureTexts (frFeatures fr), frPunctuationProportional fr)) | (r, fr, ja, la, ipa) <- roleFiles]
                  ruleFaces = Map.fromList [(r, [(predicates, faceOf f) | (predicates, f) <- ruleFiles fr]) | (r, fr) <- roles, not (null (frUnicodeFonts fr))]
                  clashes =
                    [ (n, p1, p2)
                    | ((b1, f1, p1), i) <- zip faces [0 :: Int ..],
                      ((b2, f2, p2), j) <- zip faces [0 ..],
                      i < j,
                      b1 /= b2,
                      let n = fontPostScriptName f1,
                      not (T.null n),
                      n == fontPostScriptName f2
                    ]
               in case clashes of
                    ((n, p1, p2) : _) -> pure (Left [err "G08005" ("PostScript 名が同じ異なるフォントがあります: " <> n <> "（" <> T.pack p1 <> "、" <> T.pack p2 <> "）")])
                    [] -> do
                      (allFaces, variants) <- loadVariants fid faces scopes
                      -- the faces with colour glyphs, read once (root ADR 0596, root ADR 0594)
                      coloured <- mapM (\(_, f, _) -> fontHasColour f) allFaces
                      pure (Right (provide fid [(f, p, c) | ((_, f, p), c) <- zip allFaces coloured] body roleFaces ruleFaces variants))

type Face = (BS.ByteString, Font, FilePath)

type Variants = Map.Map (Int, [AxisSetting]) (Either [Diagnostic] Int)

{- | Resolve the scope for each possible base face. Only a face actually
selected for text reports its errors. Equal locations share one face.
-}
loadVariants :: FileId -> [Face] -> [[AxisSetting]] -> IO ([Face], Variants)
loadVariants = loadVariantsWith loadFontAt

loadVariantsWith :: (FontInstance -> BS.ByteString -> IO (Either FontError Font)) -> FileId -> [Face] -> [[AxisSetting]] -> IO ([Face], Variants)
loadVariantsWith loadAt fid faces scopes = do
  ((_, _, additions), variants) <- foldM load ((index, length faces, []), Map.empty) requests
  pure (faces <> reverse additions, variants)
  where
    index = Map.fromList [((bytes, fontCoordinates font), i) | (i, (bytes, font, _)) <- zip [0 ..] faces]
    requests = [(i, face, stack) | (i, face) <- zip [0 ..] faces, stack <- scopes]
    load (state@(known, next, acc), variants) (i, (bytes, font, path), stack) =
      let save st result = pure (st, Map.insert (i, stack) result variants)
       in case scopedCoordinates fid path font stack of
            Left ds -> save state (Left ds)
            Right coords ->
              let key = (bytes, coords)
               in case Map.lookup key known of
                    Just j -> save state (Right j)
                    Nothing -> do
                      loaded <- loadAt (FontInstance Nothing coords) bytes
                      case loaded of
                        Right varied -> save (Map.insert key next known, next + 1, (bytes, varied, path) : acc) (Right next)
                        Left _ -> save state (Left [diagnostic "G08003" Error (mkSpan fid 0 0) ("フォントを読み込めません: " <> T.pack path)])

scopedCoordinates :: FileId -> FilePath -> Font -> [AxisSetting] -> Either [Diagnostic] [(Text, Double)]
scopedCoordinates fid path font = foldM apply (fontCoordinates font)
  where
    bounds = Map.fromList [(axisTag a, (axisMinimum a, axisMaximum a)) | a <- fontAxes font]
    apply outer (AxisSetting name axes) =
      let requested = FontInstance (snd <$> name) [(tag, fromRational v) | (_, tag, v) <- axes]
          source = \case
            UnknownInstance _ -> maybe (mkSpan fid 0 0) fst name
            UnknownAxis tag -> axisSource tag
            AxisOutOfRange tag _ _ -> axisSource tag
          axisSource tag = fromMaybe (mkSpan fid 0 0) (lookup tag [(t, at) | (at, t, _) <- axes])
          outside = [AxisOutOfRange tag (fromRational v) (lo, hi) | (_, tag, v) <- axes, Just (lo, hi) <- [Map.lookup tag bounds], v < toRational lo || v > toRational hi]
          result = fontInstanceCoordinates font requested
          errors = fromLeft [] result
          located e = [(d {diagSpan = source e}) | d <- instanceDiagnostics fid "inline" path [e]]
          failures = concatMap located (nub (errors <> outside))
       in case (failures, result, name) of
            ([], Right coords, Just _) -> Right coords
            ([], Right coords, Nothing) -> Right [(tag, if any (\(_, t, _) -> t == tag) axes then fromMaybe v (lookup tag coords) else v) | (tag, v) <- outer]
            (_, _, _) -> Left failures

{- | Only the web builds with inline axes load these faces. CFF2 fonts can
be used on the web, and diagnoses only attach to faces selected by text.
-}
webInlineFontAxes :: Files -> FileId -> [(Text, FontRole)] -> IO HtmlAxisResolver
webInlineFontAxes files fid roles = do
  faces <- webFaces files fid roles
  pure $ \role latin scope -> do
    (actualRole, actualSide, face) <- selectWebFace faces role latin
    let family = htmlFontFamily actualRole actualSide
    pure (family, face >>= \(_, font, path) -> scopedCoordinates fid path font [AxisSetting name axes | (name, axes) <- scope])

{- | Inspect the embedded face and its resolved instance, including the
inline axis scope. A failed face or scope is unknown for glyph checking.
-}
webInlineGlyphs :: Files -> FileId -> [(Text, FontRole)] -> [[AxisSetting]] -> IO HtmlGlyphResolver
webInlineGlyphs files fid roles scopes = do
  faces <- webFaces files fid roles
  let available = [(key, face) | (key, Right face) <- Map.toList faces]
      faceIndices = Map.fromList (zip (map fst available) [0 ..])
  (loaded, variants) <- loadVariantsWith loadWebFontAt fid (map snd available) (nubOrd scopes)
  let fonts = Map.fromList [(i, font) | (i, (_, font, _)) <- zip [0 ..] loaded]
  pure $ \role latin scope request -> do
    (actualRole, actualSide, _) <- selectWebFace faces role latin
    index <- Map.lookup (actualRole, actualSide) faceIndices
    resolved <-
      if null scope
        then Just index
        else do
          validation <- Map.lookup (index, [AxisSetting name axes | (name, axes) <- scope]) variants
          either (const Nothing) Just validation
    font <- Map.lookup resolved fonts
    pure (webGlyphSupported font request)

selectWebFace :: Map.Map (Text, Bool) a -> Text -> Bool -> Maybe (Text, Bool, a)
selectWebFace faces role latin =
  lookupFace role latin <|> lookupFace role (not latin) <|> lookupFace "body" latin <|> lookupFace "body" (not latin)
  where
    lookupFace name side = (name,side,) <$> Map.lookup (name, side) faces

webFaces :: Files -> FileId -> [(Text, FontRole)] -> IO (Map.Map (Text, Bool) (Either [Diagnostic] Face))
webFaces files fid roles = do
  let entries = [(role, side, p, inst) | (role, fr) <- roles, (side, (p, inst)) <- roleFaceKeys fr]
      paths = nubOrd [p | (_, _, p, _) <- entries]
  contents <- Map.fromList <$> mapM (\p -> (p,) <$> read' p) paths
  Map.fromList <$> mapM (load contents) entries
  where
    read' path =
      filesResolve files path >>= \case
        Right rel -> Right <$> filesRead files rel
        Left e -> pure (Left [diagnostic "G03279" Error (mkSpan fid 0 0) (T.pack (pathErrorMessage e <> ": " <> path))])
    load contents (role, latin, path, instance') = do
      let errorAtStart code = diagnostic code Error (mkSpan fid 0 0)
          unreadable = errorAtStart "G08003" ("フォントを読み込めません: " <> T.pack path)
      face <- case Map.lookup path contents of
        Just (Right bytes) ->
          loadWebFontAt instance' bytes >>= \case
            Right font -> pure (Right (bytes, font, path))
            Left Unreadable -> pure (Left [unreadable])
            Left (InstanceErrors es) -> pure (Left (instanceDiagnostics fid role path es))
            Left (EmbeddingRestricted _) -> pure (Left [errorAtStart "G08004" ("ライセンスが埋め込みを禁じているフォントです: " <> T.pack path)])
        Just (Left ds) -> pure (Left ds)
        Nothing -> pure (Left [unreadable])
      pure ((role, latin), face)

{- | Check the face already selected for the Web output. A registered
feature alone is insufficient: it must substitute a glyph in this run
with the requested value and the other active features.
-}
webGlyphSupported :: Font -> HtmlGlyphRequest -> Bool
webGlyphSupported font = \case
  HtmlVariation base selector -> isJust (variationGlyph font base selector)
  HtmlAlternate lang vertical settings tag input ->
    fontHasFeature font tag && not (null selected) && notElem 0 selected && selected /= without
    where
      selected = shape settings
      without = shape [(key, if key == tag then 0 else value) | (key, value) <- settings]
      shape features =
        [ glyph
        | (glyph, _, _) <-
            shapeUnits
              font
              (shapeRequest input)
                { srLanguage = lang,
                  srDirection = if vertical then Vertical else Horizontal,
                  srFeatures = [key <> "=" <> T.pack (show value) | (key, value) <- features]
                }
        ]

{- | G08019 (root ADR 0745): a CFF2 font failed to downgrade into a valid CFF
subset for PDF embedding. At the top of @fid@, as the other font diagnostics.
-}
cff2Diagnostic :: FileId -> FilePath -> Diagnostic
cff2Diagnostic fid path =
  diagnostic "G08019" Error (mkSpan fid 0 0) ("CFF2 のフォントを CFF へ変換できなかったため PDF に埋め込めません: " <> T.pack path)

{- | The diagnostics of the font files of the PDF, before it is laid out,
so that golem check reports them too: G08004 for every restricted font, then
G08110, G08111 and G08112 for each role and face whose instance is not in
its font (Golem ADR 0358). CFF2 fonts are downgraded to CFF during subsetting
and only fail with G08019 if conversion fails (root ADR 0745). The roles come
with their files that exist; a file that cannot be read or loaded is left to
the font provider (G08002, G08003).
-}
pdfFontDiagnostics :: Files -> FileId -> [(Text, FontRole)] -> IO [Diagnostic]
pdfFontDiagnostics files fid roles = do
  let paths = nubOrd ([p | (_, fr) <- roles, Just p <- [frJa fr, frLatin fr, frIpa fr]] <> [ufFont rule | (_, fr) <- roles, rule <- frUnicodeFonts fr])
  loaded <- Map.fromList . catMaybes <$> mapM one paths
  pure $
    [restrictedFontDiagnostic fid p t | p <- paths, Just (Left (EmbeddingRestricted t)) <- [Map.lookup p loaded]]
      <> [ d
         | (r, fr) <- roles,
           (p, inst) <- nubOrd (map snd (roleFaceKeys fr) <> maybeToList (roleIpaKey fr)),
           Just (Right f) <- [Map.lookup p loaded],
           d <- instanceDiagnostics fid r p (fontInstanceErrors f inst)
         ]
  where
    one path = do
      r <- filesResolve files path
      case r of
        Left _ -> pure Nothing
        Right rel -> do
          loaded <- filesRead files rel >>= loadFont
          pure (Just (path, loaded))

restrictedFontDiagnostic :: FileId -> FilePath -> Int -> Diagnostic
restrictedFontDiagnostic fid path fsType =
  diagnostic
    "G08004"
    Error
    (mkSpan fid 0 0)
    ("ライセンスが埋め込みを禁じているフォントです（fsType " <> T.pack (printf "0x%04X" fsType) <> "）: " <> T.pack path)

-- | The physical file and instance associated with each side of a role.
roleFaceKeys :: FontRole -> [(Bool, (FilePath, FontInstance))]
roleFaceKeys fr =
  [ (latin, (path, uncurry FontInstance (fontSideInstance latin fr)))
  | (latin, Just path) <- [(False, frJa fr), (True, frLatin fr)]
  ]

-- | The file and instance of the ipa face of a role: the instance and axes of the role (root ADR 0601).
roleIpaKey :: FontRole -> Maybe (FilePath, FontInstance)
roleIpaKey fr = (,FontInstance (frInstance fr) (frAxes fr)) <$> frIpa fr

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

{- | Fonts by face number; each role maps to its Japanese, Latin and IPA
faces (root ADR 0601) and its OpenType features. A role that is not loaded is the body role.
The measures are kept by the shaping too: its features change them
(docs/adr/0020).
-}
provide :: FileId -> [(Font, FilePath, Bool)] -> Text -> Map.Map Text (Maybe Int, Maybe Int, Maybe Int, [Text], Bool) -> Map.Map Text [([UnicodeFontMatch], Int)] -> Variants -> (LoadedFonts, InlineFontCheck)
provide fid colouredFaces body roles ruleFaces variants =
  (fonts, validate)
  where
    fonts =
      LoadedFonts
        { lfAdvance = \s -> let ofCharacter = advance s in ofCharacter . withQuestionMark,
          -- the advances of the shaping of the word, from the same memo (docs/adr/0253)
          lfWordAdvance = \s t -> sum (map shAdvance (shaped s (withQuestionMarks t))),
          -- the pair shaped together less the two shaped apart (docs/adr/0020)
          lfPairKern = \s a b -> kern s (withQuestionMark a) (withQuestionMark b),
          lfShape = \s t -> shaped s (withQuestionMarks t),
          lfGlyphOutline = glyphOutline . fontAt,
          lfColour = colourAt,
          lfUnicodeFont = if Map.null ruleFaces then Nothing else Just (\role -> isJust . ruleFace role . withQuestionMarks),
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
          lfRoleFeatures = \role -> let (_, _, _, fs, _) = roleOf role in fs,
          lfPunctuationProportional = \role -> let (_, _, _, _, allowed) = roleOf role in allowed,
          -- the feature list of GSUB and GPOS, of any script and language (docs/adr/0268)
          lfHasFeature = fontHasFeature . fontAt,
          lfFontOf = Just . fontAt
        }
    {- advances are asked for again and again while composing; they are
    remembered in a lazy trie, without state (docs/adr ADR 0034) -}
    advanceIn = memoCharacters (Map.keys roles) (\(s, t) -> sum (map shAdvance (shapeText s t)))
    -- a shaping gives a function of its characters: a caller that keeps it does not look the shaping up again
    advance = \case
      s@Shaping {} -> advanceIn s
      s@ScopedShaping {} -> sum . map shAdvance . shapeText s . T.singleton
    pairKern = memoWith key unkey (\(s, t) -> sum (map shAdvance (shapeText s t)) - sum [advance s c | c <- T.unpack t])
    kern s a b = case s of
      Shaping {} -> pairKern (s, T.pack [a, b])
      ScopedShaping {shInlineGlyph = Nothing} -> sum (map shAdvance (shapeText s (T.pack [a, b]))) - advance s a - advance s b
      ScopedShaping {} -> 0
    {- the shaping of words and runs is remembered too, so that a text
    shaped in the composition is not shaped again when it is drawn, nor in
    the second round of the page references (docs/adr/0253) -}
    shapedOf = memoWith key unkey (uncurry shapeText)
    shaped s t = case s of
      Shaping {} -> shapedOf (s, t)
      ScopedShaping {} -> shapeText s t
    -- the roles by their order in the table, a short key (docs/adr/0253)
    key = shapingTextKey (Map.keys roles)
    unkey = fromShapingTextKey (Map.keys roles)
    faces = [(f, p) | (f, p, _) <- colouredFaces]
    faceAt i = faces !! max 0 (min (length faces - 1) i)
    -- the colour glyphs of a face that has them, at its coordinates (root ADR 0596, root ADR 0594)
    colourAt i = case drop (max 0 i) colouredFaces of
      (f, _, True) : _ ->
        Just (ColourFace (fontUnitsPerEm f) (glyphPaint f) (glyphBitmap f) (glyphLayerOutline f) (maybe 1 (\m -> toInteger (gmAdvance m) % toInteger (fontUnitsPerEm f)) . glyphMetrics f))
      _ -> Nothing
    {- the advance of an emoji glyph of horizontal shaping, at most one em
    when the PDF draws it in colour (root ADR 0644): line breaking takes the
    advance the drawing is fitted into. Only the emoji boxes of unicode-fonts
    and the clusters of unicode-fonts with U+FE0E take it, not the colour
    glyphs of other runs. -}
    colourAdvance ix g emAdvance
      | emAdvance > 1, Just face <- colourAt ix, colourDrawable face g = 1
      | otherwise = emAdvance
    fontAt = fst . faceAt
    roleOf role = case Map.lookup role roles of
      Just (Nothing, Nothing, _, _, _) -> roleOf body
      Just r -> r
      Nothing -> fromMaybe (Just 0, Nothing, Nothing, [], False) (Map.lookup body roles)
    -- a character of both scripts is Latin in a Latin span (docs/adr ADR 0187)
    classIn dual c = if dual && isDualCharacter c then Western else charClass c
    latinIn dual = isLatinClass . classIn dual
    fontFor dual role c =
      let (ja, la, _, _, _) = roleOf role
       in fromMaybe 0 (if latinIn dual c then la <|> ja else ja <|> la)
    -- the face of the IPA words of a role: ipa, then latin, then ja (root ADR 0601)
    ipaFaceFor role =
      let (ja, la, ipa, _, _) = roleOf role
       in fromMaybe 0 (ipa <|> la <|> ja)
    roleRules role = Map.findWithDefault [] role ruleFaces <> [rule | role /= body, rule <- Map.findWithDefault [] body ruleFaces]
    ruleFace role =
      let active = roleRules role
       in \cluster -> snd <$> find (any (`matchesUnicodeFont` cluster) . fst) active
    -- a combining character stays with the character before it, variation selectors among them (golem-pdf ADR 0006, golem-driver ADR 0036)
    -- an IPA word is one run in the face of IPA (root ADR 0601)
    runs dual role t = concat [if ipa then [(ipaFaceFor role, w) | not (T.null w)] else legacyRuns dual role w | (ipa, w) <- ipaWords (classIn dual) t]
    legacyRuns dual role t = [(fontFor dual role (T.head r), r) | r <- T.groupBy (\a b -> isExtending b || fontFor dual role a == fontFor dual role b) t, not (T.null r)]
    {- shaping a text in a role, with the features added after the role's
    (docs/adr/0020). In vertical text a cluster of a Japanese run whose
    glyphs vert leaves as they are, and whose first character is R or Tr in
    UAX #50, is turned: its horizontal glyphs and advances (golem-driver ADR
    0015). The clusters are numbered by character in the whole text. -}
    shapeText s@ScopedShaping {shInlineGlyph = Just request@CidRequest {}} t =
      either (const []) (\(ix, gid) -> directGlyph s ix gid t) (resolveCid s request t)
    {- a nested kagi bracket (root ADR 0632): its short glyph drawn like
    [cid], or else the bracket shaped as it is -}
    shapeText s@ScopedShaping {shInlineGlyph = Just ShortKagiRequest {}} t =
      maybe (shapeText s {shInlineGlyph = Nothing} t) (\(ix, gid) -> directGlyph s ix gid t) (resolveShortKagi s t)
    shapeText s t =
      let role = shRole s
          vertical = shVertical s
          extra = shExtra s
          dual = shLatinDual s
          (ja, la, ipaFace, roleFeatures, _) = roleOf role
          -- the last value of each tag, in the normal form (docs/adr/0268)
          features = normalTexts (roleFeatures <> extra)
          shapeIn f r dir = shapeUnits f ((shapeRequest r) {srDirection = dir, srFeatures = features})
          em f u = toInteger u % toInteger (fontUnitsPerEm f)
          {- the offsets as HarfBuzz gives them in horizontal shaping; vertical
          shaping subtracts the vertical origin, added back here (golem-driver
          ADR 0020) -}
          glyph ix f r starts turned dir (g, c, (xa, ya, xo, yo)) =
            let (ox, oy) = if dir == Vertical then glyphVerticalOrigin f g else (0, 0)
             in Shaped ix g (em f (if dir == Vertical then negate ya else xa)) (clusterText r starts c) turned c (em f (xo + ox), em f (yo + oy)) ClusterWhole 1
          clusters gs = [(c, [x | x@(_, c', _) <- gs, c' == c]) | c <- nubOrd [c | (_, c, _) <- gs]]
          gids = map (\(g, _, _) -> g)
          run (base, r) = withParts $ voiced ix f $ case () of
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
              ix = variedIndex s base
              f = fontAt ix
              -- a run for which fontFor chose the Latin face, or the IPA face (root ADR 0601)
              latinRun = maybe False (latinIn dual . fst) (T.uncons r) && (isJust la || (isJust ipaFace && Just base == ipaFace))
          {- a kana and U+3099 that the font neither composes into one glyph
          nor positions with GPOS mark: the voiced sound mark U+309B of the same
          font drawn instead, before the kana, its ink fitted into the square of
          1/4 em at the top right of the em box of the upright kana, and the kana
          at 3/4 from the bottom left of its em box when its ink reaches into
          the square. The cluster is as wide as the kana; without U+309B, it is
          as shaped (root ADR 0673). -}
          voiced ix f gs = concat [fromMaybe grp (dakutenOverlay ix f grp) | grp <- groupBy ((==) `on` shCluster) gs]
          dakutenOverlay ix f grp = case grp of
            lead : _
              | Just b <- dakutenBase (shText lead),
                not (shTurned lead),
                not composed,
                not (all ((/= 0) . shGlyph) grp && fontHasFeature f "mark"),
                [(gb, _, (xa, ya, xo, yo))] <- shapeIn f (T.singleton b) (if vertical then Vertical else Horizontal),
                [(gm, _, _)] <- shapeIn f "\x309B" Horizontal,
                gb /= 0 && gm /= 0,
                Just baseMetrics <- glyphMetrics f gb,
                Just markMetrics <- glyphMetrics f gm,
                (mx0, my0, mx1, my1) <- emBox f (gmBBox markMetrics),
                mx1 > mx0 && my1 > my0 ->
                  let (ox, oy) = if vertical then glyphVerticalOrigin f gb else (0, 0)
                      (bx, by) = (em f (xo + ox), em f (yo + oy))
                      wide = em f (gmAdvance baseMetrics)
                      centre = em f (fontEmBoxCentral f)
                      (bx0, by0, bx1, by1) = emBox f (gmBBox baseMetrics)
                      overlaps = bx1 > bx0 && bx1 > wide - 1 / 4 && by1 > centre + 1 / 4 && bx0 < wide && by0 < centre + 1 / 2
                      baseScale = if overlaps then 3 / 4 else 1
                      markScale = (1 / 4) / max (mx1 - mx0) (my1 - my0)
                      -- Identity-V scales the glyph about its origin (1/2, 0.88) em (golem-pdf W2)
                      origin s' = if vertical then ((1 - s') / 2, (1 - s') * 88 / 100) else (0, 0)
                      placed s' (dx, dy) = let (fx, fy) = origin s' in (bx + dx - fx, by + dy - fy)
                      markAt = (wide - 1 / 8 - markScale * (mx0 + mx1) / 2, centre + 3 / 8 - markScale * (my0 + my1) / 2)
                      baseAt = (0, (1 - baseScale) * (centre - 1 / 2))
                      glyphOf g a o = Shaped ix g a (shText lead) False (shCluster lead) o ClusterWhole
                   in Just
                        [ glyphOf gm 0 (placed markScale markAt) markScale,
                          glyphOf gb (em f (if vertical then negate ya else xa)) (placed baseScale baseAt) baseScale
                        ]
              where
                composed = case grp of
                  [g] -> shGlyph g /= 0
                  _ -> False
            _ -> Nothing
          emBox f (x0, y0, x1, y1) = (em f x0, em f y0, em f x1, em f y1)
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
                base = variedIndex s (clusterFallback p)
                draw ix gid horizontalAdvance dx dy =
                  let f = fontAt ix
                      offset
                        | vertical = (dx + 1 / 2 - horizontalAdvance / 2, dy + 38 / 100 - em f (fontEmBoxCentral f))
                        | otherwise = (dx, dy)
                   in Shaped ix gid (if vertical then 1 else horizontalAdvance) r False 0 offset ClusterWhole 1
                one ix =
                  let f = fontAt ix
                   in case shapeUnits f (shapeRequest r) of
                        [(g, _, (xa, _, xo, yo))]
                          | g /= 0,
                            Just metrics <- glyphMetrics f g,
                            -- an outline, or colour the PDF draws (root ADR 0596, root ADR 0594)
                            gmHasOutline metrics || maybe False (`colourDrawable` g) (colourAt ix) ->
                              Just (draw ix g (if vertical then em f xa else colourAdvance ix g (em f xa)) (em f xo) (em f yo))
                        _ -> Nothing
                missing = draw base 0 (maybe 1 (em (fontAt base) . gmAdvance) (glyphMetrics (fontAt base) 0)) 0 0
                selected = variedIndex s (clusterFace p)
             in (r, [fromMaybe missing (one selected <|> (if selected == base then Nothing else one base))])
          selectFace = ruleFace role
          baseFor r = baseFrom (maybe 0 (fontFor dual role . fst) (T.uncons r)) r
          baseFrom base r
            | not vertical,
              T.any isTieBar r =
                fromMaybe base (find covers (base : catMaybes [la, ja]))
            | otherwise = base
            where
              covers ix = case shapeIn (fontAt (variedIndex s ix)) r Horizontal of
                [] -> False
                gs -> all (\(g, _, _) -> g /= 0) gs
          unitsFor r
            | vertical = graphemeClusters r
            | otherwise = joinTieBars (graphemeClusters r)
          roleRuns r
            | not vertical,
              T.any isTieBar r =
                [ (ix, T.concat (map snd same))
                | (ipa, w) <- ipaWords (classIn dual) r,
                  same@((ix, _) : _) <- groupBy (on (==) fst) [(if ipa then baseFrom (ipaFaceFor role) u else baseFor u, u) | u <- unitsFor w]
                ]
            | otherwise = runs dual role r
          plan r =
            let base = baseFor r
                selected = selectFace r
             in (selected, ClusterFace r (fromMaybe base selected) base (isJust selected && isEmojiCluster r))
          selectedPlans = map plan (unitsFor t)
          -- Unmatched text keeps its original face-selection boundaries,
          -- even beside a grapheme that was assigned a different face.
          planned = concatMap carryLegacy (groupBy (on (==) (isJust . fst)) selectedPlans)
          carryLegacy ((Just _, p) : rest) = p : map snd rest
          carryLegacy rs =
            [ClusterFace r ix ix False | (ix, r) <- roleRuns (T.concat (map (clusterSource . snd) rs))]
          fragments
            | null (roleRules role) || not (any (isJust . fst) selectedPlans) =
                [(r, run (ix, r)) | (ix, r) <- roleRuns t]
            | otherwise = concatMap units (groupBy ((==) `on` clusterEmoji) planned)
          units ps@(p : _)
            | clusterEmoji p = map emoji ps
            | otherwise = map textPresentationEm (ordinary ps)
          units [] = []
          {- a cluster of unicode-fonts with U+FE0E that the PDF draws in colour
          all the same (G08139, root ADR 0638) is an emoji colour glyph too:
          its advance in horizontal text is at most one em, and so is the
          advance of its glyph turned in vertical text, the horizontal box
          turned (root ADR 0644) -}
          textPresentationEm (r, gs)
            | not (T.any (== '\xFE0E') r) = (r, gs)
            | otherwise = (r, map cap gs)
            where
              spans = snd (mapAccumL (\o u -> let n = BS.length (TE.encodeUtf8 u) in (o + n, (o, o + n, u))) 0 (unitsFor r))
              cap g
                | vertical && not (shTurned g) = g
                | otherwise = capped g
              capped g = case [u | (lo, hi, u) <- spans, lo <= shCluster g, shCluster g < hi] of
                u : _ | T.any (== '\xFE0E') u, isJust (selectFace u) -> g {shAdvance = colourAdvance (shFace g) (shGlyph g) (shAdvance g)}
                _ -> g
          offsets = scanl (+) 0 (map (T.length . fst) fragments)
          -- Convert the byte offsets within a run to character indices in t.
          inText r start gs =
            let bytes = TE.encodeUtf8 r
                tied =
                  Map.fromList
                    [ (n, (from, source))
                    | not vertical,
                      T.any isTieBar r,
                      (from, source) <- snd (mapAccumL (\a u -> (a + T.length u, (a, u))) 0 (unitsFor r)),
                      T.any isTieBar source,
                      n <- [from .. from + T.length source - 1]
                    ]
                convert sh =
                  let before = T.length (TE.decodeUtf8Lenient (BS.take (shCluster sh) bytes))
                   in case Map.lookup before tied of
                        Just (from, source) -> sh {shCluster = start + from, shText = source}
                        Nothing -> sh {shCluster = start + before}
             in withParts (map convert gs)
       in concat [inText r start gs | ((r, gs), start) <- zip fragments offsets]
    -- one glyph by its CID, not shaped, in the advance of the direction ([cid], root ADR 0582)
    directGlyph s ix gid t =
      let f = fontAt ix
          metric = if shVertical s then gmVerticalAdvance else gmAdvance
       in [Shaped ix gid (toInteger (metric m) % toInteger (fontUnitsPerEm f)) t False 0 (0, 0) ClusterWhole 1 | Just m <- [glyphMetrics f gid]]
    {- the short glyph of a kagi bracket in the face that sets it (root ADR
    0632): a CID-keyed face of Adobe-Japan1, Supplement 4 or later, with
    the glyph of the CID of the direction -}
    resolveShortKagi s t = do
      (c, _) <- T.uncons t
      cid <- shortKagiCid (shVertical s) c
      let ix = variedIndex s (fontFor (shLatinDual s) (shRole s) c)
          f = fontAt ix
      ros <- fontCidSystemInfo f
      if csiRegistry ros == "Adobe" && csiOrdering ros == "Japan1" && csiSupplement ros >= 4
        then (ix,) <$> glyphForCid f cid
        else Nothing
    variedIndex ScopedShaping {shAxes = scope} base =
      case Map.lookup (base, scope) variants of
        Just (Right ix) -> ix
        _ -> base
    variedIndex Shaping {} base = base
    axesErrors ScopedShaping {shAxes = scope} bases =
      nub [d | ix <- bases, Just (Left ds) <- [Map.lookup (ix, scope) variants], d <- ds]
    axesErrors Shaping {} _ = []
    resolveCid s request t =
      case request of
        CidRequest (cidAt, cid) (roleAt, role) (collectionAt, collection)
          | Map.notMember role roles -> Left [diagnostic "G08120" Error roleAt ("指定したフォントの役割がありません: " <> role)]
          | otherwise ->
              let base = maybe 0 (fontFor (shLatinDual s) (shRole s) . fst) (T.uncons t)
                  ix = variedIndex s base
                  f = fontAt ix
                  system = (\ros -> csiRegistry ros <> "-" <> csiOrdering ros) <$> fontCidSystemInfo f
                  axisDs = axesErrors s [base]
               in if not (null axisDs)
                    then Left axisDs
                    else
                      if system /= Just collection
                        then Left [diagnostic "G08120" Error collectionAt ("指定したフォントの CID 集合が一致しません: " <> collection)]
                        else case glyphForCid f cid of
                          Just gid -> Right (ix, gid)
                          Nothing -> Left [diagnostic "G08121" Error cidAt ("指定した CID がフォントにありません: " <> T.pack (show cid))]
        VariationRequest {} -> Left []
        ShortKagiRequest {} -> Left []
    validate s@ScopedShaping {shInlineGlyph = Just request@CidRequest {}} t =
      fromLeft [] (resolveCid s request t)
    validate s@ScopedShaping {shInlineGlyph = request} t =
      let gs = shaped s t
          actual = nubOrd (map shFace gs)
          ds = axesErrors s actual
       in case request of
            -- G08138: a nested kagi bracket set as it is, its face without the short glyph (root ADR 0632)
            Just (ShortKagiRequest at)
              | isNothing (resolveShortKagi s t) ->
                  ds <> [diagnostic "G08138" Warning at ("フォントに小かぎの字形がありません: " <> T.take 1 t)]
            Just (VariationRequest at c selector)
              | null ds && not (any (\i -> isJust (variationGlyph (fontAt i) c selector)) actual) ->
                  [diagnostic "G08119" Error at ("フォントに指定した異体字シーケンスがありません: " <> T.pack [c, selector])]
            _ -> ds
    validate Shaping {} _ = []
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
          -- a value in font units in 1/1000 of the em, exactly (golem-pdf ADR 0019)
          exact v = toRational v * 1000 / fromInteger upem
          gids = Map.keys (Map.fromList [(g, ()) | (g, _) <- used])
          cid = glyphCid f
          read' = [(g, glyphMetrics f g) | g <- gids]
          metrics = [(g, m) | (g, Just m) <- read']
          (asc, desc, cap) = fontExtents f
          psName = if T.null (fontPostScriptName f) then "GolemFont" else fontPostScriptName f
          sameName (earlier, _) = fontPostScriptName earlier == fontPostScriptName f
          instanceSuffix = if any sameName (take ix faces) then "-" <> T.pack (show ix) else ""
          name = subsetTag gids <> "+" <> psName <> instanceSuffix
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
          -- W2 and DW2 from vmtx, VORG and the outlines (golem-pdf ADR 0019); a font without vmtx keeps the values it had
          origins = verticalOrigins (fontBytes f)
          verticalOf g m = case origins of
            Just originOf ->
              let top = fromMaybe (let (_, _, _, y1) = gmBBox m in toRational y1) (originOf g)
               in (negate (exact (gmVerticalAdvance m)), exact (gmAdvance m) / 2, exact' top)
            Nothing -> (negate (fromInteger (per1000 (gmVerticalAdvance m))), 500, 880)
          exact' v = v * 1000 / fromInteger upem
          defaultVertical = case (origins, glyphMetrics f 0) of
            (Just _, Just m0) -> let (w1, _, vy) = verticalOf 0 m0 in (vy, w1)
            _ -> (880, -1000)
      if not (null errors)
        then pure (Left errors)
        else do
          -- the components of the seacs stay in the subset, for the CFF made CID-keyed (golem-pdf ADR 0019)
          let components = maybe [] (`seacComponents` gids) (if fontIsCff f then sfntTable "CFF " (fontBytes f) else Nothing)
          subset <- subsetFont f (gids <> components)
          let fontProgramResult
                | fontIsCff2 f = case subset of
                    Nothing -> Left [cff2Diagnostic fid path]
                    Just program -> downgradedCffProgram fid path (IntSet.fromList (0 : gids)) program
                | fontIsCff f = cffFontProgram fid path (IntSet.fromList (0 : gids)) (fromMaybe (fontBytes f) subset)
                | otherwise = Right (P.TrueTypeProgram (fromMaybe (fontBytes f) subset))
          pure $
            fontProgramResult <&> \fontProgram ->
              ( P.Font
                  { P.fontName = name,
                    P.fontProgram = fontProgram,
                    P.fontVertical = vertical,
                    P.fontWidths = [(cid g, exact (gmAdvance m)) | (g, m) <- metrics],
                    P.fontVerticalMetrics = [(cid g, verticalOf g m) | vertical, (g, m) <- metrics],
                    P.fontDefaultVertical = defaultVertical,
                    P.fontAscent = per1000 asc,
                    P.fontDescent = per1000 desc,
                    P.fontCapHeight = per1000 cap,
                    P.fontStemV = 80,
                    P.fontBBox = (per1000 bx0, per1000 by0, per1000 bx1, per1000 by1),
                    P.fontItalicAngle = 0,
                    P.fontToUnicode = Map.toList (Map.fromListWith (\new old -> if old == " " then new else old) [(cid g, t) | (g, t) <- used, g /= 0, not (T.null t)]),
                    P.fontCidSystemInfo = maybe ("Adobe", "Identity", 0) (\c -> (csiRegistry c, csiOrdering c, csiSupplement c)) (fontCidSystemInfo f)
                  },
                isNothing subset
              )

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
is not embedded as OpenType. A name-keyed table is made CID-keyed first
(golem-pdf ADR 0019): of the glyphs used, given with .notdef, a seac whose
component the font has not is G08115 at the top of @fid@, as the check
before the subset gives it, and a seac whose outline cannot be read exactly
is G08108; a glyph not used whose seac is so is written empty (golem-pdf
ADR 0020).
-}
cffFontProgram :: FileId -> FilePath -> IntSet -> BS.ByteString -> Either [Diagnostic] P.FontProgram
cffFontProgram fid path usedGlyphs program = case sfntTable "CFF " program of
  Just cff | not (BS.null cff) -> case cidKeyedCff usedGlyphs cff of
    Right converted -> Right (P.CffProgram converted)
    Left es -> Left (map problem es)
  _ -> Left [diagnostic "G08018" Error at ("フォントから CFF の表を取り出せません: " <> T.pack path)]
  where
    at = mkSpan fid 0 0
    glyphText g = T.pack path <> " のグリフ " <> T.pack (show g)
    problem = \case
      CidKeyedMissingComponent g -> diagnostic (seacCode SeacMissingComponent) Error at (seacMessage SeacMissingComponent <> glyphText g)
      CidKeyedUnreadable g -> diagnostic "G08108" Error at ("CFF の seac を CID キーの CFF に直せません: " <> glyphText g)
      CidKeyedMalformed -> diagnostic "G08108" Error at ("CFF の表を CID キーの CFF に直せません: " <> T.pack path)

{- | Validate and convert a subsetted CFF2 font (root ADR 0745): it must
contain a non-empty @CFF @ table, no @CFF2@ table, and no variation tables
(@fvar@, @gvar@, @HVAR@, @MVAR@, @avar@). Any failure reports @G08019@ and
never falls back to TrueType.
-}
downgradedCffProgram :: FileId -> FilePath -> IntSet -> BS.ByteString -> Either [Diagnostic] P.FontProgram
downgradedCffProgram fid path usedGlyphs program
  | hasTable "CFF "
      && not (hasTable "CFF2")
      && not (any hasTable ["fvar", "gvar", "HVAR", "MVAR", "avar"]) =
      cffFontProgram fid path usedGlyphs program
  | otherwise = Left [cff2Diagnostic fid path]
  where
    hasTable tag = maybe False (not . BS.null) (sfntTable tag program)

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
