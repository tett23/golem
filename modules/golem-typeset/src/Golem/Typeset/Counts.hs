{- | The values of the layout that each stage was given and made, for the
detailed timings of golem build (root ADR 0831). Nothing here is evaluated
in a build that does not measure its stages.
-}
module Golem.Typeset.Counts
  ( composeCounts,
    flowCounts,
    paginateCounts,
    drawCounts,
    serializeCounts,
  )
where

import Data.Map.Strict qualified as Map
import Data.Set (Set)
import Data.Set qualified as Set
import Data.Text (Text)
import Golem.Assemble (Book (..))
import Golem.Doc.Count (IrCount (..), documentNodeCount)
import Golem.Layout.KnuthPlass (Item (..), Line (..))
import Golem.Layout.Paginate (FlowAt (..), GridReuse (..), LineBox, PageOutAt (..), RuledBodyAt (..))
import Golem.Layout.Table (SetCell (..), SetTable (..))
import Golem.Length (Sp)
import Golem.Pdf qualified as P
import Golem.Typeset.Flow.Built
import Golem.Typeset.Flow.Types
import Golem.Typeset.Flow.UnitId (UnitId)

{- | The composition of the units of a round: the units, those composed and
those whose composition is of an earlier round or the cache, and the lines
in the two.
-}
composeCounts :: Book -> [(UnitId, Unit)] -> ComposedUnits -> Set UnitId -> [IrCount]
composeCounts book units composed reused =
  [ IrCount "document.node" (documentNodeCount (bookDocs book)) 0 0,
    IrCount "unit" (length units) (length units) 0,
    IrCount "composition" 0 (length made) (length kept),
    -- what the lines were broken from; a table and a code block do not keep it
    IrCount "item" shaped shaped (items kept),
    IrCount "line" 0 (length madeLines) (length keptLines),
    inLines "line.box" (\case Box {} -> True; _ -> False),
    inLines "line.glue" (\case Glue {} -> True; _ -> False),
    inLines "line.penalty" (\case Penalty {} -> True; _ -> False)
  ]
  where
    parts = compositionParts composed
    kept = [part | (i, part) <- parts, Set.member i reused]
    made = [part | (i, part) <- parts, Set.notMember i reused]
    items = sum . map fst
    shaped = items made
    madeLines = concatMap snd made
    keptLines = concatMap snd kept
    inLines kind is = IrCount kind 0 (within madeLines) (within keptLines)
      where
        within ls = sum [1 | l <- ls, item <- lineItems l, is item]

-- | Each composition by its unit: how many items it was broken from, and its lines, those of its notes and its caption too.
compositionParts :: ComposedUnits -> [(UnitId, (Int, [Line]))]
compositionParts composed =
  [(i, text c) | (i, (c, _)) <- Map.toList (cuBesides composed)]
    <> [(i, text c) | (i, c) <- Map.toList (cuSingles composed)]
    <> [(i, (0, map ptLine (pfCaption f))) | (i, (f, _, _, _)) <- Map.toList (cuFigures composed)]
    <> [(i, (0, either (const []) table t)) | (i, t) <- Map.toList (cuTables composed)]
    <> [(i, (0, cbRows c <> map ptLine (ciCaption (cbInfo c)) <> concatMap snd (cbNotes c))) | (i, c) <- Map.toList (cuCodeBlocks composed)]
  where
    text c = (length (cItems c), cLines c <> concat [ls | (_, _, ls) <- cNotes c] <> [ptLine l | (_, _, ls) <- cSidenotes c, l <- ls])
    table (set, notes) =
      concatMap scLines (stHeader set <> concat (stRows set))
        <> concat [concatMap snd footnotes <> [ptLine l | (_, ls) <- sidenotes, l <- ls] | rows <- notes, cells <- rows, (footnotes, sidenotes, _) <- cells]

-- | The compositions put in the order of the text, with the lines numbered.
flowCounts :: Built -> [IrCount]
flowCounts built =
  [ IrCount "composition" (length parts) 0 0,
    IrCount "line" (sum [length ls | (_, (_, ls)) <- parts]) 0 0,
    IrCount "setLine" 0 (Map.size (bLines built) + sum (map length (Map.elems (bTableLines built)))) 0,
    IrCount "flow" 0 (flowItems (bRetainedFlow built)) 0,
    IrCount "lineBox" 0 (length (flowLines (bRetainedFlow built))) 0
  ]
  where
    parts = compositionParts (bComposed built)

