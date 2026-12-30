-- | The places in the source of the characters of a line in arrays, against the table of each span.
module PlainRunSpec (plainRunTests) where

import Data.ByteString qualified as BS
import Data.Maybe (fromMaybe)
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Golem.Length (Sp (..), zwToSp)
import Golem.Syntax (FileId (..), SrcSpan (..), mkSpan)
import Golem.Syntax.Span (Segment (..), SegmentKind (..), SourceNode (..), tracedCharacters, verbatimOrigins, withOrigins)
import Golem.Typeset.PlainRun
import Hedgehog
import Hedgehog.Gen qualified as Gen
import Hedgehog.Range qualified as Range
import Test.Tasty
import Test.Tasty.Hedgehog

bytes :: Text -> Int
bytes = BS.length . TE.encodeUtf8

-- | A span with a text: written as it is, with a table that fits, or with none and another length.
genBox :: Gen (SrcSpan, Text)
genBox = Gen.choice [written, tabled, generated]
  where
    text = Gen.text (Range.linear 1 4) (Gen.element ("aあ𠮟é" :: String))
    node sp = sp {spanSourceNode = Just (SourceNode [] (mkSpan (FileId 0) 0 1))}
    file = FileId <$> Gen.int (Range.linear 0 1)
    written = do
      t <- text
      f <- file
      s <- Gen.int (Range.linear 0 20)
      pure (node (mkSpan f s (s + bytes t)), t)
    generated = (,) <$> ((\f s -> mkSpan f s (s + 100)) <$> file <*> Gen.int (Range.linear 0 20)) <*> text
    tabled = do
      f <- file
      pieces <- Gen.list (Range.linear 1 4) $ do
        kind <- Gen.enumBounded
        t <- if kind == TokenSegment then T.take 1 <$> text else text
        s <- Gen.int (Range.linear 0 20)
        traced <- Gen.bool
        let place = mkSpan f s (if kind == OneToOneSegment then s + bytes t else s + 3)
        pure (Segment kind (T.length t) (if traced then node place else place), t)
      pure (withOrigins (map fst pieces) (mkSpan f 0 50), T.concat (map snd pieces))

plainRunTests :: TestTree
plainRunTests =
  testGroup
    "Golem.Typeset.PlainRun"
    [ testProperty "every character of a line has the place its span gives it" $
        property $ do
          boxes <- forAll (Gen.list (Range.linear 0 8) genBox)
          places <- maybe failure pure (traverse (uncurry placesOf) boxes)
          let table = sourceTable (concat places)
              line = T.concat (map snd boxes)
              ends = scanl (+) 0 (map (bytes . T.singleton) (T.unpack line))
              found = [snd (placesFrom table 0 (fromIntegral a) (fromIntegral b)) | (a, b) <- zip ends (drop 1 ends)]
          found === map pure (concatMap (uncurry characters) boxes),
      testProperty "a table that does not fit the text gives no places" $
        property $ do
          (sp, t) <- forAll genBox
          let cut = withOrigins [Segment OneToOneSegment (T.length t + 1) sp] sp
          placesOf cut t === Nothing,
      testProperty "an amount in em is rounded as zwToSp rounds it" $
        property $ do
          size <- forAll (Gen.integral (Range.linearFrom 0 (-10000000) 10000000))
          em <- forAll (Gen.realFrac_ (Range.linearFrac (-3) 3) :: Gen Rational)
          half <- forAll (Gen.element [em, 1 / 2, 3 / 2, -1 / 2])
          Sp (emSp size half) === zwToSp (Sp size) half
    ]
  where
    -- a span without a table whose range is not the text is of characters the source does not have
    characters sp t = fromMaybe (Nothing <$ T.unpack t) (tracedCharacters (verbatimOrigins sp t) t)
