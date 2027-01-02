{- | Disk cache for chapter-level evaluation ('EvalResult') in galley builds
(root ADR 0662).
-}
module Golem.Evaluate.Cache
  ( evalCacheKey,
    loadEvalCache,
    saveEvalCache,
  )
where

import Codec.CBOR.Read (deserialiseFromBytes)
import Codec.CBOR.Term (decodeTerm)
import Control.Exception (IOException, try)
import Control.Monad (replicateM)
import Control.Monad.State.Strict (State, evalState, state)
import Data.Binary (Get, Put, get, getWord8, put, putWord8)
import Data.Binary.Get (runGetOrFail)
import Data.Binary.Put (runPut)
import Data.ByteString (ByteString)
import Data.ByteString qualified as BS
import Data.ByteString.Lazy qualified as BL
import Data.Functor.Const (Const (..))
import Data.List.NonEmpty (NonEmpty ((:|)))
import Data.List.NonEmpty qualified as NE
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Ratio (denominator, numerator, (%))
import Data.Set (Set)
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Golem.Doc.Cbor (encodeDocument, termDocumentE)
import Golem.Doc.Drawing (Drawing (..), Fill (..), Paint (..), PdfOp (..), PrintInks (..), ProcessColor, ResolvedDrawing, Shading (..), Stroke (..), Transform (..))
import Golem.Doc.Drawing qualified as Draw
import Golem.Doc.IR (Block (..), BlockBody (..), BreakKind (..), Code (codeLangSpan), Document (..), FigureCaptionAlign (..), FigureCaptionPosition (..), IndexKind (..), MathExpr (..), NumberStyle (..))
import Golem.Doc.Made (documentNodeSpans, traverseLanguageSpans, traverseSpans)
import Golem.Eval.Builtin (TableFormat (..))
import Golem.Eval.File.Context (EvalResult (..), Overrides (..), Space (..), Usage (..), VarImports (..))
import Golem.Eval.RegexStyle (RegexCandidate (..))
import Golem.Eval.Value (ArgType (..), BuiltinChoice (..), Content (..), OpenTypeFeature (..), Value (..), fontTagText, makeFontTag)
import Golem.Geometry (SubPath (..))
import Golem.Geometry qualified as Geo
import Golem.Length (Sp (..))
import Golem.Numerals.Numbering (TitlePiece (..))
import Golem.Parser.SourceSettings (ParagraphSeparator (..), SourceSettings (..))
import Golem.Project.Feature (Feature (..), FeatureSite (..))
import Golem.Project.Position (Position (..))
import Golem.Project.Style.Local (LocalStyles (..))
import Golem.Project.Style.Types
  ( AnchorIssue (..),
    BoxSide (..),
    CharBox (..),
    CharStyleDef (..),
    DecorationSpec (..),
    Dim (..),
    FrameXFrom (..),
    GradientDef (..),
    HeadForm (..),
    HeadPick (..),
    Kerning (..),
    KinsokuChoice (..),
    LineAdjustment (..),
    LineBreaks (..),
    OpeningIndent (..),
    ParaStart (..),
    ParaStyleDef (..),
    ParagraphPitch (..),
    PathDef (..),
    PunctuationWidth (..),
    RegexStyleDef (..),
    RuleSpec (..),
    RuleStyle (..),
    RunningRef (..),
    TitleFormatPart (..),
    anchorScopes,
    anchorSteps,
  )
import Golem.Syntax.Diagnostic (Diagnostic (..), DiagnosticCode (..), Fact (..), Fix (..), Severity (..))
import Golem.Syntax.Sha256 (sha256)
import Golem.Syntax.Span (AnchorStep (..), FileId (..), Made (..), Segment (..), SourceNode (..), SrcSpan (..), mkSpan)
import Numeric (showHex)
import System.Directory (createDirectoryIfMissing, renameFile)
import System.FilePath ((</>))
import Toml.Schema.Matcher (Scope (..))

evalMagic :: ByteString
evalMagic = "GOLEM_GALLEY_EVAL_V10"

hexKey :: ByteString -> FilePath
hexKey = concatMap (\w -> let s = showHex w "" in if length s == 1 then '0' : s else s) . BS.unpack

{- | Content hash key for a chapter's evaluation cache: combines the
project-level key (manifest, style, plugins, functions, bibliography,
assets), the chapter's FileId, path, text, source settings, and its
resolved variable imports from earlier chapters.
-}
evalCacheKey ::
  ByteString ->
  FileId ->
  FilePath ->
  Text ->
  SourceSettings ->
  VarImports ->
  ByteString
evalCacheKey projectKey fid path content settings imports =
  sha256 . BL.toStrict . runPut $ do
    putBS evalMagic
    putBS projectKey
    putFileId fid
    putText (T.pack path)
    putText content
    putSourceSettings settings
    putVarImports imports

loadEvalCache :: FilePath -> ByteString -> IO (Maybe EvalResult)
loadEvalCache dir key = do
  let path = dir </> (hexKey key <> ".bin")
  res <- try (BS.readFile path) :: IO (Either IOException ByteString)
  case res of
    Left _ -> pure Nothing
    Right bs -> case runGetOrFail (getMagic >> getEvalResult) (BL.fromStrict bs) of
      Left _ -> pure Nothing
      Right (_, _, !val) -> pure (Just val)
  where
    getMagic = do
      m <- getBS (BS.length evalMagic)
      if m == evalMagic then pure () else fail "bad magic"

saveEvalCache :: FilePath -> ByteString -> EvalResult -> IO ()
saveEvalCache dir key val = do
  createDirectoryIfMissing True dir
  let path = dir </> (hexKey key <> ".bin")
      tmp = path <> ".tmp"
      bytes = BL.toStrict (runPut (putBS evalMagic >> putEvalResult val))
  res <- try (BS.writeFile tmp bytes >> renameFile tmp path) :: IO (Either IOException ())
  case res of
    Left _ -> pure ()
    Right () -> pure ()

-- ------------------------------------------------------------------ primitives

putBS :: ByteString -> Put
putBS bs = put (BS.length bs) >> mapM_ putWord8 (BS.unpack bs)

getBS :: Int -> Get ByteString
getBS n = BS.pack <$> replicateM n getWord8

getBSLen :: Get ByteString
getBSLen = get >>= getBS

putText :: Text -> Put
putText = putBS . TE.encodeUtf8

getText :: Get Text
getText = do
  bs <- getBSLen
  case TE.decodeUtf8' bs of
    Left err -> fail (show err)
    Right t -> pure t

putList :: (a -> Put) -> [a] -> Put
putList f xs = put (length xs) >> mapM_ f xs

getList :: Get a -> Get [a]
getList g = do
  n <- get
  if n < 0 then fail "negative list length" else replicateM n g

putNonEmpty :: (a -> Put) -> NonEmpty a -> Put
putNonEmpty f = putList f . NE.toList

