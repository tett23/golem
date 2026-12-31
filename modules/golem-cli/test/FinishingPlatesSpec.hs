-- | golem preflight on a book with a foil plate (root ADR 0838): the exit codes and the diagnostics.
module FinishingPlatesSpec (finishingPlatesTests) where

import Control.Monad (forM_)
import Data.ByteString qualified as BS
import Data.List (isInfixOf)
import Data.Text (Text)
import Data.Text.Encoding qualified as TE
import Golem.TestSupport.Manifest (TestManifest (..), manifestToml, testManifest)
import System.Directory (createDirectoryIfMissing)
import System.Exit (ExitCode (..))
import System.FilePath (takeDirectory, (</>))
import System.IO.Temp (withSystemTempDirectory)
import System.Process (CreateProcess (..), proc, readCreateProcessWithExitCode)
import Test.Tasty
import Test.Tasty.HUnit

finishingPlatesTests :: TestTree
finishingPlatesTests =
  testGroup
    "a foil plate (root ADR 0838)"
    [ testCase "root ADR 0838 A1: a foil over a photo that knocks it out ends in an error, and one that overprints does not" $
        forM_ [(False, ExitFailure 1), (True, ExitSuccess)] $ \(overprint, expected) ->
          preflight overprint "based-on = \"basic\"\n[pdf-x]\nseverity = \"off\"\n" (photo <> "[color foil: 本文の文字。]\n") $ \(code, err) -> do
            assertEqual err expected code
            assertEqual err (not overprint) ("error[G09118]" `isInfixOf` err)
            assertBool err (not (any (`isInfixOf` err) ["G09119", "G09120", "G09121", "G09122"])),
      testCase "root ADR 0838 I3: a photo over a line of foil is an error, and the line alone is not" $
        forM_ [("本文の文字。\n\n" <> foilLine, False), (photo <> foilLine <> "\n本文の文字。\n", True)] $ \(manuscript, covered) ->
          preflight True "based-on = \"basic\"\n[pdf-x]\nseverity = \"off\"\n" manuscript $ \(code, err) -> do
            assertEqual err (if covered then ExitFailure 1 else ExitSuccess) code
            assertEqual err covered ("error[G09120]" `isInfixOf` err),
      testCase "root ADR 0838 A2: with the values of the printer, a foil 2 mm inside the trim is warned of, and one 3 mm inside is not" $ do
        let rules = "based-on = \"none\"\n[finishing-limits]\nseverity = \"warning\"\nroles = [{ role = \"foil\", min-line = \"0.5mm\", edge-clearance = \"3mm\", fold-clearance = \"5mm\" }]\n"
        -- a line 1 mm wide: its edge is 0.5 mm nearer than its path
        forM_ [("2.5", True), ("3.5", False)] $ \(x, warned) ->
          preflight True rules ("@style edge\n@path d=\"M " <> x <> " 60 L " <> x <> " 100\" unit=mm\n\n本文の文字。\n") $ \(code, err) -> do
            assertEqual err ExitSuccess code
            assertEqual err warned ("warning[G09121]" `isInfixOf` err)
            assertEqual err warned ("用途 foil、2.00mm、3.00mm 未満" `isInfixOf` err)
            assertBool err (not ("G09122" `isInfixOf` err)),
      testCase "root ADR 0838 I4: without the values of the printer, a notice names them" $
        preflight True "based-on = \"none\"\n[finishing-limits]\nseverity = \"warning\"\n" "[color foil: 本文の文字。]\n" $ \(code, err) -> do
          assertEqual err ExitSuccess code
          assertBool err ("notice[G09122]" `isInfixOf` err)
          assertBool err ("foil（min-line、edge-clearance）" `isInfixOf` err)
    ]
  where
    photo = "@frame photo\n  @figure photo.png alt=写真\n\n"
    foilLine = "@style edge\n@path d=\"M 20 40 L 60 40\" unit=mm\n"

-- | golem preflight on a book with a manuscript and its rules, whose foil overprints or not: the exit code and stderr.
preflight :: Bool -> Text -> Text -> ((ExitCode, String) -> IO a) -> IO a
preflight overprint rules manuscript act = withSystemTempDirectory "golem-finishing" $ \root -> do
  let write p c = createDirectoryIfMissing True (takeDirectory (root </> p)) >> BS.writeFile (root </> p) c
      flag = if overprint then "true" else "false"
      style =
        "[page]\nsize = \"A5\"\nbinding = \"left\"\nwriting-mode = \"horizontal\"\n\n[page.grid]\nfont-size = \"10pt\"\ncharacters = 30\nlines = 30\nline-pitch = \"15pt\"\nposition = { top = \"18mm\", gutter = \"20mm\" }\n\n"
          <> "[fonts.body]\nlatin = \"fonts/latin.otf\"\nja = \"fonts/ja.otf\"\n\n"
          <> "[[plate]]\nname = \"P foil\"\nrole = \"foil\"\ncmyk = [65535, 65535, 65535, 65535]\n\n"
          <> ("[color.swatches.foil]\nplates = { \"P foil\" = 65535 }\noverprint-fill = " <> flag <> "\noverprint-stroke = " <> flag <> "\n\n")
          <> "[line-styles.edge]\nweight = \"1mm\"\ncolor = \"foil\"\n\n"
          <> "[frames.photo]\nx = \"10mm\"\ny = \"10mm\"\nwidth = \"100mm\"\nheight = \"100mm\"\nfit = \"fit-content\"\n"
  BS.readFile "../golem-font/test/fonts/SourceSansPro-Regular.otf" >>= write "fonts/latin.otf"
  BS.readFile "../golem-font/test/fonts/SourceHanSans-Regular_subset.otf" >>= write "fonts/ja.otf"
  BS.readFile "../golem-driver/test/fixtures/figure-plates/images/gray.png" >>= write "photo.png"
  write "manifest.toml" (TE.encodeUtf8 (manifestToml testManifest {tmTargets = ["pdf"], tmChapters = ["chapters/01.gm"]}))
  write "style.toml" (TE.encodeUtf8 style)
  write "preflight.toml" (TE.encodeUtf8 rules)
  write "chapters/01.gm" (TE.encodeUtf8 ("# 章\n\n" <> manuscript))
  (code, _, err) <- readCreateProcessWithExitCode (proc "golem" ["preflight"]) {cwd = Just root} ""
  act (code, err)
