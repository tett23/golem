{- | Unified manuscript conversion (root ADR 0666):
converts Markdown (GFM / Zenn), LaTeX, and standalone TikZ into a shared
intermediate representation and writes a Golem @.gm@ source with a single
writer, preserving unsupported syntax and preambles byte-for-byte.
-}
module Golem.Markdown.Convert
  ( MarkdownDialect (..),
    Dialect (..),
    ByteSpan (..),
    FigureSpec (..),
    IRBlockValue (..),
    IRBlock (..),
    ConversionWarning (..),
    importManuscript,
    writeGm,
  )
where

import Control.Monad (when)
import Control.Monad.State.Strict (State, evalState, get, put)
import Data.ByteString (ByteString)
import Data.ByteString qualified as BS
import Data.ByteString.Builder (Builder)
import Data.ByteString.Builder qualified as B
import Data.ByteString.Lazy qualified as BL
import Data.Char (isAscii, isAsciiLower, isAsciiUpper, isDigit)
import Data.Maybe (catMaybes, fromMaybe, mapMaybe)
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Golem.Markdown.Generated qualified as MdGen
import Golem.Markdown.Import (convertMarkdown, importMarkdown)
import Golem.Markdown.LaTeX.Generated qualified as TexGen
import Golem.Markdown.LaTeX.Syntax
import Golem.Markdown.Math (ProsePart (..), mathCommand, proseWithMath)
import Golem.Markdown.Parse (parseMarkdownWith)
import Golem.Markdown.Syntax (MdSegment (..))
import Golem.Markdown.TikZ.Generated qualified as TikzGen
import Golem.Markdown.TikZ.Syntax (TikzItem (..))
import Golem.Markdown.Tree (Alignment (..), BlockOf (..), Inline (..), ItemOf (..), ListKind (..))
import Golem.Syntax.Diagnostic (Diagnostic, Severity (..), diagnostic)
import Golem.Syntax.Span (FileId, mkSpan)
import Peg.Runtime (Pos (..), Span (..))

data MarkdownDialect = Gfm | Zenn
  deriving stock (Eq, Ord, Show)

data Dialect
  = Markdown !MarkdownDialect
  | Latex
  | Tikz
  deriving stock (Eq, Ord, Show)

data ByteSpan = ByteSpan
  { byteSpanStart :: !Int,
    byteSpanEnd :: !Int
  }
  deriving stock (Eq, Ord, Show)

data FigureSpec
  = FigureFile !Text !Text !Bool
  | FigureTikz !(Maybe Text) !Text !Text !Bool
  deriving stock (Eq, Show)

data IRBlockValue
  = IRParagraph !Text
  | IRHeading !Int !Text
  | IRItems !ListKind ![[IRBlock]]
  | IRTable ![Alignment] ![[Text]]
  | IRCode !(Maybe Text) !(Maybe Text) !Text
  | IRMath !Text
  | IRFigure !FigureSpec
  | IRThematicBreak
  | IRNote !Text ![IRBlock]
  | IRLabel !Text
  | IRRaw !ByteSpan !Text
  | IRPreamble !ByteSpan
  deriving stock (Eq, Show)

data IRBlock = IRBlock
  { irSource :: !ByteSpan,
    irValue :: !IRBlockValue
  }
  deriving stock (Eq, Show)

data ConversionWarning = ConversionWarning
  { cwCode :: !Text,
    cwSource :: !ByteSpan,
    cwOutput :: !ByteSpan,
    cwReason :: !Text
  }
  deriving stock (Eq, Show)

-- ------------------------------------------------------------ entry point

{- | Convert UTF-8 input bytes of the given dialect into a Golem source,
structured conversion warnings (with input and output byte spans), and
diagnostics for CLI reporting.
-}
importManuscript ::
  Dialect ->
  [Text] ->
  FileId ->
  ByteString ->
  (Maybe ByteString, [ConversionWarning], [Diagnostic])
importManuscript dialect figureAlts fid bytes = case TE.decodeUtf8' bytes of
  Left _ ->
    let at = invalidUtf8 bytes
     in (Nothing, [], [diagnostic "G10001" Error (mkSpan fid at at) "入力を UTF-8 として読めません"])
  Right text -> case dialect of
    Markdown Gfm ->
      let _ = MdGen.parse text
          (mOut, ds) = importMarkdown fid bytes
       in (fmap TE.encodeUtf8 mOut, [], ds)
    Markdown Zenn ->
      let (blocks, extraDs) = parseZennBlocks fid figureAlts text
          (outBytes, ws) = writeGm bytes blocks
          ds = extraDs <> map (warningToDiagnostic fid) ws
       in (Just outBytes, ws, ds)
    Latex ->
      let blocks = parseLatexBlocks figureAlts bytes text
          (outBytes, ws) = writeGm bytes blocks
          ds = map (warningToDiagnostic fid) ws
       in (Just outBytes, ws, ds)
    Tikz ->
      let blocks = parseTikzBlocks figureAlts bytes text
          (outBytes, ws) = writeGm bytes blocks
          ds = map (warningToDiagnostic fid) ws
       in (Just outBytes, ws, ds)

