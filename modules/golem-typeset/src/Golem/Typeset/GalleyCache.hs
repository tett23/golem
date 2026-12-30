{- | Disk cache for the galley's chapter-level line breaking and pagination
checkpoints (root ADR 0662).
-}
module Golem.Typeset.GalleyCache
  ( ChapterFlowCache (..),
    TableResult,
    chapterFlowKey,
    loadChapterFlowCache,
    saveChapterFlowCache,
    loadGalleyPaginateCache,
    saveGalleyPaginateCache,
    loadGalleyPhysicalCache,
    saveGalleyPhysicalCache,
    putMathBox,
    getMathBox,
    putMathExpr,
    getMathExpr,
    hexKey,
    putItem,
    getItem,
    putLook,
    getLook,
    putSizeSource,
    getSizeSource,
    putSetTable,
    getSetTable,
    putTableRefusal,
    getTableRefusal,
    plainAt,
    putRare,
    getRare,
    putLineRest,
    getLineRest,
    putComposedRest,
    getComposedRest,
  )
where

import Codec.CBOR.Read (deserialiseFromBytes)
import Codec.CBOR.Term (decodeTerm, encodeTerm)
import Codec.CBOR.Write (toStrictByteString)
import Control.Exception (IOException, try)
import Control.Monad.State.Strict (evalState, state)
import Data.Binary (Binary (get, put), Get, Put, getWord8, putWord8)
import Data.Binary.Get (runGetOrFail)
import Data.Binary.Put (runPut)
import Data.ByteString (ByteString)
import Data.ByteString qualified as BS
import Data.ByteString.Lazy qualified as BL
import Data.Functor.Const (Const (..))
import Data.IntMap.Strict qualified as IntMap
import Data.Map.Strict qualified as Map
import Data.Text qualified as T
import Golem.Doc.Cbor (inlinesTerm, termInlinesE)
import Golem.Doc.IR (CellSpan (..), Inline, MathExpr (..), RubyOptions (..), RubySize (..))
import Golem.Doc.Made (traverseInlineSpans)
import Golem.Layout.Japanese (Anchor (..))
import Golem.Layout.KnuthPlass (AdjustOrder (..), BoxContent (..), GlueKind (..), Hyphen (..), Item (..), Leaf (..), Line (..), MarkBox (..), MarkNumber (..), MathBox (..), NoteChannel (..))
import Golem.Layout.Look (AxisSetting (..), BoxSource, Decoration (..), InlineGlyph (..), Kerning (..), LinkDest (..), LinkTarget (..), Look (..), NoteId (..), Synthetic (..))
import Golem.Layout.Paginate.Cache (PaginateCheckpoint, PhysicalCheckpoint, decodePaginateCache, decodePhysicalCache, encodePaginateCache, encodePhysicalCache, getList, getMaybe, getNoteId, getPair, getSp, getSrcSpan, getText, putList, putMaybe, putNoteId, putPair, putSp, putSrcSpan, putText)
import Golem.Layout.Table (SetCell (..), SetTable (..), TableError (..))
import Golem.Length (Sp)
import Golem.Project.Style.Resolve (SizeSource (..))
import Golem.Project.Style.Types (RuleStyle (..))
import Golem.Syntax (FileId (..), SrcSpan (spanNth), mkSpan)
import Golem.Syntax.Sha256 (sha256)
import Golem.Typeset.Flow.Types (Composed (..), PartLine (..), TableRefusal (..), Unit (..), UnitKind (..))
import Numeric (showHex)
import System.Directory (createDirectoryIfMissing, renameFile)
import System.FilePath ((</>))
import Prelude hiding (getLine)

flowMagic :: ByteString
flowMagic = "GOLEM_GALLEY_FLOW_V7"

type TableResult = Either TableRefusal (SetTable, [[[([(NoteId, [Line])], [(SrcSpan, [PartLine])], [SrcSpan])]]])

data ChapterFlowCache = ChapterFlowCache
  { cfcSingles :: ![(Int, Composed)],
    cfcBesides :: ![(Int, (Composed, Int))],
    cfcTables :: ![(Int, TableResult)]
  }

hexKey :: ByteString -> FilePath
hexKey = concatMap (\w -> let s = showHex w "" in if length s == 1 then '0' : s else s) . BS.unpack

{- | Content hash key for a chapter's line-breaking cache: combines the
global key (fonts, extensions, resolved galley style, geometry), list
marker widths, chapter-relative cuts, and the chapter's units.
-}
chapterFlowKey :: ByteString -> Map.Map Int Sp -> [(Int, Map.Map Int (Sp, Sp))] -> [Unit] -> ByteString
chapterFlowKey globalKey widths cuts docUnits =
  sha256 $
    BL.toStrict $
      runPut $ do
        putBytes flowMagic
        putBytes globalKey
        putMap putInt putSp widths
        putList (putPair putInt (putMap putInt (putPair putSp putSp))) cuts
        putList putUnitKey docUnits

