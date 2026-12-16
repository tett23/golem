{- | [q] (root ADR 0631): the prose between an opening and a closing
quotation mark, chosen by the language of the place and the depth of the
nesting, or written as a string of two graphemes. I1, I2 and I5 of the
ADR, by the table of its boundary inputs and, for I1, by a property over
the depth and the language; I4 and I5 of root ADR 0634, the depth inside a
note and around hand-written kagi brackets.
-}
module QuoteSpec (tests) where

import Data.Map.Strict qualified as Map
import Data.Maybe (fromMaybe)
import Data.Text (Text)
import Data.Text qualified as T
import Golem.Doc.IR
import Golem.Eval.File.Context (EvalContext (..))
import Golem.Eval.Value (Value (..))
import Golem.Project.Style.Checks (parseStyle)
import Golem.Syntax
import Hedgehog
import Hedgehog.Gen qualified as Gen
import Hedgehog.Range qualified as Range
import Support
import Test.Tasty
import Test.Tasty.HUnit
import Test.Tasty.Hedgehog (testProperty)

-- | A book in a language, with the lines of style.toml given.
book :: Text -> Text -> EvalContext
book language style =
  baseCtx
    { ctxMeta = Map.fromList [("language", VString language)],
      ctxStyle = either (error . show) id (parseStyle (FileId 9) style)
    }

ja, en :: EvalContext
ja = book "ja" ""
en = book "en" ""

-- | The inlines of the paragraphs, without their spans.
inlinesIn :: EvalContext -> Text -> [[Inline]]
inlinesIn c src = [map unspan is | Paragraph _ is <- resultBodies (evalResult c src)]

unspan :: Inline -> Inline
unspan = \case
  Text _ t -> Text z t
  QuoteMark _ side t -> QuoteMark z side t
  Lang _ l xs -> Lang z l (map unspan xs)
  x -> x

z :: SrcSpan
z = mkSpan (FileId 0) 0 0

-- | The characters the output of a source shows, paragraph by paragraph.
shown :: EvalContext -> Text -> [Text]
shown c = map plain . inlinesIn c

plain :: [Inline] -> Text
plain = foldMap $ \case
  Text _ t -> t
  QuoteMark _ _ t -> t
  Lang _ _ xs -> plain xs
  Note _ _ _ bs -> "{" <> foldMap plain (noteParagraphs bs) <> "}"
  _ -> ""

codesIn :: EvalContext -> Text -> [Text]
codesIn c src = map diagCodeText (fst (evalSource c src))

-- | A row of the table: the source in a book, what it shows, and its codes.
row :: String -> EvalContext -> Text -> Text -> [Text] -> TestTree
row name c src expected codes = testCase name $ do
  codesIn c src @?= codes
  shown c src @?= [expected]

