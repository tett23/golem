{- | @golem pdf replace@ (root ADR 0799): the files and the report around
'replacePages'. It reads no manifest, manuscript, font or layout.
-}
module Golem.Cli.PdfReplace
  ( ReplaceOptions (..),
    PageArgument,
    replaceOptions,
    replaceCommand,
  )
where

import Control.Exception (IOException, try)
import Control.Monad (filterM, forM_, when)
import Data.Aeson qualified as J
import Data.Aeson.Encoding qualified as JE
import Data.ByteString (ByteString)
import Data.ByteString qualified as BS
import Data.ByteString.Lazy qualified as BL
import Data.Char (isDigit)
import Data.Containers.ListUtils (nubOrd)
import Data.Either (partitionEithers)
import Data.List (sortOn)
import Data.Map.Strict qualified as Map
import Data.Maybe (fromMaybe)
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.IO qualified as TIO
import Golem.Cli.NewFile (writeNew)
import Golem.Pdf (ImportError (..), X4Problem, importErrorText, sha256, x4Clause, x4Detail, x4Page, x4Requirement)
import Golem.Pdf.Replace
import Golem.Syntax
import Options.Applicative
import System.Directory (doesFileExist, doesPathExist, removeFile)
import System.Exit (ExitCode (..))
import System.FilePath (takeDirectory, (</>))
import System.IO (hFlush, stderr, stdout)
import Text.Printf (printf)

-- | One @--page N=FILE[:M]@.
data PageArgument = PageArgument
  { paPage :: !Int,
    paFile :: !FilePath,
    paSourcePage :: !Int
  }

data ReplaceOptions = ReplaceOptions
  { roBase :: !FilePath,
    roPages :: ![PageArgument],
    roOutput :: !FilePath,
    roPlates :: !(Maybe FilePath),
    roJson :: !Bool
  }

replaceOptions :: Parser ReplaceOptions
replaceOptions =
  ReplaceOptions
    <$> strArgument (metavar "BASE")
    <*> some (option (eitherReader pageArgument) (long "page" <> metavar "N=FILE[:M]" <> help "BASE の N ページめを FILE の M ページめに替える（M の既定は 1。複数指定可）"))
    <*> strOption (long "output" <> metavar "OUT" <> help "書き出す新しい PDF")
    <*> optional (strOption (long "plates" <> metavar "FILE" <> help "BASE の plates.json（特色のある PDF では必須）"))
    <*> option (eitherReader format) (long "format" <> value False <> metavar "human|json" <> help "報告と診断の出力形式（既定は human）")
  where
    format = \case
      "human" -> Right False
      "json" -> Right True
      s -> Left ("未知の出力形式です: " <> s <> "（human、json のいずれか）")

-- | The page after the last colon is a number; another colon belongs to the path.
pageArgument :: String -> Either String PageArgument
pageArgument s = case break (== '=') s of
  (n, '=' : rest) | Just page <- pageNumber n, Just (file, source) <- fileAndPage rest -> Right (PageArgument page file source)
  _ -> Left ("--page は N=FILE か N=FILE:M の形で書きます: " <> s)
  where
    -- nine digits fit an Int on every target
    pageNumber ds = if not (null ds) && all isDigit ds && length ds <= 9 then Just (read ds) else Nothing
    fileAndPage rest = case break (== ':') (reverse rest) of
      (m, ':' : file) | not (null m), all isDigit m -> if null file then Nothing else (reverse file,) <$> pageNumber (reverse m)
      _ -> if null rest then Nothing else Just (rest, 1)