getNonEmpty :: Get a -> Get (NonEmpty a)
getNonEmpty g = do
  xs <- getList g
  case xs of
    [] -> fail "empty NonEmpty"
    (y : ys) -> pure (y :| ys)

putMaybe :: (a -> Put) -> Maybe a -> Put
putMaybe _ Nothing = putWord8 0
putMaybe f (Just x) = putWord8 1 >> f x

getMaybe :: Get a -> Get (Maybe a)
getMaybe g =
  getWord8 >>= \case
    0 -> pure Nothing
    1 -> Just <$> g
    _ -> fail "bad Maybe"

putPair :: (a -> Put) -> (b -> Put) -> (a, b) -> Put
putPair pa pb (a, b) = pa a >> pb b

getPair :: Get a -> Get b -> Get (a, b)
getPair ga gb = (,) <$> ga <*> gb

putMap :: (k -> Put) -> (v -> Put) -> Map k v -> Put
putMap pk pv = putList (putPair pk pv) . Map.toAscList

getMap :: (Ord k) => Get k -> Get v -> Get (Map k v)
getMap gk gv = Map.fromList <$> getList (getPair gk gv)

putSet :: (a -> Put) -> Set a -> Put
putSet pa = putList pa . Set.toAscList

getSet :: (Ord a) => Get a -> Get (Set a)
getSet ga = Set.fromList <$> getList ga

putRational :: Rational -> Put
putRational r = put (numerator r) >> put (denominator r)

getRational :: Get Rational
getRational = do
  n <- get
  d <- get
  if d == 0 then fail "zero denominator" else pure (n % d)

putSp :: Sp -> Put
putSp (Sp n) = put n

getSp :: Get Sp
getSp = Sp <$> get

putEnumWord8 :: (Enum a) => a -> Put
putEnumWord8 = putWord8 . fromIntegral . fromEnum

getEnumWord8 :: (Enum a, Bounded a) => Get a
getEnumWord8 = do
  w <- fromIntegral <$> getWord8
  let lo = fromEnum (minBound `asTypeOf` result)
      hi = fromEnum (maxBound `asTypeOf` result)
      result = if w >= lo && w <= hi then toEnum w else error "unreachable"
  if w >= lo && w <= hi
    then pure result
    else fail "enum out of bounds"

-- ------------------------------------------------------------------ spans

putFileId :: FileId -> Put
putFileId (FileId n) = put n

getFileId :: Get FileId
getFileId = FileId <$> get

putSpanMade :: Made -> Put
putSpanMade = \case
  Unmade -> putWord8 0
  Borrowed sp -> putWord8 1 >> putSrcSpan sp
  Placeless sp -> putWord8 2 >> putSrcSpan sp

getSpanMade :: Get Made
getSpanMade =
  getWord8 >>= \case
    0 -> pure Unmade
    1 -> Borrowed <$> getSrcSpan
    2 -> Placeless <$> getSrcSpan
    _ -> fail "bad Made"

putSourceNode :: SourceNode -> Put
putSourceNode (SourceNode steps sp) = putList (\(AnchorStep k i) -> putText k >> put i) steps >> putSrcSpan sp

getSourceNode :: Get SourceNode
getSourceNode = SourceNode <$> getList (AnchorStep <$> getText <*> get) <*> getSrcSpan

putSegment :: Golem.Syntax.Span.Segment -> Put
putSegment (Golem.Syntax.Span.Segment k n sp) =
  putWord8 (fromIntegral (fromEnum k)) >> put n >> putSrcSpan sp

getSegment :: Get Golem.Syntax.Span.Segment
getSegment = Golem.Syntax.Span.Segment . toEnum . fromIntegral <$> getWord8 <*> get <*> getSrcSpan

putSrcSpan :: SrcSpan -> Put
putSrcSpan (MkSrcSpan f s e nth made origins node) = do
  putFileId f
  put s
  put e
  put nth
  putSpanMade made
  putMaybe (putList putSegment) origins
  putMaybe putSourceNode node

getSrcSpan :: Get SrcSpan
getSrcSpan = MkSrcSpan <$> getFileId <*> get <*> get <*> get <*> getSpanMade <*> getMaybe (getList getSegment) <*> getMaybe getSourceNode

-- ------------------------------------------------------------------ Document & Content

putDocument :: Document -> Put
putDocument doc = do
  putBS (encodeDocument doc)
  putList putSrcSpan (documentNodeSpans doc)
  putList (putMaybe putSrcSpan) (languageSpans doc)

-- | Where the languages of the code blocks are written, which the CBOR does not have (root ADR 0856).
languageSpans :: Document -> [Maybe SrcSpan]
languageSpans = getConst . traverseLanguageSpans (\_ c -> Const [codeLangSpan c])

getDocument :: Get Document
getDocument = do
  cborBytes <- getBSLen
  spans <- getList getSrcSpan
  languages <- getList (getMaybe getSrcSpan)
  doc <- case deserialiseFromBytes decodeTerm (BL.fromStrict cborBytes) of
    Left err -> fail ("cbor decode failed: " <> show err)
    Right (_, term) -> case termDocumentE term of
      Left err -> fail ("document decode failed: " <> show err)
      Right d -> pure d
  let next :: State [s] s
      next = state (\case (s : ss) -> (s, ss); [] -> error "span count mismatch")
      withSpans = evalState (traverseSpans (const next) doc) spans
  if length (documentNodeSpans doc) /= length spans || length (languageSpans doc) /= length languages
    then fail "document span count mismatch"
    else pure (evalState (traverseLanguageSpans (\_ _ -> next) withSpans) languages)

putBlocks :: [Block] -> Put
putBlocks bs = putDocument (Document (FileId 0) bs)

getBlocks :: Get [Block]
getBlocks = do
  Document _ bs <- getDocument
  pure bs

-- ------------------------------------------------------------------ EvalResult

putEvalResult :: EvalResult -> Put
putEvalResult er = do
  putDocument (erDocument er)
  putMap putText putValue (erExports er)
  putUsage (erUsage er)
  putList putDiagnostic (erDiagnostics er)
  putSourceSettings (erSource er)
  putLocalStyles (erStyles er)
  putMap putSrcSpan putSrcSpan (erNumberSites er)
  putMap putText putBS (erImages er)
  putMap putText putResolvedDrawing (erDrawings er)
  putMap put putPathDef (erPaths er)
  putList (putList putRegexCandidate) (erRegexMatches er)

getEvalResult :: Get EvalResult
getEvalResult =
  EvalResult
    <$> getDocument
    <*> getMap getText getValue
    <*> getUsage
    <*> getList getDiagnostic
    <*> getSourceSettings
    <*> getLocalStyles
    <*> getMap getSrcSpan getSrcSpan
    <*> getMap getText getBSLen
    <*> getMap getText getResolvedDrawing
    <*> getMap get getPathDef
    <*> getList (getList getRegexCandidate)

putVarImports :: VarImports -> Put
putVarImports = \case
  ResolvedImports m -> putWord8 0 >> putMap putText (putMap putText putValue) m
  UnresolvedImports -> putWord8 1

