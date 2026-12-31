{- | What [ref-page] writes in an output without pages (root ADR 0858): the
title of its target, its number, or the title of the heading before it.
-}
module PageReferencesSpec (tests) where

import Control.Monad (forM_)
import Data.Map.Strict qualified as Map
import Data.Maybe (isJust, isNothing)
import Data.Text (Text)
import Golem.Assemble
import Golem.Doc.IR
import Golem.Numerals.Numbering (NoteNumbering (..))
import Golem.Syntax
import Test.Tasty
import Test.Tasty.HUnit

at :: Int -> SrcSpan
at n = mkSpan (FileId 0) n (n + 1)

config :: AssembleConfig
config = AssembleConfig Map.empty "{n}" Map.empty NumberPerBook [] "{n}" "{n}" Map.empty 16 NumberPerBook Map.empty "({chapter}.{n})"

run :: [[Block]] -> (Book, [Diagnostic])
run files = assemble config (\_ _ _ -> Right "") [Document (FileId f) bs | (f, bs) <- zip [0 ..] files]

text :: Text -> Inline
text = Text (at 1)

block :: Int -> BlockBody -> Block
block n = Block (at n) Nothing Nothing

heading :: Int -> HeadingAttrs -> [Inline] -> Block
heading n attrs = block n . Heading 1 attrs

reference :: Int -> Block
reference n = block n (Paragraph Nothing [Ref (at n) RefPage "x"])

-- | What the reference to the label x writes, and where the book has references that write nothing.
written :: [[Block]] -> (Maybe (Maybe PageReference), [(SrcSpan, Text)])
written files = let (book, _) = run files in (ltPage <$> Map.lookup "x" (bookLabels book), bookUnnamedPages book)

-- | The headings before a target, and the title it takes from them.
data Before = Before String [[Block]] (Maybe [Inline])

befores :: [Before]
befores =
  [ Before "no heading" [] Nothing,
    Before "a heading" [[heading 10 noHeadingAttrs [text "節"]]] (Just [text "節"]),
    Before "a heading with a short title" [[heading 10 noHeadingAttrs {haTocTitle = Just [text "短い題"]} [text "長い題"]]] (Just [text "短い題"]),
    Before "two headings" [[heading 10 noHeadingAttrs [text "前"], heading 12 noHeadingAttrs [text "後"]]] (Just [text "後"]),
    Before "a heading, then one without a title" [[heading 10 noHeadingAttrs [text "節"], heading 12 noHeadingAttrs []]] (Just [text "節"]),
    Before "a heading, then one of spaces" [[heading 10 noHeadingAttrs [text "節"], heading 12 noHeadingAttrs [text " 　"]]] (Just [text "節"]),
    Before "a heading, then one of an empty language span" [[heading 10 noHeadingAttrs [text "節"], (heading 12 noHeadingAttrs [text ""]) {blockLang = Just "en"}]] (Just [text "節"]),
    Before "headings without a title alone" [[heading 10 noHeadingAttrs [], heading 12 noHeadingAttrs [text ""]]] Nothing,
    Before "a heading in a file before" [[heading 10 noHeadingAttrs [text "前の章"]], []] (Just [text "前の章"]),
    Before "a heading in a quote" [[block 9 (QuoteBlock [heading 10 noHeadingAttrs [text "引用の節"]])]] (Just [text "引用の節"])
  ]

-- | A target: its block, the title it has and the number it has.
data Target = Target String Block (Maybe [Inline]) Bool

