{- | Unified manuscript conversion (root ADR 0666):
converts Markdown (GFM / Zenn), LaTeX, and standalone TikZ into a shared
intermediate representation and writes a Golem @.gm@ source with a single
writer. What is not converted is a mark that has its source as a value
(root ADR 0834).
-}
module Golem.Markdown.Convert
  ( MarkdownDialect (..),
    Dialect (..),
    ByteSpan (..),
    FigureSpec (..),
    IRBlockValue (..),
    IRBlock (..),
    ConversionWarning (..),
    Unwritten (..),
    importManuscript,
    conversionSummary,
    writeGm,
  )
where

import Control.Monad (forM_, unless, when)
import Control.Monad.State.Strict (State, evalState, execState, get, gets, modify, put, runState)
import Data.ByteString (ByteString)
import Data.ByteString qualified as BS
import Data.ByteString.Builder (Builder)
import Data.ByteString.Builder qualified as B
import Data.ByteString.Lazy qualified as BL
import Data.Char (isAscii, isAsciiLower, isAsciiUpper, isDigit, isSpace)
import Data.List (nub)
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Maybe (catMaybes, fromMaybe, mapMaybe)
import Data.Set (Set)
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Golem.Doc.Unconverted (unconvertedCommands, unconvertedName)
import Golem.Markdown.Generated qualified as MdGen
import Golem.Markdown.Import (convertBlocksOf, convertMarkdown, convertParts, startEscape)
import Golem.Markdown.LaTeX.Generated qualified as TexGen
import Golem.Markdown.LaTeX.Syntax
import Golem.Markdown.Math (ProsePart (..), mathCommand, proseWithMath)
import Golem.Markdown.Parse (footnoteLabels, parseMarkdown, parseMarkdownLines)
import Golem.Markdown.Syntax (MdSegment (..))
import Golem.Markdown.TikZ.Generated qualified as TikzGen
import Golem.Markdown.TikZ.Syntax (TikzItem (..))
import Golem.Markdown.Tree (Alignment (..), Block, BlockOf (..), Inline (..), ItemOf (..), ListKind (..))
import Golem.Syntax.Diagnostic (Diagnostic, Severity (..), diagnostic)
import Golem.Syntax.Position (LineCol (..), LineIndex, mkLineIndex, offsetToLineCol)
import Golem.Syntax.Span (FileId, mkSpan)
import Golem.Syntax.Text (tshow)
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
  | -- | the lines of a block of Markdown, already written in the notation of Golem
    IRLines ![Text]
  | IRHeading !Int !Text
  | IRItems !ListKind ![[IRBlock]]
  | IRTable ![Alignment] ![[Text]]
  | IRCode !(Maybe Text) !(Maybe Text) !Text
  | IRMath !Text
  | IRFigure !FigureSpec
  | IRNote !Text ![IRBlock]
  | IRLabel !Text
  | IRRaw !ByteSpan !Text
  | IRPreamble !ByteSpan !Text
  | -- | a block with what was left out of it, by the numbers of 'Unwritten'
    IRNoted ![Int] !IRBlockValue
  deriving stock (Eq, Show)

{- | What the text of a block refers to by its number, between two CRs, which
no other text of a block has (root ADR 0834): a mark of what is not converted,
or what was left out of what is, and why.
-}
data Unwritten
  = UnwrittenMark !ByteSpan !Text
  | LeftOut !ByteSpan !Text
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
    cwReason :: !Text,
    -- | how the mark is named; none for what is no mark (root ADR 0834)
    cwName :: !(Maybe Text)
  }
  deriving stock (Eq, Show)

{- | The last line of a conversion (root ADR 0834): the marks, the kinds of
their commands, and the items that lost a part.
-}
conversionSummary :: [ConversionWarning] -> Text
conversionSummary ws =
  "変換できなかった箇所: " <> tshow (length names) <> " 件（命令などの種類: " <> tshow (length (nub names)) <> "）、一部を落とした項目: " <> tshow (length [() | w <- ws, cwCode w == "G10103"]) <> " 件"
  where
    names = mapMaybe cwName ws