putArgType :: ArgType -> Put
putArgType = \case
  ArgNat -> putWord8 0
  ArgInt -> putWord8 1
  ArgRat -> putWord8 2
  ArgString -> putWord8 3
  ArgSymbol -> putWord8 4
  ArgBool -> putWord8 5
  ArgList t -> putWord8 6 >> putArgType t
  ArgAdt n ts -> putWord8 7 >> putText n >> putList putArgType ts
  ArgTypeVar i -> putWord8 8 >> put i

getArgType :: Get ArgType
getArgType =
  getWord8 >>= \case
    0 -> pure ArgNat
    1 -> pure ArgInt
    2 -> pure ArgRat
    3 -> pure ArgString
    4 -> pure ArgSymbol
    5 -> pure ArgBool
    6 -> ArgList <$> getArgType
    7 -> ArgAdt <$> getText <*> getList getArgType
    8 -> ArgTypeVar <$> get
    _ -> fail "bad ArgType"

putBuiltinChoice :: BuiltinChoice -> Put
putBuiltinChoice = \case
  KentenChoice k -> putWord8 0 >> putEnumWord8 k
  FontTagChoice ft -> putWord8 1 >> putText (fontTagText ft)
  FeatureChoice f ->
    putWord8 2 >> case f of
      FeatureEnable ft -> putWord8 0 >> putText (fontTagText ft)
      FeatureDisable ft -> putWord8 1 >> putText (fontTagText ft)
      FeatureSelect ft n -> putWord8 2 >> putText (fontTagText ft) >> put n
  GradientFillChoice t -> putWord8 3 >> putText t
  BreakKindChoice b -> putWord8 4 >> putWord8 (case b of BreakPage -> 0; BreakRecto -> 1; BreakVerso -> 2; BreakColumn -> 3)
  NumberStyleChoice s -> putWord8 5 >> putWord8 (case s of StyleKanji -> 0; StyleKanjiDigits -> 1; StyleTcy -> 2)
  IndexRangeChoice k ->
    putWord8 6 >> case k of
      IndexPoint -> putWord8 0
      IndexRangeBegin -> putWord8 1
      IndexRangeEnd -> putWord8 2
      IndexSee sk ts -> putWord8 3 >> putEnumWord8 sk >> putList putText ts
  TableFormatChoice f -> putWord8 7 >> putWord8 (case f of TableCsv -> 0; TableTsv -> 1)
  FigureCaptionPositionChoice p -> putWord8 8 >> putWord8 (case p of FigCaptionAbove -> 0; FigCaptionBelow -> 1; FigCaptionSide -> 2)
  FigureCaptionAlignChoice a -> putWord8 9 >> putWord8 (case a of FigCaptionStart -> 0; FigCaptionCenter -> 1; FigCaptionEnd -> 2)

getBuiltinChoice :: Get BuiltinChoice
getBuiltinChoice =
  getWord8 >>= \case
    0 -> KentenChoice <$> getEnumWord8
    1 -> do
      t <- getText
      case makeFontTag t of
        Just ft -> pure (FontTagChoice ft)
        Nothing -> fail "bad FontTag"
    2 -> do
      let getFT = getText >>= maybe (fail "bad FontTag") pure . makeFontTag
      FeatureChoice
        <$> ( getWord8 >>= \case
                0 -> FeatureEnable <$> getFT
                1 -> FeatureDisable <$> getFT
                2 -> FeatureSelect <$> getFT <*> get
                _ -> fail "bad OpenTypeFeature"
            )
    3 -> GradientFillChoice <$> getText
    4 -> BreakKindChoice <$> (getWord8 >>= \case 0 -> pure BreakPage; 1 -> pure BreakRecto; 2 -> pure BreakVerso; 3 -> pure BreakColumn; _ -> fail "bad BreakKind")
    5 -> NumberStyleChoice <$> (getWord8 >>= \case 0 -> pure StyleKanji; 1 -> pure StyleKanjiDigits; 2 -> pure StyleTcy; _ -> fail "bad NumberStyle")
    6 ->
      IndexRangeChoice
        <$> ( getWord8 >>= \case
                0 -> pure IndexPoint
                1 -> pure IndexRangeBegin
                2 -> pure IndexRangeEnd
                3 -> IndexSee <$> getEnumWord8 <*> getList getText
                _ -> fail "bad IndexKind"
            )
    7 -> TableFormatChoice <$> (getWord8 >>= \case 0 -> pure TableCsv; 1 -> pure TableTsv; _ -> fail "bad TableFormat")
    8 -> FigureCaptionPositionChoice <$> (getWord8 >>= \case 0 -> pure FigCaptionAbove; 1 -> pure FigCaptionBelow; 2 -> pure FigCaptionSide; _ -> fail "bad FigCapPos")
    9 -> FigureCaptionAlignChoice <$> (getWord8 >>= \case 0 -> pure FigCaptionStart; 1 -> pure FigCaptionCenter; 2 -> pure FigCaptionEnd; _ -> fail "bad FigCapAlign")
    _ -> fail "bad BuiltinChoice"

putContent :: Content -> Put
putContent = \case
  ContentParagraphs bs -> putWord8 0 >> putBlocks (NE.toList bs)
  ContentFigure fig -> putWord8 1 >> putBlocks [Block (mkSpan (FileId 0) 0 0) Nothing Nothing (FigureBlock fig)]

getContent :: Get Content
getContent =
  getWord8 >>= \case
    0 -> do
      bs <- getBlocks
      case bs of
        [] -> fail "empty ContentParagraphs"
        (x : xs) -> pure (ContentParagraphs (x :| xs))
    1 -> do
      bs <- getBlocks
      case bs of
        [Block _ _ _ (FigureBlock fig)] -> pure (ContentFigure fig)
        _ -> fail "bad ContentFigure"
    _ -> fail "bad Content"

putValue :: Value -> Put
putValue = \case
  VNat n -> putWord8 0 >> put n
  VInt i -> putWord8 1 >> put i
  VRat r -> putWord8 2 >> putRational r
  VString t -> putWord8 3 >> putText t
  VSymbol t -> putWord8 4 >> putText t
  VChoice c -> putWord8 5 >> putBuiltinChoice c
  VPublicAdt t ts c vs -> putWord8 6 >> putText t >> putList putArgType ts >> putText c >> putList putValue vs
  VBool b -> putWord8 7 >> put b
  VNil -> putWord8 8
  VArray vs -> putWord8 9 >> putList putValue vs
  VHash m -> putWord8 10 >> putMap putText putValue m
  VRange a b -> putWord8 11 >> put a >> put b
  VContent c -> putWord8 12 >> putContent c

getValue :: Get Value
getValue =
  getWord8 >>= \case
    0 -> VNat <$> get
    1 -> VInt <$> get
    2 -> VRat <$> getRational
    3 -> VString <$> getText
    4 -> VSymbol <$> getText
    5 -> VChoice <$> getBuiltinChoice
    6 -> VPublicAdt <$> getText <*> getList getArgType <*> getText <*> getList getValue
    7 -> VBool <$> get
    8 -> pure VNil
    9 -> VArray <$> getList getValue
    10 -> VHash <$> getMap getText getValue
    11 -> VRange <$> get <*> get
    12 -> VContent <$> getContent
    _ -> fail "bad Value"

