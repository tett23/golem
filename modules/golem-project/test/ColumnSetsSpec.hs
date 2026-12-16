-- | [column-sets] of style.toml and the columns of a set on the grid (root ADR 0717).
module ColumnSetsSpec (tests) where

import Data.Either (fromLeft)
import Data.Map.Strict qualified as Map
import Data.Text (Text)
import Golem.Length (Sp (..))
import Golem.Project.Style.Checks (parseStyle)
import Golem.Project.Style.Types (ColumnLayout (..), ColumnSetStyle (..), Dim (..), Style (..), columnLayout)
import Golem.Syntax
import Hedgehog (forAll, property, (===))
import Hedgehog qualified as H
import Hedgehog.Gen qualified as Gen
import Hedgehog.Range qualified as Range
import Test.Tasty
import Test.Tasty.HUnit
import Test.Tasty.Hedgehog (testProperty)

tests :: TestTree
tests =
  testGroup
    "column sets (root ADR 0717)"
    [ testCase "root ADR 0717: a set is read with its columns and its gap; without column-gap, it has none of its own" $
        fmap (Map.map (\cs -> (cssColumns cs, cssColumnGap cs)) . stColumnSets) (parseStyle (FileId 0) "[column-sets.body]\ncolumns = 2\ncolumn-gap = \"2zw\"\n\n[column-sets.wide]\ncolumns = 1\n")
          @?= Right (Map.fromList [("body", (2, Just (Zw 2))), ("wide", (1, Nothing))]),
      testCase "root ADR 0717: the position of columns is that of its value" $
        fmap (Map.map cssColumnsAt . stColumnSets) (parseStyle (FileId 0) "[column-sets.body]\ncolumns = 2\n")
          @?= Right (Map.fromList [("body", 29)]),
      testCase "root ADR 0717: a name of the wrong form and an unknown key are G03146 and G03136" $ do
        codes "[column-sets.Body]\ncolumns = 2\n" @?= ["G03146"]
        codes "[column-sets.body]\ncolumns = 2\ncolums = 2\n" @?= ["G03136"],
      testCase "root ADR 0717: columns missing, out of range or not an integer is G03399" $ do
        codes "[column-sets.body]\ncolumn-gap = \"2zw\"\n" @?= ["G03399"]
        codes "[column-sets.body]\ncolumns = 0\n" @?= ["G03399"]
        codes "[column-sets.body]\ncolumns = -1\n" @?= ["G03399"]
        codes "[column-sets.body]\ncolumns = 2147483648\n" @?= ["G03399"]
        codes "[column-sets.body]\ncolumns = 1.5\n" @?= ["G03399"]
        codes "[column-sets.body]\ncolumns = \"2\"\n" @?= ["G03399"],
      testCase "root ADR 0717: a column-gap that is no dimension or is negative is G03399" $ do
        codes "[column-sets.body]\ncolumns = 2\ncolumn-gap = \"2zz\"\n" @?= ["G03399"]
        codes "[column-sets.body]\ncolumns = 2\ncolumn-gap = \"-1zw\"\n" @?= ["G03399"],
      testCase "root ADR 0717: columns = 2147483647 is read" $
        codes "[column-sets.body]\ncolumns = 2147483647\n" @?= [],
      testCase "root ADR 0717 I2: 50 characters of 10pt in two columns 2zw apart are two columns of 24 characters 2 characters apart" $
        columnLayout (49 * f + f) f f 2 (2 * f) @?= ColumnLayout (Just 24) (24 * f) (2 * f),
      testCase "root ADR 0717 I2: the remainder of three columns stays after the last column" $ do
        let w = 30 * f + 1
            ColumnLayout _ l g = columnLayout w f f 3 f
        w - (3 * l + 2 * g) @?= 1,
      testCase "root ADR 0717 I2: an advance larger than the size counts characters by the advance" $
        -- 40 cells of advance 1.25f: two columns of 19 characters at least 1f apart
        columnLayout (39 * a + f) f a 2 f @?= ColumnLayout (Just 19) (18 * a + f) (3 * a - f),
      testCase "root ADR 0717 I2: one column is the whole width" $
        columnLayout (40 * f) f f 1 (2 * f) @?= ColumnLayout Nothing (40 * f) 0,
      testProperty "root ADR 0717 I2: L is a whole number of characters, at least g apart, the remainder under n − 1 sp" $ property $ do
        fs <- forAll (Gen.integral (Range.linear 1000 1000000))
        adv <- forAll (Gen.integral (Range.linear fs (2 * fs)))
        n <- forAll (Gen.integral (Range.linear 2 6))
        g <- forAll (Gen.integral (Range.linear 0 (3 * fs)))
        cells <- forAll (Gen.integral (Range.linear (n * 9) 120))
        let w = Sp ((cells - 1) * adv + fs)
            ColumnLayout c (Sp l) (Sp gap) = columnLayout w (Sp fs) (Sp adv) n (Sp g)
            rest = unSp w - (n * l + (n - 1) * gap)
        H.annotateShow (c, l, gap, rest)
        fmap (\k -> (k - 1) * adv + fs) c === Just l
        H.assert (gap >= g)
        H.assert (0 <= rest && rest < n - 1),
      testCase "root ADR 0717 I2: the boundary of 8 characters is the measure, against 8 × f" $ do
        clMeasure (columnLayout (17 * f + 1) f f 2 f) @?= 8 * f
        clMeasure (columnLayout (17 * f - 1) f f 2 f) @?= 7 * f
    ]
  where
    f = Sp 655360
    a = Sp 819200

codes :: Text -> [Text]
codes src = [c | DiagnosticCode c <- map diagCode (fromLeft [] (parseStyle (FileId 0) src))]
