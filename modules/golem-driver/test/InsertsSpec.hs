{- | The flyleaves and the inserted sheets of [[production.inserts]] (root ADR
0847), as a build writes them. What golem cover takes from them is tested in
golem-cli, and what manifest.toml refuses in golem-project.
-}
module InsertsSpec (insertsTests) where

import Control.Monad (forM_)
import Data.Aeson (Value (..), object, toJSON, (.=))
import Data.Aeson.KeyMap qualified as KeyMap
import Data.ByteString qualified as BS
import Data.ByteString.Char8 qualified as BC
import Data.Foldable (toList)
import Data.List (isInfixOf, isPrefixOf)
import Data.Map.Strict qualified as Map
import Data.Maybe (mapMaybe)
import Data.Scientific (Scientific)
import Data.Set qualified as Set
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Golem.Driver
import Golem.Project.Manifest (pdfOutputName)
import Golem.Syntax
import ProductionSpec hiding (productionTests)
import Support
import System.Directory (listDirectory)
import System.FilePath ((</>))
import System.IO.Temp (withSystemTempDirectory)
import Test.Tasty
import Test.Tasty.HUnit

-- | [production] with a method, if there is one, and the paper of the body.
production :: T.Text -> T.Text
production method = "\n[production]\n" <> method <> "body-paper = { name = \"上質紙\", grammage-gsm = 81.4, thickness-mm = 0.1 }\n"

perfect :: T.Text
perfect = "method = \"perfect\"\n"

-- | An inserted sheet of a paper 0.1 mm thick.
sheet :: T.Text -> T.Text -> T.Text -> T.Text
sheet kind position = sheetOf kind position "{ name = \"色上質\", grammage-gsm = 80, thickness-mm = 0.1 }"

sheetOf :: T.Text -> T.Text -> T.Text -> T.Text -> T.Text
sheetOf kind position paper more = "\n[[production.inserts]]\nkind = \"" <> kind <> "\"\nposition = " <> position <> "\npaper = " <> paper <> "\n" <> more

flyleaf :: T.Text -> T.Text -> T.Text
flyleaf = sheet "flyleaf"

front, back :: T.Text
front = "\"front\""
back = "\"back\""

afterPage :: Int -> T.Text
afterPage n = "{ after-page = " <> T.show n <> " }"

-- | A PDF of so many pages of the size of the book, to be printed on a sheet.
drawn :: Int -> IO BS.ByteString
drawn n = fmap snd . pdfOf "pdf" =<< make (\o -> o {optMarks = JapaneseMarks}) miniManifest (replaceIn "size = \"B6\"" "size = \"B6\"\nbleed = \"3mm\"" b6Style) (pages n)

build' :: [(FilePath, BS.ByteString)] -> T.Text -> Int -> IO Written
build' more table n = makeWith more id (manifestWith table) b6Style (pages n)

production' :: Written -> IO (KeyMap.KeyMap Value)
production' made = fieldsOf =<< fileOf "pdf/production.json" made

insertsOf :: KeyMap.KeyMap Value -> [KeyMap.KeyMap Value]
insertsOf fields = case KeyMap.lookup "inserts" fields of
  Just (Array sheets) -> [s | Object s <- toList sheets]
  _ -> []

textOf :: Written -> IO [T.Text]
textOf made = T.lines . TE.decodeUtf8 <$> fileOf "pdf/production.txt" made

