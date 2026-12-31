-- | The rules and the checks of golem preflight (golem-cli ADR 0006), on hand-made views.
module Main (main) where

import Data.ByteString qualified as BS
import Data.Either (fromLeft)
import Data.Map.Strict qualified as Map
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Text qualified as T
import DieSpec qualified
import DrawnFigureSpec qualified
import FinishingSpec qualified
import FontMetricsSpec qualified
import FontSubsetSpec (buildSimplePdf)
import FontSubsetSpec qualified
import FontTablesSpec (glyphs, sfnt, tablesOf)
import FontTablesSpec qualified
import Golem.Length (Sp (..))
import Golem.Pdf (ColorSpace (..), ColorUse (..), Drawing (..), FigureContent (..), Font (..), FontProgram (..), ImageData (..), ImportedPage (..), ObjOf (..), Swatch (..), X4Problem (..))
import Golem.Pdf.Rect (Rect (..))
import Golem.Preflight
import Golem.Preflight.Rules
import Golem.Preflight.View
import Golem.Project.Production (EdgeSide (..))
import Golem.Syntax
import Golem.TestSupport.PackageDirectory (enterPackageDirectory)
import PageColourSpec qualified
import PageRunsSpec qualified
import PlatesSpec qualified
import RedlinesSpec qualified
import RulesSchemaSpec qualified
import Test.Tasty
import Test.Tasty.HUnit

main :: IO ()
main = enterPackageDirectory >> defaultMain tests

-- ------------------------------------------------------------------ fixtures

pt, mm, inch :: Rational -> Sp
pt x = Sp (round (x * 65536))
mm x = Sp (round (x * 72 / 25.4 * 65536))
inch x = Sp (round (x * 72 * 65536))

-- | A B6 trimmed page (128mm × 182mm).
trim :: Rect
trim = Rect 0 0 (mm 128) (mm 182)

styleSpan, manifestSpan, srcSpan :: SrcSpan
styleSpan = mkSpan (FileId 9) 0 0
manifestSpan = mkSpan (FileId 8) 0 0
srcSpan = mkSpan (FileId 0) 10 20

emptyPage :: Int -> PageView
emptyPage n = PageView n trim [] [] [] [] False (Just (odd n)) False [] Nothing

emptyView :: View
emptyView =
  View
    { vwPages = [emptyPage 1],
      vwFonts = [],
      vwSwatchesUsed = Map.empty,
      vwFigureSwatches = Map.empty,
      vwBleed = mm 3,
      vwIntentProfile = Just "intent",
      vwX4 = [],
      vwPdf = buildSimplePdf cleanFont [[]],
      vwStyleSpan = styleSpan,
      vwManifestSpan = manifestSpan,
      vwPaints = [],
      vwUnembeddedFonts = [],
      vwSpotColorants = [],
      vwPageImages = [],
      vwTransparencies = [],
      vwSpotRoles = Map.empty,
      vwPaintedPlates = Set.empty,
      vwSwatchPlates = Map.empty,
      vwPaintAreas = [],
      vwFrames = [],
      vwFontExpectations = [],
      vwDiePdf = Nothing
    }

cleanFont :: Font
cleanFont =
  Font
    { fontName = "ABCDEF+Clean",
      fontProgram = TrueTypeProgram (sfnt (tablesOf (glyphs []))),
      fontVertical = False,
      fontWidths = [(0, 500)],
      fontVerticalMetrics = [],
      fontDefaultVertical = (880, -1000),
      fontAscent = 800,
      fontDescent = -200,
      fontCapHeight = 700,
      fontStemV = 80,
      fontBBox = (0, -200, 1000, 800),
      fontItalicAngle = 0,
      fontToUnicode = [],
      fontCidSystemInfo = ("Adobe", "Identity", 0)
    }

withPages :: [PageView] -> View
withPages ps = emptyView {vwPages = ps}

image :: ColorSpace -> Int -> Int -> Int -> Maybe BS.ByteString -> ImageData
image cs bits w h icc = ImageData w h bits cs icc "" False False Nothing

placed :: ImageData -> Rect -> ImageView
placed img r = ImageView r (RasterFigure img) srcSpan "images/photo.jpg" False r [] r

-- | A page of a PDF figure that uses the colour spaces given, placed well inside the page (golem-pdf ADR 0008).
vector :: [ColorUse] -> ImageView
vector cs = ImageView rect (VectorFigure page) srcSpan "images/figure.pdf" False rect [] rect
  where
    rect = Rect (mm 20) (mm 20) (inch 4) (inch 3)
    page = ImportedPage "file" 1 (0, 0, 288, 216) 0 (288, 216) (ODict []) Nothing "" [] cs 0 Nothing

-- | An image of w × h pixels placed at w' × h' inches well inside the page.
placedAt :: ColorSpace -> Int -> Int -> Rational -> Rational -> ImageView
placedAt cs w h w' h' = placed (image cs 8 w h Nothing) (Rect (mm 20) (mm 20) (inch w') (inch h'))

imagePage :: [ImageView] -> View
imagePage ivs = withPages [(emptyPage 1) {pvImages = ivs}]

glyph :: Int -> Text -> Rational -> Maybe (Text, Cmyk) -> GlyphView
glyph g t size color = GlyphView t "fonts/a.otf" g (pt size) color (SourceParagraphStyle "body") PartBase srcSpan srcSpan

-- | A glyph of 4pt in two inks from a size source, of a part, at an offset of the source (golem-cli ADR 0008).
smallAt :: SizeSource -> GlyphPart -> Int -> GlyphView
smallAt src part off = GlyphView "あ" "fonts/a.otf" 5 (pt 4) (Just ("rich", (100, 0, 0, 100))) src part (mkSpan (FileId 0) off (off + 1)) srcSpan

codesOf :: [Diagnostic] -> [Text]
codesOf ds = [c | DiagnosticCode c <- map diagCode ds]

only :: Text -> [Diagnostic] -> [Diagnostic]
only c = filter ((== DiagnosticCode c) . diagCode)

parsed :: Text -> Rules
parsed src = either (error . show) id (parseRules (FileId 0) src)

ruleError :: Text -> Text -> Int -> Assertion
ruleError expected src line = case parseRules (FileId 0) src of
  Right _ -> assertFailure ("accepted: " <> T.unpack src)
  Left ds -> do
    codesOf ds @?= [expected]
    let li = mkLineIndex src
    map (lcLine . offsetToLineCol li . spanStart . diagSpan) ds @?= [line]

-- ------------------------------------------------------------------ tests

tests :: TestTree
tests =
  testGroup
    "golem-preflight (golem-cli ADR 0006)"
    [ testCase "root ADR 0590 I5: glyph checks do not generate PDF objects or bytes" $
        missingGlyphs emptyView {vwX4 = error "PDF objects", vwPdf = error "PDF bytes"} @?= [],
      rulesTests,
      testGroup "checks" checkTests,
      auditTests,
      RulesSchemaSpec.tests,
      PlatesSpec.tests,
      DieSpec.tests,
      FinishingSpec.tests,
      PageColourSpec.tests,
      PageRunsSpec.tests,
      DrawnFigureSpec.tests,
      RedlinesSpec.tests,
      FontTablesSpec.tests,
      FontSubsetSpec.tests,
      FontMetricsSpec.tests
    ]

