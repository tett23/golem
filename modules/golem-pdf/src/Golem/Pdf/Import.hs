{-# LANGUAGE MultiWayIf #-}

{- | Reading a page of a PDF so that it can be written as a Form XObject
(golem-pdf ADR 0008). Only what that needs is read: the cross-reference
(tables, streams, object streams, @/Prev@ and @/XRefStm@), objects, three
decoders (Flate with predictors, ASCIIHex, ASCII85) and the page tree.
A broken cross-reference is not repaired. DeviceRGB becomes the sRGB
ICCBased colour space; spot colours, layers, fonts not embedded and RGB
inline images are refused. A page that replaces one of a finished PDF may use
the spot colours of that PDF, and its DeviceRGB stays (root ADR 0799).

Reading is total and bounded (docs/adr ADR 0035, 0040): nesting,
references and the revisions are followed to fixed depths, every node of
the page tree and every revision at most once, every stream is decoded at
most once, and all that one import decodes is counted against
'maxDecodedBytes'.
-}
module Golem.Pdf.Import
  ( ImportedPage (..),
    ObjNum,
    ImportError (..),
    ColorUse (..),
    FigureContent (..),
    FormContent (..),
    importPage,
    PageUse (..),
    SpotDefinitions,
    spotDefinitions,
    importPageFor,
    importedFontNames,
    readInspectionObjects,
    contentOperand,
    importErrorText,
    joinContent,
    contentOperations,
    inspectionOperations,
    inlineImageParts,
    unescapeName,
    decodeImportedStream,
    maxDecodedBytes,
    maxNesting,
    maxRevisions,
    maxXrefEntries,
    importErrorOverLimit,
    externalFileStream,
  )
where

import Control.Applicative ((<|>))
import Control.DeepSeq (NFData)
import Control.Monad (ap, foldM, guard, unless, when)
import Data.Bifunctor (bimap, first)
import Data.Bits (shiftL, shiftR, (.&.), (.|.))
import Data.ByteString (ByteString)
import Data.ByteString qualified as BS
import Data.ByteString.Builder qualified as B
import Data.ByteString.Builder.Extra qualified as BE
import Data.ByteString.Lazy qualified as BL
import Data.ByteString.Unsafe qualified as BU
import Data.Either (fromRight)
import Data.Foldable (asum)
import Data.Int (Int64)
import Data.IntMap.Strict qualified as IntMap
import Data.List (find, nub, sortOn)
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Maybe (fromMaybe, isJust, listToMaybe, mapMaybe)
import Data.Ratio (denominator, numerator, (%))
import Data.Set (Set)
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Data.Word (Word8)
import GHC.Generics (Generic)
import Golem.Pdf.Drawing (Drawing)
import Golem.Pdf.Image (ImageData, flate, inflateUpTo, unfilterPng)
import Golem.Pdf.Number (showRationalDigits)
import Golem.Pdf.Object
import Golem.Pdf.Sha256 (sha256)
import Golem.Pdf.Srgb (srgbProfile)
import Golem.Pdf.Swatch (Swatch)
import Golem.Syntax.SameKey (SameKey)
import Golem.Syntax.Text (tshow)
import Text.Printf (printf)

-- ------------------------------------------------------------------ the result

-- | A colour space a PDF figure uses, for golem preflight (G09008, G09009).
data ColorUse
  = UseGray
  | -- | DeviceRGB (replaced by sRGB) and CalRGB
    UseRgb
  | UseCmyk
  | -- | ICCBased: the number of components and the profile
    UseIcc !Integer !ByteString
  | UseLab
  deriving stock (Eq, Ord, Show, Generic)
  deriving anyclass (NFData, SameKey)

{- | The number of an object of a PDF read, and the key of an object of
an 'ImportedPage': an 'Int64' on every target, so that the numbers of up
to 18 digits are the same in wasm32, whose 'Int' is 32 bits (docs/adr ADR
0247).
-}
type ObjNum = Int64

{- | A page of a PDF, read so that it can be written as a Form XObject.
The objects are keyed by their numbers in the file (0 is the sRGB
profile, the negative keys the inner Forms); the references in them, in
the resources and in the group use those keys, and 'Golem.Pdf.Writer'
numbers them again.
-}
data ImportedPage = ImportedPage
  { -- | the SHA-256 of the file, so that pages of one file share their objects
    ipFile :: !ByteString,
    -- | the page, from 1
    ipPage :: !Int,
    -- | the crop box in pt: lower left x, y and upper right x, y
    ipBox :: !(Rational, Rational, Rational, Rational),
    -- | Rotate: 0, 90, 180 or 270
    ipRotate :: !Int,
    -- | the width and the height in pt after the rotation
    ipSize :: !(Rational, Rational),
    ipResources :: !(ObjOf ObjNum),
    -- | the transparency group of the page
    ipGroup :: !(Maybe (ObjOf ObjNum)),
    -- | the content, decoded and, for a figure, with DeviceRGB replaced
    ipContent :: !ByteString,
    -- | the objects reached from the resources, in the order they are reached
    ipObjects :: ![(ObjNum, ObjOf ObjNum)],
    ipColors :: ![ColorUse],
    -- | Bytes already decoded by this import, carried into optional recoloring (root ADR 0403).
    ipDecodedBytes :: !Int,
    -- | of a page put on the plates of a swatch, the page before it and the swatch, to put it on fewer of them (root ADR 0840)
    ipBeforePlates :: !(Maybe (ImportedPage, Swatch))
  }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData, SameKey)

-- | Why a PDF cannot be placed (golem-pdf ADR 0008).
data ImportError
  = -- | where it could not be read
    Malformed !Text
  | Encrypted
  | -- | the page asked for and the number of pages
    NoSuchPage !Int !Int
  | UnsupportedFilter !Text
  | FontNotEmbedded !Text
  | SpotColor
  | -- | a spot colour that the PDF whose page is replaced does not have (root ADR 0799)
    SpotNotDefined !Text
  | -- | a spot colour that the PDF whose page is replaced defines in another way (root ADR 0799)
    SpotDiffers !Text
  | RgbInlineImage
  | OptionalContent
  | UnsupportedUserUnit
  | -- | the length of the content of a page whose Contents are joined, over 256 MiB (G08015, docs/adr ADR 0051)
    ContentTooLarge !Int
  | -- | the number of a stream that the page names more than once, 2^31 or more, which the key of its inner Form cannot hold (G08020, docs/adr ADR 0259)
    StreamNumberTooLarge !ObjNum
  | -- | more cross-reference entries, all the revisions together, than 'maxXrefEntries'; its text is that of a broken cross-reference (docs/adr ADR 0040), the PDF/X-4 checker tells it apart (golem-pdf ADR 0017)
    TooManyXrefEntries
  deriving stock (Eq, Show)

-- | What a figure placed in a PDF is (golem-pdf ADR 0008, 0009).
data FigureContent
  = RasterFigure !ImageData
  | VectorFigure !ImportedPage
  | SvgFigure !Drawing
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData, SameKey)

-- | What a Form XObject is: a page of a PDF figure, or the drawing of an SVG figure (ADR 0009).
data FormContent
  = ImportedForm !ImportedPage
  | DrawnForm !Drawing
  deriving stock (Eq, Show)

-- | The wording shown to the user (golem-pdf ADR 0008).
importErrorText :: ImportError -> Text
importErrorText = \case
  Malformed w -> "PDF として読めません（" <> w <> "）"
  Encrypted -> "暗号化された PDF は使えません"
  NoSuchPage n m -> tshow n <> " ページ目がありません（全 " <> tshow m <> " ページ）"
  UnsupportedFilter f -> f <> " で圧縮された PDF は使えません"
  FontNotEmbedded f -> "埋め込んでいないフォントがあります: " <> f
  SpotColor -> "特色（Separation か DeviceN）があります"
  SpotNotDefined n -> "元の PDF に無い特色があります: " <> n
  SpotDiffers n -> "特色の代替色か濃度の変換が元の PDF と違います: " <> n
  RgbInlineImage -> "RGB のインライン画像があります"
  OptionalContent -> "レイヤー（オプショナルコンテンツ）があります"
  UnsupportedUserUnit -> "UserUnit が 1 でないページは使えません"
  ContentTooLarge _ -> "ページの内容をつなぐと 256 MiB を超えます"
  StreamNumberTooLarge k -> "ページが二度以上名指すストリームのオブジェクトの番号が 2147483647 を超えます（" <> tshow k <> "）"
  TooManyXrefEntries -> importErrorText (Malformed "相互参照")

-- ------------------------------------------------------------------ limits

-- | The most bytes a stream may decode to: 256 MiB (docs/adr ADR 0035).
maxStreamBytes :: Int
maxStreamBytes = 256 * 1024 * 1024

-- | How deep arrays and dictionaries may nest.
maxNesting :: Int
maxNesting = 256

-- | How many revisions (@/Prev@) are followed.
maxRevisions :: Int
maxRevisions = 256

{- | The most bytes one import may decode in all: 256 MiB (docs/adr ADR
0040). Every stage of every stream counts (Flate, the predictor after it,
ASCIIHex, ASCII85); a stream decoded again is not counted again.
-}
maxDecodedBytes :: Int
maxDecodedBytes = 256 * 1024 * 1024

{- | The most entries the cross-reference may have, all its revisions
together: the largest object number of ISO 32000-1 Annex C (docs/adr ADR
0040).
-}
maxXrefEntries :: Int
maxXrefEntries = 8388607

{- | The largest number of a stream that may become an inner Form: 2^31 - 1,
so that the key of the Form, -(k * 2^32 + n), stays negative in an Int64
(docs/adr ADR 0247, ADR 0259). ISO 32000-1 Annex C gives 8,388,607 as the
largest object number.
-}
maxInnerFormStream :: ObjNum
maxInnerFormStream = 2147483647

-- | The reason when decoding passes 'maxStreamBytes' or 'maxDecodedBytes' (docs/adr ADR 0040).
tooLarge :: Text
tooLarge = "展開した大きさが上限を超えました"

-- | The reasons when the nesting passes 'maxNesting' and the revisions 'maxRevisions'.
tooDeep, tooManyRevisions :: Text
tooDeep = "入れ子が深すぎます"
tooManyRevisions = "相互参照の版が多すぎます"

-- | The reason when a stream has its data in an external file (F): PDF/X-4 6.7 forbids it.
externalFileStream :: Text
externalFileStream = "外部のファイルのストリーム"

{- | Whether reading stopped at a fixed limit rather than at a broken
structure: the PDF/X-4 checker reports it as over the limits (golem-pdf
ADR 0017).
-}
importErrorOverLimit :: ImportError -> Bool
importErrorOverLimit = \case
  Malformed reason -> reason `elem` [tooLarge, tooDeep, tooManyRevisions]
  TooManyXrefEntries -> True
  _ -> False

-- ------------------------------------------------------------------ reading with a budget

{- | What reading one file keeps (docs/adr ADR 0040): the bytes it may
still decode, the streams decoded, by object number, and the object
streams read, by object number, so that each is decoded once.
-}
data St = St
  { stLeft :: !Int,
    stDecoded :: !(Map ObjNum ByteString),
    stObjStreams :: !(Map ObjNum (Map ObjNum V)),
    -- | the objects in the file already parsed, by number
    stObjects :: !(Map ObjNum V),
    -- | the object streams being read: one named again while it is read is refused
    stReading :: !(Set ObjNum)
  }

-- | Reading that may fail, with 'St'.
newtype M a = M {runM :: St -> Either ImportError (a, St)}

instance Functor M where
  fmap f (M g) = M (fmap (first f) . g)

instance Applicative M where
  pure a = M (\s -> Right (a, s))
  (<*>) = ap

