{- | Replacing pages of a finished PDF without typesetting (root ADR 0799).
The objects of the base PDF keep their numbers and their streams keep
their bytes: a page replaced keeps its page object, which gets the content
and the resources of a page read by "Golem.Pdf.Import", so that the
bookmarks and the links to it still name it. The whole file is written
again, so that object streams, cross-reference streams and incremental
updates of the base end in one plain cross-reference table, and what no
object names any more, such as the old content, is not in the file.
-}
module Golem.Pdf.Replace
  ( Replacement (..),
    Refusal (..),
    Warning (..),
    Replaced (..),
    ReplacedPage (..),
    replacePages,
    pageTrimSizes,
  )
where

import Control.Applicative ((<|>))
import Control.Monad (unless, when, (<=<))
import Data.Bifunctor (first)
import Data.ByteString (ByteString)
import Data.ByteString qualified as BS
import Data.ByteString.Builder qualified as B
import Data.ByteString.Lazy qualified as BL
import Data.Char (chr, digitToInt, isHexDigit)
import Data.Either (lefts, rights)
import Data.IntMap.Strict qualified as IntMap
import Data.IntSet qualified as IntSet
import Data.List (sortOn)
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Maybe (fromMaybe, isJust, isNothing, listToMaybe, mapMaybe)
import Data.Set (Set)
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Data.Word (Word8)
import Golem.Pdf.Image (flate)
import Golem.Pdf.Import
import Golem.Pdf.Object
import Golem.Pdf.Paint (Paint (..), PaintSpace (..), paintsOf, spotColorants)
import Golem.Pdf.Sha256 (sha256)
import Golem.Pdf.Writer (instanceId, serializePdf)
import Golem.Pdf.X4
import Golem.Pdf.X4.Check (Location (..), Objects, array, box, decimal, field, fields, nameAt, objectNumber, pdfText, resolve, string)
import Golem.Pdf.X4.Color (decodeObjectStream)
import Golem.Pdf.X4.Structure (PdfPage (..), annotationAppearances, pages)
import Golem.Pdf.X4.Xml qualified as Xml
import Golem.Syntax.Text (tshow)

-- | A page of the base, from 1, and the page of another PDF that takes its place. A page of the base is named once.
data Replacement = Replacement
  { rpPage :: !Int,
    rpSource :: !ByteString,
    rpSourcePage :: !Int
  }
  deriving stock (Eq, Show)

-- | Why nothing is written. The number that comes first is the page of the base.
data Refusal
  = -- | the base cannot be read, or not be written again
    BaseRefused !Text
  | -- | the page cannot be taken: its filters, fonts, spot colours, layers
    PageRefused !Int !ImportError
  | -- | the PDF of the page cannot be read or compared
    SourceRefused !Int !Text
  | -- | the page named and the number of pages
    NoBasePage !Int !Int
  | -- | the boxes, Rotate and UserUnit that differ
    BoxesDiffer !Int ![Text]
  | -- | whether the base is the one with crop marks
    MarksDiffer !Int !Bool
  | IntentDiffers !Int
  | -- | PDF/A or PDF/UA, which need the structure tree
    TaggedConformance !Text
  | -- | the spot colours of the base, for which plates.json is needed
    PlatesMissing ![Text]
  | -- | plates.json is not that of the base
    PlatesMismatch
  | -- | the violations that 'verifyPdf' finds in the outcome and not in the base; what it cannot check is not one
    NewViolations ![X4Problem]
  deriving stock (Eq, Show)

-- | What the page put in has and the base does not, or the other way round.
data Warning
  = IntentMissing !Int
  | NewRgb !Int
  | NewTransparency !Int
  deriving stock (Eq, Show)

-- | What changed on a page besides its content.
data ReplacedPage = ReplacedPage
  { rgPage :: !Int,
    -- | the annotations of the base taken away
    rgAnnotations :: !Int,
    -- | the annotations of the page put in, which are not copied
    rgSourceAnnotations :: !Int,
    -- | the entries about the old content taken away: Thumb, PieceInfo, LastModified
    rgDropped :: ![Text],
    -- | the titles of the bookmarks to the page
    rgBookmarks :: ![Text]
  }
  deriving stock (Eq, Show)

data Replaced = Replaced
  { rdPdf :: !ByteString,
    -- | plates.json with the SHA-256 of the outcome, without the plates of the base that no page is left to use
    rdPlates :: !(Maybe ByteString),
    rdPageCount :: !Int,
    -- | in the order of the pages
    rdPages :: ![ReplacedPage],
    rdStructureRemoved :: !Bool,
    -- | whether the base has a digital signature, which does not hold for the outcome
    rdSignatureInvalid :: !Bool,
    -- | what 'verifyPdf' cannot check in the outcome, more than it could not check in the base
    rdUnchecked :: ![X4Problem],
    rdWarnings :: ![Warning]
  }
  deriving stock (Eq, Show)

