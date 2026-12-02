{-# LANGUAGE GHC2021 #-}
{-# LANGUAGE LambdaCase #-}
{-# LANGUAGE OverloadedStrings #-}

-- Root ADR 0352: the ids the breaker of causalFreeFlow's parts gives a re-broken paragraph; see check-built-first-ids.sh.
module Main where

import Control.Monad (forM, unless)
import Data.Map.Strict qualified as Map
import Data.Text qualified as T
import Data.Text.IO qualified as TIO
import Golem.Evaluate
import Golem.Layout.Paginate (LineBox (..))
import Golem.LayoutSpec (pageGeometry)
import Golem.Project (Manifest (..), Project (..), ProjectFailure (..))
import Golem.Project.Files (diskFiles)
import Golem.Syntax
import Golem.Typeset.Flow.Build qualified as F
import Golem.Typeset.Flow.Figures qualified as F
import Golem.Typeset.Flow.Frames qualified as F
import Golem.Typeset.Flow.Types qualified as F
import Golem.Typeset.FontProvider (golemFontProvider)
import Golem.Typeset.Fonts (FontProvider (..), PdfInput (..))
import System.Directory (copyFile)
import System.FilePath ((</>))
import System.IO.Temp (withSystemTempDirectory)

-- | The lines of `parts` that `PartsFirstIds.engineBreaker` copies, each once in Flow.hs.
breakerLines :: [T.Text]
breakerLines =
  [ "              firstId = bUnitFirsts updated Map.! index + countBefore",
    "              (rows, _) = numberedLines fe firstId unit tailComposed (tailIndents !!)",
    "              updated = rebuild ((bComposed current) {cuBesides = Map.adjust (\\(_, offset) -> (combined, offset)) index (cuBesides (bComposed current))})"
  ]

main :: IO ()
main = do
  flowText <- TIO.readFile "modules/golem-typeset/src/Golem/Typeset/Flow/Build.hs"
  let missing = [l | l <- breakerLines, length (filter (== l) (T.lines flowText)) /= 1]
  unless (null missing) (error ("the breaker of parts is not the one PartsFirstIds copies: " <> show missing))
  withSystemTempDirectory "golem-parts-first-ids" $ \tmp -> do
    TIO.writeFile (tmp </> "manifest.toml") "chapters = [\"a.gm\"]\n[metadata]\nid = \"urn:uuid:03520000-0000-4000-8000-000000000001\"\ntitle = \"0352 numbering fixture\"\nlanguage = \"ja\"\ndate = 2026-12-01\n[[metadata.creators]]\nname = \"Fixture\"\nrole = \"author\"\n[source]\nparagraph-separator = \"blank-line\"\n[targets.pdf]\n"
    TIO.writeFile (tmp </> "style.toml") "[page]\nsize = \"A5\"\nbinding = \"left\"\nwriting-mode = \"horizontal\"\n[page.grid]\nfont-size = \"10pt\"\ncharacters = 12\nlines = 30\nline-pitch = \"15pt\"\ncolumns = 1\nalignment = \"free\"\nposition = { top = \"18mm\", gutter = \"20mm\" }\n[fonts.body]\nja = \"NotoSerifJP-Regular.otf\"\n"
    TIO.writeFile (tmp </> "a.gm") ("前文です。\n\n@nonumber\n@figure tiny.jpg alt=\"fixture\" wrap=start width=3zw\n\n" <> T.replicate 25 "あ" <> "\n\n" <> T.replicate 13 "い" <> "\n\n" <> T.replicate 40 "え" <> "\n\n@nonumber\n@figure tiny.jpg alt=\"second\" wrap=start width=3zw\n\n" <> T.replicate 5 "う" <> "\n\n後の本文です。\n")
    copyFile "modules/golem-driver/test/fixtures/kanikosen/fonts/NotoSerifJP-Regular.otf" (tmp </> "NotoSerifJP-Regular.otf")
    copyFile "modules/golem-pdf/test/fixtures/tiny.jpg" (tmp </> "tiny.jpg")
    evaluateProject Dev tmp >>= \case
      Left e -> error (show (pfDiagnostics e))
      Right e -> case (evBook e, pageGeometry (FileId 0) False (evStyle e)) of
        (Just book, Right geom) -> do
          fonts <- loadFonts golemFontProvider (diskFiles tmp) (evStyleFile e) (evStyle e) [] >>= either (error . show) pure
          let inp = PdfInput (diskFiles tmp) (evProject e) (evStyle e) book False [] Map.empty Nothing (localStylesOf e) Map.empty (evStyleFile e) Map.empty (projectVarTexts (manifestVars (projectManifest (evProject e)))) (evStyleText e)
              assumed = F.Assumed Map.empty Map.empty Map.empty Map.empty
          images <- Map.mapMaybe (either (const Nothing) Just) <$> F.loadFigures inp
          built <- F.buildFlow inp geom fonts images Nothing assumed
          let cu = F.bComposed built
              fe = F.bFlowEnv built
          unless (null (F.bErrors built)) (error (show (F.bErrors built)))
          let initial = F.bUnitFirsts built
              jobs = Map.toList (F.cuBesides cu)
          unless (length jobs >= 3 && Map.size (F.cuFigures cu) == 2) (error ("fixture must contain two figures and at least three owned paragraphs: " <> show (map fst jobs)))
          checks <- forM jobs $ \(j, (old, off)) -> do
            let oldLines = F.cLines old
                owners = [i | i <- Map.keys (F.cuFigures cu), j `elem` F.besideParagraphs (F.cuUnits cu) (F.cuBesides cu) i]
                -- PartsFirstIds.besideFirst: the owner's first id plus one, then the rows of the paragraphs before
                base = case owners of
                  [owner] ->
                    let prefix = takeWhile (/= j) (F.besideParagraphs (F.cuUnits cu) (F.cuBesides cu) owner)
                     in initial Map.! owner + 1 + sum [length (F.cLines c) | k <- prefix, let (c, _) = F.cuBesides cu Map.! k]
                  _ -> error "owned paragraph must have exactly one owner"
            unless (Map.lookup j initial == Just base) (error ("first id " <> show (j, base, Map.lookup j initial)))
            forM [(c, n) | c <- [0 .. min 3 (length oldLines)], n <- [0, 1, 2, 5, 9]] $ \(c, n) -> do
              -- a retry: c committed lines, then the paragraph composed again into n lines
              let tailComposed = old {F.cLines = take n (cycle oldLines)}
                  combined = old {F.cLines = take c oldLines <> F.cLines tailComposed}
                  updated = F.numberComposedFlow inp geom fe (F.bUnits built) (F.bWidths built) (cu {F.cuBesides = Map.adjust (\(_, o) -> (combined, o)) j (F.cuBesides cu)})
                  firstId = F.bUnitFirsts updated Map.! j + c
                  (rows, _) = F.numberedLines fe firstId (F.cuUnits cu Map.! j) tailComposed (const 0)
                  expected = [base + c .. base + c + n - 1]
              unless (map lbId rows == expected) (error (show (j, c, n, map lbId rows, expected)))
              pure (off `seq` ())
          putStrLn ("root ADR 0352 I5: " <> show (sum (map length checks)) <> " re-broken paragraphs of " <> show (length jobs) <> " take the ids PartsFirstIds.engineBreaker gives them; the breaker lines of parts are the copied ones")
        _ -> error "fixture evaluation or geometry failed"