insertsTests :: TestTree
insertsTests =
  testGroup
    "[[production.inserts]] (root ADR 0847)"
    [ testCase "root ADR 0847 I1, I2: inserts add to the block thickness, and the PDF and its pages are as without them" $ do
        plain <- build' [] (production perfect) 4
        (_, pdf) <- pdfOf "pdf" plain
        plainFields <- production' plain
        KeyMap.lookup "inserts" plainFields @?= Just (toJSON ([] :: [Int]))
        let thin = "{ name = \"薄紙\", grammage-gsm = 40, thickness-mm = 0.05 }"
            unknown = "{ name = \"和紙\", grammage-gsm = 60 }"
            cases =
              [ ([flyleaf front ""], Just 0.3),
                ([flyleaf front "leaves = 3\n"], Just 0.5),
                ([flyleaf front "", sheetOf "title" (afterPage 2) thin ""], Just 0.35),
                ([flyleaf front "", sheetOf "title" (afterPage 2) thin "leaves = 2\n", sheet "endpaper" back ""], Just 0.5),
                ([sheetOf "flyleaf" front unknown ""], Nothing),
                ([flyleaf front "", sheetOf "flyleaf" back unknown "", flyleaf back ""], Nothing)
              ] ::
                [([T.Text], Maybe Scientific)]
        forM_ cases $ \(sheets, thickness) -> do
          made <- build' [] (production perfect <> T.concat sheets) 4
          mErrors made @?= []
          pdfOf "pdf" made >>= (@?= pdf) . snd
          fields <- production' made
          forM_ ["pdfSha256", "pageCount", "leaves", "trim", "bodyPaper"] $ \key -> KeyMap.lookup key fields @?= KeyMap.lookup key plainFields
          KeyMap.lookup "blockThicknessMm" fields @?= Just (maybe Null Number thickness)
          length (insertsOf fields) @?= length sheets,
      testCase "root ADR 0847 I2: the thickness of the block is not known when that of the body is not" $ do
        fields <- production' =<< build' [] ("\n[production]\n" <> flyleaf front "") 2
        KeyMap.lookup "blockThicknessMm" fields @?= Just Null,
      testCase "root ADR 0847 I3, I6: a sheet goes in after an even page inside the book, and nowhere when it is bound through the fold" $
        forM_ [("", False), (perfect, False), ("method = \"case\"\n", False), ("method = \"saddle\"\n", True)] $ \(method, saddle) ->
          forM_ [0 .. 17] $ \n -> do
            made <- build' [] (production method <> sheet "title" (afterPage n) "") 16
            let expected
                  | saddle = ["G03349"]
                  | n < 2 = ["G03348"]
                  | odd n = ["G03347"]
                  | n >= 16 = ["G08165"]
                  | otherwise = []
            assertEqual (show (method, n)) expected (mErrors made)
            assertEqual (show (method, n)) (null expected) (Map.member "pdf/production.json" (mFiles made)),
      testCase "root ADR 0847 I4: the sheets are in the order they are bound, and those of a place in the order written" $ do
        let colored place color = flyleaf place ("color = \"" <> color <> "\"\n")
        fields <-
          production'
            =<< build' [] (production perfect <> T.concat [colored back "1", colored (afterPage 6) "2", colored front "3", colored (afterPage 2) "4", colored back "5", colored (afterPage 6) "6", colored front "7"]) 8
        map (KeyMap.lookup "color") (insertsOf fields) @?= map (Just . String) ["3", "7", "4", "2", "6", "1", "5"]
        map (KeyMap.lookup "afterPage") (insertsOf fields) @?= map Just [Null, Null, Number 2, Number 6, Number 6, Null, Null],
      testCase "root ADR 0847 I4: every key of a sheet, in the order of the table" $ do
        art <- drawn 2
        made <- build' [("art/title.pdf", art)] (production perfect <> sheet "title" (afterPage 2) "artwork = \"art/title.pdf\"\n" <> flyleaf front "") 4
        json <- TE.decodeUtf8 <$> fileOf "pdf/production.json" made
        let paper = "\"paper\":{\"name\":\"色上質\",\"thicknessMm\":0.1,\"weight\":{\"grammageGsm\":80}}"
        snd (T.breakOn "\"inserts\":" json)
          @?= ("\"inserts\":[{\"kind\":\"flyleaf\",\"position\":\"front\",\"afterPage\":null,\"leaves\":1," <> paper <> ",\"color\":null,\"pdf\":null,\"pdfSha256\":null},")
            <> ("{\"kind\":\"title\",\"position\":\"after-page\",\"afterPage\":2,\"leaves\":1," <> paper <> ",\"color\":null,\"pdf\":\"insert-1.pdf\",\"pdfSha256\":\"" <> hex art <> "\"}]}\n"),
      testCase "root ADR 0847 I5: the PDFs of the sheets are copied as they are, numbered in the order they are bound" $ do
        one <- drawn 2
        two <- drawn 4
        let files = [("art/one.pdf", one), ("two.pdf", two)]
            table = production perfect <> flyleaf back "artwork = \"art/one.pdf\"\n" <> flyleaf front "" <> sheet "title" (afterPage 2) "leaves = 2\nartwork = \"./two.pdf\"\n"
            targets = "\n[targets.pdf-screen]\n\n[pdf-outputs.press]\nfrom = \"pdf\"\n\n[pdf-outputs.reader]\nfrom = \"pdf-screen\"\n"
            named = [TargetNamedPdf n | Just n <- map pdfOutputName ["press", "reader"]]
        made <- makeWith files (\o -> o {optTargets = Just ([TargetPdf, TargetPdfScreen] <> named)}) (manifestWith (table <> targets)) b6Style (pages 4)
        forced <- makeWith files (\o -> o {optForcePrint = Set.fromList (mapMaybe forcedCode ["G08134"])}) (manifestWith table) b6Style (pages 4)
        mErrors made @?= []
        filter ("insert-" `isInfixOf`) (Map.keys (mFiles made)) @?= [folder </> name | folder <- ["pdf-outputs/press", "pdf"], name <- ["insert-1.pdf", "insert-2.pdf"]]
        forM_ [("pdf", made), ("pdf-outputs/press", made), ("pdf-forced", forced)] $ \(folder, files') -> do
          fileOf (folder </> "insert-1.pdf") files' >>= (@?= two)
          fileOf (folder </> "insert-2.pdf") files' >>= (@?= one)
          fields <- fieldsOf =<< fileOf (folder </> "production.json") files'
          map (KeyMap.lookup "pdf") (insertsOf fields) @?= map Just [Null, "insert-1.pdf", "insert-2.pdf"]
          map (KeyMap.lookup "pdfSha256") (insertsOf fields) @?= map Just [Null, String (hex two), String (hex one)],
      testCase "root ADR 0847 I5: a sheet of a book whose plates are written apart is in the set" $ do
        art <- drawn 2
        let foil = "\n[[plate]]\nname = \"Foil\"\nrole = \"foil\"\ncmyk = [0, 20000, 50000, 10000]\n\n[color.swatches.gold]\nplates = { Foil = 65535 }\noverprint-fill = true\noverprint-stroke = true\n"
            manifest = replaceIn "[targets.pdf]\n" "[targets.pdf]\nfinishing-plates = \"separate\"\n" (manifestWith (production perfect <> flyleaf front "artwork = \"a.pdf\"\n"))
        made <- makeWith [("a.pdf", art)] id manifest (b6Style <> foil) "[color gold: 箔]\n"
        mErrors made @?= []
        fileOf "pdf/insert-1.pdf" made >>= (@?= art)
        assertBool (show (Map.keys (mFiles made))) (Map.member "pdf/finishing-plates.json" (mFiles made)),
      testCase "root ADR 0847 I5: a PDF that is not there, cannot be read or does not fit its sheets is refused, and nothing is written" $ do
        art <- drawn 2
        single <- drawn 1
        four <- drawn 4
        (_, other) <- pdfOf "pdf" =<< make id miniManifest horizontalStyle (pages 2)
        let edge = trimRight art
            moved by = replaceBytes (edge <> "]") (BC.pack (showFixed (read (BC.unpack edge) + by)) <> "]") art
            refused bytes = do
              made <- build' [("a.pdf", bytes)] (production perfect <> flyleaf front "artwork = \"a.pdf\"\n") 2
              assertEqual (show (Map.keys (mFiles made))) (null (mErrors made)) (Map.member "pdf/insert-1.pdf" (mFiles made))
              assertEqual "no other files" (null (mErrors made)) (not (Map.null (mFiles made)))
              pure (mErrors made)
        mapM refused [art, single, four, other, "not a PDF", BS.take 300 art] >>= (@?= [[], ["G08167"], ["G08167"], ["G08167"], ["G08166"], ["G08166"]])
        -- 0.01 mm is 0.0283 pt
        mapM (refused . moved) [0.028, -0.028, 0.029, -0.029] >>= (@?= [[], [], ["G08167"], ["G08167"]])
        missing <- build' [] (production perfect <> flyleaf front "artwork = \"a.pdf\"\n") 2
        (mErrors missing, Map.keys (mFiles missing)) @?= (["G08166"], []),
      testCase "root ADR 0847 I5: the PDF for the screen alone does not need the sheets" $ do
        made <- makeWith [] (\o -> o {optTargets = Just [TargetPdfScreen]}) (manifestWith (production perfect <> flyleaf (afterPage 40) "artwork = \"a.pdf\"\n" <> "\n[targets.pdf-screen]\n")) b6Style (pages 2)
        mErrors made @?= [],
      testCase "root ADR 0847 I7: the line that asks how the pages are counted is there with a printed sheet alone" $ do
        art <- drawn 2
        let printed = "artwork = \"a.pdf\"\n"
            asks = any ("総ページ数" `T.isInfixOf`)
        forM_ [([], False), ([""], False), (["", ""], False), ([printed], True), (["", printed], True), ([printed, printed], True)] $ \(sheets, expected) -> do
          text <- textOf =<< build' [("a.pdf", art)] (production perfect <> T.concat (map (flyleaf front) sheets)) 2
          asks text @?= expected
          elem "綴じる順:" text @?= not (null sheets),
      testCase "root ADR 0847 A1, A2: a book of 160 pages with flyleaves and a title sheet" $ do
        art <- drawn 2
        let sheets =
              flyleaf front "color = \"黒\"\n"
                <> sheetOf "title" (afterPage 16) "{ name = \"トレーシングペーパー\", grammage-gsm = 60, thickness-mm = 0.05 }" "artwork = \"art/title.pdf\"\n"
                <> flyleaf back "color = \"黒\"\n"
        plain <- build' [] (production perfect) 160
        made <- build' [("art/title.pdf", art)] (production perfect <> sheets) 160
        (_, pdf) <- pdfOf "pdf" plain
        [bytes | (path, bytes) <- Map.toList (mFiles made), "pdf/urn" `isPrefixOf` path] @?= [pdf]
        text <- textOf made
        drop 6 text
          @?= [ "束幅: 8.25 mm（80 葉 × 0.1 mm と別紙 0.25 mm。表紙と補正を含まない）",
                "綴じる順:",
                "  1. 遊び紙 1 枚（色上質、黒、印刷なし）",
                "  2. 本文 1〜16 ページ",
                "  3. 別紙の扉 1 枚（トレーシングペーパー、insert-1.pdf）",
                "  4. 本文 17〜160 ページ",
                "  5. 遊び紙 1 枚（色上質、黒、印刷なし）",
                "本文のページ数に、別紙は含まない。",
                "印刷する別紙があるので、総ページ数に数えるかを印刷所に確かめる。"
              ]
        fields <- production' made
        KeyMap.lookup "blockThicknessMm" fields @?= Just (Number 8.25)
        map (KeyMap.lookup "paper") (take 1 (drop 1 (insertsOf fields)))
          @?= [Just (object ["name" .= ("トレーシングペーパー" :: T.Text), "weight" .= object ["grammageGsm" .= (60 :: Int)], "thicknessMm" .= Number 0.05])],
      testCase "root ADR 0847 I4: a body of one page between sheets, and an endpaper" $ do
        text <- textOf =<< build' [] (production perfect <> sheet "endpaper" front "leaves = 2\n" <> flyleaf (afterPage 2) "") 3
        drop 7 text
          @?= [ "綴じる順:",
                "  1. 見返し 2 枚（色上質、印刷なし）",
                "  2. 本文 1〜2 ページ",
                "  3. 遊び紙 1 枚（色上質、印刷なし）",
                "  4. 本文 3 ページ",
                "本文のページ数に、別紙は含まない。"
              ],
      testCase "root ADR 0847 I5: the kept copy of the book is that of its body, not of a sheet" $ do
        -- the name of the sheet is shorter than that of the book
        art <- drawn 2
        withSystemTempDirectory "golem-inserts" $ \tmp -> do
          writeProject tmp (manifestWith (production perfect <> flyleaf front "artwork = \"a.pdf\"\n")) b6Style (pages 2) [("a.pdf", art)]
          r <- build (defaultOptions tmp) {optTargets = Just [TargetPdf], optFonts = fakeProvider, optKeptPdfs = KeepPdfs}
          [d | d <- brDiagnostics r, isError d] @?= []
          kept <- listDirectory (tmp </> ".golem/kept-pdf/pdf")
          records <- mapM (\folder -> fieldsOf =<< BS.readFile (tmp </> ".golem/kept-pdf/pdf" </> folder </> "kept.json")) kept
          [name | record <- records, Just (Object pdf) <- [KeyMap.lookup "pdf" record], Just name <- [KeyMap.lookup "file" pdf]]
            @?= ["urn-uuid-11111111-2222-4333-8444-555555555555.pdf"],
      testCase "root ADR 0847: a book whose PDF has the name of the copy of a sheet is refused, and nothing is written" $ do
        art <- drawn 2
        let named name = do
              made <- makeWith [("a.pdf", art)] id (replaceIn "urn:uuid:11111111-2222-4333-8444-555555555555" name (manifestWith (production perfect <> flyleaf front "artwork = \"a.pdf\"\n"))) b6Style (pages 2)
              assertEqual (show (name, Map.keys (mFiles made))) (null (mErrors made)) (not (Map.null (mFiles made)))
              pure (mErrors made)
        mapM named ["insert-1", "Insert-1", "insert-2"] >>= (@?= [["G08169"], ["G08169"], []])
    ]
  where
    trimRight pdf = snd (BC.breakEnd (== ' ') (BC.takeWhile (/= ']') (snd (BS.breakSubstring "/TrimBox [" pdf))))
    -- every page has the same box, and the bytes keep their places
    replaceBytes from to bytes = case BS.breakSubstring from bytes of
      (before, rest)
        | BS.null rest -> before
        | otherwise -> before <> to <> replaceBytes from to (BS.drop (BS.length from) rest)
    showFixed :: Double -> String
    showFixed x = let n = round (x * 10000) :: Integer in show (n `div` 10000) <> "." <> drop 1 (show (10000 + n `mod` 10000))
