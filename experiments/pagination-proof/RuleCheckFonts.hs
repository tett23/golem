{-# LANGUAGE GHC2021 #-}
{-# LANGUAGE OverloadedStrings #-}

module Main where

import Control.Monad (join, unless)
import Data.Map.Strict qualified as Map
import Data.Text (Text)
import Data.Text qualified as T
import Golem.LayoutSpec (PageGeometry (..), Rect (..), pageGeometry)
import Golem.Length (Sp (..))
import Golem.Project.Style.Checks (parseStyle)
import Golem.Project.Style.Types (Grid (..), Page (..), ParaStyleDef (..), RuleSpec (..), Style (..), dimToSp, paraStyle)
import Golem.Syntax

-- | `RuleCheck.check`, with `lengthOf`, `outStart` and `outEnd`.
check :: Integer -> Integer -> Integer -> Integer -> Integer -> Bool -> Bool -> Integer -> Integer -> Integer -> Maybe Text
check measure startRoom endRoom room gap columned keepIn start len across
  | outS > startRoom || outE > endRoom || (not keepIn && across > room) = Just "仕上がりの線を超えます"
  | columned && 2 * max outS outE > gap = Just "段間の半分を超えます"
  | otherwise = Nothing
  where
    outS = max 0 (negate start)
    outE = max 0 (start + len - measure)

-- | The messages the model expects, in the order of the paragraph styles' rules before, then after.
expected :: Style -> PageGeometry -> Integer -> [Text]
expected style base gap =
  [ "段落スタイル " <> n <> " の罫線が" <> problem
  | (before, pick) <- [(True, psRuleBefore), (False, psRuleAfter)],
    n <- Map.keys (stParaStyles style),
    Just d <- [paraStyle style (Just n)],
    Just r <- [join (pick d)],
    Just problem <- [one before r]
  ]
  where
    fs = pgFontSize base
    at = unSp . dimToSp fs
    vertical = pgVertical base
    (Sp pw, Sp ph) = pgPageSize base
    side (Rect (Sp x) (Sp y) (Sp w) (Sp h)) = (x, pw - x - w, ph - y - h, y)
    (l1, r1, t1, b1) = side (pgTypeArea base)
    (l2, r2, t2, b2) = side (pgTypeAreaEven base)
    (ml, mr, mt, mb) = (min l1 l2, min r1 r2, min t1 t2, min b1 b2)
    (startRoom, endRoom) = if vertical then (mt, mb) else (ml, mr)
    (beforeRoom, afterRoom) = if vertical then (mr, ml) else (mt, mb)
    measure = case pgColumns base of
      Rect _ _ (Sp w) (Sp h) : _ -> if vertical then h else w
      [] -> 0
    columned = length (pgColumns base) > 1
    one before r =
      let start = at (rsStartIndent r)
          len = maybe (measure - start - maybe 0 at (rsEndIndent r)) at (rsLength r)
          inner = maybe 0 at (if before then rsSpaceAfter r else rsSpaceBefore r)
       in check measure startRoom endRoom (if before then beforeRoom else afterRoom) gap columned (rsKeepInColumn r) start len (inner + unSp (rsWeight r))

codeOf :: DiagnosticCode -> Text
codeOf (DiagnosticCode c) = c

baseText :: Text -> Text -> Text -> Int -> Text
baseText writing layout side cols =
  T.concat
    [ "[page]\nsize = \"A5\"\n",
      layout,
      "writing-mode = \"",
      writing,
      "\"\n[page.grid]\nfont-size = \"9pt\"\ncharacters = 18\nlines = 16\nline-pitch = \"16pt\"\ncolumns = ",
      T.pack (show cols),
      if cols > 1 then "\ncolumn-gap = \"2zw\"" else "",
      "\nalignment = \"free\"\nposition = { top = \"25mm\", ",
      side,
      " }\n[fonts.body]\nja = \"NotoSerifJP-Regular.otf\"\n"
    ]

data Outcome = Same (Maybe Text) | Unread | Differs String

compareOne :: Text -> Text -> Outcome
compareOne base extra = case (parseStyle (FileId 0) base, parseStyle (FileId 0) (base <> extra)) of
  (Right b, Right s) -> case pageGeometry (FileId 0) False b of
    Left _ -> Unread
    Right g ->
      let gap = maybe 0 (unSp . dimToSp (pgFontSize g)) (stPage s >>= pageGrid >>= gridColumnGap)
       in case (take 1 (expected s g gap), pageGeometry (FileId 0) False s) of
            ([], Right _) -> Same Nothing
            ([m], Left [d]) | codeOf (diagCode d) == "G07001", diagMessage d == m -> Same (Just m)
            (e, r) -> Differs (show e <> " vs " <> either (show . map diagMessage) (const "accepted") r)
  _ -> Unread

ruleText :: Text -> Text -> Text -> Text -> Text -> Text -> Text -> Text
ruleText key start len endIndent keep space weight =
  key
    <> " = { "
    <> T.intercalate ", " [k <> " = " <> v | (k, v) <- [("start-indent", q start), ("length", q len), ("end-indent", q endIndent), ("keep-in-column", keep), (if key == "rule-before" then "space-after" else "space-before", q space), ("weight", q weight)], not (T.null v), v /= "\"\""]
    <> " }\n"
  where
    q v = if T.null v then "" else "\"" <> v <> "\""

main :: IO ()
main = do
  let layouts = [("binding = \"left\"\n", "gutter = \"15mm\""), ("binding = \"right\"\n", "gutter = \"20mm\""), ("layout = \"single\"\n", "left = \"18mm\"")]
      rules =
        [ ruleText key start len endIndent keep space weight
        | key <- ["rule-before", "rule-after"],
          start <- ["", "-5mm", "-2zw", "-30mm", "2zw"],
          (len, endIndent) <- [("", ""), ("40mm", ""), ("200mm", ""), ("", "-3mm"), ("", "-1zw"), ("", "-40mm")],
          keep <- ["", "false"],
          space <- ["", "4mm", "40mm"],
          weight <- ["", "2pt"]
        ]
      others = ["", "[paragraph-styles.b]\n" <> ruleText "rule-after" "-1zw" "" "" "" "" ""]
      cases =
        [ (baseText writing layout side cols, "[paragraph-styles.a]\n" <> r <> o)
        | writing <- ["horizontal", "vertical"],
          (layout, side) <- layouts,
          cols <- [1, 2],
          r <- rules,
          o <- others
        ]
      outcomes = map (uncurry compareOne) cases
      differs = [(c, m) | (c, Differs m) <- zip cases outcomes]
      passed = length [() | Same Nothing <- outcomes]
      trim = length [() | Same (Just m) <- outcomes, "仕上がり" `T.isInfixOf` m]
      half = length [() | Same (Just m) <- outcomes, "段間" `T.isInfixOf` m]
      unread = length [() | Unread <- outcomes]
  unless (null differs) (error ("ruleChecks differs: " <> show (take 2 differs)))
  unless (passed > 0 && trim > 0 && half > 0) (error "the styles do not cover passing rules, rules out of the trim and rules over half the gap")
  putStrLn ("root ADR 0352 I5: paragraph rules of " <> show (passed + trim + half) <> " styles follow RuleCheck (" <> show passed <> " pass, " <> show trim <> " out of the trim, " <> show half <> " over half the gap); " <> show unread <> " without a type area or rejected by style.toml")
