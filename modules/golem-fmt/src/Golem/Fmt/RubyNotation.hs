{- | The rewriting of the old notation of ruby and index (root ADR 0511):
the segments of a ruby written with / become rubies of one reading each,
next to each other, and the levels of an index written with / become sub,
sub-reading and see-sub. The old notation is read by the rules of the
evaluation before root ADR 0511: a slot is split at the unescaped / of its
text outside the commands in it. Like the forms of @import (root ADR
0451), this rewriting changes the AST, so it comes before the rules.

A ruby or an index is left as it is when a comment is inside it, when the
file or the project overrides its name, or when its characters alone show
that the old evaluation rejected it: a number of segments that does not
match, a reading of another inline than text and kenten, a ruby or [fill]
or [distribute] in it.
-}
module Golem.Fmt.RubyNotation (importedNames, rubyNotation) where

import Data.ByteString (ByteString)
import Data.ByteString qualified as BS
import Data.List (sortOn)
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Golem.Parser (parse, parseAst)
import Golem.Parser.AST qualified as A
import Golem.Parser.CST (Positioned (..), SyntaxKind (..), withPositions)
import Golem.Syntax

{- | The source with the old notation of ruby and index rewritten, the
names a plugin of the project overrides given. A command rewritten keeps
what is inside it as written, so an old command inside one is rewritten by
the next round.
-}
rubyNotation :: [Text] -> Text -> Text
rubyNotation overridden = go (8 :: Int)
  where
    go 0 src = src
    go n src = let next = once overridden src in if next == src then src else go (n - 1) next

-- | One round of the rewriting.
once :: [Text] -> Text -> Text
once overridden src =
  let (A.File _ bs, _, _) = parseAst (FileId 0) src
      (root, _) = parse (FileId 0) src
      comments = [posSpan p | p <- withPositions (FileId 0) root, posKind p `elem` [KComment, KProofComment]]
      names = filter (`notElem` (overridden <> importedNames bs)) ["ruby", "index"]
      bytes = TE.encodeUtf8 src
      edits = [e | (sp, cmd) <- concatMap (blockCommands names) bs, not (any (inside sp) comments), Just e <- [rewrite bytes sp cmd]]
   in splice bytes edits
  where
    inside (SrcSpan _ s e) (SrcSpan _ cs ce) = cs < e && ce > s

-- | The names a listed @import of the file binds (root ADR 0451, 0458).
importedNames :: [A.Located A.Block] -> [Text]
importedNames = concatMap $ \(A.Located _ b) -> case b of
  A.BlockCommand (A.Located _ "import") (_ : rest) [] ->
    let ws = concatMap pieces [w | A.Located _ (A.Positional (A.Word w)) <- rest]
     in if "*" `elem` ws then [] else bound ws
  A.Attributed cmds _ -> importedNames cmds
  _ -> []
  where
    pieces = filter (not . T.null) . T.split (`elem` ("{}," :: String))
    bound = \case
      _ : "as" : a : rest -> a : bound rest
      n : rest -> n : bound rest
      [] -> []

-- | The ruby and index commands of a block, outermost first, with their spans.
blockCommands :: [Text] -> A.Located A.Block -> [(SrcSpan, Command)]
blockCommands names (A.Located _ b) = case b of
  A.Paragraph is -> inlines is
  A.Heading _ is -> inlines is
  A.BulletList items -> concatMap (concatMap (blockCommands names)) items
  A.OrderedList items -> concatMap (concatMap (blockCommands names)) items
  A.DefList gs -> concat [concatMap inlines ts <> concatMap (concatMap (blockCommands names)) ds | A.DefGroup ts ds <- gs]
  A.Table _ h rows -> concatMap inlines h <> concatMap (concatMap inlines) rows
  A.BlockCommand _ args body -> concatMap argument args <> concatMap (blockCommands names) body
  A.Attributed cs t -> concatMap (blockCommands names) cs <> maybe [] (blockCommands names) t
  A.Fenced _ inner -> concatMap (blockCommands names) inner
  _ -> []
  where
    inlines = concatMap inline
    inline (A.Located sp x) = case x of
      A.Command (A.Located _ n) args slots
        | n `elem` names -> [(sp, Command n args slots)]
        | otherwise -> concatMap argument args <> concatMap inlines slots
      _ -> []
    argument (A.Located _ a) = case a of
      A.Positional (A.CommandArg i) -> inline i
      A.Keyword _ (A.CommandArg i) -> inline i
      _ -> []

data Command = Command Text [A.Located A.Argument] [[A.Located A.Inline]]

