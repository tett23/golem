{- | golem build --source-map (root ADR 0663): layout-map.json next to the
PDF for print, with the inputs, the pages with their boxes, writing mode
and columns, and the runs. Each test builds a project in a temporary
directory with golem as a process.
-}
module LayoutMapSpec (layoutMapTests) where

import Control.Monad
  ( forM_,
    join,
    when,
  )
import Data.Aeson qualified as J
import Data.Aeson.Key qualified as Key
import Data.Aeson.KeyMap qualified as KeyMap
import Data.ByteString qualified as BS
import Data.ByteString.Char8 qualified as B8
import Data.ByteString.Lazy qualified as BL
import Data.Containers.ListUtils (nubOrd)
import Data.Foldable (toList)
import Data.List (isInfixOf, isPrefixOf, sort)
import Data.Maybe (fromMaybe, isJust, isNothing, listToMaybe)
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Golem.TestSupport.Manifest (TestManifest (..), manifestToml, testManifest)
import System.Directory (createDirectoryIfMissing, doesDirectoryExist, doesFileExist, listDirectory)
import System.Environment (getEnvironment)
import System.Exit (ExitCode (..))
import System.FilePath (takeDirectory, takeExtension, takeFileName, (</>))
import System.IO (hClose, hIsEOF)
import System.IO.Temp (withSystemTempDirectory)
import System.Process (CreateProcess (..), StdStream (..), proc, readCreateProcessWithExitCode, waitForProcess, withCreateProcess)
import Test.Tasty
import Test.Tasty.HUnit

