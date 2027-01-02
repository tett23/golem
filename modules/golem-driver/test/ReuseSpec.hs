{- | The compositions of the units that did not change, reused between the
rounds of the fixpoint of page references (docs/adr ADR 0251): a unit that
refers to a page that moved (root ADR 0894 I2) or that changed (I3) is
composed again, and no other (root ADR 0894 I3); the first round composes
every unit (I4); a round sees only the round before it (I5).
The product always reuses, so the counts are those of its layout, not a
ratio against one without the reuse (root ADR 0495). They are not absolute
either, so they do not depend on how often the fonts are asked for a word
in one composition: each is compared with the count of the same text in a
book without references to pages, where every unit is composed once. A
unit composed in the first round only has the count of that book; one
composed again in the second round, twice it.
I1, the output the same as without the reuse, is compared on the stage of
the flow, which the product also runs without a round before.
-}
module ReuseSpec (reuseTests, pagesWith, withInput) where

import Control.Exception (evaluate)
import Control.Monad (forM, forM_, when)
import Data.ByteString qualified as BS
import Data.IORef (IORef, atomicModifyIORef', modifyIORef', newIORef, readIORef)
import Data.Map.Strict qualified as Map
import Data.Maybe (listToMaybe)
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Golem.Doc.Count (IrCount (..))
import Golem.Driver
import Golem.Layout.PageLabel (plainLabel)
import Golem.Layout.Paginate (ColumnSetAt (..), PageOut, PageOutAt (..))
import Golem.LayoutSpec (pageGeometry)
import Golem.Project (Manifest (..), Project (..), ProjectFailure (..))
import Golem.Project.Files (diskFiles)
import Golem.Syntax
import Golem.Typeset (PdfInput (..), PdfLayout (..), SetLine (..), fixpointWith, layoutPdf)
import Golem.Typeset.Flow.Build (buildFlowCached, layoutPdfCached, lineSpacing)
import Golem.Typeset.Flow.Built (Built (bCodes, bFigures, bFlow, bLines, bTableLines))
import Golem.Typeset.Flow.Built qualified as Flow
import Golem.Typeset.Flow.Figures (loadFigures)
import Golem.Typeset.Flow.Input (Images (..), noImages)
import Golem.Typeset.Flow.Types (Assumed (..), PlacedFigure (..), emptyAssumed)
import Support
import System.FilePath ((</>))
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

-- | 'horizontalStyle' with lines long enough to set paragraphs beside a figure 4zw or 6zw wide.
wideStyle :: BS.ByteString
wideStyle = TE.encodeUtf8 (T.replace "characters = 12" "characters = 30" (TE.decodeUtf8 horizontalStyle))

{- | Texts of one book, each an edit of the first: of a paragraph before,
beside and after a wrapped figure, of its caption and its width, and of the
kind of the unit after those beside it, which takes their place beside it.
-}
editedBooks :: [Text]
editedBooks =
  map
    ("# tw\n\n" <>)
    [ "aw\n\n" <> figure <> "bw\n\ncw\n\ndw\n",
      "aw aw\n\n" <> figure <> "bw\n\ncw\n\ndw\n",
      "aw\n\n" <> figure <> "bw bw\n\ncw\n\ndw\n",
      "aw\n\n" <> figure <> long <> "\n\ncw\n\ndw\n",
      "aw\n\n" <> figure <> "bw\n\ncw cw\n\ndw\n",
      "aw\n\n" <> figure <> "bw\n\n" <> long <> "\n\ndw\n",
      "aw\n\n" <> figure <> "bw\n\n| a | b |\n|---|---|\n| c | d |\n\ndw\n",
      "aw\n\n" <> figure <> "bw\n\n## hw\n\ndw\n",
      "aw\n\n" <> figure <> "bw\n",
      "aw\n\n" <> wrappedCaption "ew ew ew" <> "bw\n\ncw\n\ndw\n",
      "aw\n\n" <> T.replace "4zw" "6zw" figure <> "bw\n\ncw\n\ndw\n",
      "aw\n\nbw\n\ncw\n\ndw\n"
    ]
  where
    figure = wrappedCaption "ew"
    long = T.replicate 60 "bw "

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