{- | The base PDF with pages replaced, or every reason against it. The same
arguments give the same bytes (I6): the new instance ID is a digest of
them.
-}
replacePages :: ByteString -> [Replacement] -> Maybe ByteString -> Either [Refusal] Replaced
replacePages base unordered plates = do
  doc <- first (pure . BaseRefused) (readDoc base)
  spots <- first (pure . BaseRefused . importErrorText) (spotDefinitions base)
  let checked = [checkPage doc (sources Map.! rpSource r) spots r | r <- replacements]
      refusals = documentRefusals doc <> concat (lefts checked)
  unless (null refusals) (Left refusals)
  let taken = rights checked
      (objects, trailer, reports) = assemble doc instanceBytes taken
      out = serializePdf (PdfObjects (docVersion doc) (numbered objects) trailer)
      before = verifyPdf base
      after = verifyPdf out
      worse = beyond sameViolation (filter (not . x4Unchecked) before) (filter (not . x4Unchecked) after)
  unless (null worse) (Left [NewViolations worse])
  pure
    Replaced
      { rdPdf = out,
        rdPlates = plates >>= renewPlates (hexSha out) (gone doc objects trailer),
        rdPageCount = length (docPages doc),
        rdPages = reports,
        rdStructureRemoved = tagged doc,
        rdSignatureInvalid = signed doc,
        rdUnchecked = beyond onPage (filter x4Unchecked before) (filter x4Unchecked after),
        rdWarnings = concatMap (warnings doc) taken
      }
  where
    replacements = sortOn rpPage unordered
    sources = Map.fromList [(rpSource r, readDoc (rpSource r)) | r <- replacements]
    instanceBytes =
      instanceId ("golem pdf replace" : base : concat [[TE.encodeUtf8 (tshow (rpPage r)), rpSource r, TE.encodeUtf8 (tshow (rpSourcePage r))] | r <- replacements])
    -- shem takes a plates.json only when its plates are those of the PDF
    gone doc objects trailer =
      Set.fromList (spotColorants (wholeDoc doc))
        Set.\\ Set.fromList (spotColorants (PdfObjects (docVersion doc) (numbered objects) trailer))
    documentRefusals doc =
      [TaggedConformance conformance | conformance <- taggedConformance doc]
        <> case plates of
          Just given | platesHash given /= Just (hexSha base) -> [PlatesMismatch]
          Nothing | names@(_ : _) <- spotColorants (wholeDoc doc) -> [PlatesMissing names]
          _ -> []

{- | What tells one violation from another. The content of a page replaced
has new object numbers, so one on a page is taken without its object.
-}
sameViolation :: X4Problem -> (Maybe Int, (Maybe Int, Text, Text, Text, Text))
sameViolation p = (if isJust (x4Page p) then Nothing else x4Object p, onPage p)

-- | A finding by its page and what it says, without its object.
onPage :: X4Problem -> (Maybe Int, Text, Text, Text, Text)
onPage p = (x4Page p, x4Rule p, x4Clause p, x4Requirement p, x4Detail p)

{- | The second findings beyond the first: as many that are the same as there
are more of them.
-}
beyond :: (Ord k) => (X4Problem -> k) -> [X4Problem] -> [X4Problem] -> [X4Problem]
beyond key before = go (Map.fromListWith (+) [(key p, 1 :: Int) | p <- before])
  where
    go had = \case
      [] -> []
      p : rest
        | Map.findWithDefault 0 (key p) had > 0 -> go (Map.adjust (subtract 1) (key p) had) rest
        | otherwise -> p : go had rest

-- ------------------------------------------------------------------ reading

-- | A PDF read without changing it.
data Doc = Doc
  { docVersion :: !Text,
    docObjects :: !Objects,
    docTrailer :: !Obj,
    docCatalog :: !Obj,
    docPages :: ![PdfPage]
  }

readDoc :: ByteString -> Either Text Doc
readDoc bytes = do
  (objects, trailer) <- first importErrorText (readInspectionObjects bytes)
  when (isJust (field "Encrypt" trailer)) (Left (importErrorText Encrypted))
  when (maybe False ((> maxXrefEntries) . fst) (IntMap.lookupMax objects)) (Left (importErrorText TooManyXrefEntries))
  root <- maybe (Left (importErrorText (Malformed "トレーラー"))) Right (field "Root" trailer)
  catalog <- resolve objects root
  let (found, problems) = pages (resolve objects) (Location (objectNumber root) Nothing) catalog
  unless (null problems) (Left (importErrorText (Malformed "ページの木")))
  pure (Doc (TE.decodeLatin1 (BS.take 3 (BS.drop 5 bytes))) objects trailer catalog found)

deref :: Doc -> Obj -> Maybe Obj
deref doc = either (const Nothing) Just . resolve (docObjects doc)

look :: Doc -> Text -> Obj -> Maybe Obj
look doc key o = field key o >>= deref doc

-- | The whole PDF as the objects "Golem.Pdf.Paint" reads, each in the place of its number.
wholeDoc :: Doc -> PdfObjects
wholeDoc doc = PdfObjects (docVersion doc) (numbered (docObjects doc)) (docTrailer doc)

