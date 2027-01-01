{- | What the PDF gives to screen readers of a ruby, ruby-speech of
[targets.pdf], [targets.pdf-screen] and [pdf-outputs] (root ADR 0888): its
base alone, or its base and its reading.
-}
module RubySpeechSpec (rubySpeechTests) where

import Control.Monad (forM, forM_, unless, when)
import Data.ByteString qualified as BS
import Data.ByteString.Char8 qualified as BC
import Data.Char (toUpper)
import Data.List (isSuffixOf, mapAccumL)
import Data.Map.Strict qualified as Map
import Data.Maybe (isJust, listToMaybe)
import Data.Set qualified as Set
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Golem.Driver
import Golem.Driver.Galley (GalleyRequest (..))
import Golem.Driver.SheetPdf (SheetOutcome (..), SheetRequest (..), buildSheetPdf)
import Golem.Pdf.Sha256 (sha256)
import Golem.Project (pdfOutputName)
import Golem.Project.Files (diskFiles)
import Golem.Syntax
import Golem.TestSupport.Manifest (TestManifest (..), manifestToml, testManifest)
import Support
import System.Exit (ExitCode (..))
import System.FilePath ((</>))
import System.IO.Temp (withSystemTempDirectory)
import System.Process (readProcessWithExitCode)
import Test.Tasty
import Test.Tasty.HUnit
import Text.Printf (printf)

-- | The manifest without a target, and a table of it.
manifestOf :: [BS.ByteString] -> BS.ByteString
manifestOf tables = TE.encodeUtf8 (manifestToml testManifest {tmTargets = []}) <> BS.concat tables

-- | [targets.pdf] of the keys given.
pdfTable :: BS.ByteString -> BS.ByteString
pdfTable keys = "\n[targets.pdf]\n" <> keys

speech :: BS.ByteString -> BS.ByteString
speech value = "ruby-speech = \"" <> value <> "\"\n"

{- | The two writing modes: twelve characters to a line, and one long enough
for the sources of 'inputs'. The readings are red, so that the colour of a
glyph tells a reading too.
-}
modes :: [(String, BS.ByteString)]
modes = [("horizontal", styled horizontalStyle), ("vertical", styled vertical)]
  where
    vertical = replaceIn "lines = 30" "lines = 12" (replaceIn "characters = 12" "characters = 30" (replaceIn "\"horizontal\"" "\"vertical\"" horizontalStyle))
    styled s = s <> "\n[color.swatches]\nred = { cmyk = [0, 100, 100, 0] }\n\n[character-styles.accent]\ncolor = \"red\"\n\n[composition.ruby]\nreading-style = \"accent\"\n"

-- | The files a build of a one-chapter project wrote, by their paths from the root, and its errors.
buildFiles' :: BS.ByteString -> BS.ByteString -> T.Text -> [(FilePath, BS.ByteString)] -> (BuildOptions -> BuildOptions) -> IO ([Diagnostic], Map.Map FilePath BS.ByteString)
buildFiles' manifest style source files f = withSystemTempDirectory "golem-ruby-speech" $ \tmp -> do
  writeProject tmp manifest style source files
  r <- build (f (defaultOptions tmp) {optFonts = fakeProvider})
  written <- forM (brWritten r) $ \p -> (drop (length tmp + 1) p,) <$> BS.readFile p
  pure (filter isError (brDiagnostics r), Map.fromList written)

-- | The one PDF of a target of a project that has no errors.
pdfOf :: Target -> BS.ByteString -> BS.ByteString -> T.Text -> [(FilePath, BS.ByteString)] -> IO BS.ByteString
pdfOf target manifest style source files = do
  (errs, written) <- buildFiles' manifest style source files (\o -> o {optTargets = Just [target]})
  case (errs, [b | (p, b) <- Map.toList written, ".pdf" `isSuffixOf` p]) of
    ([], [pdf]) -> pure pdf
    _ -> assertFailure (show (errs, Map.keys written))

-- | The PDF for print with ruby-speech as given.
printWith :: BS.ByteString -> BS.ByteString -> T.Text -> IO BS.ByteString
printWith value style source = pdfOf TargetPdf (manifestOf [pdfTable (speech value)]) style source []

-- | A glyph of a page: the outermost marked content it is in, its colour, and what 'drawnGlyphs' reads of it.
data Marked = Marked
  { mdIn :: !BS.ByteString,
    mdColour :: !BS.ByteString,
    mdGlyph :: !Drawn
  }

