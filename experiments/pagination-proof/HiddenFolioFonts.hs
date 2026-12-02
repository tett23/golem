{-# LANGUAGE GHC2021 #-}
{-# LANGUAGE OverloadedStrings #-}

module Main where

import Control.Monad (unless)
import Data.Maybe (isJust)
import Data.Text (Text)
import Data.Text qualified as T
import Golem.LayoutSpec (HiddenFolioGeometry (..), PageGeometry (..), Rect (..), pageGeometry)
import Golem.Length (Sp (..))
import Golem.Project.Style.Checks (parseStyle)
import Golem.Project.Style.Types (Dim (..), HiddenFolio (..), HiddenFolioPages (..), PageLayout (..), Style (..), effectiveHiddenFolio)
import Golem.Syntax

-- | `HiddenFolio.centre`.
centre :: Bool -> Integer -> Integer -> Int -> Integer
centre bindingRight pw gutter p = if bindingRight == odd p then pw - gutter else gutter

-- | `HiddenFolio.overlaps`.
overlaps :: Integer -> Integer -> Rect -> Bool
overlaps c size (Rect (Sp x) _ (Sp w) _) = c - size `div` 2 < x + w && c + size `div` 2 > x

-- | What the model expects with crop marks, given the geometry without them.
expected :: Style -> PageGeometry -> Either () (Maybe HiddenFolioGeometry)
expected style base = case (pgLayout base, effectiveHiddenFolio style) of
  (SinglePage, _) -> Right Nothing
  (_, HiddenFolio True pages (Abs (Sp size)) (Abs (Sp gutter)) _ _ _) ->
    let (Sp pw, _) = pgPageSize base
        br = pgLayout base == FacingRight
        areas = [(1, pgTypeArea base : maybe [] (pure . fst) (pgSidenotes base)), (2, pgTypeAreaEven base : maybe [] (pure . snd) (pgSidenotes base))]
     in if or [overlaps (centre br pw gutter p) size r | (p, rs) <- areas, r <- rs]
          then Left ()
          else Right (Just (HiddenFolioGeometry (Sp size) (Sp gutter) (pages == HiddenAll)))
  _ -> Right Nothing

codeOf :: DiagnosticCode -> Text
codeOf (DiagnosticCode c) = c

baseText :: Text -> Text -> Text -> Text
baseText layout side sidenote =
  T.concat
    [ "[page]\nsize = \"A5\"\n",
      layout,
      "[page.grid]\nfont-size = \"9pt\"\ncharacters = 30\nlines = 18\nline-pitch = \"16pt\"\nalignment = \"free\"\nposition = { top = \"20mm\", ",
      side,
      " }\n[fonts.body]\nja = \"NotoSerifJP-Regular.otf\"\n",
      sidenote
    ]

data Outcome = Same (Maybe Bool) | Unread | Differs String

compareOne :: Text -> Text -> Outcome
compareOne base extra = case (parseStyle (FileId 0) base, parseStyle (FileId 0) (base <> extra)) of
  (Right b, Right s) -> case pageGeometry (FileId 0) False b of
    Left _ -> Unread
    Right g -> case (expected s g, pageGeometry (FileId 0) True s, pageGeometry (FileId 0) False s) of
      (_, _, Right without) | isJust (pgHiddenFolio without) -> Differs "a hidden folio without crop marks"
      (Left (), Left ds, _) | map (codeOf . diagCode) ds == ["G07050"] -> Same (Just False)
      (Right hf, Right geom, _) | pgHiddenFolio geom == hf -> Same (fmap (const True) hf)
      (e, r, _) -> Differs (show e <> " vs " <> either (show . map (codeOf . diagCode)) (show . pgHiddenFolio) r)
  _ -> Unread

main :: IO ()
main = do
  let layouts = [("binding = \"left\"\n", "gutter = \"" <> g <> "\"") | g <- gutters] <> [("binding = \"right\"\n", "gutter = \"" <> g <> "\"") | g <- gutters] <> [("layout = \"single\"\n", "left = \"15mm\"")]
      gutters = ["4mm", "6mm", "7mm", "10mm", "16mm", "20mm"]
      sidenotes = [""] <> ["[sidenotes]\nside = \"" <> side <> "\"\nwidth = \"" <> w <> "\"\ngap = \"2mm\"\n[paragraph-styles.sidenote]\nsize = \"7pt\"\n" | side <- ["outside", "left", "right"], w <- ["10mm", "20mm"]]
      folios =
        [""]
          <> [ "[hidden-folio]\n" <> T.concat [k <> " = " <> v <> "\n" | (k, v) <- [("enabled", e), ("pages", pg), ("size", sz), ("gutter", gt)], not (T.null v)]
             | e <- ["", "false"],
               pg <- ["", "\"all\""],
               sz <- ["", "\"6pt\"", "\"12pt\""],
               gt <- ["", "\"3mm\"", "\"5mm\"", "\"9mm\""]
             ]
      cases = [(baseText layout side sn, f) | (layout, side) <- layouts, sn <- sidenotes, f <- folios]
      outcomes = map (uncurry compareOne) cases
      differs = [(c, m) | (c, Differs m) <- zip cases outcomes]
      placed = length [() | Same (Just True) <- outcomes]
      none' = length [() | Same Nothing <- outcomes]
      rejected = length [() | Same (Just False) <- outcomes]
      unread = length [() | Unread <- outcomes]
  unless (null differs) (error ("pageGeometry differs: " <> show (take 2 differs)))
  unless (placed > 0 && rejected > 0 && none' > 0) (error "the styles do not cover placed, absent and overlapping hidden folios")
  putStrLn ("root ADR 0352 I5: hidden folios of " <> show (placed + none' + rejected) <> " styles follow HiddenFolio (" <> show placed <> " placed, " <> show none' <> " none, " <> show rejected <> " G07050); " <> show unread <> " without a type area or rejected by style.toml")