-- ------------------------------------------------------------ entry point

{- | Convert UTF-8 input bytes of the given dialect into a Golem source,
structured conversion warnings (with input and output byte spans), and
diagnostics for CLI reporting. The name of the input is how the marks say
where they were.
-}
importManuscript ::
  Dialect ->
  [Text] ->
  Text ->
  FileId ->
  ByteString ->
  (Maybe ByteString, [ConversionWarning], [Diagnostic])
importManuscript dialect figureAlts name fid bytes = case TE.decodeUtf8' bytes of
  Left _ ->
    let at = invalidUtf8 bytes
     in (Nothing, [], [diagnostic "G10001" Error (mkSpan fid at at) "入力を UTF-8 として読めません"])
  Right text -> case dialect of
    Markdown Gfm ->
      let (out, ds) = convertBlocksOf fid (evalState (mapM figureAlt (parseMarkdown text)) figureAlts)
       in (Just (TE.encodeUtf8 out), [], ds)
    Markdown Zenn ->
      let (blocks, extraDs) = parseZennBlocks fid figureAlts text
          (outBytes, ws) = writeGm name "markdown" bytes Map.empty blocks
          ds = extraDs <> map (warningToDiagnostic fid) ws
       in (Just outBytes, ws, ds)
    Latex ->
      let (blocks, unwritten) = parseLatexBlocks figureAlts bytes text
          (outBytes, ws) = writeGm name "tex" bytes unwritten blocks
          ds = map (warningToDiagnostic fid) ws
       in (Just outBytes, ws, ds)
    Tikz ->
      let blocks = parseTikzBlocks figureAlts bytes text
          (outBytes, ws) = writeGm name "tex" bytes Map.empty blocks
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