-- | What a slot holds, piece by piece: a character of its text with its bytes, or an inline.
data Atom = AChar !Char !Int !Int | AItem !(A.Located A.Inline)

-- | The rewriting of a command of the old notation: its span and the new text.
rewrite :: ByteString -> SrcSpan -> Command -> Maybe (Int, Int, Text)
rewrite bytes sp (Command name args slots) = case name of
  "ruby" -> (spanStart sp,spanEnd sp,) <$> ruby bytes args slots
  "index" -> (spanStart sp,spanEnd sp,) <$> index bytes args slots
  _ -> Nothing

{- | A ruby of the old notation as rubies of one reading (root ADR 0511):
each segment with a reading a ruby, each without one its base outside a
ruby, in the order of the segments; side=both writes the segments of the
third slot in other.
-}
ruby :: ByteString -> [A.Located A.Argument] -> [[A.Located A.Inline]] -> Maybe Text
ruby bytes args slots = do
  -- the old notation has no positional argument
  [] <- Just [() | A.Located _ (A.Positional _) <- args]
  options <- traverse option args
  let both = Just ("both" :: Text) `elem` map fst options
      written = [t | (_, Just t) <- options]
  segmented <- traverse (segments bytes) slots
  (bases, readings, others) <- case segmented of
    [b, r] | not both -> Just (b, r, Nothing)
    [b, r, o] | both -> Just (b, r, Just o)
    _ -> Nothing
  True <- Just (length bases == length readings && maybe True ((== length bases) . length) others)
  True <- Just (all (\seg -> not (null seg) && all plainBase seg) bases)
  readingArgs <- traverse (reading bytes) readings
  otherArgs <- traverse (traverse (reading bytes)) others
  -- side=both has a reading on each side of every segment
  True <- Just (not both || not (any emptyArg (readingArgs <> concat otherArgs)))
  let one = length bases == 1
      pieces =
        [ if one || not (emptyArg r)
            then "[ruby " <> argText r <> maybe "" (\x -> " other=" <> argText x) o <> T.concat [" " <> t | t <- written] <> ": " <> source bytes seg <> "]"
            else source bytes seg
        | (seg, r, o) <- zip3 bases readingArgs (maybe (repeat Nothing) (map Just) otherArgs)
        ]
  pure (T.concat pieces)
  where
    -- a keyword argument: side=both, or the text it is written as
    option (A.Located asp a) = case a of
      A.Keyword (A.Located _ "side") (A.Word "both") -> Just (Just "both", Nothing)
      A.Keyword {} -> Just (Nothing, Just (slice bytes (spanStart asp) (spanEnd asp)))
      _ -> Nothing
    plainBase = \case
      AChar {} -> True
      AItem (A.Located _ x) -> not (rubyOrFill x)
    rubyOrFill = \case
      A.Command (A.Located _ n) args' slots' -> n `elem` ["ruby", "fill", "distribute"] || any argHas args' || any (any (rubyOrFill . A.locValue)) slots'
      _ -> False
    argHas (A.Located _ a) = case a of
      A.Positional (A.CommandArg i) -> rubyOrFill (A.locValue i)
      A.Keyword _ (A.CommandArg i) -> rubyOrFill (A.locValue i)
      _ -> False

-- | A reading as an argument: a text, or a command or an expression as written.
data Arg = ArgText !Text | ArgSource !Text

emptyArg :: Arg -> Bool
emptyArg = \case
  ArgText t -> T.null t
  ArgSource _ -> False

{- | An argument as it is written: a word when its characters may be one,
else a string (root ADR 0511).
-}
argText :: Arg -> Text
argText = \case
  ArgSource t -> t
  ArgText t
    | not (T.null t), T.all wordChar t, not ("%%" `T.isPrefixOf` t) -> t
    | otherwise -> "\"" <> T.concatMap (\c -> if c == '"' || c == '\\' then T.pack ['\\', c] else T.singleton c) t <> "\""
  where
    wordChar c = c `notElem` (" \t\n]:|=[\"\\" :: String)

{- | A segment of a reading: its text, or one [kenten] or one expression as
written; Nothing for another inline, which the old evaluation rejected.
-}
reading :: ByteString -> [Atom] -> Maybe Arg
reading bytes = \case
  [AItem (A.Located isp (A.Command (A.Located _ "kenten") _ _))] -> Just (ArgSource (slice bytes (spanStart isp) (spanEnd isp)))
  [AItem (A.Located isp (A.Expr _))] -> Just (ArgSource (slice bytes (spanStart isp) (spanEnd isp)))
  atoms -> ArgText . T.pack <$> traverse plain atoms
  where
    plain = \case
      AChar c _ _ -> Just c
      AItem (A.Located _ (A.Escaped c)) -> Just c
      _ -> Nothing

