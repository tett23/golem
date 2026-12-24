-- | The paragraph style controls of the PDF (docs/adr/0374, root ADR 0788): opening-indent.
module ParagraphStyleControlsSpec (paragraphStyleControlsTests) where

import Control.Monad (forM_)
import Data.ByteString qualified as BS
import Data.List (find)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Golem.Length (Sp (..))
import Support
import Test.Tasty
import Test.Tasty.HUnit

-- | The size of the type of 'horizontal30', 10pt.
fs :: Sp
fs = 655360

-- | Half of 'fs'.
hf :: Sp
hf = 327680

-- | A quarter of 'fs'.
qf :: Sp
qf = 163840

-- | The keys of body after those of 'horizontal30'.
bodyKeys :: T.Text -> BS.ByteString
bodyKeys keys = horizontal30 (TE.encodeUtf8 ("\n[paragraph-styles.body]\n" <> keys))

-- | The first line of a source: its length and its indent.
firstLine :: T.Text -> T.Text -> IO (Sp, Sp)
firstLine keys src = do
  (_, ls) <- verseLines (bodyKeys keys) src
  case ls of
    l : _ -> pure l
    [] -> assertFailure "no line"

{- | 'horizontalStyle' of 32 characters a line, in a writing mode, with the
keys of body.
-}
styleOf32 :: Bool -> T.Text -> BS.ByteString
styleOf32 vertical keys = direction (replaceIn "characters = 12" "characters = 32" horizontalStyle) <> TE.encodeUtf8 ("\n[paragraph-styles.body]\n" <> keys)
  where
    direction
      | vertical = replaceIn "binding = \"left\"" "binding = \"right\"" . replaceIn "\"horizontal\"" "\"vertical\"" . replaceIn "lines = 30" "lines = 20"
      | otherwise = id

-- | The body with a first-line indent of f characters and an opening-indent.
bodyWith :: T.Text -> T.Text -> T.Text
bodyWith f opening = "first-line-indent = \"" <> f <> "zw\"\nopening-indent = \"" <> opening <> "\"\n"

-- | An aki set of body without the space between the start of a paragraph and an opening bracket.
flushOpening :: T.Text
flushOpening = "aki-set = \"flush\"\n\n[aki-sets.flush]\nrules = [{ before = \"paragraph-start\", after = \"opening\", optimum = \"0zw\" }]\n"

-- | The glyphs of the PDF of a source: the character, how far down its line it is and across which line, in characters.
placedGlyphs :: Bool -> BS.ByteString -> T.Text -> IO [(Char, Rational, Rational)]
placedGlyphs vertical style src = do
  pdf <- miniPdf fakeProvider False style src []
  pages <- pageContents pdf
  let along d = if vertical then negate (ptToRational (dY d)) else ptToRational (dX d)
      across d = if vertical then dX d else dY d
  pure [(toEnum (dGlyph d), along d / 10, ptToRational (across d) / 10) | page <- pages, d <- drawnGlyphs page]

{- | The space before the opening bracket that starts a paragraph and the
position of the first character of its second line, from the indent, in
characters: the indent is f before the paragraph of one 国 after it. The
blank half of the glyph of the bracket is outside its box.
-}
openingPlaces :: Bool -> Rational -> T.Text -> T.Text -> IO (Rational, Maybe Rational)
openingPlaces vertical f keys src = do
  glyphs <- placedGlyphs vertical (styleOf32 vertical keys) (src <> "\n\n国\n")
  case (glyphs, reverse glyphs) of
    ((_, at, line) : rest, (_, plain, lastLine) : _) ->
      let start = plain - f
          second = find (\(_, _, l) -> l /= line && l /= lastLine) rest
       in pure (hundredths (at - start + 1 / 2), (\(_, x, _) -> hundredths (x - start)) <$> second)
    _ -> assertFailure "no glyph"
  where
    hundredths x = fromInteger (round (x * 100)) / 100

-- | The three paragraphs of the measurements of root ADR 0788: a short one, one of two lines, and one whose first line is pulled in.
measured :: [T.Text]
measured = ["「" <> kuni 3, "「" <> kuni 40, "「" <> kuni 30 <> "。" <> kuni 8]

