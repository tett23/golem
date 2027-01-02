{- | Page labels (docs/adr/0260): the value that points at a page. A
section is a run of pages that share the way their folios count; it
starts at the page the break before its file opened. The label of a page
is its place in the book, its number in its section and the notation of
its section. Cross-references, the table of contents, the index and the
lists of channels write a label by 'pageLabelInlines' alone.
-}
module Golem.Layout.PageLabel
  ( PageLabel (..),
    Section (..),
    plainLabel,
    unknownPage,
    pageLabelsOf,
    sectionFirstPages,
    pageLabelInlines,
    pageLabelText,
  )
where

import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Maybe (fromMaybe)
import Data.Text (Text)
import Data.Text qualified as T
import GHC.Generics (Generic)
import Golem.Doc.IR (Inline, InlineF (..))
import Golem.Numerals.Notation (Notation, writeNumber)
import Golem.Syntax (SrcSpan)
import Golem.Syntax.SameKey (SameKey)
import Golem.Unicode.Undecided (undecidedText)

data PageLabel = PageLabel
  { -- | the place of the page in the book, from 1: its place in the PDF
    plIndex :: !Int,
    -- | the number in its section
    plNumber :: !Integer,
    -- | the notation of its section; Nothing for a number of no notation, arabic included
    plNotation :: !(Maybe Notation),
    {- | the place of the first page of its section, 1 for the pages before
    every section (docs/adr/0265): two pages are of one section when they
    have the same
    -} plSectionFirst :: !Int
  }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (SameKey)

{- | A section of the manifest (docs/adr/0260): the number of its first
page, Nothing to count on from the page before, and its notation,
Nothing for none (arabic included).
-}
data Section = Section
  { secStart :: !(Maybe Integer),
    secNotation :: !(Maybe Notation)
  }
  deriving stock (Eq, Show)

-- | The label of a page of a book without sections: its place, of no notation.
plainLabel :: Int -> PageLabel
plainLabel p = PageLabel p (toInteger p) Nothing 1

{- | The label of a page that is not known (root ADR 0830): a page of a
sheet that is not laid out and has never been. It is written as @?@; a page
of a layout is never at place 0.
-}
unknownPage :: PageLabel
unknownPage = PageLabel 0 0 Nothing 0

{- | The sections that start on each page, by page: the page the break
before each section opened, the sections in the order of the manifest.
-}
sectionFirstPages :: [(Int, Int)] -> Map Int [Int]
sectionFirstPages starts = Map.fromListWith (flip (<>)) [(p, [s]) | (s, p) <- starts]

{- | The labels of the pages 1 to @n@ (docs/adr/0260): the section of a
page is the last that starts on it or before it; the first page of a
section is numbered its start, or one more than the page before; any other
page one more than the page before. A page before every section counts
from 1 in no notation. Sections not in @sections@ are left out.
-}
pageLabelsOf :: Map Int Section -> Map Int [Int] -> Int -> Map Int PageLabel
pageLabelsOf sections firsts n = Map.fromList (zip [1 .. n] (go 1 0 Nothing 1))
  where
    go p prev notation first
      | p > n = []
      | otherwise =
          let starting = [sec | s <- Map.findWithDefault [] p firsts, Just sec <- [Map.lookup s sections]]
              (number, notation', first') = case reverse starting of
                sec : _ -> (fromMaybe (prev + 1) (secStart sec), secNotation sec, p)
                [] -> (prev + 1, notation, first)
           in PageLabel p number notation' first' : go (p + 1) number notation' first'

{- | A label written as inlines at a span (docs/adr/0260): a label of no
notation is the 'Number' of its number, set in the notation of [numbers]
in vertical text and in Arabic numerals in horizontal text; a label of a
notation is the text its notation writes. A number its notation cannot
write (G07110 stops the PDF) is written in Arabic numerals; the label of a
page that is not known is the text @?@.
-}
pageLabelInlines :: SrcSpan -> PageLabel -> [Inline]
pageLabelInlines sp l = case plNotation l of
  Nothing | l /= unknownPage -> [Number sp (fromInteger (plNumber l)) Nothing]
  _ -> [Text sp (pageLabelText l)]

{- | The text of a label: its number in its notation, Arabic numerals
without one, or for a number the notation cannot write; for a page that
is not known, the mark of what is not decided (root ADR 0872).
-}
pageLabelText :: PageLabel -> Text
pageLabelText l
  | l == unknownPage = undecidedText
  | otherwise = fromMaybe (T.pack (show (plNumber l))) (plNotation l >>= (`writeNumber` plNumber l))
