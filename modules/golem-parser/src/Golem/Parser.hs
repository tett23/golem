{- | The Golem parser (golem-parser ADR 0002): reading, recovering parse,
conversion to the Golem CST, and syntax diagnostics.
-}
module Golem.Parser
  ( parse,
    parseWith,
    parseFile,
    parseFileWith,
    parseAst,
    parseAstWith,
    parseMarkupWith,
    module Golem.Parser.Options,
    commentBoundaryInfos,
    labelCode,
  )
where

import Data.ByteString (ByteString)
import Data.ByteString qualified as BS
import Data.List (sortOn)
import Data.Maybe (listToMaybe, mapMaybe)
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Golem.Parser.AST (ArgValue (..), Argument (..), Block (..), DefGroup (..), File (..), Inline (..), Located (..), Name, captionInlines)
import Golem.Parser.CST
import Golem.Parser.Conflict (isTextConflict, sourceConflicts)
import Golem.Parser.Convert (convert)
import Golem.Parser.Generated qualified as G
import Golem.Parser.Lower (concealedSpans, lower, lowerWithin)
import Golem.Parser.Math (MathFault (..), blankTeX, mathContent, mathTeX, oneLineTeX)
import Golem.Parser.Options
import Golem.Parser.Read (readSource)
import Golem.Syntax
import Golem.Syntax.Span (Segment (..))
import Peg.Runtime (SyntaxError (..))

-- | 'parseWith' without the delimiters of a plugin: the source of no project.
parse :: FileId -> Text -> (Node, [Diagnostic])
parse = parseWith noDelimiters

-- | Total and lossless: @render (fst (parseWith o f t)) == t@ for every input.
parseWith :: ParserOptions -> FileId -> Text -> (Node, [Diagnostic])
parseWith opts fid src = let (cst, ds) = parseIn FileText opts fid src in (cst, withConflicts fid src cst ds)

{- | The diagnostics of a file with those of the conflicts Git left in it (root
ADR 0853). Where a conflict is text, G01104, the others of the syntax are of
its marks or of lines the author has not chosen yet, and only those of the
conflicts are left.
-}
withConflicts :: FileId -> Text -> Node -> [Diagnostic] -> [Diagnostic]
withConflicts fid src cst ds = case sourceConflicts fid src cst of
  [] -> ds
  conflicts
    | any isTextConflict conflicts -> conflicts
    | otherwise -> sortOn (spanStart . diagSpan) (conflicts <> ds)

{- | What a source is: a file, or the string literal of an argument read
again, in which the quotes of a string literal are written \" (root ADR 0787).
-}
data Place = FileText | CaptionValue
  deriving stock (Eq)

-- | A quote of a string literal as it is written there.
quoteIn :: Place -> Text
quoteIn = \case
  FileText -> "\""
  CaptionValue -> "\\\""

