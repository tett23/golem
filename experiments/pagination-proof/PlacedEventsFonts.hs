{-# LANGUAGE GHC2021 #-}
{-# LANGUAGE LambdaCase #-}
{-# LANGUAGE OverloadedStrings #-}

module Main where

import Control.Monad (forM_, replicateM, unless)
import Data.Map.Strict qualified as Map
import Data.Maybe (isNothing)
import Data.Text qualified as T
import Data.Text.IO qualified as TIO
import Golem.Evaluate
import Golem.Layout.Paginate (FlowAt (..), LineBox (..), RuledBodyAt (..))
import Golem.LayoutSpec (pageGeometry)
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

-- | `PhysicalPagination.sourceText`: the IDs in the order they are placed.
sourceText :: [FlowAt a] -> [Int]
sourceText = concatMap $ \case
  FHeading {fhLines = ls} -> take 1 (map lbId ls)
  FRuled {frBody = RuledHeading _ _ ls} -> take 1 (map lbId ls)
  FRuled {frBody = RuledLines _ ls} -> map lbId ls
  FTable _ _ header rows caption below ->
    let body = map lbId header <> map lbId (concat rows)
     in if below then body <> map lbId caption else map lbId caption <> body
  FBoxed {fbBody = body} -> sourceText body
  FParagraph _ ls -> map lbId ls
  FStanza _ vs -> map lbId (concat vs)
  FCode _ _ _ _ rows -> map lbId rows
  FDefTerm ls -> map lbId ls
  FWrapped {} -> error "a wrapped figure is outside PlacedEvents"
  FContinued {} -> error "a continued paragraph is outside PlacedEvents"
  _ -> []

-- | The events of `PlacedEvents.Event` that the units here take.
data Event = Paragraph Int | Heading Int | Code Int | Figure | Table | Gap
  deriving (Show)

-- | `Event.placed` and the counter of `Event.apply`; a table reads its
-- lengths from the flow the engine added, as `NumberTable.Table`.
model :: Int -> Event -> [FlowAt a] -> ([Int], Int)
model next event added = case event of
  Paragraph n -> ([next .. next + n - 1], next + n)
  Heading n -> ([next | n > 0], next + n)
  Code n -> ([next .. next + n - 1], next + n)
  Figure -> ([], next + 1)
  Gap -> ([], next)
  Table -> case added of
    [FTable _ _ header rows caption _, FSpace _] ->
      let n = length header + sum (map length rows) + length caption
       in ([next .. next + n - 1], next + n)
    _ -> error "table not added"

increasing :: [Int] -> Bool
increasing xs = and (zipWith (<) xs (drop 1 xs))

main :: IO ()
main = withSystemTempDirectory "golem-placed-events" $ \tmp -> do
  writing <- maybe "horizontal" T.pack <$> lookupEnv "PLACED_EVENTS_WRITING"
  alignment <- maybe "free" T.pack <$> lookupEnv "PLACED_EVENTS_ALIGNMENT"
  side <- maybe "above" T.pack <$> lookupEnv "PLACED_EVENTS_CAPTION"
  TIO.writeFile (tmp </> "manifest.toml") "chapters = [\"a.gm\"]\n[metadata]\nid = \"urn:uuid:03520000-0000-4000-8000-000000000001\"\ntitle = \"0352 numbering fixture\"\nlanguage = \"ja\"\ndate = 2026-12-01\n[[metadata.creators]]\nname = \"Fixture\"\nrole = \"author\"\n[source]\nparagraph-separator = \"blank-line\"\n[targets.pdf]\n"
  TIO.writeFile (tmp </> "style.toml") $ T.replace "binding = \"left\"" (if writing == "vertical" then "binding = \"right\"" else "binding = \"left\"") $ T.replace "writing-mode = \"horizontal\"" ("writing-mode = \"" <> writing <> "\"") $ T.replace "alignment = \"free\"" ("alignment = \"" <> alignment <> "\"") "[page]\nsize = \"A5\"\nbinding = \"left\"\nwriting-mode = \"horizontal\"\n[page.grid]\nfont-size = \"10pt\"\ncharacters = 20\nlines = 20\nline-pitch = \"15pt\"\ncolumns = 1\nalignment = \"free\"\nposition = { top = \"18mm\", gutter = \"20mm\" }\n[fonts.body]\nja = \"NotoSerifJP-Regular.otf\"\n"
  TIO.appendFile (tmp </> "style.toml") ("[fonts.caption]\nja = \"NotoSerifJP-Regular.otf\"\n[paragraph-styles.caption]\nfont = \"caption\"\n[tables]\ncaption-position = \"" <> side <> "\"\n")
  TIO.writeFile (tmp </> "a.gm") ("# " <> T.replicate 25 "見" <> "\n\n前文です。" <> T.replicate 30 "あ" <> "\n\n```\nあ\nい\n```\n\n@nonumber\n@figure tiny.jpg alt=\"fixture\"\n\n@caption " <> T.replicate 30 "長" <> "\n| a | b |\n|---|---|\n| " <> T.replicate 40 "い" <> " | y |\n")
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
            units = F.bUnits built
            fe = F.bFlowEnv built
        unless (null (F.bErrors built)) (error (show (F.bErrors built)))
        let emptyNumbered = F.Numbered 0 [] Map.empty Map.empty Map.empty [] Map.empty Map.empty Map.empty Map.empty Map.empty Map.empty Map.empty
            linesOf i = maybe 0 (length . F.cLines) (Map.lookup i (F.cuSingles cu))
            classify (i, u) = case F.uKind u of
              F.UHeading {} | F.uRules u == (Nothing, Nothing) -> [(Heading (linesOf i), (i, u))]
              F.UPara {} | isNothing (F.uBox u), Map.member i (F.cuSingles cu) -> [(Paragraph (linesOf i), (i, u))]
              F.UCode {} | Just cb <- Map.lookup i (F.cuCodeBlocks cu) -> [(Code (length (F.cbRows cb)), (i, u))]
              F.UFigure {} | Just (pf, [], _, _) <- Map.lookup i (F.cuFigures cu), isNothing (F.pfExclusion pf), isNothing (F.pfTurn pf) -> [(Figure, (i, u))]
              F.UTable {} | Just (Right _) <- Map.lookup i (F.cuTables cu) -> [(Table, (i, u))]
              F.UGap {} -> [(Gap, (i, u))]
              _ -> []
            alphabet = concatMap classify units
            keep = case units of
              (_, u) : _ -> F.keepOf u
              [] -> error "fixture has no unit"
            kinds = [take 3 (show ev) | (ev, _) <- alphabet]
            priors = [("empty" :: String, 0, []), ("paragraph", 5, [FParagraph keep [LineBox 4 [] [] [] 0]])]
            sequences = replicateM 1 alphabet <> replicateM 2 alphabet <> replicateM 3 alphabet
        unless (all (`elem` kinds) ["Par", "Hea", "Cod", "Fig", "Tab"]) (error ("fixture units " <> show kinds))
        forM_ priors $ \(priorName, next, history) ->
          forM_ sequences $ \events -> do
            let start = emptyNumbered {F.nuNext = next, F.nuFlow = history}
                step (nb, modelNext, placed) (ev, iu) =
                  let nb' = F.numberUnit fe cu nb iu
                      (ids, modelNext') = model modelNext ev (drop (length (F.nuFlow nb)) (F.nuFlow nb'))
                   in (nb', modelNext', placed <> ids)
                (final, expectedNext, expected) = foldl step (start, next, sourceText history) events
                actual = sourceText (F.nuFlow final)
            unless (actual == expected && F.nuNext final == expectedNext && increasing actual && all (< F.nuNext final) actual) (error (show (priorName, map fst events, actual, expected)))
        putStrLn ("root ADR 0352 I5: numberUnit " <> T.unpack writing <> "/" <> T.unpack alignment <> "/" <> T.unpack side <> " = " <> show (length priors * length sequences) <> " unit sequences over " <> show (map fst alphabet) <> "; placed IDs and counter follow PlacedEvents")
      (_, Left diagnostics) -> error (show diagnostics)
      (Nothing, _) -> error "fixture has no book"