{- | What the composition of each round was: how many units were composed and
how many were taken from the round before, and whether the texts that hold
a word were measured or shaped in it.
-}
data RoundSeen = RoundSeen {rsMade :: Int, rsReused :: Int, rsMeasured :: Map.Map Text Int}

-- | The rounds of the layout of the product on the fake fonts, seen at the stage of the composition.
roundsSeen :: PdfInput -> IO [RoundSeen]
roundsSeen = roundsSeenOn measuringFonts

-- | The rounds of the layout of the product on the fonts given, which may count what they measure.
roundsSeenOn :: (IORef (Map.Map Text Int) -> LoadedFonts) -> PdfInput -> IO [RoundSeen]
roundsSeenOn fonts inp = do
  ref <- newIORef Map.empty
  seen <- newIORef []
  geom <- either (assertFailure . show) pure (pageGeometry (FileId 0) False (piStyle inp))
  let watching = StageRunner $ \phase force counts act -> do
        atStart <- readIORef ref
        made <- act
        evaluate (force made)
        atEnd <- readIORef ref
        when (phase == PhaseLayoutCompose) $
          modifyIORef' seen (<> [RoundSeen (sum [icMade c | c <- counts made, icKind c == "composition"]) (sum [icReused c | c <- counts made, icKind c == "composition"]) (Map.unionWith (+) atEnd (Map.map negate atStart))])
        pure made
  layoutPdfCached watching Nothing inp geom (fonts ref) >>= either (assertFailure . show) (const (readIORef seen))

-- | The intervals that the page breaks of each round of the layout of the product are searched over: those solved and those taken from the round before.
intervalsSeen :: LoadedFonts -> PdfInput -> IO [(Int, Int)]
intervalsSeen fonts inp = do
  seen <- newIORef []
  geom <- either (assertFailure . show) pure (pageGeometry (FileId 0) False (piStyle inp))
  let watching = StageRunner $ \_ force counts act -> do
        made <- act
        _ <- evaluate (force made)
        modifyIORef' seen (<> [(icMade c, icReused c) | c <- counts made, icKind c == "pageInterval"])
        pure made
  layoutPdfCached watching Nothing inp geom fonts >>= either (assertFailure . show) (const (readIORef seen))

-- | The rounds, by their number, that composed the texts that hold a word.
roundsOfWord :: [RoundSeen] -> Text -> [Int]
roundsOfWord seen w = [n | (n, r) <- zip [1 ..] seen, timesOf (rsMeasured r) w > 0]

-- | A book laid out in three rounds on lines of 12 characters ('threeRoundsOn').
threeRounds :: Text -> Text
threeRounds = threeRoundsOn 9

{- | A book laid out in three rounds, then the units given on the last pages,
which move nothing. The label one is on page 1. The label fix and the note
nf are on page 2 in every round. The label mid and the note nm are on the
last line of page 2 in the first round, and on page 3 after it: the
references to last, on page 10 or later, take a line more with their two
digits: there are 3 of them for 4 characters of a line. So the pages assumed are

> round  one  fix, nf  mid, nm
>   1     1      1        1
>   2     1      2        2
>   3     1      2        3
-}
threeRoundsOn :: Int -> Text -> Text
threeRoundsOn count units =
  "@label one\nhd\n\n@page-break\n\n@label fix\nfx[endnote label=nf: ea]\n\n"
    <> T.replicate count "[ref-page last]、"
    <> "\n\n"
    <> T.replicate 27 "zq\n\n"
    <> "@label mid\nmd[endnote label=nm: eb]\n\n"
    <> T.replicate 7 "@page-break\n\nzz\n\n"
    <> "@page-break\n\n@label last\nlw\n\n@page-break\n\n"
    <> units