layoutMapTests :: TestTree
layoutMapTests =
  testGroup
    "golem build --source-map (root ADR 0663)"
    [ testCase "root_adr0663_a1_help: the option is in the help, and a missing value and an unknown option are refused" $ do
        (code, out, _) <- golem "." Nothing ["build", "--help"]
        code @?= ExitSuccess
        forM_ ["--source-map", "PDF の隣に layout-map.json を出力する", "-h,--help"] $ \l -> assertBool l (l `isInfixOf` out)
        forM_ [["build", "--source-map", "--unknown"], ["build", "--source-map", "--target"]] $ \args -> do
          (c, _, err) <- golem "." Nothing args
          assertBool (show args <> err) (c /= ExitSuccess && err /= "")
        withProject "horizontal" 1 $ \root -> do
          (c, _, err) <- golem root Nothing ["build", "--target", "pdf", "--source-map"]
          assertEqual err ExitSuccess c
          doesFileExist (root </> "build/pdf/layout-map.json") >>= assertBool "layout-map.json"
          (_, _, _) <- golem root Nothing ["build", "--target", "pdf"]
          doesFileExist (root </> "build/pdf/layout-map.json") >>= assertBool "no layout-map.json without the option" . not,
      testCase "root_adr0663_i1_bytes: the map is the same bytes in another directory and on one capability, and the PDF and pages.json do not change" $
        withProject "horizontal" 2 $ \a -> withProject "horizontal" 2 $ \b -> do
          _ <- golem a Nothing ["build", "--target", "pdf", "--source-map"]
          _ <- golem b (Just "-N1") ["build", "--target", "pdf", "--source-map"]
          mapA <- BS.readFile (a </> "build/pdf/layout-map.json")
          mapB <- BS.readFile (b </> "build/pdf/layout-map.json")
          mapA @?= mapB
          BS.takeEnd 1 mapA @?= "}"
          assertBool "no space" (not (BS.elem 0x20 mapA || BS.elem 0x0a mapA))
          withPdf <- outputs a
          _ <- golem a Nothing ["build", "--target", "pdf"]
          withoutPdf <- outputs a
          withPdf @?= withoutPdf
          let m = decode mapA
          fmap keysOf m @?= Just ["inputs", "mode", "pages", "pdfSha256", "runs", "version"]
          (m >>= at ["version"]) @?= Just (J.Number 1)
          (m >>= at ["mode"]) @?= Just (J.String "final")
          let names = [n | Just (J.Array is) <- [m >>= at ["inputs"]], J.Object i <- toList is, Just (J.String n) <- [KeyMap.lookup "name" i]]
          names @?= sort names
          forM_ ["manuscript:a.gm", "settings:manifest.toml", "settings:style.toml", "font:fonts/latin.otf", "typesetter:golem"] $ \n -> assertBool (T.unpack n) (n `elem` names),
      testCase "root ADR 0873: the grammars of [code.grammars] are inputs by their paths, each file once" $
        withProject "horizontal" 1 $ \root -> do
          createDirectoryIfMissing True (root </> "g")
          BS.writeFile (root </> "g/nim.hpeg") "%module Nim\n%import Kinds.hpeg\nToks <- Kw<.*>\n"
          BS.appendFile (root </> "style.toml") "\n[code.grammars]\nnim = \"g/nim.hpeg\"\nnims = \"g/nim.hpeg\"\n"
          (c, _, err) <- golem root Nothing ["build", "--target", "pdf", "--source-map"]
          assertEqual err ExitSuccess c
          m <- decode <$> BS.readFile (root </> "build/pdf/layout-map.json")
          [n | Just (J.Array is) <- [m >>= at ["inputs"]], J.Object i <- toList is, Just (J.String n) <- [KeyMap.lookup "name" i], "grammar:" `T.isPrefixOf` n] @?= ["grammar:g/nim.hpeg"],
      testCase "root_adr0663_i3_column_geometry: each page has its columns in reading order, inside its trim, as long as the other two arrays" $
        forM_ [("horizontal", 1), ("horizontal", 2), ("horizontal", 3), ("vertical", 2), ("vertical", 3)] $ \(mode, columns) ->
          withProject mode columns $ \root -> do
            (c, _, err) <- golem root Nothing ["build", "--target", "pdf", "--source-map"]
            assertEqual err ExitSuccess c
            m <- decode <$> BS.readFile (root </> "build/pdf/layout-map.json")
            let pages = [p | Just (J.Array ps) <- [m >>= at ["pages"]], J.Object p <- toList ps]
            assertBool "pages" (length pages >= 2)
            forM_ pages $ \p -> do
              let rects k = [quad (map int (toList r)) | Just (J.Array rs) <- [KeyMap.lookup k p], J.Array r <- toList rs]
                  len k = maybe (-1) (\case J.Array v -> length v; _ -> -1) (KeyMap.lookup k p)
                  box k = case KeyMap.lookup k p of Just (J.Array r) -> quad (map int (toList r)); _ -> (0, 0, -1, -1)
                  cols = rects "columnRects"
                  (tl, tb, tr, tt) = box "trimBox"
                  (ml, mb, mr, mt) = box "mediaBox"
              (mode, columns, length cols, len "firstRunByColumn", len "starts") @?= (mode, columns, columns, columns, columns)
              KeyMap.lookup "writingMode" p @?= Just (J.String (T.pack mode))
              assertBool "trim inside media" (ml <= tl && mb <= tb && tr <= mr && tt <= mt)
              forM_ cols $ \(l, b, r, t) -> assertBool (show cols) (tl <= l && tb <= b && r <= tr && t <= tt && l < r && b < t)
              let ordered = zip cols (drop 1 cols)
              assertBool (show cols) $
                if mode == "vertical"
                  then and [b1 >= t2 | ((_, b1, _, _), (_, _, _, t2)) <- ordered]
                  else and [r1 <= l2 | ((_, _, r1, _), (l2, _, _, _)) <- ordered],
      testCase "root_adr0663_i2_span: the places of combining characters, an emoji, a ruby, a ligature and a line set on two lines are those of the source" $ do
        let filler = T.replicate 3 "いろはにほへとちりぬるを"
            source = "か\x3099な👍\nつぎ[ruby くみはん: 組版]の office。" <> filler <> "\n\n```\nco de\n  x\ty\n```\n"
            bytes = TE.encodeUtf8 source
            offset t = BS.length (fst (BS.breakSubstring (TE.encodeUtf8 t) bytes))
        withManuscript "horizontal" 1 latinLigatures source $ \root -> do
          (c, _, err) <- golem root Nothing ["build", "--target", "pdf", "--source-map"]
          assertEqual err ExitSuccess c
          (runs, _) <- readMap root
          let texts r = [slice bytes s e | (_, s, e) <- rSources r]
              body = [r | r <- runs, rRole r == "body"]
          -- every place is the byte, the line and the UTF-16 column of the same character
          forM_ runs $ \r -> forM_ (rSources r) $ \(file, s, e) -> do
            file @?= "a.gm"
            assertBool (show r) (pByte s < pByte e && pByte e <= BS.length bytes)
            (s, e) @?= (positionOf bytes (pByte s), positionOf bytes (pByte e))
          assertBool "a kana and its combining mark are one cluster" ([[(0, 6)]] `isInfixOf` map spans runs)
          assertBool "the emoji" ([[(9, 13)]] `isInfixOf` map spans runs)
          case dropWhile ((/= [(9, 13)]) . spans) body of
            _ : next : _ -> take 1 [(pLine s, pColumn s) | (_, s, _) <- rSources next] @?= [(1, 0)]
            _ -> assertFailure "no run after the emoji"
          assertBool "a reading of the ruby" (any ((== "ruby") . rRole) runs)
          forM_ ["組", "版"] $ \ch -> assertBool (T.unpack ch) ([TE.encodeUtf8 ch] `elem` map texts body)
          assertBool "a ligature of two characters" (["fi"] `elem` map texts body)
          assertBool "a character of a line of code after a tab" ([[(offset "\ty" + 1, offset "\ty" + 2)]] `isInfixOf` map spans body)
          let split = [r | r <- body, (_, s, _) <- take 1 (rSources r), pByte s >= offset filler, pByte s < offset "```"]
          T.concat (map (TE.decodeUtf8 . BS.concat . texts) split) @?= filler
          assertBool "in the order of the source" (and (zipWith (<) (map firstByte split) (drop 1 (map firstByte split))))
          assertBool "on two lines or more" (length (nubOrd (map rLine split)) >= 2),
      testCase "root_adr0663_i2_span_crlf: with CRLF the places are the original bytes, and the lines and UTF-16 columns are those of LF" $ do
        -- root ADR 0685: CRLF is one newline, and the bytes of the source are not rewritten
        let lf = "前の段落の👍本文。\n二行目。\n\n@page-break\n\nか\x3099次の頁。\n\n```\nco de\n```\n\n@page-break\n\n" <> T.replicate 40 "語" <> "\n"
            crlf = T.replace "\n" "\r\n" lf
            build source = withManuscript "horizontal" 1 Nothing source $ \root -> do
              (c, _, err) <- golem root Nothing ["build", "--target", "pdf", "--source-map"]
              assertEqual err ExitSuccess c
              readMap root
            lineColumn (Position _ l k) = (l, k)
            places runs = [(lineColumn s, lineColumn e) | r <- runs, (_, s, e) <- rSources r]
            texts bytes runs = [slice bytes s e | r <- runs, (_, s, e) <- rSources r]
            startsOf pages = [fmap (lineColumn . snd) (pgPageStart pg) | pg <- pages]
        (runsLf, pagesLf) <- build lf
        (runsCrlf, pagesCrlf) <- build crlf
        let bytes = TE.encodeUtf8 crlf
        assertBool "three pages" (length pagesCrlf == 3)
        places runsCrlf @?= places runsLf
        texts bytes runsCrlf @?= texts (TE.encodeUtf8 lf) runsLf
        startsOf pagesCrlf @?= startsOf pagesLf
        forM_ runsCrlf $ \r -> forM_ (rSources r) $ \(_, s, e) -> do
          (s, e) @?= (positionOf bytes (pByte s), positionOf bytes (pByte e))
          assertBool (show r) (BS.notElem 13 (slice bytes s e))
        forM_ pagesCrlf $ \pg -> forM_ (pgPageStart pg) $ \(_, p) -> do
          p @?= positionOf bytes (pByte p)
          assertBool (show p) (BS.take 1 (BS.drop (pByte p) bytes) `notElem` ["", "\r", "\n"]),
      testCase "root_adr0663_a1_columns: after a chapter that starts on the page, the clusters of a column break made by a command and by the length lie in the rectangles of their columns" $
        forM_ ["horizontal", "vertical"] $ \mode -> do
          let long = T.replicate 50 "あいうえおかきくけこ"
              before = "段の一。\n\n# 章\n\n章の本文。\n\n@column-break\n\n"
              source = before <> long <> "\n"
              bytes = TE.encodeUtf8 source
              afterBreak = BS.length (TE.encodeUtf8 before)
          withManuscript mode 2 Nothing source $ \root -> do
            (c, _, err) <- golem root Nothing ["build", "--target", "pdf", "--source-map"]
            assertEqual err ExitSuccess c
            (runs, pages) <- readMap root
            let body = [r | r <- runs, rRole r == "body"]
            forM_ body $ \r -> case (rColumn r, drop (rPage r - 1) pages) of
              (Just col, pg : _)
                | (l, b, rt, t) : _ <- drop (col - 1) (pgColumns pg) ->
                    let (x0, y0, x1, y1) = rRect r in assertBool (mode <> show (r, pgColumns pg)) (l <= x0 && b <= y0 && x1 <= rt && y1 <= t)
              _ -> assertFailure (mode <> show r)
            -- the column the command begins starts at the paragraph after it
            case pages of
              pg : _ -> do
                take 2 (pgFirstRuns pg) @?= [Just 0, listToMaybe [rId r | r <- body, firstByte r == afterBreak]]
                (fmap pByte . snd <$> take 2 (pgStarts pg)) @?= [Just 0, Just afterBreak]
              [] -> assertFailure "no page"
            -- a column the length begins starts at the character after the last one of the column before
            let changes = [(a, b) | (a, b) <- zip body (drop 1 body), firstByte a >= afterBreak, (rPage a, rColumn a) /= (rPage b, rColumn b)]
            assertBool "the length breaks the columns" (length changes >= 3)
            forM_ changes $ \(a, b) -> do
              lastByte a @?= firstByte b
              Just (rId b) @=? join (listToMaybe (drop (maybe 0 (subtract 1) (rColumn b)) (pgFirstRuns (pages !! (rPage b - 1)))))
            assertBool "the long paragraph is all drawn" (BS.length bytes - 1 == maximum (map lastByte body)),
      testCase "root_adr0663_i4_a2_first_character: the start of each column and page is the place before the first character of the source drawn there" $ do
        -- one line of the source set on three pages: the same word on the whole line
        withManuscript "horizontal" 1 Nothing (T.replicate 400 "語" <> "\n") $ \root -> do
          (c, _, err) <- golem root Nothing ["build", "--target", "pdf", "--source-map"]
          assertEqual err ExitSuccess c
          (_, pages) <- readMap root
          map pgPageStart pages @?= map (\k -> Just ("a.gm", Position (3 * k) 0 k)) [0, 160, 320]
        -- a page break before a combining character, an emoji, a ruby, a blank page and a warichu whose first character is not known
        let source = "前。\n\n@page-break\n\nか\x3099後。\n\n@page-break\n\n👍後。\n\n@page-break\n\n[ruby くみはん: 組版]後。\n\n@page-break\n\n@page-break\n\n[warichu: わり/ちゅう]後。\n"
        withManuscript "horizontal" 1 Nothing source $ \root -> do
          (c, _, err) <- golem root Nothing ["build", "--target", "pdf", "--source-map"]
          assertEqual err ExitSuccess c
          (_, pages) <- readMap root
          map pgPageStart pages @?= [Just ("a.gm", Position b l k) | (b, l, k) <- [(0, 0, 0), (21, 4, 0), (48, 8, 0), (93, 12, 12)]] <> [Nothing, Nothing]
          map (map isJust . pgFirstRuns) pages @?= [[True], [True], [True], [True], [False], [True]]
          map (map snd . pgStarts) pages @?= map (map (fmap snd) . (: []) . pgPageStart) pages
        -- three columns, the first of the page empty
        withManuscript "horizontal" 3 Nothing "前。\n\n@page-break\n\n@column-break\n\n次の段。\n" $ \root -> do
          (c, _, err) <- golem root Nothing ["build", "--target", "pdf", "--source-map"]
          assertEqual err ExitSuccess c
          (_, pages) <- readMap root
          case drop 1 pages of
            pg : _ -> do
              map isJust (pgFirstRuns pg) @?= [False, True, False]
              map snd (pgStarts pg) @?= [Nothing, Just (Position 36 6 0), Nothing]
              pgPageStart pg @?= Just ("a.gm", Position 36 6 0)
            [] -> assertFailure "no second page",
      testCase "root_adr0708_i1_i2_outside_columns: folios, sidenotes and frames have column null and follow column runs" $ do
        let extra =
              "[masters.body]\nfolio = { position = \"bottom-outside\", format = \"{n}\" }\n\n"
                <> "[sidenotes]\nside = \"outside\"\nwidth = \"20mm\"\ngap = \"3mm\"\n\n"
                <> "[frames.box]\nx = \"20mm\"\ny = \"100mm\"\nwidth = \"60mm\"\nheight = \"30mm\"\n"
            src = "本文の文字[sidenote: 傍注の文字列]。\n\n@frame box\n  枠の中の文字列。\n"
        withStyledManuscript extra src $ \root -> do
          (c, _, err) <- golem root Nothing ["build", "--target", "pdf", "--source-map"]
          assertEqual err ExitSuccess c
          (runs, _) <- readMap root
          let page1 = [r | r <- runs, rPage r == 1]
              inCols = [r | r <- page1, isJust (rColumn r)]
              outside = [r | r <- page1, isNothing (rColumn r)]
              rolesOf = map rRole outside
          assertBool "has column runs" (not (null inCols))
          assertBool "has generated (folio) outside columns" ("generated" `elem` rolesOf)
          assertBool "has body (sidenote/frame) outside columns" ("body" `elem` rolesOf)
          -- I2: every null-column run on the page appears after all non-null-column runs
          let seenNull = dropWhile (isJust . rColumn) page1
          assertBool "null-column runs come last" (all (isNothing . rColumn) seenNull),
      testCase "root_adr0708_i3_copies: repeated table headers and toc lines are copy and never starts" $ do
        let tblRows = T.concat ["| 行" <> T.pack (show i) <> " | 値 |\n" | i <- [1 .. 40 :: Int]]
            src = "@toc\n\n@page-break\n\n# 第一章\n\n| 見出し | 列 |\n| --- | --- |\n" <> tblRows
        withStyledManuscript "" src $ \root -> do
          (c, _, err) <- golem root Nothing ["build", "--target", "pdf", "--source-map"]
          assertEqual err ExitSuccess c
          (runs, pages) <- readMap root
          let copies = [r | r <- runs, rRole r == "copy"]
              copyIds = map rId copies
              headerCopyStarts = [(pByte s, pLine s, pColumn s) | r <- copies, rPage r >= 3, (_, s, _) <- rSources r]
              firstIds = [fid | pg <- pages, Just fid <- pgFirstRuns pg]
              laterStarts = [(pByte p, pLine p, pColumn p) | pg <- drop 2 pages, (_, Just p) <- pgStarts pg] <> [(pByte p, pLine p, pColumn p) | pg <- drop 2 pages, Just (_, p) <- [pgPageStart pg]]
          assertBool "has copy runs (toc and repeated table header)" (length copies >= 2)
          assertBool "has repeated table header copy on page >= 3" (not (null headerCopyStarts))
          assertBool "no copy id in firstRunByColumn" (all (`notElem` firstIds) copyIds)
          case pages of
            pg1 : _ -> do
              pgPageStart pg1 @?= Nothing
              assertBool "page 1 (toc only) has no column starts" (all (isNothing . snd) (pgStarts pg1))
            [] -> assertFailure "no pages"
          assertBool "no repeated header copy source position in later starts or pageStart" (all (`notElem` laterStarts) headerCopyStarts),
      testCase "root_adr0773_i1_i2_approved_build_writes_the_map_next_to_the_print_pdf: the staging directory has the map next to the PDF for print only, and build-complete lists it" $
        withProject "horizontal" 1 $ \root -> withSystemTempDirectory "golem-layout-map-stage" $ \tmp -> do
          let stage = tmp </> "stage"
          (code, files, err) <- approvedBuild Approve root stage ["--target", "pdf", "--target", "html", "--source-map"]
          assertEqual err ExitSuccess code
          written <- filesUnder stage
          [f | f <- written, takeFileName f == "layout-map.json"] @?= ["build/pdf/layout-map.json"]
          assertBool "the HTML is written" (any ("build/html/" `isPrefixOf`) written)
          sort files @?= written
          let screen = tmp </> "screen"
          (screenCode, screenFiles, screenErr) <- approvedBuild Approve root screen ["--target", "pdf-screen", "--source-map"]
          assertEqual screenErr ExitSuccess screenCode
          screenWritten <- filesUnder screen
          assertBool "the PDF for the screen is written" (any ((== ".pdf") . takeExtension) screenWritten)
          [f | f <- screenWritten, takeFileName f == "layout-map.json"] @?= []
          sort screenFiles @?= screenWritten,
      testCase "root_adr0773_i3_approved_map_equals_the_unchecked_map: the map, the PDF and pages.json of an approved build are the bytes of the unchecked build" $
        withProject "horizontal" 1 $ \root -> withSystemTempDirectory "golem-layout-map-stage" $ \tmp -> do
          let stage = tmp </> "stage"
          (code, _, err) <- approvedBuild Approve root stage ["--target", "pdf", "--source-map"]
          assertEqual err ExitSuccess code
          (c, _, uncheckedErr) <- golem root Nothing ["build", "--target", "pdf", "--source-map"]
          assertEqual uncheckedErr ExitSuccess c
          approved <- pdfDirectory (stage </> "build/pdf")
          unchecked <- pdfDirectory (root </> "build/pdf")
          map fst approved @?= map fst unchecked
          assertBool "the map is compared" ("layout-map.json" `elem` map fst approved)
          approved @?= unchecked,
      testCase "root_adr0773_i4_source_map_does_not_change_the_pdf_in_approved_builds: the PDF and pages.json do not depend on the option, and no map is written without it" $
        withProject "horizontal" 1 $ \root -> withSystemTempDirectory "golem-layout-map-stage" $ \tmp -> do
          (withCode, _, withErr) <- approvedBuild Approve root (tmp </> "with") ["--target", "pdf", "--source-map"]
          assertEqual withErr ExitSuccess withCode
          (withoutCode, _, withoutErr) <- approvedBuild Approve root (tmp </> "without") ["--target", "pdf"]
          assertEqual withoutErr ExitSuccess withoutCode
          withMap <- pdfDirectory (tmp </> "with/build/pdf")
          withoutMap <- pdfDirectory (tmp </> "without/build/pdf")
          map fst withMap @?= sort (map fst withoutMap <> ["layout-map.json", "page-values.json"])
          filter ((`notElem` ["layout-map.json", "page-values.json"]) . fst) withMap @?= withoutMap,
      testCase "root_adr0773_i5_rejected_plan_leaves_no_map: a rejected plan and a reply for another plan leave no map in the staging directory" $
        forM_ [Reject, OtherPlan] $ \reply ->
          withProject "horizontal" 1 $ \root -> withSystemTempDirectory "golem-layout-map-stage" $ \tmp -> do
            let stage = tmp </> "stage"
            (code, _, err) <- approvedBuild reply root stage ["--target", "pdf", "--source-map"]
            assertBool err (code /= ExitSuccess)
            filesUnder stage >>= (@?= [])
            doesFileExist (root </> "build/pdf/layout-map.json") >>= assertBool "no map in the project" . not
    ]
  where
    int v = case J.fromJSON v of
      J.Success n -> n :: Int
      J.Error _ -> 0
    quad = \case
      [a, b, c, d] -> (a, b, c, d)
      _ -> (0, 0, -1, -1)
    keysOf = \case
      J.Object o -> sort (map Key.toText (KeyMap.keys o))
      _ -> []

