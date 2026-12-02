{-# LANGUAGE GHC2021 #-}
{-# LANGUAGE LambdaCase #-}
{-# LANGUAGE OverloadedStrings #-}

module Main where

import Control.Monad (forM, unless)
import Data.Map.Strict qualified as Map
import Data.Text qualified as T
import Data.Text.IO qualified as TIO
import Golem.Evaluate
import Golem.Layout.Paginate (HeadingBlock (..), headingBlockAligned)
import Golem.Layout.Wrap (Exclusion (..))
import Golem.Length (Sp (..))
import Golem.LayoutSpec (PageGeometry (..), pageGeometry)
import Golem.Project (Manifest (..), Project (..), ProjectFailure (..))
import Golem.Project.Files (diskFiles)
import Golem.Project.Style.Types (HeadingBlockAlign (..))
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

-- | `HeadingBlock`: Haskell's `round` (a half to the even neighbour), the
-- pitch, the extent, the span and the offset, on non-negative integer sp.
roundHalfEven :: Integer -> Integer -> Integer
roundHalfEven a b
  | 2 * r < b = q
  | b < 2 * r = q + 1
  | even q = q
  | otherwise = q + 1
  where
    (q, r) = a `divMod` b

model :: HeadingBlockAlign -> Integer -> Integer -> Integer -> Integer -> Integer -> (Integer, Integer, Integer)
model align fs p s m least =
  let hp = roundHalfEven (p * s) fs
      extent = (max 1 m - 1) * hp + s
      n = max (max 1 least) (max 0 (extent + p + p - 1 - fs) `div` p)
      avail = max 0 ((n - 1) * p + fs - extent)
      off = case align of
        HeadingStart -> 0
        HeadingCenter -> avail `div` 2
        HeadingEnd -> avail
   in (hp, n, off)

engine :: HeadingBlockAlign -> Integer -> Integer -> Integer -> Integer -> Integer -> (Integer, Integer, Integer)
engine align fs p s m least =
  let HeadingBlock (Sp hp) n (Sp off) = headingBlockAligned align (Sp fs) (Sp p) (Sp s) (fromInteger m) (fromInteger least)
   in (hp, fromIntegral n, off)

manuscript :: (FilePath, Int, Int) -> T.Text
manuscript (image, width, caption) =
  "前文です。\n\n@nonumber\n@figure " <> T.pack image <> " alt=\"fixture\" wrap=start width=" <> T.pack (show width) <> "zw\n"
    <> (if caption == 0 then "" else "  " <> T.replicate caption "図" <> "\n")
    <> "\n" <> T.replicate 120 "あ" <> "\n"

main :: IO ()
main = do
  writing <- maybe "horizontal" T.pack <$> lookupEnv "HEADING_BLOCK_WRITING"
  alignment <- maybe "free" T.pack <$> lookupEnv "HEADING_BLOCK_ALIGNMENT"
  -- every small input, and the sizes of real pages in sp
  let small = [(a, fs, p, sz, m, least) | a <- [HeadingStart, HeadingCenter, HeadingEnd], fs <- [1 .. 12], p <- [1 .. 20], sz <- [1 .. 24], m <- [0 .. 4], least <- [0 .. 3]]
      pt = 65536
      real = [(a, fs * pt, p * pt `div` 2, sz * pt `div` 4, m, least) | a <- [HeadingStart, HeadingCenter, HeadingEnd], fs <- [8, 10, 13], p <- [24, 30, 31], sz <- [24 .. 80], m <- [1, 2, 5], least <- [1, 3]]
      mismatches = [x | x@(a, fs, p, sz, m, least) <- small <> real, model a fs p sz m least /= engine a fs p sz m least]
  unless (null mismatches) (error ("headingBlockAligned differs: " <> show (take 3 (map (\(a, fs, p, sz, m, least) -> (fs, p, sz, m, least, show a)) mismatches))))
  let images = [("tiny.jpg", "modules/golem-pdf/test/fixtures/tiny.jpg"), ("photo.jpg", "modules/golem-driver/test/fixtures/figures/images/photo.jpg"), ("type-case.png", "modules/golem-driver/test/fixtures/complex-vertical/images/type-case.png")]
      cases = [(name, source, width, caption, gap) | (name, source) <- images, width <- [3, 5, 8 :: Int], caption <- [0, 4, 30 :: Int], gap <- ["1zw", "3mm" :: T.Text]]
  results <- forM cases $ \(name, source, width, caption, gap) -> withSystemTempDirectory "golem-heading-block" $ \tmp -> do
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
                let rows = fromIntegral (F.partRows (F.pfCaption pf))
                    (hp, n, _) = model HeadingCenter (unSp fs) (unSp (pgLinePitch geom)) (unSp (F.pfCaptionSize pf)) rows 1
                    expected = if rows == 0 then (unSp (pgLinePitch geom), 0) else (hp, n)
                    actual = (unSp (F.pfCaptionPitch pf), fromIntegral (F.pfCaptionSpan pf))
                unless (expected == actual && exLines ex >= 0) (error (show ((name, width, caption, gap), expected, actual)))
                pure (Just (F.partRows (F.pfCaption pf), null errs))
              Nothing -> error "the figure does not wrap"
            _ -> error "one figure expected"
        (_, Left diagnostics) -> error (show diagnostics)
        (Nothing, _) -> error "fixture has no book"
  let rows = [r | Just (r, _) <- results]
  unless (elem 0 rows && any (> 1) rows) (error ("captions of no and several rows are needed: " <> show rows))
  putStrLn ("root ADR 0352 I5: headingBlockAligned = " <> show (length small + length real) <> " direct inputs; caption blocks " <> T.unpack writing <> "/" <> T.unpack alignment <> " = " <> show (length results) <> " figures follow HeadingBlock; caption rows " <> show rows <> "; with errors " <> show (length [() | Just (_, False) <- results]))
