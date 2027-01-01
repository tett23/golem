-- | Drop caps through the ordinary evaluation and layout pipeline (root ADR 0465).
module DropCapsSpec (dropCapsTests) where

import Data.ByteString qualified as BS
import Data.Containers.ListUtils (nubOrd)
import Data.Map.Strict qualified as Map
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Data.Text.IO qualified as TIO
import FramesSpec (layoutCodes, overflowCodes)
import Golem.Driver
import Golem.Layout.KnuthPlass (BoxContent (..), Item (..), Line (..))
import Golem.Layout.Look (Look (..))
import Golem.Layout.Paginate (PageOutAt (..), Slotted (..))
import Golem.LayoutSpec (PageGeometry (..), Rect (..))
import Golem.Length (Sp (..), Unit (..), toSp)
import Golem.Syntax
import Golem.Typeset (PdfLayout (..), PlacedFrame (..), SetLine (..), Shaped (..), Shaping (..))
import Support
import System.Directory (createDirectoryIfMissing, doesFileExist)
import System.FilePath ((</>))
import System.IO.Temp (withSystemTempDirectory)
import Test.Tasty
import Test.Tasty.HUnit

fs :: Sp
fs = 655360

dropStyle :: BS.ByteString -> BS.ByteString
dropStyle keys = horizontalStyle <> "\n[paragraph-styles.title]\nfirst-line-indent = \"1zw\"\n" <> keys

linesOf :: PdfLayout -> [SetLine]
linesOf = Map.elems . plLines

setLines :: PdfLayout -> [(Sp, [Item])]
setLines pl = [(slIndent sl, lineItems (slLine sl)) | sl <- linesOf pl]

buildDiagnostics :: Bool -> BS.ByteString -> T.Text -> IO [Diagnostic]
buildDiagnostics check style source = withSystemTempDirectory "golem-drop" $ \tmp -> do
  writeProject tmp miniManifest style source []
  brDiagnostics <$> build (defaultOptions tmp) {optTargets = Just [TargetPdf], optFonts = fakeProvider, optCheckOnly = check}