-- | G08100 of golem build groups the glyphs of a whole book: in time n log n (security audit 2026-10-24).
auditTests :: TestTree
auditTests =
  testGroup
    "the grouping of glyph 0 for G08100 and G09002 (security audit 2026-10-24)"
    [ localOption (mkTimeout 30000000) $
        testCase "300000 glyphs 0 of one character are one group, in time" $ do
          let v = withPages [(emptyPage 1) {pvGlyphs = replicate 300000 (glyph 0 (T.singleton (toEnum 0xF0000)) 10 Nothing)}]
          map mgFacts (missingGlyphs v) @?= [[("code-point", FactText "U+F0000"), ("font", FactText "fonts/a.otf"), ("pdf-pages", FactInts [1]), ("count", FactInt 300000)]],
      localOption (mkTimeout 30000000) $
        testCase "200000 glyphs 0 of distinct characters are as many groups, in time" $ do
          let v = withPages [(emptyPage 1) {pvGlyphs = [glyph 0 (T.singleton (toEnum (0x20000 + i))) 10 Nothing | i <- [0 .. 199999]]}]
          length (missingGlyphs v) @?= 200000
    ]

rulesTests :: TestTree
rulesTests =
  testGroup
    "rules"
    [ testCase "basic, print and none as the table of the ADR" $ do
        let levels r =
              [ ruGlyphMissing r,
                ruFontFormats r,
                ruTypeSize r,
                ruImageResolutionMax r,
                ruImageColorSpace r,
                ruImageIcc r,
                ruBleedSize r,
                ruBleedTrimHazard r,
                ruLiveArea r,
                ruOverfullLines r,
                ruPdfX r,
                ruInkCoverage r,
                ruPageCount r,
                ruBlankPages r,
                ruStrokeWeight r,
                ruFontEmbedding r,
                ruSpotColors r,
                ruCmyPlates r
              ]
            e = LevelError
            w = LevelWarning
            o = LevelOff
        levels basicRules @?= [e, o, o, o, o, o, o, o, o, w, e, o, o, o, o, e, o, o]
        levels printRules @?= [e, o, w, o, w, w, e, e, w, w, e, w, o, o, w, e, e, o]
        levels noneRules @?= replicate 18 o
        (ruResolutionColor printRules, ruResolutionGray printRules, ruResolutionBitmap printRules) @?= (Tier 150 300, Tier 150 300, Tier 600 1200)
        (ruResolutionColor basicRules, ruResolutionBitmap noneRules) @?= (Tier 0 0, Tier 0 0)
        (ruTypeSizeMin printRules, ruTypeSizeMultiInkOnly printRules) @?= (pt 5, True)
        ruColorSpacesAllowed printRules @?= ["cmyk", "gray"]
        ruFontFormatsAllowed printRules @?= ["cff", "truetype"]
        (ruBleedMin printRules, ruTrimHazardDistance printRules, ruLiveAreaDistance printRules) @?= (mm 3, mm 3, mm 3)
        (ruInkMax printRules, ruPageMultiple printRules, ruStrokeMin printRules) @?= (350, 1, mm 0.1)
        map fst builtinRules @?= ["basic", "print", "screen", "none"],
      testCase "a key written replaces only itself" $ do
        let r = parsed "based-on = \"print\"\n[image-resolution]\ncolor = { warning-below = 350 }\n"
        ruResolutionColor r @?= Tier 150 350
        r {ruResolutionColor = Tier 150 300} @?= printRules,
      testCase "based-on is print when omitted, and name is kept" $ do
        parsed "" @?= printRules
        ruName (parsed "name = \"A 印刷\"\n") @?= Just "A 印刷"
        parsed "based-on = \"basic\"\n" @?= basicRules
        parsed "based-on = \"none\"\n" @?= noneRules,
      testCase "Golem ADR 0327 S1 and S3: screen keeps basic checks and accepts bleed override" $ do
        let screen = parsed "based-on = \"screen\"\n"
        ruBasedOn screen @?= "screen"
        ruGlyphMissing screen @?= ruGlyphMissing basicRules
        ruOverfullLines screen @?= ruOverfullLines basicRules
        ruFontEmbedding screen @?= ruFontEmbedding basicRules
        map ($ screen) [ruBleedSize, ruBleedTrimHazard, ruLiveArea, ruPdfX] @?= replicate 4 LevelOff
        ruBleedSize (parsed "based-on = \"screen\"\n[bleed-size]\nseverity = \"error\"\nmin = \"3mm\"\n") @?= LevelError,
      testCase "image-unplaceable is an unknown check (golem-pdf ADR 0008)" $ ruleError "G09103" "[image-unplaceable]\nseverity = \"off\"\n" 0,
      testCase "an unknown top-level key is G09103 at its line" $ ruleError "G09103" "based-on = \"print\"\nfoo = 1\n" 1,
      testCase "an unknown key of a check is G09103 at its line" $ ruleError "G09103" "[bleed-size]\nseverity = \"error\"\nmaximum = \"3mm\"\n" 2,
      testCase "an unknown check is G09103" $ ruleError "G09103" "[no-such-check]\nseverity = \"off\"\n" 0,
      testCase "severity = notice is G09102 at its line" $ ruleError "G09102" "[pdf-x]\nseverity = \"notice\"\n" 1,
      testCase "zw is G09102 at its line" $ ruleError "G09102" "[bleed-size]\nmin = \"1zw\"\n" 1,
      testCase "root ADR 0547 I2: error-below above warning-below is G09106 at its line" $ ruleError "G09106" "[image-resolution]\ngray = { error-below = 400, warning-below = 300 }\n" 1,
      testCase "root ADR 0547 I2: a count out of its range is G09105 at its line, and the other causes of a value stay G09102" $ do
        ruleError "G09105" "[page-count]\nmultiple-of = 0\n" 1
        ruleError "G09105" "[ink-coverage]\nmax = 1000001\n" 1
        ruleError "G09105" "[image-resolution]\ncolor = { error-below = 1000001 }\n" 1
        ruleError "G09102" "[pdf-x]\nseverity = \"notice\"\n" 1
        ruleError "G09102" "[ink-coverage]\nmax = \"x\"\n" 1,
      testCase "an unknown based-on is G09102" $ ruleError "G09102" "based-on = \"strict\"\n" 0,
      testCase "TOML that does not parse is G09001" $
        either codesOf (const []) (parseRules (FileId 0) "[[") @?= ["G09001"],
      testCase "Golem ADR 0321 D3-D6: syntax, duplicate, unknown and invalid value have distinct codes" $ do
        let codes src = either codesOf (const []) (parseRules (FileId 0) src)
        codes "[" @?= ["G09001"]
        codes "name = \"one\"\nname = \"two\"\n" @?= ["G09104"]
        codes "mystery = 1\n" @?= ["G09103"]
        codes "[pdf-x]\nseverity = \"notice\"\n" @?= ["G09102"],
      testCase "Golem ADR 0321 D7: unknown and invalid values retain both source lines" $ do
        let src = "mystery = 1\n[pdf-x]\nseverity = \"notice\"\n"
            found = either (map (\d -> (diagCode d, lcLine (offsetToLineCol (mkLineIndex src) (spanStart (diagSpan d)))))) (const []) (parseRules (FileId 0) src)
        found @?= [(DiagnosticCode "G09103", 0), (DiagnosticCode "G09102", 2)],
      testCase "Golem ADR 0321 D8: recover independent items after bounded syntax errors" $ do
        let src = "name = nope\nmystery = 1\n[pdf-x]\nseverity = \"notice\"\nother = nope\n"
            found = either (map (\d -> (diagCode d, lcLine (offsetToLineCol (mkLineIndex src) (spanStart (diagSpan d)))))) (const []) (parseRules (FileId 0) src)
        found @?= [(DiagnosticCode "G09001", 0), (DiagnosticCode "G09103", 1), (DiagnosticCode "G09102", 3), (DiagnosticCode "G09001", 4)],
      testCase "Golem ADR 0321 D8: quoted delimiters and a multiline array keep later errors reachable" $ do
        let src = "name = \"[not a table\"\n[font-formats]\nallowed = [\n  \"cff\",\n]\ninvalid = nope\nunknown = 1\n"
            found = either (map diagCode) (const []) (parseRules (FileId 0) src)
        found @?= [DiagnosticCode "G09001", DiagnosticCode "G09103"],
      testCase "Golem ADR 0321 D9: an unclosed multiline string leaves its range unexamined" $ do
        let src = "name = \"\"\"open\n[unknown]\nbad = 1\n"
            found = fromLeft [] (parseRules (FileId 0) src)
        map diagCode found @?= [DiagnosticCode "G09001"]
        assertBool "unexamined range" (any (T.isInfixOf "未検査範囲" . diagMessage) found)
        assertBool "detected count" (any (T.isInfixOf "検出済み 1 件" . diagMessage) found),
      testCase "every key of every check goes to its own field" $
        parsed
          ( T.unlines
              [ "based-on = \"basic\"",
                "name = \"all\"",
                "[glyph-missing]\nseverity = \"warning\"",
                "[font-formats]\nseverity = \"error\"\nallowed = [\"cff2\"]",
                "[type-size]\nseverity = \"error\"\nmin-size = \"6pt\"\nmulti-ink-only = false",
                "[image-resolution]\ncolor = { error-below = 101, warning-below = 201 }\ngray = { error-below = 102, warning-below = 202 }\nbitmap = { error-below = 103, warning-below = 203 }",
                "[image-resolution-max]\nseverity = \"warning\"\ncolor-max = 901\ngray-max = 902\nbitmap-max = 903",
                "[image-color-space]\nseverity = \"error\"\nallowed = [\"rgb\"]",
                "[image-icc]\nseverity = \"error\"",
                "[bleed-size]\nseverity = \"warning\"\nmin = \"1pt\"",
                "[bleed-trim-hazard]\nseverity = \"warning\"\ndistance = \"2pt\"",
                "[live-area]\nseverity = \"error\"\ndistance = \"3pt\"",
                "[overfull-lines]\nseverity = \"error\"",
                "[pdf-x]\nseverity = \"warning\"",
                "[ink-coverage]\nseverity = \"error\"\nmax = 301",
                "[page-count]\nseverity = \"warning\"\nmultiple-of = 16",
                "[blank-pages]\nseverity = \"warning\"",
                "[stroke-weight]\nseverity = \"error\"\nmin = \"4pt\"",
                "[font-embedding]\nseverity = \"warning\"",
                "[spot-colors]\nseverity = \"warning\"\nallowed = [{ name = \"Gold\", role = \"foil\" }]",
                "[cmy-plates]\nseverity = \"error\"",
                "[page-image-color-space]\nseverity = \"error\"",
                "[page-rgb-paint]\nseverity = \"error\"",
                "[transparency]\nseverity = \"warning\"",
                "[redlines]\nseverity = \"error\"",
                "[font-tables]\nseverity = \"error\"",
                "[font-subset]\nseverity = \"error\"",
                "[font-metrics]\nseverity = \"error\"",
                "[unused-plates]\nseverity = \"warning\"",
                "[finishing-plates]\nseverity = \"warning\"",
                "[finishing-limits]\nseverity = \"error\"\nroles = [{ role = \"foil\", min-line = \"5pt\", edge-clearance = \"6pt\", fold-clearance = \"7pt\" }]",
                "[die-clearance]\nseverity = \"error\"\nmin = \"8pt\"",
                "[die-bleed]\nseverity = \"error\""
              ]
          )
          @?= Rules
            { ruBasedOn = "basic",
              ruName = Just "all",
              ruGlyphMissing = LevelWarning,
              ruFontFormats = LevelError,
              ruFontFormatsAllowed = ["cff2"],
              ruTypeSize = LevelError,
              ruTypeSizeMin = pt 6,
              ruTypeSizeMultiInkOnly = False,
              ruResolutionColor = Tier 101 201,
              ruResolutionGray = Tier 102 202,
              ruResolutionBitmap = Tier 103 203,
              ruImageResolutionMax = LevelWarning,
              ruColorMax = 901,
              ruGrayMax = 902,
              ruBitmapMax = 903,
              ruImageColorSpace = LevelError,
              ruColorSpacesAllowed = ["rgb"],
              ruImageIcc = LevelError,
              ruBleedSize = LevelWarning,
              ruBleedMin = pt 1,
              ruBleedTrimHazard = LevelWarning,
              ruTrimHazardDistance = pt 2,
              ruLiveArea = LevelError,
              ruLiveAreaDistance = pt 3,
              ruOverfullLines = LevelError,
              ruPdfX = LevelWarning,
              ruInkCoverage = LevelError,
              ruInkMax = 301,
              ruPageCount = LevelWarning,
              ruPageMultiple = 16,
              ruBlankPages = LevelWarning,
              ruStrokeWeight = LevelError,
              ruStrokeMin = pt 4,
              ruFontEmbedding = LevelWarning,
              ruSpotColors = LevelWarning,
              ruSpotColorsAllowed = [("Gold", "foil")],
              ruCmyPlates = LevelError,
              ruPageImageColorSpace = LevelError,
              ruPageRgbPaint = LevelError,
              ruTransparency = LevelWarning,
              ruRedlines = LevelError,
              ruUnusedPlates = LevelWarning,
              ruFinishingPlates = LevelWarning,
              ruFinishingLimits = LevelError,
              ruFinishingRoles = [FinishingLimit "foil" (Just (pt 5)) (Just (pt 6)) (Just (pt 7))],
              ruDieClearance = LevelError,
              ruDieClearanceMin = pt 8,
              ruDieBleed = LevelError,
              ruFontTables = LevelError,
              ruFontSubset = LevelError,
              ruFontMetrics = LevelError
            },
      testCase "the edges of the numbers: error-below may equal warning-below, a million is the largest count" $ do
        ruResolutionColor (parsed "[image-resolution]\ncolor = { error-below = 300, warning-below = 300 }\n") @?= Tier 300 300
        ruResolutionColor (parsed "[image-resolution]\ncolor = { error-below = 400, warning-below = 0 }\n") @?= Tier 400 0
        ruInkMax (parsed "[ink-coverage]\nmax = 1000000\n") @?= 1000000
        ruInkMax (parsed "[ink-coverage]\nmax = 0\n") @?= 0
        ruleError "G09105" "[ink-coverage]\nmax = 1000001\n" 1
        ruPageMultiple (parsed "[page-count]\nmultiple-of = 1\n") @?= 1
        ruleError "G09105" "[page-count]\nmultiple-of = 0\n" 1,
      -- docs/adr ADR 0102
      testCase "a negative count is G02103 at its value, with the message of the key" $ do
        let errs src = either (map (\d -> let DiagnosticCode c = diagCode d in (c, diagMessage d, spanStart (diagSpan d)))) (const []) (parseRules (FileId 0) src)
        errs "[ink-coverage]\nmax = -1\n" @?= [("G02103", "ink-coverage.max には 0 以上の整数を書きます", 21)]
        errs "[page-count]\nmultiple-of = -1\n" @?= [("G02103", "page-count.multiple-of には 0 以上の整数を書きます", 27)]
        errs "[image-resolution]\ncolor = { error-below = -1 }\n" @?= [("G02103", "image-resolution.color.error-below には 0 以上の整数を書きます", 43)],
      testCase "the messages of G09102, G09105 and G09106 name the key, the value and what to write (root ADR 0547: the words stay)" $ do
        let msgs src = either (map diagMessage) (const []) (parseRules (FileId 0) src)
        msgs "[image-resolution]\ngray = { error-below = 400, warning-below = 300 }\n"
          @?= ["gray.error-below の値が正しくありません: 400（warning-below の 300 より大きくできません） (image-resolution.gray)"]
        msgs "[page-count]\nmultiple-of = 0\n" @?= ["multiple-of の値が正しくありません: 0（1 以上の整数にします） (page-count.multiple-of)"]
        msgs "[image-color-space]\nallowed = [\"cmyk\", \"lab\"]\n" @?= ["allowed の値が正しくありません: lab（cmyk、gray、rgb のどれかにします） (image-color-space.allowed)"]
        msgs "[font-formats]\nallowed = [\"opentype\"]\n" @?= ["allowed の値が正しくありません: opentype（cff、cff2、truetype のどれかにします） (font-formats.allowed)"]
        msgs "[bleed-size]\nmin = \"3\"\n" @?= ["min の値が正しくありません: 3（長さは 3mm や 0.25pt のように書きます） (bleed-size.min)"],
      testCase "root ADR 0345 I1: preflight length accepts typed zero" $ do
        ruBleedMin (parsed "[bleed-size]\nmin = 0\n") @?= 0
        ruBleedMin (parsed "[bleed-size]\nmin = \"-0\"\n") @?= 0
        ruleError "G09102" "[bleed-size]\nmin = 0.0\n" 1
    ]

