{- | A reader of TOML being written, for completion (docs/adr ADR 0169).
It reads the text before the cursor from the start of the file and finds
where the cursor stands: in a header, at a key, at a value, or nowhere
(in a comment, in a multi-line string, after a value). It is not a parser
of TOML: it follows the headers, the strings, the comments, the nesting of
arrays and inline tables and the dotted keys, and nothing else. It never
fails; what it cannot read is 'Nowhere'.
-}
module Golem.Lsp.Toml
  ( Context (..),
    Quote (..),
    contextAt,
    definedPaths,
    definedStrings,
    nameSites,
    NameSite (..),
  )
where

import Data.ByteString qualified as BS
import Data.Char (ord)
import Data.List (inits, nub)
import Data.Maybe (fromMaybe)
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Toml.Syntax.Lexer qualified as Toml
import Toml.Syntax.Position qualified as P

-- | Where the cursor is in a string.
data Quote = Bare | Basic | Literal
  deriving stock (Eq, Show)

data Context
  = -- | in a header: the steps written, and the step being written
    AtHeader [Text] Text
  | {- | at a key: the path of the table, the keys written in it before
    the cursor, and the key being written
    -}
    AtKey [Text] [Text] Text
  | {- | at a value: the path of the key, whether it is an element of an
    array, whether the cursor is in a string, and the value being written
    -}
    AtValue [Text] Bool Quote Text
  | Nowhere
  deriving stock (Eq, Show)

-- | The context of a byte offset of a text in UTF-8.
contextAt :: Text -> Int -> Context
contextAt text off =
  let before = TE.decodeUtf8Lenient (BS.take off (TE.encodeUtf8 text))
      (toks, end) = lexToml before
      st = foldl step start toks
   in case end of
        EndNowhere -> Nowhere
        EndString q p -> case mode st of
          MValue path -> AtValue path (inArray st) q p
          _ -> Nowhere
        EndWord p -> case mode st of
          MHeader segs -> AtHeader segs p
          MKey [] -> AtKey (base st) (written st) p
          MKey ks -> AtKey (base st <> ks) [] p
          MValue path -> AtValue path (inArray st) Bare p
          MAfter -> Nowhere

{- | The paths of the tables and keys a text defines, in the order of the
text without repeats: every header, every key (dotted or in an inline
table) and the tables on the way to them.
-}
definedPaths :: Text -> [[Text]]
definedPaths text = nub (reverse (defs (foldl step start (fst (lexToml text)))))

-- | Complete string values at their key paths, even in a file being edited.
definedStrings :: Text -> [([Text], Text)]
definedStrings = go start . fst . lexToml
  where
    go _ [] = []
    go st (tok : rest) = case (mode st, tok) of
      (MValue path, TStr _ (Just str)) | not (inArray st) -> (path, str) : remaining
      _ -> remaining
      where
        remaining = go (step st tok) rest

-- ------------------------------------------------------------------ tokens

-- A string keeps its spelling for paths, and its decoded value if complete.
data Tok = TLBracket | TRBracket | TLBrace | TRBrace | TEq | TComma | TDot | TNewline | TWord Text | TStr Text (Maybe Text)
  deriving stock (Eq, Show)

-- | How the text ends: in a word (perhaps empty), in an open string, or where nothing is completed.
data End = EndWord Text | EndString Quote Text | EndNowhere

-- | The half-open UTF-8 extent of a complete name, inside its quotes if any.
data NameSite = NameSite
  { namePath :: ![Text],
    nameValue :: !(Maybe Text),
    nameStart :: !Int,
    nameEnd :: !Int,
    nameQuote :: !Quote
  }
  deriving stock (Eq, Show)

