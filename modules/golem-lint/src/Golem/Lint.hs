{- | lint rules (golem-lint ADR 0001). Rules cannot be configured,
extended or suppressed; only near-certain mistakes are reported.
-}
module Golem.Lint
  ( LintInput (..),
    FileLint (..),
    lint,
    latinJoinedByNewline,
    numberPeriodLines,
    isLatinScript,
  )
where

import Data.Char (isAlphaNum, isDigit, ord)
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Maybe (listToMaybe)
import Data.Set (Set)
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Text qualified as T
import Golem.Eval.File.Context (Overrides, Space (..), Usage (..), callsBuiltin)
import Golem.Parser.CST
import Golem.Parser.SourceSettings
import Golem.Syntax

data FileLint = FileLint
  { flFile :: !FileId,
    flPath :: !FilePath,
    flCst :: !Node,
    -- | how the file was read (docs/adr ADR 0013)
    flSource :: !SourceSettings,
    flUsage :: !Usage
  }

data LintInput = LintInput
  { liFiles :: ![FileLint],
    liLabels :: !(Map Text SrcSpan), -- defined labels
    liReferenced :: !(Set Text),
    -- | the paragraph styles with line-breaks = "keep" (docs/adr ADR 0005)
    liKeepStyles :: !(Set Text)
  }

lint :: LintInput -> [Diagnostic]
lint input =
  sortDiagnostics $
    concatMap (\f -> latinJoinedByNewline (flSource f) (liKeepStyles input) (usageOverrides (flUsage f)) (flFile f) (flCst f)) (liFiles input)
      <> unusedVariables input
      <> unusedImports input
      <> unreferencedLabels input
      <> concatMap (\f -> numberPeriodLines (flFile f) (flCst f)) (liFiles input)

-- | Letters and digits of the Latin, Greek and Cyrillic scripts.
isLatinScript :: Char -> Bool
isLatinScript c =
  isAlphaNum c
    && ( ord c < 0x80
           || (ord c >= 0x00C0 && ord c <= 0x024F)
           || (ord c >= 0x1E00 && ord c <= 0x1EFF)
           || (ord c >= 0x0370 && ord c <= 0x04FF)
       )

