{- | The migrations of the notation (root ADR 0657): rules with names, each
of which rewrites one old notation of a source to the current one. A rule
changes the AST at the places it rewrites and keeps every other byte of the
source: it does not format, which is the formatter's work. The names never
change their meaning; a new rule gets a new name at the end of 'allRules'.

A rule leaves a command alone where the project's plugins override its
name, or where the file overrides it with a listed @import.
-}
module Golem.Fmt.Migrate
  ( Rule (..),
    allRules,
    ruleName,
    ruleByDefault,
    ruleSummary,
    ruleAdr,
    Overrides (..),
    migrate,
  )
where

import Control.Monad (foldM)
import Data.ByteString (ByteString)
import Data.ByteString qualified as BS
import Data.Char (isSpace)
import Data.List (sortOn)
import Data.Maybe (fromMaybe, isNothing)
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Golem.Parser (ParserOptions, parseAstWith, parseWith)
import Golem.Parser.AST qualified as A
import Golem.Parser.CST (Positioned (..), SyntaxKind (..), withPositions)
import Golem.Syntax

-- | The rules, in the order they are applied (the table of root ADR 0657).
data Rule
  = IndexLevels0511
  | ImportStar0451
  | ImportAlias0458
  | Ruby0511
  | TableStyle0542
  | IndexEscape0544
  deriving stock (Eq, Ord, Enum, Bounded, Show)

-- | Every rule, in the order they are applied.
allRules :: [Rule]
allRules = [minBound .. maxBound]

ruleName :: Rule -> Text
ruleName = \case
  IndexLevels0511 -> "index-levels-0511"
  ImportStar0451 -> "import-star-0451"
  ImportAlias0458 -> "import-alias-0458"
  Ruby0511 -> "ruby-0511"
  TableStyle0542 -> "table-style-0542"
  IndexEscape0544 -> "index-escape-0544"

{- | Whether golem migrate applies the rule without --rule. The bare / of an
index term is a character now, so only the one who asks for it moves it to
a level.
-}
ruleByDefault :: Rule -> Bool
ruleByDefault = (/= IndexLevels0511)

-- | One line on what the rule rewrites.
ruleSummary :: Rule -> Text
ruleSummary = \case
  IndexLevels0511 -> "旧記法の索引の段を、名前付きの段に書き換える"
  ImportStar0451 -> "* の無い「@import パス as 名前空間」を「@import パス * as 名前空間」に書き換える"
  ImportAlias0458 -> "元の名前と同じ別名の項目を「元の名前」に書き換える"
  Ruby0511 -> "旧記法のルビを、親文字一つと読み一つの形に書き換える"
  TableStyle0542 -> "表一つに付く、上書きされていない @table-style を @style に書き換える"
  IndexEscape0544 -> "組み込みの索引の語の \\/ を / に書き換える"

-- | The ADR whose notation the rule moves to.
ruleAdr :: Rule -> Text
ruleAdr = \case
  IndexLevels0511 -> "root ADR 0511"
  ImportStar0451 -> "root ADR 0451"
  ImportAlias0458 -> "root ADR 0458"
  Ruby0511 -> "root ADR 0511"
  TableStyle0542 -> "root ADR 0542"
  IndexEscape0544 -> "root ADR 0544"

-- | The inline and the block command names the project's plugins override, and the syntax they declare (root ADR 0785).
data Overrides = Overrides
  { inlineOverrides :: [Text],
    blockOverrides :: [Text],
    sourceSyntax :: ParserOptions
  }

{- | The source with the rules given applied in the order of 'allRules',
or diagnostics for syntax errors and places without a known mapping.
-}
migrate :: Overrides -> [Rule] -> Text -> Either [Diagnostic] (Text, [Diagnostic])
migrate overrides chosen src
  | hasErrors syntax = Left syntax
  | not (null refused) = Left refused
  | otherwise = (,[]) <$> foldM step src [r | r <- allRules, r `elem` chosen]
  where
    syntax = snd (parseWith (sourceSyntax overrides) (FileId 0) src)
    -- Report every refusal against the original spans, before applying any rule.
    refused =
      sortOn (spanStart . diagSpan) $
        [d | TableStyle0542 `elem` chosen, Left d <- tableStyleSites overrides src]
          <> [ diagnostic "G03337" Error sp "旧記法の移行先を決められません。対応する現行記法に書き直してください"
             | (rule, name, legacy, rewrite) <-
                 [(Ruby0511, "ruby", oldRuby, ruby), (IndexLevels0511, "index", oldIndex, index)],
               rule `elem` chosen,
               (sp, cmd, hasComment) <- commandSites overrides name src,
               legacy cmd,
               hasComment || isNothing (rewrite bytes sp cmd)
             ]
    bytes = TE.encodeUtf8 src
    step cur r =
      let next = apply overrides r cur
          errors = filter ((== Error) . diagSeverity) (snd (parseWith (sourceSyntax overrides) (FileId 0) next))
       in if next /= cur && not (null errors)
            then Left [diagnostic "G03332" Error (mkSpan (FileId 0) 0 0) ("規則 " <> ruleName r <> " で書き換えた原稿に構文の誤りがあります（規則の不具合です）: " <> T.intercalate "、" [c | DiagnosticCode c <- map diagCode errors])]
            else Right next