dropCapsTests :: [TestTree]
dropCapsTests =
  carriedNotePrefixTests
    <> prefixSourceTests
    <> prefixOutputTests
    <> additionalPrefixTests
    <> lastRowAloneTests
    <> unplaceableDropCapsTests
    <> integrationHeadingTests
    <> wrappedDropCapsTests
    <> wrappedInitialRowsTests
    <> frameDropCapsTests
    <> [ testCase "root ADR 0465 I2, I4: three-line drop cap shortens three lines and suppresses first-line indent" $ do
           (_, pl) <- layoutOk (dropStyle "drop-lines = 3\n") ("@style title\n" <> T.replicate 70 "あ" <> "\n") []
           let ls = linesOf pl
           assertBool "at least four lines" (length ls > 3)
           take 4 (map slIndent ls) @?= [4 * fs, 4 * fs, 4 * fs, 0]
           take 4 (map (lineTarget . slLine) ls) @?= [8 * fs, 8 * fs, 8 * fs, 12 * fs]
           let caps = [bcLook c | sl <- ls, Box _ c <- lineItems (slLine sl), lkSize (bcLook c) > fs]
           map lkSize caps @?= [4 * fs],
         testCase "root ADR 0465 I4: right alignment does not move the initial into later body lines" $ do
           (_, pl) <- layoutOk (dropStyle "drop-lines = 3\nalign = \"right\"\n") "@style title\nあいう\n" []
           let capStarts = [slIndent sl + bcPadStart c | sl <- linesOf pl, Box _ c <- lineItems (slLine sl), lkSize (bcLook c) > fs]
           capStarts @?= [0],
         testCase "root ADR 0465 I3: a one-character paragraph occupies the requested three lines" $ do
           (_, pl) <- layoutOk (dropStyle "drop-lines = 3\n") "@style title\nあ\n" []
           length (linesOf pl) @?= 3,
         testCase "root ADR 0465 I3: the three initial rows move together when only two rows remain" $ do
           let style = replaceIn "lines = 30" "lines = 5" (dropStyle "drop-lines = 3\n[paragraph-styles.body]\nfirst-line-indent = \"0zw\"\n")
           (_, pl) <- layoutOk style (T.replicate 36 "先" <> "\n\n@style title\nあ\n") []
           let positions = Map.fromList [(ident, (poNumber page, poColumn page)) | page <- plPages pl, (_, SLine ident) <- poSlots page]
           map (`Map.lookup` positions) [3, 4, 5] @?= replicate 3 (Just (2, 0)),
         testCase "root ADR 0465 I2: one row uses the ordinary glyph size but has no first-line indent" $ do
           (_, pl) <- layoutOk (dropStyle "drop-lines = 1\n") "@style title\nあいう\n" []
           take 1 (map slIndent (linesOf pl)) @?= [fs]
           [lkSize (bcLook c) | sl <- linesOf pl, Box _ c <- lineItems (slLine sl), not (T.null (bcText c))] @?= [fs, fs, fs],
         testCase "root ADR 0465 I2, I3: kept source lines apply the cap only to their first part" $ do
           (_, pl) <- layoutOk (dropStyle "drop-lines = 3\nline-breaks = \"keep\"\n") "@style title\n  あ\n  いうえ\n" []
           map slIndent (linesOf pl) @?= [4 * fs, 4 * fs, 4 * fs, fs]
           length [() | sl <- linesOf pl, Box _ c <- lineItems (slLine sl), lkSize (bcLook c) > fs] @?= 1,
         testCase "root ADR 0465 I2: the actual initial face supplies cap height, ignoring initial-style size" $ do
           let shape request text = [if shRole request == "heading" && text == "H" then glyph {shFace = 0} else glyph | glyph <- lfShape fakeFonts request text]
               fonts = fakeFonts {lfShape = shape, lfCapHeight = \face -> if face == 4 then 1 / 2 else 7 / 10}
               provider = FontProvider (\_ _ _ _ -> pure (Right fonts))
               style = dropStyle "drop-lines = 3\ninitial-style = \"cap\"\n[character-styles.cap]\nfont = \"heading\"\nsize = \"100pt\"\n[fonts.body]\nja = \"fonts/b.otf\"\n[fonts.heading]\nlatin = \"fonts/h.otf\"\n"
           laid <- layoutMiniFonts provider miniManifest style "@style title\nAbcd\n" fakeFontFiles
           (_, pl) <- either (assertFailure . show) pure laid
           [lkSize (bcLook c) | sl <- linesOf pl, Box _ c <- lineItems (slLine sl), bcText c == "A"] @?= [74 * 65536],
         testCase "root ADR 0465 I2: drop-gap is added to the advance on each shortened line" $ do
           (_, pl) <- layoutOk (dropStyle "drop-lines = 2\ndrop-gap = \"2pt\"\n") ("@style title\n" <> T.replicate 40 "あ" <> "\n") []
           take 3 (map slIndent (linesOf pl)) @?= [Sp 1769472, Sp 1769472, 0],
         testCase "root ADR 0465 I1, I7: list items ignore drop-lines and retain their lines" $ do
           let src = "@style title\n  - あいうえおかきくけこさしすせそ\n"
           (_, dropped) <- layoutOk (dropStyle "drop-lines = 3\n") src []
           (_, plain) <- layoutOk (dropStyle "") src []
           setLines dropped @?= setLines plain,
         testCase "root ADR 0465 I5: a reference diagnosed as non-text stays without a drop cap after resolution" $ do
           let source = "@label h\n# 題\n\n@style title\n[ref-title h]が先頭。\n"
               style = dropStyle "drop-lines = 3\n"
           ds <- buildDiagnostics True style source
           length (diagnosticsOf "G07143" ds) @?= 1
           (_, pl) <- layoutOk style source []
           [bcText box | sl <- linesOf pl, Box _ box <- lineItems (slLine sl), lkSize (bcLook box) == 4 * fs] @?= [],
         testCase "root ADR 0465 I5: unsupported initials warn once per paragraph, not for a list item" $ do
           ds <- buildDiagnostics True (dropStyle "drop-lines = 2\n") "@style title\n[ruby かん: 漢]です。\n\n@style title\n[tcy: 12]月。\n\n@style title\n  - [ruby じ: 字]です。\n"
           length (diagnosticsOf "G07143" ds) @?= 2,
         testCase "root ADR 0859 I2: a horizontal paragraph of drop-lines that starts with [tcy] has no drop cap, warns G07143 and sets the text as it is" $ do
           let style = dropStyle "drop-lines = 2\n"
               source = "@style title\n[tcy: 12]月。\n"
           ds <- buildDiagnostics True style source
           length (diagnosticsOf "G07143" ds) @?= 1
           (_, pl) <- layoutOk style source []
           (_, plain) <- layoutOk (dropStyle "") "@style title\n12月。\n" []
           let boxes l = [(bcText c, lkSize (bcLook c), w) | sl <- linesOf l, Box w c <- lineItems (slLine sl)]
           boxes pl @?= boxes plain,
         testCase "root ADR 0465 I2: HTML writes initial-letter and gap with excluded paragraphs marked" $ withSystemTempDirectory "golem-drop-html" $ \tmp -> do
           writeProject tmp (miniManifest <> "\n[targets.html]\n") (dropStyle "drop-lines = 3\ndrop-gap = \"2pt\"\n") "@style title\nあいうえお\n\n@style title\n  - あいうえお\n" []
           r <- build (defaultOptions tmp) {optTargets = Just [TargetHtml], optFonts = fakeProvider}
           filter isError (brDiagnostics r) @?= []
           css <- TIO.readFile (tmp </> "build/html/style.css")
           assertBool "initial-letter rule" ("p.ps-title:not([data-no-drop])::first-letter { initial-letter: 3; margin-inline-end: 2pt; }" `T.isInfixOf` css)
           page <- TIO.readFile (tmp </> "build/html/a.html")
           T.count "data-no-drop" page @?= 1
       ]

-- | A short start-side figure must not put later body rows under the initial.
wrappedDropCapsTests :: [TestTree]
wrappedDropCapsTests =
  [ testCase ("root ADR 0465 I4: short " <> T.unpack side <> " figure, " <> T.unpack writing <> ", " <> T.unpack placement) $ do
      imageFiles <- tinyImage
      let base = replaceIn "characters = 12" "characters = 20" (replaceIn "lines = 30" "lines = 10" (dropStyle "drop-lines = 3\n"))
          placed = if placement == "free" then replaceIn "[page.grid]" "[page.grid]\nalignment = \"free\"" base else base
          style = figStyle (replaceIn "writing-mode = \"horizontal\"" ("writing-mode = \"" <> writing <> "\"") placed)
          source = "@nonumber\n@figure images/tiny.jpg alt=\"t\" wrap=" <> side <> " width=1zw\n\n@style title\n" <> T.replicate 90 "あ" <> "\n"
      (_, pl) <- layoutOk style source imageFiles
      case [slIndent sl + bcPadStart box + lkSize (bcLook box) | sl <- linesOf pl, Box _ box <- lineItems (slLine sl), lkSize (bcLook box) > fs] of
        [rightEdge] -> assertBool (show (rightEdge, take 3 (map slIndent (linesOf pl)))) (all (>= rightEdge) (take 3 (map slIndent (linesOf pl))))
        other -> assertFailure (show other)
  | writing <- ["horizontal", "vertical"],
    placement <- ["grid", "free"],
    side <- ["start", "end"]
  ]

