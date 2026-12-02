{-# LANGUAGE GHC2021 #-}
{-# LANGUAGE LambdaCase #-}
{-# LANGUAGE OverloadedStrings #-}

module Main where

import Control.Monad (forM, unless)
import Data.Map.Strict qualified as Map
import Data.Maybe (fromMaybe)
import Data.Text qualified as T
import Data.Text.IO qualified as TIO
import Golem.Evaluate
import Golem.Layout.FreeGeometry qualified as G
import Golem.Layout.Look (Look (..))
import Golem.Layout.Paginate (FlowAt (..))
import Golem.Layout.Wrap (Exclusion (..))
import Golem.Length (Sp (..))
import Golem.LayoutSpec (PageGeometry (..), pageGeometry)
import Golem.Project (Manifest (..), Project (..), ProjectFailure (..))
import Golem.Project.Files (diskFiles)
import Golem.Project.Style.Types (resolvedParagraphPitch)
import Golem.Syntax
import Golem.Typeset.Flow.Build qualified as F
import Golem.Typeset.Flow.Figures qualified as F
import Golem.Typeset.Flow.Frames qualified as F
import Golem.Typeset.Flow.Types qualified as F
import Golem.Typeset.Flow.Units qualified as F
import Golem.Typeset.FontProvider (golemFontProvider)
import Golem.Typeset.Fonts (FontProvider (..), PdfInput (..))
import System.Directory (copyFile)
import System.Environment (lookupEnv)
import System.FilePath ((</>))
import System.IO.Temp (withSystemTempDirectory)

-- | `ExclusionGeometry.areaLines`: the grid lines of the exclusion, rounding up.
areaLines :: Integer -> Integer -> Integer
areaLines pitch len = (len + pitch - 1) `div` pitch

-- | `ExclusionGeometry.faceOffset`, `rowExtent` and `intersects` on integer sp.
faceOffset :: Integer -> Integer -> Integer
faceOffset pitch face = pitch `div` 2 - face `div` 2

rowExtent :: Integer -> Integer -> Integer -> (Integer, Integer)
rowExtent start pitch face = (start + min 0 (faceOffset pitch face), start + max pitch (faceOffset pitch face + face))

intersects :: (Integer, Integer) -> (Integer, Integer) -> Bool
intersects (a, b) (c, d) = max a c < min b d

-- | `ExclusionGeometry.flags`: the paragraphs one after the other, each
-- (lines, pitch, face, gap), from the top of the exclusion.
flags :: Integer -> Integer -> [(Int, Integer, Integer, Integer)] -> [Bool]
flags _ _ [] = []
flags len distance ((n, pitch, face, gap) : rest) =
  let start = distance + gap
   in [intersects (rowExtent (start + fromIntegral k * pitch) pitch face) (0, len) | k <- [0 .. n - 1]]
        <> flags len (start + fromIntegral n * pitch) rest

-- | A paragraph of the style `small` is set at 7pt on a pitch of 9pt.
manuscript :: (Int, [(Int, Bool)]) -> T.Text
manuscript (width, paras) =
  "前文です。\n\n@nonumber\n@figure tiny.jpg alt=\"fixture\" wrap=start width=" <> T.pack (show width) <> "zw\n\n"
    <> T.intercalate "\n\n" [(if small then "@style small\n" else "") <> T.replicate n "あ" | (n, small) <- paras]
    <> "\n\n後の段落です。\n"

main :: IO ()
main = do
  writing <- maybe "horizontal" T.pack <$> lookupEnv "EXCLUSION_WRITING"
  alignment <- maybe "free" T.pack <$> lookupEnv "EXCLUSION_ALIGNMENT"
  let shapes = [[(5, False)], [(25, False)], [(40, False), (5, False)], [(13, True), (13, False), (13, True)], [(60, True), (5, False)]]
      cases = [(width, shape) | width <- [2, 3, 5, 8 :: Int], shape <- shapes]
  results <- forM cases $ \fixture -> withSystemTempDirectory "golem-exclusion-geometry" $ \tmp -> do
    TIO.writeFile (tmp </> "manifest.toml") "chapters = [\"a.gm\"]\n[metadata]\nid = \"urn:uuid:03520000-0000-4000-8000-000000000001\"\ntitle = \"0352 numbering fixture\"\nlanguage = \"ja\"\ndate = 2026-12-01\n[[metadata.creators]]\nname = \"Fixture\"\nrole = \"author\"\n[source]\nparagraph-separator = \"blank-line\"\n[targets.pdf]\n"
    TIO.writeFile (tmp </> "style.toml") $ T.replace "binding = \"left\"" (if writing == "vertical" then "binding = \"right\"" else "binding = \"left\"") $ T.replace "writing-mode = \"horizontal\"" ("writing-mode = \"" <> writing <> "\"") $ T.replace "alignment = \"free\"" ("alignment = \"" <> alignment <> "\"") "[page]\nsize = \"A5\"\nbinding = \"left\"\nwriting-mode = \"horizontal\"\n[page.grid]\nfont-size = \"10pt\"\ncharacters = 20\nlines = 20\nline-pitch = \"15pt\"\ncolumns = 1\nalignment = \"free\"\nposition = { top = \"18mm\", gutter = \"20mm\" }\n[fonts.body]\nja = \"NotoSerifJP-Regular.otf\"\n"
    TIO.appendFile (tmp </> "style.toml") (if alignment == "free" then "[paragraph-styles.small]\nsize = \"7pt\"\nline-pitch = \"9pt\"\n" else "[paragraph-styles.small]\nsize = \"7pt\"\n")
    TIO.writeFile (tmp </> "a.gm") (manuscript fixture)
    copyFile "modules/golem-driver/test/fixtures/kanikosen/fonts/NotoSerifJP-Regular.otf" (tmp </> "NotoSerifJP-Regular.otf")
    copyFile "modules/golem-pdf/test/fixtures/tiny.jpg" (tmp </> "tiny.jpg")
    evaluateProject Dev tmp >>= \case
      Left e -> error (show (pfDiagnostics e))
      Right e -> case (evBook e, pageGeometry (FileId 0) False (evStyle e)) of
        (Just book, Right geom) -> do
          fonts <- loadFonts golemFontProvider (diskFiles tmp) (evStyleFile e) (evStyle e) [] >>= either (error . show) pure
          let inp = PdfInput (diskFiles tmp) (evProject e) (evStyle e) book False [] Map.empty Nothing (localStylesOf e) Map.empty (evStyleFile e) Map.empty (projectVarTexts (manifestVars (projectManifest (evProject e)))) (evStyleText e)
          images <- Map.mapMaybe (either (const Nothing) Just) <$> F.loadFigures inp
          built <- F.buildFlow inp geom fonts images Nothing (F.Assumed Map.empty Map.empty Map.empty Map.empty)
          unless (null (F.bErrors built)) (error (show (F.bErrors built)))
          let cu = F.bComposed built
              fe = F.bFlowEnv built
              unitAt = F.cuUnits cu
              pagePitch = pgLinePitch geom
              unitPitch j = fromMaybe pagePitch (F.unitParaStyle (unitAt Map.! j) >>= resolvedParagraphPitch (F.uStyle (unitAt Map.! j)))
              figures = [(i, pf, ex) | (i, (pf, [], _, _)) <- Map.toList (F.cuFigures cu), Just ex <- [F.pfExclusion pf]]
              final = foldl (F.numberUnit fe cu) (F.Numbered 0 [] Map.empty Map.empty Map.empty [] Map.empty Map.empty Map.empty Map.empty Map.empty Map.empty Map.empty) (F.bUnits built)
              cut = case [length bs | FWrapped {fwBeside = bs} <- F.nuFlow final] of
                [c] -> c
                _ -> error "one wrapped figure expected"
          case figures of
            [(i, pf, ex)] -> do
              let len = unSp (F.pfExclusionLength pf)
                  rows = F.besideRows fe cu i
                  -- the engine's own narrowing (Flow/Build.hs:1178) and exclusion lines
                  engine = [G.intersects (G.rowExtent (distance + fromIntegral k * unitPitch j) (unitPitch j) (lkSize (F.uLook (unitAt Map.! j)))) (0, F.pfExclusionLength pf) | (j, c, _, distance, _) <- rows, k <- [0 .. length (F.cLines c) - 1]]
                  -- the model from the lines, pitches, sizes and spaces of the paragraphs alone
                  model = flags len 0 [(length (F.cLines c), unSp (unitPitch j), unSp (lkSize (F.uLook (unitAt Map.! j))), unSp gap) | (j, c, _, _, gap) <- rows]
                  total = sum [length (F.cLines c) | (_, c, _, _, _) <- rows]
                  lines' = areaLines (unSp pagePitch) len
                  mono = and (zipWith (<=) (lowsOf rows) (drop 1 (lowsOf rows)))
                  lowsOf rs = concat [[unSp (distance + fromIntegral k * unitPitch j) + min 0 (faceOffset (unSp (unitPitch j)) (unSp (lkSize (F.uLook (unitAt Map.! j))))) | k <- [0 .. length (F.cLines c) - 1]] | (j, c, _, distance, _) <- rs]
              unless (fromIntegral (exLines ex) == lines' && model == engine && (alignment /= "free" || min (length (takeWhile id model)) total == cut) && mono && length (takeWhile id model) == length (filter id model)) (error (show (fixture, exLines ex, lines', model, engine, cut)))
              pure (exLines ex, length (filter id model), length model)
            _ -> error "one placed wrapped figure expected"
        (_, Left diagnostics) -> error (show diagnostics)
        (Nothing, _) -> error "fixture has no book"
  putStrLn ("root ADR 0352 I5: exclusion geometry " <> T.unpack writing <> "/" <> T.unpack alignment <> " = " <> show (length results) <> " manuscripts; exLines " <> show [l | (l, _, _) <- results] <> "; overlapping/all lines " <> show [(o, a) | (_, o, a) <- results])
