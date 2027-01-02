-- | Named nodes and Bézier handles in style.toml (root ADR 0571).
module Golem.Project.Style.PathAnchors
  ( AnchorIssue (..),
    anchorScopes,
    anchorSteps,
    readAnchors,
    applyAnchors,
  )
where

import Control.DeepSeq (NFData)
import Data.Either (lefts, partitionEithers)
import Data.List (mapAccumL)
import Data.List.NonEmpty (NonEmpty (..))
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Maybe (fromMaybe)
import Data.Text (Text)
import Data.Text qualified as T
import GHC.Generics (Generic)
import Golem.Geometry (Path (..), Point, Segment (..), SubPath (..), segmentEnd)
import Golem.Length (Unit, readSp)
import Golem.Project.Manifest (FailureCause (..), failAtCause)
import Golem.Project.Style.Read (validStyleName)
import Golem.Syntax.SameKey (SameKey)
import Toml.Schema
import Toml.Schema.Matcher (inIndex, inKey)
import Toml.Semantics (valueAnn)

-- | A diagnostic about one anchor: its name, its place from the anchors table ('anchorScopes'), the code and the message.
data AnchorIssue = AnchorIssue !Text ![AnchorStep] !Text !Text
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData, SameKey)

-- | An index or a key: the 'Scope' of toml-parser, which has no instances to evaluate and to compare it by.
type AnchorStep = Either Int Text

anchorScopes :: [AnchorStep] -> [Scope]
anchorScopes = map (either ScopeIndex ScopeKey)

anchorSteps :: [Scope] -> [AnchorStep]
anchorSteps = map $ \case
  ScopeIndex i -> Left i
  ScopeKey k -> Right k

type Displacement = (Rational, Rational)

data AnchorSpec = AnchorSpec
  { anchorAt :: !(Integer, Integer),
    anchorAtScope :: ![Scope],
    anchorIncoming :: !(Maybe Displacement),
    anchorOutgoing :: !(Maybe Displacement)
  }

readAnchors :: Value' l -> Matcher l (Map Text AnchorSpec)
readAnchors = \case
  Table' _ (MkTable entries) -> Map.traverseWithKey readNamed entries
  v -> failAtCause (valueAnn v) WrongType "anchors にはアンカーポイントの表を書きます"
  where
    readNamed name (pos, value) =
      inKey name $
        if validStyleName name
          then readSpec value
          else failAt pos "アンカーポイントの名前は英小文字で始まり、英小文字、数字、- だけからなります"
    readSpec v@Table' {} =
      flip parseTableFromValue v $
        AnchorSpec <$> reqKeyOf "at" indices <*> pure [ScopeKey "at"] <*> optKeyOf "incoming" displacement <*> optKeyOf "outgoing" displacement
    readSpec v = AnchorSpec <$> indices v <*> pure [] <*> pure Nothing <*> pure Nothing
    indices = pair "アンカーポイントには部分パス番号と節点番号の配列を書きます" integer
    displacement = pair "ハンドルには dx と dy の数の配列を書きます" number
    -- an array of another length is written in a wrong form (G03006), any other value and a
    -- component of a wrong type are G03142, a number that is not finite G03143 (root ADR 0547)
    pair message readComponent = \case
      List' _ [x, y] -> (,) <$> inIndex 0 (readComponent x) <*> inIndex 1 (readComponent y)
      v@List' {} -> failAt (valueAnn v) message
      v -> failAtCause (valueAnn v) WrongType message
    integer = \case
      Integer' _ n -> pure n
      v -> failAtCause (valueAnn v) WrongType "アンカーポイントの番号には整数を書きます"
    number = \case
      Integer' _ n -> pure (fromInteger n)
      Double' _ n | not (isNaN n || isInfinite n) -> pure (toRational n)
      v@Double' {} -> failAtCause (valueAnn v) OutOfRange "ハンドルの座標には有限の数を書きます"
      v -> failAtCause (valueAnn v) WrongType "ハンドルの座標には有限の数を書きます"

data SubpathNodes = SubpathNodes
  { nodes :: !(Map Integer (Point, Displacement)),
    finalNode :: !Integer,
    implicitReturn :: !Bool
  }

data Direction = Incoming | Outgoing
  deriving stock (Eq, Ord)

directionKey :: Direction -> Text
directionKey Incoming = "incoming"
directionKey Outgoing = "outgoing"

