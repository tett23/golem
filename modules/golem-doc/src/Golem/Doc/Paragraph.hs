{- | The parts of a paragraph that holds displayed formulas, and the
theorems the paragraphs at the top of a document make (root ADR 0783). The
evaluation, the assembly and the outputs read both from here.
-}
module Golem.Doc.Paragraph
  ( ParagraphPart (..),
    paragraphParts,
    theoremGroups,
    withoutInnerTheorems,
    withoutTheorems,
  )
where

import Data.Text (Text)
import Golem.Doc.IR
import Golem.Syntax.Span

-- | The text before, between and after the displayed formulas of a paragraph, or one of them with its label.
data ParagraphPart
  = TextPart [Inline]
  | MathPart !SrcSpan !(Maybe Text) !MathBlockBody
  deriving stock (Eq, Show)

{- | A paragraph as its parts in order: a formula is a part, and so is each
run of the other inlines. A paragraph without a formula is one part, an
empty one too.
-}
paragraphParts :: [Inline] -> [ParagraphPart]
paragraphParts = \case
  [] -> [TextPart []]
  is -> go is
  where
    go = \case
      [] -> []
      DisplayMath sp lbl m : rest -> MathPart sp lbl m : go rest
      is -> let (text, rest) = break isDisplay is in TextPart text : go rest
    isDisplay = \case
      DisplayMath {} -> True
      _ -> False

{- | The blocks at the top of a document in groups, in order: a theorem of a
style with qed and the paragraphs of the same style and the displayed
formulas right after it are one group, one theorem; any other block is a
group of its own. A group is never empty.
-}
theoremGroups :: [Block] -> [[Block]]
theoremGroups = \case
  [] -> []
  b : rest
    | TheoremBlock st hd _ <- blockBody b,
      thQed hd ->
        let (more, after) = span (goesOn (styleRefName st)) rest
         in (b : more) : theoremGroups after
    | otherwise -> [b] : theoremGroups rest
  where
    goesOn name b = case blockBody b of
      TheoremBlock st _ _ -> styleRefName st == name
      MathBlock _ -> True
      _ -> False

{- | The blocks with every theorem inside a list, a quote or a definition
list a paragraph of its style: only a paragraph at the top is a theorem.
-}
withoutInnerTheorems :: [Block] -> [Block]
withoutInnerTheorems = map $ \b ->
  b
    { blockBody = case blockBody b of
        BulletList items -> BulletList (map item items)
        OrderedList items -> OrderedList (map item items)
        DefList gs -> DefList [g {dgDefs = map withoutTheorems (dgDefs g)} | g <- gs]
        QuoteBlock bs -> QuoteBlock (withoutTheorems bs)
        -- the body of a table of contents is set at the top (root ADR 0850)
        TocBlock depth bs -> TocBlock depth (overTocBody withoutInnerTheorems bs)
        other -> other
    }
  where
    item i = i {itemBlocks = withoutTheorems (itemBlocks i)}

-- | The blocks with every theorem among them a paragraph of its style, at any depth.
withoutTheorems :: [Block] -> [Block]
withoutTheorems = withoutInnerTheorems . map plain
  where
    plain b = case blockBody b of
      TheoremBlock st _ is -> b {blockBody = Paragraph (Just st) is}
      _ -> b
