{-# LANGUAGE GHC2021 #-}
{-# LANGUAGE OverloadedStrings #-}

module Main where

import Control.Monad (unless)
import Data.Maybe (fromMaybe)
import Data.Text (Text)
import Data.Text qualified as T
import Golem.Geometry (Rect (..))
import Golem.LayoutSpec (PageGeometry (..), pageGeometry)
import Golem.Length (Sp (..))
import Golem.Project.Style.Checks (parseStyle)
import Golem.Project.Style.Types (Grid (..), Page (..), PageLayout (..), RuleSpec (..), SidenoteStyle (..), Style (..), dimToSp, pageTrimSize)
import Golem.Syntax

-- | `SidenoteArea.placeOn`.
placeOn :: Text -> Bool -> Integer -> Integer -> Int -> Rect -> Rect
placeOn side bindingRight w g p (Rect (Sp x) y (Sp rw) h) = case side of
  "left" -> leftOf
  "right" -> rightOf
  _ -> if bindingRight == odd p then leftOf else rightOf
  where
    leftOf = Rect (Sp (x - g - w)) y (Sp w) h
    rightOf = Rect (Sp (x + rw + g)) y (Sp w) h

-- | `SidenoteArea.separatorLines`.
separatorLines :: Integer -> Integer -> Integer -> Maybe Integer -> Maybe Integer -> Integer
separatorLines _ _ _ Nothing Nothing = 1
separatorLines fs pitch weight before after =
  let need = fromMaybe 0 before + weight + fromMaybe 0 after - (pitch - fs)
   in max 1 (negate (negate need `div` pitch))

overflow :: Integer -> Integer -> Rect -> Bool
overflow pw ph (Rect (Sp x) (Sp y) (Sp w) (Sp h)) = x < 0 || y < 0 || x + w > pw || y + h > ph

-- | What the model expects of a style with sidenotes and a rule, given the geometry without them.
expected :: Style -> PageGeometry -> Either () (Maybe (Rect, Rect), Integer)
expected style base = do
  page <- maybe (Left ()) Right (stPage style)
  grid <- maybe (Left ()) Right (pageGrid page)
  let (Sp pw, Sp ph) = pageTrimSize page
      fs = pgFontSize base
      at = unSp . dimToSp fs
      cols = gridColumns grid
      columnLength = case pgColumns base of
        Rect _ _ (Sp w) (Sp h) : _ -> if pgVertical base then h else w
        [] -> 0
      bindingRight = pageLayout page == FacingRight
  sidenotes <- case stSidenotes style of
    Nothing -> Right Nothing
    Just sn
      | pgVertical base || cols > 1 -> Left ()
      | otherwise ->
          let so = placeOn (snSide sn) bindingRight (at (snWidth sn)) (at (snGap sn)) 1 (pgTypeArea base)
              se = placeOn (snSide sn) bindingRight (at (snWidth sn)) (at (snGap sn)) 2 (pgTypeAreaEven base)
           in if overflow pw ph so || overflow pw ph se then Left () else Right (Just (so, se))
  separator <- case stNotesRule style of
    Nothing -> Right 1
    Just rule
      | maybe 0 at (rsLength rule) > columnLength -> Left ()
      | otherwise -> Right (separatorLines (unSp fs) (unSp (pgLinePitch base)) (unSp (rsWeight rule)) (at <$> rsSpaceBefore rule) (at <$> rsSpaceAfter rule))
  pure (sidenotes, separator)

codeOf :: DiagnosticCode -> Text
codeOf (DiagnosticCode c) = c

baseText :: Text -> Text -> Text -> Int -> Text
baseText writing layout side cols =
  T.concat
    [ "[page]\nsize = \"A5\"\n",
      layout,
      "writing-mode = \"",
      writing,
      "\"\n[page.grid]\nfont-size = \"9pt\"\ncharacters = 20\nlines = 18\nline-pitch = \"16pt\"\ncolumns = ",
      T.pack (show cols),
      if cols > 1 then "\ncolumn-gap = \"2zw\"" else "",
      "\nalignment = \"free\"\nposition = { top = \"20mm\", ",
      side,
      " }\n[fonts.body]\nja = \"NotoSerifJP-Regular.otf\"\n"
    ]

data Outcome = Same Bool | Unread | NoBase | Differs String

compareOne :: Text -> Text -> Outcome
compareOne base extra = case (parseStyle (FileId 0) base, parseStyle (FileId 0) (base <> extra)) of
  (Right b, Right s) -> case pageGeometry (FileId 0) False b of
    Left _ -> NoBase
    Right g -> case (expected s g, pageGeometry (FileId 0) False s) of
      (Left (), Left ds) | map (codeOf . diagCode) ds == ["G07001"] -> Same False
      (Right (sn, sep), Right geom) | (pgSidenotes geom, toInteger (pgNoteSeparator geom)) == (sn, sep) -> Same True
      (e, r) -> Differs (show e <> " vs " <> either (show . map (codeOf . diagCode)) (\geom -> show (pgSidenotes geom, pgNoteSeparator geom)) r)
  _ -> Unread

main :: IO ()
main = do
  let layouts = [("binding = \"left\"\n", "gutter = \"15mm\""), ("binding = \"right\"\n", "gutter = \"15mm\""), ("layout = \"single\"\n", "left = \"15mm\""), ("layout = \"single\"\n", "right = \"30mm\"")]
      sidenotes =
        [""]
          <> [ "[sidenotes]\nside = \"" <> side <> "\"\nwidth = \"" <> w <> "\"\ngap = \"" <> g <> "\"\n[paragraph-styles.sidenote]\nsize = \"7pt\"\n"
             | side <- ["", "outside", "left", "right"],
               w <- ["20mm", "60mm"],
               g <- ["0mm", "4mm"]
             ]
      rules =
        [""]
          <> [ "[notes.rule]\n" <> T.concat [k <> " = \"" <> v <> "\"\n" | (k, v) <- [("length", l), ("weight", wt), ("space-before", b), ("space-after", a)], not (T.null v)]
             | l <- ["", "30mm", "180pt", "200mm"],
               wt <- ["", "1pt"],
               b <- ["", "0pt", "3pt", "14pt"],
               a <- ["", "5pt", "1zw"]
             ]
      cases =
        [ (baseText writing layout side cols, sn <> T.replace "side = \"\"\n" "" r)
        | writing <- ["horizontal", "vertical"],
          (layout, side) <- layouts,
          cols <- [1, 2],
          sn <- map (T.replace "side = \"\"\n" "") sidenotes,
          r <- rules
        ]
      outcomes = map (uncurry compareOne) cases
      differs = [(c, m) | (c, Differs m) <- zip cases outcomes]
      accepted = length [() | Same True <- outcomes]
      rejected = length [() | Same False <- outcomes]
      unread = length [() | Unread <- outcomes]
      noBase = length [() | NoBase <- outcomes]
      withSidenotes = length [() | ((_, e), Same True) <- zip cases outcomes, "[sidenotes]" `T.isInfixOf` e]
      withSpaces = length [() | ((_, e), Same True) <- zip cases outcomes, "space-" `T.isInfixOf` e]
  unless (null differs) (error ("pageGeometry differs: " <> show (take 2 differs)))
  unless (withSidenotes > 0 && withSpaces > 0 && rejected > 0) (error "the styles do not cover sidenotes, spaced rules and G07001")
  putStrLn ("root ADR 0352 I5: sidenote columns and footnote separators of " <> show (accepted + rejected) <> " styles follow SidenoteArea (" <> show accepted <> " accepted, " <> show withSidenotes <> " with sidenotes, " <> show withSpaces <> " with spaced rules; " <> show rejected <> " G07001); " <> show unread <> " rejected by style.toml, " <> show noBase <> " without a type area")