targets :: [Target]
targets =
  [ Target "a paragraph" (block 50 (Paragraph Nothing [text "段落"])) Nothing False,
    Target "a list" (block 50 (BulletList [ListItem Nothing [block 51 (Paragraph Nothing [text "項目"])]])) Nothing False,
    Target "a quote" (block 50 (QuoteBlock [block 51 (Paragraph Nothing [text "引用"])])) Nothing False,
    Target "a heading" (heading 50 noHeadingAttrs [text "題"]) (Just [text "題"]) True,
    Target "a heading of a picture" (heading 50 noHeadingAttrs [TikzInline (at 51) "" [] Nothing]) (Just [TikzInline (at 51) "" [] Nothing]) True,
    Target "a heading with a short title" (heading 50 noHeadingAttrs {haTocTitle = Just [text "短い題"]} [text "長い題"]) (Just [text "短い題"]) True,
    Target "a heading without a title" (heading 50 noHeadingAttrs []) Nothing True,
    Target "a heading without a title nor a number" (heading 50 noHeadingAttrs {haNoNumber = True} []) Nothing False,
    Target "a figure" (figure "代替文" False) (Just [Text (at 50) "代替文"]) True,
    Target "a figure without an alternate text" (figure "" False) Nothing True,
    Target "a figure without an alternate text nor a number" (figure "" True) Nothing False,
    Target "a table with a caption" (block 50 (TableBlock table {tableCaption = Just [text "表題"]})) (Just [text "表題"]) True,
    Target "a table without a caption" (block 50 (TableBlock table)) Nothing False,
    Target "code with a caption" (block 50 (CodeBlock (Code Nothing Nothing Nothing Nothing (Just [text "題"]) False [] False))) (Just [text "題"]) True,
    Target "code without a caption" (block 50 (CodeBlock (Code Nothing Nothing Nothing Nothing Nothing False [] False))) Nothing False
  ]
  where
    table = plainTable [AlignDefault] [[text "頭"]] []
    figure alt unnumbered = block 50 (FigureBlock (Figure (FigureFile "a.png") Nothing alt Nothing Nothing [] Nothing False unnumbered Nothing noPlacement))

tests :: TestTree
tests =
  testGroup
    "page references in outputs without pages"
    [ testCase "root ADR 0858 I1, I3, I4: every target after every heading writes its title, its number or the title before it, or is told once for each reference" $
        forM_ [(t, b) | t <- targets, b <- befores] $ \(Target what target title numbered, Before before files inherited) -> do
          let labelled = target {blockLabel = Just "x"}
              placed = case reverse files of
                [] -> [[labelled, reference 90, reference 91]]
                lastFile : others -> reverse ((lastFile <> [labelled, reference 90, reference 91]) : others)
              (book, _) = run placed
              (page, unnamed) = written placed
              name = what <> " after " <> before
              number = Map.lookup "x" (bookLabels book) >>= ltNumber
          assertEqual (name <> ", numbered") numbered (isJust number)
          let expected = case (title, number, inherited) of
                (Just t, _, _) -> Just (PageByTitle t)
                (_, Just n, _) -> Just (PageByNumber n)
                (_, _, Just t) -> Just (PageByTitle t)
                _ -> Nothing
          assertEqual name (Just expected) page
          assertEqual (name <> ", told") [(at n, "x") | isNothing expected, n <- [90, 91]] unnamed,
      testCase "root ADR 0858 I2: a note is its number" $ do
        let note = Note (at 50) 0 (Just "x") (noteBody (at 50) [text "注"])
        written [[heading 10 noHeadingAttrs [text "節"], block 49 (Paragraph Nothing [note]), reference 90]] @?= (Just (Just (PageByNumber (Number (at 50) 1 Nothing))), []),
      testCase "root ADR 0858 I1: a heading after the target is not before it" $
        written [[(block 50 (Paragraph Nothing [text "段落"])) {blockLabel = Just "x"}, reference 60, heading 70 noHeadingAttrs [text "後の節"]]] @?= (Just Nothing, [(at 60, "x")]),
      testCase "root ADR 0858 I4: a reference in a note, a cell, a term, a caption and the base of a ruby is told where it is written, and its copy is not" $ do
        let ref :: Int -> InlineF r
            ref n = Ref (at n) RefPage "x"
            table = (plainTable [AlignDefault] [[ref 62]] [[[ref 63]]]) {tableCaption = Just [text "表題", ref 61]}
            book =
              [ (block 50 (Paragraph Nothing [text "段落"])) {blockLabel = Just "x"},
                block 60 (Paragraph Nothing [Note (at 59) 0 Nothing (noteBody (at 59) [ref 60])]),
                (block 61 (TableBlock table)) {blockLabel = Just "t"},
                block 64 (DefList [DefGroup [[ref 64]] [[block 65 (Paragraph Nothing [ref 65])]]]),
                block 66 (Paragraph Nothing [Ruby (at 66) () (RubyAnnotation [ref 66] "よみ" Nothing defaultRubyOptions)]),
                block 70 (Paragraph Nothing [Ref (at 70) RefTitle "t"])
              ]
        map (spanStart . fst) (snd (written [book])) @?= [60 .. 66]
    ]