-- | The objects from 1 to the last, null for a number without one.
numbered :: Objects -> [Obj]
numbered objects = [IntMap.findWithDefault ONull n objects | n <- [1 .. maybe 0 fst (IntMap.lookupMax objects)]]

pageNumbered :: Doc -> Int -> Maybe PdfPage
pageNumbered doc n = if n < 1 then Nothing else listToMaybe (drop (n - 1) (docPages doc))

-- ------------------------------------------------------------------ checking a page

-- | A page of the base with the page that takes its place.
data Taken = Taken
  { tkPage :: !Int,
    tkObject :: !Int,
    tkBase :: !PdfPage,
    tkSource :: !Doc,
    tkSourcePage :: !PdfPage,
    tkImported :: !ImportedPage,
    tkIntentMissing :: !Bool
  }

checkPage :: Doc -> Either Text Doc -> SpotDefinitions -> Replacement -> Either [Refusal] Taken
checkPage doc source spots (Replacement n bytes m) = do
  old <- maybe (Left [NoBasePage n (length (docPages doc))]) Right (pageNumbered doc n)
  object <- maybe (Left [BaseRefused (tshow n <> " ページめのオブジェクトを一つに定められません")]) Right (ownObject old)
  other <- first (pure . SourceRefused n) source
  imported <- first (pure . PageRefused n) (importPageFor (ReplacementUse spots) m bytes)
  new <- maybe (Left [PageRefused n (NoSuchPage m (length (docPages other)))]) Right (pageNumbered other m)
  let boxes = case (,) <$> pageBoxes doc old <*> pageBoxes other new of
        Nothing -> [SourceRefused n "ページのボックスを読めません"]
        Just (a, b) -> [BoxesDiffer n names | names@(_ : _) <- [differing a b]]
      marks = case (,) <$> ((||) <$> hasMarks doc old <*> annotationMarks doc old) <*> hasMarks other new of
        Left why -> [SourceRefused n why]
        Right (a, b) -> [MarksDiffer n a | a /= b]
      (intents, missing) = case (,) <$> intentProfile doc old <*> intentProfile other new of
        Left why -> ([SourceRefused n why], False)
        Right (a, b) -> ([IntentDiffers n | isJust b, a /= b], isNothing b)
      refusals = boxes <> marks <> intents
  unless (null refusals) (Left refusals)
  pure (Taken n object old other new imported missing)
  where
    -- the number of the page object, when only this page has it
    ownObject p = do
      k <- locationObject (pageLocation p)
      if length [() | q <- docPages doc, locationObject (pageLocation q) == Just k] == 1 && IntMap.lookup k (docObjects doc) == Just (pageDictionary p)
        then Just k
        else Nothing

-- | The boxes in points, with those not given taken from the box they default to, Rotate and UserUnit.
data PageBoxes = PageBoxes ![(Text, (Rational, Rational, Rational, Rational))] !Integer !Rational

pageBoxes :: Doc -> PdfPage -> Maybe PageBoxes
pageBoxes doc p = do
  media <- pageMedia p >>= box get
  crop <- maybe (Just media) (box get) (pageCrop p)
  bleed <- given "BleedBox" crop
  trim <- given "TrimBox" crop
  unit <- maybe (Just 1) (\o -> deref doc o >>= decimal) (field "UserUnit" dictionary)
  rotate <-
    maybe (Just (OInt 0)) (deref doc) (inheritedRotate (64 :: Int) dictionary) >>= \case
      OInt r -> Just (r `mod` 360)
      _ -> Nothing
  let points (x0, y0, x1, y1) = (x0 * unit, y0 * unit, (x1 - x0) * unit, (y1 - y0) * unit)
  pure (PageBoxes [("MediaBox", points media), ("BleedBox", points bleed), ("TrimBox", points trim)] rotate unit)
  where
    get = resolve (docObjects doc)
    dictionary = pageDictionary p
    given key other = maybe (Just other) (box get) (field key dictionary)
    inheritedRotate depth o
      | depth == 0 = Nothing
      | otherwise = field "Rotate" o <|> (look doc "Parent" o >>= inheritedRotate (depth - 1))

{- | The width and the height of the TrimBox of each page in points, as the
page is shown: turned by Rotate, and with UserUnit (root ADR 0847).
-}
pageTrimSizes :: ByteString -> Either Text [(Rational, Rational)]
pageTrimSizes bytes = do
  doc <- readDoc bytes
  traverse (maybe (Left "ページのボックスを読めません") Right . (shown <=< pageBoxes doc)) (docPages doc)
  where
    shown (PageBoxes boxes rotate _) = (\(_, _, w, h) -> if rotate `elem` [90, 270] then (h, w) else (w, h)) <$> lookup "TrimBox" boxes

-- | What differs: a position, a width or a height by more than 0.01 pt.
differing :: PageBoxes -> PageBoxes -> [Text]
differing (PageBoxes as rotateA unitA) (PageBoxes bs rotateB unitB) =
  [name | ((name, a), (_, b)) <- zip as bs, not (near a b)]
    <> ["Rotate" | rotateA /= rotateB]
    <> ["UserUnit" | unitA /= unitB]
  where
    near (x, y, w, h) (x', y', w', h') = all (\d -> abs d <= 1 / 100) [x - x', y - y', w - w', h - h']