putSpace :: Space -> Put
putSpace = \case
  InlineSpace -> putWord8 0
  BlockSpace -> putWord8 1
  ExprSpace -> putWord8 2

getSpace :: Get Space
getSpace =
  getWord8 >>= \case
    0 -> pure InlineSpace
    1 -> pure BlockSpace
    2 -> pure ExprSpace
    _ -> fail "bad Space"

putUsage :: Usage -> Put
putUsage u = do
  putList (putPair putText putSrcSpan) (usageDefined u)
  putSet putText (usageReferenced u)
  putMap putText (putSet putText) (usageNamespaceRefs u)
  putList (\(a, b, c) -> putText a >> putText (T.pack b) >> putSrcSpan c) (usageImports u)
  putList (\(a, b, c, d) -> putText a >> putText b >> putText (T.pack c) >> putSrcSpan d) (usageListed u)
  putSet putText (usageListedRefs u)
  let Overrides ps ls = usageOverrides u
  putSet (putPair putSpace putText) ps
  putList (\(s, n, i) -> putSpace s >> putText n >> put i) ls

getUsage :: Get Usage
getUsage =
  Usage
    <$> getList (getPair getText getSrcSpan)
    <*> getSet getText
    <*> getMap getText (getSet getText)
    <*> getList ((,,) <$> getText <*> (T.unpack <$> getText) <*> getSrcSpan)
    <*> getList ((,,,) <$> getText <*> getText <*> (T.unpack <$> getText) <*> getSrcSpan)
    <*> getSet getText
    <*> (Overrides <$> getSet (getPair getSpace getText) <*> getList ((,,) <$> getSpace <*> getText <*> get))

putDiagnostic :: Diagnostic -> Put
putDiagnostic d = do
  let DiagnosticCode c = diagCode d
  putText c
  putWord8 $ case diagSeverity d of Error -> 0; Warning -> 1; Notice -> 2; Info -> 3
  putSrcSpan (diagSpan d)
  putText (diagMessage d)
  putList (putPair putSrcSpan putText) (diagRelated d)
  putList (\f -> putText (fixTitle f) >> putList (putPair putSrcSpan putText) (fixEdits f)) (diagFixes d)
  putList (putPair putText putFact) (diagFacts d)
  where
    putFact = \case
      FactInt i -> putWord8 0 >> put i
      FactText t -> putWord8 1 >> putText t
      FactInts is -> putWord8 2 >> putList put is
      FactTexts ts -> putWord8 3 >> putList putText ts
      FactBool b -> putWord8 4 >> put b

getDiagnostic :: Get Diagnostic
getDiagnostic =
  Diagnostic . DiagnosticCode
    <$> getText
    <*> (getWord8 >>= \case 0 -> pure Error; 1 -> pure Warning; 2 -> pure Notice; 3 -> pure Info; _ -> fail "bad Severity")
    <*> getSrcSpan
    <*> getText
    <*> getList (getPair getSrcSpan getText)
    <*> getList (Fix <$> getText <*> getList (getPair getSrcSpan getText))
    <*> getList (getPair getText getFact)
  where
    getFact =
      getWord8 >>= \case
        0 -> FactInt <$> get
        1 -> FactText <$> getText
        2 -> FactInts <$> getList get
        3 -> FactTexts <$> getList getText
        4 -> FactBool <$> get
        _ -> fail "bad Fact"

putSourceSettings :: SourceSettings -> Put
putSourceSettings (SourceSettings sep) = putWord8 $ case sep of BlankLineSeparated -> 0; LineSeparated -> 1

getSourceSettings :: Get SourceSettings
getSourceSettings =
  SourceSettings <$> (getWord8 >>= \case 0 -> pure BlankLineSeparated; 1 -> pure LineSeparated; _ -> fail "bad ParagraphSeparator")

-- ------------------------------------------------------------------ LocalStyles

putDim :: Dim -> Put
putDim = \case
  Abs sp -> putWord8 0 >> putSp sp
  Zw r -> putWord8 1 >> putRational r

getDim :: Get Dim
getDim =
  getWord8 >>= \case
    0 -> Abs <$> getSp
    1 -> Zw <$> getRational
    _ -> fail "bad Dim"

putKerning :: Kerning -> Put
putKerning = \case
  KernMetrics -> putWord8 0
  KernJapaneseEqualWidth -> putWord8 1
  KernNone -> putWord8 2
  KernOptical -> putWord8 3

getKerning :: Get Kerning
getKerning =
  getWord8 >>= \case
    0 -> pure KernMetrics
    1 -> pure KernJapaneseEqualWidth
    2 -> pure KernNone
    3 -> pure KernOptical
    _ -> fail "bad Kerning"

putFeature :: Feature -> Put
putFeature f = do
  putText (ftTag f)
  put (ftValue f)
  case ftSite f of
    SiteNone -> putWord8 0
    SiteToml l c -> putWord8 1 >> put l >> put c
    SiteSource sp -> putWord8 2 >> putSrcSpan sp

getFeature :: Get Feature
getFeature =
  Feature
    <$> getText
    <*> get
    <*> ( getWord8 >>= \case
            0 -> pure SiteNone
            1 -> SiteToml <$> get <*> get
            2 -> SiteSource <$> getSrcSpan
            _ -> fail "bad FeatureSite"
        )

putPosition :: Position -> Put
putPosition = \case
  PositionNormal -> putWord8 0
  PositionSuperscript -> putWord8 1
  PositionSubscript -> putWord8 2

getPosition :: Get Position
getPosition =
  getWord8 >>= \case
    0 -> pure PositionNormal
    1 -> pure PositionSuperscript
    2 -> pure PositionSubscript
    _ -> fail "bad Position"

putDecorationSpec :: DecorationSpec -> Put
putDecorationSpec d = do
  putDim (dsWeight d)
  putDim (dsOffset d)
  putPair putText (putMaybe (putList put)) (dsStyle d)
  putMaybe putDim (dsDash d)
  putMaybe putDim (dsGap d)
  putMaybe putText (dsColor d)
  putText (dsSide d)

getDecorationSpec :: Get DecorationSpec
getDecorationSpec =
  DecorationSpec
    <$> getDim
    <*> getDim
    <*> getPair getText (getMaybe (getList get))
    <*> getMaybe getDim
    <*> getMaybe getDim
    <*> getMaybe getText
    <*> getText

putPunctuationWidth :: PunctuationWidth -> Put
putPunctuationWidth = \case
  PunctuationFullWidth -> putWord8 0
  PunctuationFont -> putWord8 1

getPunctuationWidth :: Get PunctuationWidth
getPunctuationWidth =
  getWord8 >>= \case
    0 -> pure PunctuationFullWidth
    1 -> pure PunctuationFont
    _ -> fail "bad PunctuationWidth"