-- | The initial rows must remain together when a short figure ends at a page boundary.
wrappedInitialRowsTests :: [TestTree]
wrappedInitialRowsTests =
  [ testCase ("root ADR 0465 I3: wrapped initial rows move together, " <> T.unpack writing <> ", " <> T.unpack placement) $ do
      imageFiles <- tinyImage
      let base = replaceIn "characters = 12" "characters = 20" (replaceIn "lines = 30" "lines = 4" (dropStyle "drop-lines = 3\n[paragraph-styles.body]\nfirst-line-indent = \"0zw\"\n"))
          placed = if placement == "free" then replaceIn "[page.grid]" "[page.grid]\nalignment = \"free\"" base else base
          style = figStyle (replaceIn "writing-mode = \"horizontal\"" ("writing-mode = \"" <> writing <> "\"") placed)
          source = T.replicate 36 "先" <> "\n\n@nonumber\n@figure images/tiny.jpg alt=\"t\" wrap=start width=1zw\n\n@style title\n" <> T.replicate 90 "あ" <> "\n"
      (_, pl) <- layoutOk style source imageFiles
      let positions = Map.fromList [(ident, (poNumber page, poColumn page)) | page <- plPages pl, (_, SLine ident) <- poSlots page]
      case [ident | (ident, sl) <- Map.toList (plLines pl), Box _ box <- lineItems (slLine sl), lkSize (bcLook box) > fs] of
        [initial] -> map (`Map.lookup` positions) [initial, initial + 1, initial + 2] @?= replicate 3 (Just (2, 0))
        other -> assertFailure (show other)
  | writing <- ["horizontal", "vertical"],
    placement <- ["grid", "free"]
  ]

integrationHeadingTests :: [TestTree]
integrationHeadingTests =
  [ testCase "root ADR 0465 I7, root ADR 0468 I2: heading ignores drop-lines in its selected style" $ do
      let style = horizontalStyle <> "\n[paragraph-styles.h]\ndrop-lines = 3\n[headings.1]\nsize = \"10pt\"\n"
      (_, selected) <- layoutOk (style <> "paragraph-style = \"h\"\n") "# 題名\n" []
      (_, plain) <- layoutOk style "# 題名\n" []
      setLines selected @?= setLines plain,
    testCase "root ADR 0465 I2, I3, root ADR 0468 I2: heading next-style activates body drop caps" $ do
      let style = horizontalStyle <> "\n[paragraph-styles.h]\nnext-style = \"cap\"\n[paragraph-styles.cap]\ndrop-lines = 3\n[headings.1]\nsize = \"10pt\"\nparagraph-style = \"h\"\n"
      (_, pl) <- layoutOk style "# 題名\n\nあ\n" []
      length (linesOf pl) @?= 4
      length [() | sl <- linesOf pl, Box _ c <- lineItems (slLine sl), lkSize (bcLook c) > fs] @?= 1
  ]

-- | A hard drop-cap prefix must not use the ordinary empty-column keep fallback.
unplaceableDropCapsTests :: [TestTree]
unplaceableDropCapsTests =
  [ localOption hangTimeout $ testCase ("root ADR 0476 " <> invariant <> ": " <> label <> ", " <> T.unpack writing <> ", " <> T.unpack placement <> ", columns=" <> show (columns :: Int)) $ do
      let base = replaceIn "columns = 1" ("columns = " <> T.pack (show columns) <> "\ncolumn-gap = \"2zw\"") $ replaceIn "line-pitch = \"15pt\"" "line-pitch = \"10pt\"" (replaceIn "lines = 30" ("lines = " <> T.pack (show (capacity :: Int))) (dropStyle "drop-lines = 3\n")) <> pitch
          placed = if placement == "free" then replaceIn "[page.grid]" "[page.grid]\nalignment = \"free\"" base else base
          style = replaceIn "writing-mode = \"horizontal\"" ("writing-mode = \"" <> writing <> "\"") placed
      result <- layoutMini style (controls <> "@style title\nあ\n") []
      if fails
        then case result of
          Left ds -> map diagCode (filter isError ds) @?= [DiagnosticCode "G07145"]
          Right _ -> assertFailure "the hard initial rows were silently split"
        else do
          (_, layout) <- either (assertFailure . show) pure result
          let positions = [(poNumber page, poColumn page) | page <- plPages layout, (_, SLine ident) <- poSlots page, ident >= (if label == "enlargement is local to one column" then 1 else 0), ident < (if label == "enlargement is local to one column" then 4 else 3)]
          length positions @?= 3
          case positions of
            first : rest -> assertBool (show positions) (all (== first) rest)
            [] -> assertFailure "no initial rows"
          case expectedPage of
            Nothing -> pure ()
            Just n -> map fst positions @?= replicate 3 n
  | writing <- ["horizontal", "vertical"],
    placement <- ["grid", "free"],
    columns <- [1, 2],
    (label, invariant, capacity, controls, pitch, fails, expectedPage) <-
      [ ("exactly three rows", "I1, I3", 3, "", "", False, Just 1),
        ("one row over capacity", "I2", 2, "", "", True, Nothing),
        ("temporarily shortened column", "I1, I3", 3, "@page-lines -1\n", "", False, Just (if columns == 2 then 1 else 2)),
        ("temporarily enlarged column", "I1, I3", 2, "@page-lines +1\n", "", False, Just 1)
      ]
        <> [("enlargement is local to one column", "I2", 2, "@page-lines +1\n先\n\n", "", True, Nothing) | columns == 2]
        <> [("own line bands exceed capacity despite a fitting initial face", "I2", 4, "", "line-pitch = \"15pt\"\n", True, Nothing) | placement == "free"]
  ]

