{- | The pages that the texts around a citation refer to (root ADR 0894 I2):
the source stops at such a reference, so the value is made here.
-}
module CitationPageRefsSpec (citationPageRefsTests) where

import Control.Monad (forM_, when)
import Data.IORef (newIORef, readIORef, writeIORef)
import Data.Map.Strict qualified as Map
import Data.Text (Text)
import FlowSequenceSpec (bookInput)
import Golem.Doc.Count (IrCount (..))
import Golem.Doc.IR
import Golem.Layout.PageLabel (plainLabel)
import Golem.Syntax
import Golem.Typeset.Flow.Build (buildFlowCached, lineSpacing)
import Golem.Typeset.Flow.Built (Built (..))
import Golem.Typeset.Flow.Input (noImages)
import Golem.Typeset.Flow.Types (Assumed (..), emptyAssumed)
import Golem.Typeset.Timings (StageRunner (..), TimingsPhase (..))
import PlainRunSpec (testFonts)
import Test.Tasty
import Test.Tasty.HUnit

-- | How many units of a book of a paragraph and the paragraph of the label x after it are composed again when the page of the label x moves from one to another.
composedAgain :: [Inline] -> Int -> Int -> IO Int
composedAgain inlines from to = do
  (input, geom, _) <- bookInput [Block (at 0) Nothing Nothing (Paragraph Nothing inlines), Block (at 9) (Just "x") Nothing (Paragraph Nothing (text "い"))]
  made <- newIORef 0
  let stages = StageRunner $ \phase _ counts act -> do
        value <- act
        when (phase == PhaseLayoutCompose) $ writeIORef made (sum [icMade c | c <- counts value, icKind c == "composition"])
        pure value
      assuming page = emptyAssumed {asLabels = Map.singleton "x" (plainLabel page)}
      flow prev page = buildFlowCached lineSpacing stages Nothing "" input geom testFonts noImages prev (assuming page)
  first <- flow Nothing from
  readIORef made >>= (@?= 2)
  _ <- flow (Just (bComposed first)) to
  readIORef made

at :: Int -> SrcSpan
at n = mkSpan (FileId 1) n (n + 1)

text :: Text -> [Inline]
text t = [Text (at 1) t]

citationPageRefsTests :: TestTree
citationPageRefsTests =
  testGroup
    "the pages that the texts around a citation refer to"
    [ testCase "root ADR 0894 I2, I3: a [ref-page] before or after a citation composes its unit again when its page moved, and only then" $ do
        let page = [Ref (at 2) RefPage "x"]
        forM_
          [ ("before", [CiteItem "k" Nothing page []]),
            ("after", [CiteItem "k" Nothing [] page]),
            ("of the year, before", [CiteYearItem "k" Nothing page []]),
            ("inside a colour, in the second item", [CiteItem "k" Nothing [] [], CiteItem "l" Nothing [] [Color (at 3) "pale" page]])
          ]
          $ \(name, items) -> do
            moved <- composedAgain (text "あ" <> [Cite (at 4) items]) 1 2
            assertEqual (name <> ", the page moved") 1 moved
            same <- composedAgain (text "あ" <> [Cite (at 4) items]) 2 2
            assertEqual (name <> ", the page did not move") 0 same
    ]
