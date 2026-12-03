{-# LANGUAGE GHC2021 #-}
{-# LANGUAGE LambdaCase #-}
{-# LANGUAGE OverloadedStrings #-}

-- Root ADR 0352: golem-typeset's stanzas against the copy's join of the
-- verse lines (JobsRunsStanza.joinStanzas); see check-built-first-ids.sh.
-- Each verse of golem-typeset's flows is split into a flow of its own,
-- tagged with the unit of its first line, and joining them again as
-- joinStanzas joins them gives golem-typeset's flows back.
module Main where

import Control.Monad (unless)
import Data.Map.Strict qualified as Map
import Data.Maybe (isJust, listToMaybe)
import Data.Text qualified as T
import Data.Text.IO qualified as TIO
import Golem.Evaluate
import Golem.Layout.Paginate (FlowAt (..), LineBox (..))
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

-- | `stanzaRows`: the verses of an FStanza, alone or alone in an FBoxed.
stanzaRows :: FlowAt p -> Maybe [[LineBox]]
stanzaRows = \case
  FStanza _ vs -> Just vs
  FBoxed _ _ _ [FStanza _ vs] -> Just vs
  _ -> Nothing

-- | `addRows`: add verses to an FStanza, alone or alone in an FBoxed.
addRows :: [[LineBox]] -> FlowAt p -> FlowAt p
addRows r = \case
  FStanza k vs -> FStanza k (vs <> r)
  FBoxed b kb ka [FStanza k vs] -> FBoxed b kb ka [FStanza k (vs <> r)]
  f -> f

-- | `joinStanzas`: each verse line after the first (`cont` of its unit) in
-- the stanza before it.
joinStanzas :: (Int -> Bool) -> [(Int, FlowAt p)] -> [(Int, FlowAt p)]
joinStanzas _ [] = []
joinStanzas cont (e : rest) = case joinStanzas cont rest of
  [] -> [e]
  h : tl
    | joins e h -> (fst e, addRows (maybe [] id (stanzaRows (snd h))) (snd e)) : tl
    | otherwise -> e : h : tl
  where
    joins x y = isJust (stanzaRows (snd x)) && isJust (stanzaRows (snd y)) && cont (fst y)

-- | A flow as its constructor and the ids of its verses or lines.
shape :: FlowAt p -> (T.Text, [[Int]])
shape = \case
  FStanza _ vs -> ("stanza", map (map lbId) vs)
  FBoxed _ _ _ [FStanza _ vs] -> ("boxed stanza", map (map lbId) vs)
  FParagraph _ ls -> ("paragraph", [map lbId ls])
  _ -> ("other", [])

main :: IO ()
main =
  withSystemTempDirectory "golem-stanza" $ \tmp -> do
    TIO.writeFile (tmp </> "manifest.toml") "chapters = [\"a.gm\"]\n[metadata]\nid = \"urn:uuid:03520000-0000-4000-8000-000000000003\"\ntitle = \"0352 stanza fixture\"\nlanguage = \"ja\"\ndate = 2026-12-03\n[[metadata.creators]]\nname = \"Fixture\"\nrole = \"author\"\n[source]\nparagraph-separator = \"blank-line\"\n[targets.pdf]\n"
    TIO.writeFile (tmp </> "style.toml") "[page]\nsize = \"A5\"\nbinding = \"left\"\nwriting-mode = \"horizontal\"\n[page.grid]\nfont-size = \"10pt\"\ncharacters = 12\nlines = 30\nline-pitch = \"15pt\"\ncolumns = 1\nalignment = \"free\"\nposition = { top = \"18mm\", gutter = \"20mm\" }\n[fonts.body]\nja = \"NotoSerifJP-Regular.otf\"\n[paragraph-styles.tight]\nbased-on = \"verse\"\nspace-before = 0\nspace-after = 0\nspace-between = 0\n"
    -- A paragraph; a stanza of three verse lines, the last of two lines;
    -- a stanza of one line and a stanza of two right after it, with no
    -- space between them; a paragraph; and a wrapped figure with a stanza
    -- of eight verse lines from beside it.
    TIO.writeFile (tmp </> "a.gm") ("前文です。\n\n@style verse\n  あいう\n  かきく\n  " <> T.replicate 18 "さ" <> "\n\n@style tight\n  たちつ\n\n@style tight\n  なにぬ\n  はひふ\n\n後文です。\n\n@nonumber\n@figure tiny.jpg alt=\"wrapped\" wrap=start width=3zw\n\n@style tight\n  まみむ\n  めもや\n  ゆよら\n  りるれ\n  ろわを\n  " <> T.replicate 20 "ん" <> "\n  あかさ\n  たなは\n")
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
              unitOfFirst = Map.fromList [(first, unit) | (unit, first) <- Map.toList (F.bUnitFirsts built)]
              stanzaOf = Map.fromList [(i, F.uStanza u) | (i, u) <- F.bUnits built]
              -- the verse lines after the first
              cont i = maybe False (> 0) (Map.findWithDefault Nothing i stanzaOf)
              unitOf v = case v of
                l : _ -> Map.findWithDefault (-1) (lbId l) unitOfFirst
                [] -> -1
              -- each verse a flow of its own, tagged with its unit; the
              -- first stays in the flow (and its box), the rest are bare
              split = \case
                FStanza k (v : vs) -> (unitOf v, FStanza k [v]) : [(unitOf w, FStanza k [w]) | w <- vs]
                FBoxed b kb ka [FStanza k (v : vs)] -> (unitOf v, FBoxed b kb ka [FStanza k [v]]) : [(unitOf w, FStanza k [w]) | w <- vs]
                f -> [(-1, f)]
              tagged = concatMap split flows
              rejoined = map (shape . snd) (joinStanzas cont tagged)
              stanzas = [vs | ("stanza", vs) <- map shape flows]
              verseUnits = length [() | (_, Just _) <- Map.toList stanzaOf]
              adjacent = or (zipWith (\a b -> fst (shape a) == "stanza" && fst (shape b) == "stanza") flows (drop 1 flows))
          mapM_ (\(name, vs) -> putStrLn (T.unpack name <> " " <> show vs)) (map shape flows)
          unless (map shape flows == rejoined) (error ("the stanzas joined differ from golem-typeset's: " <> show rejoined))
          -- the verse lines beside the wrapped figure are its FWrapped and
          -- FContinued, not stanzas
          let besideIds = concat [i : map lbId ls | FWrapped i _ _ _ ls <- flows] <> concat [map lbId ls | FContinued _ ls <- flows]
              besideVerses = length [() | (i, Just _) <- Map.toList stanzaOf, Just first <- [Map.lookup i (F.bUnitFirsts built)], first `elem` besideIds]
          -- the fixture: three stanzas, of three, one and two verses, the
          -- last verse of the first of two lines, two of them next to each
          -- other, verse lines beside a wrapped figure, and every other
          -- verse line a verse of a stanza
          unless (map length stanzas == [3, 1, 2] && map length (concat (take 1 stanzas)) == [1, 1, 2] && adjacent
              && besideVerses > 0 && verseUnits == sum (map length stanzas) + besideVerses)
            (error ("fixture shape: " <> show (stanzas, adjacent, verseUnits, besideVerses)))
          -- H1 (StanzaRaw): a verse line after the first has ids, and so has
          -- the line before it, under the same owner (listToMaybe . itemPaths)
          let units = Map.fromList (F.bUnits built)
              firsts = F.bUnitFirsts built
              h1 = [ (i, ok)
                   | (i, u) <- F.bUnits built, cont i,
                     let ok = i > 0 && Map.member i firsts && Map.member (i - 1) firsts
                           && fmap (listToMaybe . F.itemPaths) (Map.lookup (i - 1) units) == Just (listToMaybe (F.itemPaths u))
                   ]
              -- H2 (NextStanzas): a stanza next to the stanza of a verse line
              -- after the first is of that line or of the line before it
              h2 = [ (fst a, fst b) | (a, b) <- zip tagged (drop 1 tagged), isJust (stanzaRows (snd a)), isJust (stanzaRows (snd b)), cont (fst b) ]
          unless (not (null h1) && all snd h1) (error ("H1 fails: " <> show h1))
          unless (not (null h2) && all (\(x, y) -> x == y || x + 1 == y) h2) (error ("H2 fails: " <> show h2))
          putStrLn ("H1 holds at " <> show (length h1) <> " verse lines after the first, H2 at " <> show (length h2) <> " stanzas next to them, " <> show besideVerses <> " verse lines beside a figure")
          putStrLn ("root ADR 0352 I5: " <> show (length tagged - length flows) <> " verse lines after the first join the stanza before them as joinStanzas joins them")
        _ -> error "fixture evaluation or geometry failed"
