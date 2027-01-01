-- | 'solvedBefore' with one of its conditions taken out (the mutants of the differential test).
module Mutants (Mutant (..), mutants, heldFields, moveIdsBut, leaks) where

import Data.List (isPrefixOf)
import Data.Map.Strict qualified as Map
import Data.Maybe
import Golem.Layout.Paginate
import Golem.Layout.Paginate.BookParts (flowSlotIds)
import Golem.Layout.Paginate.Decide (afterPageFigure)
import Golem.Layout.Paginate.State
import Golem.Layout.Paginate.Types

data Mutant = Mutant {muName :: String, muTake :: Taker, muLeak :: Maybe String}

data Off = Off
  { oMore, oFlows, oState, oFigurePage, oDone, oEven, oPage1, oHard :: Bool,
    -- | the fields of 'holdsNoId' not looked at, before and after the interval
    oFrom, oOut :: [String],
    oLeak :: String
  }

none :: Off
none = Off False False False False False False False False [] [] ""

-- | The fields of 'holdsNoId', each with whether it holds nothing.
heldFields :: [(String, St -> Bool)]
heldFields =
  [ ("sSlots", null . sSlots),
    ("sTables", null . sTables),
    ("sRules", null . sRules),
    ("sJoin", isNothing . sJoin),
    ("sDeferred", null . sDeferred),
    ("sDeferredOrigins", Map.null . sDeferredOrigins),
    ("sBox", isNothing . sBox),
    ("sBoxes", null . sBoxes),
    ("sNoBreak", null . sNoBreak),
    ("sDone", \st -> all ((< sPage st) . poNumber) (take 1 (sDone st)))
  ]

takeBy :: Off -> Taker
takeBy off env st (flows, hasMore) (GridInterval (oldFlows, oldMore) from solved@(GridSolved out _) _)
  | oMore off || hasMore == oldMore,
    k == 0 || ((oHard off || Map.null (envHardPrefixes env)) && free' (oFrom off) from && free' (oOut off) out),
    oEven off || even pages,
    oPage1 off || pages == 0 || (sPage from > 1 && sPage st > 1),
    oState off || placing (unsectioned (movePages pages from)) (unsectioned st),
    oFlows off || sameFlows oldFlows flows =
      Just (moveSolved pages from st solved)
  | otherwise = Nothing
  where
    free' skipped s = and [holds s | (name, holds) <- heldFields, name `notElem` skipped]
    pages = sPage st - sPage from
    unsectioned s = s {sSections = []}
    placing a b =
      bare a == bare b
        && (oFigurePage off || afterPageFigure a == afterPageFigure b)
        && (oDone off || (null (sNoBreak a) && closed a && closed b) || take 1 (sDone a) == take 1 (sDone b))
    bare s = s {sDone = [], sUnmet = [], sPageShortfall = Map.empty, sColumnEmpties = [], sColumnBodyLines = []}
    closed s = all ((< sPage s) . poNumber) (take 1 (sDone s))
    firstId = fromMaybe 0 . listToMaybe . concatMap flowSlotIds
    k = firstId flows - firstId oldFlows
    sameFlows (a : as) (b : bs) = moveIdsBut (oLeak off) k a == b && sameFlows as bs
    sameFlows [] [] = True
    sameFlows _ _ = False

-- | The constructors, and the parts of them, that 'moveIds' moves.
leaks :: [String]
leaks =
  [ "FBookPart", "FBookPart.ids", "FBookPart.body", "FParagraph", "FStanza", "FHeading", "FDefTerm", "FFigure", "FSplitFigure",
    "FWrapped", "FWrapped.fwId", "FWrapped.fwBeside", "FPageFigure", "FSpreadFigure", "FContinued",
    "FTable", "FTable.ftId", "FTable.ftHeader", "FTable.ftRows", "FTable.ftCaption",
    "FCode", "FRuled", "FRuled.frId", "FRuled.RuledLines", "FRuled.RuledHeading", "FBoxed", "FBoxed.fbId", "FBoxed.fbBody"
  ]

