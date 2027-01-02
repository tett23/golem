-- | The places in the source of the characters of a line in arrays, against the table of each span.
module PlainRunSpec (plainRunTests, testFonts) where

import Data.ByteString qualified as BS
import Data.Char (isAsciiUpper)
import Data.Int (Int32)
import Data.Maybe (fromMaybe, isJust)
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Data.Vector.Unboxed qualified as U
import Data.Word (Word16)
import Golem.Font (ColourFormat (..), GlyphOutline (..), GlyphPaint (..))
import Golem.Layout.Look (plainLook)
import Golem.Length (Sp (..), zwToSp)
import Golem.Pdf (GlyphBuf (..), glyphText)
import Golem.Project.Style.Resolve (SizeSource (..))
import Golem.Syntax (FileId (..), SrcSpan (..), mkSpan)
import Golem.Syntax.Span (Segment (..), SegmentKind (..), SourceNode (..), tracedCharacters, verbatimOrigins, withOrigins)
import Golem.Typeset.Fonts (ColourFace (..), LoadedFonts (..), Shaped (..))
import Golem.Typeset.PlainRun
import Golem.Typeset.TextLayer (ClusterPart (..))
import Hedgehog
import Hedgehog.Gen qualified as Gen
import Hedgehog.Range qualified as Range
import Test.Tasty
import Test.Tasty.HUnit
import Test.Tasty.Hedgehog

bytes :: Text -> Int
bytes = BS.length . TE.encodeUtf8

-- | Half an em for each character, "fi" in one glyph, a face of capitals, and a face of colour glyphs for an emoji.
testFonts :: LoadedFonts
testFonts =
  LoadedFonts
    { lfAdvance = \_ _ -> 1 / 2,
      lfWordAdvance = \_ t -> fromIntegral (T.length t) / 2,
      lfPairKern = \_ _ _ -> 0,
      lfShape = const shaped,
      lfGlyphOutline = \_ _ -> OutlinePath [],
      lfColour = \face -> if face == 2 then Just (ColourFace 1000 (const (GlyphPaint ColrV1 [])) (const Nothing) (const (OutlinePath [])) (const 1)) else Nothing,
      lfUnicodeFont = Nothing,
      lfCode = \_ g -> g,
      lfEmbed = \_ _ _ -> pure (Left []),
      lfEmBoxCentral = const (38 / 100),
      lfCapHeight = const (7 / 10),
      lfFaceDigest = const "",
      lfFaceFile = const ("fonts/b.otf", "truetype"),
      lfInkBox = \_ _ -> Nothing,
      lfRoleFeatures = const [],
      lfPunctuationProportional = const False,
      lfHasFeature = \_ _ -> True,
      lfFontOf = const Nothing,
      lfGeneration = 0
    }
  where
    shaped t
      | t == "fi" = [glyph 0 300 t]
      | otherwise = [glyph (if c >= '\x1F300' then 2 else if isAsciiUpper c then 1 else 0) (fromEnum c `mod` 65536) (T.singleton c) | c <- T.unpack t]
    glyph face g t = Shaped face g (1 / 2) t False 0 (0, 0) ClusterWhole 1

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

-- | A box of a line: its size, whether it is of vertical text and turned, its scale over 1000, and its text.
data SomeBox = SomeBox Integer (Bool, Bool) Int Text
  deriving stock (Show)

genSomeBox :: Gen SomeBox
genSomeBox =
  SomeBox
    <$> Gen.element [655360, 327680]
    <*> Gen.element [(False, False), (True, False), (True, True)]
    <*> Gen.element [0, 0, -15]
    <*> Gen.text (Range.linear 1 4) (Gen.element ("aAあ" :: String))

-- | The font, the size and the scale of each run of a line.
runKeys :: PlainLine -> [(Int32, Int32, Int32)]
runKeys line = U.toList (U.zip3 (gbRunFont buf) (gbRunSize buf) (gbRunScale buf))
  where
    buf = pnBuf line

-- | Each glyph of a line with the font, the size and the scale of its run.
drawnGlyphs :: PlainLine -> [((Int32, Int32, Int32), (Word16, Word16, Int32, Int32), Text)]
drawnGlyphs line =
  [ (keys !! fromIntegral (gbRun buf U.! i), (gbGlyph buf U.! i, gbCode buf U.! i, gbX buf U.! i, gbY buf U.! i), glyphText buf i)
  | i <- [0 .. U.length (gbGlyph buf) - 1]
  ]
  where
    buf = pnBuf line
    keys = runKeys line

