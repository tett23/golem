{- | The characters for the output, the newlines and the line style of
the evaluation of a file (root ADR 0497).
-}
module Golem.Eval.File.Text
  ( paragraphBlocks,
    paragraphPartsWritten,
    joinedParagraphName,
    unwritableText,
    textArtAltWarnings,
    kernDiagnostics,
    writtenFontBoundaries,
    joinSoftBreaks,
    mergeLocated,
    isSoftBreak,
    isHardBreak,
    normalizeBlock,
    isStyleCommand,
    nextStyleName,
    builtinCommand,
    isLangCommand,
  )
where

import Data.Char (isSpace)
import Data.IntSet qualified as IntSet
import Data.List (mapAccumL, nub, partition)
import Data.Maybe (listToMaybe)
import Data.Text (Text)
import Data.Text qualified as T
import Golem.Doc.IR
import Golem.Eval.File.Context (attributeCommands)
import Golem.Parser.AST qualified as A
import Golem.Parser.SourceSettings
import Golem.Syntax
import Golem.Syntax.Span (textSegments, verbatimOrigins, withOrigins)
import Golem.Unicode.Grapheme (graphemeClusters)

{- | G02089 at each string of the IR with a character that cannot be
written to the output (docs/adr ADR 0042): the text of paragraphs,
headings, lists, table cells, code, figures and notes, whatever the
target. One for each string, naming its first such character; the lines
of a code block are one string at the block.
-}

{- | G02349 at each picture drawn with characters without a reading (root
ADR 0602): its alternative text is empty. Also inside lists, definitions
and frames.
-}
textArtAltWarnings :: Document -> [Diagnostic]
textArtAltWarnings = concatMap go . docBlocks
  where
    go (Block sp _ _ b) = case b of
      TextArtBlock t | Nothing <- taAlt t -> [diagnostic "G02349" Warning sp "文字で描いた絵に alt がないので、代替テキストを空にします"]
      BulletList items -> concatMap (concatMap go . itemBlocks) items
      OrderedList items -> concatMap (concatMap go . itemBlocks) items
      DefList groups -> concatMap (concatMap (concatMap go) . dgDefs) groups
      FrameBlock _ bs -> concatMap go bs
      TocBlock _ bs -> concatMap go bs
      _ -> []