warningToDiagnostic :: FileId -> ConversionWarning -> Diagnostic
warningToDiagnostic fid cw =
  let sp = cwSource cw
   in diagnostic
        (cwCode cw)
        Warning
        (mkSpan fid (byteSpanStart sp) (byteSpanEnd sp))
        (cwReason cw)

-- | The offset of the first byte that is not part of a UTF-8 sequence.
invalidUtf8 :: ByteString -> Int
invalidUtf8 bs = go 0
  where
    n = BS.length bs
    at = BS.index bs
    cont i lo hi = i < n && at i >= lo && at i <= hi
    go i
      | i >= n = n
      | b < 0x80 = go (i + 1)
      | b >= 0xC2 && b <= 0xDF = if cont (i + 1) 0x80 0xBF then go (i + 2) else i
      | b == 0xE0 = three 0xA0 0xBF
      | b == 0xED = three 0x80 0x9F
      | b >= 0xE1 && b <= 0xEF = three 0x80 0xBF
      | b == 0xF0 = four 0x90 0xBF
      | b == 0xF4 = four 0x80 0x8F
      | b >= 0xF1 && b <= 0xF3 = four 0x80 0xBF
      | otherwise = i
      where
        b = at i
        three lo hi = if cont (i + 1) lo hi && cont (i + 2) 0x80 0xBF then go (i + 3) else i
        four lo hi = if cont (i + 1) lo hi && cont (i + 2) 0x80 0xBF && cont (i + 3) 0x80 0xBF then go (i + 4) else i

-- ------------------------------------------------------------ .gm writer

data WriteState = WriteState
  { wsPos :: !Int,
    wsBuilder :: !Builder,
    wsWarnings :: ![ConversionWarning],
    wsLastEndedNewline :: !Bool,
    wsHasOutput :: !Bool
  }