plainRunTests :: TestTree
plainRunTests =
  testGroup
    "Golem.Typeset.PlainRun"
    [ testProperty "root ADR 0865 I3, I4: every character of a line has the place its span gives it" $
        property $ do
          boxes <- forAll (Gen.list (Range.linear 0 8) genBox)
          places <- maybe failure pure (traverse (uncurry placesOf) boxes)
          let table = sourceTable (concat places)
              line = T.concat (map snd boxes)
              ends = scanl (+) 0 (map (bytes . T.singleton) (T.unpack line))
              found = [snd (placesFrom table 0 (fromIntegral a) (fromIntegral b)) | (a, b) <- zip ends (drop 1 ends)]
          found === map pure (concatMap (uncurry characters) boxes),
      testProperty "root ADR 0865 I3: a table that does not fit the text gives no places" $
        property $ do
          (sp, t) <- forAll genBox
          let cut = withOrigins [Segment OneToOneSegment (T.length t + 1) sp] sp
          placesOf cut t === Nothing,
      testProperty "root ADR 0865 I1: an amount in em is rounded as zwToSp rounds it" $
        property $ do
          size <- forAll (Gen.integral (Range.linearFrom 0 (-10000000) 10000000))
          em <- forAll (Gen.realFrac_ (Range.linearFrac (-3) 3) :: Gen Rational)
          half <- forAll (Gen.element [em, 1 / 2, 3 / 2, -(1 / 2)])
          Sp (emSp size half) === zwToSp (Sp size) half,
      testCase "root ADR 0865 I1, I2: an empty line has no row" $
        length (plainRows ([] :: [Either () ((), PlainBox)])) @?= 0,
      testCase "root ADR 0865 I1, I3: a line of one character is one glyph with its place" $ do
        line <- lineOf [("a", at 10 11)]
        glyphCount line @?= 1
        placeAt line 0 1 @?= [Just (mkSpan (FileId 0) 10 11)],
      testCase "root ADR 0865 I3: two characters in one ligature have a place each" $ do
        line <- lineOf [("fi", at 10 12)]
        glyphCount line @?= 1
        placeAt line 0 1 @?= [Just (mkSpan (FileId 0) 10 11)]
        placeAt line 1 2 @?= [Just (mkSpan (FileId 0) 11 12)],
      testCase "root ADR 0865 I3: boxes next to each other in the source are one row of the table, others are not" $ do
        near <- lineOf [("a", at 10 11), ("b", at 11 12)]
        U.length (stByte (pnPlaces near)) @?= 1
        apart <- lineOf [("a", at 10 11), ("b", at 20 21)]
        U.length (stByte (pnPlaces apart)) @?= 2
        placeAt apart 0 1 @?= [Just (mkSpan (FileId 0) 10 11)]
        placeAt apart 1 2 @?= [Just (mkSpan (FileId 0) 20 21)],
      testCase "root ADR 0865 I4: a generated number beside the text has no place" $ do
        line <- lineOf [("1", mkSpan (FileId 0) 10 30), ("a", at 10 11)]
        placeAt line 0 1 @?= [Nothing]
        placeAt line 1 2 @?= [Just (mkSpan (FileId 0) 10 11)],
      testCase "root ADR 0865 I1, I2: an emoji between plain boxes is drawn by the general path, between two rows" $ do
        let sides = [maybe (Left t) (Right . (t,)) (boxAt (0, 0) t (at 0 (bytes t))) | t <- ["a", "b", "\x1F600", "c"]]
        [either (const Nothing) (\(boxes, line) -> Just (boxes, glyphCount line)) row | row <- plainRows sides]
          @?= [Just (["a", "b"], 2), Nothing, Just (["c"], 1)],
      testCase "root ADR 0865 I5: a box at the last place of 32 bits is plain, one past it is not" $
        [isJust (boxAt p "a" (at 0 1)) | p <- [(2147483647, 0), (2147483648, 0), (0, 2147483647), (0, 2147483648)]]
          @?= [True, False, True, False],
      testProperty "root ADR 0868 I2, I3: the runs of a line go over its boxes, with the glyphs of the boxes in order" $
        property $ do
          boxes <- forAll (Gen.list (Range.linear 0 8) genSomeBox) >>= maybe failure pure . traverse someBox
          let line = plainLine boxes
              keys = runKeys line
          zipWith (/=) keys (drop 1 keys) === map (const True) (drop 1 keys)
          drawnGlyphs line === concatMap (drawnGlyphs . plainLine . pure) boxes,
      testGroup
        "root ADR 0868 I2: the runs of a line"
        [ testCase name $ do
            line <- maybe (assertFailure "a box is not plain") (pure . plainLine) (traverse someBox boxes)
            length (runKeys line) @?= runs
        | (name, boxes, runs) <-
            [ ("of no box are none", [], 0),
              ("of one box are one", [upright "あ"], 1),
              ("of two boxes of one font are one", [upright "あ", upright "い"], 1),
              ("of two boxes of two sizes are two", [upright "あ", SomeBox 327680 (True, False) 0 "い"], 2),
              ("of three boxes of two fonts in turn are three", [upright "あ", upright "A", upright "い"], 3),
              ("of an upright box and a turned one are two", [upright "あ", SomeBox 655360 (True, True) 0 "a"], 2),
              ("of two boxes of two scales are two", [SomeBox 655360 (False, False) 0 "あ", SomeBox 655360 (False, False) (-15) "い"], 2)
            ]
        ]
    ]
  where
    upright = SomeBox 655360 (True, False) 0
    someBox (SomeBox size (vertical, turned) scale t) = plainBox testFonts (SourceGrid, at 0 (bytes t), Nothing) (plainLook "body" (Sp size)) vertical turned scale (0, 0) t
    glyphCount = U.length . gbGlyph . pnBuf
    boxAt p t sp = plainBox testFonts (SourceGrid, sp, Nothing) (plainLook "body" (Sp 655360)) False False 0 p t
    lineOf boxes = maybe (assertFailure "a box is not plain") (pure . plainLine) (traverse (uncurry (boxAt (0, 0))) boxes)
    placeAt line a b = snd (placesFrom (pnPlaces line) 0 a b)
    at from to = (mkSpan (FileId 0) from to) {spanSourceNode = Just (SourceNode [] (mkSpan (FileId 0) 0 1))}
    -- a span without a table whose range is not the text is of characters the source does not have
    characters sp t = fromMaybe (Nothing <$ T.unpack t) (tracedCharacters (verbatimOrigins sp t) t)