unwritableText :: Document -> [Diagnostic]
unwritableText = concatMap blockDiags . docBlocks
  where
    at sp t = case firstUnwritable t of
      Just c -> [diagnostic "G02089" Error sp ("出力に書けない文字（" <> codePointText c <> "）があります")]
      Nothing -> []
    blockDiags (Block sp _ _ b) = case b of
      Paragraph _ is -> inlines is
      Heading _ attrs is -> maybe [] inlines (haTocTitle attrs) <> inlines is
      BulletList items -> concatMap (concatMap blockDiags . itemBlocks) items
      OrderedList items -> concatMap (concatMap blockDiags . itemBlocks) items
      DefList groups -> concat [concatMap inlines (dgTerms g) <> concatMap (concatMap blockDiags) (dgDefs g) | g <- groups]
      TableBlock t -> maybe [] inlines (tableCaption t) <> concatMap inlines (tableHeader t) <> concatMap (concatMap inlines) (tableRows t)
      CodeBlock c -> maybe [] (at sp) (codeFile c) <> maybe [] inlines (codeCaption c) <> at sp (codeText c)
      FigureBlock f -> at sp (figAlt f) <> concatMap blockDiags (figCaption f)
      TextArtBlock t -> concatMap (at sp) (taLines t) <> maybe [] (at sp) (taAlt t)
      ChannelOutput _ -> []
      ForcedBreak _ -> []
      PageControl _ -> []
      BlankLines _ -> []
      Separator _ -> []
      FrameBlock _ bs -> concatMap blockDiags bs
      QuoteBlock bs -> concatMap blockDiags bs
      TocBlock _ bs -> concatMap blockDiags bs
      MathBlock _ -> []
      TheoremBlock _ _ is -> inlines is
      PathBlock _ -> []
      MasterBlock _ -> []
      HideBlock {} -> []
      HidePage {} -> []
    inlines :: [InlineF r] -> [Diagnostic]
    inlines = concatMap inline
    inline :: InlineF r -> [Diagnostic]
    inline = \case
      Text sp t -> at sp t
      QuoteMark sp _ t -> at sp t
      Ruby sp _ a -> inlines (raBase a) <> at sp (raReading a) <> maybe [] (at sp) (raOtherReading a)
      Kenten _ _ xs -> inlines xs
      Color _ _ xs -> inlines xs
      CharStyle _ _ xs -> inlines xs
      OpenTypeFeatures _ _ _ xs -> inlines xs
      FontAxes _ _ _ xs -> inlines xs
      FontFallback _ _ xs -> inlines xs
      Outlined _ xs -> inlines xs
      VariationGlyph sp b v _ -> at sp (T.pack [b, v])
      DirectCid sp _ _ _ fallback -> at sp fallback
      Tcy sp (TcyLiteral t) -> at sp t
      Tcy _ (TcyNumber _) -> []
      Warichu sp t -> at sp t
      Upright sp t -> at sp t
      InlineUnit sp a t -> at sp t <> maybe [] (at sp) (unitAlt a)
      Note _ _ _ bs -> concatMap inlines (noteParagraphs bs)
      Sidenote _ _ _ bs -> concatMap inlines (noteParagraphs bs)
      Endnote _ _ _ bs -> concatMap inlines (noteParagraphs bs)
      IndexMark sp e -> concatMap inlines (ieTerms e) <> concatMap (at sp) (ieReadings e <> case ieKind e of IndexSee _ ts -> ts; _ -> [])
      ProofComment sp t -> at sp t
      Number {} -> []
      Ref {} -> []
      Deferred {} -> []
      -- the text of a page is written (docs/adr/0266)
      Cite sp items -> concat [at sp t | Just (Locator _ (LocText t)) <- map citLocator items] <> inlines (citeInlines items)
      LineBreak {} -> []
      JoinLeft {} -> []
      JoinUp {} -> []
      Aki {} -> []
      Kern {} -> []
      Fill {} -> []
      HideInline {} -> []
      ChannelItem sp c -> concatMap (at sp) (ciChannel c : maybe [] pure (ciKey c) <> maybe [] pure (ciReading c)) <> inlines (ciBody c)
      Link _ _ xs -> inlines xs
      Lang _ _ xs -> inlines xs
      -- a displayed formula inside a paragraph, as a displayed formula of its own (root ADR 0783)
      DisplayMath {} -> []
      Resolved _ _ _ xs -> inlines xs
      Distribute _ _ xs -> inlines xs
      Boxed _ _ xs -> inlines xs
      MathInline {} -> []
      TikzInline sp alt _ _ -> at sp alt

-- A text run crosses a change of character style, but never a composition
-- object. Its Unicode boundaries are calculated with every command removed.
-- A text set elsewhere has its own errors, and does not part the text around it.
data KernPart = KernText !Text | KernSite !SrcSpan | FontBoundary !SrcSpan | KernBarrier [Diagnostic] | KernAside [Diagnostic]