-- | The value at a path of keys.
at :: [Text] -> J.Value -> Maybe J.Value
at [] v = Just v
at (k : ks) (J.Object o) = KeyMap.lookup (Key.fromText k) o >>= at ks
at _ _ = Nothing

decode :: BS.ByteString -> Maybe J.Value
decode = J.decodeStrict

-- | The PDF and pages.json of the build, by name.
outputs :: FilePath -> IO [(FilePath, BS.ByteString)]
outputs root = do
  names <- listDirectory (root </> "build/pdf")
  traverse (\n -> (n,) <$> BS.readFile (root </> "build/pdf" </> n)) (sort [n | n <- names, takeExtension n == ".pdf" || n == "pages.json"])

-- | Every file of a directory with its bytes, by name.
pdfDirectory :: FilePath -> IO [(FilePath, BS.ByteString)]
pdfDirectory dir = do
  names <- sort <$> listDirectory dir
  traverse (\n -> (n,) <$> BS.readFile (dir </> n)) names

-- | The files under a directory, relative to it with slashes, sorted.
filesUnder :: FilePath -> IO [FilePath]
filesUnder root = sort <$> go ""
  where
    go rel = do
      names <- listDirectory (root </> rel)
      concat
        <$> traverse
          ( \n -> do
              let p = if null rel then n else rel <> "/" <> n
              isDir <- doesDirectoryExist (root </> p)
              if isDir then go p else pure [p]
          )
          names