putCharBox :: CharBox -> Put
putCharBox = \case
  CharBoxFit -> putWord8 0
  CharBoxTcy -> putWord8 1

getCharBox :: Get CharBox
getCharBox =
  getWord8 >>= \case
    0 -> pure CharBoxFit
    1 -> pure CharBoxTcy
    _ -> fail "bad CharBox"

putCharStyleDef :: CharStyleDef -> Put
putCharStyleDef c = do
  putMaybe putText (csBasedOn c)
  putMaybe putText (csFont c)
  putMaybe putDim (csSize c)
  putMaybe putText (csColor c)
  putMaybe put (csSyntheticBold c)
  putMaybe put (csSyntheticItalic c)
  putMaybe putKerning (csKerning c)
  putMaybe put (csTracking c)
  putMaybe put (csProportional c)
  putMaybe putDim (csBaselineShift c)
  putMaybe (putMaybe putText) (csBackground c)
  putMaybe putDim (csPadding c)
  putMaybe putText (csWrapMark c)
  putList putFeature (csFeatures c)
  putMaybe putPosition (csPosition c)
  putMaybe (putMaybe putDecorationSpec) (csUnderline c)
  putMaybe (putMaybe putDecorationSpec) (csStrikethrough c)
  putMaybe put (csNoBreak c)
  putMaybe putPunctuationWidth (csPunctuationWidth c)
  putMaybe putCharBox (csBox c)
  putMaybe put (csInnerTracking c)
  putMaybe putRational (csBoxWidth c)

getCharStyleDef :: Get CharStyleDef
getCharStyleDef =
  CharStyleDef
    <$> getMaybe getText
    <*> getMaybe getText
    <*> getMaybe getDim
    <*> getMaybe getText
    <*> getMaybe get
    <*> getMaybe get
    <*> getMaybe getKerning
    <*> getMaybe get
    <*> getMaybe get
    <*> getMaybe getDim
    <*> getMaybe (getMaybe getText)
    <*> getMaybe getDim
    <*> getMaybe getText
    <*> getList getFeature
    <*> getMaybe getPosition
    <*> getMaybe (getMaybe getDecorationSpec)
    <*> getMaybe (getMaybe getDecorationSpec)
    <*> getMaybe get
    <*> getMaybe getPunctuationWidth
    <*> getMaybe getCharBox
    <*> getMaybe get
    <*> getMaybe getRational

putRegexStyleDef :: RegexStyleDef -> Put
putRegexStyleDef r = do
  putText (rdPattern r)
  putText (rdStyle r)
  putMaybe putCharBox (rdBox r)
  putMaybe putRational (rdBoxWidth r)

getRegexStyleDef :: Get RegexStyleDef
getRegexStyleDef =
  RegexStyleDef
    <$> getText
    <*> getText
    <*> getMaybe getCharBox
    <*> getMaybe getRational

putRuleStyle :: RuleStyle -> Put
putRuleStyle = \case
  RuleSolid -> putWord8 0
  RuleMulti xs -> putWord8 1 >> putList put xs
  RuleDashed a b -> putWord8 2 >> putSp a >> putSp b
  RuleDotted a -> putWord8 3 >> putSp a
  RuleJapaneseDots a -> putWord8 4 >> putSp a
  RuleWavy -> putWord8 5

getRuleStyle :: Get RuleStyle
getRuleStyle =
  getWord8 >>= \case
    0 -> pure RuleSolid
    1 -> RuleMulti <$> getList get
    2 -> RuleDashed <$> getSp <*> getSp
    3 -> RuleDotted <$> getSp
    4 -> RuleJapaneseDots <$> getSp
    5 -> pure RuleWavy
    _ -> fail "bad RuleStyle"

putRuleSpec :: RuleSpec -> Put
putRuleSpec r = do
  putMaybe putDim (rsLength r)
  putSp (rsWeight r)
  putMaybe putDim (rsSpaceBefore r)
  putMaybe putDim (rsSpaceAfter r)
  putMaybe putText (rsColor r)
  putRuleStyle (rsStyle r)
  putDim (rsStartIndent r)
  putMaybe putDim (rsEndIndent r)
  put (rsKeepInColumn r)

getRuleSpec :: Get RuleSpec
getRuleSpec =
  RuleSpec
    <$> getMaybe getDim
    <*> getSp
    <*> getMaybe getDim
    <*> getMaybe getDim
    <*> getMaybe getText
    <*> getRuleStyle
    <*> getDim
    <*> getMaybe getDim
    <*> get

putTitleFormatPart :: TitleFormatPart -> Put
putTitleFormatPart = \case
  FormatPiece p -> putWord8 0 >> putWord8 (case p of TitleText _ -> 0; TitleNumber -> 1; TitleTitle -> 2; TitleSeparator -> 3) >> case p of TitleText t -> putText t; _ -> pure ()
  FormatRef r b -> putWord8 1 >> putRunningRef r >> put b
  where
    putRunningRef = \case
      RefHeading l f p -> putWord8 0 >> put l >> putWord8 (case f of HeadShort -> 0; HeadNumbered -> 1; HeadNumber -> 2) >> putWord8 (case p of PickFirst -> 0; PickLast -> 1)
      RefMeta t -> putWord8 1 >> putText t
      RefVar ts -> putWord8 2 >> putList putText ts
      RefProjectVar ts -> putWord8 3 >> putList putText ts

getTitleFormatPart :: Get TitleFormatPart
getTitleFormatPart =
  getWord8 >>= \case
    0 -> FormatPiece <$> (getWord8 >>= \case 0 -> TitleText <$> getText; 1 -> pure TitleNumber; 2 -> pure TitleTitle; 3 -> pure TitleSeparator; _ -> fail "bad TitlePiece")
    1 -> FormatRef <$> getRunningRef <*> get
    _ -> fail "bad TitleFormatPart"
  where
    getRunningRef =
      getWord8 >>= \case
        0 ->
          RefHeading
            <$> get
            <*> (getWord8 >>= \case 0 -> pure HeadShort; 1 -> pure HeadNumbered; 2 -> pure HeadNumber; _ -> fail "bad HeadForm")
            <*> (getWord8 >>= \case 0 -> pure PickFirst; 1 -> pure PickLast; _ -> fail "bad HeadPick")
        1 -> RefMeta <$> getText
        2 -> RefVar <$> getList getText
        3 -> RefProjectVar <$> getList getText
        _ -> fail "bad RunningRef"

