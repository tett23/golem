-- | The spaces at the ends of the markup of a frame beside a running head without a value (root ADR 0809).
module FrameMarkupSpec (frameMarkupTests) where

import Control.Monad (replicateM)
import Data.List (dropWhileEnd)
import Data.Map.Strict qualified as Map
import Data.Text (Text)
import Golem.Assemble.FrameMarkup (FrameSlot (..), MarkupInlines (..))
import Golem.Doc.IR
import Golem.Syntax
import Golem.Typeset.Flow.FrameMarkup (fillMarkup)
import Golem.Typeset.Flow.Heads (runningHeadInlines)
import Test.Tasty
import Test.Tasty.HUnit

frameMarkupTests :: [TestTree]
frameMarkupTests =
  [ testCase "root ADR 0809 I6, I7: trim the ends beside an empty running head" $
      [(m, set m, expected m) | m <- markups, set m /= expected m] @?= [],
    testCase "root ADR 0809 I6, I7: trim the spaces written in a text" $ do
      let text t = [Text at t]
      filled [Text at "　", headSlot, Text at " 題　"] @?= [text "題　"]
      filled [Text at "　題 ", headSlot, Text at " "] @?= [text "　題"]
      filled [Text at "　題 ", folioSlot] @?= [text "　題 " <> text "12"]
      filled [Text at "題 ", headSlot, Text at "　字"] @?= [text "題 " <> text "　字"],
    testCase "root ADR 0809 I4: a style round a running head of two lines is round each of them" $ do
      let two = \case
            SlotFolio -> [[Text at "12"]]
            SlotRunningHead -> [[Text at "書名"], [Text at "章"]]
          style = CharStyle at "x"
      fillMarkup at two (MarkupInlines [style [Text at "前", headSlot, Text at "後"], folioSlot] slots)
        @?= [[style [Text at "前", Text at "書名"], LineBreak at, style [Text at "章", Text at "後"], Text at "12"]],
    testCase "root ADR 0809: a vertical running head keeps what turns characters upright and the numbers of a heading" $ do
      let turned = [Upright at "SM", Tcy at (TcyNumber 12), Number at 12 Nothing]
      runningHeadInlines True [CharStyle at "x" turned] @?= [CharStyle at "x" turned]
      runningHeadInlines False [CharStyle at "x" turned] @?= [CharStyle at "x" [Text at "SM", Text at "12", Text at "12"]]
  ]

-- | What a markup of the tests is written of.
data Atom = Head | Folio | Space | Blank | Letter | Stretch
  deriving stock (Eq, Show, Enum, Bounded)

-- | A run of atoms, or some in a style.
data Part = Bare Atom | Styled [Atom]
  deriving stock (Eq, Show)

-- | Every sequence of up to four atoms, plain and with each run of it in a style.
markups :: [[Part]]
markups =
  concat
    [ map Bare atoms : [map Bare before <> [Styled inside] <> map Bare end | i <- [0 .. length atoms - 1], let (before, rest) = splitAt i atoms, n <- [1 .. length atoms - i], let (inside, end) = splitAt n rest]
    | len <- [0 .. 4 :: Int],
      atoms <- replicateM len [minBound .. maxBound]
    ]

set :: [Part] -> [[Inline]]
set = filled . map part
  where
    part = \case
      Bare a -> inline a
      Styled as -> CharStyle at "x" (map inline as)

{- | The rule of the ADR on the atoms with their style: the spaces and the
running heads at an end go when a running head is among them, those left
between are nothing, and a style of nothing goes.
-}
expected :: [Part] -> [[Inline]]
expected parts = [is | let is = regroup [(s, a) | (s, a) <- trimmed, a /= Head], not (null is)]
  where
    flat = concat [case p of Bare a -> [(False, a)]; Styled as -> map (True,) as | p <- parts]
    space (_, a) = a `elem` [Head, Space, Blank]
    isHead (_, a) = a == Head
    trimmed = atEnd (atStart flat)
    atStart xs = if any isHead (takeWhile space xs) then dropWhile space xs else xs
    atEnd xs = if any isHead (takeWhile space (reverse xs)) then dropWhileEnd space xs else xs
    regroup = \case
      [] -> []
      (False, a) : rest -> shown a : regroup rest
      xs -> let (inside, rest) = span fst xs in CharStyle at "x" (map (shown . snd) inside) : regroup rest
    shown a = if a == Folio then Text at folio else inline a

inline :: Atom -> Inline
inline = \case
  Head -> headSlot
  Folio -> folioSlot
  Space -> Aki at (AkiZw 1)
  Blank -> Text at "　"
  Letter -> Text at "字"
  Stretch -> Fill at

-- | A markup on page 12 without a running head.
filled :: [Inline] -> [[Inline]]
filled is = fillMarkup at values (MarkupInlines is slots)
  where
    values = \case
      SlotFolio -> [[Text at folio]]
      SlotRunningHead -> []

folio :: Text
folio = "12"

at :: SrcSpan
at = mkSpan (FileId 0) 0 0

headSlot, folioSlot :: Inline
headSlot = LineBreak (mkSpan (FileId 0) 1 2)
folioSlot = LineBreak (mkSpan (FileId 0) 3 4)

slots :: Map.Map SrcSpan FrameSlot
slots = Map.fromList [(mkSpan (FileId 0) 1 2, SlotRunningHead), (mkSpan (FileId 0) 3 4, SlotFolio)]