{- | Single .gm writer for all dialects. Emits Raw and Preamble blocks by
slicing the original UTF-8 input bytes directly.
-}
writeGm :: ByteString -> [IRBlock] -> (ByteString, [ConversionWarning])
writeGm inputBytes blocks =
  let finalSt = execWrite (mapM_ emitTop blocks)
      outBytes = BL.toStrict (B.toLazyByteString (wsBuilder finalSt))
   in (outBytes, reverse (wsWarnings finalSt))
  where
    execWrite act = evalState (act >> get) (WriteState 0 mempty [] False False)

    emitTop blk = do
      st <- get
      whenSep st
      emitBlock 0 blk

    whenSep st
      | not (wsHasOutput st) = pure ()
      | wsLastEndedNewline st = emitBytes "\n"
      | otherwise = emitBytes "\n\n"

    emitBytes bs = do
      st <- get
      let len = BS.length bs
          endedNl = not (BS.null bs) && BS.last bs == 10
      put
        st
          { wsPos = wsPos st + len,
            wsBuilder = wsBuilder st <> B.byteString bs,
            wsLastEndedNewline = endedNl,
            wsHasOutput = True
          }

    emitText t = emitBytes (TE.encodeUtf8 t)

    addWarning code src out reason = do
      st <- get
      put st {wsWarnings = ConversionWarning code src out reason : wsWarnings st}

    emitBlock indent blk =
      let sp = irSource blk
          pad = T.replicate indent "  "
       in case irValue blk of
            IRParagraph t ->
              let ls = T.splitOn "\n" t
               in emitText (T.intercalate "\n" (map (prefixPad pad) ls) <> "\n")
            IRHeading lvl t ->
              emitText (pad <> T.replicate (max 1 (min 6 lvl)) "#" <> " " <> t <> "\n")
            IRThematicBreak ->
              emitText (pad <> "---\n")
            IRLabel lbl ->
              emitText (pad <> "@label " <> argument lbl <> "\n")
            IRCode mLang mCap body -> do
              case mCap of
                Just cap | not (T.null cap) -> emitText (pad <> "@caption " <> escapeBody cap <> "\n")
                _ -> pure ()
              let lang = maybe "" validLang mLang
                  bodyLines = stripTrailingEmpty (T.splitOn "\n" (normalizeNewlines body))
              safeLines <- mapM (guardCodeLine sp) bodyLines
              let outLines = (pad <> "```" <> lang) : map (prefixPad pad) safeLines <> [pad <> "```"]
              emitText (T.intercalate "\n" outLines <> "\n")
            IRMath body ->
              let bodyLines = stripTrailingEmpty (T.splitOn "\n" (normalizeNewlines (stripAround body)))
                  outLines = (pad <> "@math") : (pad <> "```tex") : map (prefixPad pad) bodyLines <> [pad <> "```"]
               in emitText (T.intercalate "\n" outLines <> "\n")
            IRFigure spec -> case spec of
              FigureFile path alt warnMissing -> do
                outStart <- wsPos <$> get
                emitText (pad <> "@figure " <> argument path <> " alt=" <> quoted alt <> "\n")
                outEnd <- wsPos <$> get
                when (warnMissing && T.null alt) $
                  addWarning "G10101" sp (ByteSpan outStart outEnd) "図の代替文が指定されていません（空の alt を出力しました）"
              FigureTikz mOpts alt body warnMissing -> do
                emitText (pad <> "@math\n")
                outStart <- wsPos <$> get
                let optsAttr = maybe "" (\o -> " options=" <> quoted o) mOpts
                    bodyLines = stripTrailingEmpty (T.splitOn "\n" (normalizeNewlines (stripEdgeNewlines body)))
                    outLines = (pad <> "```tikz" <> optsAttr <> " alt=" <> quoted alt) : map (prefixPad pad) bodyLines <> [pad <> "```"]
                emitText (T.intercalate "\n" outLines <> "\n")
                outEnd <- wsPos <$> get
                when (warnMissing && T.null alt) $
                  addWarning "G10101" sp (ByteSpan outStart outEnd) "図の代替文が指定されていません（空の alt を出力しました）"
            IRItems kind items -> do
              case kind of
                Ordered n _ | n /= 1 -> emitText (pad <> "@number " <> T.pack (show n) <> "\n")
                _ -> pure ()
              let marker = case kind of
                    Bullet _ -> "- "
                    Ordered _ _ -> "+ "
              mapM_ (emitItem indent marker) items
            IRTable aligns rows -> do
              let rowLine cs = pad <> "|" <> T.concat [" " <> c <> " |" | c <- cs]
                  delimLine = pad <> "|" <> T.concat [alignText a <> "|" | a <- aligns]
              case rows of
                hdr : bodyRows ->
                  emitText (T.intercalate "\n" (rowLine hdr : delimLine : map rowLine bodyRows) <> "\n")
                [] -> pure ()
            IRNote name bodyBlocks -> do
              emitText (pad <> "@note " <> name <> "\n")
              mapM_ (emitBlock (indent + 1)) bodyBlocks
            IRRaw rawSp reason -> do
              let rawBytes = sliceBytes rawSp inputBytes
              outStart <- wsPos <$> get
              emitBytes rawBytes
              outEnd <- wsPos <$> get
              addWarning "G10100" rawSp (ByteSpan outStart outEnd) reason
            IRPreamble preSp -> do
              let rawBytes = sliceBytes preSp inputBytes
              outStart <- wsPos <$> get
              emitBytes rawBytes
              outEnd <- wsPos <$> get
              addWarning "G10102" preSp (ByteSpan outStart outEnd) "document 環境の外側を原文のまま残しました"

    emitItem indent marker itemBlocks =
      let pad = T.replicate indent "  "
       in case itemBlocks of
            IRBlock _ (IRParagraph t) : rest -> do
              let ls = T.splitOn "\n" t
              case ls of
                firstL : moreLs -> do
                  emitText (pad <> marker <> firstL <> "\n")
                  mapM_ (\l -> emitText (prefixPad (pad <> "  ") l <> "\n")) moreLs
                [] -> emitText (pad <> marker <> "\\ \n")
              mapM_ (\b -> emitBytes "\n" >> emitBlock (indent + 1) b) rest
            _ -> do
              emitText (pad <> marker <> "\\ \n")
              mapM_ (\b -> emitBytes "\n" >> emitBlock (indent + 1) b) itemBlocks

    guardCodeLine sp l
      | "```" `T.isPrefixOf` l = do
          outStart <- wsPos <$> get
          let outEnd = outStart + BS.length (TE.encodeUtf8 (" " <> l))
          addWarning "G10007" sp (ByteSpan outStart outEnd) "コードブロックの中の ``` で始まる行の前に、空白を足しました"
          pure (" " <> l)
      | otherwise = pure l

    prefixPad pad l = if T.null l then "" else pad <> l

    validLang w
      | T.all (\c -> isAscii c && (isAsciiLower c || isAsciiUpper c || isDigit c || c `elem` ("_+-" :: String))) w = w
      | otherwise = ""

    stripTrailingEmpty xs = case reverse xs of
      "" : rest -> reverse rest
      _ -> xs

    stripEdgeNewlines t =
      let t1 = fromMaybe t (T.stripPrefix "\r\n" t <|> T.stripPrefix "\n" t)
       in fromMaybe t1 (T.stripSuffix "\r\n" t1 <|> T.stripSuffix "\n" t1)
      where
        Nothing <|> b = b
        a <|> _ = a

    stripAround = T.dropAround (`elem` ("\r\n" :: String))

    normalizeNewlines = T.replace "\r\n" "\n"

