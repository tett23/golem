{- | The production instructions next to the PDF for print (root ADR 0842), as a
build writes them. What golem cover takes from them is tested in golem-cli.
-}
module ProductionSpec
  ( productionTests,

    -- * For the tests of what else the instructions have
    Written (..),
    b6Style,
    fieldsOf,
    fileOf,
    hex,
    make,
    makeWith,
    manifestWith,
    pages,
    pdfOf,
  )
where

import Control.Monad (forM_)
import Data.Aeson (Value (..), eitherDecodeStrict')
import Data.Aeson.Key qualified as Key
import Data.Aeson.KeyMap qualified as KeyMap
import Data.ByteString qualified as BS
import Data.ByteString.Char8 qualified as BC
import Data.Foldable (toList)
import Data.List (isInfixOf, isSuffixOf, sortOn)
import Data.Map.Strict qualified as Map
import Data.Maybe (mapMaybe)
import Data.Set qualified as Set
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Golem.Driver
import Golem.Pdf (sha256)
import Golem.Project.Manifest (pdfOutputName)
import Golem.Syntax
import Numeric (showHex)
import Support
import System.Directory (doesDirectoryExist)
import System.FilePath (takeDirectory, takeFileName, (</>))
import System.IO.Temp (withSystemTempDirectory)
import Test.Tasty
import Test.Tasty.HUnit

-- | The manifest of a book for PDF with text at its end.
manifestWith :: T.Text -> BS.ByteString
manifestWith added = miniManifest <> TE.encodeUtf8 added

-- | [production] with a method and the paper of the body, whose thickness may be left out.
production :: T.Text -> T.Text
production thickness = "\n[production]\nmethod = \"perfect\"\n\n[production.body-paper]\nname = \"上質紙\"\ngrammage-gsm = 81.4\n" <> thickness

thick :: T.Text
thick = "thickness-mm = 0.1\n"

-- | A source of so many pages.
pages :: Int -> T.Text
pages n = T.intercalate "\n\n@page-break\n\n" (replicate n "本文") <> "\n"

b6Style :: BS.ByteString
b6Style = replaceIn "size = \"A5\"\nbinding = \"left\"" "size = \"B6\"\nbinding = \"right\"" horizontalStyle

data Written = Written {mFiles :: Map.Map FilePath BS.ByteString, mErrors :: [T.Text]}

-- | The files under build/ of a project.
make :: (BuildOptions -> BuildOptions) -> BS.ByteString -> BS.ByteString -> T.Text -> IO Written
make = makeWith []

-- | The files under build/ of a project with files besides its chapter.
makeWith :: [(FilePath, BS.ByteString)] -> (BuildOptions -> BuildOptions) -> BS.ByteString -> BS.ByteString -> T.Text -> IO Written
makeWith more options manifest style source = withSystemTempDirectory "golem-production" $ \tmp -> do
  writeProject tmp manifest style source more
  r <- build (options (defaultOptions tmp) {optTargets = Just [TargetPdf], optFonts = fakeProvider})
  there <- doesDirectoryExist (tmp </> "build")
  files <- if there then buildFiles (tmp </> "build") else pure Map.empty
  let written = Set.fromList [last (T.splitOn "/build/" (T.pack path)) | path <- brWritten r]
      errors = [c | d <- brDiagnostics r, isError d, let DiagnosticCode c = diagCode d]
  assertEqual (show errors) (Set.fromList (map T.pack (Map.keys files))) written
  pure (Written files errors)

madeOf :: BS.ByteString -> BS.ByteString -> T.Text -> IO Written
madeOf = make id

fileOf :: FilePath -> Written -> IO BS.ByteString
fileOf name made = maybe (assertFailure (show (mErrors made, Map.keys (mFiles made)))) pure (Map.lookup name (mFiles made))

-- | The PDF of a folder under build/, with its name.
pdfOf :: FilePath -> Written -> IO (FilePath, BS.ByteString)
pdfOf folder made = case [(takeFileName path, bytes) | (path, bytes) <- Map.toList (mFiles made), takeDirectory path == folder, ".pdf" `isSuffixOf` path] of
  [one] -> pure one
  other -> assertFailure (show (map fst other, mErrors made))

fieldsOf :: BS.ByteString -> IO (KeyMap.KeyMap Value)
fieldsOf bytes = case eitherDecodeStrict' bytes of
  Right (Object fields) -> pure fields
  other -> assertFailure (show other)

hex :: BS.ByteString -> T.Text
hex = T.concat . map (\b -> T.justifyRight 2 '0' (T.pack (showHex b ""))) . BS.unpack . sha256

-- | The pages of a PDF, counted in its objects.
pageCount :: BS.ByteString -> Int
pageCount bytes = case BS.breakSubstring "/Type /Page" bytes of
  (_, rest)
    | BS.null rest -> 0
    | otherwise -> let next = BS.drop (BS.length "/Type /Page") rest in (if BC.take 1 next `elem` [" ", "\n", "/", ">"] then 1 else 0) + pageCount next

-- | The keys of the table of root ADR 0842, in its order.
tableKeys :: [T.Text]
tableKeys = ["version", "pdf", "pdfSha256", "pageCount", "leaves", "trim", "trimBox", "binding", "method", "signature", "thread", "bodyPaper", "blockThicknessMm", "die", "edges", "inserts"]

productionTests :: TestTree
productionTests =
  testGroup
    "[production] (root ADR 0842)"
    [ testCase "root ADR 0842 I1, I2: the instructions are two files more, and the PDF keeps its bytes wherever the table is" $ do
        plain <- madeOf miniManifest horizontalStyle (pages 2)
        mErrors plain @?= []
        Map.keys (mFiles plain) @?= filter (not . ("production" `isInfixOf`)) (Map.keys (mFiles plain))
        let table = production thick
            before = "[targets.pdf]"
            inline = "production = { method = \"perfect\" }\n"
            manifests =
              [ manifestWith "\n[production]\n",
                manifestWith "[production]\nmethod = \"case\"",
                manifestWith table,
                manifestWith "\n[production]\n# 用紙は未定\nmethod = \"saddle\" # 中綴じ\n",
                TE.encodeUtf8 (T.replace before (T.drop 1 table <> "\n" <> before) (TE.decodeUtf8 miniManifest)),
                inline <> miniManifest
              ]
        forM_ manifests $ \manifest -> do
          with <- madeOf manifest horizontalStyle (pages 2)
          mErrors with @?= []
          Map.keys (Map.difference (mFiles with) (mFiles plain)) @?= ["pdf/production.json", "pdf/production.txt"]
          assertBool (BC.unpack manifest) (Map.intersection (mFiles with) (mFiles plain) == mFiles plain),
      testCase "root ADR 0842 I3: the digest and the pages are those of the PDF next to it" $
        forM_ [1, 2, 97] $ \n -> do
          made <- madeOf (manifestWith (production thick)) horizontalStyle (pages n)
          (name, pdf) <- pdfOf "pdf" made
          fields <- fieldsOf =<< fileOf "pdf/production.json" made
          pageCount pdf @?= n
          KeyMap.lookup "pdf" fields @?= Just (String (T.pack name))
          KeyMap.lookup "pdfSha256" fields @?= Just (String (hex pdf))
          KeyMap.lookup "pageCount" fields @?= Just (Number (fromIntegral n))
          KeyMap.lookup "leaves" fields @?= Just (Number (fromIntegral ((n + 1) `div` 2))),
      testCase "root ADR 0842 I4: every key of the table in its order, null or empty when not written" $ do
        made <- madeOf (manifestWith "\n[production]\n") horizontalStyle (pages 1)
        json <- fileOf "pdf/production.json" made
        (_, pdf) <- pdfOf "pdf" made
        json
          @?= TE.encodeUtf8
            ( "{\"version\":1,\"pdf\":\"urn-uuid-11111111-2222-4333-8444-555555555555.pdf\",\"pdfSha256\":\""
                <> hex pdf
                <> "\",\"pageCount\":1,\"leaves\":1,\"trim\":{\"widthMm\":148,\"heightMm\":210},\"trimBox\":[0,0,419.5276,595.2756],\"binding\":\"left\",\"method\":null,\"signature\":null,\"thread\":null,\"bodyPaper\":null,\"blockThicknessMm\":null,\"die\":null,\"edges\":[],\"inserts\":[]}\n"
            )
        full <- fileOf "pdf/production.json" =<< madeOf (manifestWith (production thick)) horizontalStyle (pages 1)
        fields <- fieldsOf full
        Set.fromList (map Key.toText (KeyMap.keys fields)) @?= Set.fromList tableKeys
        sortOn (\key -> BS.length (fst (BS.breakSubstring (TE.encodeUtf8 ("\"" <> key <> "\":")) full))) tableKeys @?= tableKeys,
      testCase "root ADR 0842 I4: a book of single pages has no side of binding, and the trim box is that of the page with marks" $ do
        let single = replaceIn "binding = \"left\"" "layout = \"single\"\nbleed = \"3mm\"" (replaceIn "gutter = " "left = " horizontalStyle)
        made <- make (\o -> o {optMarks = JapaneseMarks}) (manifestWith "\n[production]\n") single (pages 1)
        fields <- fieldsOf =<< fileOf "pdf/production.json" made
        KeyMap.lookup "binding" fields @?= Just Null
        KeyMap.lookup "trim" fields @?= Just (Object (KeyMap.fromList [("widthMm", Number 148), ("heightMm", Number 210)]))
        (_, pdf) <- pdfOf "pdf" made
        case KeyMap.lookup "trimBox" fields of
          Just (Array box) -> do
            let corners = [x | Number x <- toList box]
            length corners @?= 4
            let written = BC.takeWhile (/= ']') (BS.drop (BS.length "/TrimBox [") (snd (BS.breakSubstring "/TrimBox [" pdf)))
            map (read . T.unpack) (T.words (TE.decodeUtf8 written)) @?= corners
            assertBool "not at the origin" (all (> 0) corners)
          other -> assertFailure (show other),
      testCase "root ADR 0842 I5: block thickness is leaves times paper thickness" $
        forM_ [(1, thick, Number 0.1), (97, thick, Number 4.9), (2, "thickness-mm = 0.123456789012\n", Number 0.123456789012), (2, "", Null)] $ \(n, thickness, expected) -> do
          made <- madeOf (manifestWith (production thickness)) horizontalStyle (pages n)
          fields <- fieldsOf =<< fileOf "pdf/production.json" made
          KeyMap.lookup "blockThicknessMm" fields @?= Just expected
          case KeyMap.lookup "bodyPaper" fields of
            Just (Object paper) -> KeyMap.member "thicknessMm" paper @?= not (T.null thickness)
            other -> assertFailure (show other),
      testCase "root ADR 0842 A1: the instructions of a book of 160 pages" $ do
        made <- madeOf (manifestWith (production thick)) b6Style (pages 160)
        (name, pdf) <- pdfOf "pdf" made
        text <- fileOf "pdf/production.txt" made
        TE.decodeUtf8 text
          @?= T.unlines
            [ "本文の PDF: " <> T.pack name,
              "SHA-256: " <> hex pdf,
              "仕上がり: 幅 128 mm、高さ 182 mm",
              "ページ数: 160（80 葉）",
              "製本: 右綴じ、無線綴じ",
              "本文用紙: 上質紙、81.4 g/m2、紙厚 0.1 mm",
              "束幅: 8 mm（80 葉 × 0.1 mm。表紙と補正を含まない）"
            ]
        json <- fileOf "pdf/production.json" made
        assertBool (BC.unpack json) ("\"blockThicknessMm\":8," `BS.isInfixOf` json && "\"binding\":\"right\",\"method\":\"perfect\"" `BS.isInfixOf` json),
      testCase "root ADR 0842 I4: what is not written is 未指定 in the text, and a ream has its kilograms" $ do
        let linesOf manifest = T.lines . TE.decodeUtf8 <$> (fileOf "pdf/production.txt" =<< madeOf manifest horizontalStyle (pages 1))
        empty <- linesOf (manifestWith "\n[production]\n")
        drop 4 empty @?= ["製本: 左綴じ、方式は未指定", "本文用紙: 未指定", "束幅: 未指定"]
        ream <- linesOf (manifestWith "\n[production]\nmethod = \"case\"\nbody-paper = { name = \"書籍用紙\", ream = { kg = 70.5, width-mm = 788, height-mm = 1091, sheets = 1000 } }\n")
        drop 4 ream @?= ["製本: 左綴じ、上製", "本文用紙: 書籍用紙、70.5 kg（788 × 1091 mm、1000 枚）、紙厚は未指定", "束幅: 未指定"],
      testCase "root ADR 0842 I3: named PDFs and a forced PDF have the instructions of their own, the PDF for the screen none" $ do
        let targets = "\n[targets.pdf-screen]\n\n[pdf-outputs.press]\nfrom = \"pdf\"\n\n[pdf-outputs.reader]\nfrom = \"pdf-screen\"\n"
            named = [TargetNamedPdf n | Just n <- map pdfOutputName ["press", "reader"]]
        made <- make (\o -> o {optTargets = Just ([TargetPdf, TargetPdfScreen] <> named)}) (manifestWith (production thick <> targets)) horizontalStyle (pages 3)
        mErrors made @?= []
        Map.keys (Map.filterWithKey (\k _ -> "production.json" `isSuffixOf` k) (mFiles made)) @?= ["pdf-outputs/press/production.json", "pdf/production.json"]
        Map.keys (Map.filterWithKey (\k _ -> "production.txt" `isSuffixOf` k) (mFiles made)) @?= ["pdf-outputs/press/production.txt", "pdf/production.txt"]
        forced <- make (\o -> o {optForcePrint = Set.fromList (mapMaybe forcedCode ["G08134"])}) (manifestWith (production thick)) horizontalStyle (pages 3)
        forM_ [("pdf", made), ("pdf-outputs/press", made), ("pdf-forced", forced)] $ \(folder, files) -> do
          (_, pdf) <- pdfOf folder files
          fields <- fieldsOf =<< fileOf (folder </> "production.json") files
          KeyMap.lookup "pdfSha256" fields @?= Just (String (hex pdf)),
      testCase "root ADR 0842 I2, I3: the instructions are of the set of a book whose plates are written apart" $ do
        let foil = "\n[[plate]]\nname = \"Foil\"\nrole = \"foil\"\ncmyk = [0, 20000, 50000, 10000]\n\n[color.swatches.gold]\nplates = { Foil = 65535 }\noverprint-fill = true\noverprint-stroke = true\n"
            manifest = replaceIn "[targets.pdf]\n" "[targets.pdf]\nfinishing-plates = \"separate\"\n" (manifestWith (production thick))
        made <- madeOf manifest (horizontalStyle <> foil) "[color gold: 箔]\n"
        mErrors made @?= []
        assertBool (show (Map.keys (mFiles made))) (all (`Map.member` mFiles made) ["pdf/finishing-plates.json", "pdf/production.json", "pdf/production.txt"])
        fields <- fieldsOf =<< fileOf "pdf/production.json" made
        let books = [bytes | (path, bytes) <- Map.toList (mFiles made), ".pdf" `isSuffixOf` path, not ("foil" `isInfixOf` path)]
        map (Just . String . hex) books @?= [KeyMap.lookup "pdfSha256" fields],
      testCase "root ADR 0842 I1: a PDF that is not written has no instructions" $ do
        made <- madeOf (manifestWith (production thick)) horizontalStyle "[no-such-command: 本文]\n"
        assertBool "an error" (not (null (mErrors made)))
        Map.keys (mFiles made) @?= []
    ]
