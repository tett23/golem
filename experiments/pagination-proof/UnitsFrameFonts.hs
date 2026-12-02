{-# LANGUAGE GHC2021 #-}
{-# LANGUAGE LambdaCase #-}
{-# LANGUAGE OverloadedStrings #-}

module Main where

import Control.Monad (forM, unless)
import Data.Maybe (catMaybes)
import Data.Ratio ((%))
import Data.Text qualified as T
import Data.Text.IO qualified as TIO
import Golem.Evaluate
import Golem.Length (Sp (..), Unit (..), toSp)
import Golem.LayoutSpec (PageGeometry (..), Rect (..), pageGeometry)
import Golem.Project (ProjectFailure (..))
import Golem.Syntax
import Golem.Typeset.Flow.Figures qualified as F
import System.FilePath ((</>))
import System.IO.Temp (withSystemTempDirectory)

-- | `UnitsFrame.spPer` and `toSp`: Haskell's `round`, a half to the even neighbour.
roundHalfEven :: Integer -> Integer -> Integer
roundHalfEven a b
  | 2 * r < b = q
  | b < 2 * r = q + 1
  | even q = q
  | otherwise = q + 1
  where
    (q, r) = a `divMod` b

spPer :: Unit -> (Integer, Integer)
spPer = \case
  Pt -> (65536, 1)
  In -> (4718592, 1)
  Mm -> (47185920, 254)
  Q -> (47185920, 1016)
  H -> (47185920, 1016)

model :: Unit -> Integer -> Integer -> Integer
model u n d = let (a, b) = spPer u in roundHalfEven (n * a) (d * b)

-- | `UnitsFrame.frameLines` and the length along: the type area turned.
frame :: PageGeometry -> (Integer, Integer)
frame geom =
  let area = pgTypeArea geom
      (along, across) = if pgVertical geom then (unSp (rectW area), unSp (rectH area)) else (unSp (rectH area), unSp (rectW area))
   in (along, max 0 (across - unSp (pgFontSize geom)) `div` unSp (pgLinePitch geom) + 1)

main :: IO ()
main = do
  let amounts = [(u, n, d) | u <- [Pt, Mm, In, Q, H], d <- [1, 2, 3, 4, 5, 8, 10, 100, 1000, 1016], n <- [0 .. 400]]
      mismatches = [x | x@(u, n, d) <- amounts, let Sp v = toSp u (n % d), v /= model u n d]
  unless (null mismatches) (error ("toSp differs: " <> show (take 3 [(n, d) | (_, n, d) <- mismatches])))
  let pages = [(size, writing, fontSize, pitch, chars, lines') | size <- ["A5", "A4", "B6"], writing <- ["horizontal", "vertical"], fontSize <- ["9pt", "10pt", "13Q"], pitch <- ["15pt", "17.5pt", "24H"], chars <- [20, 33 :: Int], lines' <- [12, 18 :: Int]]
  results <- forM pages $ \(size, writing, fontSize, pitch, chars, lines') -> withSystemTempDirectory "golem-units-frame" $ \tmp -> do
    TIO.writeFile (tmp </> "manifest.toml") "chapters = [\"a.gm\"]\n[metadata]\nid = \"urn:uuid:03520000-0000-4000-8000-000000000001\"\ntitle = \"0352 frame fixture\"\nlanguage = \"ja\"\ndate = 2026-12-01\n[[metadata.creators]]\nname = \"Fixture\"\nrole = \"author\"\n[targets.pdf]\n"
    TIO.writeFile (tmp </> "style.toml") ("[page]\nsize = \"" <> size <> "\"\nbinding = \"" <> (if writing == "vertical" then "right" else "left") <> "\"\nwriting-mode = \"" <> writing <> "\"\n[page.grid]\nfont-size = \"" <> fontSize <> "\"\ncharacters = " <> T.pack (show chars) <> "\nlines = " <> T.pack (show lines') <> "\nline-pitch = \"" <> pitch <> "\"\ncolumns = 1\nposition = { top = \"15mm\", gutter = \"15mm\" }\n")
    TIO.writeFile (tmp </> "a.gm") "本文です。\n"
    evaluateProject Dev tmp >>= \case
      Left e -> error (show (pfDiagnostics e))
      Right e -> case pageGeometry (FileId 0) False (evStyle e) of
        Right geom -> do
          let (Sp along, lines'') = F.figurePageFrame geom
              expected = frame geom
              across = if pgVertical geom then rectH (pgTypeArea geom) else rectW (pgTypeArea geom)
          unless ((along, fromIntegral lines'') == expected) (error (show ((size, writing, fontSize, pitch, chars, lines'), (along, lines''), expected)))
          pure (Just (across >= pgFontSize geom))
        Left _ -> pure Nothing
  let valid = catMaybes results
  unless (and valid && length valid >= 100) (error ("type areas: " <> show (length valid) <> " valid, all at least one line thick: " <> show (and valid)))
  putStrLn ("root ADR 0352 I5: toSp " <> show (length amounts) <> " amounts; figurePageFrame " <> show (length valid) <> " valid pages of " <> show (length results) <> " follow UnitsFrame")
