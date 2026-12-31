-- | Tests for glyph collection and swatch deduplication (root ADR 0726).
module DrawGlyphSpec (drawGlyphTests) where

import Data.Containers.ListUtils (nubOrd)
import Data.List (nub)
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Text (Text)
import Data.Text qualified as T
import Golem.Layout.Look (plainLook)
import Golem.LayoutSpec (Rect (..))
import Golem.Length (Sp (..))
import Golem.Pdf qualified as P
import Golem.Preflight.View qualified as V
import Golem.Project.Style.Resolve (SizeSource (..))
import Golem.Syntax (FileId (..), SrcSpan (..), mkSpan)
import Golem.Typeset.Draw (GlyphUse (..), OutlineStatus (..), PageDrawn (..), collectGlyphMaps)
import Golem.Typeset.PlainRun (DrawnUse (..), glyphUses)
import Golem.Typeset.TextLayer (ClusterPart (..), toUnicodeOf)
import Hedgehog
import Hedgehog.Gen qualified as Gen
import Hedgehog.Range qualified as Range
import Test.Tasty
import Test.Tasty.HUnit
import Test.Tasty.Hedgehog

mkUse :: P.FontRef -> Int -> Text -> ClusterPart -> SrcSpan -> GlyphUse
mkUse ref glyph txt part atSpan =
  GlyphUse
    { guRef = ref,
      guGlyph = glyph,
      guText = txt,
      guFace = 0,
      guSize = Sp 100,
      guColor = Nothing,
      guPart = part,
      guSizeSource = SourceParagraphStyle "body",
      guGlyphPart = V.PartBase,
      guSpan = atSpan,
      guAt = atSpan,
      guLook = plainLook "body" (Sp 100),
      guBox = Rect 0 0 0 0,
      guOrigins = Nothing,
      guJoined = False,
      guOutlineStatus = RegularGlyph
    }

mkPage :: [GlyphUse] -> PageDrawn
mkPage uses = PageDrawn [] (map OneUse uses) [] [] [] False 0 [] [] [] [] [] []

-- | Reference implementation matching the pre-ADR-0726 logic.
refCollectGlyphMaps ::
  [PageDrawn] ->
  ( Map P.FontRef [(Int, Text, ClusterPart)],
    Map P.FontRef [(Int, Text)],
    Map (P.FontRef, Int) SrcSpan
  )
refCollectGlyphMaps drawn = (uses, used, firstUses)
  where
    uses = Map.fromListWith (<>) [(guRef u, [(guGlyph u, guText u, guPart u)]) | pd <- reverse drawn, u <- reverse (glyphUses (pdUses pd))]
    used = Map.map (\gs -> let entries = toUnicodeOf gs in entries <> [(g, "") | g <- Map.keys (Map.fromList [(g, ()) | (g, _, _) <- gs, g /= 0]), g `notElem` map fst entries]) uses
    firstUses = Map.fromListWith (\a b -> if (spanFile a, spanStart a) <= (spanFile b, spanStart b) then a else b) [((guRef u, guGlyph u), guAt u) | pd <- drawn, u <- glyphUses (pdUses pd)]

genClusterPart :: Gen ClusterPart
genClusterPart = Gen.element [ClusterWhole, ClusterLead, ClusterRest]

genGlyphTuple :: Gen (Int, Int, Text, ClusterPart, (Int, Int, Int))
genGlyphTuple = do
  ref <- Gen.int (Range.linear 0 4)
  glyph <- Gen.int (Range.linear 0 40)
  txt <- Gen.text (Range.linear 0 3) Gen.unicode
  part <- genClusterPart
  f <- Gen.int (Range.linear 0 3)
  s <- Gen.int (Range.linear 0 500)
  e <- Gen.int (Range.linear s (s + 20))
  pure (ref, glyph, txt, part, (f, s, e))

toPage :: [(Int, Int, Text, ClusterPart, (Int, Int, Int))] -> PageDrawn
toPage = mkPage . map (\(r, g, t, p, (f, s, e)) -> mkUse (P.FontRef r) g t p (mkSpan (FileId f) s e))

genPageTuples :: Gen [[(Int, Int, Text, ClusterPart, (Int, Int, Int))]]
genPageTuples = Gen.list (Range.linear 0 12) (Gen.list (Range.linear 0 40) genGlyphTuple)

drawGlyphTests :: TestTree
drawGlyphTests =
  testGroup
    "Golem.Typeset.Draw glyph collection (root ADR 0726)"
    [ testCase "root ADR 0726 I1: empty document produces empty maps" $
        collectGlyphMaps [] @?= refCollectGlyphMaps [],
      testCase "root ADR 0726 I1: duplicate glyph across clusters and pages matches reference" $ do
        let sp1 = mkSpan (FileId 0) 10 12
            sp2 = mkSpan (FileId 0) 5 7
            sp3 = mkSpan (FileId 1) 1 3
            f0 = P.FontRef 0
            f1 = P.FontRef 1
            pages =
              [ mkPage
                  [ mkUse f0 10 "あ" ClusterWhole sp1,
                    mkUse f0 0 "" ClusterWhole sp2,
                    mkUse f0 20 "い" ClusterRest sp1,
                    mkUse f1 5 "A" ClusterLead sp3
                  ],
                mkPage
                  [ mkUse f0 10 "う" ClusterRest sp2,
                    mkUse f0 20 "い" ClusterWhole sp3,
                    mkUse f0 30 "" ClusterRest sp1
                  ]
              ]
        collectGlyphMaps pages @?= refCollectGlyphMaps pages,
      testCase "root ADR 0726 I1: thousands of unique glyphs match reference" $ do
        let mkFor i =
              mkUse
                (P.FontRef (i `mod` 3))
                (i `mod` 4000)
                (T.pack (show (i `mod` 10)))
                (if i `mod` 5 == 0 then ClusterRest else ClusterWhole)
                (mkSpan (FileId (i `mod` 2)) (4000 - i) (4005 - i))
            pages = [mkPage [mkFor (p * 500 + k) | k <- [0 .. 499]] | p <- [0 .. 7]]
        collectGlyphMaps pages @?= refCollectGlyphMaps pages,
      testProperty "root ADR 0726 I1: glyph map equivalence" $
        property $ do
          rawPages <- forAll genPageTuples
          let pages = map toPage rawPages
          collectGlyphMaps pages === refCollectGlyphMaps pages,
      testProperty "root ADR 0726 I2: swatch nubOrd equivalence" $
        property $ do
          xs <- forAll (Gen.list (Range.linear 0 200) (Gen.text (Range.linear 1 8) Gen.alphaNum))
          nubOrd xs === nub xs
    ]
