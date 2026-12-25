-- | The parents and the master frames of the master pages of style.toml (root ADR 0530).
module MasterPagesSpec (tests) where

import Control.Monad (forM_)
import Data.Map.Strict qualified as Map
import Data.Text (Text)
import Data.Text qualified as T
import Golem.Project.Style.Checks (parseStyle)
import Golem.Project.Style.Types (MasterDef (..), MasterPlace (..), Style (..))
import Golem.Syntax
import Support (offsetOf)
import Test.Tasty
import Test.Tasty.HUnit

{- | A4 horizontal: 30 characters of 10pt (a line of 300pt), 30 lines of
16pt (474pt deep), with the style keys after it.
-}
horizontal :: Text -> Text
horizontal = ("[page]\nsize = \"A4\"\nwriting-mode = \"horizontal\"\n[page.grid]\nfont-size = \"10pt\"\ncharacters = 30\nlines = 30\nline-pitch = \"16pt\"\nposition = { top = \"20mm\", gutter = \"25mm\" }\n" <>)

-- | 'horizontal' set vertically: a line of 300pt down the page, 474pt across.
vertical :: Text -> Text
vertical = T.replace "\"horizontal\"" "\"vertical\"" . horizontal

errors :: Text -> [(DiagnosticCode, Int)]
errors src = either (map (\d -> (diagCode d, spanStart (diagSpan d)))) (const []) (parseStyle (FileId 0) src)

codes :: Text -> [DiagnosticCode]
codes = map fst . errors

mastersOf :: Text -> Map.Map Text MasterDef
mastersOf src = either (error . show) stMasters (parseStyle (FileId 0) src)

-- | A frame of a rectangle in pt, with more keys.
frame :: Text -> Int -> Int -> Text -> Text
frame name w h more = "[frames." <> name <> "]\nx = \"20mm\"\ny = \"40mm\"\nwidth = \"" <> tshow w <> "pt\"\nheight = \"" <> tshow h <> "pt\"\n" <> more

tshow :: Int -> Text
tshow = T.pack . show

-- | Three frames x, y and z of the measure of the type area.
xyz :: Text
xyz = frame "x" 300 474 "" <> frame "y" 300 474 "" <> frame "z" 300 474 ""

