-- -fno-float-in: the other two alone can make wrong code (GHC issue 27886)
{-# OPTIONS_GHC -fno-full-laziness -fno-cse -fno-float-in #-}

{- | The figures sent on and the headings after them (root ADR 0652), on
every small flow of paragraphs, headings, figures and page breaks in
columns of 3 to 5 grid lines, pages of one or two columns.

I2 and I3 compare the layouts with those made before root ADR 0652, by
a hash of the layouts of the inputs that the ADR leaves alone, pinned
from the pagination before it.
-}
module DeferredHeadingEnum (deferredHeadingTests) where

import Control.Monad (replicateM)
import Data.Bits (xor)
import Data.Char (ord)
import Data.Map.Strict qualified as Map
import Data.Set qualified as Set
import Data.Word (Word64)
import Golem.Layout.Paginate
import Golem.Layout.Paginate.Physical
import Golem.Length (Sp (..))
import PaginateEnum (Element (..), Input (..), enumFlows, paginateInput)
import PaginateFixtures (breakingBefore, noAvoid)
import Test.Tasty (TestTree, testGroup)
import Test.Tasty.HUnit (assertFailure, testCase, (@?=))

-- | The elements of the flows: paragraphs of 1 to 4 lines, a heading, figures of 1 to c lines and a page break.
elementsOf :: Int -> [Element]
elementsOf c = map EPara [1 .. 4] <> [EHeading] <> map EFigure [1 .. c] <> [EBreak]

-- | Every input of up to four elements.
cases :: [Input]
cases = [Input c k es | c <- [3 .. 5], k <- [1, 2], n <- [0 .. 4], es <- replicateM n (elementsOf c)]

-- | The place of each line and figure in the order of reading: the column in order and the slot in it.
placesOf :: [PageOut] -> Map.Map (Either Int Int) (Int, Int, Int)
placesOf ps =
  Map.fromListWith
    min
    [ (key, (poNumber p, poColumn p, k))
    | p <- ps,
      (k, (_, s)) <- zip [0 ..] (poSlots p),
      key <- case s of
        SLine i -> [Left i]
        SHeading i _ -> [Left i]
        SFigure i -> [Right i]
        _ -> []
    ]

{- | The figures of the input, each with the first line of the first
heading written after it, if any.
-}
figuresAndHeadings :: [Flow] -> [(Int, Maybe Int)]
figuresAndHeadings flows =
  [ (i, firstHeading after)
  | (FFigure i _ _ _, after) <- zip flows (drop 1 (tailsOf flows))
  ]
  where
    tailsOf xs = xs : case xs of [] -> []; _ : rest -> tailsOf rest
    firstHeading rest = case [l | FHeading {fhLines = l : _} <- rest] of
      l : _ -> Just (lbId l)
      [] -> Nothing

-- | Whether a heading is written after a figure.
headingAfterFigure :: [Element] -> Bool
headingAfterFigure es = or [True | (EFigure _, rest) <- zip es (drop 1 (iterate (drop 1) es)), EHeading <- rest]

-- | FNV-1a of a string, for the hash of the layouts.
fnv :: Word64 -> String -> Word64
fnv = foldl' (\h ch -> (h `xor` fromIntegral (ord ch)) * 1099511628211)

-- | The hash of the layouts of the inputs given, in their order, by the pagination given.
hashOf :: (Input -> [PageOut]) -> [Input] -> Word64
hashOf paginate = foldl' (\h input -> fnv h (show (paginate input))) 14695981039346656037

-- | The hash of the layouts of the inputs given, in their order.
layoutHash :: [Input] -> Word64
layoutHash = hashOf paginateInput

{- | Whether a figure is sent on: placed in a later column than what is
written right before it, not after a page break. Whether a figure is sent
on is decided where the figure is written, before any heading after it,
so the inputs it picks are the same before root ADR 0652 and after it.
-}
sentOn :: [Flow] -> [PageOut] -> Bool
sentOn flows ps =
  or
    [ column (Right i) > column before
    | (k, FFigure i _ _ _) <- order,
      Just before <- [placedBefore (reverse (take k flows))]
    ]
  where
    order = zip [0 :: Int ..] flows
    places = placesOf ps
    column key = (\(p, c, _) -> (p, c)) <$> Map.lookup key places
    -- what is placed last before the figure, unless a page break comes first
    placedBefore = \case
      [] -> Nothing
      FBreak _ : _ -> Nothing
      FParagraph _ ls@(_ : _) : _ -> Just (Left (lbId (last ls)))
      FHeading {fhLines = ls@(_ : _)} : _ -> Just (Left (lbId (last ls)))
      FFigure j _ _ _ : _ -> Just (Right j)
      _ : rest -> placedBefore rest

deferredHeadingTests :: TestTree
deferredHeadingTests =
  testGroup
    "the figures sent on and the headings after them (root ADR 0652)"
    [ testCase "root ADR 0652 I1: a figure that waits is placed before the first heading written after it, on every input of up to four elements" $
        case [ (input, i, h)
             | input <- cases,
               let flows = enumFlows (inElements input)
                   places = placesOf (paginateInput input),
               (i, Just h) <- figuresAndHeadings flows,
               Map.lookup (Right i) places >= Map.lookup (Left h) places
             ] of
          [] -> pure ()
          bad : _ -> assertFailure ("the figure is placed after the heading written after it: " <> show bad),
      testCase "root ADR 0652 I1: the figure sent on goes before the heading, the rest of the column left empty after the paragraph before it" $ do
        -- before the ADR: the heading and the paragraph after it on page 1, the figure on page 2
        let ps = paginateInput (Input 6 1 [EPara 2, EFigure 5, EPara 1, EHeading, EPara 1])
        [(poNumber p, map snd (poSlots p)) | p <- ps]
          @?= [(1, [SLine 0, SLine 1, SLine 2]), (2, [SFigure 1000]), (3, [SHeading 3 1, SLine 4])],
      testCase "root ADR 0652 I1: a heading right after the figure sent on: nothing goes before the figure" $ do
        let ps = paginateInput (Input 6 1 [EPara 3, EFigure 4, EHeading, EPara 1])
        [(poNumber p, map snd (poSlots p)) | p <- ps]
          @?= [(1, [SLine 0, SLine 1, SLine 2]), (2, [SFigure 1000, SHeading 3 1, SLine 4])],
      testCase "root ADR 0652 I1: two figures waiting both go before the heading" $ do
        let ps = paginateInput (Input 6 1 [EPara 3, EFigure 4, EFigure 1, EPara 1, EHeading, EPara 1])
        [(poNumber p, map snd (poSlots p)) | p <- ps]
          @?= [(1, [SLine 0, SLine 1, SLine 2, SLine 3]), (2, [SFigure 1000, SFigure 1001]), (3, [SHeading 4 1, SLine 5])],
      testCase "root ADR 0652 I2: the inputs whose figures are not sent on are laid out as before the ADR" $
        layoutHash [input | input <- cases, not (sentOn (enumFlows (inElements input)) (paginateInput input))] @?= i2Pinned,
      testCase "root ADR 0652 I3: the inputs with no heading after a figure are laid out as before the ADR" $
        layoutHash [input | input <- cases, not (headingAfterFigure (inElements input))] @?= i3Pinned,
      testCase "root ADR 0652 I1: in free placement, the figure sent on goes before the heading" $ do
        let line i = LineBox i [] [] [] 0
            cfg = PhysicalSettings 10 10 60 60 0 (ColumnSet 1 0 0 0) Map.empty Map.empty Map.empty Map.empty Map.empty Nothing Set.empty noAvoid Map.empty breakingBefore
            flows = [FParagraph defaultKeep [line 0, line 1], FFigure 1000 (Sp 50) [] [], FParagraph defaultKeep [line 2], FHeading 2 False (Sp 10) [line 3], FParagraph defaultKeep [line 4]]
        fmap (\ps -> [(poNumber p, map snd (poSlots p)) | p <- ps, not (poBlank p)]) (paginatePhysical cfg flows)
          @?= Right [(1, [SLine 0, SLine 1, SLine 2]), (2, [SFigure 1000]), (3, [SHeading 3 1, SLine 4])]
    ]

-- | The hashes of root ADR 0652 I2 and I3, from the pagination before the ADR.
i2Pinned, i3Pinned :: Word64
i2Pinned = 120355869743940584
i3Pinned = 9333799745693827215