kuni :: Int -> T.Text
kuni n = T.replicate n "国"

paragraphStyleControlsTests :: [TestTree]
paragraphStyleControlsTests =
  [ testCase "ADR 0374: opening-indent = \"half\" takes half a character from the indent of a paragraph that starts with an opening bracket" $ do
      firstLine "first-line-indent = \"1zw\"\nopening-indent = \"half\"\n" ("「" <> T.replicate 40 "あ" <> "」\n") >>= (@?= (30 * fs - hf, hf))
      firstLine "first-line-indent = \"2zw\"\nopening-indent = \"half\"\n" ("（" <> T.replicate 40 "あ" <> "）\n") >>= (@?= (30 * fs - 3 * hf, 3 * hf)),
    testCase "ADR 0374: opening-indent = \"normal\" and a paragraph without an opening bracket keep the indent" $ do
      firstLine "first-line-indent = \"1zw\"\nopening-indent = \"normal\"\n" ("「" <> T.replicate 40 "あ" <> "」\n") >>= (@?= (29 * fs, fs))
      firstLine "first-line-indent = \"1zw\"\nopening-indent = \"half\"\n" (T.replicate 40 "あ" <> "\n") >>= (@?= (29 * fs, fs)),
    testCase "ADR 0374: the indent of opening-indent = \"half\" is 0 at the least" $ do
      firstLine "opening-indent = \"half\"\n" ("「" <> T.replicate 40 "あ" <> "」\n") >>= (@?= (30 * fs, 0))
      firstLine "indent = \"2zw\"\nfirst-line-indent = \"-2zw\"\nopening-indent = \"half\"\n" ("「" <> T.replicate 40 "あ" <> "」\n") >>= (@?= (30 * fs, 0))
      -- the indent of the lines after the first is left as it is
      (_, ls) <- verseLines (bodyKeys "indent = \"2zw\"\nfirst-line-indent = \"-1zw\"\nopening-indent = \"half\"\n") ("「" <> T.replicate 40 "あ" <> "」\n")
      map snd ls @?= [fs, 2 * fs],
    testCase "root ADR 0374 opening-indent lower bound: a first-line indent of 1em becomes 0.5em" $
      firstLine "indent = \"2zw\"\nfirst-line-indent = \"1zw\"\nopening-indent = \"half\"\n" ("「" <> T.replicate 40 "あ" <> "」\n") >>= (@?= (28 * fs - hf, 2 * fs + hf)),
    testCase "root ADR 0374 opening-indent lower bound: a first-line indent of 0.25em becomes 0, not below" $
      firstLine "indent = \"2zw\"\nfirst-line-indent = \"0.25zw\"\nopening-indent = \"half\"\n" ("「" <> T.replicate 40 "あ" <> "」\n") >>= (@?= (28 * fs, 2 * fs)),
    testCase "root ADR 0374 opening-indent lower bound: a first-line indent of -1em stays -1em" $
      firstLine "indent = \"2zw\"\nfirst-line-indent = \"-1zw\"\nopening-indent = \"half\"\n" ("「" <> T.replicate 40 "あ" <> "」\n") >>= (@?= (29 * fs, fs)),
    testCase "root ADR 0374 opening-indent lower bound: a paragraph whose first character is not an opening bracket keeps its indent" $ do
      firstLine "indent = \"2zw\"\nfirst-line-indent = \"0.25zw\"\nopening-indent = \"half\"\n" (T.replicate 40 "あ" <> "\n") >>= (@?= (28 * fs - qf, 2 * fs + qf))
      firstLine "indent = \"2zw\"\nfirst-line-indent = \"-1zw\"\nopening-indent = \"half\"\n" (T.replicate 40 "あ" <> "\n") >>= (@?= (29 * fs, fs)),
    testCase "ADR 0374: each line of a paragraph that keeps its lines starts as a paragraph, with opening-indent" $ do
      (_, ls) <- verseLines (horizontal30 "\n[paragraph-styles.verse]\nindent = \"0zw\"\nfirst-line-indent = \"1zw\"\nopening-indent = \"half\"\nspace-before = 0\nspace-after = 0\n") "@style verse\n  「一行」\n  二行\n"
      map snd ls @?= [hf, fs],
    testCase "root ADR 0788 I1, I5: the space before the opening bracket of a tight paragraph is half a character whatever the line, in both writing modes" $
      forM_ [False, True] $ \vertical -> do
        let places keys = mapM (fmap fst . openingPlaces vertical 1 keys)
        places (bodyWith "1" "tight") (measured <> ["「", "「" <> kuni 31, "「" <> kuni 31 <> "。"]) >>= (@?= replicate 6 (1 / 2))
        -- a set without the space at the start of a paragraph
        places (bodyWith "1" "tight" <> flushOpening) measured >>= (@?= replicate 3 (1 / 2)),
    testCase "root ADR 0788 I1: the space is that of the first-line indent less half a character, and that of the aki set at the least" $
      forM_ [False, True] $ \vertical ->
        forM_ [("0.25", 1 / 4, 1 / 2), ("2", 2, 3 / 2)] $ \(key, f, space) ->
          mapM (fmap fst . openingPlaces vertical f (bodyWith key "tight")) measured >>= (@?= replicate 3 space),
    testCase "root ADR 0788 I3: the lines after the first of a tight paragraph start at the indent, an opening bracket at its edge" $
      forM_ [False, True] $ \vertical -> do
        let second src = snd <$> openingPlaces vertical 1 (bodyWith "1" "tight") src
        second ("「" <> kuni 40) >>= (@?= Just 0)
        -- the blank half of the glyph is before the line
        second ("「" <> kuni 31 <> "「" <> kuni 3) >>= (@?= Just (-(1 / 2))),
    testCase "root ADR 0788 I2: a paragraph out of the reach of tight is set as with normal" $
      forM_ [False, True] $ \vertical -> do
        let same keys src = do
              let glyphs opening = placedGlyphs vertical (styleOf32 vertical (keys opening)) src
              normal <- glyphs "normal"
              tight <- glyphs "tight"
              tight @?= normal
              assertBool "glyphs" (not (null normal))
        forM_ [kuni 40, "・" <> kuni 40, "\x3000「" <> kuni 40, "[aki 全角]「" <> kuni 40, "# 「" <> kuni 3 <> "\n\n- 「" <> kuni 40] $ \src -> same (bodyWith "1") (src <> "\n")
        forM_ ["0", "-1"] $ \f -> same (\opening -> "indent = \"1zw\"\n" <> bodyWith f opening) ("「" <> kuni 40 <> "\n")
        same (\opening -> bodyWith "1" opening <> "drop-lines = 2\n") ("「" <> kuni 80 <> "\n"),
    testCase "root ADR 0788 I4: the space before the opening bracket of normal and half is as before" $
      forM_ [False, True] $ \vertical -> do
        let places keys = mapM (fmap fst . openingPlaces vertical 1 keys) measured
        places (bodyWith "1" "normal") >>= (@?= [3 / 2, 3 / 2, 1])
        places (bodyWith "1" "half") >>= (@?= [1, 1 / 2, 1])
        places (bodyWith "1" "half" <> flushOpening) >>= (@?= [1 / 2, 1 / 2, 1 / 2]),
    testCase "root ADR 0788 I8: a body without opening-indent is tight" $
      firstLine "first-line-indent = \"1zw\"\n" ("「" <> T.replicate 40 "あ" <> "」\n") >>= (@?= (30 * fs - hf, hf)),
    testCase "root ADR 0788 I1: each line of a tight paragraph that keeps its lines is judged by its own first character" $ do
      (_, ls) <- verseLines (horizontal30 "\n[paragraph-styles.verse]\nindent = \"0zw\"\nfirst-line-indent = \"1zw\"\nspace-before = 0\nspace-after = 0\n") "@style verse\n  「一行」\n  二行\n"
      map snd ls @?= [hf, fs]
  ]
