{- | The tables in the evaluation of a file (golem-eval ADR 0004, root ADR
0497).
-}
module Golem.Eval.File.Table
  ( TableFormat (..),
    CellReading (..),
    AlignError (..),
    parseCsv,
    parseTsv,
    TableError (..),
    TableLimit (..),
    tableDiagnostic,
    tableMaxBytes,
    tableMaxRows,
    tableMaxCells,
    csvTable,
    tableCallDiagnostic,
    tableLiteralDiagnostics,
    listingPath,
    listingLineRanges,
    asset,
    writtenAssetPathDiagnostic,
    listing,
  )
where

import Control.Applicative ((<|>))
import Control.Monad (unless)
import Data.Bifunctor qualified as Bi
import Data.List (intercalate)
import Data.Map.Strict qualified as Map
import Data.Maybe (fromMaybe, isNothing, listToMaybe)
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Array qualified as TA
import Data.Text.Internal qualified as TI
import Data.Text.Unsafe (lengthWord8)
import Golem.Doc.IR
import Golem.Eval.Builtin (CellReading (..), TableFormat (..), TableKeywords (..), acceptsPositionals, blockSignature, signaturePositionals, tableReadingKeywords)
import Golem.Eval.File.Code
import Golem.Eval.File.Context
import Golem.Eval.File.Inline
import Golem.Eval.Value (BuiltinChoice (TableFormatChoice))
import Golem.Parser.AST qualified as A
import Golem.Parser.Conflict (codeConflict)
import Golem.Parser.Read (checkTableText)
import Golem.Project.Paths (PathError (..), normalizeRelative, pathErrorMessage)
import Golem.Syntax
import Golem.Syntax.Conflict (ConflictRegion (..), conflictRegions)
import Golem.Syntax.Text (tshow)

{- | @table: a table of a CSV or a TSV file. The path is the first argument;
src= is G02252, and two paths are G02130 (ADR 0343).
The arguments are checked before the file is read: format= (G02080),
align= (G02081) and cells= (G02084); the number of align= values
(G02172, root ADR 0547) is
checked against the header row.
-}
csvTable :: EvalContext -> SrcSpan -> [A.Located A.Argument] -> M [Block]
csvTable ctx sp args
  | Just d <- tableCallDiagnostic sp args, diagCode d /= DiagnosticCode "G02034" = report d >> pure []
  | otherwise = csvTableValid ctx tableReadingKeywords sp args

-- | The path structure, independently of the format and alignment.
tableCallDiagnostic :: SrcSpan -> [A.Located A.Argument] -> Maybe Diagnostic
tableCallDiagnostic sp args
  | Just asp <- listToMaybe legacy,
    null positional =
      bad "G02252" asp "@table の src= は使えません。パスを最初の引数に移します"
  | null positional = bad "G02034" sp "@table にはファイルのパスが必要です"
  | not (null legacy) || not validCount = bad "G02130" sp "@table にはファイルのパスを一つ書きます"
  | otherwise = Nothing
  where
    positional = [() | A.Located _ (A.Positional _) <- args]
    legacy = [asp | A.Located asp (A.Keyword (A.Located _ "src") _) <- args]
    validCount = maybe False (\sig -> acceptsPositionals (signaturePositionals sig) (length positional)) (blockSignature "table")
    bad code site = Just . diagnostic code Error site

-- | Check each written table option independently of the path and the other options.
tableLiteralDiagnostics :: TableKeywords -> [A.Located A.Argument] -> [Diagnostic]
tableLiteralDiagnostics reading = concatMap writtenDiagnostic
  where
    writtenDiagnostic (A.Located sp (A.Keyword (A.Located _ key) value))
      | Just t <- nameArg value,
        key == tableFormatKey reading,
        isNothing (writtenChoice value),
        Left d <- tableFormatArg reading sp t =
          [d]
      | Just t <- nameArg value,
        key == tableCellsKey reading =
          maybe [] pure (tableCellsDiagnostic reading sp t)
    writtenDiagnostic _ = []