sliceBytes :: ByteSpan -> ByteString -> ByteString
sliceBytes (ByteSpan s e) bs
  | e <= s = BS.empty
  | otherwise = BS.take (e - s) (BS.drop s bs)

toByteSpan :: Span -> ByteSpan
toByteSpan (Span s e) = ByteSpan (posOffset s) (posOffset e)

alignText :: Alignment -> Text
alignText = \case
  AlignNone -> "---"
  AlignLeft -> ":---"
  AlignCenter -> ":---:"
  AlignRight -> "---:"

-- ------------------------------------------------------------ Zenn Markdown adapter

parseZennBlocks :: FileId -> [Text] -> Text -> ([IRBlock], [Diagnostic])
parseZennBlocks fid figureAlts input = case MdGen.parse input of
  Left _ ->
    let (out, ds) = convertMarkdown fid input
     in ([IRBlock (ByteSpan 0 (BS.length (TE.encodeUtf8 input))) (IRParagraph (T.dropWhileEnd (== '\n') out))], ds)
  Right segs -> evalState (convertSegments segs) (0, figureAlts)
  where
    convertSegments [] = pure ([], [])
    convertSegments (seg : rest) = case seg of
      MdLine _ _ -> do
        let (mdLines, after) = span isMdLine (seg : rest)
            mdText = T.intercalate "\n" [l | MdLine _ l <- mdLines] <> "\n"
            blocks = parseMarkdownWith True mdText
        (alts, remainingAlts) <- get
        let (irBlks, alts', remainingAlts') = markdownBlocksToIR alts remainingAlts blocks
        put (alts', remainingAlts')
        let (_, ds) = convertMarkdown fid mdText
        (moreBlks, moreDs) <- convertSegments after
        pure (irBlks <> moreBlks, ds <> moreDs)
      MdCodeFence sp mLang mFile body _ -> do
        (moreBlks, moreDs) <- convertSegments rest
        pure (IRBlock (toByteSpan sp) (IRCode mLang mFile body) : moreBlks, moreDs)
      MdZennMessage _ inner -> do
        (innerBlks, innerDs) <- convertSegments inner
        let prefixed = prefixFirstParagraph "注: " innerBlks
        (moreBlks, moreDs) <- convertSegments rest
        pure (prefixed <> moreBlks, innerDs <> moreDs)
      MdZennAlert _ inner -> do
        (innerBlks, innerDs) <- convertSegments inner
        let prefixed = prefixFirstParagraph "注意: " innerBlks
        (moreBlks, moreDs) <- convertSegments rest
        pure (prefixed <> moreBlks, innerDs <> moreDs)
      MdZennDetails sp title inner -> do
        (innerBlks, innerDs) <- convertSegments inner
        let hdr = IRBlock (toByteSpan sp) (IRHeading 3 (escapeBody title))
        (moreBlks, moreDs) <- convertSegments rest
        pure (hdr : innerBlks <> moreBlks, innerDs <> moreDs)
      MdZennMath sp body -> do
        (moreBlks, moreDs) <- convertSegments rest
        pure (IRBlock (toByteSpan sp) (IRMath body) : moreBlks, moreDs)
      MdZennEmbed sp -> do
        (moreBlks, moreDs) <- convertSegments rest
        pure (IRBlock (toByteSpan sp) (IRRaw (toByteSpan sp) "Zenn の埋め込みを原文のまま残しました") : moreBlks, moreDs)
      MdZennRaw sp reason -> do
        (moreBlks, moreDs) <- convertSegments rest
        pure (IRBlock (toByteSpan sp) (IRRaw (toByteSpan sp) reason) : moreBlks, moreDs)

    isMdLine = \case MdLine {} -> True; _ -> False

    prefixFirstParagraph pfx = \case
      IRBlock sp (IRParagraph t) : xs -> IRBlock sp (IRParagraph (pfx <> t)) : xs
      xs -> IRBlock (ByteSpan 0 0) (IRParagraph (T.stripEnd pfx)) : xs

