{- | The code blocks in the evaluation of a file (golem-driver ADR 0023,
root ADR 0497).
-}
module Golem.Eval.File.Code
  ( CodeArgs (..),
    codeArgs,
    checkWrittenCodeNumbers,
    codeOf,
  )
where

import Data.Char (isDigit)
import Data.Either (fromLeft)
import Data.List (mapAccumL)
import Data.Maybe (fromMaybe, listToMaybe)
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Unsafe (lengthWord8)
import Golem.Doc.IR
import Golem.Eval.File.Context
import Golem.Eval.File.Inline
import Golem.Eval.Value
import Golem.Parser.AST qualified as A
import Golem.Syntax

-- | The arguments of a code block, as read.
data CodeArgs = CodeArgs
  { -- | true or false, or the number of the first line
    caNumbers :: !(Maybe (Either Bool Integer)),
    caFile :: !(Maybe Text),
    -- | the ranges of highlight=, and where the argument is
    caHighlight :: !(Maybe (SrcSpan, [(Integer, Integer)])),
    caDiff :: !Bool,
    caCallouts :: !Bool,
    -- | lang=, of @listing only, and where the argument is
    caLang :: !(Maybe (SrcSpan, Text)),
    -- | whether a conflict of Git in the code is an example (root ADR 0853)
    caConflictExample :: !Bool
  }

-- | The numeric options can be checked before the lines of the code are known.
checkWrittenCodeNumbers :: EvalContext -> SrcSpan -> [A.Located A.Argument] -> M ()
checkWrittenCodeNumbers ctx sp args = do
  parsed <- codeArgs ctx sp [] [a | a@(A.Located _ (A.Keyword (A.Located _ key) v)) <- args, key `elem` ["numbers", "highlight"], Just _ <- [nameArg v]]
  case caNumbers parsed of
    Just (Right first) | not (inInt64 first) -> outOfInt64 sp
    _ -> pure ()

-- | The keys a code block takes; @listing takes lang too.
codeKeys :: [Text]
codeKeys = ["numbers", "file", "highlight", "diff", "callouts", "conflict-example"]

