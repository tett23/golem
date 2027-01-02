{- | The bytes of layout-map.json (root ADR 0663) from frames made by hand:
golem-cli tests the map of whole builds, and this tests what a build of a
small book does not reach, many runs on a page.
-}
module LayoutMapJsonSpec (layoutMapJsonTests) where

import Control.Monad (forM_)
import Data.ByteString (ByteString)
import Data.ByteString qualified as BS
import Data.ByteString.Char8 qualified as B8
import Data.Map.Strict qualified as Map
import Data.Text (Text)
import Data.Text.Encoding qualified as TE
import Golem.Driver.LayoutMap (layoutMapJsonReusing)
import Golem.Length (Sp (..))
import Golem.Pdf.Marks (Folds (..))
import Golem.Pdf.Rect (Rect (..))
import Golem.Preflight.PageRuns (packRuns)
import Golem.Preflight.View (PageFrame (..), RunRole (..), SourceRun (..))
import Golem.Syntax (FileId (..), mkSpan)
import Golem.Syntax.Reuse (Reuse (..))
import Test.Tasty
import Test.Tasty.HUnit

layoutMapJsonTests :: [TestTree]
layoutMapJsonTests =
  [ testCase "root ADR 0821 I3: every key, role and null in the order of the keys, with an escaped file name" $
      layoutMap "abc" [("b.gm", ""), (name, "abc")] manuscripts [full, blank, again] @?= BS.concat expected,
    testCase "root ADR 0821 I3: no page and no input" $
      layoutMap "" [] Map.empty []
        @?= "{\"inputs\":[],\"mode\":\"final\",\"pages\":[],\"pdfSha256\":\"" <> emptySha <> "\",\"runs\":[],\"version\":1}",
    testCase "root ADR 0821 I2: the runs of a page with many keep their order, and the ids go on over a blank page" $
      runsOf (layoutMap "" [] Map.empty [page (map numberedRun [0 .. many - 1]), page [], page (map numberedRun [0 .. 2])])
        @?= BS.intercalate "," ([numberedJson i i 1 (i `div` 10) | i <- [0 .. many - 1]] <> [numberedJson (many + i) i 3 (many `div` 10) | i <- [0 .. 2]]),
    testCase "root ADR 0880 I1, I2: the runs and the pages of books around the size of a part, with a part of blank pages" $
      forM_ [1, 7, 8, 9, 16, 17, 25] $ \n -> do
        -- the second eight pages are blank: a part without a run
        let count i = if i < 8 || i >= 16 then 2 else 0 :: Int
            pages = [0 .. n - 1] :: [Int]
            json = layoutMap "" [] Map.empty [page (map numberedRun [0 .. count i - 1]) | i <- pages]
            firsts = scanl (+) 0 (map count pages)
            lineIds = scanl (+) 0 (map (min 1 . count) pages)
        runsOf json @?= BS.intercalate "," [numberedJson (first + i) i (p + 1) l | (p, first, l) <- zip3 pages firsts lineIds, i <- [0 .. count p - 1]]
        fst (BS.breakSubstring ",\"pdfSha256\"" json) @?= "{\"inputs\":[],\"mode\":\"final\",\"pages\":[" <> BS.intercalate "," (map (const blankJson) pages) <> "]"
  ]
  where
    many = 20000 :: Int
    emptySha = "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855"
    abcSha = "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
    file = FileId 0
    name = "a\"\\\x3042.gm" :: Text
    nameJson = "\"a\\\"\\\\" <> TE.encodeUtf8 "\x3042" <> ".gm\""
    -- an e with a combining accent (3 bytes), an emoji (4 bytes, two units of UTF-16), a line feed, x
    manuscripts = Map.fromList [(file, (name, "e\x0301\x1F600\nx"))]
    page rs = PageFrame {pfMediaBox = Rect (Sp 0) (Sp 0) (Sp 30) (Sp 40), pfTrimBox = Rect (Sp 1) (Sp 2) (Sp 20) (Sp 30), pfVertical = False, pfColumns = [], pfRuns = packRuns rs, pfFolds = Nothing}
    blank = page []
    again = page [run (Just 1) 0 RoleBody [] Nothing]
    full =
      (page [run Nothing 0 RoleGenerated [] Nothing, run (Just 1) 4 RoleBody [mkSpan file 0 3, mkSpan (FileId 9) 0 1] Nothing, run (Just 2) 4 RoleRuby [] Nothing, run (Just 2) 7 RoleCopy [] Nothing, run (Just 2) 9 RoleBody [mkSpan file 8 9] (Just (mkSpan file 1 3))])
        { pfVertical = True,
          pfColumns = [Rect (Sp 1) (Sp 2) (Sp 3) (Sp 4), Rect (Sp (-5)) (Sp 2) (Sp 3) (Sp 4), Rect (Sp 0) (Sp 0) (Sp 0) (Sp 0)],
          pfFolds = Just (Folds [Sp 6, Sp 7] [])
        }
    run c l role sources first = SourceRun {srColumn = c, srLine = l, srRect = Rect (Sp 1) (Sp 1) (Sp 1) (Sp 1), srRole = role, srSources = sources, srFirst = first}
    expected =
      [ "{\"inputs\":[{\"name\":" <> nameJson <> ",\"sha256\":\"" <> abcSha <> "\"},{\"name\":\"b.gm\",\"sha256\":\"" <> emptySha <> "\"}]",
        ",\"mode\":\"final\"",
        ",\"pages\":[{\"columnRects\":[[1,2,4,6],[-5,2,-2,6],[0,0,0,0]],\"firstRunByColumn\":[1,4,null],\"folds\":{\"x\":[6,7],\"y\":[]},\"mediaBox\":[0,0,30,40]",
        ",\"pageStart\":null,\"starts\":[null," <> startJson <> ",null],\"trimBox\":[1,2,21,32],\"writingMode\":\"vertical\"}",
        "," <> blankJson <> "," <> blankJson <> "]",
        ",\"pdfSha256\":\"" <> abcSha <> "\"",
        ",\"runs\":[{\"column\":null,\"id\":0,\"lineId\":null,\"page\":1,\"rect\":[1,1,2,2],\"role\":\"generated\",\"sources\":[]}",
        ",{\"column\":1,\"id\":1,\"lineId\":0,\"page\":1,\"rect\":[1,1,2,2],\"role\":\"body\",\"sources\":[{\"end\":{\"byte\":3,\"column\":2,\"line\":0},\"file\":" <> nameJson <> ",\"start\":{\"byte\":0,\"column\":0,\"line\":0}}]}",
        ",{\"column\":2,\"id\":2,\"lineId\":null,\"page\":1,\"rect\":[1,1,2,2],\"role\":\"ruby\",\"sources\":[]}",
        ",{\"column\":2,\"id\":3,\"lineId\":null,\"page\":1,\"rect\":[1,1,2,2],\"role\":\"copy\",\"sources\":[]}",
        ",{\"column\":2,\"id\":4,\"lineId\":1,\"page\":1,\"rect\":[1,1,2,2],\"role\":\"body\",\"sources\":[{\"end\":{\"byte\":9,\"column\":1,\"line\":1},\"file\":" <> nameJson <> ",\"start\":{\"byte\":8,\"column\":0,\"line\":1}}]}",
        ",{\"column\":1,\"id\":5,\"lineId\":2,\"page\":3,\"rect\":[1,1,2,2],\"role\":\"body\",\"sources\":[]}]",
        ",\"version\":1}"
      ]
    startJson = "{\"file\":" <> nameJson <> ",\"position\":{\"byte\":0,\"column\":0,\"line\":0}}"
    blankJson = "{\"columnRects\":[],\"firstRunByColumn\":[],\"mediaBox\":[0,0,30,40],\"pageStart\":null,\"starts\":[],\"trimBox\":[1,2,21,32],\"writingMode\":\"horizontal\"}"
    numberedRun i = SourceRun {srColumn = Nothing, srLine = i `div` 10, srRect = Rect (Sp (fromIntegral i)) (Sp 0) (Sp 0) (Sp 0), srRole = RoleBody, srSources = [], srFirst = Nothing}
    numberedJson i x n l = "{\"column\":null,\"id\":" <> int i <> ",\"lineId\":" <> int l <> ",\"page\":" <> int n <> ",\"rect\":[" <> int x <> ",0," <> int x <> ",0],\"role\":\"body\",\"sources\":[]}"
    int = B8.pack . show

-- | The map of a build that keeps nothing for another.
layoutMap :: ByteString -> [(Text, ByteString)] -> Map.Map FileId (Text, Text) -> [PageFrame] -> ByteString
layoutMap pdf inputs manuscripts = fst . layoutMapJsonReusing FromScratch "final" pdf inputs manuscripts

-- | What is between the brackets of @runs@, the last array of the map.
runsOf :: ByteString -> ByteString
runsOf = BS.dropEnd (BS.length "],\"version\":1}") . BS.drop (BS.length key) . snd . BS.breakSubstring key
  where
    key = "\"runs\":["