-- | Written key segments and complete string values at their schema paths.
nameSites :: Text -> [NameSite]
nameSites = go start . fst . lexLocated
  where
    go _ [] = []
    go st ((a, b, q, tok) : rest) = sites <> go (step st tok) rest
      where
        sites = case (mode st, tok, q) of
          (MValue ps, TStr _ (Just v), Basic) -> stringSite ps v
          (MValue ps, TStr _ (Just v), Literal) -> stringSite ps v
          (MHeader ps, TWord v, _) -> [site (ps <> [v]) Nothing]
          (MHeader ps, TStr _ (Just v), _) | q /= Bare -> stringKey ps v
          (MKey ps, TWord v, _) -> [site (base st <> ps <> [v]) Nothing]
          (MKey ps, TStr _ (Just v), _) | q /= Bare -> stringKey (base st <> ps) v
          _ -> []
        site ps v = NameSite ps v a b q
        stringSite ps v = [quotedSite ps (Just v)]
        stringKey ps v = [quotedSite (ps <> [v]) Nothing]
        quotedSite ps v = (site ps v) {nameStart = a + 1, nameEnd = b - 1}

lexToml :: Text -> ([Tok], End)
lexToml text = case lexLocated text of
  (ts, end@(EndWord w)) | not (T.null w) -> (map token (init ts), end)
  (ts, end) -> (map token ts, end)
  where
    token (_, _, _, t) = t

lexLocated :: Text -> ([(Int, Int, Quote, Tok)], End)
lexLocated = go 0 [] . T.unpack
  where
    emit a b q tok acc = go b ((a, b, q, tok) : acc)
    one n acc tok = emit n (n + 1) Bare tok acc
    go n acc = \case
      [] -> (reverse acc, EndWord "")
      '#' : r -> case break (== '\n') r of
        (_, []) -> (reverse acc, EndNowhere)
        (comment, rest) -> go (n + 1 + bytes comment) acc rest
      '\n' : r -> one n acc TNewline r
      c : r | c `elem` [' ', '\t', '\r'] -> go (n + 1) acc r
      '"' : '"' : '"' : r -> multi n acc "\"\"\"" r
      '\'' : '\'' : '\'' : r -> multi n acc "'''" r
      '"' : r -> string n (n + 1) acc Basic '"' [] r
      '\'' : r -> string n (n + 1) acc Literal '\'' [] r
      '[' : r -> one n acc TLBracket r
      ']' : r -> one n acc TRBracket r
      '{' : r -> one n acc TLBrace r
      '}' : r -> one n acc TRBrace r
      '=' : r -> one n acc TEq r
      ',' : r -> one n acc TComma r
      '.' : r -> one n acc TDot r
      s -> case break special s of
        (w, []) -> (reverse ((n, n + bytes w, Bare, TWord (T.pack w)) : acc), EndWord (T.pack w))
        (w, rest) -> emit n (n + bytes w) Bare (TWord (T.pack w)) acc rest
    special c = c `elem` (" \t\r\n#\"'[]{}=,." :: String)
    bytes = sum . map utf8
    utf8 c
      | ord c < 0x80 = 1
      | ord c < 0x800 = 2
      | ord c < 0x10000 = 3
      | otherwise = 4
    string a n acc q delimiter rev = \case
      [] -> (reverse acc, EndString q (T.pack (reverse rev)))
      '\\' : c : r | q == Basic -> string a (n + 1 + utf8 c) acc q delimiter (c : '\\' : rev) r
      c : r | c == delimiter -> emit a (n + 1) q (closed delimiter rev) acc r
      r@('\n' : _) -> emit a n q (TStr (T.pack (reverse rev)) Nothing) acc r
      c : r -> string a (n + utf8 c) acc q delimiter (c : rev) r
    closed delimiter rev =
      let raw = T.pack (reverse rev)
          q = T.singleton delimiter
       in TStr raw $ case stringToken (q <> raw <> q) of
            Right (P.Located _ (Toml.TokString value), _) -> Just value
            _ -> Nothing
    multi a acc close s =
      let allInput = T.pack (close <> s)
          consumed rest = a + BS.length (TE.encodeUtf8 (T.take (T.length allInput - T.length rest) allInput))
       in case stringToken allInput of
            Right (P.Located _ (Toml.TokMlString value), P.Located _ rest) ->
              emit a (consumed rest) Bare (TStr "" (Just value)) acc (T.unpack rest)
            _ -> case T.breakOn (T.pack close) (T.pack s) of
              (_, rest)
                | T.null rest -> (reverse acc, EndNowhere)
                | otherwise ->
                    let remain = T.drop (length close) rest
                     in emit a (consumed remain) Bare (TStr "" Nothing) acc (T.unpack remain)
    stringToken = Toml.scanToken Toml.ValueContext . P.Located P.startPos