{- | Reads the files, replaces the pages and writes the PDF, the report and
plates.json; 0 when they are written, 1 when anything is refused, with
nothing written, and 2 for a page of the base named twice.
-}
replaceCommand :: ReplaceOptions -> IO ExitCode
replaceCommand o
  | (page : _) <- repeated = do
      TIO.hPutStrLn stderr ("golem pdf replace: --page の " <> tshow page <> " ページめが二度あります")
      pure (ExitFailure 2)
  | otherwise = do
      taken <- filterM doesPathExist outputs
      if not (null taken)
        then refuse [(path, "G08153", "すでにあるので書きません: " <> T.pack path) | path <- taken]
        else do
          (missing, files) <- partitionEithers <$> mapM readInput (nubOrd ([roBase o] <> map paFile (roPages o) <> maybe [] pure (roPlates o)))
          parted <- filterM (uncurry isParted) [f | f@(path, _) <- files, path `elem` (roBase o : map paFile (roPages o))]
          let problems = missing <> [(path, "G08164", "加工版を分けて書いた PDF は、ページを差し替えると加工版の PDF と合わなくなります: " <> T.pack path) | (path, _) <- parted]
          if not (null problems) then refuse problems else replaceWith (Map.fromList files Map.!)
  where
    pages = sortOn paPage (roPages o)
    repeated = [a | (a, b) <- zip (map paPage pages) (drop 1 (map paPage pages)), a == b]
    reportFile = roOutput o <> ".replaced.json"
    platesFile = takeDirectory (roOutput o) </> "plates.json"
    outputs = [roOutput o, reportFile] <> [platesFile | Just _ <- [roPlates o]]
    refuse problems = do
      let files = nubOrd [path | (path, _, _) <- problems]
          ids = Map.fromList (zip files (map FileId [0 ..]))
          sources = Map.fromList [(i, SourceInfo path (mkLineIndex "")) | (path, i) <- Map.toList ids]
      TIO.hPutStr stderr ((if roJson o then renderJson else renderHuman) sources [diagnostic code Error (mkSpan (ids Map.! path) 0 0) message | (path, code, message) <- problems])
      pure (ExitFailure 1)
    replaceWith contents = do
      let base = contents (roBase o)
          fileOf n = case [paFile p | p <- pages, paPage p == n] of
            file : _ -> file
            [] -> roBase o
      case replacePages base [Replacement (paPage p) (contents (paFile p)) (paSourcePage p) | p <- pages] (contents <$> roPlates o) of
        Left refusals -> refuse (map (refusalProblem (roBase o) (roPlates o) fileOf) refusals)
        Right r -> do
          let report = Report o [(p, contents (paFile p)) | p <- pages] base r (platesFile <$ rdPlates r)
              json = reportJson report
          -- the PDF last, so that it is there only with its report
          writeAll ([(platesFile, plates) | Just plates <- [rdPlates r]] <> [(reportFile, json), (roOutput o, rdPdf r)]) >>= \case
            Just (path, problem) -> refuse [(path, "G08153", "書き出せません: " <> T.pack path <> "（" <> problem <> "）")]
            Nothing -> do
              if roJson o then BS.putStr json else TIO.putStr (reportText report)
              hFlush stdout
              pure ExitSuccess

-- | Whether a PDF is the one for print that the finishing-plates.json next to it is of (root ADR 0840).
isParted :: FilePath -> ByteString -> IO Bool
isParted path pdf = do
  record <- try @IOException (BS.readFile (takeDirectory path </> "finishing-plates.json"))
  pure $ case record of
    Right json | Just entries <- J.decodeStrict json -> Map.lookup ("printPdfSha256" :: Text) entries == Just (J.String (hexSha pdf))
    _ -> False

-- | A file named on the command line, or the diagnostic when it cannot be read.
readInput :: FilePath -> IO (Either (FilePath, Text, Text) (FilePath, ByteString))
readInput path = do
  exists <- doesFileExist path
  if not exists
    then pure (Left (path, "G03002", "ファイルがありません: " <> T.pack path))
    else
      try @IOException (BS.readFile path) >>= \case
        Left _ -> pure (Left (path, "G03341", "ファイルを読めません: " <> T.pack path))
        Right bytes -> pure (Right (path, bytes))

-- | Writes new files in order; when one fails, takes away those written and gives its path and why.
writeAll :: [(FilePath, ByteString)] -> IO (Maybe (FilePath, Text))
writeAll = go []
  where
    go _ [] = pure Nothing
    go done ((path, bytes) : rest) =
      try @IOException (writeNew path bytes) >>= \case
        Right () -> go (path : done) rest
        Left problem -> do
          forM_ done $ \written -> do
            there <- doesFileExist written
            when there (removeFile written)
          pure (Just (path, T.pack (show problem)))

-- ------------------------------------------------------------------ the refusals