{- | Single .gm writer for all dialects. Raw and Preamble blocks are marks
whose values are the slices of the original UTF-8 input bytes, their newlines
LF (root ADR 0834). It takes the name of the input, the language of the fences
of the marks, and what the texts of the blocks refer to.
-}
writeGm :: Text -> Text -> ByteString -> Map Int Unwritten -> [IRBlock] -> (ByteString, [ConversionWarning])
writeGm inputName rawLanguage inputBytes unwritten blocks =
  let finalSt = execState (mapM_ emitTop blocks) (WriteState 0 mempty [] False False)
      outBytes = BL.toStrict (B.toLazyByteString (wsBuilder finalSt))
   in (outBytes, reverse (wsWarnings finalSt))
  where
    inputLines = mkLineIndex (TE.decodeUtf8Lenient inputBytes)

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

    -- the text of a block with its references in place (root ADR 0834)
    emitInlines t = go (T.splitOn "\r" t)
      where
        go = \case
          text : number : rest -> do
            unless (T.null text) (emitText text)
            mapM_ emitUnwritten (Map.lookup (read (T.unpack number)) unwritten)
            go rest
          [text] | not (T.null text) -> emitText text
          _ -> pure ()

    emitUnwritten = \case
      UnwrittenMark sp reason -> do
        ((), out) <- written (emitText ("[unconverted " <> rawString (rawText sp) <> " source=" <> quoted (sourceOf inputName inputLines sp) <> "]"))
        addMark "G10100" sp out reason
      LeftOut sp reason -> do
        at <- gets wsPos
        addWarning "G10103" sp (ByteSpan at at) reason

    -- a mark in a fence of its own (root ADR 0834)
    emitMarkBlock pad code sp reason = do
      safeLines <- mapM (guardCodeLine sp) (T.splitOn "\n" (rawText sp))
      ((), out) <-
        written . emitText . (<> "\n") . T.intercalate "\n" $
          (pad <> "@unconverted source=" <> quoted (sourceOf inputName inputLines sp)) : (pad <> "```" <> rawLanguage) : map (prefixPad pad) safeLines <> [pad <> "```"]
      addMark code sp out reason

    written act = do
      start <- gets wsPos
      r <- act
      end <- gets wsPos
      pure (r, ByteSpan start end)

    rawText sp = lfNewlines (TE.decodeUtf8Lenient (sliceBytes sp inputBytes))

    addMark code src out reason =
      modify $ \st -> st {wsWarnings = ConversionWarning code src out reason (Just (unconvertedName (rawText src))) : wsWarnings st}

    addWarning code src out reason =
      modify $ \st -> st {wsWarnings = ConversionWarning code src out reason Nothing : wsWarnings st}

    emitBlock indent blk =
      let sp = irSource blk
          pad = T.replicate indent "  "
       in case irValue blk of
            IRParagraph t ->
              let ls = T.splitOn "\n" t
               in emitInlines (T.intercalate "\n" (map (prefixPad pad) ls) <> "\n")
            IRLines ls ->
              emitText (T.intercalate "\n" (map (prefixPad pad) ls) <> "\n")
            IRHeading lvl t ->
              emitInlines (pad <> T.replicate (max 1 (min 6 lvl)) "#" <> " " <> t <> "\n")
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
                  emitInlines (T.intercalate "\n" (rowLine hdr : delimLine : map rowLine bodyRows) <> "\n")
                [] -> pure ()
            IRNote name bodyBlocks -> do
              emitText (pad <> "@note " <> name <> "\n")
              mapM_ (emitBlock (indent + 1)) bodyBlocks
            IRRaw rawSp reason -> emitMarkBlock pad "G10100" rawSp reason
            IRPreamble preSp reason -> emitMarkBlock pad "G10102" preSp reason
            IRNoted numbers value -> do
              forM_ numbers $ \n -> mapM_ emitUnwritten (Map.lookup n unwritten)
              emitBlock indent blk {irValue = value}

    emitItem indent marker itemBlocks =
      let pad = T.replicate indent "  "
       in case itemBlocks of
            IRBlock _ (IRParagraph t) : rest -> do
              let ls = T.splitOn "\n" t
              case ls of
                firstL : moreLs -> do
                  emitInlines (pad <> marker <> firstL <> "\n")
                  mapM_ (\l -> emitInlines (prefixPad (pad <> "  ") l <> "\n")) moreLs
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

-- | Where a mark was, @file:line:column@ (root ADR 0834).
sourceOf :: Text -> LineIndex -> ByteSpan -> Text
sourceOf name ix sp = name <> ":" <> tshow (line + 1) <> ":" <> tshow (column + 1)
  where
    LineCol line column = offsetToLineCol ix (byteSpanStart sp)

-- | The text with its newlines as LF.
lfNewlines :: Text -> Text
lfNewlines = T.replace "\r" "\n" . T.replace "\r\n" "\n"

{- | A string literal that reads back as the text, on more than one line when
the text is. A bar and a bracket have a backslash too: the literal can be in a
cell and in a slot.
-}
rawString :: Text -> Text
rawString t = "\"" <> T.concatMap esc t <> "\""
  where
    esc c
      | c `elem` ("\\\"]|\n" :: String) = T.pack ['\\', c]
      | otherwise = T.singleton c