{- | Resolve names against the original node lists and shape the path
without changing their numbering. Convert new controls once, after
computing their coordinates in the unit of the source.
-}
applyAnchors :: Unit -> Path -> [NonEmpty Displacement] -> Map Text AnchorSpec -> (Path, Map Text Point, [AnchorIssue])
applyAnchors unit path@(Path subpaths) originals specs =
  (bentPath, anchors, indexIssues <> handleIssues)
  where
    bentPath
      | Map.null controls = path
      | otherwise = Path (zipWith (bendSubpath controls) [1 ..] subpaths)
    indexed = Map.fromDistinctAscList (zip [1 ..] (zipWith indexSubpath subpaths originals))
    (indexIssues, resolved) = partitionEithers (map resolve (Map.toAscList specs))
    anchors = Map.fromDistinctAscList [(name, point) | (name, _, point, _, _) <- resolved]
    handleRequests =
      Map.fromListWith
        (<>)
        [ ((sub, node, direction), [(name, orig, delta)])
        | (name, (sub, node), _, orig, spec) <- resolved,
          (direction, Just delta) <- [(Incoming, anchorIncoming spec), (Outgoing, anchorOutgoing spec)]
        ]
    handleIssuesAndControls = Map.mapWithKey checkControl handleRequests
    handleIssues = concat (lefts (Map.elems handleIssuesAndControls))
    controls = Map.mapMaybe (either (const Nothing) Just) handleIssuesAndControls

    resolve (name, spec) =
      let pos@(sub, node) = anchorAt spec
          rangeIssue index kind number =
            AnchorIssue
              name
              (anchorSteps (anchorAtScope spec) <> [Left index])
              "G03324"
              ("アンカーポイントの" <> kind <> "が範囲外です: " <> T.pack (show number))
       in case Map.lookup sub indexed of
            Nothing -> Left (rangeIssue 0 "部分パス番号" sub)
            Just info -> case Map.lookup node (nodes info) of
              Nothing -> Left (rangeIssue 1 "節点番号" node)
              Just (point, orig) -> Right (name, pos, point, orig, spec)

    checkControl (sub, node, direction) requests =
      -- no segment in the direction G03167, a handle out of the range G03143, two handles G03168 (root ADR 0547)
      let issue code name = AnchorIssue name [Right (directionKey direction)] code
          adjacent info =
            implicitReturn info || case direction of
              Incoming -> node > 1
              Outgoing -> node < finalNode info
       in case requests of
            [(name, (x, y), (dx, dy))]
              | not (maybe False adjacent (Map.lookup sub indexed)) ->
                  Left [issue "G03167" name "この方向にパスの区間がないため、ハンドルを指定できません"]
              | [Just _, Just _, Just h, Just v] <- map (readSp unit) [dx, dy, x + dx, y + dy],
                let point = (h, v) ->
                  Right point
              | otherwise -> Left [issue "G03143" name "ハンドルの変位か制御点の座標が範囲外です"]
            _ -> Left [issue "G03168" name "同じ節点の同じ方向にハンドルを複数指定できません" | (name, _, _) <- requests]

indexSubpath :: SubPath -> NonEmpty Displacement -> SubpathNodes
indexSubpath sub (originalStart :| originals) =
  let start = subStart sub
      ends = map segmentEnd (subSegments sub)
      indexed = Map.fromDistinctAscList ((1, (start, originalStart)) : zip [2 ..] (zip ends originals))
      (lastIndex, (lastPoint, _)) = fromMaybe (1, (start, originalStart)) (Map.lookupMax indexed)
   in SubpathNodes indexed lastIndex (subClosed sub && lastPoint /= start)

bendSubpath :: Map (Integer, Integer, Direction) Point -> Integer -> SubPath -> SubPath
bendSubpath controls sub subpath =
  let start = subStart subpath
      visit (node, point) segment = ((node + 1, segmentEnd segment), bend node (node + 1) point segment)
      ((lastIndex, lastPoint), segments) = mapAccumL visit (1, start) (subSegments subpath)
      returning =
        [ curve
        | subClosed subpath,
          lastPoint /= start,
          let curve = bend lastIndex 1 lastPoint (LineTo start),
          CurveTo {} <- [curve]
        ]
   in subpath {subSegments = segments <> returning}
  where
    bend from end start segment =
      let handleFrom = Map.lookup (sub, from, Outgoing) controls
          handleEnd = Map.lookup (sub, end, Incoming) controls
          (a, b, target) = case segment of
            LineTo p -> (start, p, p)
            CurveTo p q r -> (p, q, r)
       in case (handleFrom, handleEnd) of
            (Nothing, Nothing) -> segment
            _ -> CurveTo (fromMaybe a handleFrom) (fromMaybe b handleEnd) target
