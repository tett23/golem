{-# LANGUAGE GHC2021 #-}
{-# LANGUAGE LambdaCase #-}
{-# LANGUAGE OverloadedStrings #-}

module Main where

import Control.Monad (foldM, forM, unless)
import Data.Map.Strict qualified as Map
import Data.Maybe (isJust)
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
  FWrapped {fwId = i, fwBeside = ls} -> i : map lbId ls
  FContinued _ ls -> map lbId ls
  FParagraph _ ls -> map lbId ls
  FStanza _ vs -> map lbId (concat vs)
  FCode _ _ _ _ rows -> map lbId rows
  FDefTerm ls -> map lbId ls
  _ -> []

increasing :: [Int] -> Bool
increasing xs = and (zipWith (<) xs (drop 1 xs))

-- | `WrappedNumbering.apply` on IDs: the figure takes the counter, its
-- paragraphs the IDs after it, cut anywhere into the lines beside it and
-- the continued ones, the continued flow only when there are any.
model :: Int -> [Int] -> Int -> (Int, Int, [Int], Maybe [Int])
model next lengths cut =
  let rows = [next + 1 .. next + sum lengths]
   in (next, next + 1 + sum lengths, take cut rows, if null (drop cut rows) then Nothing else Just (drop cut rows))

manuscript :: (Int, Int, [Int]) -> T.Text
manuscript (width, before, lengths) =
  "前文です。" <> T.replicate before "ま" <> "\n\n@nonumber\n@figure tiny.jpg alt=\"fixture\" wrap=start width=" <> T.pack (show width) <> "zw\n\n"
    <> T.intercalate "\n\n" [T.replicate n "あ" | n <- lengths]
    <> "\n\n後の段落です。\n"

main :: IO ()
main = do
  writing <- maybe "horizontal" T.pack <$> lookupEnv "WRAPPED_WRITING"
  alignment <- maybe "free" T.pack <$> lookupEnv "WRAPPED_ALIGNMENT"
  let cases = [(width, before, lengths) | width <- [3, 6], before <- [0, 25], lengths <- [[5], [25], [25, 13], [40, 5, 30], [13, 13, 13, 13]]]
  results <- forM cases $ \fixture -> withSystemTempDirectory "golem-wrapped-numbering" $ \tmp -> do
    TIO.writeFile (tmp </> "manifest.toml") "chapters = [\"a.gm\"]\n[metadata]\nid = \"urn:uuid:03520000-0000-4000-8000-000000000001\"\ntitle = \"0352 numbering fixture\"\nlanguage = \"ja\"\ndate = 2026-12-01\n[[metadata.creators]]\nname = \"Fixture\"\nrole = \"author\"\n[source]\nparagraph-separator = \"blank-line\"\n[targets.pdf]\n"
    TIO.writeFile (tmp </> "style.toml") $ T.replace "binding = \"left\"" (if writing == "vertical" then "binding = \"right\"" else "binding = \"left\"") $ T.replace "writing-mode = \"horizontal\"" ("writing-mode = \"" <> writing <> "\"") $ T.replace "alignment = \"free\"" ("alignment = \"" <> alignment <> "\"") "[page]\nsize = \"A5\"\nbinding = \"left\"\nwriting-mode = \"horizontal\"\n[page.grid]\nfont-size = \"10pt\"\ncharacters = 20\nlines = 20\nline-pitch = \"15pt\"\ncolumns = 1\nalignment = \"free\"\nposition = { top = \"18mm\", gutter = \"20mm\" }\n[fonts.body]\nja = \"NotoSerifJP-Regular.otf\"\n"
    TIO.writeFile (tmp </> "a.gm") (manuscript fixture)
    copyFile "modules/golem-driver/test/fixtures/kanikosen/fonts/NotoSerifJP-Regular.otf" (tmp </> "NotoSerifJP-Regular.otf")
    copyFile "modules/golem-pdf/test/fixtures/tiny.jpg" (tmp </> "tiny.jpg")
    evaluateProject Dev tmp >>= \case
      Left e -> error (show (pfDiagnostics e))
      Right e -> case (evBook e, pageGeometry (FileId 0) False (evStyle e)) of
        (Just book, Right geom) -> do
          fonts <- loadFonts golemFontProvider (diskFiles tmp) (evStyleFile e) (evStyle e) [] >>= either (error . show) pure
          let inp = PdfInput (diskFiles tmp) (evProject e) (evStyle e) book False [] Map.empty Nothing (localStylesOf e) Map.empty (evStyleFile e) Map.empty (projectVarTexts (manifestVars (projectManifest (evProject e)))) (evStyleText e)
          images <- Map.mapMaybe (either (const Nothing) Just) <$> F.loadFigures inp
          built <- F.buildFlow inp geom fonts images Nothing (F.Assumed Map.empty Map.empty Map.empty Map.empty)
          let cu = F.bComposed built
              fe = F.bFlowEnv built
              emptyNumbered = F.Numbered 0 [] Map.empty Map.empty Map.empty [] Map.empty Map.empty Map.empty Map.empty Map.empty Map.empty Map.empty
              wrapped i = case Map.lookup i (F.cuFigures cu) of
                Just (pf, [], _, _) -> isJust (F.pfExclusion pf)
                _ -> False
          unless (null (F.bErrors built)) (error (show (F.bErrors built)))
          -- number every unit in document order, checking the wrapped figure's step against the model
          (final, checked) <-
            foldM
              ( \(nb, n) iu@(i, _) -> do
                  let nb' = F.numberUnit fe cu nb iu
                      added = drop (length (F.nuFlow nb)) (F.nuFlow nb')
                  if wrapped i
                    then do
                      let lengths = [length (F.cLines c) | (_, c, _, _, _) <- F.besideRows fe cu i]
                          (figure, next', beside, continued) = case added of
                            [FWrapped {fwId = f, fwBeside = bs}] -> (f, F.nuNext nb', map lbId bs, Nothing)
                            [FWrapped {fwId = f, fwBeside = bs}, FContinued _ cs] -> (f, F.nuNext nb', map lbId bs, Just (map lbId cs))
                            _ -> error ("unexpected flow of a wrapped figure: " <> show (length added))
                          expected = model (F.nuNext nb) lengths (length beside)
                      unless ((figure, next', beside, continued) == expected && not (null lengths)) (error (show (fixture, (figure, next', beside, continued), expected)))
                      pure (nb', n + 1)
                    else pure (nb', n)
              )
              (emptyNumbered, 0 :: Int)
              (F.bUnits built)
          let placed = sourceText (F.nuFlow final)
              cut = case [length bs | FWrapped {fwBeside = bs} <- F.nuFlow final] of
                c : _ -> c
                [] -> 0
              continued = not (null [() | FContinued {} <- F.nuFlow final])
          unless (checked == 1 && increasing placed && all (< F.nuNext final) placed) (error (show (fixture, checked, placed)))
          pure (cut, continued)
        (_, Left diagnostics) -> error (show diagnostics)
        (Nothing, _) -> error "fixture has no book"
  unless (any snd results && not (all snd results)) (error ("the fixtures must both continue and not continue: " <> show results))
  putStrLn ("root ADR 0352 I5: wrapped figures " <> T.unpack writing <> "/" <> T.unpack alignment <> " = " <> show (length results) <> " manuscripts; figure ID, beside and continued IDs, counter and placed order follow WrappedNumbering; cuts " <> show (map fst results))