{- | The glyphs of a content stream, each with the operator that opens the
outermost marked content it is in and with the colour set last ("k", "g" or "rg"),
which Q takes back.
-}
markedGlyphs :: BS.ByteString -> [Marked]
markedGlyphs content = zipWith (\(i, c) g -> Marked i c g) (go [] "" [] (BC.lines content)) (drawnGlyphs content)
  where
    go _ _ _ [] = []
    go open colour saved (l : rest) = case reverse (BC.words l) of
      op : _
        | op `elem` ["BDC", "BMC"] -> go (l : open) colour saved rest
        | op == "EMC" -> go (drop 1 open) colour saved rest
        | op == "Tj" -> (foldl (\_ outer -> outer) "" open, colour) : go open colour saved rest
      _ ->
        let (colour', saved') = foldl word (colour, saved) (zip (BC.words l) (drop 1 (BC.words l) <> [""]))
            word (c, s) (w, _) = case w of
              "q" -> (c, c : s)
              "Q" -> (foldr const "" s, drop 1 s)
              _ | w `elem` ["k", "g", "rg", "scn"] -> (l, s)
              _ -> (c, s)
         in go open colour' saved' rest

artifact :: Marked -> Bool
artifact = ("/Artifact << /Type /Layout" `BS.isPrefixOf`) . mdIn

-- | The characters of glyphs of the fake font, whose glyphs are the code points.
textOf :: [Marked] -> T.Text
textOf = T.pack . map (toEnum . dGlyph . mdGlyph)

-- | The glyphs of all the pages of a PDF.
glyphsOf :: BS.ByteString -> IO [Marked]
glyphsOf pdf = concatMap markedGlyphs <$> pageContents pdf

-- | A ruby of the structure tree: the lines in its RB, and the RT with what is in it.
type RubyElement = ([T.Text], [T.Text])