-- | Why a source is a mark, in the warning of the conversion (root ADR 0834).
markReason :: Text -> Text -> Text
markReason raw why = name <> (if "`" `T.isSuffixOf` name then " " else "") <> "を変換できなかったので、未変換の印にしました（" <> why <> "）"
  where
    name = unconvertedName raw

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
  Right segs ->
    let labels = Set.fromList (concatMap (concatMap footnoteLabels . parseMarkdownLines Set.empty) (markdownRuns segs))
        parts = evalState (traverse (traverse (mapM figureAlt)) (segmentParts labels segs)) figureAlts
        (converted, notes, ds) = convertParts fid parts
     in (concatMap (either pure (map linesBlock)) converted <> map linesBlock notes, ds)
  where
    linesBlock = IRBlock (ByteSpan 0 0) . IRLines

    inputBytes = TE.encodeUtf8 input
    rawAt sp = TE.decodeUtf8Lenient (sliceBytes (toByteSpan sp) inputBytes)

    -- a footnote may be defined in another run than the one that refers to it
    markdownRuns segs = case segs of
      [] -> []
      MdLine {} : _ -> let (run, after) = markdownRun segs in run : markdownRuns after
      MdZennMessage _ inner : rest -> markdownRuns inner <> markdownRuns rest
      MdZennAlert _ inner : rest -> markdownRuns inner <> markdownRuns rest
      MdZennDetails _ _ inner : rest -> markdownRuns inner <> markdownRuns rest
      _ : rest -> markdownRuns rest

    markdownRun segs =
      let (mdLines, after) = span (\case MdLine {} -> True; _ -> False) segs
       in ([(posOffset start, l) | MdLine (Span start _) l <- mdLines], after)

    segmentParts labels = go
      where
        go segs = case segs of
          [] -> []
          MdLine {} : _ -> let (run, after) = markdownRun segs in Right (parseMarkdownLines labels run) : go after
          MdCodeFence sp mLang mFile body _ : rest -> block sp (IRCode mLang mFile body) : go rest
          MdZennMessage sp inner : rest -> prefixed sp "注: " (go inner) <> go rest
          MdZennAlert sp inner : rest -> prefixed sp "注意: " (go inner) <> go rest
          MdZennDetails sp title inner : rest -> block sp (IRHeading 3 (escapeBody title)) : go inner <> go rest
          MdZennMath sp body : rest -> block sp (IRMath body) : go rest
          MdZennEmbed sp : rest -> block sp (IRRaw (toByteSpan sp) (markReason (rawAt sp) "Zenn の埋め込みです")) : go rest
          MdZennRaw sp reason : rest -> block sp (IRRaw (toByteSpan sp) (markReason (rawAt sp) reason)) : go rest

    block sp = Left . IRBlock (toByteSpan sp)

    prefixed sp pfx = \case
      Right (Paragraph o is : bs) : rest | not (isFigure is) -> Right (Paragraph o (Str pfx : is) : bs) : rest
      parts -> block sp (IRParagraph (T.stripEnd pfx)) : parts

    isFigure = \case [Image {}] -> True; _ -> False

{- | The blocks with the alternative texts given for the figures, in order;
a figure without one keeps its own.
-}
figureAlt :: Block -> State [Text] Block
figureAlt = \case
  Paragraph o [Image io dest title desc] ->
    get >>= \case
      alt : alts -> put alts >> pure (Paragraph o [Image io dest title [Str alt]])
      [] -> pure (Paragraph o [Image io dest title desc])
  BlockQuote o bs -> BlockQuote o <$> mapM figureAlt bs
  List o kind loose items -> List o kind loose <$> mapM (\it -> (\bs -> it {itemBlocks = bs}) <$> mapM figureAlt (itemBlocks it)) items
  b -> pure b

-- ------------------------------------------------------------ LaTeX adapter

data TexEnv = TexEnv
  { teAlts :: ![Text],
    teNoteCount :: !Int,
    teNotes :: ![IRBlock],
    -- | what the texts refer to, by their numbers (root ADR 0834)
    teUnwritten :: !(Map Int Unwritten)
  }

{- | Where the nodes stand (root ADR 0834): a command alone in the body is a
block, one alone in an item is its text, and a note has marks in its text
only.
-}
data TexPlace = InBody | InItem | InNote
  deriving stock (Eq)

