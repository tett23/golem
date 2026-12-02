{-# LANGUAGE GHC2021 #-}
{-# LANGUAGE LambdaCase #-}
{-# LANGUAGE OverloadedStrings #-}

module Main where

import Control.Monad (forM, unless)
import Data.Map.Strict qualified as Map
import Data.Maybe (isJust)
import Data.Ratio (denominator, numerator)
import Data.Text qualified as T
import Data.Text.IO qualified as TIO
import Golem.Doc.FigureWidth (FigureWidth (..), parseFigureWidth)
import Golem.Evaluate
import Golem.Length (Sp (..))
import Golem.LayoutSpec (PageGeometry (..), Rect (..), pageGeometry)
import Golem.Project (Manifest (..), Project (..), ProjectFailure (..))
import Golem.Project.Files (diskFiles)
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

-- | `FitFigure`: the room across the lines and the fitted size, on integer sp.
acrossMax :: Integer -> Integer -> Integer -> Maybe Integer -> Integer
acrossMax l p fs = \case
  Just s -> max 0 ((l - s) * p)
  Nothing -> max 0 ((l - 1) * p + fs)

fit :: Integer -> Integer -> Integer -> Integer -> (Integer, Integer, Bool)
fit num den along0 room =
  let across0 = along0 * num `div` den
   in if across0 <= room then (along0, across0, False) else (room * den `div` num, room, True)

roundHalfEven :: Integer -> Integer -> Integer
roundHalfEven a b
  | 2 * r < b = q
  | b < 2 * r = q + 1
  | even q = q
  | otherwise = q + 1
  where
    (q, r) = a `divMod` b

-- | `FitFigure.percentWidth` and `zwWidth`.
widthOf :: Integer -> Integer -> FigureWidth -> Integer
widthOf size measure = \case
  WidthLength (Sp s) -> s
  WidthZw r -> roundHalfEven (numerator r * size) (denominator r)
  WidthPercent r -> measure * numerator r `div` (100 * denominator r)

manuscript :: (FilePath, T.Text, Int) -> T.Text
manuscript (image, width, caption) =
  "前文です。\n\n@nonumber\n@figure " <> T.pack image <> " alt=\"fixture\"" <> (if T.null width then "" else " width=" <> width) <> " rotate=true\n"
    <> (if caption == 0 then "" else "  " <> T.replicate caption "図" <> "\n")
    <> "\n後文です。\n"

main :: IO ()
main = do
  writing <- maybe "horizontal" T.pack <$> lookupEnv "TURNED_FIGURE_WRITING"
  alignment <- maybe "free" T.pack <$> lookupEnv "TURNED_FIGURE_ALIGNMENT"
  let images = [("tiny.jpg", "modules/golem-pdf/test/fixtures/tiny.jpg"), ("photo.jpg", "modules/golem-driver/test/fixtures/figures/images/photo.jpg"), ("type-case.png", "modules/golem-driver/test/fixtures/complex-vertical/images/type-case.png")]
      cases = [(name, source, width, caption) | (name, source) <- images, width <- ["", "20%", "50%", "20mm", "80mm", "200mm"], caption <- [0, 30 :: Int]]
  results <- forM cases $ \(name, source, width, caption) -> withSystemTempDirectory "golem-turned-figure" $ \tmp -> do
    TIO.writeFile (tmp </> "manifest.toml") "chapters = [\"a.gm\"]\n[metadata]\nid = \"urn:uuid:03520000-0000-4000-8000-000000000001\"\ntitle = \"0352 numbering fixture\"\nlanguage = \"ja\"\ndate = 2026-12-01\n[[metadata.creators]]\nname = \"Fixture\"\nrole = \"author\"\n[source]\nparagraph-separator = \"blank-line\"\n[targets.pdf]\n"
    TIO.writeFile (tmp </> "style.toml") $ T.replace "characters = 20" (if writing == "vertical" then "characters = 8" else "characters = 20") $ T.replace "binding = \"left\"" (if writing == "vertical" then "binding = \"right\"" else "binding = \"left\"") $ T.replace "writing-mode = \"horizontal\"" ("writing-mode = \"" <> writing <> "\"") $ T.replace "alignment = \"free\"" ("alignment = \"" <> alignment <> "\"") "[page]\nsize = \"A5\"\nbinding = \"left\"\nwriting-mode = \"horizontal\"\n[page.grid]\nfont-size = \"10pt\"\ncharacters = 20\nlines = 12\nline-pitch = \"15pt\"\ncolumns = 1\nalignment = \"free\"\nposition = { top = \"18mm\", gutter = \"20mm\" }\n[fonts.body]\nja = \"NotoSerifJP-Regular.otf\"\n"
    TIO.appendFile (tmp </> "style.toml") "[fonts.caption]\nja = \"NotoSerifJP-Regular.otf\"\n[paragraph-styles.caption]\nfont = \"caption\"\nsize = \"8pt\"\n"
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
              Sp fs = pgFontSize geom
              Sp pitch = pgLinePitch geom
              area = pgTypeArea geom
              (frameAlong, frameAcross) = if pgVertical geom then (unSp (rectW area), unSp (rectH area)) else (unSp (rectH area), unSp (rectW area))
              frameLines = max 0 (frameAcross - fs) `div` pitch + 1
          case [(pf, errs) | (pf, errs, _, _) <- Map.elems (F.cuFigures cu)] of
            [(pf, errs)] -> do
              let (w, h) = F.figureProportions (F.pfContent pf)
                  ratio = if pgVertical geom then w / h else h / w
                  along0 = maybe frameAlong (widthOf fs frameAlong) (parseFigureWidth width)
                  s = fromIntegral (F.pfCaptionSpan pf)
                  (a, c, _) = fit (numerator ratio) (denominator ratio) (min along0 frameAlong) (acrossMax frameLines pitch fs (if s == 0 then Nothing else Just s))
                  actual = (unSp (F.pfAlong pf), unSp (F.pfAcross pf))
                  fits = a <= frameAlong && (if s == 0 then c <= frameAcross else c + (s - 1) * pitch + fs <= frameAcross)
              unless ((a, c) == actual && isJust (F.pfTurn pf) && null errs && fits) (error (show ((name, width, caption), (a, c), actual, frameAlong, frameAcross, s, errs)))
              pure (a < min along0 frameAlong)
            _ -> error "one figure expected"
        (_, Left diagnostics) -> error (show diagnostics)
        (Nothing, _) -> error "fixture has no book"
  unless (or results && not (and results)) (error ("fitted and unfitted figures are both needed: " <> show results))
  putStrLn ("root ADR 0352 I5: turned figures " <> T.unpack writing <> "/" <> T.unpack alignment <> " = " <> show (length results) <> " follow TurnedFigure and fit their turned page; fitted " <> show (length (filter id results)))
