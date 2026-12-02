{- | The compositions of the units that did not change, reused between the
rounds of the fixpoint of page references (docs/adr ADR 0251): a unit that
refers to a page (I2) or that changed (I3) is composed again; the first
round composes every unit (I4); a round sees only the round before it (I5).
The product always reuses, so the counts are those of its layout, not a
ratio against one without the reuse (root ADR 0495): the fake fonts
measure each word once a composition, so a word is measured as many times
as it occurs, and once more for each round that composes its unit again.
I1, the PDF the same as without the reuse, is not compared directly; I2 to
I4 and the goldens of the fixtures laid out in several rounds hold it.
-}
module ReuseSpec (reuseTests) where

import Data.ByteString qualified as BS
import Data.IORef (IORef, atomicModifyIORef', modifyIORef', newIORef, readIORef)
import Data.Map.Strict qualified as Map
import Data.Text (Text)
import Data.Text qualified as T
import Golem.Driver
import Golem.Layout.Paginate (ColumnSetAt (..), PageOut, PageOutAt (..))
import Golem.LayoutSpec (pageGeometry)
import Golem.Project (Manifest (..), Project (..), ProjectFailure (..))
import Golem.Project.Files (diskFiles)
import Golem.Syntax
import Golem.Typeset (PdfInput (..), fixpointWith, layoutPdf)
import Support
import System.IO.Temp (withSystemTempDirectory)
import System.IO.Unsafe (unsafePerformIO)
import Test.Tasty
import Test.Tasty.HUnit

-- | The PDF input of a one-chapter project with the extra files, as the driver passes it, and its page geometry.
withInput :: BS.ByteString -> Text -> [(FilePath, BS.ByteString)] -> (PdfInput -> IO a) -> IO a
withInput style source files k = withSystemTempDirectory "golem-reuse" $ \tmp -> do
  writeProject tmp miniManifest style source files
  ev <- evaluateProject Dev tmp
  case ev of
    Left f -> assertFailure (show (pfDiagnostics f))
    Right e -> case evBook e of
      _ | errs@(_ : _) <- filter isError (evDiagnostics e) -> assertFailure (show errs)
      Just book -> do
        let (vars, _) = runningVars e
        k (PdfInput (diskFiles tmp) (evProject e) (evStyle e) book False [] Map.empty Nothing (localStylesOf e) (chapterMasters (evProject e)) (evStyleFile e) vars (projectVarTexts (manifestVars (projectManifest (evProject e)))) (evStyleText e))
      Nothing -> assertFailure "no book"

{- | The fake fonts counting the texts they measure and shape, by text:
the words, the characters and the runs the composition asks for.
-}
measuringFonts :: IORef (Map.Map Text Int) -> LoadedFonts
measuringFonts ref =
  fakeFonts
    { lfAdvance = \s c -> counted ref (T.singleton c) (lfAdvance fakeFonts s c),
      lfWordAdvance = \s t -> counted ref t (lfWordAdvance fakeFonts s t),
      lfShape = \s t -> counted ref t (lfShape fakeFonts s t)
    }

