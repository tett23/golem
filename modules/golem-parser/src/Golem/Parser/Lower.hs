-- | Lowering the CST to the AST (golem-parser ADR 0005).
module Golem.Parser.Lower
  ( lower,
    lowerWithin,
    concealedSource,
    concealedSpans,
    numberWord,
  )
where

import Data.ByteString qualified as BS
import Data.Char (isDigit, ord)
import Data.List (find, sortOn, tails)
import Data.Maybe (fromMaybe, isNothing, listToMaybe, mapMaybe)
import Data.Ratio ((%))
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Golem.Parser.AST
import Golem.Parser.CST
import Golem.Parser.Math (MathContent (..), Picture (..), blankTeX, mathContent, mathTeX, oneLineTeX)
import Golem.Syntax.Span
import Golem.Syntax.Text (isSpaceTab)

-- A CST with absolute spans.
data P
  = PN !SyntaxKind !SrcSpan [P]
  | PT !SyntaxKind !SrcSpan !Text

pspan :: P -> SrcSpan
pspan (PN _ s _) = s
pspan (PT _ s _) = s

pkind :: P -> SyntaxKind
pkind (PN k _ _) = k
pkind (PT k _ _) = k

isTriviaP :: P -> Bool
isTriviaP p = pkind p `elem` [KWhitespace, KComment, KNewline]

significant :: [P] -> [P]
significant = filter (not . isTriviaP)

{- | Lower a CST parsed from LF or CRLF source and retain the original UTF-8 byte
ranges of its written characters and their CST nodes for the source map
(root ADR 0663). The origins take no part in comparing or showing spans.
-}
lower :: FileId -> Node -> File
lower fid = lowerAnnotated fid . annotate (const id) fid Nothing

{- | As 'lower', for the CST of a part of a file read again (root ADR 0782):
the written characters are in the given node of the CST of the file. What
the file has in a range is the text of a string literal, whose escaped
newlines the text read again does not have (root ADR 0787).
-}
lowerWithin :: (SrcSpan -> Text) -> Maybe SourceNode -> FileId -> Node -> File
lowerWithin inFile site fid = lowerAnnotated fid . annotate (const . inFile) fid site

annotate :: (SrcSpan -> Text -> Text) -> FileId -> Maybe SourceNode -> Node -> P
annotate literal fid within = descend [] 0
  where
    descend steps start n =
      let range = mkSpan fid start (start + nodeWidth n)
          site = fromMaybe (SourceNode (reverse steps) range) within
          child (ChildNode offset step c) = descend (step : steps) offset c
          child (ChildToken offset t) =
            let text = tokText t
                kind = tokKind t
                sp = mkSpan fid offset (offset + utf8Len text)
                writtenSpan = sp {spanSourceNode = Just site}
                traced = case kind of
                  KEscape -> tokenOrigins writtenSpan
                  KText -> verbatimOrigins writtenSpan text
                  KWord -> verbatimOrigins writtenSpan text
                  KString -> writtenSpan
                  KCodeText -> verbatimOrigins writtenSpan text
                  KDollar -> verbatimOrigins writtenSpan text
                  KMathText | nodeKind n == NDisplayMath -> verbatimOrigins writtenSpan text
                  _ -> sp
             in PT kind traced (if kind `elem` [KString, KSymbol] then literal sp text else text)
       in PN (nodeKind n) range (map child (indexedChildrenAt start n))

lowerAnnotated :: FileId -> P -> File
lowerAnnotated fid = \case
  PN _ _ cs -> File fid (blocks cs)
  PT {} -> File fid []

