{- | Kaomoji, ASCII art and emoji shortcodes as Emet functions on two
elements of the core (root ADR 0602): a unit (Unit) and a picture drawn
with characters (TextArt), and the three functions of extensions/ that a
project copies into its functions/.
-}
module KaomojiAaEmojiSpec (kaomojiAaEmojiTests) where

import Control.Monad (forM)
import Data.ByteString qualified as BS
import Data.List (isSuffixOf, nub)
import Data.Map.Strict qualified as Map
import Data.Maybe (listToMaybe, mapMaybe)
import Data.Ratio ((%))
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Golem.Assemble (Book (..))
import Golem.Doc.Drawing qualified as D
import Golem.Doc.IR
import Golem.Driver
import Golem.Emet.Gm (embedProgramRequirements, loadEmbedProgram)
import Golem.Emet.Host (SourceProblem (..))
import Golem.Font (GlyphOutline (..), OutlineSegment (..))
import Golem.Layout.Japanese (BoxKind (..), boxKind)
import Golem.Layout.KnuthPlass (BoxContent (..), Item (..), lineItems)
import Golem.Layout.Look (Look (..))
import Golem.LayoutSpec (PageGeometry (..))
import Golem.Length (Sp (..))
import Golem.Preflight.View (PageView (..), View (..))
import Golem.Project (ProjectFailure (..))
import Golem.Project.Style.Types (defaultStyle)
import Golem.Syntax
import Golem.Typeset (PdfLayout (..), PlacedFigure (..), SetLine (..))
import Golem.Typeset.TextArt (textArtDrawing)
import Support
import System.FilePath ((</>))
import System.IO.Temp (withSystemTempDirectory)
import Test.Tasty
import Test.Tasty.HUnit

-- | The library of the repository, from the directory of golem-driver.
extensionsDir :: FilePath
extensionsDir = "../../extensions"

-- | The files of extensions/ as a project puts them in functions/.
libraryFiles :: IO [(FilePath, BS.ByteString)]
libraryFiles = forM ["kaomoji.emet", "aa.emet", "emoji.emet", "emoji-names.emet"] $ \f -> ("functions" </> f,) <$> BS.readFile (extensionsDir </> f)

-- | The fake fonts with an outline for every glyph: a square of half an em from the origin.
outlineFonts :: LoadedFonts
outlineFonts = fakeFonts {lfGlyphOutline = \_ _ -> OutlinePath [OutlineMove (0, 0), OutlineLine (1 / 2, 0), OutlineLine (1 / 2, 1 / 2), OutlineClose]}

outlineProvider :: FontProvider
outlineProvider = FontProvider (\_ _ _ _ -> pure (Right outlineFonts))

-- | The style of the tests: horizontal, 12 characters of 10pt, the fake body and a role heading for both scripts.
style :: BS.ByteString
style = horizontalStyle <> fakeBody <> "\n[fonts.heading]\nja = \"fonts/h.otf\"\nlatin = \"fonts/h.otf\"\n"

verticalStyle :: BS.ByteString
verticalStyle = pdfStyle <> fakeBody

imports :: Text
imports = "@import functions/kaomoji.emet { kaomoji }\n@import functions/aa.emet { aa }\n@import functions/emoji.emet { emoji }\n\n"

-- | The layout of a chapter of the library with the fake fonts with outlines.
layoutOf :: BS.ByteString -> Text -> IO (PageGeometry, PdfLayout)
layoutOf st source = do
  files <- libraryFiles
  r <- layoutMiniFonts outlineProvider miniManifest st (imports <> source) (fakeFontFiles <> files)
  either (assertFailure . show . map (\d -> (diagCode d, diagMessage d))) pure r

-- | The boxes of the lines of a layout.
boxesOf :: PdfLayout -> [BoxContent]
boxesOf l = [c | sl <- Map.elems (plLines l), Box _ c <- lineItems (slLine sl)]

