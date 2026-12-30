-- | Lengths and the conversions of their units (docs/adr ADR 0103).
module LengthSpec (tests) where

import Data.Ratio ((%))
import Data.Text (Text)
import Data.Text qualified as T
import Golem.Length
import Golem.Length.Decimal (showRationalDigits)
import Hedgehog
import Hedgehog.Gen qualified as Gen
import Hedgehog.Range qualified as Range
import Test.Tasty
import Test.Tasty.HUnit
import Test.Tasty.Hedgehog

-- | A rational of up to four decimals, as a length is written in style.toml.
genRational :: Gen Rational
genRational = do
  n <- Gen.integral (Range.linearFrom 0 (-10000000) 10000000)
  d <- Gen.element [1, 10, 100, 1000, 10000]
  pure (n % d)

genSp :: Gen Sp
genSp = Sp <$> Gen.integral (Range.linearFrom 0 (-100000000) 100000000)

-- | Hundredths written to two decimals, independently of mmText.
hundredths :: Integer -> Text
hundredths k =
  let (i, f) = k `divMod` 100
   in T.pack (show i <> "." <> (if f < 10 then "0" else "") <> show f <> "mm")

tests :: TestTree
tests =
  testGroup
    "length (docs/adr ADR 0103)"
    [ testGroup
        "divSp (docs/adr/0173)"
        [ testCase "a negative sp is rounded toward negative infinity" $ do
            divSp (Sp (-7)) 2 @?= Sp (-4)
            divSp (Sp (-1)) 3 @?= Sp (-1)
            divSp (Sp (-6)) 3 @?= Sp (-2),
          testCase "a positive sp is rounded down" $ do
            divSp (Sp 7) 2 @?= Sp 3
            divSp (Sp 6) 3 @?= Sp 2,
          testProperty "the floor of the quotient" $ property $ do
            x <- forAll (Gen.integral (Range.linearFrom 0 (-1000000) 1000000))
            n <- forAll (Gen.integral (Range.linear 1 1000))
            unSp (divSp (Sp x) n) === floor (fromInteger x / fromInteger n :: Rational)
        ],
      testGroup
        "toSp"
        [ testCase "L1 (Golem ADR 0312): 325 signed half-sp values round to even in all absolute units" $ do
            let units = [(Pt, 65536), (Mm, 23592960 % 127), (In, 4718592), (Q, 5898240 % 127), (H, 5898240 % 127)]
                nearestEven n =
                  let (quotient, remainder) = n `divMod` 2
                   in quotient + if remainder == 1 && odd quotient then 1 else 0
            mapM_
              ( \(n, unit, scale) ->
                  assertEqual (show (n, unit)) (Sp (nearestEven n)) (toSp unit (n % 2 / scale))
              )
              [(n, unit, scale) | n <- [-32 .. 32], (unit, scale) <- units],
          testCase "root ADR 0538 I1: signed lengths on either side of half an sp round to the nearest integer" $ do
            let units = [(Pt, 65536), (Mm, 23592960 % 127), (In, 4718592), (Q, 5898240 % 127), (H, 5898240 % 127)]
                samples = [(n % 2 + delta % 8, unit, scale) | n <- [-32 .. 32], delta <- [-1, 0, 1], (unit, scale) <- units]
            length samples @?= 975
            mapM_
              ( \(exact, unit, scale) -> do
                  let Sp actual = toSp unit (exact / scale)
                      distance = abs (fromInteger actual - exact)
                  assertBool (show (exact, unit, actual)) (distance <= 1 % 2 && (distance /= 1 % 2 || even actual))
              )
              samples,
          testCase "1pt is 65536sp" $ toSp Pt 1 @?= 65536,
          testCase "1in is 72pt" $ toSp In 1 @?= 4718592,
          testCase "25.4mm is 1in" $ toSp Mm (254 % 10) @?= 4718592,
          testCase "4Q is 1mm" $ toSp Q 4 @?= toSp Mm 1,
          testCase "4H is 1mm" $ toSp H 4 @?= toSp Mm 1,
          testProperty "mm rounds once, half to even, as parseDim did" $ property $ do
            r <- forAll genRational
            unSp (toSp Mm r) === round (r * 72 * 65536 / (254 % 10)),
          testProperty "pt rounds once, half to even, as parseDim did" $ property $ do
            r <- forAll genRational
            unSp (toSp Pt r) === round (r * 65536)
        ],
      testGroup
        "fromSp"
        [ testProperty "pt is exact" $ property $ do
            s <- forAll genSp
            fromSp Pt s * 65536 === toRational (unSp s),
          testProperty "in is exact" $ property $ do
            s <- forAll genSp
            fromSp In s * 72 * 65536 === toRational (unSp s)
        ],
      testGroup
        "zwToSp"
        [ testCase "a quarter of 10pt" $ zwToSp 655360 (1 % 4) @?= 163840,
          testCase "2.5 rounds to 2" $ zwToSp 10 (1 % 4) @?= 2,
          testCase "3.5 rounds to 4" $ zwToSp 14 (1 % 4) @?= 4,
          testCase "333/1000 of 10.5pt is rounded once (docs/adr ADR 0114)" $ do
            -- 333 × 688128 / 1000 = 229146.624
            zwToSp 688128 (333 % 1000) @?= 229147
            -- rounding each step separately would give a different value
            unSp (zwToSp 688128 (333 % 1000)) /= round (fromIntegral (round (333 / 1000 * 10.5 * 100 :: Double) :: Integer) / 100 * 65536 :: Double) @?= True,
          testCase "half of 1sp rounds to the even 0" $ zwToSp 1 (1 % 2) @?= 0,
          testCase "half of 3sp rounds to the even 2" $ zwToSp 3 (1 % 2) @?= 2,
          testCase "half of -3sp rounds to the even -2" $ zwToSp (-3) (1 % 2) @?= -2,
          testProperty "every amount is the product rounded once, half to even" $
            property $ do
              size <- forAll (Gen.integral (Range.linearFrom 0 (-10000000) 10000000))
              n <- forAll (Gen.integral (Range.linearFrom 0 (-5000) 5000))
              d <- forAll (Gen.element [1, 2, 3, 4, 7, 250, 500, 1000, 1024])
              zwToSp (Sp size) (n % d) === Sp (round ((n % d) * fromInteger size :: Rational))
        ],
      testGroup
        "mmText"
        [ testCase "0.1mm" $ mmText 18577 @?= "0.10mm",
          testCase "-0.1mm" $ mmText (-18577) @?= "-0.10mm",
          testCase "zero" $ mmText 0 @?= "0.00mm",
          testCase "a negative value that rounds to zero has no sign" $ mmText (-1) @?= "0.00mm",
          testCase "3mm keeps its trailing zeros" $ mmText (toSp Mm 3) @?= "3.00mm",
          testCase "18pt is 6.35mm" $ mmText (toSp Pt 18) @?= "6.35mm",
          testCase "27pt (9.525mm) rounds half to even" $ mmText (toSp Pt 27) @?= "9.52mm",
          testCase "9pt (3.175mm) rounds half to even" $ mmText (toSp Pt 9) @?= "3.18mm",
          testProperty "hundredths of a mm come back unrounded" $ property $ do
            k <- forAll (Gen.integral (Range.linear 0 100000))
            mmText (toSp Mm (k % 100)) === hundredths k
        ],
      testGroup
        "mmCeilText (docs/adr ADR 0210)"
        [ testCase "1sp is 0.01mm, not 0.00mm" $ mmCeilText 1 @?= "0.01mm",
          testCase "zero" $ mmCeilText 0 @?= "0.00mm",
          testCase "the sp on either side of 0.005mm are both 0.01mm" $ map mmCeilText [928, 929] @?= ["0.01mm", "0.01mm"],
          testCase "the sp below 1.24mm is 1.24mm, the sp above it 1.25mm" $ map mmCeilText [230356, 230357] @?= ["1.24mm", "1.25mm"],
          testCase "the sp of 3mm, just below it, is 3.00mm" $ mmCeilText (toSp Mm 3) @?= "3.00mm",
          testProperty "the hundredths of a mm rounded up" $ property $ do
            s <- forAll (Gen.integral (Range.linear 0 100000000))
            mmCeilText (Sp s) === hundredths (ceiling ((s * 2540) % 4718592))
        ],
      testGroup
        "ptText and emText"
        [ testCase "1sp is 0pt at four decimals" $ ptText 1 @?= "0",
          testCase "65536sp is 1pt" $ ptText 65536 @?= "1",
          testCase "3mm is 8.5039pt" $ ptText (toSp Mm 3) @?= "8.5039",
          testCase "9pt on 12.6pt is 0.7143em" $ emText (9 / (126 % 10)) @?= "0.7143"
        ],
      testGroup
        "showRationalDigits (docs/adr ADR 0114)"
        [ testCase "four digits of 0.03125 is 0.0312" $ showRationalDigits 4 (2048 % 65536) @?= "0.0312",
          testCase "six digits of -1/3 is -0.333333" $ showRationalDigits 6 (-(1 % 3)) @?= "-0.333333",
          testCase "ten digits of 1/20 is 0.05" $ showRationalDigits 10 (1 % 20) @?= "0.05"
        ]
    ]
