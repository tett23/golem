{- | The structure tree of a PDF read from its bytes, as text (root ADR
0495): the reader of the golem-driver tests (their Support module), copied
here so that the tests of golem-pdf check what the PDF they write holds
without a golem-* dependency (root ADR 0494).
-}
module StructureReader
  ( PdfValue (..),
    pdfTokens,
    pdfValue,
    pdfIndirect,
    pdfStructureText,
  )
where

import Codec.Compression.Zlib qualified as Z
import Data.ByteString qualified as BS
import Data.ByteString.Char8 qualified as BC
import Data.ByteString.Lazy qualified as BL
import Data.Char (isDigit)
import Data.List (groupBy)
import Data.Map.Strict qualified as Map
import Data.Maybe (catMaybes, fromMaybe, listToMaybe)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Numeric (readHex)

-- | A value of a PDF object, as far as the tests read one.
data PdfValue
  = PdfDict [(BS.ByteString, PdfValue)]
  | PdfArray [PdfValue]
  | PdfRef Int
  | PdfAtom BS.ByteString
  deriving stock (Eq, Show)

-- | The tokens of PDF syntax: delimiters, names, numbers, keywords, strings.
pdfTokens :: BS.ByteString -> [BS.ByteString]
pdfTokens b0 = case BC.uncons (BC.dropWhile isWhite b0) of
  Nothing -> []
  Just (c, rest)
    | c == '%' -> pdfTokens (BC.dropWhile (/= '\n') rest)
    | c == '<', Just ('<', r) <- BC.uncons rest -> "<<" : pdfTokens r
    | c == '>', Just ('>', r) <- BC.uncons rest -> ">>" : pdfTokens r
    | c == '<' -> let (h, r) = BC.break (== '>') rest in ("<" <> h <> ">") : pdfTokens (BS.drop 1 r)
    | c == '[' || c == ']' -> BC.singleton c : pdfTokens rest
    | c == '(' -> let (s, r) = literal (1 :: Int) rest "" in ("(" <> s) : pdfTokens r
    | otherwise ->
        let (t, r) = BC.break (\x -> isWhite x || x `elem` ("/<>[]()%" :: String)) rest
         in (BC.singleton c <> t) : pdfTokens r
  where
    isWhite x = x `elem` (" \t\r\n\f\0" :: String)
    literal depth b acc = case BC.uncons b of
      Nothing -> (acc, "")
      Just ('\\', r) -> literal depth (BS.drop 1 r) (acc <> "\\" <> BS.take 1 r)
      Just ('(', r) -> literal (depth + 1) r (acc <> "(")
      Just (')', r)
        | depth == 1 -> (acc <> ")", r)
        | otherwise -> literal (depth - 1) r (acc <> ")")
      Just (x, r) -> literal depth r (BC.snoc acc x)