{- | The kinds of units that can refer to a page: the letter of its words,
and the unit with a word and its references. The word of a table whose
caption refers is in a cell: the caption of a table is set in the stage of
the flow, in every round, not with the table.
-}
referringUnits :: [(String, Text, Text -> Text -> Text)]
referringUnits =
  [ ("a paragraph", "P", \w refs -> w <> " " <> refs <> "\n\n"),
    ("a list", "L", \w refs -> "- " <> w <> " " <> refs <> "\n\n"),
    ("a cell of a table", "T", \w refs -> "| k |\n| --- |\n| " <> w <> " " <> refs <> " |\n\n"),
    ("the caption of a table", "U", \w refs -> "@nonumber\n@caption k " <> refs <> "\n| k |\n| --- |\n| " <> w <> " |\n\n"),
    ("the caption of a figure", "F", \w refs -> "@nonumber\n@figure images/tiny.jpg alt=\"t\" width=4zw\n  " <> w <> " " <> refs <> "\n\n"),
    ("the caption of a code block", "C", \w refs -> "@nonumber\n@caption " <> w <> " " <> refs <> "\n```\nk\n```\n\n")
  ]

-- | The references of a unit: the letter of its words, the references, and the rounds that compose it.
references :: [(String, Text, Text, [Int])]
references =
  [ ("no page", "n", "", [1]),
    ("the page 1 assumed in the first round", "a", "[ref-page one]", [1]),
    ("a page that settles in the second round", "b", "[ref-page fix]", [1, 2]),
    ("two pages, of which one moves", "c", "[ref-page one] [ref-page mid]", [1, 2, 3]),
    ("two pages, of which one moves in the third round", "d", "[ref-page fix] [ref-page mid]", [1, 2, 3]),
    ("the page of the mark of a note that does not move", "e", "[ref-page nf]", [1, 2]),
    ("the page of the mark of a note that moves", "f", "[ref-page nm]", [1, 2, 3])
  ]

-- | Every kind of unit with every kind of reference, each with a word of its own.
referringBook :: Text
referringBook = threeRounds (T.concat [unit (k <> r) refs | (_, k, unit) <- referringUnits, (_, r, refs, _) <- references])

-- | The layout of the product is that of the pagination cached on the disk, which takes no interval from the round before.
asDiskCached :: PdfInput -> Assertion
asDiskCached inp = do
  geom <- either (assertFailure . show) pure (pageGeometry (FileId 0) False (piStyle inp))
  layout <- layoutPdf inp geom fakeFonts >>= either (assertFailure . show) pure
  withSystemTempDirectory "golem-pagination-cache" $ \cache -> do
    original <- layoutPdfCached (stagesFor Nothing []) (Just cache) inp geom fakeFonts >>= either (assertFailure . show) pure
    plPages layout @?= plPages original
    fmap slLine (plLines layout) @?= fmap slLine (plLines original)
    plNotices layout @?= plNotices original

{- | A book whose first chapter takes more lines in the second round, with the
digits of so many references to the last page, and may move the chapters after
it: each starts with the break given, and has a choice of page breaks.
-}
growingBook :: Int -> Text -> Text
growingBook count break' = T.replicate count "[ref-page last]、" <> "\n\n" <> T.concat (map chapter [1 .. 9 :: Int]) <> "@label last\nlw\n"
  where
    chapter c = "@page-break" <> break' <> "\n\n" <> T.concat [block c i | i <- [1 .. 20 + c]]
    block c i
      | (i + c) `mod` 7 == 0 = "# hd\n\n"
      | otherwise = T.replicate (1 + (i * c) `mod` 9) "zq " <> "\n\n"

