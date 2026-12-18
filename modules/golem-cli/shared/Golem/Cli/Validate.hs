-- | @golem validate pdf-x4@ (golem-cli ADR 0010).
module Golem.Cli.Validate
  ( ValidateFormat (..),
    ValidateOptions (..),
    validatePdfX4,
    validatePdfX4With,
  )
where

import Control.Exception (IOException, try)
import Data.Aeson qualified as J
import Data.ByteString (ByteString)
import Data.ByteString qualified as BS
import Data.ByteString.Lazy qualified as BL
import Data.Map.Strict qualified as Map
import Data.Maybe (fromMaybe)
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Data.Text.IO qualified as TIO
import Golem.Pdf (reasonText)
import Golem.Pdf.X4.Ledger (Ledger (..), Limits (..), Reason, embeddedLedger)
import Golem.Pdf.X4.Validate
  ( Advice (..),
    AdviceResult (..),
    Callers (..),
    Conclusion (..),
    FindingDetail (..),
    Outcome (..),
    RuleResult (..),
    Validation (..),
    readExternalProfile,
    validate,
  )
import Golem.Syntax (Diagnostic, FileId (..), Severity (..), SourceInfo (..), diagnostic, mkLineIndex, mkSpan, renderJson)
import Golem.Syntax qualified as S
import System.Directory (doesFileExist)
import System.Exit (ExitCode (..))
import System.IO (stderr)

data ValidateFormat = ValidateHuman | ValidateJson
  deriving stock (Eq, Show)

data ValidateOptions = ValidateOptions
  { voFile :: !FilePath,
    voExternalProfiles :: ![FilePath],
    voSpotNames :: ![FilePath],
    voSpotWords :: ![FilePath],
    voFormat :: !ValidateFormat
  }
  deriving stock (Eq, Show)

validatePdfX4 :: ValidateOptions -> IO ExitCode
validatePdfX4 opts = case embeddedLedger of
  Left err -> do
    TIO.hPutStrLn stderr ("golem validate pdf-x4: 台帳の読み込みに失敗しました: " <> err)
    pure (ExitFailure 1)
  Right ledger -> do
    (code, out, err) <- validatePdfX4With ledger opts
    unlessEmpty out TIO.putStr
    unlessEmpty err (TIO.hPutStr stderr)
    pure code
  where
    unlessEmpty t f
      | T.null t = pure ()
      | otherwise = f t

validatePdfX4With :: Ledger -> ValidateOptions -> IO (ExitCode, Text, Text)
validatePdfX4With ledger opts = do
  ePdf <- readBytes (voFile opts)
  eProfiles <- traverse readProfileArg (voExternalProfiles opts)
  eSpotNames <- traverse readListArg (voSpotNames opts)
  eSpotWords <- traverse readListArg (voSpotWords opts)
  case (ePdf, sequence eProfiles, sequence eSpotNames, sequence eSpotWords) of
    (Right pdfBytes, Right profiles, Right spotNamesList, Right spotWordsList) ->
      let callers = Callers (concat spotNamesList) (concat spotWordsList) profiles
          v = validate ledger callers pdfBytes
          code = case validationConclusion v of
            ConformsToFileRequirements -> ExitSuccess
            Nonconforming -> ExitFailure 1
            Undecided -> ExitFailure 1
          out = case voFormat opts of
            ValidateHuman -> renderHumanOutput v
            ValidateJson -> renderValidationJson v
       in pure (code, out, "")
    _ ->
      let firstErr =
            case ePdf of
              Left d -> [d]
              Right _ ->
                [d | Left d <- eProfiles]
                  <> [d | Left d <- eSpotNames]
                  <> [d | Left d <- eSpotWords]
       in pure (ExitFailure 1, "", renderErrs (take 1 firstErr))
  where
    renderErrs [] = ""
    renderErrs ds@((path, _) : _) =
      let sources = Map.singleton (FileId 0) (SourceInfo path (mkLineIndex ""))
       in case voFormat opts of
            ValidateHuman -> S.renderHuman sources (map snd ds)
            ValidateJson -> renderJson sources (map snd ds)

readBytes :: FilePath -> IO (Either (FilePath, Diagnostic) ByteString)
readBytes path = do
  exists <- doesFileExist path
  if not exists
    then pure (Left (path, mkDiag path "G03002" ("ファイルがありません: " <> T.pack path)))
    else do
      res <- try @IOException (BS.readFile path)
      case res of
        Left _ -> pure (Left (path, mkDiag path "G03341" ("ファイルを読めません: " <> T.pack path)))
        Right bytes -> pure (Right bytes)

readProfileArg :: FilePath -> IO (Either (FilePath, Diagnostic) ByteString)
readProfileArg path =
  readBytes path >>= \case
    Left err -> pure (Left err)
    Right bytes -> case readExternalProfile bytes of
      Left _ -> pure (Left (path, mkDiag path "G03343" ("外部のプロファイルを ICC プロファイルとして読めません: " <> T.pack path)))
      Right _ -> pure (Right bytes)

