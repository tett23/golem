-- | The tests of root ADR 0627: cycles of type aliases are E02116 where the aliases are written.
module AliasCycleSpec (aliasCycleTests) where

import Control.Monad (forM_)
import Data.List (nub, sort, sortOn)
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Maybe (fromMaybe, listToMaybe)
import Data.Set (Set)
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Text qualified as T
import Golem.Syntax
import Hedgehog (Gen, annotate, forAll, property, withTests, (===))
import Hedgehog qualified
import Hedgehog.Gen qualified as Gen
import Hedgehog.Range qualified as Range
import Support
import Test.Tasty
import Test.Tasty.HUnit
import Test.Tasty.Hedgehog (testProperty)

aliasCycleTests :: TestTree
aliasCycleTests =
  testGroup
    "root ADR 0627: cycles of type aliases"
    [ testCase "root ADR 0627 I1, I4: a file without aliases has no E02116" $
        noDiagnostics "f :: Nat\nf = 1\n",
      testCase "root ADR 0627 I1, I4: an alias that is no cycle has no E02116" $
        noDiagnostics "type T = List Nat\nf :: T\nf = [1]\n",
      testCase "root ADR 0627 I1, I2, I3: type C = C is one E02116 at C, C → C" $
        cycles "type C = C\n" @?= [("C", "C → C")],
      testCase "root ADR 0627 I1, I2, I3: two aliases of a cycle have one E02116 each" $
        cycles "type A = List B\ntype B = List A\n" @?= [("A", "A → B → A"), ("B", "B → A → B")],
      testCase "root ADR 0627 I1, I2, I3: three aliases of a cycle have one E02116 each" $
        cycles "type A = List B\ntype B = (C, Nat)\ntype C = A\n" @?= [("A", "A → B → C → A"), ("B", "B → C → A → B"), ("C", "C → A → B → C")],
      testCase "root ADR 0627 I1, I2: an alias that names a cycle but is not in it has no E02116" $
        cycles "type A = List B\ntype B = List A\ntype D = List A\n" @?= [("A", "A → B → A"), ("B", "B → A → B")],
      testCase "root ADR 0627 I1, I2: an alias with a parameter, type F a = F a, has one E02116" $
        cycles "type F a = F a\n" @?= [("F", "F → F")],
      testCase "root ADR 0627 I1, I2: the reference in the type of a keyword argument counts" $
        cycles "type K = (n :: K = 1) -> Nat\n" @?= [("K", "K → K")],
      testCase "root ADR 0627 I1, I4: a recursion through a data type is no cycle" $
        noDiagnostics "type E = List W\ndata W = W E\nf :: E\nf = [W []]\n",
      testCase "root ADR 0627 I2, I6: an alias of a cycle does not match its expansion: E02101 at ok" $ do
        let src = "type A = List B\ntype B = List A\npub ok :: A\nok = [[]]\n"
        cycles src @?= [("A", "A → B → A"), ("B", "B → A → B")]
        [d | d <- diags src, diagCode d == DiagnosticCode "E02101"] `startsAt` [offsetOf "[[]]" src],
      testCase "root ADR 0627 I2, I6: a use of an alias of a cycle is E02101 at [[1]]" $ do
        let src = "type A = List B\ntype B = List A\npub cyc :: A -> Nat\ncyc x = 1\npub useCyc :: Nat\nuseCyc = cyc [[1]]\n"
        cycles src @?= [("A", "A → B → A"), ("B", "B → A → B")]
        [d | d <- diags src, diagCode d == DiagnosticCode "E02101"] `startsAt` [offsetOf "[[1]]" src],
      testCase "root ADR 0627 I6: an alias of a cycle matches itself alone" $ do
        let src = "type A = List B\ntype B = List A\nsame :: A -> A\nsame x = x\nother :: A -> B\nother x = x\n"
        sort (codes src) @?= ["E02101", "E02116", "E02116"],
      testCase "root ADR 0627 I3, I7: the shortest path, the earlier reference first" $
        cycles "type A = (B, C)\ntype B = D\ntype D = B\ntype C = A\n" @?= [("A", "A → C → A"), ("B", "B → D → B"), ("D", "D → B → D"), ("C", "C → A → C")],
      testCase "root ADR 0627 I7: of two shortest paths, the one of the reference written first" $
        cycles "type A = (C, B)\ntype B = A\ntype C = A\n" @?= [("A", "A → C → A"), ("B", "B → A → B"), ("C", "C → A → C")],
      testCase "root ADR 0627 I1: type G = G written twice is E02104 alone" $
        codes "type G = G\ntype G = G\n" @?= ["E02104"],
      testCase "root ADR 0627 I1: a qualified name is no reference" $
        assertBool "no E02116" (notElem "E02116" (codes "type Q = M.Q\n")),
      testCase "root ADR 0627 I2: E02116 is at the declaration of the alias" $ do
        let src = "f :: Nat\nf = 1\ntype A = List B\ntype B = List A\n"
        [d | d <- diags src, diagCode d == DiagnosticCode "E02116"] `startsAt` [offsetOf "type A" src, offsetOf "type B" src],
      testCase "root ADR 0627 I5: no E02101 of the table says 循環" $
        forM_ tableInputs $ \src ->
          assertBool (T.unpack src) (not (any (T.isInfixOf "循環" . diagMessage) [d | d <- diags src, diagCode d == DiagnosticCode "E02101"])),
      testProperty "root ADR 0627 I1, I2, I3, I7: the aliases of E02116 are those of a cycle, with the first shortest path" $ withTests 500 $ property $ do
        aliases <- forAll genAliases
        let src = render aliases
            graph = Map.fromList [(n, nub [r | Ref r <- refs, r `elem` map fst aliases]) | (n, refs) <- aliases]
            expected = [(n, T.intercalate " → " (firstShortest graph n)) | (n, _) <- aliases, n `Set.member` cyclicByReach graph]
        annotate (T.unpack src)
        cycles src === expected
        forM_ (map snd (cycles src)) $ \path -> do
          let names = T.splitOn " → " path
          Hedgehog.assert (take 1 names == take 1 (reverse names) && and [b `elem` fromMaybe [] (Map.lookup a graph) | (a, b) <- zip names (drop 1 names)])
    ]