{- | The arguments of a code block (golem-driver ADR 0023): keyword
arguments of 'codeKeys' and @extra@. Another key and a positional
argument are G02069, a wrong value of a key G02166 (root ADR 0547).
-}
codeArgs :: EvalContext -> SrcSpan -> [Text] -> [A.Located A.Argument] -> M CodeArgs
codeArgs ctx _ extra = foldl (\m a -> m >>= \acc -> step acc a) (pure (CodeArgs Nothing Nothing Nothing False False Nothing False))
  where
    step acc (A.Located asp a) = case a of
      A.Keyword (A.Located _ k) v
        -- the natural numbers of numbers= (docs/adr ADR 0102) and the ranges of highlight= (docs/adr ADR 0113)
        | k == "numbers" -> maybe acc (\n -> acc {caNumbers = Just n}) <$> numbersArg ctx asp v
        | k == "highlight" ->
            maybe acc (\(_, rs) -> acc {caHighlight = Just (asp, [(toInteger x, toInteger y) | LineRange x y <- rs])})
              <$> lineRanges ctx "コードブロックの highlight" asp v
        -- as the parser reads it: the word that is written, not an expression (root ADR 0853)
        | k == "conflict-example" -> case nameArg v >>= bool of
            Just b -> pure acc {caConflictExample = b}
            Nothing -> err "G02166" asp (k <> " の値が正しくありません: " <> fromMaybe "" (nameArg v)) >> pure acc
        | k `elem` codeKeys <> extra ->
            scalar asp v >>= \case
              -- the diagnostic of the expression is the one of its cause: no G02166 besides (the audit of 2026-11-04, F-14)
              Nothing -> pure acc
              Just t -> case t >>= reading asp k of
                Just f -> pure (f acc)
                Nothing -> err "G02166" asp (k <> " の値が正しくありません: " <> fromMaybe "" t) >> pure acc
        | otherwise -> err "G02069" asp ("コードブロックに書けないキーです: " <> k <> "。numbers、file、highlight、diff、callouts、conflict-example（@listing では lang も）を書けます") >> pure acc
      _ -> err "G02069" asp "コードブロックの開始の行には、言語の名前とキーワード引数だけを書けます" >> pure acc
    {- the text of a value: Just Nothing for a value that is no text, and
    Nothing for an expression whose diagnostic is reported (G02113 for a
    range, docs/adr ADR 0111; or the code of the expression) -}
    scalar vsp = \case
      A.Word t -> pure (Just (Just t))
      A.StringLit t -> pure (Just (Just t))
      v@(A.ExprArg _) ->
        plainArgValue ctx vsp (A.Located vsp v) >>= \case
          Right val | Just n <- intOf val -> pure (Just (Just (T.pack (show n))))
          Right (VString s) -> pure (Just (Just s))
          Right (VBool b) -> pure (Just (Just (if b then "true" else "false")))
          Right _ -> pure (Just Nothing)
          Left d -> report d >> pure Nothing
      A.CommandArg _ -> pure (Just Nothing)
      A.CaptionArg _ -> pure (Just Nothing)
      A.ProseArg {} -> pure (Just Nothing)
    bool = \case
      "true" -> Just True
      "false" -> Just False
      _ -> Nothing
    reading asp k t = case k of
      "file" -> Just (\c -> c {caFile = Just t})
      "diff" -> (\b c -> c {caDiff = b}) <$> bool t
      "callouts" -> (\b c -> c {caCallouts = b}) <$> bool t
      "lang" | not (T.null t) -> Just (\c -> c {caLang = Just (asp, t)})
      _ -> Nothing

