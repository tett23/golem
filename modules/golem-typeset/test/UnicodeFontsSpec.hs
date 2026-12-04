module UnicodeFontsSpec (unicodeFontTests) where

import Data.ByteString qualified as BS
import Data.Map.Strict qualified as Map
import Data.Text (Text)
import Golem.Project.Files (memoryFiles)
import Golem.Project.Style.Checks (parseStyle)
import Golem.Syntax (FileId (..))
import Golem.Typeset (FontProvider (..), LoadedFonts (..), Shaped (..), Shaping (..))
import Golem.Typeset.FontProvider (golemFontProvider)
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
        filter (\(_, _, t) -> t == "😀") (shaped withEmoji) @?= [("body.otf", 0, "😀")]
    ]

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
        [ ("body.otf", "../golem-driver/test/fixtures/kanikosen/fonts/NotoSerifJP-Regular.otf"),
          ("sans.otf", "../golem-font/test/fonts/SourceSansPro-Regular.otf"),
          ("serif.ttf", "../golem-font/test/fonts/SourceSerifVariable-Roman.ttf")
        ]
  files <- Map.fromList <$> traverse (\(name, path) -> (name,) <$> BS.readFile path) (fixtures <> otherFiles)
  loadFonts golemFontProvider (memoryFiles files) fid style [] >>= either (assertFailure . show) pure