parseIn :: Place -> ParserOptions -> FileId -> Text -> (Node, [Diagnostic])
parseIn place opts fid src =
  let isDelimiter = (`Set.member` poMathDelimiters opts)
      (tree, errs0) = G.parseSyntaxRecover (isDelimiter DollarInline, isDelimiter DollarDisplay, place == CaptionValue) src
      cst = convert tree
      -- a formula that does not close is reported once, from the tree (root ADR 0784)
      errs = filter ((/= Just "math_close") . syntaxErrorLabel) errs0
      recovered = recoverExpressionComments place fid cst
      extra = commentDiagnostics place fid cst <> recovered <> divDiagnostics fid cst <> (if "[math" `T.isInfixOf` src || (opts /= noDelimiters && "$" `T.isInfixOf` src) then mathDiagnostics fid cst else [])
      unclosedAt p =
        any
          ( \x ->
              spanEnd (posSpan x) == p && case posText x of
                Just t | posKind x == KComment -> not ("%%" `T.isInfixOf` T.drop 2 t)
                Just t | posKind x == KProofComment -> not ("%%" `T.isInfixOf` T.drop 3 t)
                _ -> False
          )
          (withPositions fid cst)
      covered d =
        ( diagCode d `elem` [DiagnosticCode "G01018", DiagnosticCode "G01017"]
            && unclosedAt (spanStart (diagSpan d))
            && any (\e -> diagCode e `elem` [DiagnosticCode "G01018", DiagnosticCode "G01101"] && spanEnd (diagSpan e) == spanStart (diagSpan d) && spanLength (diagSpan e) > 0) extra
        )
          || ( diagCode d `elem` [DiagnosticCode "G01010", DiagnosticCode "G01017", DiagnosticCode "G01020"]
                 && any (spanContains (diagSpan d) . diagSpan) recovered
             )
      hidden = [s | T.isInfixOf "[hide" src || T.isInfixOf "@hide" src, s <- concealedSpans fid cst]
      visible d = not (any (\s -> spanStart s <= spanStart (diagSpan d) && spanStart (diagSpan d) < spanEnd s) hidden)
   in (cst, sortOn (spanStart . diagSpan) (filter visible (filter (not . covered) (map (syntaxErrorDiagnostic fid) errs) <> extra)))

{- | The diagnostics of the blocks between ::: lines (root ADR 0459), at
the line that opens: G01030 without the line that closes. G01031 is
checked after the body is bound and evaluated (root ADR 0473).
-}
divDiagnostics :: FileId -> Node -> [Diagnostic]
divDiagnostics fid = walk 0
  where
    walk start n =
      let here = case nodeKind n of
            NDiv ->
              let marks = [off | (off, ElemToken t) <- placed start n, tokKind t == KDivMark]
               in case marks of
                    [open] -> [diagnostic "G01030" Error (mkSpan fid open (open + 3)) "::: を閉じる行がありません。ブロックコマンドの直後で閉じるときは、閉じる行の前に空行を置きます"]
                    _ -> []
            _ -> []
       in here <> concat [walk off m | (off, ElemNode m) <- placed start n]
    -- the children with their offsets
    placed start n = zip (scanl (+) start (map elementWidth (nodeChildren n))) (nodeChildren n)

