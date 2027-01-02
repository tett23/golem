{- | The numbers of the units and of the lines stand for their order alone
(root ADR 0898): the unit after a wrapped figure is the next one of the
book, in whatever file it is (I3), and the pages do not depend on how far
apart the lines of the files are numbered (I4). The layouts are those of
the product's 'layoutPdfSpaced', which 'layoutPdf' runs with its spacing.
-}
module UnitNumbersSpec (tests) where

import Control.Monad (forM_, when)
import Data.Map.Strict qualified as Map
import Data.Text (Text)
import Data.Text qualified as T
import Golem.Driver
import Golem.Layout.KnuthPlass (BoxContent (..), Item (..), Line (..))
import Golem.Layout.Paginate (PageOutAt (..), Slotted (..))
import Golem.LayoutSpec (pageGeometry)
import Golem.Length (Sp)
import Golem.Project (Manifest (..), Project (..), ProjectFailure (..))
import Golem.Project.Files (diskFiles)
import Golem.Syntax
import Golem.Typeset (PdfInput (..), PdfLayout (..), PlacedFigure (..), SetLine (..))
import Golem.Typeset.Flow.Build (layoutPdfSpaced, lineSpacing)
import Support
import Test.Tasty
import Test.Tasty.HUnit

-- | The layout of a book of the files, in their order, with the lines of the files numbered a spacing apart.
layoutBook :: Int -> [Text] -> IO PdfLayout
layoutBook spacing sources = do
  img <- tinyImage
  withChapters horizontal24 [("c" <> show n <> ".gm", source) | (n, source) <- zip [1 :: Int ..] sources] [] $ \tmp -> do
    writeFiles tmp img
    ev <- evaluateProject Dev tmp
    case ev of
      Left f -> assertFailure (show (pfDiagnostics f))
      Right e -> case evBook e of
        _ | errs@(_ : _) <- filter isError (evDiagnostics e) -> assertFailure (show errs)
        Nothing -> assertFailure "no book"
        Just book -> do
          let (vars, _) = runningVars e
              inp = PdfInput (diskFiles tmp) (evProject e) (evStyle e) book False [] Map.empty Nothing (localStylesOf e) (chapterMasters (evProject e)) (evStyleFile e) vars (projectVarTexts (manifestVars (projectManifest (evProject e)))) (evStyleText e) (manuscriptPaths e) Nothing
          geom <- either (assertFailure . show) pure (pageGeometry (FileId 0) False (evStyle e))
          layoutPdfSpaced spacing inp geom fakeFonts >>= either (assertFailure . show) pure

-- | What is on each page, without the numbers of the lines.
placedOn :: PdfLayout -> [(Int, Int, [(Sp, String)])]
placedOn pl = [(poNumber p, poColumn p, [(slot, what s) | (slot, s) <- poSlots p]) | p <- plPages pl]
  where
    line lid = show (Map.lookup lid (plLines pl), Map.lookup lid (plTableLines pl), Map.lookup lid (plLineSpans pl))
    what = \case
      SLine lid -> line lid
      SHeading lid m -> unlines (map line [lid .. lid + m - 1])
      SCode lid k spanned -> unlines (show spanned : map line [lid .. lid + k - 1])
      SFigure fid -> figure fid
      SWrapped fid -> figure fid
      SPageFigure fid -> figure fid
    figure fid = show [(pfAlong f, pfAcross f, pfSource f, show (pfCaption f)) | Just f <- [Map.lookup fid (plFigures pl)]]

-- | A figure of 80pt with no number and so no caption, which takes 90pt with its gap of the 240pt of a line.
wrappedFigure :: Text
wrappedFigure = "@nonumber\n@figure images/tiny.jpg alt=\"t\" wrap=end width=8zw\n\n"

-- | Books whose lines beside a figure go over the end of a file, each with the word its first line beside the figure starts with.
acrossFiles :: [(String, [Text], Text)]
acrossFiles =
  [ ("the file after starts with a paragraph", ["前の段落。\n\n" <> wrappedFigure, "脇" <> longPara 30], "脇"),
    ("an empty file is between them", ["前の段落。\n\n" <> wrappedFigure, "", "脇" <> longPara 30], "脇"),
    ("two files are beside the figure", ["前の段落。\n\n" <> wrappedFigure, "短い段落。\n", "脇" <> longPara 30], "脇")
  ]

twoFiles :: String
twoFiles = "every kind of block in two files"

tests :: TestTree
tests =
  testGroup
    "the numbers of units and lines (root ADR 0898)"
    [ testCase "root ADR 0898 I3, I4: a paragraph that starts a file is set beside the wrapped figure the file before ends with" $
        forM_ acrossFiles $ \(name, sources, word) -> do
          pl <- layoutBook lineSpacing sources
          let targets = [lineTarget (slLine sl) | sl <- Map.elems (plLines pl), word `T.isPrefixOf` T.concat [bcText c | Box _ c <- lineItems (slLine sl)]]
          assertEqual name [150 * pt] targets,
      testCase "root ADR 0898 I3: a wrapped figure at the end of the book is placed with nothing beside it" $ do
        pl <- layoutBook lineSpacing ["前の段落。\n", "二つめの段落。\n\n" <> wrappedFigure]
        length [() | p <- plPages pl, (_, s) <- poSlots p, isFigure s] @?= 1,
      testCase "root ADR 0898 I4: the pages are the same with the lines of the files next to each other and far apart" $
        forM_ ((twoFiles, [everyBlock, "# 二つめ\n\n" <> everyBlock]) : [(name, sources) | (name, sources, _) <- acrossFiles]) $ \(name, sources) -> do
          near <- layoutBook 1 sources
          far <- layoutBook 1048576 sources
          assertEqual name (placedOn near) (placedOn far)
          -- the numbers themselves are apart; a paragraph beside a figure takes those after the figure's
          when (name == twoFiles) $ assertBool name (fmap fst (Map.lookupMax (plLines near)) < fmap fst (Map.lookupMax (plLines far)))
    ]
  where
    isFigure = \case
      SWrapped _ -> True
      SFigure _ -> True
      _ -> False
    everyBlock = T.concat ["## 見出し\n\n" <> longPara 8, "- 項目\n- 項目\n\n", "| 甲 | 乙 |\n| --- | --- |\n| 一 | 二 |\n\n", "```\ncode\nmore\n```\n\n", wrappedFigure, longPara 20, "注のある段落[note: 注の本文。]。\n\n"]