tests :: TestTree
tests =
  testGroup
    "[q] (root ADR 0631)"
    [ row "root ADR 0631 I1: [q: 東京] in a Japanese book" ja "[q: 東京]" "「東京」" [],
      row "root ADR 0631 I1: [q: 東京と[q: 大阪]] in a Japanese book" ja "[q: 東京と[q: 大阪]]" "「東京と『大阪』」" [],
      row "root ADR 0631 I1: three levels in a Japanese book, the depth 2 back to 「」" ja "[q: a[q: b[q: c]]]" "「a『b「c」』」" [],
      row "root ADR 0631 I1, I4: [q: Tokyo] in an English book" en "[q: Tokyo]" "“Tokyo”" [],
      row "root ADR 0631 I1, I4: [lang en: [q: Tokyo]] in a Japanese book" ja "[lang en: [q: Tokyo]]" "“Tokyo”" [],
      row "root ADR 0631 I1: [lang ja-JP: [q: 東京]] in an English book reads the primary language" en "[lang ja-JP: [q: 東京]]" "「東京」" [],
      row "root ADR 0631 I1: [q] in the body of @lang en" ja "@lang en\n[q: Tokyo]" "“Tokyo”" [],
      row "root ADR 0631 I1: [quotes] fr = [\"«»\"], [lang fr: [q: Paris]]" (book "ja" "[quotes]\nfr = [\"«»\"]\n") "[lang fr: [q: Paris]]" "«Paris»" [],
      row "root ADR 0631 I1: [quotes] ja changes the default of the book" (book "ja" "[quotes]\nja = [\"『』\", \"「」\"]\n") "[q: a[q: b]]" "『a「b」』" [],
      row "root ADR 0631 I2, I3: [q \"❝❞\": 東京]" ja "[q \"❝❞\": 東京]" "❝東京❞" [],
      row "root ADR 0631 I2: [q \"🙶🙷\": 東京]" ja "[q \"🙶🙷\": 東京]" "🙶東京🙷" [],
      row "root ADR 0631 I2: a grapheme of more than one character, [q \"❤️❤️\": 東京]" ja "[q \"❤️❤️\": 東京]" "❤️東京❤️" [],
      row "root ADR 0631 I1, I2: [q \"❝❞\": [q: 東京]] counts the outer [q]" ja "[q \"❝❞\": [q: 東京]]" "❝『東京』❞" [],
      row "root ADR 0631 I1: [q: ], the prose empty" ja "[q: ]" "「」" [],
      row "root ADR 0631 I5: [q \"❝\": 東京], one grapheme" ja "[q \"❝\": 東京]" "東京" ["G02182"],
      row "root ADR 0631 I5: [q \"❝❞❝\": 東京], three graphemes" ja "[q \"❝❞❝\": 東京]" "東京" ["G02182"],
      row "root ADR 0631 I5: [q \"❝❞\" \"「」\": 東京], two positional arguments" ja "[q \"❝❞\" \"「」\": 東京]" "東京" ["G02181"],
      row "root ADR 0631 I5: [q kind=\"❝❞\": 東京], a keyword argument" ja "[q kind=\"❝❞\": 東京]" "東京" ["G02181"],
      row "root ADR 0631 I5: the marks written as an expression" ja "[q [= \"❝❞\"]: 東京]" "東京" ["G02116"],
      testCase "root ADR 0631 I5: [q] without a prose slot is G02038" $
        codesIn ja "[q]" @?= ["G02038"],
      testCase "root ADR 0631 I3: a mark that is no bracket is a QuoteMark of its side" $
        inlinesIn ja "[q \"❝❞\": 東京]" @?= [[QuoteMark z QuoteOpening "❝", Text z "東京", QuoteMark z QuoteClosing "❞"]],
      testCase "root ADR 0631 I4: the marks of both scripts are the text written directly" $ do
        inlinesIn ja "[lang en: [q: Tokyo]]" @?= inlinesIn ja "[lang en: “Tokyo”]"
        inlinesIn ja "He said [q \"“”\": Tokyo]." @?= inlinesIn ja "He said “Tokyo”."
        inlinesIn ja "[q: 東京と[q: 大阪]]" @?= inlinesIn ja "「東京と『大阪』」",
      testProperty "root ADR 0631 I1: the marks by the depth and the language" propDepthAndLanguage,
      row "root ADR 0634 I4: [q] in a note counts the [q] outside the note" ja "[q: a[note: [q: b]]]" "「a{『b』}」" [],
      row "root ADR 0634 I4: [q] in a note without [q] outside is at the depth 0" ja "[note: [q: b]]" "{「b」}" [],
      row "root ADR 0634 I5: hand-written 「」 around [q] is not counted" ja "「彼は[q: 海]と言った」" "「彼は「海」と言った」" [],
      row "root ADR 0634 I5: hand-written 『』 around [q] is not counted" ja "『[q: 海]』" "『「海」』" []
    ]

{- | Nested [q] of a depth inside a [lang] of a language (or none) in a
book of a language, with or without [quotes] for fr: each level shows the
pair of its depth in the table of the primary language, the table
repeated from its start.
-}
propDepthAndLanguage :: Property
propDepthAndLanguage = property $ do
  depth <- forAll (Gen.int (Range.linear 1 7))
  bookLanguage <- forAll (Gen.element ["ja", "ja-JP", "en", "fr"])
  spanLanguage <- forAll (Gen.maybe (Gen.element ["ja", "ja-JP", "en", "en-US", "fr", "fr-CA", "de", "zh-Hant-TW"]))
  french <- forAll Gen.bool
  let style = if french then "[quotes]\nfr = [\"«»\", \"‹›\", \"“”\"]\n" else ""
      nest k = "[q: x" <> (if k > 1 then nest (k - 1) else "") <> "]"
      source = maybe (nest depth) (\l -> "[lang " <> l <> ": " <> nest depth <> "]") spanLanguage
      primary = T.takeWhile (/= '-') (fromMaybe bookLanguage spanLanguage)
      table = case primary of
        "ja" -> ["「」", "『』"]
        "fr" | french -> ["«»", "‹›", "“”"]
        _ -> ["“”", "‘’"]
      pairAt i = table !! (i `mod` length table)
      expected i k = T.take 1 (pairAt i) <> "x" <> (if k > 1 then expected (i + 1) (k - 1) else "") <> T.drop 1 (pairAt i)
  shown (book bookLanguage style) source === [expected (0 :: Int) depth]