-- Diagnostics whose spans and suggested edits depend on the lossless tokens.
commentDiagnostics :: Place -> FileId -> Node -> [Diagnostic]
commentDiagnostics place fid = walk False 0
  where
    walk inExpr start n =
      let k = nodeKind n
          expr = inExpr || k == NExpr || (k == NBlockCommand && any isSet (nodeChildren n))
          context
            | expr = Just "式"
            | k `elem` [NInlineCommand, NBlockCommand, NCodeBlock] = Just "引数列"
            | otherwise = Nothing
          children = snd (foldl' (step expr context) (start, []) (nodeChildren n))
          wordsHere = case k of
            NArgument -> wordValues start (nodeChildren n)
            NKeywordArgument -> drop 1 (wordValues start (nodeChildren n))
            _ -> []
       in mapMaybe quoteDiagnostic wordsHere <> children
    step expr context (offset, ds) e =
      let ds' = case e of
            ElemNode n -> walk expr offset n
            ElemToken t
              | tokKind t == KProofComment,
                Just whereAt <- context ->
                  [diagnostic "G01101" Error (mkSpan fid offset (offset + elementWidth e)) (whereAt <> "では校正コメントを使えません")]
              | tokKind t == KComment,
                Just whereAt <- context,
                not ("%%" `T.isInfixOf` T.drop 2 (tokText t)) ->
                  [diagnostic "G01018" Error (mkSpan fid offset (offset + elementWidth e)) (whereAt <> "のコメントが閉じていません")]
            _ -> []
       in (offset + elementWidth e, ds <> ds')
    wordValues start = snd . foldl' stepWord (start, [])
    stepWord (offset, ws) e =
      let ws' = case e of
            ElemToken (Token KWord t) -> [(offset, t)]
            _ -> []
       in (offset + elementWidth e, ws <> ws')
    quoteDiagnostic (start, value)
      | "%%" `T.isInfixOf` value =
          let full = mkSpan fid start (start + BS.length (TE.encodeUtf8 value))
           in Just
                ( (diagnostic "G01102" Error full "引用符なしの値に %% が含まれています。値全体を引用符で囲みます")
                    { diagFixes = [Fix "値を引用符で囲む" [(full, quoteIn place <> value <> quoteIn place)] | not (T.any (`elem` ['\n', '"']) value)]
                    }
                )
      | otherwise = Nothing
    isSet (ElemToken (Token KIdent "set")) = True
    isSet _ = False

-- An operator before an unclosed expression comment may make PEG backtrack
-- to a shorter expression. Recover its comment from the retained error token.
recoverExpressionComments :: Place -> FileId -> Node -> [Diagnostic]
recoverExpressionComments place fid = walk False 0
  where
    walk inExpr start n = snd (foldl' step (start, []) (nodeChildren n))
      where
        step (offset, ds) e =
          let found = case e of
                ElemNode m -> walk (inExpr || nodeKind m == NExpr) offset m
                ElemToken (Token KError t)
                  | inExpr || isSetLine t ->
                      let (prefix, body) = if inExpr then ("", t) else let (p, v) = T.breakOn "=" t in (p <> "=", T.drop 1 v)
                       in case unclosedMarker body of
                            Just (before, proof) ->
                              let from = offset + BS.length (TE.encodeUtf8 (prefix <> before))
                                  sp = mkSpan fid from (offset + elementWidth e)
                                  code = if proof then "G01101" else "G01018"
                                  msg = if proof then "式では校正コメントを使えません" else "式のコメントが閉じていません"
                               in [diagnostic code Error sp msg]
                            Nothing -> []
                _ -> []
           in (offset + elementWidth e, ds <> found)
    unclosedMarker = scan "" False
      where
        scan before quoted rest = case T.uncons rest of
          Nothing -> Nothing
          Just _ | place == CaptionValue, Just xs <- T.stripPrefix (quoteIn place) rest -> scan (before <> quoteIn place) (not quoted) xs
          Just _ | place == CaptionValue, quoted, Just xs <- T.stripPrefix "\\\\" rest, let (c, after) = T.splitAt (if "\\" `T.isPrefixOf` xs then 2 else 1) xs -> scan (before <> "\\\\" <> c) quoted after
          Just ('\\', tailText) | quoted -> case T.uncons tailText of
            Just (c, xs) -> scan (before <> "\\" <> T.singleton c) quoted xs
            Nothing -> Nothing
          Just ('"', xs) -> scan (before <> "\"") (not quoted) xs
          Just ('%', xs)
            | not quoted,
              Just ('%', after) <- T.uncons xs ->
                let proof = "=" `T.isPrefixOf` after
                    content = if proof then T.drop 1 after else after
                 in if "%%" `T.isInfixOf` content
                      then let (_, suffix) = T.breakOn "%%" content in scan (before <> "%%" <> (if proof then "=" else "") <> T.take (T.length content - T.length suffix) content <> "%%") False (T.drop 2 suffix)
                      else Just (before, proof)
          Just (c, xs) -> scan (before <> T.singleton c) quoted xs
    isSetLine t =
      let line = T.dropWhile (`elem` [' ', '\t']) t
       in "@set " `T.isPrefixOf` line || "@set\t" `T.isPrefixOf` line

-- | 'parseAstWith' without the delimiters of a plugin: the source of no project.
parseAst :: FileId -> Text -> (File, Node, [Diagnostic])
parseAst = parseAstWith noDelimiters

-- | Parse and lower to the AST in one step.
parseAstWith :: ParserOptions -> FileId -> Text -> (File, Node, [Diagnostic])
parseAstWith opts fid src =
  let (ast, cst, ds) = parseMarkupWith opts fid src
   in (ast, cst, withConflicts fid src cst ds)

{- | 'parseAstWith' of a text that is no file, the value of a setting: the
conflicts of Git are not looked for in it (root ADR 0853).
-}
parseMarkupWith :: ParserOptions -> FileId -> Text -> (File, Node, [Diagnostic])
parseMarkupWith opts fid src =
  let (cst, ds) = parseIn FileText opts fid src
      (ast, valueDs) = readValues opts fid src (lower fid cst)
   in (ast, cst, ds <> valueDs)

{- | The values of arguments that are text of the source, read as the text of
@caption is: caption= of the tikz fences after @math (root ADR 0782, root ADR
0784), sub=, see= and see-sub= of [index] (root ADR 0789), and prefix= and
suffix= of [cite] (root ADR 0790).
-}
readValues :: ParserOptions -> FileId -> Text -> File -> (File, [Diagnostic])
readValues opts fid src (File f bs) = File f <$$> blocks bs
  where
    g <$$> (x, ds) = (g x, ds)

    blocks = each block
    block (Located sp b) =
      Located sp <$$> case b of
        Paragraph is -> (Paragraph (terms is), [])
        Heading level is -> (Heading level (terms is), [])
        Table al header rows -> (Table al (map terms header) (map (map terms) rows), [])
        BulletList items -> BulletList <$$> each blocks items
        OrderedList items -> OrderedList <$$> each blocks items
        DefList gs -> DefList <$$> each (\(DefGroup ts ds) -> DefGroup (map terms ts) <$$> each blocks ds) gs
        BlockCommand name args prose body -> BlockCommand name (map (termArgument FileText) args) (fmap terms <$> prose) <$$> blocks body
        Attributed attrs (Just (Located tsp (CodeBlock (Just lang@(Located _ "tikz")) args ls)))
          | or [True | Located _ (BlockCommand (Located _ "math") _ _ _) <- attrs] ->
              (\args' -> Attributed attrs (Just (Located tsp (CodeBlock (Just lang) args' ls)))) <$$> each captionArgument args
        Attributed attrs body ->
          let (attrs', ds1) = blocks attrs
              (body', ds2) = maybe (Nothing, []) ((Just <$$>) . block) body
           in (Attributed attrs' body', ds1 <> ds2)
        Fenced closed body -> Fenced closed <$$> blocks body
        Quoted body -> Quoted <$$> blocks body
        ProseFence body -> ProseFence <$$> blocks body
        _ -> (b, [])

    bytes = TE.encodeUtf8 src

    each step xs =
      let pairs = map step xs
       in (map fst pairs, concatMap snd pairs)

    captionArgument :: Located Argument -> (Located Argument, [Diagnostic])
    captionArgument x@(Located sp arg) = case arg of
      Keyword key@(Located _ "caption") value
        | Just (from, to) <- valueRange FileText sp key value ->
            let (args, ds) = writtenProse opts fid bytes sp from to
             in (Located sp (Keyword key (CaptionArg (map (termInline CaptionValue) (maybe [Located (mkSpan fid from to) ErrorInline] captionInlines args)))), ds)
      _ -> (x, [])

    -- the values of the index marks and the citations among inlines
    terms :: [Located Inline] -> [Located Inline]
    terms
      | any (\(name, _) -> ("[" <> name) `T.isInfixOf` src) proseKeys = map (termInline FileText)
      | otherwise = id
    termInline place (Located sp i) = Located sp $ case i of
      Command name args slots ->
        let args' = map (termArgument place) args
         in Command name (maybe args' (\keys -> map (termValue place keys) args') (lookup (locValue name) proseKeys)) (map (map (termInline place)) slots)
      _ -> i
    termArgument place (Located sp arg) = Located sp $ case arg of
      Positional (CommandArg i) -> Positional (CommandArg (termInline place i))
      Keyword key (CommandArg i) -> Keyword key (CommandArg (termInline place i))
      _ -> arg
    termValue place keys x@(Located sp arg) = case arg of
      Keyword key@(Located _ name) value
        | name `elem` keys,
          Just (from, to) <- valueRange place sp key value,
          hasMarkup place value (written bytes (mkSpan fid from to)) ->
            let (args, ds) = writtenProse opts fid bytes sp from to
             in Located sp (Keyword key (ProseArg value (maybe [] (proseInlines bytes from to) args) ds))
      _ -> x

    -- a word or a string literal with a character of the syntax. The escapes
    -- in a string literal of a caption= are written twice, and stay characters.
    hasMarkup place value text = case value of
      Word _ -> not ("%%" `T.isInfixOf` text) && dollar
      _ -> not (place == CaptionValue && T.any (== '\\') text) && (T.any (`elem` ['[', ']', '\\']) text || "%%" `T.isInfixOf` text || dollar)
      where
        dollar = opts /= noDelimiters && T.any (== '$') text

-- | The keywords of the built-in inline commands whose values are text of the source.
proseKeys :: [(Text, [Text])]
proseKeys = [("index", ["sub", "see", "see-sub"]), ("cite", ["prefix", "suffix"])]

-- | The bytes of a word or of the inside of a string literal, after the key of its argument.
valueRange :: Place -> SrcSpan -> Located Name -> ArgValue -> Maybe (Int, Int)
valueRange place sp (Located ksp _) = \case
  Word _ -> Just (from, spanEnd sp)
  StringLit _ -> Just (from + quote, spanEnd sp - quote)
  _ -> Nothing
  where
    from = spanEnd ksp + 1
    quote = T.length (quoteIn place)

-- | The text of the source in a span.
written :: BS.ByteString -> SrcSpan -> Text
written bytes sp = TE.decodeUtf8Lenient (BS.take (spanEnd sp - spanStart sp) (BS.drop (spanStart sp) bytes))

{- | The bytes from from to to of a source, the value of an argument, read as
the line of a @caption (root ADR 0782): its parts as the arguments of a
@caption, or Nothing when nothing could be read after a syntax error. The
line stands at its place in the file, after a paragraph as long as the text
before it, so that every span is that of the file. The text before a value is
longer than the start of the line.
-}
writtenProse :: ParserOptions -> FileId -> BS.ByteString -> SrcSpan -> Int -> Int -> (Maybe [Located Argument], [Diagnostic])
writtenProse opts fid bytes sp from to =
  let start = "\n\n@caption "
      line = T.replicate (from - utf8Length start) "a" <> start <> escapedNewlines (written bytes (mkSpan fid from to))
      (cst, ds) = parseIn CaptionValue opts fid line
      site = listToMaybe [s | Segment _ _ r <- concat (spanOrigins sp), Just s <- [spanSourceNode r]]
      File _ captionBlocks = lowerWithin (written bytes) site fid cst
      commands = \case
        Located _ (Attributed attrs _) -> attrs
        b -> [b]
   in case [args | b <- captionBlocks, Located _ (BlockCommand (Located _ "caption") args _ _) <- commands b] of
        args : _ | not (null args && not (null ds)) -> (Just (map (fmap argumentQuotes) args), ds)
        _ -> (Nothing, ds)
  where
    utf8Length = BS.length . TE.encodeUtf8

    -- a backslash and a newline of a string literal are spaces of the same
    -- length; an argument in quotes takes its text from the file
    escapedNewlines = T.replace "\\\n" "  " . T.replace "\\\r\n" "   "

    -- \" is the character " in the source of math and of a picture too
    plainQuotes = \case
      MathInline t -> MathInline (quotesOf t)
      TikzInline alt body options -> TikzInline alt (map (fmap quotesOf) body) (fmap quotesOf <$> options)
      Command n args slots -> Command n (map (fmap argumentQuotes) args) (map (map (fmap plainQuotes)) slots)
      other -> other
    argumentQuotes = \case
      Positional (CommandArg i) -> Positional (CommandArg (plainQuotes <$> i))
      Keyword key (CommandArg i) -> Keyword key (CommandArg (plainQuotes <$> i))
      other -> other
    quotesOf = T.pack . quotes . T.unpack
    quotes = \case
      '\\' : '"' : rest -> '"' : quotes rest
      '\\' : c : rest -> '\\' : c : quotes rest
      c : rest -> c : quotes rest
      [] -> []

{- | The parts of 'writtenProse' as inlines with the spaces of the value, those
at its ends too: 'captionInlines' puts one space for a run of them and none at
the ends, as a line of its own has none.
-}
proseInlines :: BS.ByteString -> Int -> Int -> [Located Argument] -> [Located Inline]
proseInlines bytes from to args = go from args
  where
    go at = \case
      [] -> spaces at to
      a@(Located sp _) : rest -> spaces at (spanStart sp) <> captionInlines [a] <> go (spanEnd sp) rest
    spaces a b
      | a >= b = []
      | T.any (`notElem` [' ', '\t']) gap = [text " "]
      | otherwise = [text gap]
      where
        range = mkSpan (maybe (FileId 0) (spanFile . locSpan) (listToMaybe args)) a b
        gap = T.replace "\\\n" " " (T.replace "\\\r\n" " " (written bytes range))
        text = Located range . Text

{- | The checks of the formulas in the text (root ADR 0784): one that does
not close, is empty, has a picture of TikZ beside something else or without
its end (root ADR 0786) or has square brackets that do not pair, and one before a bare ] of the same inlines, which nothing opens.
Where a plugin declares $ or $$ (root ADR 0785), also one that does not
close; the brackets of a formula between two of them say nothing.
-}
mathDiagnostics :: FileId -> Node -> [Diagnostic]
mathDiagnostics fid root = map snd own <> dollars 0 root <> [bare m at | (m, at) <- firstOfEach (bareBrackets 0 root), fst m `notElem` map fst own]
  where
    own = concat [maybe [] (\d -> [(start, d)]) (fault start n) | (start, n) <- formulas 0 root]
    fault start n = case mathTeX [(tokKind t, tokText t) | ElemToken t <- nodeChildren n] of
      Nothing -> Just (unpaired (mkSpan fid start (start + sum (map elementWidth (takeThrough isColon (nodeChildren n))))))
      Just tex ->
        let sp = mkSpan fid start (start + nodeWidth n)
         in case mathContent (not (delimited n)) tex of
              Left MathEmpty -> Just (diagnostic "G02801" Error sp "空の数式です")
              Left MathMixed -> Just (diagnostic "G02823" Error sp "TikZ の図は式やほかの図と混ぜて書けません。[math alt=\"…\": 図] に図を一つだけ書きます")
              Left MathOpenPicture -> Just (diagnostic "G08810" Error sp "TikZ の図が終わっていません。図は ;、}、\\end{…} のどれかで終わります")
              Left MathBracket -> Just (unpaired sp)
              Right _ -> Nothing
    delimited n = KDollar `elem` [tokKind t | ElemToken t <- nodeChildren n]
    -- a $ or $$ outside a formula, and an empty formula between two $$ on one line
    dollars start n =
      [ diagnostic "G02801" Error (mkSpan fid from to) "空の数式です"
      | nodeKind n == NDisplayMath,
        maybe False blankTeX (oneLineTeX [(tokKind t, tokText t) | ElemToken t <- nodeChildren n]),
        (from, _) : (_, to) : _ <- [marks n start]
      ]
        <> [diagnostic "G02800" Error (mkSpan fid from to) "数式の閉じる $ がありません" | nodeKind n `notElem` [NMath, NDisplayMath], (from, to) <- marks n start]
        <> concat [dollars off m | (off, ElemNode m) <- placed start n]
    marks n start = [(off, off + elementWidth e) | (off, e@(ElemToken t)) <- placed start n, tokKind t == KDollar]
    unpaired sp = let (code, msg) = labelCode (Just "math_close") in diagnostic code Error sp msg
    bare (start, end) at = (unpaired (mkSpan fid start end)) {diagRelated = [(mkSpan fid at (at + 1), "対応する [ の無い ] です")]}
    isColon = \case
      ElemToken t -> tokKind t == KColon
      _ -> False
    takeThrough p xs = let (before, rest) = break p xs in before <> take 1 rest
    -- the first ] after each formula
    firstOfEach = \case
      x@(m, _) : rest -> x : firstOfEach (dropWhile ((== m) . fst) rest)
      [] -> []

    placed start n = zip (scanl (+) start (map elementWidth (nodeChildren n))) (nodeChildren n)
    formulas start n
      | nodeKind n == NMath = [(start, n)]
      | otherwise = concat [formulas off m | (off, ElemNode m) <- placed start n]

    -- the range of the last formula before each bare ], and the place of the ]
    bareBrackets start n =
      [x | nodeKind n `elem` inlineHolders, x <- sequenceOf (takeWhile (inlinePart . snd) (dropWhile (not . inlinePart . snd) (placed start n)))]
        <> concat [bareBrackets off m | (off, ElemNode m) <- placed start n, nodeKind m `notElem` [NInlineCommand, NMath, NExpr]]
    inlineHolders = [NParagraph, NHeading, NListItem, NDefTerm, NTableCell, NBlockProse, NBlockCommand]
    inlinePart = \case
      ElemNode m -> nodeKind m `elem` [NInlineCommand, NMath, NExpr, NHardBreak, NArgument, NErrorNode]
      ElemToken _ -> True
    sequenceOf = go (0 :: Int) Nothing . concatMap parts
    parts (off, e) = case e of
      ElemNode m
        | nodeKind m == NArgument -> concatMap parts (placed off m)
        | otherwise -> [Right (s, s + nodeWidth f) | (s, f) <- formulas off m, not (delimited f)]
      ElemToken t
        | tokKind t == KEscape, tokText t == "\\[" -> [Left Nothing]
        | tokKind t `elem` [KText, KWord] -> [Left (Just (off + BS.length (TE.encodeUtf8 before))) | (before, _) <- T.breakOnAll "]" (tokText t)]
        | otherwise -> []
    go open lastMath = \case
      Right m : rest -> go open (Just m) rest
      Left Nothing : rest -> go (open + 1) lastMath rest
      Left (Just at) : rest
        | open > 0 -> go (open - 1) lastMath rest
        | otherwise -> [(m, at) | Just m <- [lastMath]] <> go open lastMath rest
      [] -> []