apply :: Overrides -> Rule -> Text -> Text
apply overrides = \case
  IndexLevels0511 -> commands overrides "index" index
  ImportStar0451 -> imports overrides importStar
  ImportAlias0458 -> imports overrides importAlias
  Ruby0511 -> commands overrides "ruby" ruby
  TableStyle0542 -> \src -> splice (TE.encodeUtf8 src) [(spanStart sp, spanEnd sp, "style") | Right sp <- tableStyleSites overrides src]
  IndexEscape0544 -> commands overrides "index" indexSlashes

-- ------------------------------------------------------------------ @import

{- | The @import blocks of a source the file and the project leave built in,
with their words after the path as written: the end of the path, the end of
the last word, and the words. One with anything but spaces between its
words (a comment) is not among them.
-}
imports :: Overrides -> (ByteString -> (Int, Int, [Text]) -> [(Int, Int, Text)]) -> Text -> Text
imports overrides rewrite src
  | "import" `elem` (blockOverrides overrides <> importedNames bs) = src
  | otherwise = splice bytes (concatMap (rewrite bytes) (concatMap site bs))
  where
    (A.File _ bs, _, _) = parseAstWith (sourceSyntax overrides) (FileId 0) src
    bytes = TE.encodeUtf8 src
    site (A.Located _ b) = case b of
      A.BlockCommand (A.Located _ "import") (A.Located psp pathArg : rest@(_ : _)) _ []
        | isPath pathArg,
          Just ws <- traverse word rest,
          let start = spanEnd psp
              end = maximum (map (spanEnd . A.locSpan) rest),
          T.words (slice bytes start end) == ws ->
            [(start, end, ws)]
      A.Attributed cmds _ -> concatMap site cmds
      _ -> []
    isPath = \case
      A.Positional (A.Word _) -> True
      A.Positional (A.StringLit _) -> True
      _ -> False
    word = \case
      A.Located _ (A.Positional (A.Word w)) -> Just w
      _ -> Nothing

-- | @path as ns@ written @path * as ns@ (root ADR 0451): a @*@ after the path.
importStar :: ByteString -> (Int, Int, [Text]) -> [(Int, Int, Text)]
importStar _ (start, _, ws) = case ws of
  ["as", _] -> [(start, start, " *")]
  _ -> []

{- | An item of a list whose alias is its original name written as the name
alone (root ADR 0458): the bytes from the end of the name to the end of the
alias go. A list read otherwise by golem-project is left alone.
-}
importAlias :: ByteString -> (Int, Int, [Text]) -> [(Int, Int, Text)]
importAlias bytes (start, end, _) = fromMaybe [] (list (pieces start (T.unpack (slice bytes start end))))
  where
    pieces at = \case
      [] -> []
      c : cs
        | isSpace c -> pieces (at + width c) cs
        | isMark c -> (at, at + width c, T.singleton c) : pieces (at + width c) cs
        | otherwise ->
            let (n, rest) = break (\x -> isSpace x || isMark x) (c : cs)
                w = sum (map width n)
             in (at, at + w, T.pack n) : pieces (at + w) rest
    width = BS.length . TE.encodeUtf8 . T.singleton
    isMark c = c == '{' || c == '}' || c == ','
    isName (_, _, n) = n `notElem` ["{", "}", ","]
    -- an item is read by place, as golem-project reads it (root ADR 0458)
    list = \case
      (_, _, "{") : rest -> item rest
      _ -> Nothing
    item = \case
      n@(_, ne, name) : (_, _, "as") : a@(_, ae, alias) : rest
        | isName n,
          isName a ->
            ([(ne, ae, "") | alias == name] <>) <$> more rest
      n : rest | isName n -> more rest
      _ -> Nothing
    more = \case
      [(_, _, "}")] -> Just []
      (_, _, ",") : rest -> item rest
      _ -> Nothing

-- | The names a listed @import of the file binds (root ADR 0451, 0458).
importedNames :: [A.Located A.Block] -> [Text]
importedNames = concatMap $ \(A.Located _ b) -> case b of
  A.BlockCommand (A.Located _ "import") (_ : rest) _ [] ->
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

-- ------------------------------------------------------------------ @table-style

