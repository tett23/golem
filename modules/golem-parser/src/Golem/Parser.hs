{- | The Golem parser (golem-parser ADR 0002): reading, recovering parse,
conversion to the Golem CST, and syntax diagnostics.
-}
module Golem.Parser
  ( parse,
    parseFile,
    parseAst,
    ParserOptions (..),
    defaultParserOptions,
    parseAstWith,
    commentBoundaryInfos,
    labelCode,
  )
where

import Data.ByteString (ByteString)
import Data.ByteString qualified as BS
import Data.List (sortOn)
import Data.Maybe (listToMaybe, mapMaybe)
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Golem.Parser.AST (ArgValue (..), Argument (..), Block (..), DefGroup (..), File (..), Inline (..), Located (..), captionInlines)
import Golem.Parser.CST
import Golem.Parser.Convert (convert)
import Golem.Parser.Generated qualified as G
import Golem.Parser.Lower (concealedSpans, lower, lowerWithin)
import Golem.Parser.Read (readSource)
import Golem.Syntax
import Golem.Syntax.Span (Segment (..))
import Peg.Runtime (SyntaxError (..))

-- | Total and lossless: @render (fst (parse f t)) == t@ for every input.
parse :: FileId -> Text -> (Node, [Diagnostic])
parse fid src =
  let (tree, errs) = G.parseSyntaxRecover src
      cst = convert tree
      recovered = recoverExpressionComments fid cst
      extra = commentDiagnostics fid cst <> recovered <> divDiagnostics fid cst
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
commentDiagnostics :: FileId -> Node -> [Diagnostic]
commentDiagnostics fid = walk False 0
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
                    { diagFixes = [Fix "値を引用符で囲む" [(full, "\"" <> value <> "\"")] | not (T.any (`elem` ['\n', '"']) value)]
                    }
                )
      | otherwise = Nothing
    isSet (ElemToken (Token KIdent "set")) = True
    isSet _ = False

-- An operator before an unclosed expression comment may make PEG backtrack
-- to a shorter expression. Recover its comment from the retained error token.
recoverExpressionComments :: FileId -> Node -> [Diagnostic]
recoverExpressionComments fid = walk False 0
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

-- | Options controlling optional syntax extensions in the parser (root ADR 0703).
newtype ParserOptions = ParserOptions
  { poMath :: Bool
  }
  deriving stock (Eq, Ord, Show)

defaultParserOptions :: ParserOptions
defaultParserOptions = ParserOptions {poMath = False}

-- | Parse and lower to the AST in one step (built-in math disabled).
parseAst :: FileId -> Text -> (File, Node, [Diagnostic])
parseAst = parseAstWith defaultParserOptions

-- | Parse and lower to the AST with explicit syntax options (root ADR 0703).
parseAstWith :: ParserOptions -> FileId -> Text -> (File, Node, [Diagnostic])
parseAstWith opts fid src =
  let (cst, ds) = parse fid src
      ast0 = lower fid cst
   in if poMath opts
        then
          let (ast1, mathDs) = enableMathInAst fid src ast0
           in (ast1, cst, ds <> mathDs)
        else (ast0, cst, ds)

