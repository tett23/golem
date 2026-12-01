{- | The items of the numbered lists of a book and the numbers their
formats cannot write (golem-driver ADR 0013). The number formats are in
golem-numerals' Golem.Numerals.ListMarkers (root ADR 0498).
-}
module Golem.Assemble.ListMarkers
  ( ListSite (..),
    listSites,
    listNumberDiagnostics,
  )
where

import Data.List.NonEmpty (NonEmpty)
import Data.Maybe (fromMaybe)
import Data.Text qualified as T
import Golem.Assemble (Book (..))
import Golem.Doc.IR
import Golem.Numerals.ListMarkers (NumberFormat, atDepth, defaultNumberFormat, formatListNumber, nfStyle, renderNumberFormat)
import Golem.Syntax.Diagnostic (Diagnostic, Severity (..), diagnostic)
import Golem.Syntax.Span

-- | An item of a numbered list: its depth, its number and where it is.
data ListSite = ListSite
  { lsiDepth :: !Int,
    lsiNumber :: !Integer,
    lsiSpan :: !SrcSpan
  }
  deriving stock (Eq, Show)

{- | Every item of every numbered list in the blocks, in document order,
with the depth of its list (lists of both kinds count) and its number.
The span is the item's first block, or the list's without one.
-}
listSites :: [Block] -> [ListSite]
listSites = concatMap (go 0)
  where
    go depth (Block sp _ _ body) = case body of
      BulletList items -> concatMap (concatMap (go (depth + 1)) . itemBlocks) items
      OrderedList items ->
        concat
          [ ListSite (depth + 1) n (itemSpan sp it) : concatMap (go (depth + 1)) (itemBlocks it)
          | (n, it) <- zip (itemNumbers items) items
          ]
      DefList gs -> concatMap (concatMap (go depth)) (concatMap dgDefs gs)
      _ -> []
    itemSpan sp it = case itemBlocks it of
      (Block bsp _ _ _ : _) -> bsp
      [] -> sp

{- | Numbers of list items that the number format of their depth cannot
write (golem-driver ADR 0013): G07029 at the item, whatever the target.
@formats@ are the number formats of @[lists] numbers@; without them, the
default of the writing mode (docs/adr/0192).
-}
listNumberDiagnostics :: Maybe (NonEmpty NumberFormat) -> Bool -> Book -> [Diagnostic]
listNumberDiagnostics numbers vertical book =
  [ diagnostic "G07029" Error (lsiSpan s) ("リストの番号 " <> T.pack (show (lsiNumber s)) <> " は、書式 " <> renderNumberFormat f <> " で表せません")
  | s <- listSites (concat [bs | Document _ bs <- bookDocs book]),
    let f = atDepth formats (lsiDepth s),
    null (formatListNumber (nfStyle f) (lsiNumber s))
  ]
  where
    formats = fromMaybe (pure (defaultNumberFormat vertical)) numbers