-- | The file, the code and the message of a refusal (root ADR 0799).
refusalProblem :: FilePath -> Maybe FilePath -> (Int -> FilePath) -> Refusal -> (FilePath, Text, Text)
refusalProblem base plates fileOf = \case
  BoxesDiffer n names -> onPage n "G08144" ("ページのボックスが元の PDF と違います（" <> T.intercalate "、" names <> "）。同じ寸法、同じ --marks で組んだ PDF を渡してください")
  MarksDiffer n True -> onPage n "G08145" "元のページにあるトンボがありません。同じ --marks で組んだ PDF を渡してください"
  MarksDiffer n False -> onPage n "G08145" "元のページに無いトンボがあります。同じ --marks で組んだ PDF を渡してください"
  IntentDiffers n -> onPage n "G08146" "出力インテントの ICC プロファイルが元の PDF と違います"
  PageRefused n e
    | FontNotEmbedded _ <- e -> onPage n "G08148" (importErrorText e)
    | SpotNotDefined _ <- e -> onPage n "G08149" (importErrorText e)
    | SpotDiffers _ <- e -> onPage n "G08149" (importErrorText e)
    | NoSuchPage _ _ <- e -> onPage n "G08154" (importErrorText e)
    | otherwise -> onPage n "G08152" (importErrorText e)
  SourceRefused n why -> onPage n "G08152" why
  NoBasePage n total -> (base, "G08154", importErrorText (NoSuchPage n total))
  BaseRefused why -> (base, "G08152", why)
  NewViolations problems ->
    (base, "G08151", "元の PDF に無い PDF/X-4 の違反が生じるので書きません: " <> T.intercalate "、" (map violation problems))
  TaggedConformance conformance -> (base, "G08155", conformance <> " を宣言した PDF のページは替えられません。構造の木を外せないためです")
  PlatesMissing names -> (base, "G08156", "特色（" <> T.intercalate "、" names <> "）のある PDF です。--plates に、この PDF の plates.json を指定してください")
  PlatesMismatch -> (fromMaybe base plates, "G08156", "plates.json の pdfSha256 が元の PDF の SHA-256 と合いません")
  where
    onPage n code message = (fileOf n, code, tshow n <> " ページめに替えるページを使えません: " <> message)

-- | A finding of the PDF/X-4 check in one line.
violation :: X4Problem -> Text
violation p = maybe "" (\n -> tshow n <> " ページめの ") (x4Page p) <> x4Requirement p <> "（ISO 15930-7 の " <> x4Clause p <> "）: " <> x4Detail p

-- ------------------------------------------------------------------ the report

-- | The options, the pages in order with the file of each, the base, the outcome and where plates.json is written.
data Report = Report !ReplaceOptions ![(PageArgument, ByteString)] !ByteString !Replaced !(Maybe FilePath)

-- | The code, the page and the message of a warning.
warningProblem :: Warning -> (Text, Int, Text)
warningProblem = \case
  IntentMissing n -> ("G08147", n, "差し替え用の PDF に出力インテントの ICC プロファイルが無いので、元の PDF と同じ印刷条件で作ったかを確かめられません")
  NewRgb n -> ("G08150", n, "元の PDF のどのページにも無い RGB の色があります")
  NewTransparency n -> ("G08150", n, "元の PDF のどのページにも無い透明があります")