readListArg :: FilePath -> IO (Either (FilePath, Diagnostic) [Text])
readListArg path =
  readBytes path >>= \case
    Left err -> pure (Left err)
    Right bytes -> case TE.decodeUtf8' bytes of
      Left _ -> pure (Left (path, mkDiag path "G03342" ("一覧のファイルが UTF-8 ではありません: " <> T.pack path)))
      Right txt ->
        let stripCr t = fromMaybe t (T.stripSuffix "\r" t)
            items = filter (not . T.null) (map (T.strip . stripCr) (T.lines txt))
         in pure (Right items)

mkDiag :: FilePath -> Text -> Text -> Diagnostic
mkDiag _ code msg = diagnostic code Error (mkSpan (FileId 0) 0 0) msg

conclusionText :: Conclusion -> Text
conclusionText = \case
  ConformsToFileRequirements -> "ファイルの要件に適合"
  Nonconforming -> "不適合"
  Undecided -> "判定不能"

renderHumanOutput :: Validation -> Text
renderHumanOutput v =
  T.unlines $
    [conclusionText (validationConclusion v)]
      <> section "違反の規則:" (map formatRule violations)
      <> section "判定不能の規則:" (map formatRule undecided)
      <> section "勧告に沿わない点:" (map formatAdvice nonFollowing)
      <> section "ファイル外の要件:" [rid <> ": " <> desc | (rid, desc) <- validationExternal v]
      <> section "台帳の SHA-256:" [T.pack path <> ": " <> digest | (path, digest) <- validationLedgerHashes v]
  where
    violations = [r | r <- validationRules v, resultOutcome r == Violates]
    undecided = [r | r <- validationRules v, Undetermined _ <- [resultOutcome r]]
    nonFollowing = [a | a <- validationAdvice v, adviceOutcome a == DoesNotFollow]
    section _ [] = []
    section title xs = "" : title : xs
    formatRule r =
      let impls = if null (resultImplementations r) then "" else " [" <> T.intercalate ", " (resultImplementations r) <> "]"
          reasonPart = case resultOutcome r of
            Undetermined reason -> " (" <> reasonText reason <> ")"
            _ -> ""
          details = if null (resultFindings r) then "" else ": " <> T.intercalate "; " (resultFindings r)
       in "- " <> resultRule r <> impls <> reasonPart <> details
    formatAdvice a =
      let details = if null (adviceFindings a) then "" else ": " <> T.intercalate ", " (adviceFindings a)
       in "- " <> adviceRule a <> details

renderValidationJson :: Validation -> Text
renderValidationJson v =
  TE.decodeUtf8 (BL.toStrict (J.encode payload)) <> "\n"
  where
    payload =
      J.object
        [ "conclusion" J..= conclusionText (validationConclusion v),
          "rules" J..= map encodeRule (validationRules v),
          "recommendations" J..= map encodeAdvice (validationAdvice v),
          "externalRequirements" J..= [J.object ["id" J..= rid, "description" J..= desc] | (rid, desc) <- validationExternal v],
          "ledgerHashes" J..= [J.object ["path" J..= path, "sha256" J..= digest] | (path, digest) <- validationLedgerHashes v],
          "limits" J..= encodeLimits (validationLimits v)
        ]
    encodeRule r =
      J.object $
        [ "id" J..= resultRule r,
          "implementations" J..= resultImplementations r,
          "outcome" J..= outcomeLabel (resultOutcome r),
          "findings" J..= map encodeDetail (resultDetails r)
        ]
          <> maybe [] (\reason -> ["reason" J..= reasonText reason]) (outcomeReason (resultOutcome r))
    encodeDetail d =
      J.object
        [ "message" J..= findingDetailMessage d,
          "object" J..= findingDetailObject d,
          "page" J..= findingDetailPage d
        ]
    encodeAdvice a =
      J.object $
        [ "id" J..= adviceRule a,
          "implementations" J..= adviceImplementations a,
          "outcome" J..= adviceLabel (adviceOutcome a),
          "findings" J..= adviceFindings a
        ]
          <> case adviceOutcome a of
            AdviceUndetermined reason -> ["reason" J..= reasonText reason]
            _ -> []
    encodeLimits l =
      J.object
        [ "maxNesting" J..= limitNesting l,
          "maxRevisions" J..= limitRevisions l,
          "maxXrefEntries" J..= limitXrefEntries l,
          "maxDecodedBytes" J..= limitDecodedBytes l,
          "maxChainLength" J..= limitReferenceChain l
        ]
    outcomeLabel :: Outcome -> Text
    outcomeLabel = \case
      Conforms -> "適合"
      Violates -> "違反"
      NotApplicable -> "非該当"
      Undetermined _ -> "判定不能"
    outcomeReason :: Outcome -> Maybe Reason
    outcomeReason = \case
      Undetermined r -> Just r
      _ -> Nothing
    adviceLabel :: Advice -> Text
    adviceLabel = \case
      Follows -> "勧告に沿う"
      DoesNotFollow -> "勧告に沿わない"
      AdviceNotApplicable -> "非該当"
      AdviceUndetermined _ -> "判定不能"
