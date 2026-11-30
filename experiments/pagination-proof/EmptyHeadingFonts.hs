-- Probe whether a heading without a line reaches the flow (root ADR 0352,
-- PlacedEvents.Event.WellFormed). Inputs the parser or evaluator rejects
-- print their diagnostics; the others must compose at least one line.
{-# LANGUAGE GHC2021 #-}
{-# LANGUAGE LambdaCase #-}
{-# LANGUAGE OverloadedStrings #-}

module Main where

import Control.Monad (forM_, when)
import Data.Map.Strict qualified as Map
import Data.Text qualified as T
import Data.Text.IO qualified as TIO
import Golem.Evaluate
import Golem.Layout.Paginate (FlowAt (..), LineBox (..))
import Golem.LayoutSpec (pageGeometry)
import Golem.Project (Manifest (..), Project (..), ProjectFailure (..))
import Golem.Project.Files (diskFiles)
import Golem.Syntax
import Golem.Typeset.Flow qualified as F
import Golem.Typeset.FontProvider (golemFontProvider)
import Golem.Typeset.Fonts (FontProvider (..), PdfInput (..))
import System.Directory (copyFile)
import System.FilePath ((</>))
import System.IO.Temp (withSystemTempDirectory)

inputs :: [(String, T.Text)]
inputs =
  [ ("empty", "前文。\n\n#\n\n後文。\n"),
    ("space-only", "前文。\n\n# \n\n後文。\n"),
    ("comment-only", "前文。\n\n# % コメント\n\n後文。\n"),
    ("empty-expr", "前文。\n\n# [= \"\"]\n\n後文。\n"),
    ("zwsp", "前文。\n\n# \x200B\n\n後文。\n"),
    ("zwj", "前文。\n\n# \x200D\n\n後文。\n"),
    ("empty-ruby", "前文。\n\n# [ruby : ]\n\n後文。\n"),
    ("level2-empty", "前文。\n\n##\n\n後文。\n")
  ]

main :: IO ()
main = forM_ inputs $ \(name, source) -> withSystemTempDirectory "golem-empty-heading" $ \tmp -> do
  TIO.writeFile (tmp </> "manifest.toml") "chapters = [\"a.gm\"]\n[metadata]\nid = \"urn:uuid:03520000-0000-4000-8000-000000000001\"\ntitle = \"probe\"\nlanguage = \"ja\"\ndate = 2026-12-01\n[[metadata.creators]]\nname = \"Fixture\"\nrole = \"author\"\n[source]\nparagraph-separator = \"blank-line\"\n[targets.pdf]\n"
  TIO.writeFile (tmp </> "style.toml") "[page]\nsize = \"A5\"\nbinding = \"left\"\nwriting-mode = \"horizontal\"\n[page.grid]\nfont-size = \"10pt\"\ncharacters = 20\nlines = 20\nline-pitch = \"15pt\"\ncolumns = 1\nposition = { top = \"18mm\", gutter = \"20mm\" }\n[fonts.body]\nja = \"NotoSerifJP-Regular.otf\"\n"
  TIO.writeFile (tmp </> "a.gm") source
  copyFile "modules/golem-driver/test/fixtures/kanikosen/fonts/NotoSerifJP-Regular.otf" (tmp </> "NotoSerifJP-Regular.otf")
  evaluateProject Dev tmp >>= \case
    Left e -> putStrLn (name <> ": evaluation failed " <> show (map show (pfDiagnostics e)))
    Right e -> case (evBook e, pageGeometry (FileId 0) False (evStyle e)) of
      (Just book, Right geom) -> do
        fonts <- loadFonts golemFontProvider (diskFiles tmp) (evStyleFile e) (evStyle e) [] >>= either (error . show) pure
        let inp = PdfInput (diskFiles tmp) (evProject e) (evStyle e) book False [] Map.empty Nothing (localStylesOf e) Map.empty (evStyleFile e) Map.empty (projectVarTexts (manifestVars (projectManifest (evProject e)))) (evStyleText e)
        built <- F.buildFlow inp geom fonts Map.empty Nothing (F.Assumed Map.empty Map.empty Map.empty Map.empty)
        let cu = F.bComposed built
            headings = [(i, maybe (-1) (length . F.cLines) (Map.lookup i (F.cuSingles cu))) | (i, u) <- F.bUnits built, F.UHeading {} <- [F.uKind u]]
            flowHeads = [map lbId ls | FHeading {fhLines = ls} <- F.bFlow built]
        when (any ((< 1) . snd) headings || any null flowHeads) (error (name <> ": a heading without a line"))
        putStrLn (name <> ": diagnostics " <> show (length (evDiagnostics e)) <> " " <> show (map show (evDiagnostics e)) <> "; build errors " <> show (map show (F.bErrors built)) <> "; heading units (index, lines) " <> show headings <> "; FHeading ids " <> show flowHeads)
      (_, Left diagnostics) -> putStrLn (name <> ": geometry " <> show diagnostics)
      (Nothing, _) -> putStrLn (name <> ": no book; diagnostics " <> show (map show (evDiagnostics e)))