-- | The reply of the caller to the font plan of an approved build.
data Reply = Approve | Reject | OtherPlan
  deriving stock (Eq, Show)

{- | golem build --font-approval --staging-dir in a project (root ADR
0591): it answers the font plan with the reply, and returns the exit code,
the files of build-complete and the standard error.
-}
approvedBuild :: Reply -> FilePath -> FilePath -> [String] -> IO (ExitCode, [FilePath], String)
approvedBuild reply project stage args = do
  createDirectoryIfMissing True stage
  let command = (proc "golem" (["build", "--font-approval", "--staging-dir", stage, "--format", "json"] <> args)) {cwd = Just project, std_in = CreatePipe, std_out = CreatePipe, std_err = CreatePipe}
  withCreateProcess command $ \inputHandle outputHandle errorsHandle process -> case (inputHandle, outputHandle, errorsHandle) of
    (Just stdin, Just stdout, Just stderr) -> do
      empty <- hIsEOF stdout
      when empty $ BS.hGetContents stderr >>= assertFailure . show
      raw <- B8.hGetLine stdout
      plan <- maybe (assertFailure (show raw)) pure (decode raw >>= at ["planId"])
      let planId = if reply == OtherPlan then J.String "different" else plan
      BL.hPutStr stdin (J.encode (J.object ["type" J..= ("font-approval" :: Text), "version" J..= (1 :: Int), "planId" J..= planId, "approved" J..= (reply /= Reject)]) <> "\n")
      hClose stdin
      out <- BS.hGetContents stdout
      errors <- BS.hGetContents stderr
      code <- waitForProcess process
      let files = [T.unpack f | Just (J.Array fs) <- [decode out >>= at ["files"]], J.String f <- toList fs]
      pure (code, files, show errors)
    _ -> assertFailure "approval transport pipes were not created"