putUnitKey :: Unit -> Put
putUnitKey u = do
  putUnitKindKey (uKind u)
  putMaybe putText (uLabel u)
  putInlines (uInlines u)
  putSrcSpan (uSpan u)
  putLook (uLook u)
  putList putInt (uLists u)
  putMaybe putInlines (uMarker u)
  putMaybe putText (uParaStyle u)
  putInt (uIndex u)
  putMaybe putText (uLang u)
  putMaybe (putText . T.pack . show) (uBox u)
  putInt (uDocumentIndex u)
  putMaybe (putText . T.pack . show) (uColumnSet u)
  putList (putPair putInt putMathBox) (IntMap.toAscList (uMathBoxes u))
  putMaybe (putText . T.pack . show) (uPart u)

putUnitKindKey :: UnitKind -> Put
putUnitKindKey = \case
  UPara ind -> putWord8 0 >> putText (T.pack (show ind))
  USeparator sa -> putWord8 1 >> putText (T.pack (show sa))
  UHeading lvl t b -> putWord8 2 >> putInt lvl >> putText t >> putBool b
  UNotesTitle t -> putWord8 3 >> putText t
  UTerm ind -> putWord8 4 >> putText (T.pack (show ind))
  UFigure fig -> putWord8 5 >> putText (T.pack (show fig))
  UHide a b -> putWord8 6 >> putText (T.pack (show (a, b)))
  UTable tbl -> putWord8 7 >> putText (T.pack (show tbl))
  UGap sp -> putWord8 8 >> putSp sp
  UTocEntry lvl sp ind w -> putWord8 9 >> putInt lvl >> putSrcSpan sp >> putText (T.pack (show ind)) >> putSp w
  UBreak bk -> putWord8 10 >> putText (T.pack (show bk))
  USection i m -> putWord8 11 >> putInt i >> putMaybe (putText . T.pack . show) m
  UCode sp c -> putWord8 12 >> putSp sp >> putText (T.pack (show c))
  UIndexEntry sp -> putWord8 13 >> putSp sp
  UColumns m -> putWord8 14 >> putText (T.pack (show m))
  USetColumns b cs -> putWord8 15 >> putBool b >> putText (T.pack (show cs))
  UPageControl pc -> putWord8 16 >> putText (T.pack (show pc))
  UBlank n -> putWord8 17 >> putText (T.pack (show n))
  UKeepNext n -> putWord8 18 >> putInt n
  UHeldNeedLines a b c -> putWord8 19 >> putInt a >> putInt b >> putInt c
  UMaster n -> putWord8 20 >> putInt n

loadChapterFlowCache :: FilePath -> ByteString -> IO (Maybe ChapterFlowCache)
loadChapterFlowCache cacheDir key = do
  let path = cacheDir </> "flow" </> (hexKey key <> ".bin")
  res <- try @IOException (BS.readFile path)
  pure $ case res of
    Left _ -> Nothing
    Right bs -> case runGetOrFail (getBytes >>= \m -> if m == flowMagic then getChapterFlowCache else fail "bad magic") (BL.fromStrict bs) of
      Right (rest, _, val) | BL.null rest -> Just val
      _ -> Nothing

saveChapterFlowCache :: FilePath -> ByteString -> ChapterFlowCache -> IO ()
saveChapterFlowCache cacheDir key val = do
  let dir = cacheDir </> "flow"
      path = dir </> (hexKey key <> ".bin")
      tmp = path <> ".tmp"
  _ <- try @IOException $ do
    createDirectoryIfMissing True dir
    BS.writeFile tmp (BL.toStrict (runPut (putBytes flowMagic >> putChapterFlowCache val)))
    renameFile tmp path
  pure ()

loadGalleyPaginateCache :: FilePath -> IO (Maybe [PaginateCheckpoint])
loadGalleyPaginateCache cacheDir = do
  let path = cacheDir </> "paginate" </> "galley.bin"
  res <- try @IOException (BS.readFile path)
  pure $ case res of
    Left _ -> Nothing
    Right bs -> decodePaginateCache bs

saveGalleyPaginateCache :: FilePath -> [PaginateCheckpoint] -> IO ()
saveGalleyPaginateCache cacheDir cps = do
  let dir = cacheDir </> "paginate"
      path = dir </> "galley.bin"
      tmp = path <> ".tmp"
  _ <- try @IOException $ do
    createDirectoryIfMissing True dir
    BS.writeFile tmp (encodePaginateCache cps)
    renameFile tmp path
  pure ()

loadGalleyPhysicalCache :: FilePath -> IO (Maybe [PhysicalCheckpoint])
loadGalleyPhysicalCache cacheDir = do
  let path = cacheDir </> "paginate" </> "galley-free.bin"
  res <- try @IOException (BS.readFile path)
  pure $ case res of
    Left _ -> Nothing
    Right bs -> decodePhysicalCache bs

saveGalleyPhysicalCache :: FilePath -> [PhysicalCheckpoint] -> IO ()
saveGalleyPhysicalCache cacheDir cps = do
  let dir = cacheDir </> "paginate"
      path = dir </> "galley-free.bin"
      tmp = path <> ".tmp"
  _ <- try @IOException $ do
    createDirectoryIfMissing True dir
    BS.writeFile tmp (encodePhysicalCache cps)
    renameFile tmp path
  pure ()

