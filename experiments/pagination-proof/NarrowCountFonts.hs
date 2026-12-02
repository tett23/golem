{-# LANGUAGE GHC2021 #-}
{-# LANGUAGE LambdaCase #-}
{-# LANGUAGE OverloadedStrings #-}

module Main where

import Control.Monad (forM, unless)
import Data.Map.Strict qualified as Map
import Data.Maybe (fromMaybe, isJust)
import Data.Text qualified as T
import Data.Text.IO qualified as TIO
import Golem.Evaluate
import Golem.Layout.FreeGeometry (intersects, rowExtent)
import Golem.Layout.Look (Look (..))
import Golem.Layout.Paginate (FlowAt (..))
import Golem.Layout.Wrap (Exclusion (..))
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

-- | `NarrowCount.gridCut`: the exclusion, or the end of a drop cap of a
-- paragraph that starts beside it, whichever is later.
gridCut :: Int -> [(Int, Maybe Int)] -> Int
gridCut ex paras =
  let starts = scanl (+) 0 (map fst paras)
   in maximum (ex : [at + n | ((_, Just n), at) <- zip paras starts, at < ex])

-- | `NarrowCount.freeCut`: the lines from the first while each is narrowed.
freeCut :: [Bool] -> Int
freeCut = length . takeWhile id

-- | A paragraph of the style `title` has a drop cap of `drop` lines.
-- `splitAt` takes at most all the lines, so the engine shows `min cut total`.
manuscript :: (Int, [(Int, Bool)]) -> T.Text
manuscript (width, paras) =
  "前文です。\n\n@nonumber\n@figure tiny.jpg alt=\"fixture\" wrap=start width=" <> T.pack (show width) <> "zw\n\n"
    <> T.intercalate "\n\n" [(if dropped then "@style title\n" else "") <> T.replicate n "あ" | (n, dropped) <- paras]
    <> "\n\n後の段落です。\n"

main :: IO ()
main = do
  writing <- maybe "horizontal" T.pack <$> lookupEnv "NARROW_WRITING"
  alignment <- maybe "free" T.pack <$> lookupEnv "NARROW_ALIGNMENT"
  let shapes = [[(5, False)], [(25, False)], [(25, True)], [(5, False), (40, True)], [(13, True), (13, False), (13, True)], [(60, False), (5, True)]]
      cases = [(width, drop', shape) | width <- [3, 6 :: Int], drop' <- [2, 4 :: Int], shape <- shapes]
  results <- forM cases $ \(width, drop', shape) -> withSystemTempDirectory "golem-narrow-count" $ \tmp -> do
    TIO.writeFile (tmp </> "manifest.toml") "chapters = [\"a.gm\"]\n[metadata]\nid = \"urn:uuid:03520000-0000-4000-8000-000000000001\"\ntitle = \"0352 numbering fixture\"\nlanguage = \"ja\"\ndate = 2026-12-01\n[[metadata.creators]]\nname = \"Fixture\"\nrole = \"author\"\n[source]\nparagraph-separator = \"blank-line\"\n[targets.pdf]\n"
    TIO.writeFile (tmp </> "style.toml") $ T.replace "binding = \"left\"" (if writing == "vertical" then "binding = \"right\"" else "binding = \"left\"") $ T.replace "writing-mode = \"horizontal\"" ("writing-mode = \"" <> writing <> "\"") $ T.replace "alignment = \"free\"" ("alignment = \"" <> alignment <> "\"") "[page]\nsize = \"A5\"\nbinding = \"left\"\nwriting-mode = \"horizontal\"\n[page.grid]\nfont-size = \"10pt\"\ncharacters = 20\nlines = 20\nline-pitch = \"15pt\"\ncolumns = 1\nalignment = \"free\"\nposition = { top = \"18mm\", gutter = \"20mm\" }\n[fonts.body]\nja = \"NotoSerifJP-Regular.otf\"\n"
    TIO.appendFile (tmp </> "style.toml") ("[paragraph-styles.title]\ndrop-lines = " <> T.pack (show drop') <> "\n")
    TIO.writeFile (tmp </> "a.gm") (manuscript (width, shape))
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
          let cu = F.bComposed built
              fe = F.bFlowEnv built
              unitAt = F.cuUnits cu
              pagePitch = pgLinePitch geom
              free = alignment == "free"
              unitPitch j = fromMaybe pagePitch (F.unitParaStyle (unitAt Map.! j) >>= resolvedParagraphPitch (F.uStyle (unitAt Map.! j)))
              figures = [(i, pf, ex) | (i, (pf, [], _, _)) <- Map.toList (F.cuFigures cu), Just ex <- [F.pfExclusion pf]]
              cutOf = \case
                (i, pf, ex) ->
                  let rows = F.besideRows fe cu i
                      narrowed = [intersects (rowExtent (distance + fromIntegral k * unitPitch j) (unitPitch j) (lkSize (F.uLook (unitAt Map.! j)))) (0, F.pfExclusionLength pf) | (j, c, _, distance, _) <- rows, k <- [0 .. length (F.cLines c) - 1]]
                      paras = [(length (F.cLines c), fst <$> F.cDropInset c) | (_, c, _, _, _) <- rows]
                   in (if free then freeCut narrowed else gridCut (exLines ex) paras, paras)
          unless (null (F.bErrors built)) (error (show (F.bErrors built)))
          let final = foldl (F.numberUnit fe cu) (F.Numbered 0 [] Map.empty Map.empty Map.empty [] Map.empty Map.empty Map.empty Map.empty Map.empty Map.empty Map.empty) (F.bUnits built)
          let actual = [length bs | FWrapped {fwBeside = bs} <- F.nuFlow final]
              expected = map cutOf figures
          unless (length figures == 1 && actual == [min cut (sum (map fst paras)) | (cut, paras) <- expected]) (error (show ((width, drop', shape), actual, expected)))
          pure (map fst expected, any (\(_, ps) -> any (isJust . snd) ps) expected, [() | (_, _, ex) <- figures, any (\(c, ps) -> c > exLines ex && c <= sum (map fst ps)) expected])
        (_, Left diagnostics) -> error (show diagnostics)
        (Nothing, _) -> error "fixture has no book"
  let drops = or [d | (_, d, _) <- results]
      beyond = sum [length b | (_, _, b) <- results]
  unless drops (error "no beside paragraph took its drop cap")
  putStrLn ("root ADR 0352 I5: narrowCount " <> T.unpack writing <> "/" <> T.unpack alignment <> " = " <> show (length results) <> " manuscripts; cuts " <> show (concat [c | (c, _, _) <- results]) <> "; drop caps extending the cut past the exclusion " <> show beyond)
