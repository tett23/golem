{- | The rule ledger of the PDF/X-4 checker (golem-pdf ADR 0017): the
tables under docs/golem-pdf/x4-ledger/, read from their bytes. A rule
table has the eleven columns 識別子, 根拠, 種類, 字句の規則, 適用の条件,
合格の条件, 失敗の例, 実装の規則名, 状態, 正の行 and 備考; five tables hold
other rows: the decisions (decisions.tsv), the fixed limits (limits.tsv),
the spot-name patterns and process-colour words of the 6.4.3.4
recommendation, and the reference names of the ICC registry
(icc-registry-names.tsv, golem-pdf ADR 0021). The ledger keeps the SHA-256 of each table it was read
from, in the order of the file names.
-}
module Golem.Pdf.X4.Ledger
  ( Ledger (..),
    LedgerRule (..),
    RuleKind (..),
    RuleState (..),
    Reason (..),
    Limits (..),
    SpotPattern (..),
    checkerLimits,
    checkerRegistryNames,
    parseLedger,
    loadLedger,
  )
where

import Control.Monad (unless, when)
import Data.ByteString (ByteString)
import Data.ByteString qualified as BS
import Data.List (sort, sortOn)
import Data.Map.Strict qualified as Map
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Data.Text.Encoding.Error (lenientDecode)
import Golem.Pdf.Import (maxDecodedBytes, maxNesting, maxRevisions, maxXrefEntries)
import Golem.Pdf.Sha256 (sha256)
import Golem.Pdf.X4.Check (Reason (..), reasonText)
import System.Directory (listDirectory)
import System.FilePath (takeExtension, (</>))
import Text.Printf (printf)
import Text.Read (readMaybe)

-- | The kind of a row (golem-pdf ADR 0017, the column 種類).
data RuleKind = FileRule | Recommendation | ExternalRequirement | WriterDuty | ReaderDuty
  deriving stock (Eq, Ord, Show)

-- | The state of a row: closed in one of these (acceptance criterion A1).
data RuleState
  = Decided
  | -- | a rule that may not be decided, for this reason
    Undecidable !Reason
  | -- | a requirement outside the file (the three kinds outside the file)
    OutOfScope
  | -- | a row whose rule another row carries (D-086), or a row of a table that rule uses
    PointsTo !Text
  deriving stock (Eq, Ord, Show)

data LedgerRule = LedgerRule
  { ruleId :: !Text,
    ruleGround :: !Text,
    ruleKind :: !RuleKind,
    -- | the rule constrains the lexical form (direct or indirect objects, filters)
    ruleLexical :: !Bool,
    ruleApplies :: !Text,
    rulePass :: !Text,
    ruleFailure :: !Text,
    -- | the names of the preflight rules that implement it; empty when 未実装
    ruleImplementations :: ![Text],
    ruleState :: !RuleState,
    -- | the table the row is in, without .tsv
    ruleTable :: !Text
  }
  deriving stock (Eq, Show)

{- | The fixed limits of reading (golem-pdf ADR 0017). The ledger writes
them, and a ledger whose limits are not those of the checker is refused,
so that a caller cannot change them.
-}
data Limits = Limits
  { limitNesting :: !Int,
    limitRevisions :: !Int,
    limitXrefEntries :: !Int,
    limitDecodedBytes :: !Int,
    limitReferenceChain :: !Int
  }
  deriving stock (Eq, Show)

-- | A spot-colour name of a swatch book: a prefix, a number and one of the words after it.
data SpotPattern = SpotPattern
  { spotPatternId :: !Text,
    spotPrefix :: !Text,
    -- | the words after the number; the empty word when nothing may follow
    spotSuffixes :: ![Text]
  }
  deriving stock (Eq, Show)

data Ledger = Ledger
  { ledgerRules :: ![LedgerRule],
    ledgerLimits :: !Limits,
    ledgerSpotPatterns :: ![SpotPattern],
    -- | the process-colour names and their translations
    ledgerProcessWords :: ![Text],
    -- | each table and its SHA-256 in hexadecimal, by file name
    ledgerHashes :: ![(FilePath, Text)]
  }
  deriving stock (Eq, Show)

-- | The limits the reading of the checker uses (Golem.Pdf.Import, Golem.Pdf.X4.Check).
checkerLimits :: Limits
checkerLimits = Limits maxNesting maxRevisions maxXrefEntries maxDecodedBytes 128

{- | The reference names of the ICC characterization data registry that
the checker knows (golem-pdf ADR 0021): the names of icc-registry-names.tsv,
written by hand. A name not in it is undecided, never a violation.
-}
checkerRegistryNames :: [Text]
checkerRegistryNames = ["CGATS TR 001", "FOGRA39", "JC200103"]

ruleHeader :: [Text]
ruleHeader = ["識別子", "根拠", "種類", "字句の規則", "適用の条件", "合格の条件", "失敗の例", "実装の規則名", "状態", "正の行", "備考"]

otherTables :: [FilePath]
otherTables = ["decisions.tsv", "limits.tsv", "spot-name-patterns.tsv", "process-color-words.tsv", registryTable]

-- | The table of the reference names of the ICC registry (golem-pdf ADR 0021).
registryTable :: FilePath
registryTable = "icc-registry-names.tsv"