-- ------------------------------------------------------------------ Serialization

putBool :: Bool -> Put
putBool False = putWord8 0
putBool True = putWord8 1

getBool :: Get Bool
getBool = getWord8 >>= \case 0 -> pure False; 1 -> pure True; _ -> fail "invalid Bool"

putInt :: Int -> Put
putInt = put

getInt :: Get Int
getInt = get

putChar' :: Char -> Put
putChar' = put

getChar' :: Get Char
getChar' = get

putRational :: Rational -> Put
putRational = put

getRational :: Get Rational
getRational = get

putBytes :: ByteString -> Put
putBytes = put

getBytes :: Get ByteString
getBytes = get

putEnum' :: (Enum a) => a -> Put
putEnum' = putInt . fromEnum

getEnum' :: (Enum a) => Get a
getEnum' = toEnum <$> getInt

putMap :: (k -> Put) -> (v -> Put) -> Map.Map k v -> Put
putMap pk pv m = putList (putPair pk pv) (Map.toList m)

getMap :: (Ord k) => Get k -> Get v -> Get (Map.Map k v)
getMap gk gv = Map.fromList <$> getList (getPair gk gv)

putChapterFlowCache :: ChapterFlowCache -> Put
putChapterFlowCache (ChapterFlowCache s b t) = do
  putList (putPair putInt putComposed) s
  putList (putPair putInt (putPair putComposed putInt)) b
  putList (putPair putInt putTableResult) t

getChapterFlowCache :: Get ChapterFlowCache
getChapterFlowCache =
  ChapterFlowCache
    <$> getList (getPair getInt getComposed)
    <*> getList (getPair getInt (getPair getComposed getInt))
    <*> getList (getPair getInt getTableResult)

putComposed :: Composed -> Put
putComposed c = do
  putList putLine (cLines c)
  putList (putPair putNoteId (putList putLine)) (cNotes c)
  putList (\(i, sp, pls) -> putInt i >> putSrcSpan sp >> putList putPartLine pls) (cSidenotes c)
  putList (putPair putInt putSrcSpan) (cMarks c)
  putList putAnchor (cAnchors c)
  putList putItem (cItems c)
  putInt (cShift c)
  putList putInt (cBreakPositions c)
  putInt (cItemStart c)
  putBool (cReflowed c)
  putMaybe (putList putSp) (cActualIndents c)
  putMaybe (putPair putInt putSp) (cDropInset c)
  putInt (cDropPrefix c)
  putList putSp (cDropCorrections c)

getComposed :: Get Composed
getComposed =
  Composed
    <$> getList getLine
    <*> getList (getPair getNoteId (getList getLine))
    <*> getList ((,,) <$> getInt <*> getSrcSpan <*> getList getPartLine)
    <*> getList (getPair getInt getSrcSpan)
    <*> getList getAnchor
    <*> getList getItem
    <*> getInt
    <*> getList getInt
    <*> getInt
    <*> getBool
    <*> getMaybe (getList getSp)
    <*> getMaybe (getPair getInt getSp)
    <*> getInt
    <*> getList getSp

putPartLine :: PartLine -> Put
putPartLine (PartLine r i l) = putInt r >> putSp i >> putLine l

getPartLine :: Get PartLine
getPartLine = PartLine <$> getInt <*> getSp <*> getLine

putLine :: Line -> Put
putLine l = do
  putList putItem (lineItems l)
  putRational (lineRatio l)
  putSp (lineTarget l)
  putInt (lineExpansion l)
  putPair putSp putSp (lineProtrusion l)
  putSp (lineOverflow l)
  putPair putSp putSp (lineEdge l)
  putMaybe putRational (lineStretchLimit l)
  putAdjustOrder (lineAdjustOrder l)

getLine :: Get Line
getLine =
  Line
    <$> getList getItem
    <*> getRational
    <*> getSp
    <*> getInt
    <*> getPair getSp getSp
    <*> getSp
    <*> getPair getSp getSp
    <*> getMaybe getRational
    <*> getAdjustOrder

putAdjustOrder :: AdjustOrder -> Put
putAdjustOrder = \case
  AdjustUniform -> putWord8 0
  AdjustStaged sh st -> putWord8 1 >> putList (putList putGlueKind) sh >> putList (putList putGlueKind) st

getAdjustOrder :: Get AdjustOrder
getAdjustOrder =
  getWord8 >>= \case
    0 -> pure AdjustUniform
    1 -> AdjustStaged <$> getList (getList getGlueKind) <*> getList (getList getGlueKind)
    _ -> fail "invalid AdjustOrder"

