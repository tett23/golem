{-# LANGUAGE GHC2021 #-}
{-# LANGUAGE OverloadedStrings #-}

module Main where

import Control.Monad (unless)
import Data.Text (Text)
import Data.Text qualified as T
import Golem.Geometry (Rect (..))
import Golem.LayoutSpec (PageGeometry (..), pageGeometry)
import Golem.Length (Sp (..))
import Golem.Project.Style.Checks (parseStyle)
import Golem.Project.Style.Types (Dim (..), Grid (..), GridPosition (..), Page (..), PageLayout (..), Style (..), dimToSp, pageTrimSize)
import Golem.Syntax

-- | `HeadingBlock.roundHalfEven`.
roundHalfEven :: Integer -> Integer -> Integer
roundHalfEven a b
  | 2 * r < b = q
  | b < 2 * r = q + 1
  | even q = q
  | otherwise = q + 1
  where
    (q, r) = a `divMod` b

-- | `PageArea.Pos`.
data Pos = PGutter Integer | PLeft Integer | PRight Integer

-- | The geometry of `PageArea`: odd and even areas, their columns, the line grid, or nothing if not accepted.
model :: Integer -> Integer -> Bool -> Bool -> Integer -> Integer -> Integer -> Integer -> Integer -> Integer -> Integer -> Integer -> Pos -> Maybe (Rect, Rect, [Rect], [Rect], [Integer])
model pw ph vertical bindingRight fs pitch adv gap n nLines cols top pos
  | fs > 0 && n > 0 && nLines > 0 && cols > 0 && fs <= pitch && not (overflow odd') && not (overflow even') = Just (odd', even', columns odd', columns even', grid)
  | otherwise = Nothing
  where
    lineDepth = pitch * (nLines - 1) + fs
    len = adv * (n - 1) + fs
    extent = cols * len + (cols - 1) * gap
    (w, h) = if vertical then (lineDepth, extent) else (extent, lineDepth)
    gutterRight p = bindingRight == odd p
    areaOn p =
      let x = case pos of
            PLeft d -> d
            PRight d -> pw - d - w
            PGutter d -> if gutterRight p then pw - d - w else d
       in rect x (ph - top - h) w h
    odd' = areaOn (1 :: Int)
    even' = areaOn (2 :: Int)
    column r i
      | vertical = rect (sp (rectX r)) (sp (rectY r) + sp (rectH r) - ((i + 1) * len + i * gap)) (sp (rectW r)) len
      | otherwise = rect (sp (rectX r) + i * (len + gap)) (sp (rectY r)) len (sp (rectH r))
    columns r = map (column r) [0 .. cols - 1]
    lead = if vertical then fs `div` 2 else roundHalfEven (88 * fs) 100
    grid = [i * pitch + lead | i <- [0 .. nLines - 1]]
    overflow r = sp (rectX r) < 0 || sp (rectY r) < 0 || sp (rectX r) + sp (rectW r) > pw || sp (rectY r) + sp (rectH r) > ph
    rect x y w' h' = Rect (Sp x) (Sp y) (Sp w') (Sp h')
    sp = unSp

-- | The model's inputs, read from the parsed style with the earlier increments' `dimToSp`.
inputs :: Style -> Maybe (Integer, Integer, Bool, Bool, Integer, Integer, Integer, Integer, Integer, Integer, Integer, Integer, Pos)
inputs style = do
  page <- stPage style
  grid <- pageGrid page
  let (Sp pw, Sp ph) = pageTrimSize page
  fs <- case gridFontSize grid of
    Abs s -> Just s
    Zw _ -> Nothing
  let at = unSp . dimToSp fs
      pos = case gridPosition grid of
        GutterPosition d -> PGutter (at d)
        LeftPosition d -> PLeft (at d)
        RightPosition d -> PRight (at d)
  pure
    ( pw,
      ph,
      pageVertical page,
      pageLayout page == FacingRight,
      unSp fs,
      at (gridLinePitch grid),
      maybe (unSp fs) at (gridCharacterAdvance grid),
      maybe 0 at (gridColumnGap grid),
      toInteger (gridCharacters grid),
      toInteger (gridLines grid),
      toInteger (gridColumns grid),
      at (gridTop grid),
      pos
    )

styleText :: Text -> Text -> Text -> Text -> Int -> Int -> Text -> Int -> Text -> Text -> Text -> Text
styleText size writing layout fontSize chars nLines pitch cols advance top side =
  T.concat
    [ "[page]\nsize = ",
      size,
      "\n",
      layout,
      "writing-mode = \"",
      writing,
      "\"\n[page.grid]\nfont-size = \"",
      fontSize,
      "\"\ncharacters = ",
      T.pack (show chars),
      "\nlines = ",
      T.pack (show nLines),
      "\nline-pitch = \"",
      pitch,
      "\"\ncolumns = ",
      T.pack (show cols),
      if cols > 1 then "\ncolumn-gap = \"2zw\"" else "",
      if T.null advance then "" else "\ncharacter-advance = \"" <> advance <> "\"",
      "\nalignment = \"free\"\nposition = { top = \"",
      top,
      "\", ",
      side,
      " }\n[fonts.body]\nja = \"NotoSerifJP-Regular.otf\"\n"
    ]

codeOf :: DiagnosticCode -> Text
codeOf (DiagnosticCode c) = c

data Outcome = Same | Rejected | Differs String

compareOne :: Text -> Outcome
compareOne text = case parseStyle (FileId 0) text of
  Left _ -> Rejected
  Right style -> case (inputs style, pageGeometry (FileId 0) False style) of
    (Just (pw, ph, v, br, fs, pitch, adv, gap, n, ls, cols, top, pos), result) ->
      case (model pw ph v br fs pitch adv gap n ls cols top pos, result) of
        (Nothing, Left ds) | map (codeOf . diagCode) ds == ["G07001"] -> Same
        (Just (o, e, co, ce, g), Right geom)
          | (pgTypeArea geom, pgTypeAreaEven geom, pgColumns geom, pgColumnsEven geom, map unSp (pgLineGrid geom)) == (o, e, co, ce, g) -> Same
        (m, r) -> Differs (show (fmap (\(o, _, _, _, _) -> o) m) <> " vs " <> either (show . map (codeOf . diagCode)) (show . pgTypeArea) r)
    (Nothing, _) -> Differs "no inputs"

main :: IO ()
main = do
  let sizes = ["\"A5\"", "\"B6\"", "{ width = \"100mm\", height = \"150mm\" }"]
      layouts = [("binding = \"left\"\n", "gutter"), ("binding = \"right\"\n", "gutter"), ("layout = \"single\"\n", "left"), ("layout = \"single\"\n", "right")]
      cases =
        [ ((writing, layout <> side, cols), styleText size writing layout fontSize chars nLines pitch cols advance top (side <> " = \"" <> dist <> "\""))
        | size <- sizes,
          writing <- ["horizontal", "vertical"],
          (layout, side) <- layouts,
          (fontSize, pitch) <- [("9pt", "16pt"), ("13Q", "1.75zw"), ("10pt", "8pt")],
          chars <- [1, 10, 20],
          nLines <- [1, 12, 40],
          cols <- [1, 3],
          advance <- ["", "0.9zw"],
          top <- ["15mm", "-5mm"],
          dist <- ["15mm", "-3mm"]
        ]
      texts = map snd cases
      outcomes = map compareOne texts
      differs = [(t, m) | (t, Differs m) <- zip texts outcomes]
      same = length [() | Same <- outcomes]
      rejected = length [() | Rejected <- outcomes]
      acceptedKeys = [k | (k, t) <- cases, Right style <- [parseStyle (FileId 0) t], Right _ <- [pageGeometry (FileId 0) False style]]
      accepted = length acceptedKeys
      uncovered = [k | k <- nubKeys (map fst cases), k `notElem` acceptedKeys]
      nubKeys = foldr (\k ks -> if k `elem` ks then ks else k : ks) []
  unless (null differs) (error ("pageGeometry differs: " <> show (take 2 differs)))
  unless (accepted > 0 && accepted < same) (error "the styles do not cover both accepted and rejected geometries")
  unless (null uncovered) (error ("no accepted geometry for " <> show uncovered))
  putStrLn ("root ADR 0352 I5: pageGeometry of " <> show same <> " styles follows PageArea (" <> show accepted <> " accepted, " <> show (same - accepted) <> " G07001); " <> show rejected <> " styles rejected by style.toml")
