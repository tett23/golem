{- | A sheet set before the whole book is evaluated (root ADR 0872): the
colour of what stands for a number that is not decided, in the drawing
commands of the PDF, and the numbers of page-values.json.

A number that is recorded as the text @?@ is set with the glyph of an
undecided one, and is not coloured: the two PDFs have the same glyphs at the
same places when the colour changes nothing else.
-}
module SheetNumbersSpec (sheetNumbersTests) where

import Control.Monad (forM_)
import Data.ByteString qualified as BS
import Data.ByteString.Char8 qualified as BC
import Data.IORef (newIORef, readIORef, writeIORef)
import Data.List (isSuffixOf, nub)
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Maybe (fromMaybe, isJust)
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Golem.Assemble (Book (..), Part (..))
import Golem.Assemble.Numbering
import Golem.Driver
import Golem.Driver.PageValues
import Golem.Driver.SheetPdf
import Golem.Evaluate
import Golem.Pdf.Sha256 (sha256)
import Golem.Project
import Golem.Project.Files (diskFiles)
import Golem.Syntax (FileId, Profile (..), hasErrors)
import Golem.TestSupport.Manifest (TestManifest (..), manifestToml, testManifest)
import Golem.Typeset.BookPages (noPages)
import Support
import System.FilePath ((</>))
import System.IO.Temp (withSystemTempDirectory)
import Test.Tasty
import Test.Tasty.HUnit
import Text.Printf (printf)

sheetNumbersTests :: TestTree
sheetNumbersTests =
  testGroup
    "a sheet before the whole book (root ADR 0872)"
    [ testCase "root ADR 0872 I10, I11: of a question mark of the manuscript and a number that is not decided on one line, the number alone is coloured, and nothing moves" $
        forM_ modes $ \mode -> inBook mode [("a.gm", "# 一\n"), ("b.gm", "本当?は[ref-number next]の?である。文字AV[ref-number next]?AV\n"), later] $ \root -> do
          undecided <- drawn root "b.gm" Nothing
          same <- drawn root "b.gm" (Just (labelled "?" "題"))
          length (coloured undecided) @?= 2
          coloured same @?= []
          map glyphOf (glyphs undecided) @?= map glyphOf (glyphs same)
          let mark = markOf undecided
          length (filter ((== mark) . dGlyph . glyphOf) (glyphs undecided)) @?= 5,
      testCase "root ADR 0872 I10: a number that is not decided in a coloured style and on a coloured ground is dark red on pale yellow" $
        forM_ modes $ \mode -> inBook mode [("a.gm", "# 一\n"), ("b.gm", "[style warn: 文字[ref-number next]文字]\n\n## 節\n"), later] $ \root -> do
          undecided <- drawn root "b.gm" Nothing
          -- the reference, and the chapter and the section of the heading, which has a ground, and of the running head
          length (coloured undecided) @?= 5
          forM_ (coloured undecided) $ \g -> (gInk g, gGround g) @?= (ink, Just ground),
      testCase "root ADR 0872 I10: a question mark in the title of a label of another sheet is not coloured" $
        inBook "horizontal" [("a.gm", "# 一\n"), ("b.gm", "[ref-title next]と[ref-number next]\n"), later] $ \root -> do
          titled <- drawn root "b.gm" (Just (labelled "二" "なぜ?"))
          coloured titled @?= []
          untitled <- drawn root "b.gm" Nothing
          length (coloured untitled) @?= 2,
      testCase "root ADR 0872 I9, I10: what is not decided in a running head, the number of an equation and the number of a note is coloured" $
        inBook "horizontal" [("a.gm", "# 一\n"), ("b.gm", "## 節\n\n文字[note: 注の文字]\n\n@math\n```math\nx = 1\n```\n"), later] $ \root -> do
          undecided <- drawn root "b.gm" Nothing
          let mark = markOf undecided
              marks = [g | g <- glyphs undecided, dGlyph (glyphOf g) == mark]
          -- two in the heading, the running head and the number of the equation, and one in the mark and the number of the note
          coloured undecided @?= marks
          length marks @?= 8,
      testCase "root ADR 0872 I10: a page that is not known is coloured, also in a sheet of the whole book" $
        inBook "horizontal" [("a.gm", "# 一\n"), ("b.gm", "文字[ref-page next]\n"), later] $ \root -> do
          whole <- wholeOf root
          pdf <- pdfOf root "b.gm" whole
          length (coloured pdf) @?= 1,
      testCase "root ADR 0872 I12: the PDF of the whole book has no such colour" $
        inBook "horizontal" [("a.gm", "# 一\n"), ("b.gm", "文字?[ref-number next]\n"), later] $ \root -> do
          r <- build (defaultOptions root) {optTargets = Just [TargetPdf]}
          pdf <- BS.concat <$> traverse BS.readFile (filter (".pdf" `isSuffixOf`) (brWritten r))
          assertBool "a PDF" (not (BS.null pdf))
          content <- BS.concat <$> inflateAll pdf
          assertBool "ink" (not (ink `BS.isInfixOf` content))
          assertBool "ground" (not (ground `BS.isInfixOf` content)),
      testCase "root ADR 0872 I3, I7: page-values.json gives back the numbers of the whole book" $
        inBook "horizontal" [("a.gm", "@label one\n# 一\n\n文字[note: 注]\n"), ("b.gm", "## 節\n\n文字[note: 注]\n\n@math\n```math\nx = 1\n```\n"), later] $ \root -> do
          e <- wholeOf root
          let paths = Map.map (T.pack . sfPath) (projectSources (evProject e))
              book = fromMaybe (error "a book") (evBook e)
              written = pageValuesJson Nothing [] paths book noPages
          (readPageValues written >>= recordedNumbering Nothing) @?= (onSheets (`Map.lookup` paths) <$> bookNumbering book)
          fmap (map snSheet . nmSheets) (readPageValues written >>= recordedNumbering Nothing) @?= Just ["a.gm", "b.gm", "c.gm"],
      testCase "root ADR 0872 I3, root ADR 0848: the numbers of page-values.json are given for the publication that the book was read by alone" $
        inBook "horizontal" [("a.gm", "# 一\n"), later] $ \root -> do
          e <- wholeOf root
          let paths = Map.map (T.pack . sfPath) (projectSources (evProject e))
              book = fromMaybe (error "a book") (evBook e)
              editions = [Nothing, Just "editions/bunko.toml", Just "editions/large.toml"]
              given by publication = isJust (readPageValues (pageValuesJson by [] paths book noPages) >>= recordedNumbering publication)
          [(by, publication) | by <- editions, publication <- editions, given by publication] @?= [(p, p) | p <- editions],
      testCase "root ADR 0872 I1: a page-values.json without the numbers is read, and has none" $ do
        let old = "{\"version\":1,\"inputs\":{},\"labels\":{},\"marks\":{},\"headings\":[],\"sheets\":[]}"
        fmap (null . recordedNumbering Nothing) (readPageValues old) @?= Just True
    ]
  where
    modes = ["horizontal", "vertical"]
    later = ("c.gm", "@label next\n# 二\n")