instance Monad M where
  M g >>= k = M (\s -> g s >>= \(a, s') -> runM (k a) s')

liftR :: R a -> M a
liftR r = M (\s -> (,s) <$> r)

badM :: Text -> M a
badM = liftR . bad

getsM :: (St -> a) -> M a
getsM f = M (\s -> Right (f s, s))

modifyM :: (St -> St) -> M ()
modifyM f = M (\s -> Right ((), f s))

-- | The most bytes the next stage of decoding may give.
budget :: M Int
budget = getsM (min maxStreamBytes . stLeft)

-- | Counts bytes decoded; the import ends when they pass the budget.
spend :: Int -> M ()
spend n = M (\s -> if n > stLeft s then Left (Malformed tooLarge) else Right ((), s {stLeft = stLeft s - n}))

{- | An action whose failure is given as a value, with the state as it was
before it; passing a fixed limit (the budget, the nesting, the revisions)
is not given but ends the import.
-}
attempt :: M a -> M (Either ImportError a)
attempt (M g) = M $ \s -> case g s of
  Left e | importErrorOverLimit e -> Left e
  Left e -> Right (Left e, s)
  Right (a, s') -> Right (Right a, s')

-- ------------------------------------------------------------------ values

type Dict = [(ByteString, V)]

-- | A value as read; names are their bytes, references drop the generation.
data V
  = VNull
  | VBool !Bool
  | VInt !Integer
  | VReal !ByteString
  | VStr !ByteString
  | VName !ByteString
  | VArr ![V]
  | VDict !Dict
  | VRef !ObjNum
  | VStream !Dict !ByteString
  deriving stock (Eq, Show)

type R = Either ImportError

bad :: Text -> R a
bad = Left . Malformed

dictOf :: V -> Dict
dictOf = \case
  VDict d -> d
  VStream d _ -> d
  _ -> []

look :: ByteString -> V -> Maybe V
look k v = lookup k (dictOf v)

nameIs :: ByteString -> ByteString -> V -> Bool
nameIs k n v = look k v == Just (VName n)

-- ------------------------------------------------------------------ lexing

isWs :: Word8 -> Bool
isWs w = w == 0 || w == 9 || w == 10 || w == 12 || w == 13 || w == 32

isDelim :: Word8 -> Bool
isDelim w = w == 40 || w == 41 || w == 60 || w == 62 || w == 91 || w == 93 || w == 123 || w == 125 || w == 47 || w == 37

isRegular :: Word8 -> Bool
isRegular w = not (isWs w || isDelim w)

isDigitW :: Word8 -> Bool
isDigitW w = w >= 48 && w <= 57

isNumChar :: Word8 -> Bool
isNumChar w = isDigitW w || w == 43 || w == 45 || w == 46

-- | Drops white space and comments.
skipWs :: ByteString -> ByteString
skipWs s = case BS.uncons s of
  Just (w, r)
    | isWs w -> skipWs (BS.dropWhile isWs r)
    | w == 37 -> skipWs (BS.dropWhile (\x -> x /= 10 && x /= 13) r)
  _ -> s

-- | An unsigned integer of at most 18 digits: an 'ObjNum' for the number of an object, an 'Int' for an offset.
uint :: (Num a) => ByteString -> R (a, ByteString)
uint s0 =
  let s = skipWs s0
      (ds, rest) = BS.span isDigitW s
   in if BS.null ds || BS.length ds > 18 then bad "数" else Right (digitsValue ds, rest)

digitsValue :: (Num a) => ByteString -> a
digitsValue = BS.foldl' (\acc w -> acc * 10 + fromIntegral (w - 48)) 0

-- | A keyword followed by a delimiter, white space or the end.
keyword :: ByteString -> ByteString -> R ByteString
keyword kw s0 =
  let s = skipWs s0
      rest = BS.drop (BS.length kw) s
   in if kw `BS.isPrefixOf` s && maybe True (not . isRegular . fst) (BS.uncons rest) then Right rest else bad (TE.decodeLatin1 kw)

-- | Reads one value, with the nesting so far.
parseObj :: Int -> ByteString -> R (V, ByteString)
parseObj depth s0
  | depth > maxNesting = bad tooDeep
  | otherwise = case BS.uncons s of
      Nothing -> bad "ファイルの終わり"
      Just (w, r)
        | w == 47 -> let (n, rest) = BS.span isRegular r in Right (VName (unescapeName n), rest)
        | w == 40 -> first' VStr <$> literal r
        | w == 60 && BS.take 1 r == "<" -> dict [] (BS.drop 1 r)
        | w == 60 -> first' VStr <$> hexString r
        | w == 91 -> array [] r
        | isNumChar w -> number
        | isRegular w ->
            let (kw, rest) = BS.span isRegular s
             in case kw of
                  "true" -> Right (VBool True, rest)
                  "false" -> Right (VBool False, rest)
                  "null" -> Right (VNull, rest)
                  _ -> bad "値"
        | otherwise -> bad "値"
  where
    s = skipWs s0
    first' f (a, b) = (f a, b)
    array acc t = case BS.uncons (skipWs t) of
      Just (93, rest) -> Right (VArr (reverse acc), rest)
      Nothing -> bad "配列"
      _ -> parseObj (depth + 1) t >>= \(v, rest) -> array (v : acc) rest
    dict acc t =
      let t' = skipWs t
       in if ">>" `BS.isPrefixOf` t'
            then Right (VDict (reverse acc), BS.drop 2 t')
            else case BS.uncons t' of
              Just (47, rest) -> do
                let (k, rest') = BS.span isRegular rest
                (v, rest'') <- parseObj (depth + 1) rest'
                dict ((unescapeName k, v) : acc) rest''
              _ -> bad "辞書"
    number =
      let (tok, rest) = BS.span isNumChar s
          (sign, digits) = case BS.uncons tok of
            Just (45, d) -> (-1, d)
            Just (43, d) -> (1, d)
            _ -> (1, tok)
       in if BS.elem 46 digits
            then if validReal digits then Right (VReal tok, rest) else bad "数"
            else
              if BS.null digits || not (BS.all isDigitW digits) || BS.length digits > 30
                then bad "数"
                else
                  let n = sign * digitsValue digits
                   in case refAfter rest of
                        Just rest' | sign == 1 && BS.length digits <= 18 -> Right (VRef (fromInteger n), rest')
                        _ -> Right (VInt n, rest)
    validReal d =
      let (a, b) = BS.break (== 46) d
          b' = BS.drop 1 b
       in BS.all isDigitW a && BS.all isDigitW b' && not (BS.null a && BS.null b') && BS.length d <= 40
    refAfter t = do
      let t1 = skipWs t
          (g, t2) = BS.span isDigitW t1
      if BS.null g || BS.length g > 10 then Nothing else Just ()
      let t3 = skipWs t2
      case BS.uncons t3 of
        Just (82, t4) | maybe True (not . isRegular . fst) (BS.uncons t4) -> Just t4
        _ -> Nothing

{- | The operations of a content stream, read with the lexing above
(docs/adr ADR 0232): each operator with its operands as written. An
inline image is the operator @BI@ with one operand: the bytes from after
@BI@ to the end of its @EI@, read by 'inlineImageParts'. Nothing when the
stream is broken.
-}
contentOperations :: ByteString -> Maybe [(ByteString, [ByteString])]
contentOperations = lexOperations False

{- | Content operations for inspection. A trailing operand does not
constitute an operation and prevents inspecting the complete stream.
-}
inspectionOperations :: ByteString -> Maybe [(ByteString, [ByteString])]
inspectionOperations = lexOperations True

lexOperations :: Bool -> ByteString -> Maybe [(ByteString, [ByteString])]
lexOperations strict = go [] []
  where
    go acc ops s0 =
      let s = skipWs s0
       in case BS.uncons s of
            Nothing -> if strict && not (null ops) then Nothing else Just (reverse acc)
            Just (w, r)
              | w == 47 -> let (n, rest) = BS.span isRegular r in go acc (BS.take (1 + BS.length n) s : ops) rest
              | w == 40 || w == 60 || w == 91 -> case parseObj 0 s of
                  Right (_, rest) -> go acc (BS.take (BS.length s - BS.length rest) s : ops) rest
                  Left _ -> Nothing
              | w == 123 || w == 125 -> go acc (BS.take 1 s : ops) r
              | isNumChar w -> let (tok, rest) = BS.span isNumChar s in go acc (tok : ops) rest
              | isRegular w ->
                  let (kw, rest) = BS.span isRegular s
                   in if
                        | kw `elem` ["true", "false", "null"] -> go acc (kw : ops) rest
                        | kw == "BI" -> skipInline rest >>= \after -> go (("BI", [BS.take (BS.length rest - BS.length after) rest]) : acc) [] after
                        | otherwise -> go ((kw, reverse ops) : acc) [] rest
              | otherwise -> Nothing
    -- the rest after the EI of an inline image: its dictionary to ID, then its data
    skipInline t = case BS.breakSubstring "ID" t of
      (before, found)
        | BS.null found -> Nothing
        | maybe True (not . isRegular . snd) (BS.unsnoc before) && maybe False (isWs . fst) (BS.uncons (BS.drop 2 found)) -> findEi (BS.drop 3 found)
        | otherwise -> skipInline (BS.drop 2 found)
    findEi t = case BS.breakSubstring "EI" t of
      (before, found)
        | BS.null found -> Nothing
        | maybe True (isWs . snd) (BS.unsnoc before) && maybe True (not . isRegular . fst) (BS.uncons (BS.drop 2 found)) -> Just (BS.drop 2 found)
        | otherwise -> findEi (BS.drop 2 found)

{- | The dictionary and the data of an inline image, from the operand of
@BI@ that 'contentOperations' gives. The abbreviated keys and filter and
colour-space names are written in full (ISO 32000-1:2008 8.9.7). The data
ends before the white space that precedes @EI@. Nothing when it is broken.
-}
inlineImageParts :: ByteString -> Maybe ([(Text, ObjOf ObjNum)], ByteString)
inlineImageParts = entries []
  where
    entries acc t0 =
      let t = skipWs t0
       in if "ID" `BS.isPrefixOf` t && maybe False (isWs . fst) (BS.uncons (BS.drop 2 t))
            then do
              body <- BS.stripSuffix "EI" (BS.drop 3 t)
              let trimmed = maybe body fst (BS.unsnoc body >>= \(front, w) -> if isWs w then Just (front, w) else Nothing)
              Just (reverse acc, trimmed)
            else case BS.uncons t of
              Just (47, r) -> do
                let (k, r') = BS.span isRegular r
                (v, r'') <- either (const Nothing) Just (parseObj 0 r')
                entries ((expandKey (unescapeName k), expandValue (unescapeName k) v) : acc) r''
              _ -> Nothing
    expandKey k = fromMaybe (nameText k) (lookup k abbreviatedKeys)
    expandValue k v
      | k `elem` ["F", "Filter"] = inlineObject filterName v
      | k `elem` ["CS", "ColorSpace"] = inlineObject spaceName v
      | otherwise = inlineObject id v
    inlineObject f = \case
      VName n -> OName (nameText (f n))
      VArr xs -> OArr (map (inlineObject f) xs)
      VDict kv -> ODict [(nameText key, inlineObject id value) | (key, value) <- kv]
      VNull -> ONull
      VBool b -> OBool b
      VInt i -> OInt i
      VReal t -> OReal (TE.decodeLatin1 t)
      VStr s -> OStr s
      VRef k -> ORef k
      VStream kv body -> OStream [(nameText key, inlineObject id value) | (key, value) <- kv] body
    abbreviatedKeys = [("BPC", "BitsPerComponent"), ("CS", "ColorSpace"), ("D", "Decode"), ("DP", "DecodeParms"), ("F", "Filter"), ("H", "Height"), ("IM", "ImageMask"), ("I", "Interpolate"), ("W", "Width"), ("L", "Length")]
    filterName n = fromMaybe n (lookup n [("AHx", "ASCIIHexDecode"), ("A85", "ASCII85Decode"), ("LZW", "LZWDecode"), ("Fl", "FlateDecode"), ("RL", "RunLengthDecode"), ("CCF", "CCITTFaxDecode"), ("DCT", "DCTDecode")])
    spaceName n = fromMaybe n (lookup n [("G", "DeviceGray"), ("RGB", "DeviceRGB"), ("CMYK", "DeviceCMYK"), ("I", "Indexed")])

-- | A name with its #xx escapes undone.
unescapeName :: ByteString -> ByteString
unescapeName n
  | BS.notElem 35 n = n
  | otherwise = BS.pack (go (BS.unpack n))
  where
    go = \case
      35 : a : b : rest | Just x <- hexVal a, Just y <- hexVal b -> (x * 16 + y) : go rest
      w : rest -> w : go rest
      [] -> []

hexVal :: Word8 -> Maybe Word8
hexVal w
  | isDigitW w = Just (w - 48)
  | w >= 65 && w <= 70 = Just (w - 55)
  | w >= 97 && w <= 102 = Just (w - 87)
  | otherwise = Nothing

-- | A literal string after its @(@.
literal :: ByteString -> R (ByteString, ByteString)
literal = go (0 :: Int) mempty
  where
    special w = w == 40 || w == 41 || w == 92 || w == 13
    go depth acc t =
      let (plain, rest) = BS.break special t
          acc' = acc <> B.byteString plain
       in case BS.uncons rest of
            Nothing -> bad "文字列"
            Just (41, r)
              | depth == 0 -> Right (BL.toStrict (B.toLazyByteString acc'), r)
              | otherwise -> go (depth - 1) (acc' <> B.word8 41) r
            Just (40, r) -> go (depth + 1) (acc' <> B.word8 40) r
            Just (13, r) -> go depth (acc' <> B.word8 10) (if BS.take 1 r == "\n" then BS.drop 1 r else r)
            Just (_, r) -> case BS.uncons r of
              Nothing -> bad "文字列"
              Just (e, r')
                | e == 110 -> go depth (acc' <> B.word8 10) r'
                | e == 114 -> go depth (acc' <> B.word8 13) r'
                | e == 116 -> go depth (acc' <> B.word8 9) r'
                | e == 98 -> go depth (acc' <> B.word8 8) r'
                | e == 102 -> go depth (acc' <> B.word8 12) r'
                | e == 13 -> go depth acc' (if BS.take 1 r' == "\n" then BS.drop 1 r' else r')
                | e == 10 -> go depth acc' r'
                | e >= 48 && e <= 55 ->
                    -- the rest is dropped, not joined again, so that many escapes take linear time
                    let oct = BS.takeWhile (\x -> x >= 48 && x <= 55) (BS.take 3 r)
                        v = BS.foldl' (\a x -> a * 8 + fromIntegral (x - 48)) (0 :: Int) oct
                     in go depth (acc' <> B.word8 (fromIntegral (v `mod` 256))) (BS.drop (BS.length oct) r)
                | otherwise -> go depth (acc' <> B.word8 e) r'

-- | A hexadecimal string after its @<@.
hexString :: ByteString -> R (ByteString, ByteString)
hexString t =
  let (body, rest) = BS.break (== 62) t
      digits = BS.filter (not . isWs) body
   in case (BS.uncons rest, traverse hexVal (BS.unpack digits)) of
        (Just (_, rest'), Just vs) -> Right (BS.pack (pairs vs), rest')
        _ -> bad "文字列"
  where
    pairs = \case
      a : b : r -> a * 16 + b : pairs r
      [a] -> [a * 16]
      [] -> []

-- ------------------------------------------------------------------ the file

-- | Where an object is: at an offset in the file, or in the object stream of a number.
data Entry = InFile !Int | InStream !ObjNum | FreeEntry

{- | One section of the cross-reference: a table, or a stream whose rows
are looked up where they are, so that a stream of many rows costs no more
than its bytes (docs/adr ADR 0040).
-}
data Section
  = TableSection !(Map ObjNum Entry)
  | -- | the widths of the fields, the subsections by their first number (the number of entries and the row of the first), the rows
    StreamSection ![Int] !(Map ObjNum (Int, Int)) !ByteString

-- | The entry of an object in one section.
sectionEntry :: ObjNum -> Section -> Maybe Entry
sectionEntry n = \case
  TableSection m -> Map.lookup n m
  StreamSection ws subs rows -> do
    (start, (count, firstRow)) <- Map.lookupLE n subs
    -- n - start is below count, an Int, before it is made one
    guard (n < start + fromIntegral count)
    let width = sum ws
        row = firstRow + fromIntegral (n - start)
    guard (width > 0 && (row + 1) * width <= BS.length rows)
    rowEntry ws (BS.take width (BS.drop (row * width) rows))

{- | The entry of a row of a cross-reference stream; a field of up to 8
bytes is an 'Int64' on every target (docs/adr ADR 0247).
-}
rowEntry :: [Int] -> ByteString -> Maybe Entry
rowEntry ws b =
  let field i =
        let w = ws !! i
            off = sum (take i ws)
         in BS.foldl' (\acc x -> acc `shiftL` 8 .|. fromIntegral x) (0 :: Int64) (BS.take w (BS.drop off b))
      t = case ws of
        0 : _ -> 1
        _ -> field 0
   in case t of
        0 -> Just FreeEntry
        1 -> Just (InFile (fromIntegral (field 1)))
        2 -> Just (InStream (field 1))
        _ -> Nothing

-- | A PDF as read: its bytes and its cross-reference, the newest section first.
data Doc = Doc
  { docBytes :: !ByteString,
    docXref :: ![Section]
  }

-- | The object @n@, or null when the cross-reference does not have it.
fetch :: Doc -> ObjNum -> M V
fetch d = fetchAt d 0

fetchAt :: Doc -> Int -> ObjNum -> M V
fetchAt d depth n = case asum (map (sectionEntry n) (docXref d)) of
  Just (InFile off) ->
    getsM (Map.lookup n . stObjects) >>= \case
      Just v -> pure v
      Nothing -> do
        v <- objectAt d depth (Just n) off
        modifyM (\st -> st {stObjects = Map.insert n v (stObjects st)})
        pure v
  Just (InStream s) -> Map.findWithDefault VNull n <$> objectStream d depth s
  _ -> pure VNull

-- | A value with a reference followed.
resolve :: Doc -> V -> M V
resolve d = \case
  VRef n -> fetch d n
  v -> pure v

{- | The indirect object at an offset: @n g obj@, its value and, for a
stream, its data. With @Just n@ the number must be @n@.
-}
objectAt :: Doc -> Int -> Maybe ObjNum -> Int -> M V
objectAt d depth want off = do
  let bytes = docBytes d
      where' = "オブジェクト " <> maybe (tshow off) tshow want
  when (off < 0 || off >= BS.length bytes) (badM where')
  r <- attempt $ do
    (num, v, s5) <- liftR $ do
      (num, s1) <- uint (BS.drop off bytes)
      (_, s2) <- uint s1 :: R (ObjNum, ByteString)
      s3 <- keyword "obj" s2
      when (maybe False (/= num) want) (bad where')
      (v, s4) <- parseObj 0 s3
      Right (num, v, skipWs s4)
    if "stream" `BS.isPrefixOf` s5
      then case v of
        VDict dict -> do
          when (isJust (lookup "F" dict)) (badM externalFileStream)
          let s6 = dropEol (BS.drop 6 s5)
          len <- streamLength d depth num dict
          when (len > BS.length s6) (badM "ストリームの長さ")
          let (body, after) = BS.splitAt len s6
          unless ("endstream" `BS.isPrefixOf` skipWs after) (badM "ストリームの長さ")
          pure (VStream dict body)
        _ -> badM where'
      else pure v
  -- an external-file stream keeps its reason: PDF/X-4 6.7 forbids it (golem-pdf ADR 0017)
  either (\e -> if e == Malformed externalFileStream then liftR (Left e) else badM where') pure r
  where
    dropEol t
      | "\r\n" `BS.isPrefixOf` t = BS.drop 2 t
      | "\n" `BS.isPrefixOf` t || "\r" `BS.isPrefixOf` t = BS.drop 1 t
      | otherwise = t

-- | The Length of a stream, which may be an indirect object.
streamLength :: Doc -> Int -> ObjNum -> Dict -> M Int
streamLength d depth self dict = case lookup "Length" dict of
  Just (VInt l) | l >= 0 && l <= fromIntegral maxStreamBytes * 4 -> pure (fromInteger l)
  Just (VRef m)
    | depth < 4 && m /= self ->
        fetchAt d (depth + 1) m >>= \case
          VInt l | l >= 0 && l <= fromIntegral maxStreamBytes * 4 -> pure (fromInteger l)
          _ -> badM "ストリームの長さ"
  _ -> badM "ストリームの長さ"

{- | The objects of an object stream, by number, read once (docs/adr ADR
0040). An object stream whose Filter or DecodeParms is in itself, or in
another object stream that needs it, cannot be decoded and is refused. An
object at an offset that several pairs name is parsed once.
-}
objectStream :: Doc -> Int -> ObjNum -> M (Map ObjNum V)
objectStream d depth s =
  getsM (Map.lookup s . stObjStreams) >>= \case
    Just objs -> pure objs
    Nothing -> do
      reading <- getsM (Set.member s . stReading)
      when reading (badM "オブジェクトのストリーム")
      modifyM (\st -> st {stReading = Set.insert s (stReading st)})
      objs <- readStream
      modifyM (\st -> st {stObjStreams = Map.insert s objs (stObjStreams st), stReading = Set.delete s (stReading st)})
      pure objs
  where
    readStream = case asum (map (sectionEntry s) (docXref d)) of
      Just (InFile off) ->
        objectAt d depth (Just s) off >>= \case
          VStream dict body -> do
            decoded <- decodeStream d dict body
            let int k = case lookup k dict of
                  Just (VInt x) | x >= 0 && x <= 10000000 -> Right (fromInteger x)
                  _ -> bad "オブジェクトのストリーム"
            liftR $ do
              n <- int "N"
              firstOff <- int "First"
              let header = BS.take firstOff decoded
              pairs <- readPairs n header
              byOffset <- Map.fromList <$> traverse (\o -> (o,) . fst <$> parseObj 0 (BS.drop (firstOff + o) decoded)) (Set.toList (Set.fromList (map snd pairs)))
              pure (Map.fromList [(num, v) | (num, o) <- pairs, Just v <- [Map.lookup o byOffset]])
          _ -> badM "オブジェクトのストリーム"
      _ -> badM "オブジェクトのストリーム"
    readPairs :: Int -> ByteString -> R [(ObjNum, Int)]
    readPairs 0 _ = Right []
    readPairs k t = do
      (a, t1) <- uint t
      (b, t2) <- uint t1
      ((a, b) :) <$> readPairs (k - 1) t2

-- ------------------------------------------------------------------ the cross-reference

{- | The cross-reference, the newest section first, and the trailer, from
the last @startxref@. A revision or an @/XRefStm@ already read is not read
again (docs/adr ADR 0040).
-}
readXref :: ByteString -> M ([Section], Dict)
readXref bytes = do
  let tailBytes = BS.drop (BS.length bytes - 2048) bytes
      (_, at) = lastOccurrence "startxref" tailBytes
  when (BS.null at) (badM "startxref")
  (off, _) <- liftR (either (const (bad "startxref")) Right (uint (BS.drop 9 at)))
  when (off >= BS.length bytes) (badM "startxref")
  chain Set.empty 0 0 off
  where
    len = BS.length bytes
    offset o = if o >= 0 && o < toInteger len then pure (fromInteger o) else badM "相互参照"
    counted t = if t > maxXrefEntries then liftR (Left TooManyXrefEntries) else pure t
    chain seen depth total off
      | depth > maxRevisions = badM tooManyRevisions
      | off < 0 || off >= len = badM "相互参照"
      | Set.member off seen = pure ([], [])
      | otherwise = do
          (sec, trailer, n) <- section total off
          total1 <- counted (total + n)
          let seen1 = Set.insert off seen
          (stm, seen2, total2) <- case lookup "XRefStm" trailer of
            Just (VInt o) -> do
              o' <- offset o
              if Set.member o' seen1
                then pure ([], seen1, total1)
                else do
                  (s, _, m) <- streamSection o'
                  t <- counted (total1 + m)
                  pure ([s], Set.insert o' seen1, t)
            _ -> pure ([], seen1, total1)
          (older, olderTrailer) <- case lookup "Prev" trailer of
            Just (VInt p) -> offset p >>= chain seen2 (depth + 1) total2
            _ -> pure ([], [])
          pure (sec : stm <> older, trailer <> [kv | kv@(k, _) <- olderTrailer, k `notElem` map fst trailer, k `notElem` ["Prev", "XRefStm"]])
    section total off =
      let s = skipWs (BS.drop off bytes)
       in if "xref" `BS.isPrefixOf` s then liftR (table total (BS.drop 4 s)) else streamSection off
    table total0 = go total0 0 Map.empty
      where
        go total n acc t0 =
          let t = skipWs t0
           in if "trailer" `BS.isPrefixOf` t
                then
                  parseObj 0 (BS.drop 7 t) >>= \case
                    (VDict dict, _) -> Right (TableSection acc, dict, n)
                    _ -> bad "トレーラー"
                else do
                  (start, t1) <- uint t
                  (count64, t2) <- uint t1 :: R (ObjNum, ByteString)
                  when (count64 > fromIntegral (BS.length t2 `div` 18 + 1)) (bad "相互参照")
                  when (fromIntegral total + count64 > fromIntegral maxXrefEntries) (Left TooManyXrefEntries)
                  -- at most maxXrefEntries, an Int on every target
                  let count = fromIntegral count64
                  (acc', t3) <- entries start count acc t2
                  go (total + count) (n + count) acc' t3
        entries _ 0 acc t = Right (acc, t)
        entries n k acc t = do
          (o, t1) <- uint t
          (_, t2) <- uint t1 :: R (Int, ByteString)
          case BS.uncons (skipWs t2) of
            Just (110, r) -> entries (n + 1 :: ObjNum) (k - 1 :: Int) (Map.insertWith (\_ old -> old) n (InFile o) acc) r
            Just (102, r) -> entries (n + 1) (k - 1) (Map.insertWith (\_ old -> old) n FreeEntry acc) r
            _ -> bad "相互参照"
    streamSection off = do
      let probe = Doc bytes []
      v <- objectAt probe 0 Nothing off
      case v of
        VStream dict body | lookup "Type" dict == Just (VName "XRef") -> do
          decoded <- decodeWith (filtersDirect dict) body
          liftR $ do
            ws <- case lookup "W" dict of
              Just (VArr xs) | length xs == 3, all smallInt xs -> Right [fromInteger i | VInt i <- xs]
              _ -> bad "相互参照"
            size <- case lookup "Size" dict of
              Just (VInt sz) | sz >= 0 && sz <= toInteger maxXrefEntries + 1 -> Right (fromInteger sz)
              _ -> bad "相互参照"
            index <- case lookup "Index" dict of
              Nothing -> Right [(0, size)]
              Just (VArr xs) | all isInt xs, even (length xs) -> Right [(fromInteger a, fromInteger b) | (a, b) <- pairsOf [i | VInt i <- xs]]
              _ -> bad "相互参照"
            subs <- subsections index
            let width = sum ws
                rows = if width <= 0 then 0 else BS.length decoded `div` width
            Right (StreamSection ws subs decoded, dict, min rows (sum (map snd index)))
        _ -> badM "相互参照"
    smallInt = \case
      VInt i -> i >= 0 && i <= 8
      _ -> False
    isInt = \case
      VInt i -> i >= 0 && i <= 100000000
      _ -> False
    pairsOf = \case
      a : b : r -> (a, b) : pairsOf r
      _ -> []

{- | The subsections of a cross-reference stream by their first number,
each with the number of its entries and the row of its first. ISO
32000-1 7.5.8.2 has them sorted and not overlapping; others are refused.
-}
subsections :: [(ObjNum, Int)] -> R (Map ObjNum (Int, Int))
subsections = go 0 0 Map.empty
  where
    go _ _ acc [] = Right acc
    go row end acc ((start, count) : rest)
      | start < end = bad "相互参照"
      | count == 0 = go row end acc rest
      | otherwise = go (row + count) (start + fromIntegral count) (Map.insert start (count, row) acc) rest

-- | The last occurrence of a needle: what is before it, and it with what follows.
lastOccurrence :: ByteString -> ByteString -> (ByteString, ByteString)
lastOccurrence needle hay = go 0 Nothing
  where
    go from found =
      let (_, at) = BS.breakSubstring needle (BS.drop from hay)
       in if BS.null at
            then maybe (hay, "") (`BS.splitAt` hay) found
            else let i = BS.length hay - BS.length at in go (i + 1) (Just i)

{- | Read the objects without running figure-import normalization.
Keep stream filters, content, external references, and the original
object numbers for inspection (golem-pdf ADR 0016).
-}
readInspectionObjects :: ByteString -> Either ImportError (IntMap.IntMap Obj, Obj)
readInspectionObjects bytes = do
  ((_, trailer, active), _) <- runM (activeObjects bytes) (St maxDecodedBytes Map.empty Map.empty Map.empty Set.empty)
  pure (IntMap.fromDistinctAscList [(fromIntegral k, inspectionObject v) | (k, v) <- active], inspectionObject (VDict trailer))

-- | Every object in use by its number, in ascending order, with the trailer.
activeObjects :: ByteString -> M (Doc, Dict, [(ObjNum, V)])
activeObjects bytes = do
  _ <- liftR (readHeaderVersion bytes)
  (xref, trailer) <- readXref bytes
  let doc = Doc bytes xref
      numbers = Set.toAscList (Set.fromList (concatMap sectionNumbers xref))
      present k = case asum (map (sectionEntry k) xref) of
        Just InFile {} -> True
        Just InStream {} -> True
        _ -> False
  let active = filter present numbers
  when (any (\k -> k <= 0 || toInteger k > toInteger (maxBound :: Int)) active) (badM "PDF オブジェクト番号")
  (doc,trailer,) <$> traverse (\k -> (k,) <$> fetch doc k) active
  where
    sectionNumbers (TableSection entries) = Map.keys entries
    sectionNumbers (StreamSection _ subs _) =
      [start + fromIntegral offset | (start, (count, _)) <- Map.toAscList subs, offset <- [0 .. count - 1]]

-- | Interpret an operand without applying figure-import substitutions.
contentOperand :: ByteString -> Maybe Obj
contentOperand raw = case parseObj 0 raw of
  Right (v, rest) | BS.null (skipWs rest) -> Just (inspectionObject v)
  _ -> Nothing

inspectionObject :: V -> Obj
inspectionObject = \case
  VNull -> ONull
  VBool b -> OBool b
  VInt n -> OInt n
  VReal n -> OReal (TE.decodeLatin1 n)
  VStr b -> OStr b
  VName n -> OName (nameText n)
  VArr xs -> OArr (map inspectionObject xs)
  VDict kv -> ODict (values kv)
  VRef k -> ORef (if k > 0 && toInteger k <= toInteger (maxBound :: Int) then fromIntegral k else 0)
  VStream kv bytes -> OStream (values kv) bytes
  where
    values = map (bimap nameText inspectionObject)

-- ------------------------------------------------------------------ decoding

{- | Decode a stream whose Filter and DecodeParms have been resolved by
the caller. Return the bytes and the cumulative cost of all decoding
stages, so recoloring shares the import budget (root ADR 0040, root ADR
0403). References and nested streams in these two fields are refused.
-}
decodeImportedStream :: Int -> [(Text, ObjOf ObjNum)] -> ByteString -> Either ImportError (ByteString, Int)
decodeImportedStream remaining fields body
  | remaining < 0 = bad tooLarge
  | otherwise = do
      dict <- traverse (\(key, value) -> (TE.encodeUtf8 key,) <$> direct 0 value) [(key, value) | (key, value) <- fields, key `elem` ["Filter", "DecodeParms"]]
      names <- case lookup "Filter" dict of
        Nothing -> Right []
        Just VNull -> Right []
        Just (VName name) -> Right [name]
        Just (VArr values) -> traverse filterName values
        _ -> bad "フィルター"
      parms <- case lookup "DecodeParms" dict of
        Nothing -> Right []
        Just VNull -> Right []
        Just (VDict values) -> Right [values]
        Just (VArr values) -> traverse parameters values
        _ -> bad "フィルターのパラメーター"
      let available = min maxDecodedBytes remaining
      (out, state) <- runM (decodeWith (zip names (parms <> repeat [])) body) (St available Map.empty Map.empty Map.empty Set.empty)
      when (BS.length out > available) (bad tooLarge)
      pure (out, available - stLeft state)
  where
    filterName (VName name) = Right name
    filterName _ = bad "フィルター"
    parameters VNull = Right []
    parameters (VDict values) = Right values
    parameters _ = bad "フィルターのパラメーター"
    direct :: Int -> ObjOf ObjNum -> R V
    direct depth _ | depth > maxNesting = bad "フィルターの辞書が深すぎます"
    direct depth inputObj = case inputObj of
      ODict values -> VDict <$> traverse (\(key, value) -> (TE.encodeUtf8 key,) <$> direct (depth + 1) value) values
      OArr values -> VArr <$> traverse (direct (depth + 1)) values
      OName name -> Right (VName (TE.encodeUtf8 name))
      OInt value -> Right (VInt value)
      OReal value -> Right (VReal (TE.encodeUtf8 value))
      OStr value -> Right (VStr value)
      OHex value -> Right (VStr value)
      OBool value -> Right (VBool value)
      ONull -> Right VNull
      ORef {} -> bad "フィルターの参照が解決されていません"
      OStream {} -> bad "フィルターにストリームがあります"

-- | The filters of a stream whose Filter and DecodeParms are direct.
filtersDirect :: Dict -> [(ByteString, Dict)]
filtersDirect dict = zip names (parms <> repeat [])
  where
    names = case lookup "Filter" dict of
      Just (VName n) -> [n]
      Just (VArr xs) -> [n | VName n <- xs]
      _ -> []
    parms = case lookup "DecodeParms" dict of
      Just (VDict p) -> [p]
      Just (VArr xs) -> map dictOf xs
      _ -> []

-- | The filters of a stream, with references followed.
filtersOf :: Doc -> Dict -> M [(ByteString, Dict)]
filtersOf d dict = do
  f <- maybe (pure VNull) (resolve d) (lookup "Filter" dict)
  p <- maybe (pure VNull) (resolve d) (lookup "DecodeParms" dict)
  names <- case f of
    VNull -> pure []
    VName n -> pure [n]
    VArr xs -> traverse (\x -> resolve d x >>= liftR . nameOf) xs
    _ -> badM "フィルター"
  parms <- case p of
    VDict pd -> pure [pd]
    VArr xs -> map dictOf <$> traverse (resolve d) xs
    _ -> pure []
  pure (zip names (parms <> repeat []))
  where
    nameOf = \case
      VName n -> Right n
      _ -> bad "フィルター"

decodeStream :: Doc -> Dict -> ByteString -> M ByteString
decodeStream d dict body = filtersOf d dict >>= \fs -> decodeWith fs body

-- | The data of the stream that is the object @k@, decoded once (docs/adr ADR 0040).
decodedObject :: Doc -> ObjNum -> Dict -> ByteString -> M ByteString
decodedObject d k dict body =
  getsM (Map.lookup k . stDecoded) >>= \case
    Just out -> pure out
    Nothing -> do
      out <- decodeStream d dict body
      modifyM (\st -> st {stDecoded = Map.insert k out (stDecoded st)})
      pure out

-- | The filters Golem decodes (ADR 0008).
decodable :: [ByteString]
decodable = ["FlateDecode", "ASCIIHexDecode", "ASCII85Decode"]

-- | The filters copied as they are, in image streams only.
imageOnly :: [ByteString]
imageOnly = ["DCTDecode", "CCITTFaxDecode", "RunLengthDecode"]

{- | The filters applied in turn. What each stage gives is counted against
the budget, and no stage gives more than the budget has left (docs/adr ADR
0040).
-}
decodeWith :: [(ByteString, Dict)] -> ByteString -> M ByteString
decodeWith fs b0 = foldM step b0 fs
  where
    step b (name, parms) = case name of
      "FlateDecode" -> do
        inflated <- stage (\limit -> either (const (bad "Flate のストリーム")) Right (inflateUpTo (limit + 1) b))
        liftR (predict parms inflated) >>= maybe (pure inflated) (stage . const . Right)
      "ASCIIHexDecode" -> stage (asciiHex b)
      "ASCII85Decode" -> stage (ascii85 b)
      other -> liftR (Left (UnsupportedFilter (TE.decodeLatin1 other)))
    stage f = do
      limit <- budget
      out <- liftR (f limit)
      when (BS.length out > limit) (badM tooLarge)
      spend (BS.length out)
      pure out

{- | The predictor of Flate: none (Nothing), TIFF 2 (8 bits) or the PNG
filters. Colors is 1 to 32, BitsPerComponent 1, 2, 4, 8 or 16 and Columns
1 or more (docs/adr ADR 0040).
-}
predict :: Dict -> ByteString -> R (Maybe ByteString)
predict parms b
  | predictor == 1 = Right Nothing
  | otherwise = do
      colors <- param "Colors" 1 (\x -> x >= 1 && x <= 32)
      bpc <- param "BitsPerComponent" 8 (`elem` [1, 2, 4, 8, 16])
      columns <- param "Columns" 1 (>= 1)
      -- in Integer, and no longer than the data, so that it cannot overflow
      let rowBytes = fromInteger (min (toInteger (BS.length b) + 1) ((columns * colors * bpc + 7) `div` 8))
          bpp = fromInteger (max 1 ((colors * bpc) `div` 8))
      if
        | predictor == 2 && bpc == 8 -> Right (Just (BS.concat (map (tiffRow bpp) (chunks rowBytes b))))
        | predictor >= 10 ->
            let h = BS.length b `div` (rowBytes + 1)
             in either (const (bad "予測子")) (Right . Just) (unfilterPng bpp rowBytes h (BS.take (h * (rowBytes + 1)) b))
        | otherwise -> Left (UnsupportedFilter "FlateDecode")
  where
    predictor = case lookup "Predictor" parms of
      Just (VInt x) | x >= 0 && x <= 65536 -> x
      _ -> 1
    param k def ok = case lookup k parms of
      Nothing -> Right def
      Just (VInt x) | ok x -> Right (x :: Integer)
      _ -> bad "予測子"
    chunks n s = if n <= 0 || BS.null s then [] else BS.take n s : chunks n (BS.drop n s)

{- | A row of the TIFF predictor: each byte plus the decoded one a pixel
before it. The bytes of the last pixel are kept in a queue, so that a row
takes time in proportion to its length (docs/adr ADR 0040).
-}
tiffRow :: Int -> ByteString -> ByteString
tiffRow bpp = snd . BS.mapAccumL step (replicate bpp 0, [])
  where
    step (front, back) w = case front of
      old : front' -> let v = w + old in ((front', v : back), v)
      [] -> case reverse back of
        old : front' -> let v = w + old in ((front', [v]), v)
        [] -> ((front, back), w)

{- | ASCIIHex, giving at most @limit@ bytes: the digits are counted first,
up to where they pass the limit, and only then decoded.
-}
asciiHex :: ByteString -> Int -> R ByteString
asciiHex b limit = do
  digits <- count 0 0
  let n = (digits + 1) `div` 2
  if n > limit
    then bad tooLarge
    else Right (built n (decode 0 Nothing))
  where
    len = BS.length b
    at = BU.unsafeIndex b
    count !i !k
      | i >= len || at i == 62 = Right k
      | isWs (at i) = count (i + 1) k
      | isJust (hexVal (at i)) = if (k + 2) `div` 2 > limit then Right (k + 1) else count (i + 1) (k + 1)
      | otherwise = bad "ASCIIHex のストリーム"
    decode !i high
      | i >= len || at i == 62 = maybe mempty (\h -> B.word8 (h * 16)) high
      | otherwise = case hexVal (at i) of
          Nothing -> decode (i + 1) high
          Just x -> case high of
            Nothing -> decode (i + 1) (Just x)
            Just h -> B.word8 (h * 16 + x) <> decode (i + 1) Nothing

{- | ASCII85, giving at most @limit@ bytes: the stream is checked and its
size counted first, up to where it passes the limit, and only then
decoded. The value of a group is an 'Int64' on every target, so that a
group of up to 2^32 - 1 is taken in wasm32 too (docs/adr ADR 0247).
-}
ascii85 :: ByteString -> Int -> R ByteString
ascii85 b limit = do
  n <- check start 0 0 0
  if n > limit
    then bad tooLarge
    else Right (built n (decode start 0 0))
  where
    len = BS.length b
    at = BU.unsafeIndex b
    skip !i = if i < len && isWs (at i) then skip (i + 1) else i
    start =
      let i = skip 0
       in if i + 1 < len && at i == 60 && at (i + 1) == 126 then i + 2 else i
    -- the end: the input ends, or ~> (white space may come between)
    atEnd i = i >= len || at i == 126
    endOk i = i >= len || (let j = skip (i + 1) in j < len && at j == 62)
    -- i: where reading is (white space skipped), k: the characters of the group so far, v: its value, n: the bytes so far
    check :: Int -> Int -> Int64 -> Int -> R Int
    check !i0 !k !v !n
      | n > limit = Right n
      | atEnd i =
          if not (endOk i)
            then bad "ASCII85 のストリーム"
            else
              if
                | k == 0 -> Right n
                | k == 1 || padded k v > 0xFFFFFFFF -> bad "ASCII85 のストリーム"
                | otherwise -> Right (n + k - 1)
      | w == 122 && k == 0 = check (i + 1) 0 0 (n + 4)
      | w >= 33 && w <= 117 =
          let v' = v * 85 + fromIntegral (w - 33)
           in if
                | k + 1 < 5 -> check (i + 1) (k + 1) v' n
                | v' > 0xFFFFFFFF -> bad "ASCII85 のストリーム"
                | otherwise -> check (i + 1) 0 0 (n + 4)
      | otherwise = bad "ASCII85 のストリーム"
      where
        i = skip i0
        w = at i
    padded :: Int -> Int64 -> Int64
    padded k v = iterate (\x -> x * 85 + 84) v !! (5 - k)
    decode :: Int -> Int -> Int64 -> B.Builder
    decode !i0 !k !v
      | atEnd i = if k == 0 then mempty else bytes (k - 1) (padded k v)
      | w == 122 = B.word32BE 0 <> decode (i + 1) 0 0
      | k + 1 < 5 = decode (i + 1) (k + 1) (v * 85 + fromIntegral (w - 33))
      | otherwise = bytes 4 (v * 85 + fromIntegral (w - 33)) <> decode (i + 1) 0 0
      where
        i = skip i0
        w = at i
    bytes :: Int -> Int64 -> B.Builder
    bytes m x = mconcat [B.word8 (fromIntegral ((x `shiftR` (8 * (3 - j))) .&. 0xFF)) | j <- [0 .. m - 1]]

-- | The bytes of a builder known to give @n@ bytes, written into one buffer of that size.
built :: Int -> B.Builder -> ByteString
built n bld
  | n <= 0 = BS.empty
  | otherwise = BL.toStrict (BE.toLazyByteStringWith (BE.untrimmedStrategy n BE.smallChunkSize) BL.empty bld)

-- ------------------------------------------------------------------ the page

-- | What a page inherits from the page tree.
data Inherited = Inherited
  { inResources :: !(Maybe V),
    inMediaBox :: !(Maybe V),
    inCropBox :: !(Maybe V),
    inRotate :: !(Maybe V)
  }

{- | The page @n@ (from 1) of the tree with what it inherits, or, when the
tree has fewer pages, their number. Every node is visited once: a node
named twice is refused, since a node has one Parent (ISO 32000-1 7.7.3).
The walk ends at the page (docs/adr ADR 0040).
-}
pageAt :: Doc -> Int -> V -> M (Either Int (Dict, Inherited))
pageAt d n root = either (Left . snd) Right <$> walk (Set.empty :: Set ObjNum, 0) (0 :: Int) (Inherited Nothing Nothing Nothing Nothing) root
  where
    walk (seen, count) depth inh v
      | depth > 64 = badM "ページの木"
      | otherwise = do
          (key, node) <- case v of
            VRef k
              | Set.member k seen -> badM "ページの木"
              | otherwise -> (Just k,) <$> fetch d k
            _ -> pure (Nothing, v)
          dict <- case node of
            VDict x -> pure x
            _ -> badM "ページの木"
          let seen' = maybe seen (`Set.insert` seen) key
              pick k f = lookup k dict <|> f inh
              inh' = Inherited (pick "Resources" inResources) (pick "MediaBox" inMediaBox) (pick "CropBox" inCropBox) (pick "Rotate" inRotate)
              kids st = \case
                [] -> pure (Left st)
                k : ks -> walk st (depth + 1) inh' k >>= either (`kids` ks) (pure . Right)
          if lookup "Type" dict == Just (VName "Page")
            then pure (if count + 1 == n then Right (dict, inh') else Left (seen', count + 1))
            else case lookup "Kids" dict of
              Nothing -> pure (Left (seen', count))
              -- an array of Kids named by reference is visited once, as a node is
              Just kv -> do
                seen'' <- case kv of
                  VRef k
                    | Set.member k seen' -> badM "ページの木"
                    | otherwise -> pure (Set.insert k seen')
                  _ -> pure seen'
                resolve d kv >>= \case
                  VArr xs -> kids (seen'', count) xs
                  _ -> badM "ページの木"

numberOf :: V -> Maybe Rational
numberOf = \case
  VInt i -> Just (fromInteger i)
  VReal t ->
    let (sign, digits) = case BS.uncons t of
          Just (45, r) -> (-1, r)
          Just (43, r) -> (1, r)
          _ -> (1, t)
        (a, b) = BS.break (== 46) digits
        f = BS.drop 1 b
     in Just (sign * (fromInteger (digitsValue a) + fromInteger (digitsValue f) % (10 ^ BS.length f)))
  _ -> Nothing

-- | A rectangle as lower left and upper right.
type Box = (Rational, Rational, Rational, Rational)

boxOf :: Doc -> V -> M Box
boxOf d v =
  resolve d v >>= \case
    VArr xs | length xs == 4 -> do
      ns <- traverse (\x -> resolve d x >>= maybe (badM "ページの大きさ") pure . numberOf) xs
      case ns of
        [a, b, c, e] -> pure (min a c, min b e, max a c, max b e)
        _ -> badM "ページの大きさ"
    _ -> badM "ページの大きさ"

-- ------------------------------------------------------------------ spot colours

{- | The spot colours a PDF defines (root ADR 0799): the alternate colour
space and the tint transform of each Separation by its colorant, and its
DeviceN colour spaces, with every reference followed.
-}
data SpotDefinitions = SpotDefinitions !(Map ByteString [V]) ![V]

{- | What a page is read for: a figure takes no spot colour, and a page that
replaces one of a finished PDF only those that PDF defines alike (root ADR
0799).
-}
data PageUse = FigureUse | ReplacementUse !SpotDefinitions

{- | What becomes of DeviceRGB: the sRGB colour space in a figure; in a page
that replaces another it stays, since the DefaultRGB of the resources or the
output intent says what it is (root ADR 0799).
-}
data DeviceRgb = RgbToSrgb | RgbKept
  deriving stock (Eq)

deviceRgbOf :: PageUse -> DeviceRgb
deviceRgbOf = \case
  FigureUse -> RgbToSrgb
  ReplacementUse _ -> RgbKept

spotDefinitions :: ByteString -> Either ImportError SpotDefinitions
spotDefinitions bytes = fst <$> runM go (St maxDecodedBytes Map.empty Map.empty Map.empty Set.empty)
  where
    go = do
      (doc, _, active) <- activeObjects bytes
      arrays <- concat <$> traverse (spotArrays doc . snd) active
      separations <- traverse (separation doc) [(n, rest) | VName "Separation" : n : rest <- arrays]
      deviceNs <- traverse (expanded doc . VArr . take 3) [rest | VName "DeviceN" : rest <- arrays]
      pure (SpotDefinitions (nub <$> Map.fromListWith (<>) (concat separations)) (nub deviceNs))
    separation doc (n, rest) =
      resolve doc n >>= \case
        VName c | isPlateName c -> (\v -> [(c, [v])]) <$> expanded doc (VArr (take 2 rest))
        _ -> pure []

{- | The Separation and DeviceN colour spaces in a value, not following
references but that of the family, which is given as its name.
-}
spotArrays :: Doc -> V -> M [[V]]
spotArrays d v = concat <$> traverse spot [xs | VArr xs <- valuesIn v]
  where
    spot = \case
      VName family : rest | isSpotFamily family -> pure [VName family : rest]
      VRef k : rest ->
        attempt (fetch d k) >>= \case
          Right (VName family) | isSpotFamily family -> pure [VName family : rest]
          _ -> pure []
      _ -> pure []

isSpotFamily :: ByteString -> Bool
isSpotFamily s = s == "Separation" || s == "DeviceN"

{- | Whether a colorant is a spot colour: All and None are no plate, and the
process colorants no plate of their own, as 'Golem.Pdf.Paint.spotColorants'
takes them.
-}
isPlateName :: ByteString -> Bool
isPlateName = (`notElem` ["All", "None", "Cyan", "Magenta", "Yellow", "Black"])

{- | A value to compare: references followed, streams decoded, numbers as
fractions and dictionaries sorted. The nesting and the number of values
are bounded.
-}
expanded :: Doc -> V -> M V
expanded d v0 = fst <$> go 0 (100000 :: Int) v0
  where
    go :: Int -> Int -> V -> M (V, Int)
    go depth left v
      | depth > maxNesting || left <= 0 = badM tooDeep
      | otherwise = case v of
          VRef k ->
            fetch d k >>= \case
              VStream dict body -> do
                decoded <- decodedObject d k dict body
                (entries, left') <- dictionary depth (left - 1) (filter ((`notElem` ["Length", "Filter", "DecodeParms", "DL"]) . fst) dict)
                pure (VStream entries decoded, left')
              o -> go (depth + 1) (left - 1) o
          VArr xs -> first VArr <$> list depth (left - 1) xs
          VDict kv -> first VDict <$> dictionary depth (left - 1) kv
          VReal _ | Just q <- numberOf v -> pure (if denominator q == 1 then VInt (numerator q) else VReal (TE.encodeUtf8 (tshow q)), left - 1)
          _ -> pure (v, left - 1)
    list depth left = \case
      [] -> pure ([], left)
      x : xs -> do
        (y, left') <- go (depth + 1) left x
        first (y :) <$> list depth left' xs
    dictionary depth left kv = do
      let sorted = sortOn fst [e | e@(_, x) <- kv, x /= VNull]
      (vs, left') <- list depth left (map snd sorted)
      pure (zip (map fst sorted) vs, left')

{- | A Separation is taken when the PDF has one of the same colorant with
the same alternate colour space and tint transform. A DeviceN is taken when
it is one of that PDF, or when its spot colorants are all known and its
Colorants give a Separation for each of them, which is compared as such.
-}
checkSpot :: Doc -> SpotDefinitions -> [V] -> M ()
checkSpot d (SpotDefinitions separations deviceNs) = \case
  VName "Separation" : n : rest ->
    resolve d n >>= \case
      VName c
        | not (isPlateName c) -> pure ()
        | otherwise -> do
            definitions <- known c
            v <- expanded d (VArr (take 2 rest))
            unless (v `elem` definitions) (refuse SpotDiffers c)
      _ -> badM "色空間"
  VName "DeviceN" : names : rest -> do
    colorants <-
      resolve d names >>= \case
        VArr ns -> traverse (resolve d) ns
        _ -> badM "色空間"
    let plates = [c | VName c <- colorants, isPlateName c]
    v <- expanded d (VArr (names : take 2 rest))
    unless (v `elem` deviceNs) $ do
      mapM_ known plates
      attributes <- maybe (pure VNull) (resolve d) (listToMaybe (drop 2 rest))
      given <- maybe (pure VNull) (resolve d) (look "Colorants" attributes)
      mapM_ (\c -> maybe (refuse SpotDiffers c) (own c) (look c given)) plates
  _ -> pure ()
  where
    refuse e c = liftR (Left (e (TE.decodeUtf8Lenient c)))
    known c = maybe (refuse SpotNotDefined c) pure (Map.lookup c separations)
    own c v =
      resolve d v >>= \case
        VArr (VName "Separation" : n : _) -> resolve d n >>= \n' -> unless (n' == VName c) (refuse SpotDiffers c)
        _ -> refuse SpotDiffers c

-- ------------------------------------------------------------------ importing

{- | The page @n@ (from 1) of a PDF, as a Form XObject can be written from
it (golem-pdf ADR 0008).
-}
importPage :: Int -> ByteString -> Either ImportError ImportedPage
importPage = importPageFor FigureUse

-- | 'importPage' for a figure or for a page that replaces another (root ADR 0799).
importPageFor :: PageUse -> Int -> ByteString -> Either ImportError ImportedPage
importPageFor use n bytes = do
  (page, state) <- runM (importM use n bytes) (St maxDecodedBytes Map.empty Map.empty Map.empty Set.empty)
  pure page {ipDecodedBytes = maxDecodedBytes - stLeft state}

{- | The names of the fonts of a page placed, each once and sorted (root ADR
0895): every font that its resources reach, as it is copied with them. A
composite font is counted by its CIDFont, and a font without a name is
@(unnamed)@.
-}
importedFontNames :: ImportedPage -> [Text]
importedFontNames page = Set.toAscList (Set.fromList (concatMap fonts (ipResources page : maybe [] pure (ipGroup page) <> Map.elems objects)))
  where
    objects = Map.fromList (ipObjects page)
    fonts = \case
      ODict kv -> [name kv | isFont kv] <> concatMap (fonts . snd) kv
      OStream kv _ -> concatMap (fonts . snd) kv
      OArr xs -> concatMap fonts xs
      _ -> []
    isFont kv = case lookup "Subtype" kv of
      Just (OName kind) -> kind `elem` ["Type1", "MMType1", "TrueType", "CIDFontType0", "CIDFontType2", "Type3"] && maybe True (== OName "Font") (lookup "Type" kv)
      _ -> False
    name kv = case lookup "BaseFont" kv of
      Just (OName n) -> written n
      Just (ORef k) | Just (OName n) <- Map.lookup k objects -> written n
      _ -> unnamed
    written n
      | T.null n = unnamed
      | otherwise = let bytes = unescapeName (TE.encodeUtf8 n) in fromRight (TE.decodeLatin1 bytes) (TE.decodeUtf8' bytes)
    unnamed = "(unnamed)"

importM :: PageUse -> Int -> ByteString -> M ImportedPage
importM use n bytes = do
  headerVersion <- liftR (readHeaderVersion bytes)
  (xref, trailer) <- readXref bytes
  when (isJust (lookup "Encrypt" trailer)) (liftR (Left Encrypted))
  let doc = Doc bytes xref
  root <- maybe (badM "トレーラー") (resolve doc) (lookup "Root" trailer)
  catalogVersion <- case look "Version" root of
    Nothing -> pure headerVersion
    Just v ->
      attempt (resolve doc v) >>= \case
        Right (VName version) | supportedVersion version -> pure version
        _ -> pure headerVersion
  let effectiveVersion = max headerVersion catalogVersion
  pagesRoot <- maybe (badM "ページの木") pure (look "Pages" root)
  (page, inh) <- pageAt doc n pagesRoot >>= either (liftR . Left . NoSuchPage n) pure
  -- PDF 2.0 can set the output intent on a page (ISO 32000-2, 14.11.5).
  -- Placing the page as a form would discard that intent.
  -- A page that replaces another has its intent compared instead (root ADR 0799).
  case use of
    FigureUse ->
      when (effectiveVersion == "2.0" && maybe False (/= VNull) (lookup "OutputIntents" page)) $
        badM "ページ単位の OutputIntents は使えません"
    ReplacementUse _ -> pure ()
  userUnit <- maybe (pure Nothing) (fmap numberOf . resolve doc) (lookup "UserUnit" page)
  -- a page that replaces another is written with the UserUnit of that page, which is compared (root ADR 0799)
  case use of
    FigureUse -> when (maybe False (/= 1) userUnit) (liftR (Left UnsupportedUserUnit))
    ReplacementUse _ -> pure ()
  media <- maybe (badM "ページの大きさ") (boxOf doc) (inMediaBox inh)
  crop <- maybe (pure media) (boxOf doc) (inCropBox inh)
  let (mx0, my0, mx1, my1) = media
      (cx0, cy0, cx1, cy1) = crop
      box@(x0, y0, x1, y1) = (max mx0 cx0, max my0 cy0, min mx1 cx1, min my1 cy1)
  when (x1 <= x0 || y1 <= y0) (badM "ページの大きさ")
  rotate <-
    maybe (pure (VInt 0)) (resolve doc) (inRotate inh) >>= \case
      VInt r | r `mod` 90 == 0 -> pure (fromInteger (r `mod` 360))
      _ -> badM "Rotate"
  resources <- maybe (pure (VDict [])) (resolve doc) (inResources inh)
  group <- traverse (resolve doc) (lookup "Group" page)
  parts <- contentParts doc page
  -- the objects the resources and the group reach, each once
  objs <- collect doc (resources : maybe [] pure group)
  let roots = resources : maybe [] pure group
      values = roots <> [o | (_, o, _) <- objs]
  checkObjects use doc objs values
  -- every other stream decoded before the content is joined, so that the
  -- decoded total and the joined content are both checked before joining (Golem ADR 0359)
  rewritten <-
    Map.fromList
      <$> traverse
        (\(k, o) -> case o of VStream dict body -> (k,) <$> (decodedObject doc k dict body >>= liftR . rewriteContent rgb); _ -> badM "内容のストリーム")
        [(k, o) | (k, o, Content) <- objs]
  uses <- objectUses doc values
  -- the content streams decoded, checked and, for a figure, with DeviceRGB replaced; a stream named more than once is written once (docs/adr ADR 0051)
  -- but in a page that replaces another, where the BBox of a Form would cut what is drawn (root ADR 0799)
  shared <- case use of
    FigureUse -> reusedContent doc resources parts
    ReplacementUse _ -> pure Nothing
  (pageBytes, pageChanged, pageUses, inner) <- case shared of
    Just r -> pure r
    Nothing -> do
      joined <- liftR (joinContent (map snd parts))
      (b, ch, us) <- liftR (rewriteContent rgb joined)
      pure (b, ch, us, [])
  -- the key of an inner Form, -(k * 2^32 + n), holds a stream number k below 2^31 only (docs/adr ADR 0259)
  mapM_ (\(k, _) -> when (k > maxInnerFormStream) (liftR (Left (StreamNumberTooLarge k)))) inner
  let contentNeeds = pageChanged || any (\(_, c, _) -> c) (Map.elems rewritten)
      objectNeeds = rgb == RgbToSrgb && any hasDeviceRgb values
      withProfile = contentNeeds || objectNeeds
      keys = Set.fromList ([k | (k, _, _) <- objs] <> [0 | withProfile])
      marked = Set.fromList [r | v <- values, (k, VRef r) <- dictsEntries v, k == "Resources"]
      conv = convert rgb keys contentNeeds
      raw = Map.fromList [(k, o) | (k, o, _) <- objs]
      addSrgb' = addSrgb (\c -> conv (Map.findWithDefault VNull c raw))
      object (k, o, role) = (k,) $ case (o, role) of
        (VStream dict _, Content) ->
          let (body, _, _) = Map.findWithDefault (pageBytes, False, []) k rewritten
           in OStream (convDict rgb keys contentNeeds [kv | kv@(key, _) <- dict, key `notElem` ["Filter", "DecodeParms", "DL"]] <> [("Filter", OName "FlateDecode")]) (flate body)
        (VStream dict body, Plain) -> OStream (convDict rgb keys contentNeeds dict) body
        _
          | contentNeeds && Set.member k marked -> addSrgb' (conv o)
          | otherwise -> conv o
      profile = OStream [("N", OInt 3), ("Filter", OName "FlateDecode")] (flate srgbProfile)
      size = if rotate == 90 || rotate == 270 then (y1 - y0, x1 - x0) else (x1 - x0, y1 - y0)
      -- the resources of the page, which the inner Forms share (docs/adr ADR 0051)
      pageResources = (if contentNeeds then addSrgb' else id) (conv resources)
      -- the inner Forms are keyed by page too, since their resources are the page's
      innerForm body =
        OStream
          [ ("Type", OName "XObject"),
            ("Subtype", OName "Form"),
            ("BBox", OArr [OReal (showRationalDigits 6 v) | v <- [x0, y0, x1, y1]]),
            ("Matrix", OArr (map OInt [1, 0, 0, 1, 0, 0])),
            ("Resources", pageResources),
            ("Filter", OName "FlateDecode")
          ]
          (flate body)
      -- in ObjNum, so that the keys of two inner Forms differ in wasm32 too (docs/adr ADR 0247)
      innerKey k = negate (k * 4294967296 + fromIntegral n)
      calledForms = [(innerName k, ORef (innerKey k)) | (k, _) <- inner]
      withForms = \case
        ODict kv
          | not (null calledForms) ->
              let xobjects = case lookup "XObject" kv of
                    Just (ODict xs) -> xs
                    Just (ORef r) | ODict xs <- conv (Map.findWithDefault VNull r raw) -> xs
                    _ -> []
               in ODict (filter ((/= "XObject") . fst) kv <> [("XObject", ODict (xobjects <> calledForms))])
        other -> other
  pure
    ImportedPage
      { ipFile = sha256 bytes,
        ipPage = n,
        ipBox = box,
        ipRotate = rotate,
        ipSize = size,
        ipResources = withForms pageResources,
        ipGroup = conv <$> group,
        ipContent = pageBytes,
        ipObjects = map object objs <> [(innerKey k, innerForm body) | (k, body) <- inner] <> [(0, profile) | withProfile],
        ipColors = nub (pageUses <> concat [u | (_, _, u) <- Map.elems rewritten] <> uses),
        ipDecodedBytes = 0,
        ipBeforePlates = Nothing
      }
  where
    rgb = deviceRgbOf use

-- | @%PDF-1.0@ to @%PDF-1.7@ and @%PDF-2.0@.
readHeaderVersion :: ByteString -> R ByteString
readHeaderVersion b =
  let v = BS.take 3 (BS.drop 5 b)
   in if "%PDF-" `BS.isPrefixOf` b && supportedVersion v
        then Right v
        else bad "ヘッダー"

supportedVersion :: ByteString -> Bool
supportedVersion v = v `elem` ["1.0", "1.1", "1.2", "1.3", "1.4", "1.5", "1.6", "1.7", "2.0"]

{- | The streams of the content of a page, decoded, in order, with the
numbers of those that are objects. A stream named more than once is
decoded once (docs/adr ADR 0040).
-}
contentParts :: Doc -> Dict -> M [(Maybe ObjNum, ByteString)]
contentParts d page = case lookup "Contents" page of
  Nothing -> pure []
  Just v ->
    resolve d v >>= \case
      VArr xs -> traverse one xs
      _ -> pure <$> one v
  where
    one = \case
      VRef k ->
        fetch d k >>= \case
          VStream dict body -> (Just k,) <$> decodedObject d k dict body
          VNull -> pure (Nothing, "")
          _ -> badM "内容のストリーム"
      VStream dict body -> (Nothing,) <$> decodeStream d dict body
      VNull -> pure (Nothing, "")
      _ -> badM "内容のストリーム"

-- | The name of the inner Form of the stream that is the object @k@ (docs/adr ADR 0051).
innerName :: ObjNum -> Text
innerName k = "GolemC" <> T.pack (show k)

{- | The pieces of a page's content joined by newlines, or ContentTooLarge
when the joined length, the lengths of the pieces and the newlines between
them, passes 'maxStreamBytes'. The length is computed before joining, so
that content beyond the limit is never built. Both the joined content and
the outer content of reused streams are joined by it (root ADR 0409).
-}
joinContent :: [ByteString] -> R ByteString
joinContent pieces
  | total > maxStreamBytes = Left (ContentTooLarge total)
  | otherwise = Right (BS.intercalate "\n" pieces)
  where
    total = sum (map BS.length pieces) + max 0 (length pieces - 1)

{- | The content of a page whose Contents names a stream more than once,
when each such stream can be written once as an inner Form XObject and
called by Do (docs/adr ADR 0051): every stream ends clean, every stream
named more than once is closed and quiet, and the XObject resources have
none of the names given to the inner Forms. Each stream is rewritten once.
The content, whether it changed, the colour spaces, and the rewritten
streams called as inner Forms; Nothing when the page is to be joined.
-}
reusedContent :: Doc -> V -> [(Maybe ObjNum, ByteString)] -> M (Maybe (ByteString, Bool, [ColorUse], [(ObjNum, ByteString)]))
reusedContent d resources parts
  | Map.null repeated = pure Nothing
  | otherwise = do
      xobjects <- maybe (pure VNull) (resolve d) (look "XObject" resources)
      let taken = [k | k <- Map.keys repeated, isJust (look (TE.encodeUtf8 (innerName k)) xobjects)]
          once = Map.fromList [(k, rewrite b) | (Just k, b) <- parts]
          shaped = [maybe (rewrite b) (\k -> Map.findWithDefault (rewrite b) k once) key | (key, b) <- parts]
      case sequence shaped of
        Right rs
          | null taken,
            all (\(_, _, _, sh) -> shClean sh && not (shDangling sh)) rs,
            and [shClosed sh && shQuiet sh | (k, Right (_, _, _, sh)) <- Map.toList once, Map.member k repeated] ->
              let piece (key, _) (b, _, _, _) = case key of
                    Just k | Map.member k repeated -> TE.encodeUtf8 ("/" <> innerName k <> " Do")
                    _ -> b
                  firsts = nubOrdOn fst [(k, b) | ((Just k, _), (b, _, _, _)) <- zip parts rs, Map.member k repeated]
               in do
                    -- the outer content is limited as the joined content is (root ADR 0409)
                    outer <- liftR (joinContent (zipWith piece parts rs))
                    pure
                      ( Just
                          ( outer,
                            any (\(_, ch, _, _) -> ch) rs,
                            foldl (\acc u -> if u `elem` acc then acc else acc <> [u]) [] (concat [us | (_, _, us, _) <- rs]),
                            firsts
                          )
                      )
        _ -> pure Nothing
  where
    rewrite = rewriteContentShaped RgbToSrgb
    repeated = Map.filter (>= (2 :: Int)) (Map.fromListWith (+) [(k, 1) | (Just k, _) <- parts])
    nubOrdOn f = go Set.empty
      where
        go _ [] = []
        go seen (x : xs)
          | Set.member (f x) seen = go seen xs
          | otherwise = x : go (Set.insert (f x) seen) xs

-- | What a stream is to the copy: its data is decoded and rewritten, or copied as it is.
data Role = Plain | Content
  deriving stock (Eq)

data Hint = NoHint | ContentHint | CharProcsHint
  deriving stock (Eq)

-- | Keys not copied, nor followed.
skipKeys :: [ByteString]
skipKeys = ["Parent", "Metadata", "PieceInfo", "StructParent", "StructParents"]

{- | The objects reached from the roots, in the order of the keys and the
elements as they are in the file, each once. Pages, page trees and the
catalog are not reached: references to them become null.
-}
collect :: Doc -> [V] -> M [(ObjNum, V, Role)]
collect d roots = (\(_, acc) -> reverse acc) <$> foldM (go NoHint) (Set.empty, []) roots
  where
    go hint st@(seen, acc) = \case
      VRef k
        | k <= 0 || Set.member k seen -> pure st
        | otherwise -> do
            o <- fetch d k
            let seen' = Set.insert k seen
            if excluded o || o == VNull
              then pure (seen', acc)
              else do
                let role = if hint == ContentHint || isContentStream o then Content else Plain
                    st' = (seen', (k, o, role) : acc)
                if hint == CharProcsHint then children ContentHint st' o else children NoHint st' o
      v -> if hint == CharProcsHint then children ContentHint st v else children NoHint st v
    -- the values inside a value; the values of CharProcs are content
    children hint st = \case
      VArr xs -> foldM (go hint) st xs
      VDict kv -> entries hint st kv
      VStream kv _ -> entries hint st kv
      _ -> pure st
    entries hint st kv =
      foldM
        ( \s (k, v) ->
            if
              | k `elem` skipKeys -> pure s
              | hint == ContentHint -> go ContentHint s v
              | k == "CharProcs" && lookup "Subtype" kv == Just (VName "Type3") -> go CharProcsHint s v
              | otherwise -> go NoHint s v
        )
        st
        kv
    excluded o = any (\t -> nameIs "Type" t o) ["Page", "Pages", "Catalog"]

isContentStream :: V -> Bool
isContentStream = \case
  VStream dict _ -> lookup "Subtype" dict == Just (VName "Form") || lookup "PatternType" dict == Just (VInt 1)
  _ -> False

-- | Every dictionary in a value, not following references.
dictsIn :: V -> [Dict]
dictsIn = \case
  VDict kv -> kv : concatMap (dictsIn . snd) kv
  VStream kv _ -> kv : concatMap (dictsIn . snd) kv
  VArr xs -> concatMap dictsIn xs
  _ -> []

-- | Every entry of every dictionary in a value.
dictsEntries :: V -> [(ByteString, V)]
dictsEntries = concat . dictsIn

-- | Every value in a value, itself first.
valuesIn :: V -> [V]
valuesIn v =
  v : case v of
    VDict kv -> concatMap (valuesIn . snd) kv
    VStream kv _ -> concatMap (valuesIn . snd) kv
    VArr xs -> concatMap valuesIn xs
    _ -> []

{- | The refusals of ADR 0008 on the objects copied: filters, fonts not
embedded, spot colours and layers, in that order.
-}
checkObjects :: PageUse -> Doc -> [(ObjNum, V, Role)] -> [V] -> M ()
checkObjects use d objs values = do
  mapM_ filterOk objs
  mapM_ fontOk (concatMap dictsIn values)
  case use of
    FigureUse -> when (any (any isSpot . valuesIn) values) (liftR (Left SpotColor))
    ReplacementUse spots -> mapM_ (\v -> spotArrays d v >>= mapM_ (checkSpot d spots)) values
  when (any (any layer . dictsIn) values) (liftR (Left OptionalContent))
  where
    filterOk (_, o, role) = case o of
      VStream dict _ -> do
        names <- map fst <$> filtersOf d dict
        let image = lookup "Subtype" dict == Just (VName "Image")
            allowed = decodable <> (if role == Plain && image then imageOnly else [])
        maybe (pure ()) (liftR . Left . UnsupportedFilter . TE.decodeLatin1) (find (`notElem` allowed) names)
      _ -> pure ()
    fontOk kv
      | Just (VName st) <- lookup "Subtype" kv,
        st `elem` ["Type1", "MMType1", "TrueType", "CIDFontType0", "CIDFontType2"],
        maybe True (== VName "Font") (lookup "Type" kv) = do
          desc <- maybe (pure VNull) (resolve d) (lookup "FontDescriptor" kv)
          unless (any (\k -> isJust (look k desc)) ["FontFile", "FontFile2", "FontFile3"]) $
            liftR (Left (FontNotEmbedded (maybe "名前のないフォント" nameText' (lookup "BaseFont" kv))))
      | otherwise = pure ()
    nameText' = \case
      VName b -> TE.decodeLatin1 b
      _ -> "名前のないフォント"
    isSpot = \case
      VArr (VName s : _) -> isSpotFamily s
      _ -> False
    layer kv = isJust (lookup "OC" kv) || lookup "Type" kv `elem` [Just (VName "OCG"), Just (VName "OCMD")]

hasDeviceRgb :: V -> Bool
hasDeviceRgb = elem (VName "DeviceRGB") . valuesIn

{- | The colour spaces of the objects (ADR 0008), in the order they are
found. A profile that cannot be decoded is taken as it is, but passing the
budget ends the import (docs/adr ADR 0040).
-}
objectUses :: Doc -> [V] -> M [ColorUse]
objectUses d values = concat <$> traverse use (concatMap valuesIn values)
  where
    use = \case
      VName "DeviceGray" -> pure [UseGray]
      VName "DeviceRGB" -> pure [UseRgb]
      VName "DeviceCMYK" -> pure [UseCmyk]
      VArr (VName "CalGray" : _) -> pure [UseGray]
      VArr (VName "CalRGB" : _) -> pure [UseRgb]
      VArr (VName "Lab" : _) -> pure [UseLab]
      VArr [VName "ICCBased", ref] ->
        resolve d ref >>= \case
          VStream dict body -> do
            -- as it is, whatever its size (docs/adr ADR 0247)
            let n = case lookup "N" dict of
                  Just (VInt i) -> i
                  _ -> 0
            decoded <- attempt (case ref of VRef k -> decodedObject d k dict body; _ -> decodeStream d dict body)
            pure [UseIcc n (fromRight body decoded)]
          _ -> pure []
      _ -> pure []

-- ------------------------------------------------------------------ writing the copy

-- | The sRGB ICCBased colour space; key 0 is its profile.
srgbSpace :: ObjOf ObjNum
srgbSpace = OArr [OName "ICCBased", ORef 0]

-- | A name in PDF syntax, with #xx for what a name cannot hold as it is.
nameText :: ByteString -> Text
nameText = T.pack . concatMap one . BS.unpack
  where
    one w
      | w >= 0x21 && w <= 0x7E && not (isDelim w) && w /= 35 = [toEnum (fromIntegral w)]
      | otherwise = printf "#%02X" w

{- | A value as an object of the writer: DeviceRGB as the sRGB colour
space unless it stays, references to objects not copied as null, and, when the content
was rewritten, GolemSRGB in every direct Resources.
-}
convert :: DeviceRgb -> Set ObjNum -> Bool -> V -> ObjOf ObjNum
convert rgb keys needs = \case
  VNull -> ONull
  VBool b -> OBool b
  VInt i -> OInt i
  VReal t -> OReal (TE.decodeLatin1 t)
  VStr s -> OHex s
  VName "DeviceRGB" | rgb == RgbToSrgb -> srgbSpace
  VName n -> OName (nameText n)
  VArr xs -> OArr (map (convert rgb keys needs) xs)
  VDict kv -> ODict (convDict rgb keys needs kv)
  VRef k -> if Set.member k keys then ORef k else ONull
  VStream kv body -> OStream (convDict rgb keys needs kv) body

convDict :: DeviceRgb -> Set ObjNum -> Bool -> Dict -> [(Text, ObjOf ObjNum)]
convDict rgb keys needs kv =
  [ (nameText k, v')
  | (k, v) <- kv,
    k `notElem` ("Length" : skipKeys),
    let v0 = convert rgb keys needs v
        v' = if needs && k == "Resources" then addSrgb (const ONull) v0 else v0,
    v' /= ONull
  ]

{- | GolemSRGB in the ColorSpace of resources; a ColorSpace that is a
reference is written there with the entries of the object it refers to.
-}
addSrgb :: (ObjNum -> ObjOf ObjNum) -> ObjOf ObjNum -> ObjOf ObjNum
addSrgb deref = \case
  ODict kv ->
    let spaces = case lookup "ColorSpace" kv of
          Just (ODict cs) -> cs
          Just (ORef c) | ODict cs <- deref c -> cs
          _ -> []
     in ODict (filter ((/= "ColorSpace") . fst) kv <> [("ColorSpace", ODict (filter ((/= "GolemSRGB") . fst) spaces <> [("GolemSRGB", srgbSpace)]))])
  other -> other

-- ------------------------------------------------------------------ content streams

{- | A content stream with DeviceRGB replaced (ADR 0008): @r g b rg@ as
@/GolemSRGB cs r g b sc@, @RG@ as @CS@ and @SC@, @/DeviceRGB cs@ as
@/GolemSRGB cs@, unless DeviceRGB stays. Also whether it changed and the colour spaces it uses;
an RGB inline image is refused.

The stream is read once, from the start, writing the output as it goes:
of the operands only the last three are kept, and what is not replaced is
copied as a slice of the input, so that a stream of many small tokens
takes memory in proportion to its length (docs/adr ADR 0040).
-}
rewriteContent :: DeviceRgb -> ByteString -> R (ByteString, Bool, [ColorUse])
rewriteContent rgb c = (\(out, changed, uses, _) -> (out, changed, uses)) <$> rewriteContentShaped rgb c

{- | What a content stream read alone, from a clean state, leaves (docs/adr
ADR 0051): whether it ends clean (no operand pending, outside a text
object, no path being built, no ET without its BT), whether it is closed
(q and Q, BMC or BDC and EMC, balanced and never more closed than opened)
and whether it is quiet (no operator that sets the graphics state or the
text state outside q and Q).
-}
data Shape = Shape
  { shClean :: !Bool,
    shClosed :: !Bool,
    shQuiet :: !Bool,
    -- | whether marked content whose operators go is still open at the end (docs/adr ADR 0183)
    shDangling :: !Bool
  }
  deriving stock (Eq, Show)

{- the state of 'Shape' while reading, packed in one Int64: flags, the
depth of q, the depth of marked content from the bit 34; an Int64 on every
target, since the bit 34 is past the 32 bits of the Int of wasm32 (docs/adr
ADR 0247) -}
inTextBit, inPathBit, leakBit, badEtBit, badNestBit, qUnit, mkUnit :: Int64
inTextBit = 1
inPathBit = 2
leakBit = 4
badEtBit = 8
badNestBit = 16
qUnit = 32
mkUnit = 1 `shiftL` 34

qDepth, mkDepth :: Int64 -> Int64
qDepth st = (st `shiftR` 5) .&. ((1 `shiftL` 29) - 1)
mkDepth st = st `shiftR` 34

-- | 'rewriteContent' with the 'Shape' of the stream, read in the same pass.
rewriteContentShaped :: DeviceRgb -> ByteString -> R (ByteString, Bool, [ColorUse], Shape)
rewriteContentShaped rgb c = go [] 0 0 0 0 0 0 0 0 0 0 0 0 0 [] []
  where
    len = BS.length c
    at = BU.unsafeIndex c
    slice s e = BS.take (e - s) (BS.drop s c)
    -- the ends of a name or a keyword, a number and a comment
    regularEnd !i = if i < len && isRegular (at i) then regularEnd (i + 1) else i
    numberEnd !i = if i < len && isNumChar (at i) then numberEnd (i + 1) else i
    lineEnd !i = if i < len && at i /= 10 && at i /= 13 then lineEnd (i + 1) else i
    -- whether the bytes from s to e are the keyword
    is !s !e kw = e - s == BS.length kw && match 0
      where
        match !x = x >= BS.length kw || (at (s + x) == BU.unsafeIndex kw x && match (x + 1))
    addUse u us = if u `elem` us then us else us <> [u]
    shapeOf mk !n !st =
      Shape
        { shClean = n == 0 && st .&. (inTextBit .|. inPathBit .|. badEtBit) == 0,
          shClosed = st .&. badNestBit == 0 && qDepth st == 0 && mkDepth st == 0,
          shQuiet = st .&. leakBit == 0,
          shDangling = or mk
        }
    {- the state after the operator from i to j (docs/adr ADR 0051); the
    operators that set the graphics state or the text state leak it outside
    q and Q, text state operators inside a text object too -}
    stepState !i !j !st = case j - i of
      1 -> case at i of
        113 -> st + qUnit
        81 -> closeQ
        w
          | w `BS.elem` "mlcvyh" -> st .|. inPathBit
          | w `BS.elem` "SsfFBbn" -> endPath
          | w `BS.elem` "wJjMdiGgKkW\"" -> leak
          | otherwise -> st
      2
        | is i j "BT" -> st .|. inTextBit
        | is i j "ET" -> if st .&. inTextBit == 0 then st .|. badEtBit else st - inTextBit
        | is i j "re" -> st .|. inPathBit
        | is i j "f*" || is i j "B*" || is i j "b*" -> endPath
        | any2 ["cm", "ri", "gs", "CS", "cs", "SC", "sc", "RG", "rg", "W*", "Tc", "Tw", "Tz", "TL", "Tf", "Tr", "Ts"] -> leak
        | otherwise -> st
      3
        | is i j "BMC" || is i j "BDC" -> st + mkUnit
        | is i j "EMC" -> if mkDepth st == 0 then st .|. badNestBit else st - mkUnit
        | is i j "SCN" || is i j "scn" -> leak
        | otherwise -> st
      _ -> st
      where
        closeQ = if qDepth st == 0 then st .|. badNestBit else st - qUnit
        endPath = if st .&. inPathBit == 0 then st else st - inPathBit
        leak = if qDepth st == 0 then st .|. leakBit else st
        any2 = go2
          where
            go2 = \case
              [] -> False
              kw : rest -> is i j kw || go2 rest
    {- i: where reading is; n: the operands since the last operator (4 for
    more than three); st: the 'Shape' so far, packed; (k1, s1, e1): the
    kind (0 other, 1 number, 2 name), the start and the end of the last
    operand, (k2, s2, e2) of the one before, (k3, s3, e3) of the one
    before that; copied: how much of the input is in the output; out: the
    output so far, reversed; uses: the colour spaces, in the order they
    are first used. Every step is a call with these as arguments, so that
    a step allocates nothing.
    -}
    go :: [Bool] -> Int -> Int -> Int64 -> Int -> Int -> Int -> Int -> Int -> Int -> Int -> Int -> Int -> Int -> [ByteString] -> [ColorUse] -> R (ByteString, Bool, [ColorUse], Shape)
    go !mk !i !n !st !k1 !s1 !e1 !k2 !s2 !e2 !k3 !s3 !e3 !copied !out !uses
      | i >= len =
          if null out
            then Right (c, False, uses, shapeOf mk n st)
            else Right (BS.concat (reverse (BS.drop copied c : out)), True, uses, shapeOf mk n st)
      | isWs (at i) = go mk (i + 1) n st k1 s1 e1 k2 s2 e2 k3 s3 e3 copied out uses
      | at i == 37 = go mk (lineEnd i) n st k1 s1 e1 k2 s2 e2 k3 s3 e3 copied out uses
      | at i == 47 = go mk (regularEnd (i + 1)) (min 4 (n + 1)) st 2 i (regularEnd (i + 1)) k1 s1 e1 k2 s2 e2 copied out uses
      | at i == 40 || at i == 60 || at i == 91 = case parseObj 0 (BS.drop i c) of
          Left _ -> bad "内容のストリーム"
          Right (_, after) -> let j = len - BS.length after in go mk j (min 4 (n + 1)) st 0 i j k1 s1 e1 k2 s2 e2 copied out uses
      | at i == 123 || at i == 125 = go mk (i + 1) (min 4 (n + 1)) st 0 i (i + 1) k1 s1 e1 k2 s2 e2 copied out uses
      | isNumChar (at i) = go mk (numberEnd i) (min 4 (n + 1)) st 1 i (numberEnd i) k1 s1 e1 k2 s2 e2 copied out uses
      | isRegular (at i) = keyword' mk i (regularEnd i) n st k1 s1 e1 k2 s2 e2 k3 s3 e3 copied out uses
      | otherwise = bad "内容のストリーム"
    -- the keyword from i to j: an operator, or true, false and null as operands
    keyword' !mk !i !j !n !st0 !k1 !s1 !e1 !k2 !s2 !e2 !k3 !s3 !e3 !copied !out !uses
      | is i j "BI" = do
          (dict, k) <- inlineImage j
          u <- inlineUses dict
          go mk k 0 st0 0 0 0 0 0 0 0 0 0 copied out (foldl (flip addUse) uses (reverse u))
      | is i j "true" || is i j "false" || is i j "null" = go mk j (min 4 (n + 1)) st0 0 i j k1 s1 e1 k2 s2 e2 copied out uses
      {- the marked content of an artifact, and marked content with an MCID:
      its operators go, what is inside stays (docs/adr ADR 0183) -}
      | is i j "BMC" && n == 1 && k1 == 2 =
          if slice s1 e1 == "/Artifact"
            then go (True : mk) j 0 st 0 0 0 0 0 0 0 0 0 (wsEnd j) (slice copied s1 : out) uses
            else go (False : mk) j 0 st 0 0 0 0 0 0 0 0 0 copied out uses
      | is i j "BDC" && n == 2 && k2 == 2 =
          if slice s2 e2 == "/Artifact" || (slice s2 e2 /= "/OC" && hasMcid (slice s1 e1))
            then go (True : mk) j 0 st 0 0 0 0 0 0 0 0 0 (wsEnd j) (slice copied s2 : out) uses
            else go (False : mk) j 0 st 0 0 0 0 0 0 0 0 0 copied out uses
      | is i j "EMC" = case mk of
          True : rest -> go rest j 0 st 0 0 0 0 0 0 0 0 0 (wsEnd j) (slice copied i : out) uses
          _ : rest -> go rest j 0 st 0 0 0 0 0 0 0 0 0 copied out uses
          [] -> next copied out uses
      | (is i j "rg" || is i j "RG") && rgb == RgbKept = next copied out (addUse UseRgb uses)
      | (is i j "rg" || is i j "RG") && n == 3 && k1 == 1 && k2 == 1 && k3 == 1 =
          let (space, set) = if is i j "rg" then ("cs", "sc") else ("CS", "SC")
              r = "/GolemSRGB " <> space <> " " <> slice s3 e3 <> " " <> slice s2 e2 <> " " <> slice s1 e1 <> " " <> set
           in next j (r : slice copied s3 : out) (addUse UseRgb uses)
      | (is i j "cs" || is i j "CS") && n == 1 && k1 == 2 = case unescapeName (slice (s1 + 1) e1) of
          "DeviceRGB" | rgb == RgbKept -> next copied out (addUse UseRgb uses)
          "DeviceRGB" -> go mk j 0 st 0 0 0 0 0 0 0 0 0 e1 ("/GolemSRGB" : slice copied s1 : out) (addUse UseRgb uses)
          "DeviceGray" -> next copied out (addUse UseGray uses)
          "DeviceCMYK" -> next copied out (addUse UseCmyk uses)
          _ -> next copied out uses
      | is i j "g" || is i j "G" = next copied out (addUse UseGray uses)
      | is i j "k" || is i j "K" = next copied out (addUse UseCmyk uses)
      | otherwise = next copied out uses
      where
        st = stepState i j st0
        next = go mk j 0 st 0 0 0 0 0 0 0 0 0
        -- the white space after an operator taken out goes with it
        wsEnd !x = if x < len && isWs (at x) then wsEnd (x + 1) else x
        -- an inline property list with the key MCID
        hasMcid b = case parseObj 0 b of
          Right (VDict d, _) -> isJust (lookup "MCID" d)
          _ -> False
    -- the dictionary of an inline image after BI, and the end of its EI
    inlineImage j = entries [] (BS.drop j c)
      where
        entries acc t0 =
          let t = skipWs t0
           in if "ID" `BS.isPrefixOf` t && maybe True (isWs . fst) (BS.uncons (BS.drop 2 t))
                then
                  let dataStart = len - BS.length t + 3
                   in (reverse acc,) <$> findEi dataStart
                else case BS.uncons t of
                  Just (47, r) -> do
                    let (k, r') = BS.span isRegular r
                    (v, r'') <- either (const (bad "内容のストリーム")) Right (parseObj 0 r')
                    entries ((unescapeName k, v) : acc) r''
                  _ -> bad "内容のストリーム"
        findEi from =
          let (_, found) = BS.breakSubstring "EI" (BS.drop from c)
              k = len - BS.length found
              before = if k > 0 then BS.index c (k - 1) else 32
              after = BS.drop (k + 2) c
           in if BS.null found
                then bad "内容のストリーム"
                else
                  if isWs before && maybe True (not . isRegular . fst) (BS.uncons after)
                    then Right (k + 2)
                    else findEi (k + 2)
    inlineUses dict = do
      let cs = fromMaybe VNull (lookup "CS" dict <|> lookup "ColorSpace" dict)
          names = [n | VName n <- valuesIn cs]
          filters = [n | VName n <- valuesIn (fromMaybe VNull (lookup "F" dict <|> lookup "Filter" dict))]
      when (any (`elem` ["RGB", "DeviceRGB"]) names) (Left RgbInlineImage)
      case find (`elem` ["LZW", "LZWDecode", "JBIG2Decode", "JPXDecode", "Crypt"]) filters of
        Just f -> Left (UnsupportedFilter (if f == "LZW" then "LZWDecode" else TE.decodeLatin1 f))
        Nothing -> Right ()
      Right (mapMaybe (\n -> lookup n [("G", UseGray), ("DeviceGray", UseGray), ("CMYK", UseCmyk), ("DeviceCMYK", UseCmyk)]) names)
