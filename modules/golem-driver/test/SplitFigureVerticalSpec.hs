{- | The parts of a split figure kept together in a vertical book (root ADR
0623, the row of vertical writing in its table of boundary inputs): the
same order as in horizontal writing, built from the source through the
PDF layout.
-}
module SplitFigureVerticalSpec (tests) where

import Data.List (sortOn)
import Data.Map.Strict qualified as Map
import Data.Text qualified as T
import Golem.Layout.Paginate (PageOutAt (..), Slotted (..))
import Golem.Typeset (PdfLayout (..), PlacedFigure (..))
import Golem.Typeset.Flow.Types (FigurePart (..))
import Support
import Test.Tasty
import Test.Tasty.HUnit

-- | A flow element at its place: page, column, grid line.
data Element = Part !Int | Before | After
  deriving stock (Eq, Show)

type Place = (Int, Int, Int)

-- | The text written after the figure: a character the text before it does not use.
afterPara :: Int -> T.Text
afterPara n = T.replicate n "後後後後後後後後後後" <> "\n\n"

figure :: T.Text
figure = "@figure images/tiny.jpg alt=\"t\" split=3 width=10zw\n  キャプション。\n\n"

{- | The flow of a vertical book (B6, 16 lines, one column) with n and m runs of ten characters
before and after the split figure: every element in the flow order, and the
columns in order with their first grid lines.
-}
flowOf :: Int -> Int -> IO ([(Place, Element)], [((Int, Int), Int)])
flowOf n m = do
  img <- tinyImage
  (_, pl) <- layoutOk (figStyle pdfStyle) (longPara n <> figure <> afterPara m) img
  let pages = sortOn (\p -> (poNumber p, poColumn p)) (filter (not . poBlank) (gridPages pl))
      element (SFigure fid) = (\pf -> Part (maybe 0 fprIndex (pfPart pf))) <$> Map.lookup fid (plFigures pl)
      element (SLine lid) = (\sl -> if "後" `T.isInfixOf` setLineText sl then After else Before) <$> Map.lookup lid (plLines pl)
      element _ = Nothing
      flow = sortOn fst [((poNumber p, poColumn p, slot), e) | p <- pages, (slot, s) <- poSlots p, Just e <- [element s]]
      heads = [((poNumber p, poColumn p), minimum (map fst (poSlots p))) | p <- pages, not (null (poSlots p))]
  pure (flow, heads)

parts :: [(Place, Element)] -> [(Place, Int)]
parts flow = [(at, k) | (at, Part k) <- flow]

-- | Whether the column of the second place is the column after that of the first, and the place its head.
atNextHead :: [((Int, Int), Int)] -> Place -> Place -> Bool
atNextHead heads (p, c, _) (p', c', s') = case dropWhile ((/= (p, c)) . fst) heads of
  _ : (next, first) : _ -> next == (p', c') && first == s'
  _ -> False

sameColumn :: Place -> Place -> Bool
sameColumn (p, c, _) (p', c', _) = (p, c) == (p', c')

-- | The text before the figure from none to more than a column, the text after it short and long.
inputs :: [(Int, Int)]
inputs = [(n, m) | n <- [0, 1, 2, 4, 8, 16, 24, 32] ++ [36 .. 64], m <- [1, 8]]

tests :: TestTree
tests =
  testGroup
    "the parts of a split figure kept together in vertical writing (root ADR 0623)"
    [ testCase "root ADR 0623 I1: in vertical writing no flow element is placed between two parts of split=3" $
        mapM_
          ( \(n, m) -> do
              (flow, _) <- flowOf n m
              let between = drop 1 (dropWhile (not . isPart . snd) (reverse (dropWhile (not . isPart . snd) (reverse flow))))
              assertBool (show (n, m, flow)) (all (isPart . snd) between && length (parts flow) == 3)
          )
          inputs,
      testCase "root ADR 0623 I2: in vertical writing part k+1 is in the column of part k or at the head of the next column" $ do
        moved <-
          mapM
            ( \(n, m) -> do
                (flow, heads) <- flowOf n m
                let ps = parts flow
                    steps = zip ps (drop 1 ps)
                map snd ps @?= [0, 1, 2]
                assertBool (show (n, m, ps, heads)) (and [k' == k + 1 && (sameColumn a b || atNextHead heads a b) | ((a, k), (b, k')) <- steps])
                pure (or [not (sameColumn a b) | ((a, _), (b, _)) <- steps])
            )
            inputs
        -- the inputs include a part sent to the head of the next column, and parts that share a column
        assertBool "no part was sent to the next column" (or moved)
        assertBool "no two parts shared a column" (not (and moved)),
      testCase "root ADR 0623 I3: in vertical writing the text after split=3 is before part 1 or after the last part" $
        mapM_
          ( \(n, m) -> do
              (flow, _) <- flowOf n m
              let ps = map fst (parts flow)
                  afters = [at | (at, After) <- flow]
              case (ps, reverse ps) of
                (first : _, lastPart : _) -> assertBool (show (n, m, flow)) (not (null afters) && all (\at -> at < first || at > lastPart) afters)
                _ -> assertFailure (show (n, m, flow))
          )
          inputs
    ]
  where
    isPart (Part _) = True
    isPart _ = False