{- | An index of the old notation with its levels by name (root ADR 0511):
the second level of the term and of reading in sub and sub-reading, that
of see in see-sub.
-}
index :: ByteString -> [A.Located A.Argument] -> [[A.Located A.Inline]] -> Maybe Text
index bytes args slots = do
  [slot] <- Just slots
  levels <- segments bytes slot
  let value k = [(asp, t) | A.Located asp (A.Keyword (A.Located _ k') v) <- args, k' == k, Just t <- [plainValue v]]
      split k = [(asp, T.splitOn "/" t) | (asp, t) <- value k]
      readingLevels = concatMap snd (take 1 (split "reading"))
      seeLevels = concatMap snd (take 1 (split "see"))
  -- something written with /
  True <- Just (length levels > 1 || length readingLevels > 1 || length seeLevels > 1)
  True <- Just (length levels <= 2 && length levels == length readingLevels && not (any T.null readingLevels) && not (any null levels))
  True <- Just (null seeLevels || (length seeLevels <= 2 && not (any T.null seeLevels)))
  second <- case drop 1 levels of
    [] -> Just Nothing
    [atoms] -> Just <$> (reading bytes atoms >>= \case ArgText t | not (T.null t) -> Just t; _ -> Nothing)
    _ -> Nothing
  let one = \case
        A.Located _ (A.Keyword (A.Located _ "reading") _) -> case readingLevels of
          [r] -> "reading=" <> argText (ArgText r)
          r : sr : _ -> "reading=" <> argText (ArgText r) <> maybe "" (\s -> " sub=" <> argText (ArgText s)) second <> " sub-reading=" <> argText (ArgText sr)
          [] -> ""
        A.Located _ (A.Keyword (A.Located _ "see") _) -> case seeLevels of
          [t] -> "see=" <> argText (ArgText t)
          t : s : _ -> "see=" <> argText (ArgText t) <> " see-sub=" <> argText (ArgText s)
          [] -> ""
        A.Located asp _ -> slice bytes (spanStart asp) (spanEnd asp)
  first <- case levels of
    f : _ -> Just f
    [] -> Nothing
  pure ("[index " <> T.unwords (map one args) <> ": " <> source bytes first <> "]")
  where
    plainValue = \case
      A.Word t -> Just t
      A.StringLit t -> Just t
      _ -> Nothing

{- | The segments of a slot split at the / of its text outside the commands
in it, an escaped / not split (golem-parser ADR 0010); Nothing when the
text of the slot is not as written, so its characters have no bytes.
-}
segments :: ByteString -> [A.Located A.Inline] -> Maybe [[Atom]]
segments bytes items = splitAtoms . concat <$> traverse atoms items
  where
    atoms item@(A.Located isp x) = case x of
      A.Text t
        | TE.encodeUtf8 t == BS.take (spanEnd isp - spanStart isp) (BS.drop (spanStart isp) bytes) ->
            Just (snd (foldl' (\(at, acc) c -> let n = BS.length (TE.encodeUtf8 (T.singleton c)) in (at + n, acc <> [AChar c at (at + n)])) (spanStart isp, []) (T.unpack t)))
        | otherwise -> Nothing
      _ -> Just [AItem item]
    splitAtoms = foldr step [[]]
    step (AChar '/' _ _) acc = [] : acc
    step a (cur : rest) = (a : cur) : rest
    step a [] = [[a]]

-- | The source of a segment as written.
source :: ByteString -> [Atom] -> Text
source bytes seg = case (seg, reverse seg) of
  (first : _, lastAtom : _) -> slice bytes (start first) (end lastAtom)
  _ -> ""
  where
    start = \case
      AChar _ s _ -> s
      AItem (A.Located isp _) -> spanStart isp
    end = \case
      AChar _ _ e -> e
      AItem (A.Located isp _) -> spanEnd isp

slice :: ByteString -> Int -> Int -> Text
slice bytes s e = TE.decodeUtf8Lenient (BS.take (e - s) (BS.drop s bytes))

-- | The source with each span replaced, the spans apart.
splice :: ByteString -> [(Int, Int, Text)] -> Text
splice bytes edits =
  let go from = \case
        [] -> [BS.drop from bytes]
        (s, e, new) : es -> BS.take (s - from) (BS.drop from bytes) : TE.encodeUtf8 new : go e es
   in TE.decodeUtf8 (BS.concat (go 0 (sortOn (\(s, _, _) -> s) edits)))