additionalPrefixTests :: [TestTree]
additionalPrefixTests =
  [ localOption hangTimeout $ testCase ("root ADR 0476 " <> invariant <> ": " <> label <> ", " <> T.unpack writing <> ", " <> T.unpack placement) $ do
      imageFiles <- if withFigure then tinyImage else pure []
      let base = replaceIn "characters = 12" "characters = 20" $ replaceIn "line-pitch = \"15pt\"" "line-pitch = \"10pt\"" $ replaceIn "lines = 30" ("lines = " <> T.pack (show (capacity :: Int))) (dropStyle keys)
          placed = if placement == "free" then replaceIn "[page.grid]" "[page.grid]\nalignment = \"free\"" base else base
          style = (if withFigure then (\st -> figStyle st <> "wrap-gap = \"0pt\"\n") else id) $ replaceIn "writing-mode = \"horizontal\"" ("writing-mode = \"" <> writing <> "\"") placed
          source = (if withFigure then "@nonumber\n@figure images/tiny.jpg alt=\"t\" wrap=start width=1zw\n\n" else "") <> "@style title\n" <> body
      result <- layoutMini style source imageFiles
      case expected of
        Just code -> case result of
          Left ds -> do
            let errors = filter isError ds
            if label == "joined padding makes initial too tall"
              then do
                assertBool (show errors) (not (null errors) && all ((== DiagnosticCode code) . diagCode) errors)
                Map.size (Map.fromList [(diagSpan err, ()) | err <- errors]) @?= length errors
              else map diagCode errors @?= [DiagnosticCode code]
          Right _ -> assertFailure "the unplaceable initial prefix succeeded"
        Nothing -> do
          _ <- either (assertFailure . show) pure result
          pure ()
  | writing <- ["horizontal", "vertical"],
    placement <- ["grid", "free"],
    (label, invariant, capacity, keys, body, withFigure, expected) <-
      [ ("withFigure initial one row over", "I2", 2, "drop-lines = 3\n", "あ\n", True, Just "G07145"),
        ("padding makes initial too tall", "I2", 4, "drop-lines = 3\nbackground = \"gray\"\npadding = \"10pt\"\n[color.swatches]\ngray = { cmyk = [0, 0, 0, 10] }\n", "あ\n", False, Just "G07145"),
        ("joined padding makes initial too tall", "I2", 4, "drop-lines = 3\nbackground = \"gray\"\npadding = \"10pt\"\n[color.swatches]\ngray = { cmyk = [0, 0, 0, 10] }\n", "あ\n\n@style title\nい\n", False, Just "G07145"),
        ("independently impossible note retains its code", "I5", 2, "drop-lines = 3\n", "あ[note: 注]\n", False, Just (if placement == "free" then "G07130" else "G07125")),
        ("initial rows and their own note", "I2", 4, "drop-lines = 3\n", "あ[note: 注]\n", False, Just "G07145"),
        ("ordinary keep remains soft", "I5", 2, "keep-first-lines = 3\n", T.replicate 60 "あ" <> "\n", False, Nothing),
        ("unsupported ruby initial remains ordinary", "I5", 2, "drop-lines = 3\n", "[ruby ア: あ]\n", False, Nothing)
      ]
  ]

{- | A paragraph of one row more than its initial rows in a column of the
initial rows alone: the last row goes on alone, where sending both on would
not end in the grid and the initial rows were cut in free alignment. The
verse line and the paragraph beside a figure do not take the initial rows
into their keep. In free alignment a column with a figure is not empty, and
a paragraph it does not hold as its keep asks goes on, drop cap or not.
-}
lastRowAloneTests :: [TestTree]
lastRowAloneTests =
  [ localOption hangTimeout $ testCase ("root ADR 0476 I1, I2: the row after the initial rows goes on alone, " <> label <> ", " <> T.unpack writing <> ", " <> T.unpack placement) $ do
      imageFiles <- if withFigure then tinyImage else pure []
      let base = replaceIn "line-pitch = \"15pt\"" "line-pitch = \"10pt\"" $ replaceIn "lines = 30" ("lines = " <> T.pack (show (capacity :: Int))) (dropStyle keys)
          placed = if placement == "free" then replaceIn "[page.grid]" "[page.grid]\nalignment = \"free\"" base else base
          style = (if withFigure then (\st -> figStyle st <> "wrap-gap = \"0pt\"\n") else id) $ replaceIn "writing-mode = \"horizontal\"" ("writing-mode = \"" <> writing <> "\"") placed
          source = (if withFigure then "@nonumber\n@figure images/tiny.jpg alt=\"t\" wrap=start width=1zw\n\n" else "") <> "@style title\nああ" <> note <> T.replicate 28 "あ" <> "\n" <> (if T.null note then "" else "\n@note k\n:::\n注。\n:::\n")
      (_, pl) <- layoutOk style source imageFiles
      [(poNumber page, length [() | (_, SLine _) <- poSlots page]) | page <- plPages pl] @?= if withFigure && placement == "free" then [(1, 0), (2, 3), (3, 1)] else [(1, 3), (2, 1)]
  | writing <- ["horizontal", "vertical"],
    placement <- ["grid", "free"],
    (label, keys, withFigure, note, capacity) <-
      [ ("line-breaks = keep", "drop-lines = 3\nline-breaks = \"keep\"\n", False, "", 3),
        ("line-breaks = keep with a note", "drop-lines = 3\nline-breaks = \"keep\"\n", False, "[note k]", 5),
        ("beside a figure", "drop-lines = 3\n", True, "", 3),
        ("beside a figure with a note", "drop-lines = 3\n", True, "[note k]", 5),
        ("line-breaks = keep beside a figure", "drop-lines = 3\nline-breaks = \"keep\"\n", True, "", 3),
        ("line-breaks = keep beside a figure with a note", "drop-lines = 3\nline-breaks = \"keep\"\n", True, "[note k]", 5)
      ]
  ]

