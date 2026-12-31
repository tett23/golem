module Main (main) where

import Data.Char (isAsciiLower, isDigit)
import Data.Either (isLeft)
import Data.List (nub)
import Data.Maybe (fromMaybe)
import Data.Text qualified as T
import Golem.Numerals (kanji)
import Golem.Numerals.Format
import Golem.Numerals.Notation
import Golem.TestSupport.PackageDirectory (enterPackageDirectory)
import NumberingSpec qualified
import Test.Tasty
import Test.Tasty.HUnit

main :: IO ()
main = enterPackageDirectory >> defaultMain tests

named :: T.Text -> Notation
named t = fromMaybe (error ("no notation " <> T.unpack t)) (notationNamed t)

tests :: TestTree
tests =
  testGroup
    "golem-numerals"
    [ testCase "root ADR 0480 I6: English ordinal notation has an unbounded positive domain" $ do
        notationRange ordinalEnNotation @?= (1, Nothing)
        map (writeNumber ordinalEnNotation) [0, -1, 1, 2, 3, 11, 12, 13, 21, 10 ^ (100 :: Int) + 23]
          @?= [Nothing, Nothing, Just "1st", Just "2nd", Just "3rd", Just "11th", Just "12th", Just "13th", Just "21st", Just (T.pack (show (10 ^ (100 :: Int) + 23 :: Integer)) <> "rd")],
      testCase "root ADR 0480 I6, I7: English ordinals require a caller that opts into the notation" $ do
        notationNamed "ordinal-en" @?= Nothing
        assertBool "note marks do not opt in" (isLeft (parseMarkFormat "{n:ordinal-en}"))
        assertBool "heading numbers do not opt in" (isLeft (parseHeadingNumberFormatText "{n:ordinal-en}"))
        let table name = if name == "edition" then Right (NumberSlot ()) else Left (unknownSlot name)
        parseFormatWithNotations (notations <> [ordinalEnNotation]) EscapesOnly table "{edition:ordinal-en}"
          @?= Right ([PNumber () (Just ordinalEnNotation)], []),
      testGroup
        "the integers of the IR are int64 (golem-doc ADR 0006)"
        [ testCase "kanji up to the ends of int64" $ do
            kanji (2 ^ (63 :: Int) - 1) @?= "九百二十二京三千三百七十二兆三百六十八億五千四百七十七万五千八百七"
            kanji (negate (2 ^ (63 :: Int))) @?= "マイナス九百二十二京三千三百七十二兆三百六十八億五千四百七十七万五千八百八"
            kanji (10 ^ (16 :: Int)) @?= "一京"
        ],
      testGroup
        "the table of notations (docs/adr/0177)"
        [ testCase "each row writes 1, 2, 3 and 12, and the ends of its range" $ do
            let row name = map (writeNumber (named name))
            row "arabic" [0, 1, 2, 3, 12] @?= map Just ["0", "1", "2", "3", "12"]
            row "arabic" [-1] @?= [Nothing]
            row "kanji" [0, 1, 2, 3, 12] @?= map Just ["〇", "一", "二", "三", "十二"]
            row "kanji" [-1] @?= [Nothing]
            row "kanji-digits" [0, 1, 2, 3, 12] @?= map Just ["〇", "一", "二", "三", "一二"]
            row "kanji-digits" [-1] @?= [Nothing]
            row "circled" [1, 2, 3, 12, 20, 21, 35, 36, 50] @?= map Just ["①", "②", "③", "⑫", "⑳", "㉑", "㉟", "㊱", "㊿"]
            row "circled" [0, 51] @?= [Nothing, Nothing]
            row "lower-alpha" [1, 2, 3, 12, 26, 27, 52] @?= map Just ["a", "b", "c", "l", "z", "aa", "az"]
            row "lower-alpha" [0] @?= [Nothing]
            row "upper-alpha" [1, 2, 3, 12, 27] @?= map Just ["A", "B", "C", "L", "AA"]
            row "upper-alpha" [0] @?= [Nothing]
            row "lower-roman" [1, 2, 3, 12, 1994, 3999] @?= map Just ["i", "ii", "iii", "xii", "mcmxciv", "mmmcmxcix"]
            row "lower-roman" [0, 4000] @?= [Nothing, Nothing]
            row "upper-roman" [1, 2, 3, 12, 3999] @?= map Just ["I", "II", "III", "XII", "MMMCMXCIX"]
            row "upper-roman" [0, 4000] @?= [Nothing, Nothing]
            row "iroha" [1, 2, 3, 12, 47] @?= map Just ["イ", "ロ", "ハ", "ヲ", "ス"]
            row "iroha" [0, 48] @?= [Nothing, Nothing]
            row "aiueo" [1, 2, 3, 12, 46] @?= map Just ["ア", "イ", "ウ", "シ", "ン"]
            row "aiueo" [0, 47] @?= [Nothing, Nothing]
            row "asterisks" [1, 2, 3, 12] @?= map Just ["*", "**", "***", "************"]
            row "asterisks" [0] @?= [Nothing]
            row "note-symbols" [1, 2, 3] @?= map Just ["*", "\x2020", "\x2021"],
          testCase "note-symbols are the seven of JLReq 4.2.2, and no more" $ do
            map (writeNumber noteSymbolsNotation) [1 .. 7] @?= map (Just . T.singleton) "*\x2020\x2021\x00B6\x00A7\x2016#"
            writeNumber noteSymbolsNotation 0 @?= Nothing
            writeNumber noteSymbolsNotation 8 @?= Nothing,
          testCase "the ranges come from the rows" $ do
            notationRange arabic @?= (0, Nothing)
            notationRange circledNotation @?= (1, Just 50)
            notationRange upperRomanNotation @?= (1, Just 3999)
            notationRange irohaNotation @?= (1, Just 47)
            notationRange aiueoNotation @?= (1, Just 46)
            notationRange noteSymbolsNotation @?= (1, Just 7)
            notationRange asterisksNotation @?= (1, Nothing),
          testCase "the names differ and are of lower-case letters, digits and -" $ do
            let names = map notationName notations
            length (nub names) @?= length names
            assertBool "the characters of the names" (all (T.all (\c -> isAsciiLower c || isDigit c || c == '-')) names)
            map notationName notations @?= ["arabic", "kanji", "kanji-digits", "circled", "lower-alpha", "upper-alpha", "lower-roman", "upper-roman", "iroha", "aiueo", "asterisks", "note-symbols"]
        ],
      testGroup
        "the reading of formats (docs/adr/0177)"
        [ testCase "escapes are characters" $ do
            parseMarkFormat "\\{{n}\\}" @?= Right (MarkFormat "{" arabic "}")
            parseMarkFormat "\\\\{n}" @?= Right (MarkFormat "\\" arabic "")
            parseMarkFormat "（{n:kanji}）" @?= Right (MarkFormat "（" kanjiNotation "）")
            parseMarkFormat "*{n}" @?= Right defaultMarkFormat,
          testCase "wrong formats" $ do
            let bad t = assertBool (T.unpack t) (isLeft (parseMarkFormat t))
            mapM_ bad ["\\a{n}", "{n}\\", "{n", "{n}}", "{x}", "{n:x}", "注", "{n}{n}", "{{n}}", "{}"],
          testCase "the table of a format decides what slots it reads" $ do
            assertBool "{chapter} in a mark format" (isLeft (parseMarkFormat "{chapter}"))
            parseNumberFormatText "{chapter}-{n}" @?= Right [PNumber SlotChapter Nothing, PLit "-", PNumber SlotOwn Nothing]
            parseNumberFormatText "{chapter:upper-roman}" @?= Right [PNumber SlotChapter (Just upperRomanNotation)],
          testCase "doubled braces are read only where the format allows them, and are reported" $ do
            let table = \case
                  "n" -> Right (NumberSlot ())
                  "一" -> Right (SampleSlot () kanjiNotation)
                  name -> Left (unknownSlot name)
            parseFormat DoubledToo table "{{{n}}}" @?= Right ([PLit "{", PNumber () Nothing, PLit "}"], [LegacyBraces, LegacyBraces])
            parseFormat DoubledToo table "\\{{n}\\}" @?= Right ([PLit "{", PNumber () Nothing, PLit "}"], [])
            parseFormat DoubledToo table "{一}" @?= Right ([PNumber () (Just kanjiNotation)], [LegacySample "一" kanjiNotation])
            assertBool "{{ without doubled braces" (isLeft (parseFormat EscapesOnly table "{{n}}")),
          testCase "root ADR 0424 I1: parseFormat keeps recommending \\{ and \\} in both readings" $ do
            let table = \case
                  "n" -> Right (NumberSlot ())
                  name -> Left (unknownSlot name)
                reason braces t = either (\e -> Just (formatCause e, formatReason e)) (const Nothing) (parseFormat braces table t)
                unclosed = Just (UnclosedBrace, "閉じていない { があります。文字の { は \\{ と書きます")
                unopened = Just (UnopenedBrace, "対応する { のない } があります。文字の } は \\} と書きます")
            reason DoubledToo "{n" @?= unclosed
            reason EscapesOnly "{n" @?= unclosed
            reason DoubledToo "n}" @?= unopened
            reason EscapesOnly "n}" @?= unopened,
          testCase "number formats" $ do
            formatNumber "第{n:kanji}章" [3] Nothing @?= Right "第三章"
            formatNumber "{1}.{2}" [3, 4] Nothing @?= Right "3.4"
            formatNumber "図{chapter}-{n}" [2] (Just 5) @?= Right "図5-2"
            formatNumber "{chapter:upper-roman}" [] (Just 4) @?= Right "IV"
            formatNumber "\\{{n}\\}" [7] Nothing @?= Right "{7}"
            renderMarkFormat (MarkFormat "{" kanjiNotation "）") @?= "\\{{n:kanji}）",
          -- docs/adr/0260
          testCase "I5: formatNumberIn writes {n} in the notation of the section, a slot with a notation in its own" $ do
            formatNumberIn (Just lowerRomanNotation) "{n}" [4] Nothing @?= Right "iv"
            formatNumberIn (Just lowerRomanNotation) "- {n} -" [4] Nothing @?= Right "- iv -"
            formatNumberIn (Just lowerRomanNotation) "{n:upper-roman}" [4] Nothing @?= Right "IV"
            formatNumberIn Nothing "{n}" [4] Nothing @?= formatNumber "{n}" [4] Nothing
            -- a number the notation of the section cannot write is its slot without a notation
            formatNumberIn (Just circledNotation) "{n}" [51] Nothing @?= Left (Unwritable "n" 51)
            formatNumberIn (Just circledNotation) "{n:upper-roman}" [51] Nothing @?= Right "LI",
          -- docs/adr/0213
          testCase "N6: formatNumber writes the ends of each notation and returns Left past them" $ do
            let ends =
                  [ ("circled", [1, 50], [0, 51]),
                    ("iroha", [47], [48]),
                    ("aiueo", [46], [47]),
                    ("note-symbols", [7], [8]),
                    ("upper-roman", [1, 3999], [0, 4000]),
                    ("lower-roman", [1, 3999], [0, 4000]),
                    ("lower-alpha", [1, 26, 27], [0]),
                    ("arabic", [0], []),
                    ("kanji", [0], []),
                    ("kanji-digits", [0], [])
                  ]
            sequence_
              [ do
                  mapM_ (\k -> assertBool (T.unpack (name <> " " <> T.pack (show k))) (either (const False) (const True) (formatNumber ("{n:" <> name <> "}") [k] Nothing))) ins
                  mapM_ (\k -> formatNumber ("{n:" <> name <> "}") [k] Nothing @?= Left (Unwritable ("n:" <> name) k)) outs
              | (name, ins, outs) <- ends
              ]
            formatNumber "{n:lower-alpha}" [27] Nothing @?= Right "aa",
          testCase "N3: the Left is the first slot from the left the notation cannot write" $ do
            formatNumber "{1:upper-roman}-{n:circled}" [0, 51] Nothing @?= Left (Unwritable "1:upper-roman" 0)
            formatNumber "{1}-{n:note-symbols}" [51, 8] Nothing @?= Left (Unwritable "n:note-symbols" 8)
            formatNumber "{chapter:iroha}-{n:circled}" [51] (Just 48) @?= Left (Unwritable "chapter:iroha" 48)
            formatNumber "{n:circled}" [50] Nothing @?= Right "㊿"
            -- a slot without its number writes nothing and is never unwritable
            formatNumber "{chapter:circled}{n}" [3] Nothing @?= Right "3",
          testCase "root ADR 0872 I9: a count that is not known is the text given for it in its slot alone, whatever its notation" $ do
            formatCounts "?" "図{chapter}-{n}" [Just 1] (Just Nothing) @?= Right "図?-1"
            formatCounts "?" "第{n:kanji}章" [Nothing] Nothing @?= Right "第?章"
            formatCounts "?" "{1}.{2:kanji}" [Just 2, Nothing] Nothing @?= Right "2.?"
            formatRefCounts "?" "({chapter}.{n})" [Nothing] (Just Nothing) @?= Right "?.?",
          testCase "root ADR 0641 I4: formatRefCounts and formatTagNumber" $ do
            formatRefCounts "?" "図{chapter}-{n}" [Just 1] (Just (Just 3)) @?= Right "3-1"
            formatRefCounts "?" "図{chapter}.{n}" [Just 1] (Just (Just 3)) @?= Right "3.1"
            formatRefCounts "?" "({chapter}.{n})" [Just 1] (Just (Just 3)) @?= Right "3.1"
            formatRefCounts "?" "図{n}" [Just 1] Nothing @?= Right "1"
            formatRefCounts "?" "{n}番" [Just 1] Nothing @?= Right "1"
            formatRefCounts "?" "{chapter:kanji}-{n}" [Just 1] (Just (Just 3)) @?= Right "三-1"
            formatTagNumber "({chapter}.{n})" "A" @?= "(A)"
            formatTagNumber "[{chapter}.{n}]" "A" @?= "[A]"
        ],
      NumberingSpec.tests
    ]