{- | Report invalid manual pair boundaries in the evaluated document
(root ADR 0551). A filter can also supply a Kern.
-}
kernDiagnostics :: Document -> [Diagnostic]
kernDiagnostics = concatMap blockChecks . docBlocks
  where
    blockChecks b = case blockBody b of
      Paragraph _ xs -> inlines xs
      Heading _ attrs xs -> maybe [] inlines (haTocTitle attrs) <> inlines xs
      BulletList items -> concatMap (concatMap blockChecks . itemBlocks) items
      OrderedList items -> concatMap (concatMap blockChecks . itemBlocks) items
      DefList groups -> concat [concatMap inlines (dgTerms g) <> concatMap (concatMap blockChecks) (dgDefs g) | g <- groups]
      TableBlock t -> concatMap inlines (maybe [] pure (tableCaption t) <> tableHeader t <> concat (tableRows t))
      CodeBlock c -> maybe [] inlines (codeCaption c)
      FigureBlock f -> concatMap blockChecks (figCaption f)
      FrameBlock _ bs -> concatMap blockChecks bs
      QuoteBlock bs -> concatMap blockChecks bs
      TocBlock _ bs -> concatMap blockChecks bs
      TheoremBlock _ _ xs -> inlines xs
      _ -> []

    inlines :: [InlineF r] -> [Diagnostic]
    inlines = runs . concatMap parts

    parts :: InlineF r -> [KernPart]
    parts = \case
      Text _ t -> [KernText t]
      QuoteMark _ _ t -> [KernText t]
      Kern sp _ -> [KernSite sp]
      Color _ _ xs -> concatMap parts xs
      CharStyle _ "code" xs -> [KernBarrier [invalid sp | KernSite sp <- concatMap parts xs]]
      CharStyle _ _ xs -> concatMap parts xs
      OpenTypeFeatures sp _ _ xs -> bounded sp (concatMap parts xs)
      FontAxes sp _ _ xs -> bounded sp (concatMap parts xs)
      FontFallback sp _ xs -> bounded sp (concatMap parts xs)
      Outlined sp xs -> bounded sp (concatMap parts xs)
      VariationGlyph sp base _ _ -> bounded sp [KernText (T.singleton base)]
      DirectCid sp _ _ _ fallback -> bounded sp [KernText fallback]
      Kenten _ _ xs -> concatMap parts xs
      Link _ _ xs -> concatMap parts xs
      Lang _ _ xs -> concatMap parts xs
      -- a term is set in the index, and the text around the mark goes on (root ADR 0789)
      IndexMark _ e -> [KernAside (concatMap inlines (ieTerms e))]
      ProofComment {} -> []
      Ruby _ _ r ->
        let children = concatMap parts (raBase r)
         in [KernBarrier ([invalid sp | KernSite sp <- children] <> runs (filter notKern children))]
      Note _ _ _ bs -> [KernBarrier (concatMap blockChecks bs)]
      Endnote _ _ _ bs -> [KernBarrier (concatMap blockChecks bs)]
      Sidenote _ _ _ bs -> [KernBarrier (concatMap blockChecks bs)]
      Cite _ items -> [KernBarrier (concat [inlines (citPrefix item) <> inlines (citSuffix item) | item <- items])]
      ChannelItem _ item -> [KernBarrier (inlines (ciBody item))]
      Distribute _ _ xs -> [KernBarrier (inlines xs)]
      -- the box of a regex style holds the characters of the text around it (root ADR 0661)
      Boxed _ _ xs -> concatMap parts xs
      _ -> [KernBarrier []]

    runs = checkTextRuns checkRun
    notKern (KernSite _) = False
    notKern _ = True

    checkRun xs
      | null sites = fontBoundaryErrors xs
      | otherwise = concat (snd (mapAccumL check Nothing sites)) <> fontBoundaryErrors xs
      where
        text = T.concat [t | KernText t <- xs]
        sites = concat (snd (mapAccumL mark 0 xs))
        mark offset (KernText t) = (offset + T.length t, [])
        mark offset (KernSite sp) = (offset, [(offset, sp)])
        mark offset (KernBarrier _) = (offset, [])
        mark offset (FontBoundary _) = (offset, [])
        mark offset (KernAside _) = (offset, [])
        clusters = graphemeClusters text
        offsets = scanl (\offset t -> offset + T.length t) 0 clusters
        valid = IntSet.fromList [offset | (left, offset, right) <- zip3 clusters (drop 1 offsets) (drop 1 clusters), all textCluster [left, right]]
        textCluster = T.all (\ch -> not (isSpace ch || ch == '\xAD'))
        -- A duplicate follows the first command at its offset.
        check previous (offset, sp)
          | IntSet.notMember offset valid = (Just offset, [invalid sp])
          | previous == Just offset = (Just offset, [diagnostic "G02341" Error sp "同じ文字の境界に kern が複数あります"])
          | otherwise = (Just offset, [])
    invalid sp = diagnostic "G02341" Error sp "kern は同じ段落で隣り合う二文字の境界に書きます"