putGlueKind :: GlueKind -> Put
putGlueKind = \case
  WordSpaceGlue -> putWord8 0
  MiddleDotGlue -> putWord8 1
  BracketsGlue -> putWord8 2
  CommaGlue -> putWord8 3
  FullStopGlue -> putWord8 4
  ParagraphStartGlue -> putWord8 5
  JapaneseWesternGlue -> putWord8 6
  BetweenCharactersGlue -> putWord8 7
  OtherGlue -> putWord8 8
  FillGlue -> putWord8 9
  OutlinedWordSpaceGlue n -> putWord8 10 >> putInt n
  OutlinedOtherSpaceGlue n -> putWord8 11 >> putInt n

getGlueKind :: Get GlueKind
getGlueKind =
  getWord8 >>= \case
    0 -> pure WordSpaceGlue
    1 -> pure MiddleDotGlue
    2 -> pure BracketsGlue
    3 -> pure CommaGlue
    4 -> pure FullStopGlue
    5 -> pure ParagraphStartGlue
    6 -> pure JapaneseWesternGlue
    7 -> pure BetweenCharactersGlue
    8 -> pure OtherGlue
    9 -> pure FillGlue
    10 -> OutlinedWordSpaceGlue <$> getInt
    11 -> OutlinedOtherSpaceGlue <$> getInt
    _ -> fail "invalid GlueKind"

putHyphen :: Hyphen -> Put
putHyphen = \case
  NoHyphen -> putWord8 0
  PatternHyphen sp -> putWord8 1 >> putSp sp
  ExplicitHyphen -> putWord8 2
  WrapMark t -> putWord8 3 >> putText t
  SoftHyphen sp -> putWord8 4 >> putSp sp

getHyphen :: Get Hyphen
getHyphen =
  getWord8 >>= \case
    0 -> pure NoHyphen
    1 -> PatternHyphen <$> getSp
    2 -> pure ExplicitHyphen
    3 -> WrapMark <$> getText
    4 -> SoftHyphen <$> getSp
    _ -> fail "invalid Hyphen"

putItem :: Item -> Put
putItem = \case
  Box w c -> putWord8 0 >> putSp w >> putBoxContent c
  Glue w y z k zw -> putWord8 1 >> putSp w >> putSp y >> putSp z >> putGlueKind k >> putSp zw
  Penalty w p h -> putWord8 2 >> putSp w >> putInt p >> putHyphen h

getItem :: Get Item
getItem =
  getWord8 >>= \case
    0 -> Box <$> getSp <*> getBoxContent
    1 -> Glue <$> getSp <*> getSp <*> getSp <*> getGlueKind <*> getSp
    2 -> Penalty <$> getSp <*> getInt <*> getHyphen
    _ -> fail "invalid Item"

putBoxContent :: BoxContent -> Put
putBoxContent c = do
  putText (bcText c)
  putBool (bcExpandable c)
  putSp (bcProtrudeStart c)
  putSp (bcProtrudeEnd c)
  putInt (bcTag c)
  putLook (bcLook c)
  putSp (bcEdgeStart c)
  putSp (bcEdgeEnd c)
  putList putLook (bcBaseLooks c)
  putSp (bcPadStart c)
  putSp (bcPadEnd c)
  putBoxSource (bcSource c)
  putMaybe putMarkBox (bcMark c)
  putLeaf (bcLeaf c)
  putInt (bcAt c)
  putMaybe (putPair putText putText) (bcWarichu c)
  putMaybe (putPair putSp (putList putItem)) (bcInner c)
  putMaybe putMathBox (bcMath c)

getBoxContent :: Get BoxContent
getBoxContent =
  BoxContent
    <$> getText
    <*> getBool
    <*> getSp
    <*> getSp
    <*> getInt
    <*> getLook
    <*> getSp
    <*> getSp
    <*> getList getLook
    <*> getSp
    <*> getSp
    <*> getBoxSource
    <*> getMaybe getMarkBox
    <*> getLeaf
    <*> getInt
    <*> getMaybe (getPair getText getText)
    <*> getMaybe (getPair getSp (getList getItem))
    <*> getMaybe getMathBox

putMathBox :: MathBox -> Put
putMathBox = \case
  MathBoxDisplay i env rows tex -> putWord8 0 >> putInt i >> putText env >> putList (putList putMathExpr) rows >> putText tex
  MathBoxPhantom t -> putWord8 1 >> putText t
  MathBoxNumber w n -> putWord8 2 >> putText w >> putText n
  MathBoxPiece i expr -> putWord8 3 >> putInt i >> putMathExpr expr
  MathBoxPicture key w h d -> putWord8 4 >> putText key >> putRational w >> putRational h >> putRational d

getMathBox :: Get MathBox
getMathBox =
  getWord8 >>= \case
    0 -> MathBoxDisplay <$> getInt <*> getText <*> getList (getList getMathExpr) <*> getText
    1 -> MathBoxPhantom <$> getText
    2 -> MathBoxNumber <$> getText <*> getText
    3 -> MathBoxPiece <$> getInt <*> getMathExpr
    4 -> MathBoxPicture <$> getText <*> getRational <*> getRational <*> getRational
    _ -> fail "invalid MathBox"

