-- | Parsing style.toml and the checks of what it says, without the filesystem (golem-project ADR 0008, root ADR 0497).
module Golem.Project.Style.Checks
  ( styleNotices,
    captionZeroIndentMessage,
    checkPosition,
    parseStyle,
    styleWithoutPlateOrder,
    styleChecks,
    fitCharacters,
    paragraphDimensionChecks,
    paraKey,
    exceptionTagErrors,
    exceptionWordErrors,
    regexStyleErrors,
    styleSpanAt,
    styleKeySpanAt,
    pathStyleWarnings,
    displayMathStyleWarnings,
    masterFrameProblems,
    manifestBodyFrameDiagnostics,
    pageDieDiagnostics,
  )
where

import Control.Applicative ((<|>))
import Control.Monad (join)
import Data.Char (isLetter)
import Data.Either (fromRight)
import Data.Foldable (toList)
import Data.List (intercalate, nub, nubBy, sortOn)
import Data.Map.Strict qualified as Map
import Data.Maybe (fromMaybe, isJust, isNothing)
import Data.Ratio ((%))
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Text qualified as T
import Golem.Geometry.Along (zeroLength)
import Golem.Length (Sp (..))
import Golem.Length qualified as L
import Golem.Numerals.Format (Legacy (..), NumberSlotName (..), Piece (..), parseHeadingNumberFormatText, parseNumberFormatText)
import Golem.Numerals.ListMarkers (parseNumberFormatLegacy)
import Golem.Numerals.Notation (notationName)
import Golem.Numerals.Numbering (NoteNumbering (..))
import Golem.Project.Bibliography qualified as BibParser
import Golem.Project.Feature
import Golem.Project.Manifest (decodeStrictTableWith, decodeStrictWith)
import Golem.Project.PathData (Path (..), SubPath (..))
import Golem.Project.Paths (normalizeRelative)
import Golem.Project.Position qualified as P
import Golem.Project.Style.Die (dieChecks, dieProductionProblem)
import Golem.Project.Style.Resolve
import Golem.Project.Style.Schema
import Golem.Project.Style.Types
import Golem.Regex (RegexError (..), RegexErrorKind (..), compile)
import Golem.Syntax
import Golem.Syntax.LanguageTag (isLanguageTag)
import Golem.Unicode.Grapheme (graphemeClusters)
import Toml qualified
import Toml.Pretty (prettyToml)
import Toml.Schema
import Toml.Semantics (valueAnn)
import Toml.Syntax (Position (..))
import Prelude hiding (fail)

{- | The notices of style.toml: G03100 for a zero indent,
first-line-indent or end-indent of table, at the value, with the value as
written (golem-driver ADR 0043). A style.toml that does not parse has none.
-}
styleNotices :: FileId -> Text -> [Diagnostic]
styleNotices fid src = filter ((== Notice) . diagSeverity) (styleSyntaxDiagnostics fid src)

-- | The retired forms of style.toml fail before the style is decoded (ADR 0344).
styleLegacyErrors :: FileId -> Text -> [Diagnostic]
styleLegacyErrors fid src = filter ((== Error) . diagSeverity) (styleSyntaxDiagnostics fid src)