-- | Reading stage followed by 'parse'.
parseFile :: FileId -> ByteString -> Either [Diagnostic] (Node, [Diagnostic])
parseFile = parseFileWith noDelimiters

-- | Reading stage followed by 'parseWith'.
parseFileWith :: ParserOptions -> FileId -> ByteString -> Either [Diagnostic] (Node, [Diagnostic])
parseFileWith opts fid bs = parseWith opts fid <$> readSource fid bs

{- | Label to diagnostic code and message. Every label of the grammar is
listed here; the test suite checks both directions.
-}
labelCode :: Maybe Text -> (Text, Text)
labelCode = \case
  Just "block" -> ("G01010", "このブロックを解釈できません")
  Just "indent" -> ("G01011", "インデントが不正です（タブ、またはブロックの深さより多い空白）")
  Just "heading_level" -> ("G01012", "見出しの階層は 6 までです")
  Just "def_orphan" -> ("G01013", "用語のない =: があります")
  Just "table_delimiter" -> ("G01014", "表の 2 行目は区切りの行でなければなりません")
  Just "table_cells" -> ("G01015", "表のセルの数が見出しの行と一致しません")
  Just "code_close" -> ("G01016", "コードブロックが閉じていません")
  Just "close" -> ("G01017", "ここに閉じ括弧 ] が必要です")
  Just "comment_close" -> ("G01018", "コメントが段落の中で閉じていません")
  Just "arg_order" -> ("G01019", "位置引数と *[...] は、key=value と **[...] より前に書きます")
  -- the same cause in the parentheses of a call, which have no *[...] nor **[...] (root ADR 0613)
  Just "call_arg_order" -> ("G01019", "位置引数は、key=value より前に書きます")
  Just "expr" -> ("G01020", "式を解釈できません")
  Just "bracket" -> ("G01021", "[ の後にはコマンド名か = が必要です。本文の [ は \\[ と書きます")
  Just "table_row" -> ("G01023", "表の行は | で始まり | で終わります")
  Just "hard_break" -> ("G01024", "行末の \\ は段落の中の強制改行です。次の行に段落の続きが要ります。本文の \\ は \\\\ と書きます")
  Just "reserved" -> ("G01100", "予約された記法です。今のバージョンでは使えません")
  -- the .. of a range, which is fixed otherwise than [! and @! (root ADR 0547)
  Just "reserved_range" -> ("G01103", "範囲の区切りの .. は予約された記法です。両端を含む範囲は ... で区切ります")
  -- where the formula starts, or on the whole of it for its other brackets (root ADR 0784)
  Just "math_close" -> ("G02822", "数式の角括弧が対応していません。対応しない [ と ] は \\lbrack と \\rbrack と書きます")
  Just "range_end" -> ("G02110", "範囲の端には数を書きます")
  Just other -> ("G01029", "構文エラー（" <> other <> "）")
  Nothing -> ("G01022", "解釈できない入力が残っています")

syntaxErrorDiagnostic :: FileId -> SyntaxError -> Diagnostic
syntaxErrorDiagnostic fid e =
  let (s, en) = syntaxErrorRange e
      (code, msg) = labelCode (syntaxErrorLabel e)
   in diagnostic code Error (mkSpan fid s en) msg

-- | Each missing separator at a comment boundary is one lint info.
commentBoundaryInfos :: FileId -> Node -> [Diagnostic]
commentBoundaryInfos fid root = filter visible (go 0 root)
  where
    hidden = concealedSpans fid root
    visible d = not (any (\s -> spanStart s <= spanStart (diagSpan d) && spanStart (diagSpan d) < spanEnd s) hidden)
    go start n =
      let cs = childrenAt start (nodeChildren n)
          nested = concat [go offset m | (offset, ElemNode m) <- cs]
          eligible = nodeKind n `elem` [NInlineCommand, NBlockCommand, NCodeBlock, NExpr, NRangeExpr, NBinaryExpr, NUnaryExpr, NCallExpr, NVarExpr, NArrayExpr, NHashExpr, NHashEntry, NParenExpr]
          missing = if eligible then mapMaybe boundary (zip cs (drop 1 cs)) else []
       in missing <> nested
    childrenAt start = snd . foldl' (\(offset, xs) e -> (offset + elementWidth e, xs <> [(offset, e)])) (start, [])
    boundary ((_, a), (offset, b))
      | let left = edgeLast a,
        let right = edgeFirst b,
        left == Just KComment || right == Just KComment,
        left `notElem` map Just [KWhitespace, KExprOpen, KLParen, KLBracket, KLBrace],
        right `notElem` map Just [KWhitespace, KRBracket, KRParen, KRBrace, KColon, KNewline],
        elementWidth a > 0,
        elementWidth b > 0 =
          let sp = mkSpan fid offset offset
           in Just ((infoDiagnostic "G05100" sp "コメントとの間に半角スペースを入れます") {diagFixes = [Fix "半角スペースを入れる" [(sp, " ")]]})
      | otherwise = Nothing
    edgeFirst = \case
      ElemToken t -> Just (tokKind t)
      ElemNode n -> case nodeChildren n of
        (e : _) -> edgeFirst e
        [] -> Nothing
    edgeLast = \case
      ElemToken t -> Just (tokKind t)
      ElemNode n -> case reverse (nodeChildren n) of
        (e : _) -> edgeLast e
        [] -> Nothing
