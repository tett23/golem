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
import Golem.Layout.Look (Look (..))
import Golem.Layout.Paginate (HeadingBlock (..))
import Golem.Length (Sp (..))
import Golem.LayoutSpec (PageGeometry (..), pageGeometry)
import Golem.Project (Manifest (..), Project (..), ProjectFailure (..))
import Golem.Project.Files (diskFiles)
import Golem.Project.Style.Types (HeadingBlockAlign (..), HeadingStyle (..), ParagraphPitch (..), ParaStyleDef (..), Style (..), dimToSp, headingParaStyle)
import Golem.Syntax
import Golem.Typeset.Flow.Build qualified as F
import Golem.Typeset.Flow.Types qualified as F
import Golem.Typeset.FontProvider (golemFontProvider)
import Golem.Typeset.Fonts (FontProvider (..), PdfInput (..), headingLines)
import System.Directory (copyFile)
import System.Environment (lookupEnv)
import System.FilePath ((</>))
import System.IO.Temp (withSystemTempDirectory)

-- | `HeadingLines.headingDefault` and `headingLines`.
headingDefault :: Bool -> Int -> Int
headingDefault ja = \case
  1 -> if ja then 5 else 6
  2 -> if ja then 3 else 4
  3 -> 2
  _ -> 1

leastModel :: Maybe Int -> Bool -> Int -> Int -> Int
leastModel given ja capacity level = fromMaybe (min capacity (headingDefault ja level)) given

-- | `HeadingLines.count` and `offset` for a paragraph style's pitch, and
-- `HeadingBlock` (headingBlockAligned) otherwise.
roundHalfEven :: Integer -> Integer -> Integer
roundHalfEven a b
  | 2 * r < b = q
  | b < 2 * r = q + 1
  | even q = q
  | otherwise = q + 1
  where
    (q, r) = a `divMod` b

block :: HeadingBlockAlign -> Integer -> Integer -> Maybe Integer -> Integer -> Integer -> Integer -> (Integer, Integer, Integer)
block align fs p given s m least =
  let hp = fromMaybe (roundHalfEven (p * s) fs) given
      extent = (max 1 m - 1) * hp + s
      lower = maybe (max 1 least) (const least) given
      n = max lower (max 0 (extent + p + p - 1 - fs) `div` p)
      room = max 0 ((n - 1) * p + fs - extent)
      off = case align of
        HeadingStart -> 0
        HeadingCenter -> room `div` 2
        HeadingEnd -> room
   in (hp, n, off)

