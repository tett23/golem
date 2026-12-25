-- | URLs written in a bibliography piece are URL parts (root ADR 0626).
module Bibliography0626Spec (tests) where

import Data.Char (isSpace, toLower)
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Text (Text)
import Data.Text qualified as T
import Golem.Bibliography (EntryPart (..), entryText)
import Golem.Bibliography.Formats
import Hedgehog (Gen, assert, forAll, property, (===))
import Hedgehog.Gen qualified as Gen
import Hedgehog.Range qualified as Range
import Test.Tasty
import Test.Tasty.HUnit hiding (assert)
import Test.Tasty.Hedgehog (testProperty)

tests :: TestTree
tests =
  testGroup
    "root ADR 0626: URLs in bibliography pieces"
    [ testCase "root ADR 0626 I1, I2: https://doi.org/{DOI} is one URL part" $
        parts Map.empty doi ["https://doi.org/{DOI}"] @?= Right [EntryUrl "https://doi.org/10.1/x"],
      testCase "root ADR 0626 I3, I4: {URL} alone is the whole value as a URL part" $
        parts Map.empty url ["{URL}"] @?= Right [EntryUrl "https://example.org/a"],
      testCase "root ADR 0626 I2, I4: {URL}/ keeps the slash as ordinary text" $
        parts Map.empty url ["{URL}/"] @?= Right [EntryUrl "https://example.org/a", EntryText "/"],
      testCase "root ADR 0626 I3: DOI: {DOI} stays ordinary text" $
        parts Map.empty doi ["DOI: {DOI}"] @?= Right [EntryText "DOI: ", EntryText "10.1/x"],
      testCase "root ADR 0626 I1, I2: full-width brackets around the URL stay ordinary text" $
        parts Map.empty doi ["（https://doi.org/{DOI}）"] @?= Right [EntryText "（", EntryUrl "https://doi.org/10.1/x", EntryText "）"],
      testCase "root ADR 0626 I1, I2: a final period is not in the URL" $
        parts Map.empty doi ["https://doi.org/{DOI}."] @?= Right [EntryUrl "https://doi.org/10.1/x", EntryText "."],
      testCase "root ADR 0626 I1, I2: a final full stop 。 is not in the URL" $
        parts Map.empty doi ["https://doi.org/{DOI}。"] @?= Right [EntryUrl "https://doi.org/10.1/x", EntryText "。"],
      testCase "root ADR 0626 I1: the scheme is matched without regard to case" $
        parts Map.empty doi ["HTTPS://doi.org/{DOI}"] @?= Right [EntryUrl "HTTPS://doi.org/10.1/x"],
      testCase "root ADR 0626 I1, I2: a space ends the URL after http://" $
        parts Map.empty doi ["http:// {DOI}"] @?= Right [EntryUrl "http://", EntryText " ", EntryText "10.1/x"],
      testCase "root ADR 0626 I3: an empty DOI omits the piece" $
        parts Map.empty [("DOI", "")] ["https://doi.org/{DOI}"] @?= Right [],
      testCase "root ADR 0626 I1: several final periods, commas, semicolons and colons are left out" $
        parts Map.empty doi ["https://doi.org/{DOI}.,;:"] @?= Right [EntryUrl "https://doi.org/10.1/x", EntryText ".,;:"],
      testCase "root ADR 0626 I1: kanji and kana end the URL" $
        parts Map.empty doi ["https://doi.org/{DOI}参照", "https://doi.org/{DOI}かな"]
          @?= Right [EntryUrl "https://doi.org/10.1/x", EntryText "参照", EntryUrl "https://doi.org/10.1/x", EntryText "かな"],
      testCase "root ADR 0626 I1: the end of a piece ends the URL" $
        parts Map.empty doi ["https://doi.org/{DOI}", "abc"] @?= Right [EntryUrl "https://doi.org/10.1/x", EntryText "abc"],
      testCase "root ADR 0626 I1, I4: a URL field ends the URL before it and stays a part of its own" $
        parts Map.empty (doi <> url) ["https://doi.org/{DOI}{URL}"] @?= Right [EntryUrl "https://doi.org/10.1/x", EntryUrl "https://example.org/a"],
      testCase "root ADR 0626 I1: a styled field inside the URL gives its style up to url" $
        parts (Map.fromList [("DOI", "italic"), ("title", "strong")]) (doi <> [("title", "T")]) ["{title} https://doi.org/{DOI}x"]
          @?= Right [EntryStyled "strong" [EntryText "T"], EntryText " ", EntryUrl "https://doi.org/10.1/xx"],
      testCase "root ADR 0626 I1: a field that starts a URL keeps its style on the text before the URL" $
        parts (Map.fromList [("title", "italic")]) [("title", "see https://a.example")] ["{title}."]
          @?= Right [EntryStyled "italic" [EntryText "see "], EntryUrl "https://a.example", EntryText "."],
      testCase "root ADR 0626 I4: a styled URL field keeps its style as before" $
        parts (Map.fromList [("URL", "strong")]) url ["https://x{URL}"]
          @?= Right [EntryUrl "https://x", EntryStyled "strong" [EntryUrl "https://example.org/a"]],
      testProperty "root ADR 0626 I2: the parts joined are the substituted text" $ property $ do
        pieces <- forAll genPieces
        entryText (bibliographyEntryParts styles pieces) === T.concat (map fragmentText (concat pieces)),
      testProperty "root ADR 0626 I3: a piece without http:// or https:// outside URL values has the parts of before" $ property $ do
        pieces <- forAll genPieces
        let plainPieces = filter (not . any hasScheme . runsOf) pieces
        bibliographyEntryParts styles plainPieces === concatMap (map before) plainPieces,
      testProperty "root ADR 0626 I1: each URL outside URL values is one URL part that ends by the rules" $ property $ do
        pieces <- forAll genPieces
        let fieldUrls = [t | BibliographyField "URL" t _ <- concat pieces]
            pieceUrls = [u | EntryUrl u <- concatMap flatten (bibliographyEntryParts styles pieces), u `notElem` fieldUrls]
            expected = concatMap (concatMap schemeRuns . runsOf) pieces
        map T.toLower pieceUrls === map T.toLower (filter (`notElem` fieldUrls) expected)
        mapM_ (\u -> assert (not (T.any isSpace u) && T.last u `notElem` (".,;:" :: String))) pieceUrls,
      testProperty "root ADR 0626 I4: every URL value is exactly one URL part" $ property $ do
        pieces <- forAll genPieces
        let values = [t | BibliographyField "URL" t _ <- concat pieces]
            urlParts = [u | EntryUrl u <- concatMap flatten (bibliographyEntryParts styles pieces)]
        assert (all (`elem` urlParts) values)
    ]
  where
    doi = [("DOI", "10.1/x")]
    url = [("URL", "https://example.org/a")]
    styles = Map.fromList [("title", "italic"), ("URL", "strong")]

