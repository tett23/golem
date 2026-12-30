{- | The end of the rounds of page references when the next one would change
no unit (root ADR 0867): the rounds each book takes, counted by the stages
of its layout, and the page numbers it draws.
-}
module SettledRoundsSpec (settledRoundsTests) where

import AroundBlocksSpec (aroundAt)
import Control.Monad (forM_, when)
import Data.ByteString qualified as BS
import Data.IORef (modifyIORef', newIORef, readIORef)
import Data.Map.Strict qualified as Map
import Data.Text (Text)
import Data.Text qualified as T
import FramesSpec (frameDef)
import Golem.Layout.KnuthPlass (BoxContent (..), Item (..), Line (..))
import Golem.LayoutSpec (pageGeometry)
import Golem.Syntax
import Golem.Typeset (PdfInput (..), PdfLayout (..), PlacedFigure (..), PlacedFrame (..), SetLine (..), fixpointWith)
import Golem.Typeset.Flow.Build (layoutPdfCached)
import Golem.Typeset.Flow.Types (CodeCaption (..), CodeInfo (..), PartLine (..), emptyAssumed)
import Golem.Typeset.Timings (StageRunner (..), TimingsPhase (..), stagesFor)
import ReuseSpec (pagesWith, withInput)
import Support
import Test.Tasty
import Test.Tasty.HUnit

-- | The rounds the layout of a one-chapter project takes, and the text of its lines.
roundsOf :: BS.ByteString -> Text -> [(FilePath, BS.ByteString)] -> IO (Int, [Text])
roundsOf style source files = withInput style source files $ \inp -> do
  geom <- either (assertFailure . show) pure (pageGeometry (FileId 0) False (piStyle inp))
  rounds <- newIORef (0 :: Int)
  let counting = StageRunner $ \phase force counts act -> do
        when (phase == PhaseLayoutRound) (modifyIORef' rounds (+ 1))
        runStage (stagesFor Nothing []) phase force counts act
  pl <- layoutPdfCached counting Nothing inp geom fakeFonts >>= either (assertFailure . show) pure
  n <- length (show (drawnLines pl)) `seq` readIORef rounds
  pure (n, drawnLines pl)

-- | The text of the lines of the body and its notes, the cells, the captions and the text frames.
drawnLines :: PdfLayout -> [Text]
drawnLines pl =
  concatMap ofSet (Map.elems (plLines pl) <> map snd (concat (Map.elems (plTableLines pl))))
    <> concat [map ofPart (pfCaption f) | f <- Map.elems (plFigures pl)]
    <> concat [map ofPart (ciCaption c) | c <- Map.elems (plCodes pl)]
    <> concat [map ofPart (ccLines c) | c <- Map.elems (plTableCaptions pl)]
    <> concat [concatMap (ofSet . snd) (pfrLines f) | fs <- Map.elems (plFrames pl), f <- fs]
  where
    ofSet sl = ofLine (slLine sl) : concat [map ofLine ls | (_, ls) <- slNotes sl] <> concat [map ofPart ls | (_, ls) <- slSidenotes sl]
    ofPart = ofLine . ptLine
    ofLine l = T.concat [bcText c | Box _ c <- lineItems l]

-- | The label x on page 2, after what is on page 1.
beforeLabel :: Text -> Text
beforeLabel source = source <> "\n\n@page-break\n\n@label x\n先。\n"

-- | A mark of the index on the page after a break, or not, and its list.
indexed :: Text -> Text
indexed breaks = "前。\n\n" <> breaks <> "語[index reading=いんでっくす: ix]\n\n@index\n"

settledRoundsTests :: [TestTree]
settledRoundsTests =
  [ testCase "root ADR 0867 I2, I3: the number of a [ref-page] to a note is the page of its mark, when only marks move" $ do
      (rounds, texts) <- roundsOf sidenoteStyle "参[ref-page x]\n\n@page-break\n\n印[note label=x: 注。]\n" []
      assertBool (show texts) ("参2" `elem` texts)
      rounds @?= 2,
    testCase "root ADR 0867 I2, I3: a page a unit refers to that is not the one assumed takes another round, wherever the reference is" $ do
      img <- tinyImage
      forM_
        [ ("a paragraph", "参[ref-page x]", []),
          ("a language span", "[lang ja: 参[ref-page x]]", []),
          ("a list", "- 参[ref-page x]", []),
          ("a cell of a table", "| 甲 |\n| --- |\n| 参[ref-page x] |", []),
          ("the header of a table", "| 参[ref-page x] |\n| --- |\n| 甲 |", []),
          ("the caption of a table", "@nonumber\n@caption 参[ref-page x]\n| 甲 |\n| --- |\n| 乙 |", []),
          ("the caption of a figure", "@nonumber\n@figure images/tiny.jpg alt=\"t\" width=4zw\n  参[ref-page x]", img),
          ("the caption of a code block", "@nonumber\n@caption 参[ref-page x]\n```\na\n```", []),
          ("a footnote", "注[note: 参[ref-page x]]", []),
          ("a sidenote", "注[sidenote: 参[ref-page x]]", []),
          ("an endnote", "注[endnote: 参[ref-page x]]", [])
        ]
        $ \(name, source, files) -> do
          (rounds, texts) <- roundsOf sidenoteStyle (beforeLabel source) files
          assertBool (name <> ": " <> show texts) (any ("参2" `T.isInfixOf`) texts)
          assertEqual name 2 rounds,
    testCase "root ADR 0867 I2: a text frame has the page laid out, though no unit refers to it" $ do
      (rounds, texts) <- roundsOf (horizontalStyle <> frameDef "f" "x = \"20pt\"\ny = \"300pt\"\nwidth = \"100pt\"\nheight = \"100pt\"\n") (beforeLabel "前。\n\n@frame f\n  参[ref-page x]") []
      assertBool (show texts) ("参2" `elem` texts)
      rounds @?= 1,
    testCase "root ADR 0867 I1, I4: the rounds end when the next one would change no unit"
      $ forM_
        [ ("no label and no mark", horizontalStyle, "前。\n", 1),
          ("a label no unit refers to", horizontalStyle, beforeLabel "前。", 1),
          ("a label on page 1", horizontalStyle, "参[ref-page x]\n\n@label x\n先。\n", 1),
          ("a mark of the index on page 1", horizontalStyle, indexed "", 1),
          ("a mark of the index on page 2, whose line changes", horizontalStyle, indexed "@page-break\n\n", 2),
          ("a mark of the index on page 2, without a list", horizontalStyle, "前。\n\n@page-break\n\n語[index reading=いんでっくす: ix]\n", 1)
        ]
      $ \(name, style, source, expected) -> do
        (rounds, _) <- roundsOf style source []
        assertEqual name expected rounds,
    testCase "root ADR 0867 I1: the lines are those of the same text with the page written" $
      forM_ [("参[ref-page x]\n\n@label x\n先。\n", "参1\n\n先。\n"), (beforeLabel "参[ref-page x]", "参2\n\n@page-break\n\n先。\n")] $ \(source, written) -> do
        (_, texts) <- roundsOf horizontalStyle source []
        (_, expected) <- roundsOf horizontalStyle written []
        texts @?= expected,
    testCase "root ADR 0867 I2: the line of the index has the page its mark moved to" $ do
      (_, texts) <- roundsOf horizontalStyle (indexed "@page-break\n\n") []
      assertBool (show texts) (any (\t -> "ix" `T.isPrefixOf` t && "2" `T.isSuffixOf` t) texts),
    testCase "root ADR 0867 I1: cuts of a frame of wrap around that move take another round" $ do
      (rounds, _) <- roundsOf (aroundAt False 12 4 150 210) (longPara 20) []
      assertBool (show rounds) (rounds >= 2),
    testCase "root ADR 0867 I4: labels that keep moving end the rounds when no unit changes" $ do
      calls <- newIORef (0 :: Int)
      let flipping _ _ = do
            modifyIORef' calls (+ 1)
            n <- readIORef calls
            pure (Right (n, pagesWith (if odd n then [["a"], []] else [[], ["a"]])))
          run settled = fmap fst <$> fixpointWith settled emptyAssumed (const id) Map.empty (const (mkSpan (FileId 0) 0 0)) (const "") (\_ _ -> Map.empty) (\_ _ -> Map.empty) flipping
      -- no unit refers to the label: the first round ends with the value given
      run (\n _ _ -> Just (n * 10)) >>= either (assertFailure . show) (@?= 10)
      readIORef calls >>= (@?= 1)
  ]
