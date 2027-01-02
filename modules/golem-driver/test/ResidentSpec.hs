{- | The book set from the state of the build before is the book set from
scratch (root ADR 0896 I1, I3-I7, I9): after every kind of edit, at the
boundaries, and after builds that do not end.
-}
module ResidentSpec (residentTests, residentChild, residentChildKey, residentParallelTests) where

import Control.Exception (AsyncException (UserInterrupt), ErrorCall (..), SomeException, throwIO, try)
import Control.Monad (foldM, foldM_, forM, forM_, unless, void, when)
import Data.ByteString qualified as BS
import Data.ByteString.Char8 qualified as BC
import Data.Either (fromLeft)
import Data.IORef
import Data.List (nub)
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Maybe (isJust, isNothing)
import Data.Set qualified as Set
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import GHC.Conc (getNumCapabilities)
import Golem.Doc.Count (IrCount (..))
import Golem.Driver
import Golem.Driver.BookPdf
import Golem.Project.Files (diskFiles)
import Golem.Syntax
import Golem.Syntax.Reuse (Reuse (..))
import Golem.Syntax.Sha256 (sha256)
import Golem.TestSupport.EditedBook
import System.Directory (createDirectoryIfMissing, doesFileExist, listDirectory, removeFile)
import System.Environment (getEnvironment, getExecutablePath)
import System.FilePath (takeDirectory, (</>))
import System.IO.Temp (withSystemTempDirectory)
import System.Mem (performMajorGC)
import System.Mem.Weak (deRefWeak, mkWeakPtr)
import System.Process (CreateProcess (..), proc, readCreateProcess)
import Test.Tasty (TestTree, testGroup)
import Test.Tasty.HUnit

type Sources = Map FilePath BS.ByteString

-- | The two fonts that the edits change between: both have the Latin letters, and neither the one Japanese one.
twoFonts :: IO [BS.ByteString]
twoFonts = mapM (BS.readFile . ("../../samples/math/fonts/" <>)) ["SourceSerif4-Regular.otf", "SourceSansPro-Regular.otf"]

-- | Makes the files of a project those given, and evaluates it.
evaluated :: FilePath -> Sources -> IO Evaluated
evaluated dir files = do
  old <-
    concat
      <$> forM
        ["", "fonts", "images"]
        ( \d -> do
            createDirectoryIfMissing True (dir </> d)
            names <- listDirectory (dir </> d)
            pure [if null d then n else d <> "/" <> n | n <- names]
        )
  forM_ old $ \p -> do
    isFile <- doesFileExist (dir </> p)
    when (isFile && Map.notMember p files) (removeFile (dir </> p))
  forM_ (Map.toList files) $ \(p, bytes) -> createDirectoryIfMissing True (takeDirectory (dir </> p)) >> BS.writeFile (dir </> p) bytes
  evaluateProjectWith (diskFiles dir) Map.empty (optProfile (defaultOptions dir)) dir >>= \case
    Right e -> pure e
    Left _ -> assertFailure ("the project is not read: " <> dir)

-- | What a build gave, to compare: the files and the diagnostics in order, with every field of their places.
type Given = Either [String] ([BS.ByteString], [String], T.Text)

built :: FilePath -> Maybe TimingsObserver -> Reuse BookState -> Evaluated -> IO (Given, Maybe BookState)
built dir timings reuse e =
  buildBook reuse (BookRequest dir (diskFiles dir) Nothing timings) e >>= \case
    Left ds -> pure (Left (map show ds), Nothing)
    Right (made, after) -> pure (Right ([boPdf made, boLayoutMap made, boPages made, boPageValues made], map show (boDiagnostics made), renderJson (boSources made) (boDiagnostics made)), after)

