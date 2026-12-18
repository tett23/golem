-- | The output intent and the ICC conditions needed by print resources.
module Golem.Pdf.X4.Color
  ( Profile (..),
    ExternalProfile (..),
    outputIntent,
    readProfile,
    readExternalProfile,
    decodeObjectStream,
    profileMatches,
    iccRegistry,
  )
where

import Control.Monad (guard)
import Crypto.Hash.MD5 qualified as MD5
import Data.ByteString (ByteString)
import Data.ByteString qualified as BS
import Data.Maybe (isJust)
import Data.Text (Text)
import Data.Text.Encoding qualified as TE
import Data.Text.Encoding.Error (lenientDecode)
import Golem.Pdf.Import (decodeImportedStream, importErrorText, maxDecodedBytes, maxNesting)
import Golem.Pdf.Object
import Golem.Pdf.X4.Check
import Golem.Pdf.X4.Ledger (checkerRegistryNames)

data Profile = Profile
  { profileRef :: !(Maybe Int),
    profileSpace :: !Text,
    profileId :: !ByteString
  }

-- | An external ICC output profile passed by path for PDF/X-4p (golem-pdf ADR 0017).
data ExternalProfile = ExternalProfile
  { epSpace :: !Text,
    epProfileCS :: !ByteString,
    epIccVersion :: !ByteString,
    epDescriptions :: ![Text],
    epMd5 :: !ByteString,
    epProfileId :: !ByteString
  }
  deriving stock (Eq, Show)

-- | Read and validate a standalone ICC output profile from raw bytes.
readExternalProfile :: ByteString -> Either Text ExternalProfile
readExternalProfile bytes = case profileHeader True bytes of
  Nothing -> Left "ICC プロファイルのヘッダー又はタグ表が不正です"
  Just (space, _) ->
    Right
      ExternalProfile
        { epSpace = space,
          epProfileCS = BS.take 4 (BS.drop 16 bytes),
          epIccVersion = BS.take 4 (BS.drop 8 bytes),
          epDescriptions = descStrings bytes,
          epMd5 = MD5.hash bytes,
          epProfileId = iccId bytes
        }

descStrings :: ByteString -> [Text]
descStrings bytes =
  case [slice off sz | i <- [0 .. count - 1], slice (132 + i * 12) 4 == "desc", let off = word32 (136 + i * 12), let sz = word32 (140 + i * 12)] of
    (tag : _) -> parseDescTag tag
    [] -> []
  where
    slice start n = BS.take n (BS.drop start bytes)
    word32 start = BS.foldl' (\n w -> n * 256 + fromIntegral w) 0 (slice start 4)
    count = word32 128
    parseDescTag tag
      | BS.take 4 tag == "desc",
        BS.length tag >= 12 =
          let asciiLen = BS.foldl' (\n w -> n * 256 + fromIntegral w) 0 (BS.take 4 (BS.drop 8 tag))
              raw = BS.take (max 0 (asciiLen - 1)) (BS.drop 12 tag)
           in [TE.decodeUtf8With lenientDecode (BS.takeWhile (/= 0) raw)]
      | BS.take 4 tag == "mluc",
        BS.length tag >= 16 =
          let recCount = BS.foldl' (\n w -> n * 256 + fromIntegral w) 0 (BS.take 4 (BS.drop 8 tag))
              recSize = BS.foldl' (\n w -> n * 256 + fromIntegral w) 0 (BS.take 4 (BS.drop 12 tag))
           in [ TE.decodeUtf16BEWith lenientDecode (BS.take len (BS.drop off tag))
              | recSize >= 12,
                j <- [0 .. recCount - 1],
                let base = 16 + j * recSize,
                base + 12 <= BS.length tag,
                let len = BS.foldl' (\n w -> n * 256 + fromIntegral w) 0 (BS.take 4 (BS.drop (base + 4) tag)),
                let off = BS.foldl' (\n w -> n * 256 + fromIntegral w) 0 (BS.take 4 (BS.drop (base + 8) tag)),
                off + len <= BS.length tag
              ]
      | otherwise = []