putMathExpr :: MathExpr -> Put
putMathExpr = \case
  MathAtom t -> putWord8 0 >> putText t
  MathSeq xs -> putWord8 1 >> putList putMathExpr xs
  MathOp op xs -> putWord8 2 >> putText op >> putList putMathExpr xs
  MathScript base sup sub -> putWord8 3 >> putMathExpr base >> putMaybe putMathExpr sup >> putMaybe putMathExpr sub
  MathMatrix env rows -> putWord8 4 >> putText env >> putList (putList putMathExpr) rows

getMathExpr :: Get MathExpr
getMathExpr =
  getWord8 >>= \case
    0 -> MathAtom <$> getText
    1 -> MathSeq <$> getList getMathExpr
    2 -> MathOp <$> getText <*> getList getMathExpr
    3 -> MathScript <$> getMathExpr <*> getMaybe getMathExpr <*> getMaybe getMathExpr
    4 -> MathMatrix <$> getText <*> getList (getList getMathExpr)
    _ -> fail "invalid MathExpr"

putLeaf :: Leaf -> Put
putLeaf (Leaf s i) = putList putInt s >> putInt i

getLeaf :: Get Leaf
getLeaf = Leaf <$> getList getInt <*> getInt

putMarkBox :: MarkBox -> Put
putMarkBox (MarkBox p ps mn) = putLook p >> putList (\(i, t, sp) -> putInt i >> putText t >> putSp sp) ps >> putMaybe putMarkNumber mn

getMarkBox :: Get MarkBox
getMarkBox = MarkBox <$> getLook <*> getList ((,,) <$> getInt <*> getText <*> getSp) <*> getMaybe getMarkNumber

putMarkNumber :: MarkNumber -> Put
putMarkNumber = \case
  MarkNumber c n cl b -> putWord8 0 >> putNoteChannel c >> putInt n >> putBool cl >> putBool b
  CiteNoteMarkNumber c n cl b m -> putWord8 1 >> putNoteChannel c >> putInt n >> putBool cl >> putBool b >> putMaybe putText m

getMarkNumber :: Get MarkNumber
getMarkNumber =
  getWord8 >>= \case
    0 -> MarkNumber <$> getNoteChannel <*> getInt <*> getBool <*> getBool
    1 -> CiteNoteMarkNumber <$> getNoteChannel <*> getInt <*> getBool <*> getBool <*> getMaybe getText
    _ -> fail "invalid MarkNumber"

putNoteChannel :: NoteChannel -> Put
putNoteChannel = \case
  ChannelNote -> putWord8 0
  ChannelSidenote -> putWord8 1
  ChannelEndnote -> putWord8 2

getNoteChannel :: Get NoteChannel
getNoteChannel = getWord8 >>= \case 0 -> pure ChannelNote; 1 -> pure ChannelSidenote; 2 -> pure ChannelEndnote; _ -> fail "invalid NoteChannel"

putBoxSource :: BoxSource -> Put
putBoxSource (ss, sp) = putSizeSource ss >> putSrcSpan sp

getBoxSource :: Get BoxSource
getBoxSource = (,) <$> getSizeSource <*> getSrcSpan

putSizeSource :: SizeSource -> Put
putSizeSource = \case
  SourceParagraphStyle t -> putWord8 0 >> putText t
  SourceCharacterStyle t -> putWord8 1 >> putText t
  SourceHeading i -> putWord8 2 >> putInt i
  SourceNoteMark -> putWord8 3
  SourceGrid -> putWord8 4
  SourceHiddenFolio -> putWord8 5
  SourceFigure -> putWord8 6

getSizeSource :: Get SizeSource
getSizeSource =
  getWord8 >>= \case
    0 -> SourceParagraphStyle <$> getText
    1 -> SourceCharacterStyle <$> getText
    2 -> SourceHeading <$> getInt
    3 -> pure SourceNoteMark
    4 -> pure SourceGrid
    5 -> pure SourceHiddenFolio
    6 -> pure SourceFigure
    _ -> fail "invalid SizeSource"

putLook :: Look -> Put
putLook l = do
  putText (lkFace l)
  putText (lkLatinFace l)
  putSp (lkSize l)
  putSynthetic (lkSynthetic l)
  putSynthetic (lkLatinSynthetic l)
  putMaybe putText (lkColor l)
  putKerning (lkKerning l)
  putInt (lkTracking l)
  putBool (lkProportional l)
  putSp (lkBaselineShift l)
  putBool (lkCode l)
  putBool (lkUrl l)
  putMaybe putEnum' (lkKenten l)
  putMaybe putText (lkBackground l)
  putSp (lkPadding l)
  putMaybe putLinkTarget (lkLink l)
  putMaybe putText (lkLang l)
  putText (lkWrapMark l)
  putList putText (lkFeatures l)
  putList (putPair putSrcSpan putText) (lkInlineFeatures l)
  putList putAxisSetting (lkAxisSettings l)
  putMaybe (putMap (putPair putText putBool) putText) (lkEmbeddingScope l)
  putMaybe putInlineGlyph (lkInlineGlyph l)
  putMaybe putSrcSpan (lkOutline l)
  putList (\(a, b, sp) -> putInt a >> putInt b >> putSrcSpan sp) (lkOutlineRanges l)
  putEnum' (lkPosition l)
  putSp (lkNominalSize l)
  putBool (lkScriptGlyphs l)
  putMaybe putDecoration (lkUnderline l)
  putMaybe putDecoration (lkStrikethrough l)
  putBool (lkNoBreak l)
  putBool (lkFullWidthPunctuation l)
  putMaybe putInt (lkRubyBaseLeaf l)
  putMaybe putInt (lkRubyBaseLength l)
  putMaybe putLook (lkRubyReading l)
  putRubyOptions (lkRubyOptions l)
  putMaybe putText (lkRubyOtherReading l)
  putBool (lkRubyFollowed l)
  putBool (lkLatinWord l)
  putMaybe putEnum' (lkQuoteClass l)
  putBool (lkRefNumber l)
  putMaybe (putPair putSp (putMaybe putInt)) (lkBox l)

