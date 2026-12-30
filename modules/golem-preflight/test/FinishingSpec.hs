{- | The checks of the plates of finishing by their roles (root ADR 0838),
on hand-made views. The numbers of the tests are those of the invariants
of the ADR.
-}
module FinishingSpec (tests) where

import Data.Either (isLeft, isRight)
import Data.List (nub, sort)
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Text qualified as T
import Golem.Geometry (FillRule (..))
import Golem.Geometry.Folds (Folds (..))
import Golem.Geometry.Painted (Region, filled, region)
import Golem.Length (Sp (..))
import Golem.Pdf (DrawItem (..), Drawing (..), FigureContent (..), Overprint (..), Paint (..), PaintArea (..), PaintSource (..), PaintSpace (..), PathSeg (..), SpotInk (..), Swatch (..))
import Golem.Pdf.Rect (Rect (..))
import Golem.Preflight
import Golem.Preflight.PageRuns (packRuns)
import Golem.Preflight.Rules
import Golem.Preflight.View
import Golem.Syntax
import PlatesSpec (viewWith)
import Test.Tasty
import Test.Tasty.HUnit

-- | The plates of the tests: a plate of each role, named by it.
roles :: Map Text Text
roles = Map.fromList [("P " <> role, role) | role <- ["spot", "white"] <> finishingRoles]

coded :: [Text] -> [Diagnostic] -> [Diagnostic]
coded codes = filter ((`elem` map DiagnosticCode codes) . diagCode)

codes' :: [Diagnostic] -> [Text]
codes' ds = sort (nub [c | d <- ds, let DiagnosticCode c = diagCode d])

rect :: Integer -> Integer -> Integer -> Integer -> Region
rect x y w h = region [filled NonZero [[(a, b), (c, b), (c, d), (a, d)]]]
  where
    (a, b, c, d) = (fromInteger x, fromInteger y, fromInteger (x + w), fromInteger (y + h))

-- | A paint of colorants with their amounts, overprinting and opaque; nothing for a process colour.
area :: Maybe [(Text, Int)] -> Region -> PaintArea
area colorants = PaintArea 1 (map fst <$> colorants) (maybe [] (\cs -> [c | (c, t) <- cs, t /= 0]) colorants) (maybe [] (\cs -> [c | (c, t) <- cs, t `notElem` [0, 65535]]) colorants) False True False

foil :: Region -> PaintArea
foil = area (Just [("P foil", 1)])

-- | A view of one page that paints areas, on a trimmed page of 100000 sp 1000 sp from the corner of its MediaBox.
painting :: [PaintArea] -> View
painting areas =
  (viewWith [] [] [])
    { vwPages = take 1 (vwPages (viewWith [] [] [])),
      vwSpotRoles = roles,
      vwPaintAreas = areas,
      vwPaintedPlates = Set.fromList (concatMap parInked areas),
      vwFrames = [frame Nothing]
    }

frame :: Maybe Folds -> PageFrame
frame = PageFrame (Rect 0 0 102000 102000) (Rect 1000 1000 100000 100000) False [] (packRuns [])

onlyRules :: Rules -> Rules
onlyRules r = noneRules {ruFinishingPlates = ruFinishingPlates r, ruFinishingLimits = ruFinishingLimits r, ruFinishingRoles = ruFinishingRoles r}

