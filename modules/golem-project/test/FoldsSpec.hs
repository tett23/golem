-- | Pages by the widths of their panels, folds and fold marks (root ADR 0797).
module FoldsSpec (tests) where

import Control.Monad (forM_, replicateM)
import Data.List (permutations, subsequences)
import Data.Text (Text)
import Data.Text qualified as T
import Golem.Geometry.Folds (Folds (..))
import Golem.Length (Sp (..))
import Golem.Length qualified as L
import Golem.Project.Style.Checks (parseStyle)
import Golem.Project.Style.Folds (foldsOf, panelEdges, writesFolds)
import Golem.Project.Style.Types (Dim (..), FoldLine (..), FoldMarks (..), Page (..), Style (..), pageTrimSize, parseDim)
import Golem.Syntax
import Test.Tasty
import Test.Tasty.HUnit

-- | [page] with the panels of a jacket, 188 mm high.
panelled :: [Text] -> Text -> Text
panelled ps rest = "[page]\nsize = { panels = [" <> T.intercalate ", " (map quoted ps) <> "], height = \"188mm\" }\nlayout = \"single\"\n" <> rest

-- | [page] of 433 mm by 188 mm by its width.
wide :: Text -> Text
wide rest = "[page]\nsize = { width = \"433mm\", height = \"188mm\" }\nlayout = \"single\"\n" <> rest

quoted :: Text -> Text
quoted t = "\"" <> t <> "\""

jacket :: [Text]
jacket = ["80mm", "127mm", "19mm", "127mm", "80mm"]

pageOf :: Text -> IO Page
pageOf src = case parseStyle (FileId 0) src of
  Right s | Just p <- stPage s -> pure p
  r -> assertFailure (T.unpack src <> show (either (map diagMessage) (const ["no page"]) r))

mm :: Rational -> Sp
mm = L.toSp L.Mm

-- | The vertical and the horizontal folds of a page, near the given millimetres.
foldsAt :: Page -> Int -> ([Rational], [Rational]) -> Assertion
foldsAt p n (xs, ys) = do
  let Folds x y = foldsOf p n
      near got want = length got == length want && and (zipWith (\a b -> abs (unSp (a - mm b)) <= 4) got want)
  assertBool (show (n, x, y)) (near x xs && near y ys)

-- | An error of the code at the last place of the text.
errorAt :: Text -> Text -> Text -> Assertion
errorAt code at src = case parseStyle (FileId 0) src of
  Left [d] -> do
    diagCode d @?= DiagnosticCode code
    assertEqual (T.unpack src) (T.length (fst (T.breakOnEnd at src)) - T.length at) (spanStart (diagSpan d))
  Left ds -> assertFailure (T.unpack src <> show (map (\d -> (diagCode d, diagMessage d)) ds))
  Right _ -> assertFailure ("not an error: " <> T.unpack src)

