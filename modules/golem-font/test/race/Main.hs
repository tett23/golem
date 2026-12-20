{- | One 'Font' asked for metrics from many OS threads (a Medium test).

The font keeps one outline work area and its cached CFF metrics, which
its calls into sofel share (root ADR 0581), as FreeType kept one glyph slot
per face before it; two threads asking for metrics at once without a lock used to
read each other's glyph or crash the process. 'glyphMetrics' and
'glyphCid' look pure (ADR 0001), so Golem may evaluate them on any
capability; the font takes a lock around that work area. This is a test
executable of its own: before the lock, the race killed the process, and
a crash here fails this suite alone.
-}
module Main (main) where

import Control.Exception (evaluate)
import Data.ByteString qualified as BS
import Data.String (fromString)
import Golem.Font
import Golem.TestSupport.PackageDirectory (enterPackageDirectory)
import Golem.TestSupport.Parallel (inParallel)
import Test.Tasty
import Test.Tasty.HUnit

main :: IO ()
main = do
  enterPackageDirectory
  noto <- BS.readFile "../../samples/kanikosen/fonts/NotoSerifJP-Regular.otf" >>= loadFont >>= either (fail . show) pure
  defaultMain (raceTests noto)

-- | The number of threads.
threads :: Int
threads = 8

-- | 2000 glyph ids from k: each thread asks for its own range, so that no two threads share a thunk.
glyphsFrom :: Int -> [Int]
glyphsFrom k = [k .. k + 1999]

raceTests :: Font -> TestTree
raceTests noto =
  testGroup
    "one font from many threads (golem-font ADR 0001; Medium)"
    [ testCase "glyph metrics asked from eight threads at once are those asked in sequence" $ do
        let alone = [map (glyphMetrics noto) (glyphsFrom k) | k <- [1 .. threads]]
        _ <- evaluate (length (show alone))
        together <- inParallel [pure (concat (replicate 10 (map (glyphMetrics noto) (glyphsFrom k)))) | k <- [1 .. threads]]
        together @?= [Right (concat (replicate 10 a)) | a <- alone],
      testCase "root ADR 0725 I2: CIDs and metrics asked together from eight threads are those asked in sequence" $ do
        let ask k = [(glyphCid noto g, glyphMetrics noto g) | g <- glyphsFrom k]
            alone = map ask [1 .. threads]
        _ <- evaluate (length (show alone))
        together <- inParallel [pure (ask k) | k <- [1 .. threads]]
        together @?= map Right alone,
      testCase "root ADR 0757 I2: shaping with cache eviction from twenty threads matches sequence" $ do
        let langs = ["", "ja", "en", "fr"]
            dirs = [Horizontal, Vertical]
            reqs t =
              [ (shapeRequest "office AVA 「日本語の組版」")
                  { srDirection = dirs !! (k `mod` 2),
                    srLanguage = langs !! (k `mod` 4),
                    srFeatures = [fromString ("ss0" <> show ((t `mod` 9) + 1) <> "=" <> show (k `mod` 2))]
                  }
              | k <- [0 .. 7]
              ]
            ask (t :: Int) = concat (replicate 25 (map (shapeUnits noto) (reqs t)))
            alone = map ask [1 .. 20]
        _ <- evaluate (length (show alone))
        together <- inParallel [pure (ask t) | t <- [1 .. 20]]
        together @?= map Right alone
    ]
