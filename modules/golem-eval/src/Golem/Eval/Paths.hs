{- | The paths of the manuscript (root ADR 0525): the checks of a path
written by @path, or declared by a plugin or Emet, and the row of the
table of the shapes of the manuscript it becomes. The path data is read
by golem-project ('Golem.Project.PathData'), as that of style.toml.
-}
module Golem.Eval.Paths
  ( PathSites (..),
    PathStyle (..),
    checkPath,
    declaredSites,
    takeDeclared,
  )
where

import Data.Either (fromLeft, fromRight)
import Data.Foldable (toList)
import Data.List (mapAccumL)
import Data.List.NonEmpty (nonEmpty)
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Maybe (fromMaybe)
import Data.Text (Text)
import Data.Text qualified as T
import Golem.Doc.IR
import Golem.Length (Unit (Mm))
import Golem.Project.PathData (Path (..), PathDataError (..), SubPath (..), pathUnit, readStylePath, zeroLength)
import Golem.Project.Style.Types (FrameXFrom (..), PathDef (..), Style (..))
import Golem.Syntax

{- | Where the diagnostics of a path point: its command, its d, its unit,
its x-from and the @style before it. A path a plugin or Emet declared
points at the call for all of them ('declaredSites').
-}
data PathSites = PathSites
  { siteCommand :: !SrcSpan,
    siteData :: !SrcSpan,
    siteUnit :: !SrcSpan,
    siteXFrom :: !SrcSpan,
    siteStyle :: !SrcSpan,
    siteFill :: !SrcSpan
  }

-- | Every diagnostic of a declared path at one place: the call of the plugin or of Emet.
declaredSites :: SrcSpan -> PathSites
declaredSites sp = PathSites sp sp sp sp sp sp

{- | The line style of a path: no @style before it (G02322), the name of
a @style, or a @style whose name could not be read, whose error is
reported where it is read.
-}
data PathStyle = NoPathStyle | PathStyleNamed !Text | PathStyleUnread
  deriving stock (Eq, Show)

{- | The checks of a path (root ADR 0525) and the row of the table it
becomes, Nothing for one that is not put. A unit or an x-from that is
wrong is G02326 for each value; path data that cannot be read G02325; a
subpath of length 0 G02327 for each subpath; any of them leaves the path
out. A line style [line-styles] does not have is G02321, and the path
draws no line; no @style is G02322, a warning, as the path draws nothing.
-}
checkPath :: Style -> PathSites -> Maybe Text -> Maybe Text -> Maybe Text -> Maybe (Either Diagnostic Text) -> PathStyle -> ([Diagnostic], Maybe PathDef)
checkPath style sites d unit xFrom fill lineStyle =
  let unitR = case pathUnit unit of
        Right u -> Right u
        Left _ -> Left (diagnostic "G02326" Error (siteUnit sites) ("@path の unit は mm、pt、Q のどれかです: " <> fromMaybe "" unit))
      xFromR = case xFrom of
        Nothing -> Right FromLeft
        Just "left" -> Right FromLeft
        Just "inside" -> Right FromInside
        Just "outside" -> Right FromOutside
        Just other -> Left (diagnostic "G02326" Error (siteXFrom sites) ("@path の x-from は left、inside、outside のどれかです: " <> other))
      -- the data is read in mm when the unit is wrong: whether it can be read does not hang on the unit
      pathR = case d of
        Nothing -> Left []
        Just t -> case readStylePath (fromRight Mm unitR) t of
          Left e -> Left [diagnostic "G02325" Error (siteData sites) ("@path の d がパスのデータとして読めません: " <> pdeReason e)]
          Right (Path []) -> Left [diagnostic "G02325" Error (siteData sites) "@path の d にパスがありません"]
          Right p ->
            case [i | (i, sub) <- zip [1 :: Int ..] (pathSubPaths p), zeroLength sub] of
              [] -> Right p
              zs -> Left [diagnostic "G02327" Error (siteData sites) ("@path のパスに長さが 0 の部分パスがあります（" <> T.pack (show i) <> " 番目の部分パス）") | i <- zs]
      fillR = traverse (>>= gradient) fill
      gradient name = case Map.lookup name (stGradients style) of
        Nothing -> Left (fillError ("グラデーションの名前がありません: " <> name))
        Just _
          | Right (Path subs) <- pathR,
            not (all subClosed subs) ->
              Left (fillError "グラデーションで塗るパスはすべての部分パスを Z で閉じます")
        Just def -> Right (name, def)
      fillError = diagnostic "G02326" Error (siteFill sites)
      (styleDiags, styleName) = case lineStyle of
        NoPathStyle | Just _ <- fill -> ([], Nothing)
        NoPathStyle -> ([diagnostic "G02322" Warning (siteCommand sites) "@path に @style が無いので、パスは何も描きません"], Nothing)
        PathStyleUnread -> ([], Nothing)
        PathStyleNamed n
          | Map.member n (stLineStyles style) -> ([], Just n)
          | otherwise -> ([diagnostic "G02321" Error (siteStyle sites) ("[line-styles] にない線のスタイルの名前です: " <> n)], Nothing)
      diags = either pure (const []) unitR <> either pure (const []) xFromR <> fromLeft [] pathR <> either pure (const []) fillR <> styleDiags
      row = case (unitR, xFromR, pathR, fillR) of
        (Right _, Right x, Right p, Right resolved) -> Just (PathDef (Just p) x styleName (fst <$> resolved) (snd <$> resolved) Map.empty [])
        _ -> Nothing
   in (diags, row)