{- | The SHA-256 of the ICC profile of the output intent of a page: that of
the page when it has intents of its own (PDF 2.0), of PDF/X, or else the
first one with a profile.
-}
intentProfile :: Doc -> PdfPage -> Either Text (Maybe ByteString)
intentProfile doc p = traverse (fmap sha256 . decodeObjectStream (resolve (docObjects doc))) (listToMaybe (ofPdfX <> others))
  where
    intents = mapMaybe (deref doc) (fromMaybe [] ((ofPage <|> look doc "OutputIntents" (docCatalog doc)) >>= array))
    ofPage = if docVersion doc == "2.0" || look doc "Version" (docCatalog doc) == Just (OName "2.0") then look doc "OutputIntents" (pageDictionary p) else Nothing
    ofPdfX = [profile | i <- intents, nameAt (resolve (docObjects doc)) "S" i == Just "GTS_PDFX", Just profile <- [field "DestOutputProfile" i]]
    others = mapMaybe (field "DestOutputProfile") intents

-- ------------------------------------------------------------------ what a page draws with

{- | A page alone, as the only page of a PDF: the page and the objects its
content, its resources and its group reach, with the content streams
decoded, and those streams.
-}
data Alone = Alone !PdfObjects ![ByteString]

alone :: Doc -> PdfPage -> Either Text Alone
alone doc p = do
  content <- traverse decoded parts
  let joined = BS.intercalate "\n" content
      root = ODict ([("Type", OName "Page"), ("Contents", OStream [] joined), ("Resources", pageResources p)] <> [("Group", g) | Just g <- [field "Group" (pageDictionary p)]])
      numbers = reachable objects [root]
      renumber = Map.fromList (zip (IntSet.toAscList numbers) [2 ..])
      own = [(k, o) | k <- IntSet.toAscList numbers, Just o <- [IntMap.lookup k objects]]
      charProcs = Set.fromList [k | (_, o) <- own, d <- dictionaries o, Just (OName "Type3") <- [lookup "Subtype" d], Just procs <- [lookup "CharProcs" d >>= deref doc], (_, ORef k) <- fields procs]
  streams <-
    traverse
      ( \(k, o) -> case o of
          OStream kvs _ | isContent o || Set.member k charProcs -> do
            body <- decoded (ORef k)
            pure (OStream [e | e@(key, _) <- kvs, key `notElem` ["Filter", "DecodeParms"]] body, Just body)
          _ -> pure (o, Nothing)
      )
      own
  let contents = joined : mapMaybe snd streams
  unless (all (isJust . contentOperations) contents) (Left "内容のストリームを解釈できません")
  -- a page that a resource names is not one of this PDF
  let plain = mapObj (`Map.lookup` renumber) (filter (/= ("Type", OName "Page")))
  pure (Alone (PdfObjects "1.6" (mapObj (`Map.lookup` renumber) id root : map (plain . fst) streams) ONull) contents)
  where
    objects = docObjects doc
    decoded = first ("内容のストリームを読めません: " <>) . decodeObjectStream (resolve objects)
    parts = case field "Contents" (pageDictionary p) of
      Nothing -> []
      Just raw -> case deref doc raw of
        Just (OArr xs) -> filter ((/= Just ONull) . deref doc) xs
        Just ONull -> []
        _ -> [raw]
    isContent o = field "Subtype" o == Just (OName "Form") || field "PatternType" o == Just (OInt 1)

-- | Whether a page paints with the registration colour, as crop marks do.
hasMarks :: Doc -> PdfPage -> Either Text Bool
hasMarks doc p = (\(Alone pdf _) -> any ((== PsSeparation "All") . paSpace) (paintsOf pdf)) <$> alone doc p

{- | Whether an annotation of a page that is printed (PrinterMark, TrapNet)
paints with the registration colour. The annotations go with the page
replaced and those of the page put in do not come, so that only the content
of the latter can have the marks.
-}
annotationMarks :: Doc -> PdfPage -> Either Text Bool
annotationMarks doc p = or <$> traverse (hasMarks doc . appearance) (annotationAppearances (resolve (docObjects doc)) p)
  where
    appearance form = p {pageDictionary = ODict [("Contents", form)], pageResources = fromMaybe (pageResources p) (deref doc form >>= field "Resources")}