bounded :: SrcSpan -> [KernPart] -> [KernPart]
bounded sp parts = [FontBoundary sp] <> parts <> [FontBoundary sp]

checkTextRuns :: ([KernPart] -> [Diagnostic]) -> [KernPart] -> [Diagnostic]
checkTextRuns checkRun = go
  where
    go [] = []
    go xs = case break isBarrier xs of
      (textRun, rest) -> checkRun textRun <> after textRun rest
    -- the errors of the texts set elsewhere in a run, and what comes after it
    after (KernAside ds : ps) rest = ds <> after ps rest
    after (_ : ps) rest = after ps rest
    after [] rest = case rest of
      KernBarrier ds : ys -> ds <> go ys
      _ -> []
    isBarrier (KernBarrier _) = True
    isBarrier _ = False

fontBoundaryErrors :: [KernPart] -> [Diagnostic]
fontBoundaryErrors parts
  | not (any isBoundary parts) = []
  | otherwise =
      [ diagnostic "G02343" Error sp "字形やフォントの指定の境界が書記素クラスタを分断しています"
      | sp <- nub [at | (off, at) <- sites, IntSet.notMember off boundaries]
      ]
  where
    isBoundary (FontBoundary _) = True
    isBoundary _ = False
    text = T.concat [t | KernText t <- parts]
    boundaries = IntSet.fromList (scanl (\off t -> off + T.length t) 0 (graphemeClusters text))
    sites = concat (snd (mapAccumL mark 0 parts))
    mark offset (KernText t) = (offset + T.length t, [])
    mark offset (FontBoundary sp) = (offset, [(offset, sp)])
    mark offset _ = (offset, [])

-- | Project written text into the same boundary check without running expressions.
writtenFontBoundaries :: (Text -> Bool) -> [A.Located A.Inline] -> [Diagnostic]
writtenFontBoundaries builtin = checkTextRuns fontBoundaryErrors . concatMap parts
  where
    parts (A.Located sp inline) = case inline of
      A.Text t -> [KernText t]
      A.Escaped c -> [KernText (T.singleton c)]
      A.SoftBreak -> []
      A.ProofComment _ -> []
      A.Command (A.Located _ name) args [xs]
        | builtin name,
          name `elem` ["ivs", "cid", "ot-features", "font-axes"] ->
            bounded sp (concatMap parts xs)
        | builtin name,
          name `elem` ["color", "style", "strong", "bold", "italic", "kenten", "link", "lang"],
          not (name == "style" && hasCode args) ->
            concatMap parts xs
      _ -> [KernBarrier []]
    hasCode (A.Located _ (A.Positional v) : _) = case v of
      A.Word "code" -> True
      A.StringLit "code" -> True
      _ -> False
    hasCode _ = False

{- | 'A.SoftBreak' removed and the neighbouring 'A.Text' joined into one,
whose span covers both (docs/adr ADR 0003). Inlines nested in commands
are joined too.
-}
joinSoftBreaks :: [A.Located A.Inline] -> [A.Located A.Inline]
joinSoftBreaks = mergeLocated . dropSoft False . map nestedInline
  where
    -- 'A.HardBreak' stays (docs/adr ADR 0016), and so does a newline right
    -- after it: the line after the hard break is empty, which the
    -- evaluation reports
    dropSoft afterHard = \case
      [] -> []
      (x : rest)
        | isSoftBreak x && not afterHard -> dropSoft False rest
        | otherwise -> x : dropSoft (isHardBreak x) rest

isSoftBreak :: A.Located A.Inline -> Bool
isSoftBreak (A.Located _ A.SoftBreak) = True
isSoftBreak _ = False

isHardBreak :: A.Located A.Inline -> Bool
isHardBreak (A.Located _ A.HardBreak) = True
isHardBreak _ = False

