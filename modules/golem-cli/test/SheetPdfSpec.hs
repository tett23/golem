{- | golem/sheetPdf of the language server (root ADR 0830): the PDF of one
sheet, against the PDF of the whole book by the runs and the pages of their
layout maps. Each test builds a small book in a temporary directory and
speaks to golem lsp as a process. The test font has few characters, so that
the text is of those it has.
-}
module SheetPdfSpec
  ( sheetPdfTests,
    severalSheets,
    withBook,
    Client,
    inServerWith,
    notify,
    answer,
    at,
    ask,
    askWith,
    approvedFonts,
    fontsAt,
    built,
    refused,
    refreshes,
    nextRefresh,
    buildWhole,
    buildWith,
    readJson,
    send,
    pagesOf,
    samePages,
    recorded,
    valuesOf,
    valuesPath,
    outDir,
    textAt,
    uriOf,
  )
where

import Control.Monad (forM, forM_, unless, when)
import Data.Aeson qualified as J
import Data.Aeson.Key qualified as Key
import Data.Aeson.KeyMap qualified as KeyMap
import Data.ByteString qualified as BS
import Data.ByteString.Char8 qualified as B8
import Data.ByteString.Lazy qualified as BL
import Data.Foldable (toList)
import Data.IORef (IORef, modifyIORef', newIORef, readIORef)
import Data.List (isPrefixOf, sort)
import Data.Map.Strict qualified as Map
import Data.Maybe (fromMaybe)
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Golem.Syntax.Sha256 (sha256)
import Golem.TestSupport.Manifest (TestManifest (..), manifestToml, testManifest)
import Numeric (showHex)
import System.Directory (canonicalizePath, copyFile, createDirectoryIfMissing, doesDirectoryExist, listDirectory)
import System.Exit (ExitCode (..))
import System.FilePath (takeDirectory, (</>))
import System.IO (Handle, IOMode (WriteMode), hFlush, hGetLine, hSetBinaryMode, withFile)
import System.IO.Temp (withSystemTempDirectory)
import System.Process (CreateProcess (..), StdStream (..), proc, readCreateProcessWithExitCode, terminateProcess, withCreateProcess)
import System.Timeout (timeout)
import Test.Tasty
import Test.Tasty.HUnit

sheetPdfTests :: TestTree
sheetPdfTests =
  testGroup
    "golem/sheetPdf (root ADR 0830)"
    [ testCase "root ADR 0830 I1, I2, I9: each sheet of a book is drawn as in the whole book, on the pages with something of it alone" $
        withBook severalSheets $ \root -> do
          whole <- buildWhole root
          values <- valuesOf root
          inServer root $ \client -> forM_ (map fst severalSheets) $ \sheet -> do
            r <- ask client root sheet (Just (valuesPath root)) >>= built
            assertEqual sheet (Just "current", Just "current") (textAt ["pageNumbers"] r, textAt ["position"] r)
            drawn <- pagesOf (outDir root </> "layout-map.json")
            let (first, count) = recorded sheet values
            assertEqual sheet (Just (J.Number (fromIntegral first))) (at ["firstPage", "physical"] r)
            assertBool sheet (not (null drawn))
            -- the table of contents may differ in its leaders, and its text is of the other sheets
            unless (sheet == "toc.gm") $ do
              samePages sheet [p | p@(_, runs) <- take count (drop (first - 1) whole), any (ofSheet sheet) runs] drawn
              assertBool sheet (all (\(_, runs) -> any (ofSheet sheet) runs) drawn),
      testCase "root ADR 0830 I1: the one sheet of a book is the whole book" $
        withBook [("a.gm", "# 本文\n\n" <> linesOf 25)] $ \root -> do
          whole <- buildWhole root
          inServer root $ \client -> do
            r <- ask client root "a.gm" (Just (valuesPath root)) >>= built
            (textAt ["pageNumbers"] r, textAt ["position"] r) @?= (Just "current", Just "current")
            pagesOf (outDir root </> "layout-map.json") >>= samePages "a.gm" whole,
      testCase "root ADR 0830 I1: the last sheet, which starts on an even page, has no blank page before it" $
        withBook [("a.gm", linesOf 5), ("b.gm", "@page-break verso\n\n" <> linesOf 15)] $ \root -> do
          whole <- buildWhole root
          inServer root $ \client -> do
            r <- ask client root "b.gm" (Just (valuesPath root)) >>= built
            at ["firstPage"] r @?= Just (J.object ["physical" J..= (2 :: Int), "shown" J..= ("2" :: Text)])
            pagesOf (outDir root </> "layout-map.json") >>= samePages "b.gm" (drop 1 whole),
      testGroup
        "root ADR 0830 I1, I9: a sheet whose paragraphs are beside the wrapped figure of the sheet before has its pages"
        [ testCase (what <> ", " <> T.unpack alignment) $
            withBook sheets $ \root -> do
              copyFile "../golem-driver/test/fixtures/figure-plates/images/gray.png" (root </> "figure.png")
              style <- TE.decodeUtf8 <$> BS.readFile (root </> "style.toml")
              BS.writeFile (root </> "style.toml") (TE.encodeUtf8 (T.replace "[page.grid]\n" ("[page.grid]\nalignment = \"" <> alignment <> "\"\n") style))
              whole <- buildWhole root
              values <- valuesOf root
              let numbered = zip [1 :: Int ..] whole
                  drawnOn sheet = [n | (n, (_, runs)) <- numbered, any (ofSheet sheet) runs]
              [(sheet, recorded sheet values) | (sheet, _) <- sheets] @?= [(sheet, (minimum ns, maximum ns - minimum ns + 1)) | (sheet, _) <- sheets, let ns = drawnOn sheet]
              [at ["startsPage"] s | Just (J.Array ss) <- [at ["sheets"] values], s <- toList ss] @?= map (Just . J.Bool) starts
              -- each page with text starts in a sheet whose text is on it (docs/adr/0195)
              starting <- readJson (root </> "build/pdf/pages.json")
              [(n, file) | J.Array ps <- [starting], p <- toList ps, Just (J.Success n) <- [J.fromJSON <$> at ["page"] p], Just file <- [textAt ["file"] p], n `notElem` drawnOn (T.unpack file)] @?= []
              inServer root $ \client -> forM_ (map fst sheets) $ \sheet -> do
                r <- ask client root sheet (Just (valuesPath root)) >>= built
                assertEqual sheet (Just "current", Just "current") (textAt ["pageNumbers"] r, textAt ["position"] r)
                pagesOf (outDir root </> "layout-map.json") >>= samePages sheet [p | (n, p) <- numbered, n `elem` drawnOn sheet]
        | alignment <- ["grid", "free"],
          (what, starts, sheets) <- besideSheets
        ],
      testGroup
        "root ADR 0830 I1: a sheet that page breaks start is on the side of the spread it has in the whole book"
        [ testCase (what <> ", bound on the " <> T.unpack binding) $
            withBook sheets $ \root -> do
              style <- TE.decodeUtf8 <$> BS.readFile (root </> "style.toml")
              BS.writeFile (root </> "style.toml") (TE.encodeUtf8 (T.replace "binding = \"left\"" ("binding = \"" <> binding <> "\"") style))
              whole <- buildWhole root
              values <- valuesOf root
              fst (recorded (fst (last sheets)) values) @?= page
              inServer root $ \client -> forM_ (map fst sheets) $ \sheet -> do
                r <- ask client root sheet (Just (valuesPath root)) >>= built
                assertEqual sheet (Just "current", Just "current") (textAt ["pageNumbers"] r, textAt ["position"] r)
                assertEqual sheet (Just (J.Number (fromIntegral (fst (recorded sheet values))))) (at ["firstPage", "physical"] r)
                pagesOf (outDir root </> "layout-map.json") >>= samePages sheet [p | p@(_, runs) <- whole, any (ofSheet sheet) runs]
        | binding <- ["left", "right"],
          (what, page, sheets) <- brokenSheets
        ],
      testCase "root ADR 0830 I1, I2: without the values of the whole book a sheet starts at page 1 whatever page breaks it starts with, and a break to the other side added to it moves it" $
        withBook [("a.gm", linesOf 3), ("b.gm", "@page-break\n\n" <> linesOf 14)] $ \root -> do
          inServer root $ \client -> do
            r <- ask client root "b.gm" Nothing >>= built
            (textAt ["position"] r, at ["firstPage", "physical"] r) @?= (Just "provisional", Just (J.Number 1))
          _ <- buildWhole root
          inServer root $ \client -> do
            open client root "b.gm"
            change client root "b.gm" ("@page-break recto\n\n" <> linesOf 14)
            r <- ask client root "b.gm" (Just (valuesPath root)) >>= built
            (textAt ["pageNumbers"] r, at ["firstPage", "physical"] r) @?= (Just "provisional", Just (J.Number 3)),
      testCase "root ADR 0830 I2: without the values of the whole book the page numbers are none, and the sheet is drawn" $
        withBook severalSheets $ \root -> inServer root $ \client -> do
          r <- ask client root "b.gm" Nothing >>= built
          (textAt ["pageNumbers"] r, textAt ["position"] r, at ["firstPage", "physical"] r) @?= (Just "none", Just "provisional", Just (J.Number 1))
          pagesOf (outDir root </> "layout-map.json") >>= assertBool "pages" . not . null
          BS.writeFile (root </> "broken.json") "{"
          broken <- ask client root "b.gm" (Just (root </> "broken.json")) >>= built
          textAt ["pageNumbers"] broken @?= Just "none",
      testCase "root ADR 0830 I2: one character changed in another sheet, not saved, makes the page numbers provisional" $
        withBook severalSheets $ \root -> do
          _ <- buildWhole root
          inServer root $ \client -> do
            open client root "d.gm"
            change client root "d.gm" (sheetText "d.gm" <> "\n本\n")
            r <- ask client root "c.gm" (Just (valuesPath root)) >>= built
            (textAt ["pageNumbers"] r, textAt ["position"] r) @?= (Just "provisional", Just "current"),
      testCase "root ADR 0830 I2: another font, or another golem, with the same manuscript makes the page numbers provisional" $
        withBook severalSheets $ \root -> do
          _ <- buildWhole root
          let values = valuesPath root
          written <- BS.readFile values
          let (before, rest) = BS.breakSubstring "\"typesetter:golem\":\"" written
              mark = BS.length "\"typesetter:golem\":\""
          BS.writeFile (root </> "other-golem.json") (before <> BS.take mark rest <> "x" <> BS.drop mark rest)
          inServer root $ \client -> do
            other <- ask client root "c.gm" (Just (root </> "other-golem.json")) >>= built
            textAt ["pageNumbers"] other @?= Just "provisional"
            copyFile "../golem-font/test/fonts/Andika-Regular.ttf" (root </> "fonts/latin.otf")
            replaced <- ask client root "c.gm" (Just values) >>= built
            textAt ["pageNumbers"] replaced @?= Just "provisional",
      testCase "root ADR 0830 I3, I5: an error in another sheet and a file that is not a manuscript are refused, and nothing is written" $
        withBook severalSheets $ \root -> do
          BS.writeFile (root </> "loose.gm") "a\n"
          inServer root $ \client -> do
            _ <- ask client root "b.gm" Nothing >>= built
            files <- tree root
            loose <- ask client root "loose.gm" Nothing
            assertBool (show loose) (refused loose)
            open client root "d.gm"
            change client root "d.gm" (sheetText "d.gm" <> "\n[ref-page nowhere]\n")
            r <- ask client root "b.gm" Nothing
            assertBool (show r) (refused r)
            tree root >>= (@?= files),
      testCase "root ADR 0830 I5, I8: a font that is not approved is asked for, and nothing is written; the fonts drawn are approved ones" $
        withBook severalSheets $ \root -> inServer root $ \client -> do
          files <- tree root
          approved <- approvedFonts root
          let latin = [f | f <- approved, at ["path"] f == Just "fonts/latin.otf"]
          asked <- askWith client root "b.gm" Nothing (outDir root) latin
          at ["result", "kind"] asked @?= Just "font-approval"
          [at ["path"] f | Just (J.Array fs) <- [at ["result", "fonts"] asked], f <- toList fs] @?= [Just "fonts/ja.otf"]
          tree root >>= (@?= files)
          _ <- ask client root "b.gm" Nothing >>= built
          layoutMap <- readJson (outDir root </> "layout-map.json")
          let drawn = [h | Just (J.Array is) <- [at ["inputs"] layoutMap], i <- toList is, Just (J.String n) <- [at ["name"] i], "font:" `T.isPrefixOf` n, Just h <- [at ["sha256"] i]]
          assertBool "fonts" (not (null drawn))
          forM_ drawn $ \h -> assertBool (show h) (Just h `elem` map (at ["sha256"]) approved),
      testCase "root ADR 0830 I3: only the folder of the request changes" $
        withBook severalSheets $ \root -> do
          _ <- buildWhole root
          inServer root $ \client -> do
            files <- tree root
            _ <- ask client root "c.gm" (Just (valuesPath root)) >>= built
            later <- tree root
            Map.filterWithKey (\p _ -> not (outDir root `isPrefixOf` p)) later @?= files
            sort [drop (length (outDir root) + 1) p | p <- Map.keys later, outDir root `isPrefixOf` p] @?= ["layout-map.json", "sheet.pdf"],
      testCase "root ADR 0830 I4, I5: a request stops the one before it in the project, whose folder keeps the files it had, and it alone writes" $
        withBook severalSheets $ \root -> inServer root $ \client -> do
          approved <- approvedFonts root
          earlier <- send client "golem/sheetPdf" (params root "a.gm" Nothing (root </> "first") approved)
          _ <- answer client earlier >>= built
          files <- tree (root </> "first")
          first <- send client "golem/sheetPdf" (params root "b.gm" Nothing (root </> "first") approved)
          second <- send client "golem/sheetPdf" (params root "c.gm" Nothing (root </> "second") approved)
          stopped <- answer client first
          at ["error", "code"] stopped @?= Just (J.Number (-32800))
          _ <- answer client second >>= built
          assertBool "files of the earlier request" (not (null files))
          tree (root </> "first") >>= (@?= files)
          listDirectory (root </> "second") >>= (@?= ["layout-map.json", "sheet.pdf"]) . sort,
      testCase "root ADR 0830 I7, I9: 30 pages together are laid out together, also when they have grown to 31, and 31 are not" $ do
        -- a.gm ends in the middle of its last page, where b.gm starts
        withBook (pair 29) $ \root -> do
          whole <- buildWhole root
          values <- valuesOf root
          (snd (recorded "a.gm" values), recorded "b.gm" values) @?= (29, (29, 1))
          inServer root $ \client -> do
            r <- ask client root "b.gm" (Just (valuesPath root)) >>= built
            (textAt ["pageNumbers"] r, textAt ["position"] r) @?= (Just "current", Just "current")
            pagesOf (outDir root </> "layout-map.json") >>= samePages "b.gm" (drop 28 whole)
            open client root "b.gm"
            change client root "b.gm" (linesOf 9)
            grown <- ask client root "b.gm" (Just (valuesPath root)) >>= built
            (textAt ["pageNumbers"] grown, textAt ["position"] grown) @?= (Just "provisional", Just "current")
            pagesOf (outDir root </> "layout-map.json") >>= (@?= 2) . length
        withBook (pair 30) $ \root -> do
          _ <- buildWhole root
          inServer root $ \client -> do
            r <- ask client root "b.gm" (Just (valuesPath root)) >>= built
            (textAt ["pageNumbers"] r, textAt ["position"] r) @?= (Just "current", Just "provisional")
            pagesOf (outDir root </> "layout-map.json") >>= (@?= 1) . length,
      testCase "root ADR 0848 I5: after golem/setPublication a sheet is set as in the edition, in its trim and its fonts, and the answer names the publication; null brings the book back" $
        withBook [("a.gm", linesOf 23), ("b.gm", "# 本\n\n" <> linesOf 5)] $ \root -> do
          let bunko = "editions/bunko.toml"
              values = root </> "build/editions/bunko/pdf/page-values.json"
              trims = map (at ["trimBox"] . fst) <$> pagesOf (outDir root </> "layout-map.json")
              select client publication = do
                r <- send client "golem/setPublication" (J.object ["root" J..= uriOf root, "publication" J..= publication]) >>= answer client
                at ["error"] r @?= Nothing
                at ["result"] r @?= Just J.Null
              edited path = BS.writeFile (root </> path) . TE.encodeUtf8
          manifest <- TE.decodeUtf8 <$> BS.readFile (root </> "manifest.toml")
          style <- TE.decodeUtf8 <$> BS.readFile (root </> "style.toml")
          createDirectoryIfMissing True (root </> "editions")
          copyFile "../golem-font/test/fonts/Andika-Regular.ttf" (root </> "fonts/edition.ttf")
          edited "essay.gm" ("# 文\n\n" <> linesOf 14)
          edited "editions/bunko-manifest.toml" (T.replace "b.gm" "essay.gm" manifest)
          edited "editions/bunko-style.toml" (T.replace "fonts/latin.otf" "fonts/edition.ttf" style)
          edited bunko . T.unlines $
            [ "version = 1",
              "[selection]",
              "book = \"bunko\"",
              "[profiles.bunko]",
              "kind = \"book\"",
              "manifest = \"editions/bunko-manifest.toml\"",
              "style = \"editions/bunko-style.toml\"",
              "trim = { width = \"105mm\", height = \"148mm\" }",
              "output = \"bunko\""
            ]
          (code, _, err) <- readCreateProcessWithExitCode (proc "golem" ["build", "--target", "pdf", "--source-map", "--publication", bunko]) {cwd = Just root} ""
          assertEqual err ExitSuccess code
          whole <- pagesOf (root </> "build/editions/bunko/pdf/layout-map.json")
          (first, count) <- recorded "essay.gm" <$> readJson values
          approved <- fontsAt root ["fonts/latin.otf", "fonts/ja.otf", "fonts/edition.ttf"]
          inServer root $ \client -> do
            let sheet path = askWith client root path (Just values) (outDir root) approved
            before <- sheet "b.gm" >>= built
            at ["publication"] before @?= Just J.Null
            book <- trims
            select client (J.toJSON bunko)
            -- its text is not that of the style resolved
            open client root "editions/bunko-style.toml"
            r <- sheet "essay.gm" >>= built
            (textAt ["publication"] r, textAt ["pageNumbers"] r, textAt ["position"] r) @?= (Just (T.pack bunko), Just "current", Just "current")
            pagesOf (outDir root </> "layout-map.json") >>= samePages "essay.gm" [p | p@(_, runs) <- take count (drop (first - 1) whole), any (ofSheet "essay.gm") runs]
            edition <- trims
            assertBool "the trim of the edition" (not (null edition) && all (`notElem` book) edition)
            layoutMap <- readJson (outDir root </> "layout-map.json")
            let names = [n | Just (J.Array is) <- [at ["inputs"] layoutMap], i <- toList is, Just (J.String n) <- [at ["name"] i]]
            assertBool (show names) ("font:fonts/edition.ttf" `elem` names && "font:fonts/latin.otf" `notElem` names)
            asked <- askWith client root "essay.gm" Nothing (outDir root) []
            (textAt ["result", "kind"] asked, textAt ["result", "publication"] asked) @?= (Just "font-approval", Just (T.pack bunko))
            other <- sheet "b.gm"
            assertBool (show other) (refused other)
            select client J.Null
            again <- sheet "b.gm" >>= built
            at ["publication"] again @?= Just J.Null
            trims >>= (@?= book)
    ]
  where
    pair pages = [("a.gm", linesOf (10 * (pages - 1) + 5)), ("b.gm", linesOf 3)]

-- | A paragraph of a number of lines of the type area, 16 characters each.
linesOf :: Int -> Text
linesOf n = T.replicate (4 * n) "本文文字" <> "\n"

{- | Books whose last sheet starts after page breaks, with the page it starts
on in the book.
-}
brokenSheets :: [(String, Int, [(FilePath, Text)])]
brokenSheets =
  [ ("@page-break to an even page", 2, [first 3, ("b.gm", "@page-break\n\n" <> text)]),
    ("@page-break to an odd page", 3, [first 14, ("b.gm", "@page-break\n\n" <> text)]),
    ("@page-break recto after an empty page", 3, [first 3, ("b.gm", "@page-break recto\n\n" <> text)]),
    ("@page-break verso", 2, [first 3, ("b.gm", "@page-break verso\n\n" <> text)]),
    ("@page-break verso after an empty page", 4, [first 14, ("b.gm", "@page-break verso\n\n" <> text)]),
    ("two breaks, which leave a page empty", 3, [first 3, ("b.gm", "@page-break\n\n@page-break\n\n" <> text)]),
    ("@page-break recto and @page-break", 4, [first 3, ("b.gm", "@page-break recto\n\n@page-break\n\n" <> text)]),
    ("the first sheet of the book", 2, [("b.gm", "@page-break\n\n" <> text)]),
    ("a sheet laid out with the one that the break starts", 3, [first 3, ("b.gm", "@page-break\n\n" <> linesOf 14), ("c.gm", text)])
  ]
  where
    first n = ("a.gm", linesOf n)
    text = "本文\n\n" <> linesOf 14

{- | Books whose first sheet ends with a wrapped figure, with the sheets of
each that start a page: what follows the figure is of the sheets after it.
-}
besideSheets :: [(String, [Bool], [(FilePath, Text)])]
besideSheets =
  [ ("one paragraph that goes on past the figure", [True, False], [figure, ("b.gm", linesOf 14)]),
    ("two paragraphs", [True, False], [figure, ("b.gm", "本文\n\n文字\n\n" <> linesOf 14)]),
    ("every paragraph, and the next sheet beside the figure too", [True, False, False], [figure, ("b.gm", "本文\n"), ("c.gm", linesOf 14)]),
    ("every paragraph, and the next sheet after a heading", [True, False, False], [figure, ("b.gm", "本文\n\n文字\n"), ("c.gm", "# 本文\n\n" <> linesOf 14)]),
    ("every paragraph, and the next sheet on a page of its own", [True, False, True], [figure, ("b.gm", "本文\n"), ("c.gm", "@page-break recto\n\n" <> linesOf 14)])
  ]
  where
    figure = ("a.gm", linesOf 3 <> "\n@nonumber\n@figure figure.png alt=\"本\" wrap=end width=4zw\n")

{- | A table of contents, a sheet that ends in the middle of a page, one that
starts there and ends on the page after, one that starts there too, and one
on a page of its own; with references to the pages of the others and running
heads that count on from sheet to sheet.
-}
severalSheets :: [(FilePath, Text)]
severalSheets =
  [ ("toc.gm", "@toc\n"),
    ("a.gm", "@page-break recto\n\n@label first\n# 本文\n\n" <> linesOf 23 <> "\n[ref-page last]\n"),
    ("b.gm", "## 文字\n\n" <> linesOf 8 <> "\n[ref-page first][ref-page last]\n"),
    ("c.gm", linesOf 4 <> "\n## 本\n\n" <> linesOf 14),
    ("d.gm", "@page-break recto\n\n@label last\n# 文\n\n" <> linesOf 12 <> "\n[ref-page first]\n")
  ]

sheetText :: FilePath -> Text
sheetText sheet = fromMaybe "" (lookup sheet severalSheets)

-- | A book of the sheets given, on facing pages of 10 lines of 16 characters.
withBook :: [(FilePath, Text)] -> (FilePath -> IO a) -> IO a
withBook sheets act = withSystemTempDirectory "golem-sheet-pdf" $ \given -> do
  root <- canonicalizePath given
  let write p c = createDirectoryIfMissing True (takeDirectory (root </> p)) >> BS.writeFile (root </> p) c
      inBody manifest path = T.replace ("\"" <> path <> "\"") ("{ file = \"" <> path <> "\", master = \"body\" }") manifest
      paths = map (T.pack . fst) sheets
  write "manifest.toml" (TE.encodeUtf8 (foldl' inBody (manifestToml testManifest {tmTargets = ["pdf"], tmChapters = paths}) paths))
  BS.readFile "../golem-font/test/fonts/SourceSansPro-Regular.otf" >>= write "fonts/latin.otf"
  BS.readFile "../golem-font/test/fonts/SourceHanSans-Regular_subset.otf" >>= write "fonts/ja.otf"
  write "style.toml" . TE.encodeUtf8 . T.unlines $
    [ "[page]",
      "size = \"A5\"",
      "binding = \"left\"",
      "writing-mode = \"horizontal\"",
      "[page.grid]",
      "font-size = \"9pt\"",
      "characters = 16",
      "lines = 10",
      "line-pitch = \"14pt\"",
      "position = { top = \"18mm\", gutter = \"20mm\" }",
      "[masters.body]",
      "running-head = { position = \"top-outside\", even = \"heading.1.short\", odd = \"heading.2.short\" }",
      "folio = { position = \"bottom-outside\", format = \"{n}\" }",
      "[fonts.body]",
      "latin = \"fonts/latin.otf\"",
      "ja = \"fonts/ja.otf\""
    ]
  forM_ sheets $ \(path, text) -> write path (TE.encodeUtf8 text)
  act root

outDir, valuesPath :: FilePath -> FilePath
outDir root = root </> "sheet-out"
valuesPath root = root </> "build/pdf/page-values.json"

-- | The whole book with its page values: its pages.
buildWhole :: FilePath -> IO [(J.Value, [J.Value])]
buildWhole root = buildWith root [] "build/pdf"

-- | The same with more options, and the folder that they write to.
buildWith :: FilePath -> [String] -> FilePath -> IO [(J.Value, [J.Value])]
buildWith root options dir = do
  (code, _, err) <- readCreateProcessWithExitCode (proc "golem" (["build", "--target", "pdf", "--source-map"] <> options)) {cwd = Just root} ""
  assertEqual err ExitSuccess code
  pagesOf (root </> dir </> "layout-map.json")

{- | The pages of a layout map, each with its runs, without what counts them:
their places in the PDF, their ids and those of their lines.
-}
pagesOf :: FilePath -> IO [(J.Value, [J.Value])]
pagesOf path = do
  m <- readJson path
  let items k = [x | Just (J.Array xs) <- [at [k] m], x <- toList xs]
      without ks = \case
        J.Object o -> J.Object (foldr (KeyMap.delete . Key.fromText) o ks)
        v -> v
  pure
    [ (without ["firstRunByColumn"] page, [without ["id", "lineId", "page"] r | r <- items "runs", at ["page"] r == Just (J.toJSON n)])
    | (n, page) <- zip [1 :: Int ..] (items "pages")
    ]

-- | The same pages: a failure shows what of the first page that differs is on one side only.
samePages :: String -> [(J.Value, [J.Value])] -> [(J.Value, [J.Value])] -> Assertion
samePages what expected got = do
  forM_ (zip3 [1 :: Int ..] expected got) $ \(n, (page, runs), (page', runs')) -> do
    assertEqual (what <> ", page " <> show n) page page'
    assertEqual (what <> ", runs of page " <> show n) (filter (`notElem` runs') runs) (filter (`notElem` runs) runs')
  assertEqual what expected got

-- | Whether a run has a place in a sheet.
ofSheet :: FilePath -> J.Value -> Bool
ofSheet sheet run = or [at ["file"] s == Just (J.String (T.pack sheet)) | at ["role"] run /= Just "generated", Just (J.Array ss) <- [at ["sources"] run], s <- toList ss]

valuesOf :: FilePath -> IO J.Value
valuesOf root = readJson (valuesPath root)

-- | The first page of a sheet and its pages, as page-values.json records them.
recorded :: FilePath -> J.Value -> (Int, Int)
recorded sheet values =
  firstOf [(int (at ["first", "physical"] s), int (at ["pages"] s)) | Just (J.Array ss) <- [at ["sheets"] values], s <- toList ss, at ["path"] s == Just (J.String (T.pack sheet))]
  where
    firstOf = foldr const (0, 0)
    int v = case J.fromJSON <$> v of
      Just (J.Success n) -> n
      _ -> 0

readJson :: FilePath -> IO J.Value
readJson path = BS.readFile path >>= either (assertFailure . ((path <> ": ") <>)) pure . J.eitherDecodeStrict'

at :: [Text] -> J.Value -> Maybe J.Value
at [] v = Just v
at (k : ks) (J.Object o) = KeyMap.lookup (Key.fromText k) o >>= at ks
at _ _ = Nothing

textAt :: [Text] -> J.Value -> Maybe Text
textAt ks v = case at ks v of
  Just (J.String t) -> Just t
  _ -> Nothing

-- | Every file under a folder with its bytes.
tree :: FilePath -> IO (Map.Map FilePath BS.ByteString)
tree dir = do
  entries <- listDirectory dir
  Map.unions
    <$> forM
      entries
      ( \e -> do
          let p = dir </> e
          isDir <- doesDirectoryExist p
          if isDir then tree p else Map.singleton p <$> BS.readFile p
      )

{- | A client of golem lsp: its two pipes, the number of requests sent, the
answers read before they were asked for, and what the notifications
golem/sheetPdfRefresh read so far say, the latest first.
-}
data Client = Client Handle Handle (IORef Int) (IORef (Map.Map Int J.Value)) (IORef [J.Value])

inServer :: FilePath -> (Client -> IO a) -> IO a
inServer = inServerWith (J.object [])

-- | A session of a client with the capabilities given.
inServerWith :: J.Value -> FilePath -> (Client -> IO a) -> IO a
inServerWith capabilities root act = withSystemTempDirectory "golem-sheet-log" $ \logs -> withFile (logs </> "log") WriteMode $ \errors ->
  withCreateProcess (proc "golem" ["lsp"]) {cwd = Just root, std_in = CreatePipe, std_out = CreatePipe, std_err = UseHandle errors} $ \i o _ process -> case (i, o) of
    (Just hin, Just hout) -> do
      mapM_ (`hSetBinaryMode` True) [hin, hout]
      client <- Client hin hout <$> newIORef 0 <*> newIORef Map.empty <*> newIORef []
      started <- send client "initialize" (J.object ["processId" J..= J.Null, "rootUri" J..= uriOf root, "capabilities" J..= capabilities]) >>= answer client
      at ["result", "capabilities", "experimental", "golem", "sheetPdf"] started @?= Just (J.Number 1)
      notify client "initialized" (J.object [])
      act client <* terminateProcess process
    _ -> assertFailure "no pipes"

uriOf :: FilePath -> Text
uriOf p = "file://" <> (if "/" `T.isPrefixOf` slashed then "" else "/") <> slashed
  where
    slashed = T.map (\c -> if c == '\\' then '/' else c) (T.pack p)

writeTo :: Client -> J.Value -> IO ()
writeTo (Client hin _ _ _ _) message = do
  let bytes = BL.toStrict (J.encode message)
  BS.hPut hin ("Content-Length: " <> B8.pack (show (BS.length bytes)) <> "\r\n\r\n" <> bytes)
  hFlush hin

notify :: Client -> Text -> J.Value -> IO ()
notify client method ps = writeTo client (J.object ["jsonrpc" J..= ("2.0" :: Text), "method" J..= method, "params" J..= ps])

send :: Client -> Text -> J.Value -> IO Int
send client@(Client _ _ count _ _) method ps = do
  modifyIORef' count (+ 1)
  n <- readIORef count
  writeTo client (J.object ["jsonrpc" J..= ("2.0" :: Text), "id" J..= n, "method" J..= method, "params" J..= ps])
  pure n

-- | The response to a request, among whatever the server sends.
answer :: Client -> Int -> IO J.Value
answer client@(Client _ _ _ others _) n = do
  known <- Map.lookup n <$> readIORef others
  maybe (next client >> answer client n) pure known

-- | What the notifications golem/sheetPdfRefresh say that came before the answers read so far.
refreshes :: Client -> IO [J.Value]
refreshes (Client _ _ _ _ told) = readIORef told

-- | Reads what the server sends until there are as many notifications golem/sheetPdfRefresh since the start.
nextRefresh :: Client -> Int -> IO J.Value
nextRefresh client n = do
  told <- refreshes client
  case drop (length told - n) told of
    params' : _ | length told >= n -> pure params'
    _ -> next client >> nextRefresh client n

-- | Reads one message of the server.
next :: Client -> IO ()
next (Client _ hout _ others told) = timeout 300000000 receive >>= maybe (assertFailure "nothing in 5 minutes") keep
  where
    keep message = case (at ["method"] message, J.fromJSON <$> at ["id"] message) of
      (Nothing, Just (J.Success i)) -> modifyIORef' others (Map.insert i message)
      (Just (J.String "golem/sheetPdfRefresh"), _) -> modifyIORef' told (fromMaybe J.Null (at ["params"] message) :)
      _ -> pure ()
    receive = do
      size <- header 0
      BS.hGet hout size >>= either assertFailure pure . J.eitherDecodeStrict'
    header size = do
      line <- B8.pack . filter (/= '\r') <$> hGetLine hout
      case B8.stripPrefix "Content-Length: " line of
        Just digits -> header (maybe size fst (B8.readInt digits))
        Nothing
          | BS.null line -> pure size
          | otherwise -> header size

open :: Client -> FilePath -> FilePath -> IO ()
open client root sheet = do
  text <- TE.decodeUtf8 <$> BS.readFile (root </> sheet)
  notify client "textDocument/didOpen" (J.object ["textDocument" J..= J.object ["uri" J..= uriOf (root </> sheet), "languageId" J..= ("golem" :: Text), "version" J..= (1 :: Int), "text" J..= text]])

change :: Client -> FilePath -> FilePath -> Text -> IO ()
change client root sheet text =
  notify client "textDocument/didChange" (J.object ["textDocument" J..= J.object ["uri" J..= uriOf (root </> sheet), "version" J..= (2 :: Int)], "contentChanges" J..= [J.object ["text" J..= text]]])

params :: FilePath -> FilePath -> Maybe FilePath -> FilePath -> [J.Value] -> J.Value
params root sheet values out approved =
  J.object (["textDocument" J..= J.object ["uri" J..= uriOf (root </> sheet)], "outputDir" J..= out, "approvedFonts" J..= approved] <> ["pageValues" J..= v | Just v <- [values]])

-- | The PDF of a sheet with every font of the book approved: the whole response.
ask :: Client -> FilePath -> FilePath -> Maybe FilePath -> IO J.Value
ask client root sheet values = approvedFonts root >>= askWith client root sheet values (outDir root)

askWith :: Client -> FilePath -> FilePath -> Maybe FilePath -> FilePath -> [J.Value] -> IO J.Value
askWith client root sheet values out approved = send client "golem/sheetPdf" (params root sheet values out approved) >>= answer client

approvedFonts :: FilePath -> IO [J.Value]
approvedFonts root = fontsAt root ["fonts/latin.otf", "fonts/ja.otf"]

fontsAt :: FilePath -> [FilePath] -> IO [J.Value]
fontsAt root paths = forM paths $ \path -> do
  bytes <- BS.readFile (root </> path)
  pure (J.object ["path" J..= path, "face" J..= (0 :: Int), "sha256" J..= T.pack (concatMap hex (BS.unpack (sha256 bytes)))])
  where
    hex b = let s = showHex b "" in replicate (2 - length s) '0' <> s

-- | The result of a request that wrote a PDF.
built :: J.Value -> IO J.Value
built response = do
  when (at ["result", "kind"] response /= Just "built") (assertFailure (show response))
  maybe (assertFailure (show response)) pure (at ["result"] response)

refused :: J.Value -> Bool
refused response = case at ["error"] response of
  Just (J.Object _) -> True
  _ -> False
