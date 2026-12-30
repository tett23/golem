-- | The reading stage before parsing (golem-parser ADR 0002, ADR 0009, root ADR 0685).
module Golem.Parser.Read
  ( readSource,
    checkText,
    ReadFailure (..),
    readSourceFile,
    readTomlFile,
    readInfo,
    readTableSource,
    checkTableText,
  )
where

import Data.ByteString (ByteString)
import Data.ByteString qualified as BS
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding (decodeUtf8', decodeUtf8Lenient)
import Data.Text.Unsafe (lengthWord8)
import Golem.Parser.Conflict (textConflict)
import Golem.Syntax
import Golem.Syntax.Conflict (conflictRegions)
import Golem.Syntax.Read (bomDiagnostic, invalidOffset, readSourceBytes)

{- | A failure of the reading stage ('readSource'). The file that failed is
in the table too, with its line index, so that the diagnostics show where
they point (golem-parser ADR 0009).
-}
data ReadFailure = ReadFailure
  { rfDiagnostics :: ![Diagnostic],
    rfSources :: !(Map FileId SourceInfo)
  }

{- | Rejects a BOM at the start, invalid UTF-8 and a CR not before an LF
(a bare CR), in this order; only the first that applies is reported. LF
and CRLF both end a line of a manuscript (root ADR 0685).
-}
readSource :: FileId -> ByteString -> Either [Diagnostic] Text
readSource fid bs
  | "\xEF\xBB\xBF" `BS.isPrefixOf` bs = Left [bomDiagnostic fid]
  | otherwise = case decodeUtf8' bs of
      Left _ -> Left [invalidDiagnostic fid bs]
      Right t -> case checkText fid t of
        [] -> Right t
        ds -> Left ds

-- | G01001 at the first byte that is not UTF-8.
invalidDiagnostic :: FileId -> ByteString -> Diagnostic
invalidDiagnostic fid bs =
  let bad = invalidOffset bs
   in diagnostic "G01001" Error (mkSpan fid bad (bad + 1)) "UTF-8 として不正なバイト列があります"

{- | The reading stage of a table file, a CSV or a TSV (golem-eval ADR
0004): invalid UTF-8 is G01001, as in a source file; a BOM at the start is
not an error, and stays in the text (the table readers skip it, and count
its bytes); a CR not before an LF is G02082. CRLF is not an error.
-}
readTableSource :: FileId -> ByteString -> Either [Diagnostic] Text
readTableSource fid bs = case decodeUtf8' bs of
  Left _ -> Left [invalidDiagnostic fid bs]
  Right t -> case checkTableText fid t of
    [] -> Right t
    ds -> Left ds

{- | The check of 'readTableSource' left after decoding: the first CR that
is not before an LF, G02082 (golem-eval ADR 0004), or without one the
conflicts Git left, G01104 each (root ADR 0853): no row is counted among them.
-}
checkTableText :: FileId -> Text -> [Diagnostic]
checkTableText fid t = case bareCr t of
  Just i -> [diagnostic "G02082" Error (mkSpan fid i (i + 1)) "単独の CR があります。表のファイルの改行は LF か CRLF に限ります"]
  Nothing -> map (textConflict fid) (conflictRegions t)

-- | The byte offset of the first CR that is not before an LF.
bareCr :: Text -> Maybe Int
bareCr = go 0
  where
    go !off t = case T.break (== '\r') t of
      (pre, rest) -> case T.uncons rest of
        Nothing -> Nothing
        Just (_, r) -> case T.uncons r of
          Just ('\n', r') -> go (off + lengthWord8 pre + 2) r'
          _ -> Just (off + lengthWord8 pre)

{- | 'readSource' for the file at @path@: on failure, the diagnostics and
the file's entry in the source table.
-}
readSourceFile :: FileId -> FilePath -> ByteString -> Either ReadFailure Text
readSourceFile = readFileWith readSource

{- | The reading stage of manifest.toml and style.toml: a BOM at the start,
invalid UTF-8 and any CR, CRLF too, in this order (golem-syntax's
'readSourceBytes', golem-parser ADR 0009); CRLF of a manuscript does not
change it (root ADR 0685). golem fmt does not format TOML files, so
G01003 on them carries no fix (root ADR 0713).
-}
readTomlFile :: FileId -> FilePath -> ByteString -> Either ReadFailure Text
readTomlFile fid path bs = case readFileWith readSourceBytes fid path bs of
  Left (ReadFailure ds infos) -> Left (ReadFailure (map (\d -> d {diagFixes = []}) ds) infos)
  Right t -> Right t

readFileWith :: (FileId -> ByteString -> Either [Diagnostic] Text) -> FileId -> FilePath -> ByteString -> Either ReadFailure Text
readFileWith reader fid path bs = case reader fid bs of
  Left ds -> Left (ReadFailure ds (Map.singleton fid (readInfo path bs)))
  Right t -> Right t

{- | What the renderers need of a file that may not have passed the reading
stage: its line index over the bytes decoded leniently (an invalid byte
becomes U+FFFD, so positions after it shift).
-}
readInfo :: FilePath -> ByteString -> SourceInfo
readInfo path = SourceInfo path . mkLineIndex . decodeUtf8Lenient

{- | The checks of 'readSource' left after decoding: a BOM (U+FEFF at the
start), then the first bare CR, G01003 (root ADR 0685). At most one
diagnostic.
-}
checkText :: FileId -> Text -> [Diagnostic]
checkText fid t
  | "\xFEFF" `T.isPrefixOf` t = [bomDiagnostic fid]
  | otherwise =
      [ (diagnostic "G01003" Error (mkSpan fid i (i + 1)) "単独の CR があります。原稿の改行は LF か CRLF に限ります")
          { diagFixes = [Fix "golem fmt で LF に直す" []]
          }
      | Just i <- [bareCr t]
      ]