reportText :: Report -> Text
reportText (Report o files _ r plates) =
  T.unlines $
    ["差し替え: " <> tshow (length pages) <> " ページ"]
      <> [ "  " <> tshow (paPage p) <> " ページめ ← " <> T.pack (paFile p) <> " の " <> tshow (paSourcePage p) <> " ページめ（SHA-256: " <> hexSha bytes <> "）"
         | (p, bytes) <- files
         ]
      <> concat
        [ [tshow n <> " ページめの注釈を " <> tshow (rgAnnotations g) <> " 件消しました。" | rgAnnotations g > 0]
            <> [T.pack (paFile p) <> " の " <> tshow (paSourcePage p) <> " ページめの注釈 " <> tshow (rgSourceAnnotations g) <> " 件は写していません。" | rgSourceAnnotations g > 0]
            <> [tshow n <> " ページめから、前の内容についての項目を消しました: " <> T.intercalate "、" (rgDropped g) | not (null (rgDropped g))]
        | (p, g) <- zip pages (rdPages r),
          let n = paPage p
        ]
      <> ["構造の木を外しました。この PDF を電子版として配らないでください。" | rdStructureRemoved r]
      <> ["電子署名は無効になります。PDF を書き直したためです。" | rdSignatureInvalid r]
      <> ["PDF/X-4 の検査で確かめられない箇所が、元の PDF より " <> tshow (length (rdUnchecked r)) <> " 件増えました:" | not (null (rdUnchecked r))]
      <> map (("  " <>) . violation) (rdUnchecked r)
      <> ["警告 " <> code <> ": " <> tshow n <> " ページめ: " <> message | (code, n, message) <- map warningProblem (rdWarnings r)]
      <> [ tshow (rgPage g) <> " ページめを指すしおり: " <> tshow (length titles) <> " 件（" <> T.concat ["「" <> t <> "」" | t <- titles] <> "）"
         | g <- rdPages r,
           let titles = rgBookmarks g,
           not (null titles)
         ]
      <> ["しおりの題と位置が、替えたページの内容と合うかを確かめてください。" | not (all (null . rgBookmarks) (rdPages r))]
      <> [(if length pages > 1 then tshow (paPage p) <> " ページめの" else "") <> T.intercalate "、" (["ノンブル", "柱"] <> neighbours (paPage p)) <> "を、目で確かめてください。" | p <- pages]
      <> [T.pack file <> " に、新しい SHA-256 を書きました。" | Just file <- [plates]]
      <> ["出力: " <> T.pack (roOutput o) <> "（SHA-256: " <> hexSha (rdPdf r) <> "）"]
      <> [ "入稿の前に、全ページを分版できることを確かめてください:",
           "  shem separate --dpi 600 " <> T.pack (roOutput o) <> " plates-check"
         ]
  where
    pages = map fst files
    neighbours n = case [tshow m <> " ページめ" | m <- [n - 1, n + 1], m >= 1, m <= rdPageCount r] of
      [] -> []
      ms -> [T.intercalate "と " ms <> "への文のつながり"]

-- | The report as one line of JSON, the same on the standard output and in the file.
reportJson :: Report -> ByteString
reportJson (Report o files base r plates) =
  BL.toStrict . (<> "\n") . JE.encodingToLazyByteString . J.pairs $
    "version" J..= (1 :: Int)
      <> JE.pair "base" (named (roBase o) base)
      <> JE.pair "output" (named (roOutput o) (rdPdf r))
      <> JE.pair "plates" (maybe JE.null_ (\path -> maybe JE.null_ (named path) (rdPlates r)) plates)
      <> JE.pair "pages" (JE.list page (zip files (rdPages r)))
      <> "structureTreeRemoved" J..= rdStructureRemoved r
      <> "signatureInvalidated" J..= rdSignatureInvalid r
      <> JE.pair "unchecked" (J.pairs ("count" J..= length (rdUnchecked r) <> JE.pair "items" (JE.list unchecked (rdUnchecked r))))
      <> JE.pair "warnings" (JE.list warning (map warningProblem (rdWarnings r)))
  where
    named path bytes = J.pairs ("path" J..= path <> "sha256" J..= hexSha bytes)
    page ((p, bytes), g) =
      J.pairs $
        "page" J..= paPage p
          <> JE.pair "source" (J.pairs ("path" J..= paFile p <> "sha256" J..= hexSha bytes <> "page" J..= paSourcePage p))
          <> "annotationsRemoved" J..= rgAnnotations g
          <> "sourceAnnotationsNotCopied" J..= rgSourceAnnotations g
          <> "entriesRemoved" J..= rgDropped g
          <> "bookmarks" J..= rgBookmarks g
    unchecked p = J.pairs ("page" J..= x4Page p <> "clause" J..= x4Clause p <> "requirement" J..= x4Requirement p <> "detail" J..= x4Detail p)
    warning (code, n, message) = J.pairs ("code" J..= code <> "page" J..= n <> "message" J..= message)

hexSha :: ByteString -> Text
hexSha = T.pack . concatMap (printf "%02x") . BS.unpack . sha256

tshow :: Int -> Text
tshow = T.pack . show
