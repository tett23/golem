{- | The two complex typesetting fixtures added for v1.0.0 (root ADR 0747):
@examples/driver/complex-vertical-multicol@ and
@examples/driver/complex-mixed-direction@.

This module checks:

- @I1@: both books build on @pdf@, @html@, @epub@ and @text@ with zero
  diagnostics (neither book silences any notice), within their page count
  ranges (12–24 and 16–28 pages).
- @I3@: in @complex-vertical-multicol@, every footnote placed in a two-column
  page stays in the column of its mark, and both columns of a two-column page
  actually carry footnotes.
- @I4@: in @complex-mixed-direction@, page numbers run consecutively from 1
  without gaps or duplicates, @\@columns@ switches match the expected column
  counts across chapters, vertical text frames (@v-side@ and @v-callout@) are
  set vertically, closed-path frames (@shape-circle@ and @shape-diamond@) are
  placed, and the horizontal plain-text outputs preserve chapter headings in
  order.
-}
module ComplexV1Spec (complexV1Tests) where

import Data.ByteString qualified as BS
import Data.List (nub, sort)
import Data.Map.Strict qualified as Map
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.IO qualified as TIO
import Golem.Driver
import Golem.Layout.Paginate (ColumnSetAt (..), PageOutAt (..), Slotted (..))
import Golem.LayoutSpec (PageGeometry (..), Rect (..), typeAreaFor)
import Golem.Length (Sp (..))
import Golem.Preflight.View (LineView (..), PageView (..), View (..))
import Golem.Syntax (Profile (..), isError)
import Golem.Typeset (PdfLayout (..), PlacedFrame (..), SetLine (..))
import SpecimenGeometrySpec (Input (..), jaLatin, layoutAndFontsOf, withInput)
import Support
import System.FilePath ((</>))
import Test.Tasty
import Test.Tasty.HUnit

complexV1Tests :: TestTree
complexV1Tests =
  testGroup
    "root ADR 0747: complex typesetting fixtures for v1.0.0"
    [ testCase "root ADR 0747 I1: complex-vertical-multicol builds on all four targets with zero diagnostics and 12-24 pages" $
        checkFourTargets verticalMulticol 12 24,
      testCase "root ADR 0747 I1: complex-mixed-direction builds on all four targets with zero diagnostics and 16-28 pages" $
        checkFourTargets mixedDirection 16 28,
      testCase "root ADR 0747 I3: complex-vertical-multicol footnotes stay inside their mark's column" $
        withInput verticalMulticol $ \dir -> do
          (geom, pl, _) <- layoutAndFontsOf dir
          pr <- preflight (defaultPreflightOptions dir) {poFonts = realProvider}
          v <- maybe (assertFailure (show (filter isError (prDiagnostics pr)))) pure (prView pr)
          let twoCol = [p | p <- plPages pl, not (poBlank p), csColumns (poColumnSet p) == 2]
              noteCols = nub [poColumn p | p <- twoCol, not (null (poFootnotes p))]
          assertBool ("expected footnotes in both columns, got: " <> show noteCols) (0 `elem` noteCols && 1 `elem` noteCols)
          let away =
                [ (nid, poNumber p, poColumn p)
                | p <- twoCol,
                  (nid, 0, _) <- poFootnotes p,
                  nid `notElem` [n | (_, SLine lid) <- poSlots p, Just sl <- [Map.lookup lid (plLines pl)], (n, _) <- slNotes sl]
                ]
          assertEqual "footnotes in another column than their mark" [] away
          let outsideAll =
                [ (pvIndex pv, lvRect l)
                | pv <- vwPages v,
                  let twoHere = [p | p <- twoCol, poNumber p == pvIndex pv],
                  not (null twoHere),
                  let rects = [verticalColumnRect geom (pvIndex pv) (poColumnSet p) (poColumn p) | p <- twoHere],
                  l <- filter ((== "脚注の行") . lvKind) (pvLines pv),
                  not (any (`containsVerticalLine` lvRect l) rects)
                ]
          assertEqual "two-column footnote lines crossing column bounds" [] outsideAll,
      testCase "root ADR 0747 I4: complex-mixed-direction switches columns, keeps monotonic folios, sets vertical and closed-path frames, and preserves text order" $
        withInput mixedDirection $ \dir -> do
          (_, pl, _) <- layoutAndFontsOf dir
          let pageNums = sort (nub (map poNumber (plPages pl)))
          assertEqual "monotonic page numbers from 1 without gaps or duplicates" [1 .. length pageNums] pageNums
          let colsOn n = sort (nub [csColumns (poColumnSet p) | p <- plPages pl, poNumber p == n, not (poBlank p)])
          assertEqual "chapter 1 (p5) is 1-column" [1] (colsOn 5)
          assertEqual "chapter 2 (p7) switches from 1 to 2 columns" [1, 2] (colsOn 7)
          assertEqual "chapter 2 (p8) continues in 2 columns" [2] (colsOn 8)
          assertEqual "chapter 3 heading (p9) precedes @columns single" [2] (colsOn 9)
          assertEqual "chapter 3 body (p10) switches to 1 column" [1] (colsOn 10)
          assertEqual "chapter 4 (p13) is 1-column" [1] (colsOn 13)
          assertEqual "back bibliography (p15) switches from 1 to 2 columns" [1, 2] (colsOn 15)
          assertEqual "back index (p17) is 2-column" [2] (colsOn 17)
          let allFrames = concat (Map.elems (plFrames pl))
              byName n = [f | f <- allFrames, pfrName f == n]
          assertBool "v-side frame is placed and vertical" (not (null (byName "v-side")) && all pfrVertical (byName "v-side"))
          assertBool "v-callout frame is placed and vertical" (not (null (byName "v-callout")) && all pfrVertical (byName "v-callout"))
          assertBool "shape-circle frame is placed" (not (null (byName "shape-circle")))
          assertBool "shape-diamond frame is placed" (not (null (byName "shape-diamond")))
          r <- build (defaultOptions dir) {optTargets = Just [TargetText], optProfile = Dev}
          assertEqual "text target diagnostics" [] (brDiagnostics r)
          txt1 <- TIO.readFile (dir </> "build/text/horizontal/chapters/01.txt")
          assertInOrder
            "chapter 1 headings"
            ["横組み一段と多言語混植", "基本の組版と OpenType 機能", "表と脚注の相互作用", "段数切り替えの設計方針"]
            txt1
    ]

