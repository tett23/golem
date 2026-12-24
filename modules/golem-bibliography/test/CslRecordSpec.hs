module CslRecordSpec (tests) where

import Control.Monad (forM_)
import Data.Aeson qualified as J
import Data.ByteString.Lazy.Char8 qualified as BL
import Data.Text.Encoding qualified as TE
import Golem.Bibliography
import Golem.Bibliography.Csl
import Test.Tasty
import Test.Tasty.HUnit

tests :: TestTree
tests =
  testGroup
    "declared bibliography metadata"
    [ testCase "root ADR 0470 I2: previously discarded declaration fields survive CSL decoding" $ do
        records <- either (assertFailure . show) pure $ decodeCslRecords "[{\"id\":\"a\",\"DOI\":\"10.1000/a\",\"ISBN\":\"123\",\"publisher-place\":\"Tokyo\",\"collection-title\":\"Series\",\"collection-number\":3,\"edition\":2}]"
        case records of
          [record] -> do
            map (`recordText` record) ["DOI", "ISBN", "publisher-place", "collection-title", "collection-number", "edition"] @?= map Just ["10.1000/a", "123", "Tokyo", "Series", "3", "2"]
            ceId (recordEntry record) @?= "a"
          _ -> assertFailure "expected one record",
      testCase "root ADR 0480 I7, root ADR 0495 I3: integers beyond the legacy scalar limits leave the legacy scalar and entry views unchanged" $ do
        records <- either (assertFailure . show) pure $ decodeCslRecords "[{\"id\":\"a\",\"edition\":123456789012345678901,\"volume\":-123456789012345678901,\"small\":1e0,\"decimal\":1.0,\"string\":\"123456789012345678901\",\"fraction\":1.25,\"huge\":1e1000000000,\"tiny\":1e-1000000000,\"object\":{}}]"
        case records of
          [record] -> do
            recordText "edition" record @?= Nothing
            ceVolume (recordEntry record) @?= Nothing
          _ -> assertFailure "expected one record",
      testCase "root ADR 0480 I6: every JSON number has a decimal text, and only an exponent beyond 1024 digits stays in exponent form" $ do
        records <- either (assertFailure . show) pure $ decodeCslRecords "[{\"id\":\"a\",\"edition\":123456789012345678901,\"scaled\":123456789012345678901e1,\"hundred\":1e2,\"decimal\":1.0,\"fraction\":2.5,\"negative\":-0.125,\"huge\":1e1000000000,\"tiny\":1e-1000000000,\"string\":\"3\",\"object\":{}}]"
        case records of
          [record] -> do
            map (`recordNumberText` record) ["edition", "scaled", "hundred", "decimal", "fraction", "negative"] @?= map Just ["123456789012345678901", "1234567890123456789010", "100", "1", "2.5", "-0.125"]
            map (`recordNumberText` record) ["huge", "tiny"] @?= map Just ["1.0e1000000000", "1.0e-1000000000"]
            map (`recordNumberText` record) ["string", "object", "missing"] @?= replicate 3 Nothing
          _ -> assertFailure "expected one record",
      testCase "root ADR 0470 I9: sort keys stay with their corresponding valid author" $ do
        records <- either (assertFailure . show) pure $ decodeCslRecords "[{\"id\":\"a\",\"author\":[{}, {\"family\":\"Kadar\",\"given\":\"Daniel\",\"golem-sort-key\":\"kadar\"}, {\"literal\":\"Team\",\"golem-sort-key\":\"team\"}]}]"
        case records of
          [record] -> recordNames "author" record @?= [CslPerson (PersonalName (Just "Kadar") (Just "Daniel")) (Just "kadar"), CslPerson (LiteralName "Team") (Just "team")]
          _ -> assertFailure "expected one record",
      testCase "root ADR 0470 I2: editors retain personal and literal names" $ do
        records <- either (assertFailure . show) pure $ decodeCslRecords "[{\"id\":\"a\",\"editor\":[{\"family\":\"Smith\",\"given\":\"Ann\"},{\"literal\":\"Board\"}]}]"
        case records of
          [record] -> recordNames "editor" record @?= [CslPerson (PersonalName (Just "Smith") (Just "Ann")) Nothing, CslPerson (LiteralName "Board") Nothing]
          _ -> assertFailure "expected one record",
      testCase "root ADR 0470 I2: dates retain month and day" $ do
        records <- either (assertFailure . show) pure $ decodeCslRecords "[{\"id\":\"a\",\"issued\":{\"date-parts\":[[2011,10,25]]}}]"
        case records of
          [record] -> recordDate "issued" record @?= Just (DateParts 2011 (Just 10) (Just 25))
          _ -> assertFailure "expected one record",
      testCase "root ADR 0470 I8: calendar literals and missing years are not guessed or converted" $
        forM_ [("", Nothing), (",\"issued\":{\"date-parts\":[[null]]}", Nothing), (",\"issued\":{\"literal\":\"寛永某年\"}", Just (DateLiteral "寛永某年")), (",\"issued\":{\"date-parts\":[[null]],\"literal\":\"ヒジュラ暦1445年\"}", Just (DateLiteral "ヒジュラ暦1445年")), (",\"issued\":{\"date-parts\":[[1445]],\"calendar\":\"islamic\"}", Just (DateParts 1445 Nothing Nothing))] $ \(fields, expected) -> do
          records <- either (assertFailure . show) pure (decodeCslRecords (BL.fromStrict (TE.encodeUtf8 ("[{\"id\":\"a\"" <> fields <> "}]"))))
          case records of
            [record] -> recordDate "issued" record @?= expected
            _ -> assertFailure "expected one record",
      testCase "root ADR 0470 I3: missing, blank and structured fields are absent" $ do
        records <- either (assertFailure . show) pure $ decodeCslRecords "[{\"id\":\"a\",\"title\":\"  \",\"DOI\":null,\"edition\":{}}]"
        case records of
          [record] -> map (`recordText` record) ["title", "DOI", "edition", "ISBN"] @?= replicate 4 Nothing
          _ -> assertFailure "expected one record",
      testCase "root ADR 0470 I9: Japanese names retain explicit readings and blank keys are absent" $ do
        records <- either (assertFailure . show) pure $ decodeCslRecords "[{\"id\":\"a\",\"author\":[{\"family\":\"\\u5c71\\u7530\",\"golem-sort-key\":\"yamada\"},{\"family\":\"Smith\",\"golem-sort-key\":\"  \"}]}]"
        case records of
          [record] -> recordNames "author" record @?= [CslPerson (PersonalName (Just "山田") Nothing) (Just "yamada"), CslPerson (PersonalName (Just "Smith") Nothing) Nothing]
          _ -> assertFailure "expected one record",
      testCase "root ADR 0470 I2: records retain raw values beyond legacy scalar limits" $ do
        records <- either (assertFailure . show) pure $ decodeCslRecords "[{\"id\":\"a\",\"edition\":1.25,\"volume\":12345678901234567890,\"custom\":[\"value\"]}]"
        case records of
          [record] -> do
            fmap J.encode (recordValue "edition" record) @?= Just "1.25"
            fmap J.encode (recordValue "volume" record) @?= Just "12345678901234567890"
            fmap J.encode (recordValue "custom" record) @?= Just "[\"value\"]"
          _ -> assertFailure "expected one record",
      testCase "root ADR 0470 I3: unsupported scalar shapes do not become citation text" $ do
        records <- either (assertFailure . show) pure $ decodeCslRecords "[{\"id\":\"a\",\"DOI\":true,\"edition\":[],\"volume\":1.25,\"author\":null,\"issued\":[]}]"
        case records of
          [record] -> do
            map (`recordText` record) ["DOI", "edition", "volume"] @?= replicate 3 Nothing
            recordNames "author" record @?= []
            recordDate "issued" record @?= Nothing
          _ -> assertFailure "expected one record",
      testCase "root ADR 0470 I1, root ADR 0495 I3: legacy entries and their order are unchanged" $ do
        let input = "[{\"id\":\"a\",\"title\":\"Title\",\"author\":[{\"family\":\"Knuth\",\"given\":\"Donald\"}],\"issued\":{\"date-parts\":[[1981]]}},{\"title\":\"no id\"},null,{\"id\":\"b\"}]"
        fmap (map (ceId . recordEntry)) (decodeCslRecords input) @?= Right ["a", "b"]
        fmap (map (entryText . formatEntry (const Nothing) . recordEntry)) (decodeCslRecords input) @?= Right ["Knuth Donald. Title. 1981.", ""],
      testCase "root ADR 0470 I1: unknown fields still participate in unwritable character validation" $
        unread (BL.pack "[{\"id\":\"a\",\"unread\":\"\\u0000\"}]") @?= Left (CslUnwritable '\0' "/0/unread" 0),
      testCase "root ADR 0470 I1: malformed and non-array JSON are still refused" $ do
        unread "{}" @?= Left CslNotArray
        case unread "[" of
          Left CslNotJson {} -> pure ()
          other -> assertFailure (show other),
      testCase "root ADR 0790: the markup written in custom.golem, by field, and the values that are none" $ do
        let markupOf item = either (assertFailure . show) pure (unread ("[" <> standard <> "," <> item <> "]")) >>= \case [a, b] -> pure (writtenMarkup a b); _ -> assertFailure "two items"
            standard = "{\"id\":\"a\",\"title\":\"T\",\"note\":\" \"}"
        markupOf "{\"id\":\"a\",\"custom\":{\"golem\":{\"title\":\"[x: T]\",\"DOI\":\"d\",\"note\":\"n\",\"medium\":3,\"a/b\":\"\"}}}"
          >>= ( @?=
                  [ Left ("/custom/golem/DOI", MarkupNoField),
                    Left ("/custom/golem/a~1b", MarkupNoField),
                    Left ("/custom/golem/medium", MarkupNotText),
                    Left ("/custom/golem/note", MarkupNoStandard),
                    Right (WrittenMarkup "/custom/golem/title" "title" "[x: T]" "T")
                  ]
              )
        markupOf "{\"id\":\"a\",\"custom\":{\"golem\":[]}}" >>= (@?= [Left ("/custom/golem", MarkupNotText)])
        markupOf "{\"id\":\"a\",\"custom\":{\"other\":1}}" >>= (@?= []),
      testCase "root ADR 0790: an item of id and custom.golem alone is a supplement" $
        fmap (map isSupplement) (unread "[{\"id\":\"a\",\"custom\":{\"golem\":{}}},{\"id\":\"a\",\"custom\":{}},{\"id\":\"a\"},{\"id\":\"a\",\"type\":\"book\",\"custom\":{\"golem\":{}}}]")
          @?= Right [True, False, False, False],
      testCase "root ADR 0790: the markup of the title, the container and the publisher is set inside the brackets and the commas" $ do
        let entry json = either (assertFailure . show) pure (unread json) >>= \case [r] -> pure (formatEntry (`lookup` [("title", [1]), ("container-title", [2]), ("publisher", [3 :: Int])]) (recordEntry r)); _ -> assertFailure "one item"
        entry "[{\"id\":\"a\",\"type\":\"article-journal\",\"title\":\"\\u8ad6\",\"container-title\":\"\\u8a8c\",\"publisher\":\"\\u793e\"}]"
          >>= (@?= [EntryText "「", EntryMarkup "論" [1], EntryText "」、『", EntryMarkup "誌" [2], EntryText "』、", EntryMarkup "社" [3], EntryText "。"])
        entry "[{\"id\":\"a\",\"title\":\"T\",\"container-title\":\"C\",\"volume\":2,\"publisher\":\"P\"}]"
          >>= (@?= [EntryMarkup "T" [1], EntryText ". ", EntryMarkup "C" [2], EntryText ", vol. 2. ", EntryMarkup "P" [3], EntryText "."])
    ]
  where
    unread :: BL.ByteString -> Either CslJsonError [CslRecord ()]
    unread = decodeCslRecords
