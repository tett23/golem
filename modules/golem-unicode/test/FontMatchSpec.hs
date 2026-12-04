module FontMatchSpec (tests) where

import Data.Text (Text)
import Golem.Unicode.FontMatch (isEmojiCluster, matchesUnicodeFont, parseUnicodeFontMatch)
import Test.Tasty
import Test.Tasty.HUnit

tests :: TestTree
tests =
  testGroup
    "Unicode font conditions"
    [ testCase "root ADR 0549 I2: literal conditions match the full cluster without normalization" $ do
        results "char=？" ["？", "?", "！", "？\xFE0F"] @?= Just [True, False, False, False]
        results "char=e\x0301" ["e\x0301", "é", "e", "e\x0300"] @?= Just [True, False, False, False],
      testCase "root ADR 0549 I2: scalar bounds are inclusive and classify the leading scalar" $
        results "U+3001..U+3002" ["\x3000", "、", "。", "〃", "、\xFE0E"] @?= Just [False, True, True, False, True],
      testCase "root ADR 0549 I2: categories include groups, leaves and the unassigned default" $ do
        results "gc=P" ["？", "?", "「", "」", "A", "🚗"] @?= Just [True, True, True, True, False, False]
        results "gc=Ps" ["「", "」", "、"] @?= Just [True, False, False]
        results "gc=LC" ["e", "E", "ǅ", "海"] @?= Just [True, True, True, False]
        results "gc=Nd" ["1", "1️⃣", "①"] @?= Just [True, True, False]
        results "gc=Cn" ["\x0378", "\x10940"] @?= Just [True, False],
      testCase "root ADR 0549 I2: script aliases use Unicode 17 including Sidetic" $ do
        results "sc=Sidt" ["\x1093F", "\x10940", "\x10959", "\x1095A"] @?= Just [False, True, True, False]
        results "sc=Latn" ["A", "e\x0301", "海"] @?= Just [True, True, False]
        results "sc=Zzzz" ["\x0378", "A"] @?= Just [True, False],
      testCase "root ADR 0549 I2: emoji from the RGI union match only as complete clusters" $ do
        let rgi = ["😀", "\x1FAEA", "🇯🇵", "1️⃣", "👍🏽", "👨\x200D👩\x200D👧", "❤️", "\x1F3F4\xE0067\xE0062\xE0073\xE0063\xE0074\xE007F"]
            text = ["", "1", "?", "❤", "❤\xFE0E", "1\x20E3", "🇯", "😀A"]
        map isEmojiCluster rgi @?= replicate (length rgi) True
        map isEmojiCluster text @?= replicate (length text) False,
      testCase "root ADR 0549 A3: malformed conditions have no parsed value" $
        map parseUnicodeFontMatch ["char=", "char=海？", "gc=nd", "sc=Hiragana", "U+010", "U+3002..U+3001", "U+D7FF..U+E000", "U+D800", "U+110000"] @?= replicate 9 Nothing
    ]

results :: Text -> [Text] -> Maybe [Bool]
results condition clusters = do
  matcher <- parseUnicodeFontMatch condition
  pure (map (matchesUnicodeFont matcher) clusters)