-- | The record of a book whose only label is that of the last sheet, and that has none of the sheets.
labelled :: Text -> Text -> Numbering Text
labelled number title = Numbering 2 (Map.singleton "next" (LabelNumber "c.gm" (Just (NumberText number)) (Just (number, number)) title Nothing Nothing)) [] True []

-- | A glyph drawn, the colour it is in and that of the ground put under it last, when that is of the same colour group.
data Glyph = Glyph {glyphOf :: Drawn, gInk :: BS.ByteString, gGround :: Maybe BS.ByteString}
  deriving stock (Eq, Show)

ink, ground :: BS.ByteString
ink = "0 1 1 0.2 k"
ground = "0 0.05 0.3 0 k"

newtype Page = Page {glyphs :: [Glyph]}

coloured :: Page -> [Glyph]
coloured = filter ((== ink) . gInk) . glyphs

-- | The glyph of the question mark, from a page that has a coloured one.
markOf :: Page -> Int
markOf page = case nub (map (dGlyph . glyphOf) (coloured page)) of
  [g] -> g
  other -> error ("the coloured glyphs are not of one character: " <> show other)

-- | The glyphs of the content streams of a PDF with the colours they are drawn in.
readGlyphs :: BS.ByteString -> [Glyph]
readGlyphs = go [] ("", Nothing) "" . BC.lines
  where
    go _ _ _ [] = []
    go stack now@(colour, under) font (l : rest)
      | l == "q" = go (now : stack) now font rest
      | l == "Q" = case stack of
          before : more -> go more before font rest
          [] -> go [] now font rest
      | (own, "k" : _) <- break (== "k") (BC.words l) = go stack (BC.unwords own <> " k", if colour == ground then under else Nothing) font rest
      | " re f" `BS.isInfixOf` l = go stack (colour, Just colour) font rest
      | "Tf" `elem` BC.words l = go stack now l rest
      | otherwise = [Glyph d colour under | d <- drawnGlyphs (BC.unlines [font, l])] <> go stack now font rest

-- | The sheet alone with the numbers of the record given.
drawn :: FilePath -> FilePath -> Maybe (Numbering Text) -> IO Page
drawn root sheet record = partOf root sheet record >>= pdfOf root sheet