{- | G05001: a newline inside a paragraph between two Latin characters
joins the words without a space. The newlines of a paragraph in a
paragraph style that keeps its lines (the body of @style, or the target
of an attribute group with @style) break lines, and those of a paragraph
or a list item in the line style separate paragraphs; only the prose
slots inside them are checked (docs/adr ADR 0003, 0005, 0013).
-}
latinJoinedByNewline :: SourceSettings -> Set Text -> Overrides -> FileId -> Node -> [Diagnostic]
latinJoinedByNewline source keep overrides fid = go 0
  where
    lineStyle = ssParagraphSeparator source == LineSeparated
    go start n
      | isKeepStyle start n = verseBody start (nodeChildren n)
      | nodeKind n == NAttributed && or [isKeepStyle start m | ElemNode m <- nodeChildren n] = keepTarget start (nodeChildren n)
      -- in the line style a newline of a paragraph separates paragraphs (docs/adr ADR 0013)
      | lineStyle && nodeKind n `elem` [NParagraph, NListItem] = proseSlots start (nodeChildren n)
      | nodeKind n `elem` [NParagraph, NProseSlot, NListItem, NDefTerm] = scan start (nodeChildren n)
      | otherwise = descend start (nodeChildren n)
    -- the built-in @style with the name of a style that keeps its lines (root ADR 0471)
    isKeepStyle start n =
      nodeKind n == NBlockCommand
        && listToMaybe [tokText t | ElemToken t <- nodeChildren n, tokKind t == KIdent] == Just "style"
        && callsBuiltin overrides BlockSpace "style" start
        && maybe False (`Set.member` keep) (listToMaybe [tokText t | ElemNode a <- nodeChildren n, nodeKind a == NArgument, ElemToken t <- nodeChildren a, tokKind t == KWord])
    -- the paragraph of an attribute group: only its prose slots
    keepTarget _ [] = []
    keepTarget s (e : es) =
      ( case e of
          ElemNode m
            | nodeKind m == NParagraph -> proseSlots s (nodeChildren m)
            | otherwise -> go s m
          _ -> []
      )
        <> keepTarget (s + elementWidth e) es
    -- paragraphs of the body: only their prose slots
    verseBody _ [] = []
    verseBody s (e : es) =
      ( case e of
          ElemNode m
            | nodeKind m == NCommandBody -> verseBody s (nodeChildren m)
            | nodeKind m == NParagraph -> proseSlots s (nodeChildren m)
            | otherwise -> go s m
          _ -> []
      )
        <> verseBody (s + elementWidth e) es
    proseSlots _ [] = []
    proseSlots s (e : es) =
      ( case e of
          ElemNode m
            | nodeKind m == NProseSlot -> go s m
            | otherwise -> proseSlots s (nodeChildren m)
          _ -> []
      )
        <> proseSlots (s + elementWidth e) es
    descend _ [] = []
    descend s (e : es) = (case e of ElemNode m -> go s m; _ -> []) <> descend (s + elementWidth e) es
    -- tokens of this node in order with their offsets, nested nodes searched separately
    scan start cs =
      let toks = flat start cs
          hits =
            [ diagnostic "G05001" Error (mkSpan fid off (off + 1)) "改行の前後が欧文なので、単語が空白なしにつながります。一行で書いてください"
            | (i, (off, Token KNewline _)) <- zip [0 :: Int ..] toks,
              Just before <- [lastChar (map snd (take i toks))],
              isLatinScript before,
              Just after <- [firstChar (map snd (drop (i + 1) toks))],
              isLatinScript after
            ]
       in hits <> nested start cs
    nested _ [] = []
    nested s (e : es) = (case e of ElemNode m | nodeKind m == NProseSlot -> go s m; _ -> []) <> nested (s + elementWidth e) es
    flat _ [] = []
    flat s (e : es) = case e of
      ElemToken t -> (s, t) : flat (s + elementWidth e) es
      ElemNode m
        | nodeKind m `elem` [NInlineCommand, NMath, NExpr] -> (s, Token KOperator "") : flat (s + elementWidth e) es
        | otherwise -> flat s (nodeChildren m) <> flat (s + elementWidth e) es
    -- the spaces and tabs the language ignores at the ends of a line are
    -- not characters of the line (golem-lint ADR 0002); U+3000 is
    lastChar ts = case [t | t <- reverse ts, tokKind t /= KWhitespace] of
      (Token KText t : _) -> snd <$> T.unsnoc (T.dropWhileEnd ignoredSpace t)
      _ -> Nothing
    firstChar ts = case [t | t <- ts, tokKind t /= KWhitespace] of
      (Token KText t : _) -> fst <$> T.uncons (T.dropWhile ignoredSpace t)
      _ -> Nothing
    ignoredSpace c = c == ' ' || c == '\t'

-- | G05002: a variable used neither in its file nor by any importer.
unusedVariables :: LintInput -> [Diagnostic]
unusedVariables input =
  [ diagnostic "G05002" Error sp ("使われていない変数です: " <> v)
  | f <- liFiles input,
    (v, sp) <- usageDefined (flUsage f),
    not (v `Set.member` usageReferenced (flUsage f)),
    not (usedByImporters (flPath f) v)
  ]
  where
    usedByImporters path v =
      or
        [ v `Set.member` Map.findWithDefault Set.empty ns (usageNamespaceRefs (flUsage g))
        | g <- liFiles input,
          (ns, target, _) <- usageImports (flUsage g),
          target == path
        ]
        -- a variable listed by @import and used by its name or its alias (root ADR 0451, root ADR 0458)
        || or
          [ a `Set.member` usageListedRefs (flUsage g)
          | g <- liFiles input,
            (a, n, target, _) <- usageListed (flUsage g),
            target == path,
            n == v
          ]

{- | G05003: an import whose namespace is never referenced, and a name an
import lists that the file never uses, counted by its alias and reported
at it (root ADR 0451, root ADR 0458).
-}
unusedImports :: LintInput -> [Diagnostic]
unusedImports input =
  [ diagnostic "G05003" Error sp ("使われていない import です: " <> ns)
  | f <- liFiles input,
    (ns, _, sp) <- usageImports (flUsage f),
    not (Map.member ns (usageNamespaceRefs (flUsage f)))
  ]
    <> [ diagnostic "G05003" Error sp ("使われていない import の名前です: " <> n)
       | f <- liFiles input,
         (n, _, _, sp) <- usageListed (flUsage f),
         not (n `Set.member` usageListedRefs (flUsage f))
       ]