{- | The name of each sole built-in @table-style of a table to write @style
(root ADR 0542), a G03333 error where the table has @style too, or a G03336
error at each @table-style from the second of a table without @style. A
table where the project or the file overrides table, table-style or style
is left alone without a diagnostic.
-}
tableStyleSites :: Overrides -> Text -> [Either Diagnostic SrcSpan]
tableStyleSites overrides src = sortOn place (concatMap editsOf blocks)
  where
    (A.File _ blocks, _, _) = parseAstWith (sourceSyntax overrides) (FileId 0) src
    protected = blockOverrides overrides <> importedNames blocks
    isBuiltin name = name `notElem` protected
    place = either (spanStart . diagSpan) spanStart
    editsOf (A.Located _ block') = case block' of
      A.Attributed cmds body ->
        let table = case body of
              Just target -> isTable target && all tableAttribute cmds
              Nothing -> case reverse cmds of
                target : attrs -> isTable target && all tableAttribute attrs
                [] -> False
            legacy = [nsp | A.Located _ (A.BlockCommand (A.Located nsp "table-style") _ _ _) <- cmds]
            own
              | table,
                isBuiltin "table-style",
                isBuiltin "style",
                old : rest <- legacy =
                  if any (isCommand "style") cmds
                    then [Left (diagnostic "G03333" Error old "同じ表に @style もあるので、@table-style を @style に書き換えません。どちらか一つにしてください")]
                    else case rest of
                      [] -> [Right old]
                      _ -> [Left (diagnostic "G03336" Error nsp "一つの表に @table-style が二つ以上あるので、どれを @style にするか決められず、書き換えません。一つにしてください") | nsp <- rest]
              | otherwise = []
         in own <> concatMap editsOf cmds <> maybe [] editsOf body
      A.BlockCommand _ _ _ body -> concatMap editsOf body
      A.Fenced _ body -> concatMap editsOf body
      A.BulletList items -> concatMap (concatMap editsOf) items
      A.OrderedList items -> concatMap (concatMap editsOf) items
      A.DefList groups -> concat [concatMap editsOf body | A.DefGroup _ items <- groups, body <- items]
      _ -> []
    tableAttribute (A.Located _ (A.BlockCommand (A.Located _ name) _ _ [])) =
      name `elem` ["table-style", "style", "caption", "column-widths", "label", "number", "nonumber", "notoc", "toc-title"]
    tableAttribute _ = False
    isCommand name (A.Located _ (A.BlockCommand (A.Located _ n) _ _ _)) = n == name
    isCommand _ _ = False
    isTable = \case
      A.Located _ A.Table {} -> True
      A.Located _ (A.Fenced _ [target]) -> isTable target
      target -> isBuiltin "table" && isCommand "table" target

-- ------------------------------------------------------------------ ruby and index

{- | The source with every built-in inline command of the name rewritten,
outermost first: a command rewritten keeps what is inside it as written, so
an old command inside one is rewritten by the next round. A command with a
comment inside it is left alone. Every round rewrites one command or more
and makes none, so the rounds end; the bound is only a guard.
-}
commands :: Overrides -> Text -> (ByteString -> SrcSpan -> Command -> Maybe Text) -> Text -> Text
commands overrides name rewrite = \src -> go (T.length src) src
  where
    go 0 src = src
    go n src = let next = once src in if next == src then src else go (n - 1) next
    once src = splice bytes (nonOverlapping 0 sites)
      where
        bytes = TE.encodeUtf8 src
        sites =
          sortOn
            (\(start, _, _) -> start)
            [ (spanStart sp, spanEnd sp, new)
            | (sp, cmd, False) <- commandSites overrides name src,
              Just new <- [rewrite bytes sp cmd]
            ]
    nonOverlapping _ [] = []
    nonOverlapping end (edit@(s, e, _) : rest)
      | s >= end = edit : nonOverlapping e rest
      | otherwise = nonOverlapping end rest

commandSites :: Overrides -> Text -> Text -> [(SrcSpan, Command, Bool)]
commandSites overrides name src
  | name `elem` (inlineOverrides overrides <> importedNames bs) = []
  | otherwise = [(sp, cmd, any (inside sp) comments) | (sp, cmd) <- concatMap (blockCommands name) bs]
  where
    (A.File _ bs, root, _) = parseAstWith (sourceSyntax overrides) (FileId 0) src
    comments = [posSpan p | p <- withPositions (FileId 0) root, posKind p `elem` [KComment, KProofComment]]
    inside (SrcSpan _ s e) (SrcSpan _ cs ce) = cs < e && ce > s

-- | The matching commands in a block, outermost first, with their spans.
blockCommands :: Text -> A.Located A.Block -> [(SrcSpan, Command)]
blockCommands name (A.Located _ b) = case b of
  A.Paragraph is -> inlines is
  A.Heading _ is -> inlines is
  A.BulletList items -> concatMap (concatMap (blockCommands name)) items
  A.OrderedList items -> concatMap (concatMap (blockCommands name)) items
  A.DefList gs -> concat [concatMap inlines ts <> concatMap (concatMap (blockCommands name)) ds | A.DefGroup ts ds <- gs]
  A.Table _ h rows -> concatMap inlines h <> concatMap (concatMap inlines) rows
  A.BlockCommand _ args prose body -> concatMap argument args <> maybe [] (inlines . A.locValue) prose <> concatMap (blockCommands name) body
  A.Attributed cs t -> concatMap (blockCommands name) cs <> maybe [] (blockCommands name) t
  A.Fenced _ inner -> concatMap (blockCommands name) inner
  _ -> []
  where
    inlines = concatMap inline
    inline (A.Located sp x) = case x of
      A.Command (A.Located _ n) args slots ->
        [(sp, Command args slots) | n == name] <> concatMap argument args <> concatMap inlines slots
      _ -> []
    argument (A.Located _ a) = case a of
      A.Positional (A.CommandArg i) -> inline i
      A.Keyword _ (A.CommandArg i) -> inline i
      A.Keyword _ (A.CaptionArg is) -> concatMap inline is
      A.Keyword _ (A.ProseArg _ is _) -> concatMap inline is
      _ -> []

data Command = Command [A.Located A.Argument] [[A.Located A.Inline]]

oldRuby :: Command -> Bool
oldRuby (Command args slots) = length slots > 1 && not (any positional args)
  where
    positional (A.Located _ (A.Positional _)) = True
    positional _ = False

oldIndex :: Command -> Bool
oldIndex (Command args slots) =
  any onArgument args || (not (hasNamedIndexLevels args) && any (any slashInText) slots)
  where
    slashInText (A.Located _ (A.Text value)) = T.any (== '/') value
    slashInText _ = False
    onArgument (A.Located _ (A.Keyword (A.Located _ key) value)) =
      key `elem` ["reading", "see"] && maybe False (T.any (== '/')) (indexArgument value)
    onArgument _ = False

hasNamedIndexLevels :: [A.Located A.Argument] -> Bool
hasNamedIndexLevels = any namedLevel
  where
    namedLevel (A.Located _ (A.Keyword (A.Located _ key) _)) = key `elem` ["sub", "sub-reading", "see-sub"]
    namedLevel _ = False

indexArgument :: A.ArgValue -> Maybe Text
indexArgument = \case
  A.Word t -> Just t
  A.StringLit t -> Just t
  A.ProseArg v _ _ -> indexArgument v
  _ -> Nothing

-- | What a slot holds, piece by piece: a character of its text with its bytes, or an inline.
data Atom = AChar !Char !Int !Int | AItem !(A.Located A.Inline)

{- | A ruby of the old notation as rubies of one reading (root ADR 0511):
each segment with a reading a ruby, each without one its base outside a
ruby, in the order of the segments; side=both writes the segments of the
third slot in other.
-}
ruby :: ByteString -> SrcSpan -> Command -> Maybe Text
ruby bytes _ (Command args slots) = do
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
      A.Keyword _ (A.CaptionArg is) -> any (rubyOrFill . A.locValue) is
      A.Keyword _ (A.ProseArg _ is _) -> any (rubyOrFill . A.locValue) is
      _ -> False

{- | An index of the old notation with its levels by name (root ADR 0511):
the second level of the term and of reading in sub and sub-reading, that of
see in see-sub. One of three levels or more, or of a term and a reading of
different levels, is left alone.
-}
index :: ByteString -> SrcSpan -> Command -> Maybe Text
index bytes _ cmd@(Command args slots) = do
  True <- Just (oldIndex cmd && not (hasNamedIndexLevels args))
  [slot] <- Just slots
  levels <- segments bytes slot
  let values key = [v | A.Located _ (A.Keyword (A.Located _ k) v) <- args, k == key]
  [arg] <- Just (values "reading")
  readingLevels <- T.splitOn "/" <$> indexArgument arg
  seeLevels <- case values "see" of
    [] -> Just []
    [ref] -> T.splitOn "/" <$> indexArgument ref
    _ -> Nothing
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

{- | The escapes of / at the top level of a built-in index term removed
(root ADR 0544). A slash escaped inside a nested command follows that
command's rules.
-}
indexSlashes :: ByteString -> SrcSpan -> Command -> Maybe Text
indexSlashes bytes sp (Command _ slots) = case slots of
  [slot] ->
    let start = spanStart sp
        command = BS.take (spanEnd sp - start) (BS.drop start bytes)
        edits =
          [ (spanStart at - start, spanEnd at - start, "/")
          | A.Located at (A.Escaped '/') <- slot,
            slice bytes (spanStart at) (spanEnd at) == "\\/"
          ]
     in if null edits then Nothing else Just (splice command edits)
  _ -> Nothing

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