tests :: TestTree
tests =
  testGroup
    "panels, folds and fold marks (root ADR 0797)"
    [ testCase "root ADR 0797 I1, I2: the width is the sum of the panels, with one fold fewer than panels" $
        forM_ (concat [replicateM n ["20mm", "31.5pt", "13Q", "0.125in"] | n <- [1 .. 6]]) $ \ps -> do
          p <- pageOf (panelled ps "")
          let widths = [x | Just (Abs x) <- map parseDim ps]
          pageTrimSize p @?= (sum widths, mm 188)
          foldsOf p 1 @?= Folds (init (drop 1 (scanl (+) 0 widths))) []
          length (panelEdges p) @?= length ps - 1,
      testCase "root ADR 0797 I2: one panel has no fold, and folds is written" $ do
        p <- pageOf (panelled ["100mm"] "")
        foldsOf p 1 @?= Folds [] []
        writesFolds p @?= True,
      testCase "root ADR 0797 I6: a page without panels and folds has none, and does not write them" $ do
        p <- pageOf (wide "")
        foldsOf p 1 @?= Folds [] []
        writesFolds p @?= False
        pageFoldMarks p @?= Nothing,
      testCase "root ADR 0797 I1: folds = [] takes the folds away and keeps the width" $ do
        p <- pageOf (panelled jacket "folds = []\n")
        foldsOf p 1 @?= Folds [] []
        writesFolds p @?= True
        auto <- pageOf (panelled jacket "")
        pageTrimSize p @?= pageTrimSize auto,
      testCase "root ADR 0797 I5: the folds of a page by its number, those from the top edge as distances from the bottom" $ do
        jacketPage <- pageOf (panelled jacket "")
        foldsAt jacketPage 1 ([80, 207, 226, 353], [])
        more <- pageOf (panelled jacket "folds = [\"panels\", \"40mm\"]\n")
        foldsAt more 1 ([40, 80, 207, 226, 353], [])
        one <- pageOf (wide "folds = [\"80mm\"]\n")
        foldsAt one 1 ([80], [])
        across <- pageOf (wide "folds = [{ y = \"30mm\" }, { y = \"-2mm\" }, { x = \"-1mm\" }, { x = 0 }]\n")
        foldsAt across 1 ([-1, 0], [158, 190])
        letter <- pageOf "[page]\nsize = { width = \"297mm\", height = \"210mm\" }\nlayout = \"single\"\nfolds = [\n  { x = \"100mm\", pages = \"odd\" }, { x = \"200mm\", pages = \"odd\" },\n  { x = \"97mm\", pages = \"even\" }, { x = \"197mm\", pages = \"even\" },\n]\n"
        forM_ [1, 3] $ \n -> foldsAt letter n ([100, 200], [])
        forM_ [2, 4] $ \n -> foldsAt letter n ([97, 197], []),
      testCase "root ADR 0797 I5: in facing pages the folds are from the physical left edge of every page" $
        forM_ ["left", "right"] $ \binding -> do
          p <- pageOf ("[page]\nsize = \"A5\"\nbinding = " <> quoted binding <> "\nfolds = [\"80mm\"]\n")
          forM_ [1, 2] $ \n -> foldsAt p n ([80], []),
      testCase "root ADR 0797 I5: panels missing under \"panels\" give no fold" $ do
        p <- pageOf (wide "folds = [\"panels\", \"80mm\"]\n")
        foldsAt p 1 ([80], []),
      testCase "root ADR 0797 I8: folds = [\"panels\"] is as folds not written" $ do
        written <- pageOf (panelled jacket "folds = [\"panels\"]\n")
        auto <- pageOf (panelled jacket "")
        forM_ [1, 2] $ \n -> foldsOf written n @?= foldsOf auto n,
      testCase "root ADR 0797 I9: the order of the elements does not change the folds; equal folds are one" $
        forM_ (subsequences ["\"panels\"", "\"40mm\"", "{ x = \"80mm\", pages = \"odd\" }", "{ x = \"300mm\", pages = \"even\" }", "{ y = \"30mm\" }"]) $ \items -> do
          let folded is n = (`foldsOf` n) <$> pageOf (panelled jacket ("folds = [" <> T.intercalate ", " is <> "]\n"))
          forM_ [1, 2] $ \n -> do
            want@(Folds x y) <- folded items n
            assertBool "ascending, each once" (all (\ps -> and (zipWith (<) ps (drop 1 ps))) [x, y])
            forM_ (take 24 (permutations items)) $ \is -> folded is n >>= (@?= want)
            folded (items <> items) n >>= (@?= want),
      testCase "root ADR 0797: the errors of size, at its value" $ do
        let sized v rest = "[page]\nsize = " <> v <> "\n" <> rest
            single = "layout = \"single\"\n"
        forM_
          [ ("G03144", "{ width = \"100mm\", panels = [\"100mm\"], height = \"188mm\" }"),
            ("G03152", "{ panels = [], height = \"188mm\" }"),
            ("G03152", "{ panels = [\"100mm\"] }"),
            ("G03152", "{ height = \"188mm\" }"),
            ("G03153", "{ panels = [\"100mm\", \"0mm\"], height = \"188mm\" }"),
            ("G03153", "{ panels = [\"100mm\", 0], height = \"188mm\" }"),
            ("G03153", "{ panels = [\"-5mm\"], height = \"188mm\" }"),
            ("G03153", "{ panels = [\"10zw\"], height = \"188mm\" }"),
            ("G03153", "{ panels = [\"100mm\"], height = \"0mm\" }"),
            ("G03153", "{ panels = [\"100mm\"], height = \"-1mm\" }"),
            ("G03153", "{ panels = [\"100mm\"], height = \"10zw\" }"),
            ("G03017", "{ panels = \"100mm\", height = \"188mm\" }"),
            ("G03017", "{ panels = [\"100\"], height = \"188mm\" }"),
            ("G03017", "{ panels = [\"wide\"], height = \"188mm\" }"),
            ("G03017", "{ panels = [100], height = \"188mm\" }")
          ]
          $ \(code, v) -> errorAt code "{" (sized v single)
        forM_ ["", "layout = \"facing\"\n", "binding = \"right\"\n"] $ \layout ->
          errorAt "G03144" "{" (sized "{ panels = [\"100mm\"], height = \"188mm\" }" layout),
      testCase "root ADR 0797: a wrong panel is named by its place from the left" $
        case parseStyle (FileId 0) (panelled ["80mm", "127mm", "0mm"] "") of
          Left [d] -> assertBool (T.unpack (diagMessage d)) ("左から 3 番目" `T.isInfixOf` diagMessage d)
          r -> assertFailure (show (either (map diagMessage) (const []) r)),
      testCase "root ADR 0797: the errors of folds, at the element" $ do
        forM_
          [ ("G03144", "{ x = \"1mm\", y = \"1mm\" }"),
            ("G03166", "{ pages = \"odd\" }"),
            ("G03142", "3"),
            ("G03006", "\"3\""),
            ("G03006", "\"2zw\""),
            ("G03006", "\"panel\""),
            ("G03006", "{ x = \"2zw\" }"),
            ("G03006", "{ x = \"3\" }"),
            ("G03006", "{ y = 3 }"),
            ("G03006", "{ x = \"1mm\", pages = \"left\" }")
          ]
          $ \(code, v) -> errorAt code v (wide ("folds = [\"40mm\", " <> v <> "]\n"))
        errorAt "G03142" "\"panels\"" (wide "folds = \"panels\"\n")
        errorAt "G03136" "z = " (wide "folds = [{ x = \"1mm\", z = \"1mm\" }]\n"),
      testCase "root ADR 0797: fold-marks by its line or by a table, with the defaults of what is not written" $ do
        let marks v = pageFoldMarks <$> pageOf (panelled jacket ("fold-marks = " <> v <> "\n"))
            thin = L.toSp L.Pt (1 / 4)
        marks "\"solid\"" >>= (@?= Just (FoldMarks SolidFold (mm 4) thin))
        marks "\"dashed\"" >>= (@?= Just (FoldMarks DashedFold (mm 4) thin))
        marks "\"none\"" >>= (@?= Just (FoldMarks NoFold (mm 4) thin))
        marks "{}" >>= (@?= Just (FoldMarks SolidFold (mm 4) thin))
        marks "{ line = \"dashed\", length = \"5mm\", weight = \"0.05mm\" }" >>= (@?= Just (FoldMarks DashedFold (mm 5) (mm (5 / 100))))
        marks "{ length = \"13mm\", weight = \"2mm\" }" >>= (@?= Just (FoldMarks SolidFold (mm 13) (mm 2))),
      testCase "root ADR 0797: the errors of fold-marks"
        $ forM_
          [ ("G03143", "{ length = \"13.1mm\" }"),
            ("G03143", "{ length = \"0mm\" }"),
            ("G03143", "{ length = \"-1mm\" }"),
            ("G03143", "{ weight = \"2.1mm\" }"),
            ("G03143", "{ weight = 0 }"),
            ("G03006", "{ length = \"1zw\" }"),
            ("G03006", "{ weight = \"1\" }"),
            ("G03006", "{ line = \"dotted\" }"),
            ("G03006", "\"dotted\""),
            ("G03136", "{ colour = \"k\" }"),
            ("G03142", "3"),
            ("G03142", "[\"dashed\"]")
          ]
        $ \(code, v) -> case parseStyle (FileId 0) (panelled jacket ("fold-marks = " <> v <> "\n")) of
          Left [d] -> assertEqual (T.unpack v) (DiagnosticCode code) (diagCode d)
          r -> assertFailure (T.unpack v <> show (either (map diagMessage) (const []) r))
    ]