parseLatexBlocks :: [Text] -> ByteString -> Text -> ([IRBlock], Map Int Unwritten)
parseLatexBlocks figureAlts bytes input = case TexGen.parse input of
  Left _ ->
    let commands = unconvertedCommands input
        why = "LaTeX を最後まで読めませんでした" <> if null commands then "" else "。中の命令: " <> T.intercalate "、" (map (\c -> "`" <> c <> "`") commands)
     in ([IRBlock whole (IRRaw whole (markReason input why)) | Just whole <- [trimmed (ByteSpan 0 (BS.length bytes))]], Map.empty)
  Right doc -> fmap teUnwritten . flip runState (TexEnv figureAlts 0 [] Map.empty) $ case doc of
    TexWithDocument mPre body mPost -> do
      bodyBlks <- texNodesToBlocks InBody body
      notes <- wsNotes
      pure (outside "document 環境の前です" mPre <> bodyBlks <> notes <> outside "document 環境の後ろです" mPost)
    TexBodyOnly body -> do
      bodyBlks <- texNodesToBlocks InBody body
      notes <- wsNotes
      pure (bodyBlks <> notes)
    where
      outside why mSpan = [IRBlock sp (IRPreamble sp (markReason (sourceText sp) why)) | Just sp <- [trimmed . toByteSpan =<< mSpan]]

      {- whether a label is in the marks only, as the argument of \label or of
      a command of the manuscript that writes one: a reference to it has
      nothing to refer to, and is a mark too (root ADR 0834) -}
      lost :: Text -> Bool
      lost lbl = not (lbl `Set.member` labels) && any defines sources
        where
          defines t = not (all ("ref" `T.isSuffixOf`) (drop 1 (reverse (T.splitOn ("{" <> lbl <> "}") t))))

      labels :: Set Text
      labels = Set.fromList [lbl | TexLabel _ lbl <- everyNode]

      sources :: [Text]
      sources = map (sourceText . toByteSpan) ([sp | TexRaw sp _ <- everyNode] <> outer)

      (everyNode, outer) = case doc of
        TexWithDocument mPre body mPost -> (concatMap texSubnodes body, catMaybes [mPre, mPost])
        TexBodyOnly body -> (concatMap texSubnodes body, [])

      wsNotes = reverse . teNotes <$> get

      nextAlt :: State TexEnv (Text, Bool)
      nextAlt = do
        st <- get
        case teAlts st of
          a : as -> put st {teAlts = as} >> pure (a, False)
          [] -> pure ("", True)

      addNote :: ByteSpan -> [TexNode] -> State TexEnv Text
      addNote sp content = do
        bodyBlks <- texNodesToBlocks InNote content
        st <- get
        let k = teNoteCount st + 1
            name = "fn-" <> T.pack (show k)
            noteBlk = IRBlock sp (IRNote name bodyBlks)
        put st {teNoteCount = k, teNotes = noteBlk : teNotes st}
        pure name

      -- the number of what a text or a block refers to
      refer :: Unwritten -> State TexEnv Int
      refer u = do
        st <- get
        let k = Map.size (teUnwritten st)
        put st {teUnwritten = Map.insert k u (teUnwritten st)}
        pure k

      mark :: ByteSpan -> Text -> State TexEnv [ProsePart]
      mark sp why = (\k -> [Markup ("\r" <> tshow k <> "\r")]) <$> refer (UnwrittenMark sp (markReason (sourceText sp) why))

      leftOut :: Span -> Text -> [Text] -> State TexEnv [Int]
      leftOut sp item = \case
        [] -> pure []
        parts -> pure <$> refer (LeftOut (toByteSpan sp) ("`" <> item <> "` の" <> T.intercalate "、" parts <> (if "`" `T.isSuffixOf` last parts then " " else "") <> "を落としました"))

      texNodesToBlocks :: TexPlace -> [TexNode] -> State TexEnv [IRBlock]
      texNodesToBlocks place = go []
        where
          go acc [] = flushPara acc []
          go acc (n : ns) = case n of
            TexComment _ -> go acc ns
            TexParagraphBreak _ -> flushPara acc =<< go [] ns
            TexSection sp lvl star content -> do
              hdrText <- renderTexInlines content
              dropped <- leftOut sp ("\\" <> T.replicate (lvl - 1) "sub" <> "section*") ["星印" | star]
              block acc ns sp (IRNoted dropped (IRHeading lvl hdrText))
            TexDisplayMath sp _env body -> block acc ns sp (IRMath body)
            TexVerbatim sp body -> block acc ns sp (IRCode Nothing Nothing body)
            TexItemize sp items -> do
              irItems <- mapM (\(TexItem xs) -> texNodesToBlocks itemPlace xs) items
              block acc ns sp (IRItems (Bullet '-') irItems)
            TexEnumerate sp items -> do
              irItems <- mapM (\(TexItem xs) -> texNodesToBlocks itemPlace xs) items
              block acc ns sp (IRItems (Ordered 1 '.') irItems)
            TexDescription sp items -> do
              irItems <- mapM descToItem items
              block acc ns sp (IRItems (Bullet '-') irItems)
            TexTabular sp pos spec parts -> do
              let (aligns, droppedColumns) = tabularColumns spec
                  (rows, droppedGaps) = tabularRows parts
                  colCount = maximum (length aligns : map length rows)
                  padded r = take colCount (r <> repeat "")
              cells <- mapM (mapM renderCell) rows
              dropped <- leftOut sp "tabular" (["縦の位置 `[" <> p <> "]`" | Just p <- [pos]] <> droppedColumns <> droppedGaps)
              block acc ns sp (IRNoted dropped (IRTable (take colCount (aligns <> repeat AlignNone)) (map padded cells)))
            TexIncludeGraphics sp opts path -> do
              (alt, warnMissing) <- nextAlt
              dropped <- leftOut sp "\\includegraphics" ["指定 " <> T.intercalate "、" ["`" <> o <> "`" | o <- options] | Just o' <- [opts], options@(_ : _) <- [splitOptions o']]
              block acc ns sp (IRNoted dropped (IRFigure (FigureFile path alt warnMissing)))
            TexTikz _ item -> do
              blk <- tikzItemToBlock item
              rest <- go [] ns
              flushPara acc (maybe id (:) blk rest)
            TexRaw sp why
              | place /= InNote, displayed (sourceText (toByteSpan sp)) -> block acc ns sp (rawBlock sp why)
            _ -> go (n : acc) ns

          itemPlace = if place == InNote then InNote else InItem

          block acc ns sp value = do
            rest <- go [] ns
            flushPara acc (IRBlock (toByteSpan sp) value : rest)

          rawBlock sp why = IRRaw (toByteSpan sp) (markReason (sourceText (toByteSpan sp)) why)

          -- an environment and a displayed formula are no part of a line of text
          displayed t = any (`T.isPrefixOf` t) ["\\begin{", "$$", "\\["]

          flushPara [] rest = pure rest
          flushPara acc rest
            | place == InBody, all rawOrBlank acc = pure ([IRBlock (toByteSpan sp) (rawBlock sp why) | TexRaw sp why <- reverse acc] <> rest)
            | otherwise = do
                let inls = reverse acc
                txt <- renderTexInlines inls
                -- a line of text that would start a block, such as a fence, could take the marks after it in
                let stripped = T.intercalate "\n" (map (\l -> let (spaces, t) = T.span (== ' ') l in spaces <> startEscape t) (T.lines (stripText txt)))
                if T.null stripped
                  then pure rest
                  else
                    let sp = case inls of
                          x : _ -> texNodeSpan x
                          [] -> ByteSpan 0 0
                     in pure (IRBlock sp (IRParagraph stripped) : rest)

          rawOrBlank = \case
            TexRaw _ _ -> True
            TexText _ t -> T.all isSpace t
            _ -> False

          descToItem (TexDescItem mLbl body) = do
            blks <- texNodesToBlocks itemPlace body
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

      renderCell :: [TexNode] -> State TexEnv Text
      renderCell nodes = stripText . proseWithMath . concat <$> mapM (renderTexInline escapeCell) nodes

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
        TexRef sp lbl
          | lost lbl -> mark (toByteSpan sp) "行き先が、変換できなかった箇所の中にあります"
          | otherwise -> pure [Markup ("[ref-number " <> argument lbl <> "]")]
        TexHref _ url xs -> texSlot ("[link " <> quoted url <> ": ") xs
        TexUrl _ url -> pure [Markup ("[link " <> quoted url <> "]")]
        TexInlineMath _ body -> pure [Markup (mathCommand body)]
        TexRaw sp why -> mark (toByteSpan sp) why
        -- a figure or another block has no place in a line of text
        other -> mark (texNodeSpan other) "文の中には置けません"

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
          pure (Just (IRBlock (toByteSpan sp) (IRRaw (toByteSpan sp) (markReason (sourceText (toByteSpan sp)) reason))))
  where
    sourceText sp = TE.decodeUtf8Lenient (sliceBytes sp bytes)

    -- a range without the blanks at its ends; nothing for blanks alone
    trimmed (ByteSpan from to)
      | BS.null inner = Nothing
      | otherwise = Just (ByteSpan (to - BS.length atStart) (to - BS.length atStart + BS.length inner))
      where
        atStart = BS.dropWhile blankByte (sliceBytes (ByteSpan from to) bytes)
        inner = BS.dropWhileEnd blankByte atStart
        blankByte = (`elem` [9, 10, 13, 32])