checkTests :: [TestTree]
checkTests =
  [ testCase "G09002: one per character and font, with every page and the count" $ do
      let page n = (emptyPage n) {pvGlyphs = [glyph 0 "\xE000" 10 Nothing, glyph 0 "\xE000" 10 Nothing, glyph 5 "あ" 10 Nothing]}
          ds = only "G09002" (check printRules (withPages (map page [1, 2, 3])))
      length ds @?= 1
      map diagSeverity ds @?= [Error]
      map diagSpan ds @?= [srcSpan]
      lookup "pdf-pages" (concatMap diagFacts ds) @?= Just (FactInts [1, 2, 3])
      lookup "count" (concatMap diagFacts ds) @?= Just (FactInt 6)
      lookup "code-point" (concatMap diagFacts ds) @?= Just (FactText "U+E000")
      assertBool (show ds) (all (("U+E000" `T.isInfixOf`) . diagMessage) ds),
    testCase "G09002: a glyph that is not 0 is not reported" $
      only "G09002" (check printRules (withPages [(emptyPage 1) {pvGlyphs = [glyph 5 "あ" 10 Nothing]}])) @?= [],
    testCase "G09003: a TrueType font with allowed = [cff]" $ do
      let r = printRules {ruFontFormats = LevelError, ruFontFormatsAllowed = ["cff"]}
          v = emptyView {vwFonts = [FontView "fonts/a.ttf" "truetype", FontView "fonts/b.otf" "cff"]}
      map diagMessage (only "G09003" (check r v)) @?= ["この設定では使えない形式のフォントです: fonts/a.ttf（truetype）"],
    testCase "G09003: a CFF2 font is of the form cff2, which allowed may name (golem-font ADR 0003)" $ do
      let v = emptyView {vwFonts = [FontView "fonts/v.otf" "cff2"]}
      map diagMessage (only "G09003" (check printRules {ruFontFormats = LevelError} v)) @?= ["この設定では使えない形式のフォントです: fonts/v.otf（cff2）"]
      fmap ruFontFormatsAllowed (parseRules (FileId 0) "[font-formats]\nallowed = [\"cff\", \"cff2\"]\n") @?= Right ["cff", "cff2"],
    testCase "G09004: small text in two inks or more" $ do
      let k100 = Just ("black", (0, 0, 0, 100))
          rich = Just ("rich", (100, 0, 0, 100))
          v gs = withPages [(emptyPage 1) {pvGlyphs = gs}]
          count r gs = length (only "G09004" (check r (v gs)))
      count printRules [glyph 5 "あ" 4 k100] @?= 0
      count printRules [glyph 5 "あ" 4 rich] @?= 1
      count printRules [glyph 5 "あ" 5 rich] @?= 0
      count printRules {ruTypeSizeMultiInkOnly = False} [glyph 5 "あ" 4 k100] @?= 1
      count printRules {ruTypeSizeMultiInkOnly = False} [glyph 5 "あ" 4 k100, glyph 6 "い" 4 rich] @?= 2,
    testCase "G09004: two definitions of one size, role and colour are two causes (golem-cli ADR 0008)" $ do
      let ds = only "G09004" (check printRules (withPages [(emptyPage 1) {pvGlyphs = [smallAt (SourceParagraphStyle "a") PartBase 10, smallAt (SourceParagraphStyle "b") PartBase 20]}]))
      map diagMessage ds
        @?= [ "文字が小さすぎます: 1.41mm（1.76mm 未満、段落スタイル a の size、色 rich、PDF の 1 ページ目）",
              "文字が小さすぎます: 1.41mm（1.76mm 未満、段落スタイル b の size、色 rich、PDF の 1 ページ目）"
            ]
      map (lookup "source" . diagFacts) ds @?= [Just (FactText "paragraph-styles.a.size"), Just (FactText "paragraph-styles.b.size")]
      -- the size in mm to two decimals (docs/adr ADR 0103)
      map (lookup "size" . diagFacts) ds @?= [Just (FactText "1.41mm"), Just (FactText "1.41mm")],
    testCase "G09004: the text and its ruby of one definition are two causes (golem-cli ADR 0008)" $ do
      let ds = only "G09004" (check printRules (withPages [(emptyPage 1) {pvGlyphs = [smallAt (SourceCharacterStyle "s") PartBase 10, smallAt (SourceCharacterStyle "s") PartRuby 10]}]))
      map diagMessage ds
        @?= [ "文字が小さすぎます: 1.41mm（1.76mm 未満、文字スタイル s の size、色 rich、PDF の 1 ページ目）",
              "文字が小さすぎます: 1.41mm（1.76mm 未満、文字スタイル s の size のルビ、色 rich、PDF の 1 ページ目）"
            ]
      map (lookup "part" . diagFacts) ds @?= [Just (FactText "base"), Just (FactText "ruby")],
    testCase "root ADR 0808 I9: G09004 of the labels is below min-size only, one for each drawing" $ do
      let ofSize size at = (smallAt SourceFigure PartBase at) {gvSize = size}
          count gs = length (only "G09004" (check printRules (withPages [(emptyPage 1) {pvGlyphs = gs}])))
          Sp least = ruTypeSizeMin printRules
      count [ofSize (Sp least) 10] @?= 0
      count [ofSize (Sp (least - 1)) 10] @?= 1
      count [ofSize (Sp (least - 1)) 10, ofSize (Sp (least - 2)) 10] @?= 1
      count [ofSize (Sp (least - 1)) 10, ofSize (Sp (least - 1)) 20] @?= 2,
    testCase "root ADR 0808: the ink of the labels counts with that of the paths of the drawing" $ do
      let rect = Rect 0 0 (Sp 655360) (Sp 655360)
          iv = ImageView rect (SvgFigure (Drawing (10, 10) [] [])) srcSpan "golem-layout:0-0" False rect
          colours labels = length (only "G09008" (check noneRules {ruImageColorSpace = LevelError, ruColorSpacesAllowed = []} (withPages [(emptyPage 1) {pvImages = [iv labels rect]}])))
      colours [] @?= 0
      colours [Swatch 0 0 0 100] @?= 1,
    testCase "root ADR 0845 I4: a side has the pages whose figure or fill goes on over its line" $ do
      let Rect left bottom w h = trim
          (right, top) = (left + w, bottom + h)
          one = Sp 1
          tall = Rect left bottom
          -- a rectangle from inside the page to 1 sp out of each side, and one that ends at its line
          over = [Rect (right - 9) (bottom + 9) 10 9, Rect (left - one) (bottom + 9) 10 9, Rect (left + 9) (top - 9) 9 10, Rect (left + 9) (bottom - one) 9 10]
          upTo = [tall w h, Rect (right - 9) (bottom + 9) 9 9, Rect left (bottom + 9) 9 9, Rect (left + 9) (top - 9) 9 9]
          -- all of it out of the page, and one that only its corner would touch
          out = [Rect right (bottom + 9) 9 9, Rect (left - 9) (bottom + 9) 9 9, Rect (left + 9) top 9 9, Rect right (top - 9) 9 18]
          sides = [Fore, Head, Tail]
          view gutter pages = emptyView {vwPages = [(emptyPage n) {pvGutterLeft = gutter n, pvFills = fills, pvImages = figures} | (n, (fills, figures)) <- zip [1 ..] pages]}
          facing = Just . odd
          drawn r' = (vector []) {ivRect = tall (w + w) (h + h), ivDrawn = r'}
          found gutter pages = [(side, ps) | (side, ps) <- colouredEdges sides (view gutter pages)]
      -- pages 1 and 5 have the gutter on the left, 2 and 6 on the right
      found facing [([r'], []) | r' <- over] @?= [(Fore, [1, 2]), (Head, [3]), (Tail, [4])]
      found facing (([], []) : [([r'], []) | r' <- over]) @?= [(Head, [4]), (Tail, [5])]
      found facing [([], [drawn r']) | r' <- over] @?= [(Fore, [1, 2]), (Head, [3]), (Tail, [4])]
      found facing [([r'], [drawn r']) | r' <- upTo <> out] @?= []
      -- the fore edge of a single page is not known: either side may be it
      found (const Nothing) [([r'], []) | r' <- over] @?= [(Fore, [1, 2]), (Head, [3]), (Tail, [4])]
      -- the sides asked for alone, in their order
      map fst (colouredEdges [Tail, Fore] (view facing [(over, [])])) @?= [Tail, Fore]
      colouredEdges [Head] (view facing [([r'], []) | r' <- take 2 over]) @?= [],
    testCase "G09004: at the character first in the source, not on the first page (golem-cli ADR 0008)" $ do
      let src = SourceParagraphStyle "a"
          ds = only "G09004" (check printRules (withPages [(emptyPage 1) {pvGlyphs = [smallAt src PartBase 50]}, (emptyPage 2) {pvGlyphs = [smallAt src PartBase 10]}]))
      map (spanStart . diagSpan) ds @?= [10]
      map (lookup "pdf-pages" . diagFacts) ds @?= [Just (FactInts [1, 2])],
    testCase "G09004: in the order of the source, not of the pages (golem-cli ADR 0008)" $ do
      let ds = only "G09004" (check printRules (withPages [(emptyPage 1) {pvGlyphs = [smallAt (SourceParagraphStyle "a") PartBase 90]}, (emptyPage 2) {pvGlyphs = [smallAt SourceNoteMark PartBase 5]}]))
      map (spanStart . diagSpan) ds @?= [5, 90]
      map (lookup "source" . diagFacts) ds @?= [Just (FactText "notes.mark-size"), Just (FactText "paragraph-styles.a.size")],
    testCase "G09008: a PDF figure in DeviceRGB and DeviceCMYK is one diagnostic with rgb (golem-pdf ADR 0008)" $ do
      let ds = only "G09008" (check printRules (imagePage [vector [UseRgb, UseCmyk, UseGray]]))
      length ds @?= 1
      assertBool (show ds) (all (("rgb" `T.isInfixOf`) . diagMessage) ds)
      only "G09008" (check printRules (imagePage [vector [UseCmyk, UseIcc 4 "intent"]])) @?= []
      map diagMessage (only "G09008" (check printRules (imagePage [vector [UseRgb, UseLab, UseIcc 3 "srgb"]])))
        @?= ["この設定では使えない色空間の図版です: images/figure.pdf（rgb、lab）。Golem は画像の色を変換しないので、CMYK に変換した画像に替えます"],
    testGroup
      "G09008 names each colour space of a PDF figure; an ICC profile by its components (golem-pdf ADR 0008)"
      [ testCase (show use <> " is " <> T.unpack name) $
          map (lookup "color-space" . diagFacts) (only "G09008" (check printRules {ruColorSpacesAllowed = []} (imagePage [vector [use]])))
            @?= [Just (FactText name)]
      | (use, name) <-
          [ (UseGray, "gray"),
            (UseRgb, "rgb"),
            (UseCmyk, "cmyk"),
            (UseIcc 1 "p", "gray"),
            (UseIcc 3 "p", "rgb"),
            (UseIcc 4 "p", "cmyk"),
            (UseIcc 2 "p", "icc"),
            (UseLab, "lab")
          ]
      ],
    testCase "G09008: a gray ICC profile is allowed where gray is" $
      only "G09008" (check printRules (imagePage [vector [UseIcc 1 "p", UseCmyk]])) @?= [],
    testCase "an SVG figure is rgb for G09008 and not checked by G09006, G09007 and G09009 (golem-pdf ADR 0009)" $ do
      let rect = Rect (mm 20) (mm 20) (inch 100) (inch 100)
          iv = ImageView rect (SvgFigure (Drawing (10, 10) [] [1, 0, 0, 1, 0, 0])) srcSpan "images/a.svg" False rect [] rect
          r = printRules {ruImageResolutionMax = LevelWarning, ruColorMax = 1}
      map (lookup "color-space" . diagFacts) (only "G09008" (check printRules (imagePage [iv]))) @?= [Just (FactText "rgb")]
      only "G09006" (check printRules (imagePage [iv])) @?= []
      only "G09007" (check r (imagePage [iv])) @?= []
      only "G09009" (check printRules (imagePage [iv])) @?= [],
    testCase "G09009: a PDF figure with a CMYK profile other than the intent (golem-pdf ADR 0008)" $ do
      length (only "G09009" (check printRules (imagePage [vector [UseIcc 4 "other"]]))) @?= 1
      length (only "G09009" (check printRules (imagePage [vector [UseIcc 4 "intent"], vector [UseIcc 3 "other"]]))) @?= 0,
    testCase "G09006 and G09007 do not look at a PDF figure (golem-pdf ADR 0008)" $ do
      let tiny = (vector [UseCmyk]) {ivRect = Rect (mm 20) (mm 20) (inch 100) (inch 100)}
          r = printRules {ruImageResolutionMax = LevelWarning, ruColorMax = 1}
      only "G09006" (check printRules (imagePage [tiny])) @?= []
      only "G09007" (check r (imagePage [tiny])) @?= [],
    testCase "G09011: a PDF figure is checked by its rectangle (golem-pdf ADR 0008)" $
      length (only "G09011" (check printRules emptyView {vwPages = [(emptyPage 1) {pvImages = [(vector [UseCmyk]) {ivRect = Rect (mm 30) (mm 30) (mm 128 - mm 30 - mm 2) (mm 100)}]}]})) @?= 1,
    testCase "G09006: 300ppi passes, 200ppi warns, 120ppi is an error" $ do
      let res w' h' = [(diagSeverity d, diagFacts d) | d <- only "G09006" (check printRules (imagePage [placedAt CsCmyk 1200 900 w' h']))]
      res 4 3 @?= []
      map fst (res 6 4.5) @?= [Warning]
      lookup "ppi" (concatMap snd (res 6 4.5)) @?= Just (FactInt 200)
      lookup "limit" (concatMap snd (res 6 4.5)) @?= Just (FactInt 300)
      lookup "pixels" (concatMap snd (res 6 4.5)) @?= Just (FactInts [1200, 900])
      map fst (res 10 7.5) @?= [Error]
      lookup "ppi" (concatMap snd (res 10 7.5)) @?= Just (FactInt 120),
    testCase "root ADR 0540 I1, I2, A1: a one-ppi placement has the same threshold diagnostics on each target" $ do
      let iv = placed (image CsCmyk 8 1 1 Nothing) (Rect (mm 20) (mm 20) (inch 1) (inch 1))
          result tier =
            [ (diagCode d, diagSeverity d, diagSpan d, diagFacts d)
            | d <- only "G09006" (check printRules {ruResolutionColor = tier} (imagePage [iv]))
            ]
          expected sev =
            [ ( DiagnosticCode "G09006",
                sev,
                srcSpan,
                [("ppi", FactInt 1), ("limit", FactInt 2), ("pixels", FactInts [1, 1]), ("pdf-pages", FactInts [1])]
              )
            ]
      map (result . (`Tier` 0)) [0, 1, 2] @?= [[], [], expected Error]
      map (result . Tier 0) [0, 1, 2] @?= [[], [], expected Warning]
      result (Tier 2 2) @?= expected Error,
    testCase "G09006: the smaller of the two directions" $
      [lookup "ppi" (diagFacts d) | d <- only "G09006" (check printRules (imagePage [placedAt CsCmyk 1200 600 4 3]))] @?= [Just (FactInt 200)],
    testCase "G09006: a turned image divides its pixel width by the height of its rectangle (golem-driver ADR 0034)" $ do
      let iv turned = (placedAt CsCmyk 300 600 2 1.5) {ivTurned = turned}
          ppis turned = [lookup "ppi" (diagFacts d) | d <- only "G09006" (check printRules (imagePage [iv turned]))]
      -- turned: 300 / 1.5 and 600 / 2; not turned: 300 / 2 and 600 / 1.5
      ppis True @?= [Just (FactInt 200)]
      ppis False @?= [Just (FactInt 150)],
    testCase "G09011: a turned image is checked by its rectangle on the page (golem-driver ADR 0034)" $ do
      let iv = (placed (image CsCmyk 8 4000 4000 Nothing) (Rect (mm 30) (mm 30) (mm 128 - mm 30 - mm 2) (mm 100))) {ivTurned = True}
      length (only "G09011" (check printRules emptyView {vwPages = [(emptyPage 1) {pvImages = [iv]}]})) @?= 1,
    testCase "G09006: one-bit gray uses the bitmap thresholds" $ do
      let iv = placed (image CsGray 1 2400 1800 Nothing) (Rect (mm 20) (mm 20) (inch 4) (inch 3))
      [(diagSeverity d, lookup "limit" (diagFacts d)) | d <- only "G09006" (check printRules (imagePage [iv]))] @?= [(Warning, Just (FactInt 1200))],
    testCase "G09006: error-below = 0 skips that tier" $ do
      let r = printRules {ruResolutionColor = Tier 0 300}
      map diagSeverity (only "G09006" (check r (imagePage [placedAt CsCmyk 1200 900 10 7.5]))) @?= [Warning],
    testCase "G09007: above color-max" $ do
      let r = printRules {ruImageResolutionMax = LevelWarning, ruColorMax = 600}
      length (only "G09007" (check r (imagePage [placedAt CsCmyk 2800 2100 4 3]))) @?= 1
      length (only "G09007" (check r (imagePage [placedAt CsCmyk 1200 900 4 3]))) @?= 0,
    testCase "G09008: RGB warns in print, CMYK and gray do not, a palette is RGB" $ do
      let at cs = map diagSeverity (only "G09008" (check printRules (imagePage [placedAt cs 1200 900 4 3])))
      at CsRgb @?= [Warning]
      at CsCmyk @?= []
      at CsGray @?= []
      at (CsIndexed "\0\0\0") @?= [Warning],
    testCase "G09009: a CMYK profile other than the intent" $ do
      let at icc v = length (only "G09009" (check printRules v {vwPages = [(emptyPage 1) {pvImages = [placed (image CsCmyk 8 1200 900 icc) (Rect (mm 20) (mm 20) (inch 4) (inch 3))]}]}))
      at (Just "intent") emptyView @?= 0
      at (Just "other") emptyView @?= 1
      at Nothing emptyView @?= 0
      at (Just "other") emptyView {vwIntentProfile = Nothing} @?= 0,
    testCase "G09010: 2mm of bleed is an error in print, 3mm passes" $ do
      map diagSeverity (only "G09010" (check printRules emptyView {vwBleed = mm 2})) @?= [Error]
      only "G09010" (check printRules emptyView {vwBleed = mm 3}) @?= []
      map diagSpan (only "G09010" (check printRules emptyView {vwBleed = mm 2})) @?= [styleSpan],
    testCase "G09011: the trim hazard of the edges of an image" $ do
      -- the right edge e from the trim line (inside is positive), the others far inside
      let right b e = length (only "G09011" (check printRules emptyView {vwBleed = b, vwPages = [(emptyPage 1) {pvImages = [placed (image CsCmyk 8 4000 4000 Nothing) (Rect (mm 30) (mm 30) (mm 128 - mm 30 - e) (mm 100))]}]}))
      right (mm 3) (mm 2) @?= 1
      right (mm 3) (mm 5) @?= 0
      right (mm 3) 0 @?= 1
      right (mm 3) (mm (-3)) @?= 0
      right (mm 3) (mm (-1)) @?= 1
      right 0 0 @?= 1,
    testCase "G09012: a folio 2mm from the trim line on every page is one diagnostic" $ do
      let folio n = (emptyPage n) {pvLines = [LineView (Rect (mm 60) (mm 2) (mm 5) (mm 3)) "ノンブル" styleSpan Nothing]}
          ds = only "G09012" (check printRules (withPages (map folio [1 .. 4])))
      length ds @?= 1
      map diagSeverity ds @?= [Warning]
      lookup "pdf-pages" (concatMap diagFacts ds) @?= Just (FactInts [1, 2, 3, 4])
      assertBool (show ds) (all (\d -> "ノンブル" `T.isInfixOf` diagMessage d && "地" `T.isInfixOf` diagMessage d) ds),
    testCase "root ADR 0492 I5, I6: a line of a text frame across the gutter of a page with the other page of its spread is not measured at the gutter" $ do
      -- page 2 has its gutter on the right (128mm), page 3 on the left (0)
      let frameLine x w y = LineView (Rect (mm x) (mm y) (mm w) (mm 3)) "フレームの行" srcSpan Nothing
          edgesOf p ls = [(T.isInfixOf "のど" m, T.isInfixOf "天" m, T.isInfixOf "小口" m) | d <- only "G09012" (check printRules (withPages [p {pvLines = ls}])), let m = diagMessage d]
          paired n = (emptyPage n) {pvSpreadPartner = True}
      -- across the gutter by 10mm, on both pages of the spread
      edgesOf (paired 2) [frameLine 100 38 100] @?= []
      edgesOf (paired 3) [frameLine (-10) 38 100] @?= []
      -- across by 1sp
      edgesOf (paired 2) [LineView (Rect (mm 100) (mm 100) (mm 28 + 1) (mm 3)) "フレームの行" srcSpan Nothing] @?= []
      -- without the other page: the gutter as before
      edgesOf (emptyPage 2) [frameLine 100 38 100] @?= [(True, False, False)]
      -- touching the gutter, or stopping 1mm before it: as before
      edgesOf (paired 2) [frameLine 100 28 100] @?= [(True, False, False)]
      edgesOf (paired 2) [frameLine 100 27 100] @?= [(True, False, False)]
      -- a line of the body across the gutter: as before
      edgesOf (paired 2) [LineView (Rect (mm 100) (mm 100) (mm 38) (mm 3)) "本文の行" srcSpan Nothing] @?= [(True, False, False)]
      -- across the gutter and the head: the head, on both pages
      edgesOf (paired 2) [frameLine 100 38 181] @?= [(False, True, False)]
      edgesOf (paired 3) [frameLine (-10) 38 181] @?= [(False, True, False)]
      -- across the gutter and near the fore-edge: the fore-edge
      edgesOf (paired 3) [frameLine (-10) 137 100] @?= [(False, False, True)],
    testCase "root ADR 0492 I5, I6, I7: the underline of a line of a text frame across the gutter is not measured at the gutter, and the one drawn again on the other page is not G09018" $ do
      let underline gutter = RuleView "下線" (pt 0.2) (Rect (mm 100) (mm 100) (mm 38) (pt 0.2)) gutter []
          paired = (emptyPage 2) {pvSpreadPartner = True}
          codes p rs = [c | d <- check printRules (withPages [p {pvRules = rs}]), DiagnosticCode c <- [diagCode d], c `elem` ["G09012", "G09018"]]
      codes paired [underline RuleAcrossGutter] @?= ["G09018"]
      codes paired [underline RuleAcrossFromPartner] @?= []
      codes paired [underline RuleInPage] @?= ["G09012", "G09018"]
      codes (emptyPage 2) [underline RuleAcrossGutter] @?= ["G09012", "G09018"],
    testCase "G09012: a line well inside is not reported" $
      only "G09012" (check printRules (withPages [(emptyPage 1) {pvLines = [LineView (Rect (mm 20) (mm 20) (mm 50) (mm 3)) "本文の行" srcSpan Nothing]}])) @?= [],
    testCase "G09013: an overfull line, in mm to two decimals rounded up, at the box that crosses the measure (docs/adr ADR 0103, ADR 0210)" $ do
      let at = mkSpan (FileId 3) 40 40
          ds = only "G09013" (check printRules (withPages [(emptyPage 1) {pvLines = [LineView (Rect (mm 20) (mm 20) (mm 50) (mm 3)) "本文の行" srcSpan (Just (230356, at))]}]))
      map diagMessage ds @?= ["行が行長から 1.24mm はみ出しています（PDF の 1 ページ目）"]
      map (lookup "overfull" . diagFacts) ds @?= [Just (FactText "1.24mm")]
      map diagSeverity ds @?= [Warning]
      map diagSpan ds @?= [at],
    testCase "G09013: 1sp past the measure is 0.01mm, not 0.00mm (docs/adr ADR 0210)" $ do
      let ds = only "G09013" (check printRules (withPages [(emptyPage 2) {pvLines = [LineView (Rect (mm 20) (mm 20) (mm 50) (mm 3)) "本文の行" srcSpan (Just (1, srcSpan))]}]))
      map diagMessage ds @?= ["行が行長から 0.01mm はみ出しています（PDF の 2 ページ目）"]
      map (lookup "overfull" . diagFacts) ds @?= [Just (FactText "0.01mm")],
    testCase "G09013: the message, the place and the facts are those of overfullLine, which G07105 of golem build uses (docs/adr ADR 0210)" $ do
      let at = mkSpan (FileId 3) 40 40
          ds = only "G09013" (check printRules (withPages [(emptyPage 3) {pvLines = [LineView (Rect (mm 20) (mm 20) (mm 50) (mm 3)) "本文の行" srcSpan (Just (1000, at))]}]))
          o = overfullLine 3 1000 at
      [(diagSpan d, diagMessage d, diagFacts d) | d <- ds] @?= [(olSpan o, olMessage o, olFacts o)]
      olFacts o @?= [("overfull", FactText "0.01mm"), ("pdf-pages", FactInts [3])],
    testCase "G09014: one problem, off, and the missing intent alone" $ do
      let v = emptyView {vwX4 = [X4Problem "TrimBox" "1 ページ目に TrimBox がありません"]}
      map diagMessage (only "G09014" (check printRules v)) @?= ["PDF/X-4 の要件を満たしていません: TrimBox（1 ページ目に TrimBox がありません）"]
      only "G09014" (check printRules {ruPdfX = LevelOff} v) @?= []
      let noIntent = emptyView {vwIntentProfile = Nothing, vwX4 = [X4Problem "出力インテント" "x", X4Problem "GTS_PDFXVersion" "y", X4Problem "Trapped" "z"]}
      map diagMessage (only "G09014" (check printRules noIntent)) @?= ["PDF/X-4 の要件を満たしていません: 出力インテントがありません（style.toml の [color] に intent を書きます）"],
    testCase "golem-pdf ADR 0016 A3: violation and unchecked status carry clauses and PDF locations" $ do
      let finding = X4Finding "色空間" "詳細" "color-space" "6.4.3" False (Just 21) (Just 3)
          unread = X4Finding "描画命令" "解釈できません" "content-read" "6.19" True (Just 23) (Just 4)
          inspect r = only "G09014" (check r emptyView {vwX4 = [finding, unread]})
          results = inspect printRules {ruPdfX = LevelWarning}
      map diagSeverity results @?= [Warning, Warning]
      map (lookup "iso-clause" . diagFacts) results @?= map (Just . FactText) ["6.4.3", "6.19"]
      map (lookup "verification" . diagFacts) results @?= map (Just . FactText) ["violation", "unchecked"]
      map (lookup "pdf-object" . diagFacts) results @?= map (Just . FactInt) [21, 23]
      map (lookup "pdf-pages" . diagFacts) results @?= map (Just . FactInts) [[3], [4]]
      map (T.isInfixOf "検査できませんでした" . diagMessage) results @?= [False, True]
      inspect printRules {ruPdfX = LevelOff} @?= [],
    testCase "golem-pdf ADR 0017 I11: G09014 shows the uninspected rule as before, with the ledger row and the undecided reason" $ do
      let finding = X4Finding "出力インテント" "詳細" "output-condition-info" "6.4.2.1" False (Just 4) Nothing
          unread = X4Finding "描画命令" "解釈できません" "content-stream" "6.19" True (Just 7) (Just 1)
          results = only "G09014" (check printRules {ruPdfX = LevelWarning} emptyView {vwX4 = [finding, unread]})
      map (lookup "ledger-rule" . diagFacts) results @?= map (Just . FactText) ["X4-INTENT-14", "X4-OPERATOR-01"]
      map (lookup "unchecked-reason" . diagFacts) results @?= [Nothing, Just (FactText "読めない")]
      map (T.isInfixOf "検査できませんでした" . diagMessage) results @?= [False, True],
    testCase "G09015: 400% is too much, and only colours used count" $ do
      length (only "G09015" (check printRules emptyView {vwSwatchesUsed = Map.fromList [("rich", (100, 100, 100, 100))]})) @?= 1
      only "G09015" (check printRules emptyView {vwSwatchesUsed = Map.fromList [("plain", (0, 0, 0, 100))]}) @?= [],
    testCase "G09016: 130 pages are 14 short of 144" $ do
      let ds = only "G09016" (check printRules {ruPageCount = LevelError, ruPageMultiple = 16} (withPages (map emptyPage [1 .. 130])))
      length ds @?= 1
      assertBool (show ds) (all (("あと 14 ページ" `T.isInfixOf`) . diagMessage) ds)
      map diagSpan ds @?= [manifestSpan],
    testCase "G09017: a page of the master page alone, off by default" $ do
      let v = withPages [(emptyPage 1) {pvBlank = True}, emptyPage 2, (emptyPage 3) {pvBlank = True}]
      only "G09017" (check printRules v) @?= []
      map diagMessage (only "G09017" (check printRules {ruBlankPages = LevelWarning} v)) @?= ["空白のページです（PDF の 1、3 ページ目）"],
    testCase "G09018: 0.2pt is too thin in print, 0.3pt is not" $ do
      let at w = length (only "G09018" (check printRules (withPages [(emptyPage 1) {pvRules = [RuleView "表の罫線" (pt w) (Rect (mm 20) (mm 20) (mm 50) (pt w)) RuleInPage []]}])))
      at 0.2 @?= 1
      at 0.3 @?= 0,
    testCase "G09018: a line of 0.06mm is told apart from the threshold of 0.1mm (docs/adr ADR 0103)" $ do
      let ds = only "G09018" (check printRules (withPages [(emptyPage 1) {pvRules = [RuleView "表の罫線" (mm 0.06) (Rect (mm 20) (mm 20) (mm 50) (mm 0.06)) RuleInPage []]}]))
      map diagMessage ds @?= ["線が細すぎます: 表の罫線（0.06mm、0.10mm 未満、PDF の 1 ページ目）"],
    testCase "twelve pages: ten are listed, then ほか 2 ページ" $ do
      pagesPhrase [1 .. 12] @?= "PDF の 1、2、3、4、5、6、7、8、9、10 ページ目ほか 2 ページ"
      let v = withPages [(emptyPage n) {pvBlank = True} | n <- [1 .. 12]]
      map diagMessage (only "G09017" (check printRules {ruBlankPages = LevelWarning} v)) @?= ["空白のページです（PDF の 1、2、3、4、5、6、7、8、9、10 ページ目ほか 2 ページ）"],
    testCase "the template of print reports nothing on a clean view" $
      check printRules emptyView @?= []
  ]
