{-# LANGUAGE GHC2021 #-}
{-# LANGUAGE LambdaCase #-}
{-# LANGUAGE OverloadedStrings #-}

module Main where

import Control.Monad (forM_, replicateM, unless)
import Data.Map.Strict qualified as Map
import Data.Maybe (isJust, isNothing)
import Data.Text qualified as T
import Data.Text.IO qualified as TIO
import Golem.Doc.IR (BreakKind (..), PageControl (..))
import Golem.Evaluate
import Golem.Layout.Paginate (FlowAt (..), LineBox (..))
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

-- | The shape of a flow with its IDs: what `NumberOtherEvents.Event.apply` decides.
data Shape = SPara [Int] | SStanza [[Int]] | SBoxed [Shape] | SCode [Int] | SFigure Int | SPageFigure Int | SFree String
  deriving (Eq, Show)

shape :: FlowAt a -> Shape
shape = \case
  FParagraph _ rows -> SPara (map lbId rows)
  FStanza _ verses -> SStanza (map (map lbId) verses)
  FBoxed {fbBody = body} -> SBoxed (map shape body)
  FCode _ _ _ _ rows -> SCode (map lbId rows)
  FFigure ident _ _ _ -> SFigure ident
  FPageFigure ident _ _ -> SPageFigure ident
  FSpace _ -> SFree "space"
  FBreak _ -> SFree "break"
  FSection {} -> SFree "section"
  FNoBreak _ -> SFree "no-break"
  FNoBreakLines _ _ -> SFree "no-break-lines"
  FNeedLines _ _ -> SFree "need-lines"
  FAdjustLines _ _ -> SFree "adjust-lines"
  FRestoreColumns -> SFree "restore-columns"
  FBlank _ _ -> SFree "blank"
  FKeepNext {} -> SFree "keep-next"
  _ -> error "unexpected flow in the numberOther shape"

-- | The Lean events, chosen from the unit as `numberOther` chooses its branch.
data Event = Skip | Text (Maybe Int) Bool Int | Code Int | Figure | PageFigure | Free String
  deriving (Show)

-- | `Event.apply` transcribed onto shapes; a text call here has no start and no keep.
model :: (Int, [Shape]) -> Event -> (Int, [Shape])
model (next, flow) = \case
  Skip -> (next, flow)
  Code n -> (next + n, flow <> [SCode [next .. next + n - 1]])
  Figure -> (next + 1, flow <> [SFigure next])
  PageFigure -> (next + 1, flow <> [SPageFigure next])
  Free tag -> (next, flow <> [SFree tag])
  Text stanza boxedUnit n ->
    let rows = [next .. next + n - 1]
        wrap fs = if boxedUnit then [SBoxed fs] else fs
        joined = case (stanza, unsnoc flow) of
          (Just i, Just (earlier, SStanza vs)) | i > 0 -> Just (earlier <> [SStanza (vs <> [rows])])
          (Just i, Just (earlier, SBoxed [SStanza vs])) | i > 0 -> Just (earlier <> [SBoxed [SStanza (vs <> [rows])]])
          _ -> Nothing
     in ( next + n,
          case (stanza, joined) of
            (_, Just result) -> result
            (Just _, Nothing) -> flow <> wrap [SStanza [rows]]
            (Nothing, Nothing) -> flow <> wrap [SPara rows]
        )

unsnoc :: [x] -> Maybe ([x], x)
unsnoc [] = Nothing
unsnoc xs = Just (init xs, last xs)

increasing :: [Int] -> Bool
increasing xs = and (zipWith (<) xs (drop 1 xs))

flatten :: [FlowAt a] -> [Int]
flatten = concatMap $ \case
  FParagraph _ rows -> map lbId rows
  FStanza _ verses -> map lbId (concat verses)
  FBoxed {fbBody = body} -> flatten body
  FCode _ _ _ _ rows -> map lbId rows
  _ -> []

main :: IO ()
main = withSystemTempDirectory "golem-number-other-events" $ \tmp -> do
  writing <- maybe "horizontal" T.pack <$> lookupEnv "NUMBER_OTHER_WRITING"
  alignment <- maybe "free" T.pack <$> lookupEnv "NUMBER_OTHER_ALIGNMENT"
  TIO.writeFile (tmp </> "manifest.toml") "chapters = [\"a.gm\"]\n[metadata]\nid = \"urn:uuid:03520000-0000-4000-8000-000000000001\"\ntitle = \"0352 numbering fixture\"\nlanguage = \"ja\"\ndate = 2026-12-01\n[[metadata.creators]]\nname = \"Fixture\"\nrole = \"author\"\n[source]\nparagraph-separator = \"blank-line\"\n[targets.pdf]\n"
  TIO.writeFile (tmp </> "style.toml") $ T.replace "binding = \"left\"" (if writing == "vertical" then "binding = \"right\"" else "binding = \"left\"") $ T.replace "writing-mode = \"horizontal\"" ("writing-mode = \"" <> writing <> "\"") $ T.replace "alignment = \"free\"" ("alignment = \"" <> alignment <> "\"") "[page]\nsize = \"A5\"\nbinding = \"left\"\nwriting-mode = \"horizontal\"\n[page.grid]\nfont-size = \"10pt\"\ncharacters = 20\nlines = 20\nline-pitch = \"15pt\"\ncolumns = 1\nalignment = \"free\"\nposition = { top = \"18mm\", gutter = \"20mm\" }\n[fonts.body]\nja = \"NotoSerifJP-Regular.otf\"\n"
  TIO.appendFile (tmp </> "style.toml") "[fonts.caption]\nja = \"NotoSerifJP-Regular.otf\"\n[paragraph-styles.caption]\nfont = \"caption\"\n[color.swatches]\npale = { cmyk = [0,0,0,6] }\n[paragraph-styles.boxed]\nbackground = \"pale\"\npadding = \"2pt\"\n"
  TIO.writeFile (tmp </> "a.gm") ("前文です。" <> T.replicate 30 "あ" <> "\n\n@style boxed\n別の段落です。\n\n```\nあ\nい\nう\n```\n\n@nonumber\n@figure tiny.jpg alt=\"fixture\"\n")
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
            paragraphs = [(i, u) | (i, u) <- units, Map.member i (F.cuSingles cu), F.UPara {} <- [F.uKind u]]
            (textIndex, textUnit) = case paragraphs of
              first : _ -> first
              [] -> error "missing paragraph fixture"
            box = case [value | (_, u) <- paragraphs, Just value <- [F.uBox u]] of
              first : _ -> first
              [] -> error "missing boxed fixture"
            (codeIndex, codeUnit, codeRows) = case [(i, u, length (F.cbRows cb)) | (i, u) <- units, F.UCode {} <- [F.uKind u], Just cb <- [Map.lookup i (F.cuCodeBlocks cu)]] of
              first : _ -> first
              [] -> error "missing code fixture"
            (figureIndex, figureUnit, turned) = case [(i, u, isJust (F.pfTurn pf)) | (i, u) <- units, F.UFigure {} <- [F.uKind u], Just (pf, [], _, _) <- [Map.lookup i (F.cuFigures cu)], isNothing (F.pfExclusion pf)] of
              first : _ -> first
              [] -> error "missing placed figure fixture"
            textRows = length (F.cLines (F.cuSingles cu Map.! textIndex))
            unused = 1 + maximum (map fst units)
            synthetic kind = textUnit {F.uKind = kind}
            controls =
              [ ("space", F.UGap 3),
                ("break", F.UBreak BreakColumn),
                ("section", F.USection 0 Nothing),
                ("no-break", F.UPageControl NoBreak),
                ("no-break-lines", F.UPageControl (NoBreakLines 2)),
                ("need-lines", F.UPageControl (NeedLines 3)),
                ("adjust-lines", F.UPageControl (AdjustLines 1)),
                ("restore-columns", F.UColumns Nothing),
                ("blank", F.UBlank 2),
                ("keep-next", F.UKeepNext 2)
              ]
            texts =
              [ (Text stanza boxedUnit textRows, (textIndex, textUnit {F.uStanza = stanza, F.uBox = if boxedUnit then Just box else Nothing}))
              | stanza <- [Nothing, Just 0, Just 1],
                boxedUnit <- [False, True]
              ]
            alphabet =
              texts
                <> [ (Code codeRows, (codeIndex, codeUnit)),
                     (if turned then PageFigure else Figure, (figureIndex, figureUnit)),
                     (Skip, (unused, synthetic (F.UHeldNeedLines 0 3 20)))
                   ]
                <> [(Free tag, (unused, synthetic kind)) | (tag, kind) <- controls]
            priors = [("empty" :: String, 0, [], []), ("stanza", 7, [FStanza (F.keepOf textUnit) [[]]], [SStanza [[]]])]
            sequences = replicateM 1 alphabet <> replicateM 2 alphabet <> replicateM 3 alphabet
        unless (F.paraStartAndKeep textUnit == (Nothing, 0)) (error "fixture paragraph must have no start and keep")
        unless (textRows > 1 && codeRows == 3) (error "fixture rows")
        forM_ priors $ \(priorName, next, history, historyShape) ->
          forM_ sequences $ \events -> do
            let start = emptyNumbered {F.nuNext = next, F.nuFlow = history}
                final = foldl' (F.numberOther fe cu) start (map snd events)
                (expectedNext, expected) = foldl' model (next, historyShape) (map fst events)
                actual = map shape (F.nuFlow final)
                ids = flatten (F.nuFlow final)
            unless (actual == expected && F.nuNext final == expectedNext && increasing ids && all (< F.nuNext final) ids) (error (show (priorName, map fst events, actual, expected)))
        putStrLn ("root ADR 0352 I5: numberOther " <> T.unpack writing <> "/" <> T.unpack alignment <> " = " <> show (length priors * length sequences) <> " event sequences; shapes, IDs and counter follow the Lean events (figure turned: " <> show turned <> ")")
      (_, Left diagnostics) -> error (show diagnostics)
      (Nothing, _) -> error "fixture has no book"