styleSyntaxDiagnostics :: FileId -> Text -> [Diagnostic]
styleSyntaxDiagnostics fid src = case Toml.parse src of
  Left _ -> []
  Right top ->
    let root = Table' (Position 0 1 1) top
     in [ notice "G03100" (spanAt pos) (captionZeroIndentMessage n k written)
        | n <- unindentedStyles,
          k <- ["indent", "first-line-indent", "end-indent"],
          Just value <- [lookupValue root ["paragraph-styles", n, k]],
          Just (pos, written) <- [zeroWritten value]
        ]
          <> [ diagnostic "G03339" Error (maxLater y baseline) ("フレーム " <> n <> " には y と y-baseline を併記できません")
             | Just (Table' _ (MkTable frames)) <- [lookupValue root ["frames"]],
               (n, (_, row)) <- Map.toList frames,
               Just y <- [lookupValue row ["y"]],
               Just baseline <- [lookupValue row ["y-baseline"]]
             ]
          <> concat
            [ [diagnostic "G03250" Error (spanAt pos) ("[lists] の numbers の {{ と }} は使えません。\\{ と \\} と書きます: " <> t) | LegacyBraces `elem` legacy]
                <> [diagnostic "G03251" Error (spanAt pos) ("[lists] の numbers の {" <> w <> "} は使えません。{n:" <> notationName n <> "} と書きます: " <> t) | LegacySample w n <- take 1 [l | l@LegacySample {} <- legacy]]
            | Just (List' _ xs) <- [lookupValue root ["lists", "numbers"]],
              Text' pos t <- xs,
              Right (_, legacy) <- [parseNumberFormatLegacy t]
            ]
          <> [ diagnostic "G03252" Error (spanAt pos) ("柱の書式の {{ と }} は使えません。\\{ と \\} と書きます: " <> t)
             | Just (Table' _ (MkTable masters)) <- [lookupValue root ["masters"]],
               (_, master) <- Map.elems masters,
               k <- ["content", "even", "odd"],
               Just (List' _ xs) <- [lookupValue master ["running-head", k]],
               Text' pos t <- xs,
               Right (_, legacy) <- [parseRunningFormatLegacy t],
               LegacyBraces `elem` legacy
             ]
          <> [ diagnostic "G03253" Error (spanAt pos) ("[notes] の mark-size は使えません。[character-styles." <> markStyle <> "] の size に移します")
             | Just v <- [lookupValue root ["notes", "mark-size"]],
               let pos = valueAnn v,
               let markStyle = case lookupValue root ["notes", "mark-style"] of
                     Just (Text' _ name) -> name
                     _ -> "note-mark"
             ]
  where
    zeroWritten = \case
      Text' pos t | maybe False zeroDim (parseSignedDim t) -> Just (pos, "\"" <> t <> "\"")
      Integer' pos 0 -> Just (pos, "0")
      _ -> Nothing
    lookupValue v = \case
      [] -> Just v
      k : rest | Table' _ (MkTable t) <- v -> Map.lookup k t >>= \(_, x) -> lookupValue x rest
      _ -> Nothing
    maxLater y baseline =
      let atY = spanAt (valueAnn y)
          atBaseline = spanAt (valueAnn baseline)
       in if spanStart atY > spanStart atBaseline then atY else atBaseline
    spanAt (Position _ l c) = case lineColToOffset (mkLineIndex src) (LineCol (l - 1) (c - 1)) of
      Just off -> mkSpan fid off off
      Nothing -> mkSpan fid 0 0

{- | G03165 (root ADR 0634): the keys of [quotes] that are primary language
tags and equal in lower case, one at each key after the first in
style.toml, naming the first. The keys that are no primary language tag
are G03164 and are not compared.
-}
quotesCaseClashes :: FileId -> Text -> [Diagnostic]
quotesCaseClashes fid src =
  [ diagnostic "G03165" Error (spanAt pos) ("[quotes] のキーが大文字と小文字だけ違います: " <> k <> " と " <> first)
  | Right (MkTable top) <- [Toml.parse src],
    Just (_, Table' _ (MkTable quotes)) <- [Map.lookup "quotes" top],
    let keys = sortOn (posIndex . fst) [(pos, k) | (k, (pos, _)) <- Map.toList quotes, isLanguageTag k, not (T.any (== '-') k)],
    (pos, k) <- keys,
    Just first <- [lookup (T.toLower k) [(T.toLower k', k') | (_, k') <- takeWhile ((< posIndex pos) . posIndex . fst) keys]]
  ]
  where
    spanAt (Position _ l c) = case lineColToOffset (mkLineIndex src) (LineCol (l - 1) (c - 1)) of
      Just off -> mkSpan fid off off
      Nothing -> mkSpan fid 0 0

-- | The message of G03100: a zero indent of table, with the value as written (golem-driver ADR 0043, docs/adr/0367).
captionZeroIndentMessage :: Text -> Text -> Text -> Text
captionZeroIndentMessage n k v = unindented n <> "は字下げを掛けないので、" <> n <> "." <> k <> " = " <> v <> " は効果がありません"

-- | The keys the paragraph style code takes (golem-driver ADR 0017).
codeParaKeys :: [Text]
codeParaKeys = ["font", "size", "background", "padding", "border", "border-width", "border-style", "border-sides", "border-radius", "punctuation-width"]

hiddenFolioChecks :: HiddenFolio -> [([Scope], Text, [(Text, Fact)])]
hiddenFolioChecks hf = case (hfSize hf, hfGutter hf) of
  (Abs size, Abs gutter)
    | 2 * gutter < size ->
        let -- the fewest hundredths of a mm whose sp, doubled, reach the size
            minGutter = until (\k -> 2 * mmToSp (k % 100) >= size) (+ 1) (max 0 (floor (spToMm size * 50) - 1))
            -- the most hundredths of a mm whose sp is within twice the gutter
            maxSize = until (\k -> k <= 0 || mmToSp (k % 100) <= 2 * gutter) (subtract 1) (ceiling (spToMm (2 * gutter) * 100) + 1)
            path = map ScopeKey ["hidden-folio", if hfGutterWritten hf then "gutter" else "size"]
            message =
              "[hidden-folio] の gutter（"
                <> mmText gutter
                <> "）が size（"
                <> mmText size
                <> "）の半分（"
                <> L.mmRationalText (spToMm size / 2)
                <> "）より小さいため、隠しノンブルの数字が仕上がりの線を越えます（gutter を "
                <> hundredthsText minGutter
                <> " 以上にするか、size を "
                <> hundredthsText maxSize
                <> " 以下にします）"
         in [(path, message, [("gutter", FactInt (unSp gutter)), ("size", FactInt (unSp size)), ("min-gutter", FactInt (unSp (mmToSp (minGutter % 100)))), ("max-size", FactInt (unSp (mmToSp (maxSize % 100))))])]
  _ -> []
  where
    spToMm = L.fromSp L.Mm
    -- mm to two decimals, half to even (docs/adr ADR 0103)
    mmText = L.mmText
    -- hundredths of a mm, which come back from sp unrounded
    hundredthsText k = L.mmText (L.toSp L.Mm (k % 100))

{- | Whether a number format reads (docs/adr/0177): the slots @{n}@,
@{1}@, @{2}@ and @{chapter}@, each with a notation of the table after a
colon or none, and the escapes.
-}
validNumberFormat :: Text -> Bool
validNumberFormat = either (const False) (const True) . parseNumberFormatText

{- | What is wrong with the number format of a heading of a level
(docs/adr/0188): one that does not read, or a slot @{k}@ of a level k not
above the heading's, whose value would always be empty.
-}
headingFormatError :: Int -> Text -> Maybe Text
headingFormatError l f = case parseHeadingNumberFormatText f of
  Left _ -> Just ("番号の書式が不正です: " <> f)
  Right ps -> case [k + 1 | PNumber (SlotLevel k) _ <- ps, k + 1 >= l] of
    k : _ -> Just ("見出しの番号の書式の {" <> T.pack (show k) <> "} は上の階層の番号です。階層 " <> T.pack (show l) <> " の見出しには書けません: " <> f)
    [] -> Nothing

{- | The position of the value at a path of a TOML table; without one,
that of the table the path ends in (golem-project ADR 0008).
-}
checkPosition :: Table' Position -> [Scope] -> Maybe Position
checkPosition top path = valueAt path <|> (case reverse path of _ : parent@(_ : _) -> valueAt (reverse parent); _ -> Nothing)
  where
    valueAt = fmap valueAnn . go (Table' (Position 0 1 1) top)
    go v = \case
      [] -> Just v
      ScopeKey k : rest | Table' _ (MkTable t) <- v -> Map.lookup k t >>= \(_, x) -> go x rest
      ScopeIndex i : rest | List' _ xs <- v, i >= 0, (x : _) <- drop i xs -> go x rest
      _ -> Nothing

{- | The text hashed into the PDF instance ID when a project declares plates.
TOML array order is otherwise part of the source fingerprint. The materials of
the plates are left out, as nothing of the PDF has them (root ADR 0839 I4),
and a plate is written as before it had the field, so that the ID of a book
without one stays (I1).
-}
styleWithoutPlateOrder :: Style -> Text -> Text
styleWithoutPlateOrder style source = case Toml.parse source of
  Right (MkTable entries)
    | not (Map.null (stPlates style)) ->
        T.pack (show (prettyToml (MkTable (Map.delete "plate" entries))) <> plates)
  _ -> source
  where
    plates = "[" <> intercalate "," (map plateText (Map.elems (stPlates style))) <> "]"
    plateText (PrintPlate name role cmyk height _) =
      "PrintPlate {plateName = " <> show name <> ", plateRole = " <> show role <> ", plateCmyk = " <> show cmyk <> ", plateMaxUm = " <> show height <> "}"

{- | Parses style.toml and checks what can be checked without the
filesystem.
-}
parseStyle :: FileId -> Text -> Either [Diagnostic] Style
parseStyle fid src = do
  case styleLegacyErrors fid src of
    [] -> pure ()
    ds -> Left ds
  -- G03165 fails with the other errors of style.toml (root ADR 0634)
  let clashes = quotesCaseClashes fid src
  (s0, names) <- withClashes clashes $ case Toml.parse src of
    Left _ -> (,Map.empty) <$> either (Left . map akiCode) Right (decodeStrictWith styleSchema "G03006" codeAt fid src)
    Right tab -> do
      (resolved, values) <- either (Left . pure) Right (resolveStyleValues fid src tab)
      (,values) <$> either (Left . map akiCode) Right (decodeStrictTableWith styleSchema codeAt fid src resolved)
  let s = sited s0 {stIndex = (\ix -> ix {ixColumnsAt = columnsAt}) <$> stIndex s0, stColumnSets = Map.mapWithKey (\n cs -> cs {cssColumnsAt = setColumnsAt n}) (stColumnSets s0), stLayoutValues = names}
  -- the same code and message once, at the path that comes first (golem-project ADR 0008);
  -- missing heading references and anchor problems are per value instead (root ADR 0468 I5, root ADR 0571)
  case (nubBy sameProblem [(code, path, m) | (code, _, path, m) <- styleChecks "style.toml の" s], clashes) of
    ([], []) -> Right s {stKinsokuSets = Map.map canonicalKinsokuSet (stKinsokuSets s)}
    (ds, _) -> withClashes clashes (Left [(diagnostic code Error (at path) m) {diagFacts = factsOf s code} | (code, path, m) <- ds])
  where
    -- the errors of a step with G03165 among them, in the order of their
    -- places; a step without errors goes on, so that the later steps report
    -- theirs too, and the last step fails on G03165 alone
    withClashes clashes = \case
      Left ds | null clashes -> Left ds
      Left ds -> Left (sortOn (spanStart . diagSpan) (ds <> clashes))
      Right x -> Right x
    sameProblem (code, path, message) (otherCode, otherPath, otherMessage) =
      (code, message) == (otherCode, otherMessage)
        && (not (perValue code path || perValue otherCode otherPath) || path == otherPath)
    perValue code path =
      code `elem` ["G03302", "G03324", "G03325", "G03326", "G03395", "G03396", "G03397", "G08124"] || case path of
        ScopeKey "paths" : _ : ScopeKey "anchors" : _ -> True
        _ -> False
    -- the facts of G03029 (golem-driver ADR 0041); the other checks have none
    factsOf st = \case
      "G03029" -> concat [fs | (_, _, fs) <- hiddenFolioChecks (effectiveHiddenFolio st)]
      _ -> []
    tree = either (const Nothing) Just (Toml.parse src)
    -- the span of the value to fix, of its table, or the start of the file
    at = styleSpanAt fid src
    {- each feature with where it is written, for G08103 (docs/adr/0268):
    the built-in styles have none, so the features of a style are those of
    its table, in order -}
    sited st =
      st
        { stFonts = Map.mapWithKey siteFont (stFonts st),
          stCharStyles = Map.mapWithKey (\n d -> d {csFeatures = siteAll ["character-styles", n] (csFeatures d)}) (stCharStyles st),
          stParaStyles = Map.mapWithKey (\n d -> d {psFeatures = siteAll ["paragraph-styles", n] (psFeatures d)}) (stParaStyles st)
        }
    siteFont role fr =
      fr
        { frFeatures = siteAll ["fonts", role] (frFeatures fr),
          frJaEmbedding = siteEmbedding role "ja" <$> frJaEmbedding fr,
          frLatinEmbedding = siteEmbedding role "latin" <$> frLatinEmbedding fr
        }
    siteEmbedding role side embedding =
      let prefix = ["fonts", role, side <> "-embedding"]
       in embedding
            { feAllowSite = Just (at (styleKeys (prefix <> ["allow"]))),
              feFallbackSites = Map.mapWithKey (\target _ -> at (styleKeys (prefix <> ["fallback", target]))) (feFallback embedding)
            }
    siteAll prefix fs =
      [ f {ftSite = maybe SiteNone (\(Position _ l c) -> SiteToml l c) (tree >>= \t -> checkPosition t (map ScopeKey (prefix <> ["features"]) <> [ScopeIndex i]))}
      | (i, f) <- zip [0 ..] fs
      ]
    -- where the value of [index] columns starts, for G07044 (docs/adr ADR 0025)
    columnsAt = spanStart (at [ScopeKey "index", ScopeKey "columns"])
    -- where the value of columns of a set of columns starts, for G07156 and G07001 (root ADR 0717)
    setColumnsAt n = spanStart (at [ScopeKey "column-sets", ScopeKey n, ScopeKey "columns"])
    -- an aki amount wrong in any key is G03020 (docs/adr ADR 0019); the order, the classes, a built-in set and an aki name in a dimension keep their codes (root ADR 0547)
    akiCode d
      | akiError "" `T.isPrefixOf` diagMessage d,
        diagCode d `notElem` map DiagnosticCode akiCauseCodes =
          d {diagCode = DiagnosticCode "G03020"}
      | otherwise = d
    -- errors of the page size are G03017 (ADR 0005)
    codeAt = \case
      ScopeKey "page" : ScopeKey "size" : _ -> "G03017"
      -- errors of [lists] are G03022 (golem-driver ADR 0013)
      ScopeKey "lists" : _ -> "G03022"
      -- errors of [aki-sets] are G03020 (docs/adr ADR 0019)
      ScopeKey "aki-sets" : _ -> "G03020"
      ScopeKey "kinsoku-sets" : _ : ScopeKey k : _ | k `elem` ["start-add", "start-remove", "end-add", "end-remove"] -> "G03397"
      -- a page offset of [frame-links] is G03394, its next and the table G03390 (root ADR 0674)
      ScopeKey "frame-links" : _ : ScopeKey "page-offset" : _ -> "G03394"
      ScopeKey "frame-links" : _ : ScopeKey "next" : _ -> "G03390"
      -- the values of [index] are G03025, an unknown key G03006 (docs/adr ADR 0025)
      ScopeKey "index" : ScopeKey k : _ | k `elem` ["columns", "column-gap", "section-headings"] -> "G03025"
      -- the values of a set of columns are G03399, an unknown key G03006 (root ADR 0717)
      ScopeKey "column-sets" : _ : ScopeKey k : _ | k `elem` ["columns", "column-gap"] -> "G03399"
      -- the contents of a running head are G03014, the retired running-head of a heading G03019 (golem-driver ADR 0014)
      ScopeKey "masters" : _ : ScopeKey "running-head" : ScopeKey k : _ | k `elem` ["content", "even", "odd"] -> "G03014"
      -- an unknown position of a running head or a folio is G03018 (golem-driver ADR 0016)
      ScopeKey "masters" : _ : ScopeKey k : ScopeKey "position" : _ | k `elem` ["running-head", "folio"] -> "G03018"
      ScopeKey "headings" : _ : ScopeKey "running-head" : _ -> "G03019"
      ScopeKey "figures" : ScopeKey "align" : _ -> "G03430"
      ScopeKey "theorems" : _ : ScopeKey k : _ | k `elem` ["name", "counter", "numbered", "number", "name-style", "qed"] -> "G03428"
      ScopeKey "theorems" : _ -> "G03427"
      -- the keys of kerning, tracking and baseline shift are G03021 (docs/adr/0020)
      ScopeKey t : _ : ScopeKey k : _ | t `elem` ["character-styles", "paragraph-styles"], k `elem` featureKeys -> "G03021"
      -- the tracking inside a ruby base and a tate-chu-yoko, as tracking (root ADR 0507)
      [ScopeKey "composition", ScopeKey "ruby", ScopeKey "base-tracking"] -> "G03021"
      [ScopeKey "composition", ScopeKey "tate-chu-yoko", ScopeKey "tracking"] -> "G03021"
      -- an element of features that does not read is G03124 (docs/adr/0268)
      [ScopeKey t, _, ScopeKey "features", ScopeIndex _] | t `elem` ["fonts", "character-styles", "paragraph-styles"] -> "G03124"
      -- a generic-family that is no generic family is G03281 (docs/adr/0423)
      [ScopeKey "fonts", _, ScopeKey "generic-family"] -> "G03281"
      _ -> "G03006"

{- | The checks of the styles of a 'Style' (docs/adr ADR 0005, 0006, 0014):
the code, the name of the style it is about (empty when it is about no
style), the path of the value to fix in style.toml (golem-project ADR
0008) and the message. @owner@ starts the message of G03013: where the
definitions were written. Each rule is a function of its own; the order
of the diagnostics is that of the rules here (docs/adr/0173).
-}
styleChecks :: Text -> Style -> [(Text, Text, [Scope], Text)]
styleChecks owner s =
  numberFormatChecks s
    <> styleNameChecks s
    <> separatorChecks s
    <> compositionChecks s
    <> kinsokuSetChecks s
    <> hyphenationExceptionChecks s
    <> codeStyleChecks s
    <> paragraphDimensionChecks s
    <> ruleStyleChecks s
    <> singlePageChecks s
    <> frameChecks s
    <> columnSetChecks s
    <> frameLinkChecks s
    <> masterChecks s
    <> pathChecks s
    <> gradientChecks s
    <> pathAnchorChecks s
    <> outlineChecks s
    <> dieChecks s
    <> [("G03029", "", path, m) | (path, m, _) <- hiddenFolioChecks (effectiveHiddenFolio s)]
    <> fontRoleChecks s
    <> fontEmbeddingChecks s
    <> styleReferenceChecks owner s
    <> regexStyleChecks owner s
    <> paraSizeChecks s
    <> firstLineIndentChecks s
    <> theoremChecks s
    <> figureSpacingChecks s
    <> opticalKerningChecks s
    <> spineAlignChecks s
    <> markPositionChecks s
    <> endnoteChecks s
    <> dropFitChecks s
    <> BibParser.bibliographyChecks (stBibliography s)
    <> [("G03302", "", styleKeys ["headings", T.pack (show level), "paragraph-style"], "見出しの paragraph-style が指す段落スタイル " <> name <> " がありません") | (level, h) <- Map.toAscList (stHeadings s), Just name <- [hsParagraphStyle h], Map.notMember name (stParaStyles s)]

{- | G03301 (root ADR 0466): a paragraph style that has drop-lines and
fit-characters, through based-on, once for each such style, at its
definition; its paragraphs are set as without the two ('fitCharacters').
-}
dropFitChecks :: Style -> [(Text, Text, [Scope], Text)]
dropFitChecks s =
  [ ("G03301", n, [ScopeKey "paragraph-styles", ScopeKey n], "段落スタイル " <> n <> " は drop-lines と fit-characters の両方を持っています。どちらか一方を書きます")
  | n <- Map.keys (stParaStyles s),
    Just d <- [paraStyle s (Just n)],
    isJust (psDropLines d),
    isJust (psFitCharacters d)
  ]

{- | The fit-characters of a resolved paragraph style (root ADR 0466):
none when the style has drop-lines too, which is G03301 and sets the
paragraphs as without either.
-}
fitCharacters :: ParaStyleDef -> Maybe Int
fitCharacters d = if isJust (psDropLines d) then Nothing else psFitCharacters d

{- | G03278 (root ADR 0412): [endnotes] numbering = "page"; a list at the
end of a chapter has no page to number its endnotes by.
-}
endnoteChecks :: Style -> [(Text, Text, [Scope], Text)]
endnoteChecks s =
  [ ("G03278", "", styleKeys ["endnotes", "numbering"], "章末の注にはページごとの番号を使えません。[endnotes] の numbering には \"chapter\"、\"file\"、\"book\" のどれかを書きます")
  | enNumbering (stEndnotes s) == NumberPerPage
  ]

paragraphDimensionChecks :: Style -> [(Text, Text, [Scope], Text)]
paragraphDimensionChecks s =
  [ ("G03144", "code", paraKey "code" "line-pitch", "code に line-pitch は指定できません")
  | Just d <- [Map.lookup "code" (stParaStyles s)],
    isJust (psLinePitch d)
  ]
    <> [ ("G03144", n, paraKey (writtenBy n key) key, "格子モードでは " <> key <> " に寸法を指定できません。page.grid.alignment = \"free\" を選んでください")
       | maybe True ((== AlignGrid) . gridAlignment) (stPage s >>= pageGrid),
         n <- Map.keys (stParaStyles s),
         n /= "code",
         Just d <- [paraStyle s (Just n)],
         (key, present) <- [("line-pitch", isPitchDim (psLinePitch d)), ("space-between", isJust (psSpaceBetweenDim d)), ("space-before", isJust (psSpaceBeforeDim d)), ("space-after", isJust (psSpaceAfterDim d))],
         present
       ]
    -- a value out of its range is G03143 (root ADR 0547)
    <> [ ("G03143", n, paraKey n "line-pitch", "line-pitch は sp に変換した後も正の値が必要です")
       | n <- Map.keys (stParaStyles s),
         Just d <- [paraStyle s (Just n)],
         isPitchDim (psLinePitch d),
         maybe False (<= 0) (resolvedParagraphPitch s d)
       ]
  where
    isPitchDim (Just (PitchDim _)) = True
    isPitchDim _ = False
    writtenBy n key = case [name | (name, d) <- namedChainOf paraParent (stParaStyles s) n, hasKey key d] of
      name : _ -> name
      [] -> n
    hasKey "line-pitch" = isJust . psLinePitch
    hasKey "space-between" = isJust . psSpaceBetweenDim
    hasKey "space-before" = isJust . psSpaceBeforeDim
    hasKey "space-after" = isJust . psSpaceAfterDim
    hasKey _ = const False

{- | G03125 (docs/adr/0269): the character style of the marks of notes in
the text (mark-style, or else note-mark) whose based-on chain resolves
position to other than normal, at the position of the definition that
writes it. [notes] places the marks.
-}
markPositionChecks :: Style -> [(Text, Text, [Scope], Text)]
markPositionChecks s =
  [ ("G03125", name, charKey definer "position", "注の印の文字スタイル " <> name <> " の position は \"normal\" だけを書けます（印の位置は [notes] で決まります）")
  | name <- nub [stNotesMarkStyle s, enMarkStyle (stEndnotes s)],
    (definer, d) <- take 1 [nd | nd@(_, d') <- namedChainOf (const csBasedOn) (stCharStyles s) name, isJust (csPosition d')],
    csPosition d /= Just P.PositionNormal
  ]

-- | The path of a key of style.toml.
styleKeys :: [Text] -> [Scope]
styleKeys = map ScopeKey

-- | The path of a key of a paragraph style.
paraKey :: Text -> Text -> [Scope]
paraKey n k = styleKeys ["paragraph-styles", n, k]

-- | The path of a key of a character style.
charKey :: Text -> Text -> [Scope]
charKey n k = styleKeys ["character-styles", n, k]

-- | The first key of two that is written, the second when neither is.
firstWritten :: (Text -> [Scope]) -> Bool -> Text -> Text -> [Scope]
firstWritten at written a b = if written then at a else at b

{- | G03006: the number formats of figures, listings, headings and folios
(docs/adr/0177); G03143: a negative overhang of ruby (root ADR 0547).
-}
numberFormatChecks :: Style -> [(Text, Text, [Scope], Text)]
numberFormatChecks s =
  [ ("G03006", "", path, m)
  | (path, m) <-
      [ (path, "番号の書式が不正です: " <> f)
      | (path, f) <-
          (styleKeys ["figures", "number"], stFigureNumber s)
            : (styleKeys ["code", "number"], cdNumber (stCode s))
            : (styleKeys ["tables", "number"], stTableNumber s)
            : (styleKeys ["math", "number"], msNumber (stMath s))
            : [(styleKeys ["theorems", k, "number"], tsNumber td) | (k, td) <- Map.toList (stTheorems s)]
              -- the format of a folio reads as the other number formats (docs/adr/0177)
              <> [(styleKeys ["masters", m, "folio", "format"], f) | (m, MasterDef {mdFolio = Just (_, f)}) <- Map.toList (stMasterDefs s)],
        not (validNumberFormat f)
      ]
        <> [ (styleKeys ["headings", T.pack (show l), "number"], m)
           | (l, HeadingStyle {hsNumber = Just n}) <- Map.toList (stHeadings s),
             Just m <- [headingFormatError l n]
           ]
        -- a listing number has a placeholder (golem-driver ADR 0023)
        <> [(styleKeys ["code", "number"], "[code] の number には {n} などの差し込みを書きます: " <> cdNumber (stCode s)) | not ("{" `T.isInfixOf` cdNumber (stCode s))]
        -- likewise a table number (docs/adr/0262)
        <> [(styleKeys ["tables", "number"], "[tables] の number には {n} などの差し込みを書きます: " <> stTableNumber s) | not ("{" `T.isInfixOf` stTableNumber s)]
        -- and math and theorem numbers (root ADR 0641)
        <> [(styleKeys ["math", "number"], "[math] の number には {n} などの差し込みを書きます: " <> msNumber (stMath s)) | not ("{" `T.isInfixOf` msNumber (stMath s))]
        <> [(styleKeys ["theorems", k, "number"], "[theorems." <> k <> "] の number には {n} などの差し込みを書きます: " <> tsNumber td) | (k, td) <- Map.toList (stTheorems s), not ("{" `T.isInfixOf` tsNumber td)]
  ]

theoremChecks :: Style -> [(Text, Text, [Scope], Text)]
theoremChecks s =
  [ ("G03425", k, styleKeys ["theorems", k], "[theorems." <> k <> "] の段落スタイルがありません: " <> k)
  | k <- Map.keys (stTheorems s),
    Map.notMember k (stParaStyles s)
  ]
    <> [ ("G03426", k, styleKeys ["theorems", k], "[theorems." <> k <> "] には空でない name が必要です")
       | (k, td) <- Map.toList (stTheorems s),
         T.null (T.strip (tsName td))
       ]
    <> [ ("G03429", k, styleKeys ["theorems", k, "name-style"], "[theorems." <> k <> "] の name-style の文字スタイルがありません: " <> tsNameStyle td)
       | (k, td) <- Map.toList (stTheorems s),
         Map.notMember (tsNameStyle td) (stCharStyles s)
       ]

figureSpacingChecks :: Style -> [(Text, Text, [Scope], Text)]
figureSpacingChecks s =
  [ ("G03006", "figures", styleKeys ["figures", key], "格子モードでは [figures] の " <> key <> " に寸法を指定できません。page.grid.alignment = \"free\" を選んでください")
  | maybe True ((== AlignGrid) . gridAlignment) (stPage s >>= pageGrid),
    (key, present) <- [("space-before", isJust (stFigureSpaceBeforeDim s)), ("space-after", isJust (stFigureSpaceAfterDim s))],
    present
  ]

-- | G03146 (root ADR 0547): the names of the character and paragraph styles.
styleNameChecks :: Style -> [(Text, Text, [Scope], Text)]
styleNameChecks s =
  [("G03146", n, styleKeys [kind, n], "スタイルの名前は英小文字で始まり、英小文字、数字、- だけからなります: " <> n) | (kind, n) <- map ("character-styles",) (Map.keys (stCharStyles s)) <> map ("paragraph-styles",) (Map.keys (stParaStyles s)) <> map ("separators",) (Map.keys (stSeparators s)) <> map ("frames",) (Map.keys (stFrames s)) <> map ("line-styles",) (Map.keys (stLineStyles s)) <> map ("paths",) (Map.keys (stPaths s)) <> map ("table-styles",) (Map.keys (stTableStyles s)) <> map ("column-sets",) (Map.keys (stColumnSets s)), not (validStyleName n)]

separatorChecks :: Style -> [(Text, Text, [Scope], Text)]
separatorChecks s =
  [ ("G03013", n, styleKeys ["separators", n, "character-style"], "区切りの文字スタイルがありません: " <> name)
  | (n, SeparatorText _ _ _ _ (Just name)) <- Map.toList (stSeparators s),
    Map.notMember name (stCharStyles s)
  ]
    <> [ ("G03013", n, styleKeys ["separators", n, "rule", "color"], "区切りの罫線のスウォッチがありません: " <> color)
       | (n, SeparatorRule _ _ _ RuleSpec {rsColor = Just color}) <- Map.toList (stSeparators s),
         Map.notMember color (stSwatches s)
       ]
    <> [ ("G03143", n, styleKeys ["separators", n, "rule", "length"], "区切りの罫線の長さが版面の行長を超えます")
       | Just Grid {gridFontSize = Abs fs, gridCharacters = chars} <- [stPage s >>= pageGrid],
         (n, SeparatorRule _ _ _ RuleSpec {rsLength = Just len}) <- Map.toList (stSeparators s),
         dimToSp fs len > fromIntegral chars * fs
       ]

-- | Check names, references and individual entries before sorting the arrays.
kinsokuSetChecks :: Style -> [(Text, Text, [Scope], Text)]
kinsokuSetChecks style =
  concatMap checkSet (Map.toList sets)
    <> checkChoice "" (styleKeys ["composition", "kinsoku-set"]) (compKinsokuSet (stComposition style))
    <> concat [checkChoice name (paraKey name "kinsoku-set") (psKinsokuSet para) | (name, para) <- Map.toList (stParaStyles style)]
  where
    sets = stKinsokuSets style
    setPath name = styleKeys ["kinsoku-sets", name]
    invalidName name = "禁則の集合名は英小文字で始まり、英小文字、数字、- だけからなります。名前の形式を直してください: " <> name
    checkChoice owner path (NamedKinsoku name)
      | not (validStyleName name) = [("G03395", owner, path, invalidName name)]
      | Map.notMember name sets = [("G03395", owner, path, "禁則の集合が定義されていません: " <> name)]
    checkChoice _ _ _ = []
    checkSet (name, set)
      | name == "none" = [("G03395", name, setPath name, "禁則の集合名 none は解除のために予約されています")]
      | not (validStyleName name) = [("G03395", name, setPath name, invalidName name)]
      | otherwise =
          checkSide name "start-add" "start-remove" (ksStartAdd set) (ksStartRemove set)
            <> checkSide name "end-add" "end-remove" (ksEndAdd set) (ksEndRemove set)
    checkSide name addKey removeKey additions removals =
      entries addKey Set.empty additions <> entries removeKey (Set.fromList additions) removals
      where
        entries key other xs =
          [ (code, name, setPath name <> [ScopeKey key, ScopeIndex index], message)
          | (index, value) <- zip [0 ..] xs,
            (code, message) <- problem key other value
          ]
        problem key other value
          | not (validCluster value) = [("G03397", key <> " には改行を含まない一つの書記素を要素として書きます")]
          | Set.member value other = [("G03396", key <> " の要素が " <> addKey <> " にもあります: " <> value)]
          | otherwise = []
    validCluster value = case graphemeClusters value of
      [_] -> not (T.any (`elem` ("\n\r\v\f\x0085\x2028\x2029" :: String)) value)
      _ -> False

-- | The same sets have the same representation regardless of entry order.
canonicalKinsokuSet :: KinsokuSet -> KinsokuSet
canonicalKinsokuSet set =
  KinsokuSet
    (ordered (ksStartAdd set))
    (ordered (ksStartRemove set))
    (ordered (ksEndAdd set))
    (ordered (ksEndRemove set))
  where
    ordered = Set.toAscList . Set.fromList

{- | G03126 to G03130 (docs/adr ADR 0272): the tags and the words of
[composition.hyphenation-exceptions], each at its value.
-}
hyphenationExceptionChecks :: Style -> [(Text, Text, [Scope], Text)]
hyphenationExceptionChecks s =
  let lists = compHyphenationExceptions (stComposition s)
      keys = Map.keys lists
      at k = styleKeys ["composition", "hyphenation-exceptions", k]
      wrongKeys = exceptionTagErrors keys
   in [(code, "", at (keys !! i), m) | (i, code, m) <- wrongKeys]
        <> [ (code, "", at k <> [ScopeIndex i], m)
           | (j, (k, ws)) <- zip [0 ..] (Map.toList lists),
             j `notElem` [i | (i, _, _) <- wrongKeys],
             (i, code, m) <- exceptionWordErrors ws
           ]

{- | The tags of lists of hyphenation exceptions that are wrong (docs/adr
ADR 0272), by their index: G03126 for a tag not of the form of a language
tag, G03130 for a tag that differs from one before it only in case.
-}
exceptionTagErrors :: [Text] -> [(Int, Text, Text)]
exceptionTagErrors tags =
  [ e
  | (i, t) <- zip [0 ..] tags,
    e <-
      take 1 $
        [(i, "G03126", "分綴の例外の一覧のキーが言語のタグの形ではありません: " <> t) | not (isLanguageTag t)]
          <> [(i, "G03130", "大文字と小文字だけが違う言語のタグの一覧が二つあります: " <> t) | T.toLower t `elem` map T.toLower (take i tags)]
  ]

{- | The words of a list of hyphenation exceptions that are wrong (docs/adr
ADR 0272), by their index, the first error of each only: G03127 for a
character that is neither a letter nor a hyphen (an empty word among
them), G03128 for a hyphen at an end or two in a row, G03129 for a word
the list has before it (in lower case, without its hyphens).
-}
exceptionWordErrors :: [Text] -> [(Int, Text, Text)]
exceptionWordErrors ws =
  [ e
  | (i, w) <- zip [0 ..] ws,
    e <-
      take 1 $
        [(i, "G03127", "分綴の例外の語には字と - だけを書きます: " <> w) | T.null w || T.any (\c -> c /= '-' && not (isLetter c)) w]
          <> [(i, "G03128", "分綴の例外の語の - が端にあるか、二つ続いています: " <> w) | "-" `T.isPrefixOf` w || "-" `T.isSuffixOf` w || "--" `T.isInfixOf` w]
          <> [(i, "G03129", "同じ語を二度書いています: " <> w) | key w `elem` map key (take i ws)]
  ]
  where
    key = T.toLower . T.filter (/= '-')

-- | G03143 (root ADR 0547): the ranges of the values of [composition].
compositionChecks :: Style -> [(Text, Text, [Scope], Text)]
compositionChecks s =
  [ ("G03143", "", path, m)
  | (path, m) <-
      [ (styleKeys ["composition", "explicit-hyphen-penalty"], "explicit-hyphen-penalty は -9999 から 10000 までです: " <> T.pack (show p))
      | let p = compExplicitHyphenPenalty (stComposition s),
        p < -9999 || p > 10000
      ]
        <> [ (styleKeys ["composition", "number-unit-penalty"], "number-unit-penalty は -9999 から 10000 までです: " <> T.pack (show p))
           | let p = compNumberUnitPenalty (stComposition s),
             p < -9999 || p > 10000
           ]
  ]
    <> [ ("G03143", "", styleKeys ["composition", "ruby", "overhang"], "ルビのかけの量は 0 以上です（[composition.ruby] の overhang）")
       | negativeDim (rdOverhang (compRuby (stComposition s)))
       ]

{- | The paragraph style code takes four keys; background and padding are
for code only (G03144); a padding is not negative (G03143); a border width
is not in zw (G03006) (golem-driver ADR 0017, root ADR 0547).
-}
codeStyleChecks :: Style -> [(Text, Text, [Scope], Text)]
codeStyleChecks s =
  [ (code, n, path, m)
  | (code, n, path, m) <-
      [ ("G03144", "code", paraKey "code" k, "段落スタイル code に書けるキーは " <> T.intercalate "、" codeParaKeys <> " だけです: " <> T.intercalate ", " ks)
      | Just d <- [Map.lookup "code" (stParaStyles s)],
        ks@(k : _) <- [writtenOtherKeys d]
      ]
        -- the keys of a box are not for caption, sidenote, table and the entries of the table of contents (docs/adr/0271)
        <> [ ("G03144", n, paraKey n k, "段落スタイル " <> n <> " には " <> T.intercalate "、" (map fst (boxKeysOf noParaDef)) <> " を書けません: " <> k)
           | (n, d) <- Map.toList (stParaStyles s),
             n `elem` noBoxStyles,
             k : _ <- [[k | (k, True) <- boxKeysOf d]]
           ]
        <> [("G03143", n, paraKey n "padding", "padding は 0 以上の寸法です") | (n, ParaStyleDef {psPadding = Just p}) <- Map.toList (stParaStyles s), negativeDim p]
        <> [("G03143", n, paraKey n "border-radius", "border-radius は 0 以上の寸法です") | (n, ParaStyleDef {psBorderRadius = Just r}) <- Map.toList (stParaStyles s), negativeDim r]
        -- a box and a rule are not written together, through based-on too (docs/adr/0271)
        <> [ ("G03144", n, maybe (paraKey n "background") (boxRulePath n) (Map.lookup n (stParaStyles s)), "段落スタイル " <> n <> " には囲みと罫線を一緒に書けません")
           | n <- Map.keys (stParaStyles s),
             n `notElem` ("code" : noBoxStyles),
             Just d <- [paraStyle s (Just n)],
             hasBox d,
             isJust (join (psRuleBefore d)) || isJust (join (psRuleAfter d))
           ]
        -- the background and the padding of inline code are for code styles only (golem-driver ADR 0029)
        <> [ ("G03144", n, firstWritten (charKey n) (isJust (csBackground d)) "background" "padding", "文字スタイルの background と padding は code と based-on で code に行き着く文字スタイルにだけ書けます: " <> n)
           | (n, d) <- Map.toList (stCharStyles s),
             not (isCodeCharStyle s n),
             isJust (csBackground d) || isJust (csPadding d)
           ]
        <> [("G03143", n, charKey n "padding", "文字スタイル " <> n <> " の padding は 0 以上の寸法です") | (n, CharStyleDef {csPadding = Just p}) <- Map.toList (stCharStyles s), negativeDim p]
        -- the wrap mark of inline code is for code styles only (golem-layout ADR 0034)
        <> [ ("G03144", n, charKey n "wrap-mark", "文字スタイルの wrap-mark は code と based-on で code に行き着く文字スタイルにだけ書けます: " <> n)
           | (n, CharStyleDef {csWrapMark = Just _}) <- Map.toList (stCharStyles s),
             not (isCodeCharStyle s n)
           ]
        -- the width of a border is an absolute dimension (golem-driver ADR 0023, docs/adr/0271)
        -- a width in zw is no dimension it reads (G03006), a negative one is out of its range (G03143)
        <> [ (code, n, paraKey n "border-width", m)
           | (n, ParaStyleDef {psBorderWidth = Just w}) <- Map.toList (stParaStyles s),
             n `notElem` noBoxStyles,
             (code, m) <- case w of
               Zw _ -> [("G03006", "border-width は mm、pt、Q、H、in の寸法で書きます")]
               Abs x -> [("G03143", "border-width は 0 以上の寸法です") | x < 0]
           ]
        -- the box of a heading, as that of a paragraph style (root ADR 0720)
        <> [("G03143", "", headingKey l "padding", "padding は 0 以上の寸法です") | (l, HeadingStyle {hsPadding = Just p}) <- Map.toList (stHeadings s), negativeDim p]
        <> [("G03143", "", headingKey l "border-radius", "border-radius は 0 以上の寸法です") | (l, HeadingStyle {hsBorderRadius = Just r}) <- Map.toList (stHeadings s), negativeDim r]
        <> [ (code, "", headingKey l "border-width", m)
           | (l, HeadingStyle {hsBorderWidth = Just w}) <- Map.toList (stHeadings s),
             (code, m) <- case w of
               Zw _ -> [("G03006", "border-width は mm、pt、Q、H、in の寸法で書きます")]
               Abs x -> [("G03143", "border-width は 0 以上の寸法です") | x < 0]
           ]
        <> [ ("G03144", "", headingKey l (if isJust (hsRuleBefore h) then "rule-before" else "rule-after"), "見出し " <> T.pack (show l) <> " には囲みと罫線を一緒に書けません")
           | (l, h) <- Map.toList (stHeadings s),
             hasBox (headingBoxDef h),
             isJust (hsRuleBefore h) || isJust (hsRuleAfter h)
           ]
  ]
  where
    headingKey l k = styleKeys ["headings", T.pack (show l), k]
    -- the rule the style writes, or else the key of the box it writes
    boxRulePath n d
      | isJust (psRuleBefore d) || isJust (psRuleAfter d) = firstWritten (paraKey n) (isJust (psRuleBefore d)) "rule-before" "rule-after"
      | otherwise = firstWritten (paraKey n) (isJust (psBackground d)) "background" "border"
    boxKeysOf d =
      [ ("background", isJust (psBackground d)),
        ("padding", isJust (psPadding d)),
        ("border", isJust (psBorder d)),
        ("border-width", isJust (psBorderWidth d)),
        ("border-style", isJust (psBorderStyle d)),
        ("border-sides", isJust (psBorderSides d)),
        ("border-radius", isJust (psBorderRadius d))
      ]
    writtenOtherKeys d =
      [ k
      | (k, written) <-
          [ ("based-on", isJust (psBasedOn d)),
            ("line-breaks", isJust (psLineBreaks d)),
            ("space-between", isJust (psSpaceBetween d) || isJust (psSpaceBetweenDim d)),
            ("number-title-separator", isJust (psNumberTitleSeparator d)),
            ("title-format", isJust (psTitleFormat d)),
            ("line-number-interval", isJust (psLineNumberInterval d)),
            ("indent", isJust (psIndent d)),
            ("first-line-indent", isJust (psFirstLineIndent d)),
            ("regex-styles", isJust (psRegexStyles d)),
            ("aki-set", isJust (psAkiSet d)),
            ("kerning", isJust (psKerning d)),
            ("tracking", isJust (psTracking d)),
            ("proportional-metrics", isJust (psProportional d)),
            ("baseline-shift", isJust (psBaselineShift d)),
            ("align", isJust (psAlign d)),
            ("space-before", isJust (psSpaceBefore d) || isJust (psSpaceBeforeDim d)),
            ("space-after", isJust (psSpaceAfter d) || isJust (psSpaceAfterDim d)),
            ("end-indent", isJust (psEndIndent d)),
            ("keep-with-next", isJust (psKeepWithNext d)),
            ("keep-all-lines", isJust (psKeepAllLines d)),
            ("keep-first-lines", isJust (psKeepFirstLines d)),
            ("keep-last-lines", isJust (psKeepLastLines d)),
            ("page-break", isJust (psPageBreak d)),
            ("line-adjustment", isJust (psLineAdjustment d)),
            ("stretch-limit", isJust (psStretchLimit d)),
            ("shrink-order", isJust (psShrinkOrder d)),
            ("stretch-order", isJust (psStretchOrder d)),
            ("next-style", isJust (psNextStyle d)),
            ("initial-style", isJust (psInitialStyle d)),
            ("opening-indent", isJust (psOpeningIndent d)),
            ("drop-lines", isJust (psDropLines d)),
            ("drop-gap", isJust (psDropGap d)),
            ("fit-characters", isJust (psFitCharacters d))
          ],
        written
      ]

{- | Paragraph rules (golem-driver ADR 0027): not on caption, sidenote and
code (G03144); with a grid, a length left by the indents greater than 0
(G03143) (root ADR 0547).
-}
ruleStyleChecks :: Style -> [(Text, Text, [Scope], Text)]
ruleStyleChecks s =
  [ (code, n, path, m)
  | (code, n, path, m) <-
      [ ("G03144", n, rulePath n d, "段落スタイル " <> n <> " には rule-before と rule-after を書けません")
      | (n, d) <- Map.toList (stParaStyles s),
        n `elem` ["caption", "sidenote", "table", "code"],
        isJust (psRuleBefore d) || isJust (psRuleAfter d)
      ]
        <> case stPage s >>= pageGrid of
          Just Grid {gridFontSize = Abs fs, gridCharacters = chars} ->
            [ ("G03143", n, maybe (paraKey n "rule-before") (rulePath n) (Map.lookup n (stParaStyles s)), "段落スタイル " <> n <> " の罫線の長さが 0 以下です。start-indent と end-indent を狭めてください")
            | n <- Map.keys (stParaStyles s),
              Just d <- [paraStyle s (Just n)],
              let size = maybe fs (dimToSp fs) (psSize d),
              Just r <- [join (psRuleBefore d), join (psRuleAfter d)],
              isNothing (rsLength r),
              fromIntegral chars * fs - dimToSp size (rsStartIndent r) - maybe 0 (dimToSp size) (rsEndIndent r) <= 0
            ]
          _ -> []
  ]
  where
    -- the rule written first of rule-before and rule-after
    rulePath n d = firstWritten (paraKey n) (isJust (psRuleBefore d)) "rule-before" "rule-after"

{- | G03008: font roles named outside [fonts] must exist (golem-driver ADR
0003, 0004; docs/adr ADR 0005); the role code of the styles code may be
missing: the body role sets code (golem-driver ADR 0017).
-}
fontRoleChecks :: Style -> [(Text, Text, [Scope], Text)]
fontRoleChecks s =
  [("G03008", n, path, "style.toml にないフォントの役割です: " <> r) | (n, path, r) <- roles, Map.notMember r (stFonts s)]
  where
    roles =
      [("", styleKeys ["headings", T.pack (show l), "font"], f) | (l, HeadingStyle {hsFont = Just f}) <- Map.toList (stHeadings s)]
        <> [(n, charKey n "font", f) | (n, CharStyleDef {csFont = Just f}) <- Map.toList (stCharStyles s), (n, f) /= ("code", "code")]
        <> [(n, paraKey n "font", f) | (n, ParaStyleDef {psFont = Just f}) <- Map.toList (stParaStyles s), (n, f) /= ("code", "code")]

{- | G03013: based-on names an existing style without a cycle; body has
none; colours exist (docs/adr ADR 0005). @owner@ starts the message.
-}

{- | Validate declared paths and the graph for each target. The driver
also checks file identities after resolving them against the project.
-}
fontEmbeddingChecks :: Style -> [(Text, Text, [Scope], Text)]
fontEmbeddingChecks style =
  [ problem (role, side) ["allow"] "埋め込みの設定に対応するフォントファイルがありません"
  | (role, side, Nothing, _) <- entries
  ]
    <> [ problem (role, side) ["allow"] ("同じフォントファイルに異なる埋め込み許可があります: " <> T.pack file)
       | (role, side, Just file, policy) <- entries,
         Just policies <- [Map.lookup (identity file) byFile],
         any ((/= feAllow policy) . feAllow) policies
       ]
    <> [ problem (role, side) ["fallback", target] ("代替フォントの役割がありません: " <> next)
       | (role, side, _, policy) <- entries,
         (target, candidates) <- Map.toList (feFallback policy),
         next <- candidates,
         Map.notMember next roles
       ]
    <> [ problem (role, side) ["fallback", target] ("代替フォントの参照が循環しています: " <> role)
       | (role, side, _, policy) <- entries,
         (target, candidates) <- Map.toList (feFallback policy),
         any (reaches role side target Set.empty) candidates
       ]
  where
    roles = stFonts style
    entries =
      [ (role, side, file, policy)
      | (role, fr) <- Map.toAscList roles,
        (side, file, Just policy) <- fontEmbeddingSides fr
      ]
    identity file = fromRight file (normalizeRelative file)
    byFile = Map.fromListWith (<>) [(identity file, [policy]) | (_, _, Just file, policy) <- entries]
    reaches goal side target seen role
      | role == goal = True
      | role `Set.member` seen = False
      | Just fr <- Map.lookup role roles =
          let sameSide = [policy | (key, Just _, Just policy) <- fontEmbeddingSides fr, key == side]
              otherSide = [policy | (_, Just _, Just policy) <- fontEmbeddingSides fr]
              next = concatMap (Map.findWithDefault [] target . feFallback) (if null sameSide then otherSide else sameSide)
           in any (reaches goal side target (Set.insert role seen)) next
      | otherwise = False
    problem (role, side) keys message =
      ("G08124", role, styleKeys (["fonts", role, side <> "-embedding"] <> keys), message)

styleReferenceChecks :: Text -> Style -> [(Text, Text, [Scope], Text)]
styleReferenceChecks owner s =
  [(code, n, path, owner <> "スタイルの参照が不正です: " <> m) | (code, n, path, m) <- [("G03013", n, path, m) | (n, path, m) <- referenceChecks] <> basedOnChecks]
  where
    cs = stCharStyles s
    ps = stParaStyles s
    cyclic parent styles n = go [n] (Map.lookup n styles >>= parent n)
      where
        go seen = \case
          Nothing -> False
          Just m
            | m `elem` seen -> True
            | otherwise -> go (m : seen) (Map.lookup m styles >>= parent m)
    charCycle = [n | n <- Map.keys cs, cyclic (const csBasedOn) cs n]
    paraCycle = [n | n <- Map.keys ps, n /= "body", cyclic paraParent ps n]
    akiCycle = [n | n <- Map.keys (stAkiSets s), cyclic (const asBasedOn) (stAkiSets s) n]
    -- based-on in a cycle is G03147, a based-on body and code do not take G03148 (root ADR 0547)
    basedOnChecks =
      [("G03147", n, charKey n "based-on", "文字スタイルの based-on が循環しています: " <> T.intercalate ", " charCycle) | n <- charCycle]
        <> [("G03148", "body", paraKey "body" "based-on", "段落スタイル body には based-on を書けません") | Just ParaStyleDef {psBasedOn = Just _} <- [Map.lookup "body" ps]]
        -- code is not a base of other styles (golem-driver ADR 0017)
        <> [ ("G03148", n, paraKey n "based-on", "段落スタイル code は based-on に書けません。コードブロックの段落スタイルです: " <> n)
           | (n, ParaStyleDef {psBasedOn = Just "code"}) <- Map.toList ps,
             n /= "code"
           ]
        <> [("G03147", n, paraKey n "based-on", "段落スタイルの based-on が循環しています: " <> T.intercalate ", " paraCycle) | n <- paraCycle]
        <> [("G03147", "", styleKeys ["aki-sets", n, "based-on"], "アキ量のセットの based-on が循環しています: " <> T.intercalate ", " akiCycle) | n <- take 1 akiCycle]
    referenceChecks =
      let akiKnown n = n `elem` builtinAkiSetNames || Map.member n (stAkiSets s)
       in [ ("", styleKeys ["notes", k], "[notes] の " <> k <> " の文字スタイルがありません: " <> n)
          | -- the character styles of the marks of notes (docs/adr/0177)
            (k, Just n) <- [("mark-style", Just (stNotesMarkStyle s)), ("body-mark-style", stNotesBodyMarkStyle s)],
            Map.notMember n cs
          ]
            -- the paragraph styles of the bodies of notes and of the title of their list (docs/adr/0366)
            <> [ ("", styleKeys ["notes", k], "[notes] の " <> k <> " の段落スタイルがありません: " <> n)
               | (k, Just n) <- [("body-style", stNotesBodyStyle s), ("heading-style", stNotesHeadingStyle s)],
                 Map.notMember n ps
               ]
            <> [ ("", styleKeys ["notes", placement, key], "[notes." <> placement <> "] の " <> key <> " の段落スタイルがありません: " <> n)
               | (placement, key, Just n) <- [("footnote", "body-style", stFootnoteBodyStyle s), ("chapter-end", "body-style", stChapterEndBodyStyle s), ("chapter-end", "heading-style", stChapterEndHeadingStyle s)],
                 Map.notMember n ps
               ]
            -- the styles of [endnotes] (root ADR 0412)
            <> [ ("", styleKeys ["endnotes", k], "[endnotes] の " <> k <> " の文字スタイルがありません: " <> n)
               | (k, Just n) <- [("mark-style", Just (enMarkStyle (stEndnotes s))), ("body-mark-style", enBodyMarkStyle (stEndnotes s))],
                 Map.notMember n cs
               ]
            <> [ ("", styleKeys ["endnotes", k], "[endnotes] の " <> k <> " の段落スタイルがありません: " <> n)
               | (k, Just n) <- [("body-style", enBodyStyle (stEndnotes s)), ("heading-style", enHeadingStyle (stEndnotes s))],
                 Map.notMember n ps
               ]
            -- the character styles of the number and the title of the captions of figures (root ADR 0509)
            <> [ ("", styleKeys ["figures", k], "[figures] の " <> k <> " の文字スタイルがありません: " <> n)
               | (k, Just n) <- [("number-style", stFigureNumberStyle s), ("title-style", stFigureTitleStyle s)],
                 Map.notMember n cs
               ]
            <> [("", styleKeys ["lists", "marker-style"], "[lists] の marker-style の文字スタイルがありません: " <> n) | Just n <- [lsMarkerStyle (stLists s)], Map.notMember n cs]
            <> [("", styleKeys ["sidenotes", "marker-style"], "[sidenotes] の marker-style の文字スタイルがありません: " <> n) | Just n <- [stSidenotes s >>= snMarkerStyle], Map.notMember n cs]
            <> [("", styleKeys ["composition", "ruby", "reading-style"], "[composition.ruby] の reading-style の文字スタイルがありません: " <> n) | Just n <- [rdReadingStyle (compRuby (stComposition s))], Map.notMember n cs]
            -- the paragraph style of a text frame (root ADR 0438)
            <> [("", styleKeys ["frames", n, "paragraph-style"], "フレーム " <> n <> " の段落スタイルがありません: " <> p) | (n, FrameDef {frParagraphStyle = Just p}) <- Map.toList (stFrames s), Map.notMember p ps]
            <> [("", styleKeys ["masters", master, part, "character-style"], "マスター " <> master <> " の " <> part <> " の文字スタイルがありません: " <> name) | (master, def) <- Map.toList (stMasterDefs s), (part, Just name) <- [("running-head", mdRunningHead def >>= rhCharacterStyle), ("folio", mdFolioCharacterStyle def)], Map.notMember name cs]
            <> [ (n, charKey n "based-on", "文字スタイル " <> n <> " の based-on がありません: " <> b)
               | (n, CharStyleDef {csBasedOn = Just b}) <- Map.toList cs,
                 Map.notMember b cs
               ]
            <> [ ("", styleKeys ["hidden-folio", "character-style"], "[hidden-folio] の文字スタイルがありません: " <> n)
               | Just n <- [hfCharacterStyle (stHiddenFolio s)],
                 Map.notMember n cs
               ]
            <> [(n, charKey n "color", "文字スタイル " <> n <> " の color のスウォッチがありません: " <> c) | (n, CharStyleDef {csColor = Just c}) <- Map.toList cs, Map.notMember c (stSwatches s)]
            <> [(n, charKey n "background", "文字スタイル " <> n <> " の background のスウォッチがありません: " <> c) | (n, CharStyleDef {csBackground = Just (Just c)}) <- Map.toList cs, Map.notMember c (stSwatches s)]
            -- the swatches of the underline and the strikethrough (docs/adr/0270)
            <> [ (n, styleKeys ["character-styles", n, k, "color"], "文字スタイル " <> n <> " の " <> k <> " の color のスウォッチがありません: " <> c)
               | (n, d) <- Map.toList cs,
                 (k, Just (Just DecorationSpec {dsColor = Just c})) <- [("underline", csUnderline d), ("strikethrough", csStrikethrough d)],
                 Map.notMember c (stSwatches s)
               ]
            <> [ (n, paraKey n "based-on", "段落スタイル " <> n <> " の based-on がありません: " <> b)
               | (n, ParaStyleDef {psBasedOn = Just b}) <- Map.toList ps,
                 n `notElem` ["body", "code"],
                 Map.notMember b ps
               ]
            -- the styles next-style and initial-style name (docs/adr/0374)
            <> [ (n, paraKey n "next-style", "段落スタイル " <> n <> " の next-style の段落スタイルがありません: " <> x)
               | (n, ParaStyleDef {psNextStyle = Just x}) <- Map.toList ps,
                 Map.notMember x ps
               ]
            <> [ (n, paraKey n "initial-style", "段落スタイル " <> n <> " の initial-style の文字スタイルがありません: " <> x)
               | (n, ParaStyleDef {psInitialStyle = Just x}) <- Map.toList ps,
                 Map.notMember x cs
               ]
            -- the swatch of a background (golem-driver ADR 0017)
            <> [(n, paraKey n "background", "段落スタイル " <> n <> " の background のスウォッチがありません: " <> c) | (n, ParaStyleDef {psBackground = Just (Just c)}) <- Map.toList ps, Map.notMember c (stSwatches s)]
            <> [(n, paraKey n "border", "段落スタイル " <> n <> " の border のスウォッチがありません: " <> c) | (n, ParaStyleDef {psBorder = Just (Just c)}) <- Map.toList ps, Map.notMember c (stSwatches s)]
            -- the swatches of the box of a heading (root ADR 0720)
            <> [ ("", styleKeys ["headings", T.pack (show l), k], "見出し " <> T.pack (show l) <> " の " <> k <> " のスウォッチがありません: " <> c)
               | (l, h) <- Map.toList (stHeadings s),
                 (k, Just (Just c)) <- [("background", hsBackground h), ("border", hsBorder h)],
                 Map.notMember c (stSwatches s)
               ]
            <> [("", styleKeys ["figures", "color"], "[figures] の color のスウォッチがありません: " <> c) | Just c <- [stFigureColor s], Map.notMember c (stSwatches s)]
            -- the swatch of a rule (golem-driver ADR 0028)
            <> [("", styleKeys ["notes", "rule", "color"], "[notes.rule] の color のスウォッチがありません: " <> c) | Just RuleSpec {rsColor = Just c} <- [stNotesRule s], Map.notMember c (stSwatches s)]
            -- the swatch of a line style (root ADR 0525)
            <> [("", styleKeys ["line-styles", n, "color"], "線のスタイル " <> n <> " の color のスウォッチがありません: " <> c) | (n, LineStyleDef {lsdColor = Just c}) <- Map.toList (stLineStyles s), Map.notMember c (stSwatches s)]
            -- the swatch of a rule of a table style (root ADR 0526)
            <> [ ("", styleKeys ["table-styles", n, k, "color"], "表のスタイル " <> n <> " の " <> k <> " の color のスウォッチがありません: " <> c)
               | (n, TableStyleDef rs) <- Map.toList (stTableStyles s),
                 (k, TableRuleLine LineStyleDef {lsdColor = Just c}) <- Map.toList rs,
                 Map.notMember c (stSwatches s)
               ]
            <> [ (n, styleKeys ["paragraph-styles", n, k, "color"], "段落スタイル " <> n <> " の罫線の color のスウォッチがありません: " <> c)
               | (n, d) <- Map.toList ps,
                 (k, Just (Just RuleSpec {rsColor = Just c})) <- [("rule-before", psRuleBefore d), ("rule-after", psRuleAfter d)],
                 Map.notMember c (stSwatches s)
               ]
            <> [ ("", styleKeys ["headings", T.pack (show l), k, "color"], "見出し " <> T.pack (show l) <> " の罫線の color のスウォッチがありません: " <> c)
               | (l, h) <- Map.toList (stHeadings s),
                 (k, Just RuleSpec {rsColor = Just c}) <- [("rule-before", hsRuleBefore h), ("rule-after", hsRuleAfter h)],
                 Map.notMember c (stSwatches s)
               ]
            -- the swatches of [code] and [code.colors] (golem-driver ADR 0023)
            <> [("", ScopeKey "code" : path, "[code] の " <> k <> " のスウォッチがありません: " <> c) | (k, path, c) <- codeSwatches, Map.notMember c (stSwatches s)]
            -- aki sets: aki-set and based-on name a set, without a cycle (docs/adr ADR 0019)
            <> [ (n, paraKey n "aki-set", "段落スタイル " <> n <> " の aki-set のアキ量のセットがありません: " <> a)
               | (n, ParaStyleDef {psAkiSet = Just a}) <- Map.toList ps,
                 not (akiKnown a)
               ]
            <> [ ("", styleKeys ["aki-sets", n, "based-on"], "アキ量のセット " <> n <> " の based-on がありません: " <> b)
               | (n, AkiSetDef {asBasedOn = Just b}) <- Map.toList (stAkiSets s),
                 not (akiKnown b)
               ]
    codeSwatches =
      let c = stCode s
       in [(k, [ScopeKey k], v) | (k, Just v) <- [("line-number-color", cdLineNumberColor c), ("highlight", cdHighlight c), ("added", cdAdded c), ("removed", cdRemoved c)]]
            <> [("colors." <> k, styleKeys ["colors", k], v) | (k, v) <- Map.toList (cdColors c)]

-- | The checks of the regex styles of the paragraph styles (docs/adr ADR 0014).
regexStyleChecks :: Text -> Style -> [(Text, Text, [Scope], Text)]
regexStyleChecks owner s =
  [(code, n, path, m) | (n, ParaStyleDef {psRegexStyles = Just rs}) <- Map.toList (stParaStyles s), (i, r) <- zip [0 ..] rs, (code, path, m) <- regexStyleErrors owner s n i r]

-- | G03011: a paragraph style no larger than the grid (docs/adr ADR 0005).
paraSizeChecks :: Style -> [(Text, Text, [Scope], Text)]
paraSizeChecks s =
  [("G03011", n, paraKey n "size", "段落スタイルの文字の大きさが版面の文字の大きさを超えます: " <> n) | n <- sizeChecks]
  where
    sizeChecks = case stPage s >>= pageGrid of
      Just Grid {gridFontSize = Abs fs} ->
        [ n
        | n <- Map.keys (stParaStyles s),
          Just ParaStyleDef {psSize = Just d} <- [paraStyle s (Just n)],
          dimToSp fs d > fs
        ]
      _ -> []

{- | G03012: the first line inside the type area: indent +
first-line-indent >= 0 (docs/adr ADR 0006); zw and absolute lengths
together only with a grid.
-}
firstLineIndentChecks :: Style -> [(Text, Text, [Scope], Text)]
firstLineIndentChecks s =
  [("G03012", n, path, "段落の最初の行が版面の外に出ます。indent と first-line-indent の和を 0 以上にしてください: " <> n) | (n, path) <- indentChecks]
  where
    indentChecks =
      let gridSize = case stPage s >>= pageGrid of
            Just Grid {gridFontSize = Abs fs} -> Just fs
            _ -> Nothing
          negative d = case (psIndent d, psFirstLineIndent d) of
            (Just (Zw a), Just (Zw b)) -> a + b < 0
            (Just (Abs a), Just (Abs b)) -> a + b < 0
            (Just a, Just b) | Just fs <- gridSize -> let size = maybe fs (dimToSp fs) (psSize d) in dimToSp size a + dimToSp size b < 0
            _ -> False
          written n = maybe False (isJust . psFirstLineIndent) (Map.lookup n (stParaStyles s))
       in [(n, firstWritten (paraKey n) (written n) "first-line-indent" "indent") | n <- Map.keys (stParaStyles s), Just d <- [paraStyle s (Just n)], negative d]

-- | G03021: optical kerning is a v2 item (docs/adr/0020).
opticalKerningChecks :: Style -> [(Text, Text, [Scope], Text)]
opticalKerningChecks s =
  [("G03021", n, styleKeys [kind, n, "kerning"], "v1 ではオプティカルカーニングを使えません（" <> word <> " " <> n <> " の kerning）") | (kind, word, n) <- opticals]
  where
    opticals =
      [("character-styles", "文字スタイル", n) | (n, CharStyleDef {csKerning = Just KernOptical}) <- Map.toList (stCharStyles s)]
        <> [("paragraph-styles", "段落スタイル", n) | (n, ParaStyleDef {psKerning = Just KernOptical}) <- Map.toList (stParaStyles s)]

-- | G03118: the spine is beside the lines only in horizontal writing (docs/adr/0189); G03144 in single-page mode (root ADR 0547).
spineAlignChecks :: Style -> [(Text, Text, [Scope], Text)]
spineAlignChecks s =
  [ (if singlePage s then "G03144" else "G03118", n, paraKey n "align", if singlePage s then "左右固定モードでは、段落スタイル " <> n <> " の align に " <> v <> " を書けません。left、right、center などを使います" else "縦組みの本では、段落スタイル " <> n <> " の align に " <> v <> " を書けません。ノドと小口は横組みの本でだけ使えます")
  | singlePage s || maybe False pageVertical (stPage s),
    (n, ParaStyleDef {psAlign = Just a}) <- Map.toList (stParaStyles s),
    (v, a') <- [("towards-spine", ParaTowardsSpine), ("away-from-spine", ParaAwayFromSpine)],
    a == a'
  ]

-- | Constraints independent of the body or whether a master is used.

{- | The checks of the text frames (root ADR 0438), each cause its own
code: both or neither of the rectangle and the path (G03285), only some
of the keys of the rectangle (G03286), a path with a subpath that is not
closed (G03287), and a name in the frames of a master page that
[frames] does not have (G03289). x-from inside and outside of the
single-page mode (G03288) is in 'singlePageChecks'. A frame with both text
and image is G03315 at its image (root ADR 0527), and one with markup and
either of the two G03436 at its markup (root ADR 0809).
-}
frameChecks :: Style -> [(Text, Text, [Scope], Text)]
frameChecks s =
  concat
    [ let rect = [k | (k, Just _) <- [("x", frX f), ("y", frY f <|> frYBaseline f), ("width", frWidth f), ("height", frHeight f)]]
       in case (frPath f, rect) of
            _ | Just why <- frameBaselineProblem s f -> [("G03339", fromMaybe "body" (frParagraphStyle f), styleKeys ["frames", n, "y-baseline"], "フレーム " <> n <> " の y-baseline は、" <> why)]
            (Just _, _ : _) -> [("G03285", "", styleKeys ["frames", n, "path"], "フレーム " <> n <> " は矩形のキー（x、y、width、height）と path の両方を持っています。どちらか一方を書きます")]
            (Nothing, []) -> [("G03285", "", styleKeys ["frames", n], "フレーム " <> n <> " は矩形のキー（x、y、width、height）も path も持っていません。どちらか一方を書きます")]
            (Nothing, ks)
              | length ks < 4 -> [("G03286", "", styleKeys ["frames", n], "フレーム " <> n <> " の矩形のキーが足りません: " <> T.intercalate "、" [k | k <- ["x", "y", "width", "height"], k `notElem` ks])]
            (Just p, [])
              | not (all subClosed (pathSubPaths p)) -> [("G03287", "", styleKeys ["frames", n, "path"], "フレーム " <> n <> " の path に閉じていない部分パスがあります。部分パスを Z で閉じます")]
            _ -> []
    | (n, f) <- Map.toList (stFrames s)
    ]
    <> [ ("G03289", "", styleKeys ["masters", m, "frames"], "マスター " <> m <> " の frames に、[frames] にないフレームの名前があります: " <> n)
       | (m, md) <- Map.toList (stMasterDefs s),
         n <- mdFrames md,
         Map.notMember n (stFrames s)
       ]
    <> [ ("G03315", "", styleKeys ["frames", n, "image"], "フレーム " <> n <> " は text と image の両方を持っています。中身は文字か画像のどちらか一方です")
       | (n, f) <- Map.toList (stFrames s),
         isJust (frText f),
         isJust (frImage f)
       ]
    <> [ ("G03436", "", styleKeys ["frames", n, "markup"], "フレーム " <> n <> " は markup と " <> other <> " の両方を持っています。中身はどれか一つです")
       | (n, f) <- Map.toList (stFrames s),
         isJust (frMarkup f),
         (other, True) <- take 1 (filter snd [("text", isJust (frText f)), ("image", isJust (frImage f))])
       ]

-- | G03399: a set of columns of [column-sets] without columns, at its table (root ADR 0717).
columnSetChecks :: Style -> [(Text, Text, [Scope], Text)]
columnSetChecks s =
  [ ("G03399", "", styleKeys ["column-sets", n], "[column-sets] の段組みに columns がありません: " <> n)
  | (n, cs) <- Map.toList (stColumnSets s),
    cssColumns cs == 0
  ]

{- | The checks of [frame-links] (root ADR 0674), each at its value: a
name of a link or its next that [frames] does not have (G03390), a link
whose nexts lead back to it, itself included (G03391), a frame that is the
next of two links (G03392, at the later one), a next that a master page
also puts by itself (G03393) and a page offset other than 0 and 1 (G03394).
-}
frameLinkChecks :: Style -> [(Text, Text, [Scope], Text)]
frameLinkChecks s =
  [ ("G03390", "", styleKeys ["frame-links", n], "frame-links の名前のフレームが [frames] にありません: " <> n)
  | n <- Map.keys links,
    Map.notMember n (stFrames s)
  ]
    <> [ ("G03390", "", styleKeys ["frame-links", n], "frame-links." <> n <> " に next を書きます")
       | (n, l) <- Map.toList links,
         T.null (flNext l)
       ]
    <> [ ("G03390", "", styleKeys ["frame-links", n, "next"], "frame-links." <> n <> " の next のフレームが [frames] にありません: " <> flNext l)
       | (n, l) <- Map.toList links,
         not (T.null (flNext l)),
         Map.notMember (flNext l) (stFrames s)
       ]
    <> [ ("G03391", "", styleKeys ["frame-links", n, "next"], "frame-links." <> n <> " の next をたどると、フレーム " <> n <> " に戻ります")
       | n <- Map.keys links,
         n `elem` drop 1 (chainFrom n)
       ]
    <> [ ("G03392", "", styleKeys ["frame-links", n, "next"], "フレーム " <> flNext l <> " は、frame-links." <> earlier <> " と frame-links." <> n <> " の二つの next です")
       | (n, l) <- Map.toList links,
         earlier : _ <- [[m | (m, l') <- Map.toList links, m < n, flNext l' == flNext l]]
       ]
    <> [ ("G03393", "", styleKeys ["frame-links", n, "next"], "frame-links." <> n <> " の next のフレーム " <> flNext l <> " を、マスター " <> m <> " も単独で置きます")
       | (n, l) <- Map.toList links,
         (m, md) <- Map.toList (stMasterDefs s),
         flNext l `elem` mdFrames md || Just (flNext l) == mdBodyFrame md
       ]
    <> [ ("G03394", "", styleKeys ["frame-links", n, "page-offset"], "frame-links." <> n <> " の page-offset は 0 か 1 です: " <> T.pack (show (flPageOffset l)))
       | (n, l) <- Map.toList links,
         flPageOffset l `notElem` [0, 1]
       ]
  where
    links = stFrameLinks s
    -- the names from n along the nexts, each once
    chainFrom = go []
      where
        go seen n
          | n `elem` seen = [n]
          | otherwise = n : maybe [] (go (n : seen) . flNext) (Map.lookup n links)

-- | The permitted shapes, content and top edge of a first-baseline frame (root ADR 0562).
frameBaselineProblem :: Style -> FrameDef -> Maybe Text
frameBaselineProblem s f = do
  position <- frYBaseline f
  let vertical = maybe (maybe False pageVertical (stPage s)) (== "vertical") (frWritingMode f)
  if vertical || isJust (frPath f) || isJust (frImage f)
    then Just "横組みの矩形テキストフレームだけに指定できます"
    else do
      Abs gridSize <- gridFontSize <$> (stPage s >>= pageGrid)
      let size = maybe gridSize (dimToSp gridSize) (paraStyle s (Just (fromMaybe "body" (frParagraphStyle f))) >>= psSize)
      if frameBaselineTop size position < 0
        then Just "仕上がりの上端より上にフレームの上端を置きます"
        else Nothing

{- | The checks of the parents and the master frames of the master pages
(root ADR 0530), each at the value of its key, for each master page as
written: a based-on that names no master page (G03316), each based-on of
a cycle of based-on (G03317), a body-frame not in the frames of its master
page with those it takes over (G03318), and what is wrong with the frame
of the body-frame ('masterFrameProblems').
-}
masterChecks :: Style -> [(Text, Text, [Scope], Text)]
masterChecks s =
  [ ("G03316", "", styleKeys ["masters", m, "based-on"], "マスター " <> m <> " の based-on のマスターページがありません: " <> p)
  | (m, md) <- Map.toList (stMasterDefs s),
    Just p <- [mdBasedOn md],
    Map.notMember p (stMasterDefs s)
  ]
    <> [ ("G03317", "", styleKeys ["masters", m, "based-on"], "マスター " <> m <> " の based-on をたどると、マスター " <> m <> " に戻ります")
       | m <- basedOnCycles (stMasterDefs s)
       ]
    <> concat
      [ if name `elem` maybe [] mdFrames (Map.lookup m (stMasters s))
          then [(code, "", styleKeys ["masters", m, "body-frame"], "マスター " <> m <> " の body-frame " <> name <> " は、" <> reason) | (code, reason) <- masterFrameProblems s name]
          else [("G03318", "", styleKeys ["masters", m, "body-frame"], "マスター " <> m <> " の body-frame が、そのマスターページの frames にありません: " <> name)]
      | (m, md) <- Map.toList (stMasterDefs s),
        Just name <- [mdBodyFrame md]
      ]

{- | What is wrong with a frame as the master frame of a page (root ADR
0530), each with its code and a reason: a frame that is not a rectangle
(G03320), one whose measure is not that of the type area, the columns and
their gaps of [page.grid] (G03321), one with text, markup or an image (G03322,
root ADR 0527, root ADR 0809), and one
shorter across the lines than the font size of [page.grid] (G03323). The
lengths are in the size of the paragraph style of the frame, as the
frame is drawn. A frame [frames] does not have, or of a shape that is
wrong (G03285, G03286), has none; without [page.grid] or its font size as
an absolute length (G07001, G07155), the lengths are not compared.
-}
masterFrameProblems :: Style -> Text -> [(Text, Text)]
masterFrameProblems s name = case Map.lookup name (stFrames s) of
  Nothing -> []
  Just f | isJust (frYBaseline f) -> [("G03339", "本文を流す body-frame に y-baseline は使えません")]
  Just f -> case frameShape f of
    Nothing -> []
    Just (FramePath _) -> [("G03320", "矩形のフレームではありません。マスターフレームには x、y、width、height で矩形を書きます")] <> textProblem f
    Just (FrameRect _ _ w h) -> lengthProblems f w h <> textProblem f
  where
    textProblem f = [("G03322", "マスターフレームには本文だけを流すので、text も markup も image も書けません") | isJust (frText f) || isJust (frMarkup f) || isJust (frImage f)]
    lengthProblems f w h = case (stPage s, stPage s >>= pageGrid) of
      (Just page, Just g@Grid {gridFontSize = Abs fs})
        | fs > 0 ->
            let size = maybe fs (dimToSp fs) (paraStyle s (Just (fromMaybe "body" (frParagraphStyle f))) >>= psSize)
                (measure, across) = if pageVertical page then (dimToSp size h, dimToSp size w) else (dimToSp size w, dimToSp size h)
                typeMeasure = typeAreaMeasure fs g
             in [("G03321", "行長の向きの長さ（" <> L.mmText measure <> "）が、版面の行長（" <> L.mmText typeMeasure <> "）と違います") | abs (unSp measure - unSp typeMeasure) >= 1858]
                  <> [("G03323", "行の進む向きの長さ（" <> L.mmText across <> "）が、文字の大きさ（" <> L.mmText fs <> "）より短くなっています") | across < fs]
      _ -> []

{- | The measure of the type area along the lines (root ADR 0530): the
columns and the gaps between them, each column of its characters, the
last as large as the font size (root ADR 0380).
-}
typeAreaMeasure :: Sp -> Grid -> Sp
typeAreaMeasure fs g =
  let n = toInteger (gridCharacters g)
      cols = toInteger (gridColumns g)
      cell = maybe fs (dimToSp fs) (gridCharacterAdvance g)
      column = cell * fromInteger (n - 1) + fs
      gap = maybe 0 (dimToSp fs) (gridColumnGap g)
   in fromInteger cols * column + fromInteger (max 0 (cols - 1)) * gap

{- | The body-frame of the chapters of the manifest (root ADR 0530), at
the top of the manifest @fid@, for each chapter with one: each chapter
by its path, its master page as the manifest names it, and its
body-frame. The frame must be in the frames of the master page its file
has by the manifest (the one it names, else body, else the first by
name; G03319), and fit as a master frame ('masterFrameProblems').
-}
manifestBodyFrameDiagnostics :: FileId -> Style -> [(Text, Maybe Text, Text)] -> [Diagnostic]
manifestBodyFrameDiagnostics fid s chapters =
  concat
    [ case master of
        Just (_, md)
          | name `elem` mdFrames md ->
              [diagnostic code Error at ("章 " <> path <> " の body-frame " <> name <> " は、" <> reason) | (code, reason) <- masterFrameProblems s name]
        _ -> [diagnostic "G03319" Error at ("章 " <> path <> " の body-frame が、そのファイルのマスターページ" <> maybe "" ((" " <>) . fst) master <> " の frames にありません: " <> name)]
    | (path, named, name) <- chapters,
      let master = (named >>= \m -> (m,) <$> Map.lookup m masters) <|> (("body",) <$> Map.lookup "body" masters) <|> Map.lookupMin masters
    ]
  where
    masters = stMasters s
    at = mkSpan fid 0 0

-- | G03352 at [page.die] of a book without [production] (root ADR 0843).
pageDieDiagnostics :: FileId -> Text -> Style -> [Diagnostic]
pageDieDiagnostics fid src s = [diagnostic "G03352" Error (styleSpanAt fid src (styleKeys ["page", "die"])) why | Just why <- [dieProductionProblem s]]

{- | The checks of the line styles and the paths (root ADR 0525), each
cause its own code, each for every place it is at: a path of [paths]
without the key path (G03309), a name in the paths of a master page that
[paths] does not have (G03310), a line-style that [line-styles] does not
have, at each value (G03311), and a subpath of no length of a path of
[paths] or of a frame, for each subpath (G03312). G03313, a warning, is
'pathStyleWarnings'.
-}
pathChecks :: Style -> [(Text, Text, [Scope], Text)]
pathChecks s =
  [ ("G03309", "", styleKeys ["paths", n], "パス " <> n <> " に path がありません")
  | (n, PathDef {pdPath = Nothing}) <- Map.toList (stPaths s)
  ]
    <> [ ("G03310", "", styleKeys ["masters", m, "paths"], "マスター " <> m <> " の paths に、[paths] にないパスの名前があります: " <> n)
       | (m, md) <- Map.toList (stMasterDefs s),
         n <- mdPaths md,
         Map.notMember n (stPaths s)
       ]
    <> [ ("G03311", "", styleKeys [kind, n, "line-style"], "[line-styles] にない線のスタイルの名前です: " <> ls <> "（" <> kind <> "." <> n <> ".line-style）")
       | (kind, n, Just ls) <- [("frames", n, frLineStyle f) | (n, f) <- Map.toList (stFrames s)] <> [("paths", n, pdLineStyle p) | (n, p) <- Map.toList (stPaths s)],
         Map.notMember ls (stLineStyles s)
       ]
    -- a rule of a table style by a name [line-styles] does not have (root ADR 0526)
    <> [ ("G03311", "", styleKeys ["table-styles", n, k], "[line-styles] にない線のスタイルの名前です: " <> ls <> "（table-styles." <> n <> "." <> k <> "）")
       | (n, TableStyleDef rs) <- Map.toList (stTableStyles s),
         k <- tableRuleKeys,
         Just (TableRuleNamed ls) <- [Map.lookup k rs],
         Map.notMember ls (stLineStyles s)
       ]
    -- [tables] table-style of a table style that is not there, once (root ADR 0526)
    <> [ ("G03314", "", styleKeys ["tables", "table-style"], "[tables] の table-style の表のスタイルがありません: " <> n)
       | Just n <- [stTableStyle s],
         n /= "default",
         Map.notMember n (stTableStyles s)
       ]
    <> [ ("G03312", "", styleKeys [kind, n, "path"], "パスに長さが 0 の部分パスがあります（" <> kind <> "." <> n <> ".path の " <> T.pack (show i) <> " 番目の部分パス）")
       | (kind, n, Just (Path subs)) <- [("paths", n, pdPath p) | (n, p) <- Map.toList (stPaths s)] <> [("frames", n, frPath f) | (n, f) <- Map.toList (stFrames s)],
         (i, sub) <- zip [1 :: Int ..] subs,
         zeroLength sub
       ]

-- | Named fills and the colours of their stops (root ADR 0576).
gradientChecks :: Style -> [(Text, Text, [Scope], Text)]
gradientChecks s =
  [ ("G03146", n, styleKeys ["gradients", n], "グラデーションの名前は英小文字で始まり、英小文字、数字、- だけからなります: " <> n)
  | n <- Map.keys (stGradients s),
    not (validStyleName n)
  ]
    <> [ ("G03013", n, styleKeys ["gradients", n, "stops"] <> [ScopeIndex i, ScopeKey "color"], "停止点のスウォッチがありません: " <> name)
       | (n, gradient) <- Map.toAscList (stGradients s),
         (i, (_, name)) <- zip [0 ..] (toList (gradientStops gradient)),
         Map.notMember name (stSwatches s)
       ]
    <> [ ("G03435", n, styleKeys ["gradients", n, "stops"], message <> ": " <> n)
       | (n, gradient) <- Map.toAscList (stGradients s),
         all (\(_, name) -> Map.member name (stSwatches s)) (gradientStops gradient),
         Just message <- [gradientInkIssue s gradient]
       ]
    <> [ (code, n, styleKeys ["paths", n, "fill"], message)
       | (n, p) <- Map.toAscList (stPaths s),
         Just name <- [pdFillName p],
         (code, message) <-
           [("G03013", "グラデーションの名前がありません: " <> name) | isNothing (pdGradient p)]
             <> [("G03169", "グラデーションで塗るパスはすべての部分パスを Z で閉じます") | Just (Path subs) <- [pdPath p], null subs || not (all subClosed subs)]
       ]

-- | Anchor indices and handles, then the anchor references of rectangular frames (root ADR 0571).
pathAnchorChecks :: Style -> [(Text, Text, [Scope], Text)]
pathAnchorChecks s =
  [ (code, "", styleKeys ["paths", path, "anchors", name] <> scope, message)
  | (path, p) <- Map.toList (stPaths s),
    AnchorIssue name scope code message <- pdAnchorIssues p
  ]
    <> concat
      [ let at key = styleKeys ["frames", name, "position-anchor", key]
         in case Map.lookup p (stPaths s) of
              Nothing -> [("G03325", "", at "path", "フレームの position-anchor が参照するパスがありません: " <> p)]
              Just pd
                | isJust (pdPath pd),
                  Map.notMember a (pdAnchors pd),
                  not (any (hasAnchorName a) (pdAnchorIssues pd)) ->
                    [("G03326", "", at "point", "フレームの position-anchor が参照するアンカーポイントがありません: " <> a)]
              _ -> []
      | (name, f) <- Map.toList (stFrames s),
        Just (FramePositionAnchor p a) <- [frPositionAnchor f],
        Just FrameRect {} <- [frameShape f]
      ]
  where
    hasAnchorName name (AnchorIssue issueName _ _ _) = name == issueName

{- | G03313 (root ADR 0525): a warning for each name in the paths of a
master page whose path has no line-style, which draws nothing; once for
each master page and name.
-}
pathStyleWarnings :: FileId -> Text -> Style -> [Diagnostic]
pathStyleWarnings fid src s =
  [ diagnostic "G03313" Warning (styleSpanAt fid src (styleKeys ["masters", m, "paths"])) ("マスター " <> m <> " の paths のパスに line-style がなく、何も描きません: " <> n)
  | (m, md) <- Map.toList (stMasterDefs s),
    n <- nub (mdPaths md),
    Just PathDef {pdLineStyle = Nothing, pdGradient = Nothing} <- [Map.lookup n (stPaths s)]
  ]
    <> frameLinkWarnings fid src s

{- | G03400 (root ADR 0709): a warning for each continuation frame in
[frame-links] whose paragraph-style or writing-mode differs from the
first frame of its thread; once per continuation frame.
-}
frameLinkWarnings :: FileId -> Text -> Style -> [Diagnostic]
frameLinkWarnings fid src s =
  [ diagnostic
      "G03400"
      Warning
      (styleSpanAt fid src (styleKeys ["frames", contName]))
      ( "続きのフレーム "
          <> contName
          <> " の paragraph-style や writing-mode は使われません（最初のフレーム "
          <> firstName
          <> " の指定で組みます）"
      )
  | firstName <- Map.keys links,
    firstName `Set.notMember` nextNames,
    Just firstDef <- [Map.lookup firstName (stFrames s)],
    contName <- drop 1 (chainFrom firstName),
    Just contDef <- [Map.lookup contName (stFrames s)],
    effectivePara contDef /= effectivePara firstDef || effectiveVertical contDef /= effectiveVertical firstDef
  ]
  where
    links = stFrameLinks s
    nextNames = Set.fromList (map flNext (Map.elems links))
    bookVertical = maybe False pageVertical (stPage s)
    effectivePara f = fromMaybe "body" (frParagraphStyle f)
    effectiveVertical f = maybe bookVertical (== "vertical") (frWritingMode f)
    chainFrom = go []
      where
        go seen n
          | n `elem` seen = []
          | otherwise = n : maybe [] (go (n : seen) . flNext) (Map.lookup n links)

-- | Warn (G08804) on unsupported keys or error on justified/distributed align in [paragraph-styles.display-math] (root ADR 0640).
displayMathStyleWarnings :: FileId -> Text -> [Diagnostic]
displayMathStyleWarnings fid src = case Toml.parse src of
  Left _ -> []
  Right (MkTable top) -> case Map.lookup "paragraph-styles" top of
    Just (_, Table' _ (MkTable pstyles))
      | Just (_, Table' _ (MkTable m)) <- Map.lookup "display-math" pstyles ->
          [ diagnostic "G08804" Warning (styleSpanAt fid src (styleKeys ["paragraph-styles", "display-math", k])) ("display-math 段落スタイルではこの欄は適用されません: " <> k)
          | k <- Map.keys m,
            k `notElem` supportedKeys
          ]
            <> [ diagnostic "G08804" Error (styleSpanAt fid src (styleKeys ["paragraph-styles", "display-math", "align"])) ("display-math 段落スタイルの align に両端揃えや distributed は使えません: " <> a)
               | Just (_, Text' _ a) <- [Map.lookup "align" m],
                 a `elem` ["left-justified", "center-justified", "right-justified", "justified", "distributed"]
               ]
    _ -> []
  where
    supportedKeys =
      [ "based-on",
        "space-before",
        "space-after",
        "space-between",
        "rule-before",
        "rule-after",
        "size",
        "align",
        "indent",
        "end-indent",
        "keep-with-next",
        "page-break",
        "background",
        "padding",
        "border",
        "border-width",
        "border-style",
        "border-sides",
        "border-radius"
      ]

{- | The outlines of figures that cannot be read or are not closed
(root ADR 0464): G03300 at the path of each.
-}
outlineChecks :: Style -> [(Text, Text, [Scope], Text)]
outlineChecks s =
  [ ("G03300", "", styleKeys ["outlines", n, "path"], "輪郭 " <> n <> " のパスを読めません: " <> reason)
  | (n, o) <- Map.toList (stOutlines s),
    Just reason <- [either Just outlineProblem (olPath o)]
  ]

singlePageChecks :: Style -> [(Text, Text, [Scope], Text)]
singlePageChecks s
  | not (singlePage s) = []
  | otherwise =
      [("G03144", "", styleKeys ["sidenotes", "side"], "左右固定モードの傍注には side = \"left\" または \"right\" を明記します") | Just sn <- [stSidenotes s], snSide sn == "outside"]
        <> [("G03144", "", styleKeys ["hidden-folio", "enabled"], "左右固定モードでは隠しノンブルを有効にできません") | hfEnabled (stHiddenFolio s)]
        <> [ ("G03018", "", styleKeys ["masters", name, kind, "position"], "左右固定モードでは柱とノンブルの inside と outside を使えません。left、right、center を使います（masters." <> name <> "." <> kind <> ".position）")
           | (name, md) <- Map.toList (stMasterDefs s),
             (kind, Just (PlaceAt pos)) <- [("running-head", rhPosition <$> mdRunningHead md), ("folio", fst <$> mdFolio md)],
             any (`T.isSuffixOf` pos) ["-inside", "-outside"]
           ]
        -- the x of a text frame from the spine or the fore-edge (root ADR 0438)
        <> [ ("G03288", "", styleKeys ["frames", n, "x-from"], "左右固定モードではフレームの x-from に inside と outside を使えません。left を使います（frames." <> n <> ".x-from）")
           | (n, f) <- Map.toList (stFrames s),
             frXFrom f `elem` [FromInside, FromOutside]
           ]
        -- the x of a path from the spine or the fore-edge, for the same cause (root ADR 0525)
        <> [ ("G03288", "", styleKeys ["paths", n, "x-from"], "左右固定モードではパスの x-from に inside と outside を使えません。left を使います（paths." <> n <> ".x-from）")
           | (n, p) <- Map.toList (stPaths s),
             pdXFrom p `elem` [FromInside, FromOutside]
           ]

{- | The errors of the i-th (from 0) regex style of a paragraph style
(docs/adr ADR 0015): a pattern outside the dialect is G03015, a pattern
over a limit of the matcher G03151 (root ADR 0547), a character style that
does not exist G03013.
-}
regexStyleErrors :: Text -> Style -> Text -> Int -> RegexStyleDef -> [(Text, [Scope], Text)]
regexStyleErrors owner s para i (RegexStyleDef p st box width) =
  [ ( if reKind e == RegexLimit then "G03151" else "G03015",
      at "pattern",
      "正規表現を解釈できません: "
        <> reMessage e
        <> "（"
        <> para
        <> " の "
        <> T.pack (show (i + 1))
        <> " 番目の正規表現の "
        <> T.pack (show (reOffset e + 1))
        <> " 字目）"
    )
  | Left e <- [compile p]
  ]
    <> [("G03013", at "style", owner <> "スタイルの参照が不正です: 正規表現スタイルの文字スタイルがありません: " <> st) | Map.notMember st (stCharStyles s)]
    -- G03338: the width of a box, by the regex style or else by its character style (root ADR 0661)
    <> case (width, charStyle s st) of
      (Just w, _) -> boxWidthErrors (at "box-width") w
      (Nothing, Just CharStyleDef {csBoxWidth = Just w}) -> boxWidthErrors [ScopeKey "character-styles", ScopeKey st, ScopeKey "box-width"] w
      _ -> []
  where
    boxed = isJust (box <|> (charStyle s st >>= csBox))
    boxWidthErrors path w =
      [("G03338", path, "box-width は 0 より大きい数です（" <> para <> " の " <> T.pack (show (i + 1)) <> " 番目の正規表現）") | w <= 0]
        <> [("G03338", path, "box-width が大きすぎます（" <> para <> " の " <> T.pack (show (i + 1)) <> " 番目の正規表現）") | isNothing (L.readZw w)]
        <> [("G03338", path, "箱のない正規表現スタイルに box-width があります。box を fit か tcy にします（" <> para <> " の " <> T.pack (show (i + 1)) <> " 番目の正規表現）") | not boxed]
    -- the key of the i-th regex style of the paragraph style (golem-project ADR 0008)
    at k = [ScopeKey "paragraph-styles", ScopeKey para, ScopeKey "regex-styles", ScopeIndex i, ScopeKey k]

-- | The span of the name of the key at a path of style.toml, or the start of the file (root ADR 0873).
styleKeySpanAt :: FileId -> Text -> [Text] -> Text -> SrcSpan
styleKeySpanAt fid src tables key = case either (const Nothing) Just (Toml.parse src) >>= go tables of
  Just (Position _ l c) | Just off <- lineColToOffset (mkLineIndex src) (LineCol (l - 1) (c - 1)) -> mkSpan fid off off
  _ -> mkSpan fid 0 0
  where
    go path (MkTable t) = case path of
      [] -> fst <$> Map.lookup key t
      name : rest -> Map.lookup name t >>= \case (_, Table' _ inner) -> go rest inner; _ -> Nothing

-- | The span of the value at a path of style.toml, of its table, or the start of the file.
styleSpanAt :: FileId -> Text -> [Scope] -> SrcSpan
styleSpanAt fid src path = case tree >>= (`checkPosition` path) of
  Just (Position _ l c) | Just off <- lineColToOffset index (LineCol (l - 1) (c - 1)) -> mkSpan fid off off
  _ -> mkSpan fid 0 0
  where
    tree = either (const Nothing) Just (Toml.parse src)
    index = mkLineIndex src