diags :: Text -> [Diagnostic]
diags = fst . load

-- | The E02116 of a source: the name and the path of each, in the order of the diagnostics.
cycles :: Text -> [(Text, Text)]
cycles src = [parse (diagMessage d) | d <- diags src, diagCode d == DiagnosticCode "E02116"]
  where
    parse m =
      let (name, rest) = T.breakOn " が循環しています（" (fromMaybe m (T.stripPrefix "型の別名 " m))
       in (name, fromMaybe rest (T.stripSuffix "）" =<< T.stripPrefix " が循環しています（" rest))

startsAt :: [Diagnostic] -> [Int] -> Assertion
startsAt ds offsets = map (spanStart . diagSpan) ds @?= offsets

offsetOf :: Text -> Text -> Int
offsetOf needle src = T.length (fst (T.breakOn needle src))

tableInputs :: [Text]
tableInputs =
  [ "f :: Nat\nf = 1\n",
    "type T = List Nat\n",
    "type C = C\n",
    "type A = List B\ntype B = List A\n",
    "type A = List B\ntype B = (C, Nat)\ntype C = A\n",
    "type A = List B\ntype B = List A\ntype D = List A\n",
    "type F a = F a\n",
    "type E = List W\ndata W = W E\n",
    "type A = List B\ntype B = List A\npub ok :: A\nok = [[]]\n",
    "type A = List B\ntype B = List A\npub cyc :: A -> Nat\ncyc x = 1\npub useCyc :: Nat\nuseCyc = cyc [[1]]\n",
    "type A = (B, C)\ntype B = D\ntype D = B\ntype C = A\n",
    "type G = G\ntype G = G\n",
    "type Q = M.Q\n"
  ]

-- * The files of the property

data Target = Ref Text | ToData | ToNat
  deriving stock (Show)

genAliases :: Gen [(Text, [Target])]
genAliases = do
  n <- Gen.int (Range.linear 1 5)
  let names = take n ["A", "B", "C", "D", "E"]
  mapM (\name -> (name,) <$> Gen.list (Range.linear 1 3) (Gen.frequency [(4, Ref <$> Gen.element names), (1, pure ToData), (1, pure ToNat)])) names

render :: [(Text, [Target])] -> Text
render aliases = T.concat ["type " <> n <> " = " <> body ts <> "\n" | (n, ts) <- aliases] <> "data W = W Nat\n"
  where
    body [t] = "List " <> target t
    body ts = "(" <> T.intercalate ", " (map target ts) <> ")"
    target = \case
      Ref r -> r
      ToData -> "W"
      ToNat -> "Nat"

-- | The aliases that reach themselves by one reference or more.
cyclicByReach :: Map Text [Text] -> Set Text
cyclicByReach graph = Set.fromList [n | n <- Map.keys graph, n `Set.member` reach (next n) Set.empty]
  where
    next n = fromMaybe [] (Map.lookup n graph)
    reach [] seen = seen
    reach (x : xs) seen
      | x `Set.member` seen = reach xs seen
      | otherwise = reach (next x <> xs) (Set.insert x seen)

-- | Of every path back to the alias that passes no alias twice, the shortest, then the least by the order of the references.
firstShortest :: Map Text [Text] -> Text -> [Text]
firstShortest graph start = maybe [] snd (listToMaybe (sortOn fst [((length p, ranks p), p) | p <- paths [start]]))
  where
    next n = fromMaybe [] (Map.lookup n graph)
    paths p@(cur : _) = concat [if r == start then [reverse (r : p)] else if r `elem` p then [] else paths (r : p) | r <- next cur]
    paths [] = []
    ranks p = [length (takeWhile (/= b) (next a)) | (a, b) <- zip p (drop 1 p)]