same :: String -> Given -> Given -> IO ()
same name expected given = case (expected, given) of
  (Right (files, ds, json), Right (files', ds', json')) -> do
    forM_ (zip3 ["the PDF", "layout-map.json", "pages.json", "page-values.json"] files files') $ \(file, a, b) ->
      unless (a == b) (assertFailure (name <> ": " <> file <> " is not that from scratch, at byte " <> show (length (takeWhile id (BS.zipWith (==) a b)))))
    assertEqual (name <> ": the diagnostics") ds ds'
    assertEqual (name <> ": the diagnostics as JSON") json json'
  _ -> assertBool (name <> ": " <> show (fromLeft [] expected, fromLeft [] given)) (expected == given)

{- | The builds of a book after each of the steps, each from the state of the
one before, beside those from scratch. A build with errors leaves the state.
-}
inTurn :: FilePath -> Maybe BookState -> [(String, Sources)] -> IO (Maybe BookState)
inTurn dir = foldM $ \before (name, files) -> do
  e <- evaluated dir files
  (expected, _) <- built dir Nothing FromScratch e
  (given, after) <- built dir Nothing (Resident before) e
  same name expected given
  case given of
    Left _ -> pure before
    Right _ -> assertBool (name <> ": a state is kept") (isJust after) >> pure after

inBook :: (FilePath -> IO a) -> IO a
inBook = withSystemTempDirectory "golem-resident"

resident :: [(String, Sources)] -> IO ()
resident steps = inBook $ \dir -> void $ inTurn dir Nothing steps

-- | The book after each of the fifteen edits, one on the other.
editedInTurn :: [(String, Model)]
editedInTurn = ("the first build", firstModel) : ("nothing", firstModel) : reverse (fst (foldl step ([], firstModel) (zip [3 ..] edits)))
  where
    step (done, m) (n, (name, edit)) = let after = edit n m in ((name, after) : done, after)

-- | A build with its stages measured as @--timings-detail@ does, and the stages.
measured :: (TimingsObserver -> IO a) -> IO (a, [TimingsSpan])
measured run = do
  session <- startTimingsSession WithStages (realTimingsClock (pure Nothing))
  made <- withTimingsSpan session PhaseBuild [] (run (observerOfSession session))
  finishTimingsSession session "" "" ResultOk >>= \case
    Right report -> pure (made, stagesIn (trRoot report))
    Left why -> assertFailure (T.unpack why)
  where
    stagesIn s = s : concatMap stagesIn (tsChildren s)

residentTests :: TestTree
residentTests =
  testGroup
    "the whole book from the state of the build before (root ADR 0896)"
    [ testCase "root ADR 0896 I1, I4: after each of the fifteen edits, one on the other, the files and the diagnostics are those from scratch" $ do
        fonts <- twoFonts
        resident [(name, bookFiles fonts m) | (name, m) <- editedInTurn],
      -- in parts, which run beside one another
      testGroup
        "root ADR 0896 I1: 50 books of 20 edits at random are those from scratch"
        [ testCase ("the seeds from " <> show from) $ do
            fonts <- twoFonts
            forM_ [from .. from + 4] $ \seed ->
              resident (("seed " <> show seed, bookFiles fonts firstModel) : [("seed " <> show seed <> ", " <> name, bookFiles fonts m) | (name, m) <- randomEdits seed 20 firstModel])
        | from <- [1, 6 .. 46]
        ],
      testCase "root ADR 0896 I1: the files are those that golem build writes" $ do
        fonts <- twoFonts
        inBook $ \dir -> do
          e <- evaluated dir (bookFiles fonts firstModel)
          (given, _) <- built dir Nothing FromScratch e
          r <- build (defaultOptions dir) {optTargets = Just [TargetPdf], optNoNotices = True, optSourceMap = True}
          names <- listDirectory (dir </> "build/pdf")
          onDisk <- mapM (BS.readFile . ((dir </> "build/pdf") </>)) (filter (T.isSuffixOf ".pdf" . T.pack) names <> ["layout-map.json", "pages.json", "page-values.json"])
          same "golem build" (Right (onDisk, map show (brDiagnostics r), renderJson (brSources r) (brDiagnostics r))) given,
      testCase "root ADR 0896 I1: a book of one page, and of one unit" $ do
        fonts <- twoFonts
        let one source = alone fonts [("a.gm", source)]
        resident [("one unit", one "One line.\n"), ("its text", one "Another line.\n"), ("two units", one "Another line.\n\nOne more.\n"), ("one again", one "One more.\n"), ("nothing in it", one "\n"), ("one line", one "One line.\n")],
      testCase "root ADR 0896 I1: paragraphs that fill the last page of a chapter to its end, and go a line over it" $ do
        fonts <- twoFonts
        let withLines n = editChapter 1 (\c -> c {cParagraphs = replicate n "One line."}) firstModel
        resident [(show n <> " lines", bookFiles fonts (withLines n)) | n <- [1 .. 26 :: Int] <> [25, 24 .. 1]],
      testCase "root ADR 0896 I1: chapters are added, taken away and put in another order" $ do
        fonts <- twoFonts
        let chapters = mChapters firstModel
            d = chapterNamed "d" "a" True
            shown = [("the three", chapters), ("one more", chapters <> [d]), ("the order", d : reverse chapters), ("one before", reverse chapters), ("the three again", chapters), ("one between", take 1 chapters <> [d] <> drop 1 chapters)]
        resident [(name, bookFiles fonts firstModel {mChapters = cs}) | (name, cs) <- shown],
      testCase "root ADR 0896 I1, I2: a file that starts with a paragraph after one that ends with a wrapped figure" $ do
        fonts <- twoFonts
        let figure = "Before.\n\n@figure images/p.png alt=\"p\" wrap=end width=8zw\n\n"
            beside text = alone fonts [("a.gm", figure), ("b.gm", text)]
            long n = T.unwords (replicate n "beside") <> ".\n"
        resident [(name, beside text) | (name, text) <- [("beside it", long 40), ("longer", long 60), ("short", long 2), ("a heading", "# Head\n\n" <> long 9), ("beside it again", long 40), ("a word", "Other " <> long 40)]],
      testCase "root ADR 0896 I1: the bytes of the output profile change under its name" $ do
        fonts <- twoFonts
        profiles <- mapM BS.readFile ["../../scripts/ci/testdata/conformance/golem-test-cmyk.icc", "data/icc/JapanColor2011Coated.icc"]
        let withProfile p = Map.insert "x.icc" p (Map.adjust (<> "\n[color]\nintent = \"x.icc\"\n") "style.toml" (Map.insert "a.gm" "Plain text.\n" (alone fonts [("a.gm", "Plain text.\n")])))
        resident (zipWith (\n p -> ("profile " <> show n, withProfile p)) [1 :: Int ..] (profiles <> profiles)),
      testCase "root ADR 0896 I1, I4: after a build with errors, of the sources or of the layout, the book is set from the state before them" $ do
        fonts <- twoFonts
        let first' = bookFiles fonts firstModel
            wrong text = Map.adjust (<> text) "b.gm" first'
        resident
          [ ("the first build", first'),
            ("a command that is not there", wrong "\n\n@nothing-such\n"),
            ("corrected", wrong "\n\nCorrected.\n"),
            ("a figure that may not be wrapped", Map.adjust (TE.encodeUtf8 . T.replace "columns = 1" "columns = 2\ncolumn-gap = \"2zw\"" . T.replace "characters = 24" "characters = 11" . TE.decodeUtf8) "style.toml" first'),
            ("corrected again", first')
          ],
      testCase "root ADR 0896 I1, root ADR 0898 I1: a filter that moves in its file, and nothing it makes, moves the places of the warnings" $ do
        fonts <- twoFonts
        let wide = T.replicate 90 "W"
            filtered above =
              Map.insert "wide.emet" (TE.encodeUtf8 (T.unlines ["import golem_host", above, "@filter", "pub wide :: Blocks -> Blocks", "wide bs = bs ++ [Paragraph Nothing [Text \"" <> wide <> "\"], Paragraph Nothing [Text \"a\", Note [Paragraph Nothing [Text \"" <> wide <> "\"]]]]"])) $
                Map.adjust (<> "\n[[filters]]\nfunction = \"wide.emet\"\nfilter = \"wide\"\nfiles = [\"b.gm\"]\n") "manifest.toml" (bookFiles fonts firstModel)
            (here, below) = (filtered "", filtered "-- a line more\n")
        resident [("the first build", here), ("moved", below), ("moved back", here)]
        -- the places are in the diagnostics, so that one kept would be seen
        inBook $ \dir -> do
          given <- forM [here, below] $ \files -> evaluated dir files >>= fmap fst . built dir Nothing FromScratch
          case given of
            [Right (files, _, json), Right (files', _, json')] -> do
              assertBool "the files are the same" (files == files')
              assertBool "a warning names the filter" ("wide.emet" `T.isInfixOf` json)
              assertBool "the warnings have moved" (json /= json')
            _ -> assertFailure "the book is not built",
      testCase "root ADR 0896 I1, I4: a build stopped at the end of any stage leaves the state as it was" $ do
        fonts <- twoFonts
        inBook $ \dir -> do
          before <- inTurn dir Nothing [("the first build", bookFiles fonts firstModel)]
          e <- evaluated dir (bookFiles fonts (editChapter 0 (\c -> c {cParagraphs = "Another paragraph." : cParagraphs c}) firstModel))
          (expected, _) <- built dir Nothing FromScratch e
          watching <- observerOfSession <$> startTimingsSession WithStages (realTimingsClock (pure Nothing))
          let stopAt n = do
                seen <- newIORef (0 :: Int)
                let stop = do
                      k <- atomicModifyIORef' seen (\k -> (k + 1, k))
                      when (k == n) (if even n then throwIO UserInterrupt else throwIO (ErrorCall "stopped"))
                stopped <- try (built dir (Just watching {runTimedSpan = \phase targets act -> runTimedSpan watching phase targets act <* stop}) (Resident before) e)
                (given, _) <- built dir Nothing (Resident before) e
                same ("after stage " <> show n) expected given
                case stopped of
                  Left (_ :: SomeException) -> stopAt (n + 1)
                  Right _ -> pure n
          stages <- stopAt 0
          assertBool ("it was stopped " <> show stages <> " times") (stages > 5),
      testCase "root ADR 0896 I5: two books built in turn are each as if it were alone" $ do
        fonts <- twoFonts
        inBook $ \one -> inBook $ \two -> do
          let other = [(name, m {mLines = 14, mHead = "heading.1.short"}) | (name, m) <- randomEdits 77 12 firstModel]
              steps = zip (take 12 editedInTurn) other
              go _ [] = pure ()
              go (a, b) (((nameA, mA), (nameB, mB)) : rest) = do
                a' <- inTurn one a [("one: " <> nameA, bookFiles fonts mA)]
                b' <- inTurn two b [("two: " <> nameB, bookFiles fonts mB)]
                go (a', b') rest
          go (Nothing, Nothing) steps,
      testCase "root ADR 0896 I6: the state before is gone after the next and a major collection" $ do
        fonts <- twoFonts
        inBook $ \dir -> do
          held <- newIORef Nothing
          let next m = do
                e <- evaluated dir (bookFiles fonts m)
                before <- readIORef held
                (_, after) <- built dir Nothing (Resident before) e
                assertBool "a state is kept" (isJust after)
                writeIORef held $! after
              weakOfHeld = readIORef held >>= maybe (assertFailure "no state") (`mkWeakPtr` Nothing)
          next firstModel
          weak <- weakOfHeld
          performMajorGC
          deRefWeak weak >>= assertBool "the state that is held stays" . isJust
          next firstModel {mLines = 13}
          performMajorGC
          deRefWeak weak >>= assertBool "the state before is gone" . isNothing
          readIORef held >>= assertBool "the next is held" . isJust,
      testCase "root ADR 0896 I7: without a state the next build is the same, and keeps one again" $ do
        fonts <- twoFonts
        inBook $ \dir -> do
          _ <- inTurn dir Nothing [("the first build", bookFiles fonts firstModel)]
          after <- inTurn dir Nothing [("without the state", bookFiles fonts firstModel {mLines = 13})]
          void $ inTurn dir after [("with that of the build without", bookFiles fonts firstModel {mLines = 13, mFigure = 9})],
      testCase "root ADR 0896 I8: a build for a caller writes nothing beside the project" $ do
        fonts <- twoFonts
        inBook $ \dir -> do
          e <- evaluated dir (bookFiles fonts firstModel)
          before <- listDirectory dir
          _ <- built dir Nothing (Resident Nothing) e
          listDirectory dir >>= (@?= Set.fromList before) . Set.fromList,
      testCase "root ADR 0896 I1, I9: references to pages 9 and 10 take as many rounds from a state as from scratch" $ do
        fonts <- twoFonts
        inBook $ \dir -> do
          let model n = firstModel {mChapters = [(chapterNamed "a" "c" False) {cParagraphs = [T.replicate 9 "see [ref-page c] and " <> "so on."]}, (chapterNamed "b" "c" False) {cParagraphs = replicate n "One line."}, chapterNamed "c" "a" False]}
              counting run = fmap (length . filter ((== PhaseLayoutRound) . tsPhase)) <$> measured (run . Just)
              step (before, pages) n = do
                e <- evaluated dir (bookFiles fonts (model n))
                ((expected, _), rounds) <- counting (\t -> built dir t FromScratch e)
                ((given, after), rounds') <- counting (\t -> built dir t (Resident before) e)
                same (show n <> " lines") expected given
                assertEqual (show n <> " lines: the rounds") rounds rounds'
                assertBool "the references take more than one round" (rounds > 1)
                let pagesOfC = [p | Right (files, _, _) <- [given], p <- [9, 10 :: Int], BC.pack ("{\"page\":" <> show p <> ",\"file\":\"c.gm\",\"line\":1,") `BS.isInfixOf` (files !! 2)]
                pure (after, pages <> pagesOfC)
          (_, pages) <- foldM step (Nothing, []) (concat (replicate 2 (linesToTen <> reverse linesToTen)))
          nub pages @?= [9, 10],
      testCase "root ADR 0896 I1: what did not change is taken from the state, not made again" $ do
        fonts <- twoFonts
        inBook $ \dir -> do
          before <- inTurn dir Nothing [("the first build", bookFiles fonts firstModel)]
          let madeOf reuse m = do
                e <- evaluated dir (bookFiles fonts m)
                (_, stages) <- measured (\t -> built dir (Just t) reuse e)
                pure (sum [icMade c | stage <- stages, c <- tsIr stage, icKind c == "composition"])
          scratch <- madeOf FromScratch firstModel
          nothing <- madeOf (Resident before) firstModel
          one <- madeOf (Resident before) (editChapter 2 (\c -> c {cTitle = "Another"}) firstModel)
          -- the first round assumes the usual numbers, so the paragraph with the references and the line of the index of each chapter are made in both rounds
          nothing @?= 2 * 2 * length (mChapters firstModel)
          -- a longer title moves the places in the source of what follows in its file, the seven units of the chapter
          assertBool (show (scratch, nothing, one)) (one > nothing && one - nothing <= 7 && one < scratch)
    ]
  where
    editChapter n f m = m {mChapters = [if i == n then f c else c | (i, c) <- zip [0 :: Int ..] (mChapters m)]}
    -- chapters b whose lines put chapter c on page 9 and on page 10
    linesToTen = [72, 75 .. 87]

-- | A book of the files given alone, in the order of their names.
alone :: [BS.ByteString] -> [(FilePath, T.Text)] -> Sources
alone fonts sources =
  Map.union (Map.fromList [(p, TE.encodeUtf8 text) | (p, text) <- sources]) . Map.adjust chapters "manifest.toml" . Map.filterWithKey (\p _ -> not (".gm" `T.isSuffixOf` T.pack p)) $
    bookFiles fonts firstModel
  where
    chapters manifest = TE.encodeUtf8 ("chapters = [" <> T.intercalate ", " ["\"" <> T.pack p <> "\"" | (p, _) <- sources] <> "]\n" <> T.drop 1 (T.dropWhile (/= '\n') (TE.decodeUtf8 manifest)))

-- | The variable that gives a run of the program of the suite a folder to build the edited books in, instead of the tests.
residentChildKey :: String
residentChildKey = "GOLEM_RESIDENT_CHILD"

-- | Builds the edited books in turn, and prints the capabilities and the hashes of what each build gave.
residentChild :: FilePath -> IO ()
residentChild dir = do
  fonts <- twoFonts
  getNumCapabilities >>= print
  foldM_ (step fonts) Nothing editedInTurn
  where
    step fonts before (_, m) = do
      e <- evaluated dir (bookFiles fonts m)
      (given, after) <- built dir Nothing (Resident before) e
      print (sha256 (TE.encodeUtf8 (T.pack (show given))))
      pure after

residentParallelTests :: TestTree
residentParallelTests =
  testCase "root ADR 0896 I3: the edited books set from the states before are the same on 1, 2 and 4 capabilities" $ do
    outs <- forM [1, 2, 4 :: Int] $ \n -> inBook $ \dir -> do
      self <- getExecutablePath
      env <- getEnvironment
      out <- lines <$> readCreateProcess (proc self ["+RTS", "-N" <> show n, "-RTS"]) {env = Just ((residentChildKey, dir) : env)} ""
      take 1 out @?= [show n]
      pure (drop 1 out)
    nub outs @?= take 1 outs
    map length outs @?= map (const (length editedInTurn)) outs