prefixOutputTests :: [TestTree]
prefixOutputTests =
  [ localOption hangTimeout $
      testCase "root ADR 0476 I4, A2: failure cleans both PDF outputs and preserves other media" $
        withSystemTempDirectory "golem-hard-prefix-output" $ \tmp -> do
          let manifest = miniManifest <> "\n[targets.pdf-screen]\n"
              style rows = replaceIn "lines = 30" ("lines = " <> rows) (dropStyle "drop-lines = 3\n")
              source = "@style title\nあ\n"
              options = (defaultOptions tmp) {optTargets = Just [TargetPdf, TargetPdfScreen], optFonts = fakeProvider}
          writeProject tmp manifest (style "5") source []
          good <- build options
          filter isError (brDiagnostics good) @?= []
          length (brWritten good) @?= 3
          mapM_ (\path -> doesFileExist path >>= (@?= True)) (brWritten good)
          createDirectoryIfMissing True (tmp </> "build/html")
          createDirectoryIfMissing True (tmp </> "build/epub")
          BS.writeFile (tmp </> "build/html/keep.html") "keep html"
          BS.writeFile (tmp </> "build/epub/keep.epub") "keep epub"
          writeProject tmp manifest (style "2") source []
          bad <- build options
          map diagCode (filter isError (brDiagnostics bad)) @?= [DiagnosticCode "G07145"]
          brWritten bad @?= []
          mapM_ (\path -> doesFileExist path >>= (@?= False)) (brWritten good)
          BS.readFile (tmp </> "build/html/keep.html") >>= (@?= "keep html")
          BS.readFile (tmp </> "build/epub/keep.epub") >>= (@?= "keep epub"),
    localOption hangTimeout $
      testCase "root ADR 0476 I5, A3: web-only generation does not evaluate PDF capacity" $
        withSystemTempDirectory "golem-hard-prefix-web" $ \tmp -> do
          let manifest = miniManifest <> "\n[targets.html]\n[targets.epub]\n"
              style = replaceIn "lines = 30" "lines = 2" (dropStyle "drop-lines = 3\n")
          writeProject tmp manifest style "@style title\nあ\n" []
          output <- build (defaultOptions tmp) {optTargets = Just [TargetHtml, TargetEpub], optFonts = fakeProvider}
          filter isError (brDiagnostics output) @?= []
          assertBool "web outputs were generated" (not (null (brWritten output)))
  ]

prefixSourceTests :: [TestTree]
prefixSourceTests =
  [ localOption hangTimeout $ testCase "root ADR 0476 I2: a later wrapped prefix reports its own paragraph" $ do
      files <- tinyImage
      let style = figStyle (replaceIn "characters = 12" "characters = 20" $ replaceIn "line-pitch = \"15pt\"" "line-pitch = \"10pt\"" $ replaceIn "lines = 30" "lines = 3" $ dropStyle "drop-lines = 4\n") <> "wrap-gap = \"0pt\"\n"
          before = "@nonumber\n@figure images/tiny.jpg alt=\"t\" wrap=start width=2zw\n\nBefore.\n\n@style title\n"
      result <- layoutMini style (before <> "A.\n") files
      case result of
        Right _ -> assertFailure "the later hard prefix was split"
        Left ds -> do
          let errors = filter isError ds
          map diagCode errors @?= [DiagnosticCode "G07145"]
          assertBool (show errors) (all ((>= T.length before) . spanStart . diagSpan) errors)
  ]

-- | A carried note is temporary occupancy, not the normal empty-column capacity.
carriedNotePrefixTests :: [TestTree]
carriedNotePrefixTests =
  [ localOption hangTimeout $ testCase ("root ADR 0476 I1, I3: carried notes drain before the initial rows, " <> T.unpack writing <> ", " <> T.unpack placement) $ do
      let base = replaceIn "line-pitch = \"15pt\"" "line-pitch = \"10pt\"" $ replaceIn "lines = 30" "lines = 3" $ dropStyle "drop-lines = 3\n"
          placed = if placement == "free" then replaceIn "[page.grid]" "[page.grid]\nalignment = \"free\"" base else base
          style = replaceIn "writing-mode = \"horizontal\"" ("writing-mode = \"" <> writing <> "\"") placed
          source = "先[note k]。\n\n@style title\nあ\n\n@note k\n:::\n" <> T.concat ["注" <> T.pack (show i) <> "。\n\n" | i <- [1 .. 6 :: Int]] <> ":::\n"
      (_, pl) <- layoutOk style source []
      let initials = [ident | (ident, sl) <- Map.toList (plLines pl), Box _ box <- lineItems (slLine sl), lkSize (bcLook box) > fs]
          positions = Map.fromList [(ident, (poNumber page, poColumn page)) | page <- plPages pl, (_, SLine ident) <- poSlots page]
          notePages = [poNumber page | page <- plPages pl, not (null (poFootnotes page))]
      case initials of
        [initial] -> do
          let prefix = map (`Map.lookup` positions) [initial, initial + 1, initial + 2]
          case prefix of
            Just first : rest -> do
              assertBool (show prefix) (all (== Just first) rest)
              assertBool (show notePages) (length notePages >= 2)
              assertBool (show (prefix, notePages)) (all (< fst first) notePages)
            other -> assertFailure (show other)
        other -> assertFailure (show other)
  | writing <- ["horizontal", "vertical"],
    placement <- ["grid", "free"]
  ]