{- | G05004: a label nobody refers to. A warning in dev, an error in prod
(adjusted in golem-syntax).
-}
unreferencedLabels :: LintInput -> [Diagnostic]
unreferencedLabels input =
  [ diagnostic "G05004" Warning sp ("参照されていないラベルです: " <> l)
  | (l, sp) <- Map.toList (liLabels input),
    not (l `Set.member` liReferenced input)
  ]

{- | G05101, a notice: a line of a paragraph, or of the body of a list
item, that starts with ASCII digits, a period and a space, as a numbered
list of Markdown does; Golem starts the items of a numbered list with +
(root ADR 0647). The first line and each line after a newline count, the
spaces and tabs the language ignores at its start left out; the body of a
list item from its first character after the marker. Headings, table
cells, code blocks, arguments, inline commands and expressions do not.
One notice a line, at the digits, the period and the space.
-}
numberPeriodLines :: FileId -> Node -> [Diagnostic]
numberPeriodLines fid = go 0
  where
    go start n
      | nodeKind n == NParagraph = lineStarts (flat start (nodeChildren n))
      | nodeKind n == NListItem = itemLines start (nodeChildren n)
      | nodeKind n `elem` [NHeading, NTable, NCodeBlock, NDisplayMath, NArgument, NKeywordArgument, NSplatArgument, NInlineCommand, NMath, NExpr] = []
      | otherwise = descend start (nodeChildren n)
    descend _ [] = []
    descend s (e : es) = (case e of ElemNode m -> go s m; _ -> []) <> descend (s + elementWidth e) es
    -- the text of a list item before its blocks, without its marker; the blocks as blocks
    itemLines start cs =
      let offsets = scanl (+) start (map elementWidth cs)
          placed = zip offsets cs
          (inline, blocks) = break (isBlock . snd) placed
          -- the indent, then the marker
          body = case dropWhile ((== KWhitespace) . tokKind . snd) (concat [flat s [e] | (s, e) <- inline]) of
            ((_, t) : rest) | tokKind t `elem` [KDash, KPlus] -> rest
            ts -> ts
       in lineStarts body <> concat [go s m | (s, ElemNode m) <- blocks]
    isBlock = \case
      ElemNode m -> nodeKind m `elem` [NParagraph, NSeparatorLine, NHeading, NBulletList, NOrderedList, NDefList, NTable, NCodeBlock, NDisplayMath, NAttributed, NBlockCommand, NErrorNode]
      ElemToken t -> tokKind t == KError
    -- the tokens in order with their offsets; commands and expressions one token that is no text
    flat _ [] = []
    flat s (e : es) = case e of
      ElemToken t -> (s, t) : flat (s + elementWidth e) es
      ElemNode m
        | nodeKind m `elem` [NInlineCommand, NMath, NExpr] -> (s, Token KOperator "") : flat (s + elementWidth e) es
        | otherwise -> flat s (nodeChildren m) <> flat (s + elementWidth e) es
    -- the first line, and each line after a newline
    lineStarts ts = case break ((== KNewline) . tokKind . snd) ts of
      (line, []) -> atStart line
      (line, _ : rest) -> atStart line <> lineStarts rest
    atStart line =
      let texts = takeWhile ((`elem` [KText, KWhitespace]) . tokKind . snd) line
          joined = T.concat (map (tokText . snd) texts)
          lead = T.length (T.takeWhile ignored joined)
          rest = T.drop lead joined
          digits = T.takeWhile isAsciiDigit rest
          from = maybe 0 fst (listToMaybe texts) + lead
       in [ notice "G05101" (mkSpan fid from (from + T.length digits + 2)) "行頭の数とピリオドは番号付きリストになりません。番号付きリストは行頭に「+ 」を書きます"
          | not (T.null digits),
            ". " `T.isPrefixOf` T.drop (T.length digits) rest
          ]
    ignored c = c == ' ' || c == '\t'
    isAsciiDigit c = isDigit c && ord c < 0x80