verticalMulticol, mixedDirection :: Input
verticalMulticol =
  Input
    "complex-vertical-multicol"
    "complex-vertical-multicol"
    (jaLatin <> [("var-latin.ttf", "../../samples/tempest/fonts/SourceSerifVariable-Roman.ttf")])
mixedDirection = Input "complex-mixed-direction" "complex-mixed-direction" jaLatin

checkFourTargets :: Input -> Int -> Int -> IO ()
checkFourTargets input minPages maxPages =
  withInput input $ \dir -> do
    r <- build (defaultOptions dir) {optTargets = Just [TargetPdf, TargetHtml, TargetEpub, TargetText], optProfile = Dev}
    assertEqual (inputName input <> " diagnostics") [] (brDiagnostics r)
    let pdfPaths = [p | p <- brWritten r, ".pdf" `T.isSuffixOf` T.pack p]
    case pdfPaths of
      [pdfPath] -> do
        pdf <- BS.readFile pdfPath
        let pages = length (occurrences "/Type /Page " pdf)
        assertBool (inputName input <> ": page count " <> show pages <> " outside " <> show (minPages, maxPages)) (pages >= minPages && pages <= maxPages)
      other -> assertFailure (inputName input <> ": expected one PDF, got " <> show other)

verticalColumnRect :: PageGeometry -> Int -> ColumnSetAt Sp -> Int -> Rect
verticalColumnRect geom pageNum cs colIdx =
  let area = typeAreaFor geom pageNum
      m = csMeasure cs
      g = csGap cs
      y = rectY area + rectH area - fromIntegral (colIdx + 1) * m - fromIntegral colIdx * g
   in Rect (rectX area) y (rectW area) m

centre :: Rect -> (Sp, Sp)
centre r = (rectX r + Sp (unSp (rectW r) `div` 2), rectY r + Sp (unSp (rectH r) `div` 2))

inside :: (Sp, Sp) -> Rect -> Bool
inside (x, y) r = x >= rectX r && x <= rectX r + rectW r && y >= rectY r && y <= rectY r + rectH r

containsVerticalLine :: Rect -> Rect -> Bool
containsVerticalLine col r =
  inside (centre r) col
    && rectY r + rectH r <= rectY col + rectH col + tolerance
    && rectY r >= rectY col - rectW r - tolerance

tolerance :: Sp
tolerance = Sp 656

assertInOrder :: String -> [Text] -> Text -> Assertion
assertInOrder label = go
  where
    go [] _ = pure ()
    go (n : ns) rest =
      let (_, tailTxt) = T.breakOn n rest
       in if T.null tailTxt
            then assertFailure (label <> ": missing or out of order: " <> T.unpack n)
            else go ns (T.drop (T.length n) tailTxt)