-- | A frame f set in the paragraph style title of 'dropStyle' with the keys, of a shape.
frameStyle :: BS.ByteString -> BS.ByteString -> BS.ByteString
frameStyle keys shape = dropStyle keys <> "\n[frames.f]\nparagraph-style = \"title\"\n" <> shape

-- | A square of 100pt at 20pt from the left and 300pt from the top, as 'FrameWritingModeSpec' has it.
squareFrame :: BS.ByteString
squareFrame = "x = \"20pt\"\ny = \"300pt\"\nwidth = \"100pt\"\nheight = \"100pt\"\n"

-- | A rectangle of a width and a height at 20pt from the left and 300pt from the top.
rectFrame :: BS.ByteString -> BS.ByteString -> BS.ByteString
rectFrame w h = "x = \"20pt\"\ny = \"300pt\"\nwidth = \"" <> w <> "\"\nheight = \"" <> h <> "\"\n"

-- | A circle of 60mm across, at the top left of the page.
circleFrame :: BS.ByteString
circleFrame = "path = \"M 60 30 C 60 46.5685 46.5685 60 30 60 C 13.4315 60 0 46.5685 0 30 C 0 13.4315 13.4315 0 30 0 C 46.5685 0 60 13.4315 60 30 Z\"\nunit = \"mm\"\n"

-- | The points of a star of five points, 120mm across, at the top left of the page, in mm from the top left.
starPoints :: [(Rational, Rational)]
starPoints = [(60, 0), (74.69, 39.77), (117.06, 41.46), (83.78, 67.73), (95.27, 108.54), (60, 85), (24.73, 108.54), (36.22, 67.73), (2.94, 41.46), (45.31, 39.77)]

-- | The star of 'starPoints' as a frame.
starFrame :: BS.ByteString
starFrame = "path = \"M 60 0 L 74.69 39.77 L 117.06 41.46 L 83.78 67.73 L 95.27 108.54 L 60 85 L 24.73 108.54 L 36.22 67.73 L 2.94 41.46 L 45.31 39.77 Z\"\nunit = \"mm\"\n"

{- | A parallelogram 140pt wide whose sides go 4pt to the right for each pt
down: each row starts 60pt to the right of the one above it, its
interval 100pt long.
-}
slantedFrame :: BS.ByteString
slantedFrame = "path = \"M 20 300 L 160 300 L 340 345 L 200 345 Z\"\nunit = \"pt\"\n"

-- | Whether a point is inside a polygon, by the crossings of a ray to the right.
insidePolygon :: [(Rational, Rational)] -> (Rational, Rational) -> Bool
insidePolygon ps (x, y) =
  odd (length [() | ((x0, y0), (x1, y1)) <- zip ps (drop 1 ps <> take 1 ps), (y0 > y) /= (y1 > y), x < x0 + (y - y0) * (x1 - x0) / (y1 - y0)])

{- | root ADR 0512 I1, I2 in a horizontal frame of an initial as wide as
its size: the initial starts at indent from the innermost start of its n
rows, and the text of each of those rows at the end of the initial and
drop-gap, each row as long as from there to the end of its slot.
-}
alignedInitial :: Sp -> Sp -> Int -> PlacedFrame -> Assertion
alignedInitial indent gap n f = case (frameInitials f, pfrLines f) of
  ([(0, size, start)], rows@((r0, _) : _)) | length rows >= n -> do
    let inner = maximum [rectX r | (r, _) <- take n rows]
        capStart = rectX r0 + start
    capStart @?= inner + indent
    [rectX r + slIndent sl | (r, sl) <- take n rows] @?= replicate n (capStart + size + gap)
    [lineTarget (slLine sl) | (_, sl) <- take n rows] @?= [rectW r - slIndent sl | (r, sl) <- take n rows]
  other -> assertFailure (show other)

-- | A source that puts a text in the frame f.
inFrame :: T.Text -> T.Text
inFrame text = "前。\n\n@frame f\n  " <> text <> "\n"

-- | The only frame f of a layout.
frameNamed :: PdfLayout -> IO PlacedFrame
frameNamed pl = case [f | placed <- Map.elems (plFrames pl), f <- placed, pfrName f == "f"] of
  [f] -> pure f
  other -> assertFailure (show (length other) <> " frames f")

-- | The initials of a frame: the line, the size, and where the initial starts from the start of the line's slot.
frameInitials :: PlacedFrame -> [(Int, Sp, Sp)]
frameInitials f = [(k, lkSize (bcLook c), slIndent sl + bcPadStart c) | (k, (_, sl)) <- zip [0 ..] (pfrLines f), Box _ c <- lineItems (slLine sl), lkSize (bcLook c) > fs]

