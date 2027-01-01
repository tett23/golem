-- | [page.die] of style.toml (root ADR 0843): the shapes it takes and what is refused. What a build writes is tested in golem-driver.
module DieSpec (tests) where

import Control.Monad (forM_)
import Data.Text (Text)
import Data.Text qualified as T
import Golem.Geometry (Rect (..), SubPath (..))
import Golem.Length (Unit (..), toSp)
import Golem.Project.Die
import Golem.Project.Style.Checks (parseStyle)
import Golem.Project.Style.Die (styleDie)
import Golem.Project.Style.Types (Style, printPlateRoles, stPageDie)
import Golem.Syntax (Diagnostic (..), DiagnosticCode (..), FileId (..))
import Test.Tasty
import Test.Tasty.HUnit

-- | A page of 100 by 150 mm with a die, and paths.
facing :: Text -> Text -> Text -> Text
facing binding die rest = "[page]\nsize = { width = \"100mm\", height = \"150mm\" }\nbinding = \"" <> binding <> "\"\n[page.die]\n" <> die <> "\n" <> rest

single :: Text -> Text -> Text
single die rest = "[page]\nsize = { width = \"100mm\", height = \"150mm\" }\nlayout = \"single\"\n[page.die]\n" <> die <> "\n" <> rest

path :: Text -> Text -> Text
path name d = "[paths." <> name <> "]\npath = \"" <> d <> "\"\nx-from = \"inside\"\n"

-- | A path from the left, for a book of single pages.
fromLeft :: Text -> Text -> Text
fromLeft name d = "[paths." <> name <> "]\npath = \"" <> d <> "\"\n"

codes :: Text -> [Text]
codes src = either (map (\d -> case diagCode d of DiagnosticCode c -> c)) (const []) (parseStyle (FileId 0) src)

styleOf :: Text -> IO Style
styleOf = either (assertFailure . show) pure . parseStyle (FileId 0)

dieOf :: Text -> IO Die
dieOf src =
  styleOf src >>= \style -> case styleDie style of
    Just (Right die) -> pure die
    other -> assertFailure (show other)