-- | 'moveIds' leaving one constructor or one part of it as it is ("" for none).
moveIdsBut :: String -> Int -> Flow -> Flow
moveIdsBut leak k = if k == 0 then id else go
  where
    at name = if leak == name || (leak <> ".") `isPrefixOf` name then 0 else k
    line n lb = lb {lbId = lbId lb + n}
    ls' name = map (line (at name))
    body' name = if at name == 0 then id else map go
    go f = case f of
      FBookPart unit sp kind ids body -> FBookPart unit sp kind (map (+ at "FBookPart.ids") ids) (body' "FBookPart.body" body)
      FParagraph kp ls -> FParagraph kp (ls' "FParagraph" ls)
      FStanza kp vs -> FStanza kp (map (ls' "FStanza") vs)
      FHeading {} -> f {fhLines = ls' "FHeading" (fhLines f)}
      FDefTerm ls -> FDefTerm (ls' "FDefTerm" ls)
      FFigure {} -> f {ffId = ffId f + at "FFigure"}
      FSplitFigure parts -> FSplitFigure (body' "FSplitFigure" parts)
      FWrapped {} -> f {fwId = fwId f + at "FWrapped.fwId", fwBeside = ls' "FWrapped.fwBeside" (fwBeside f)}
      FPageFigure {} -> f {fpId = fpId f + at "FPageFigure"}
      FSpreadFigure {} -> f {fsId = fsId f + at "FSpreadFigure"}
      FContinued kp ls -> FContinued kp (ls' "FContinued" ls)
      FTable {} -> f {ftId = ftId f + at "FTable.ftId", ftHeader = ls' "FTable.ftHeader" (ftHeader f), ftRows = map (ls' "FTable.ftRows") (ftRows f), ftCaption = ls' "FTable.ftCaption" (ftCaption f)}
      FCode {} -> f {fcRows = ls' "FCode" (fcRows f)}
      FRuled {} ->
        f
          { frId = frId f + at "FRuled.frId",
            frBody = case frBody f of
              RuledLines kp ls -> RuledLines kp (ls' "FRuled.RuledLines" ls)
              body@RuledHeading {} -> body {rhLines = ls' "FRuled.RuledHeading" (rhLines body)}
          }
      FBoxed {} -> f {fbId = fbId f + at "FBoxed.fbId", fbBody = body' "FBoxed.fbBody" (fbBody f)}
      _ -> f

mutants :: [Mutant]
mutants =
  [ m "元のまま（書き写し）" none,
    m "条件1 後続の有無" none {oMore = True},
    m "条件2 流れの等しさ" none {oFlows = True},
    m "条件3 始めの状態の等しさ" none {oState = True},
    m "条件3 図版だけのページの直後" none {oFigurePage = True},
    m "条件3 同じページの閉じた段" none {oDone = True},
    m "条件3 ページの偶奇" none {oEven = True},
    m "条件3 1ページ目" none {oPage1 = True},
    m "条件4 先頭行の指定" none {oHard = True},
    m "条件5 両側" none {oFrom = every, oOut = every},
    m "条件5 始め側" none {oFrom = every},
    m "条件5 終わり側" none {oOut = every}
  ]
    <> concat [[m ("条件5 始めの " <> n) none {oFrom = [n]}, m ("条件5 終わりの " <> n) none {oOut = [n]}] | n <- every]
    <> concat [[m ("条件5 始めの組 " <> name) none {oFrom = ns}, m ("条件5 終わりの組 " <> name) none {oOut = ns}] | (name, ns) <- groups]
    <> [(m ("moveIds " <> l) none {oLeak = l}) {muLeak = Just l} | l <- leaks]
  where
    every = map fst heldFields
    -- fields that hold ids together
    groups =
      [ ("待つ図版 (sDeferred, sDeferredOrigins)", ["sDeferred", "sDeferredOrigins"]),
        ("頭に置いた図版 (sSlots, sDeferredOrigins)", ["sSlots", "sDeferredOrigins"]),
        ("図版 (sSlots, sDeferred, sDeferredOrigins)", ["sSlots", "sDeferred", "sDeferredOrigins"]),
        ("最後の段 (sSlots, sDone)", ["sSlots", "sDone"]),
        ("最後の段と表 (sSlots, sDone, sTables)", ["sSlots", "sDone", "sTables"]),
        ("最後の段と罫線 (sSlots, sDone, sRules)", ["sSlots", "sDone", "sRules"]),
        ("最後の段と囲み (sSlots, sDone, sBoxes)", ["sSlots", "sDone", "sBoxes"])
      ]
    m name off = Mutant name (takeBy off) Nothing
