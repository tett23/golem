{- | regex-matches-v1 (root ADR 0661): the matches of the regex styles of
an evaluated book as the evaluation decided them, for the tools that try
a setting before it is written. The caller evaluates the book with the
settings and the manuscripts it tries, and gives the inputs of root ADR
0663 with those contents.
-}
module Golem.Driver.RegexMatches
  ( RegexMatches (..),
    MatchCandidate (..),
    MatchSpan (..),
    regexMatchesV1,
    inputsSha256,
  )
where

import Data.Bits (shiftR)
import Data.ByteString (ByteString)
import Data.ByteString qualified as BS
import Data.ByteString.Builder qualified as B
import Data.ByteString.Lazy qualified as BL
import Data.Map.Strict qualified as Map
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Golem.Eval.File.Context (EvalResult (..))
import Golem.Eval.RegexStyle (RegexCandidate (..))
import Golem.Evaluate (Evaluated (..))
import Golem.Project (Project (..), SourceFile (..))
import Golem.Syntax (Diagnostic, FileId, SrcSpan (..))
import Golem.Syntax.Sha256 (sha256)
import System.FilePath (splitDirectories)

-- | What regex-matches-v1 returns: the SHA-256 of the inputs, the diagnostics and the matches.
data RegexMatches = RegexMatches
  { rmInputSha256 :: !Text,
    rmDiagnostics :: ![Diagnostic],
    rmCandidates :: ![MatchCandidate]
  }
  deriving stock (Eq, Show)

{- | A match: the index of its regex style from 0, its paragraph (the
manuscript and the number of the paragraph among those matched in it,
from 0), the UTF-8 bytes [start, end) of the manuscripts of its
characters, whether its character style is laid on it, whether it is in a
box, the width of the box of its regex style in em, why, and the regex
style whose box took its place.
-}
data MatchCandidate = MatchCandidate
  { mcRule :: !Int,
    mcParagraph :: !Text,
    mcSpans :: ![MatchSpan],
    mcStyled :: !Bool,
    mcBoxed :: !Bool,
    mcWidthEm :: !(Maybe Rational),
    mcReason :: !Text,
    mcConflict :: !(Maybe Int)
  }
  deriving stock (Eq, Show)

-- | A range of UTF-8 bytes of a manuscript, by its path in the project with slashes.
data MatchSpan = MatchSpan
  { msFile :: !Text,
    msStart :: !Int,
    msEnd :: !Int
  }
  deriving stock (Eq, Show)

{- | The matches of an evaluated book in the order of its manuscripts,
of the paragraphs of each, of their starts and of their regex styles,
with the diagnostics of the evaluation and the SHA-256 of the inputs.
-}
regexMatchesV1 :: [(Text, ByteString)] -> Evaluated -> RegexMatches
regexMatchesV1 inputs e =
  RegexMatches (inputsSha256 inputs) (evDiagnostics e) $
    [ MatchCandidate (rcRule c) (name fid <> "#" <> T.pack (show k)) [MatchSpan (name (spanFile s)) (spanStart s) (spanEnd s) | s <- rcSpans c] (rcStyled c) (rcBoxed c) (rcWidth c) (rcReason c) (rcConflict c)
    | (fid, r) <- Map.toList (evResults e),
      (k, cs) <- zip [0 :: Int ..] (erRegexMatches r),
      c <- cs
    ]
  where
    names = Map.map (T.intercalate "/" . map T.pack . splitDirectories . sfPath) (projectSources (evProject e))
    name :: FileId -> Text
    name fid = Map.findWithDefault "" fid names

{- | The SHA-256 of a list of inputs, in lower-case hexadecimal: for each
in the order of the list, the length of the UTF-8 of its name as a
64-bit big-endian integer, the name and the 32 bytes of the SHA-256 of
its content.
-}
inputsSha256 :: [(Text, ByteString)] -> Text
inputsSha256 inputs =
  TE.decodeUtf8 (BL.toStrict (B.toLazyByteString (B.byteStringHex (sha256 (BS.concat (concatMap one inputs))))))
  where
    one (n, content) =
      let bytes = TE.encodeUtf8 n
          len = BS.length bytes
       in [BS.pack [fromIntegral (len `shiftR` (8 * i)) | i <- [7, 6 .. 0]], bytes, sha256 content]
