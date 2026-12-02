{-# LANGUAGE GHC2021 #-}
{-# LANGUAGE LambdaCase #-}
{-# LANGUAGE OverloadedStrings #-}

module Main where

import Control.Monad (forM, unless)
import Data.Map.Strict qualified as Map
import Data.Ratio (denominator, numerator)
import Data.Text qualified as T
import Data.Text.IO qualified as TIO
import Golem.Evaluate
import Golem.Layout.Wrap (Exclusion (..))
import Golem.Length (Sp (..))
import Golem.LayoutSpec (PageGeometry (..), pageGeometry)
import Golem.Project (Manifest (..), Project (..), ProjectFailure (..))
import Golem.Project.Files (diskFiles)
import Golem.Project.Style.Types (Style (..), dimToSp)
import Golem.Syntax
import Golem.Typeset.Flow.Build qualified as F
import Golem.Typeset.Flow.Figures qualified as F
import Golem.Typeset.Flow.Types qualified as F
import Golem.Typeset.FontProvider (golemFontProvider)
import Golem.Typeset.Fonts (FontProvider (..), PdfInput (..))
import System.Directory (copyFile)
import System.Environment (lookupEnv)
import System.FilePath ((</>))
import System.IO.Temp (withSystemTempDirectory)

-- | `FigureDepth`: across, the image's grid lines, the depth and the
-- exclusion length, and `ExclusionGeometry.areaLines`, on integer sp.
areaLines :: Integer -> Integer -> Integer
areaLines pitch len = (len + pitch - 1) `div` pitch

model :: Integer -> Integer -> Integer -> Integer -> Integer -> Integer -> Integer -> Integer -> (Integer, Integer, Integer, Integer)
model along num den pitch n cp cs gap =
  let across = along * num `div` den
      m = areaLines pitch across
      depth = if n == 0 then across else m * pitch + (n - 1) * cp + cs
      len = depth + gap
   in (across, m, len, areaLines pitch len)

manuscript :: (FilePath, Int, Int) -> T.Text
manuscript (image, width, caption) =
  "前文です。\n\n@nonumber\n@figure " <> T.pack image <> " alt=\"fixture\" wrap=start width=" <> T.pack (show width) <> "zw\n"
    <> (if caption == 0 then "" else "  " <> T.replicate caption "図" <> "\n")
    <> "\n" <> T.replicate 120 "あ" <> "\n"

main :: IO ()
main = do
  writing <- maybe "horizontal" T.pack <$> lookupEnv "FIGURE_DEPTH_WRITING"
  alignment <- maybe "free" T.pack <$> lookupEnv "FIGURE_DEPTH_ALIGNMENT"
  let images = [("tiny.jpg", "modules/golem-pdf/test/fixtures/tiny.jpg"), ("photo.jpg", "modules/golem-driver/test/fixtures/figures/images/photo.jpg"), ("type-case.png", "modules/golem-driver/test/fixtures/complex-vertical/images/type-case.png")]
      cases = [(name, source, width, caption, gap) | (name, source) <- images, width <- [3, 5, 8 :: Int], caption <- [0, 4, 30 :: Int], gap <- ["1zw", "3mm" :: T.Text]]
  results <- forM cases $ \(name, source, width, caption, gap) -> withSystemTempDirectory "golem-figure-depth" $ \tmp -> do
    TIO.writeFile (tmp </> "manifest.toml") "chapters = [\"a.gm\"]\n[metadata]\nid = \"urn:uuid:03520000-0000-4000-8000-000000000001\"\ntitle = \"0352 numbering fixture\"\nlanguage = \"ja\"\ndate = 2026-12-01\n[[metadata.creators]]\nname = \"Fixture\"\nrole = \"author\"\n[source]\nparagraph-separator = \"blank-line\"\n[targets.pdf]\n"
    TIO.writeFile (tmp </> "style.toml") $ T.replace "lines = 30" (if writing == "vertical" then "lines = 20" else "lines = 30") $ T.replace "binding = \"left\"" (if writing == "vertical" then "binding = \"right\"" else "binding = \"left\"") $ T.replace "writing-mode = \"horizontal\"" ("writing-mode = \"" <> writing <> "\"") $ T.replace "alignment = \"free\"" ("alignment = \"" <> alignment <> "\"") "[page]\nsize = \"A5\"\nbinding = \"left\"\nwriting-mode = \"horizontal\"\n[page.grid]\nfont-size = \"10pt\"\ncharacters = 20\nlines = 30\nline-pitch = \"15pt\"\ncolumns = 1\nalignment = \"free\"\nposition = { top = \"18mm\", gutter = \"20mm\" }\n[fonts.body]\nja = \"NotoSerifJP-Regular.otf\"\n"
    TIO.appendFile (tmp </> "style.toml") ("[fonts.caption]\nja = \"NotoSerifJP-Regular.otf\"\n[paragraph-styles.caption]\nfont = \"caption\"\nsize = \"8pt\"\n[figures]\nwrap-gap = \"" <> gap <> "\"\n")
    TIO.writeFile (tmp </> "a.gm") (manuscript (name, width, caption))
    copyFile "modules/golem-driver/test/fixtures/kanikosen/fonts/NotoSerifJP-Regular.otf" (tmp </> "NotoSerifJP-Regular.otf")
    copyFile source (tmp </> name)
    evaluateProject Dev tmp >>= \case
      Left e -> error (show (pfDiagnostics e))
      Right e -> case (evBook e, pageGeometry (FileId 0) False (evStyle e)) of
        (Just book, Right geom) -> do
          fonts <- loadFonts golemFontProvider (diskFiles tmp) (evStyleFile e) (evStyle e) [] >>= either (error . show) pure
          let inp = PdfInput (diskFiles tmp) (evProject e) (evStyle e) book False [] Map.empty Nothing (localStylesOf e) Map.empty (evStyleFile e) Map.empty (projectVarTexts (manifestVars (projectManifest (evProject e)))) (evStyleText e)
          images' <- Map.mapMaybe (either (const Nothing) Just) <$> F.loadFigures inp
          built <- F.buildFlow inp geom fonts images' Nothing (F.Assumed Map.empty Map.empty Map.empty Map.empty)
          let cu = F.bComposed built
              fs = pgFontSize geom
          case [(pf, errs) | (pf, errs, _, _) <- Map.elems (F.cuFigures cu)] of
            [(pf, errs)] -> case F.pfExclusion pf of
              Just ex -> do
                let (w, h) = F.figureProportions (F.pfContent pf)
                    ratio = if pgVertical geom then w / h else h / w
                    expected = model (unSp (F.pfAlong pf)) (numerator ratio) (denominator ratio) (unSp (pgLinePitch geom)) (fromIntegral (F.partRows (F.pfCaption pf))) (unSp (F.pfCaptionPitch pf)) (unSp (F.pfCaptionSize pf)) (unSp (dimToSp fs (stWrapGap (evStyle e))))
                    actual = (unSp (F.pfAcross pf), fromIntegral (F.pfImageLines pf), unSp (F.pfExclusionLength pf), fromIntegral (exLines ex))
                unless (expected == actual) (error (show ((name, width, caption, gap), expected, actual)))
                pure (Just (F.partRows (F.pfCaption pf), null errs))
              Nothing -> error "the figure does not wrap"
            _ -> error "one figure expected"
        (_, Left diagnostics) -> error (show diagnostics)
        (Nothing, _) -> error "fixture has no book"
  let rows = [r | Just (r, _) <- results]
  unless (elem 0 rows && any (> 1) rows) (error ("captions of no and several rows are needed: " <> show rows))
  putStrLn ("root ADR 0352 I5: figure depth " <> T.unpack writing <> "/" <> T.unpack alignment <> " = " <> show (length results) <> " figures; across, image lines, exclusion length and lines follow FigureDepth; caption rows " <> show rows <> "; with errors " <> show (length [() | Just (_, False) <- results]))
