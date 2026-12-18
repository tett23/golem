-- | Helpers shared by the topic modules of the golem-driver tests.
module Support where

import Codec.Compression.Zlib qualified as Z
import Control.Exception (SomeException, evaluate, try)
import Control.Monad (forM, forM_)
import Data.ByteString qualified as BS
import Data.ByteString.Char8 qualified as BC
import Data.ByteString.Lazy qualified as BL
import Data.Char (isDigit)
import Data.IORef (IORef, modifyIORef')
import Data.List (groupBy, isSuffixOf, nub, sort)
import Data.Map.Strict qualified as Map
import Data.Maybe (catMaybes, fromMaybe, listToMaybe)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Data.Text.IO qualified as TIO
import Golem.Assemble (inlineText)
import Golem.Bibliography (EntryPart)
import Golem.Doc.IR (Inline)
import Golem.Driver
import Golem.Layout.Japanese (punctSpace)
import Golem.Layout.KnuthPlass (BoxContent (..), Item (..), Line (..))
import Golem.Layout.Paginate (BoxSegmentAt (..), Flow, FlowAt, PageOut, PageOutAt (..), Slotted (..))
import Golem.LayoutSpec (PageGeometry (..), pageGeometry)
import Golem.Length (Sp (..))
import Golem.Pdf (Font (..), FontProgram (..))
import Golem.Project (Manifest (..), Project (..), ProjectFailure (..))
import Golem.Project.Files (diskFiles)
import Golem.Project.Style.Checks (parseStyle)
import Golem.Syntax
import Golem.TestSupport.ExternalTool (optionalTool)
import Golem.TestSupport.Manifest (TestManifest (..), manifestToml, testManifest)
import Golem.Typeset (ClusterPart (..), IndexLine (..), PdfInput (..), PdfLayout (..), PlacedFigure (..), SetLine (..), Shaped (..), Shaping (..), TocPage (..), layoutLabels, layoutPdf, runningHeads)
import Golem.Typeset.Draw (folioText)
import Golem.Typeset.Flow.Build (buildFlowCached, emptyAssumed)
import Golem.Typeset.Flow.Figures (loadFigures)
import Golem.Typeset.Flow.Geometry (checkedGeometry)
import Golem.Typeset.Flow.Heads (drawsFolio, pageMasters, pagesOf)
import Golem.Typeset.Flow.Types (FlowEnv (..))
import Golem.Typeset.Flow.Types qualified as Flow
import Golem.Typeset.Fonts (codeInput)
import Golem.Unicode.CharClass (charClass)
import Numeric (readHex)
import System.Directory (copyFile, createDirectoryIfMissing, doesDirectoryExist, findExecutable, listDirectory)
import System.Exit (ExitCode (..))
import System.FilePath (takeDirectory, (</>))
import System.IO.Temp (withSystemTempDirectory)
import System.Process (readProcessWithExitCode)
import Test.Tasty
import Test.Tasty.Golden (goldenVsString)
import Test.Tasty.HUnit

{- | The time-out of the tests of the four suites that golem-driver-test was
split into (root ADR 0416): 300 s of real time
(docs/adr/0237). It stops a test whose build does not stop (docs/adr/0073),
and nothing else: the tests run at the same time on the threaded RTS
(docs/adr/0146), so a test that ends takes far longer in the suite, and
longer still when other processes share the machine. The value is here
alone; scripts/ci/test.sh checks that no other module has mkTimeout.
-}
hangTimeout :: Timeout
hangTimeout = mkTimeout 300000000

fixture :: FilePath
fixture = "../../examples/driver/sample"

-- | The codes of the diagnostics, in their order.
codesOf :: [Diagnostic] -> [T.Text]
codesOf ds = [c | d <- ds, let DiagnosticCode c = diagCode d]

copyTree :: FilePath -> FilePath -> IO ()
copyTree from to = do
  createDirectoryIfMissing True to
  entries <- listDirectory from
  mapM_
    ( \e -> do
        isDir <- doesDirectoryExist (from </> e)
        if isDir then copyTree (from </> e) (to </> e) else copyFile (from </> e) (to </> e)
    )
    entries

-- | Builds a copy of the fixture and returns the bytes of one output file.
buildAndRead :: Profile -> FilePath -> IO BL.ByteString
buildAndRead profile out = withSystemTempDirectory "golem-driver" $ \tmp -> do
  copyTree fixture tmp
  r <- build (defaultOptions tmp) {optProfile = profile}
  assertEqual "no errors" [] (map diagCode (filter isError (brDiagnostics r)))
  BL.fromStrict <$> BS.readFile (tmp </> out)

uuid0 :: T.Text
uuid0 = "00000000-0000-4000-8000-000000000000"

golden :: String -> FilePath -> TestTree
golden = goldenIn Dev

-- | The golden of one output file of the fixture built with a profile.
goldenIn :: Profile -> String -> FilePath -> TestTree
goldenIn profile name out = goldenVsString name ("test/golden/" <> name) (buildAndRead profile out)

{- | A file prod builds to the same bytes as dev: the golden of dev fixes
both, and this asserts that it may (docs/adr/0064).
-}
sameInProd :: FilePath -> TestTree
sameInProd out = testCase ("prod builds " <> out <> " as dev does") $ do
  dev <- buildAndRead Dev out
  prod <- buildAndRead Prod out
  prod @?= dev

-- | A file prod builds differently from dev (docs/adr/0064).
differsInProd :: FilePath -> TestTree
differsInProd out = testCase ("prod builds " <> out <> " differently from dev") $ do
  dev <- buildAndRead Dev out
  prod <- buildAndRead Prod out
  assertBool "dev and prod differ" (prod /= dev)

{- | The directory of a book that the tests find by its name: the two books
that root ADR 0716 moved to samples/ are there, every other one is under
examples/driver/.
-}
bookDir :: FilePath -> FilePath
bookDir name
  | name `elem` sampleBooks = "../../samples" </> name
  | otherwise = "../../examples/driver" </> name

-- | The books of samples/ that the tests build by name (root ADR 0716).
sampleBooks :: [FilePath]
sampleBooks = ["kanikosen", "tempest"]

-- | Builds a copy of a book fixture (fonts included); no errors allowed.
buildBook :: FilePath -> IO ([FilePath], BS.ByteString, [(FilePath, T.Text)])
buildBook name = withSystemTempDirectory "golem-book" $ \tmp -> do
  copyTree (bookDir name) tmp
  r <- build (defaultOptions tmp)
  assertEqual "no errors" [] [(diagCode d, diagMessage d) | d <- brDiagnostics r, isError d]
  pdf <- case filter (".pdf" `isSuffixOf`) (brWritten r) of
    [p] -> BS.readFile p
    other -> assertFailure (show other)
  texts <- mapM (\p -> (p,) <$> TIO.readFile p) (filter (".txt" `isSuffixOf`) (brWritten r))
  pure (brWritten r, pdf, texts)

-- | A project of one file with verse in it.
withVerseProject :: BS.ByteString -> T.Text -> (FilePath -> IO a) -> IO a
withVerseProject style src k = withSystemTempDirectory "golem-verse" $ \tmp -> do
  manifest <- TIO.readFile (fixture </> "manifest.toml")
  TIO.writeFile (tmp </> "manifest.toml") ("chapters = [\"v.gm\"]\n" <> T.dropWhile (/= '\n') manifest)
  BS.writeFile (tmp </> "style.toml") style
  TIO.writeFile (tmp </> "v.gm") src
  k tmp

verseSource :: T.Text
verseSource = "@style verse\n:::\nFull fathom five thy father lies;\nOf his bones are coral made;\n\nNothing of him that doth fade,\n:::\n"

-- | The PDF flow of a verse project and its lines as (line length, indent).
verseLines :: BS.ByteString -> T.Text -> IO ([Flow], [(Sp, Sp)])
verseLines style src = withVerseProject style src $ \tmp -> do
  ev <- evaluateProject Dev tmp
  case ev of
    Left f -> assertFailure (show (pfDiagnostics f))
    Right e -> case evBook e of
      Nothing -> assertFailure (show (map diagCode (evDiagnostics e)))
      Just book -> do
        r <- flowLines (FontProvider (\_ _ _ _ -> pure (Right fakeFonts))) (PdfInput (diskFiles tmp) (evProject e) (evStyle e) book False [] Map.empty Nothing (localStylesOf e) (chapterMasters (evProject e)) (evStyleFile e) Map.empty (projectVarTexts (manifestVars (projectManifest (evProject e)))) (evStyleText e) (manuscriptPaths e))
        geom <- either (assertFailure . show) pure (pageGeometry (FileId 0) False (evStyle e))
        either (assertFailure . show) (\(flows, ls) -> pure (map (fmap (gridCount (pgLinePitch geom))) flows, ls)) r

{- | The flow and its lines as (line length, indent), in order, laid out
with no page numbers assumed: the first round of S2, composed of the
product's functions (root ADR 0495).
-}
flowLines :: FontProvider -> PdfInput -> IO (Either [Diagnostic] ([FlowAt Sp], [(Sp, Sp)]))
flowLines provider inp0 = case checkedGeometry inp of
  Left ds -> pure (Left ds)
  Right geom -> do
    lf <- loadFonts provider (piFiles inp) (piStyleFile inp) (piStyle inp) (Map.elems (piLocalStyles inp))
    case lf of
      Left ds -> pure (Left ds)
      Right fonts -> do
        figures <- Map.mapMaybe (either (const Nothing) Just) <$> loadFigures inp
        built <- buildFlowCached Nothing "" inp geom fonts figures Nothing emptyAssumed
        pure (Right (Flow.bFlow built, [(lineTarget (slLine sl), slIndent sl) | sl <- Map.elems (Flow.bLines built)]))
  where
    inp = codeInput inp0

{- | The text of the lines of each page, as far as the layout goes
(golem-driver ADR 0007): the boxes of a line joined; the product's
'layoutPdf' after the product's checks of the geometry and the fonts
(root ADR 0495).
-}
layoutPages :: FontProvider -> PdfInput -> IO (Either [Diagnostic] [[T.Text]])
layoutPages provider inp0 = case checkedGeometry inp of
  Left ds -> pure (Left ds)
  Right geom -> do
    lf <- loadFonts provider (piFiles inp) (piStyleFile inp) (piStyle inp) (Map.elems (piLocalStyles inp))
    case lf of
      Left ds -> pure (Left ds)
      Right fonts -> fmap texts <$> layoutPdf inp geom fonts
  where
    inp = codeInput inp0
    texts layout =
      [ [ case Map.lookup lid (plTableLines layout) of
            Just cells -> T.intercalate " " (map (setLineText . snd) cells)
            Nothing -> setLineText sl
            <> maybe "" (\tp -> boxesText (tpLeader tp) <> boxesText (tpNumber tp)) (Map.lookup lid (plTocPages layout))
        | (_, s) <- poSlots p,
          lid <- case s of
            SLine l -> [l]
            SHeading l m -> [l .. l + m - 1]
            SCode l k _ -> [l .. l + k - 1]
            _ -> [],
          Just sl <- [Map.lookup lid (plLines layout)]
        ]
      | p <- plPages layout
      ]
    boxesText l = T.concat [bcText c | Box _ c <- lineItems l]

-- | The inlines of a line of the index (docs/adr/0265).
indexLineInlines :: IndexLine -> [Inline]
indexLineInlines = \case
  IndexHeadingLine is -> is
  IndexEntryLine is -> is

{- | The folio drawn on each page that draws one, by page (docs/adr/0260):
the product's 'folioText' on the pages the product draws a folio on
(root ADR 0495).
-}
folioTexts :: PdfInput -> PageGeometry -> PdfLayout -> Map.Map Int T.Text
folioTexts inp geom layout =
  Map.fromList
    [ (poNumber p, t)
    | (p : _, Just m) <- zip (pagesOf (plPages layout)) (pageMasters inp geom layout),
      drawsFolio (poBlank p) (Just m),
      Right t <- [folioText labels m (poNumber p)]
    ]
  where
    labels = layoutLabels inp layout

-- | horizontalStyle with 30 characters a line (300pt), and more.
horizontal30 :: BS.ByteString -> BS.ByteString
horizontal30 extra = replaceIn "characters = 12" "characters = 30" horizontalStyle <> extra

-- | The text of each line of a layout, in order.
lineTexts :: PdfLayout -> [T.Text]
lineTexts pl = [T.concat [bcText c | Box _ c <- lineItems (slLine sl)] | sl <- Map.elems (plLines pl)]

-- | The text of every line of every page.
listPages :: BS.ByteString -> T.Text -> IO [T.Text]
listPages style src = pagesMini "" style src [] Map.empty >>= either (assertFailure . show) (pure . concat)

-- | A project of chapters (in order) and other files, with a style.toml.
withChapters :: BS.ByteString -> [(FilePath, T.Text)] -> [(FilePath, T.Text)] -> (FilePath -> IO a) -> IO a
withChapters style chapters = withEntries style ["\"" <> T.pack p <> "\"" | (p, _) <- chapters] chapters

-- | As withChapters, with the entries of the chapters written as TOML.
withEntries :: BS.ByteString -> [T.Text] -> [(FilePath, T.Text)] -> [(FilePath, T.Text)] -> (FilePath -> IO a) -> IO a
withEntries style entries chapters others k = withSystemTempDirectory "golem-chapters" $ \tmp -> do
  manifest <- TIO.readFile (fixture </> "manifest.toml")
  TIO.writeFile (tmp </> "manifest.toml") ("chapters = [" <> T.intercalate ", " entries <> "]\n" <> T.dropWhile (/= '\n') manifest)
  BS.writeFile (tmp </> "style.toml") style
  forM_ (chapters <> others) $ \(p, src) -> TIO.writeFile (tmp </> p) src
  k tmp

-- | The rules of a style sheet that start with a selector.
rulesOf :: T.Text -> T.Text -> [T.Text]
rulesOf sel css = [l | l <- T.lines css, (sel <> " {") `T.isPrefixOf` l]

-- | The FileId of a file the build's diagnostics may point at.
sourceFileId :: BuildResult -> FilePath -> Maybe FileId
sourceFileId r path = lookup path [(siPath si, fid) | (fid, si) <- Map.toList (brSources r)]

-- | B6, vertical, right binding, as in specifications.md.
pdfStyle :: BS.ByteString
pdfStyle =
  BS.concat
    [ "[page]\nsize = \"B6\"\nbinding = \"right\"\nwriting-mode = \"vertical\"\n\n",
      "[page.grid]\nfont-size = \"13Q\"\ncharacters = 42\nlines = 16\nline-pitch = \"22H\"\ncolumns = 1\nposition = { top = \"18mm\", gutter = \"20mm\" }\n\n",
      -- UTF-8: a literal ByteString keeps only the low byte of each character
      TE.encodeUtf8 "[headings.1]\nnumber = \"第{n:kanji}章\"\n\n[masters.body]\nfolio = { position = \"bottom-outside\", format = \"{n}\" }\n"
    ]

-- | A4, horizontal, narrow lines: words must be hyphenated.
horizontalStyle :: BS.ByteString
horizontalStyle =
  "[page]\nsize = \"A5\"\nbinding = \"left\"\nwriting-mode = \"horizontal\"\n\n[page.grid]\nfont-size = \"10pt\"\ncharacters = 12\nlines = 30\nline-pitch = \"15pt\"\ncolumns = 1\nposition = { top = \"18mm\", gutter = \"20mm\" }\n"

-- | A one-chapter project for PDF tests.
miniManifest :: BS.ByteString
miniManifest = TE.encodeUtf8 (manifestToml testManifest {tmTargets = ["pdf"]})

{- | Builds a one-chapter project (style, source, extra files) to PDF and
returns the errors and the PDF, if one was written.
-}
buildMini :: FontProvider -> Bool -> BS.ByteString -> T.Text -> [(FilePath, BS.ByteString)] -> IO ([DiagnosticCode], Maybe BS.ByteString)
buildMini fonts parallel style source files = do
  (errs, pdf) <- buildMiniErrors fonts parallel style source files
  pure (map diagCode errs, pdf)

{- | Writes files into a directory, making the folders on their paths; a
later file of the same path replaces an earlier one.
-}
writeFiles :: FilePath -> [(FilePath, BS.ByteString)] -> IO ()
writeFiles dir = mapM_ (\(to, bytes) -> createDirectoryIfMissing True (takeDirectory (dir </> to)) >> BS.writeFile (dir </> to) bytes)

{- | Makes HTML and EPUB of the project in a directory embed the fonts:
fonts = "embed" in [targets.html] and [targets.epub] of its manifest
(docs/adr/0423), for the tests of the families and the files of the fonts.
-}
embedFonts :: FilePath -> IO ()
embedFonts dir = do
  manifest <- TIO.readFile (dir </> "manifest.toml")
  let embed t = T.replace ("[targets." <> t <> "]\n") ("[targets." <> t <> "]\nfonts = \"embed\"\n")
  TIO.writeFile (dir </> "manifest.toml") (embed "epub" (embed "html" manifest))

-- | 'writeFiles' with texts, written in UTF-8.
writeTexts :: FilePath -> [(FilePath, T.Text)] -> IO ()
writeTexts dir = writeFiles dir . map (fmap TE.encodeUtf8)

{- | Writes a one-chapter project into a directory: the manifest,
style.toml with 'withBodyFont', the chapter a.gm, then the files of the
body font and the other files.
-}
writeProject :: FilePath -> BS.ByteString -> BS.ByteString -> T.Text -> [(FilePath, BS.ByteString)] -> IO ()
writeProject dir manifest style source files = do
  BS.writeFile (dir </> "manifest.toml") manifest
  BS.writeFile (dir </> "style.toml") (withBodyFont style)
  BS.writeFile (dir </> "a.gm") (TE.encodeUtf8 source)
  writeFiles dir (bodyFontFiles style <> files)

-- | 'buildMini' with the errors themselves.
buildMiniErrors :: FontProvider -> Bool -> BS.ByteString -> T.Text -> [(FilePath, BS.ByteString)] -> IO ([Diagnostic], Maybe BS.ByteString)
buildMiniErrors fonts parallel style source files = withSystemTempDirectory "golem-mini" $ \tmp -> do
  writeProject tmp miniManifest style source files
  r <- build (defaultOptions tmp) {optTargets = Just [TargetPdf], optFonts = fonts, optParallel = parallel}
  pdf <- case filter (".pdf" `isSuffixOf`) (brWritten r) of
    [p] -> Just <$> BS.readFile p
    _ -> pure Nothing
  pure (filter isError (brDiagnostics r), pdf)

-- | What a build of the one-chapter project left behind.
data Built = Built
  { bErrors :: ![Diagnostic],
    bSources :: !(Map.Map FileId SourceInfo),
    bPdf :: !(Maybe BS.ByteString),
    bWritten :: ![FilePath],
    bBuildDir :: !Bool
  }

buildMarksFilesWith :: T.Text -> (BuildOptions -> BuildOptions) -> Maybe BS.ByteString -> [(FilePath, BS.ByteString)] -> IO Built
buildMarksFilesWith source f style files = withSystemTempDirectory "golem-marks" $ \tmp -> do
  BS.writeFile (tmp </> "manifest.toml") (miniManifest <> "\n[targets.html]\n")
  forM_ style (BS.writeFile (tmp </> "style.toml"))
  writeFiles tmp files
  BS.writeFile (tmp </> "a.gm") (TE.encodeUtf8 source)
  r <- build (f (defaultOptions tmp) {optTargets = Just [TargetPdf], optFonts = fakeProvider})
  pdf <- case filter (".pdf" `isSuffixOf`) (brWritten r) of
    [p] -> Just <$> BS.readFile p
    _ -> pure Nothing
  dir <- doesDirectoryExist (tmp </> "build")
  pure (Built (filter isError (brDiagnostics r)) (brSources r) pdf (brWritten r) dir)

-- | The document ID and the instance ID of the trailer.
pdfIds :: BS.ByteString -> (BS.ByteString, BS.ByteString)
pdfIds pdf =
  let rest = BS.drop 6 (snd (BS.breakSubstring "/ID [<" pdf))
      (a, rest') = BS.breakSubstring ">" rest
   in (a, BC.takeWhile (/= '>') (BS.drop 3 rest'))

-- | The golem-font provider that builds use by default.
realProvider :: FontProvider
realProvider = optFonts (defaultOptions "")

fakeProvider :: FontProvider
fakeProvider = FontProvider (\_ _ _ _ -> pure (Right fakeFonts))

-- | The fake fonts with the centres of the em boxes of their faces given (docs/adr/0177).
fakeProviderCentral :: (Int -> Rational) -> FontProvider
fakeProviderCentral central = FontProvider (\_ _ _ _ -> pure (Right fakeFonts {lfEmBoxCentral = central}))

-- | Builds with no errors allowed and returns the PDF.
miniPdf :: FontProvider -> Bool -> BS.ByteString -> T.Text -> [(FilePath, BS.ByteString)] -> IO BS.ByteString
miniPdf fonts parallel style source files = do
  (errs, pdf) <- buildMini fonts parallel style source files
  assertEqual "no errors" [] errs
  maybe (assertFailure "no PDF") pure pdf

-- | Every glyph drawn: the font resource, the size, the glyph, the text matrix and the origin.
data Drawn = Drawn {dFont :: BS.ByteString, dSize :: BS.ByteString, dGlyph :: Int, dMatrix :: [BS.ByteString], dX :: BS.ByteString, dY :: BS.ByteString}
  deriving stock (Eq, Ord, Show)

drawnGlyphs :: BS.ByteString -> [Drawn]
drawnGlyphs content = go ("", "") (BC.lines content)
  where
    go _ [] = []
    go cur (l : rest) = case BC.words l of
      ws
        | Just (f, size) <- tf ws -> go (f, size) rest
        | (hexg : "Tm" : y : x : m) <- drop 1 (reverse ws),
          "Tj" `elem` take 1 (reverse ws),
          length m >= 4 ->
            uncurry Drawn cur (read ("0x" <> BC.unpack (BC.filter (`notElem` ("<>" :: String)) hexg))) (reverse (take 4 m)) x y : go cur rest
        | otherwise -> go cur rest
    tf ws = case dropWhile (\w -> not ("/F" `BS.isPrefixOf` w)) ws of
      (f : size : "Tf" : _) -> Just (f, size)
      _ -> Nothing

{- | The runs of glyphs of a content stream: the font resource, the stroke
width of synthetic bold (when the run has one) and the glyphs (golem-driver ADR 0012).
-}
strokeRuns :: BS.ByteString -> [(BS.ByteString, Maybe BS.ByteString, [Int])]
strokeRuns content = go (BC.lines content)
  where
    go [] = []
    go (l : rest)
      | ws@(_ : _) <- BC.words l,
        "Tf" `elem` ws,
        (f : _) <- dropWhile (not . ("/F" `BS.isPrefixOf`)) ws =
          let (body, rest') = break (("ET" `BS.isPrefixOf`) . BC.strip) rest
              width = case dropWhile (/= "Tr") ws of
                (_ : w : "w" : _) -> Just w
                _ -> Nothing
           in (f, width, [g | b <- body, Just g <- [glyph b]]) : go rest'
      | otherwise = go rest
    glyph l = case reverse (BC.words l) of
      ("Tj" : hexg : "Tm" : _) -> Just (read ("0x" <> BC.unpack (BC.filter (`notElem` ("<>" :: String)) hexg)))
      _ -> Nothing

-- | The stroke widths of the runs that draw a character.
widthsOf :: Char -> [(BS.ByteString, Maybe BS.ByteString, [Int])] -> [Maybe BS.ByteString]
widthsOf c runs = nub [w | (_, w, gs) <- runs, fromEnum c `elem` gs]

-- | A body role for styles that name other roles, so that the body stays the body.
fakeBody :: BS.ByteString
fakeBody = "\n[fonts.body]\nja = \"fonts/b.otf\"\n"

-- | The style of the PDF tests with fonts that the fake provider ignores but style.toml must find.
fakeFontFiles :: [(FilePath, BS.ByteString)]
fakeFontFiles = [("fonts/" <> f, "fake") | f <- ["b.otf", "w.otf", "h.otf"]]

{- | A style with the fake body font when it names no font role, so that a
PDF test is not stopped by G08007 (golem-driver ADR 0016).
-}
withBodyFont :: BS.ByteString -> BS.ByteString
withBodyFont style
  | "[fonts." `BS.isInfixOf` style = style
  | otherwise = style <> fakeBody

-- | Writes style.toml with 'withBodyFont' and its files into a project.
writeStyleWithFont :: FilePath -> BS.ByteString -> IO ()
writeStyleWithFont tmp style = do
  BS.writeFile (tmp </> "style.toml") (withBodyFont style)
  writeFiles tmp (bodyFontFiles style)

-- | The files 'withBodyFont' needs.
bodyFontFiles :: BS.ByteString -> [(FilePath, BS.ByteString)]
bodyFontFiles style
  | "[fonts." `BS.isInfixOf` style = []
  | otherwise = fakeFontFiles

{- | Lays out a one-chapter project with the fake fonts and the styles of
its @style-def, as the driver passes them, as far as the
pages; the geometry comes with it.
-}
layoutMini :: BS.ByteString -> T.Text -> [(FilePath, BS.ByteString)] -> IO (Either [Diagnostic] (PageGeometry, PdfLayout))
layoutMini = layoutMiniWith miniManifest

-- | 'layoutMini' with another manifest.
layoutMiniWith :: BS.ByteString -> BS.ByteString -> T.Text -> [(FilePath, BS.ByteString)] -> IO (Either [Diagnostic] (PageGeometry, PdfLayout))
layoutMiniWith = layoutMiniFonts fakeProvider

-- | 'layoutMiniWith' with the fonts of a provider.
layoutMiniFonts :: FontProvider -> BS.ByteString -> BS.ByteString -> T.Text -> [(FilePath, BS.ByteString)] -> IO (Either [Diagnostic] (PageGeometry, PdfLayout))
layoutMiniFonts provider manifest style source files =
  either Left id <$> withMiniInput provider manifest style source files (\inp geom fonts -> fmap (geom,) <$> layoutPdf inp geom fonts)

{- | Runs an action on the input of the PDF of a one-chapter project, as
'layoutMiniFonts' lays it out, inside the directory of the project.
-}
withMiniInput :: FontProvider -> BS.ByteString -> BS.ByteString -> T.Text -> [(FilePath, BS.ByteString)] -> (PdfInput -> PageGeometry -> LoadedFonts -> IO a) -> IO (Either [Diagnostic] a)
withMiniInput provider manifest style source files act = withSystemTempDirectory "golem-layout" $ \tmp -> do
  BS.writeFile (tmp </> "manifest.toml") manifest
  BS.writeFile (tmp </> "style.toml") style
  BS.writeFile (tmp </> "a.gm") (TE.encodeUtf8 source)
  writeFiles tmp files
  ev <- evaluateProject Dev tmp
  case ev of
    Left f -> pure (Left (pfDiagnostics f))
    Right e -> case (evBook e, pageGeometry (FileId 0) False (evStyle e)) of
      _ | errs@(_ : _) <- filter isError (evDiagnostics e) -> pure (Left errs)
      (Just book, Right geom) ->
        loadFonts provider (diskFiles tmp) (evStyleFile e) (evStyle e) [] >>= \case
          Left ds -> pure (Left ds)
          Right fonts -> do
            (_, _, bib) <- loadBibliography (diskFiles tmp) (evProject e)
            Right <$> act (PdfInput (diskFiles tmp) (evProject e) (evStyle e) book False [] bib Nothing (localStylesOf e) (chapterMasters (evProject e)) (evStyleFile e) Map.empty (projectVarTexts (manifestVars (projectManifest (evProject e)))) (evStyleText e) (manuscriptPaths e)) geom fonts
      (_, Left ds) -> pure (Left ds)
      (Nothing, _) -> pure (Left (filter isError (evDiagnostics e)))

-- | The master page of each chapter file that names one, as the driver passes it.
chapterMasters :: Project -> Map.Map FileId T.Text
chapterMasters p = Map.fromList [(fid, m) | (fid, Just m) <- projectChapters p]

{- | Lays out a project (manifest, style, sources) with the fake fonts and
returns the running head of each page and the layout (ADR 0014).
-}
layoutHeads :: BS.ByteString -> BS.ByteString -> [(FilePath, T.Text)] -> IO (Map.Map Int [T.Text], PdfLayout)
layoutHeads = layoutHeadsWith Nothing

{- | 'layoutHeads' with the texts of [vars] given in place of those the
driver passes, when given (docs/adr/0196).
-}
layoutHeadsWith :: Maybe (Map.Map [T.Text] T.Text) -> BS.ByteString -> BS.ByteString -> [(FilePath, T.Text)] -> IO (Map.Map Int [T.Text], PdfLayout)
layoutHeadsWith projectVars manifest style sources = withSystemTempDirectory "golem-heads" $ \tmp -> do
  BS.writeFile (tmp </> "manifest.toml") manifest
  BS.writeFile (tmp </> "style.toml") style
  writeTexts tmp sources
  ev <- evaluateProject Dev tmp
  case ev of
    Left f -> assertFailure (show (pfDiagnostics f))
    Right e -> case (evBook e, pageGeometry (FileId 0) False (evStyle e)) of
      _ | errs@(_ : _) <- filter isError (evDiagnostics e) -> assertFailure (show errs)
      (Just book, Right geom) -> do
        -- the variables of the running heads, as the driver passes them (golem-driver ADR 0022)
        let (vars, varDiags) = runningVars e
            inp = PdfInput (diskFiles tmp) (evProject e) (evStyle e) book False [] Map.empty Nothing (localStylesOf e) (chapterMasters (evProject e)) (evStyleFile e) vars (fromMaybe (projectVarTexts (manifestVars (projectManifest (evProject e)))) projectVars) (evStyleText e) (manuscriptPaths e)
        assertEqual "running head variables" [] varDiags
        r <- layoutPdf inp geom fakeFonts
        case r of
          Left ds -> assertFailure (show ds)
          Right layout -> pure (runningHeads inp geom layout, layout)
      (_, Left ds) -> assertFailure (show ds)
      (Nothing, _) -> assertFailure "no book"

-- | Lays out with no errors allowed.
layoutOk :: BS.ByteString -> T.Text -> [(FilePath, BS.ByteString)] -> IO (PageGeometry, PdfLayout)
layoutOk style source files = layoutMini style source files >>= either (assertFailure . show) pure

pt :: Sp
pt = 65536

-- | horizontalStyle with 24 characters a line: 10pt, 15pt pitch, 30 lines, 240pt.
horizontal24 :: BS.ByteString
horizontal24 = figStyle (replaceIn "characters = 12" "characters = 24" horizontalStyle)

-- | Replaces ASCII text in a style (the styles of these tests are byte strings, not UTF-8).
replaceIn :: T.Text -> T.Text -> BS.ByteString -> BS.ByteString
replaceIn from to = BC.pack . T.unpack . T.replace from to . T.pack . BC.unpack

-- | Figure numbers without chapter numbers: the test sources have no chapter heading.
figStyle :: BS.ByteString -> BS.ByteString
figStyle st = st <> "\n[figures]\nnumber = \"F{n}\"\n"

tinyImage :: IO [(FilePath, BS.ByteString)]
tinyImage = (\b -> [("images/tiny.jpg", b)]) <$> BS.readFile "../golem-pdf/test/fixtures/tiny.jpg"

wrapped :: T.Text -> T.Text -> T.Text
wrapped side width = "@figure images/tiny.jpg alt=\"t\" wrap=" <> side <> " width=" <> width <> "\n  キャプション。\n\n"

longPara :: Int -> T.Text
longPara n = T.replicate n "あいうえおかきくけこ" <> "\n\n"

-- | The only figure of a layout, the page it is on and its first grid line.
theFigure :: PdfLayout -> IO (Int, PlacedFigure, PageOut, Int)
theFigure pl = case [(fid, pf, p, slot) | (fid, pf) <- Map.toList (plFigures pl), p <- gridPages pl, (slot, s) <- poSlots p, s `elem` [SWrapped fid, SFigure fid]] of
  [x] -> pure x
  other -> assertFailure (show [(f, n, sl) | (f, _, PageOut {poNumber = n}, sl) <- other])

-- | The lines of a page from a grid line on, with their slots.
linesFrom :: PdfLayout -> PageOut -> Int -> [(Int, SetLine)]
linesFrom pl p from = [(slot, sl) | (slot, SLine lid) <- poSlots p, slot >= from, Just sl <- [Map.lookup lid (plLines pl)]]

-- | horizontalStyle with a sidenote column: 6zw wide, 1zw gap, 8pt; the sidenote pitch is 12pt.
sidenoteStyle :: BS.ByteString
sidenoteStyle = sidenoteStyleWith ""

-- | sidenoteStyle with more keys for the paragraph style sidenote (golem-driver ADR 0011); [sidenotes] stays last.
sidenoteStyleWith :: BS.ByteString -> BS.ByteString
sidenoteStyleWith keys = horizontalStyle <> "\n[paragraph-styles.sidenote]\nsize = \"8pt\"\n" <> keys <> "\n[sidenotes]\nwidth = \"6zw\"\ngap = \"1zw\"\n"

-- | One-character paragraphs that fill grid lines.
fillers :: Int -> T.Text
fillers n = T.replicate n "あ\n\n"

-- | Byte offsets of a pattern in a source.
offsetsIn :: T.Text -> T.Text -> [Int]
offsetsIn pat src = occurrences (TE.encodeUtf8 pat) (TE.encodeUtf8 src)

-- | The text of index or bibliography inlines, page numbers as numbers.
rendered :: [Inline] -> T.Text
rendered = T.concat . map inlineText

{- | Lays out a one-chapter project (with extra manifest lines before
[metadata]) and returns the text of the lines of each page.
-}
pagesMini :: T.Text -> BS.ByteString -> T.Text -> [(FilePath, BS.ByteString)] -> Map.Map T.Text [EntryPart] -> IO (Either [Diagnostic] [[T.Text]])
pagesMini manifestExtra style source files bib = withSystemTempDirectory "golem-pages" $ \tmp -> do
  BS.writeFile (tmp </> "manifest.toml") (TE.encodeUtf8 manifestExtra <> miniManifest)
  BS.writeFile (tmp </> "style.toml") style
  BS.writeFile (tmp </> "a.gm") (TE.encodeUtf8 source)
  writeFiles tmp files
  ev <- evaluateProject Dev tmp
  case ev of
    Left f -> pure (Left (pfDiagnostics f))
    Right e -> case (evBook e, filter isError (evDiagnostics e)) of
      (Just book, []) -> layoutPages fakeProvider (PdfInput (diskFiles tmp) (evProject e) (evStyle e) book False [] bib Nothing (localStylesOf e) (chapterMasters (evProject e)) (evStyleFile e) Map.empty (projectVarTexts (manifestVars (projectManifest (evProject e)))) (evStyleText e) (manuscriptPaths e))
      (_, ds) -> pure (Left ds)

{- | Headings of the body size on the body grid, as before the defaults of
golem-driver ADR 0032: for the tests that are not about headings.
-}
flatHeadings :: BS.ByteString
flatHeadings = BS.concat ["\n[headings." <> BC.pack (show l) <> "]\nsize = \"1zw\"\nlines = 1\n" | l <- [1 :: Int, 2, 3]]

-- | horizontalStyle with five lines a page.
fiveLines :: BS.ByteString
fiveLines = replaceIn "lines = 30" "lines = 5" horizontalStyle

-- | Builds a one-chapter project to HTML and returns the chapter and the style sheet.
htmlMini :: BS.ByteString -> T.Text -> IO (T.Text, T.Text)
htmlMini style source = withSystemTempDirectory "golem-html" $ \tmp -> do
  BS.writeFile (tmp </> "manifest.toml") (miniManifest <> "[targets.html]\n")
  BS.writeFile (tmp </> "style.toml") style
  BS.writeFile (tmp </> "a.gm") (TE.encodeUtf8 source)
  r <- build (defaultOptions tmp) {optTargets = Just [TargetHtml]}
  assertEqual "no errors" [] (map diagCode (filter isError (brDiagnostics r)))
  page <- TIO.readFile (tmp </> "build/html/a.html")
  css' <- TIO.readFile (tmp </> "build/html/style.css")
  pure (page, css')

-- | The rules of a content stream: x, y, width, height as written.
rulesIn :: BS.ByteString -> [[BS.ByteString]]
rulesIn content = [take 4 ws | l <- BC.lines content, let ws = BC.words l, drop 4 ws == ["re", "f"]]

-- | Content streams that draw (pages), each inflated.
pageContents :: BS.ByteString -> IO [BS.ByteString]
pageContents pdf = filter (\c -> " Tf" `BS.isInfixOf` c || " re f" `BS.isInfixOf` c) <$> inflateAll pdf

ptToRational :: BS.ByteString -> Rational
ptToRational t = case BC.split '.' t of
  [i] -> fromInteger (read (BC.unpack i))
  [i, f] ->
    let sign = if "-" `BS.isPrefixOf` i then -1 else 1
        whole = abs (read (BC.unpack i) :: Integer)
     in sign * (fromInteger whole + fromInteger (read (BC.unpack f)) / 10 ^ BS.length f)
  _ -> 0

-- | The Latin test fonts of golem-font: a CFF sans and a TrueType serif.
realLatinFonts :: IO (BS.ByteString, BS.ByteString)
realLatinFonts = (,) <$> BS.readFile "../golem-font/test/fonts/SourceSansPro-Regular.otf" <*> BS.readFile "../golem-font/test/fonts/SourceSerifVariable-Roman.ttf"

-- | How many times a pattern occurs.
occurrences :: BS.ByteString -> BS.ByteString -> [Int]
occurrences pat = go 0
  where
    go off s = case BS.breakSubstring pat s of
      (_, rest) | BS.null rest -> []
      (before, rest) -> (off + BS.length before) : go (off + BS.length before + 1) (BS.drop 1 rest)

-- | The size of every Tf operator in a content stream (the number before Tf).
tfSizes :: BS.ByteString -> [BS.ByteString]
tfSizes content = [size | l <- BC.lines content, (size, "Tf") <- zip (BC.words l) (drop 1 (BC.words l))]

{- | Fixed-width stand-in fonts: full-width characters one em, others half;
the role "wide" (face 2) sets everything one em wide; the role "heading"
is face 4; the glyphs of the role "inkless" (face 8) have no ink (G07101);
in the role "overhang" (face 10) ” is 0.4 em wide and the ink of every
glyph reaches 1.2 em (G07126, docs/adr/0302).
-}
fakeFonts :: LoadedFonts
fakeFonts =
  LoadedFonts
    { lfAdvance = advOf . shRole,
      lfWordAdvance = \s -> sum . map (advOf (shRole s)) . T.unpack,
      lfPairKern = \_ _ _ -> 0,
      lfCode = \_ g -> g,
      -- the fake fonts have no outlines: a test of [outline] gives its own (PdfSpec)
      lfGlyphOutline = \_ _ -> error "fakeFonts: no glyph outlines",
      lfColour = const Nothing,
      lfShape = \s t -> [Shaped (faceOf (shRole s)) (fromEnum c `mod` 65536) (advOf (shRole s) c) (T.singleton c) False i (0, 0) ClusterWhole 1 | (i, c) <- zip [0 ..] (T.unpack t)],
      lfUnicodeFont = Nothing,
      lfEmBoxCentral = const (38 / 100),
      lfCapHeight = const (7 / 10),
      lfFaceFile = const ("fonts/b.otf", "truetype"),
      lfInkBox = \ix g -> case ix of
        8 -> Nothing
        10 -> Just (1 / 20, -(1 / 10), 6 / 5, 8 / 10)
        -- JLReq's punctuation has its ink in the part of the em its spaces leave (docs/adr/0302)
        _ -> case punctSpace (charClass (toEnum g)) of
          (0, 0) -> Just (1 / 10, -(1 / 10), 9 / 10, 8 / 10)
          (pre, post) -> Just (pre + 1 / 20, -(1 / 10), 1 - post - 1 / 20, 8 / 10),
      -- no role has features, and every face has every feature (docs/adr/0268)
      lfRoleFeatures = const [],
      lfPunctuationProportional = const False,
      lfHasFeature = \_ _ -> True,
      lfFontOf = const Nothing,
      lfEmbed = \_ vertical used ->
        pure . Right $
          (Font "AAAAAA+Fake" (TrueTypeProgram "fake font program") vertical [(g, 1000) | (g, _) <- used] [] (880, -1000) 880 (-120) 700 80 (0, -120, 1000, 880) 0 (filter (not . T.null . snd) used) ("Adobe", "Identity", 0), False)
    }
  where
    -- the role "wide" sets every character one em wide
    advOf role c
      | role == "wide" = 1
      | role == "overhang" && c == '\x201D' = 2 / 5
      | otherwise = adv c
    faceOf = \case
      "wide" -> 2
      "heading" -> 4
      "code" -> 6
      "inkless" -> 8
      "overhang" -> 10
      _ -> 0
    adv c = if fromEnum c < 0x2000 then 1 / 2 else 1

{- | qpdf --check accepts the PDF. Where qpdf is not installed the check is
left out of the test that calls it, and 'qpdfInstalled' reports the SKIP;
with GOLEM_REQUIRE_EXTERNAL_TOOLS=1 (CI) the test fails instead.
-}
qpdfCheck :: BS.ByteString -> IO ()
qpdfCheck pdf = do
  qpdf <- optionalTool "qpdf" (findExecutable "qpdf")
  case qpdf of
    Nothing -> pure ()
    Just exe -> withSystemTempDirectory "golem-pdf" $ \dir -> do
      BS.writeFile (dir </> "out.pdf") pdf
      (code, out, err) <- readProcessWithExitCode exe ["--check", dir </> "out.pdf"] ""
      assertEqual (out <> err) ExitSuccess code

{- | pdftoppm, pdfinfo and pdftotext of Poppler (docs/adr ADR 0232), found
as 'qpdfCheck' finds qpdf: a missing one is a failure with
GOLEM_REQUIRE_EXTERNAL_TOOLS=1.
-}
pdftoppmTool, pdfinfoTool, pdftotextTool :: IO (Maybe FilePath)
pdftoppmTool = optionalTool "pdftoppm" (findExecutable "pdftoppm")
pdfinfoTool = optionalTool "pdfinfo" (findExecutable "pdfinfo")
pdftotextTool = optionalTool "pdftotext" (findExecutable "pdftotext")

-- | Every Flate stream of a PDF, inflated (others as they are).
inflateAll :: BS.ByteString -> IO [BS.ByteString]
inflateAll pdf = case BS.breakSubstring "stream\n" pdf of
  (_, rest) | BS.null rest -> pure []
  (_, rest) -> do
    let body = BS.drop 7 rest
        (content, rest') = BS.breakSubstring "\nendstream" body
    r <- try (evaluate (BL.toStrict (Z.decompress (BL.fromStrict content))))
    let inflated = either (\(_ :: SomeException) -> content) id r
    (inflated :) <$> inflateAll (BS.drop (BS.length "\nendstream") rest')

countingFonts :: IORef Int -> FontProvider
countingFonts ref = FontProvider (\_ _ _ _ -> modifyIORef' ref (+ 1) >> pure (Right fakeFonts))

notoBytes :: IO BS.ByteString
notoBytes = BS.readFile "../../samples/kanikosen/fonts/NotoSerifJP-Regular.otf"

-- | The fonts of the kanikosen fixture (Noto Serif JP), loaded by golem-font.
notoFonts :: IO LoadedFonts
notoFonts = do
  src <- TIO.readFile "../../samples/kanikosen/style.toml"
  style <- either (assertFailure . show) pure (parseStyle (FileId 0) src)
  loadFonts realProvider (diskFiles "../../samples/kanikosen") (FileId 0) style [] >>= either (assertFailure . show) pure

-- * notices (golem-syntax ADR 0002)

-- | What a build of a project left: the diagnostics and the files written.
data Notified = Notified
  { nDiagnostics :: ![Diagnostic],
    -- | the files written, by their paths under build/
    nOutputs :: ![(FilePath, BS.ByteString)]
  }

-- | Builds a project of the given files with the options.
buildNotified :: [(FilePath, BS.ByteString)] -> (BuildOptions -> BuildOptions) -> IO Notified
buildNotified = buildNotifiedWith fakeProvider

-- | 'buildNotified' with the fonts of a provider: the real fonts for the colour glyphs (root ADR 0638).
buildNotifiedWith :: FontProvider -> [(FilePath, BS.ByteString)] -> (BuildOptions -> BuildOptions) -> IO Notified
buildNotifiedWith provider files f = withSystemTempDirectory "golem-notice" $ \tmp -> do
  writeFiles tmp files
  r <- build (f (defaultOptions tmp) {optFonts = provider})
  outs <- forM (sort (brWritten r)) $ \p -> (drop (length (tmp </> "build/")) p,) <$> BS.readFile p
  pure (Notified (brDiagnostics r) outs)

-- | horizontalStyle in two columns two em apart (docs/adr ADR 0018).
horizontal2 :: BS.ByteString
horizontal2 = replaceIn "columns = 1" "columns = 2\ncolumn-gap = \"2zw\"" horizontalStyle

-- | The text of a set line.
setLineText :: SetLine -> T.Text
setLineText sl = T.concat [bcText c | Box _ c <- lineItems (slLine sl)]

-- | The files of a build directory and their bytes, by path.
buildFiles :: FilePath -> IO (Map.Map FilePath BS.ByteString)
buildFiles dir = do
  entries <- listDirectory dir
  maps <- mapM one entries
  pure (Map.unions maps)
  where
    one e = do
      isDir <- doesDirectoryExist (dir </> e)
      if isDir
        then Map.mapKeys (e </>) <$> buildFiles (dir </> e)
        else Map.singleton e <$> BS.readFile (dir </> e)

-- | The path of the file a diagnostic is in and where it starts.
whereIs :: Built -> Diagnostic -> (Maybe FilePath, Int)
whereIs b d = (fmap siPath (Map.lookup (spanFile (diagSpan d)) (bSources b)), spanStart (diagSpan d))

-- | The diagnostics of one code.
diagnosticsOf :: T.Text -> [Diagnostic] -> [Diagnostic]
diagnosticsOf c ds = [d | d <- ds, diagCode d == DiagnosticCode c]

-- | The errors of one code.
ofCode :: T.Text -> Built -> [Diagnostic]
ofCode c = diagnosticsOf c . bErrors

{- | A diagnostic as its code, message, file and span, so that a test
compares all of them at once.
-}
described :: Diagnostic -> (T.Text, T.Text, FileId, Int, Int)
described d =
  let DiagnosticCode c = diagCode d
      sp = diagSpan d
   in (c, diagMessage d, spanFile sp, spanStart sp, spanEnd sp)

-- | The diagnostics of a layout that failed, described; a layout that succeeded has none.
layoutErrors :: Either [Diagnostic] a -> [(T.Text, T.Text, FileId, Int, Int)]
layoutErrors = either (map described) (const [])

-- ------------------------------------------------------------------ the objects of a PDF (docs/adr ADR 0076)

-- | A value of a PDF object, as far as the tests read one.
data PdfValue
  = PdfDict [(BS.ByteString, PdfValue)]
  | PdfArray [PdfValue]
  | PdfRef Int
  | PdfAtom BS.ByteString
  deriving stock (Eq, Show)

{- | The values of the objects of a PDF without object streams, by number:
what follows @N 0 obj@, up to the stream or @endobj@. Golem writes no
object streams, and @qpdf --qdf --object-streams=disable@ writes none
either; the stream data is not read.
-}
pdfObjects :: BS.ByteString -> Map.Map Int PdfValue
pdfObjects pdf = Map.fromList (go pdf)
  where
    go b = case BS.breakSubstring " 0 obj" b of
      (before, rest)
        | BS.null rest -> []
        | otherwise ->
            let num = BC.reverse (BC.takeWhile isDigitC (BC.reverse before))
                -- the header starts a line
                atLineStart = maybe True ((`elem` ("\r\n" :: String)) . snd) (BC.unsnoc (BS.take (BS.length before - BS.length num) before))
                body = BS.drop (BS.length " 0 obj") rest
                next = go body
             in case (BC.readInt num, pdfValue (pdfTokens (objectText body))) of
                  (Just (n, _), Just (v, _)) | not (BS.null num), atLineStart -> (n, v) : next
                  _ -> next
    isDigitC = isDigit
    -- the text of the object before its stream data, which is not PDF syntax
    objectText body = fst (BS.breakSubstring "stream" (fst (BS.breakSubstring "endobj" body)))

-- | The tokens of PDF syntax: delimiters, names, numbers, keywords, strings.
pdfTokens :: BS.ByteString -> [BS.ByteString]
pdfTokens b0 = case BC.uncons (BC.dropWhile isWhite b0) of
  Nothing -> []
  Just (c, rest)
    | c == '%' -> pdfTokens (BC.dropWhile (/= '\n') rest)
    | c == '<', Just ('<', r) <- BC.uncons rest -> "<<" : pdfTokens r
    | c == '>', Just ('>', r) <- BC.uncons rest -> ">>" : pdfTokens r
    | c == '<' -> let (h, r) = BC.break (== '>') rest in ("<" <> h <> ">") : pdfTokens (BS.drop 1 r)
    | c == '[' || c == ']' -> BC.singleton c : pdfTokens rest
    | c == '(' -> let (s, r) = literal (1 :: Int) rest "" in ("(" <> s) : pdfTokens r
    | otherwise ->
        let (t, r) = BC.break (\x -> isWhite x || x `elem` ("/<>[]()%" :: String)) rest
         in (BC.singleton c <> t) : pdfTokens r
  where
    isWhite x = x `elem` (" \t\r\n\f\0" :: String)
    literal depth b acc = case BC.uncons b of
      Nothing -> (acc, "")
      Just ('\\', r) -> literal depth (BS.drop 1 r) (acc <> "\\" <> BS.take 1 r)
      Just ('(', r) -> literal (depth + 1) r (acc <> "(")
      Just (')', r)
        | depth == 1 -> (acc <> ")", r)
        | otherwise -> literal (depth - 1) r (acc <> ")")
      Just (x, r) -> literal depth r (BC.snoc acc x)

-- | The first value of the tokens, and the tokens after it.
pdfValue :: [BS.ByteString] -> Maybe (PdfValue, [BS.ByteString])
pdfValue = \case
  "<<" : rest -> dict [] rest
  "[" : rest -> array [] rest
  a : b : "R" : rest | Just (n, "") <- BC.readInt a, Just _ <- BC.readInt b -> Just (PdfRef n, rest)
  t : rest | t `notElem` [">>", "]"] -> Just (PdfAtom t, rest)
  _ -> Nothing
  where
    dict acc = \case
      ">>" : rest -> Just (PdfDict (reverse acc), rest)
      k : rest | "/" `BS.isPrefixOf` k -> do
        (v, rest') <- pdfValue rest
        dict ((k, v) : acc) rest'
      _ -> Nothing
    array acc = \case
      "]" : rest -> Just (PdfArray (reverse acc), rest)
      ts -> do
        (v, rest) <- pdfValue ts
        array (v : acc) rest

-- | The value of a key of a dictionary, its reference followed.
pdfLookup :: Map.Map Int PdfValue -> BS.ByteString -> PdfValue -> Maybe PdfValue
pdfLookup objs key = \case
  PdfDict kvs -> resolve <$> lookup key kvs
  _ -> Nothing
  where
    resolve = \case
      PdfRef n -> Map.findWithDefault (PdfAtom "null") n objs
      v -> v

-- ------------------------------------------------------------------ the structure tree read from the bytes of a PDF (root ADR 0495)

{- | The objects of a PDF by number, found by its xref table: the value of
each, and the data of its stream, inflated when the stream is Flate.
-}
pdfIndirect :: BS.ByteString -> Map.Map Int (PdfValue, Maybe BS.ByteString)
pdfIndirect pdf = Map.fromList [(n, object n o end) | (n, o, end) <- zip3 [1 ..] offsets (drop 1 offsets <> [xrefAt])]
  where
    xrefAt = maybe 0 fst (BC.readInt (BC.dropWhile (not . isDigit) (snd (BS.breakSubstring "startxref" (BS.drop (BS.length pdf - 64) pdf)))))
    count = maybe 0 fst (BC.readInt (BS.drop (BS.length "xref\n0 ") (BS.drop xrefAt pdf)))
    entries = BS.drop 1 (BC.dropWhile (/= '\n') (BS.drop (BS.length "xref\n") (BS.drop xrefAt pdf)))
    offsets = [maybe 0 fst (BC.readInt (BS.take 10 (BS.drop (20 * i) entries))) | i <- [1 .. count - 1]]
    object n o end =
      let body = BS.drop (BS.length (BC.pack (show n) <> " 0 obj\n")) (BS.take (end - o) (BS.drop o pdf))
       in case BS.breakSubstring "\nstream\n" body of
            (dict, rest)
              | not (BS.null rest) ->
                  let v = maybe (PdfAtom "null") fst (pdfValue (pdfTokens dict))
                      len = case lookup "/Length" (dictEntries v) of
                        Just (PdfAtom l) | Just (k, _) <- BC.readInt l -> k
                        _ -> 0
                      raw = BS.take len (BS.drop (BS.length "\nstream\n") rest)
                      inflated
                        | lookup "/Filter" (dictEntries v) == Just (PdfAtom "/FlateDecode") = BL.toStrict (Z.decompress (BL.fromStrict raw))
                        | otherwise = raw
                   in (v, Just inflated)
            _ -> (maybe (PdfAtom "null") fst (pdfValue (pdfTokens (fst (BS.breakSubstring "\nendobj" body)))), Nothing)
    dictEntries = \case
      PdfDict kvs -> kvs
      _ -> []

-- | The text of a string token: a literal or hexadecimal string, as UTF-8 or as UTF-16BE after a byte order mark.
pdfStringText :: BS.ByteString -> T.Text
pdfStringText tok = case BC.uncons tok of
  Just ('(', r) -> decode (unescape (BS.take (BS.length r - 1) r))
  Just ('<', r) -> decode (unhex (BS.take (BS.length r - 1) r))
  _ -> TE.decodeUtf8 tok
  where
    decode b
      | BS.take 2 b == BS.pack [0xFE, 0xFF] = TE.decodeUtf16BE (BS.drop 2 b)
      | otherwise = TE.decodeUtf8 b
    unescape b = case BC.uncons b of
      Nothing -> ""
      Just ('\\', r) -> BS.take 1 r <> unescape (BS.drop 1 r)
      Just (c, r) -> BC.cons c (unescape r)
    unhex b = BS.pack [fromIntegral (hexDigits (BS.take 2 (BS.drop i b))) | i <- [0, 2 .. BS.length b - 2]]

-- | A hexadecimal number; 0 when it is not one.
hexDigits :: BS.ByteString -> Int
hexDigits b = case readHex (BC.unpack b) of
  [(n, "")] -> n
  _ -> 0

-- | A line of the structure tree read from a PDF: an element, a leaf with its text, or the link annotations of a link.
data StructLine
  = ElementLine T.Text
  | LeafLine T.Text
  | AnnotLine Int
  deriving stock (Eq, Show)

{- | The structure tree of a PDF read from its bytes, each line with its
depth: from the StructTreeRoot of the catalog, each element with its type
(/S), language (/Lang), alternate text (/Alt), ID and attributes (/A, the
owner /O first, then the other entries in the order written), and its kids
in order; the marked content of a kid run of the same element as one leaf
whose text is that of the glyphs they draw (by the ToUnicode entries of
their fonts, or their ActualText); a run of OBJR kids as one line of their
number (root ADR 0495 I4).
-}
pdfStructureLines :: BS.ByteString -> [(Int, StructLine)]
pdfStructureLines pdf = concat [element 0 (deref k) | Just root <- [get "/StructTreeRoot" catalog], k <- kids root]
  where
    objs = pdfIndirect pdf
    value n = maybe (PdfAtom "null") fst (Map.lookup n objs)
    deref = \case
      PdfRef n -> value n
      v -> v
    raw k = \case
      PdfDict kvs -> lookup k kvs
      _ -> Nothing
    get k v = deref <$> raw k v
    trailerRoot = case pdfValue (pdfTokens (snd (BS.breakSubstring "<<" (snd (BS.breakSubstring "trailer" pdf))))) of
      Just (t, _) | Just (PdfRef n) <- raw "/Root" t -> n
      _ -> 1
    catalog = value trailerRoot
    pages = case get "/Kids" =<< get "/Pages" catalog of
      Just (PdfArray ks) -> [n | PdfRef n <- ks]
      _ -> []
    pageIndex = Map.fromList (zip pages [0 :: Int ..])
    texts = Map.fromList [((i, m), t) | (i, p) <- zip [0 ..] pages, (m, t) <- Map.toList (pageMarkedTexts objs (value p))]
    kids e = case get "/K" e of
      Just (PdfArray ks) -> ks
      Just k -> [k]
      Nothing -> []
    name = \case
      Just (PdfAtom a) -> TE.decodeUtf8 (BS.drop 1 a)
      _ -> ""
    atom k e = case raw k e of
      Just (PdfAtom a) -> Just a
      _ -> Nothing
    element depth e =
      let pg = case raw "/Pg" e of
            Just (PdfRef p) -> Map.lookup p pageIndex
            _ -> Nothing
          kind k = case k of
            PdfRef n | Just (PdfAtom "/StructElem") <- get "/Type" (value n) -> Left (value n)
            PdfAtom a | Just (m, _) <- BC.readInt a -> Right (Just (pg, m))
            PdfDict _
              | get "/Type" k == Just (PdfAtom "/MCR"), Just (PdfRef p) <- raw "/Pg" k, Just m <- atom "/MCID" k, Just (mcid, _) <- BC.readInt m -> Right (Just (Map.lookup p pageIndex, mcid))
              | get "/Type" k == Just (PdfAtom "/OBJR") -> Right Nothing
            _ -> Right (Just (Nothing, -1))
          runs = groupBy sameRun (map kind (kids e))
          sameRun (Right (Just _)) (Right (Just _)) = True
          sameRun (Right Nothing) (Right Nothing) = True
          sameRun _ _ = False
          kidLines = \case
            [Left c] -> element (depth + 1) c
            run@(Right (Just _) : _) -> [(depth + 1, LeafLine (T.concat [Map.findWithDefault "" (p, m) texts | Right (Just (Just p, m)) <- run]))]
            run -> [(depth + 1, AnnotLine (length run))]
          attrs = case get "/A" e of
            Just (PdfArray as) -> map deref as
            Just a -> [a]
            Nothing -> []
          attrText a = " /" <> name (raw "/O" a) <> T.concat [" " <> TE.decodeUtf8 k <> " " <> TE.decodeUtf8 (objectText v) | PdfDict kvs <- [a], (k, v) <- kvs, k /= "/O"]
          line =
            name (raw "/S" e)
              <> T.concat [" Lang=" <> pdfStringText t | Just t <- [atom "/Lang" e]]
              <> T.concat [" Alt=\"" <> pdfStringText t <> "\"" | Just t <- [atom "/Alt" e]]
              <> T.concat [" ID=" <> pdfStringText t | Just t <- [atom "/ID" e]]
              <> T.concat (map attrText attrs)
       in (depth, ElementLine line) : concatMap kidLines runs
    objectText = \case
      PdfDict kvs -> "<<" <> BS.concat [" " <> k <> " " <> objectText v | (k, v) <- kvs] <> " >>"
      PdfArray vs -> "[" <> BS.intercalate " " (map objectText vs) <> "]"
      PdfRef n -> BC.pack (show n) <> " 0 R"
      PdfAtom a -> a

-- | The PDF a build of a project writes (golem build --target pdf), or the errors when it writes none.
builtPdf :: BuildOptions -> IO (Either [Diagnostic] BS.ByteString)
builtPdf opts = do
  r <- build opts {optTargets = Just [TargetPdf]}
  case filter (".pdf" `isSuffixOf`) (brWritten r) of
    [p] -> Right <$> BS.readFile p
    _ -> pure (Left (filter isError (brDiagnostics r)))

-- | The structure tree of 'builtPdf' read from its bytes ('pdfStructureText', root ADR 0495 I4).
builtStructure :: BuildOptions -> IO (Either [Diagnostic] T.Text)
builtStructure opts = fmap pdfStructureText <$> builtPdf opts

-- | 'pdfStructureLines' as the text of the structure-tree goldens (root ADR 0495 I4).
pdfStructureText :: BS.ByteString -> T.Text
pdfStructureText pdf = T.unlines [T.replicate depth "  " <> text l | (depth, l) <- pdfStructureLines pdf]
  where
    text = \case
      ElementLine t -> t
      LeafLine t -> "\"" <> t <> "\""
      AnnotLine n -> "OBJR " <> T.pack (show n)

-- | The text of each leaf of the structure tree of a PDF ('pdfStructureLines'), in the order of the tree (docs/adr ADR 0227, root ADR 0495).
pdfLeafRuns :: BS.ByteString -> [T.Text]
pdfLeafRuns pdf = [t | (_, LeafLine t) <- pdfStructureLines pdf]

{- | The text each marked content of a page draws, by MCID: its glyphs by
the ToUnicode entries of their fonts (U+FFFD for a glyph without one), the
replacement of an ActualText span in place of what it holds, an image
"[image]" and a form "[form]".
-}
pageMarkedTexts :: Map.Map Int (PdfValue, Maybe BS.ByteString) -> PdfValue -> Map.Map Int T.Text
pageMarkedTexts objs page = Map.fromListWith (flip (<>)) (go "" [] (BC.lines content))
  where
    value n = maybe (PdfAtom "null") fst (Map.lookup n objs)
    streamOf = \case
      Just (PdfRef n) -> fromMaybe "" (snd =<< Map.lookup n objs)
      _ -> ""
    lookupIn k = lookup k . entriesOf
    entriesOf = \case
      PdfDict kvs -> kvs
      _ -> []
    content = streamOf (lookupIn "/Contents" page)
    resources = fromMaybe (PdfDict []) (lookupIn "/Resources" page)
    fontRefs = maybe [] entriesOf (lookupIn "/Font" resources)
    unicode = Map.fromList [(k, cmapEntries (streamOf (lookupIn "/ToUnicode" (deref r)))) | (k, r) <- fontRefs]
    xobjects = Map.fromList [(k, lookupIn "/Subtype" (deref r)) | (k, r) <- maybe [] entriesOf (lookupIn "/XObject" resources)]
    deref = \case
      PdfRef n -> value n
      v -> v
    xobjectText = \case
      Just (Just (PdfAtom "/Image")) -> "[image]"
      Just (Just (PdfAtom "/Form")) -> "[form]"
      _ -> ""
    go :: BS.ByteString -> [Maybe Int] -> [BS.ByteString] -> [(Int, T.Text)]
    go _ _ [] = []
    go font stack (l : rest) =
      let ts = pdfTokens l
          -- the MCID of the marked content the line is in, outside an ActualText span
          leaf
            | Just (-1) `elem` stack = Nothing
            | otherwise = listToMaybe (catMaybes stack)
          emit t = [(m, t) | Just m <- [leaf]]
       in case reverse ts of
            "BDC" : _
              | ("/MCID" : m : _) <- dropWhile (/= "/MCID") ts, Just (mcid, _) <- BC.readInt m -> (mcid, "") : go font (Just mcid : stack) rest
              | ("/ActualText" : t : _) <- dropWhile (/= "/ActualText") ts -> emit (pdfStringText t) <> go font (Just (-1) : stack) rest
              | otherwise -> go font (Nothing : stack) rest
            ["EMC"] -> go font (drop 1 stack) rest
            "Tj" : g : _ -> emit (Map.findWithDefault "\xFFFD" (hexDigits (BS.drop 1 (BS.take (BS.length g - 1) g))) (Map.findWithDefault Map.empty font unicode)) <> go font stack rest
            _
              | ("Do" : x : _) <- dropWhile (/= "Do") (reverse ts) -> emit (xobjectText (Map.lookup x xobjects)) <> go font stack rest
              | (f : _ : "Tf" : _) <- dropWhile (not . ("/" `BS.isPrefixOf`)) (dropWhile (/= "BT") ts) -> go f stack rest
              | otherwise -> go font stack rest

-- | The bfchar entries of a ToUnicode CMap: glyph to text.
cmapEntries :: BS.ByteString -> Map.Map Int T.Text
cmapEntries cmap = Map.fromList (go False (BC.lines cmap))
  where
    go _ [] = []
    go inside (l : rest)
      | "beginbfchar" `BS.isSuffixOf` l = go True rest
      | l == "endbfchar" = go False rest
      | inside, [c, t] <- BC.words l = (hexDigits (strip c), TE.decodeUtf16BE (unhex (strip t))) : go inside rest
      | otherwise = go inside rest
    strip = BC.filter (`notElem` ("<>" :: String))
    unhex b = BS.pack [fromIntegral (hexDigits (BS.take 2 (BS.drop i b))) | i <- [0, 2 .. BS.length b - 2]]

{- | The PDF as @qpdf --qdf --object-streams=disable@ writes it, where qpdf
is installed ('optionalTool': a failure with GOLEM_REQUIRE_EXTERNAL_TOOLS=1).
-}
qpdfExpanded :: BS.ByteString -> IO (Maybe BS.ByteString)
qpdfExpanded pdf = do
  qpdf <- optionalTool "qpdf" (findExecutable "qpdf")
  case qpdf of
    Nothing -> pure Nothing
    Just exe -> withSystemTempDirectory "golem-qdf" $ \dir -> do
      BS.writeFile (dir </> "in.pdf") pdf
      (code, out, err) <- readProcessWithExitCode exe ["--qdf", "--object-streams=disable", dir </> "in.pdf", dir </> "out.pdf"] ""
      assertEqual (out <> err) ExitSuccess code
      Just <$> BS.readFile (dir </> "out.pdf")

{- | Existing grid-coordinate assertions remain exact after the typesetter
normalizes positions to sp. Reject any non-grid result in these fixtures.
-}
gridPages :: PdfLayout -> [PageOut]
gridPages layout = map restore (plPages layout)
  where
    pitch = pgLinePitch (feGeom (plFlowEnv layout))
    count = gridCount pitch
    restore page = fmap count page {poBoxes = [seg {bsLast = bsLast seg - pitch} | seg <- poBoxes page]}

gridCount :: Sp -> Sp -> Int
gridCount pitch (Sp n)
  | n `mod` unSp pitch == 0 = fromInteger (n `div` unSp pitch)
  | otherwise = error "grid fixture produced a non-grid position"

-- | A retained TrueType glyph has a nonempty slice of the glyf table.
trueTypeGlyphPresent :: BS.ByteString -> Int -> Bool
trueTypeGlyphPresent font gid =
  or
    [ gid < readAt 2 (maxp + 4)
        && readAt entry (loca + gid * entry) < readAt entry (loca + (gid + 1) * entry)
    | headTable <- table "head",
      let entry = if readAt 2 (headTable + 50) == 0 then 2 else 4,
      loca <- table "loca",
      maxp <- table "maxp"
    ]
  where
    readAt :: Int -> Int -> Int
    readAt len at = BS.foldl' (\n b -> 256 * n + fromIntegral b) 0 (BS.take len (BS.drop at font))
    table tag = [readAt 4 (at + 8) | n <- [0 .. readAt 2 4 - 1], let at = 12 + n * 16, BS.take 4 (BS.drop at font) == tag]

{- | Normalize the Golem version in @/Producer@, the second element of @/ID@,
and @startxref@ so raw PDF comparisons are independent of the package version.
-}
normalisePdf :: BS.ByteString -> BS.ByteString
normalisePdf = normaliseStartxref . normaliseId . normaliseProducer
  where
    normaliseProducer b = case BS.breakSubstring "/Producer (Golem " b of
      (before, rest)
        | BS.null rest -> b
        | otherwise ->
            let afterPrefix = BS.drop (BS.length "/Producer (Golem ") rest
                (_, afterVer) = BS.break (== 0x29) afterPrefix
             in before <> "/Producer (Golem <VERSION>" <> afterVer
    normaliseId b = case BS.breakSubstring "/ID [<" b of
      (before, rest)
        | BS.null rest -> b
        | otherwise ->
            let (kept, others) = BS.splitAt (BS.length "/ID [<" + 32 + BS.length "> <") rest
             in before <> kept <> BS.replicate 32 48 <> BS.drop 32 others
    normaliseStartxref b = case BS.breakSubstring "\nstartxref\n" b of
      (before, rest)
        | BS.null rest -> b
        | otherwise -> before <> "\nstartxref\n<STARTXREF>" <> BS.dropWhile (isDigit . toEnum . fromIntegral) (BS.drop (BS.length "\nstartxref\n") rest)