main :: IO ()
main = do
  alignment <- maybe "free" T.pack <$> lookupEnv "HEADING_LINES_ALIGNMENT"
  writing <- maybe "horizontal" T.pack <$> lookupEnv "HEADING_LINES_WRITING"
  let cases = [(lang, lines', pitch', align, chars) | lang <- ["ja", "en"], lines' <- [Nothing, Just 1, Just 3], pitch' <- if alignment == "free" then [Nothing, Just "12pt", Just "21pt"] else [Nothing], align <- ["start", "center", "end"], chars <- [4, 30 :: Int]]
  results <- forM cases $ \(lang, lines', pitch', align, chars) -> withSystemTempDirectory "golem-heading-lines" $ \tmp -> do
    TIO.writeFile (tmp </> "manifest.toml") ("chapters = [\"a.gm\"]\n[metadata]\nid = \"urn:uuid:03520000-0000-4000-8000-000000000001\"\ntitle = \"0352 heading fixture\"\nlanguage = \"" <> lang <> "\"\ndate = 2026-12-01\n[[metadata.creators]]\nname = \"Fixture\"\nrole = \"author\"\n[targets.pdf]\n")
    TIO.writeFile (tmp </> "style.toml") $ T.replace "binding = \"left\"" (if writing == "vertical" then "binding = \"right\"" else "binding = \"left\"") $ T.replace "writing-mode = \"horizontal\"" ("writing-mode = \"" <> writing <> "\"") $ T.replace "alignment = \"free\"" ("alignment = \"" <> alignment <> "\"") "[page]\nsize = \"A5\"\nbinding = \"left\"\nwriting-mode = \"horizontal\"\n[page.grid]\nfont-size = \"10pt\"\ncharacters = 20\nlines = 20\nline-pitch = \"15pt\"\ncolumns = 1\nalignment = \"free\"\nposition = { top = \"18mm\", gutter = \"20mm\" }\n[fonts.body]\nja = \"NotoSerifJP-Regular.otf\"\nlatin = \"NotoSerifJP-Regular.otf\"\n"
    let headingKeys level = "[headings." <> T.pack (show level) <> "]\nblock-align = \"" <> align <> "\"\n" <> maybe "" (\l -> "lines = " <> T.pack (show l) <> "\n") lines' <> maybe "" (const ("paragraph-style = \"h" <> T.pack (show level) <> "\"\n")) pitch'
        paraKeys level = maybe "" (\pt -> "[paragraph-styles.h" <> T.pack (show level) <> "]\nline-pitch = \"" <> pt <> "\"\n") pitch'
    TIO.appendFile (tmp </> "style.toml") (T.concat [headingKeys level <> paraKeys level | level <- [1, 2, 3 :: Int]])
    TIO.writeFile (tmp </> "a.gm") ("# " <> T.replicate chars "見" <> "\n\n本文です。\n\n## " <> T.replicate chars "出" <> "\n\n本文です。\n\n### " <> T.replicate chars "し" <> "\n\n本文です。\n")
    copyFile "modules/golem-driver/test/fixtures/kanikosen/fonts/NotoSerifJP-Regular.otf" (tmp </> "NotoSerifJP-Regular.otf")
    evaluateProject Dev tmp >>= \case
      Left e -> error (show (pfDiagnostics e))
      Right e -> case (evBook e, pageGeometry (FileId 0) False (evStyle e)) of
        (Just book, Right geom) -> do
          fonts <- loadFonts golemFontProvider (diskFiles tmp) (evStyleFile e) (evStyle e) [] >>= either (error . show) pure
          let inp = PdfInput (diskFiles tmp) (evProject e) (evStyle e) book False [] Map.empty Nothing (localStylesOf e) Map.empty (evStyleFile e) Map.empty (projectVarTexts (manifestVars (projectManifest (evProject e)))) (evStyleText e)
          built <- F.buildFlow inp geom fonts Map.empty Nothing (F.Assumed Map.empty Map.empty Map.empty Map.empty)
          let cu = F.bComposed built
              fe = F.bFlowEnv built
              style = evStyle e
              capacity = length (pgLineGrid geom)
              ja = lang == "ja"
              Sp fs = pgFontSize geom
              Sp p = pgLinePitch geom
              final = foldl (F.numberUnit fe cu) (F.Numbered 0 [] Map.empty Map.empty Map.empty [] Map.empty Map.empty Map.empty Map.empty Map.empty Map.empty Map.empty) (F.bUnits built)
              headings = [(level, u, i) | (i, u) <- F.bUnits built, F.UHeading level _ _ <- [F.uKind u]]
              checks =
                [ (level, expected, actual, leastOk)
                | (level, u, i) <- headings,
                  let m = maybe 0 (length . F.cLines) (Map.lookup i (F.cuSingles cu))
                      engineLeast = headingLines lang style capacity level
                      least = leastModel lines' ja capacity level
                      leastOk = engineLeast == least
                      Sp s = lkSize (F.uLook u)
                      given = case headingParaStyle style level >>= psLinePitch of
                        Just (PitchDim amount) -> let Sp v = dimToSp (Sp s) amount in Just v
                        _ -> Nothing
                      hs = Map.lookup level (stHeadings style)
                      align' = maybe HeadingCenter hsBlockAlign hs
                      expected = block align' fs p given s (fromIntegral m) (fromIntegral least)
                      actual = case [hb | (k, sp) <- Map.toList (F.nuHeadingSpans final), sp == F.uSpan u, Just hb <- [Map.lookup k (F.nuHeadings final)]] of
                        HeadingBlock (Sp a) b (Sp c) : _ -> (a, fromIntegral b, c)
                        [] -> error "heading block missing"
                ]
          unless (all (\(_, ex, ac, ok) -> ex == ac && ok) checks && length checks == 3) (error (show ((lang, lines', pitch', align, chars), checks)))
          pure [isJust pitch' | _ <- checks]
        (_, Left diagnostics) -> error (show diagnostics)
        (Nothing, _) -> error "fixture has no book"
  putStrLn ("root ADR 0352 I5: headingLines and heading blocks " <> T.unpack writing <> "/" <> T.unpack alignment <> " = " <> show (length results) <> " manuscripts, " <> show (length (concat results)) <> " headings (" <> show (length (concatMap (filter id) results)) <> " with a paragraph style pitch) follow HeadingLines and HeadingBlock")