-- | A node and the nodes in it.
texSubnodes :: TexNode -> [TexNode]
texSubnodes n =
  n
    : concatMap
      texSubnodes
      ( case n of
          TexSection _ _ _ xs -> xs
          TexEmph _ xs -> xs
          TexStrong _ xs -> xs
          TexFootnote _ xs -> xs
          TexHref _ _ xs -> xs
          TexItemize _ items -> concat [xs | TexItem xs <- items]
          TexEnumerate _ items -> concat [xs | TexItem xs <- items]
          TexDescription _ items -> concat [fromMaybe [] l <> xs | TexDescItem l xs <- items]
          TexTabular _ _ _ parts -> [x | TexCellNode x <- parts]
          _ -> []
      )

-- | The text without the spaces at its ends; a CR is part of a reference to an 'Unwritten'.
stripText :: Text -> Text
stripText = T.dropAround (\c -> isSpace c && c /= '\r')

texNodeSpan :: TexNode -> ByteSpan
texNodeSpan = \case
  TexSection sp _ _ _ -> toByteSpan sp
  TexParagraphBreak sp -> toByteSpan sp
  TexText sp _ -> toByteSpan sp
  TexEmph sp _ -> toByteSpan sp
  TexStrong sp _ -> toByteSpan sp
  TexFootnote sp _ -> toByteSpan sp
  TexLabel sp _ -> toByteSpan sp
  TexRef sp _ -> toByteSpan sp
  TexIncludeGraphics sp _ _ -> toByteSpan sp
  TexHref sp _ _ -> toByteSpan sp
  TexUrl sp _ -> toByteSpan sp
  TexInlineMath sp _ -> toByteSpan sp
  TexDisplayMath sp _ _ -> toByteSpan sp
  TexItemize sp _ -> toByteSpan sp
  TexEnumerate sp _ -> toByteSpan sp
  TexDescription sp _ -> toByteSpan sp
  TexVerbatim sp _ -> toByteSpan sp
  TexTabular sp _ _ _ -> toByteSpan sp
  TexTikz sp _ -> toByteSpan sp
  TexRaw sp _ -> toByteSpan sp
  TexComment sp -> toByteSpan sp