{- | Whether the content or the resources of a page name RGB: DeviceRGB,
CalRGB or an ICC profile of three components.
-}
usesRgb :: Alone -> Bool
usesRgb (Alone (PdfObjects _ objects _) contents) = any (any rgb . values) objects || any (any operation . fromMaybe [] . contentOperations) contents
  where
    own = IntMap.fromList (zip [1 ..] objects)
    rgb = \case
      OName "DeviceRGB" -> True
      OArr (OName "CalRGB" : _) -> True
      OArr [OName "ICCBased", profile] -> (either (const Nothing) Just (resolve own profile) >>= field "N") == Just (OInt 3)
      _ -> False
    operation (op, args) = case op of
      "rg" -> True
      "RG" -> True
      "cs" -> args == ["/DeviceRGB"]
      "CS" -> args == ["/DeviceRGB"]
      "BI" | [part] <- args, Just (dict, _) <- inlineImageParts part -> maybe False (elem (OName "DeviceRGB") . values) (lookup "ColorSpace" dict)
      _ -> False

-- | Whether the resources of a page have a soft mask, an opacity below 1 or a blend mode other than Normal.
usesTransparency :: Alone -> Bool
usesTransparency (Alone (PdfObjects _ objects _) _) = any (any transparent . dictionaries) objects
  where
    own = IntMap.fromList (zip [1 ..] objects)
    get key d = lookup key d >>= either (const Nothing) Just . resolve own
    transparent d =
      maybe False (`notElem` [OName "None", ONull]) (get "SMask" d)
        || or [v < 1 | key <- ["ca", "CA"], Just v <- [get key d >>= decimal]]
        || maybe False (not . plainBlend) (get "BM" d)
    plainBlend = \case
      OArr (m : _) -> plainBlend m
      m -> m `elem` [OName "Normal", OName "Compatible", ONull]

warnings :: Doc -> Taken -> [Warning]
warnings doc t =
  [IntentMissing (tkPage t) | tkIntentMissing t]
    <> [NewRgb (tkPage t) | uses usesRgb]
    <> [NewTransparency (tkPage t) | uses usesTransparency]
  where
    uses f = either (const False) f (alone (tkSource t) (tkSourcePage t)) && not (any (either (const False) f . alone doc) (docPages doc))

-- ------------------------------------------------------------------ the document

-- | PDF/A and PDF/UA, when the XMP of the document declares them.
taggedConformance :: Doc -> [Text]
taggedConformance doc = case field "Metadata" (docCatalog doc) of
  Nothing -> []
  Just raw -> case decodeObjectStream (resolve (docObjects doc)) raw of
    Left _ -> []
    Right bytes -> [conformance | (conformance, ns) <- schemas, declared bytes ns]
  where
    schemas = [("PDF/A", "http://www.aiim.org/pdfa/ns/id/"), ("PDF/UA", "http://www.aiim.org/pdfua/ns/id/")]
    -- an XMP that is not read as XML declares what it names
    declared bytes ns = case Xml.parseXmlPacket bytes of
      Right (Just xml) -> named ns (Xml.docRoot xml)
      _ -> TE.encodeUtf8 ns `BS.isInfixOf` bytes
    named ns e =
      (Xml.elNs e == ns && Xml.elName e == "part")
        || any (\a -> Xml.atNs a == ns && Xml.atName a == "part") (Xml.elAttrs e)
        || or [named ns c | Xml.NElement c <- Xml.elChildren e]

tagged :: Doc -> Bool
tagged = isJust . field "StructTreeRoot" . docCatalog