outputIntent :: Resolver -> Location -> Obj -> (Maybe Profile, [X4Problem])
outputIntent get catalogLocation catalog =
  case traverse get (field "OutputIntents" catalog) >>= traverse list of
    Left reason -> (Nothing, [skipAt catalogLocation "output-intents" "出力インテント" reason])
    Right Nothing -> badCount
    Right (Just intents) -> case traverse get intents of
      Left reason -> (Nothing, [skipAt catalogLocation "output-intents" "出力インテント" reason])
      Right resolved -> case traverse (traverse get . field "S") resolved of
        Left reason -> (Nothing, [skipAt catalogLocation "output-intents" "出力インテント" reason])
        Right subtypes -> case [(raw, obj) | (raw, obj, Just (OName "GTS_PDFX")) <- zip3 intents resolved subtypes] of
          [(raw, obj)] -> check (Location (objectNumber raw <|> locationObject catalogLocation) Nothing) obj
          _ -> badCount
  where
    (<|>) (Just x) _ = Just x
    (<|>) Nothing y = y
    list obj = maybe (Left "OutputIntents が配列ではありません") Right (array obj)
    complain l rule label = issue "6.4.2.1" rule label l
    skipAt l rule label = unchecked "6.4.2.1" rule label l
    badCount =
      (Nothing, [complain catalogLocation "output-intents" "出力インテント" "GTS_PDFX の出力インテントが一つ必要です"])
    textEntry l obj key rule label malformed =
      case field key obj of
        Nothing -> (Nothing, [])
        Just raw ->
          let loc = l {locationObject = objectNumber raw <|> locationObject l}
           in case get raw of
                Left reason -> (Nothing, [skipAt loc rule label reason])
                Right value -> case string value >>= pdfText of
                  Just valueText -> (Just valueText, [])
                  Nothing -> (Nothing, [complain loc rule label malformed])
    check l obj =
      let idRule = "output-condition-identifier"
          idLabel = "OutputConditionIdentifier"
          idMessage = "印刷条件を PDF のテキスト文字列で指定します"
          (identifier, idIssues) = textEntry l obj idLabel idRule idLabel idMessage
          missingIdentifier = [complain l idRule idLabel idMessage | not (containsKey idLabel obj)]
          (registry, registryIssues) = textEntry l obj "RegistryName" "output-condition-registry" "RegistryName" "登録先の URL を PDF のテキスト文字列で指定します"
          registryRule = "output-condition-registry"
          -- golem-pdf ADR 0021: another registry violates X4-INTENT-05; a name not in the list is undecided
          unknownRegistry = case registry of
            Just url
              | url /= iccRegistry -> [complain l registryRule "RegistryName" ("ICC の登録簿の印刷条件の RegistryName は " <> iccRegistry <> " です")]
              | Just ident <- identifier, ident `notElem` checkerRegistryNames -> [skipAt l registryRule "RegistryName" notInRegistryList]
            _ -> []
          infoRule = "output-condition-info"
          infoLabel = "出力インテントの Info"
          (_, infoIssues) = textEntry l obj "Info" infoRule infoLabel "Info を PDF のテキスト文字列で指定します"
          missingInfo =
            [complain l infoRule infoLabel "登録先を指定しない印刷条件には Info のテキスト文字列が必要です" | not (containsKey "RegistryName" obj), not (containsKey "Info" obj)]
          externalIssues =
            [complain l "output-profile-reference" "DestOutputProfileRef" "PDF/X-4 では外部の出力プロファイルを参照できません" | containsKey "DestOutputProfileRef" obj]
          (profile, profileIssues) = case field "DestOutputProfile" obj of
            Nothing -> (Nothing, [complain l "output-profile-missing" "DestOutputProfile" "埋め込み出力プロファイルがありません"])
            Just raw ->
              let loc = Location (objectNumber raw <|> locationObject l) Nothing
               in case readProfile True get raw of
                    Left (skipped, reason) -> (Nothing, [(if skipped then unchecked else issue) "6.4.2.1" "output-profile-icc" "出力インテントの ICC プロファイル" loc reason])
                    Right p -> (Just p, [])
       in (profile, missingIdentifier <> idIssues <> registryIssues <> unknownRegistry <> missingInfo <> infoIssues <> externalIssues <> profileIssues)

-- | The RegistryName of the ICC characterization data registry (ISO 15930-7:2010 6.4.2.1).
iccRegistry :: Text
iccRegistry = "http://www.color.org"