-- | The entry parts of pieces written in a style, with the given values.
parts :: Map Text Text -> [(Text, Text)] -> [Text] -> Either Text [EntryPart ()]
parts styles values sources = do
  parsed <- traverse (parseBibliographyPiece ["DOI", "URL", "title"]) sources
  pieces <- renderBibliographyFragmentsDeferring (const False) (\key _ -> lookup key values) (const Nothing) parsed
  pure (bibliographyEntryParts styles (map (map fst) pieces))

fragmentText :: BibliographyFragment () -> Text
fragmentText = \case
  BibliographyLiteral t -> t
  BibliographyField _ t _ -> t

-- | The mapping before root ADR 0626, an oracle for I3.
before :: BibliographyFragment () -> EntryPart ()
before = \case
  BibliographyLiteral t -> EntryText t
  BibliographyField name t _ ->
    let part = if name == "URL" then EntryUrl t else EntryText t
     in if name `elem` ["title", "URL"] then EntryStyled (if name == "title" then "italic" else "strong") [part] else part

flatten :: EntryPart () -> [EntryPart ()]
flatten = \case
  EntryStyled _ ps -> concatMap flatten ps
  p -> [p]

-- | The texts of a piece between URL values.
runsOf :: [BibliographyFragment ()] -> [Text]
runsOf = map T.concat . splitOnUrl
  where
    splitOnUrl fs = case break isUrl fs of
      (run, []) -> [map fragmentText run]
      (run, _ : rest) -> map fragmentText run : splitOnUrl rest
    isUrl = \case
      BibliographyField "URL" _ _ -> True
      _ -> False

hasScheme :: Text -> Bool
hasScheme t = any (`T.isInfixOf` T.map toLower t) ["http://", "https://"]

-- | An independent reading of the end rules over one run.
schemeRuns :: Text -> [Text]
schemeRuns t
  | T.null t = []
  | startsScheme t =
      let body = T.dropWhileEnd (`elem` (".,;:" :: String)) (T.takeWhile (not . stops) t)
       in body : schemeRuns (T.drop (T.length body) t)
  | otherwise = schemeRuns (T.drop 1 t)
  where
    startsScheme s = any (`T.isPrefixOf` T.map toLower (T.take 8 s)) ["http://", "https://"]
    stops c = isSpace c || c `elem` ("和かカ。、）（" :: String)

genPieces :: Gen [[BibliographyFragment ()]]
genPieces = Gen.list (Range.linear 0 4) (Gen.list (Range.linear 0 5) genFragment)

genFragment :: Gen (BibliographyFragment ())
genFragment =
  Gen.choice
    [ BibliographyLiteral <$> genText,
      BibliographyField <$> Gen.element ["title", "DOI", "URL"] <*> genText <*> pure Nothing
    ]

genText :: Gen Text
genText = T.concat <$> Gen.list (Range.linear 1 4) (Gen.element ["http", "https", "HTTP", "://", "s", ":", "/", ".", ",", ";", "a", " ", "和", "か", "カ", "。", "、", "）", "（", "x"])