putParaStyleDef :: ParaStyleDef -> Put
putParaStyleDef p = do
  putMaybe putText (psBasedOn p)
  putMaybe putText (psFont p)
  putMaybe putDim (psSize p)
  putMaybe (\lb -> putWord8 $ case lb of JoinLines -> 0; KeepLines -> 1) (psLineBreaks p)
  putMaybe (\case PitchAuto -> putWord8 0; PitchDim d -> putWord8 1 >> putDim d) (psLinePitch p)
  putMaybe put (psSpaceBetween p)
  putMaybe putDim (psSpaceBetweenDim p)
  putMaybe putDim (psIndent p)
  putMaybe putDim (psFirstLineIndent p)
  putMaybe (putList putRegexStyleDef) (psRegexStyles p)
  putMaybe putText (psAkiSet p)
  putMaybe putKerning (psKerning p)
  putMaybe put (psTracking p)
  putMaybe put (psProportional p)
  putMaybe putDim (psBaselineShift p)
  putMaybe (putMaybe putText) (psBackground p)
  putMaybe putDim (psPadding p)
  putMaybe (putMaybe putText) (psBorder p)
  putMaybe putDim (psBorderWidth p)
  putMaybe putRuleStyle (psBorderStyle p)
  putMaybe (putList (\s -> putWord8 $ case s of SideBefore -> 0; SideAfter -> 1; SideStart -> 2; SideEnd -> 3)) (psBorderSides p)
  putMaybe putDim (psBorderRadius p)
  putMaybe (putMaybe putRuleSpec) (psRuleBefore p)
  putMaybe (putMaybe putRuleSpec) (psRuleAfter p)
  putMaybe putEnumWord8 (psAlign p)
  putMaybe put (psSpaceBefore p)
  putMaybe putDim (psSpaceBeforeDim p)
  putMaybe put (psSpaceAfter p)
  putMaybe putDim (psSpaceAfterDim p)
  putMaybe putDim (psEndIndent p)
  putList putFeature (psFeatures p)
  putMaybe put (psKeepWithNext p)
  putMaybe put (psKeepAllLines p)
  putMaybe put (psKeepFirstLines p)
  putMaybe put (psKeepLastLines p)
  putMaybe (\s -> putWord8 $ case s of StartAnywhere -> 0; StartColumn -> 1; StartPage -> 2; StartRecto -> 3; StartVerso -> 4) (psPageBreak p)
  putMaybe (\a -> putWord8 $ case a of PullInFirst -> 0; Balanced -> 1) (psLineAdjustment p)
  putMaybe put (psStretchLimit p)
  putMaybe (putList (putList putText)) (psShrinkOrder p)
  putMaybe (putList (putList putText)) (psStretchOrder p)
  putMaybe putPunctuationWidth (psPunctuationWidth p)
  putMaybe putText (psNextStyle p)
  putMaybe putText (psInitialStyle p)
  putMaybe (\o -> putWord8 $ case o of OpeningNormal -> 0; OpeningHalf -> 1; OpeningTight -> 2) (psOpeningIndent p)
  putMaybe putText (psNumberTitleSeparator p)
  putMaybe put (psLineNumberInterval p)
  putMaybe (putList putTitleFormatPart) (psTitleFormat p)
  putMaybe put (psDropLines p)
  putMaybe putDim (psDropGap p)
  putMaybe put (psFitCharacters p)
  case psKinsokuSet p of
    InheritKinsoku -> putWord8 0
    ResetKinsoku -> putWord8 1
    NamedKinsoku t -> putWord8 2 >> putText t

getParaStyleDef :: Get ParaStyleDef
getParaStyleDef =
  ParaStyleDef
    <$> getMaybe getText
    <*> getMaybe getText
    <*> getMaybe getDim
    <*> getMaybe (getWord8 >>= \case 0 -> pure JoinLines; 1 -> pure KeepLines; _ -> fail "bad LineBreaks")
    <*> getMaybe (getWord8 >>= \case 0 -> pure PitchAuto; 1 -> PitchDim <$> getDim; _ -> fail "bad ParagraphPitch")
    <*> getMaybe get
    <*> getMaybe getDim
    <*> getMaybe getDim
    <*> getMaybe getDim
    <*> getMaybe (getList getRegexStyleDef)
    <*> getMaybe getText
    <*> getMaybe getKerning
    <*> getMaybe get
    <*> getMaybe get
    <*> getMaybe getDim
    <*> getMaybe (getMaybe getText)
    <*> getMaybe getDim
    <*> getMaybe (getMaybe getText)
    <*> getMaybe getDim
    <*> getMaybe getRuleStyle
    <*> getMaybe (getList (getWord8 >>= \case 0 -> pure SideBefore; 1 -> pure SideAfter; 2 -> pure SideStart; 3 -> pure SideEnd; _ -> fail "bad BoxSide"))
    <*> getMaybe getDim
    <*> getMaybe (getMaybe getRuleSpec)
    <*> getMaybe (getMaybe getRuleSpec)
    <*> getMaybe getEnumWord8
    <*> getMaybe get
    <*> getMaybe getDim
    <*> getMaybe get
    <*> getMaybe getDim
    <*> getMaybe getDim
    <*> getList getFeature
    <*> getMaybe get
    <*> getMaybe get
    <*> getMaybe get
    <*> getMaybe get
    <*> getMaybe (getWord8 >>= \case 0 -> pure StartAnywhere; 1 -> pure StartColumn; 2 -> pure StartPage; 3 -> pure StartRecto; 4 -> pure StartVerso; _ -> fail "bad ParaStart")
    <*> getMaybe (getWord8 >>= \case 0 -> pure PullInFirst; 1 -> pure Balanced; _ -> fail "bad LineAdjustment")
    <*> getMaybe get
    <*> getMaybe (getList (getList getText))
    <*> getMaybe (getList (getList getText))
    <*> getMaybe getPunctuationWidth
    <*> getMaybe getText
    <*> getMaybe getText
    <*> getMaybe (getWord8 >>= \case 0 -> pure OpeningNormal; 1 -> pure OpeningHalf; 2 -> pure OpeningTight; _ -> fail "bad OpeningIndent")
    <*> getMaybe getText
    <*> getMaybe get
    <*> getMaybe (getList getTitleFormatPart)
    <*> getMaybe get
    <*> getMaybe getDim
    <*> getMaybe get
    <*> ( getWord8 >>= \case
            0 -> pure InheritKinsoku
            1 -> pure ResetKinsoku
            2 -> NamedKinsoku <$> getText
            _ -> fail "bad KinsokuChoice"
        )

putGradientDef :: GradientDef -> Put
putGradientDef = \case
  LinearGradient (p1, p2) stops -> putWord8 0 >> putGeoPoint p1 >> putGeoPoint p2 >> putNonEmpty (putPair putRational putText) stops
  RadialGradient c r stops -> putWord8 1 >> putGeoPoint c >> putSp r >> putNonEmpty (putPair putRational putText) stops

getGradientDef :: Get GradientDef
getGradientDef =
  getWord8 >>= \case
    0 -> LinearGradient <$> ((,) <$> getGeoPoint <*> getGeoPoint) <*> getNonEmpty (getPair getRational getText)
    1 -> RadialGradient <$> getGeoPoint <*> getSp <*> getNonEmpty (getPair getRational getText)
    _ -> fail "bad GradientDef"