{- | Each run of neighbouring texts joined into one at once (root ADR 0617):
the texts in a row, the range from the start of the first to the end of
the last, and the tables of the texts, each taken as written
('verbatimOrigins'), in a row (root ADR 0609).
-}
mergeLocated :: [A.Located A.Inline] -> [A.Located A.Inline]
mergeLocated = \case
  A.Located a (A.Text x) : rest@(A.Located _ (A.Text _) : _) ->
    let (run, after) = span isText rest
        pieces = (a, x) : [(b, y) | A.Located b (A.Text y) <- run]
        sp = withOrigins (concatMap (\(s, t) -> textSegments (verbatimOrigins s t) t) pieces) (SrcSpan (spanFile a) (spanStart a) (spanEnd (fst (last pieces))))
     in A.Located sp (A.Text (T.concat (map snd pieces))) : mergeLocated after
  x : rest -> x : mergeLocated rest
  [] -> []
  where
    isText = \case
      A.Located _ (A.Text _) -> True
      _ -> False

-- | The newlines inside an inline (its slots and arguments) are dropped.
nestedInline :: A.Located A.Inline -> A.Located A.Inline
nestedInline (A.Located sp i) = A.Located sp $ case i of
  A.Command n args slots -> A.Command n (map normalizeArg args) (map joinSoftBreaks slots)
  other -> other

normalizeArg :: A.Located A.Argument -> A.Located A.Argument
normalizeArg (A.Located sp a) = A.Located sp $ case a of
  A.Positional v -> A.Positional (argV v)
  A.Keyword k v -> A.Keyword k (argV v)
  other -> other
  where
    argV = \case
      A.CommandArg x -> A.CommandArg (nestedInline x)
      A.CaptionArg xs -> A.CaptionArg (map nestedInline xs)
      A.ProseArg v xs ds -> A.ProseArg v (map nestedInline xs) ds
      v -> v

{- | Every inline sequence of a block with its newlines dropped, except the
paragraphs a paragraph style is given to, which keep them at the top
level (docs/adr ADR 0005): the paragraphs of the body of @style, of its
lists and of the @lang and groups in it (root ADR 0460), and the next
paragraph of a group, which the line style splits when the group is
evaluated (root ADR 0459). The bodies of @style and @figure are told by
the built-in command they call (root ADR 0471).
-}
normalizeBlock :: (Text -> Bool) -> A.Located A.Block -> A.Located A.Block
normalizeBlock isBuiltin lb@(A.Located sp b) = A.Located sp $ case b of
  A.Paragraph is -> A.Paragraph (joinSoftBreaks is)
  A.Heading l is -> A.Heading l (joinSoftBreaks is)
  A.BulletList items -> A.BulletList (map (map normalize) items)
  A.OrderedList items -> A.OrderedList (map (map normalize) items)
  A.DefList gs -> A.DefList [A.DefGroup (map joinSoftBreaks ts) (map (map normalize) ds) | A.DefGroup ts ds <- gs]
  A.Table al h rows -> A.Table al (map joinSoftBreaks h) (map (map joinSoftBreaks) rows)
  A.BlockCommand n args prose body
    -- the parts of a paragraph with displayed formulas, as paragraphs (root ADR 0783)
    | Just parts <- paragraphPartsWritten lb -> A.BlockCommand n args prose (map normalize parts)
    | builtinCommand isBuiltin lb == Just "style" -> A.BlockCommand n (map normalizeArg args) prose (map (styledBlock isBuiltin) body)
    -- the newlines of a caption are left to the paragraph style caption (docs/adr/0367)
    | builtinCommand isBuiltin lb == Just "figure" -> A.BlockCommand n (map normalizeArg args) prose (map captionBody body)
    | otherwise -> A.BlockCommand n (map normalizeArg args) prose (map normalize body)
  A.Attributed cs t
    | any (isStyleCommand isBuiltin) cs -> A.Attributed (map (styledBlock isBuiltin) cs) (styledBlock isBuiltin <$> t)
    | otherwise -> A.Attributed (map normalize cs) (nextBody <$> t)
  -- Boundaries are fixed already; the receiver still decides how internal newlines are drawn.
  A.Fenced closed bs -> A.Fenced closed (map (styledBlock isBuiltin) bs)
  -- the paragraphs of a quote and of a fence of prose drop their newlines as other paragraphs (root ADR 0696)
  A.Quoted bs -> A.Quoted (map normalize bs)
  A.ProseFence bs -> A.ProseFence (map normalize bs)
  other -> other
  where
    normalize = normalizeBlock isBuiltin
    captionBody = \case
      A.Located psp (A.Paragraph is) -> A.Located psp (A.Paragraph (map nestedInline is))
      other -> normalize other
    nextBody = \case
      A.Located psp (A.Paragraph is) -> A.Located psp (A.Paragraph (map nestedInline is))
      other
        | Just _ <- paragraphPartsWritten other -> styledBlock isBuiltin other
        | otherwise -> normalize other