{- | The paths a plugin or Emet declared among the blocks (root ADR 0525),
at any depth, checked as @path at the span of their block, which is the
call or the request: each that passes takes the next number of the table
of the file and is left as that number; one that does not is left out.
Given the numbers the table already has, the diagnostics, the rows to add
and the blocks.
-}
takeDeclared :: Style -> Int -> [Block] -> ([Diagnostic], Map Int PathDef, [Block])
takeDeclared style used0 bs0 =
  let ((_, diags, rows), bs) = blocks (used0, [], Map.empty) bs0
   in (diags, rows, bs)
  where
    blocks acc bs = let (acc', xss) = mapAccumL block acc bs in (acc', concat xss)
    block acc@(used, ds, rows) b@(Block sp lbl lang body) = case body of
      PathBlock (PathDeclared decl) -> checked decl Nothing
      PathBlock (PathPainted decl name) -> checked decl (Just (Right name))
      BulletList items -> wrap BulletList (items' items)
      OrderedList items -> wrap OrderedList (items' items)
      DefList gs ->
        let (acc', gs') = mapAccumL (\a (DefGroup ts dss) -> let (a', dss') = mapAccumL blocks a dss in (a', DefGroup ts dss')) acc gs
         in (acc', [Block sp lbl lang (DefList gs')])
      FigureBlock f -> let (acc', cap) = blocks acc (figCaption f) in (acc', [Block sp lbl lang (FigureBlock f {figCaption = cap})])
      FrameBlock name inner -> let (acc', inner') = blocks acc inner in (acc', [Block sp lbl lang (FrameBlock name inner')])
      QuoteBlock inner -> let (acc', inner') = blocks acc inner in (acc', [Block sp lbl lang (QuoteBlock inner')])
      -- a body of nothing but paths with errors is no block (root ADR 0850)
      TocBlock depth inner -> let (acc', inner') = blocks acc (toList inner) in (acc', [Block sp lbl lang (TocBlock depth held) | Just held <- [nonEmpty inner']])
      _ -> (acc, [b])
      where
        checked (PathDecl d u x st) fill =
          let (ds', row) = checkPath style (declaredSites sp) (Just d) (Just u) (Just x) fill (maybe NoPathStyle PathStyleNamed st)
           in case row of
                Just r -> ((used + 1, ds <> ds', Map.insert (used + 1) r rows), [Block sp lbl lang (PathBlock (PathNumber (used + 1)))])
                Nothing -> ((used, ds <> ds', rows), [])
        items' = mapAccumL (\a i -> let (a', bs') = blocks a (itemBlocks i) in (a', i {itemBlocks = bs'})) acc
        wrap k (acc', items) = (acc', [Block sp lbl lang (k items)])
