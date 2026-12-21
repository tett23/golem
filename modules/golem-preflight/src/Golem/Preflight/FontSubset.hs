{- | Subsetted font, glyph mapping, and ToUnicode checks for G09113 (root ADR 0676).
A pure reading of the PDF bytes and pre-subset expectations: it finds no
system font and runs no external command.
-}
module Golem.Preflight.FontSubset
  ( fontSubset,
    PdfFontDict (..),
    PageFontUsage (..),
    collectPdfFontState,
    PdfState (..),
    Finding (..),
    aggregateFindingsWith,
    deref,
    dictOf,
    fieldOf,
    nameOf,
    numOf,
    hexCode,
    sortNub,
  )
where

import Control.Monad (guard)
import Data.Bits (shiftL, (.&.), (.|.))
import Data.ByteString (ByteString)
import Data.ByteString qualified as BS
import Data.Char (chr, digitToInt, isDigit, isHexDigit)
import Data.Int (Int32)
import Data.IntMap.Strict qualified as IntMap
import Data.List (sortOn)
import Data.Map.Strict qualified as Map
import Data.Maybe (fromMaybe, isNothing, listToMaybe, mapMaybe)
import Data.Set (Set)
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Data.Word (Word32)
import Golem.Pdf (Obj, ObjOf (..), contentOperand, decodeImportedStream, inspectionOperations, maxDecodedBytes, readInspectionObjects)
import Golem.Preflight.FontTables (TableProblem (..), Verification (..), embeddedSfntProblems, u16, u8)
import Golem.Preflight.Rules (Level (..), Rules (..))
import Golem.Preflight.View (ExpectedGlyph (..), FontExpectation (..), View (..))
import Golem.Syntax
import Golem.Syntax.Text (tshow)
import Numeric (showHex)

-- | Extracted PDF font dictionary info for G09113 and G09114.
data PdfFontDict = PdfFontDict
  { pfdObjNum :: !Int,
    pfdCidObjNum :: !(Maybe Int),
    pfdBaseFont :: !Text,
    pfdEncoding :: !(Maybe Text),
    pfdToUnicode :: !(Maybe ByteString),
    pfdCidDict :: !(Maybe Obj),
    pfdSubtype :: !(Maybe Text),
    pfdCidToGidMap :: !(Maybe Obj),
    pfdFontFile2 :: !(Maybe ByteString),
    pfdFontFile3 :: !(Maybe (Text, ByteString))
  }

-- | Per-page font usage gathered from page and Form XObject content streams.
data PageFontUsage = PageFontUsage
  { pfuFontObj :: !Int,
    pfuPage :: !Int,
    -- | (2-byte CID/code, inActualText)
    pfuCharCodes :: !(Set (Int, Bool)),
    pfuOddBytes :: !Bool
  }

-- | Parsed PDF state shared by G09113 and G09114.
data PdfState = PdfState
  { psObjects :: !(IntMap.IntMap Obj),
    psFonts :: !(Map.Map Int PdfFontDict),
    psUsage :: !(Map.Map Int [PageFontUsage]),
    -- | (verification, page, reason)
    psStreamProblems :: ![(Verification, Int, Text)]
  }

-- | Dereference an indirect object reference safely.
deref :: IntMap.IntMap Obj -> Obj -> Maybe Obj
deref objs = go Set.empty
  where
    go seen = \case
      ORef n
        | n `Set.member` seen -> Nothing
        | otherwise -> IntMap.lookup n objs >>= go (Set.insert n seen)
      o -> Just o

dictOf :: Obj -> Maybe [(Text, Obj)]
dictOf = \case
  ODict kvs -> Just kvs
  OStream kvs _ -> Just kvs
  _ -> Nothing

fieldOf :: IntMap.IntMap Obj -> Text -> Obj -> Maybe Obj
fieldOf objs key obj = dictOf obj >>= lookup key >>= deref objs

rawField :: Text -> Obj -> Maybe Obj
rawField key obj = dictOf obj >>= lookup key

nameOf :: Obj -> Maybe Text
nameOf = \case
  OName n -> Just n
  _ -> Nothing

numOf :: Obj -> Maybe Rational
numOf = \case
  OInt n -> Just (fromIntegral n)
  OReal t -> parseDecimal t
  _ -> Nothing