collapseTeXSpaces :: Text -> Text
collapseTeXSpaces = T.map (\c -> if c == '\n' || c == '\r' || c == '\t' then ' ' else c)

-- | The columns of a tabular, and what of them is left out (root ADR 0834).
tabularColumns :: Text -> ([Alignment], [Text])
tabularColumns spec = (aligns, ["縦罫 `" <> shown <> "`" | ruled] <> ["列の幅 " <> list widths | not (null widths)] <> ["列の間の指定 " <> list others | not (null others)])
  where
    shown = T.unwords (T.words spec)
    list xs = T.intercalate "、" ["`" <> x <> "`" | x <- xs]
    (aligns, ruled, widths, others) = go spec
    go t = case T.uncons t of
      Nothing -> ([], False, [], [])
      Just (c, rest)
        | c == 'l' -> column AlignLeft rest
        | c == 'c' -> column AlignCenter rest
        | c == 'r' -> column AlignRight rest
        | c == '|' -> let (as, _, ws, os) = go rest in (as, True, ws, os)
        | c == '*', Just (n, afterN) <- group rest, Just (inner, after) <- group afterN, Just k <- count n -> go (T.replicate k inner <> after)
        | c `elem` ("pmbXwW" :: String) ->
            let (args, after) = groups rest
                (as, r, ws, os) = go after
             in (AlignNone : as, r, [T.cons c args | not (T.null args)] <> ws, os)
        | isSpace c -> go rest
        | otherwise -> let (args, after) = groups rest; (as, r, ws, os) = go after in (as, r, ws, T.cons c args : os)
    column a rest = let (as, r, ws, os) = go rest in (a : as, r, ws, os)
    count n = if T.length n <= 2 && not (T.null n) && T.all (\d -> isAscii d && isDigit d) n then Just (read (T.unpack n)) else Nothing
    groups t = case group t of
      Just (inner, after) -> let (more, end) = groups after in ("{" <> inner <> "}" <> more, end)
      Nothing -> ("", t)
    -- the text between the braces that come next, and what follows them
    group t = T.stripPrefix "{" (T.stripStart t) >>= close (0 :: Int) ""
    close depth acc t = case T.uncons t of
      Nothing -> Nothing
      Just ('}', rest) | depth == 0 -> Just (acc, rest)
      Just (c, rest) -> close (case c of '{' -> depth + 1; '}' -> depth - 1; _ -> depth) (T.snoc acc c) rest