-- | golem in a directory, with GHCRTS when given.
golem :: FilePath -> Maybe String -> [String] -> IO (ExitCode, String, String)
golem dir rts args = do
  env <- getEnvironment
  let env' = maybe env (\r -> ("GHCRTS", r) : filter ((/= "GHCRTS") . fst) env) rts
  readCreateProcessWithExitCode (proc "golem" args) {cwd = Just dir, env = Just env'} ""

{- | A project of two pages of text in a writing mode and a number of
columns, with the Latin and Japanese test fonts.
-}
withProject :: String -> Int -> (FilePath -> IO a) -> IO a
withProject mode columns = withManuscript mode columns Nothing (T.replicate 200 "本文の文字 Golem。" <> "\n")

-- | The Latin font of the tests that sets fi as a ligature.
latinLigatures :: Maybe FilePath
latinLigatures = Just "../golem-font/test/fonts/Andika-Regular.ttf"

{- | A project of a manuscript a.gm in a writing mode and a number of
columns, with the Japanese test font and a Latin one.
-}
withManuscript :: String -> Int -> Maybe FilePath -> Text -> (FilePath -> IO a) -> IO a
withManuscript mode columns latinFont manuscript act = withSystemTempDirectory "golem-layout-map" $ \root -> do
  latin <- BS.readFile (fromMaybe "../golem-font/test/fonts/SourceSansPro-Regular.otf" latinFont)
  ja <- BS.readFile "../golem-font/test/fonts/SourceHanSans-Regular_subset.otf"
  let write p c = createDirectoryIfMissing True (takeDirectory (root </> p)) >> BS.writeFile (root </> p) c
      style =
        "[page]\nsize = \"A4\"\nbinding = \"left\"\nwriting-mode = \""
          <> mode
          <> "\"\n\n[page.grid]\nfont-size = \"9pt\"\ncharacters = 16\nlines = 10\nline-pitch = \"14pt\"\ncolumns = "
          <> show columns
          <> "\ncolumn-gap = \"2zw\"\nposition = { top = \"18mm\", gutter = \"20mm\" }\n\n[fonts.body]\nlatin = \"fonts/latin.otf\"\nja = \"fonts/ja.otf\"\n"
  write "fonts/latin.otf" latin
  write "fonts/ja.otf" ja
  write "manifest.toml" (TE.encodeUtf8 (manifestToml testManifest {tmTargets = ["pdf"], tmChapters = ["a.gm"]}))
  write "style.toml" (TE.encodeUtf8 (T.pack style))
  write "a.gm" (TE.encodeUtf8 manuscript)
  act root

withStyledManuscript :: String -> Text -> (FilePath -> IO a) -> IO a
withStyledManuscript extra manuscript act = withSystemTempDirectory "golem-layout-map-0708" $ \root -> do
  latin <- BS.readFile "../golem-font/test/fonts/SourceSansPro-Regular.otf"
  ja <- BS.readFile "../golem-font/test/fonts/SourceHanSans-Regular_subset.otf"
  let write p c = createDirectoryIfMissing True (takeDirectory (root </> p)) >> BS.writeFile (root </> p) c
      style =
        "[page]\nsize = \"A4\"\nbinding = \"left\"\nwriting-mode = \"horizontal\"\n\n[page.grid]\nfont-size = \"9pt\"\ncharacters = 16\nlines = 10\nline-pitch = \"14pt\"\ncolumns = 1\ncolumn-gap = \"2zw\"\nposition = { top = \"18mm\", gutter = \"20mm\" }\n\n[fonts.body]\nlatin = \"fonts/latin.otf\"\nja = \"fonts/ja.otf\"\n\n"
          <> extra
  write "fonts/latin.otf" latin
  write "fonts/ja.otf" ja
  write "manifest.toml" (TE.encodeUtf8 (manifestToml testManifest {tmTargets = ["pdf"], tmChapters = ["a.gm"]}))
  write "style.toml" (TE.encodeUtf8 (T.pack style))
  write "a.gm" (TE.encodeUtf8 manuscript)
  act root

-- | A place in the source: its byte, line and UTF-16 column.
data Position = Position {pByte :: Int, pLine :: Int, pColumn :: Int}
  deriving stock (Eq, Show)

-- | A run of layout-map.json.
data Run = Run
  { rId :: Int,
    rPage :: Int,
    rColumn :: Maybe Int,
    rLine :: Maybe Int,
    rRole :: Text,
    rRect :: (Int, Int, Int, Int),
    rSources :: [(Text, Position, Position)]
  }
  deriving stock (Show)

-- | A page of layout-map.json.
data Page = Page
  { pgColumns :: [(Int, Int, Int, Int)],
    pgFirstRuns :: [Maybe Int],
    pgStarts :: [(Maybe Text, Maybe Position)],
    pgPageStart :: Maybe (Text, Position)
  }
  deriving stock (Show)

-- | The runs and the pages of the map of a build.
readMap :: FilePath -> IO ([Run], [Page])
readMap root = do
  m <- decode <$> BS.readFile (root </> "build/pdf/layout-map.json")
  let objects k = [o | Just (J.Array xs) <- [m >>= at [k]], J.Object o <- toList xs]
  pure (map runOf (objects "runs"), map pageOf (objects "pages"))
  where
    field k = KeyMap.lookup (Key.fromText k)
    int v = case J.fromJSON v of
      J.Success n -> n :: Int
      J.Error _ -> -1
    nullable = \case
      Just J.Null -> Nothing
      Just v -> Just (int v)
      Nothing -> Nothing
    quad v = case v of
      Just (J.Array xs) | [a, b, c, d] <- map int (toList xs) -> (a, b, c, d)
      _ -> (0, 0, -1, -1)
    str o k = case field k o of
      Just (J.String t) -> t
      _ -> ""
    position = \case
      Just (J.Object p) -> Position (maybe (-1) int (field "byte" p)) (maybe (-1) int (field "line" p)) (maybe (-1) int (field "column" p))
      _ -> Position (-1) (-1) (-1)
    start = \case
      J.Object s -> (Just (str s "file"), Just (position (field "position" s)))
      _ -> (Nothing, Nothing)
    runOf o =
      Run
        (maybe (-1) int (field "id" o))
        (maybe (-1) int (field "page" o))
        (nullable (field "column" o))
        (nullable (field "lineId" o))
        (str o "role")
        (quad (field "rect" o))
        [(str s "file", position (field "start" s), position (field "end" s)) | Just (J.Array xs) <- [field "sources" o], J.Object s <- toList xs]
    pageOf o =
      Page
        [quad (Just r) | Just (J.Array rs) <- [field "columnRects" o], r <- toList rs]
        [nullable (Just v) | Just (J.Array vs) <- [field "firstRunByColumn" o], v <- toList vs]
        [start v | Just (J.Array vs) <- [field "starts" o], v <- toList vs]
        ( case start (fromMaybe J.Null (field "pageStart" o)) of
            (Just f, Just p) -> Just (f, p)
            _ -> Nothing
        )

-- | The byte ranges of the places of a run.
spans :: Run -> [(Int, Int)]
spans r = [(pByte s, pByte e) | (_, s, e) <- rSources r]

firstByte :: Run -> Int
firstByte r = maybe (-1) fst (listToMaybe (spans r))

lastByte :: Run -> Int
lastByte r = maybe (-1) snd (listToMaybe (reverse (spans r)))

-- | The bytes of a range.
slice :: BS.ByteString -> Position -> Position -> BS.ByteString
slice bytes s e = BS.take (pByte e - pByte s) (BS.drop (pByte s) bytes)

-- | The place of a byte: its line and its column in UTF-16 code units, both from 0.
positionOf :: BS.ByteString -> Int -> Position
positionOf bytes b =
  let before = BS.take b bytes
      line = BS.count 10 before
      column = sum [if fromEnum ch > 0xFFFF then 2 else 1 | ch <- T.unpack (TE.decodeUtf8 (snd (BS.breakEnd (== 10) before)))]
   in Position b line column