{- | Preserve offsets and newlines while removing the bytes of hidden content
from diagnostic excerpts (root ADR 0589). The editing CST remains lossless.
-}
concealedSource :: FileId -> Node -> Text -> Text
concealedSource fid root source
  | not (T.isInfixOf "[hide" source || T.isInfixOf "@hide" source) = source
  | otherwise =
      case sortOn spanStart (known <> missingSlots <> fencedBodies) of
        [] -> source
        spans -> TE.decodeUtf8 (BS.concat (mask 0 bytes spans))
  where
    bytes = TE.encodeUtf8 source
    known = concealedSpans fid root
    mask _ rest [] = [rest]
    mask off rest (s : ss)
      | spanEnd s <= off = mask off rest ss
      | otherwise =
          let start = max off (spanStart s)
              (before, after) = BS.splitAt (start - off) rest
              (hidden, remaining) = BS.splitAt (spanEnd s - start) after
           in before : maskBytes hidden : mask (spanEnd s) remaining ss
    maskBytes = TE.encodeUtf8 . T.map invisible . TE.decodeUtf8
    invisible c
      | c == '\n' = '\n'
      | ord c < 0x80 = ' '
      | ord c < 0x800 = '\x00A0'
      | ord c < 0x10000 = '\x2007'
      | otherwise = '\xE0020'
    rows = BS.split 10 bytes
    locatedLines = zip (scanl (\n line -> n + BS.length line + 1) 0 rows) rows
    missingSlots = slots 0 bytes
    slots off rest =
      case BS.breakSubstring "[hide" rest of
        (_, tailBytes) | BS.null tailBytes -> []
        (before, tailBytes) ->
          let commandStart = off + BS.length before
              after = BS.drop 5 tailBytes
              continued = slots (commandStart + 5) after
              argument = BS.takeWhile (`notElem` [10, 93]) after
           in case (BS.uncons after, BS.elemIndex 58 argument) of
                (Just (separator, _), Just at)
                  | separator `elem` [9, 32, 58],
                    let body = commandStart + 6 + at,
                    not (any (\span' -> spanStart span' <= body && body <= spanEnd span') known) ->
                      let sameLine = BS.takeWhile (/= 10) (BS.drop (at + 1) after)
                       in case BS.elemIndex 93 sameLine of
                            Nothing -> [mkSpan fid body (BS.length bytes)]
                            Just close -> mkSpan fid body (body + close) : slots (body + close + 1) (BS.drop (at + close + 2) after)
                _ -> continued
    fencedBodies =
      [ mkSpan fid body end
      | ((_, commandLine), (open, fence) : following) <- zip locatedLines (tails (drop 1 locatedLines)),
        let trimmed = BS.dropWhile blank commandLine,
        isHideCommand trimmed,
        BS.dropWhileEnd blank (BS.dropWhile blank fence) == ":::",
        let body = open + BS.length fence + 1
            end = maybe (BS.length bytes) fst (find (\(_, row) -> BS.dropWhileEnd blank (BS.dropWhile blank row) == ":::") following)
      ]
    isHideCommand line =
      case BS.stripPrefix "@hide" line of
        Just rest -> maybe True (blank . fst) (BS.uncons rest)
        Nothing -> False
    blank b = b == 9 || b == 32

concealedSpans :: FileId -> Node -> [SrcSpan]
concealedSpans fid = walk . annotate (const id) fid Nothing
  where
    walk (PN NInlineCommand _ cs)
      | commandName cs == "hide" = [pspan slot | slot@(PN NProseSlot _ _) <- cs]
    walk (PN NBlockCommand _ cs)
      | commandName cs == "hide" = [pspan body | body@(PN NCommandBody _ _) <- cs]
    walk (PN NAttributed _ cs) =
      let commandNodes = [c | c@(PN NBlockCommand _ _) <- cs]
          muted = [pspan c | group <- commandGroups commandNodes, c <- concealedCommands group]
          privateTarget = hiddenTarget cs
          seen p
            | pspan p `elem` muted = [pspan p]
            | privateTarget = hiddenOrWalk p
            | otherwise = walk p
       in concatMap seen cs
    walk (PN _ _ cs) = concatMap walk cs
    walk PT {} = []
    hiddenOrWalk (PN NDiv _ cs) =
      case [s | PT KDivMark s _ <- cs] of
        [l, r] -> [mkSpan fid (spanEnd l) (spanStart r)]
        [l] -> [mkSpan fid (spanEnd l) (maximum (spanEnd l : map (spanEnd . pspan) cs))]
        _ -> []
    hiddenOrWalk p
      | isBlockNode p && pkind p /= NBlockCommand = [pspan p]
      | otherwise = walk p

commandName :: [P] -> Text
commandName cs = fromMaybe "" (listToMaybe [t | PT KIdent _ t <- cs])

hiddenTarget :: [P] -> Bool
hiddenTarget cs = case reverse (commandGroups [c | c@(PN NBlockCommand _ _) <- cs]) of
  lastGroup : _ ->
    any takesHiddenBody lastGroup
      || (any ((== NDiv) . pkind) cs && maybe False coordinateHide (listToMaybe (reverse lastGroup)))
  [] -> False

coordinateHide :: P -> Bool
coordinateHide (PN NBlockCommand _ cs) = commandName cs == "hide" && pageCoordinates cs
coordinateHide _ = False

takesHiddenBody :: P -> Bool
takesHiddenBody (PN NBlockCommand _ cs) =
  commandName cs == "hide" && not (any ((== NCommandBody) . pkind) cs) && not (pageCoordinates cs)
takesHiddenBody _ = False

concealedCommands :: [P] -> [P]
concealedCommands = drop 1 . dropWhile (not . takesHiddenBody)

commandGroups :: [P] -> [[P]]
commandGroups xs = case break hasBody xs of
  (before, commandNode : rest) -> (before <> [commandNode]) : (if null rest then [] else commandGroups rest)
  (before, []) -> [before | not (null before)]
  where
    hasBody (PN _ _ cs) = any ((== NCommandBody) . pkind) cs
    hasBody PT {} = False

pageCoordinates :: [P] -> Bool
pageCoordinates cs = not (null [() | PN NKeywordArgument _ ks <- cs, PT KWord _ "page" : _ <- [significant ks]])

mutedBlocks :: [P] -> [Located Block]
mutedBlocks cs =
  [Located (coverSpan (map pspan cs)) ErrorBlock | any (\p -> not (isTriviaP p) && pkind p /= NBlankLines) cs]

-- ------------------------------------------------------------------ blocks

blocks :: [P] -> [Located Block]
blocks = concatMap $ \case
  p@(PN NAttributed _ _) -> attributed p
  p -> maybe [] pure (block p)

block :: P -> Maybe (Located Block)
block p@(PN k sp cs) = case k of
  NSeparatorLine -> Just (Located sp (Separator "default"))
  NParagraph -> case inlines cs of
    [] -> Nothing
    is -> Just (Located sp (Paragraph is))
  NHeading -> Just (Located sp (Heading (headingLevel cs) (inlines [c | c <- cs, pkind c /= KHash])))
  NBulletList -> Just (Located sp (BulletList (items cs)))
  NOrderedList -> Just (Located sp (OrderedList (items cs)))
  NDefList -> Just (Located sp (DefList [defGroup gs | PN NDefGroup _ gs <- cs]))
  NTable -> Just (Located sp (table cs))
  NCodeBlock -> Just (Located sp (codeBlock cs))
  NDisplayMath -> Just (displayMath sp cs)
  -- the paragraphs of a quote or of a fence of prose (root ADR 0696)
  NQuote -> Just (Located sp (Quoted (blocks cs)))
  NProseBlock
    | "prose" `elem` [t | PT KWord _ t <- cs] -> Just (Located sp (ProseFence (blocks cs)))
    | otherwise -> Just (Located sp (Quoted (blocks cs)))
  -- 'blocks' takes every group of the node; a group is never the body of another
  NAttributed -> listToMaybe (attributed p)
  NBlockCommand -> Just (blockCommand p)
  NErrorNode -> Just (Located sp ErrorBlock)
  _ -> Nothing
block (PT KError sp _) = Just (Located sp ErrorBlock)
block PT {} = Nothing

headingLevel :: [P] -> Int
headingLevel cs = case [t | PT KHash _ t <- cs] of
  (t : _) -> T.length t
  [] -> 1

items :: [P] -> [ListItem]
items cs = [item ics | PN NListItem _ ics <- cs]
  where
    item ics =
      let (first, rest) = break isBlockNode (dropMarker ics)
          firstPara = case inlines first of
            [] -> []
            -- the empty lines after the line are not of the paragraph, as of one outside a list (root ADR 0783)
            is -> [Located (coverSpan (pspan <$> filter ((/= NBlankLines) . pkind) first)) (Paragraph is)]
       in firstPara <> blocks rest
    dropMarker = filter (\c -> pkind c `notElem` [KDash, KPlus])

isBlockNode :: P -> Bool
isBlockNode = \case
  PN k _ _ -> k `elem` [NParagraph, NSeparatorLine, NHeading, NBulletList, NOrderedList, NDefList, NTable, NCodeBlock, NDisplayMath, NQuote, NProseBlock, NAttributed, NBlockCommand, NErrorNode]
  PT KError _ _ -> True
  _ -> False

coverSpan :: [SrcSpan] -> SrcSpan
coverSpan [] = mkSpan (FileId 0) 0 0
coverSpan sps@(s0 : _) = mkSpan (spanFile s0) (minimum (map spanStart sps)) (maximum (map spanEnd sps))

defGroup :: [P] -> DefGroup
defGroup cs =
  DefGroup
    { dgTerms = [inlines [c | c <- tcs, pkind c /= KEquals] | PN NDefTerm _ tcs <- cs],
      dgDefs = [blocks bcs | PN NDefBody _ bcs <- cs]
    }

table :: [P] -> Block
table cs =
  let rows = [[inlines (trimStart ccs) | PN NTableCell _ ccs <- rcs] | PN NTableRow _ rcs <- cs]
      aligns = concat [[alignment t | PT KDelim _ t <- dcs] | PN NTableDelimiter _ dcs <- cs]
   in case rows of
        (h : body) -> Table aligns h body
        [] -> Table aligns [] []
  where
    alignment t =
      let s = T.strip t
       in case (T.isPrefixOf ":" s, T.isSuffixOf ":" s) of
            (True, True) -> AlignCenter
            (True, False) -> AlignLeft
            (False, True) -> AlignRight
            _ -> AlignDefault

codeBlock :: [P] -> Block
codeBlock cs =
  let lang = case [Located sp t | PT KWord sp t <- cs] of
        (t : _) -> Just t
        [] -> Nothing
   in CodeBlock lang (arguments (significant cs)) (codeLines (indentOf cs) KCodeText cs)

{- | A formula between $$ (root ADR 0785): the fence without a language after
@math that has the same lines, the $$ that opens in the place of the @math.
One without a character is an error, which the parser reports.
-}
displayMath :: SrcSpan -> [P] -> Located Block
displayMath sp cs
  | maybe False blankTeX oneLine = Located sp ErrorBlock
  | otherwise =
      let mark = coverSpan (take 1 [s | PT KDollar s _ <- cs])
       in Located sp (Attributed [Located mark (BlockCommand (Located mark "math") [] Nothing [])] (Just (Located sp (CodeBlock Nothing [] (codeLines (maybe (indentOf cs) (const 0) oneLine) KMathText cs)))))
  where
    oneLine = oneLineTeX [(pkind c, written c) | c <- cs]

-- | The number of the spaces before a block.
indentOf :: [P] -> Int
indentOf cs = sum [T.length t | PT KWhitespace _ t <- takeWhile ((== KWhitespace) . pkind) cs]

-- | The lines of the tokens of a kind in a block, without its indentation.
codeLines :: Int -> SyntaxKind -> [P] -> [Located Text]
codeLines ind kind cs =
  [ let deindented = stripIndent ind t
        text = dropNewline deindented
        consumed = T.length t - T.length deindented
        range = withoutNewline sp t
     in Located (cutOrigins sp t consumed (consumed + T.length text) range) text
  | PT k sp t <- cs,
    k == kind
  ]
  where
    stripIndent n t = let (pre, rest) = T.splitAt n t in if T.all (== ' ') pre then rest else t
    -- the newline of a code line is LF or CRLF (root ADR 0685)
    newlineLength t
      | "\r\n" `T.isSuffixOf` t = 2
      | "\n" `T.isSuffixOf` t = 1
      | otherwise = 0
    dropNewline t = T.dropEnd (newlineLength t) t
    withoutNewline sp t = mkSpan (spanFile sp) (spanStart sp) (spanEnd sp - newlineLength t)

{- | The commands written in a row and their body (root ADR 0459). A
command with an indented body ends the commands: those after it are
another group. The last group takes the next block, or the blocks between
::: lines.
-}
attributed :: P -> [Located Block]
attributed (PN _ sp cs) =
  let cmds = [c | c@(PN NBlockCommand _ _) <- cs]
      target = case [c | c <- cs, (isBlockNode c && pkind c /= NBlockCommand) || pkind c == NDiv] of
        (PN NDiv dsp dcs : _) ->
          let closed = length [() | PT KDivMark _ _ <- dcs] == 2
              contents = if hiddenTarget cs then mutedBlocks (filter ((/= KDivMark) . pkind) dcs) else blocks dcs
           in Just (Located dsp (Fenced closed contents))
        (b : _) | hiddenTarget cs -> Just (Located (pspan b) ErrorBlock)
        (b : _) -> block b
        [] -> Nothing
      groups = commandGroups cmds
      lastIndex = length groups - 1
      one i g =
        let hidden = concealedCommands g
            visible = take (length g - length hidden) g
            fence =
              case (i == lastIndex, target, reverse visible) of
                (True, Just (Located at Fenced {}), lastCommand : _)
                  | coordinateHide lastCommand -> Just (pspan lastCommand, at)
                _ -> Nothing
            t = if i == lastIndex && isNothing fence then target else Nothing
            groupSpan = coverSpan (map pspan g <> maybe [] (pure . locSpan) t)
            rects = map lowerCoordinates (filter coordinateHide visible)
            lowerCoordinates commandNode = case (fence, blockCommand commandNode) of
              (Just (commandAt, bodyAt), Located at (BlockCommand n args prose bs))
                | at == commandAt ->
                    Located at (BlockCommand n args prose (bs <> [Located bodyAt ErrorBlock]))
              (_, ordinary) -> ordinary
            lcs = map (lowerCommand hidden) (filter (not . coordinateHide) visible)
            lowerCommand payload commandNode = case blockCommand commandNode of
              Located at (BlockCommand n args prose bs)
                | takesHiddenBody commandNode ->
                    Located at (BlockCommand n args prose (bs <> mutedBlocks payload))
              ordinary -> ordinary
         in case (lcs, t) of
              ([], _) -> rects <> maybe [] pure t
              ([single], Nothing) -> rects <> [single]
              -- the @math that a $$ stands for is the last of the attributes (root ADR 0785)
              (_, Just (Located _ (Attributed own body))) -> rects <> [Located groupSpan (Attributed (lcs <> own) body)]
              _ -> rects <> [Located groupSpan (Attributed lcs t)]
   in case groups of
        [] -> [Located sp ErrorBlock]
        _ -> concat (zipWith one [0 :: Int ..] groups)
attributed p = [Located (pspan p) ErrorBlock]

blockCommand :: P -> Located Block
blockCommand (PN _ sp cs) =
  let sig = significant cs
   in case [(s, t) | PT KIdent s t <- sig] of
        ((_, "set") : (vsp, var) : _)
          | any ((== KEquals) . pkind) sig ->
              Located sp (SetVar (Located vsp var) (exprOf sp [c | c <- sig, isExprNode c]))
        ((nsp, name) : _) ->
          let prose = case [Located psp (inlines pcs) | PN NBlockProse psp pcs <- cs] of
                p : _ -> Just p
                [] -> Nothing
           in Located sp (BlockCommand (Located nsp name) (arguments sig) prose (concat [if name == "hide" then mutedBlocks bcs else blocks bcs | PN NCommandBody _ bcs <- cs]))
        [] -> Located sp ErrorBlock
blockCommand p = Located (pspan p) ErrorBlock

-- ------------------------------------------------------------------ inlines

{- | A newline between the lines of a paragraph or a prose slot becomes
'SoftBreak' (docs/adr ADR 0003); the newline that ends the inlines does not.
A hard break stays even at the edges; the evaluation reports it there
(docs/adr ADR 0016).
-}
inlines :: [P] -> [Located Inline]
inlines = inlinesWithin False

inlinesWithin :: Bool -> [P] -> [Located Inline]
inlinesWithin inCode = joinText . dropEdgeBreaks . concatMap (inline inCode) . trimEnds
  where
    dropEdgeBreaks = reverse . dropWhile isBreak . reverse . dropWhile isBreak
    isBreak (Located _ SoftBreak) = True
    isBreak _ = False

{- | Whitespace at the end of a line, and at the end of the inlines (a
block's last line, a table cell, a prose slot) is not text (ADR 0006).
Escaped spaces are separate tokens and stay.
-}
trimEnds :: [P] -> [P]
trimEnds = \case
  [] -> []
  -- the line after a hard break starts without spaces and tabs (docs/adr ADR 0016)
  (h@(PN NHardBreak _ _) : PT KText sp t : rest) ->
    let t' = T.dropWhile isSpaceTab t
        start = T.length t - T.length t'
        sp' = cutOrigins sp t start (T.length t) (mkSpan (spanFile sp) (spanEnd sp - utf8Len t') (spanEnd sp))
     in h : trimEnds ([PT KText sp' t' | not (T.null t')] <> rest)
  (PT KText sp t : rest)
    | atLineEnd rest ->
        let t' = T.dropWhileEnd isSpaceTab t
            sp' = cutOrigins sp t 0 (T.length t') (mkSpan (spanFile sp) (spanStart sp) (spanEnd sp - utf8Len (T.drop (T.length t') t)))
         in [PT KText sp' t' | not (T.null t')] <> trimEnds rest
  (p : rest) -> p : trimEnds rest
  where
    atLineEnd = \case
      [] -> True
      (PT KNewline _ _ : _) -> True
      (PN NHardBreak _ _ : _) -> True
      (PT KWhitespace _ _ : more) -> atLineEnd more
      _ -> False

-- | Whitespace at the start of a table cell (ADR 0006).
trimStart :: [P] -> [P]
trimStart = \case
  (PT KText sp t : rest) ->
    let t' = T.dropWhile isSpaceTab t
        start = T.length t - T.length t'
        sp' = cutOrigins sp t start (T.length t) (mkSpan (spanFile sp) (spanEnd sp - utf8Len t') (spanEnd sp))
     in [PT KText sp' t' | not (T.null t')] <> rest
  (PT KWhitespace _ _ : rest) -> trimStart rest
  ps -> ps

utf8Len :: Text -> Int
utf8Len = BS.length . TE.encodeUtf8

inline :: Bool -> P -> [Located Inline]
inline inCode = \case
  PT KText sp t -> [Located sp (Text t)]
  -- a $ or $$ that does not close (root ADR 0785)
  PT KDollar sp t -> [Located sp (Text t)]
  -- the escaped character stays apart from the text (golem-parser ADR 0010)
  PT KEscape sp t -> case T.uncons (T.drop 1 t) of
    Just (c, rest) | T.null rest -> [Located sp (Escaped c)]
    _ -> [Located sp (Text (T.drop 1 t))]
  PT KProofComment sp t -> [Located sp (ProofComment (proofText t))]
  PT KError sp _ -> [Located sp ErrorInline]
  PT KNewline sp _ -> [Located sp SoftBreak]
  PT {} -> []
  PN NBlankLines _ _ -> []
  PN NExpr sp cs -> [Located sp (Expr (exprOf sp (filter isExprNode cs)))]
  PN NMath sp cs -> [math sp cs]
  p@(PN NInlineCommand sp cs)
    | inCode,
      name : _ <- [t | PT KIdent _ t <- cs],
      name `elem` ["kern", "ivs", "cid", "ot-features", "font-axes"] ->
        [Located sp (Text (written p))]
    | otherwise -> [commandWithin inCode p]
  -- from the backslash to the end of the newline; the newline is no SoftBreak
  PN NHardBreak sp cs ->
    let end = case [spanEnd s | PT KNewline s _ <- cs] of
          (e : _) -> e
          [] -> spanEnd sp
     in [Located (mkSpan (spanFile sp) (spanStart sp) end) HardBreak]
  PN NErrorNode sp _ -> [Located sp ErrorInline]
  PN _ _ cs -> concatMap (inline inCode) cs

{- | A formula or a picture of TikZ, whose span is that of its TeX (root ADR
0784, root ADR 0786). One that the parser reports is an error, so that it is
not evaluated. A formula with an alternate text, which only a picture takes,
is the command as it is written, for the evaluation to report.
-}
math :: SrcSpan -> [P] -> Located Inline
math sp cs = case mathTeX [(pkind c, written c) | c <- cs] of
  Just tex | Right content <- mathContent (KRBracket `elem` map pkind cs) tex -> case content of
    MathPicture p -> Located texSpan (TikzInline alt (map piece (linesIn tex (picBody p))) (piece <$> picOptions p))
      where
        piece range@(from, to) = Located (texRange range) (T.take (to - from) (T.drop from tex))
    MathFormula
      | null args -> formula
      | otherwise -> Located sp (Command (Located (coverSpan [pspan c | c <- cs, pkind c == KIdent]) "math") args [[formula]])
      where
        formula = Located texSpan (MathInline tex)
  _ -> Located sp ErrorInline
  where
    args = arguments (significant cs)
    alt = listToMaybe [t | Located _ (Keyword _ (StringLit t)) <- args]
    texParts = [c | c <- cs, pkind c `elem` [KMathText, KNewline]]
    texSpan = coverSpan (map pspan texParts)
    -- the lines of a range of the TeX, each without its newline
    linesIn tex (from, to) = case T.breakOn "\n" (T.take (to - from) (T.drop from tex)) of
      (line, rest)
        | T.null rest -> [(from, to)]
        | end <- from + T.length line -> (from, end) : linesIn tex (end + 1, to)
    -- where a range of the characters of the TeX, inside a line, is written
    texRange (from, to) = go 0 texParts
      where
        go _ [] = (coverSpan [texSpan]) {spanStart = spanEnd texSpan}
        go at (c : rest)
          | n <- T.length (texOf c), from > at + n || (from == at + n && not (null rest) && pkind c == KNewline) = go (at + n) rest
          | otherwise =
              let bytes = utf8Len . (`T.take` texOf c)
                  start = spanStart (pspan c)
               in mkSpan (spanFile (pspan c)) (start + bytes (from - at)) (start + bytes (to - at))
    texOf c = if pkind c == KNewline then "\n" else written c

-- | The text of a proof comment, its CRLF read as LF (root ADR 0685).
proofText :: Text -> Text
proofText = T.strip . T.replace "\r\n" "\n" . dropEnd . T.drop 3
  where
    dropEnd t = fromMaybe t (T.stripSuffix "%%" t)

command :: P -> Located Inline
command = commandWithin False

commandWithin :: Bool -> P -> Located Inline
commandWithin inCode (PN _ sp cs) =
  let sig = significant cs
      name = case [Located s t | PT KIdent s t <- sig] of
        (n : _) -> n
        [] -> Located sp ""
      args = arguments sig
      code = inCode || locValue name == "code" || (locValue name == "style" && codeArg args)
      slots =
        [ if locValue name == "hide" then [Located ssp ErrorInline | not (all isTriviaP scs)] else inlinesWithin code scs
        | PN NProseSlot ssp scs <- cs
        ]
   in Located sp (Command name args slots)
  where
    codeArg (Located _ (Positional (Word "code")) : _) = True
    codeArg (Located _ (Positional (StringLit "code")) : _) = True
    codeArg _ = False
commandWithin _ p = Located (pspan p) ErrorInline

-- | Code keeps the exact spelling of a [kern] command (root ADR 0551).
written :: P -> Text
written (PT kind _ t)
  | kind `elem` [KString, KSymbol], (mark, quoted) <- T.breakOn "\"" t, Just before <- T.stripSuffix "\\" mark = before <> "\"" <> T.pack (map snd (outerCharacters (T.dropEnd 2 (T.drop 1 quoted)))) <> "\""
  | otherwise = t
written (PN _ _ cs) = foldMap written cs

arguments :: [P] -> [Located Argument]
arguments = mapMaybe arg
  where
    arg = \case
      PN NArgument sp acs -> case significant acs of
        (v : _) -> Located (argumentOrigins sp v) . Positional <$> argValue v
        [] -> Nothing
      PN NKeywordArgument sp acs -> case significant acs of
        (PT KWord ksp k : _ : v : _) -> Located (argumentOrigins sp v) . Keyword (Located ksp k) <$> argValue v
        _ -> Nothing
      PN NSplatArgument sp acs ->
        let isDouble = any (\case PT KStar _ t -> t == "**["; _ -> False) acs
            e = exprOf sp (filter isExprNode acs)
         in Just (Located sp (if isDouble then SplatKeyword e else SplatPositional e))
      _ -> Nothing

-- Literal arguments can become document text, including ruby readings.
argumentOrigins :: SrcSpan -> P -> SrcSpan
argumentOrigins sp = \case
  PT KWord raw t -> joinOrigins [(raw, t)] sp
  PT KDollar raw t -> joinOrigins [(raw, t)] sp
  PT KString raw t
    | Just nodeSite <- spanSourceNode raw ->
        let walk _ [] = []
            walk offset ((mark, c) : rest) =
              let end = offset + mark + utf8Len (T.singleton c)
                  range = (mkSpan (spanFile raw) offset end) {spanSourceNode = Just nodeSite}
                  kind = if mark > 0 then TokenSegment else OneToOneSegment
               in Segment kind 1 range : walk end rest
            open = if inCaption t then 2 else 1
         in withOrigins (walk (spanStart raw + open) (quotedCharacters t)) sp
  _ -> sp

argValue :: P -> Maybe ArgValue
argValue = \case
  PT KString _ t -> Just (StringLit (unquote t))
  PT KSymbol sp t -> Just (ExprArg (Located sp (ESymbol (unquoteSymbol t))))
  PT KWord _ t -> Just (Word t)
  -- an escaped character in the text of @caption or @toc-title is the character (docs/markup.md)
  PT KEscape _ t -> Just (Word (T.drop 1 t))
  PT KDollar _ t -> Just (Word t)
  PN NExpr sp cs -> Just (ExprArg (Located sp (locValue (exprOf sp (filter isExprNode cs)))))
  p@(PN NInlineCommand _ _) -> Just (CommandArg (command p))
  PN NMath sp cs -> Just (CommandArg (math sp cs))
  _ -> Nothing

unquoteSymbol :: Text -> Text
unquoteSymbol raw =
  let t = T.drop 1 raw
   in if T.isPrefixOf "\"" t || inCaption t then unquote t else t

unquote :: Text -> Text
unquote = T.pack . map snd . quotedCharacters

{- | Whether a string literal is written \"…\", inside the string literal of
a caption= (root ADR 0787).
-}
inCaption :: Text -> Bool
inCaption = T.isPrefixOf "\\"

{- | The characters of a string literal, each with the bytes of its escape
before it.
-}
quotedCharacters :: Text -> [(Int, Char)]
quotedCharacters literal
  | inCaption literal = inner (outerCharacters (T.dropEnd 2 (T.drop 2 literal)))
  | otherwise = go (T.unpack (T.dropEnd 1 (T.drop 1 literal)))
  where
    -- the escapes of the literal left when those of the caption= are gone
    inner ((mark, '\\') : (mark', c) : rest) = (mark + 1 + mark', c) : inner rest
    inner (c : rest) = c : inner rest
    inner [] = []
    -- an escaped CRLF is a newline, as an escaped LF, and its escape is
    -- the backslash and the CR (root ADR 0685)
    go ('\\' : '\r' : '\n' : rest) = (2, '\n') : go rest
    go ('\\' : c : rest) = (1, c) : go rest
    go (c : rest) = (0, c) : go rest
    go [] = []

{- | The characters of a part of the string literal of a caption=, each with
the bytes of its escape before it; an escaped newline is one space (root ADR
0782, root ADR 0787).
-}
outerCharacters :: Text -> [(Int, Char)]
outerCharacters = go . T.unpack
  where
    go ('\\' : '\r' : '\n' : rest) = (2, ' ') : go rest
    go ('\\' : '\n' : rest) = (1, ' ') : go rest
    go ('\\' : c : rest) = (1, c) : go rest
    go (c : rest) = (0, c) : go rest
    go [] = []

-- ------------------------------------------------------------------ expressions

isExprNode :: P -> Bool
isExprNode = \case
  PN k _ _ -> k `elem` [NRangeExpr, NBinaryExpr, NUnaryExpr, NCallExpr, NLiteral, NVarExpr, NArrayExpr, NHashExpr, NParenExpr, NErrorNode]
  PT KError _ _ -> True
  _ -> False

{- | The first expression of a slot; with none, an error of width zero at
the start of the slot @sp@ (golem-parser ADR 0009).
-}
exprOf :: SrcSpan -> [P] -> Located Expr
exprOf _ (p : _) = expr p
exprOf sp [] = Located (mkSpan (spanFile sp) (spanStart sp) (spanStart sp)) EError

expr :: P -> Located Expr
expr p = Located (pspan p) $ case p of
  PN NRangeExpr _ cs -> case significant cs of
    [a, PT KOperator _ _, b] -> ERange (expr a) (expr b)
    [a] -> locValue (expr a)
    _ -> EError
  PN NBinaryExpr _ cs -> case significant cs of
    [a, PT KOperator _ op, b] -> EBinary (binop op) (expr a) (expr b)
    [a] -> locValue (expr a)
    _ -> EError
  PN NUnaryExpr _ cs -> case significant cs of
    [PT KOperator _ _, a] -> EUnary Negate (expr a)
    [a] -> locValue (expr a)
    _ -> EError
  PN NLiteral _ cs -> case significant cs of
    [PT KNumber _ t] -> number t
    [PT KString _ t] -> EString (unquote t)
    [PT KSymbol _ t] -> ESymbol (unquoteSymbol t)
    [PT KKeyword _ "true"] -> EBool True
    [PT KKeyword _ "false"] -> EBool False
    [PT KKeyword _ "nil"] -> ENil
    _ -> EError
  PN NVarExpr _ cs -> EVar [t | PT KIdent _ t <- cs]
  PN NCallExpr _ cs -> case significant cs of
    -- a function of a namespace, ns.f (docs/adr/0162), is named with its dot
    (PT KIdent _ ns : PT KDot _ _ : PT KIdent _ f : rest) -> call (ns <> "." <> f) rest
    (PT KIdent _ f : rest) -> call f rest
    _ -> EError
  PN NArrayExpr _ cs -> EArray [expr e | e <- cs, isExprNode e]
  PN NHashExpr _ cs -> EHash [entry ecs | PN NHashEntry _ ecs <- cs]
  PN NParenExpr _ cs -> locValue (exprOf (pspan p) (filter isExprNode cs))
  _ -> EError
  where
    -- the arguments a G01019 skipped, one error token in an error node, are not in the AST (root ADR 0613)
    call f rest = ECall f [expr e | e <- rest, isExprNode e, not (isSkipped e)] [keyword sp kcs | PN NCallKeywordArgument sp kcs <- rest]
    isSkipped = \case
      PT KError _ _ -> True
      PN NErrorNode _ _ -> True
      _ -> False
    keyword sp kcs = case significant kcs of
      (PT KIdent _ k : PT KEquals _ _ : v : _) -> Located sp (k, expr v)
      _ -> Located sp ("", Located sp EError)
    entry ecs = case significant ecs of
      (k : _ : v : _) -> (keyText k, expr v)
      _ -> ("", Located (pspan p) EError)
    keyText = \case
      PT KString _ t -> unquote t
      PT _ _ t -> t
      PN {} -> ""

binop :: Text -> BinaryOp
binop = \case
  "+" -> Add
  "-" -> Sub
  "*" -> Mul
  "/" -> Div
  "%" -> Mod
  "**" -> Pow
  "==" -> OpEq
  "!=" -> OpNe
  "<" -> OpLt
  "<=" -> OpLe
  ">" -> OpGt
  _ -> OpGe

{- | A word read as a number literal, with a leading - allowed (docs/adr
ADR 0102): the value of @-1@, @1.5@ or @1e3@; Nothing for a word that is
no number. The word is a literal of the grammar of expressions
(@[0-9]+ ('.' [0-9]+)? ('e' [+-]? [0-9]+)?@), so @.5@ and @5.@ are no
numbers (docs/adr ADR 0111).
-}
numberWord :: Text -> Maybe Rational
numberWord w = case T.uncons w of
  Just ('-', rest) -> negate <$> unsigned rest
  _ -> unsigned w
  where
    unsigned t
      | not (literal t) = Nothing
      | otherwise = case number t of
          ENat n -> Just (toRational n)
          ERat q -> Just q
          _ -> Nothing
    literal t =
      let (int, r1) = T.span isDigit t
          (frac, r2) = case T.uncons r1 of
            Just ('.', f) -> let (ds, r) = T.span isDigit f in (Just ds, r)
            _ -> (Nothing, r1)
          ex = case T.uncons r2 of
            Nothing -> True
            Just ('e', x) ->
              let x' = maybe x snd (T.uncons x >>= \(s, rest) -> if s == '+' || s == '-' then Just (s, rest) else Nothing)
               in not (T.null x') && T.all isDigit x'
            _ -> False
       in not (T.null int) && maybe True (not . T.null) frac && ex

{- | A number literal (docs/adr ADR 0101): digits are a natural number; a
decimal or an exponent is the exact rational, never rounded. An exponent
over 1300 in absolute value puts the literal past the limit of the
evaluator (2^4096) whatever the digits, so the power of 10 is not made:
the literal is 2^4096 or its reciprocal, which the evaluator reports as
G02086.
-}
number :: Text -> Expr
number t = case T.splitOn "e" t of
  [m] -> mantissa m
  [m, x] -> case (mantissa m, exponentOf x) of
    (_, Nothing) -> EError
    (_, Just k)
      | abs k > 1300 -> ERat (if k > 0 then 2 ^ (4096 :: Int) else 1 % 2 ^ (4096 :: Int))
    (ENat n, Just k) -> ERat (toRational n * 10 ^^ k)
    (ERat q, Just k) -> ERat (q * 10 ^^ k)
    _ -> EError
  _ -> EError
  where
    mantissa m = case T.splitOn "." m of
      [i] | Just n <- digits i -> ENat (fromInteger n)
      [i, f] | Just n <- digits (i <> f) -> ERat (n % 10 ^ T.length f)
      _ -> EError
    digits d
      | not (T.null d) && T.all isDigit d = Just (read (T.unpack d) :: Integer)
      | otherwise = Nothing
    exponentOf x = case T.uncons x of
      Just ('+', d) -> digits d
      Just ('-', d) -> negate <$> digits d
      _ -> digits x