-- | The diagnostics of a build of a chapter of the library, and the project directory after it.
buildChapter :: [Target] -> BS.ByteString -> Text -> (FilePath -> BuildResult -> IO a) -> IO a
buildChapter targets st source k = withSystemTempDirectory "golem-0602" $ \tmp -> do
  files <- libraryFiles
  writeProject tmp (miniManifest <> "\n[targets.html]\n") st (imports <> source) (fakeFontFiles <> files)
  r <- build (defaultOptions tmp) {optTargets = Just targets, optFonts = outlineProvider}
  k tmp r

-- | The PDF a build wrote.
pdfOf :: BuildResult -> IO BS.ByteString
pdfOf r = case [p | p <- brWritten r, ".pdf" `isSuffixOf` p] of
  [p] -> BS.readFile p
  ps -> assertFailure (show (ps, brDiagnostics r))

codes :: Text -> [Diagnostic] -> [Diagnostic]
codes c = filter ((== DiagnosticCode c) . diagCode)

-- | The evaluated blocks of the chapter, with the diagnostics of the evaluation.
evaluated :: Text -> IO ([Block], [Diagnostic])
evaluated source = withSystemTempDirectory "golem-0602-eval" $ \tmp -> do
  files <- libraryFiles
  -- the figure of the bodies of @aa; the evaluation reads only that it is there
  writeProject tmp miniManifest style (imports <> source) (("a.png", "") : fakeFontFiles <> files)
  e <- evaluateProject Dev tmp >>= either (\f -> assertFailure (show (pfDiagnostics f)) >> fail "unreachable") pure
  pure (maybe [] (concatMap docBlocks . bookDocs) (evBook e), evDiagnostics e)

inlinesIn :: [Block] -> [Inline]
inlinesIn bs = concat [is | Block _ _ _ (Paragraph _ is) <- bs]

-- | The starts of the glyphs of a drawing along its lines: the first point of each path, by line.
glyphStarts :: D.ResolvedDrawing -> [(Rational, Rational)]
glyphStarts = \case
  D.Drawing _ _ _ items -> [p | D.Path _ _ (D.MoveTo p : _) <- items]
  D.PdfProgram {} -> []

