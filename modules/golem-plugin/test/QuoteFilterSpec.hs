-- | A quote through a WASM filter that returns its input (root ADR 0696 I5).
module QuoteFilterSpec (quoteFilterTests) where

import Data.Text qualified as T
import Data.Text.IO qualified as TIO
import Golem.Doc.IR
import Golem.Plugin
import Golem.Syntax
import Golem.TestSupport.Wat (watToWasm)
import Test.Tasty
import Test.Tasty.HUnit

-- | A paragraph of a text at a span.
para :: Int -> T.Text -> Block
para at t = Block (mkSpan (FileId 1) at (at + 3)) Nothing Nothing (Paragraph Nothing [Text (mkSpan (FileId 1) at (at + 3)) t])

-- | A quote of two paragraphs between two paragraphs.
quoted :: Document
quoted = Document (FileId 1) [para 0 "前", Block (mkSpan (FileId 1) 5 20) Nothing Nothing (QuoteBlock [para 7 "一", para 14 "二"]), para 22 "後"]

quoteFilterTests :: TestTree
quoteFilterTests =
  testGroup
    "a quote through a filter (root ADR 0696)"
    [ testCase "root ADR 0696 I5: filters preserve quote boundaries (WASM)" $ do
        src <- TIO.readFile "test/plugins/identity.wat"
        wasm <- watToWasm src >>= either (assertFailure . T.unpack) pure
        p <- loadPluginWith 200000 defaultMemoryLimit wasm >>= either (assertFailure . show) pure
        (fst <$> applyFilter p "same" (mkSpan (FileId 1) 0 0) quoted) @?= Right quoted
    ]
