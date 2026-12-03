{-# LANGUAGE GHC2021 #-}
{-# LANGUAGE LambdaCase #-}
{-# LANGUAGE OverloadedStrings #-}

-- Root ADR 0352: the first id of each unit against the ids the flows before
-- it place (JobsRunsAligned.idCount); see check-built-first-ids.sh.
module Main where

import Control.Monad (unless)
import Data.List (findIndex)
import Data.Map.Strict qualified as Map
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
import Golem.Typeset.Flow.Frames qualified as F
import Golem.Typeset.Flow.Types qualified as F
import Golem.Typeset.FontProvider (golemFontProvider)
import Golem.Typeset.Fonts (FontProvider (..), PdfInput (..))
import System.Directory (copyFile)
import System.FilePath ((</>))
import System.IO.Temp (withSystemTempDirectory)

-- | The lines of golem-layout's private `flowSlotIds` that `slotIds` copies,
-- each once in BookParts.hs.
slotLines :: [T.Text]
slotLines =
  [ "  FBookPart _ _ _ _ body -> concatMap flowSlotIds body",
    "  FParagraph _ ls -> map lbId ls",
    "  FContinued _ ls -> map lbId ls",
    "  FDefTerm ls -> map lbId ls",
    "  FStanza _ vs -> map lbId (concat vs)",
    "  FHeading _ _ _ ls -> map lbId (take 1 ls)",
    "  FFigure i _ _ _ -> [i]",
    "  FPageFigure i _ _ -> [i]",
    "  FWrapped i _ _ _ beside -> i : map lbId beside",
    "  FTable _ _ header rows caption _ -> map lbId (header <> concat rows <> caption)",
    "  FCode _ _ _ _ rows -> map lbId rows",
    "  FRuled {frBody = body} -> case body of RuledLines _ ls -> map lbId ls; RuledHeading _ _ ls -> map lbId (take 1 ls)",
    "  FBoxed _ _ _ body -> concatMap flowSlotIds body"
  ]

-- | `flowSlotIds`: the ids a flow places, its lines' (the text) and its
-- figures' (`flowText` and `flowFigs` of the Lean copy, together).
slotIds :: FlowAt position -> [Int]
slotIds = \case
  FBookPart _ _ _ _ body -> concatMap slotIds body
  FParagraph _ ls -> map lbId ls
  FContinued _ ls -> map lbId ls
  FDefTerm ls -> map lbId ls
  FStanza _ vs -> map lbId (concat vs)
  FHeading _ _ _ ls -> map lbId (take 1 ls)
  FFigure i _ _ _ -> [i]
  FPageFigure i _ _ -> [i]
  FWrapped i _ _ _ beside -> i : map lbId beside
  FTable _ _ header rows caption _ -> map lbId (header <> concat rows <> caption)
  FCode _ _ _ _ rows -> map lbId rows
  FRuled {frBody = body} -> case body of RuledLines _ ls -> map lbId ls; RuledHeading _ _ ls -> map lbId (take 1 ls)
  FBoxed _ _ _ body -> concatMap slotIds body
  _ -> []

-- | The ids a flow places in the text alone: `slotIds` without the figures'.
textIds :: FlowAt position -> [Int]
textIds = \case
  FFigure {} -> []
  FPageFigure {} -> []
  FBookPart _ _ _ _ body -> concatMap textIds body
  FBoxed _ _ _ body -> concatMap textIds body
  f -> slotIds f

main :: IO ()
main = do
  bookParts <- TIO.readFile "modules/golem-layout/src/Golem/Layout/Paginate/BookParts.hs"
  let missing = [l | l <- slotLines, length (filter (== l) (T.lines bookParts)) /= 1]
  unless (null missing) (error ("flowSlotIds is not the one slotIds copies: " <> show missing))
  withSystemTempDirectory "golem-id-count" $ \tmp -> do
    TIO.writeFile (tmp </> "manifest.toml") "chapters = [\"a.gm\"]\n[metadata]\nid = \"urn:uuid:03520000-0000-4000-8000-000000000002\"\ntitle = \"0352 id count fixture\"\nlanguage = \"ja\"\ndate = 2026-12-03\n[[metadata.creators]]\nname = \"Fixture\"\nrole = \"author\"\n[source]\nparagraph-separator = \"blank-line\"\n[targets.pdf]\n"
    TIO.writeFile (tmp </> "style.toml") "[page]\nsize = \"A5\"\nbinding = \"left\"\nwriting-mode = \"horizontal\"\n[page.grid]\nfont-size = \"10pt\"\ncharacters = 12\nlines = 30\nline-pitch = \"15pt\"\ncolumns = 1\nalignment = \"free\"\nposition = { top = \"18mm\", gutter = \"20mm\" }\n[fonts.body]\nja = \"NotoSerifJP-Regular.otf\"\n"
    -- A paragraph, a figure that is not wrapped, a paragraph, a wrapped
    -- figure with two paragraphs beside it, a paragraph, a heading of two
    -- lines and a last paragraph.
    TIO.writeFile (tmp </> "a.gm") ("前文です。\n\n@nonumber\n@figure tiny.jpg alt=\"plain\"\n\n" <> T.replicate 15 "か" <> "\n\n@nonumber\n@figure tiny.jpg alt=\"wrapped\" wrap=start width=3zw\n\n" <> T.replicate 20 "あ" <> "\n\n" <> T.replicate 13 "い" <> "\n\n" <> T.replicate 5 "う" <> "\n\n@nonumber\n# " <> T.replicate 16 "見" <> "\n\n" <> T.replicate 5 "え" <> "\n")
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
          unless (null (F.bErrors built)) (error (show (F.bErrors built)))
          let flows = F.bFlow built
              -- Each unit with ids: its first id, the ids placed before it
              -- (idCount at the cursor there: those of the flows before the
              -- flow that has it and those before it in that flow, as the
              -- figure's id and the lines beside a wrapped figure), and those
              -- of the text alone.
              rows =
                [ (unit, first, sum (map (length . slotIds) before) + k, sum (map (length . textIds) before) + k', heads)
                | (unit, first) <- Map.toList (F.bUnitFirsts built),
                  Just p <- [findIndex (elem first . slotIds) flows],
                  let before = take p flows,
                  let k = length (takeWhile (/= first) (slotIds (flows !! p))),
                  let k' = length (takeWhile (/= first) (textIds (flows !! p))),
                  let heads = length [() | FHeading {} <- before]
                ]
              figures = length [() | FFigure {} <- flows]
              wrapped = length [() | FWrapped {} <- flows]
              twoLineHeadings = length [() | FHeading _ _ _ ls <- flows, length ls == 2]
          unless (figures == 1 && wrapped == 1 && twoLineHeadings == 1) (error ("fixture shape: " <> show (figures, wrapped, twoLineHeadings)))
          mapM_ (\(unit, first, n, m, heads) -> putStrLn ("unit " <> show unit <> " first " <> show first <> " idCount " <> show n <> " text " <> show m <> " headings " <> show heads)) rows
          let beforeHeading = [r | r@(_, _, _, _, 0) <- rows]
              afterHeading = [r | r@(_, _, _, _, h) <- rows, h > 0]
              agree = all (\(_, first, n, _, _) -> first == n) beforeHeading
              textDiffers = any (\(_, first, _, m, _) -> first /= m) beforeHeading
              headingShort = not (null afterHeading) && all (\(_, first, n, _, _) -> first == n + 1) afterHeading
          unless (agree && textDiffers && headingShort) (error "the first ids and the ids placed disagree")
          putStrLn ("root ADR 0352 I5: " <> show (length beforeHeading) <> " units before the heading have the ids placed as their first id, "
            <> show (length afterHeading) <> " after it one more")
        _ -> error "fixture evaluation or geometry failed"