reuseTests :: [TestTree]
reuseTests =
  [ testCase "root ADR 0822 I4 I5: late references and index agree with disk-cached pagination" $
      withInput horizontalStyle (bodyParagraphs <> "@page-break\n\nrx [ref-page last]\n\n@label last\nmk[index reading=いんでっくす: ix]\n\n@index\n") [] asDiskCached,
    testCase "root ADR 0893 I1, I2, I4: a first chapter longer in the second round moves the chapters after it, which are laid out as with disk-cached pagination" $ do
      solved <- forM [(count, break') | count <- [90, 500], break' <- ["", " recto"]] $ \(count, break') ->
        withInput horizontalStyle (growingBook count break') [] $ \inp -> do
          asDiskCached inp
          intervalsSeen fakeFonts inp
      -- of the ten intervals, the second round solves the first and the last, which ends with its lines on its page,
      -- or all when the first moves the others an odd number of pages
      assertBool (show solved) (any ((== Just (2, 8)) . listToMaybe . drop 1) solved && any ((== Just (10, 0)) . listToMaybe . drop 1) solved),
    testCase "root ADR 0894 I2, I3 I4 root ADR 0495 I3: the second round composes only the index and the paragraph that refers to a page" $ do
      counts <- countsFor horizontalStyle (bodyParagraphs <> "mk[index reading=いんでっくす: ix]\n\nrx [ref-page last]\n\n@label last\nlw\n\n@index\n") []
      once <- countsFor horizontalStyle (bodyParagraphs <> "mk\n\nrx\n\nlw\n") []
      indexed <- countsFor horizontalStyle indexTermOnce []
      -- I4: the paragraphs of the body, and the ones of the index mark and of the label: composed in the first round only
      mapM_ (composedTimes 1 counts once) ["zq", "mk", "lw"]
      -- root ADR 0894 I2: the paragraph of [ref-page], whose page moved from the 1 of the first round, in the first round and again in the second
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
      -- the paragraph rx of a book without references has half the count of the same paragraph composed in two rounds (root ADR 0894 I2),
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
      readIORef seen >>= (@?= [Nothing, Just 1, Just 2, Just 3, Just 4]) . reverse,
    testCase "root ADR 0894 I1, I3: a book without references, with a table, a figure and a code block, is composed once, in one round" $ do
      img <- tinyImage
      seen <- withInput horizontalStyle (T.concat [unit (k <> "n") "" | (_, k, unit) <- referringUnits]) img roundsSeen
      -- the units: the six, but for the caption of a table, which is of its table
      [(rsMade r, rsReused r) | r <- seen] @?= [(6, 0)],
    testCase "root ADR 0894 I2, I3: a unit is composed again exactly when a page it refers to moved" $ do
      img <- tinyImage
      seen <- withInput horizontalStyle referringBook img roundsSeen
      length seen @?= 3
      forM_ [(kind, k, ref, r, rounds) | (kind, k, _) <- referringUnits, (ref, r, _, rounds) <- references] $ \(kind, k, ref, r, rounds) ->
        assertEqual (kind <> ", " <> ref) rounds (roundsOfWord seen (k <> r)),
    testCase "root ADR 0894 I3: the code blocks and the figures reused are in the counts of the units reused" $ do
      img <- tinyImage
      let plain = T.concat [unit (k <> "n") "" | (_, k, unit) <- referringUnits]
      bare <- withInput horizontalStyle (threeRounds "pz\n") [] roundsSeen
      seen <- withInput horizontalStyle (threeRounds (plain <> "pz\n")) img roundsSeen
      -- the six units are composed in the first round and reused in the others
      [(rsMade r, rsReused r) | r <- seen] @?= zipWith (\n r -> if n == (1 :: Int) then (rsMade r + 6, rsReused r) else (rsMade r, rsReused r + 6)) [1 ..] bare,
    testCase "root ADR 0894 I2, I3: the paragraphs beside a wrapped figure are composed again when a page that it or they refer to moved" $ do
      img <- tinyImage
      forM_ references $ \(ref, _, refs, rounds) ->
        forM_ [("the figure", wrappedCaption ("cw " <> refs) <> "bw\n\n"), ("the paragraph", wrappedCaption "cw" <> "bw " <> refs <> "\n\n")] $ \(name, unit) -> do
          seen <- withInput horizontal24 (threeRoundsOn 18 (unit <> "@page-break\n\nend\n")) img roundsSeen
          length seen @?= 3
          assertEqual (name <> " refers to " <> ref) rounds (roundsOfWord seen "bw"),
    testCase "root ADR 0894 I1: the flow with the compositions of a round before is that without them, whichever pages moved" $ do
      img <- tinyImage
      withInput horizontalStyle referringBook img $ \inp -> do
        geom <- either (assertFailure . show) pure (pageGeometry (FileId 0) False (piStyle inp))
        figures <- Map.mapMaybe (either (const Nothing) Just) . fst <$> loadFigures False inp
        let flowOf = buildFlowCached lineSpacing (stagesFor Nothing []) Nothing "" inp geom fakeFonts noImages {imContents = figures}
            -- the pages of the three labels, each 1 or 2
            assumptions = [emptyAssumed {asLabels = Map.fromList (zip ["one", "fix", "mid"] (map plainLabel [a, b, c]))} | a <- [1, 2], b <- [1, 2], c <- [1, 2]]
            shown b = (bFlow b, map (fmap show) (Map.toList (bLines b)), show (bTableLines b), map (fmap placed) (Map.toList (bFigures b)), show (bCodes b))
            placed f = (pfAlong f, pfAcross f, show (pfCaption f), pfLines f)
        alone <- mapM (flowOf Nothing) assumptions
        forM_ alone $ \before ->
          forM_ (zip assumptions alone) $ \(assumed, expected) -> do
            reusing <- flowOf (Just (Flow.bComposed before)) assumed
            assertBool (show (asLabels assumed)) (shown reusing == shown expected),
    testCase "root ADR 0898 I1, I3: the flow with the compositions of another text of the book is that without them, whichever was edited" $ do
      img <- tinyImage
      flows <- forM editedBooks $ \source ->
        withInput wideStyle source img $ \inp -> do
          geom <- either (assertFailure . show) pure (pageGeometry (FileId 0) False (piStyle inp))
          figures <- Map.mapMaybe (either (const Nothing) Just) . fst <$> loadFigures False inp
          pure (\before -> buildFlowCached lineSpacing (stagesFor Nothing []) Nothing "" inp geom fakeFonts noImages {imContents = figures} before emptyAssumed)
      alone <- mapM ($ Nothing) flows
      let shown b = (bFlow b, map (fmap show) (Map.toList (bLines b)), show (bTableLines b), map (fmap (\f -> (pfAlong f, pfAcross f, show (pfCaption f), pfLines f))) (Map.toList (bFigures b)), show (bCodes b), Flow.bErrors b, Flow.bNotices b)
      forM_ (zip3 editedBooks flows alone) $ \(source, flowOf, expected) ->
        forM_ (zip editedBooks alone) $ \(before, built) -> do
          reusing <- flowOf (Just (Flow.bComposed built))
          -- the paragraph after the wrapped figure is set beside it
          assertBool (show source) (T.count "wrap=" source == 0 || not (Map.null (Flow.cuBesides (Flow.bComposed expected))))
          assertBool (show (before, source)) (shown reusing == shown expected),
    testCase "root ADR 0894 I4, I5: the book page-rounds, compared on capabilities and on wasm32, takes three rounds and reuses compositions in two" $ do
      style <- BS.readFile (bookDir "page-rounds" </> "style.toml")
      source <- TE.decodeUtf8 <$> BS.readFile (bookDir "page-rounds" </> "page-rounds.gm")
      figure <- BS.readFile (bookDir "page-rounds" </> "images/figure.svg")
      noto <- notoFonts
      forM_ [("the fake fonts", fakeFonts), ("Noto Serif JP", noto)] $ \(name, fonts) -> do
        seen <- withInput style source [("images/figure.svg", figure)] (roundsSeenOn (const fonts))
        assertEqual name [False, True, True] [rsReused r > 0 | r <- seen],
    testCase "root ADR 0892 I6, root ADR 0893 I6: the book page-rounds, compared on capabilities and on wasm32, is searched over intervals in every round, and takes later ones from the first round in the second" $ do
      style <- BS.readFile (bookDir "page-rounds" </> "style.toml")
      source <- TE.decodeUtf8 <$> BS.readFile (bookDir "page-rounds" </> "page-rounds.gm")
      figure <- BS.readFile (bookDir "page-rounds" </> "images/figure.svg")
      noto <- notoFonts
      searched <- withInput style source [("images/figure.svg", figure)] (intervalsSeen noto)
      -- in the second round the second interval is a line longer and the third starts a page later; after the break to
      -- an odd page at its end the others start where they did; the last ends with its lines on its page, and is solved
      -- again as their ids are others
      searched @?= [(11, 0), (3, 8), (0, 11)]
  ]
