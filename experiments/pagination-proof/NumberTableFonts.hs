{-# LANGUAGE GHC2021 #-}
{-# LANGUAGE LambdaCase #-}
{-# LANGUAGE OverloadedStrings #-}

module Main where

import Control.Monad (forM, replicateM, unless, when)
import Data.Map.Strict qualified as Map
import Data.Text qualified as T
import Data.Text.IO qualified as TIO
import Golem.Evaluate
import Golem.Layout.Paginate (FlowAt (..), LineBox (..))
import Golem.LayoutSpec (pageGeometry)
import Golem.Project (Manifest (..), Project (..), ProjectFailure (..))
import Golem.Project.Files (diskFiles)
import Golem.Syntax
import Golem.Typeset.Flow.Build qualified as F
import Golem.Typeset.Flow.Types qualified as F
import Golem.Typeset.FontProvider (golemFontProvider)
import Golem.Typeset.Fonts (FontProvider (..), PdfInput (..))
import System.Directory (copyFile)
import System.Environment (lookupEnv)
import System.FilePath ((</>))
import System.IO.Temp (withSystemTempDirectory)

-- | The grid lines of a table as `NumberTable.Table` sees them: the lengths
-- of the header, of each row and of the caption, and the side of the caption.
data Lengths = Lengths Int [Int] Int Bool
  deriving (Eq, Show)

-- | A table's flow as `NumberTable.apply` decides it: its first ID, whether
-- it has space before, the IDs of its parts, the caption side, and the space after.
data Shape = STable Int Bool [Int] [[Int]] [Int] Bool | SSpace | SOther
  deriving (Eq, Show)

shape :: FlowAt a -> Shape
shape = \case
  FTable rowsStart _ header rows caption below -> STable rowsStart False (map lbId header) (map (map lbId) rows) (map lbId caption) below
  FSpace _ -> SSpace
  _ -> SOther

-- | Whether a table has the grid line of space before it.
spaced :: (Eq a, Num a) => FlowAt a -> Maybe Bool
spaced = \case
  FTable {ftSpaceBefore = before} -> Just (before /= 0)
  _ -> Nothing

-- | `NumberTable.apply` transcribed: the counter and the shapes it adds.
model :: Int -> [Shape] -> Bool -> Lengths -> (Int, [Shape])
model next flow afterHeading (Lengths header rows caption below) =
  let rowsStart = if below then next else next + caption
      total = sum rows
      captionStart = if below then next + header + total else next
      starts = scanl (+) (rowsStart + header) rows
      spaceBefore = not afterHeading && case reverse flow of
        SSpace : STable {} : _ -> False
        _ -> True
   in ( next + caption + header + total,
        flow
          <> [ STable rowsStart spaceBefore [rowsStart .. rowsStart + header - 1] [[start .. start + h - 1] | (start, h) <- zip starts rows] [captionStart .. captionStart + caption - 1] below,
               SSpace
             ]
      )

-- | The IDs a table adds to the placed text, as `PhysicalPagination.tableText`.
placed :: Shape -> [Int]
placed = \case
  STable _ _ header rows caption below -> if below then header <> concat rows <> caption else caption <> header <> concat rows
  _ -> []

increasing :: [Int] -> Bool
increasing xs = and (zipWith (<) xs (drop 1 xs))

main :: IO ()
main = do
  writing <- maybe "horizontal" T.pack <$> lookupEnv "NUMBER_TABLE_WRITING"
  alignment <- maybe "free" T.pack <$> lookupEnv "NUMBER_TABLE_ALIGNMENT"
  counts <- forM ["above", "below"] $ \side -> withSystemTempDirectory "golem-number-table" $ \tmp -> do
    TIO.writeFile (tmp </> "manifest.toml") "chapters = [\"a.gm\"]\n[metadata]\nid = \"urn:uuid:03520000-0000-4000-8000-000000000001\"\ntitle = \"0352 numbering fixture\"\nlanguage = \"ja\"\ndate = 2026-12-01\n[[metadata.creators]]\nname = \"Fixture\"\nrole = \"author\"\n[source]\nparagraph-separator = \"blank-line\"\n[targets.pdf]\n"
    TIO.writeFile (tmp </> "style.toml") $ T.replace "binding = \"left\"" (if writing == "vertical" then "binding = \"right\"" else "binding = \"left\"") $ T.replace "writing-mode = \"horizontal\"" ("writing-mode = \"" <> writing <> "\"") $ T.replace "alignment = \"free\"" ("alignment = \"" <> alignment <> "\"") "[page]\nsize = \"A5\"\nbinding = \"left\"\nwriting-mode = \"horizontal\"\n[page.grid]\nfont-size = \"10pt\"\ncharacters = 20\nlines = 20\nline-pitch = \"15pt\"\ncolumns = 1\nalignment = \"free\"\nposition = { top = \"18mm\", gutter = \"20mm\" }\n[fonts.body]\nja = \"NotoSerifJP-Regular.otf\"\n"
    TIO.appendFile (tmp </> "style.toml") ("[fonts.caption]\nja = \"NotoSerifJP-Regular.otf\"\n[paragraph-styles.caption]\nfont = \"caption\"\n[tables]\ncaption-position = \"" <> side <> "\"\n")
    TIO.writeFile (tmp </> "a.gm") ("# 見出し\n\n前文です。\n\n@caption 短い表\n| a | b |\n|---|---|\n| x | y |\n\n@caption " <> T.replicate 30 "長" <> "\n| a | b |\n|---|---|\n| " <> T.replicate 40 "い" <> " | y |\n| x | y |\n| x | " <> T.replicate 25 "う" <> " |\n\n| a |\n|---|\n| x |\n| y |\n")
    copyFile "modules/golem-driver/test/fixtures/kanikosen/fonts/NotoSerifJP-Regular.otf" (tmp </> "NotoSerifJP-Regular.otf")
    evaluateProject Dev tmp >>= \case
      Left e -> error (show (pfDiagnostics e))
      Right e -> case (evBook e, pageGeometry (FileId 0) False (evStyle e)) of
        (Just book, Right geom) -> do
          fonts <- loadFonts golemFontProvider (diskFiles tmp) (evStyleFile e) (evStyle e) [] >>= either (error . show) pure
          let inp = PdfInput (diskFiles tmp) (evProject e) (evStyle e) book False [] Map.empty Nothing (localStylesOf e) Map.empty (evStyleFile e) Map.empty (projectVarTexts (manifestVars (projectManifest (evProject e)))) (evStyleText e)
              assumed = F.Assumed Map.empty Map.empty Map.empty Map.empty
          built <- F.buildFlow inp geom fonts Map.empty Nothing assumed
          let cu = F.bComposed built
              units = F.bUnits built
              fe = F.bFlowEnv built
          unless (null (F.bErrors built)) (error (show (F.bErrors built)))
          let emptyNumbered = F.Numbered 0 [] Map.empty Map.empty Map.empty [] Map.empty Map.empty Map.empty Map.empty Map.empty Map.empty Map.empty
              -- the real tables, and the flows of the heading and the paragraph before them
              tables = [(i, u, t) | (i, u) <- units, F.UTable t <- [F.uKind u]]
              opening = foldl (F.numberUnit fe cu) emptyNumbered (takeWhile (\(_, u) -> case F.uKind u of F.UTable {} -> False; _ -> True) units)
              headingFlow = take 1 (F.nuFlow opening)
              paragraphFlow = drop 1 (F.nuFlow opening)
              priors = [("empty" :: String, []), ("heading", headingFlow), ("paragraph", paragraphFlow), ("heading-paragraph", F.nuFlow opening)]
              lengthsOf = \case
                FTable _ _ header rows caption below -> Lengths (length header) (map length rows) (length caption) below
                _ -> error "not a table"
              sequences = replicateM 1 tables <> replicateM 2 tables <> replicateM 3 tables
              afterHeadingOf flow = case reverse flow of
                FHeading {} : _ -> True
                _ -> False
          let alone = [lengthsOf table | (i, u, t) <- tables, table : _ <- [drop (length (F.nuFlow opening)) (F.nuFlow (F.numberTable fe u t (F.cuTables cu Map.! i) opening))]]
          when (length tables /= 3 || length headingFlow /= 1 || null paragraphFlow) (error "fixture shape")
          -- a tall row, a caption of more than one grid line, and a table without a caption
          unless (any (\(Lengths _ rows _ _) -> any (> 1) rows) alone && any (\(Lengths _ _ c _) -> c > 1) alone && any (\(Lengths _ _ c _) -> c == 0) alone) (error ("fixture lengths " <> show alone))
          results <- forM priors $ \(priorName, history) -> forM sequences $ \sequence' -> do
            let start = opening {F.nuNext = 40, F.nuFlow = history}
                step (nb, modelNext, modelFlow) (i, u, t) =
                  let r = F.cuTables cu Map.! i
                      nb' = F.numberTable fe u t r nb
                      added = drop (length (F.nuFlow nb)) (F.nuFlow nb')
                      lengths = case added of
                        [table, _] -> lengthsOf table
                        _ -> error ("table not added: " <> show (length added))
                      (modelNext', modelFlow') = model modelNext modelFlow (afterHeadingOf (F.nuFlow nb)) lengths
                   in (nb', modelNext', modelFlow')
                (final, expectedNext, expected) = foldl step (start, 40, map shape history) sequence'
                actualShapes = [case (shape f, spaced f) of (STable a _ h rs c b, Just s) -> STable a s h rs c b; (sh, _) -> sh | f <- F.nuFlow final]
                ids = concatMap placed actualShapes
                captioned = [() | STable _ _ _ _ (_ : _) _ <- actualShapes]
            unless (actualShapes == expected && F.nuNext final == expectedNext && increasing ids && all (< F.nuNext final) ids) (error (show (side, priorName, map (\(i, _, _) -> i) sequence', actualShapes, expected)))
            pure (not (null captioned))
          let flat = concat results
          unless (or flat) (error "no caption in the fixture tables")
          pure (length flat)
        (_, Left diagnostics) -> error (show diagnostics)
        (Nothing, _) -> error "fixture has no book"
  putStrLn ("root ADR 0352 I5: numberTable " <> T.unpack writing <> "/" <> T.unpack alignment <> " above+below = " <> show (sum counts) <> " table sequences; IDs, caption side, space before and counter follow the Lean table")
