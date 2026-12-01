module BibliographySortSpec (tests) where

import Control.Monad (forM_, when)
import Data.List (permutations)
import Data.Map.Strict qualified as Map
import Data.Set qualified as Set
import Data.Text qualified as T
import Golem.Assemble.BibliographyNames (BibliographyName (..))
import Golem.Assemble.BibliographySort
import Test.Tasty
import Test.Tasty.HUnit

entry :: String -> SortFields
entry = \case
  "a" -> SortFields ["alpha"] (Just 2020) "Z" "en-US" 2
  "b" -> SortFields ["beta"] (Just 2010) "A" "ja" 0
  "c" -> SortFields ["alpha"] (Just 2010) "B" "fr" 1
  _ -> SortFields ["alpha"] (Just 2020) "Z" "en-GB" 3

tests :: TestTree
tests =
  testGroup
    "bibliography sorting"
    [ testCase "root ADR 0470 I7: unkeyed Han and kana surnames need a warning" $
        forM_ ["山田", "やまだ", "ヤマダ", "ﾔﾏﾀﾞ", "𠮷田", "Smith山田"] $ \family ->
          assertBool (show family) (authorNeedsSortKeyWarning True ["author", "year"] Nothing (Just (PersonalName (Just family) Nothing))),
      testCase "root ADR 0470 I7: other scripts and emoji do not need a reading warning" $
        forM_ ["Smith", "김", "Παπα", "🙂"] $ \family ->
          assertBool (show family) (not (authorNeedsSortKeyWarning True ["author"] Nothing (Just (PersonalName (Just family) Nothing)))),
      testCase "root ADR 0470 I7: an explicit reading avoids the warning" $
        assertBool "reading" (not (authorNeedsSortKeyWarning True ["author"] (Just "yamada") (Just (PersonalName (Just "山田") Nothing)))),
      testCase "root ADR 0470 I7: no bibliography or no author sort avoids the warning" $ do
        let author = Just (PersonalName (Just "山田") Nothing)
        authorNeedsSortKeyWarning False ["author"] Nothing author @?= False
        authorNeedsSortKeyWarning True ["citation"] Nothing author @?= False,
      testCase "root ADR 0470 I7: given names, literal names and an absent author are not surnames" $ do
        authorNeedsSortKeyWarning True ["author"] Nothing (Just (PersonalName (Just "Smith") (Just "太郎"))) @?= False
        authorNeedsSortKeyWarning True ["author"] Nothing (Just (LiteralName "研究会")) @?= False
        authorNeedsSortKeyWarning True ["author"] Nothing Nothing @?= False,
      testCase "root ADR 0470 I7: blank readings are missing just as in the CSL reader" $
        forM_ [Nothing, Just "", Just "  "] $ \reading ->
          assertBool (show reading) (authorNeedsSortKeyWarning True ["author"] reading (Just (PersonalName (Just "山田") Nothing))),
      testCase "root ADR 0488 I1: same-group suffixes follow the first citation, not the key" $
        bibliographyYearSuffixes [("b", 1, "same" :: String), ("a", 2, "same")] @?= Map.fromList [("b", "a"), ("a", "b")],
      testCase "root ADR 0488 I1, I2: key order equal to citation order keeps the earlier suffixes" $
        bibliographyYearSuffixes [("a", 1, "same" :: String), ("b", 2, "same")] @?= Map.fromList [("a", "a"), ("b", "b")],
      testCase "root ADR 0488 I1: three works cited 2, 3, 1 receive suffixes in citation order" $
        bibliographyYearSuffixes [("a", 2, ()), ("b", 3, ()), ("c", 1, ())] @?= Map.fromList [("c", "a"), ("a", "b"), ("b", "c")],
      testCase "root ADR 0488 I1, I2: every citation order of groups of one to four works" $
        forM_ [1 .. 4 :: Int] $ \size ->
          let keys = [T.pack ("k" <> show index) | index <- [1 .. size]]
           in forM_ (permutations [1 .. size]) $ \numbers ->
                forM_ [id, reverse] $ \arrange -> do
                  let input = arrange [(key, number, ()) | (key, number) <- zip keys numbers]
                      result = bibliographyYearSuffixes input
                      expected
                        | size == 1 = Map.empty
                        | otherwise = Map.fromList [(key, T.singleton (toEnum (fromEnum 'a' + number - 1))) | (key, number) <- zip keys numbers]
                  result @?= expected
                  -- I2: the suffixed works and the suffix numbers are those before root ADR 0488.
                  Map.keysSet result @?= (if size == 1 then mempty else Set.fromList keys)
                  Set.fromList (Map.elems result) @?= Set.fromList (Map.elems (bibliographyYearSuffixes [(key, 0, ()) | key <- keys])),
      testCase "root ADR 0488 I1, I2: the twenty-seventh cited work of a group receives aa" $ do
        let keys = [T.pack ("k" <> show number) | number <- [100 :: Int .. 126]]
            result = bibliographyYearSuffixes [(key, 28 - position, ()) | (key, position) <- zip keys [1 ..]]
        Map.lookup "k126" result @?= Just "a"
        Map.lookup "k101" result @?= Just "z"
        Map.lookup "k100" result @?= Just "aa"
        Map.size result @?= 27,
      testCase "root ADR 0488 I1: a repeated key counts from its first citation" $
        bibliographyYearSuffixes [("a", 3, ()), ("b", 2, ()), ("a", 1, ())] @?= Map.fromList [("a", "a"), ("b", "b")],
      testCase "root ADR 0470 I4: separate author-year groups are numbered independently" $
        bibliographyYearSuffixes [("b", 1, 2020 :: Int), ("a", 2, 2020), ("d", 3, 2021), ("c", 4, 2021)] @?= Map.fromList [("b", "a"), ("a", "b"), ("d", "a"), ("c", "b")],
      testCase "root ADR 0470 I4: empty, singleton and repeated keys have no ambiguity suffix" $ do
        bibliographyYearSuffixes ([] :: [(T.Text, Int, Int)]) @?= Map.empty
        bibliographyYearSuffixes [("a", 1, 2020 :: Int)] @?= Map.empty
        bibliographyYearSuffixes [("a", 1, 2020 :: Int), ("a", 2, 2020)] @?= Map.empty,
      testCase "root ADR 0488 I1: suffix assignment depends on citation numbers, not input order" $
        bibliographyYearSuffixes [("b", 2, ()), ("a", 3, ()), ("c", 1, ())] @?= bibliographyYearSuffixes [("c", 1, ()), ("b", 2, ()), ("a", 3, ())],
      testCase "root ADR 0470 I9: the author key removes canonical Latin accents and lowercases" $
        authorSortKey " " Nothing (Just (PersonalName (Just "Kádár") Nothing)) @?= "kadar",
      testCase "root ADR 0470 I9: an explicit reading takes precedence over the name" $
        authorSortKey " " (Just "Yamada") (Just (PersonalName (Just "山田") (Just "太郎"))) @?= "yamada",
      testCase "root ADR 0470 I9: blank readings fall back just as in CSL records and warning checks" $
        forM_ [Nothing, Just "", Just "  "] $ \reading ->
          authorSortKey " / " reading (Just (PersonalName (Just "Kádár") (Just "Dániel"))) @?= "kadar / daniel",
      testCase "root ADR 0470 I9: a nonblank explicit reading retains its spaces" $
        authorSortKey " " (Just " Yamada ") (Just (PersonalName (Just "山田") Nothing)) @?= " yamada ",
      testCase "root ADR 0470 I9: a missing reading uses the configured family-given separator" $
        authorSortKey " / " Nothing (Just (PersonalName (Just "Kádár") (Just "Dániel"))) @?= "kadar / daniel",
      testCase "root ADR 0470 I9: a literal name has a lowercase sort key" $
        authorSortKey " " Nothing (Just (LiteralName "Institute")) @?= "institute",
      testCase "root ADR 0470 I9: an absent author has an empty key" $
        authorSortKey " " Nothing Nothing @?= "",
      testCase "root ADR 0470 I4: locators stay attached to their keys after sorting" $
        sortBibliographyEntries ["author"] Nothing (entry . fst) ([("b", "page 2"), ("a", "page 1")] :: [(String, String)]) @?= [("a", "page 1"), ("b", "page 2")],
      testCase "root ADR 0470 I9: supplied normalized author keys use code-point order" $
        sortBibliographyEntries ["author"] Nothing id [SortFields ["kz"] Nothing "" "" 0, SortFields ["kadar"] Nothing "" "" 1] @?= [SortFields ["kadar"] Nothing "" "" 1, SortFields ["kz"] Nothing "" "" 0],
      testCase "root ADR 0470 I4: later sort keys break ties" $
        sortBibliographyEntries ["author", "year"] Nothing entry ["a", "b", "c"] @?= ["c", "a", "b"],
      testCase "root ADR 0470 I4: citation order is explicit and keeps each payload" $
        sortBibliographyEntries ["citation"] Nothing entry ["a", "c", "b"] @?= ["b", "c", "a"],
      testCase "root ADR 0470 I4: title order is independent of the citation order" $
        sortBibliographyEntries ["title"] Nothing entry ["a", "c", "b"] @?= ["b", "c", "a"],
      testCase "root ADR 0470 I4: language order uses primary subtags and a wildcard group" $
        sortBibliographyEntries ["language", "citation"] (Just ["ja", "*", "en"]) entry ["a", "c", "b", "d"] @?= ["b", "c", "a", "d"],
      testCase "root ADR 0470 I4: equal keys preserve input order" $
        sortBibliographyEntries ["author", "year", "title", "language"] Nothing entry ["d", "a"] @?= ["d", "a"],
      testCase "root ADR 0470 I4: an empty key list preserves written order" $
        sortBibliographyEntries [] Nothing entry ["c", "b", "a"] @?= ["c", "b", "a"],
      testCase "root ADR 0470 I4: an empty bibliography remains empty" $
        sortBibliographyEntries ["author"] Nothing entry [] @?= ([] :: [String]),
      testCase "root ADR 0488 I4, I5: author lists of zero to three authors compare lexicographically, shorter prefix first" $ do
        let names = ["abe", "kudo", "richardson"]
            lists = concat [sequence (replicate count names) | count <- [0 .. 3]]
            fields authors number = SortFields authors Nothing "" "" number
            lexicographic [] [] = EQ
            lexicographic [] _ = LT
            lexicographic _ [] = GT
            lexicographic (x : xs) (y : ys) = compare x y <> lexicographic xs ys
            firstKey = \case
              author : _ -> author
              [] -> ""
        forM_ lists $ \left ->
          forM_ lists $ \right -> do
            let input = [fields left 0, fields right 1]
                sorted = sortBibliographyEntries ["author"] Nothing id input
                expected = if lexicographic left right == GT then reverse input else input
            assertEqual (show (left, right)) expected sorted
            -- I5: different first-author keys keep the order before root ADR 0488.
            when (firstKey left /= firstKey right) $
              assertEqual (show (left, right)) (if compare (firstKey left) (firstKey right) == GT then reverse input else input) sorted,
      testCase "root ADR 0488 I4: a single author precedes a coauthored work by the same first author" $
        sortBibliographyEntries ["author", "year", "title"] Nothing id [SortFields ["kudo", "richardson"] (Just 2018) "a" "" 0, SortFields ["kudo"] (Just 2018) "z" "" 1]
          @?= [SortFields ["kudo"] (Just 2018) "z" "" 1, SortFields ["kudo", "richardson"] (Just 2018) "a" "" 0],
      testCase "root ADR 0488 I4: coauthored works follow the second author" $
        sortBibliographyEntries ["author"] Nothing id [SortFields ["kudo", "richardson"] Nothing "" "" 0, SortFields ["kudo", "matsumoto"] Nothing "" "" 1]
          @?= [SortFields ["kudo", "matsumoto"] Nothing "" "" 1, SortFields ["kudo", "richardson"] Nothing "" "" 0],
      testCase "root ADR 0488 I4: equal author lists fall to the next declared key" $
        sortBibliographyEntries ["author", "year"] Nothing id [SortFields ["kudo", "richardson"] (Just 2019) "" "" 0, SortFields ["kudo", "richardson"] (Just 2018) "" "" 1]
          @?= [SortFields ["kudo", "richardson"] (Just 2018) "" "" 1, SortFields ["kudo", "richardson"] (Just 2019) "" "" 0],
      testCase "root ADR 0488 I4: equal normalized first authors are ordered by the second author" $ do
        let key family = authorSortKey " " Nothing (Just (PersonalName (Just family) Nothing))
            mueller = SortFields [key "Müller", key "Zeta"] Nothing "" "" 0
            muller = SortFields [key "Muller", key "Alpha"] Nothing "" "" 1
        key "Müller" @?= key "Muller"
        sortBibliographyEntries ["author"] Nothing id [mueller, muller] @?= [muller, mueller]
    ]
