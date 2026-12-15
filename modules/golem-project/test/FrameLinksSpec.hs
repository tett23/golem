-- | [frame-links] of style.toml (root ADR 0674).
module FrameLinksSpec (tests) where

import Data.Either (fromLeft)
import Data.Map.Strict qualified as Map
import Data.Text (Text)
import Data.Text qualified as T
import Golem.Project.Style.Checks (parseStyle)
import Golem.Project.Style.Schema (styleSchema)
import Golem.Project.Style.Types (FrameLink (..), Style (..))
import Golem.Project.TomlSchema (Leaf (..), Namespace (..), Node (..), nodeAt)
import Golem.Syntax
import Test.Tasty
import Test.Tasty.HUnit

tests :: TestTree
tests =
  testGroup
    "frame links (root ADR 0674)"
    [ testCase "root_adr0674_i1_thread: a link names its next and its page offset, 0 when it is not written" $
        fmap stFrameLinks (parseStyle (FileId 0) (frames <> "[frame-links.lead]\nnext = \"middle\"\n\n[frame-links.middle]\nnext = \"end\"\npage-offset = 1\n"))
          @?= Right (Map.fromList [("lead", FrameLink "middle" 0), ("middle", FrameLink "end" 1)]),
      testCase "root ADR 0674: a name of a link or a next that [frames] does not have is G03390" $ do
        codes "[frame-links.lead]\nnext = \"nowhere\"\n" @?= ["G03390"]
        codes "[frame-links.nowhere]\nnext = \"end\"\n" @?= ["G03390"]
        codes "[frame-links.lead]\npage-offset = 0\n" @?= ["G03390"],
      testCase "root ADR 0674: a link to itself and a cycle of two links are G03391" $ do
        codes "[frame-links.lead]\nnext = \"lead\"\n" @?= ["G03391"]
        codes "[frame-links.lead]\nnext = \"middle\"\n\n[frame-links.middle]\nnext = \"lead\"\n" @?= ["G03391", "G03391"],
      testCase "root ADR 0674: two links to one frame are G03392" $
        codes "[frame-links.lead]\nnext = \"end\"\n\n[frame-links.middle]\nnext = \"end\"\n" @?= ["G03392"],
      testCase "root ADR 0674: a next a master page also puts is G03393" $
        codes "[frame-links.lead]\nnext = \"end\"\n\n[masters.body]\nframes = [\"lead\", \"end\"]\n" @?= ["G03393"],
      testCase "root ADR 0674: a page offset other than 0 and 1 is G03394" $ do
        codes "[frame-links.lead]\nnext = \"end\"\npage-offset = -1\n" @?= ["G03394"]
        codes "[frame-links.lead]\nnext = \"end\"\npage-offset = 2\n" @?= ["G03394"]
        codes "[frame-links.lead]\nnext = \"end\"\npage-offset = \"1\"\n" @?= ["G03394"],
      testCase "root ADR 0674: the schema completes the frames for next" $ do
        nodeAt styleSchema ["frame-links", "lead", "next"] @?= Just (NValue (LRef Frames))
        nodeAt styleSchema ["frame-links", "lead", "page-offset"] @?= Just (NValue LInteger)
    ]

-- | Three frames of the links: lead, middle and end.
frames :: Text
frames = T.concat ["[frames." <> n <> "]\nx = \"10mm\"\ny = \"10mm\"\nwidth = \"40mm\"\nheight = \"20mm\"\n\n" | n <- ["lead", "middle", "end"]]

codes :: Text -> [Text]
codes src = [c | DiagnosticCode c <- map diagCode (fromLeft [] (parseStyle (FileId 0) (frames <> src)))]