kaomojiAaEmojiTests :: TestTree
kaomojiAaEmojiTests =
  testGroup
    "kaomoji, ASCII art and emoji shortcodes (root ADR 0602)"
    [ testCase "root ADR 0602 I2: a unit sets both scripts in the role it names" $ do
        (_, l) <- layoutOf style "あ[kaomoji font=heading: (´・ω・`)]い\n"
        [(lkFace (bcLook c), lkLatinFace (bcLook c)) | c <- boxesOf l, isUnit c] @?= [("heading", "heading")],
      testCase "root ADR 0602 I2: a unit without a role sets both scripts in the body role" $ do
        (_, l) <- layoutOf style "[kaomoji: (´・ω・`)]\n"
        [(lkFace (bcLook c), lkLatinFace (bcLook c)) | c <- boxesOf l, isUnit c] @?= [("body", "body")],
      testCase "root ADR 0602 I1: a unit longer than the line overflows whole with one G07167 and no G07105" $
        buildChapter [TargetPdf] style "[kaomoji: (((((((((((((((((((((((((((((((((((((((((((((((((((]\n" $ \_ r -> do
          length (codes "G07167" (brDiagnostics r)) @?= 1
          codes "G07105" (brDiagnostics r) @?= [],
      testCase "root ADR 0602 I1: a unit that fits gives no G07167" $
        buildChapter [TargetPdf] style "[kaomoji: (^_^)]\n" $
          \_ r -> codes "G07167" (brDiagnostics r) @?= [],
      testCase "root ADR 0602 I3: in vertical text a unit is one box turned as a whole, as wide as in horizontal text; upright follows the characters" $ do
        (_, h) <- layoutOf style "[kaomoji: (^_^)]\n"
        (_, v) <- layoutOf verticalStyle "[kaomoji: (^_^)]\n"
        (_, u) <- layoutOf verticalStyle "[kaomoji vertical=upright: (^_^)]\n"
        let unitsOf l = [(bcText c, boxKind c) | c <- boxesOf l, isUnit c]
        unitsOf h @?= [("(^_^)", KindUnitIdeograph)]
        unitsOf v @?= [("(^_^)", KindUnitIdeograph)]
        unitsOf u @?= [("(^_^)", KindUnitUprightIdeograph)],
      testCase "root ADR 0602 I9: a unit with a reading is a Span of it in the PDF and an image of it in HTML; the text drawn is the kaomoji" $
        buildChapter [TargetPdf, TargetHtml] style "あ[kaomoji alt=喜ぶ顔: ヽ(°∀°)ノ]い\n" $ \tmp r -> do
          codes "G07167" (brDiagnostics r) @?= []
          pdf <- pdfOf r
          let lines' = pdfStructureLines pdf
          [t | (_, ElementLine t) <- lines', "Span Alt=" `T.isPrefixOf` t] @?= ["Span Alt=\"喜ぶ顔\""]
          assertBool "the leaf of the Span is the kaomoji" (any (\(_, l) -> l == LeafLine "ヽ(°∀°)ノ") lines')
          html <- TE.decodeUtf8 <$> BS.readFile (tmp </> "build" </> "html" </> "a.html")
          assertBool (T.unpack html) ("role=\"img\" aria-label=\"喜ぶ顔\"" `T.isInfixOf` html),
      testCase "root ADR 0602 I9: a unit without a reading has no Span, no aria-label and no warning" $
        buildChapter [TargetPdf, TargetHtml] style "あ[kaomoji: (^_^)]い\n" $ \tmp r -> do
          [d | d <- brDiagnostics r, diagSeverity d /= Info] @?= []
          pdf <- pdfOf r
          [t | (_, ElementLine t) <- pdfStructureLines pdf, "Alt=" `T.isInfixOf` t] @?= []
          html <- TE.decodeUtf8 <$> BS.readFile (tmp </> "build" </> "html" </> "a.html")
          assertBool (T.unpack html) (not ("aria-label" `T.isInfixOf` html) && "white-space:nowrap" `T.isInfixOf` html),
      testCase "root ADR 0602 I4: a picture has a line for each line, its glyphs at the advances of its characters, spaces kept" $ do
        let art = TextArt ["\x3000 a  b", "c"] Nothing (Just "猫") (1 % 2)
        drawing <- either (assertFailure . T.unpack) pure (textArtDrawing outlineFonts defaultStyle (Sp (10 * 65536)) art)
        let starts = glyphStarts drawing
            ys = mapMaybe (\(_, y) -> Just y) starts
        -- 　(1) ␠(1/2) a(1/2) ␠ ␠ b on the first line, c on the second, at 10pt
        [x | (x, y) <- starts, Just y == listToMaybe ys] @?= [0, 10, 15, 20, 25, 30]
        length (Map.keys (Map.fromList [(y, ()) | y <- ys])) @?= 2
        D.drawingSize drawing @?= (35, 20),
      testCase "root ADR 0602 I4: a tab is two spaces" $ do
        let art t = TextArt [t] Nothing Nothing 1
            width t = either (const 0) (fst . D.drawingSize) (textArtDrawing outlineFonts defaultStyle (Sp (10 * 65536)) (art t))
        width "a\tb" @?= width "a  b",
      testCase "root ADR 0602 I5: a picture that fits takes its natural size" $ do
        (_, l) <- layoutOf style (aaOf 12 1)
        sizes l @?= [(ptSp 120, ptSp 10)],
      testCase "root ADR 0602 I5: a picture 1.5 times as wide is shrunk to 2/3 with no warning" $ do
        (_, l) <- layoutOf style (aaOf 18 1)
        near (sizes l) [(ptSp 120, ptSp (20 / 3))]
        warnings l @?= [],
      testCase "root ADR 0602 I5: a picture 3 times as wide is shrunk to 1/3 with one G07167" $ do
        (_, l) <- layoutOf style (aaOf 36 1)
        near (sizes l) [(ptSp 120, ptSp (10 / 3))]
        warnings l @?= ["G07167"],
      testCase "root ADR 0602: min-scale is the keyword argument of @aa for the scale of G07167" $ do
        (_, l) <- layoutOf style (T.replace "@aa " "@aa min-scale=0.3 " (aaOf 36 1))
        near (sizes l) [(ptSp 120, ptSp (10 / 3))]
        warnings l @?= [],
      testCase "root ADR 0602 I5: a picture higher than the column is shrunk by its height" $ do
        (geom, l) <- layoutOf style (aaOf 1 89)
        let room = fromIntegral (length (pgLineGrid geom) - 1) * pgLinePitch geom + pgFontSize geom
        case sizes l of
          [(along, across)] -> do
            assertBool (show (across, room)) (across <= room && across > room - ptSp 10)
            assertBool "the same scale both ways" (abs (unSp across - unSp along * 89) <= 89)
          other -> assertFailure (show other),
      testCase "root ADR 0602 I5: in a vertical book a picture is not turned and is shrunk by the same rule" $ do
        (_, l) <- layoutOf verticalStyle (aaOf 3 2)
        case sizes l of
          -- along the vertical lines its height, across them its width: 3 ems wide and 2 high
          [(along, across)] -> (unSp across % unSp along) @?= 3 / 2
          other -> assertFailure (show other),
      testCase "root ADR 0602 I7: a picture without alt gives one G02349, one with alt none" $ do
        (_, without) <- evaluated "@aa\n:::\n```\nab\n```\n:::\n\n@aa\n:::\n```\ncd\n```\n:::\n"
        (_, with) <- evaluated "@aa alt=猫\n:::\n```\nab\n```\n:::\n"
        length (codes "G02349" without) @?= 2
        codes "G02349" with @?= [],
      testCase "root ADR 0876 I1: every kind of block but a paragraph and a code block in the body of @aa is one G02831 of its name, and draws nothing" $ do
        let source = T.concat [aaBody ["甲", block, "乙"] | (_, block) <- otherBlocks]
        (bs, ds) <- evaluated source
        map diagMessage (codes "G02831" ds) @?= map (notLines . pure . fst) otherBlocks
        nub (map diagSeverity (codes "G02831" ds)) @?= [Error]
        pictures bs @?= [],
      testCase "root ADR 0876 I2: a body of paragraphs and code blocks alone keeps its lines and gives no error and no warning" $ do
        let bodies =
              [ ([], []),
                (["甲"], ["甲"]),
                (["甲", "```\na\n\n  b\n```"], ["甲", "a", "", "  b"]),
                (["```\n- 項\n## 見出し\n```"], ["- 項", "## 見出し"]),
                (["@style body indent=1zw\n甲", "乙"], ["甲", "乙"])
              ]
        (bs, ds) <- evaluated (T.concat (map (aaBody . fst) bodies))
        [diagMessage d | d <- ds, diagSeverity d `elem` [Error, Warning]] @?= []
        map (concatMap taLines . pictures . pure) bs @?= map snd bodies,
      testCase "root ADR 0876 I3: a call gives one G02831 with the kinds in the order of the first of each" $ do
        (_, ds) <- evaluated (aaBody ["甲", "- 項", "## 見出し", "- 項"])
        map diagMessage (codes "G02831" ds) @?= [notLines ["箇条書き", "見出し"]],
      testCase "root ADR 0876 I3: every pair of kinds is one G02831 for each call" $ do
        let pairs = [(a, b) | a <- otherBlocks, b <- otherBlocks]
        (_, ds) <- evaluated (T.concat [aaBody [snd a, "甲", snd b] | (a, b) <- pairs])
        map diagMessage (codes "G02831" ds) @?= [notLines (nub [fst a, fst b]) | (a, b) <- pairs],
      testCase "root ADR 0876 A2: G02831 is at the line of its @aa" $ do
        let source = "前。\n\n" <> aaBody ["甲", "- 項"] <> aaBody ["乙"] <> aaBody ["丙", "## 見出し", "---"]
            lineOf d = BS.count 10 (BS.take (spanStart (diagSpan d)) (TE.encodeUtf8 (imports <> source)))
            calls = [n | (n, l) <- zip [0 ..] (T.lines (imports <> source)), "@aa" `T.isPrefixOf` l]
        (_, ds) <- evaluated source
        map lineOf (codes "G02831" ds) @?= [n | (i, n) <- zip [0 :: Int ..] calls, i /= 1],
      testCase "root ADR 0602 I4: HTML writes a picture as an SVG image whose alternative text is its alt" $
        buildChapter [TargetHtml] style "@aa alt=猫\n:::\n```\nab\n```\n:::\n" $ \tmp r -> do
          [d | d <- brDiagnostics r, diagSeverity d == Error] @?= []
          html <- TE.decodeUtf8 <$> BS.readFile (tmp </> "build" </> "html" </> "a.html")
          assertBool (T.unpack html) ("images/golem-text-art/1.svg" `T.isInfixOf` html && "alt=\"猫\"" `T.isInfixOf` html)
          svg <- BS.readFile (tmp </> "build" </> "html" </> "images" </> "golem-text-art" </> "1.svg")
          assertBool "an SVG" ("<svg" `BS.isInfixOf` svg),
      testCase "root ADR 0794 I1: a picture drawn with characters is in black alone, cmyk for G09008 of golem preflight" $
        withSystemTempDirectory "golem-0794" $ \tmp -> do
          files <- libraryFiles
          writeProject tmp miniManifest style (imports <> "@aa alt=猫\n:::\n```\nab\n```\n:::\n") (fakeFontFiles <> files)
          let spacesUnder rules = do
                BS.writeFile (tmp </> "preflight.toml") rules
                p <- preflight (defaultPreflightOptions tmp) {poFonts = outlineProvider}
                v <- maybe (assertFailure (show (prDiagnostics p))) pure (prView p)
                length (concatMap pvImages (vwPages v)) @?= 1
                pure (map (lookup "color-space" . diagFacts) (codes "G09008" (prDiagnostics p)))
          spacesUnder "based-on = \"print\"\n" >>= (@?= [])
          spacesUnder "based-on = \"print\"\n[image-color-space]\nallowed = [\"gray\"]\n" >>= (@?= [Just (FactText "cmyk")]),
      testCase "root ADR 0403: the figure colour leaves the colour of a picture drawn with characters" $ do
        let svgOf st =
              buildChapter [TargetHtml] st "@aa alt=猫\n:::\n```\nab\n```\n:::\n" $ \tmp r -> do
                [d | d <- brDiagnostics r, diagSeverity d == Error] @?= []
                BS.readFile (tmp </> "build" </> "html" </> "images" </> "golem-text-art" </> "1.svg")
        plain <- svgOf style
        coloured <- svgOf (style <> "\n[figures]\ncolor = \"accent\"\n\n[color.swatches.accent]\ncmyk = [0, 100, 100, 0]\n")
        coloured @?= plain,
      testCase "root ADR 0620 I3: a Markdown stopped by a picture without outlines reports G08127, writes nothing and gives no G08136" $
        withSystemTempDirectory "golem-0620" $ \tmp -> do
          files <- libraryFiles
          writeProject tmp miniManifest style (imports <> "@aa alt=猫\n:::\n```\nab\n```\n:::\n") (fakeFontFiles <> files)
          let unreadable = FontProvider (\_ _ _ _ -> pure (Right fakeFonts {lfGlyphOutline = \_ _ -> OutlineReadFailure}))
          r <- build (defaultOptions tmp) {optTargets = Just [TargetMarkdown], optFonts = unreadable}
          [diagCode d | d <- brDiagnostics r, diagSeverity d == Error] @?= [DiagnosticCode "G08127"]
          codes "G08136" (brDiagnostics r) @?= []
          brWritten r @?= [],
      testCase "root ADR 0602 I6: a shortcode of the table is its emoji, an unknown one stays with one G02348" $ do
        (bs, ds) <- evaluated "[emoji: 完成 :tada: と :nosuchname:]\n"
        T.concat [t | Text _ t <- inlinesIn bs] @?= "完成 🎉 と :nosuchname:"
        length (codes "G02348" ds) @?= 1,
      testCase "root ADR 0602 I6: colons next to letters or digits are no shortcode" $ do
        (bs, ds) <- evaluated "[emoji: 時刻は 12:30:00、a:tada:b、:+1::-1:]\n"
        T.concat [t | Text _ t <- inlinesIn bs] @?= "時刻は 12:30:00、a:tada:b、👍👎"
        codes "G02348" ds @?= [],
      testCase "root ADR 0602 I6: each unknown shortcode gives its own G02348" $ do
        (_, ds) <- evaluated "[emoji: :nosuchname: :nosuchname: :tada:]\n"
        length (codes "G02348" ds) @?= 2,
      testCase "root ADR 0602: the three files of extensions/ read no file and use no effect of the driver" $ do
        files <- libraryFiles
        let table = Map.fromList (zip (map fst files) (zip (map FileId [1 ..]) (map snd files)))
            source p = pure (maybe (Left MissingFile) Right (Map.lookup p table))
        (ds, program) <- loadEmbedProgram source ["functions/kaomoji.emet", "functions/aa.emet", "functions/emoji.emet"]
        [d | d <- ds, diagSeverity d == Error] @?= []
        maybe (assertFailure "no program") (\p -> embedProgramRequirements p @?= []) program
    ]
  where
    aaBody :: [Text] -> Text
    aaBody blocks = "@aa alt=絵\n:::\n" <> T.intercalate "\n\n" blocks <> "\n\n:::\n\n"
    notLines :: [Text] -> Text
    notLines kinds = "@aa の本体に、絵の行にできないものがあります: " <> T.intercalate "、" kinds <> "。絵の全体を ``` で囲んで書きます"
    -- a block of each kind that is no line of a picture, with the name of the kind in G02831
    otherBlocks :: [(Text, Text)]
    otherBlocks =
      [ ("箇条書き", "- 項"),
        ("番号付きリスト", "+ 項"),
        ("定義リスト", "= 語\n  説明"),
        ("見出し", "## 見出し"),
        ("表", "| a | b |\n|---|---|\n| c | d |"),
        ("引用", "> 引用"),
        ("図版", "@figure a.png alt=図"),
        ("数式", "@math\n```\nx = 1\n```"),
        ("改ページ", "@page-break"),
        ("改ページ", "@page-break recto"),
        ("絵", "@aa alt=中\n```\nab\n```"),
        ("ほかの命令", "@column-break"),
        ("ほかの命令", "@need-lines 2"),
        ("ほかの命令", "@blank-line"),
        ("ほかの命令", "---"),
        ("ほかの命令", "@index"),
        ("ほかの命令", "@path d=\"M 0 0 L 1 1\" unit=mm")
      ]
    pictures bs = [t | Block _ _ _ (TextArtBlock t) <- bs]
    isUnit c = boxKind c `elem` [KindUnitIdeograph, KindUnitWestern, KindUnitUprightIdeograph, KindUnitUprightWestern]
    ptSp :: Rational -> Sp
    ptSp x = Sp (round (x * 65536))
    aaOf :: Int -> Int -> Text
    aaOf w h = "@aa alt=絵\n:::\n```\n" <> T.unlines (replicate h (T.replicate w "\x3000")) <> "```\n:::\n"
    sizes l = [(pfAlong f, pfAcross f) | f <- Map.elems (plFigures l)]
    -- equal but for the rounding of a sp
    near got want = assertBool (show (got, want)) (length got == length want && and [abs (a - a') <= 1 && abs (b - b') <= 1 | ((a, b), (a', b')) <- zip got want])
    warnings l = [c | d <- plNotices l, let DiagnosticCode c = diagCode d, c `elem` ["G07167", "G07039"]]