markdownBlocksToIR :: Int -> [Text] -> [BlockOf [Inline]] -> ([IRBlock], Int, [Text])
markdownBlocksToIR idx alts [] = ([], idx, alts)
markdownBlocksToIR idx alts (b : bs) =
  let (ir1, idx1, alts1) = one b
      (irs, idx2, alts2) = markdownBlocksToIR idx1 alts1 bs
   in (ir1 <> irs, idx2, alts2)
  where
    one = \case
      Paragraph o [Image _ dest _ desc] ->
        let (alt, alts', warnMissing) = takeAlt alts (altPlain desc) False
         in ([IRBlock (ByteSpan o o) (IRFigure (FigureFile dest alt warnMissing))], idx + 1, alts')
      Paragraph o is ->
        ([IRBlock (ByteSpan o o) (IRParagraph (renderMdInlines is))], idx, alts)
      Heading o lvl is ->
        ([IRBlock (ByteSpan o o) (IRHeading lvl (renderMdInlines is))], idx, alts)
      ThematicBreak o ->
        ([IRBlock (ByteSpan o o) IRThematicBreak], idx, alts)
      CodeBlock o mInfo ls ->
        let lang = mInfo >>= \i -> case T.words i of w : _ -> Just w; [] -> Nothing
         in ([IRBlock (ByteSpan o o) (IRCode lang Nothing (T.intercalate "\n" (map snd ls)))], idx, alts)
      BlockQuote _ inner ->
        let (innerIR, idx', alts') = markdownBlocksToIR idx alts inner
         in (map prependQuote innerIR, idx', alts')
        where
          prependQuote (IRBlock sp (IRParagraph t)) = IRBlock sp (IRParagraph ("@style quote\n" <> t))
          prependQuote x = x
      List o kind _ items ->
        let (irItems, idx', alts') = mapAccumItems idx alts items
         in ([IRBlock (ByteSpan o o) (IRItems kind irItems)], idx', alts')
      Table o aligns hdr rows ->
        let rendered = map renderMdInlines hdr : map (map renderMdInlines) rows
         in ([IRBlock (ByteSpan o o) (IRTable aligns rendered)], idx, alts)
      HtmlBlock o ls ->
        ([IRBlock (ByteSpan o o) (IRParagraph (escapeBody (T.intercalate "\n" (map snd ls))))], idx, alts)
      FootnoteDef {} -> ([], idx, alts)

    mapAccumItems i a [] = ([], i, a)
    mapAccumItems i a (it : its) =
      let (blks, i1, a1) = markdownBlocksToIR i a (itemBlocks it)
          (rest, i2, a2) = mapAccumItems i1 a1 its
       in (blks : rest, i2, a2)

    renderMdInlines = proseWithMath . concatMap (renderMdInline escapeBody)

    -- the prose of a slot is escaped by itself, and the commands in it are not
    slot open xs = [Markup open] <> concatMap (renderMdInline escapeSlot) xs <> [Markup "]"]

    renderMdInline escape = \case
      Str t -> [Prose (escape t)]
      SoftBreak -> [Prose " "]
      HardBreak -> [Markup "\\\n"]
      CodeSpan t -> [Markup ("[code: " <> escapeSlot t <> "]")]
      Emph xs -> slot "[italic: " xs
      Strong xs -> slot "[strong: " xs
      Strikethrough _ xs -> concatMap (renderMdInline escape) xs
      Link dest _ xs -> slot ("[link " <> quoted dest <> ": ") xs
      Autolink dest _ -> [Markup ("[link " <> quoted dest <> "]")]
      Image _ _ _ desc -> [Prose (escape (altPlain desc))]
      RawHtml _ raw -> [Prose (escape raw)]
      FootnoteRef _ lbl -> [Markup ("[note " <> lbl <> "]")]
      MathInline t -> [Markup (mathCommand t)]

    altPlain = T.concat . map (\case Str t -> t; SoftBreak -> " "; HardBreak -> " "; CodeSpan t -> t; Emph xs -> altPlain xs; Strong xs -> altPlain xs; _ -> "")

takeAlt :: [Text] -> Text -> Bool -> (Text, [Text], Bool)
takeAlt (a : as) _ _ = (a, as, False)
takeAlt [] fallback warnWhenMissing = (fallback, [], warnWhenMissing)

-- ------------------------------------------------------------ LaTeX adapter

data TexEnv = TexEnv
  { teAlts :: ![Text],
    teNoteCount :: !Int,
    teNotes :: ![IRBlock]
  }

parseLatexBlocks :: [Text] -> ByteString -> Text -> [IRBlock]
parseLatexBlocks figureAlts _bytes input = case TexGen.parse input of
  Left _ -> [IRBlock (ByteSpan 0 (BS.length (TE.encodeUtf8 input))) (IRRaw (ByteSpan 0 (BS.length (TE.encodeUtf8 input))) "LaTeX の解析に失敗したため原文のまま残しました")]
  Right doc -> flip evalState (TexEnv figureAlts 0 []) $ case doc of
    TexWithDocument mPre body mPost -> do
      let preBlk = [IRBlock (toByteSpan sp) (IRPreamble (toByteSpan sp)) | Just sp <- [mPre]]
          postBlk = [IRBlock (toByteSpan sp) (IRPreamble (toByteSpan sp)) | Just sp <- [mPost]]
      bodyBlks <- texNodesToBlocks body
      notes <- wsNotes
      pure (preBlk <> bodyBlks <> notes <> postBlk)
    TexBodyOnly body -> do
      bodyBlks <- texNodesToBlocks body
      notes <- wsNotes
      pure (bodyBlks <> notes)
  where
    wsNotes = reverse . teNotes <$> get

    nextAlt :: State TexEnv (Text, Bool)
    nextAlt = do
      st <- get
      case teAlts st of
        a : as -> put st {teAlts = as} >> pure (a, False)
        [] -> pure ("", True)

    addNote :: ByteSpan -> [TexNode] -> State TexEnv Text
    addNote sp content = do
      bodyBlks <- texNodesToBlocks content
      st <- get
      let k = teNoteCount st + 1
          name = "fn-" <> T.pack (show k)
          noteBlk = IRBlock sp (IRNote name bodyBlks)
      put st {teNoteCount = k, teNotes = noteBlk : teNotes st}
      pure name

    texNodesToBlocks :: [TexNode] -> State TexEnv [IRBlock]
    texNodesToBlocks = go []
      where
        go acc [] = flushPara acc []
        go acc (n : ns) = case n of
          TexComment _ -> go acc ns
          TexParagraphBreak _ -> flushPara acc =<< go [] ns
          TexSection sp lvl content -> do
            hdrText <- renderTexInlines content
            rest <- go [] ns
            flushPara acc (IRBlock (toByteSpan sp) (IRHeading lvl hdrText) : rest)
          TexDisplayMath sp _env body -> do
            rest <- go [] ns
            flushPara acc (IRBlock (toByteSpan sp) (IRMath body) : rest)
          TexVerbatim sp body -> do
            rest <- go [] ns
            flushPara acc (IRBlock (toByteSpan sp) (IRCode Nothing Nothing body) : rest)
          TexItemize sp items -> do
            irItems <- mapM (\(TexItem xs) -> texNodesToBlocks xs) items
            rest <- go [] ns
            flushPara acc (IRBlock (toByteSpan sp) (IRItems (Bullet '-') irItems) : rest)
          TexEnumerate sp items -> do
            irItems <- mapM (\(TexItem xs) -> texNodesToBlocks xs) items
            rest <- go [] ns
            flushPara acc (IRBlock (toByteSpan sp) (IRItems (Ordered 1 '.') irItems) : rest)
          TexDescription sp items -> do
            irItems <- mapM descToItem items
            rest <- go [] ns
            flushPara acc (IRBlock (toByteSpan sp) (IRItems (Bullet '-') irItems) : rest)
          TexTabular sp spec body -> do
            let (aligns, rows) = parseTabular spec body
            rest <- go [] ns
            flushPara acc (IRBlock (toByteSpan sp) (IRTable aligns rows) : rest)
          TexIncludeGraphics sp path -> do
            (alt, warnMissing) <- nextAlt
            rest <- go [] ns
            flushPara acc (IRBlock (toByteSpan sp) (IRFigure (FigureFile path alt warnMissing)) : rest)
          TexTikz _ item -> do
            blk <- tikzItemToBlock item
            rest <- go [] ns
            flushPara acc (maybe id (:) blk rest)
          TexRaw sp reason -> do
            rest <- go [] ns
            flushPara acc (IRBlock (toByteSpan sp) (IRRaw (toByteSpan sp) reason) : rest)
          _ -> go (n : acc) ns

        flushPara [] rest = pure rest
        flushPara acc rest = do
          let inls = reverse acc
          txt <- renderTexInlines inls
          let stripped = T.strip txt
          if T.null stripped
            then pure rest
            else
              let sp = case inls of
                    x : _ -> texNodeSpan x
                    [] -> ByteSpan 0 0
               in pure (IRBlock sp (IRParagraph stripped) : rest)

        descToItem (TexDescItem mLbl body) = do
          blks <- texNodesToBlocks body
          case mLbl of
            Nothing -> pure blks
            Just lblNodes -> do
              lblTxt <- renderTexSlot "[strong: " lblNodes
              case blks of
                IRBlock sp (IRParagraph t) : rest ->
                  pure (IRBlock sp (IRParagraph (lblTxt <> " " <> t)) : rest)
                _ ->
                  pure (IRBlock (ByteSpan 0 0) (IRParagraph lblTxt) : blks)

    renderTexInlines :: [TexNode] -> State TexEnv Text
    renderTexInlines nodes = proseWithMath . concat <$> mapM (renderTexInline escapeBody) nodes

    renderTexSlot :: Text -> [TexNode] -> State TexEnv Text
    renderTexSlot open nodes = proseWithMath <$> texSlot open nodes

    -- the prose of a slot is escaped by itself, and the commands in it are not
    texSlot :: Text -> [TexNode] -> State TexEnv [ProsePart]
    texSlot open nodes = (\parts -> [Markup open] <> concat parts <> [Markup "]"]) <$> mapM (renderTexInline escapeSlot) nodes

    renderTexInline :: (Text -> Text) -> TexNode -> State TexEnv [ProsePart]
    renderTexInline escape = \case
      TexComment _ -> pure []
      TexText _ t -> pure [Prose (escape (collapseTeXSpaces t))]
      TexEmph _ xs -> texSlot "[italic: " xs
      TexStrong _ xs -> texSlot "[strong: " xs
      TexFootnote sp xs -> do
        name <- addNote (toByteSpan sp) xs
        pure [Markup ("[note " <> name <> "]")]
      TexLabel _ lbl -> pure [Markup ("[label " <> argument lbl <> "]")]
      TexRef _ lbl -> pure [Markup ("[ref-number " <> argument lbl <> "]")]
      TexHref _ url xs -> texSlot ("[link " <> quoted url <> ": ") xs
      TexUrl _ url -> pure [Markup ("[link " <> quoted url <> "]")]
      TexInlineMath _ body -> pure [Markup (mathCommand body)]
      TexIncludeGraphics _ path -> pure [Prose (escape path)]
      TexRaw _ _ -> pure []
      _ -> pure []

    tikzItemToBlock :: TikzItem -> State TexEnv (Maybe IRBlock)
    tikzItemToBlock = \case
      TikzSpace _ -> pure Nothing
      TikzPicture sp mOpts body -> do
        (alt, warnMissing) <- nextAlt
        pure (Just (IRBlock (toByteSpan sp) (IRFigure (FigureTikz mOpts alt body warnMissing))))
      TikzCd sp raw -> do
        (alt, warnMissing) <- nextAlt
        pure (Just (IRBlock (toByteSpan sp) (IRFigure (FigureTikz Nothing alt raw warnMissing))))
      TikzAxis sp raw -> do
        (alt, warnMissing) <- nextAlt
        pure (Just (IRBlock (toByteSpan sp) (IRFigure (FigureTikz Nothing alt raw warnMissing))))
      TikzRaw sp reason ->
        pure (Just (IRBlock (toByteSpan sp) (IRRaw (toByteSpan sp) reason)))

texNodeSpan :: TexNode -> ByteSpan
texNodeSpan = \case
  TexSection sp _ _ -> toByteSpan sp
  TexParagraphBreak sp -> toByteSpan sp
  TexText sp _ -> toByteSpan sp
  TexEmph sp _ -> toByteSpan sp
  TexStrong sp _ -> toByteSpan sp
  TexFootnote sp _ -> toByteSpan sp
  TexLabel sp _ -> toByteSpan sp
  TexRef sp _ -> toByteSpan sp
  TexIncludeGraphics sp _ -> toByteSpan sp
  TexHref sp _ _ -> toByteSpan sp
  TexUrl sp _ -> toByteSpan sp
  TexInlineMath sp _ -> toByteSpan sp
  TexDisplayMath sp _ _ -> toByteSpan sp
  TexItemize sp _ -> toByteSpan sp
  TexEnumerate sp _ -> toByteSpan sp
  TexDescription sp _ -> toByteSpan sp
  TexVerbatim sp _ -> toByteSpan sp
  TexTabular sp _ _ -> toByteSpan sp
  TexTikz sp _ -> toByteSpan sp
  TexRaw sp _ -> toByteSpan sp
  TexComment sp -> toByteSpan sp

collapseTeXSpaces :: Text -> Text
collapseTeXSpaces = T.map (\c -> if c == '\n' || c == '\r' || c == '\t' then ' ' else c)

parseTabular :: Text -> Text -> ([Alignment], [[Text]])
parseTabular spec body =
  let aligns = mapMaybe colAlign (T.unpack spec)
      rawRows = T.splitOn "\\\\" body
      cleaned = filter (not . T.null) (map cleanRow rawRows)
      rows = map (map (escapeCell . T.strip) . T.splitOn "&") cleaned
      colCount = maximum (length aligns : map length rows)
      paddedAligns = take colCount (aligns <> repeat AlignNone)
      paddedRows = map (\r -> take colCount (r <> repeat "")) rows
   in (paddedAligns, paddedRows)
  where
    colAlign 'l' = Just AlignLeft
    colAlign 'c' = Just AlignCenter
    colAlign 'r' = Just AlignRight
    colAlign _ = Nothing
    cleanRow r =
      let r1 = foldl (\acc cmd -> T.replace cmd "" acc) r ["\\toprule", "\\midrule", "\\bottomrule", "\\hline"]
       in T.strip r1

-- ------------------------------------------------------------ TikZ adapter

parseTikzBlocks :: [Text] -> ByteString -> Text -> [IRBlock]
parseTikzBlocks figureAlts bytes input = case TikzGen.parse input of
  Left _ ->
    let sp = ByteSpan 0 (BS.length bytes)
     in [IRBlock sp (IRRaw sp "TikZ の解析に失敗したため原文のまま残しました")]
  Right items -> evalState (mapMaybeM one items) figureAlts
  where
    one = \case
      TikzSpace _ -> pure Nothing
      TikzPicture sp mOpts body -> do
        (alt, warnMissing) <- takeNextAlt
        pure (Just (IRBlock (toByteSpan sp) (IRFigure (FigureTikz mOpts alt body warnMissing))))
      TikzCd sp raw -> do
        (alt, warnMissing) <- takeNextAlt
        pure (Just (IRBlock (toByteSpan sp) (IRFigure (FigureTikz Nothing alt raw warnMissing))))
      TikzAxis sp raw -> do
        (alt, warnMissing) <- takeNextAlt
        pure (Just (IRBlock (toByteSpan sp) (IRFigure (FigureTikz Nothing alt raw warnMissing))))
      TikzRaw sp reason ->
        pure (Just (IRBlock (toByteSpan sp) (IRRaw (toByteSpan sp) reason)))

    takeNextAlt = do
      alts <- get
      case alts of
        a : as -> put as >> pure (a, False)
        [] -> pure ("", True)

    mapMaybeM f xs = catMaybes <$> mapM f xs

-- ------------------------------------------------------------ escaping helpers

escapeBody :: Text -> Text
escapeBody = T.pack . go . T.unpack
  where
    go = \case
      '%' : r@('%' : _) -> '\\' : '%' : go r
      c : r
        | c `elem` ("\\[" :: String) -> '\\' : c : go r
        | otherwise -> c : go r
      [] -> []

escapeSlot :: Text -> Text
escapeSlot = T.pack . go . T.unpack
  where
    go = \case
      '%' : r@('%' : _) -> '\\' : '%' : go r
      c : r
        | c `elem` ("\\[]|" :: String) -> '\\' : c : go r
        | otherwise -> c : go r
      [] -> []

escapeCell :: Text -> Text
escapeCell = T.pack . go . T.unpack
  where
    go = \case
      '%' : r@('%' : _) -> '\\' : '%' : go r
      c : r
        | c `elem` ("\\[|" :: String) -> '\\' : c : go r
        | otherwise -> c : go r
      [] -> []

quoted :: Text -> Text
quoted t = "\"" <> T.concatMap esc (T.map (\c -> if c == '\n' then ' ' else c) t) <> "\""
  where
    esc c
      | c `elem` ("\\\"]|" :: String) = T.pack ['\\', c]
      | otherwise = T.singleton c

argument :: Text -> Text
argument t
  | not (T.null t) && T.all wordChar t = t
  | otherwise = quoted t
  where
    wordChar c = c `notElem` (" \t\n]:|=[\"\\%" :: String)