putLocalStyles :: LocalStyles -> Put
putLocalStyles ls = do
  putMap putText putCharStyleDef (lsCharStyles ls)
  putMap putText putParaStyleDef (lsParaStyles ls)
  putMap putText (putList putRegexStyleDef) (lsRegexStyles ls)
  putMap putText (putList putText) (lsHyphenationExceptions ls)
  putMap putText putGradientDef (lsGradients ls)

getLocalStyles :: Get LocalStyles
getLocalStyles =
  LocalStyles
    <$> getMap getText getCharStyleDef
    <*> getMap getText getParaStyleDef
    <*> getMap getText (getList getRegexStyleDef)
    <*> getMap getText (getList getText)
    <*> getMap getText getGradientDef

-- ------------------------------------------------------------------ Drawings, Paths, RegexCandidates

putProcessColor :: ProcessColor -> Put
putProcessColor (c, m, y, k) = put c >> put m >> put y >> put k

getProcessColor :: Get ProcessColor
getProcessColor = (,,,) <$> get <*> get <*> get <*> get

putPaint :: Paint -> Put
putPaint (Paint c ink) = putProcessColor c >> putMaybe putInks ink
  where
    putInks (PrintInks plates stroke fill mode) = putList putPlate plates >> put stroke >> put fill >> put mode
    putPlate (name, alternate, tint) = putText name >> putProcessColor alternate >> put tint

getPaint :: Get Paint
getPaint = Paint <$> getProcessColor <*> getMaybe getInks
  where
    getInks = PrintInks <$> getList getPlate <*> get <*> get <*> get
    getPlate = (,,) <$> getText <*> getProcessColor <*> get

putRatPoint :: (Rational, Rational) -> Put
putRatPoint = putPair putRational putRational

getRatPoint :: Get (Rational, Rational)
getRatPoint = getPair getRational getRational

putShading :: Shading -> Put
putShading = \case
  Axial a b stops -> putWord8 0 >> putRatPoint a >> putRatPoint b >> putList (putPair putRational putPaint) stops
  Concentric c r stops -> putWord8 1 >> putRatPoint c >> putRational r >> putList (putPair putRational putPaint) stops

getShading :: Get Shading
getShading =
  getWord8 >>= \case
    0 -> Axial <$> getRatPoint <*> getRatPoint <*> getList (getPair getRational getPaint)
    1 -> Concentric <$> getRatPoint <*> getRational <*> getList (getPair getRational getPaint)
    _ -> fail "bad Shading"

-- | The tree of a formula of a label (root ADR 0808).
putMathExpr :: MathExpr -> Put
putMathExpr = \case
  MathAtom t -> putWord8 0 >> putText t
  MathSeq es -> putWord8 1 >> putList putMathExpr es
  MathOp op args -> putWord8 2 >> putText op >> putList putMathExpr args
  MathScript base sub sup -> putWord8 3 >> putMathExpr base >> putMaybe putMathExpr sub >> putMaybe putMathExpr sup
  MathMatrix env rows -> putWord8 4 >> putText env >> putList (putList putMathExpr) rows

getMathExpr :: Get MathExpr
getMathExpr =
  getWord8 >>= \case
    0 -> MathAtom <$> getText
    1 -> MathSeq <$> getList getMathExpr
    2 -> MathOp <$> getText <*> getList getMathExpr
    3 -> MathScript <$> getMathExpr <*> getMaybe getMathExpr <*> getMaybe getMathExpr
    4 -> MathMatrix <$> getText <*> getList (getList getMathExpr)
    _ -> fail "bad MathExpr"

putResolvedDrawing :: ResolvedDrawing -> Put
putResolvedDrawing = \case
  Drawing w h alt items -> putWord8 0 >> putRational w >> putRational h >> putText alt >> putList putItem items
  PdfProgram w h alt ops -> putWord8 1 >> putRational w >> putRational h >> putText alt >> putList putOp ops
  where
    putItem = \case
      Draw.Path fill stroke segs -> putWord8 0 >> putMaybe putFill fill >> putMaybe putStroke stroke >> putList putSeg segs
      Draw.Group tr items -> putWord8 1 >> putTransform tr >> putList putItem items
      Draw.Label st at parts -> putWord8 2 >> putLabelStyle st >> putRatPoint at >> putList putPart parts
    putLabelStyle (Draw.LabelStyle font size fill anchor) = putMaybe putText font >> putRational size >> putPaint fill >> putWord8 (fromIntegral (fromEnum anchor))
    putPart = \case
      Draw.LabelText t -> putWord8 0 >> putText t
      Draw.LabelMath source expr -> putWord8 1 >> putText source >> putMathExpr expr
    putFill = \case
      SolidFill c -> putWord8 0 >> putPaint c
      GradientFill g -> putWord8 1 >> putShading g
    putStroke (Stroke c w) = putPaint c >> putRational w
    putSeg = \case
      Draw.MoveTo p -> putWord8 0 >> putRatPoint p
      Draw.LineTo p -> putWord8 1 >> putRatPoint p
      Draw.CurveTo a b c -> putWord8 2 >> putRatPoint a >> putRatPoint b >> putRatPoint c
      Draw.ClosePath -> putWord8 3
    putTransform = \case
      Matrix a b c d e f -> putWord8 0 >> mapM_ putRational [a, b, c, d, e, f]
      Rotate a b c -> putWord8 1 >> putRational a >> putRational b >> putRational c
      Translate a b -> putWord8 2 >> putRational a >> putRational b
    putOp = \case
      PdfMove x y -> putWord8 0 >> putRational x >> putRational y
      PdfLine x y -> putWord8 1 >> putRational x >> putRational y
      PdfCurve a b c d e f -> putWord8 2 >> mapM_ putRational [a, b, c, d, e, f]
      PdfClose -> putWord8 3
      PdfRect a b c d -> putWord8 4 >> mapM_ putRational [a, b, c, d]
      PdfStroke -> putWord8 5
      PdfFill -> putWord8 6
      PdfFillEvenOdd -> putWord8 7
      PdfFillStroke -> putWord8 8
      PdfFillStrokeEvenOdd -> putWord8 9
      PdfEndPath -> putWord8 10
      PdfClip -> putWord8 11
      PdfClipEvenOdd -> putWord8 12
      PdfSaveState -> putWord8 13
      PdfRestoreState -> putWord8 14
      PdfConcatMatrix a b c d e f -> putWord8 15 >> mapM_ putRational [a, b, c, d, e, f]
      PdfLineWidth w -> putWord8 16 >> putRational w
      PdfLineCap c -> putWord8 17 >> put c
      PdfLineJoin j -> putWord8 18 >> put j
      PdfMiterLimit m -> putWord8 19 >> putRational m
      PdfDash ds p -> putWord8 20 >> putList putRational ds >> putRational p
      PdfFillColorSpace t -> putWord8 21 >> putText t
      PdfFillColor c -> putWord8 22 >> putPaint c
      PdfStrokeColorSpace t -> putWord8 23 >> putText t
      PdfStrokeColor c -> putWord8 24 >> putPaint c
      PdfShading s -> putWord8 25 >> putShading s

