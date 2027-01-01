-- | The checks of the die (root ADR 0843), on hand-made views.
module DieSpec (tests) where

import Control.Monad (forM_)
import Data.Map.Strict qualified as Map
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Text qualified as T
import Golem.Geometry (FillRule (..), Path (..), Point, Segment (..), SubPath (..))
import Golem.Geometry.Folds (Folds (..))
import Golem.Geometry.Painted (filled, region)
import Golem.Length (Sp (..), Unit (..), toSp)
import Golem.Pdf (PaintArea (..))
import Golem.Pdf.Rect (Rect (..))
import Golem.Preflight
import Golem.Preflight.PageRuns (packRuns)
import Golem.Preflight.Rules
import Golem.Preflight.View
import Golem.Project.Die
import Golem.Syntax
import PlatesSpec (viewWith)
import Test.Tasty
import Test.Tasty.HUnit

mm :: Rational -> Sp
mm = toSp Mm

-- | A page of 100 by 150 mm.
page :: Rect
page = Rect 0 0 (mm 100) (mm 150)

polygon :: [Point] -> Path
polygon points = Path [SubPath p (map LineTo ps) True | p : ps <- [points]]

box :: Sp -> Sp -> Sp -> Sp -> Path
box x y w h = polygon [(x, y), (x + w, y), (x + w, y + h), (x, y + h)]

cutTo :: Maybe Path -> Maybe (Rational, [Corner]) -> [Path] -> Die
cutTo outline corners windows = either (error . show) id (resolveDie page outline corners windows)

-- | A window of 20 by 30 mm from (40, 60) mm.
windowed :: Die
windowed = cutTo Nothing Nothing [box (mm 40) (mm 60) (mm 20) (mm 30)]

view :: Die -> [Rect] -> [Rect] -> View
view die texts fills =
  base
    { vwBleed = mm 3,
      vwPages = [p {pvTrim = page, pvDie = Just die, pvLines = [LineView r "本文の行" (mkSpan (FileId 0) 1 2) Nothing | r <- texts], pvFills = fills} | p <- take 1 (vwPages base)]
    }
  where
    base = viewWith [] [] []

codes :: Rules -> View -> [Text]
codes rules v = [c | d <- check rules v, let DiagnosticCode c = diagCode d]

clearance, bleed :: Rules
clearance = noneRules {ruDieClearance = LevelWarning, ruDieClearanceMin = mm 3}
bleed = noneRules {ruDieBleed = LevelWarning}