-- | The cells of the rows of a tabular, and what of them is left out (root ADR 0834).
tabularRows :: [TexCellPart] -> ([[[TexNode]]], [Text])
tabularRows parts = (filter (not . blankRow) (map cells rows), ["行の間隔 " <> T.intercalate "、" ["`" <> g <> "`" | g <- gaps] | not (null gaps)])
  where
    gaps = [g | TexRowEnd g <- parts, not (T.null g)]
    rows = splitWhere (\case TexRowEnd _ -> True; _ -> False) parts
    cells row = [[n | TexCellNode n <- cell] | cell <- splitWhere (== TexCellEnd) row]
    blankRow = \case
      [cell] -> all blankNode cell
      _ -> False
    blankNode = \case
      TexText _ t -> T.all isSpace t
      TexComment _ -> True
      _ -> False
    splitWhere p xs = case break p xs of
      (before, _ : after) -> before : splitWhere p after
      (before, []) -> [before]

-- | The options between the brackets of a command, split at the commas outside braces.
splitOptions :: Text -> [Text]
splitOptions = filter (not . T.null) . map (T.unwords . T.words) . go (0 :: Int) ""
  where
    go depth acc t = case T.uncons t of
      Nothing -> [acc]
      Just (',', rest) | depth == 0 -> acc : go 0 "" rest
      Just (c, rest) -> go (case c of '{' -> depth + 1; '}' -> depth - 1; _ -> depth) (T.snoc acc c) rest

-- ------------------------------------------------------------ TikZ adapter

parseTikzBlocks :: [Text] -> ByteString -> Text -> [IRBlock]
parseTikzBlocks figureAlts bytes input = case TikzGen.parse input of
  Left _ ->
    let sp = ByteSpan 0 (BS.length bytes)
     in [IRBlock sp (IRRaw sp (markReason input "TikZ を最後まで読めませんでした"))]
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
        pure (Just (IRBlock (toByteSpan sp) (IRRaw (toByteSpan sp) (markReason (TE.decodeUtf8Lenient (sliceBytes (toByteSpan sp) bytes)) reason))))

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
quoted t = "\"" <> T.concatMap esc (T.map (\c -> if c `elem` ("\r\n" :: String) then ' ' else c) t) <> "\""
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