getLook :: Get Look
getLook =
  Look
    <$> getText
    <*> getText
    <*> getSp
    <*> getSynthetic
    <*> getSynthetic
    <*> getMaybe getText
    <*> getKerning
    <*> getInt
    <*> getBool
    <*> getSp
    <*> getBool
    <*> getBool
    <*> getMaybe getEnum'
    <*> getMaybe getText
    <*> getSp
    <*> getMaybe getLinkTarget
    <*> getMaybe getText
    <*> getText
    <*> getList getText
    <*> getList (getPair getSrcSpan getText)
    <*> getList getAxisSetting
    <*> getMaybe (getMap (getPair getText getBool) getText)
    <*> getMaybe getInlineGlyph
    <*> getMaybe getSrcSpan
    <*> getList ((,,) <$> getInt <*> getInt <*> getSrcSpan)
    <*> getEnum'
    <*> getSp
    <*> getBool
    <*> getMaybe getDecoration
    <*> getMaybe getDecoration
    <*> getBool
    <*> getBool
    <*> getMaybe getInt
    <*> getMaybe getInt
    <*> getMaybe getLook
    <*> getRubyOptions
    <*> getMaybe getText
    <*> getBool
    <*> getBool
    <*> getMaybe getEnum'
    <*> getBool
    <*> getMaybe (getPair getSp (getMaybe getInt))

putSynthetic :: Synthetic -> Put
putSynthetic (Synthetic b s) = putBool b >> putBool s

getSynthetic :: Get Synthetic
getSynthetic = Synthetic <$> getBool <*> getBool

putKerning :: Kerning -> Put
putKerning = \case KernMetrics -> putWord8 0; KernJapaneseEqualWidth -> putWord8 1; KernNone -> putWord8 2

getKerning :: Get Kerning
getKerning = getWord8 >>= \case 0 -> pure KernMetrics; 1 -> pure KernJapaneseEqualWidth; 2 -> pure KernNone; _ -> fail "invalid Kerning"

putAxisSetting :: AxisSetting -> Put
putAxisSetting (AxisSetting m xs) = putMaybe (putPair putSrcSpan putText) m >> putList (\(sp, t, r) -> putSrcSpan sp >> putText t >> putRational r) xs

getAxisSetting :: Get AxisSetting
getAxisSetting = AxisSetting <$> getMaybe (getPair getSrcSpan getText) <*> getList ((,,) <$> getSrcSpan <*> getText <*> getRational)

putInlineGlyph :: InlineGlyph -> Put
putInlineGlyph = \case
  VariationRequest sp c1 c2 -> putWord8 0 >> putSrcSpan sp >> putChar' c1 >> putChar' c2
  CidRequest a b c -> putWord8 1 >> putPair putSrcSpan putInt a >> putPair putSrcSpan putText b >> putPair putSrcSpan putText c
  ShortKagiRequest sp -> putWord8 2 >> putSrcSpan sp

getInlineGlyph :: Get InlineGlyph
getInlineGlyph =
  getWord8 >>= \case
    0 -> VariationRequest <$> getSrcSpan <*> getChar' <*> getChar'
    1 -> CidRequest <$> getPair getSrcSpan getInt <*> getPair getSrcSpan getText <*> getPair getSrcSpan getText
    2 -> ShortKagiRequest <$> getSrcSpan
    _ -> fail "invalid InlineGlyph"

putDecoration :: Decoration -> Put
putDecoration (Decoration w o s c sz sh l) = putSp w >> putSp o >> putRuleStyle s >> putMaybe putText c >> putSp sz >> putSp sh >> putBool l

getDecoration :: Get Decoration
getDecoration = Decoration <$> getSp <*> getSp <*> getRuleStyle <*> getMaybe getText <*> getSp <*> getSp <*> getBool

putRuleStyle :: RuleStyle -> Put
putRuleStyle = \case
  RuleSolid -> putWord8 0
  RuleMulti xs -> putWord8 1 >> putList putInt xs
  RuleDashed a b -> putWord8 2 >> putSp a >> putSp b
  RuleDotted a -> putWord8 3 >> putSp a
  RuleJapaneseDots a -> putWord8 4 >> putSp a
  RuleWavy -> putWord8 5