parseDecimal :: Text -> Maybe Rational
parseDecimal t = case T.uncons t of
  Just ('-', rest) -> negate <$> parseUnsigned rest
  Just ('+', rest) -> parseUnsigned rest
  _ -> parseUnsigned t
  where
    parseUnsigned s = case T.splitOn "." s of
      [whole] -> fromIntegral <$> readDigits whole
      [whole, frac] -> do
        w <- if T.null whole then Just 0 else readDigits whole
        f <- if T.null frac then Just 0 else readDigits frac
        let denom = (10 :: Integer) ^ T.length frac
        pure (fromIntegral w + fromIntegral f / fromIntegral denom)
      _ -> Nothing
    readDigits d
      | T.null d || not (T.all isDigit d) = Nothing
      | otherwise = Just (T.foldl' (\acc c -> acc * 10 + toInteger (fromEnum c - fromEnum '0')) 0 d)

decodeStreamObj :: IntMap.IntMap Obj -> Obj -> Maybe ByteString
decodeStreamObj objs = \case
  OStream kvs bs ->
    let parmsResolved = [(k, fmapRef fromIntegral v') | (k, v) <- kvs, k `elem` ["Filter", "DecodeParms"], Just v' <- [deref objs v]]
     in case decodeImportedStream maxDecodedBytes parmsResolved bs of
          Right (decoded, _) -> Just decoded
          Left _ -> Nothing
  _ -> Nothing
  where
    fmapRef f = \case
      ODict xs -> ODict [(k, fmapRef f x) | (k, x) <- xs]
      OArr xs -> OArr (map (fmapRef f) xs)
      ORef r -> ORef (f r)
      OStream xs b -> OStream [(k, fmapRef f x) | (k, x) <- xs] b
      OName n -> OName n
      OInt i -> OInt i
      OReal t -> OReal t
      OStr s -> OStr s
      OHex h -> OHex h
      OBool b -> OBool b
      ONull -> ONull

hexCode :: Int -> Text
hexCode c =
  let h = showHex c ""
   in T.pack (replicate (max 0 (4 - length h)) '0' <> h)

-- | Collect fonts and page usages from PDF bytes.
collectPdfFontState :: ByteString -> Either Text PdfState
collectPdfFontState pdfBytes = case readInspectionObjects pdfBytes of
  Left err -> Left (tshow err)
  Right (objs, trailer) -> do
    catalog <- maybe (Left "PDF カタログを読めません") Right (fieldOf objs "Root" trailer)
    pagesRoot <- maybe (Left "PDF の Pages がありません") Right (fieldOf objs "Pages" catalog)
    let pageList = collectPages objs Set.empty 0 (ODict []) pagesRoot
        allFonts = Map.fromList [(n, extractFontDict objs n o) | (n, o) <- IntMap.toList objs, isType0Font o]
        (usages, streamProbs) = foldl' (visitPage objs) ([], []) (zip [1 ..] pageList)
        byFont = Map.fromListWith (<>) [(pfuFontObj u, [u]) | u <- usages]
    pure (PdfState objs allFonts byFont streamProbs)
  where
    isType0Font o = rawField "Type" o == Just (OName "Font") && rawField "Subtype" o == Just (OName "Type0")

collectPages :: IntMap.IntMap Obj -> Set Int -> Int -> Obj -> Obj -> [(Obj, Obj)]
collectPages objs seen depth inhRes node
  | depth >= 128 = []
  | otherwise =
      let res = fromMaybe inhRes (rawField "Resources" node >>= deref objs)
       in case rawField "Type" node of
            Just (OName "Page") -> [(node, res)]
            Just (OName "Pages") -> case fieldOf objs "Kids" node of
              Just (OArr kids) -> concatMap (step res) kids
              _ -> []
            _ -> []
  where
    step res = \case
      ORef n
        | n `Set.member` seen -> []
        | otherwise -> maybe [] (collectPages objs (Set.insert n seen) (depth + 1) res) (IntMap.lookup n objs)
      o -> collectPages objs seen (depth + 1) res o

extractFontDict :: IntMap.IntMap Obj -> Int -> Obj -> PdfFontDict
extractFontDict objs objNum fObj =
  let baseFont = fromMaybe "" (fieldOf objs "BaseFont" fObj >>= nameOf)
      enc = fieldOf objs "Encoding" fObj >>= nameOf
      toU = fieldOf objs "ToUnicode" fObj >>= decodeStreamObj objs
      descFontRef = case fieldOf objs "DescendantFonts" fObj of
        Just (OArr (r : _)) -> Just r
        _ -> Nothing
      cidNum = descFontRef >>= \case ORef n -> Just n; _ -> Nothing
      cidDict = descFontRef >>= deref objs
      subtype = cidDict >>= fieldOf objs "Subtype" >>= nameOf
      cidToGid = cidDict >>= fieldOf objs "CIDToGIDMap"
      descriptor = cidDict >>= fieldOf objs "FontDescriptor"
      ff2 = descriptor >>= fieldOf objs "FontFile2" >>= decodeStreamObj objs
      ff3Obj = descriptor >>= fieldOf objs "FontFile3"
      ff3 = case ff3Obj of
        Just o@OStream {} ->
          let st = fromMaybe "" (fieldOf objs "Subtype" o >>= nameOf)
           in (st,) <$> decodeStreamObj objs o
        _ -> Nothing
   in PdfFontDict objNum cidNum baseFont enc toU cidDict subtype cidToGid ff2 ff3

data WalkState = WalkState
  { wsFontStack :: ![Maybe Int],
    wsCurrentFont :: !(Maybe Int),
    wsTextMode :: !Int,
    wsModeStack :: ![Int],
    wsActualStack :: ![Bool],
    wsMarkedStack :: ![Bool],
    wsUsed :: !(Map.Map Int (Set (Int, Bool), Bool))
  }

visitPage :: IntMap.IntMap Obj -> ([PageFontUsage], [(Verification, Int, Text)]) -> (Int, (Obj, Obj)) -> ([PageFontUsage], [(Verification, Int, Text)])
visitPage objs (accU, accP) (pageNum, (pageObj, resObj)) =
  let contents = case rawField "Contents" pageObj of
        Nothing -> []
        Just (OArr xs) -> mapMaybe (deref objs >=> decodeStreamObj objs) xs
        Just raw -> maybe [] pure (deref objs raw >>= decodeStreamObj objs)
      initState = WalkState [] Nothing 0 [] [] [] Map.empty
      (finalState, probs) = foldl' (execStream objs Set.empty pageNum resObj) (initState, []) contents
      pageUsages = [PageFontUsage fNum pageNum codes oddB | (fNum, (codes, oddB)) <- Map.toList (wsUsed finalState)]
   in (accU <> pageUsages, accP <> probs)
  where
    (>=>) f g x = f x >>= g

execStream :: IntMap.IntMap Obj -> Set Int -> Int -> Obj -> (WalkState, [(Verification, Int, Text)]) -> ByteString -> (WalkState, [(Verification, Int, Text)])
execStream objs seen pageNum resObj (st0, probs0) bytes =
  case inspectionOperations bytes of
    Nothing -> (st0, probs0 <> [(Unchecked, pageNum, "内容のストリームを解釈できません")])
    Just ops -> foldl' step (st0, probs0) ops
  where
    fontMap = case fieldOf objs "Font" resObj of
      Just (ODict kvs) -> Map.fromList [(k, n) | (k, ORef n) <- kvs]
      _ -> Map.empty
    xobjMap = case fieldOf objs "XObject" resObj of
      Just (ODict kvs) -> Map.fromList kvs
      _ -> Map.empty
    step (st, ps) (op, rawArgs) =
      let args = mapMaybe contentOperand rawArgs
       in case op of
            "q" ->
              ( st
                  { wsFontStack = wsCurrentFont st : wsFontStack st,
                    wsModeStack = wsTextMode st : wsModeStack st
                  },
                ps
              )
            "Q" ->
              let (cf, fs') = case wsFontStack st of (x : xs) -> (x, xs); [] -> (wsCurrentFont st, [])
                  (tm, ms') = case wsModeStack st of (x : xs) -> (x, xs); [] -> (wsTextMode st, [])
               in (st {wsCurrentFont = cf, wsFontStack = fs', wsTextMode = tm, wsModeStack = ms'}, ps)
            "Tf" -> case args of
              (OName fn : _) -> (st {wsCurrentFont = Map.lookup fn fontMap}, ps)
              _ -> (st, ps)
            "Tr" -> case args of
              [OInt m] -> (st {wsTextMode = fromIntegral m}, ps)
              _ -> (st, ps)
            "BMC" -> (st {wsMarkedStack = False : wsMarkedStack st}, ps)
            "BDC" ->
              let hasActual = case args of
                    [OName "Span", dict] -> isJustActual dict
                    _ -> False
               in (st {wsMarkedStack = hasActual : wsMarkedStack st, wsActualStack = if hasActual then True : wsActualStack st else wsActualStack st}, ps)
            "EMC" -> case wsMarkedStack st of
              (True : rest) -> (st {wsMarkedStack = rest, wsActualStack = drop 1 (wsActualStack st)}, ps)
              (_ : rest) -> (st {wsMarkedStack = rest}, ps)
              [] -> (st, ps)
            "Tj" -> recordStrings args st ps
            "'" -> recordStrings args st ps
            "\"" -> recordStrings (drop 2 args) st ps
            "TJ" -> case args of
              [OArr xs] -> recordStrings xs st ps
              _ -> (st, ps)
            "Do" -> case args of
              [OName xn] -> case Map.lookup xn xobjMap of
                Just (ORef xnum)
                  | xnum `Set.member` seen -> (st, ps <> [(Unchecked, pageNum, "Form XObject の参照が循環しています")])
                  | otherwise -> case IntMap.lookup xnum objs of
                      Just o@OStream {} | rawField "Subtype" o == Just (OName "Form") ->
                        case decodeStreamObj objs o of
                          Just xbytes ->
                            let xres = fromMaybe resObj (rawField "Resources" o >>= deref objs)
                             in execStream objs (Set.insert xnum seen) pageNum xres (st, ps) xbytes
                          Nothing -> (st, ps <> [(Unchecked, pageNum, "Form XObject のストリームを展開できません")])
                      _ -> (st, ps)
                _ -> (st, ps)
              _ -> (st, ps)
            _ -> (st, ps)
    isJustActual dict = case dictOf dict of
      Just kvs -> any ((== "ActualText") . fst) kvs
      Nothing -> False
    recordStrings xs st ps =
      case wsCurrentFont st of
        Nothing -> (st, ps)
        Just fNum ->
          let inActual = not (null (wsActualStack st))
              rawBytes = BS.concat [bs | o <- xs, Just bs <- [strBytes o]]
              (codes, oddB) = splitBe16 rawBytes
              entry = (Set.fromList [(c, inActual) | c <- codes], oddB)
              used' = Map.insertWith (\(c1, o1) (c2, o2) -> (Set.union c1 c2, o1 || o2)) fNum entry (wsUsed st)
           in (st {wsUsed = used'}, ps)
    strBytes = \case
      OStr bs -> Just bs
      OHex bs -> Just bs
      _ -> Nothing
    splitBe16 bs
      | odd (BS.length bs) = ([], True)
      | otherwise = ([fromIntegral (BS.index bs i) `shiftL` 8 .|. fromIntegral (BS.index bs (i + 1)) | i <- [0, 2 .. BS.length bs - 2]], False)

-- | G09113: check subsetted fonts, CID->GID mapping, CFF structures, ToUnicode, and pre-subset expectations (root ADR 0676).
fontSubset :: Rules -> View -> [Diagnostic]
fontSubset r v = case severity (ruFontSubset r) of
  Nothing -> []
  Just sev ->
    let sp = vwStyleSpan v
     in case collectPdfFontState (vwPdf v) of
          Left reason ->
            [mkFinding sev sp Unchecked "pdf" reason Nothing Nothing [] Nothing Nothing Nothing Nothing Nothing]
          Right st ->
            let streamFinds =
                  [ Finding sev sp ver "content" "" Nothing Nothing Nothing Nothing [p] Nothing Nothing Nothing Nothing Nothing reason
                  | (ver, p, reason) <- psStreamProblems st
                  ]
                expByName = Map.fromList [(feFontName fe, fe) | fe <- vwFontExpectations v]
                fontDiags = concatMap (checkOneFont sev sp st expByName) (Map.elems (psFonts st))
             in aggregateFindings (streamFinds <> fontDiags)
  where
    severity = \case
      LevelError -> Just Error
      LevelWarning -> Just Warning
      LevelOff -> Nothing

checkOneFont :: Severity -> SrcSpan -> PdfState -> Map.Map Text FontExpectation -> PdfFontDict -> [Finding]
checkOneFont sev sp st expByName fd =
  let usages = Map.findWithDefault [] (pfdObjNum fd) (psUsage st)
      pages = sortNub [pfuPage u | u <- usages]
      usedCodes = Set.unions [pfuCharCodes u | u <- usages]
      oddBytes = any pfuOddBytes usages
      mExp = Map.lookup (pfdBaseFont fd) expByName
      fName = pfdBaseFont fd
      objN = Just (pfdObjNum fd)
      finding ver stage reason tbl cid gid e a cc =
        Finding sev sp ver stage fName (feSourceSha256 <$> mExp) (feFaceIndex <$> mExp) tbl objN pages cc cid gid e a reason
   in -- Encoding check
      ( case pfdEncoding fd of
          Just e | e `elem` ["Identity-H", "Identity-V"] -> []
          Just e -> [finding Unchecked "encoding" ("未対応の符号化です: " <> e) Nothing Nothing Nothing (Just "Identity-H / Identity-V") (Just e) Nothing]
          Nothing -> [finding Violation "encoding" "Type0 フォントに Encoding がありません" Nothing Nothing Nothing Nothing Nothing Nothing]
      )
        -- Odd byte string in Tj/TJ
        <> [finding Violation "content" "2 バイト文字コードの文字列の長さが奇数です" Nothing Nothing Nothing Nothing Nothing Nothing | oddBytes]
        -- Embedded font program checks
        <> checkEmbeddedProgram (psObjects st) finding fd usedCodes mExp
        -- ToUnicode checks
        <> checkToUnicode finding fd usedCodes mExp

checkEmbeddedProgram ::
  IntMap.IntMap Obj ->
  (Verification -> Text -> Text -> Maybe Text -> Maybe Int -> Maybe Int -> Maybe Text -> Maybe Text -> Maybe Text -> Finding) ->
  PdfFontDict ->
  Set (Int, Bool) ->
  Maybe FontExpectation ->
  [Finding]
checkEmbeddedProgram objs finding fd usedCodes mExp =
  case (pfdFontFile2 fd, pfdFontFile3 fd) of
    (Just ttBytes, _) ->
      let tableFinds =
            [ finding (tpVerification p) "subset-tables" (tpReason p) (Just (tpTable p)) Nothing Nothing (tpExpected p) (tpActual p) Nothing
            | p <- embeddedSfntProblems ttBytes
            ]
          numGlyphs = sfntNumGlyphs ttBytes
          cidMapFinds = checkCidToGidMap objs finding ttBytes numGlyphs (pfdCidToGidMap fd) usedCodes mExp
       in tableFinds <> cidMapFinds
    (Nothing, Just ("CIDFontType0C", cffBytes)) ->
      checkBareCff finding cffBytes usedCodes mExp
    (Nothing, Just (sub, _)) ->
      [finding Unchecked "subset-program" ("未対応の FontFile3 形式です: " <> sub) Nothing Nothing Nothing Nothing Nothing Nothing]
    (Nothing, Nothing) ->
      [] -- G09019 handles missing embedding

sfntNumGlyphs :: ByteString -> Maybe Int
sfntNumGlyphs font = do
  n <- u16 font 4
  recs <- mapM (\k -> let o = 12 + 16 * k in (TE.decodeLatin1 (BS.take 4 (BS.drop o font)),) <$> u32' o) [0 .. n - 1]
  case lookup "maxp" recs of
    Nothing -> Nothing
    Just (off, len) ->
      if off + len <= BS.length font
        then u16 (BS.take len (BS.drop off font)) 4
        else Nothing
  where
    u32' o = do
      off <- u16 font (o + 8) >>= \hi -> u16 font (o + 10) >>= \lo -> pure (hi `shiftL` 16 .|. lo)
      len <- u16 font (o + 12) >>= \hi -> u16 font (o + 14) >>= \lo -> pure (hi `shiftL` 16 .|. lo)
      pure (off, len)

checkCidToGidMap ::
  IntMap.IntMap Obj ->
  (Verification -> Text -> Text -> Maybe Text -> Maybe Int -> Maybe Int -> Maybe Text -> Maybe Text -> Maybe Text -> Finding) ->
  ByteString ->
  Maybe Int ->
  Maybe Obj ->
  Set (Int, Bool) ->
  Maybe FontExpectation ->
  [Finding]
checkCidToGidMap objs finding _ttBytes mNumGlyphs cidToGid usedCodes mExp =
  case cidToGid of
    Nothing ->
      [finding Violation "cid-to-gid" "CIDFontType2 に CIDToGIDMap がありません" (Just "CIDToGIDMap") Nothing Nothing Nothing Nothing Nothing]
    Just (OName "Identity") ->
      checkGids Just
    Just o@OStream {} ->
      case decodeStreamObj objs o of
        Nothing -> [finding Unchecked "cid-to-gid" "CIDToGIDMap ストリームを展開できません" (Just "CIDToGIDMap") Nothing Nothing Nothing Nothing Nothing]
        Just mapBytes ->
          if odd (BS.length mapBytes)
            then [finding Violation "cid-to-gid" "CIDToGIDMap ストリームの長さが奇数です" (Just "CIDToGIDMap") Nothing Nothing Nothing Nothing Nothing]
            else checkGids (\c -> u16 mapBytes (2 * c))
    Just _ ->
      [finding Unchecked "cid-to-gid" "CIDToGIDMap を解釈できません" (Just "CIDToGIDMap") Nothing Nothing Nothing Nothing Nothing]
  where
    usedCids = sortNub [c | (c, _) <- Set.toList usedCodes, c /= 0]
    expCids = maybe [] (\fe -> [egSubsetGid g | g <- feGlyphs fe, egSubsetGid g /= 0]) mExp
    allCids = sortNub (usedCids <> expCids)
    checkGids lookupGid = concatMap (checkOne lookupGid) allCids
    checkOne lookupGid c = case lookupGid c of
      Nothing ->
        [finding Violation "cid-to-gid" "CIDToGIDMap に使用 CID の対応がありません" (Just "CIDToGIDMap") (Just c) Nothing Nothing Nothing (Just (hexCode c))]
      Just gid
        | gid == 0 && c /= 0 ->
            [finding Violation "cid-to-gid" "使用 CID が GID 0 (.notdef) に対応しています" (Just "CIDToGIDMap") (Just c) (Just gid) Nothing Nothing (Just (hexCode c))]
        | Just n <- mNumGlyphs,
          gid >= n ->
            [finding Violation "cid-to-gid" "CIDToGIDMap の GID がグリフ数の範囲外です" (Just "CIDToGIDMap") (Just c) (Just gid) (Just ("<" <> tshow n)) (Just (tshow gid)) (Just (hexCode c))]
        | otherwise -> []

-- | Inspect bare CFF (CIDFontType0C): header, INDEXes, CharStrings count, charset, FDArray, FDSelect.
checkBareCff ::
  (Verification -> Text -> Text -> Maybe Text -> Maybe Int -> Maybe Int -> Maybe Text -> Maybe Text -> Maybe Text -> Finding) ->
  ByteString ->
  Set (Int, Bool) ->
  Maybe FontExpectation ->
  [Finding]
checkBareCff finding cff usedCodes mExp =
  case parseCffHeader cff of
    Left reason -> [finding Violation "cff" reason (Just "CFF") Nothing Nothing Nothing Nothing Nothing]
    Right (topDictBytes, nStrings) ->
      case parseCffDict topDictBytes of
        Nothing -> [finding Violation "cff" "CFF の Top DICT を読めません" (Just "CFF") Nothing Nothing Nothing Nothing Nothing]
        Just entries ->
          let charStringsOff = lookupInt 17 entries
              charsetOff = lookupInt 15 entries
              fdArrayOff = lookupInt 1236 entries
              fdSelectOff = lookupInt 1237 entries
              isCid = any ((== 1230) . fst) entries
              csFinds = case charStringsOff of
                Nothing -> (Nothing, [finding Violation "cff" "CFF に CharStrings がありません" (Just "CFF") Nothing Nothing Nothing Nothing Nothing])
                Just off -> case readCffIndex cff off of
                  Nothing -> (Nothing, [finding Violation "cff" "CFF の CharStrings INDEX が壊れています" (Just "CFF") Nothing Nothing Nothing Nothing Nothing])
                  Just (items, _) -> (Just (length items), [])
              (mNGlyphs, csErrs) = csFinds
              -- CID -> GID from the charset; without a usable charset a CID is taken as a GID (root ADR 0767).
              cidToGid = case (isCid, mNGlyphs) of
                (True, Just nGlyphs) -> cffCharsetCidToGid cff charsetOff nGlyphs
                _ -> Nothing
              lookupGid c = maybe (Just c) (Map.lookup c) cidToGid
              cidStructErrs = case (isCid, mNGlyphs) of
                (True, Just nGlyphs) ->
                  checkCffCharset finding cff charsetOff nGlyphs
                    <> checkCffFdSelectAndArray finding cff fdSelectOff fdArrayOff nGlyphs [(c, g) | c <- usedCids, Just g <- [lookupGid c]]
                _ -> []
              usedGidErrs = case mNGlyphs of
                Just nGlyphs -> concatMap (checkUsedCid nGlyphs lookupGid) allCids
                Nothing -> []
              _unused = nStrings
           in csErrs <> cidStructErrs <> usedGidErrs
  where
    usedCids = sortNub [c | (c, _) <- Set.toList usedCodes, c /= 0]
    expCids = maybe [] (\fe -> [egSubsetGid g | g <- feGlyphs fe, egSubsetGid g /= 0]) mExp
    allCids = sortNub (usedCids <> expCids)
    lookupInt op entries = listToMaybe [v | (k, [Just v]) <- entries, k == op]
    checkUsedCid nGlyphs lookupGid c = case lookupGid c of
      Nothing ->
        [finding Violation "cff" "使用 CID が CFF の charset にありません" (Just "CFF") (Just c) Nothing Nothing Nothing (Just (hexCode c))]
      Just g
        | g >= nGlyphs ->
            [finding Violation "cff" "使用 CID に対応する CharStrings が範囲外です" (Just "CFF") (Just c) (Just g) (Just ("<" <> tshow nGlyphs)) (Just (tshow g)) (Just (hexCode c))]
        | otherwise -> []

-- | CID -> GID of the custom charset of a CID-keyed CFF (root ADR 0767).
-- GID 0 is CID 0 and GIDs 1 to @nGlyphs - 1@ follow the charset of format 0,
-- 1, or 2; a CID listed for more than one glyph maps to the smallest GID.
-- 'Nothing' when the charset is absent, predefined (offset 0 to 2), of an
-- unknown format, or runs out of bytes before it lists @nGlyphs - 1@ glyphs.
cffCharsetCidToGid :: ByteString -> Maybe Int -> Int -> Maybe (Map.Map Int Int)
cffCharsetCidToGid cff mOff nGlyphs = do
  off <- mOff
  guard (off > 2)
  fmt <- u8 cff off
  cids <- case fmt of
    0 -> mapM (\i -> u16 cff (off + 1 + 2 * i)) [0 .. need - 1]
    1 -> ranges u8 1 (off + 1) need []
    2 -> ranges u16 2 (off + 1) need []
    _ -> Nothing
  Just (Map.fromListWith min (zip (0 : cids) [0 ..]))
  where
    need = max 0 (nGlyphs - 1)
    ranges readLeft size pos remaining acc
      | remaining <= 0 = Just (concat (reverse acc))
      | otherwise = do
          first <- u16 cff pos
          nLeft <- readLeft cff (pos + 2)
          let covered = take remaining [first .. first + nLeft]
          ranges readLeft size (pos + 2 + size) (remaining - length covered) (covered : acc)

parseCffHeader :: ByteString -> Either Text (ByteString, Int)
parseCffHeader b = do
  major <- maybe (Left "CFF ヘッダが短すぎます") Right (u8 b 0)
  minor <- maybe (Left "CFF ヘッダが短すぎます") Right (u8 b 1)
  hdrSize <- maybe (Left "CFF ヘッダが短すぎます") Right (u8 b 2)
  if major /= 1 || minor /= 0 || hdrSize < 4 || hdrSize > BS.length b
    then Left "CFF ヘッダが不正です"
    else do
      (_, afterName) <- maybe (Left "CFF Name INDEX が壊れています") Right (readCffIndex b hdrSize)
      (topDicts, afterTop) <- maybe (Left "CFF Top DICT INDEX が壊れています") Right (readCffIndex b afterName)
      top <- maybe (Left "CFF Top DICT が空です") Right (listToMaybe topDicts)
      (strings, afterStrings) <- maybe (Left "CFF String INDEX が壊れています") Right (readCffIndex b afterTop)
      (_, _) <- maybe (Left "CFF Global Subr INDEX が壊れています") Right (readCffIndex b afterStrings)
      Right (top, length strings)

readCffIndex :: ByteString -> Int -> Maybe ([ByteString], Int)
readCffIndex b o = do
  count <- u16 b o
  if count == 0
    then Just ([], o + 2)
    else do
      offSize <- u8 b (o + 2)
      if offSize < 1 || offSize > 4
        then Nothing
        else do
          offsets <- mapM (\i -> uN offSize b (o + 3 + i * offSize)) [0 .. count]
          let base = o + 3 + (count + 1) * offSize - 1
              end = base + last offsets
          if take 1 offsets == [1] && and (zipWith (<=) offsets (drop 1 offsets)) && all (\v -> base + v <= BS.length b) offsets
            then Just ([BS.take (b' - a) (BS.drop (base + a) b) | (a, b') <- zip offsets (drop 1 offsets)], end)
            else Nothing
  where
    uN n bs off
      | off < 0 || off + n > BS.length bs = Nothing
      | otherwise = Just (BS.foldl' (\acc w -> acc `shiftL` 8 .|. fromIntegral w) 0 (BS.take n (BS.drop off bs)))

parseCffDict :: ByteString -> Maybe [(Int, [Maybe Int])]
parseCffDict = go [] []
  where
    go entries ops bs = case BS.uncons bs of
      Nothing -> if null ops then Just (reverse entries) else Nothing
      Just (b0, rest)
        | b0 == 12 -> do
            (b1, rest') <- BS.uncons rest
            go ((1200 + fromIntegral b1, reverse ops) : entries) [] rest'
        | b0 <= 21 -> go ((fromIntegral b0, reverse ops) : entries) [] rest
        | b0 == 28 -> do
            hi <- u8 rest 0
            lo <- u8 rest 1
            let v = hi `shiftL` 8 .|. lo
                sv = if v >= 0x8000 then v - 0x10000 else v
            go entries (Just sv : ops) (BS.drop 2 rest)
        | b0 == 29 -> do
            b1 <- u8 rest 0
            b2 <- u8 rest 1
            b3 <- u8 rest 2
            b4 <- u8 rest 3
            let w :: Word32
                w = (fromIntegral b1 `shiftL` 24) .|. (fromIntegral b2 `shiftL` 16) .|. (fromIntegral b3 `shiftL` 8) .|. fromIntegral b4
                sv = fromIntegral (fromIntegral w :: Int32)
            go entries (Just sv : ops) (BS.drop 4 rest)
        | b0 == 30 ->
            let n = maybe (BS.length rest) (+ 1) (BS.findIndex (\w -> w .&. 0x0f == 0x0f || w .&. 0xf0 == 0xf0) rest)
             in if n > BS.length rest then Nothing else go entries (Nothing : ops) (BS.drop n rest)
        | b0 >= 32 && b0 <= 246 -> go entries (Just (fromIntegral b0 - 139) : ops) rest
        | b0 >= 247 && b0 <= 250 -> do
            (b1, rest') <- BS.uncons rest
            go entries (Just ((fromIntegral b0 - 247) * 256 + fromIntegral b1 + 108) : ops) rest'
        | b0 >= 251 && b0 <= 254 -> do
            (b1, rest') <- BS.uncons rest
            go entries (Just (negate ((fromIntegral b0 - 251) * 256 + fromIntegral b1 + 108)) : ops) rest'
        | otherwise -> Nothing

checkCffCharset ::
  (Verification -> Text -> Text -> Maybe Text -> Maybe Int -> Maybe Int -> Maybe Text -> Maybe Text -> Maybe Text -> Finding) ->
  ByteString ->
  Maybe Int ->
  Int ->
  [Finding]
checkCffCharset finding cff mOff nGlyphs = case mOff of
  Nothing -> []
  Just off
    | off <= 2 -> [] -- predefined charset (0, 1, 2)
    | off >= BS.length cff -> [finding Violation "cff" "CFF の charset が範囲外です" (Just "CFF") Nothing Nothing Nothing Nothing Nothing]
    | otherwise -> case u8 cff off of
        Just 0 ->
          [ finding Violation "cff" "CFF の format 0 charset が短すぎます" (Just "CFF") Nothing Nothing Nothing Nothing Nothing
          | off + 1 + 2 * max 0 (nGlyphs - 1) > BS.length cff
          ]
        Just f
          | f == 1 || f == 2 ->
              [ finding Violation "cff" "CFF の charset が短すぎます" (Just "CFF") Nothing Nothing Nothing Nothing Nothing
              | isNothing (cffCharsetCidToGid cff mOff nGlyphs)
              ]
        Just f -> [finding Violation "cff" ("未対応の CFF charset 形式です: " <> tshow f) (Just "CFF") Nothing Nothing Nothing Nothing Nothing]
        Nothing -> [finding Violation "cff" "CFF の charset を読めません" (Just "CFF") Nothing Nothing Nothing Nothing Nothing]

checkCffFdSelectAndArray ::
  (Verification -> Text -> Text -> Maybe Text -> Maybe Int -> Maybe Int -> Maybe Text -> Maybe Text -> Maybe Text -> Finding) ->
  ByteString ->
  Maybe Int ->
  Maybe Int ->
  Int ->
  [(Int, Int)] ->
  [Finding]
checkCffFdSelectAndArray finding cff mFdSelect mFdArray nGlyphs usedCidGids =
  case mFdArray of
    Nothing -> [finding Violation "cff" "CID-keyed CFF に FDArray がありません" (Just "CFF") Nothing Nothing Nothing Nothing Nothing]
    Just fdOff -> case readCffIndex cff fdOff of
      Nothing -> [finding Violation "cff" "CFF の FDArray INDEX が壊れています" (Just "CFF") Nothing Nothing Nothing Nothing Nothing]
      Just (fdItems, _) ->
        let nFds = length fdItems
         in case mFdSelect of
              Nothing -> [finding Violation "cff" "CID-keyed CFF に FDSelect がありません" (Just "CFF") Nothing Nothing Nothing Nothing Nothing]
              Just selOff
                | selOff >= BS.length cff -> [finding Violation "cff" "CFF の FDSelect が範囲外です" (Just "CFF") Nothing Nothing Nothing Nothing Nothing]
                | otherwise -> case u8 cff selOff of
                    Just 0 ->
                      if selOff + 1 + nGlyphs > BS.length cff
                        then [finding Violation "cff" "CFF の FDSelect format 0 が短すぎます" (Just "CFF") Nothing Nothing Nothing Nothing Nothing]
                        else
                          [ finding Violation "cff" "CFF の FDSelect が FDArray の範囲外を指しています" (Just "CFF") (Just c) (Just g) (Just ("<" <> tshow nFds)) (Just (tshow fd)) (Just (hexCode c))
                          | (c, g) <- usedCidGids,
                            g < nGlyphs,
                            Just fd <- [u8 cff (selOff + 1 + g)],
                            fd >= nFds
                          ]
                    Just 3 -> case u16 cff (selOff + 1) of
                      Nothing -> [finding Violation "cff" "CFF の FDSelect format 3 が短すぎます" (Just "CFF") Nothing Nothing Nothing Nothing Nothing]
                      Just nRanges
                        | selOff + 3 + 3 * nRanges + 2 > BS.length cff ->
                            [finding Violation "cff" "CFF の FDSelect format 3 が短すぎます" (Just "CFF") Nothing Nothing Nothing Nothing Nothing]
                        | otherwise ->
                            let fds = [fd | r <- [0 .. nRanges - 1], Just fd <- [u8 cff (selOff + 3 + 3 * r + 2)]]
                             in [ finding Violation "cff" "CFF の FDSelect が FDArray の範囲外を指しています" (Just "CFF") Nothing Nothing (Just ("<" <> tshow nFds)) (Just (tshow fd)) Nothing
                                | fd <- take 1 [x | x <- fds, x >= nFds]
                                ]
                    _ -> [finding Violation "cff" "CFF の FDSelect 形式が不正です" (Just "CFF") Nothing Nothing Nothing Nothing Nothing]

-- | ToUnicode CMap parsing and verification.
checkToUnicode ::
  (Verification -> Text -> Text -> Maybe Text -> Maybe Int -> Maybe Int -> Maybe Text -> Maybe Text -> Maybe Text -> Finding) ->
  PdfFontDict ->
  Set (Int, Bool) ->
  Maybe FontExpectation ->
  [Finding]
checkToUnicode finding fd usedCodes mExp =
  case pfdToUnicode fd of
    Nothing ->
      [finding Violation "tounicode" "Type0 フォントに ToUnicode がありません" (Just "ToUnicode") Nothing Nothing Nothing Nothing Nothing]
    Just cmapBytes ->
      let (cmap, cmapErrs) = parseToUnicodeCMap cmapBytes
          parseDiags = [finding Violation "tounicode" msg (Just "ToUnicode") cid cid expT actT cc | (msg, cid, expT, actT, cc) <- cmapErrs]
          nonActualUsed = sortNub [c | (c, False) <- Set.toList usedCodes, c /= 0]
          missingDiags =
            [ finding Violation "tounicode" "使用した文字コードの対応が ToUnicode にありません" (Just "ToUnicode") (Just c) (Just c) (feTextFor c) Nothing (Just (hexCode c))
            | c <- nonActualUsed,
              Map.notMember c cmap
            ]
          actualSet = Set.fromList [c | (c, True) <- Set.toList usedCodes]
          expectDiags = case mExp of
            Nothing -> []
            Just fe ->
              [ finding Violation "tounicode" "ToUnicode の復元文字列が原稿の期待値と一致しません" (Just "ToUnicode") (Just (egSubsetGid g)) (Just (egSubsetGid g)) (Just (egText g)) (Just actual) (Just (hexCode (egSubsetGid g)))
              | g <- feGlyphs fe,
                egSubsetGid g /= 0,
                not (T.null (egText g)),
                not (egSubsetGid g `Set.member` actualSet),
                Just actual <- [Map.lookup (egSubsetGid g) cmap],
                actual /= egText g
              ]
       in parseDiags <> missingDiags <> expectDiags
  where
    feTextFor c = mExp >>= \fe -> listToMaybe [egText g | g <- feGlyphs fe, egSubsetGid g == c, not (T.null (egText g))]

-- | Parse beginbfchar/endbfchar and beginbfrange/endbfrange from a ToUnicode CMap.
parseToUnicodeCMap :: ByteString -> (Map.Map Int Text, [(Text, Maybe Int, Maybe Text, Maybe Text, Maybe Text)])
parseToUnicodeCMap bs =
  let toks = tokenizeCMap (TE.decodeLatin1 bs)
   in go toks Map.empty []
  where
    go [] m errs = (m, reverse errs)
    go ("beginbfchar" : rest) m errs =
      let (entries, after) = span (/= "endbfchar") rest
       in parseBfChar entries after m errs
    go ("beginbfrange" : rest) m errs =
      let (entries, after) = span (/= "endbfrange") rest
       in parseBfRange entries after m errs
    go (_ : rest) m errs = go rest m errs

    parseBfChar (cTok : uTok : rest) after m errs =
      case (parseHexInt cTok, parseHexBytes uTok) of
        (Just c, Just ubs) -> case decodeUtf16BeStrict ubs of
          Left err -> parseBfChar rest after m ((err, Just c, Nothing, Nothing, Just (hexCode c)) : errs)
          Right txt -> case Map.lookup c m of
            Just prev | prev /= txt -> parseBfChar rest after m (("ToUnicode に矛盾する重複定義があります", Just c, Just prev, Just txt, Just (hexCode c)) : errs)
            _ -> parseBfChar rest after (Map.insert c txt m) errs
        _ -> parseBfChar rest after m errs
    parseBfChar _ after m errs = go (drop 1 after) m errs

    parseBfRange (loTok : hiTok : dstTok : rest) after m errs =
      case (parseHexInt loTok, parseHexInt hiTok, parseHexBytes dstTok) of
        (Just lo, Just hi, Just ubs)
          | hi >= lo,
            hi - lo <= 65535 ->
              case decodeUtf16BeStrict ubs of
                Left err -> parseBfRange rest after m ((err, Just lo, Nothing, Nothing, Just (hexCode lo)) : errs)
                Right baseTxt ->
                  let pairs = [(c, incrementLastChar baseTxt (c - lo)) | c <- [lo .. hi]]
                      (m', errs') = foldl' insertPair (m, errs) pairs
                   in parseBfRange rest after m' errs'
        _ -> parseBfRange rest after m errs
    parseBfRange _ after m errs = go (drop 1 after) m errs

    insertPair (m, errs) (c, txt) = case Map.lookup c m of
      Just prev | prev /= txt -> (m, ("ToUnicode に矛盾する重複定義があります", Just c, Just prev, Just txt, Just (hexCode c)) : errs)
      _ -> (Map.insert c txt m, errs)

    incrementLastChar txt delta = case T.unsnoc txt of
      Nothing -> txt
      Just (prefix, ch) -> T.snoc prefix (toEnum (fromEnum ch + delta))

tokenizeCMap :: Text -> [Text]
tokenizeCMap = go . T.strip
  where
    go t
      | T.null t = []
      | T.head t == '<' =
          let (tok, rest) = T.breakOn ">" t
           in (tok <> ">") : go (T.stripStart (T.drop 1 rest))
      | T.head t `elem` ['[', ']'] =
          T.take 1 t : go (T.stripStart (T.drop 1 t))
      | otherwise =
          let (tok, rest) = T.break (\c -> c `elem` [' ', '\t', '\r', '\n', '<', '[', ']']) t
           in tok : go (T.stripStart rest)

parseHexBytes :: Text -> Maybe ByteString
parseHexBytes t = do
  inner <- T.stripPrefix "<" t >>= T.stripSuffix ">"
  let clean = T.filter (`notElem` [' ', '\t', '\r', '\n']) inner
  if odd (T.length clean) || not (T.all isHexDigit clean)
    then Nothing
    else Just (BS.pack (toBytes (T.unpack clean)))
  where
    toBytes (a : b : xs) = fromIntegral (digitToInt a * 16 + digitToInt b) : toBytes xs
    toBytes _ = []

parseHexInt :: Text -> Maybe Int
parseHexInt t = do
  bs <- parseHexBytes t
  if BS.null bs || BS.length bs > 4
    then Nothing
    else Just (BS.foldl' (\acc w -> acc `shiftL` 8 .|. fromIntegral w) 0 bs)

-- | Strict UTF-16BE decoding: rejects odd byte length and unpaired surrogates.
decodeUtf16BeStrict :: ByteString -> Either Text Text
decodeUtf16BeStrict bs
  | odd (BS.length bs) = Left "ToUnicode の UTF-16BE の長さが奇数です"
  | otherwise = T.pack <$> go 0
  where
    go i
      | i >= BS.length bs = Right []
      | otherwise =
          let w = (fromIntegral (BS.index bs i) `shiftL` 8) .|. fromIntegral (BS.index bs (i + 1)) :: Int
           in if w >= 0xD800 && w <= 0xDBFF
                then
                  if i + 3 >= BS.length bs
                    then Left "ToUnicode の UTF-16BE に孤立した上位サロゲートがあります"
                    else
                      let w2 = (fromIntegral (BS.index bs (i + 2)) `shiftL` 8) .|. fromIntegral (BS.index bs (i + 3)) :: Int
                       in if w2 >= 0xDC00 && w2 <= 0xDFFF
                            then
                              let cp = 0x10000 + ((w - 0xD800) `shiftL` 10) + (w2 - 0xDC00)
                               in (chr cp :) <$> go (i + 4)
                            else Left "ToUnicode の UTF-16BE に不正なサロゲートペアがあります"
                else
                  if w >= 0xDC00 && w <= 0xDFFF
                    then Left "ToUnicode の UTF-16BE に孤立した下位サロゲートがあります"
                    else (chr w :) <$> go (i + 2)

-- | Internal finding representation for deduplication and deterministic sorting.
data Finding = Finding
  { fSeverity :: !Severity,
    fSpan :: !SrcSpan,
    fVerification :: !Verification,
    fStage :: !Text,
    fFont :: !Text,
    fSha256 :: !(Maybe Text),
    fFaceIndex :: !(Maybe Int),
    fTable :: !(Maybe Text),
    fObject :: !(Maybe Int),
    fPages :: ![Int],
    fCharCode :: !(Maybe Text),
    fCid :: !(Maybe Int),
    fGid :: !(Maybe Int),
    fExpected :: !(Maybe Text),
    fActual :: !(Maybe Text),
    fReason :: !Text
  }

mkFinding ::
  Severity ->
  SrcSpan ->
  Verification ->
  Text ->
  Text ->
  Maybe Text ->
  Maybe Int ->
  [Int] ->
  Maybe Int ->
  Maybe Int ->
  Maybe Text ->
  Maybe Text ->
  Maybe Text ->
  Diagnostic
mkFinding sev sp ver stage reason mFont mObj pages mCid mGid mExp mAct mCc =
  let f = Finding sev sp ver stage (fromMaybe "" mFont) Nothing Nothing Nothing mObj pages mCc mCid mGid mExp mAct reason
   in findingToDiagnostic f

aggregateFindings :: [Finding] -> [Diagnostic]
aggregateFindings = aggregateFindingsWith "G09113" "埋め込みフォントを確かめられません: " "埋め込みフォントが壊れています: "

aggregateFindingsWith :: Text -> Text -> Text -> [Finding] -> [Diagnostic]
aggregateFindingsWith code uncheckedPrefix violationPrefix fs =
  let grouped = Map.fromListWith merge [((fStage f, fFont f, fTable f, fObject f, fCharCode f, fCid f, fGid f, fReason f, fVerification f), f) | f <- fs]
      ordered = sortOn (\f -> (fFont f, listToMaybe (fPages f), fCid f, fReason f)) (Map.elems grouped)
   in map (findingToDiagnosticWith code uncheckedPrefix violationPrefix) ordered
  where
    merge a b = a {fPages = sortNub (fPages a <> fPages b)}

findingToDiagnostic :: Finding -> Diagnostic
findingToDiagnostic = findingToDiagnosticWith "G09113" "埋め込みフォントを確かめられません: " "埋め込みフォントが壊れています: "

findingToDiagnosticWith :: Text -> Text -> Text -> Finding -> Diagnostic
findingToDiagnosticWith code uncheckedPrefix violationPrefix f =
  let prefix = if fVerification f == Unchecked then uncheckedPrefix else violationPrefix
      msg =
        prefix
          <> (if T.null (fFont f) then "" else fFont f <> " の ")
          <> maybe "" (<> " ") (fTable f)
          <> "（"
          <> fReason f
          <> maybe "" (\(e, a) -> "、期待 " <> e <> "、実際 " <> a) ((,) <$> fExpected f <*> fActual f)
          <> "）"
      facts =
        [ ("verification", FactText (if fVerification f == Unchecked then "unchecked" else "violation")),
          ("stage", FactText (fStage f)),
          ("reason", FactText (fReason f))
        ]
          <> [("font", FactText (fFont f)) | not (T.null (fFont f))]
          <> [("font-sha256", FactText s) | Just s <- [fSha256 f], not (T.null s)]
          <> [("face-index", FactInt (toInteger ix)) | Just ix <- [fFaceIndex f]]
          <> [("table", FactText t) | Just t <- [fTable f]]
          <> [("object", FactInt (toInteger o)) | Just o <- [fObject f]]
          <> [("pdf-pages", FactInts (map toInteger (fPages f))) | not (null (fPages f))]
          <> [("char-code", FactText cc) | Just cc <- [fCharCode f]]
          <> [("cid", FactInt (toInteger c)) | Just c <- [fCid f]]
          <> [("gid", FactInt (toInteger g)) | Just g <- [fGid f]]
          <> [("expected", FactText e) | Just e <- [fExpected f]]
          <> [("actual", FactText a) | Just a <- [fActual f]]
   in (diagnostic code (fSeverity f) (fSpan f) msg) {diagFacts = facts}

sortNub :: (Ord a) => [a] -> [a]
sortNub = Set.toAscList . Set.fromList