-- | The first value of the tokens, and the tokens after it.
pdfValue :: [BS.ByteString] -> Maybe (PdfValue, [BS.ByteString])
pdfValue = \case
  "<<" : rest -> dict [] rest
  "[" : rest -> array [] rest
  a : b : "R" : rest | Just (n, "") <- BC.readInt a, Just _ <- BC.readInt b -> Just (PdfRef n, rest)
  t : rest | t `notElem` [">>", "]"] -> Just (PdfAtom t, rest)
  _ -> Nothing
  where
    dict acc = \case
      ">>" : rest -> Just (PdfDict (reverse acc), rest)
      k : rest | "/" `BS.isPrefixOf` k -> do
        (v, rest') <- pdfValue rest
        dict ((k, v) : acc) rest'
      _ -> Nothing
    array acc = \case
      "]" : rest -> Just (PdfArray (reverse acc), rest)
      ts -> do
        (v, rest) <- pdfValue ts
        array (v : acc) rest

{- | The objects of a PDF by number, found by its xref table: the value of
each, and the data of its stream, inflated when the stream is Flate.
-}
pdfIndirect :: BS.ByteString -> Map.Map Int (PdfValue, Maybe BS.ByteString)
pdfIndirect pdf = Map.fromList [(n, object n o end) | (n, o, end) <- zip3 [1 ..] offsets (drop 1 offsets <> [xrefAt])]
  where
    xrefAt = maybe 0 fst (BC.readInt (BC.dropWhile (not . isDigit) (snd (BS.breakSubstring "startxref" (BS.drop (BS.length pdf - 64) pdf)))))
    count = maybe 0 fst (BC.readInt (BS.drop (BS.length "xref\n0 ") (BS.drop xrefAt pdf)))
    entries = BS.drop 1 (BC.dropWhile (/= '\n') (BS.drop (BS.length "xref\n") (BS.drop xrefAt pdf)))
    offsets = [maybe 0 fst (BC.readInt (BS.take 10 (BS.drop (20 * i) entries))) | i <- [1 .. count - 1]]
    object n o end =
      let body = BS.drop (BS.length (BC.pack (show n) <> " 0 obj\n")) (BS.take (end - o) (BS.drop o pdf))
       in case BS.breakSubstring "\nstream\n" body of
            (dict, rest)
              | not (BS.null rest) ->
                  let v = maybe (PdfAtom "null") fst (pdfValue (pdfTokens dict))
                      len = case lookup "/Length" (dictEntries v) of
                        Just (PdfAtom l) | Just (k, _) <- BC.readInt l -> k
                        _ -> 0
                      raw = BS.take len (BS.drop (BS.length "\nstream\n") rest)
                      inflated
                        | lookup "/Filter" (dictEntries v) == Just (PdfAtom "/FlateDecode") = BL.toStrict (Z.decompress (BL.fromStrict raw))
                        | otherwise = raw
                   in (v, Just inflated)
            _ -> (maybe (PdfAtom "null") fst (pdfValue (pdfTokens (fst (BS.breakSubstring "\nendobj" body)))), Nothing)
    dictEntries = \case
      PdfDict kvs -> kvs
      _ -> []

-- | The text of a string token: a literal or hexadecimal string, as UTF-8 or as UTF-16BE after a byte order mark.
pdfStringText :: BS.ByteString -> T.Text
pdfStringText tok = case BC.uncons tok of
  Just ('(', r) -> decode (unescape (BS.take (BS.length r - 1) r))
  Just ('<', r) -> decode (unhex (BS.take (BS.length r - 1) r))
  _ -> TE.decodeUtf8 tok
  where
    decode b
      | BS.take 2 b == BS.pack [0xFE, 0xFF] = TE.decodeUtf16BE (BS.drop 2 b)
      | otherwise = TE.decodeUtf8 b
    unescape b = case BC.uncons b of
      Nothing -> ""
      Just ('\\', r) -> BS.take 1 r <> unescape (BS.drop 1 r)
      Just (c, r) -> BC.cons c (unescape r)
    unhex b = BS.pack [fromIntegral (hexDigits (BS.take 2 (BS.drop i b))) | i <- [0, 2 .. BS.length b - 2]]

-- | A hexadecimal number; 0 when it is not one.
hexDigits :: BS.ByteString -> Int
hexDigits b = case readHex (BC.unpack b) of
  [(n, "")] -> n
  _ -> 0

-- | A line of the structure tree read from a PDF: an element, a leaf with its text, or the link annotations of a link.
data StructLine
  = ElementLine T.Text
  | LeafLine T.Text
  | AnnotLine Int
  deriving stock (Eq, Show)

{- | The structure tree of a PDF read from its bytes, each line with its
depth: from the StructTreeRoot of the catalog, each element with its type
(/S), language (/Lang), alternate text (/Alt), ID and attributes (/A, the
owner /O first, then the other entries in the order written), and its kids
in order; the marked content of a kid run of the same element as one leaf
whose text is that of the glyphs they draw (by the ToUnicode entries of
their fonts, or their ActualText); a run of OBJR kids as one line of their
number (root ADR 0495 I4).
-}
pdfStructureLines :: BS.ByteString -> [(Int, StructLine)]
pdfStructureLines pdf = concat [element 0 (deref k) | Just root <- [get "/StructTreeRoot" catalog], k <- kids root]
  where
    objs = pdfIndirect pdf
    value n = maybe (PdfAtom "null") fst (Map.lookup n objs)
    deref = \case
      PdfRef n -> value n
      v -> v
    raw k = \case
      PdfDict kvs -> lookup k kvs
      _ -> Nothing
    get k v = deref <$> raw k v
    trailerRoot = case pdfValue (pdfTokens (snd (BS.breakSubstring "<<" (snd (BS.breakSubstring "trailer" pdf))))) of
      Just (t, _) | Just (PdfRef n) <- raw "/Root" t -> n
      _ -> 1
    catalog = value trailerRoot
    pages = case get "/Kids" =<< get "/Pages" catalog of
      Just (PdfArray ks) -> [n | PdfRef n <- ks]
      _ -> []
    pageIndex = Map.fromList (zip pages [0 :: Int ..])
    texts = Map.fromList [((i, m), t) | (i, p) <- zip [0 ..] pages, (m, t) <- Map.toList (pageMarkedTexts objs (value p))]
    kids e = case get "/K" e of
      Just (PdfArray ks) -> ks
      Just k -> [k]
      Nothing -> []
    name = \case
      Just (PdfAtom a) -> TE.decodeUtf8 (BS.drop 1 a)
      _ -> ""
    atom k e = case raw k e of
      Just (PdfAtom a) -> Just a
      _ -> Nothing
    element depth e =
      let pg = case raw "/Pg" e of
            Just (PdfRef p) -> Map.lookup p pageIndex
            _ -> Nothing
          kind k = case k of
            PdfRef n | Just (PdfAtom "/StructElem") <- get "/Type" (value n) -> Left (value n)
            PdfAtom a | Just (m, _) <- BC.readInt a -> Right (Just (pg, m))
            PdfDict _
              | get "/Type" k == Just (PdfAtom "/MCR"), Just (PdfRef p) <- raw "/Pg" k, Just m <- atom "/MCID" k, Just (mcid, _) <- BC.readInt m -> Right (Just (Map.lookup p pageIndex, mcid))
              | get "/Type" k == Just (PdfAtom "/OBJR") -> Right Nothing
            _ -> Right (Just (Nothing, -1))
          runs = groupBy sameRun (map kind (kids e))
          sameRun (Right (Just _)) (Right (Just _)) = True
          sameRun (Right Nothing) (Right Nothing) = True
          sameRun _ _ = False
          kidLines = \case
            [Left c] -> element (depth + 1) c
            run@(Right (Just _) : _) -> [(depth + 1, LeafLine (T.concat [Map.findWithDefault "" (p, m) texts | Right (Just (Just p, m)) <- run]))]
            run -> [(depth + 1, AnnotLine (length run))]
          attrs = case get "/A" e of
            Just (PdfArray as) -> map deref as
            Just a -> [a]
            Nothing -> []
          attrText a = " /" <> name (raw "/O" a) <> T.concat [" " <> TE.decodeUtf8 k <> " " <> TE.decodeUtf8 (objectText v) | PdfDict kvs <- [a], (k, v) <- kvs, k /= "/O"]
          line =
            name (raw "/S" e)
              <> T.concat [" Lang=" <> pdfStringText t | Just t <- [atom "/Lang" e]]
              <> T.concat [" Alt=\"" <> pdfStringText t <> "\"" | Just t <- [atom "/Alt" e]]
              <> T.concat [" ID=" <> pdfStringText t | Just t <- [atom "/ID" e]]
              <> T.concat (map attrText attrs)
       in (depth, ElementLine line) : concatMap kidLines runs
    objectText = \case
      PdfDict kvs -> "<<" <> BS.concat [" " <> k <> " " <> objectText v | (k, v) <- kvs] <> " >>"
      PdfArray vs -> "[" <> BS.intercalate " " (map objectText vs) <> "]"
      PdfRef n -> BC.pack (show n) <> " 0 R"
      PdfAtom a -> a

-- | 'pdfStructureLines' as text: each line indented by its depth, a leaf quoted.
pdfStructureText :: BS.ByteString -> T.Text
pdfStructureText pdf = T.unlines [T.replicate depth "  " <> text l | (depth, l) <- pdfStructureLines pdf]
  where
    text = \case
      ElementLine t -> t
      LeafLine t -> "\"" <> t <> "\""
      AnnotLine n -> "OBJR " <> T.pack (show n)

{- | The text each marked content of a page draws, by MCID: its glyphs by
the ToUnicode entries of their fonts (U+FFFD for a glyph without one), the
replacement of an ActualText span in place of what it holds, an image
"[image]" and a form "[form]".
-}
pageMarkedTexts :: Map.Map Int (PdfValue, Maybe BS.ByteString) -> PdfValue -> Map.Map Int T.Text
pageMarkedTexts objs page = Map.fromListWith (flip (<>)) (go "" [] (BC.lines content))
  where
    value n = maybe (PdfAtom "null") fst (Map.lookup n objs)
    streamOf = \case
      Just (PdfRef n) -> fromMaybe "" (snd =<< Map.lookup n objs)
      _ -> ""
    lookupIn k = lookup k . entriesOf
    entriesOf = \case
      PdfDict kvs -> kvs
      _ -> []
    content = streamOf (lookupIn "/Contents" page)
    resources = fromMaybe (PdfDict []) (lookupIn "/Resources" page)
    fontRefs = maybe [] entriesOf (lookupIn "/Font" resources)
    unicode = Map.fromList [(k, cmapEntries (streamOf (lookupIn "/ToUnicode" (deref r)))) | (k, r) <- fontRefs]
    xobjects = Map.fromList [(k, lookupIn "/Subtype" (deref r)) | (k, r) <- maybe [] entriesOf (lookupIn "/XObject" resources)]
    deref = \case
      PdfRef n -> value n
      v -> v
    xobjectText = \case
      Just (Just (PdfAtom "/Image")) -> "[image]"
      Just (Just (PdfAtom "/Form")) -> "[form]"
      _ -> ""
    go :: BS.ByteString -> [Maybe Int] -> [BS.ByteString] -> [(Int, T.Text)]
    go _ _ [] = []
    go font stack (l : rest) =
      let ts = pdfTokens l
          -- the MCID of the marked content the line is in, outside an ActualText span
          leaf
            | Just (-1) `elem` stack = Nothing
            | otherwise = listToMaybe (catMaybes stack)
          emit t = [(m, t) | Just m <- [leaf]]
       in case reverse ts of
            "BDC" : _
              | ("/MCID" : m : _) <- dropWhile (/= "/MCID") ts, Just (mcid, _) <- BC.readInt m -> (mcid, "") : go font (Just mcid : stack) rest
              | ("/ActualText" : t : _) <- dropWhile (/= "/ActualText") ts -> emit (pdfStringText t) <> go font (Just (-1) : stack) rest
              | otherwise -> go font (Nothing : stack) rest
            ["EMC"] -> go font (drop 1 stack) rest
            "Tj" : g : _ -> emit (Map.findWithDefault "\xFFFD" (hexDigits (BS.drop 1 (BS.take (BS.length g - 1) g))) (Map.findWithDefault Map.empty font unicode)) <> go font stack rest
            _
              | ("Do" : x : _) <- dropWhile (/= "Do") (reverse ts) -> emit (xobjectText (Map.lookup x xobjects)) <> go font stack rest
              | (f : _ : "Tf" : _) <- dropWhile (not . ("/" `BS.isPrefixOf`)) (dropWhile (/= "BT") ts) -> go f stack rest
              | otherwise -> go font stack rest

-- | The bfchar entries of a ToUnicode CMap: glyph to text.
cmapEntries :: BS.ByteString -> Map.Map Int T.Text
cmapEntries cmap = Map.fromList (go False (BC.lines cmap))
  where
    go _ [] = []
    go inside (l : rest)
      | "beginbfchar" `BS.isSuffixOf` l = go True rest
      | l == "endbfchar" = go False rest
      | inside, [c, t] <- BC.words l = (hexDigits (strip c), TE.decodeUtf16BE (unhex (strip t))) : go inside rest
      | otherwise = go inside rest
    strip = BC.filter (`notElem` ("<>" :: String))
    unhex b = BS.pack [fromIntegral (hexDigits (BS.take 2 (BS.drop i b))) | i <- [0, 2 .. BS.length b - 2]]