tests :: TestTree
tests =
  testGroup
    "the master pages of style.toml (root ADR 0530)"
    [ testCase "root ADR 0530 I4: a child has the frames of its parent first, then its own that the parent does not have" $ do
        let ms = mastersOf (horizontal (xyz <> "[masters.a]\nframes = [\"x\", \"y\"]\n[masters.b]\nbased-on = \"a\"\nframes = [\"y\", \"z\"]\n"))
        fmap mdFrames (Map.lookup "b" ms) @?= Just ["x", "y", "z"]
        fmap mdFrames (Map.lookup "a" ms) @?= Just ["x", "y"],
      testCase "root ADR 0530 I4: a parent of a parent is taken over, and the paths are merged as the frames" $ do
        let paths = "[paths.p]\npath = \"M 0 0 L 10 0\"\n[paths.q]\npath = \"M 0 0 L 10 0\"\n"
            ms = mastersOf (horizontal (xyz <> paths <> "[masters.a]\nframes = [\"x\"]\npaths = [\"p\"]\n[masters.b]\nbased-on = \"a\"\nframes = [\"y\"]\npaths = [\"q\", \"p\"]\n[masters.c]\nbased-on = \"b\"\nframes = [\"z\", \"x\"]\n"))
        fmap mdFrames (Map.lookup "c" ms) @?= Just ["x", "y", "z"]
        fmap mdPaths (Map.lookup "c" ms) @?= Just ["p", "q"],
      testCase "root ADR 0530 I4: a child takes over the running head, the folio and the body frame it does not write" $ do
        let ms = mastersOf (horizontal (xyz <> "[masters.a]\nframes = [\"x\"]\nbody-frame = \"x\"\nrunning-head = { position = \"top-outside\", content = [\"{meta.title}\"] }\nfolio = { position = \"bottom-outside\", format = \"{n}\" }\n[masters.b]\nbased-on = \"a\"\n[masters.c]\nbased-on = \"a\"\nframes = [\"y\"]\nbody-frame = \"y\"\nfolio = { position = \"bottom-center\", format = \"- {n} -\" }\n"))
            a = Map.lookup "a" ms
            b = Map.lookup "b" ms
            c = Map.lookup "c" ms
        fmap mdRunningHead b @?= fmap mdRunningHead a
        fmap mdFolio b @?= fmap mdFolio a
        fmap mdFrames b @?= Just ["x"]
        fmap mdBodyFrame b @?= Just (Just "x")
        fmap mdRunningHead c @?= fmap mdRunningHead a
        fmap mdFolio c @?= Just (Just (PlaceAt "bottom-center", "- {n} -"))
        fmap mdBodyFrame c @?= Just (Just "y"),
      testCase "root ADR 0530 I5: two master pages based on each other are G03317 twice, one at each based-on" $ do
        let src = horizontal "[masters.a]\nbased-on = \"b\"\n[masters.b]\nbased-on = \"a\"\n"
        errors src @?= [(DiagnosticCode "G03317", offsetOf src "\"b\"\n[masters.b]"), (DiagnosticCode "G03317", offsetOf src "\"a\"\n")],
      testCase "root ADR 0530 I5: a master page based on itself is G03317 once" $
        codes (horizontal "[masters.a]\nbased-on = \"a\"\n") @?= [DiagnosticCode "G03317"],
      testCase "root ADR 0530 I5: a cycle of three is G03317 three times, and a master page based on the cycle none" $
        codes (horizontal "[masters.a]\nbased-on = \"b\"\n[masters.b]\nbased-on = \"c\"\n[masters.c]\nbased-on = \"a\"\n[masters.d]\nbased-on = \"a\"\n") @?= replicate 3 (DiagnosticCode "G03317"),
      testCase "root ADR 0530 I7: a based-on that names no master page is G03316 alone, at its value" $ do
        let src = horizontal "[masters.a]\nbased-on = \"none-such\"\n"
        errors src @?= [(DiagnosticCode "G03316", offsetOf src "\"none-such\"")],
      testCase "root ADR 0530 I7: a body-frame not in the frames of its master page is G03318 alone, at its value" $ do
        forM_ ["frames = [\"x\"]\nbody-frame = \"y\"\n", "body-frame = \"x\"\n"] $ \keys -> do
          let src = horizontal (xyz <> "[masters.a]\n" <> keys)
          errors src @?= [(DiagnosticCode "G03318", offsetOf src ("body-frame = " :: Text) + T.length "body-frame = ")],
      testCase "root ADR 0530 I7: a body-frame in the frames a master page takes over is no error" $
        codes (horizontal (xyz <> "[masters.a]\nframes = [\"x\"]\n[masters.b]\nbased-on = \"a\"\nbody-frame = \"x\"\n")) @?= [],
      testCase "root ADR 0530 I7: a master frame of a path is G03320 alone" $
        codes (horizontal "[frames.x]\npath = \"M 0 0 L 300 0 L 300 400 L 0 400 Z\"\nunit = \"pt\"\n[masters.a]\nframes = [\"x\"]\nbody-frame = \"x\"\n") @?= [DiagnosticCode "G03320"],
      testCase "root ADR 0530 I7: a master frame of another measure than the type area is G03321 alone" $
        forM_ [299, 301, 150] $ \w ->
          codes (horizontal (frame "x" w 474 "" <> "[masters.a]\nframes = [\"x\"]\nbody-frame = \"x\"\n")) @?= [DiagnosticCode "G03321"],
      testCase "root ADR 0530 I7: in vertical writing the measure of a master frame is its height" $ do
        codes (vertical (frame "x" 200 300 "" <> "[masters.a]\nframes = [\"x\"]\nbody-frame = \"x\"\n")) @?= []
        codes (vertical (frame "x" 300 200 "" <> "[masters.a]\nframes = [\"x\"]\nbody-frame = \"x\"\n")) @?= [DiagnosticCode "G03321"],
      testCase "root ADR 0530 I7: a master frame with text is G03322 alone" $
        codes (horizontal (frame "x" 300 474 "text = \"文\"\n" <> "[masters.a]\nframes = [\"x\"]\nbody-frame = \"x\"\n")) @?= [DiagnosticCode "G03322"],
      testCase "root ADR 0530 I7: a master frame shorter across the lines than the font size is G03323 alone" $ do
        codes (horizontal (frame "x" 300 9 "" <> "[masters.a]\nframes = [\"x\"]\nbody-frame = \"x\"\n")) @?= [DiagnosticCode "G03323"]
        codes (horizontal (frame "x" 300 10 "" <> "[masters.a]\nframes = [\"x\"]\nbody-frame = \"x\"\n")) @?= [],
      testCase "root ADR 0530 I7: two master pages with a wrong master frame are reported once each" $
        codes (horizontal (frame "x" 300 474 "text = \"文\"\n" <> "[masters.a]\nframes = [\"x\"]\nbody-frame = \"x\"\n[masters.b]\nframes = [\"x\"]\nbody-frame = \"x\"\n")) @?= replicate 2 (DiagnosticCode "G03322"),
      testCase "root ADR 0530 I7: a name in the frames of a parent that [frames] does not have is G03289 once, not again for its child" $
        codes (horizontal "[masters.a]\nframes = [\"missing\"]\n[masters.b]\nbased-on = \"a\"\n") @?= [DiagnosticCode "G03289"],
      testCase "root_adr0714_i1_i3_rounding: 175mm matches 25 characters of 28Q (9sp rounding difference)" $ do
        let style w = "[page]\nsize = \"A4\"\nwriting-mode = \"horizontal\"\n[page.grid]\nfont-size = \"28Q\"\ncharacters = 25\nlines = 20\nline-pitch = \"8mm\"\nposition = { top = \"20mm\", gutter = \"25mm\" }\n[frames.x]\nx = \"0mm\"\ny = \"0mm\"\nwidth = \"" <> w <> "\"\nheight = \"100mm\"\n[masters.a]\nframes = [\"x\"]\nbody-frame = \"x\"\n"
        codes (style "175mm") @?= []
        codes (style "174mm") @?= [DiagnosticCode "G03321"],
      testCase "root_adr0714_i2_threshold: differences below 1858sp pass and 1858sp or more emit G03321" $ do
        -- 300pt = 19660800sp; 1857sp = 1857/65536 pt, 1858sp = 1858/65536 pt
        codes (horizontal "[frames.x]\nx = \"0pt\"\ny = \"0pt\"\nwidth = \"300.0283355712890625pt\"\nheight = \"474pt\"\n[masters.a]\nframes = [\"x\"]\nbody-frame = \"x\"\n") @?= []
        codes (horizontal "[frames.x]\nx = \"0pt\"\ny = \"0pt\"\nwidth = \"300.028350830078125pt\"\nheight = \"474pt\"\n[masters.a]\nframes = [\"x\"]\nbody-frame = \"x\"\n") @?= [DiagnosticCode "G03321"]
    ]