{- | The code of lines with their spans (golem-driver ADR 0023): the diff
marks and the callouts taken off, each line numbered from the first
number, a removed line not counted, and the lines of highlight marked.
@start@ is the first line of lines= of @listing. A number of numbers=
that takes a line out of int64 is G02091 at the block @bsp@, and the lines
are numbered as without numbers= (golem-doc ADR 0006). With @inSource@,
the span of a line is its line in the source, and each 'CodeLine' keeps
where its text is: from after the diff mark to the end of the line
(docs/adr/0218); the text of a line is the end of its line in the
source, after the indent of the block.
-}
codeOf :: SrcSpan -> CodeArgs -> Maybe [Integer] -> Maybe (SrcSpan, Text) -> Bool -> [(SrcSpan, Text)] -> M Code
codeOf bsp ca0 start lang inSource ls = do
  marked <- mapM diffOf ls
  withCallouts <- mapM calloutsOf marked
  let numberedFrom c = case (caNumbers c, start) of
        (Just (Right _), _) -> snd (mapAccumL number (firstOf c) withCallouts)
        (_, Just sourceNumbers)
          | not (and (zipWith (\a b -> b == a + 1) sourceNumbers (drop 1 sourceNumbers))) ->
              zipWith sourceNumber sourceNumbers withCallouts
        _ -> snd (mapAccumL number (firstOf c) withCallouts)
  ca <-
    if all inInt64 (firstOf ca0 : [toInteger n | CodeLine {clNumber = Just n} <- numberedFrom ca0])
      then pure ca0
      else outOfInt64 bsp >> pure ca0 {caNumbers = Nothing}
  let numbered = numberedFrom ca
      present = Set.fromList [toInteger n | CodeLine {clNumber = Just n} <- numbered]
  hl <- case caHighlight ca of
    Nothing -> pure Set.empty
    Just (asp, rs) -> do
      mapM_ (\n -> err "G02167" asp ("highlight の行 " <> T.pack (show n) <> " はこのコードにありません")) [n | (a, b) <- rs, n <- take 1 [x | x <- [a .. b], x `Set.notMember` present]]
      -- only the lines the code has, however wide a range is (docs/adr ADR 0035)
      pure (Set.filter (\n -> any (\(a, b) -> a <= n && n <= b) rs) present)
  pure
    Code
      { codeLang = snd <$> lang,
        codeLangSpan = fst <$> lang,
        codeNumbers = fromLeft True <$> caNumbers ca,
        codeFile = caFile ca,
        codeCaption = Nothing,
        codeDiff = caDiff ca,
        codeLines = [l {clHighlight = maybe False ((`Set.member` hl) . toInteger) (clNumber l)} | l <- numbered],
        codeNoNumber = False
      }
  where
    firstOf c = case caNumbers c of
      Just (Right n) -> n
      _ -> maybe 1 (fromMaybe 1 . listToMaybe) start
    sourceNumber n (t, d, cs, tsp)
      | d == Just DiffRemoved = CodeLine t Nothing d False cs tsp
      | otherwise = CodeLine t (Just (fromInteger n)) d False cs tsp
    number n (t, d, cs, tsp)
      | d == Just DiffRemoved = (n, CodeLine t Nothing d False cs tsp)
      | otherwise = (n + 1, CodeLine t (Just (fromInteger n)) d False cs tsp)
    -- the text of a line in the source: the end of the line, the diff mark taken off
    textSpan lsp t =
      let range = mkSpan (spanFile lsp) (max (spanStart lsp) (spanEnd lsp - lengthWord8 t)) (spanEnd lsp)
       in joinOrigins [(lsp, t)] range
    afterMark t tsp =
      let range = tsp {spanStart = min (spanEnd tsp) (spanStart tsp + 1)}
       in cutOrigins tsp t 1 (T.length t) range
    diffOf (lsp, t) =
      let tsp = if inSource then Just (textSpan lsp t) else Nothing
       in if not (caDiff ca0)
            then pure (lsp, t, Nothing, tsp)
            else case T.uncons t of
              Nothing -> pure (lsp, t, Just DiffContext, tsp)
              Just ('+', rest) -> pure (lsp, rest, Just DiffAdded, afterMark t <$> tsp)
              Just ('-', rest) -> pure (lsp, rest, Just DiffRemoved, afterMark t <$> tsp)
              Just (' ', rest) -> pure (lsp, rest, Just DiffContext, afterMark t <$> tsp)
              Just _ -> err "G02168" lsp "diff=true のコードの行は +、-、空白のどれかで始めます" >> pure (lsp, t, Just DiffContext, tsp)
    calloutsOf (lsp, t, d, tsp)
      | not (caCallouts ca0) = pure (t, d, [], tsp)
      | otherwise = do
          let (t', ns) = lineCallouts t
              bad = [n | n <- ns, n < 1 || n > 50]
          mapM_ (\n -> err "G02169" lsp ("注釈の印の番号は 1 から 50 までです: " <> T.pack (show n))) bad
          pure (t', d, [fromInteger n | n <- ns, n >= 1, n <= 50], (\range -> sliceOrigins range t 0 (T.length t')) <$> tsp)

{- | The callouts at the end of a line (golem-driver ADR 0023): each @<N>@
after the text, with the spaces before them taken off; a line without
one is left as it is.
-}
lineCallouts :: Text -> (Text, [Integer])
lineCallouts t = case go (T.dropWhileEnd isBlank t) [] of
  (_, []) -> (t, [])
  r -> r
  where
    isBlank c = c == ' ' || c == '\t'
    go s acc = case T.stripSuffix ">" s of
      Just s1 ->
        let (pre, digits) = T.breakOnEnd "<" s1
         in if T.null pre || T.null digits || not (T.all isDigit digits)
              then (s, acc)
              else go (T.dropWhileEnd isBlank (T.dropEnd 1 pre)) (read (T.unpack digits) : acc)
      Nothing -> (s, acc)