pdfOf :: FilePath -> FilePath -> Evaluated -> IO Page
pdfOf root sheet e = do
  assertBool (show (evDiagnostics e)) (not (hasErrors (evDiagnostics e)))
  approved <- traverse (\f -> (,0) . T.concat . map (T.pack . printf "%02x") . BS.unpack . sha256 <$> BS.readFile (root </> f)) ["fonts/ja.otf", "fonts/latin.otf", "fonts/math.otf"]
  r <- buildSheetPdf (SheetRequest root (diskFiles root) Map.empty sheet (root </> "out") Nothing (Set.fromList approved)) e
  case r of
    Right SheetBuilt {soPdf = path} -> Page . readGlyphs . BS.concat <$> (BS.readFile path >>= inflateAll)
    Right (SheetNeedsFonts fonts) -> assertFailure ("fonts to approve: " <> show (length fonts))
    Left why -> assertFailure (T.unpack (T.unlines why))

wholeOf :: FilePath -> IO Evaluated
wholeOf root = evaluateProject Dev root >>= either (assertFailure . show . pfDiagnostics) pure

-- | The sheet evaluated in the place of the book, taken while the whole book is evaluated.
partOf :: FilePath -> FilePath -> Maybe (Numbering Text) -> IO Evaluated
partOf root sheet record = do
  taken <- newIORef Nothing
  whole <- evaluateProjectBy (runner taken) (diskFiles root) Map.empty Dev root
  readIORef taken >>= maybe (assertFailure ("S0 did not start: " <> either (show . pfDiagnostics) (show . evDiagnostics) whole)) pure
  where
    runner taken prepared = do
      let project = prProject prepared
          files = Map.fromList [(T.pack (sfPath sf), fid) | (fid, sf) <- Map.toList (projectSources project)] :: Map Text FileId
          asked = files Map.! T.pack sheet
          results = foldl' (\done fid -> maybe done (\r -> Map.insert fid r done) (prSheet prepared done fid)) Map.empty (projectOrder project)
          at = Set.fromList [i | (i, (fid, _)) <- zip [0 ..] (projectChapters project), fid == asked]
      writeIORef taken (Just (prPart prepared project (Map.restrictKeys results (Set.singleton asked)) (Part at (onSheets (`Map.lookup` files) <$> record))))
      pure results

-- | A book of the sheets given in a writing mode, with numbers that have those of their chapters.
inBook :: Text -> [(FilePath, Text)] -> (FilePath -> IO a) -> IO a
inBook mode sheets act = withSystemTempDirectory "golem-sheet-numbers" $ \root -> do
  fonts <- traverse (\(to, from) -> (to,) <$> BS.readFile ("../../samples/math/fonts/" <> from)) [("fonts/ja.otf", "NotoSerifJP-Regular.otf"), ("fonts/latin.otf", "SourceSerif4-Regular.otf"), ("fonts/math.otf", "STIX2Math.otf")]
  writeFiles root fonts
  writeFiles
    root
    ( [ ("manifest.toml", TE.encodeUtf8 (foldl' inBody (manifestToml testManifest {tmTargets = ["pdf"], tmChapters = map (T.pack . fst) sheets}) (map (T.pack . fst) sheets))),
        ("style.toml", TE.encodeUtf8 style)
      ]
        <> [(path, TE.encodeUtf8 text) | (path, text) <- sheets]
    )
  act root
  where
    inBody manifest path = T.replace ("\"" <> path <> "\"") ("{ file = \"" <> path <> "\", master = \"body\" }") manifest
    style =
      T.unlines
        [ "[page]",
          "size = \"A5\"",
          "binding = \"" <> (if mode == "vertical" then "right" else "left") <> "\"",
          "writing-mode = \"" <> mode <> "\"",
          "[page.grid]",
          "font-size = \"9pt\"",
          "characters = 24",
          "lines = 15",
          "line-pitch = \"16pt\"",
          "position = { top = \"18mm\", gutter = \"20mm\" }",
          "[color.swatches]",
          "shade = { cmyk = [30, 0, 0, 0] }",
          "alarm = { cmyk = [0, 60, 0, 0] }",
          "[character-styles.warn]",
          "color = \"alarm\"",
          "[headings.1]",
          "number = \"第{n}章\"",
          "[headings.2]",
          "number = \"{1}.{n}\"",
          "background = \"shade\"",
          "[notes]",
          "numbering = \"book\"",
          "[masters.body]",
          "running-head = { position = \"top-outside\", even = \"heading.2.numbered\", odd = \"heading.2.numbered\" }",
          "[fonts.body]",
          "ja = \"fonts/ja.otf\"",
          "latin = \"fonts/latin.otf\"",
          "[fonts.math]",
          "latin = \"fonts/math.otf\"",
          "[math]",
          "number = \"({chapter}.{n})\""
        ]