{- | Read the ledger from its tables, given as file names (without the
directory) and bytes. Every rule table must have the header and eleven
columns, and every identifier must be unique.
-}
parseLedger :: [(FilePath, ByteString)] -> Either Text Ledger
parseLedger files = do
  let sorted = sortOn fst files
      table name = maybe (Left (T.pack name <> " がありません")) Right (lookup name sorted)
      ruleTables = [f | f@(name, _) <- sorted, takeExtension name == ".tsv", name `notElem` otherTables]
  rules <- concat <$> traverse (uncurry ruleRows) ruleTables
  let ids = Map.fromListWith (+) [(ruleId r, 1 :: Int) | r <- rules]
  case [i | (i, n) <- Map.toList ids, n > 1] of
    [] -> pure ()
    dups -> Left ("識別子が二度以上あります: " <> T.intercalate "、" dups)
  limits <- table "limits.tsv" >>= parseLimits
  unless (limits == checkerLimits) (Left "台帳の上限が検査器の上限と違います")
  registryNames <- table registryTable >>= fmap (map head') . rows 2
  unless (sort registryNames == sort checkerRegistryNames) (Left "台帳の ICC の登録簿の参照名が検査器の一覧と違います")
  patterns <- table "spot-name-patterns.tsv" >>= fmap (map pattern) . rows 4
  words' <- table "process-color-words.tsv" >>= fmap (map head') . rows 3
  pure
    Ledger
      { ledgerRules = rules,
        ledgerLimits = limits,
        ledgerSpotPatterns = patterns,
        ledgerProcessWords = words',
        ledgerHashes = [(name, hex (sha256 bytes)) | (name, bytes) <- sorted, takeExtension name == ".tsv"]
      }
  where
    head' = \case
      (w : _) -> w
      [] -> ""
    pattern = \case
      [i, prefix, suffixes, _] -> SpotPattern i prefix [if s == "-" then "" else s | s <- T.splitOn "," suffixes]
      _ -> SpotPattern "" "" []
    hex = T.pack . concatMap (printf "%02x") . BS.unpack

-- | The rows of a table of n columns after its header.
rows :: Int -> ByteString -> Either Text [[Text]]
rows n bytes = case lines' bytes of
  [] -> Left "表が空です"
  (_ : body) -> traverse row body
  where
    row l =
      let cells = T.splitOn "\t" l
       in if length cells == n then Right cells else Left ("列の数が " <> T.pack (show n) <> " でない行があります: " <> l)

lines' :: ByteString -> [Text]
lines' = filter (not . T.null) . T.splitOn "\n" . TE.decodeUtf8With lenientDecode

ruleRows :: FilePath -> ByteString -> Either Text [LedgerRule]
ruleRows name bytes = case lines' bytes of
  (header : body) -> do
    when (T.splitOn "\t" header /= ruleHeader) (Left (T.pack name <> " の見出しが台帳の列でありません"))
    traverse rule body
  [] -> Left (T.pack name <> " が空です")
  where
    tableName = T.pack (takeWhile (/= '.') name)
    rule l = case T.splitOn "\t" l of
      [i, ground, kind, lexical, applies, passes, failure, implementation, state, target, _] -> do
        k <- kindOf kind
        s <- stateOf state target
        pure
          LedgerRule
            { ruleId = i,
              ruleGround = ground,
              ruleKind = k,
              ruleLexical = lexical == "はい",
              ruleApplies = applies,
              rulePass = passes,
              ruleFailure = failure,
              ruleImplementations = if implementation == "未実装" then [] else T.splitOn "," implementation,
              ruleState = s,
              ruleTable = tableName
            }
      _ -> Left (T.pack name <> " に列の数が 11 でない行があります: " <> T.take 40 l)
    kindOf = \case
      "ファイルの規則" -> Right FileRule
      "勧告" -> Right Recommendation
      "ファイル外の要件" -> Right ExternalRequirement
      "書き手の義務" -> Right WriterDuty
      "読み手の義務" -> Right ReaderDuty
      k -> Left ("種類がわかりません: " <> k)
    stateOf state target = case state of
      "確定" -> Right Decided
      "対象外" -> Right OutOfScope
      "参照" -> Right (PointsTo target)
      _
        | Just r <- T.stripPrefix "判定不能:" state,
          Just reason <- lookup r [(reasonText x, x) | x <- [minBound .. maxBound]] ->
            Right (Undecidable reason)
        | otherwise -> Left ("状態がわかりません: " <> state)

parseLimits :: ByteString -> Either Text Limits
parseLimits bytes = do
  body <- rows 4 bytes
  let value key = case [v | (k : v : _) <- body, k == key] of
        [v] | Just n <- readMaybe (T.unpack v) -> Right n
        _ -> Left ("上限の " <> key <> " がありません")
  Limits <$> value "入れ子の深さ" <*> value "版の数" <*> value "相互参照の項目" <*> value "展開するバイト数" <*> value "間接参照の連鎖"

-- | Read the ledger from a directory: every .tsv file in it.
loadLedger :: FilePath -> IO (Either Text Ledger)
loadLedger dir = do
  names <- filter ((== ".tsv") . takeExtension) <$> listDirectory dir
  files <- traverse (\n -> (n,) <$> BS.readFile (dir </> n)) names
  pure (parseLedger files)