{- | Whether the document has a digital signature: Perms in the catalog, the
first bit of SigFlags in AcroForm, which may be left out, or a signature
field with a value.
-}
signed :: Doc -> Bool
signed doc = maybe False (/= ONull) (look doc "Perms" (docCatalog doc)) || (form >>= look doc "SigFlags" >>= flag) == Just True || snd (signedIn (form >>= look doc "Fields") Nothing Nothing IntSet.empty)
  where
    form = look doc "AcroForm" (docCatalog doc)
    flag = \case
      OInt n -> Just (odd n)
      _ -> Nothing
    -- a field without its type or its value has those of the field it is in
    signedIn list kind value seen = foldl' (visit kind value) (seen, False) (fromMaybe [] (list >>= array))
    visit kind value (seen, found) raw
      | found || maybe False (`IntSet.member` seen) (objectNumber raw) = (seen, found)
      | otherwise =
          let o = deref doc raw
              kind' = (o >>= look doc "FT") <|> kind
              value' = (o >>= look doc "V") <|> value
              seen' = maybe seen (`IntSet.insert` seen) (objectNumber raw)
           in if kind' == Just (OName "Sig") && maybe False (/= ONull) value'
                then (seen', True)
                else signedIn (o >>= look doc "Kids") kind' value' seen'

{- | The titles of the bookmarks to each page object, in the order of the
outline: their Dest or the D of their GoTo action, as an array or a name.
-}
bookmarks :: Doc -> Map Int [Text]
bookmarks doc = Map.fromListWith (flip (<>)) (maybe [] (snd . walk IntSet.empty) (field "Outlines" (docCatalog doc) >>= \o -> deref doc o >>= field "First"))
  where
    walk seen raw = case (objectNumber raw, deref doc raw) of
      (Just k, Just item)
        | IntSet.notMember k seen ->
            let own = [(target, [title item]) | Just target <- [destination item]]
                visit (s, found) key = maybe (s, found) (fmap (found <>) . walk s) (field key item)
             in foldl' visit (IntSet.insert k seen, own) ["First", "Next"]
      _ -> (seen, [])
    title item = maybe "" text (look doc "Title" item >>= string)
    text s = case BS.stripPrefix "\xef\xbb\xbf" s of
      Just utf8 -> TE.decodeUtf8Lenient utf8
      Nothing -> fromMaybe (TE.decodeUtf8Lenient s) (pdfText s)
    destination item = (look doc "Dest" item <|> (look doc "A" item >>= goTo)) >>= page (4 :: Int)
    goTo action = if look doc "S" action == Just (OName "GoTo") then look doc "D" action else Nothing
    page depth = \case
      _ | depth == 0 -> Nothing
      OArr (ORef k : _) -> Just k
      ODict kvs -> lookup "D" kvs >>= deref doc >>= page (depth - 1)
      OName n -> look doc "Dests" (docCatalog doc) >>= look doc n >>= page (depth - 1)
      o -> string o >>= (`Map.lookup` named) >>= deref doc >>= page (depth - 1)
    named = Map.fromList (maybe [] (snd . names IntSet.empty) (look doc "Names" (docCatalog doc) >>= field "Dests"))
    names seen raw
      | maybe False (`IntSet.member` seen) (objectNumber raw) = (seen, [])
      | otherwise =
          let node = deref doc raw
              list key = fromMaybe [] (node >>= look doc key >>= array)
              own = pairs (list "Names")
           in foldl' (\(s, found) kid -> (found <>) <$> names s kid) (maybe seen (`IntSet.insert` seen) (objectNumber raw), own) (list "Kids")
    pairs = \case
      k : v : rest -> [(s, v) | Just s <- [deref doc k >>= string]] <> pairs rest
      _ -> []

-- ------------------------------------------------------------------ writing

{- | The objects of the outcome by their numbers, the trailer and what
changed on each page. The objects of the base keep their numbers, those
put in follow them, and those nothing names any more are left out.
-}
assemble :: Doc -> ByteString -> [Taken] -> (Objects, Obj, [ReplacedPage])
assemble doc newId taken = (IntMap.restrictKeys complete used, trailer, reports)
  where
    top = maybe 0 fst (IntMap.lookupMax (docObjects doc))
    (_, placed) = foldl' (\(next, acc) t -> let (next', objects) = place next t in (next', acc <> objects)) (top + 1, []) taken
    replaced = IntMap.union (IntMap.fromList placed) (withInstance (docObjects doc))
    present k = if IntMap.member k replaced then Just k else Nothing
    complete = IntMap.map (mapObj present (if tagged doc then untagged else id)) replaced
    trailer =
      mapObj present id . ODict $
        [e | e@(key, _) <- fields (docTrailer doc), key `notElem` ["Size", "Prev", "XRefStm", "Type", "W", "Index", "Length", "Filter", "DecodeParms", "DL", "ID"]]
          <> [("Size", OInt (toInteger (maybe 0 fst (IntSet.maxView used)) + 1))]
          <> [("ID", OArr [one, OHex newId]) | Just [Just one, _] <- [map (deref doc) <$> (look doc "ID" (docTrailer doc) >>= array)]]
    used = reachable complete [o | (key, o) <- fields (docTrailer doc), key /= "ID"]
    titles = bookmarks doc
    reports =
      [ ReplacedPage
          { rgPage = tkPage t,
            rgAnnotations = annotations doc (tkBase t),
            rgSourceAnnotations = annotations (tkSource t) (tkSourcePage t),
            rgDropped = [key | key <- aboutContent, isJust (field key (pageDictionary (tkBase t)))],
            rgBookmarks = Map.findWithDefault [] (tkObject t) titles
          }
      | t <- taken
      ]
    annotations d p = maybe 0 length (look d "Annots" (pageDictionary p) >>= array)
    -- the XMP with the new instance ID, not compressed, as PDF/X-4 has it
    withInstance objects = fromMaybe objects $ do
      raw <- field "Metadata" (docCatalog doc)
      k <- objectNumber raw
      OStream kvs _ <- IntMap.lookup k objects
      bytes <- either (const Nothing) Just (decodeObjectStream (resolve objects) raw)
      let new = Xml.mapXmlPacket (setInstance ("uuid:" <> TE.encodeUtf8 (uuidText newId))) bytes
      if new == bytes then Nothing else Just (IntMap.insert k (OStream [e | e@(key, _) <- kvs, key `notElem` ["Filter", "DecodeParms", "DL"]] new) objects)

-- | The entries of a page that are about its old content.
aboutContent :: [Text]
aboutContent = ["Thumb", "PieceInfo", "LastModified"]

-- | The page object with the content and the resources put in, and their objects numbered from the number given.
place :: Int -> Taken -> (Int, [(Int, Obj)])
place next t = (next + 1 + length own, (tkObject t, ODict page) : (next, content) : [(numbers Map.! k, renumbered o) | (k, o) <- own])
  where
    imported = tkImported t
    own = ipObjects imported
    numbers = Map.fromList (zip (map fst own) [next + 1 ..])
    renumbered = fmap (\k -> Map.findWithDefault 0 k numbers)
    content = OStream [("Filter", OName "FlateDecode")] (flate (ipContent imported))
    page =
      [e | e@(key, _) <- fields (pageDictionary (tkBase t)), key `notElem` (["Contents", "Resources", "Group", "Annots", "StructParents"] <> aboutContent)]
        <> [("Contents", ORef next), ("Resources", renumbered (ipResources imported))]
        <> [("Group", renumbered g) | Just g <- [ipGroup imported]]

{- | A dictionary without what ties it to the structure tree: the tree and
MarkInfo of the catalog, the key of a page and of an annotation in the
parent tree, and the element of a bookmark or an action.
-}
untagged :: [(Text, Obj)] -> [(Text, Obj)]
untagged kvs = filter ((`notElem` keys) . fst) kvs
  where
    has key = isJust (lookup key kvs)
    typed t = lookup "Type" kvs == Just (OName t)
    keys =
      ["StructTreeRoot" | typed "Catalog"]
        <> ["MarkInfo" | typed "Catalog"]
        <> ["StructParents" | typed "Page"]
        <> ["StructParent" | has "Rect", has "Subtype"]
        <> ["SE" | has "Title"]
        <> ["SD" | lookup "S" kvs == Just (OName "GoTo")]

{- | An object with its references renumbered (null for Nothing), its
dictionaries changed, and its strings in hexadecimal unless they are
printable ASCII: a literal string does not keep the byte 0D. The
dictionary of a stream is not changed otherwise, nor are its bytes (I1).
-}
mapObj :: (Int -> Maybe Int) -> ([(Text, Obj)] -> [(Text, Obj)]) -> Obj -> Obj
mapObj number change = go
  where
    go = \case
      ODict kvs -> ODict (map (fmap go) (change kvs))
      OArr xs -> OArr (map go xs)
      OStream kvs body -> OStream [(k, go v) | (k, v) <- kvs, k /= "Length"] body
      ORef k -> maybe ONull ORef (number k)
      OStr s | BS.any (\w -> w < 0x20 || w > 0x7e) s -> OHex s
      o -> o

-- | The numbers of the objects that the roots reach.
reachable :: Objects -> [Obj] -> IntSet.IntSet
reachable objects = foldl' visit IntSet.empty
  where
    visit seen = \case
      ORef k
        | IntSet.notMember k seen, Just o <- IntMap.lookup k objects -> visit (IntSet.insert k seen) o
        | otherwise -> seen
      OArr xs -> foldl' visit seen xs
      o -> foldl' visit seen (map snd (fields o))

-- | Every value in a value, itself first, without following references.
values :: ObjOf r -> [ObjOf r]
values o =
  o : case o of
    OArr xs -> concatMap values xs
    ODict kvs -> concatMap (values . snd) kvs
    OStream kvs _ -> concatMap (values . snd) kvs
    _ -> []

dictionaries :: Obj -> [[(Text, Obj)]]
dictionaries o = [fields v | v <- values o, not (null (fields v))]

-- ------------------------------------------------------------------ XMP and plates.json

{- | An XMP packet in UTF-8 with the value of each InstanceID replaced, as
an element or an attribute, whatever its prefix. The rest keeps its bytes.
-}
setInstance :: ByteString -> ByteString -> ByteString
setInstance value = BL.toStrict . B.toLazyByteString . go
  where
    go bytes = case BS.breakSubstring ":InstanceID" bytes of
      (before, found)
        | BS.null found -> B.byteString before
        | otherwise ->
            let (key, rest) = BS.splitAt 11 found
                (space, rest') = BS.span (`elem` [9, 10, 13, 32]) rest
                kept = B.byteString before <> B.byteString key
                endTag = "/" `BS.isPrefixOf` snd (BS.breakEnd (== 60) before)
             in case BS.uncons rest' of
                  _ | endTag -> kept <> go rest
                  Just (62, r) -> kept <> B.byteString space <> ">" <> B.byteString value <> go (BS.dropWhile (/= 60) r)
                  Just (61, r)
                    | (space', r') <- BS.span (`elem` [9, 10, 13, 32]) r,
                      Just (quote, inside) <- BS.uncons r',
                      quote `elem` [34, 39] ->
                        kept <> B.byteString space <> "=" <> B.byteString space' <> B.word8 quote <> B.byteString value <> go (BS.dropWhile (/= quote) inside)
                  _ -> kept <> go rest

-- | The pdfSha256 of a plates.json. Only the key of the object itself is read, not one inside it.
platesHash :: ByteString -> Maybe ByteString
platesHash bytes = uncurry (slice bytes) <$> hashSpan bytes

{- | A plates.json with another pdfSha256 and without the plates of the
names; the rest keeps its bytes.
-}
renewPlates :: ByteString -> Set Text -> ByteString -> Maybe ByteString
renewPlates new names bytes = do
  hash <- hashSpan bytes
  pure (foldr put bytes (sortOn fst ((hash, new) : maybe [] without (member bytes "plates" =<< jsonStart bytes))))
  where
    -- from the last one, so that the places of those before it stay
    put ((a, b), value) file = BS.take a file <> value <> BS.drop b file
    without (a, b)
      | length left == length entries = []
      | otherwise = [((a, b), "[" <> BS.intercalate "," (map (uncurry (slice bytes)) left) <> "]")]
      where
        entries = jsonItems bytes a
        left = [entry | entry@(start, _) <- entries, maybe True (`Set.notMember` names) (nameOf start)]
    nameOf start = member bytes "name" start >>= \(a, b) -> jsonText (slice bytes (a + 1) (b - 1))

-- | The place of the digits of pdfSha256, inside its quotes.
hashSpan :: ByteString -> Maybe (Int, Int)
hashSpan bytes = do
  (a, b) <- member bytes "pdfSha256" =<< jsonStart bytes
  if BS.indexMaybe bytes a == Just 34 && b > a + 1 then Just (a + 1, b - 1) else Nothing

slice :: ByteString -> Int -> Int -> ByteString
slice bytes a b = BS.take (b - a) (BS.drop a bytes)

jsonStart :: ByteString -> Maybe Int
jsonStart = BS.elemIndex 123

-- | The place of the value of a key of the JSON object that starts there.
member :: ByteString -> ByteString -> Int -> Maybe (Int, Int)
member bytes key at = listToMaybe (mapMaybe value (if BS.indexMaybe bytes at == Just 123 then jsonItems bytes at else []))
  where
    value (a, b) = do
      34 <- BS.indexMaybe bytes a
      end <- jsonStringEnd bytes (a + 1)
      let colon = jsonSkip bytes (end + 1)
      if slice bytes (a + 1) end == key && BS.indexMaybe bytes colon == Just 58
        then Just (jsonSkip bytes (colon + 1), b)
        else Nothing

-- | The places of what the commas part in the JSON array or object that starts there, without the spaces around.
jsonItems :: ByteString -> Int -> [(Int, Int)]
jsonItems bytes at = go (jsonSkip bytes (at + 1))
  where
    go a = case itemEnd (0 :: Int) a of
      Nothing -> []
      Just b -> [(a, trimmed a b) | b > a] <> if BS.indexMaybe bytes b == Just 44 then go (jsonSkip bytes (b + 1)) else []
    trimmed a b = a + BS.length (BS.dropWhileEnd jsonSpace (slice bytes a b))
    itemEnd depth i =
      BS.indexMaybe bytes i >>= \case
        34 -> jsonStringEnd bytes (i + 1) >>= itemEnd depth . (+ 1)
        w
          | w == 123 || w == 91 -> itemEnd (depth + 1) (i + 1)
          | depth == 0 && (w == 44 || w == 125 || w == 93) -> Just i
          | w == 125 || w == 93 -> itemEnd (depth - 1) (i + 1)
          | otherwise -> itemEnd depth (i + 1)

jsonSpace :: Word8 -> Bool
jsonSpace = (`elem` [9, 10, 13, 32])

jsonSkip :: ByteString -> Int -> Int
jsonSkip bytes i = i + BS.length (BS.takeWhile jsonSpace (BS.drop i bytes))

-- | The place of the quote that ends the JSON string whose content starts there.
jsonStringEnd :: ByteString -> Int -> Maybe Int
jsonStringEnd bytes i =
  BS.indexMaybe bytes i >>= \case
    34 -> Just i
    92 -> jsonStringEnd bytes (i + 2)
    _ -> jsonStringEnd bytes (i + 1)

-- | The text of a JSON string from what is between its quotes.
jsonText :: ByteString -> Maybe Text
jsonText = either (const Nothing) (fmap T.pack . unescaped . T.unpack) . TE.decodeUtf8'
  where
    unescaped = \case
      [] -> Just []
      '\\' : 'u' : rest -> do
        (high, after) <- unit rest
        case after of
          '\\' : 'u' : rest'
            | high >= 0xD800 && high < 0xDC00,
              Just (low, after') <- unit rest',
              low >= 0xDC00 && low < 0xE000 ->
                (chr (0x10000 + (high - 0xD800) * 0x400 + (low - 0xDC00)) :) <$> unescaped after'
          _ -> (chr high :) <$> unescaped after
      '\\' : c : rest -> (:) <$> lookup c escapes <*> unescaped rest
      c : rest -> (c :) <$> unescaped rest
    escapes = [('"', '"'), ('\\', '\\'), ('/', '/'), ('b', '\b'), ('f', '\f'), ('n', '\n'), ('r', '\r'), ('t', '\t')]
    unit text = case splitAt 4 text of
      (digits, rest) | length digits == 4 && all isHexDigit digits -> Just (foldl' (\n c -> n * 16 + digitToInt c) 0 digits, rest)
      _ -> Nothing

hexSha :: ByteString -> ByteString
hexSha bytes = BL.toStrict (B.toLazyByteString (foldMap B.word8HexFixed (BS.unpack (sha256 bytes))))