-- ------------------------------------------------------------------ reading

-- | A value being read: an array of the values of a key, or an inline table and the keys written in it.
data Frame = FArray [Text] | FInline [Text] [Text]

data Mode
  = -- | at a key: the steps of a dotted key read so far
    MKey [Text]
  | MHeader [Text]
  | -- | at a value of the key
    MValue [Text]
  | -- | after a value or a header
    MAfter

data St = St
  { header :: [Text],
    -- | the keys written in the table of the header
    headerKeys :: [Text],
    frames :: [Frame],
    mode :: Mode,
    -- | the paths defined, last first
    defs :: [[Text]]
  }

start :: St
start = St [] [] [] (MKey []) []

-- | The path of the table the keys go into.
base :: St -> [Text]
base st = case frames st of
  FInline p _ : _ -> p
  _ -> header st

written :: St -> [Text]
written st = case frames st of
  FInline _ ks : _ -> ks
  _ -> headerKeys st

inArray :: St -> Bool
inArray st = case frames st of
  FArray _ : _ -> True
  _ -> False

step :: St -> Tok -> St
step st tok = case (mode st, tok) of
  -- a header, at the start of a line outside any value
  (MKey [], TLBracket) | null (frames st) -> st {mode = MHeader []}
  (MKey [], TRBrace) | FInline _ _ : rest <- frames st -> st {frames = rest, mode = MAfter}
  (MKey ks, TWord w) -> st {mode = MKey (ks <> [w])}
  (MKey ks, TStr raw value) -> st {mode = MKey (ks <> [fromMaybe raw value])}
  (MKey ks, TDot) -> st {mode = MKey ks}
  (MKey ks@(k : _), TEq) ->
    let path = base st <> ks
        st' = case frames st of
          FInline p wks : rest -> st {frames = FInline p (wks <> [k]) : rest}
          _ -> st {headerKeys = headerKeys st <> [k]}
     in st' {mode = MValue path, defs = addPaths (base st) ks (defs st)}
  (MKey _, _) -> st {mode = MKey []}
  (MHeader segs, TWord w) -> st {mode = MHeader (segs <> [w])}
  (MHeader segs, TStr raw value) -> st {mode = MHeader (segs <> [fromMaybe raw value])}
  (MHeader segs, TDot) -> st {mode = MHeader segs}
  -- the second bracket of an array of tables
  (MHeader [], TLBracket) -> st
  (MHeader segs, TRBracket) -> st {header = segs, headerKeys = [], mode = MAfter, defs = addPaths [] segs (defs st)}
  (MHeader _, _) -> st {mode = MKey []}
  (MValue path, TLBracket) -> st {frames = FArray path : frames st}
  (MValue path, TLBrace) -> st {frames = FInline path [] : frames st, mode = MKey []}
  (MValue _, TRBracket) | FArray _ : rest <- frames st -> st {frames = rest, mode = MAfter}
  -- a value left out at the end of a line: the next line starts again
  (MValue _, TNewline) | null (frames st) -> st {mode = MKey []}
  (MValue _, TNewline) -> st
  (MValue _, _) -> st {mode = MAfter}
  (MAfter, TComma) -> case frames st of
    FArray p : _ -> st {mode = MValue p}
    FInline _ _ : _ -> st {mode = MKey []}
    [] -> st
  (MAfter, TRBracket) | FArray _ : rest <- frames st -> st {frames = rest}
  (MAfter, TRBrace) | FInline _ _ : rest <- frames st -> st {frames = rest}
  (MAfter, TNewline) | null (frames st) -> st {mode = MKey []}
  (MAfter, _) -> st

-- | The paths of a key of steps under a table, and of the tables on the way, last first.
addPaths :: [Text] -> [Text] -> [[Text]] -> [[Text]]
addPaths table ks acc = reverse [table <> p | p <- drop 1 (inits ks), not (null (table <> p))] <> acc