getRuleStyle :: Get RuleStyle
getRuleStyle =
  getWord8 >>= \case
    0 -> pure RuleSolid
    1 -> RuleMulti <$> getList getInt
    2 -> RuleDashed <$> getSp <*> getSp
    3 -> RuleDotted <$> getSp
    4 -> RuleJapaneseDots <$> getSp
    5 -> pure RuleWavy
    _ -> fail "invalid RuleStyle"

putLinkTarget :: LinkTarget -> Put
putLinkTarget = \case
  LinkUri t -> putWord8 0 >> putText t
  LinkTo d -> putWord8 1 >> putLinkDest d

getLinkTarget :: Get LinkTarget
getLinkTarget = getWord8 >>= \case 0 -> LinkUri <$> getText; 1 -> LinkTo <$> getLinkDest; _ -> fail "invalid LinkTarget"

putLinkDest :: LinkDest -> Put
putLinkDest = \case
  DestLabel t -> putWord8 0 >> putText t
  DestHeading sp -> putWord8 1 >> putSrcSpan sp
  DestNote nid -> putWord8 2 >> putNoteId nid
  DestNoteMark nid -> putWord8 3 >> putNoteId nid
  DestIndexMark sp -> putWord8 4 >> putSrcSpan sp
  DestBibEntry sp t -> putWord8 5 >> putSrcSpan sp >> putText t

getLinkDest :: Get LinkDest
getLinkDest =
  getWord8 >>= \case
    0 -> DestLabel <$> getText
    1 -> DestHeading <$> getSrcSpan
    2 -> DestNote <$> getNoteId
    3 -> DestNoteMark <$> getNoteId
    4 -> DestIndexMark <$> getSrcSpan
    5 -> DestBibEntry <$> getSrcSpan <*> getText
    _ -> fail "invalid LinkDest"

putRubyOptions :: RubyOptions -> Put
putRubyOptions (RubyOptions s oh sz al rk ok) = do
  putEnum' s
  putEnum' oh
  putMaybe putRubySize sz
  putMaybe putText al
  putList (putMaybe putText) rk
  putList (putMaybe putText) ok

getRubyOptions :: Get RubyOptions
getRubyOptions = RubyOptions <$> getEnum' <*> getEnum' <*> getMaybe getRubySize <*> getMaybe getText <*> getList (getMaybe getText) <*> getList (getMaybe getText)

putRubySize :: RubySize -> Put
putRubySize = \case RubySizeAbsolute sp -> putWord8 0 >> putSp sp; RubySizeRelative r -> putWord8 1 >> putRational r

getRubySize :: Get RubySize
getRubySize = getWord8 >>= \case 0 -> RubySizeAbsolute <$> getSp; 1 -> RubySizeRelative <$> getRational; _ -> fail "invalid RubySize"

-- | Inlines in CBOR, which has the ranges alone, then the orders of their spans that are not 0 (root ADR 0810).
putInlines :: [Inline] -> Put
putInlines ins = do
  putBytes (toStrictByteString (encodeTerm (inlinesTerm ins)))
  putList (putPair putInt putInt) [(i, spanNth sp) | (i, sp) <- zip [0 ..] (concatMap spans ins), spanNth sp /= 0]
  where
    spans = getConst . traverseInlineSpans (\sp -> Const [sp])

getInlines :: Get [Inline]
getInlines = do
  bs <- getBytes
  orders <- IntMap.fromList <$> getList (getPair getInt getInt)
  let ordered sp = state $ \i -> (sp {spanNth = IntMap.findWithDefault 0 i orders}, i + 1)
  case deserialiseFromBytes decodeTerm (BL.fromStrict bs) of
    Right (rest, term) | BL.null rest -> case termInlinesE term of
      Right ins -> pure (if IntMap.null orders then ins else evalState (traverse (traverseInlineSpans ordered) ins) 0)
      Left _ -> fail "invalid Inlines term"
    _ -> fail "invalid Inlines CBOR"

putAnchor :: Anchor -> Put
putAnchor = \case
  AnchorNote i n sp body -> putWord8 0 >> putInt i >> putInt n >> putSrcSpan sp >> putList putInlines body
  AnchorSidenote i n sp body -> putWord8 1 >> putInt i >> putInt n >> putSrcSpan sp >> putList putInlines body
  AnchorPageRef i t -> putWord8 2 >> putInt i >> putText t
  AnchorIndex i sp -> putWord8 3 >> putInt i >> putSrcSpan sp

getAnchor :: Get Anchor
getAnchor =
  getWord8 >>= \case
    0 -> AnchorNote <$> getInt <*> getInt <*> getSrcSpan <*> getList getInlines
    1 -> AnchorSidenote <$> getInt <*> getInt <*> getSrcSpan <*> getList getInlines
    2 -> AnchorPageRef <$> getInt <*> getText
    3 -> AnchorIndex <$> getInt <*> getSrcSpan
    _ -> fail "invalid Anchor"

