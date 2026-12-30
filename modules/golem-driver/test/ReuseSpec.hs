{- | The compositions of the units that did not change, reused between the
rounds of the fixpoint of page references (docs/adr ADR 0251): a unit that
refers to a page (I2) or that changed (I3) is composed again; the first
round composes every unit (I4); a round sees only the round before it (I5).
The product always reuses, so the counts are those of its layout, not a
ratio against one without the reuse (root ADR 0495). They are not absolute
either, so they do not depend on how often the fonts are asked for a word
in one composition: each is compared with the count of the same text in a
book without references to pages, where every unit is composed once. A
unit composed in the first round only has the count of that book; one
composed again in the second round, twice it.
I1, the PDF the same as without the reuse, is not compared directly; I2 to
I4 and the goldens of the fixtures laid out in several rounds hold it.
-}
module ReuseSpec (reuseTests, pagesWith, withInput) where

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
import Golem.Typeset (PdfInput (..), PdfLayout (..), SetLine (..), fixpointWith, layoutPdf)
import Golem.Typeset.Flow.Build (layoutPdfCached)
import Golem.Typeset.Flow.Types (emptyAssumed)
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
        k (PdfInput (diskFiles tmp) (evProject e) (evStyle e) book False [] Map.empty Nothing (localStylesOf e) (chapterMasters (evProject e)) (evStyleFile e) vars (projectVarTexts (manifestVars (projectManifest (evProject e)))) (evStyleText e) (manuscriptPaths e) Nothing)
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

-- | The counts of the layout of a one-chapter project with the extra files ('countsOf').
countsFor :: BS.ByteString -> Text -> [(FilePath, BS.ByteString)] -> IO (Map.Map Text Int)
countsFor style source files = withInput style source files countsOf

{- | Checks the count of a word against the count of a book without
references, composed once there: the same count when the unit is composed
in one round (n = 1), twice it when it is composed again in the second
(n = 2). The count of the book without references is not 0, so that the
comparison holds something.
-}
composedTimes :: Int -> Map.Map Text Int -> Map.Map Text Int -> Text -> Assertion
composedTimes n counts once w = do
  assertBool (T.unpack w <> " is measured in the book without references") (timesOf once w > 0)
  assertEqual (T.unpack w <> " composed " <> show n <> " times") (n * timesOf once w) (timesOf counts w)

{- | The book of a paragraph of the word ix, without references: the count
of one composition of a line of the index of the term ix.
-}
indexTermOnce :: Text
indexTermOnce = "ix\n"