{- | A block of the body of @style, its paragraphs with their newlines
(root ADR 0460): those of lists, definitions, @lang, groups and the
blocks between ::: lines too. The built-in @lang alone (root ADR 0471).
-}
styledBlock :: (Text -> Bool) -> A.Located A.Block -> A.Located A.Block
styledBlock isBuiltin lb@(A.Located sp b) = case b of
  A.Paragraph is -> A.Located sp (A.Paragraph (map nestedInline is))
  A.BulletList items -> A.Located sp (A.BulletList (map (map styled) items))
  A.OrderedList items -> A.Located sp (A.OrderedList (map (map styled) items))
  A.DefList gs -> A.Located sp (A.DefList [A.DefGroup (map joinSoftBreaks ts) (map (map styled) ds) | A.DefGroup ts ds <- gs])
  A.BlockCommand n args prose _ | Just parts <- paragraphPartsWritten lb -> A.Located sp (A.BlockCommand n args prose (map styled parts))
  A.BlockCommand n args prose body | isLangCommand isBuiltin lb -> A.Located sp (A.BlockCommand n (map normalizeArg args) prose (map styled body))
  A.Attributed cs t -> A.Located sp (A.Attributed (map styled cs) (styled <$> t))
  A.Fenced closed bs -> A.Located sp (A.Fenced closed (map styled bs))
  A.Quoted bs -> A.Located sp (A.Quoted (map styled bs))
  A.ProseFence bs -> A.Located sp (A.ProseFence (map styled bs))
  _ -> normalizeBlock isBuiltin lb
  where
    styled = styledBlock isBuiltin

-- | A block that calls the built-in @style (root ADR 0471).
isStyleCommand :: (Text -> Bool) -> A.Located A.Block -> Bool
isStyleCommand isBuiltin c = builtinCommand isBuiltin c == Just "style"