getResolvedDrawing :: Get ResolvedDrawing
getResolvedDrawing =
  getWord8 >>= \case
    0 -> Drawing <$> getRational <*> getRational <*> getText <*> getList getItem
    1 -> PdfProgram <$> getRational <*> getRational <*> getText <*> getList getOp
    _ -> fail "bad Drawing"
  where
    getItem =
      getWord8 >>= \case
        0 -> Draw.Path <$> getMaybe getFill <*> getMaybe getStroke <*> getList getSeg
        1 -> Draw.Group <$> getTransform <*> getList getItem
        2 -> Draw.Label <$> getLabelStyle <*> getRatPoint <*> getList getPart
        _ -> fail "bad Item"
    getLabelStyle = Draw.LabelStyle <$> getMaybe getText <*> getRational <*> getPaint <*> getAnchor
    getAnchor =
      getWord8 >>= \case
        0 -> pure Draw.AnchorStart
        1 -> pure Draw.AnchorMiddle
        2 -> pure Draw.AnchorEnd
        _ -> fail "bad LabelAnchor"
    getPart =
      getWord8 >>= \case
        0 -> Draw.LabelText <$> getText
        1 -> Draw.LabelMath <$> getText <*> getMathExpr
        _ -> fail "bad LabelPart"
    getFill =
      getWord8 >>= \case
        0 -> SolidFill <$> getPaint
        1 -> GradientFill <$> getShading
        _ -> fail "bad Fill"
    getStroke = Stroke <$> getPaint <*> getRational
    getSeg =
      getWord8 >>= \case
        0 -> Draw.MoveTo <$> getRatPoint
        1 -> Draw.LineTo <$> getRatPoint
        2 -> Draw.CurveTo <$> getRatPoint <*> getRatPoint <*> getRatPoint
        3 -> pure Draw.ClosePath
        _ -> fail "bad Segment"
    getTransform =
      getWord8 >>= \case
        0 -> Matrix <$> getRational <*> getRational <*> getRational <*> getRational <*> getRational <*> getRational
        1 -> Rotate <$> getRational <*> getRational <*> getRational
        2 -> Translate <$> getRational <*> getRational
        _ -> fail "bad Transform"
    getOp =
      getWord8 >>= \case
        0 -> PdfMove <$> getRational <*> getRational
        1 -> PdfLine <$> getRational <*> getRational
        2 -> PdfCurve <$> getRational <*> getRational <*> getRational <*> getRational <*> getRational <*> getRational
        3 -> pure PdfClose
        4 -> PdfRect <$> getRational <*> getRational <*> getRational <*> getRational
        5 -> pure PdfStroke
        6 -> pure PdfFill
        7 -> pure PdfFillEvenOdd
        8 -> pure PdfFillStroke
        9 -> pure PdfFillStrokeEvenOdd
        10 -> pure PdfEndPath
        11 -> pure PdfClip
        12 -> pure PdfClipEvenOdd
        13 -> pure PdfSaveState
        14 -> pure PdfRestoreState
        15 -> PdfConcatMatrix <$> getRational <*> getRational <*> getRational <*> getRational <*> getRational <*> getRational
        16 -> PdfLineWidth <$> getRational
        17 -> PdfLineCap <$> get
        18 -> PdfLineJoin <$> get
        19 -> PdfMiterLimit <$> getRational
        20 -> PdfDash <$> getList getRational <*> getRational
        21 -> PdfFillColorSpace <$> getText
        22 -> PdfFillColor <$> getPaint
        23 -> PdfStrokeColorSpace <$> getText
        24 -> PdfStrokeColor <$> getPaint
        25 -> PdfShading <$> getShading
        _ -> fail "bad PdfOp"

putGeoPoint :: Geo.Point -> Put
putGeoPoint = putPair putSp putSp

getGeoPoint :: Get Geo.Point
getGeoPoint = getPair getSp getSp

putPath :: Geo.Path -> Put
putPath (Geo.Path subs) = putList putSub subs
  where
    putSub (SubPath start segs closed) = putGeoPoint start >> putList putSeg segs >> put closed
    putSeg = \case
      Geo.LineTo p -> putWord8 0 >> putGeoPoint p
      Geo.CurveTo a b c -> putWord8 1 >> putGeoPoint a >> putGeoPoint b >> putGeoPoint c

getPath :: Get Geo.Path
getPath = Geo.Path <$> getList getSub
  where
    getSub = SubPath <$> getGeoPoint <*> getList getSeg <*> get
    getSeg =
      getWord8 >>= \case
        0 -> Geo.LineTo <$> getGeoPoint
        1 -> Geo.CurveTo <$> getGeoPoint <*> getGeoPoint <*> getGeoPoint
        _ -> fail "bad Geo.Segment"

putPathDef :: PathDef -> Put
putPathDef pd = do
  putMaybe putPath (pdPath pd)
  putWord8 $ case pdXFrom pd of FromLeft -> 0; FromInside -> 1; FromOutside -> 2
  putMaybe putText (pdLineStyle pd)
  putMaybe putText (pdFillName pd)
  putMaybe putGradientDef (pdGradient pd)
  putMap putText putGeoPoint (pdAnchors pd)
  putList putIssue (pdAnchorIssues pd)
  where
    putIssue (AnchorIssue a scopes b c) = putText a >> putList putScope (anchorScopes scopes) >> putText b >> putText c
    putScope = \case
      ScopeKey t -> putWord8 0 >> putText t
      ScopeIndex i -> putWord8 1 >> put i

getPathDef :: Get PathDef
getPathDef =
  PathDef
    <$> getMaybe getPath
    <*> (getWord8 >>= \case 0 -> pure FromLeft; 1 -> pure FromInside; 2 -> pure FromOutside; _ -> fail "bad FrameXFrom")
    <*> getMaybe getText
    <*> getMaybe getText
    <*> getMaybe getGradientDef
    <*> getMap getText getGeoPoint
    <*> getList getIssue
  where
    getIssue = AnchorIssue <$> getText <*> (anchorSteps <$> getList getScope) <*> getText <*> getText
    getScope =
      getWord8 >>= \case
        0 -> ScopeKey <$> getText
        1 -> ScopeIndex <$> get
        _ -> fail "bad Scope"

putRegexCandidate :: RegexCandidate -> Put
putRegexCandidate rc = do
  put (rcRule rc)
  put (rcFrom rc)
  put (rcTo rc)
  putList putSrcSpan (rcSpans rc)
  put (rcStyled rc)
  put (rcBoxed rc)
  putMaybe putRational (rcWidth rc)
  putText (rcReason rc)
  putMaybe put (rcConflict rc)

getRegexCandidate :: Get RegexCandidate
getRegexCandidate =
  RegexCandidate
    <$> get
    <*> get
    <*> get
    <*> getList getSrcSpan
    <*> get
    <*> get
    <*> getMaybe getRational
    <*> getText
    <*> getMaybe get
