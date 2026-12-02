{-# LANGUAGE GHC2021 #-}
{-# LANGUAGE LambdaCase #-}
{-# LANGUAGE OverloadedStrings #-}

module Main where

import Control.Monad (forM_, replicateM, unless, when)
import Data.Map.Strict qualified as Map
import Data.Maybe (isJust)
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

-- | The shape of a flow with its line IDs: what `NumberTextDispatch.step` decides.
data Shape = SPara [Int] | SHead [Int] | SStanza [[Int]] | SBoxed [Shape] | SStart | SKeep | SSpace
  deriving (Eq, Show)

shape :: FlowAt a -> Shape
shape = \case
  FParagraph _ rows -> SPara (map lbId rows)
  FHeading {fhLines = rows} -> SHead (map lbId rows)
  FStanza _ verses -> SStanza (map (map lbId) verses)
  FBoxed {fbBody = body} -> SBoxed (map shape body)
  FSection {} -> SStart
  FKeepNext {} -> SKeep
  FSpace _ -> SSpace
  _ -> error "unexpected flow in the dispatch shape"

-- | One event: a call of numberText or the FSpace that numberOther appends.
data Event = Text (Maybe Int) Bool Bool Bool | Space
  deriving (Show)

-- | `NumberTextDispatch.step` and `Event.apply` transcribed onto shapes;
-- `heading` is the second argument, and a heading has no start or keep.
model :: (Event, [Int]) -> [Shape] -> [Shape]
model (Space, _) flow = flow <> [SSpace]
model (Text stanza heading boxedUnit flags, rows) flow =
  let before = [SStart | flags, not heading]
      after = [SKeep | flags, not heading]
      wrap fs = if boxedUnit then [SBoxed fs] else fs
      fresh fs = flow <> before <> wrap fs <> after
      joined = case (stanza, unsnoc flow) of
        (Just i, Just (earlier, SStanza vs)) | i > 0 -> Just (earlier <> [SStanza (vs <> [rows])] <> after)
        (Just i, Just (earlier, SBoxed [SStanza vs])) | i > 0 -> Just (earlier <> [SBoxed [SStanza (vs <> [rows])]] <> after)
        _ -> Nothing
   in case (stanza, joined) of
        (_, Just result) -> result
        (Just _, Nothing) -> fresh [SStanza [rows]]
        (Nothing, Nothing) -> fresh [if heading then SHead rows else SPara rows]

unsnoc :: [x] -> Maybe ([x], x)
unsnoc [] = Nothing
unsnoc xs = Just (init xs, last xs)

main :: IO ()
main = withSystemTempDirectory "golem-number-text-dispatch" $ \tmp -> do
  writing <- maybe "horizontal" T.pack <$> lookupEnv "NUMBER_TEXT_DISPATCH_WRITING"
  alignment <- maybe "free" T.pack <$> lookupEnv "NUMBER_TEXT_DISPATCH_ALIGNMENT"
  TIO.writeFile (tmp </> "manifest.toml") "chapters = [\"a.gm\"]\n[metadata]\nid = \"urn:uuid:03520000-0000-4000-8000-000000000001\"\ntitle = \"0352 numbering fixture\"\nlanguage = \"ja\"\ndate = 2026-12-01\n[[metadata.creators]]\nname = \"Fixture\"\nrole = \"author\"\n[source]\nparagraph-separator = \"blank-line\"\n[targets.pdf]\n"
  TIO.writeFile (tmp </> "style.toml") $ T.replace "binding = \"left\"" (if writing == "vertical" then "binding = \"right\"" else "binding = \"left\"") $ T.replace "writing-mode = \"horizontal\"" ("writing-mode = \"" <> writing <> "\"") $ T.replace "alignment = \"free\"" ("alignment = \"" <> alignment <> "\"") "[page]\nsize = \"A5\"\nbinding = \"left\"\nwriting-mode = \"horizontal\"\n[page.grid]\nfont-size = \"10pt\"\ncharacters = 20\nlines = 20\nline-pitch = \"15pt\"\ncolumns = 1\nalignment = \"free\"\nposition = { top = \"18mm\", gutter = \"20mm\" }\n[fonts.body]\nja = \"NotoSerifJP-Regular.otf\"\n"
  TIO.appendFile (tmp </> "style.toml") "[color.swatches]\npale = { cmyk = [0,0,0,6] }\n[paragraph-styles.body]\npage-break = \"page\"\nkeep-with-next = 2\n[paragraph-styles.boxed]\nbackground = \"pale\"\npadding = \"2pt\"\n"
  TIO.writeFile (tmp </> "a.gm") "検証用の段落です。\n\n@style boxed\n別の段落です。\n"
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
        unless (null (F.bErrors built)) (error (show (F.bErrors built)))
        let emptyNumbered = F.Numbered 0 [] Map.empty Map.empty Map.empty [] Map.empty Map.empty Map.empty Map.empty Map.empty Map.empty Map.empty
            singles = [(unit, composed) | (key, unit) <- units, Just composed <- [Map.lookup key (F.cuSingles cu)], F.UPara {} <- [F.uKind unit]]
            (base, template) = case singles of
              first : _ -> first
              [] -> error "missing paragraph fixture"
            box = case [value | (unit, _) <- singles, Just value <- [F.uBox unit]] of
              first : _ -> first
              [] -> error "missing boxed fixture"
            keep = F.keepOf base
            priors =
              [ ("empty" :: String, [], []),
                ("stanza", [FStanza keep [[]]], [SStanza [[]]]),
                ("boxed-stanza", [FBoxed 97 0 0 [FStanza keep [[]]]], [SBoxed [SStanza [[]]]]),
                ("boxed-two-stanzas", [FBoxed 97 0 0 [FStanza keep [[]], FStanza keep [[]]]], [SBoxed [SStanza [[]], SStanza [[]]]])
              ]
            texts = [Text stanza heading boxedUnit flags | stanza <- [Nothing, Just 0, Just 1], heading <- [False, True], not (heading && isJust stanza), boxedUnit <- [False, True], flags <- [False, True]]
            alphabet = Space : texts
            verses = [Text stanza False boxedUnit flags | stanza <- [Just 0, Just 1], boxedUnit <- [False, True], flags <- [False, True]]
            sequences = replicateM 2 alphabet <> replicateM 3 alphabet <> replicateM 4 verses
            counts = cycle [1, 0, 2]
            call nb (Space, _) = nb {F.nuFlow = F.nuFlow nb <> [FSpace 0]}
            call nb (Text stanza heading boxedUnit flags, count) =
              let composed = template {F.cLines = take count (cycle (F.cLines template)), F.cActualIndents = Nothing}
                  kind = if heading then F.UHeading 1 "fixture" False else F.uKind base
                  unit = base {F.uKind = kind, F.uRules = (Nothing, Nothing), F.uBox = if boxedUnit then Just box else Nothing, F.uStanza = stanza}
               in F.numberText (F.bFlowEnv built) (flags, flags) unit composed nb
            rowsOf (Space, _) _ = []
            rowsOf (Text {}, count) next = [next .. next + count - 1]
        unless (isJust (fst (F.paraStartAndKeep base)) && snd (F.paraStartAndKeep base) == 2) (error "fixture must select both start and keep controls")
        when (null (F.cLines template)) (error "fixture must have composed rows")
        forM_ priors $ \(priorName, history, historyShape) ->
          forM_ sequences $ \events -> do
            let withCounts = zip events counts
                start = emptyNumbered {F.nuNext = 11, F.nuFlow = history}
                final = foldl' call start withCounts
                numbered = snd (foldl' (\(next, acc) ev -> let rows = rowsOf ev next in (next + length rows, acc <> [(fst ev, rows)])) (11 :: Int, []) withCounts)
                expected = foldl' (flip model) historyShape numbered
                actual = map shape (F.nuFlow final)
                expectedNext = 11 + sum [count | (Text {}, count) <- withCounts]
            unless (actual == expected && F.nuNext final == expectedNext) (error (show (priorName, events, actual, expected)))
        putStrLn ("root ADR 0352 I5: numberText dispatch " <> T.unpack writing <> "/" <> T.unpack alignment <> " = " <> show (length priors * length sequences) <> " event sequences; shapes, row IDs and counter follow the Lean step")
      (_, Left diagnostics) -> error (show diagnostics)
      (Nothing, _) -> error "fixture has no book"