{- | Normalize paragraph boundaries before binding bodies (root ADR 0473).
Only the source paragraph separator, hard breaks and the displayed formulas
that touch a line of text (root ADR 0783) determine the boundary; paragraph
styles and the next style are not inputs. A paragraph with formulas is a
call of 'joinedParagraphName', its parts in its body.
-}
paragraphBlocks :: SourceSettings -> [A.Located A.Block] -> [A.Located A.Block]
paragraphBlocks source = sequenceOf True
  where
    -- joins: whether formulas join the text here, which they do not in the bodies of 'unjoinedBodies'
    sequenceOf joins = concatMap (joinedRun . concatMap (atoms joins)) . runs
    -- the blocks next to each other in the source, without an empty line between them
    runs = \case
      [] -> []
      b : rest -> case runs rest of
        (next : more) : others | touches b next -> (b : next : more) : others
        others -> [b] : others
    touches (A.Located a _) (A.Located b _) = spanFile a == spanFile b && spanEnd a == spanStart b
    normalize joins lb@(A.Located sp value) = case value of
      A.Paragraph is | ssParagraphSeparator source == LineSeparated -> splitParagraph is
      A.BulletList items -> [A.Located sp (A.BulletList (map (sequenceOf joins) items))]
      A.OrderedList items -> [A.Located sp (A.OrderedList (map (sequenceOf joins) items))]
      A.DefList groups -> [A.Located sp (A.DefList [A.DefGroup terms (map (sequenceOf joins) definitions) | A.DefGroup terms definitions <- groups])]
      A.BlockCommand name args prose body -> [A.Located sp (A.BlockCommand name args prose (sequenceOf (joins && joinsBody lb) body))]
      A.Fenced closed body -> [A.Located sp (A.Fenced closed (sequenceOf joins body))]
      A.Attributed commands target ->
        let commands' = sequenceOf joins commands
         in case maybe [] (normalize (joins && all joinsBody commands)) target of
              [] -> [A.Located sp (A.Attributed commands' Nothing)]
              first : rest -> A.Located (mkSpan (spanFile sp) (spanStart sp) (spanEnd (A.locSpan first))) (A.Attributed commands' (Just first)) : rest
      _ -> [lb]
    joinsBody = \case
      A.Located _ (A.BlockCommand (A.Located _ n) _ _ _) -> n `notElem` unjoinedBodies
      _ -> True
    atoms joins lb = case A.locValue lb of
      A.Paragraph _ -> texts (normalize joins lb)
      A.Attributed commands (Just (A.Located _ (A.Paragraph _)))
        | joins,
          all joinsBody commands -> case normalize joins lb of
            first@(A.Located _ (A.Attributed _ (Just text))) : rest -> Atom AtomText True (attributesOf first) text first : texts rest
            others -> map other others
      A.Attributed commands (Just fence)
        | joins,
          all joinsBody commands,
          Just (outside, own) <- formulaAttributes commands fence ->
            let start = maybe (A.locSpan lb) A.locSpan (listToMaybe own)
                sp = mkSpan (spanFile start) (spanStart start) (spanEnd (A.locSpan fence))
             in [Atom AtomFormula (not (null outside)) outside (A.Located sp (A.Attributed own (Just fence))) lb]
      _ -> map other (normalize joins lb)
      where
        texts bs = [Atom (if joins then AtomText else AtomOther) False [] b b | b <- bs]
        other b = Atom AtomOther False [] b b
    attributesOf = \case
      A.Located _ (A.Attributed commands _) -> commands
      _ -> []

-- | The commands in whose bodies a displayed formula is no part of a paragraph (root ADR 0783).
unjoinedBodies :: [Text]
unjoinedBodies = ["note", "endnote", "frame", "set", "figure"]

{- | The commands before a fence of a displayed formula: those that stay
outside the paragraph the formula is in, and @math with its attributes.
Nothing for another block. The attributes written before a command that
takes a body are those of its output, and stay with it.
-}
formulaAttributes :: [A.Located A.Block] -> A.Located A.Block -> Maybe ([A.Located A.Block], [A.Located A.Block])
formulaAttributes commands = \case
  A.Located _ (A.CodeBlock lang _ _)
    | maybe True ((`elem` ["tex", "math"]) . A.locValue) lang,
      any ((== Just "math") . nameOf) commands ->
        let (row, before) = span ((`elem` map Just (["style", "lang"] <> formulaCommands)) . nameOf) (reverse commands)
            (own, wrappers) = partition ((`elem` map Just formulaCommands) . nameOf) (reverse row)
         in if any ((== Just "math") . nameOf) own then Just (reverse before <> wrappers, own) else Nothing
  _ -> Nothing
  where
    nameOf = \case
      A.Located _ (A.BlockCommand (A.Located _ n) _ _ []) -> Just n
      _ -> Nothing
    formulaCommands = filter (`notElem` ["style", "lang"]) attributeCommands

-- | A line of text, a displayed formula or another block of a run of blocks that touch.
data Atom = Atom
  { atomKind :: !AtomKind,
    -- | whether a new block begins here
    atomOpens :: !Bool,
    -- | the commands around the paragraph that begins here
    atomCommands :: ![A.Located A.Block],
    -- | the block as a part of a paragraph
    atomPart :: !(A.Located A.Block),
    -- | the block on its own
    atomWhole :: !(A.Located A.Block)
  }

data AtomKind = AtomText | AtomFormula | AtomOther
  deriving stock (Eq)

{- | The blocks of a run with each displayed formula and the lines of text
that touch it as one paragraph. A formula no line touches, and a line no
formula touches, stay as they are.
-}
joinedRun :: [Atom] -> [A.Located A.Block]
joinedRun = concatMap paragraph . groups
  where
    groups = \case
      [] -> []
      a : rest -> let (more, after) = belong a rest in (a : more) : groups after
    belong a = \case
      b : rest
        | not (atomOpens b),
          AtomOther `notElem` [atomKind a, atomKind b],
          AtomFormula `elem` [atomKind a, atomKind b] ->
            let (more, after) = belong b rest in (b : more, after)
      rest -> ([], rest)
    paragraph atoms
      | first : _ <- atoms,
        AtomText `elem` map atomKind atoms,
        AtomFormula `elem` map atomKind atoms =
          let parts = map atomPart atoms
              from = A.locSpan (atomPart first)
              to = spanEnd (foldl (\_ p -> A.locSpan p) from parts)
              sp = mkSpan (spanFile from) (spanStart from) to
              joined = A.Located sp (A.BlockCommand (A.Located sp joinedParagraphName) [] Nothing parts)
              whole = mkSpan (spanFile from) (min (spanStart (A.locSpan (atomWhole first))) (spanStart from)) to
           in [if null (atomCommands first) then joined else A.Located whole (A.Attributed (atomCommands first) (Just joined))]
      | otherwise = map atomWhole atoms

{- | The name of the call that stands for a paragraph with displayed
formulas after 'paragraphBlocks' (root ADR 0783), which no name written can
be.
-}
joinedParagraphName :: Text
joinedParagraphName = "@paragraph"

-- | The parts of a paragraph with displayed formulas: paragraphs, and the fences with @math.
paragraphPartsWritten :: A.Located A.Block -> Maybe [A.Located A.Block]
paragraphPartsWritten = \case
  A.Located _ (A.BlockCommand (A.Located _ n) _ _ parts) | n == joinedParagraphName -> Just parts
  _ -> Nothing

{- | The lines of a paragraph as paragraphs: spaces and tabs at the start of
each line are not text (the ideographic space is), and a line left empty
is dropped.
-}
splitParagraph :: [A.Located A.Inline] -> [A.Located A.Block]
splitParagraph = concatMap paragraph . chunks
  where
    chunks xs = case break isSoftBreak xs of
      (l, []) -> [l]
      (l, _ : rest) -> l : chunks rest
    -- the escapes are text before the spaces are dropped (golem-parser ADR 0010)
    paragraph l = case trimStart (A.plainEscapes l) of
      [] -> []
      is@(A.Located first _ : _) ->
        let A.Located lastSp _ = last is
         in [A.Located (mkSpan (spanFile first) (spanStart first) (spanEnd lastSp)) (A.Paragraph is)]
    trimStart = \case
      (A.Located tsp (A.Text t) : rest) ->
        let t' = T.dropWhile (\c -> c == ' ' || c == '\t') t
            -- the characters dropped are one byte each
            removed = T.length t - T.length t'
            tsp' = cutOrigins tsp t removed (T.length t) (mkSpan (spanFile tsp) (spanStart tsp + removed) (spanEnd tsp))
         in [A.Located tsp' (A.Text t') | not (T.null t')] <> rest
      is -> is

{- | The name of the @style the evaluation makes for a next-style
(docs/adr/0374), which no name written can be: it calls the built-in
@style whatever the file overrides (root ADR 0471 I8).
-}
nextStyleName :: Text
nextStyleName = "@style"

{- | The built-in block command a block calls: its name, and style for the
@style of a next-style; Nothing for a block that is no block command, or
one whose name is overridden where it is (root ADR 0471).
-}
builtinCommand :: (Text -> Bool) -> A.Located A.Block -> Maybe Text
builtinCommand isBuiltin = \case
  A.Located _ (A.BlockCommand (A.Located _ n) _ _ _)
    | not (isBuiltin n) -> Nothing
    | n == nextStyleName -> Just "style"
    | otherwise -> Just n
  _ -> Nothing

-- | A block that calls the built-in @lang (root ADR 0471).
isLangCommand :: (Text -> Bool) -> A.Located A.Block -> Bool
isLangCommand isBuiltin c = builtinCommand isBuiltin c == Just "lang"
