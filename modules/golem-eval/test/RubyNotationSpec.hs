-- | The ruby of one reading and the index of levels by name (root ADR 0511).
module RubyNotationSpec (tests) where

import Data.List (sort)
import Data.Text (Text)
import Data.Text qualified as T
import Golem.Doc.IR
import Golem.Doc.Plain (inlineTextWith)
import Golem.Eval.Number (renderIRNumber)
import Support
import Test.Tasty
import Test.Tasty.HUnit

-- | The inlines of the paragraphs of a source and the codes of its diagnostics.
evaluated :: Text -> ([Inline], [Text])
evaluated src =
  let (ds, r) = evalSource baseCtx src
   in (concat [xs | Paragraph _ xs <- resultBodies r], map diagCodeText ds)

-- | The rubies of a source: the text of the base, the reading, the reading on the other side and the marks of kenten on the reading.
rubiesOf :: Text -> [(Text, Text, Maybe Text, [Maybe Text])]
rubiesOf src = [(baseText (raBase a), raReading a, raOtherReading a, roReadingKenten (raOptions a)) | Ruby _ _ a <- fst (evaluated src)]
  where
    baseText = T.concat . map (\case Text _ t -> t; _ -> "")

-- | The index marks of a source.
indexOf :: Text -> [([Text], [Text], IndexKind)]
indexOf src = [(map (foldMap (inlineTextWith renderIRNumber)) ts, rs, k) | IndexMark _ (IndexEntry ts rs k) <- fst (evaluated src)]

codes :: Text -> [Text]
codes = sort . snd . evaluated

-- | A ruby of @p@ positional arguments and @s@ prose slots.
rubyOf :: Int -> Int -> Text
rubyOf p s =
  "[ruby"
    <> T.concat [" r" <> T.pack (show i) | i <- [1 .. p]]
    <> (if s == 0 then "" else ": " <> T.intercalate "|" ["b" <> T.pack (show i) | i <- [1 .. s]])
    <> "]\n"

tests :: TestTree
tests =
  testGroup
    "the ruby of one reading and the index of levels by name (root ADR 0511)"
    [ testCase "root ADR 0511 I1, I2: rubies of 0 to 3 positional arguments and 0 to 3 slots" $
        sequence_
          [ do
              let src = rubyOf p s
              codes src @?= sort (["G02304" | p /= 1] <> ["G02038" | s /= 1])
              rubiesOf src @?= [("b1", "r1", Nothing, []) | p == 1, s == 1]
          | p <- [0 .. 3],
            s <- [0 .. 3]
          ],
      testCase "root ADR 0511 I1: the reading is the positional argument and the base the slot" $ do
        rubiesOf "[ruby さみだれ: 五月雨]\n" @?= [("五月雨", "さみだれ", Nothing, [])]
        rubiesOf "[ruby じ: 字]\n" @?= [("字", "じ", Nothing, [])]
        rubiesOf "[ruby \"Tokyo Tower\": 東京タワー]\n" @?= [("東京タワー", "Tokyo Tower", Nothing, [])]
        rubiesOf "[ruby [= \"とう\"]: 東]\n" @?= [("東", "とう", Nothing, [])]
        rubiesOf "[ruby [kenten: とう]: 東]\n" @?= [("東", "とう", Nothing, [Just "sesame", Just "sesame"])]
        rubiesOf "[ruby とうきょう other=Tokyo: 東京]\n" @?= [("東京", "とうきょう", Just "Tokyo", [])]
        rubiesOf "[ruby \"\": 漢字]\n" @?= [("漢字", "", Nothing, [])]
        rubiesOf "[ruby とう: 東][ruby きょう: 京]\n" @?= [("東", "とう", Nothing, []), ("京", "きょう", Nothing, [])]
        codes "[ruby さみだれ: 五月雨][ruby とう side=after size=0.5zw align=start overhang-side=none: 東]\n" @?= [],
      testCase "root ADR 0534 I1: the old notation is G02304, and G02038 for its two slots" $ do
        codes "[ruby: 東/京|とう/きょう]\n" @?= ["G02038", "G02304"]
        rubiesOf "[ruby: 東/京|とう/きょう]\n" @?= [],
      testCase "root ADR 0511 I2: a wrong count of readings is G02304, of slots G02038" $ do
        codes "[ruby とう きょう: 東京]\n" @?= ["G02304"]
        codes "[ruby とう: 東|京]\n" @?= ["G02038"]
        codes "[ruby: 東|京]\n" @?= ["G02038", "G02304"]
        rubiesOf "[ruby: 東|京]\n" @?= [],
      testCase "root ADR 0511 I3: a reading of another inline is G02043, an empty other G02317" $ do
        codes "[ruby [bold: とう]: 東]\n" @?= ["G02043"]
        codes "[ruby とう other=[bold: East]: 東]\n" @?= ["G02043"]
        codes "[ruby とうきょう other=\"\": 東京]\n" @?= ["G02317"]
        rubiesOf "[ruby とうきょう other=\"\": 東京]\n" @?= []
        codes "[ruby とう side=both: 東]\n" @?= ["G02157"],
      testCase "root ADR 0511 I7: a / splits neither a ruby nor an index" $ do
        rubiesOf "[ruby えー: a/b]\n" @?= [("a/b", "えー", Nothing, [])]
        rubiesOf "[ruby \"か/な\": 字]\n" @?= [("字", "か/な", Nothing, [])]
        indexOf "[index reading=くみはん sub=和文組版 sub-reading=わぶんくみはん: 組版]\n" @?= [(["組版", "和文組版"], ["くみはん", "わぶんくみはん"], IndexPoint)]
        indexOf "[index reading=わぶんくみはん see=組版 see-sub=和文組版: 和文組版]\n" @?= [(["和文組版"], ["わぶんくみはん"], IndexSee SeeAuto ["組版", "和文組版"])]
        indexOf "[index reading=えー: a\\/b]\n" @?= [(["a/b"], ["えー"], IndexPoint)]
        codes "[index reading=えー: a\\/b]\n" @?= [],
      testCase "root ADR 0511 I7: sub and sub-reading go together, and see-sub with see" $ do
        codes "[index reading=くみはん sub=和文組版: 組版]\n" @?= ["G02042"]
        codes "[index reading=くみはん sub-reading=わぶんくみはん: 組版]\n" @?= ["G02042"]
        codes "[index reading=くみはん see-sub=和文組版: 組版]\n" @?= ["G02146"]
        indexOf "[index reading=くみはん sub=和文組版: 組版]\n" @?= [],
      testCase "root ADR 0544 I1, I3: index slashes are literal in terms, readings and references" $ do
        let bare = "[index reading=a/b sub=sub sub-reading=c/d see=e/f see-sub=g/h: x/y]\n"
            escaped = "[index reading=\"a\\/b\" sub=sub sub-reading=\"c\\/d\" see=\"e\\/f\" see-sub=\"g\\/h\": x\\/y]\n"
            expected = [(["x/y", "sub"], ["a/b", "c/d"], IndexSee SeeAuto ["e/f", "g/h"])]
        indexOf bare @?= expected
        indexOf escaped @?= expected
        codes bare @?= []
        codes escaped @?= []
        -- a term has markup (root ADR 0789)
        indexOf "[index reading=a: [bold: x/y]]\n" @?= [(["x/y"], ["a"], IndexPoint)]
    ]