-- | The rubies of a structure tree in its order; nothing for one whose children are not an RB and an RT.
rubyElements :: BS.ByteString -> [Maybe RubyElement]
rubyElements pdf = go (map (\l -> (T.length (T.takeWhile (== ' ') l), T.strip l)) (T.lines (pdfStructureText pdf)))
  where
    go [] = []
    go ((d, "Ruby") : rest) =
      let (inner, following) = span ((> d) . fst) rest
          (base, reading) = break (T.isPrefixOf "RT" . snd) (drop 1 inner)
       in (if take 1 (map snd inner) == ["RB"] && length [() | (d', _) <- inner, d' == d + 2] == 2 then Just (map snd base, map snd reading) else Nothing) : go following
    go (_ : rest) = go rest

-- | The text drawn in the RB of a ruby, and its RT with what is in it.
summary :: Maybe RubyElement -> Maybe (T.Text, [T.Text])
summary = fmap (\(base, reading) -> (T.concat [T.dropAround (== '"') l | l <- base, "\"" `T.isPrefixOf` l], reading))

{- | The table of the boundary inputs of root ADR 0888: what it is, the
source, and each ruby by its base and the ActualText of its RT. The
readings are of hiragana and nothing else is.
-}
inputs :: [(String, T.Text, [(T.Text, T.Text)])]
inputs =
  [ ("a paragraph without a ruby", "本文一段落。\n", []),
    ("one ruby with a reading", "前[ruby かんじ: 漢字]後。\n", [("漢字", "かんじ")]),
    ("a segment without a reading", "前[ruby よみ: 読]無[ruby あと: 後]末。\n", [("読", "よみ"), ("後", "あと")]),
    ("adjacent rubies each on its base", "前[ruby かん: 漢][ruby じ: 字]後。\n", [("漢", "かん"), ("字", "じ")]),
    ("adjacent rubies set as one group ruby", "前[ruby かなかなかな: 漢][ruby じ: 字]後。\n", [("漢字", "かなかなかなじ")]),
    ("a ruby with a reading on the other side", "前[ruby か other=な: 漢]後。\n", [("漢", "か な")]),
    ("adjacent rubies with readings on both sides set as one", "前[ruby かなかなかな other=ひ: 漢][ruby じ other=ふ: 字]後。\n", [("漢字", "かなかなかなじ ひふ")]),
    ("a reference in the base", "@label a\n# 一章\n\n前[ruby よみ: 参[ref-title a]照]後。\n", [("参一章照", "よみ")]),
    ("a link in the base", "前[ruby よみ: [link \"https://example.com/\": 先]]後。\n", [("先", "よみ")]),
    ("a reading with emphasis marks", "前[ruby [kenten: よみ]: 点]後。\n", [("点", "よみ")])
  ]

hiragana :: Char -> Bool
hiragana c = c >= '\x3041' && c <= '\x3096'

-- | A PDF without its document ID and its instance ID, in the trailer and in the XMP.
withoutIds :: BS.ByteString -> BS.ByteString
withoutIds pdf = foldr blank pdf [i | i <- [fst (pdfIds pdf), snd (pdfIds pdf)], not (BS.null i)]
  where
    blank i = replaced (BC.map lower i) . replaced i . replaced (uuid (BC.map lower i))
    lower c = if c >= 'A' && c <= 'F' then toEnum (fromEnum c + 32) else c
    uuid b = BS.intercalate "-" [BS.take n (BS.drop from b) | (from, n) <- [(0, 8), (8, 4), (12, 4), (16, 4), (20, 12)]]
    replaced needle hay = case BS.breakSubstring needle hay of
      (a, b)
        | BS.null b -> a
        | otherwise -> a <> BS.replicate (BS.length needle) 48 <> replaced needle (BS.drop (BS.length needle) b)

intentStyle :: BS.ByteString
intentStyle = horizontalStyle <> "\n[color]\nintent = \"x.icc\"\n"

intentFiles :: [(FilePath, BS.ByteString)]
intentFiles = [("x.icc", "fake profile")]

named :: Target
named = maybe TargetPdf TargetNamedPdf (pdfOutputName "press")

rubySource :: T.Text
rubySource = "# 一章\n\n前[ruby かんじ: 漢字]後[ruby か other=な: 漢]。\n"

rubySpeechTests :: TestTree
rubySpeechTests =
  testGroup
    "what screen readers get of a ruby (root ADR 0888)"
    ( concat
        [ [ testCase ("root ADR 0888 I1: " <> what <> ", " <> mode <> ": each Ruby is its RB, then an RT of no children with the reading as ActualText") $ do
              pdf <- printWith "base" style source
              map summary (rubyElements pdf) @?= [Just (base, ["RT ActualText=\"" <> reading <> "\""]) | (base, reading) <- rubies],
            testCase ("root ADR 0888 I2: " <> what <> ", " <> mode <> ": the glyphs of the readings are in artifacts of layout, and those of the bases in the RB") $ do
              pdf <- printWith "base" style source
              glyphs <- glyphsOf pdf
              let (silent, spoken) = (filter artifact glyphs, filter (("/MCID" `BS.isInfixOf`) . mdIn) glyphs)
                  readings = T.filter (/= ' ') (T.concat (map snd rubies))
              -- the marks of kenten were artifacts before
              T.filter hiragana (textOf silent) `sameCharacters` readings
              T.filter hiragana (textOf spoken) @?= ""
              map (fmap fst . summary) (rubyElements pdf) @?= map (Just . fst) rubies,
            testCase ("root ADR 0888 I2: " <> what <> ", " <> mode <> ": the RB is that of \"both\", its references and links with it") $ do
              base <- printWith "base" style source
              both <- printWith "both" style source
              map (fmap fst) (rubyElements base) @?= map (fmap fst) (rubyElements both),
            testCase ("root ADR 0888 I4: " <> what <> ", " <> mode <> ": the glyphs, their places and their colours are those of \"both\"") $ do
              base <- printWith "base" style source >>= glyphsOf
              both <- printWith "both" style source >>= glyphsOf
              let place g = (mdColour g, dFont (mdGlyph g), dSize (mdGlyph g), dGlyph (mdGlyph g), dMatrix (mdGlyph g), dX (mdGlyph g), dY (mdGlyph g))
              assertBool "glyphs" (not (null base))
              map place base @?= map place both
          ]
        | (mode, style) <- modes,
          (what, source, rubies) <- inputs
        ]
        <> [ testCase ("root ADR 0888 I3, I4: a paragraph without a ruby has the same PDF with \"base\" and \"both\", " <> mode) $ do
               base <- printWith "base" style "本文一段落。\n"
               both <- printWith "both" style "本文一段落。\n"
               assertBool "the PDFs differ" (withoutIds base == withoutIds both)
           | (mode, style) <- modes
           ]
        <> [ testCase ("root ADR 0888 I3: the PDF of \"both\" is the one recorded before root ADR 0888, " <> mode) $ do
               both <- printWith "both" style (T.intercalate "\n" [source | (_, source, _) <- inputs])
               recorded <- BS.readFile ("test/golden/adr-0888-i3." <> mode <> ".pdf")
               assertBool "the PDFs differ" (withoutIds both == withoutIds recorded)
           | (mode, style) <- modes
           ]
        <> [extractedTextTest]
        <> defaultTests
        <> refusedTests
        <> [otherTargetsTest]
        <> concealedTests
        <> partialTests
        <> keptTests
    )
  where
    sameCharacters a b = assertEqual "characters" (T.unpack (T.concat (map T.singleton (sortText a)))) (sortText b)
    sortText t = concat [replicate n c | (c, n) <- Map.toAscList (Map.fromListWith (+) [(c, 1) | c <- T.unpack t])]

-- | I4: the text pdftotext reads.
extractedTextTest :: TestTree
extractedTextTest = testCase "root ADR 0888 I4, root ADR 0891 I4: pdftotext reads the same text from \"base\" and \"both\"" $ do
  tool <- pdftotextTool
  forM_ tool $ \pdftotext -> withSystemTempDirectory "golem-ruby-text" $ \tmp -> do
    ja <- BS.readFile "../../samples/kanikosen/fonts/NotoSerifJP-Regular.otf"
    forM_ modes $ \(mode, style) -> do
      texts <- forM ["base", "both"] $ \value -> do
        let dir = tmp </> mode </> BC.unpack value
        writeFiles dir [("keep", "")]
        writeProject dir (manifestOf [pdfTable (speech value)]) (style <> "\n[fonts.body]\nja = \"fonts/ja.otf\"\n") (T.intercalate "\n" ([source | (_, source, _) <- inputs] <> [source | (_, source, _, _) <- keptInputs])) [("fonts/ja.otf", ja)]
        pdf <- builtPdf (defaultOptions dir) >>= either (assertFailure . show) pure
        BS.writeFile (dir </> "book.pdf") pdf
        (code, out, err) <- readProcessWithExitCode pdftotext ["-enc", "UTF-8", dir </> "book.pdf", dir </> "book.txt"] ""
        assertEqual (out <> err) ExitSuccess code
        TE.decodeUtf8 <$> BS.readFile (dir </> "book.txt")
      case texts of
        [base, both] -> do
          assertBool "the bases and the readings are read" (all (`T.isInfixOf` T.filter (`notElem` (" \n" :: String)) base) ["漢字", "かんじ"])
          base @?= both
        _ -> assertFailure "two texts"

-- | I5: what a PDF has when ruby-speech is not written.
defaultTests :: [TestTree]
defaultTests =
  [ testCase ("root ADR 0888 I5: without ruby-speech, " <> what <> " is the PDF of \"" <> BC.unpack value <> "\"") $ do
      let make key = pdfOf target (manifestOf (tables key)) style rubySource files
      omitted <- make ""
      written <- make (speech value)
      assertBool "the PDFs differ" (withoutIds omitted == withoutIds written)
      [length (concat [ls | (_, ls) <- [r]]) | Just r <- rubyElements omitted] @?= replicate 2 (if value == "base" then 1 else 2)
  | (what, target, value, style, files, tables) <-
      [ ("a PDF of no declaration", TargetPdf, "base", horizontalStyle, [], \k -> [pdfTable k]),
        ("a PDF/X-4", TargetPdf, "base", intentStyle, intentFiles, \k -> [pdfTable k]),
        ("a PDF with pdfa", TargetPdf, "both", intentStyle, intentFiles, \k -> [pdfTable ("pdfa = \"2a\"\n" <> k)]),
        ("a PDF with pdfua", TargetPdf, "both", horizontalStyle, [], \k -> [pdfTable ("pdfua = \"1\"\n" <> k)]),
        ("a PDF with pdfa and pdfua", TargetPdf, "both", intentStyle, intentFiles, \k -> [pdfTable ("pdfa = \"2a\"\npdfua = \"1\"\n" <> k)]),
        ("a PDF for the screen of no declaration", TargetPdfScreen, "base", horizontalStyle, [], \k -> [pdfTable "pdfua = \"1\"\n", "\n[targets.pdf-screen]\n" <> k]),
        ("a PDF for the screen with pdfua", TargetPdfScreen, "both", horizontalStyle, [], \k -> [pdfTable "", "\n[targets.pdf-screen]\npdfua = \"1\"\n" <> k]),
        ("a named PDF with the pdfua of its target", named, "both", horizontalStyle, [], \k -> [pdfTable "pdfua = \"1\"\n", press "pdf" k]),
        ("a named PDF that takes back the pdfua of its target", named, "base", horizontalStyle, [], \k -> [pdfTable "pdfua = \"1\"\n", press "pdf" ("pdfua = \"none\"\n" <> k)]),
        ("a named PDF for the screen that takes back the pdfua of its target", named, "base", horizontalStyle, [], \k -> [pdfTable "", "\n[targets.pdf-screen]\npdfua = \"1\"\n", press "pdf-screen" ("pdfua = \"none\"\n" <> k)]),
        ("a named PDF with a pdfua of its own", named, "both", horizontalStyle, [], \k -> [pdfTable "", press "pdf" ("pdfua = \"1\"\n" <> k)])
      ]
  ]
    <> [ testCase "root ADR 0888 I5: a named PDF without ruby-speech has the value written in its target" $ do
           let make = pdfOf named
           inherited <- make (manifestOf [pdfTable (speech "both"), press "pdf" ""]) horizontalStyle rubySource []
           own <- make (manifestOf [pdfTable "", press "pdf" (speech "both")]) horizontalStyle rubySource []
           over <- make (manifestOf [pdfTable (speech "base"), press "pdf" (speech "both")]) horizontalStyle rubySource []
           rubyElements inherited @?= rubyElements own
           rubyElements over @?= rubyElements own
           map summary (rubyElements own) @?= [Just ("漢字", ["RT", "\"かんじ\""]), Just ("漢", ["RT", "\"かな\""])]
       ]

press :: BS.ByteString -> BS.ByteString -> BS.ByteString
press from keys = "\n[pdf-outputs.press]\nfrom = \"" <> from <> "\"\n" <> keys

-- | I6: every declaration with every value, in each table.
refusedTests :: [TestTree]
refusedTests =
  [ testCase ("root ADR 0888 I6: " <> what <> ": \"base\" with a declaration is G03449 at its value and writes no PDF, and every other combination writes it") $
      forM_ [(d, v) | d <- declarations, v <- ["", "both", "base"]] $ \(declared, value) -> do
        let manifest = manifestOf (tables declared (if BS.null value then "" else speech value))
            refused = not (BS.null declared) && value == "base"
            at = BS.length (fst (BS.breakSubstring "\"base\"" manifest))
        (errs, written) <- buildFiles' manifest intentStyle rubySource intentFiles (\o -> o {optTargets = Just [target]})
        assertEqual (show (declared, value)) [("G03449", at, at) | refused] [(code, spanStart (diagSpan d), spanEnd (diagSpan d)) | d <- errs, let DiagnosticCode code = diagCode d]
        when refused $ assertBool "the message" (all (("pdfa か pdfua を宣言した PDF では、ruby-speech に \"base\" を書けません" `T.isSuffixOf`) . diagMessage) errs)
        assertEqual (show (declared, value)) (not refused) (any (".pdf" `isSuffixOf`) (Map.keys written))
  | (what, target, declarations, tables) <-
      [ ("[targets.pdf]", TargetPdf, pdfDeclarations, \d k -> [pdfTable (d <> k)]),
        ("[targets.pdf-screen]", TargetPdfScreen, ["", "pdfua = \"1\"\n"], \d k -> [pdfTable "", "\n[targets.pdf-screen]\n" <> d <> k]),
        ("[pdf-outputs] with its own keys", named, pdfDeclarations, \d k -> [pdfTable "", press "pdf" (d <> k)]),
        ("[pdf-outputs] with the keys of its target", named, pdfDeclarations, \d k -> [pdfTable (d <> k), press "pdf" ""]),
        ("[pdf-outputs] with the declaration of its target", named, pdfDeclarations, \d k -> [pdfTable d, press "pdf" k])
      ]
  ]
    <> [ testCase "root ADR 0888 I6: the declaration is taken after [pdf-outputs] takes it back" $ do
           (errs, written) <- buildFiles' (manifestOf [pdfTable ("pdfua = \"1\"\n" <> speech "base"), press "pdf" "pdfua = \"none\"\n"]) horizontalStyle rubySource [] (\o -> o {optTargets = Just [named]})
           errs @?= []
           [length r | pdf <- Map.elems (Map.filterWithKey (\p _ -> ".pdf" `isSuffixOf` p) written), Just (_, r) <- rubyElements pdf] @?= [1, 1],
         testCase "root ADR 0888 I6: golem check reports it, and the other targets are written" $ do
           let manifest = manifestOf [pdfTable ("pdfua = \"1\"\n" <> speech "base"), "\n[targets.html]\n"]
           (checked, _) <- buildFiles' manifest horizontalStyle rubySource [] (\o -> o {optCheckOnly = True})
           map diagCode checked @?= [DiagnosticCode "G03449"]
           (errs, written) <- buildFiles' manifest horizontalStyle rubySource [] (\o -> o {optTargets = Just [TargetPdf, TargetHtml]})
           map diagCode errs @?= [DiagnosticCode "G03449"]
           (any (".pdf" `isSuffixOf`) (Map.keys written), any (".html" `isSuffixOf`) (Map.keys written)) @?= (False, True)
       ]
  where
    pdfDeclarations = ["", "pdfa = \"2a\"\n", "pdfua = \"1\"\n", "pdfa = \"2a\"\npdfua = \"1\"\n"]

-- | I7: the outputs that are not PDFs.
otherTargetsTest :: TestTree
otherTargetsTest = testCase "root ADR 0888 I7: HTML, EPUB, plain text and Markdown are the same with \"base\" and \"both\"" $ do
  outputs <- forM ["base", "both"] $ \value -> do
    (errs, written) <- buildFiles' (manifestOf [pdfTable (speech value), "\n[targets.html]\n\n[targets.epub]\n\n[targets.text]\n\n[targets.markdown]\n"]) horizontalStyle rubySource [] (\o -> o {optTargets = Just [TargetHtml, TargetEpub, TargetText, TargetMarkdown]})
    errs @?= []
    forM_ [".html", ".epub", ".txt", ".md"] $ \ext -> assertBool ext (any (ext `isSuffixOf`) (Map.keys written))
    pure written
  case outputs of
    [base, both] -> do
      Map.keys base @?= Map.keys both
      forM_ (Map.toList base) $ \(path, bytes) -> assertBool path (Map.lookup path both == Just bytes)
    _ -> assertFailure "two builds"

{- | A reading under a @hide of the page is in no ActualText (root ADR 0589):
the readings that the PDF still draws keep their RT. The line pitch is
15pt, and the first line is 18mm from the top.
-}
concealedTests :: [TestTree]
concealedTests =
  [ testCase ("root ADR 0888 I1, root ADR 0589 I1: " <> what) $ do
      let source = "前[ruby ひみつ: 漢字]後。\n\n中段。\n\n前[ruby よみ: 読]後。\n\n@hide page=1 x=20mm " <> rect <> "\n"
      pdf <- printWith "base" horizontalStyle source
      map summary (rubyElements pdf) @?= [Just ("漢字", ["RT ActualText=\"ひみつ\""]) | keepsFirst] <> [Just ("読", ["RT ActualText=\"よみ\""])]
      let actual = TE.encodeUtf16BE "ひみつ"
          hexOf = BS.concat [BC.pack [digits !! fromIntegral (b `div` 16), digits !! fromIntegral (b `mod` 16)] | b <- BS.unpack actual]
          digits = "0123456789ABCDEF"
      unless keepsFirst $ assertBool "the reading is nowhere in the PDF" (not (hexOf `BS.isInfixOf` BC.map toUpper pdf) && not (actual `BS.isInfixOf` pdf))
      glyphs <- glyphsOf pdf
      T.filter hiragana (textOf (filter (not . artifact) glyphs)) @?= ""
  | (what, rect, keepsFirst) <-
      [ ("a ruby under a hidden rectangle is gone with its reading", "y=14mm width=60mm height=8mm", False),
        ("a rectangle under another line leaves the readings", "y=24mm width=60mm height=2mm", True)
      ]
  ]
    <> [ testCase "root ADR 0888 I1, root ADR 0589 I1: a rectangle over the reading alone, or a part of it, takes the RT away" $
           forM_ ["x=20mm y=14mm width=60mm height=3mm", "x=24mm y=14mm width=1mm height=3mm"] $ \rect -> do
             pdf <- printWith "base" horizontalStyle ("前[ruby ひみつ: 漢字]後。\n\n@hide page=1 " <> rect <> "\n")
             let tree = T.lines (pdfStructureText pdf)
             assertEqual (T.unpack rect) [] (filter ("ActualText" `T.isInfixOf`) tree)
             assertBool "the base stays" (any ("\"漢字\"" `T.isInfixOf`) tree)
             assertBool "one ruby" (isJust (listToMaybe [() | l <- tree, T.strip l == "Ruby"]))
       ]

{- | The PDFs that do not go through the targets of a build: a sheet set
alone (root ADR 0830) and the galley (root ADR 0662).
-}
partialTests :: [TestTree]
partialTests =
  [ testCase "root ADR 0888 I1, I2, root ADR 0830: a sheet set alone has the RT of its own rubies, and their readings are artifacts" $ do
      made <- sheet (speech "base")
      case made of
        Right (Just pdf) -> do
          map summary (rubyElements pdf) @?= [Just ("漢字", ["RT ActualText=\"かんじ\""]), Just ("後", ["RT ActualText=\"あと\""])]
          contents <- pageContents pdf
          assertBool "a reading in the RT" (not (any ("/RT <<" `BS.isInfixOf`) contents))
        other -> assertFailure (either show (const "no PDF") other),
    testCase "root ADR 0888 I6, root ADR 0830: a sheet of a PDF with a declaration and \"base\" is refused with G03449 and not written" $ do
      made <- sheet ("pdfua = \"1\"\n" <> speech "base")
      case made of
        Left why -> assertBool (show why) (any ("G03449" `T.isPrefixOf`) why)
        Right _ -> assertFailure "the sheet is made",
    testCase "root ADR 0888 I6, root ADR 0662: a galley of a PDF with a declaration and \"base\" is refused with G03449 and not written" $ do
      (errs, written) <- buildFiles' (manifestOf [pdfTable ("pdfua = \"1\"\n" <> speech "base")]) horizontalStyle rubySource [] (\o -> o {optGalley = Just (GalleyRequest False Nothing)})
      map diagCode errs @?= [DiagnosticCode "G03449"]
      Map.keys written @?= []
  ]
  where
    sheet keys = sheetPdf horizontalStyle keys "# 二章\n\n前[ruby かんじ: 漢字]後[ruby あと: 後]。\n"

-- | The sheet b.gm of a book of two, of the style and the text given, with its font approved: why it is refused, or its PDF.
sheetPdf :: BS.ByteString -> BS.ByteString -> T.Text -> IO (Either [T.Text] (Maybe BS.ByteString))
sheetPdf style keys text = withSystemTempDirectory "golem-ruby-sheet" $ \tmp -> do
  noto <- BS.readFile "../../samples/kanikosen/fonts/NotoSerifJP-Regular.otf"
  let manifest = TE.encodeUtf8 (manifestToml testManifest {tmChapters = ["a.gm", "b.gm"], tmTargets = []}) <> pdfTable keys
      request = SheetRequest {srRoot = tmp, srFiles = diskFiles tmp, srTexts = Map.empty, srSheet = "b.gm", srOutputDir = tmp </> "sheet", srPageValues = Nothing, srApproved = Set.singleton (T.pack (concatMap (printf "%02x") (BS.unpack (sha256 noto))), 0)}
  writeProject tmp manifest (style <> "\n[fonts.body]\nja = \"fonts/ja.otf\"\n") "前[ruby まえ: 前]後。\n" [("b.gm", TE.encodeUtf8 text), ("fonts/ja.otf", noto)]
  evaluated <- evaluateProject Dev tmp >>= either (\_ -> fail "the project is not read") pure
  outcome <- buildSheetPdf request evaluated
  case outcome of
    Left why -> pure (Left why)
    Right SheetBuilt {soPdf = path} -> Right . Just <$> BS.readFile path
    Right (SheetNeedsFonts _) -> pure (Right Nothing)

{- | How long the base of each ruby is along the line to PDFKit, in pt (root
ADR 0891): from the PDF of "both", whose readings are in the RT, and the
bases of the rubies in the order drawn. The end of a character is its
origin and the size of its font.
-}
baseLengths :: [T.Text] -> BS.ByteString -> IO [Rational]
baseLengths bases both = concat . snd . mapAccumL page bases <$> pageContents both
  where
    page left content =
      let glyphs = markedGlyphs content
          starts = [i | (i, g, before) <- zip3 [0 ..] glyphs (Nothing : map Just glyphs), "/RT <<" `BS.isPrefixOf` mdIn g, fmap mdIn before /= Just (mdIn g)]
          (mine, rest) = splitAt (length starts) left
       in (rest, zipWith (lengthAt glyphs) starts mine)
    lengthAt glyphs at base =
      let from = at - T.length base
          (first, final, reading) = (glyphs !! from, glyphs !! (at - 1), glyphs !! at)
          start = case drop (from - 1) glyphs of
            before : _ | from > 0, abs (axis before - axis first) < 1, end before > along first -> (end before + along first) / 2
            _ -> along first
          stop = if along reading < end final then (end final + along reading) / 2 else end final
       in stop - start
    along = negate . ptToRational . dY . mdGlyph
    axis = ptToRational . dX . mdGlyph
    end g = along g + ptToRational (dSize (mdGlyph g))

-- | The children of an RT whose reading is kept, and those of one that has its text alone.
keptRT, silentRT :: T.Text -> [T.Text]
keptRT reading = ["RT", "\"" <> reading <> "\""]
silentRT reading = ["RT ActualText=\"" <> reading <> "\""]

-- | Checks I1, I2, I4 and I5 of root ADR 0891 for a source of one vertical PDF, and gives the lengths of the bases.
checkKept :: BS.ByteString -> T.Text -> [(T.Text, T.Text)] -> IO [Rational]
checkKept style source rubies = do
  base <- printWith "base" style source
  both <- printWith "both" style source
  lengths <- baseLengths (map fst rubies) both
  length lengths @?= length rubies
  let kept = [abs l <= 1 / 100 | l <- lengths]
      drawn = T.filter (/= ' ')
  map summary (rubyElements base) @?= [Just (b, if k then keptRT (drawn r) else silentRT r) | ((b, r), k) <- zip rubies kept]
  map summary (rubyElements both) @?= [Just (b, keptRT (drawn r)) | (b, r) <- rubies]
  glyphs <- glyphsOf base
  reference <- glyphsOf both
  map place glyphs @?= map place reference
  T.filter hiragana (textOf [g | g <- glyphs, "/RT <<" `BS.isPrefixOf` mdIn g]) @?= T.filter hiragana (T.concat [r | ((_, r), True) <- zip rubies kept])
  pure lengths
  where
    place g = (mdColour g, mdGlyph g)

{- | The table of the boundary inputs of root ADR 0891 with one ruby: what it
is, the source, the ruby, and what the length of its base is.
-}
keptInputs :: [(String, T.Text, (T.Text, T.Text), Rational -> Bool)]
keptInputs =
  [ ("a ruby at the end of a paragraph, of no length", "飯だ[ruby のこぎり: 鋸]\n", ("鋸", "のこぎり"), none),
    ("a ruby before a character, of a length over 0", "飯だ[ruby のこぎり: 鋸]は\n", ("鋸", "のこぎり"), (> 1)),
    ("a ruby of a length under 0", "飯だ[ruby のこぎりび: 鋸]\n", ("鋸", "のこぎりび"), (< (-1))),
    ("a length of 0.01pt", "飯だ[ruby のこぎり size=4.995pt: 鋸]\n", ("鋸", "のこぎり"), (== 1 / 100)),
    ("a length over 0.01pt", "飯だ[ruby のこぎり size=4.994pt: 鋸]\n", ("鋸", "のこぎり"), \l -> l > 1 / 100 && l < 13 / 1000),
    ("a length of a twenty-thousandth of a point under -0.01pt", "飯だ[ruby のこぎり size=5.005pt: 鋸]\n", ("鋸", "のこぎり"), (== (-201) / 20000)),
    ("a ruby after a closing bracket set close", T.replicate 10 "字" <> "「飯だ！」[ruby まかない: 賄]がドアーから身体の上半分をつき出して、口をあけた。\n", ("賄", "まかない"), none),
    ("a ruby at the start of a line, of a length over 0", "[ruby のこぎり: 鋸]は\n", ("鋸", "のこぎり"), (> 1)),
    ("a ruby at the start of the second line", T.replicate 25 "字" <> "「飯だ！」[ruby まかない: 賄]が出た、次。\n", ("賄", "まかない"), (> 1)),
    ("a ruby with a reading on the other side", "飯だ[ruby のこぎり other=き: 鋸]\n", ("鋸", "のこぎり き"), none)
  ]
  where
    none l = abs l <= 1 / 1000

keptTests :: [TestTree]
keptTests =
  [ testCase ("root ADR 0891 I1, I2, I4, I5: " <> what <> ": the reading is in the RT where the base has no length, and an artifact elsewhere") $ do
      lengths <- checkKept vertical source [ruby]
      assertBool (show lengths) (all expected lengths)
  | (what, source, ruby, expected) <- keptInputs
  ]
    <> [ testCase "root ADR 0891 I1, I2: each of 675 rubies of readings of one to nine characters has its reading in the RT where its base has no length, and nowhere else" $ do
           lengths <- checkKept vertical (T.intercalate "\n" [source | (source, _) <- many]) (map snd many)
           let kept = length (filter ((<= 1 / 100) . abs) lengths)
           assertBool (show kept) (kept > 0 && kept < length many),
         testCase "root ADR 0891 I3: the same rubies in horizontal text have an RT of no children with the reading as ActualText, and readings that are artifacts" $ do
           let sources = [(source, ruby) | (_, source, ruby, _) <- keptInputs] <> many
           pdf <- printWith "base" horizontalStyle (T.intercalate "\n" (map fst sources))
           map summary (rubyElements pdf) @?= [Just (base, silentRT reading) | (_, (base, reading)) <- sources]
           glyphs <- glyphsOf pdf
           T.filter hiragana (textOf [g | g <- glyphs, "/RT <<" `BS.isPrefixOf` mdIn g]) @?= "",
         testCase "root ADR 0891 I5: the PDF of \"both\" is the one recorded before root ADR 0891" $ do
           both <- printWith "both" vertical (T.intercalate "\n" [source | (_, source, _, _) <- keptInputs])
           recorded <- BS.readFile "test/golden/adr-0891-i5.vertical.pdf"
           assertBool "the PDFs differ" (withoutIds both == withoutIds recorded),
         testCase "root ADR 0891 I1, root ADR 0589 I1: a ruby of no length has no RT where a rectangle is over a part of its reading, and keeps its reading where the rectangle is elsewhere" $ do
           let hidden rect = printWith "base" vertical ("飯だ[ruby のこぎり: 鋸]\n\n@hide page=1 " <> rect <> "\n")
           apart <- hidden "x=20mm y=150mm width=5mm height=5mm"
           map summary (rubyElements apart) @?= [Just ("鋸", keptRT "のこぎり")]
           over <- hidden "x=82mm y=24mm width=1mm height=1mm"
           let tree = map T.strip (T.lines (pdfStructureText over))
           assertEqual "the RT" [] (filter ("RT" `T.isPrefixOf`) tree)
           assertBool "the base stays" ("\"鋸\"" `elem` tree)
           glyphs <- glyphsOf over
           let readings = filter (T.any hiragana . textOf . pure) glyphs
           assertBool "a part of the reading is drawn" (T.length (textOf readings) > 1)
           T.filter (/= 'だ') (textOf (filter (not . artifact) readings)) @?= "",
         testCase "root ADR 0891 I1, I2, root ADR 0830: a sheet set alone keeps the reading of a ruby of no length, and not that of a ruby before a character" $ do
           let text = "# 二章\n\n飯だ[ruby のこぎり: 鋸]\n\n飯だ[ruby のこぎり: 鋸]は\n"
           base <- sheetPdf vertical (speech "base") text >>= either (assertFailure . show) (maybe (assertFailure "no PDF") pure)
           map summary (rubyElements base) @?= [Just ("鋸", keptRT "のこぎり"), Just ("鋸", silentRT "のこぎり")]
       ]
  where
    vertical = snd (modes !! 1)
    many =
      [ (preceding <> "[ruby " <> reading <> ": " <> base <> "]" <> following <> "\n", (base, reading))
      | base <- ["志", "身体", "蟹工船"],
        n <- [1 .. 9],
        let reading = T.take n "あいうえおかきくけこ",
        preceding <- ["「だ！」", "だ", "漢", "、", ""],
        following <- ["が続く。", "", "。", "」と、", "漢字。"]
      ]
