-- | The conflicts Git leaves in a file (root ADR 0853).
module ConflictSpec (tests) where

import Control.Monad (forM_, replicateM)
import Data.ByteString qualified as BS
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Golem.Syntax.Conflict
import Hedgehog
import Hedgehog.Gen qualified as Gen
import Hedgehog.Range qualified as Range
import Test.Tasty
import Test.Tasty.HUnit
import Test.Tasty.Hedgehog

data Kind = Opens | Base | Separates | Closes | Other
  deriving stock (Eq, Show)

-- | The lines of the exhaustive test, one of a kind but for the others.
few :: [(Kind, Text)]
few =
  [ (Opens, "<<<<<<< HEAD"),
    (Base, "|||||||"),
    (Separates, "======="),
    (Closes, ">>>>>>> feature"),
    (Other, "<<<<<<<<"),
    (Other, " ======="),
    (Other, "本文")
  ]

-- | More lines that are a mark, and lines that nearly are one.
many :: [(Kind, Text)]
many =
  few
    <> [ (Opens, "<<<<<<<"),
         (Opens, "<<<<<<< "),
         (Opens, "<<<<<<<  二つの 空白"),
         (Base, "||||||| 1a2b3c"),
         (Closes, ">>>>>>>"),
         (Other, ""),
         (Other, "<<<<<<"),
         (Other, "<<<<<<<HEAD"),
         (Other, "<<<<<<<\tHEAD"),
         (Other, "<<<<<<<\x3000HEAD"),
         (Other, "||||||"),
         (Other, "======"),
         (Other, "========"),
         (Other, "======= x"),
         (Other, "======= "),
         (Other, ">>>>>>"),
         (Other, ">>>>>>>>"),
         (Other, ">>>>>>>x"),
         (Other, "文 <<<<<<< HEAD")
       ]

{- | The definition of the ADR, over every pair of lines: a line that opens
and a line that closes, with no other of the two between them and at least
one line that separates.
-}
expected :: [Kind] -> [(Int, Int)]
expected ks =
  [ (i, j)
  | (i, Opens) <- numbered,
    (j, Closes) <- numbered,
    i < j,
    let between = take (j - i - 1) (drop (i + 1) ks),
    all (`notElem` [Opens, Closes]) between,
    Separates `elem` between
  ]
  where
    numbered = zip [0 ..] ks

linesOf :: Text -> [(Int, Int)]
linesOf t = [(crOpenLine r, crCloseLine r) | r <- conflictRegions t]

slice :: Text -> (Int, Int) -> Text
slice t (from, to) = TE.decodeUtf8 (BS.take (to - from) (BS.drop from (TE.encodeUtf8 t)))

-- | The texts of a list of lines: with LF, with CRLF, and without the last newline.
texts :: [Text] -> [Text]
texts ls = [T.concat (map (<> "\n") ls), T.concat (map (<> "\r\n") ls), T.intercalate "\n" ls]

tests :: TestTree
tests =
  testGroup
    "conflicts of Git (root ADR 0853)"
    [ testCase "I1 I2 I3: every list of up to 6 lines, with LF and CRLF" $
        forM_ [0 .. 6] $ \n ->
          forM_ (replicateM n few) $ \ls ->
            forM_ (texts (map snd ls)) $ \t ->
              if linesOf t == expected (map fst ls) then pure () else assertFailure (show (t, linesOf t)),
      testProperty "I1 I2 I3: lists of all the lines, and the bytes of the two lines" $ property $ do
        ls <- forAll (Gen.list (Range.linear 0 24) (Gen.element many))
        forM_ (texts (map snd ls)) $ \t -> do
          linesOf t === expected (map fst ls)
          forM_ (conflictRegions t) $ \r -> do
            Just (slice t (crOpen r)) === lookup (crOpenLine r) (zip [0 ..] (map snd ls))
            Just (slice t (crClose r)) === lookup (crCloseLine r) (zip [0 ..] (map snd ls)),
      testProperty "I4: none in a text whose every line is indented" $ property $ do
        ls <- forAll (Gen.list (Range.linear 0 24) (Gen.element many))
        forM_ (texts (map ((" " <>) . snd) ls)) $ \t -> linesOf t === [],
      testCase "I1: a CR that no LF follows is a character of its line" $
        linesOf "<<<<<<<\n=======\n>>>>>>>\r" @?= [],
      testGroup
        "I2: the files git merge-file writes"
        [ testCase style $ do
            t <- TE.decodeUtf8 <$> BS.readFile ("test/fixtures/conflict/" <> style <> ".txt")
            [(slice t (crOpen r), slice t (crClose r)) | r <- conflictRegions t] @?= [("<<<<<<< HEAD", ">>>>>>> feature")]
        | style <- ["merge", "diff3", "zdiff3"]
        ]
    ]
