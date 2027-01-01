{- | [page.die] of a style on its first page (root ADR 0843): the die in
the coordinates of the trimmed page, and the plate its lines are drawn on.
-}
module Golem.Project.Style.Die
  ( styleDie,
    dieCutPlates,
    diePlate,
    dieChecks,
    dieProductionProblem,
  )
where

import Control.Monad (guard)
import Data.Bifunctor (bimap)
import Data.Map.Strict qualified as Map
import Data.Maybe (isNothing)
import Data.Text (Text)
import Golem.Geometry
import Golem.Project.Die
import Golem.Project.Style.Types
import Toml.Schema (Scope (..))

{- | The die of the first page, its origin at the lower left of the trimmed
page, or the faults of its shape: nothing when there is no [page.die] or a
path it names is not there.
-}
styleDie :: Style -> Maybe (Either [DieFault] Die)
styleDie style = do
  DieDef shape windows <- stPageDie style
  page <- stPage style
  let (w, h) = pageTrimSize page
      -- the paths go down from the top; the ones from the other side of the page are mirrored as they are drawn
      place name = do
        def <- Map.lookup name (stPaths style)
        let x' = if mirrored (pageLayout page) (pdXFrom def) then (w -) else id
        mapPath (bimap x' (h -)) <$> pdPath def
      corners radius which = (radius, if which == AllCorners then [minBound ..] else foreCorners (pageLayout page))
  outline <- case shape of
    Outline name -> Just <$> place name
    _ -> Just Nothing
  resolveDie (Rect 0 0 w h) outline (case shape of Rounded radius which -> Just (corners radius which); _ -> Nothing) <$> traverse place windows
  where
    -- the gutter of the first page is on the left of a book bound on the left
    mirrored layout from = (from == FromInside && layout == FacingRight) || (from == FromOutside && layout == FacingLeft)
    foreCorners = \case
      FacingLeft -> [TopRight, BottomRight]
      FacingRight -> [TopLeft, BottomLeft]
      SinglePage -> []

-- | The plates of cutting lines of a sheet of panels, which is one page that is not bound.
dieCutPlates :: Style -> [Text]
dieCutPlates style = case pageSizeSpec <$> stPage style of
  Just (PanelSize _ _) -> [plateName plate | plate <- Map.elems (stPlates style), plateRole plate == "cut"]
  _ -> []

-- | The plate the lines of the die are drawn on; without it they have a PDF of their own.
diePlate :: Style -> Maybe Text
diePlate style = do
  die <- stPageDie style
  guard (drawsLine die)
  case dieCutPlates style of
    [name] -> Just name
    _ -> Nothing

-- | What is wrong with [page.die], each with its code and its keys.
dieChecks :: Style -> [(Text, Text, [Scope], Text)]
dieChecks style = case stPageDie style of
  Nothing -> []
  Just die@(DieDef shape windows) ->
    let named = [(["outline"], name) | Outline name <- [shape]] <> [(["windows"], name) | name <- windows]
        facing = maybe False ((/= SinglePage) . pageLayout) (stPage style)
     in [("G03013", "", at keys, "型に使うパスが [paths] にありません: " <> name) | (keys, name) <- named, Map.notMember name (stPaths style)]
          <> [ ("G03144", "", at keys, "見開きモードで型に使うパス " <> name <> " の x-from は、inside か outside にします。紙の表と裏は同じ位置で切れます")
             | facing,
               (keys, name) <- named,
               Just def <- [Map.lookup name (stPaths style)],
               pdXFrom def == FromLeft
             ]
          <> [("G03357", "", at [], "role = \"cut\" の版が二つ以上あり、型の線を描く版が決まりません") | drawsLine die, _ : _ : _ <- [dieCutPlates style]]
          <> [(faultCode fault, "", at (keysOf fault), faultMessage fault) | Just (Left faults) <- [styleDie style], fault <- faults]
  where
    at keys = map ScopeKey ("page" : "die" : keys)
    keysOf = \case
      NotOneClosed OutlinePart -> ["outline"]
      TouchesItself OutlinePart -> ["outline"]
      OffTrim -> ["outline"]
      RadiusTooLarge -> ["corner-radius"]
      _ -> ["windows"]

{- | G03352: without [production] nothing tells the printer of the die, but
for a sheet of panels whose lines are all on its plate of cutting lines.
-}
dieProductionProblem :: Style -> Maybe Text
dieProductionProblem style = do
  DieDef shape _ <- stPageDie style
  guard (isNothing (diePlate style) || rounded shape)
  pure "[page.die] の型を伝える production.json がありません。manifest.toml に [production] を書きます"
  where
    rounded = \case
      Rounded _ _ -> True
      _ -> False
