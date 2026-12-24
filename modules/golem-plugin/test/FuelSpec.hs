{- | The limit on the instructions of a call of a filter, in proportion to
the size of its document (docs/adr/0124).
-}
module FuelSpec (fuelTests, fuelTimeTests) where

import Codec.CBOR.Term (encodeTerm)
import Codec.CBOR.Write (toStrictByteString)
import Control.Exception (evaluate)
import Control.Monad (forM, forM_, void)
import Data.ByteString qualified as BS
import Data.Text qualified as T
import Data.Text.IO qualified as TIO
import Data.Word (Word64)
import Golem.Doc.Cbor (documentTerm)
import Golem.Doc.IR hiding (abiVersion)
import Golem.Plugin
import Golem.Syntax
import Golem.TestSupport.Wat (watToWasm)
import System.CPUTime (getCPUTime)
import Test.Tasty
import Test.Tasty.HUnit

callSpan :: SrcSpan
callSpan = mkSpan (FileId 1) 0 1

-- | A document of one paragraph of n characters a.
documentOf :: Int -> Document
documentOf n = Document (FileId 1) [Block callSpan Nothing Nothing (Paragraph Nothing [Text callSpan (T.replicate n "a")])]

-- | The bytes of the CBOR of a document, as the filter request carries it.
documentBytes :: Document -> Int
documentBytes = BS.length . toStrictByteString . encodeTerm . documentTerm

-- | loop-filter.wat with memory for a request of a few megabytes.
spinning :: IO Plugin
spinning = do
  src <- TIO.readFile "test/plugins/loop-filter.wat"
  let wide = T.replace "(memory (export \"memory\") 1)" "(memory (export \"memory\") 64)" src
  wasm <- watToWasm wide >>= either (assertFailure . T.unpack) pure
  loadPlugin wasm >>= either (assertFailure . show) pure

identity :: IO Plugin
identity = do
  src <- TIO.readFile "test/plugins/identity.wat"
  wasm <- watToWasm src >>= either (assertFailure . T.unpack) pure
  loadPlugin wasm >>= either (assertFailure . show) pure

outOfFuel :: Either PluginError a -> Assertion
outOfFuel = \case
  Left (OutOfFuel _) -> pure ()
  Left e -> assertFailure (show e)
  Right _ -> assertFailure "the filter finished"

fuelTests :: TestTree
fuelTests =
  testGroup
    "the fuel of a filter (docs/adr/0124)"
    [ testCase "the limit is the limit of a command and 10000 for each byte of the document" $ do
        fuelPerDocumentByte @?= 10000
        filterFuel defaultFuel 0 @?= defaultFuel
        filterFuel defaultFuel 123 @?= defaultFuel + 1230000
        defaultFuel @?= 1000000000,
      testCase "an endless filter uses up the limit of its document, more for a larger one, the same every time" $ do
        p <- spinning
        let small = documentOf 10
            large = documentOf 200000
            (r1, used1) = applyFilterFuel p "spin" (mkSpan (FileId 0) 0 0) small
            (r2, used2) = applyFilterFuel p "spin" (mkSpan (FileId 0) 0 0) large
            (r3, used3) = applyFilterFuel p "spin" (mkSpan (FileId 0) 0 0) large
        outOfFuel r1
        outOfFuel r2
        used1 @?= filterFuel defaultFuel (documentBytes small)
        used2 @?= filterFuel defaultFuel (documentBytes large)
        assertBool "a larger document gets more" (used2 > used1)
        (void r3, used3) @?= (void r2, used2),
      testCase "a filter that finishes uses fewer than the limit, and more than none" $ do
        p <- identity
        let doc = documentOf 100
            (r, used) = applyFilterFuel p "same" (mkSpan (FileId 0) 0 0) doc
        fmap fst r @?= Right doc
        assertBool (show used) (used > 0 && used < filterFuel defaultFuel (documentBytes doc))
    ]

{- | A filter that goes round a loop 200000 times past a branch never taken.
The branch holds n pairs of a square root and an addition whose values do
not change in the loop. A compiler that moves them out of the branch runs
them on every round, without the fuel that they cost (GHSA-pv4f-cfmc-gph7).
-}
branchNeverTaken :: Int -> IO Plugin
branchNeverTaken n = do
  src <- TIO.readFile "test/plugins/loop-filter.wat"
  let (before, _) = T.breakOn "  (func (export \"golem_invoke\")" src
      pairs = T.concat [T.pack ("(f64.sqrt (f64.add (f64.const " <> show i <> ".5) ") | i <- [1 .. n]]
      invoke =
        T.unlines
          [ "  (func (export \"golem_invoke\") (param i32) (param $l i32) (result i64)",
            "    (local $i i32) (local $j i32) (local $s f64) (local $x f64)",
            "    (local.set $x (f64.convert_i32_u (local.get $l)))",
            "    (loop $outer",
            "      (local.set $j (i32.const 1))",
            "      (loop $inner",
            "        (if (i32.eq (local.get $j) (i32.const 7))",
            "          (then (local.set $s (f64.add (local.get $s) " <> pairs <> "(local.get $x)" <> T.replicate n "))" <> "))))",
            "        (br_if $inner (local.tee $j (i32.sub (local.get $j) (i32.const 1)))))",
            "      (local.set $x (f64.add (local.get $x) (f64.const 1)))",
            "      (br_if $outer (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (i32.const 200000))))",
            "    (i64.const 0) (drop (local.get $s))))"
          ]
  wasm <- watToWasm (before <> invoke) >>= either (assertFailure . T.unpack) pure
  loadPlugin wasm >>= either (assertFailure . show) pure

{- | The time of a call is the CPU time of the whole process, so these tests
run after the others and not beside them.
-}
fuelTimeTests :: TestTree
fuelTimeTests =
  testCase "ADR 0796 I1: the work in a branch never taken changes neither the fuel nor the time of a call" $ do
    calls <- forM [0, 1, 2000] $ \n -> do
      p <- branchNeverTaken n
      start <- getCPUTime
      used <- evaluate (snd (applyFilterFuel p "spin" callSpan (documentOf 1)))
      end <- getCPUTime
      pure (n, used, fromIntegral (end - start) / 1e12 :: Double)
    forM_ calls $ \(n, used, seconds) -> do
      assertEqual ("the fuel with " <> show n <> " pairs") (4400008 :: Word64) used
      assertBool (show n <> " pairs: " <> show seconds <> " s of CPU time") (seconds <= 1)