tests :: TestTree
tests =
  testGroup
    "the plates of finishing (root ADR 0838)"
    [ testCase "root ADR 0840 I3, I6: what keeps a plate from a PDF of its own" $ do
        let here = rect 0 0 10 10
            solid = area (Just [("P foil", 65535)]) here
            faults solidOnly areas = [diagMessage d | d <- splitFaults solidOnly (painting areas), diagCode d == DiagnosticCode "G08163", diagSeverity d == Error]
            found solidOnly areas = [word | word <- ["抜く", "透明", "上に印刷", "ほかの色材", "濃度が 0", "高さの版"], any (word `T.isInfixOf`) (faults solidOnly areas)]
        found True [area (Just [("P spot", 1)]) here, solid, area (Just [("P foil", 0)]) here] @?= []
        found True [solid {parOverprint = False}] @?= ["抜く"]
        found True [(area (Just [("P foil", 0)]) here) {parOverprint = False}] @?= ["抜く"]
        -- the other colorants of the paint knock out as much without the plate
        found True [(area (Just [("P foil", 0), ("P spot", 65535)]) here) {parOverprint = False}] @?= []
        found True [solid {parTransparent = True}] @?= ["透明"]
        found True [solid, area Nothing here] @?= ["上に印刷"]
        found True [solid, area Nothing (rect 20 0 10 10)] @?= []
        found True [area (Just [("P foil", 65534)]) here] @?= ["濃度が 0"]
        found False [area (Just [("P foil", 65534)]) here] @?= []
        found True [area (Just [("P foil", 65535), ("P spot", 7)]) here] @?= []
        found False [(area (Just [("P foil", 65535), ("P spot", 7)]) here) {parSampled = True}] @?= ["ほかの色材"]
        found False [(area (Just [("P foil", 65535), ("P emboss", 0)]) here) {parSampled = True}] @?= ["ほかの色材"]
        found False [solid {parSampled = True}] @?= []
        found True [area (Just [("P height", 65535)]) here] @?= ["高さの版"]
        length (faults True [solid {parPage = page, parOverprint = False} | page <- [1, 2, 2]]) @?= 1,
      testCase "root ADR 0838 I1: alternates of finishing plates are not ink" $ do
        let seen alternate role amounts =
              let name = "P " <> role
                  glyph = GlyphView "字" "f" 1 (Sp 1000) (Just ("箔", alternate)) (SourceParagraphStyle "本文") PartBase (mkSpan (FileId 0) 1 2) (mkSpan (FileId 0) 1 2)
                  page = (head' (vwPages (viewWith [] [] []))) {pvGlyphs = [glyph]}
                  view =
                    (viewWith [Paint 1 "f" PageContent (PsDeviceN (name : map fst more)) ("1" : map snd more) | more <- amounts] [] [])
                      { vwPages = [page],
                        vwSpotRoles = roles,
                        vwSwatchesUsed = Map.fromList [("箔", alternate)],
                        vwFigureSwatches = Map.fromList [("図の箔", alternate)],
                        vwSwatchPlates = Map.fromList [("箔", Map.fromList [(name, 65535)]), ("図の箔", Map.fromList [(name, 65535)])]
                      }
                  found = check noneRules {ruInkCoverage = LevelError, ruInkMax = 0, ruCmyPlates = LevelError, ruTypeSize = LevelError, ruTypeSizeMin = Sp 2000, ruTypeSizeMultiInkOnly = True} view
               in map (\d -> (diagCode d, diagMessage d)) found
            all' = [(c, m, y, k) | c <- [0, 100], m <- [0, 100], y <- [0, 100], k <- [0, 100]]
        sequence_ [seen a role [[]] @?= [] | a <- all', role <- finishingRoles]
        -- with an ink on the same colour, that ink alone counts
        sequence_
          [ [c | (DiagnosticCode c, _) <- seen a "foil" [[(other, "1")]]] @?= ["G09021"]
          | a <- all',
            other <- ["P spot", "P white", "Cyan"]
          ],
      testCase "root ADR 0838 I1: the inks of the type are its plates, and a process colour is counted as before" $ do
        let glyph name cmyk = GlyphView "字" "f" 1 (Sp 1000) (Just (name, cmyk)) (SourceParagraphStyle "本文") PartBase (mkSpan (FileId 0) 1 2) (mkSpan (FileId 0) 1 2)
            view name cmyk plates = (viewWith [] [] []) {vwPages = [(head' (vwPages (viewWith [] [] []))) {pvGlyphs = [glyph name cmyk]}], vwSwatchesUsed = Map.fromList [(name, cmyk)], vwSwatchPlates = plates}
            found name cmyk plates = codes' (check noneRules {ruInkCoverage = LevelError, ruInkMax = 300, ruTypeSize = LevelError, ruTypeSizeMin = Sp 2000, ruTypeSizeMultiInkOnly = True} (view name cmyk plates))
        found "色" (100, 100, 100, 100) Map.empty @?= ["G09004", "G09015"]
        found "色" (0, 0, 0, 100) Map.empty @?= []
        found "色" (0, 0, 0, 100) (Map.fromList [("色", Map.fromList [("P spot", 1), ("P foil", 1)])]) @?= ["G09004"]
        found "色" (100, 100, 100, 100) (Map.fromList [("色", Map.fromList [("P spot", 0), ("P foil", 1)])]) @?= [],
      testCase "root ADR 0838 I2, I3: finishing plates overprint and stay on top" $
        sequence_
          [ assertEqual (show (name, x, y, plateFirst, overprint, codes, ruBasedOn r)) expected (codes' found)
          | (name, r) <- builtinRules,
            x <- [-11, -10, -9, 0, 9, 10, 11],
            y <- [-10, 0, 9, 10],
            plateFirst <- [True, False],
            overprint <- [True, False],
            (codes, printed) <- others,
            let plate = (foil (rect 100 100 10 10)) {parOverprint = overprint}
                other = area codes (rect (100 + x) (100 + y) 10 10)
                on = name `elem` ["print", "basic"]
                overlaps = abs x < 10 && abs y < 10
                found = check (onlyRules r) {ruFinishingLimits = LevelOff} (painting (if plateFirst then [plate, other] else [other, plate]))
                expected = [c | on, (c, True) <- [("G09118", not overprint), ("G09120", plateFirst && overlaps && printed)]]
          ],
      testCase "root ADR 0838 I2: a plate painted transparently" $ do
        let found r = check (onlyRules r) (painting [(foil (rect 0 0 9 9)) {parTransparent = True}, (foil (rect 0 0 9 9)) {parTransparent = True, parPage = 1}])
        codes' (coded ["G09118", "G09119", "G09120"] (found printRules)) @?= ["G09119"]
        length (coded ["G09119"] (found printRules)) @?= 1
        [codes' (found r) | ("screen", r) <- builtinRules] @?= [[]]
        codes' (check (onlyRules basicRules) (painting [(area (Just [("P spot", 1)]) (rect 0 0 9 9)) {parTransparent = True, parOverprint = False}])) @?= [],
      testCase "root ADR 0838 I2, I3: one diagnostic for each plate and kind, with the pages" $ do
        let knocked p n = (area (Just [(p, 1)]) (rect 0 0 9 9)) {parPage = n, parOverprint = False}
            printed n = (area Nothing (rect 8 8 9 9)) {parPage = n}
            ds = check (onlyRules basicRules) (painting [knocked "P foil" 1, knocked "P varnish" 1, printed 1, knocked "P foil" 2, knocked "P foil" 3, printed 3])
        [(diagCode d, lookup "colorant" (diagFacts d), lookup "pdf-pages" (diagFacts d), diagSeverity d) | d <- ds]
          @?= [ (DiagnosticCode c, Just (FactText p), Just (FactInts ps), Error)
              | (c, p, ps) <- [("G09118", "P foil", [1, 2, 3]), ("G09118", "P varnish", [1]), ("G09120", "P foil", [1, 3]), ("G09120", "P varnish", [1])]
              ],
      testCase "root ADR 0838 I4: finishing limits by role" $ do
        let limits = printRules {ruFinishingRoles = [FinishingLimit "foil" (Just 50) (Just 300) (Just 500)]}
            run = check (onlyRules limits) {ruFinishingPlates = LevelOff}
            near x y w h = run (painting [foil (rect x y w h)])
        -- the edges of the trimmed page are at 1000 and 101000
        sequence_
          [ assertEqual (show (side, gap)) ["G09121" | gap < 300] (codes' found)
          | gap <- [299, 300, 301],
            (side, found) <- [("left" :: Text, near (1000 + gap) 5000 10 10), ("bottom", near 5000 (1000 + gap) 10 10), ("right", near (100990 - gap) 5000 10 10), ("top", near 5000 (100990 - gap) 10 10)]
          ]
        codes' (near 0 0 102000 102000) @?= ["G09121"]
        T.unpack (T.concat (map diagMessage (near 0 0 102000 102000))) @?= "加工版が仕上がりの線に近すぎます: P foil（用途 foil、0.00mm、0.00mm 未満、PDF の 1 ページ目）"
        -- the folds are in the MediaBox
        let folded x w = run (painting [foil (rect x 5000 w 10)]) {vwFrames = [frame (Just (Folds [20000] [60000]))]}
        sequence_ [assertEqual (show gap) ["G09121" | gap < 500] (codes' (folded (20000 + gap) 10) <> codes' (folded (19990 - gap) 10)) | gap <- [500, 501]]
        sequence_ [assertEqual (show gap) ["G09121", "G09121"] (codes' (folded (20000 + gap) 10) <> codes' (folded (19990 - gap) 10)) | gap <- [-5, 0, 499]]
        codes' (run (painting [foil (rect 40000 59000 10 501)]) {vwFrames = [frame (Just (Folds [] [60000]))]}) @?= ["G09121"]
        codes' (run (painting [foil (rect 40000 59000 10 500)]) {vwFrames = [frame (Just (Folds [] [60000]))]}) @?= []
        -- the lines of the pages and of the figures
        let ruled w plates = (painting [foil (rect 5000 5000 10 10)]) {vwPages = [(head' (vwPages (viewWith [] [] []))) {pvRules = [RuleView "表の罫線" (Sp w) (Rect 0 0 10 10) RuleInPage plates]}]}
            drawn w sw = (painting [foil (rect 5000 5000 10 10)]) {vwPages = [(head' (vwPages (viewWith [] [] []))) {pvImages = [figure w sw]}]}
        sequence_
          [ assertEqual (show w) ["G09121" | w < 50] (codes' (run v))
          | w <- [49, 50, 51],
            v <- [ruled w ["P foil"], drawn w (plateSwatch "P foil")]
          ]
        codes' (run (ruled 49 ["P spot"])) @?= []
        codes' (run (drawn 49 (plateSwatch "P spot"))) @?= [],
      testCase "root ADR 0838 I4: the thinnest line of a role stands in for that of stroke-weight" $ do
        let page plates = (painting [foil (rect 5000 5000 10 10)]) {vwPages = [(head' (vwPages (viewWith [] [] []))) {pvRules = [RuleView "表の罫線" (Sp 49) (Rect 0 0 10 10) RuleInPage plates], pvImages = [figure 49 (maybe (Swatch 0 0 0 100) plateSwatch (firstOf plates))]}]}
            found limit level plates = map (\d -> let DiagnosticCode c = diagCode d in c) (coded ["G09018", "G09121"] (check noneRules {ruStrokeWeight = LevelWarning, ruStrokeMin = 60, ruFinishingLimits = level, ruFinishingRoles = [FinishingLimit "foil" limit Nothing Nothing]} (page plates)))
        found (Just 40) LevelWarning ["P foil"] @?= []
        found (Just 50) LevelWarning ["P foil"] @?= ["G09121", "G09121"]
        found Nothing LevelWarning ["P foil"] @?= ["G09018", "G09018"]
        found (Just 40) LevelOff ["P foil"] @?= ["G09018", "G09018"]
        found (Just 40) LevelWarning [] @?= ["G09018", "G09018"],
      testCase "root ADR 0838 I4: the values not written are a notice for each role" $ do
        let run rs v = [(diagSeverity d, lookup "role" (diagFacts d), lookup "keys" (diagFacts d)) | d <- check (onlyRules printRules) {ruFinishingRoles = rs} v, diagCode d == DiagnosticCode "G09122"]
            both = painting [foil (rect 5000 5000 10 10), foil (rect 6000 5000 10 10), area (Just [("P varnish", 1)]) (rect 5000 5000 10 10)]
            keys role ks = (Notice, Just (FactText role), Just (FactTexts ks))
        run [] both @?= [keys "varnish" ["min-line", "edge-clearance"], keys "foil" ["min-line", "edge-clearance"]]
        run [FinishingLimit "foil" (Just 1) (Just 1) Nothing] both @?= [keys "varnish" ["min-line", "edge-clearance"]]
        run [FinishingLimit "foil" (Just 1) (Just 1) Nothing, FinishingLimit "varnish" Nothing (Just 1) (Just 1)] both {vwFrames = [frame (Just (Folds [2000] []))]}
          @?= [keys "varnish" ["min-line"], keys "foil" ["fold-clearance"]]
        codes' (check (onlyRules printRules) {ruFinishingLimits = LevelOff} both) @?= [],
      testCase "root ADR 0838 I5: a book that paints no plate of finishing has none of them" $
        sequence_
          [ codes' (check (onlyRules printRules) v) @?= []
          | v <-
              [ painting [],
                painting [(area (Just [("P spot", 1), ("P foil", 0)]) (rect 0 0 9 9)) {parOverprint = False}, area Nothing (rect 0 0 9 9)],
                (painting []) {vwPaintAreas = error "read without a plate of finishing"}
              ]
          ],
      testCase "root ADR 0838: a file of rules writes the values of the printer" $ do
        let parse entries = parseRules (FileId 0) ("[finishing-limits]\nseverity = \"error\"\nroles = [" <> entries <> "]\n[finishing-plates]\nseverity = \"warning\"\n")
            ok = parse "{ role = \"foil\", min-line = \"1pt\", edge-clearance = 0 }, { role = \"varnish\" }"
        fmap (\r -> (ruFinishingPlates r, ruFinishingLimits r, ruFinishingRoles r)) ok
          @?= Right (LevelWarning, LevelError, [FinishingLimit "foil" (Just 65536) (Just 0) Nothing, FinishingLimit "varnish" Nothing Nothing Nothing])
        assertBool "a role of finishing" (all (\r -> isRight (parse ("{ role = \"" <> r <> "\" }"))) finishingRoles)
        sequence_
          [ assertBool (T.unpack e) (isLeft (parse e))
          | e <- ["{ role = \"spot\" }", "{ role = \"white\" }", "{ role = \"gold\" }", "{ role = \"foil\" }, { role = \"foil\" }", "{ role = \"foil\", min-line = \"-1mm\" }", "{ role = \"foil\", edge-clearance = \"-0.1mm\" }", "{ role = \"foil\", fold-clearance = \"-1pt\" }", "{ min-line = \"1mm\" }"]
          ],
      testCase "root ADR 0838: the levels of the built-in rules" $
        [(name, ruFinishingPlates r, ruFinishingLimits r, ruFinishingRoles r) | (name, r) <- builtinRules]
          @?= [("basic", LevelError, LevelOff, []), ("print", LevelError, LevelWarning, []), ("screen", LevelOff, LevelOff, []), ("none", LevelOff, LevelOff, [])]
    ]
  where
    head' = \case
      x : _ -> x
      [] -> error "no page"
    firstOf = \case
      x : _ -> Just x
      [] -> Nothing
    -- what is painted beside the plate, and whether it is print
    others =
      [ (Nothing, True),
        (Just [("P spot", 1)], True),
        (Just [("P spot", 0)], True),
        (Just [("P white", 1)], True),
        (Just [("P white", 0)], True),
        (Just [("All", 1)], False),
        (Just [("P varnish", 1)], False),
        (Just [("P varnish", 0)], False)
      ]
        <> [(Just [("P varnish", v), (other, s)], s /= 0) | v <- [0, 1], other <- ["P spot", "P white", "Cyan"], s <- [0, 1]]
    plateSwatch name = PrintSwatch (0, 0, 0, 0) [(SpotInk name (0, 0, 0, 0), 65535)] (Overprint True True 0)
    -- a drawing of 100 units placed at 1 sp a unit, with one line
    figure w sw = ImageView (Rect 0 0 100 100) (SvgFigure (Drawing (100, 100) [DrawProcessPath Nothing (Just (sw, fromInteger w)) [SegMove (0, 0), SegLine (50, 0)]] [])) (mkSpan (FileId 0) 3 4) "図" False (Rect 0 0 100 100) [] (Rect 0 0 100 100)