-- | Where a slot of a frame starts along its line, the coordinate growing along the line, and its length.
alongStart, alongLength :: Bool -> Rect -> Sp
alongStart vertical r = if vertical then negate (rectY r + rectH r) else rectX r
alongLength vertical r = if vertical then rectH r else rectW r

-- | The lines of a frame: their slots' lengths, their indents and their targets.
frameRows :: Bool -> PlacedFrame -> [(Sp, Sp, Sp)]
frameRows vertical f = [(alongLength vertical r, slIndent sl, lineTarget (slLine sl)) | (r, sl) <- pfrLines f]

{- | The corners on the page of the em box of the initial of a horizontal
frame of n lines, an initial as wide as its size (the fake fonts): along
the lines from where it starts, across them from the top of the first
line to the bottom of the n-th.
-}
initialCorners :: Int -> PlacedFrame -> IO [(Sp, Sp)]
initialCorners n f = case (frameInitials f, map fst (pfrLines f)) of
  ([(0, size, start)], rows@(r0 : _))
    | rn : _ <- drop (n - 1) rows ->
        pure [(x, y) | x <- [rectX r0 + start, rectX r0 + start + size], y <- [rectY rn, rectY r0 + rectH r0]]
  other -> assertFailure (show other)

{- | root ADR 0510 I4: the initial starts at or after the start of each of
its n slots, and ends before the end of each and before the start of the
text of each of its n lines.
-}
clearOfSides :: Bool -> Int -> PlacedFrame -> Assertion
clearOfSides vertical n f = case (frameInitials f, pfrLines f) of
  ([(0, size, start)], rows@((r0, _) : _)) -> do
    assertBool "n lines" (length rows >= n)
    let from = alongStart vertical r0 + start
        to = from + size
    sequence_
      [ assertBool (show (k, from, to)) (from >= alongStart vertical r && to <= alongStart vertical r + alongLength vertical r && to <= alongStart vertical r + slIndent sl)
      | (k, (r, sl)) <- zip [0 :: Int ..] (take n rows)
      ]
  other -> assertFailure (show other)