{-# NOINLINE counted #-}
counted :: IORef (Map.Map Text Int) -> Text -> a -> a
counted ref t x = unsafePerformIO (atomicModifyIORef' ref (\m -> (Map.insertWith (+) t 1 m, ()))) `seq` x

-- | How many times the texts that hold a word were measured or shaped.
timesOf :: Map.Map Text Int -> Text -> Int
timesOf m w = sum [n | (t, n) <- Map.toList m, w `T.isInfixOf` t]

-- | The counts of the measuring and shaping of the layout of the product.
countsOf :: PdfInput -> IO (Map.Map Text Int)
countsOf inp = do
  ref <- newIORef Map.empty
  geom <- either (assertFailure . show) pure (pageGeometry (FileId 0) False (piStyle inp))
  r <- layoutPdf inp geom (measuringFonts ref)
  case r of
    Left ds -> assertFailure (show ds)
    Right pl -> length (gridPages pl) `seq` readIORef ref

-- | Pages with the labels given, page n holding the nth list.
pagesWith :: [[Text]] -> [PageOut]
pagesWith ls = [PageOut n 0 False [] [] l [] [] (ColumnSet 1 0 0 0) [] 10 [] [] [] | (n, l) <- zip [1 ..] ls]

-- | A figure wrapped at the end of the lines, 4zw wide, with the caption given.
wrappedCaption :: Text -> Text
wrappedCaption caption = "@figure images/tiny.jpg alt=\"t\" wrap=end width=4zw\n  " <> caption <> "\n\n"

-- | 100 paragraphs of the word zq, enough for several pages of horizontalStyle; the words of two letters are not hyphenated.
bodyParagraphs :: Text
bodyParagraphs = T.concat ["zq " <> T.pack (show n) <> "\n\n" | n <- [1 .. 100 :: Int]]

reuseTests :: [TestTree]
reuseTests =
  [ testCase "I2 I3 I4 root ADR 0495 I3: the second round composes only the index and the paragraph that refers to a page" $
      withInput horizontalStyle (bodyParagraphs <> "mk[index reading=いんでっくす: ix]\n\nrx [ref-page last]\n\n@label last\nlw\n\n@index\n") [] $ \inp -> do
        counts <- countsOf inp
        -- I4: the paragraphs of the body, and the ones of the index mark and of the label: composed in the first round only
        timesOf counts "zq" @?= 100
        timesOf counts "mk" @?= 1
        timesOf counts "lw" @?= 1
        -- I2: the paragraph of [ref-page], in the first round and again in the second
        timesOf counts "rx" @?= 2
        -- I3: the line of the index, whose page changed from the 1 of the first round, again in the second
        timesOf counts "ix" @?= 2,
    testCase "I3 root ADR 0495 I3: the paragraphs beside a wrapped figure that did not change are reused; beside one that refers to a page, composed again" $ do
      img <- tinyImage
      withInput horizontal24 (wrapped "end" "4zw" <> T.replicate 20 "bw " <> "\n\n" <> bodyParagraphs <> "@label last\nlast[index reading=a: ix]\n\n@index\n") img $ \inp -> do
        counts <- countsOf inp
        -- the 20 words bw, in the first round only; the line of the index in both
        timesOf counts "bw" @?= 20
        timesOf counts "ix" @?= 2
      withInput horizontal24 (wrapped "end" "4zw" <> T.replicate 20 "bw " <> "[ref-page last]\n\n" <> bodyParagraphs <> "@label last\nlast\n") img $ \inp -> do
        counts <- countsOf inp
        -- the 20 words bw, in both rounds
        timesOf counts "bw" @?= 40,
    testCase "I3 root ADR 0495 I3: the paragraphs beside a wrapped figure whose caption refers to a page are composed again, though they did not change" $ do
      img <- tinyImage
      withInput horizontal24 (wrappedCaption "see [ref-page last]" <> T.replicate 20 "bw " <> "\n\n" <> bodyParagraphs <> "@label last\nlast\n") img $ \inp -> do
        counts <- countsOf inp
        -- the figure is the unit that changes between the rounds; the 20 words bw beside it depend on it, in both rounds
        timesOf counts "bw" @?= 40,
    testCase "I4 root ADR 0495 I3: a book without references is laid out in one round, each paragraph composed once" $
      withInput horizontalStyle bodyParagraphs [] $ \inp -> do
        counts <- countsOf inp
        timesOf counts "zq" @?= 100,
    testCase "I5: each round is given the value of the round just before it (root ADR 0495 I3)" $ do
      seen <- newIORef []
      calls <- newIORef (0 :: Int)
      let flipping prev _ = do
            modifyIORef' seen (prev :)
            modifyIORef' calls (+ 1)
            n <- readIORef calls
            pure (Right (n, pagesWith (if odd n then [["a"], []] else [[], ["a"]])))
      _ <- fixpointWith Map.empty (const (mkSpan (FileId 0) 0 0)) (const "") (\_ _ -> Map.empty) (\_ _ -> Map.empty) flipping
      readIORef seen >>= (@?= [Nothing, Just 1, Just 2, Just 3, Just 4]) . reverse
  ]
