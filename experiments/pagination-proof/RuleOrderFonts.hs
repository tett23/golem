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
import Golem.Project.Style.Types (Grid (..), HeadingStyle (..), Page (..), ParaStyleDef (..), RuleSpec (..), Style (..), dimToSp, paraStyle)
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

-- | `RuleOrder.ordered`: the paragraph styles' rules before, then after, by name; then the headings by level, before then after.
ordered :: Style -> Sp -> [(Text, Sp, Bool, RuleSpec)]
ordered style fs =
  [ ("段落スタイル " <> n, maybe fs (dimToSp fs) (psSize d), before, r)
  | (before, pick) <- [(True, psRuleBefore), (False, psRuleAfter)],
    n <- Map.keys (stParaStyles style),
    Just d <- [paraStyle style (Just n)],
    Just r <- [join (pick d)]
  ]
    <> [ ("見出し " <> T.pack (show l), maybe fs (dimToSp fs) (hsSize h), before, r)
       | (l, h) <- Map.toList (stHeadings style),
         (before, Just r) <- [(True, hsRuleBefore h), (False, hsRuleAfter h)]
       ]

-- | `RuleOrder.firstProblem` of the messages the model expects.
expected :: Style -> PageGeometry -> Integer -> [Text]
expected style base gap =
  take 1 [owner <> " の罫線が" <> problem | (owner, size, before, r) <- ordered style fs, Just problem <- [one size before r]]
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
    -- along the line at the size of the rule's own style, across the lines at the size of the body
    one size before r =
      let atSize = unSp . dimToSp size
          start = atSize (rsStartIndent r)
          len = maybe (measure - start - maybe 0 atSize (rsEndIndent r)) atSize (rsLength r)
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

main :: IO ()
main = do
  let layouts = [("binding = \"left\"\n", "gutter = \"15mm\""), ("binding = \"right\"\n", "gutter = \"20mm\""), ("layout = \"single\"\n", "left = \"18mm\"")]
      options = ["", "false", "{ weight = \"1pt\" }", "{ start-indent = \"-40mm\" }", "{ start-indent = \"-2zw\" }", "{ start-indent = \"-1zw\" }", "{ keep-in-column = false, space-after = \"7zw\", space-before = \"7zw\" }"]
      rule key v = if T.null v then "" else key <> " = " <> v <> "\n"
      extras =
        [ "[paragraph-styles.a]\nsize = \"8pt\"\n" <> rule "rule-after" p
            <> "[headings.1]\nsize = \"14pt\"\n" <> rule "rule-before" h1b <> rule "rule-after" h1a
            <> "[headings.2]\n" <> rule "rule-before" h2b
        | p <- options,
          h1b <- options,
          h1a <- options,
          h2b <- ["", "{ start-indent = \"-40mm\" }", "{ start-indent = \"-1zw\" }"]
        ]
      cases = [(baseText writing layout side cols, e) | writing <- ["horizontal", "vertical"], (layout, side) <- layouts, cols <- [1, 2], e <- extras]
      outcomes = map (uncurry compareOne) cases
      differs = [(c, m) | (c, Differs m) <- zip cases outcomes]
      passed = length [() | Same Nothing <- outcomes]
      byParagraph = length [() | Same (Just m) <- outcomes, "段落スタイル" `T.isPrefixOf` m]
      byHeading1 = length [() | Same (Just m) <- outcomes, "見出し 1" `T.isPrefixOf` m]
      byHeading2 = length [() | Same (Just m) <- outcomes, "見出し 2" `T.isPrefixOf` m]
      unread = length [() | Unread <- outcomes]
  unless (null differs) (error ("ruleChecks differs: " <> show (take 2 differs)))
  unless (passed > 0 && byParagraph > 0 && byHeading1 > 0 && byHeading2 > 0) (error ("the styles do not cover passing rules and reports from paragraphs and both heading levels: " <> show (passed, byParagraph, byHeading1, byHeading2, unread)))
  putStrLn ("root ADR 0352 I5: paragraph and heading rules of " <> show (passed + byParagraph + byHeading1 + byHeading2) <> " styles follow RuleOrder (" <> show passed <> " pass; first reported by a paragraph " <> show byParagraph <> ", heading 1 " <> show byHeading1 <> ", heading 2 " <> show byHeading2 <> "); " <> show unread <> " without a type area or rejected by style.toml")