csvTableValid :: EvalContext -> TableKeywords -> SrcSpan -> [A.Located A.Argument] -> M [Block]
csvTableValid ctx reading sp args = do
  kw <- keywords ctx args
  let arg k = listToMaybe [(asp, v) | A.Located asp (A.Keyword (A.Located _ k') v) <- args, k' == k]
      paths = [argText v | A.Located _ (A.Positional v) <- args] <> maybe [] (pure . argText) (lookup "src" kw)
      src = listToMaybe paths
      typedFormat (TableFormatChoice value) = Just value
      typedFormat _ = Nothing
  format <- case arg (tableFormatKey reading) of
    Nothing -> pure (Just (tableFormatOfPath (fromMaybe "" src)))
    Just (asp, v) ->
      choiceArgument ctx sp (A.Located asp v) (tableFormatArg reading asp) typedFormat
        >>= either (\d -> report d >> pure Nothing) (pure . Just)
  align <- case arg "align" of
    Nothing -> pure (Just Nothing)
    Just (asp, v) -> case maybe (Left (AlignBadValue "[= ...]")) tableAlign (nameArg v) of
      Left (AlignBadValue bad) -> err "G02081" asp ("align の値は left、center、right、default のどれかです: " <> bad) >> pure Nothing
      Right al -> pure (Just (Just (asp, al)))
  let cellProblem = arg (tableCellsKey reading) >>= \(asp, v) -> tableCellsDiagnostic reading asp (argText v)
  mapM_ report cellProblem
  case paths of
    [] -> mapM_ report (tableCallDiagnostic sp args) >> pure []
    _ : _ : _ -> mapM_ report (tableCallDiagnostic sp args) >> pure []
    [path] -> case (format, align) of
      (Just fmt, Just al)
        | isNothing cellProblem ->
            let readTable =
                  asset ctx sp path >>= \case
                    Just (AssetText fid content) ->
                      let (rows, cell) = case fmt of
                            TableCsv -> (parseCsv fid content, csvCell sp)
                            -- an empty cell of a TSV has no inlines, as in a | table
                            TableTsv -> (parseTsv fid content, \t -> [Text sp t | not (T.null t)])
                       in case rows of
                            Left e -> report (tableDiagnostic sp path e) >> pure TableRejectedAsset
                            Right [] -> pure TableRejectedAsset
                            Right (h : body) -> case al of
                              Nothing -> pure (TableParsed (table (map (const AlignDefault) h) cell h body))
                              Just (_, [a]) -> pure (TableParsed (table (map (const a) h) cell h body))
                              Just (asp, as)
                                | length as == length h -> pure (TableParsed (table as cell h body))
                                | otherwise -> err "G02172" asp ("align の値の数が表の列の数と違います（列は " <> tshow (length h) <> "、align は " <> tshow (length as) <> "）") >> pure TableRejectedAsset
                    Just (AssetTableUnreadable _ _) -> pure TableRejectedAsset
                    Just (AssetTableTooLarge n _) -> report (tableDiagnostic sp path (TableOverLimit (OverBytes n))) >> pure TableRejectedAsset
                    Just AssetPresent -> missing sp path >> pure TableRejectedAsset
                    Just (AssetInvalid _) -> pure TableRejectedAsset
                    Nothing -> case Map.lookup (T.unpack path) (ctxAssets ctx) of
                      Nothing -> pure TableAbsent
                      Just (AssetInvalid Missing) -> pure TableAbsent
                      Just _ -> pure TableRejectedAsset
             in case ctxBuiltinTable ctx of
                  Just bundled -> bundled sp readTable
                  Nothing ->
                    readTable >>= \case
                      TableParsed t -> pure [block sp (TableBlock t)]
                      TableAbsent -> pure []
                      TableRejectedAsset -> pure []
      _ -> pure []
  where
    table as cell h body = plainTable as (map cell h) (map (map cell) body)

-- | Why a table file gives no table.
data TableError
  = -- | G02082, G02083, G02085 or G02154, in the file
    TableInvalid !Diagnostic
  | -- | G02088 (docs/adr ADR 0043)
    TableOverLimit !TableLimit
  deriving stock (Eq, Show)

-- | The limit a table file goes over (docs/adr ADR 0043).
data TableLimit
  = -- | the size of the file, in bytes
    OverBytes !Integer
  | -- | the row that goes over the number of rows, counted from 1 with the header row
    OverRows !Int
  | -- | the row whose cells go over the number of cells, counted from 1
    OverCells !Int
  deriving stock (Eq, Show)

-- | The size of a table file, in bytes, at most 16 MiB (docs/adr ADR 0043).
tableMaxBytes :: Int
tableMaxBytes = 2 ^ (24 :: Int)

-- | The rows of a table file, the header row included (docs/adr ADR 0043).
tableMaxRows :: Int
tableMaxRows = 10000

-- | The cells of a row of a table file (docs/adr ADR 0043).
tableMaxCells :: Int
tableMaxCells = 256

{- | The diagnostic of a table error: one in the file as it is, G02088 at
the @table block, with the path as written.
-}
tableDiagnostic :: SrcSpan -> Text -> TableError -> Diagnostic
tableDiagnostic sp path = \case
  TableInvalid d -> d
  TableOverLimit l -> diagnostic "G02088" Error sp ("表のファイルが" <> what l <> ": " <> path <> "（" <> detail l <> "）")
  where
    what = \case
      OverBytes _ -> "大きさの上限を超えます"
      OverRows _ -> "行の数の上限を超えます"
      OverCells _ -> "セルの数の上限を超えます"
    detail = \case
      OverBytes n -> tshow n <> " バイト、上限は " <> tshow tableMaxBytes <> " バイト"
      OverRows r -> tshow r <> " 行目、上限は " <> tshow tableMaxRows <> " 行"
      OverCells r -> tshow r <> " 行目、上限は 1 行に " <> tshow tableMaxCells <> " 個"

{- | The format of a table file (golem-eval ADR 0004).
| A value of align= that is not an alignment, as written (G02081).
-}
newtype AlignError = AlignBadValue Text
  deriving stock (Eq, Show)

-- | A file ending in .tsv defaults to TSV, and any other file to CSV.
tableFormatOfPath :: Text -> TableFormat
tableFormatOfPath path
  | ".tsv" `T.isSuffixOf` T.toLower path = TableTsv
  | otherwise = TableCsv

tableFormatArg :: TableKeywords -> SrcSpan -> Text -> Either Diagnostic TableFormat
tableFormatArg reading sp t =
  maybe (Left (diagnostic "G02080" Error sp ("format は csv か tsv です: " <> t))) Right (lookup t (tableFormats reading))

tableCellsDiagnostic :: TableKeywords -> SrcSpan -> Text -> Maybe Diagnostic
tableCellsDiagnostic reading sp t = case lookup t (tableCellReadings reading) of
  Just CellsText -> Nothing
  Just CellsMarkup -> Just (diagnostic "G02084" Error sp "cells=markup はまだ実装していません")
  Nothing -> Just (diagnostic "G02084" Error sp ("cells は text です: " <> t))

{- | The alignments of align=, by column, separated by commas, with the
spaces around each value removed. One value is for every column; the
caller repeats it.
-}
tableAlign :: Text -> Either AlignError [Alignment]
tableAlign t = maybe (Left (AlignBadValue t)) Right (mapM (one . T.strip) (T.splitOn "," t))
  where
    one = \case
      "left" -> Just AlignLeft
      "center" -> Just AlignCenter
      "right" -> Just AlignRight
      "default" -> Just AlignDefault
      _ -> Nothing

{- | A TSV file as rows of cells (IANA text/tab-separated-values): LF or
CRLF ends a line, one line end at the end of the file is dropped, tabs
separate the cells and nothing else is special. Left is G02085 (an empty
file), G02154 (a row with another number of cells than the header), G02082, or
a limit the file goes over (docs/adr ADR 0043).
-}
parseTsv :: FileId -> Text -> Either TableError [[Text]]
parseTsv fid t0 = do
  withinBytes t0
  Bi.first TableInvalid (noLoneCr fid t0)
  let (base, t) = skipBom t0
      body = fromMaybe t (T.stripSuffix "\r\n" t <|> T.stripSuffix "\n" t)
  tableFileRows fid "TSV" (if T.null body then [] else tsvLines base (T.split (== '\n') body))
  where
    tsvLines _ [] = []
    tsvLines !off (l : ls) =
      let content = fromMaybe l (T.stripSuffix "\r" l)
       in Right (off, off + byteLen content, take (tableMaxCells + 1) (T.split (== '\t') content)) : tsvLines (off + byteLen l + 1) ls

{- | The inlines of a cell of a CSV file (root ADR 0636): a line break in
quotes is a 'LineBreak'; the line breaks at the start and the end of the
cell are dropped, and a run of them is one, without a diagnostic.
-}
csvCell :: SrcSpan -> Text -> [Inline]
csvCell sp t
  | T.any (== '\n') t = intercalate [LineBreak sp] [[Text sp l] | l <- T.split (== '\n') t, not (T.null l)]
  | otherwise = [Text sp t]

{- | A CSV file as rows of cells (RFC 4180): comma-separated, double-quoted
fields with "" escapes, LF or CRLF ending a record; CRLF in quotes is LF
in the cell, and empty lines are dropped. Left is G02085, G02154, G02082, G02083
(a quote not closed), or a limit the file goes over (docs/adr ADR 0043).
The file is read as Text, a record at a time, by its UTF-8 bytes; a cell
is a slice of the file unless it has quotes or CRLF to undo.
-}
parseCsv :: FileId -> Text -> Either TableError [[Text]]
parseCsv fid t0@(TI.Text arr off0 len) = do
  withinBytes t0
  Bi.first TableInvalid (noLoneCr fid t0)
  tableFileRows fid "CSV" (filter (either (const True) (\(_, _, cs) -> cs /= [""])) (records (off0 + fst (skipBom t0))))
  where
    -- the bytes of the file are indexed in the array of the text; the special
    -- characters are ASCII, which no other character's UTF-8 bytes contain
    end = off0 + len
    byte = TA.unsafeIndex arr
    pos i = i - off0
    slice i j = TI.text arr i (j - i)
    isStop w = w == 0x2C || w == 0x0A || w == 0x0D
    records i
      | i >= end = []
      | otherwise = record i i (0 :: Int) []
    -- the cells of the record that starts at @start@; the record stops at the
    -- cell over the limit, which 'tableFileRows' reports, and nothing after it is read
    record !start !i !n acc = case field i of
      Left d -> [Left d]
      Right (cell, e)
        | n + 1 > tableMaxCells -> [row e]
        | e < end && byte e == 0x2C -> record start (e + 1) (n + 1) acc'
        | e < end && byte e == 0x0A -> row e : records (e + 1)
        | e + 1 < end && byte e == 0x0D -> row e : records (e + 2)
        | otherwise -> [row e]
        where
          acc' = cell : acc
          row e' = Right (pos start, pos e', reverse acc')
    -- a field from @i@, and where it ends
    field !i
      | i < end && byte i == 0x22 = quoted i (i + 1) False
      | otherwise = let e = plain i in Right (slice i e, e)
    plain !i
      | i < end && not (isStop (byte i)) = plain (i + 1)
      | otherwise = i
    -- the closing quote; doubled quotes and CRLF are undone only when there are any
    quoted !open !i !undo
      | i >= end = Left (diagnostic "G02083" Error (mkSpan fid (pos open) (pos open + 1)) "CSV の引用符が閉じていません")
      | byte i == 0x22 && i + 1 < end && byte (i + 1) == 0x22 = quoted open (i + 2) True
      | byte i == 0x22 =
          let e = plain (i + 1)
              inner = slice (open + 1) i
              inner' = if undo then T.replace "\r\n" "\n" (T.replace "\"\"" "\"" inner) else inner
           in Right (if e == i + 1 then inner' else inner' <> slice (i + 1) e, e)
      | byte i == 0x0D = quoted open (i + 1) True
      | otherwise = quoted open (i + 1) undo

{- | The rows of a table file with their spans, as a table, read in order
and no further than the first error: a row over 'tableMaxRows' or with
cells over 'tableMaxCells' (G02088, docs/adr ADR 0043), a reading error
(G02083), or a row whose cells differ in number from the header's (G02154);
G02085 also for no rows.
-}
tableFileRows :: FileId -> Text -> [Either Diagnostic (Int, Int, [Text])] -> Either TableError [[Text]]
tableFileRows fid name = \case
  [] -> Left (TableInvalid (diagnostic "G02085" Error (mkSpan fid 0 0) (name <> " が空です")))
  r0 : rest -> do
    (_, _, h) <- Bi.first TableInvalid r0
    withinCells 1 h
    (h :) <$> go 2 h rest
  where
    go :: Int -> [Text] -> [Either Diagnostic (Int, Int, [Text])] -> Either TableError [[Text]]
    go _ _ [] = Right []
    go n h (r : rs)
      | n > tableMaxRows = Left (TableOverLimit (OverRows n))
      | otherwise = do
          (s, e, cs) <- Bi.first TableInvalid r
          withinCells n cs
          unless (length cs == length h) $
            Left (TableInvalid (diagnostic "G02154" Error (mkSpan fid s e) (name <> " の行のセルの数が見出しの行と違います（見出しの行は " <> count h <> "、この行は " <> count cs <> "）")))
          (cs :) <$> go (n + 1) h rs
    withinCells n cs = unless (length cs <= tableMaxCells) (Left (TableOverLimit (OverCells n)))
    count = T.pack . show . length

-- | G02088 for a file over 'tableMaxBytes' (docs/adr ADR 0043).
withinBytes :: Text -> Either TableError ()
withinBytes t = unless (byteLen t <= tableMaxBytes) (Left (TableOverLimit (OverBytes (toInteger (byteLen t)))))

{- | G02082 for a lone CR, or G01104 for a conflict of Git, as the reading
stage of a table file reports them.
-}
noLoneCr :: FileId -> Text -> Either Diagnostic ()
noLoneCr fid t = maybe (Right ()) Left (listToMaybe (checkTableText fid t))

-- | A BOM at the start is skipped; positions still count its 3 bytes.
skipBom :: Text -> (Int, Text)
skipBom t = maybe (0, t) (3,) (T.stripPrefix "\xFEFF" t)

-- | The length of a text in UTF-8, in constant time.
byteLen :: Text -> Int
byteLen = lengthWord8

-- | The text of a file read as text, for a listing.
assetContent :: Asset -> Maybe Text
assetContent = \case
  AssetText _ t -> Just t
  AssetTableUnreadable _ t -> Just t
  AssetTableTooLarge _ t -> t
  _ -> Nothing

{- | The file a path refers to. A path that cannot be used is reported, and
gives nothing.
-}
asset :: EvalContext -> SrcSpan -> Text -> M (Maybe Asset)
asset ctx sp p = case Map.lookup (T.unpack p) (ctxAssets ctx) of
  Nothing -> missing sp p >> pure Nothing
  Just (AssetInvalid Missing) -> missing sp p >> pure Nothing
  -- G02060: a path that cannot be used, worded as G03003 (golem-eval ADR 0003)
  Just (AssetInvalid e) -> report (assetPathDiagnostic sp p e) >> pure Nothing
  Just a -> pure (Just a)

assetPathDiagnostic :: SrcSpan -> Text -> PathError -> Diagnostic
assetPathDiagnostic sp p cause = diagnostic "G02060" Error sp (T.pack (pathErrorMessage cause) <> ": " <> p)

-- | The project-relative path rules that can be checked without opening the file.
writtenAssetPathDiagnostic :: SrcSpan -> Text -> Maybe Diagnostic
writtenAssetPathDiagnostic sp p = case normalizeRelative (T.unpack p) of
  Left cause -> Just (assetPathDiagnostic sp p cause)
  Right _ -> Nothing

-- | G02033: a file that is not there.
missing :: SrcSpan -> Text -> M ()
missing sp p = err "G02033" sp ("ファイルがありません: " <> p)

listing :: EvalContext -> SrcSpan -> [A.Located A.Argument] -> M [Block]
listing ctx sp args =
  if not (null duplicates)
    then do
      mapM_ (\(asp, k) -> err "G02077" asp ("同じキーを二度書いています: " <> k)) duplicates
      pure []
    else case listingPath sp args of
      Left d -> report d >> pure []
      Right p -> listingSource p
  where
    duplicates = [(asp, k) | (asp, k) <- repeatedKeys args, k == "src"]
    listingSource p =
      asset ctx sp p >>= \case
        Just found | Just content <- assetContent found -> do
          let ls = T.lines content
              numberedLines = zip [1 :: Int ..] ls
              -- the arguments of a code block, and lang (golem-driver ADR 0023)
              codeArgsOf = [a | a@(A.Located _ (A.Keyword (A.Located _ k) _)) <- args, k `notElem` ["src", "lines"]]
              code selected = do
                ca <- codeArgs ctx sp ["lang"] codeArgsOf
                unless (caConflictExample ca) $ mapM_ report (listedConflicts sp found content (map fst selected))
                -- the lines of a file are not in the source (docs/adr/0218)
                c <- codeOf sp ca (Just (map (toInteger . fst) selected)) (caLang ca) False [(sp, x) | (_, x) <- selected]
                pure [block sp (CodeBlock c)]
          -- the diagnostics of lines= are at the argument (docs/adr ADR 0113)
          let linesValue = keywordAt "lines" args
              lsp = maybe sp A.locSpan linesValue
          linesArg <- traverse (listingLineRanges ctx) linesValue
          case linesArg of
            Nothing -> code numberedLines
            Just Nothing -> pure []
            Just (Just (r, rs)) -> case rs of
              _
                | all (\(LineRange a b) -> a >= 1 && b <= fromIntegral (length ls)) rs ->
                    code (concatMap (\(LineRange a b) -> take (fromIntegral (b - a + 1)) (drop (fromIntegral (a - 1)) numberedLines)) rs)
              _ -> err "G02037" lsp ("@listing の lines の範囲がファイルの行（1〜" <> tshow (length ls) <> "）を外れています: " <> r) >> pure []
        Just _ -> missing sp p >> pure []
        Nothing -> pure []

{- | G01105 for each conflict of Git in a file that shares a line with those a
listing takes, counted from 1 (root ADR 0853): in the file, with the listing
as a related position. A file too large to be a table has no positions, and
its conflicts are at the listing.
-}
listedConflicts :: SrcSpan -> Asset -> Text -> [Int] -> [Diagnostic]
listedConflicts sp found content taken =
  [ case found of
      AssetText fid _ -> inFile fid region
      AssetTableUnreadable fid _ -> inFile fid region
      _ -> (codeConflict (spanFile sp) region) {diagSpan = sp, diagRelated = []}
  | region <- conflictRegions content,
    any (\n -> crOpenLine region < n && n <= crCloseLine region + 1) taken
  ]
  where
    inFile fid region =
      let d = codeConflict fid region
       in d {diagRelated = diagRelated d <> [(sp, "この @listing が取り込んでいます")]}

-- | Validate the line range in a listing, independently of the source file.
listingLineRanges :: EvalContext -> A.Located A.ArgValue -> M (Maybe (Text, [LineRange]))
listingLineRanges ctx (A.Located at v) = lineRanges ctx "@listing の lines" at v

{- | Structural checks for the path argument, shared by the static pass
and evaluation of @listing after its spreads have been evaluated.
-}
listingPath :: SrcSpan -> [A.Located A.Argument] -> Either Diagnostic Text
listingPath sp args = case (paths, legacy) of
  (first : second : _, _) -> two first second
  (first : _, old : _) -> two first old
  ([], old : _) -> bad "G02250" (fst old) "@listing の src= は使えません。パスを最初の引数に移します"
  ([], []) -> bad "G02036" sp "@listing にはファイルのパスが必要です"
  ([(_, path)], []) -> Right path
  where
    paths = [(asp, argText v) | A.Located asp (A.Positional v) <- args]
    legacy = [(asp, argText v) | A.Located asp (A.Keyword (A.Located _ "src") v) <- args]
    bad code site = Left . diagnostic code Error site
    two first second = bad "G02253" (fst second) ("@listing のパスを二つ書いています: " <> snd first <> "、" <> snd second <> "。採用する一方だけを位置引数に残します")