-- | Drop caps in text frames (root ADR 0510).
frameDropCapsTests :: [TestTree]
frameDropCapsTests =
  [ testCase "root ADR 0510 I1: a frame without drop-lines sets its lines as before, without indent" $ do
      (_, pl) <- layoutOk (frameStyle "indent = \"1zw\"\n" squareFrame) (inFrame (T.replicate 28 "あ")) []
      f <- frameNamed pl
      frameRows False f @?= replicate 3 (100 * pt, 0, 100 * pt)
      frameInitials f @?= [],
    testCase "root ADR 0510 I1: drop-lines of another paragraph style leaves a frame as without it" $ do
      (_, with) <- layoutOk (frameStyle "\n[paragraph-styles.lead]\ndrop-lines = 3\n" squareFrame) (inFrame (T.replicate 28 "あ")) []
      (_, without) <- layoutOk (frameStyle "" squareFrame) (inFrame (T.replicate 28 "あ")) []
      a <- frameNamed with
      b <- frameNamed without
      [(r, setLineText sl, slIndent sl, lineTarget (slLine sl)) | (r, sl) <- pfrLines a] @?= [(r, setLineText sl, slIndent sl, lineTarget (slLine sl)) | (r, sl) <- pfrLines b],
    testCase "root ADR 0510 I2, I4, root ADR 0512 I4: a rectangular frame shortens its first three lines by indent, the initial and drop-gap" $ do
      (_, pl) <- layoutOk (frameStyle "drop-lines = 3\ndrop-gap = \"2pt\"\nindent = \"1zw\"\n" squareFrame) (inFrame (T.replicate 28 "あ")) []
      f <- frameNamed pl
      frameRows False f @?= replicate 3 (100 * pt, 52 * pt, 48 * pt) <> replicate 2 (100 * pt, 10 * pt, 90 * pt)
      frameInitials f @?= [(0, 40 * pt, 10 * pt)]
      clearOfSides False 3 f,
    testCase "root ADR 0510 I2, I4: a vertical frame shortens its first two columns" $ do
      (_, pl) <- layoutOk (frameStyle "drop-lines = 2\n" (squareFrame <> "writing-mode = \"vertical\"\n")) (inFrame (T.replicate 30 "あ")) []
      f <- frameNamed pl
      pfrVertical f @?= True
      frameRows True f @?= replicate 2 (100 * pt, 25 * pt, 75 * pt) <> replicate 2 (100 * pt, 0, 100 * pt)
      frameInitials f @?= [(0, 25 * pt, 0)]
      clearOfSides True 2 f,
    testCase "root ADR 0512 I1, I2, I3: a circular frame aligns its initial to the innermost start of its two rows, clear of their text" $ do
      (geom, pl) <- layoutOk (frameStyle "drop-lines = 2\n" circleFrame) (inFrame (T.replicate 60 "あ")) []
      f <- frameNamed pl
      case map (rectX . fst) (pfrLines f) of
        s0 : s1 : _ -> assertBool "the rows of the circle start apart" (s0 /= s1)
        other -> assertFailure (show other)
      alignedInitial 0 0 2 f
      [(i, t) | (_, i, t) <- drop 2 (frameRows False f)] @?= [(0, l) | (l, _, _) <- drop 2 (frameRows False f)]
      clearOfSides False 2 f
      corners <- initialCorners 2 f
      -- the path of four Bezier curves bulges out of the true circle by up to 0.03%; 0.1% is allowed
      let radius = toRational (unSp (toSp Mm 30))
          (cx, cy) = (radius, toRational (unSp (snd (pgPageSize geom))) - radius)
          inCircle (x, y) = (toRational (unSp x) - cx) ^ (2 :: Int) + (toRational (unSp y) - cy) ^ (2 :: Int) <= (radius * 1001 / 1000) ^ (2 :: Int)
      assertBool (show corners) (all inCircle corners),
    testCase "root ADR 0512 I1, I2, I3: a star-shaped frame aligns its initial to the innermost of its three rows, inside the star" $ do
      (geom, pl) <- layoutOk (frameStyle "drop-lines = 3\ndrop-gap = \"2pt\"\nindent = \"1zw\"\n" starFrame) (inFrame (T.replicate 60 "あ")) []
      f <- frameNamed pl
      assertBool "the rows of the star start apart" (length (nubOrd (map (rectX . fst) (take 3 (pfrLines f)))) > 1)
      alignedInitial (10 * pt) (2 * pt) 3 f
      clearOfSides False 3 f
      corners <- initialCorners 3 f
      let height = snd (pgPageSize geom)
          mm v = toRational (unSp v) / toRational (unSp (toSp Mm 1))
      assertBool (show corners) (all (\(x, y) -> insidePolygon starPoints (mm x, mm (height - y))) corners),
    testCase "root ADR 0512 I3: a slanted frame whose rows, aligned, leave the first no side is G07150 alone" $ do
      r <- layoutMini (frameStyle "drop-lines = 2\ndrop-gap = \"20pt\"\n" slantedFrame) (inFrame "あいう") []
      layoutCodes r @?= ["G07150"],
    testCase "root ADR 0465 I5, root ADR 0510: a frame paragraph of drop-lines that starts with a ruby warns G07143 once" $ do
      ds <- buildDiagnostics True (frameStyle "drop-lines = 2\n" squareFrame) "前。\n\n@frame f\n  [ruby かん: 漢]です。\n"
      length (diagnosticsOf "G07143" ds) @?= 1,
    testCase "root ADR 0510 I5: a one-character paragraph takes three lines of a frame" $ do
      (_, pl) <- layoutOk (frameStyle "drop-lines = 3\n" squareFrame) (inFrame "あ") []
      f <- frameNamed pl
      length (pfrLines f) @?= 3
      frameInitials f @?= [(0, 40 * pt, 0)],
    testCase "root ADR 0510 I6, root_adr0674_i2_last: three lines of a drop cap in a frame of two lines are the warning G07139 alone, and the paragraph is not split" $ do
      (_, pl) <- layoutOk (frameStyle "drop-lines = 3\n" (rectFrame "100pt" "30pt")) (inFrame "あいう") []
      overflowCodes pl @?= [("G07139", Warning)]
      f <- frameNamed pl
      length (pfrLines f) @?= 0,
    testCase "root ADR 0510 I6: a frame whose side lines would be 0 long is G07150 alone" $ do
      r <- layoutMini (frameStyle "drop-lines = 3\ndrop-gap = \"40pt\"\n" (rectFrame "80pt" "100pt")) (inFrame "あいう") []
      layoutCodes r @?= ["G07150"],
    testCase "root ADR 0510 I6: a frame whose side lines are 1pt long is set" $ do
      r <- layoutMini (frameStyle "drop-lines = 3\ndrop-gap = \"39pt\"\n" (rectFrame "80pt" "100pt")) (inFrame "あ") []
      layoutCodes r @?= [],
    testCase "root ADR 0510 I6: a master page's frame whose side lines would be 0 long is G07150 once" $ do
      r <- layoutMini (frameStyle "drop-lines = 3\ndrop-gap = \"40pt\"\n" (rectFrame "80pt" "100pt" <> TE.encodeUtf8 "text = \"あいう\"\n\n[masters.body]\nframes = [\"f\"]\n")) (T.replicate 800 "本" <> "\n") []
      layoutCodes r @?= ["G07150"],
    testCase "root ADR 0510 I2: a master page's frame takes the drop cap of its text" $ do
      (_, pl) <- layoutOk (frameStyle "drop-lines = 3\ndrop-gap = \"39pt\"\n" (rectFrame "80pt" "100pt" <> TE.encodeUtf8 "text = \"あ\"\n\n[masters.body]\nframes = [\"f\"]\n")) (T.replicate 800 "本" <> "\n") []
      f <- case concat (Map.elems (plFrames pl)) of
        first : _ -> pure first
        [] -> assertFailure "no frame"
      frameRows False f @?= replicate 3 (80 * pt, 79 * pt, pt)
      frameInitials f @?= [(0, 40 * pt, 0)]
  ]
    <> [ testCase ("root ADR 0510 I7: the initial of a frame is as large as that of the body, " <> T.unpack writing) $ do
           let style = replaceIn "lines = 30" "lines = 20" (replaceIn "writing-mode = \"horizontal\"" ("writing-mode = \"" <> writing <> "\"") (frameStyle "drop-lines = 3\n" squareFrame))
           (_, pl) <- layoutOk style "@style title\nあいうえお\n\n@frame f\n  かきくけこ\n" []
           f <- frameNamed pl
           let body = [lkSize (bcLook c) | sl <- linesOf pl, Box _ c <- lineItems (slLine sl), lkSize (bcLook c) > fs]
           body @?= [4 * fs]
           [size | (_, size, _) <- frameInitials f] @?= body
       | writing <- ["horizontal", "vertical"]
       ]