tests :: TestTree
tests =
  testGroup
    "the die (root ADR 0843)"
    [ testCase "root ADR 0843 I8: text is told from the first sp nearer than min, on each side of a window" $
        forM_ [-2 .. 2] $ \off -> do
          let (w, h) = (mm 10, mm 4)
              gap = mm 3 + Sp off
              expected = ["G09123" | off < 0]
          forM_
            [ Rect (mm 40 + mm 20 + gap) (mm 70) w h,
              Rect (mm 40 - gap - w) (mm 70) w h,
              Rect (mm 45) (mm 60 + mm 30 + gap) w h,
              Rect (mm 45) (mm 60 - gap - h) w h
            ]
            $ \text -> assertEqual (show (off, text)) expected (codes clearance (view windowed [text] [])),
      testCase "root ADR 0843 I8: text at a corner of a window is measured straight to it" $ do
        -- 3 and 4 of 5 sp
        let at dx dy = codes clearance {ruDieClearanceMin = 5} (view windowed [Rect (mm 40 + mm 20 + dx) (mm 60 + mm 30 + dy) (mm 5) (mm 5)] [])
        at 3 4 @?= []
        at 3 3 @?= ["G09123"],
      testCase "root ADR 0843 I8: text cut off is told however far from the lines" $ do
        let far = codes clearance {ruDieClearanceMin = 0}
        -- in the window, and with a line through it
        far (view windowed [Rect (mm 45) (mm 70) (mm 5) (mm 4)] []) @?= ["G09123"]
        far (view windowed [Rect (mm 35) (mm 70) (mm 40) (mm 4)] []) @?= ["G09123"]
        -- in the corner the triangle leaves, and on the page
        let triangle = cutTo (Just (polygon [(0, 0), (mm 100, 0), (0, mm 150)])) Nothing []
        far (view triangle [Rect (mm 90) (mm 140) (mm 5) (mm 4)] []) @?= ["G09123"]
        far (view triangle [Rect (mm 5) (mm 10) (mm 5) (mm 4)] []) @?= [],
      testCase "root ADR 0843 I8: the lines along the trimmed page and text past it are for the checks of the trim" $ do
        let along = cutTo (Just (polygon [(mm 0.01, mm 0.01), (mm 100 - mm 0.01, mm 0.01), (mm 100, mm 150), (0, mm 150)])) Nothing [box (mm 40) (mm 60) (mm 20) (mm 30)]
            rounded = cutTo Nothing (Just (5, [TopRight, BottomRight])) []
        forM_ [along, rounded] $ \die -> do
          codes clearance (view die [Rect 0 (mm 20) (mm 20) (mm 4), Rect (mm 80) (mm 20) (mm 20) (mm 4)] []) @?= []
          codes clearance (view die [Rect (mm 80) (mm 20) (mm 25) (mm 4)] []) @?= [],
      testCase "root ADR 0843 I8: text in a rounded corner" $ do
        let rounded = cutTo Nothing (Just (10, [TopRight])) []
        codes clearance (view rounded [Rect (mm 90) (mm 145) (mm 9) (mm 4)] []) @?= ["G09123"]
        codes clearance (view rounded [Rect (mm 1) (mm 145) (mm 9) (mm 4)] []) @?= [],
      testCase "root ADR 0843: the message has the kind of text, the least distance and the pages" $
        [diagMessage d | d <- check clearance (view windowed [Rect (mm 62) (mm 70) (mm 9) (mm 4), Rect (mm 61) (mm 75) (mm 9) (mm 4), Rect (mm 45) (mm 70) (mm 5) (mm 4)] [])]
          @?= [ "文字が型の線に近すぎます: 本文の行（型の線から 1.00mm、PDF の 1 ページ目）",
                "文字が型で切り落とされます: 本文の行（PDF の 1 ページ目）"
              ],
      testCase "root ADR 0843: a fill that ends nearer than the bleed to a line is told, and one that goes on over it is not" $ do
        let fill r = codes bleed (view windowed [] [r])
        -- the background of the page to the edge of the bleed
        fill (Rect (mm (-3)) (mm (-3)) (mm 106) (mm 156)) @?= []
        fill (Rect (mm 30) (mm 50) (mm 40) (mm 50)) @?= []
        fill (Rect (mm 30) (mm 50) (mm 10) (mm 50)) @?= ["G09124"]
        fill (Rect (mm 30) (mm 50) (mm 12) (mm 50)) @?= ["G09124"]
        fill (Rect (mm 43) (mm 63) (mm 14) (mm 24)) @?= []
        fill (Rect (mm 5) (mm 5) (mm 14) (mm 24)) @?= []
        codes bleed (view windowed [] [Rect (mm 30) (mm 50) (mm 10) (mm 50)]) {vwBleed = 0} @?= []
        codes bleed (view (cutTo Nothing (Just (5, [TopRight])) []) [] [Rect (mm (-3)) (mm (-3)) (mm 106) (mm 156), Rect (mm 10) (mm 10) (mm 90) (mm 20)]) @?= [],
      testCase "root ADR 0843: both are warnings of print and off in basic, and a page without a die has none" $ do
        let found rules = [(c, diagSeverity d) | d <- check rules bad, let DiagnosticCode c = diagCode d, c `elem` ["G09123", "G09124"]]
            bad = view windowed [Rect (mm 45) (mm 70) (mm 5) (mm 4)] [Rect (mm 30) (mm 50) (mm 10) (mm 50)]
        found printRules @?= [("G09123", Warning), ("G09124", Warning)]
        found basicRules @?= []
        codes clearance {ruDieBleed = LevelWarning} bad {vwPages = [p {pvDie = Nothing} | p <- vwPages bad]} @?= []
        either (const Nothing) (\r -> Just (ruDieClearance r, ruDieClearanceMin r)) (parseRules (FileId 0) "[die-clearance]\nmin = \"2mm\"\n") @?= Just (LevelWarning, mm 2),
      testCase "root ADR 0843: only the thinnest line is asked of a printer for the plates that cut, crease and perforate" $
        forM_ ["cut", "crease", "perforate"] $ \role -> do
          let plate = "P " <> role
              painted =
                (view windowed [] [])
                  { vwSpotRoles = Map.fromList [(plate, role)],
                    vwPaintedPlates = Set.fromList [plate],
                    vwPaintAreas = [PaintArea 1 (Just [plate]) [plate] [] False True False (region [filled NonZero [[(0, 0), (10, 0), (10, 10), (0, 10)]]])],
                    vwFrames = [PageFrame page page False [] (packRuns []) (Just (Folds [5] []))]
                  }
              limits rs = [(c, lookup "keys" (diagFacts d)) | d <- check noneRules {ruFinishingLimits = LevelWarning, ruFinishingRoles = rs} painted, let DiagnosticCode c = diagCode d]
          assertEqual (T.unpack role) [("G09122", Just (FactTexts ["min-line"]))] (limits [])
          limits [FinishingLimit role (Just 1) Nothing Nothing] @?= []
          limits [FinishingLimit role (Just 1) (Just (mm 3)) (Just (mm 3))] @?= []
    ]