enableMathInAst :: FileId -> Text -> File -> (File, [Diagnostic])
enableMathInAst fid src (File f bs) =
  let (bs', ds) = mapMBlocks bs
   in (File f bs', ds)
  where
    mapMBlocks = foldMList goBlock
    goBlock (Located sp b) = case b of
      Paragraph is -> (\(is', ds) -> (Located sp (Paragraph is'), ds)) (splitMathInlines is)
      Heading lvl is -> (\(is', ds) -> (Located sp (Heading lvl is'), ds)) (splitMathInlines is)
      BulletList items -> (\(items', ds) -> (Located sp (BulletList items'), ds)) (foldMList mapMBlocks items)
      OrderedList items -> (\(items', ds) -> (Located sp (OrderedList items'), ds)) (foldMList mapMBlocks items)
      DefList gs -> (\(gs', ds) -> (Located sp (DefList gs'), ds)) (foldMList goDefGroup gs)
      Table al h rows ->
        let (h', ds1) = foldMList splitMathInlines h
            (rows', ds2) = foldMList (foldMList splitMathInlines) rows
         in (Located sp (Table al h' rows'), ds1 <> ds2)
      -- the attributes whose text is the rest of the line (LineText in Golem.hpeg)
      BlockCommand name args Nothing []
        | locValue name `elem` ["caption", "toc-title"] ->
            (\(args', ds) -> (Located sp (BlockCommand name args' Nothing []), ds)) (splitMathArguments args)
      CodeBlock (Just "tikz") args ls ->
        (\(args', ds) -> (Located sp (CodeBlock (Just "tikz") args' ls), ds)) (foldMList captionArgument args)
      BlockCommand name args prose body ->
        let (prose', ds1) = case prose of
              Nothing -> (Nothing, [])
              Just (Located psp is) -> let (is', ds) = splitMathInlines is in (Just (Located psp is'), ds)
            (body', ds2) = mapMBlocks body
         in (Located sp (BlockCommand name args prose' body'), ds1 <> ds2)
      Attributed attrs body ->
        let (attrs', ds1) = mapMBlocks attrs
            (body', ds2) = case body of
              Nothing -> (Nothing, [])
              Just blk -> let (blk', ds) = goBlock blk in (Just blk', ds)
         in (Located sp (Attributed attrs' body'), ds1 <> ds2)
      Fenced closed body -> (\(body', ds) -> (Located sp (Fenced closed body'), ds)) (mapMBlocks body)
      Quoted body -> (\(body', ds) -> (Located sp (Quoted body'), ds)) (mapMBlocks body)
      ProseFence body -> (\(body', ds) -> (Located sp (ProseFence body'), ds)) (mapMBlocks body)
      _ -> (Located sp b, [])
    goDefGroup (DefGroup ts ds) =
      let (ts', d1) = foldMList splitMathInlines ts
          (ds', d2) = foldMList mapMBlocks ds
       in (DefGroup ts' ds', d1 <> d2)

    foldMList step xs =
      let pairs = map step xs
       in (map fst pairs, concatMap snd pairs)

    bytes = TE.encodeUtf8 src
    written sp = TE.decodeUtf8Lenient (BS.take (spanEnd sp - spanStart sp) (BS.drop (spanStart sp) bytes))

    -- caption= of a tikz fence, read as the text of @caption (root ADR 0782)
    captionArgument :: Located Argument -> (Located Argument, [Diagnostic])
    captionArgument x@(Located sp arg) = case arg of
      Keyword key@(Located ksp "caption") value ->
        let keyword (v, ds) = (Located sp (Keyword key v), ds)
            from = spanEnd ksp + 1
         in case value of
              Word _ -> keyword (captionText sp from (spanEnd sp))
              StringLit _ -> keyword (captionText sp (from + 1) (spanEnd sp - 1))
              CommandArg _ | ([Located _ (Positional v)], ds) <- splitMathArguments [Located sp (Positional value)] -> keyword (v, ds)
              _ -> (x, [])
      _ -> (x, [])

    {- The bytes from from to to as the line of a @caption. The line stands at
    its place in the file, after a paragraph as long as the text before
    it, so that every span is that of the file. The fence and the key are
    longer than the start of the line.
    -}
    captionText :: SrcSpan -> Int -> Int -> (ArgValue, [Diagnostic])
    captionText sp from to =
      let value = written (mkSpan fid from to)
          start = "\n\n@caption "
          line = T.replicate (from - utf8Length start) "a" <> start <> escapedNewlines value
          (cst, ds) = parse fid line
          site = listToMaybe [s | Segment _ _ r <- concat (spanOrigins sp), Just s <- [spanSourceNode r]]
          (File _ blocks, mathDs) = enableMathInAst fid line (maybe lower lowerWithin site fid cst)
          commands = \case
            Located _ (Attributed attrs _) -> attrs
            b -> [b]
          text = case [args | b <- blocks, Located _ (BlockCommand (Located _ "caption") args _ _) <- commands b] of
            args : _ | not (null args && not (null ds)) -> map (fmap plainQuotes) (captionInlines args)
            -- nothing could be read after a syntax error
            _ -> [Located (mkSpan fid from to) ErrorInline]
       in (CaptionArg text, ds <> mathDs)

    -- a backslash and a newline of a string literal are spaces of the same length
    escapedNewlines = T.replace "\\\n" "  " . T.replace "\\\r\n" "   "

    -- \" is the character " in math too
    plainQuotes = \case
      MathInline t -> MathInline (T.pack (quotes (T.unpack t)))
      Command n args slots -> Command n args (map (map (fmap plainQuotes)) slots)
      other -> other
    quotes = \case
      '\\' : '"' : rest -> '"' : quotes rest
      '\\' : c : rest -> '\\' : c : quotes rest
      c : rest -> c : quotes rest
      [] -> []

    {- The math in the text of @caption and @toc-title (root ADR 0639). Its
    words are arguments, and an escaped character is a word without its
    backslash, so the TeX is read from the source: a word written with a
    backslash is an escape, whose $ is no delimiter. A string literal is
    text, and any space between two arguments is one space.
    -}
    splitMathArguments :: [Located Argument] -> ([Located Argument], [Diagnostic])
    splitMathArguments [] = ([], [])
    splitMathArguments (x@(Located sp arg) : rest) = case arg of
      Positional (CommandArg i) ->
        let (is, ds1) = splitMathInlines [i]
            (rest', ds2) = splitMathArguments rest
         in ([Located sp (Positional (CommandArg i')) | i' <- is] <> rest', ds1 <> ds2)
      Positional (Word t)
        | Just before <- dollarIn x ->
            let openOff = spanStart sp + utf8Length before
                word from to w = [Located (mkSpan fid from to) (Positional (Word w)) | not (T.null w)]
                afterOpen = word (openOff + 1) (spanEnd sp) (T.drop (T.length before + 1) t) <> rest
             in case closeMath (openOff + 1) "" afterOpen of
                  Just (inner, closeOff, tailText, remaining) ->
                    let (rest', ds) = splitMathArguments (word (closeOff + 1) (closeOff + 1 + utf8Length tailText) tailText <> remaining)
                        beforeArgs = word (spanStart sp) openOff before
                        full = mkSpan fid openOff (closeOff + 1)
                        -- an empty formula stays as an error, so that the text is not taken for none
                        (math, emptyDs)
                          | T.null inner = (Located full ErrorInline, [diagnostic "G02801" Error full "空の数式です"])
                          | otherwise = (Located (mkSpan fid (openOff + 1) closeOff) (MathInline inner), [])
                     in (beforeArgs <> (Located full (Positional (CommandArg math)) : rest'), emptyDs <> ds)
                  Nothing ->
                    let (rest', ds) = splitMathArguments rest
                     in (x : rest', diagnostic "G02800" Error (mkSpan fid openOff (openOff + 1)) "数式の閉じる $ がありません" : ds)
      _ -> let (rest', ds) = splitMathArguments rest in (x : rest', ds)

    -- the text of a word before its first $; none for an escape
    dollarIn (Located sp arg) = case arg of
      Positional (Word t)
        | not ("\\" `T.isPrefixOf` written sp),
          (before, after) <- T.breakOn "$" t,
          not (T.null after) ->
            Just before
      _ -> Nothing

    -- the TeX up to the closing $, its offset, the rest of its word and the arguments after it
    closeMath :: Int -> Text -> [Located Argument] -> Maybe (Text, Int, Text, [Located Argument])
    closeMath _ _ [] = Nothing
    closeMath end acc (x@(Located sp arg) : rest) = case arg of
      Positional (Word t)
        | Just chunk <- dollarIn x ->
            Just (acc' <> chunk, spanStart sp + utf8Length chunk, T.drop (T.length chunk + 1) t, rest)
        | otherwise -> closeMath (spanEnd sp) (acc' <> written sp) rest
      Positional (StringLit _) -> closeMath (spanEnd sp) (acc' <> written sp) rest
      _ -> Nothing
      where
        acc' = acc <> (if spanStart sp > end then " " else "")

    utf8Length = BS.length . TE.encodeUtf8

    splitMathInlines :: [Located Inline] -> ([Located Inline], [Diagnostic])
    splitMathInlines [] = ([], [])
    splitMathInlines (x@(Located sp inl) : rest) = case inl of
      Command name@(Located _ cmdName) args slots
        | cmdName `elem` ["code", "url", "href", "cid", "vs", "raw", "include"] ->
            let (rest', ds) = splitMathInlines rest
             in (x : rest', ds)
        | cmdName `elem` ["ruby", "index"] ->
            case slots of
              s1 : sRest ->
                let (s1', ds1) = splitMathInlines s1
                    (rest', ds2) = splitMathInlines rest
                 in (Located sp (Command name args (s1' : sRest)) : rest', ds1 <> ds2)
              [] ->
                let (rest', ds) = splitMathInlines rest
                 in (x : rest', ds)
        | otherwise ->
            let (slots', ds1) = foldMList splitMathInlines slots
                (rest', ds2) = splitMathInlines rest
             in (Located sp (Command name args slots') : rest', ds1 <> ds2)
      Text t
        | T.any (== '$') t ->
            let (before, afterDollar) = T.breakOn "$" t
                beforeBytes = BS.length (TE.encodeUtf8 before)
                openOff = spanStart sp + beforeBytes
                afterText = T.drop 1 afterDollar
                afterSpan = mkSpan fid (openOff + 1) (spanEnd sp)
                beforeNode = [Located (mkSpan fid (spanStart sp) openOff) (Text before) | not (T.null before)]
                (resNodes, ds1, remaining) = collectMath openOff (Located afterSpan (Text afterText) : rest)
                (rest', ds2) = splitMathInlines remaining
             in (beforeNode <> resNodes <> rest', ds1 <> ds2)
      _ ->
        let (rest', ds) = splitMathInlines rest
         in (x : rest', ds)

    collectMath :: Int -> [Located Inline] -> ([Located Inline], [Diagnostic], [Located Inline])
    collectMath openOff = go ""
      where
        go acc [] =
          let errSp = mkSpan fid openOff (openOff + 1)
           in ([Located errSp (Text ("$" <> acc))], [diagnostic "G02800" Error errSp "数式の閉じる $ がありません"], [])
        go acc (Located sp inl : xs) = case inl of
          Text t ->
            case T.breakOn "$" t of
              (chunk, after)
                | not (T.null after) ->
                    let inner = acc <> chunk
                        chunkBytes = BS.length (TE.encodeUtf8 chunk)
                        closeOff = spanStart sp + chunkBytes
                        innerSpan = mkSpan fid (openOff + 1) closeOff
                        fullSpan = mkSpan fid openOff (closeOff + 1)
                        tailText = T.drop 1 after
                        tailSpan = mkSpan fid (closeOff + 1) (spanEnd sp)
                        tailNodes = [Located tailSpan (Text tailText) | not (T.null tailText)]
                     in if T.null inner
                          then ([], [diagnostic "G02801" Error fullSpan "空の数式です"], tailNodes <> xs)
                          else ([Located innerSpan (MathInline inner)], [], tailNodes <> xs)
                | otherwise -> go (acc <> t) xs
          Escaped c -> go (acc <> "\\" <> T.singleton c) xs
          SoftBreak -> go (acc <> "\n") xs
          _ ->
            let errSp = mkSpan fid openOff (openOff + 1)
             in ([Located errSp (Text ("$" <> acc))], [diagnostic "G02800" Error errSp "数式の閉じる $ がありません"], Located sp inl : xs)

-- | Reading stage followed by 'parse'.
parseFile :: FileId -> ByteString -> Either [Diagnostic] (Node, [Diagnostic])
parseFile fid bs = parse fid <$> readSource fid bs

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