tests :: TestTree
tests =
  testGroup
    "[page.die] (root ADR 0843)"
    [ testCase "root ADR 0843: the three shapes are read, the radius in mm"
        $ forM_
          [ ("corner-radius = \"5mm\"", DieDef (Rounded 5 ForeEdge) []),
            ("corner-radius = \"14Q\"\ncorners = \"all\"\nwindows = [\"moon\"]", DieDef (Rounded 3.5 AllCorners) ["moon"]),
            ("outline = \"shape\"\nwindows = [\"moon\"]", DieDef (Outline "shape") ["moon"]),
            ("windows = [\"moon\"]", DieDef PlainRect ["moon"])
          ]
        $ \(die, expected) -> do
          style <- styleOf (facing "left" die (path "shape" outline <> path "moon" window))
          stPageDie style @?= Just expected,
      testCase "root ADR 0843 I9: fore-edge is the corners across from the gutter of the first page" $ do
        forM_ [("left", [TopRight, BottomRight]), ("right", [TopLeft, BottomLeft])] $ \(binding, at) ->
          dieOf (facing binding "corner-radius = \"5mm\"" "") >>= (@?= Just (5, at)) . dieCorners
        dieOf (single "corner-radius = \"5mm\"\ncorners = \"all\"" "") >>= (@?= Just (5, [TopLeft, TopRight, BottomRight, BottomLeft])) . dieCorners,
      testCase "root ADR 0843 I5: the paths go up from the lower left, and from the fore edge they are mirrored" $ do
        let mm = toSp Mm
            starts x src = dieOf src >>= (@?= [(x, mm 150 - mm 10)]) . map subStart . dieHoles
            outside = "[paths.moon]\npath = \"" <> window <> "\"\nx-from = \"outside\"\n"
        starts (mm 20) (facing "left" "windows = [\"moon\"]" (path "moon" window))
        starts (mm 100 - mm 20) (facing "right" "windows = [\"moon\"]" (path "moon" window))
        starts (mm 100 - mm 20) (facing "left" "windows = [\"moon\"]" outside)
        starts (mm 20) (facing "right" "windows = [\"moon\"]" outside)
        starts (mm 20) (single "windows = [\"moon\"]" (fromLeft "moon" window))
        dieOf (single "windows = [\"moon\"]" (fromLeft "moon" window)) >>= (@?= Rect 0 0 (mm 100) (mm 150)) . dieTrim,
      testCase "root ADR 0843: the keys that are missing, of two shapes, out of range or not there"
        $ forM_
          [ (facing "left" "" "", ["G03166"]),
            (facing "left" "windows = []" "", ["G03166"]),
            (facing "left" "corners = \"all\"" "", ["G03166"]),
            (single "corner-radius = \"5mm\"" "", ["G03166"]),
            (single "corner-radius = \"5mm\"\ncorners = \"fore-edge\"" "", ["G03166"]),
            (facing "left" "corner-radius = \"5mm\"\noutline = \"shape\"" (path "shape" outline), ["G03144"]),
            (facing "left" "windows = [\"moon\"]" (fromLeft "moon" window), ["G03144"]),
            (facing "left" "corner-radius = \"0mm\"" "", ["G03143"]),
            (facing "left" "outline = \"none\"\nwindows = [\"moon\"]" "", ["G03013", "G03013"])
          ]
        $ \(src, expected) -> assertEqual (T.unpack src) expected (codes src),
      testCase "root ADR 0843 I7: each fault of a shape has the code of its cause"
        $ forM_
          [ ("outline = \"shape\"", path "shape" outline, []),
            ("outline = \"shape\"", path "shape" "M 0 0 L 100 0 L 100 150 L 0 150", ["G03353"]),
            ("outline = \"shape\"", path "shape" (outline <> " M 10 10 L 20 10 L 20 20 Z"), ["G03353"]),
            ("outline = \"shape\"", path "shape" "M 0 0 L 100 150 L 100 0 L 0 150 Z", ["G03353"]),
            ("outline = \"shape\"", path "shape" "M 0 0 L 99.99 0 L 99.99 150 L 0 150 Z", []),
            ("outline = \"shape\"", path "shape" "M 0 0 L 99.98 0 L 99.98 150 L 0 150 Z", ["G03354"]),
            ("outline = \"shape\"", path "shape" "M 0 0 L 100 0 L 100 150.02 L 0 150.02 Z", ["G03354"]),
            ("windows = [\"moon\"]", path "moon" "M 90 10 L 110 10 L 110 20 L 90 20 Z", ["G03355"]),
            ("windows = [\"moon\"]", path "moon" "M 90 10 L 100 15 L 90 20 Z", ["G03355"]),
            ("windows = [\"moon\"]", path "moon" "M 190 10 L 199 15 L 190 20 Z", ["G03355"]),
            ("corner-radius = \"20mm\"\nwindows = [\"moon\"]", path "moon" "M 97 1 L 99 1 L 99 3 L 97 3 Z", ["G03355"]),
            ("windows = [\"moon\", \"star\"]", path "moon" window <> path "star" "M 30 20 L 40 20 L 40 30 L 30 30 Z", ["G03355"]),
            ("windows = [\"moon\", \"star\"]", path "moon" window <> path "star" "M 22 12 L 24 12 L 24 14 Z", ["G03355"]),
            ("windows = [\"moon\", \"star\"]", path "moon" window <> path "star" "M 31 20 L 40 20 L 40 30 L 31 30 Z", []),
            ("corner-radius = \"75mm\"", "", []),
            ("corner-radius = \"75.01mm\"", "", ["G03356"]),
            ("corner-radius = \"50mm\"\ncorners = \"all\"", "", []),
            ("corner-radius = \"50.01mm\"\ncorners = \"all\"", "", ["G03356"])
          ]
        $ \(die, paths, expected) -> assertEqual (T.unpack (die <> paths)) expected (codes (facing "left" die paths)),
      testCase "root ADR 0843: two plates of cutting lines leave no one plate for the lines of a sheet of panels" $ do
        let sheet die plates = "[page]\nsize = { panels = [\"50mm\", \"50mm\"], height = \"150mm\" }\nlayout = \"single\"\n[page.die]\n" <> die <> "\n" <> fromLeft "moon" window <> T.concat ["[[plate]]\nname = \"" <> name <> "\"\nrole = \"cut\"\ncmyk = [0, 65535, 0, 0]\n" | name <- plates]
        codes (sheet "windows = [\"moon\"]" ["A"]) @?= []
        codes (sheet "windows = [\"moon\"]" ["A", "B"]) @?= ["G03357"]
        codes (sheet "corner-radius = \"5mm\"\ncorners = \"all\"" ["A", "B"]) @?= [],
      testCase "root ADR 0843: a plate may be of lines that cut, crease or perforate" $
        filter (`elem` printPlateRoles) ["cut", "crease", "perforate"] @?= ["cut", "crease", "perforate"]
    ]
  where
    outline = "M 0 0 L 100 0 L 100 150 L 0 150 Z"
    window = "M 20 10 L 30 10 L 30 20 L 20 20 Z"
