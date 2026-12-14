-- | Kana with a voiced sound mark set as one character (root ADR 0673).
module DakutenSpec (dakutenTests) where

import Data.ByteString qualified as BS
import Data.Map.Strict qualified as Map
import Data.Text (Text)
import Data.Text qualified as T
import Golem.Project.Files (memoryFiles)
import Golem.Project.Style.Checks (parseStyle)
import Golem.Syntax (FileId (..))
import Golem.Typeset (FontProvider (..), LoadedFonts (..), Shaped (..), Shaping (..))
import Golem.Typeset.FontProvider (golemFontProvider)
import Test.Tasty
import Test.Tasty.HUnit

-- | How the PDF draws a cluster of a kana and U+3099.
data Drawing = Composed | Positioned | Substituted | Missing
  deriving stock (Eq, Show)

drawingOf :: [Shaped] -> Drawing
drawingOf gs
  | any ((== 0) . shGlyph) gs = Missing
  | any ((/= 1) . shScale) gs = Substituted
  | [_] <- gs = Composed
  | otherwise = Positioned

dakutenTests :: TestTree
dakutenTests =
  testGroup
    "kana with a voiced sound mark (root ADR 0673)"
    [ testCase "root_adr0673_i1_advance: the cluster is as wide as its kana in every font and direction" $ do
        rows <- concat <$> traverse fontRows fixtures
        let wrong = [(file, vertical, cluster, drawing, a, b) | (file, vertical, cluster, drawing, a, b) <- rows, drawing /= Missing, a /= b]
        wrong @?= []
        -- the fixtures draw the cluster in each of the ways
        mapM_ (\d -> assertBool (show d) (d `elem` [drawing | (_, _, _, drawing, _, _) <- rows])) [Composed, Positioned, Substituted, Missing]
    ]

-- | The fonts: each sets the Japanese text of the body role.
fixtures :: [FilePath]
fixtures =
  [ "../../examples/driver/kanikosen/fonts/NotoSerifJP-Regular.otf",
    "../../samples/monet-catalog/fonts/ShipporiMinchoB1-Medium.ttf",
    "../golem-font/test/fonts/SourceHanSans-Regular_subset.otf",
    "../golem-driver/test/fixtures/unicode-fonts/NotoSansJP-subset.otf"
  ]

clusters :: [Text]
clusters = ["あ\x3099", "ン\x3099", "ャ\x3099", "か\x3099", "ゝ\x3099"]

fontRows :: FilePath -> IO [(FilePath, Bool, Text, Drawing, Rational, Rational)]
fontRows file = do
  fonts <- fontsOf file
  pure
    [ (file, vertical, cluster, drawingOf shaped, sum (map shAdvance shaped), sum (map shAdvance (lfShape fonts s (T.take 1 cluster))))
    | vertical <- [False, True],
      let s = Shaping "body" vertical [] False,
      cluster <- clusters,
      let shaped = lfShape fonts s cluster
    ]

fontsOf :: FilePath -> IO LoadedFonts
fontsOf path = do
  let fid = FileId 0
  style <- either (assertFailure . show) pure (parseStyle fid "[fonts.body]\nja = 'body.otf'\n")
  bytes <- BS.readFile path
  loadFonts golemFontProvider (memoryFiles (Map.singleton "body.otf" bytes)) fid style [] >>= either (assertFailure . show) pure
