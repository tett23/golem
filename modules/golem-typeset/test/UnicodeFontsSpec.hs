module UnicodeFontsSpec (unicodeFontTests) where

import Data.ByteString qualified as BS
import Data.Map.Strict qualified as Map
import Data.Text (Text)
import Golem.Font (loadFont)
import Golem.Layout.Look (AxisSetting (..), Look (..), plainLook)
import Golem.Length (Sp (..))
import Golem.Project.Files (memoryFiles)
import Golem.Project.Style.Checks (parseStyle)
import Golem.Syntax (Diagnostic (..), DiagnosticCode (..), FileId (..), mkSpan)
import Golem.Typeset (ClusterPart (..), FontProvider (..), LoadedFonts (..), Shaped (..), Shaping (..), shapingOf)
import Golem.Typeset.FontProvider (actualTextOf, golemFontProvider, scopedCoordinates, toUnicodeOf)
import Test.Tasty
import Test.Tasty.HUnit

unicodeFontTests :: TestTree
unicodeFontTests =
  testGroup
    "Unicode font selection"
    [ testCase "root ADR 0549 I1, I2: a literal overrides its class and does not replace other characters" $ do
        fonts <- fontsOf "unicode-fonts = [{match = ['char=?'], font = 'serif.ttf'}, {match = ['gc=P'], font = 'sans.otf'}]"
        let glyphs = lfShape fonts (shaping "body") "海?？?"
        map (faceFile fonts) glyphs @?= ["body.otf", "serif.ttf", "body.otf", "serif.ttf"]
        map shCluster glyphs @?= [0, 1, 2, 3],
      testCase "root ADR 0549 I2: heading rules precede shared rules and inherit the others" $ do
        fonts <-
          fontsOf
            ( "unicode-fonts = [{match = ['gc=P', 'gc=Nd'], font = 'serif.ttf'}]\n"
                <> "[fonts.heading]\nja = 'body.otf'\nunicode-fonts = [{match = ['char=?'], font = 'sans.otf'}]\n"
                <> "[headings.1]\nfont = 'heading'"
            )
        map (faceFile fonts) (lfShape fonts (shaping "heading") "?1") @?= ["sans.otf", "serif.ttf"],
      testCase "root ADR 0549 I3: fallback skips later matches and shapes the original cluster whole" $ do
        fonts <- fontsOf "unicode-fonts = [{match = ['char=海'], font = 'sans.otf'}, {match = ['char=海'], font = 'serif.ttf'}]"
        let glyphs = lfShape fonts (shaping "body") "海"
        map (faceFile fonts) glyphs @?= ["body.otf"]
        assertBool "the fallback supplies a glyph" (all ((/= 0) . shGlyph) glyphs),
      testCase "root ADR 0549 I4: adjacent letters assigned the same font retain their ligature" $ do
        fonts <- fontsOf "unicode-fonts = [{match = ['sc=Latn'], font = 'serif.ttf'}]"
        let glyphs = lfShape fonts (shaping "body") "fi"
        map (faceFile fonts) glyphs @?= ["serif.ttf"]
        map shText glyphs @?= ["fi"],
      testCase "root ADR 0549 I4: an unavailable emoji is one .notdef for the original cluster" $ do
        fonts <- fontsOf "unicode-fonts = [{match = ['emoji'], font = 'sans.otf'}]"
        let cluster = "👩\x200d\&👩\x200d\&👧\x200d\&👦"
            glyphs = lfShape fonts (shaping "body") {shVertical = True} cluster
        map (faceFile fonts) glyphs @?= ["body.otf"]
        map (\g -> (shGlyph g, shText g, shAdvance g, shTurned g)) glyphs @?= [(0, cluster, 1, False)],
      testCase "root ADR 0549 I5: changing an unreferenced font cannot supply a missing emoji" $ do
        let rules = "unicode-fonts = [{match = ['emoji'], font = 'sans.otf'}]"
            available path = fontsWith [("unreferenced.ttf", path)] rules
            shaped fonts = [(faceFile fonts g, shGlyph g, shText g) | g <- lfShape fonts (shaping "body") "A😀"]
        withoutEmoji <- available "../golem-font/test/fonts/SourceSerifVariable-Roman.ttf"
        withEmoji <- available "../golem-driver/test/fixtures/unicode-fonts/NotoEmoji-subset.ttf"
        shaped withEmoji @?= shaped withoutEmoji
        filter (\(_, _, t) -> t == "😀") (shaped withEmoji) @?= [("body.otf", 0, "😀")],
      testCase "root ADR 0582 I2: one glyph extracts its text at each occurrence" $ do
        let drawn = [(503, "日", ClusterWhole), (503, "本", ClusterWhole)]
            entries = Map.fromList (toUnicodeOf drawn)
        Map.lookup 503 entries @?= Just "日"
        actualTextOf entries drawn @?= [([503], Nothing), ([503], Just "本")],
      testCase "root ADR 0582 I3: nested feature overrides keep other tags and changes stay in scope" $ do
        let sp = mkSpan (FileId 1) 10 20
            outer = (plainLook "body" (Sp 1000)) {lkInlineFeatures = [(sp, "onum"), (sp, "liga")]}
            inner = outer {lkInlineFeatures = lkInlineFeatures outer <> [(sp, "smcp"), (sp, "-liga"), (sp, "salt=2")]}
            extras look = shExtra (shapingOf (const []) False look 'f')
        extras outer @?= ["onum", "liga"]
        extras inner @?= ["onum", "smcp", "-liga", "salt=2"],
      testCase "root ADR 0582 I3, I4: named instances reset the outer axis and equal coordinates resolve equally" $ do
        f <- serifFont
        let at = mkSpan (FileId 1) 10 20
            axes v = AxisSetting Nothing [(at, "wght", v)]
            bold = AxisSetting (Just (at, "Bold")) []
            resolve = scopedCoordinates (FileId 0) "serif.ttf" f
        resolve [axes 900, bold] @?= resolve [axes 700]
        resolve [axes 900, AxisSetting (Just (at, "Bold")) [(at, "wght", 650)]] @?= Right [("wght", 650)]
        resolve [axes 200] @?= Right [("wght", 200)]
        resolve [axes 900] @?= Right [("wght", 900)],
      testCase "root ADR 0582 I5: bounds are checked before rounding at the original argument" $ do
        f <- serifFont
        let at = mkSpan (FileId 1) 10 20
            outside = AxisSetting Nothing [(at, "wght", 900 + 1 / 10 ^ (30 :: Int))]
        case scopedCoordinates (FileId 0) "serif.ttf" f [outside] of
          Left [d] -> (diagCode d, diagSpan d) @?= (DiagnosticCode "G08112", at)
          other -> assertFailure (show other)
    ]

  where
    serifFont = BS.readFile "../golem-font/test/fonts/SourceSerifVariable-Roman.ttf" >>= loadFont >>= either (assertFailure . show) pure

shaping :: Text -> Shaping
shaping role = Shaping role False [] False

faceFile :: LoadedFonts -> Shaped -> FilePath
faceFile fonts = fst . lfFaceFile fonts . shFace

fontsOf :: Text -> IO LoadedFonts
fontsOf = fontsWith []

fontsWith :: [(FilePath, FilePath)] -> Text -> IO LoadedFonts
fontsWith otherFiles rules = do
  let fid = FileId 0
  style <- either (assertFailure . show) pure (parseStyle fid ("[fonts.body]\nja = 'body.otf'\n" <> rules <> "\n"))
  let fixtures =
        [ ("body.otf", "../../examples/driver/kanikosen/fonts/NotoSerifJP-Regular.otf"),
          ("sans.otf", "../golem-font/test/fonts/SourceSansPro-Regular.otf"),
          ("serif.ttf", "../golem-font/test/fonts/SourceSerifVariable-Roman.ttf")
        ]
  files <- Map.fromList <$> traverse (\(name, path) -> (name,) <$> BS.readFile path) (fixtures <> otherFiles)
  loadFonts golemFontProvider (memoryFiles files) fid style [] >>= either (assertFailure . show) pure