reuseTests :: [TestTree]
reuseTests =
  [ testCase "root ADR 0822 I4 I5: late references and index agree with disk-cached pagination" $
      let source = bodyParagraphs <> "@page-break\n\nrx [ref-page last]\n\n@label last\nmk[index reading=いんでっくす: ix]\n\n@index\n"
       in withInput horizontalStyle source [] $ \inp -> do
            geom <- either (assertFailure . show) pure (pageGeometry (FileId 0) False (piStyle inp))
            layout <- layoutPdf inp geom fakeFonts >>= either (assertFailure . show) pure
            withSystemTempDirectory "golem-pagination-cache" $ \cache -> do
              original <- layoutPdfCached (stagesFor Nothing []) (Just cache) inp geom fakeFonts >>= either (assertFailure . show) pure
              plPages layout @?= plPages original
              fmap slLine (plLines layout) @?= fmap slLine (plLines original)
              plNotices layout @?= plNotices original,
    testCase "I2 I3 I4 root ADR 0495 I3: the second round composes only the index and the paragraph that refers to a page" $ do
      counts <- countsFor horizontalStyle (bodyParagraphs <> "mk[index reading=いんでっくす: ix]\n\nrx [ref-page last]\n\n@label last\nlw\n\n@index\n") []
      once <- countsFor horizontalStyle (bodyParagraphs <> "mk\n\nrx\n\nlw\n") []
      indexed <- countsFor horizontalStyle indexTermOnce []
      -- I4: the paragraphs of the body, and the ones of the index mark and of the label: composed in the first round only
      mapM_ (composedTimes 1 counts once) ["zq", "mk", "lw"]
      -- I2: the paragraph of [ref-page], in the first round and again in the second
      composedTimes 2 counts once "rx"
      -- I3: the line of the index, whose page changed from the 1 of the first round, again in the second
      composedTimes 2 counts indexed "ix",
    testCase "I3 root ADR 0251 I3: an index line whose mark is on page 1 is typeset once" $ do
      -- the first round lays the mark out on page 1, as it is: the line of the index does not change and is reused in the second
      counts <- countsFor horizontalStyle "mk[index reading=いんでっくす: ix]\n\n@index\n" []
      indexed <- countsFor horizontalStyle indexTermOnce []
      composedTimes 1 counts indexed "ix",
    testCase "I3 root ADR 0495 I3: the paragraphs beside a wrapped figure that did not change are reused; beside one that refers to a page, composed again" $ do
      img <- tinyImage
      once <- countsFor horizontal24 (wrapped "end" "4zw" <> T.replicate 20 "bw " <> "\n\n" <> bodyParagraphs <> "last\n") img
      indexed <- countsFor horizontal24 indexTermOnce []
      counts <- countsFor horizontal24 (wrapped "end" "4zw" <> T.replicate 20 "bw " <> "\n\n" <> bodyParagraphs <> "@label last\nlast[index reading=a: ix]\n\n@index\n") img
      -- the 20 words bw, in the first round only; the line of the index in both
      composedTimes 1 counts once "bw"
      composedTimes 2 counts indexed "ix"
      counts' <- countsFor horizontal24 (wrapped "end" "4zw" <> T.replicate 20 "bw " <> "[ref-page last]\n\n" <> bodyParagraphs <> "@label last\nlast\n") img
      -- the 20 words bw, in both rounds
      composedTimes 2 counts' once "bw",
    testCase "I3 root ADR 0495 I3: the paragraphs beside a wrapped figure whose caption refers to a page are composed again, though they did not change" $ do
      img <- tinyImage
      once <- countsFor horizontal24 (wrappedCaption "see" <> T.replicate 20 "bw " <> "\n\n" <> bodyParagraphs <> "last\n") img
      counts <- countsFor horizontal24 (wrappedCaption "see [ref-page last]" <> T.replicate 20 "bw " <> "\n\n" <> bodyParagraphs <> "@label last\nlast\n") img
      -- the figure is the unit that changes between the rounds; the 20 words bw beside it depend on it, in both rounds
      composedTimes 2 counts once "bw",
    testCase "I4 root ADR 0495 I3: a book without references is laid out in one round, each paragraph composed once" $ do
      -- the paragraph rx of a book without references has half the count of the same paragraph composed in two rounds (I2),
      -- and the body has the count of the body of that book, whose paragraphs are composed in the first round only
      once <- countsFor horizontalStyle (bodyParagraphs <> "rx\n") []
      counts <- countsFor horizontalStyle (bodyParagraphs <> "rx [ref-page last]\n\n@label last\nlw\n") []
      composedTimes 2 counts once "rx"
      composedTimes 1 counts once "zq",
    testCase "I5: each round is given the value of the round just before it (root ADR 0495 I3)" $ do
      seen <- newIORef []
      calls <- newIORef (0 :: Int)
      let flipping prev _ = do
            modifyIORef' seen (prev :)
            modifyIORef' calls (+ 1)
            n <- readIORef calls
            pure (Right (n, pagesWith (if odd n then [["a"], []] else [[], ["a"]])))
      _ <- fixpointWith (\_ _ _ -> Nothing) emptyAssumed (const id) Map.empty (const (mkSpan (FileId 0) 0 0)) (const "") (\_ _ -> Map.empty) (\_ _ -> Map.empty) flipping
      readIORef seen >>= (@?= [Nothing, Just 1, Just 2, Just 3, Just 4]) . reverse
  ]