{- | The pagination of a round. The columns are taken over only when the
whole round is; the intervals are what the page breaks are optimized over.
-}
paginateCounts :: Built -> [PageOutAt Sp] -> GridReuse -> [IrCount]
paginateCounts built columns reuse =
  [ IrCount "flow" (flowItems (bRetainedFlow built)) 0 0,
    IrCount "lineBox" (length (flowLines (bRetainedFlow built))) 0 0,
    IrCount "pageInterval" 0 (grIntervals reuse - grReusedIntervals reuse) (grReusedIntervals reuse),
    placed "page" (pagesIn columns),
    placed "column" (length columns),
    placed "slot" (sum (map (length . poSlots) columns))
  ]
  where
    placed kind n
      | grWhole reuse = IrCount kind 0 0 n
      | otherwise = IrCount kind 0 n 0

-- | The pages drawn: what they hold in the layout, and the contents, the marks and the glyphs drawn.
drawCounts :: PdfLayout -> [[P.Content]] -> [IrCount]
drawCounts layout pages =
  [ IrCount "page" (pagesIn (plPages layout)) (length pages) 0,
    IrCount "column" (length (plPages layout)) 0 0,
    IrCount "slot" (sum (map (length . poSlots) (plPages layout))) 0 0,
    IrCount "setLine" (Map.size (plLines layout) + sum (map length (Map.elems (plTableLines layout)))) 0 0
  ]
    <> [IrCount kind 0 n 0 | (kind, n) <- contentSizes (concat pages)]

-- | The bytes of a PDF made from its pages: the contents, the marks and the glyphs given, and the operators of the content streams.
serializeCounts :: [[P.Content]] -> Int -> [IrCount]
serializeCounts pages operators =
  [IrCount "page" (length pages) 0 0]
    <> [IrCount kind n 0 0 | (kind, n) <- contentSizes (concat pages)]
    <> [IrCount "pdf.operator" 0 operators 0]

contentSizes :: [P.Content] -> [(Text, Int)]
contentSizes contents =
  [ ("content", length contents),
    ("mark", length marks),
    ("glyph", sum (map glyphs marks))
  ]
  where
    marks = concatMap (concatMap allMarks . P.contentMarks) contents
    glyphs = \case
      P.GlyphRun _ _ gs -> length gs
      P.ScaledGlyphRun _ _ _ gs -> length gs
      P.RotatedGlyphRun _ _ gs -> length gs
      P.StyledGlyphRun _ _ _ gs -> length gs
      P.TransformedGlyphRun _ _ _ gs -> length gs
      _ -> 0

-- | A mark and the marks in it; the glyphs of a line in arrays as the marks they stand for.
allMarks :: P.Mark -> [P.Mark]
allMarks = \case
  P.GlyphSlice buf from to replaced -> concatMap allMarks (P.sliceMarks buf from to replaced)
  mark -> mark : marksIn mark

marksIn :: P.Mark -> [P.Mark]
marksIn = \case
  P.Saved ms -> concatMap allMarks ms
  P.Clipped _ ms -> concatMap allMarks ms
  P.ClippedPath _ ms -> concatMap allMarks ms
  P.Translated _ _ ms -> concatMap allMarks ms
  P.ActualText _ ms -> concatMap allMarks ms
  P.ConcealableGlyphs _ _ ms -> concatMap allMarks ms
  P.PendingText _ ms -> concatMap allMarks ms
  P.OutlineCluster _ _ _ ms -> concatMap allMarks ms
  P.PdfKitFormula _ _ _ ms -> concatMap allMarks ms
  P.ColourGlyphBox _ _ ms -> concatMap allMarks ms
  P.Turned _ _ ms -> concatMap allMarks ms
  _ -> []

-- | The pages of columns, which are one or more to a page.
pagesIn :: [PageOutAt position] -> Int
pagesIn = Set.size . Set.fromList . map poNumber

-- | The items of a flow with those in its book parts, split figures and boxes.
flowItems :: [FlowAt position] -> Int
flowItems = sum . map (\item -> 1 + flowItems (flowsIn item))

flowsIn :: FlowAt position -> [FlowAt position]
flowsIn = \case
  FBookPart _ _ _ _ body -> body
  FSplitFigure parts -> parts
  FBoxed {fbBody = body} -> body
  _ -> []

-- | The lines a flow gives to the pagination.
flowLines :: [FlowAt position] -> [LineBox]
flowLines = concatMap $ \item -> case item of
  FParagraph _ ls -> ls
  FStanza _ verses -> concat verses
  FHeading {fhLines = ls} -> ls
  FDefTerm ls -> ls
  FWrapped {fwBeside = ls} -> ls
  FContinued _ ls -> ls
  FTable {ftHeader = header, ftRows = rows, ftCaption = caption} -> caption <> header <> concat rows
  FCode {fcRows = rows} -> rows
  FRuled {frBody = RuledLines _ ls} -> ls
  FRuled {frBody = RuledHeading {rhLines = ls}} -> ls
  _ -> flowLines (flowsIn item)