decodeObjectStream :: Resolver -> Obj -> Either Text ByteString
decodeObjectStream get raw = do
  obj <- get raw
  case obj of
    OStream dict bytes -> do
      parms <- traverse (\(k, v) -> (k,) <$> direct 0 v) [(k, v) | (k, v) <- dict, k `elem` ["Filter", "DecodeParms"]]
      fst <$> either (Left . importErrorText) Right (decodeImportedStream maxDecodedBytes (map (fmap (fmapRef fromIntegral)) parms) bytes)
    _ -> Left "ストリームではありません"
  where
    direct depth v
      | depth > maxNesting = Left "フィルターのパラメーターの参照が深すぎます"
      | otherwise =
          get v >>= \case
            OArr xs -> OArr <$> traverse (direct (depth + 1)) xs
            ODict kv -> ODict <$> traverse (\(k, x) -> (k,) <$> direct (depth + 1) x) kv
            x -> Right x
    fmapRef f = \case
      ODict kv -> ODict (map (fmap (fmapRef f)) kv)
      OArr xs -> OArr (map (fmapRef f) xs)
      OStream kv bytes -> OStream (map (fmap (fmapRef f)) kv) bytes
      ORef ref -> ORef (f ref)
      OName n -> OName n
      OInt n -> OInt n
      OReal n -> OReal n
      OStr n -> OStr n
      OHex n -> OHex n
      OBool n -> OBool n
      ONull -> ONull

readProfile :: Bool -> Resolver -> Obj -> Either (Bool, Text) Profile
readProfile output get raw = do
  obj <- skip (get raw)
  case obj of
    OStream {} -> pure ()
    _ -> Left (False, "ICC プロファイルのストリームが必要です")
  bytes <- skip (decodeObjectStream get obj)
  (space, count) <- maybe (Left (False, "ICC プロファイルのヘッダー又はタグ表が不正です")) Right (profileHeader output bytes)
  components <- skip (traverse get (field "N" obj))
  if components /= Just (OInt count)
    then Left (False, "データ色空間の成分数がストリームの N と一致しません")
    else Right (Profile (objectNumber raw) space (iccId bytes))
  where
    skip = either (Left . (True,)) Right

profileHeader :: Bool -> ByteString -> Maybe (Text, Integer)
profileHeader output bytes = do
  guard (len >= 132 && word32 0 == len)
  guard (slice 36 4 == "acsp")
  guard $ case BS.index bytes 8 of
    2 -> True
    4 -> BS.index bytes 9 <= 0x20
    _ -> False
  guard (not output || slice 12 4 == "prtr")
  guard (slice 20 4 `elem` ["XYZ ", "Lab "])
  (space, components) <- lookup (slice 16 4) [("GRAY", ("DeviceGray", 1)), ("RGB ", ("DeviceRGB", 3)), ("CMYK", ("DeviceCMYK", 4))]
  let count = word32 128
      endOfTable = 132 + count * 12
      tagFits i =
        let start = word32 (136 + i * 12)
            size = word32 (140 + i * 12)
         in start >= endOfTable && start `mod` 4 == 0 && size >= 8 && start + size <= len
  guard (endOfTable <= len && all tagFits [0 .. count - 1])
  pure (space, components)
  where
    len = toInteger (BS.length bytes)
    slice start count = BS.take count (BS.drop start bytes)
    word32 = BS.foldl' (\n w -> n * 256 + toInteger w) 0 . (`slice` 4) . fromInteger

iccId :: ByteString -> ByteString
iccId bytes
  | BS.any (/= 0) stored = stored
  | otherwise =
      -- ISO 15076-1:2005 7.2.18: zero flags, rendering intent and Profile ID.
      MD5.hash (BS.take 44 bytes <> BS.replicate 4 0 <> BS.take 16 (BS.drop 48 bytes) <> BS.replicate 4 0 <> BS.take 16 (BS.drop 68 bytes) <> BS.replicate 16 0 <> BS.drop 100 bytes)
  where
    stored = BS.take 16 (BS.drop 84 bytes)

profileMatches :: Profile -> Profile -> Bool
profileMatches a b =
  profileSpace a == "DeviceCMYK"
    && profileSpace b == "DeviceCMYK"
    && ((isJust (profileRef a) && profileRef a == profileRef b) || profileId a == profileId b)