putTableResult :: TableResult -> Put
putTableResult = \case
  Left r -> putWord8 0 >> putTableRefusal r
  Right (st, cells) -> putWord8 1 >> putSetTable st >> putList (putList (putList putCellExtras)) cells
  where
    putCellExtras (ns, sns, mks) = putList (putPair putNoteId (putList putLine)) ns >> putList (putPair putSrcSpan (putList putPartLine)) sns >> putList putSrcSpan mks

getTableResult :: Get TableResult
getTableResult =
  getWord8 >>= \case
    0 -> Left <$> getTableRefusal
    1 -> Right <$> ((,) <$> getSetTable <*> getList (getList (getList getCellExtras)))
    _ -> fail "invalid TableResult"
  where
    getCellExtras = (,,) <$> getList (getPair getNoteId (getList getLine)) <*> getList (getPair getSrcSpan (getList getPartLine)) <*> getList getSrcSpan

putTableRefusal :: TableRefusal -> Put
putTableRefusal = \case
  TooManyCells n -> putWord8 0 >> putInt n
  LayoutRefused es -> putWord8 1 >> putList putTableError es

getTableRefusal :: Get TableRefusal
getTableRefusal = getWord8 >>= \case 0 -> TooManyCells <$> getInt; 1 -> LayoutRefused <$> getList getTableError; _ -> fail "invalid TableRefusal"

putTableError :: TableError -> Put
putTableError = \case
  ColumnsTooWide a b -> putWord8 0 >> putSp a >> putSp b
  WidthsTooWide a b -> putWord8 1 >> putSp a >> putSp b
  ColumnTooNarrow i a b -> putWord8 2 >> putInt i >> putSp a >> putSp b
  RegionTooNarrow m i -> putWord8 3 >> putMaybe putInt m >> putInt i

getTableError :: Get TableError
getTableError =
  getWord8 >>= \case
    0 -> ColumnsTooWide <$> getSp <*> getSp
    1 -> WidthsTooWide <$> getSp <*> getSp
    2 -> ColumnTooNarrow <$> getInt <*> getSp <*> getSp
    3 -> RegionTooNarrow <$> getMaybe getInt <*> getInt
    _ -> fail "invalid TableError"

putSetTable :: SetTable -> Put
putSetTable (SetTable ws w hdr rows hl rls sps) = do
  putList putSp ws
  putSp w
  putList putSetCell hdr
  putList (putList putSetCell) rows
  putInt hl
  putList putInt rls
  putList (putList putCellSpan) sps

getSetTable :: Get SetTable
getSetTable = SetTable <$> getList getSp <*> getSp <*> getList getSetCell <*> getList (getList getSetCell) <*> getInt <*> getList getInt <*> getList (getList getCellSpan)

putSetCell :: SetCell -> Put
putSetCell (SetCell off ls sh) = putSp off >> putList putLine ls >> putList putSp sh

getSetCell :: Get SetCell
getSetCell = SetCell <$> getSp <*> getList getLine <*> getList getSp

putCellSpan :: CellSpan -> Put
putCellSpan = \case CellOrigin r c -> putWord8 0 >> putInt r >> putInt c; CellCovered -> putWord8 1

getCellSpan :: Get CellSpan
getCellSpan = getWord8 >>= \case 0 -> CellOrigin <$> getInt <*> getInt; 1 -> pure CellCovered; _ -> fail "invalid CellSpan"

-- PoC: the parts of the codec that 'Golem.Typeset.GalleyCompact' uses

-- | A span written in the source, of nothing else.
plainAt :: Int -> Int -> Int -> Int -> SrcSpan
plainAt f a b nth = (mkSpan (FileId f) a b) {spanNth = nth}

putRare :: (Maybe MarkBox, Maybe (T.Text, T.Text), Maybe (Sp, [Item]), Maybe MathBox) -> Put
putRare (a, b, c, d) = putMaybe putMarkBox a >> putMaybe (putPair putText putText) b >> putMaybe (putPair putSp (putList putItem)) c >> putMaybe putMathBox d

getRare :: Get (Maybe MarkBox, Maybe (T.Text, T.Text), Maybe (Sp, [Item]), Maybe MathBox)
getRare = (,,,) <$> getMaybe getMarkBox <*> getMaybe (getPair getText getText) <*> getMaybe (getPair getSp (getList getItem)) <*> getMaybe getMathBox

putLineRest :: Line -> Put
putLineRest l = putLine l {lineItems = []}

getLineRest :: Get ([Item] -> Line)
getLineRest = (\l xs -> l {lineItems = xs}) <$> getLine

putComposedRest :: Composed -> Put
putComposedRest c = putComposed c {cLines = [], cNotes = [], cSidenotes = [], cItems = []}

getComposedRest :: Get ([Line] -> [(NoteId, [Line])] -> [(Int, SrcSpan, [PartLine])] -> [Item] -> Composed)
getComposedRest = (\c a b d e -> c {cLines = a, cNotes = b, cSidenotes = d, cItems = e}) <$> getComposed
