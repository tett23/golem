{-# LANGUAGE GHC2021 #-}
{-# LANGUAGE OverloadedStrings #-}

module Main where

import Control.Monad (unless)
import Data.Map.Strict qualified as Map
import Data.Text (Text)
import Data.Text qualified as T
import Golem.LayoutSpec (Align (..), Anchor (..), MasterGeometry (..), PageGeometry (..), Rect (..), pageGeometry, runningHeadBaselines)
import Golem.Length (Sp (..))
import Golem.Project.Style.Checks (parseStyle)
import Golem.Project.Style.Types (Page (..), PageLayout (..), Style (..), pageTrimSize)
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

-- | `RunningHead.anchorY` and `anchorX`.
anchor :: Integer -> Bool -> Text -> Int -> Rect -> Anchor
anchor ph bindingRight pos p (Rect (Sp x) (Sp y) (Sp w) (Sp h)) =
  let (vert, horiz) = T.breakOn "-" pos
      ay = if vert == "top" then (y + h + ph) `div` 2 else y `div` 2
      gutterLeft = bindingRight /= odd p
      (ax, al) = case horiz of
        "-left" -> (x, AlignStart)
        "-right" -> (x + w, AlignEnd)
        "-outside" -> if gutterLeft then (x + w, AlignEnd) else (x, AlignStart)
        "-inside" -> if gutterLeft then (x, AlignStart) else (x + w, AlignEnd)
        _ -> (x + w `div` 2, AlignCenter)
   in Anchor (Sp ax) (Sp ay) al

-- | `RunningHead.fits` with `line`: the highest and the lowest line's em box on the page.
fits :: Integer -> Integer -> Integer -> Integer -> Integer -> Bool
fits ph pitch size ay n =
  let above = roundHalfEven (88 * size) 100
      headAt = 2 * ay > ph
      line i = if headAt then ay + (n - 1 - i) * pitch else ay - i * pitch
   in line 0 + above <= ph && line (n - 1) - (size - above) >= 0

-- | `RunningHead.baselines`.
baselines :: Integer -> Integer -> Integer -> Integer -> [Integer]
baselines ph pitch ay n =
  let headAt = 2 * ay > ph
   in [if headAt then ay + (n - 1 - i) * pitch else ay - i * pitch | i <- [0 .. n - 1]]

codeOf :: DiagnosticCode -> Text
codeOf (DiagnosticCode c) = c

baseText :: Text -> Text -> Text -> Text -> Int -> Text
baseText writing layout side top nLines =
  T.concat
    [ "[page]\nsize = \"A5\"\n",
      layout,
      "writing-mode = \"",
      writing,
      "\"\n[page.grid]\nfont-size = \"9pt\"\ncharacters = 20\nlines = ",
      T.pack (show nLines),
      "\nline-pitch = \"16pt\"\nalignment = \"free\"\nposition = { top = \"",
      top,
      "\", ",
      side,
      " }\n[fonts.body]\nja = \"NotoSerifJP-Regular.otf\"\n"
    ]

lineList :: Int -> Text
lineList n = "[" <> T.intercalate ", " (replicate n "\"{heading.1.short}\"") <> "]"

data Outcome = Same Bool | Unread | Differs String

compareOne :: Text -> (Text, Int, Int, Maybe Text) -> Outcome
compareOne base (pos, nOdd, nEven, folio) =
  let extra =
        "[masters.body]\nrunning-head = { position = \"" <> pos <> "\", "
          <> (if nOdd == nEven then "content = " <> lineList nOdd else "odd = " <> lineList nOdd <> ", even = " <> lineList nEven)
          <> " }\n"
          <> maybe "" (\f -> "folio = { position = \"" <> f <> "\", format = \"{n}\" }\n") folio
   in case (parseStyle (FileId 0) base, parseStyle (FileId 0) (base <> extra)) of
        (Right b, Right s) -> case (pageGeometry (FileId 0) False b, stPage s) of
          (Right g, Just page) ->
            let (_, Sp ph) = pageTrimSize page
                br = pageLayout page == FacingRight
                a1 = anchor ph br pos 1 (pgTypeArea g)
                a2 = anchor ph br pos 2 (pgTypeAreaEven g)
                folioAnchors = (\f -> (anchor ph br f 1 (pgTypeArea g), anchor ph br f 2 (pgTypeAreaEven g))) <$> folio
                pitch = unSp (pgLinePitch g)
                size = unSp (pgFontSize g)
                ok = fits ph pitch size (unSp (anY a1)) (toInteger nOdd) && fits ph pitch size (unSp (anY a2)) (toInteger nEven)
             in case pageGeometry (FileId 0) False s of
                  Left ds | not ok, map (codeOf . diagCode) ds == ["G07052"] -> Same False
                  Right geom
                    | ok,
                      Just mg <- Map.lookup "body" (pgMasters geom),
                      Just (_, _, e1, e2) <- mgRunningHead mg,
                      (e1, e2) == (a1, a2),
                      fmap (\(_, f1, f2) -> (f1, f2)) (mgFolio mg) == folioAnchors,
                      map unSp (runningHeadBaselines (Sp ph) (Sp pitch) e1 nOdd) == baselines ph pitch (unSp (anY a1)) (toInteger nOdd),
                      map unSp (runningHeadBaselines (Sp ph) (Sp pitch) e2 nEven) == baselines ph pitch (unSp (anY a2)) (toInteger nEven) ->
                        Same True
                  r -> Differs (show (ok, a1, a2) <> " vs " <> either (show . map (codeOf . diagCode)) (show . Map.lookup "body" . pgMasters) r)
          _ -> Unread
        _ -> Unread

main :: IO ()
main = do
  let layouts = [("binding = \"left\"\n", "gutter = \"15mm\""), ("binding = \"right\"\n", "gutter = \"15mm\""), ("layout = \"single\"\n", "left = \"15mm\""), ("layout = \"single\"\n", "right = \"30mm\"")]
      positions = [v <> "-" <> h | v <- ["top", "bottom"], h <- ["outside", "inside", "center", "left", "right"]]
      cases =
        [ (baseText writing layout side top nLines, (pos, nOdd, nEven, folio))
        | writing <- ["horizontal", "vertical"],
          (layout, side) <- layouts,
          top <- ["3mm", "7mm", "12mm", "25mm", "40mm"],
          nLines <- [12, 24],
          pos <- positions,
          (nOdd, nEven) <- [(n, n) | n <- [1 .. 12]] <> [(1, 6), (6, 1)],
          folio <- [Nothing, Just "bottom-outside", Just "top-center"]
        ]
          -- foot and head margins of a few points: the descender or the ascender of the outermost line decides
          <> [ (T.replace "size = \"A5\"" "size = { width = \"420pt\", height = \"600pt\" }" (baseText "horizontal" layout side top 18), (pos, n, n, Nothing))
             | (layout, side) <- layouts,
               top <- ["2pt", "8pt", "15pt", "16pt", "316pt", "317pt", "318pt", "319pt", "320pt"],
               pos <- positions,
               n <- [1, 2]
             ]
      outcomes = map (uncurry compareOne) cases
      differs = [(c, m) | (c, Differs m) <- zip cases outcomes]
      accepted = length [() | Same True <- outcomes]
      rejected = length [() | Same False <- outcomes]
      unread = length [() | Unread <- outcomes]
  unless (null differs) (error ("pageGeometry differs: " <> show (take 2 differs)))
  unless (accepted > 0 && rejected > 0) (error "the styles do not cover both fitting running heads and G07052")
  putStrLn ("root ADR 0352 I5: running heads and folios of " <> show (accepted + rejected) <> " styles follow RunningHead (" <> show accepted <> " accepted, " <> show rejected <> " G07052); " <> show unread <> " without a type area or rejected by style.toml")
