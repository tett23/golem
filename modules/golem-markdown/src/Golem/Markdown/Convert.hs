{- | Unified manuscript conversion (root ADR 0666):
converts Markdown (GFM / Zenn), LaTeX, and standalone TikZ into a shared
intermediate representation and writes a Golem @.gm@ source with a single
writer. What is not converted is a mark that has its source as a value
(root ADR 0834). LaTeX is read with the files beside it, and its macros that
only insert their arguments are expanded (root ADR 0835).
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
    Sources (..),
    importManuscript,
    LatexFile (..),
    largestFile,
    mostFiles,
    largestText,
    besideInput,
    LatexImport (..),
    Treatment (..),
    LatexTheorem (..),
    importLatex,
    conversionSummary,
    warningToDiagnostic,
    fileBeside,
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
import Data.Functor.Identity (runIdentity)
import Data.List (nub, sortOn)
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Maybe (catMaybes, fromMaybe, mapMaybe)
import Data.Set (Set)
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Golem.Doc.Unconverted (unconvertedCommands, unconvertedName)
import Golem.Markdown.Command qualified as Command
import Golem.Markdown.Generated qualified as MdGen
import Golem.Markdown.Import (convertBlocksOf, convertMarkdown, convertParts, startEscape)
import Golem.Markdown.LaTeX.Arrange (arrange, blankNode, displayedSource, labelNames, placedLabels, renameLabels, texNodeSpan, texSubnodes)
import Golem.Markdown.LaTeX.Expand
import Golem.Markdown.LaTeX.Generated qualified as TexGen
import Golem.Markdown.LaTeX.Syntax
import Golem.Markdown.LaTeX.Theorem (LatexTheorem (..), declarationRemarks, latexTheorems, theoremStyleNames)
import Golem.Markdown.Math (ProsePart (..), mathCommand, proseWithMath)
import Golem.Markdown.Parse (footnoteLabels, parseMarkdown, parseMarkdownLines)
import Golem.Markdown.Syntax (MdSegment (..))
import Golem.Markdown.TikZ.Generated qualified as TikzGen
import Golem.Markdown.TikZ.Syntax (TikzItem (..))
import Golem.Markdown.Tree (Alignment (..), Block, BlockOf (..), Inline (..), ItemOf (..), ListKind (..))
import Golem.Project.Style.Types (builtinParaStyles)
import Golem.Syntax.Diagnostic (Diagnostic, Severity (..), diagnostic)
import Golem.Syntax.Position (LineCol (..), LineIndex, mkLineIndex, offsetToLineCol)
import Golem.Syntax.Span (FileId (..), mkSpan)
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
  = -- | its path, its alternative text, whether that is missing, and its caption
    FigureFile !Text !Text !Bool !(Maybe Text)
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
  | -- | a block with the lines of its attributes before it, such as its label
    IRAttributed ![Text] !IRBlockValue
  | -- | the paragraphs of a style, with the arguments of it
    IRStyled !Text ![IRBlock]
  | IRRaw !ByteSpan !Text
  | IRPreamble !ByteSpan !Text
  | -- | the preamble, from ranges that do not follow one another (root ADR 0835)
    IROutside !Outside !Text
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
    -- | the file of the source, 0 being the input
    cwFile :: !Int,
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
          (outBytes, ws) = writeGm (oneSource name bytes) "markdown" Map.empty blocks
          ds = extraDs <> map (warningToDiagnostic fid) ws
       in (Just outBytes, ws, ds)
    -- without the files beside it
    Latex ->
      let r = runIdentity (importLatex (const (pure LatexFileMissing)) figureAlts name fid bytes)
       in (liSource r, liWarnings r, liDiagnostics r)
    Tikz ->
      let blocks = parseTikzBlocks figureAlts bytes text
          (outBytes, ws) = writeGm (oneSource name bytes) "tex" Map.empty blocks
          ds = map (warningToDiagnostic fid) ws
       in (Just outBytes, ws, ds)

warningToDiagnostic :: FileId -> ConversionWarning -> Diagnostic
warningToDiagnostic fid cw =
  let sp = cwSource cw
   in diagnostic
        (cwCode cw)
        Warning
        (mkSpan (fileBeside fid (cwFile cw)) (byteSpanStart sp) (byteSpanEnd sp))
        (cwReason cw)

-- | The files beside the input have the numbers after its own.
fileBeside :: FileId -> Int -> FileId
fileBeside (FileId n) file = FileId (n + file)

{- | An import of LaTeX: the source, unless an error stops it, the warnings,
the diagnostics, the files that were read, the input first, what became of
each byte of each of them (root ADR 0835), and the environments that
@\\newtheorem@ declares, in order (root ADR 0855). A file that the text reads
twice has two treatments for each byte, and a class or a package, of which the
text has nothing, has none.
-}
data LatexImport = LatexImport
  { liSource :: !(Maybe ByteString),
    liWarnings :: ![ConversionWarning],
    liDiagnostics :: ![Diagnostic],
    liFiles :: ![(Text, ByteString)],
    liTreatments :: [[(ByteSpan, Treatment)]],
    liTheorems :: ![LatexTheorem]
  }

{- | Convert LaTeX with the files beside it, which the reader gives for a path
from the folder of the input. The reader is never asked for a path that
leaves the folder; what a link leads to is for the reader to see.

The calls whose text cannot be converted stay as they are, so the text is
expanded again without them until every mark has a source.
-}
importLatex :: (Monad m) => (FilePath -> m LatexFile) -> [Text] -> Text -> FileId -> ByteString -> m LatexImport
importLatex reader figureAlts name fid bytes
  | BS.length bytes > largestFile = pure (failed [(name, bytes)] (limitDiagnostic "一つのファイルの大きさの上限 4 MiB" 0 (0, 0)))
  | otherwise = case TE.decodeUtf8' bytes of
      Left _ -> pure (failed [(name, bytes)] (notUtf8 0 bytes))
      Right text -> readManuscript reader name bytes text >>= either (pure . stopped) (attempt (0 :: Int) Map.empty)
  where
    failed files d = LatexImport Nothing [] [d] files [] []

    stopped (manuscript, stop) =
      let files = manuscriptFiles manuscript
       in failed files $ case stop of
            StopAtLimit limit file range -> limitDiagnostic limit file range
            StopAtBytes file -> notUtf8 file (maybe "" snd (lookup file (zip [0 ..] files)))

    notUtf8 file content = let at = invalidUtf8 content in diagnostic "G10001" Error (mkSpan (fileBeside fid file) at at) "入力を UTF-8 として読めません"

    limitDiagnostic limit file (from, to) = diagnostic "G10108" Error (mkSpan (fileBeside fid file) from to) (limit <> "を超えたので、変換を止めました")

    attempt rounds refused manuscript =
      expandManuscript reader manuscript refused >>= \case
        Left stop -> pure (stopped stop)
        Right expansion ->
          let conversion = parseLatexBlocks figureAlts expansion
              offending = Map.fromListWith (\_ old -> old) [(place, "中身の " <> unconvertedName (expandedText expansion sp) <> " を変換できません") | (sp, _) <- lcMarks conversion, Left places <- [originOf expansion (spanPair sp)], place <- places]
              -- a manuscript that goes on so keeps every call as it is
              every = Map.fromList [(call, "中身を変換できません") | not (Map.null offending), rounds >= 20, call <- expandedCalls expansion]
              more = (offending <> every) `Map.difference` refused
           in if Map.null more then pure (finished expansion conversion) else attempt (rounds + 1) (refused <> more) manuscript

    finished expansion conversion =
      let marks = lcMarks conversion
          markOrigins = maybe id ((:) . outsideOrigin) (exOutside expansion) [origin | (sp, _) <- marks, Right origin <- [originOf expansion (spanPair sp)]]
          sources = expansionSources expansion
          (out, ws) = writeGm sources "tex" (lcUnwritten conversion) (lcBlocks conversion)
          -- a mark and the warning of a command that is left out have a call as it is written, and not what it becomes
          written = sortOn fst (map spanPair (map fst marks <> lcLeftOut conversion))
          -- a call is so only when nothing of what it became is outside them
          asWritten (start, end) = any (\(from, to) -> from <= start && start < to) written && T.all isSpace (T.concat (outside start end written))
          outside start end ((from, to) : more)
            | to <= start = outside start end more
            | from < end = expandedText expansion (ByteSpan start from) : outside (max start to) end more
          outside start end _ = [expandedText expansion (ByteSpan start end)]
          unused = concat [if all asWritten (useCalls u) then [useNotice u] else [n | all asWritten (useDefaults u), Just n <- [useDefaultNotice u]] | u <- exDefinitions expansion]
          declarations = theoremDeclarations (exManuscript expansion)
          styles = declarationRemarks (theoremStyles expansion) (lcTheorems conversion) declarations
          -- what stands in a mark is in its source
          said = [ConversionWarning (remarkCode n) (remarkFile n) (uncurry ByteSpan (remarkRange n)) (ByteSpan 0 0) (remarkText n) Nothing | n <- exNotices expansion <> unused <> styles <> lcNotices conversion, not (any (within n) markOrigins)]
          within n (Origin file (from, to)) = remarkFile n == file && from <= fst (remarkRange n) && snd (remarkRange n) <= to && not (isOutside (Origin file (from, to)))
          isOutside origin = Just origin == (outsideOrigin <$> exOutside expansion)
          warnings = said <> ws
          files = manuscriptFiles (exManuscript expansion)
       in LatexImport (Just out) warnings (map (warningToDiagnostic fid) warnings) files (zipWith const (map (treatments expansion conversion) [0 ..]) files) (latexTheorems (theoremStyles expansion) (lcChapters conversion) (lcTheorems conversion) declarations)

-- | The paragraph styles of the environments that the manuscript declares (root ADR 0855).
theoremStyles :: Expansion -> Map Text Text
theoremStyles expansion = theoremStyleNames (Map.keysSet builtinParaStyles) [name | name <- map theoremName (theoremDeclarations manuscript), name `Map.member` manuscriptTheorems manuscript]
  where
    manuscript = exManuscript expansion

spanPair :: ByteSpan -> (Int, Int)
spanPair (ByteSpan from to) = (from, to)

expandedText :: Expansion -> ByteSpan -> Text
expandedText expansion sp = TE.decodeUtf8Lenient (sliceBytes sp (TE.encodeUtf8 (exText expansion)))

{- | What became of each byte of a file, in order (root ADR 0835 I1): the
ranges that the expansion took, and the ranges of the text that the grammar
read, with the marks over both.
-}
treatments :: Expansion -> LatexConversion -> Int -> [(ByteSpan, Treatment)]
treatments expansion conversion file = joined (overlaid (sortOn (byteSpanStart . fst) (taken <> copied)))
  where
    taken = [(uncurry ByteSpan range, t) | (Origin f range, t) <- exTaken expansion, f == file]
    copied =
      [ (ByteSpan (o + max from start - from) (o + min to end - from), t)
      | ((from, to), Origin f (o, _)) <- copiedRanges expansion,
        f == file,
        (ByteSpan start end, t) <- takeWhile ((< to) . byteSpanStart . fst) (dropWhile ((<= from) . byteSpanEnd . fst) (lcRead conversion))
      ]
    marks = sortOn byteSpanStart [uncurry ByteSpan range | (sp, _) <- lcMarks conversion, Right (Origin f range) <- [originOf expansion (spanPair sp)], f == file]

    -- the ranges cut at the marks
    overlaid = concatMap $ \(sp@(ByteSpan from to), t) ->
      let inside = [ByteSpan (max from s) (min to e) | ByteSpan s e <- marks, s < to, e > from]
       in if null inside then [(sp, t)] else cut from to t inside
    cut from to t = \case
      ByteSpan s e : rest
        | e <= from -> cut from to t rest
        | otherwise -> [(ByteSpan from s, t) | s > from] <> [(ByteSpan (max from s) e, Marked)] <> cut e to t rest
      [] -> [(ByteSpan from to, t) | from < to]

    joined = \case
      (ByteSpan a b, t) : (ByteSpan c d, u) : rest | b == c, t == u -> joined ((ByteSpan a d, t) : rest)
      x : rest -> x : joined rest
      [] -> []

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

{- | Where the ranges of the blocks were read: the source of a range, the file
and the range of it there, and how a mark says where that is.
-}
data Sources = Sources
  { sourceText :: ByteSpan -> Text,
    sourceRange :: ByteSpan -> (Int, ByteSpan),
    sourcePlace :: Int -> ByteSpan -> Text
  }

-- | The ranges of one file, by its name.
oneSource :: Text -> ByteString -> Sources
oneSource name bytes = Sources (\sp -> TE.decodeUtf8Lenient (sliceBytes sp bytes)) (0,) (const (sourceOf name inputLines))
  where
    inputLines = mkLineIndex (TE.decodeUtf8Lenient bytes)

-- | The ranges of a text that was read from files and expanded (root ADR 0835).
expansionSources :: Expansion -> Sources
expansionSources expansion =
  Sources
    { sourceText = \sp -> case originOf expansion (spanPair sp) of
        Right (Origin file (from, to)) -> maybe "" (\(_, bytes, _) -> TE.decodeUtf8Lenient (sliceBytes (ByteSpan from to) bytes)) (Map.lookup file files)
        Left _ -> expandedText expansion sp,
      sourceRange = \sp -> let Origin file (from, to) = nearestOrigin expansion (spanPair sp) in (file, ByteSpan from to),
      sourcePlace = \file sp -> maybe "" (\(name, _, ix) -> sourceOf name ix sp) (Map.lookup file files)
    }
  where
    files = Map.fromList [(file, (name, bytes, mkLineIndex (TE.decodeUtf8Lenient bytes))) | (file, (name, bytes)) <- zip [0 ..] (manuscriptFiles (exManuscript expansion))]

{- | Single .gm writer for all dialects. Raw and Preamble blocks are marks
whose values are the sources of their ranges, their newlines LF (root ADR
0834). It takes where the ranges were read, the language of the fences of the
marks, and what the texts of the blocks refer to.
-}
writeGm :: Sources -> Text -> Map Int Unwritten -> [IRBlock] -> (ByteString, [ConversionWarning])
writeGm sources rawLanguage unwritten blocks =
  let finalSt = execState (mapM_ emitTop blocks) (WriteState 0 mempty [] False False)
      outBytes = BL.toStrict (B.toLazyByteString (wsBuilder finalSt))
   in (outBytes, reverse (wsWarnings finalSt))
  where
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
        ((), out) <- written (emitText (Command.inline Command.Unconverted <> " " <> rawString (rawText sp) <> " source=" <> quoted (placeOf sp) <> "]"))
        addMark "G10100" (sourceRange sources sp) (rawText sp) out reason
      LeftOut sp reason -> do
        at <- gets wsPos
        addWarning "G10103" (sourceRange sources sp) (ByteSpan at at) reason

    -- a mark in a fence of its own (root ADR 0834)
    emitMarkBlock pad code from@(file, range) raw reason = do
      safeLines <- mapM (guardCodeLine from) (T.splitOn "\n" raw)
      ((), out) <-
        written . emitText . (<> "\n") . T.intercalate "\n" $
          (pad <> Command.block Command.UnconvertedBlock <> " source=" <> quoted (sourcePlace sources file range)) : (pad <> "```" <> rawLanguage) : map (prefixPad pad) safeLines <> [pad <> "```"]
      addMark code from raw out reason

    placeOf sp = uncurry (sourcePlace sources) (sourceRange sources sp)

    written act = do
      start <- gets wsPos
      r <- act
      end <- gets wsPos
      pure (r, ByteSpan start end)

    rawText = lfNewlines . sourceText sources

    addMark code (file, src) raw out reason =
      modify $ \st -> st {wsWarnings = ConversionWarning code file src out reason (Just (unconvertedName raw)) : wsWarnings st}

    addWarning code (file, src) out reason =
      modify $ \st -> st {wsWarnings = ConversionWarning code file src out reason Nothing : wsWarnings st}

    -- blocks that stand in another, with a blank line between them
    emitInner indent = \case
      [] -> pure ()
      b : rest -> emitBlock indent b >> mapM_ (\b' -> emitBytes "\n" >> emitBlock indent b') rest

    emitBlock indent blk =
      let sp = sourceRange sources (irSource blk)
          pad = T.replicate indent "  "
       in case irValue blk of
            IRParagraph t ->
              let ls = T.splitOn "\n" t
               in emitInlines (T.intercalate "\n" (map (prefixPad pad) ls) <> "\n")
            IRLines ls ->
              emitText (T.intercalate "\n" (map (prefixPad pad) ls) <> "\n")
            IRHeading lvl t ->
              emitInlines (pad <> T.replicate (max 1 (min 6 lvl)) "#" <> " " <> t <> "\n")
            IRAttributed ls value -> do
              mapM_ (\l -> emitInlines (pad <> l <> "\n")) ls
              emitBlock indent blk {irValue = value}
            IRStyled style inner -> do
              emitText (pad <> Command.block Command.Style <> " " <> style <> "\n")
              -- a formula alone takes no paragraph style, and one that goes on from a space does (root ADR 0855)
              when (any (formula . irValue) (take 1 inner)) (emitText (pad <> "  \\ \n"))
              emitInner (indent + 1) inner
            IRCode mLang mCap body -> do
              case mCap of
                Just cap | not (T.null cap) -> emitText (pad <> Command.block Command.Caption <> " " <> escapeBody cap <> "\n")
                _ -> pure ()
              let lang = maybe "" validLang mLang
                  bodyLines = stripTrailingEmpty (T.splitOn "\n" (normalizeNewlines body))
              safeLines <- mapM (guardCodeLine sp) bodyLines
              let outLines = (pad <> "```" <> lang) : map (prefixPad pad) safeLines <> [pad <> "```"]
              emitText (T.intercalate "\n" outLines <> "\n")
            IRMath body ->
              let bodyLines = stripTrailingEmpty (T.splitOn "\n" (normalizeNewlines (stripAround body)))
                  outLines = (pad <> Command.block Command.MathBlock) : (pad <> "```tex") : map (prefixPad pad) bodyLines <> [pad <> "```"]
               in emitText (T.intercalate "\n" outLines <> "\n")
            IRFigure spec -> case spec of
              FigureFile path alt warnMissing mCaption -> do
                outStart <- wsPos <$> get
                emitText (pad <> Command.block Command.Figure <> " " <> argument path <> " alt=" <> quoted alt <> "\n")
                outEnd <- wsPos <$> get
                when (warnMissing && T.null alt) $
                  addWarning "G10101" sp (ByteSpan outStart outEnd) "図の代替文が指定されていません（空の alt を出力しました）"
                forM_ mCaption $ \cap -> emitInlines (T.concat [prefixPad (pad <> "  ") l <> "\n" | l <- T.splitOn "\n" cap])
              FigureTikz mOpts alt body warnMissing -> do
                emitText (pad <> Command.block Command.MathBlock <> "\n")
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
                Ordered n _ | n /= 1 -> emitText (pad <> Command.block Command.Number <> " " <> T.pack (show n) <> "\n")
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
              emitText (pad <> Command.block Command.NoteBlock <> " " <> name <> "\n")
              emitInner (indent + 1) bodyBlocks
            IRRaw rawSp reason -> emitMarkBlock pad "G10100" (sourceRange sources rawSp) (rawText rawSp) reason
            IRPreamble preSp reason -> emitMarkBlock pad "G10102" (sourceRange sources preSp) (rawText preSp) reason
            IROutside (Outside (Origin file range) raw) reason -> emitMarkBlock pad "G10102" (file, uncurry ByteSpan range) (lfNewlines raw) reason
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

-- | What the grammar makes of the text of a LaTeX manuscript.
data LatexConversion = LatexConversion
  { lcBlocks :: ![IRBlock],
    lcUnwritten :: !(Map Int Unwritten),
    -- | the ranges of the marks in the text, and why
    lcMarks :: ![(ByteSpan, Text)],
    -- | the ranges of the commands that are left out whole
    lcLeftOut :: ![ByteSpan],
    lcNotices :: ![Remark],
    -- | the environments of @\\newtheorem@ that the text has, in marks too
    lcTheorems :: !(Set Text),
    -- | the counter of the headings of the first level
    lcChapters :: !Text,
    -- | the ranges of the text, in order, and what became of each but for the marks
    lcRead :: ![(ByteSpan, Treatment)]
  }

data TexEnv = TexEnv
  { teAlts :: ![Text],
    teNoteCount :: !Int,
    teNotes :: ![IRBlock],
    -- | what the texts refer to, by their numbers (root ADR 0834)
    teUnwritten :: !(Map Int Unwritten),
    teMarks :: ![(ByteSpan, Text)],
    teNotices :: ![Remark],
    -- | whether the table of contents is written: a book has one
    teHasContents :: !Bool
  }

{- | Where the nodes stand (root ADR 0834): a command alone in the body is a
block, one alone in an item is its text, and a note has marks in its text
only.
-}
data TexPlace = InBody | InItem | InNote
  deriving stock (Eq)

-- | Where a text stands: only a paragraph has forced line breaks.
data TexTextPlace = InParagraph | InHeading | InCell | InSlot
  deriving stock (Eq)

escapeAt :: TexTextPlace -> Text -> Text
escapeAt = \case
  InParagraph -> escapeBody
  InHeading -> escapeBody
  InCell -> escapeCell
  InSlot -> escapeSlot

parseLatexBlocks :: [Text] -> Expansion -> LatexConversion
parseLatexBlocks figureAlts expansion = case TexGen.parse input of
  Left _ ->
    let commands = unconvertedCommands input
        why = "LaTeX を最後まで読めませんでした" <> if null commands then "" else "。中の命令: " <> T.intercalate "、" (map (\c -> "`" <> c <> "`") commands)
        whole = trimmed (ByteSpan 0 (BS.length bytes))
     in LatexConversion
          { lcBlocks = [IRBlock sp (IRRaw sp (markReason (rawAt sp) why)) | Just sp <- [whole]],
            lcUnwritten = Map.empty,
            lcMarks = [(sp, why) | Just sp <- [whole]],
            lcLeftOut = [],
            lcNotices = [],
            lcTheorems = Set.empty,
            lcChapters = "section",
            lcRead = [(ByteSpan 0 (BS.length bytes), CommentOrBlank)]
          }
  Right doc ->
    let (blocks, st) = runState (documentBlocks doc) (TexEnv figureAlts 0 [] Map.empty [] [] False)
     in LatexConversion
          { lcBlocks = blocks,
            lcUnwritten = teUnwritten st,
            lcMarks = reverse (teMarks st),
            lcLeftOut = [toByteSpan sp | TexDropped sp _ <- concatMap texSubnodes (parsedNodes doc)],
            lcNotices = renamed doc <> reverse (teNotices st),
            lcTheorems = Set.fromList [name | Just name <- map begun (concatMap texSubnodes (parsedNodes doc)), name `Map.member` manuscriptTheorems (exManuscript expansion)],
            lcChapters = if hasChapters doc then "chapter" else "section",
            lcRead = readRanges doc
          }
  where
    input = exText expansion
    bytes = TE.encodeUtf8 input
    sources = expansionSources expansion
    rawAt = sourceText sources
    textAt sp = TE.decodeUtf8Lenient (sliceBytes sp bytes)

    -- the environment of a node; one in a line of text is not read, and its source starts with it
    begun = \case
      TexEnvironment _ name _ _ -> Just name
      TexRaw sp _ -> T.takeWhile (/= '}') <$> T.stripPrefix "\\begin{" (textAt (toByteSpan sp))
      _ -> Nothing

    -- a range without the blanks at its ends; nothing for blanks alone
    trimmed (ByteSpan from to)
      | BS.null inner = Nothing
      | otherwise = Just (ByteSpan (to - BS.length atStart) (to - BS.length atStart + BS.length inner))
      where
        atStart = BS.dropWhile blankByte (sliceBytes (ByteSpan from to) bytes)
        inner = BS.dropWhileEnd blankByte atStart
        blankByte = (`elem` [9, 10, 13, 32])

    parsedNodes = \case
      TexWithDocument body _ -> body
      TexBodyOnly body -> body

    outer = \case
      TexWithDocument _ mPost -> toByteSpan <$> mPost
      TexBodyOnly _ -> Nothing

    arranged = arrange (textAt . toByteSpan) (Map.keysSet (manuscriptTheorems (exManuscript expansion))) . parsedNodes

    everyNode = concatMap texSubnodes . arranged

    -- the first level is that of the chapters where there are any
    hasChapters doc = or [level == 0 | TexSection _ level _ _ _ <- everyNode doc]

    styles = theoremStyles expansion

    -- the ranges of the nodes as the grammar read them, and what is between them
    readRanges doc = go 0 [(toByteSpan (texNodeSpan n), treatment n) | n <- parsedNodes doc]
      where
        go at = \case
          (sp@(ByteSpan from to), t) : rest -> [(ByteSpan at from, Converted) | from > at] <> [(sp, t) | to > from] <> go to rest
          -- the end of the document environment, and the blanks after it
          [] -> [(ByteSpan at (BS.length bytes), Converted) | at < BS.length bytes]
        treatment = \case
          TexComment _ -> CommentOrBlank
          TexParagraphBreak _ -> CommentOrBlank
          TexText _ t | T.all isSpace t -> CommentOrBlank
          TexDropped _ _ -> LeftOutWithWarning
          _ -> Converted

    -- the names of the labels, those that name something first (root ADR 0835)
    labels doc = placedLabels (arranged doc) <> [(l, sp) | TexRef sp l <- everyNode doc]

    renamed doc =
      [remarkAt "G10106" (toByteSpan sp) ("ラベル `" <> l <> "` の名前を `" <> name <> "` に変えました") | (l, sp) <- Map.toList (Map.fromListWith (\_ old -> old) (labels doc)), Just name <- [Map.lookup l names], name /= l, l `Set.notMember` dropped]
        <> [remarkAt "G10106" (toByteSpan sp) ("ラベル `" <> l <> "` を落としました（番号の付く行の、一つめのラベルのほかは付けられません）") | (l, sp) <- unnamed doc]
      where
        dropped = Set.fromList (map fst (unnamed doc)) `Set.difference` Set.fromList (map fst (placedLabels (arranged doc)))
        names = labelNames (map fst (labels doc))

    -- the labels of the formulas that cannot have them
    unnamed doc = [(l, sp) | TexDisplayMath sp _ ls _ <- everyNode doc, l <- mathLostLabels ls]

    remarkAt code sp = let (file, ByteSpan from to) = sourceRange sources sp in Remark code file (from, to)

    documentBlocks doc = do
      bodyBlocks <- texNodesToBlocks InBody (arranged doc)
      notes <- gets (reverse . teNotes)
      after <- traverse (\sp -> IRBlock sp (IRPreamble sp (markReason (rawAt sp) "document 環境の後ろです")) <$ recordMark sp "document 環境の後ろです") (trimmed =<< outer doc)
      pure ([IRBlock (ByteSpan 0 0) (IROutside o (markReason (outsideSource o) "document 環境の前です")) | Just o <- [exOutside expansion]] <> bodyBlocks <> notes <> catMaybes [after])
      where
        {- whether a label is in the marks only, as the argument of \label or of
        a command of the manuscript that writes one: a reference to it has
        nothing to refer to, and is a mark too (root ADR 0834) -}
        lost :: Text -> Bool
        lost lbl = not (lbl `Set.member` placed) && (lbl `Set.member` unplaced || any defines marked)
          where
            defines t = not (all ("ref" `T.isSuffixOf`) (drop 1 (reverse (T.splitOn ("{" <> lbl <> "}") t))))

        placed = Set.fromList (map fst (placedLabels (arranged doc)))
        unplaced = Set.fromList ([l | TexLabel _ l <- everyNode doc] <> map fst (unnamed doc))

        marked :: [Text]
        marked = map rawAt ([toByteSpan sp | TexRaw sp _ <- everyNode doc] <> catMaybes [outer doc]) <> map outsideSource (catMaybes [exOutside expansion])

        names = labelNames (map fst (labels doc))
        labelName l = word (Map.findWithDefault l l names)
        labelLine = maybe [] (\l -> [Command.block Command.Label <> " " <> labelName l])

        firstLevel = if hasChapters doc then 1 else 0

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

        recordMark :: ByteSpan -> Text -> State TexEnv ()
        recordMark sp why = modify $ \st -> st {teMarks = (sp, why) : teMarks st}

        -- why a range is a mark: what the expansion says of the call there, or the reason given
        whyAt sp why = fromMaybe why (either (const Nothing) (\(Origin file (from, _)) -> Map.lookup (file, from) (exReasons expansion)) (originOf expansion (spanPair sp)))

        reasonAt sp why = let raw = rawAt sp in markReason raw (markWhy expansion raw (whyAt sp why))

        -- the number of what a text or a block refers to
        refer :: Unwritten -> State TexEnv Int
        refer u = do
          st <- get
          let k = Map.size (teUnwritten st)
          put st {teUnwritten = Map.insert k u (teUnwritten st)}
          pure k

        mark :: ByteSpan -> Text -> State TexEnv [ProsePart]
        mark sp why = do
          recordMark sp why
          k <- refer (UnwrittenMark sp (reasonAt sp why))
          pure [Markup ("\r" <> tshow k <> "\r")]

        rawBlock :: Span -> Text -> State TexEnv IRBlockValue
        rawBlock sp why = do
          let range = toByteSpan sp
          recordMark range why
          pure (IRRaw range (reasonAt range why))

        leftOutText item parts = "`" <> item <> "` の" <> T.intercalate "、" parts <> (if "`" `T.isSuffixOf` last' parts then " " else "") <> "を落としました"
          where
            last' xs = T.concat (take 1 (reverse xs))

        leftOut :: Span -> Text -> [Text] -> State TexEnv [Int]
        leftOut sp item = \case
          [] -> pure []
          parts -> pure <$> refer (LeftOut (toByteSpan sp) (leftOutText item parts))

        notice :: Span -> Text -> State TexEnv ()
        notice sp text = modify $ \st -> st {teNotices = remarkAt "G10103" (toByteSpan sp) text : teNotices st}

        -- a command that is left out whole (root ADR 0835)
        dropCommand :: TexNode -> State TexEnv ()
        dropCommand n = notice (texNodeSpan n) ("`" <> T.unwords (T.words (rawAt (toByteSpan (texNodeSpan n)))) <> "` を落としました")

        texNodesToBlocks :: TexPlace -> [TexNode] -> State TexEnv [IRBlock]
        texNodesToBlocks place = go []
          where
            go acc [] = flushPara acc []
            go acc (n : ns) = case n of
              TexComment _ -> go acc ns
              TexParagraphBreak _ -> flushPara acc =<< go [] ns
              TexDropped _ _ -> dropCommand n >> go acc ns
              TexSection sp level star label content -> do
                heading <- renderTexInlines content
                block acc ns sp (attributed (labelLine label <> (if star then [Command.block Command.NoNumber, Command.block Command.NoToc] else [])) (IRHeading (level + firstLevel) heading))
              TexDisplayMath sp _env ls body -> block acc ns sp (attributed (labelLine (mathLabel ls)) (IRMath (renameLabels (\l -> Map.findWithDefault l l names) body)))
              TexVerbatim sp body -> block acc ns sp (IRCode Nothing Nothing body)
              -- what stands before the items goes before the list
              TexItemize sp before@(_ : _) items -> go acc (TexParagraphBreak sp : before <> (TexParagraphBreak sp : TexItemize sp [] items : ns))
              TexEnumerate sp before@(_ : _) items -> go acc (TexParagraphBreak sp : before <> (TexParagraphBreak sp : TexEnumerate sp [] items : ns))
              TexItemize sp [] items -> do
                irItems <- mapM (\(TexItem xs) -> texNodesToBlocks itemPlace xs) items
                block acc ns sp (IRItems (Bullet '-') irItems)
              TexEnumerate sp [] items -> do
                irItems <- mapM (\(TexItem xs) -> texNodesToBlocks itemPlace xs) items
                block acc ns sp (IRItems (Ordered 1 '.') irItems)
              TexDescription sp items -> do
                irItems <- mapM descToItem items
                block acc ns sp (IRItems (Bullet '-') irItems)
              TexTabular sp pos spec parts -> block acc ns sp =<< table sp pos spec parts
              TexIncludeGraphics sp opts path -> block acc ns sp =<< image sp opts path Nothing
              TexFigure sp f | place /= InNote -> do
                floatDrops sp "figure" f
                caption <- traverse (fmap paragraphText . renderTexInlines) (floatCaption f)
                value <- case floatContent f of
                  TexIncludeGraphics gsp opts path -> image gsp opts path (if maybe True T.null caption then Nothing else caption)
                  _ -> rawBlock sp "対応していません"
                block acc ns sp (attributed (labelLine (floatLabel f)) value)
              TexTable sp f | place /= InNote -> do
                floatDrops sp "table" f
                caption <- traverse (fmap stripText . renderTexInlines) (floatCaption f)
                value <- case floatContent f of
                  TexTabular tsp pos spec parts -> table tsp pos spec parts
                  _ -> rawBlock sp "対応していません"
                block acc ns sp (attributed (labelLine (floatLabel f) <> [Command.block Command.Caption <> " " <> c | Just c <- [caption], not (T.null c)]) value)
              TexTheorem sp name label content | place /= InNote -> do
                before <- get
                inner <- texNodesToBlocks InItem content
                case inner of
                  -- the head is before the first paragraph alone, and the others are paragraphs of the text (root ADR 0855)
                  first : others | takesHead (irValue first) -> do
                    rest <- go [] ns
                    flushPara acc (IRBlock (toByteSpan sp) (attributed (labelLine label) (IRStyled (Map.findWithDefault name name styles) [first])) : others <> rest)
                  _ -> put before >> rawBlock sp "段落か数式で始まらない定理の写し方が決まっていません" >>= block acc ns sp
              TexAligned sp name content | place /= InNote -> do
                inner <- texNodesToBlocks InItem content
                if all (\b -> case irValue b of IRParagraph _ -> True; _ -> False) inner
                  then if null inner then flushPara acc =<< go [] ns else block acc ns sp (IRStyled ("body align=" <> quoted (if name == "center" then "center" else "right")) inner)
                  else do
                    -- the style of a paragraph has no place for a figure or a table
                    notice sp (leftOutText name ["寄せ"])
                    rest <- go [] ns
                    flushPara acc (inner <> rest)
              TexContents sp | place == InBody -> do
                again <- gets teHasContents
                modify (\st -> st {teHasContents = True})
                value <- if again then rawBlock sp "目次は一つだけ置けます" else pure (IRLines [Command.block Command.Toc])
                block acc ns sp value
              TexBibliography sp files | place == InBody -> do
                notice sp (leftOutText "\\bibliography" ["ファイル `" <> T.unwords (T.words files) <> "`"])
                block acc ns sp (IRLines [Command.block Command.Bibliography])
              TexPageBreak sp | place == InBody -> do
                -- a page that has nothing on it is not broken again by TeX
                let (between, after) = span emptyNode ns
                case after of
                  TexPageBreak _ : _ -> do
                    dropCommand n
                    go acc ns
                  _ -> mapM_ dropCommand [d | d@TexDropped {} <- between] >> block acc after sp (IRLines [Command.block Command.PageBreak])
              TexTikz _ item -> do
                blk <- tikzItemToBlock item
                rest <- go [] ns
                flushPara acc (maybe id (:) blk rest)
              TexRaw sp why
                | place /= InNote, displayedSource (rawAt (toByteSpan sp)) -> block acc ns sp =<< rawBlock sp why
              _ -> go (n : acc) ns

            itemPlace = if place == InNote then InNote else InItem

            attributed ls value = if null ls then value else IRAttributed ls value

            emptyNode = \case
              TexDropped _ _ -> True
              n -> blankNode n

            block acc ns sp value = do
              rest <- go [] ns
              flushPara acc (IRBlock (toByteSpan sp) value : rest)

            takesHead = \case
              IRParagraph _ -> True
              value -> formula value

            flushPara [] rest = pure rest
            flushPara acc rest
              | place == InBody,
                all rawOrBlank acc = do
                  raws <- mapM (\(sp, why) -> IRBlock (toByteSpan sp) <$> rawBlock sp why) [(sp, why) | TexRaw sp why <- reverse acc]
                  pure (raws <> rest)
              | otherwise = do
                  let inls = reverse acc
                  txt <- lineBreaks inls >>= fmap proseWithMath . texInlines InParagraph
                  let stripped = paragraphText txt
                  if T.null stripped
                    then pure rest
                    else
                      let sp = case inls of
                            x : _ -> toByteSpan (texNodeSpan x)
                            [] -> ByteSpan 0 0
                       in pure (IRBlock sp (IRParagraph stripped) : rest)

            rawOrBlank = \case
              TexRaw _ _ -> True
              TexText _ t -> T.all isSpace t
              _ -> False

            -- a line break needs a line before it and one after it
            lineBreaks = keepBreaks False
            keepBreaks hasLine = \case
              [] -> pure []
              n@(TexLineBreak sp) : after
                | hasLine && any hasText after -> (n :) <$> keepBreaks False after
                | otherwise -> do
                    notice sp "`\\\\` の前か後ろに行がないので、強制改行を落としました"
                    keepBreaks hasLine after
              n : after -> (n :) <$> keepBreaks (hasLine || hasText n) after
            hasText = \case
              TexLineBreak _ -> False
              n -> not (emptyNode n)

            descToItem (TexDescItem mLbl body) = do
              blks <- texNodesToBlocks itemPlace body
              case mLbl of
                Nothing -> pure blks
                Just lblNodes -> do
                  lblTxt <- renderTexSlot (Command.inline Command.Strong <> ": ") lblNodes
                  case blks of
                    IRBlock sp (IRParagraph t) : rest ->
                      pure (IRBlock sp (IRParagraph (lblTxt <> " " <> t)) : rest)
                    _ ->
                      pure (IRBlock (ByteSpan 0 0) (IRParagraph lblTxt) : blks)

        -- a line of text that would start a block, such as a fence, could take the marks after it in
        paragraphText txt = T.intercalate "\n" (map (\l -> let (spaces, t) = T.span (== ' ') l in spaces <> startEscape t) (T.lines (stripText txt)))

        floatDrops sp name f = do
          forM_ (floatPlacement f) $ \p -> notice sp (leftOutText name ["置き場所 `[" <> T.unwords (T.words p) <> "]`"])
          mapM_ dropCommand (floatDropped f)

        image sp opts path caption = do
          (alt, warnMissing) <- nextAlt
          dropped <- leftOut sp "\\includegraphics" ["指定 " <> T.intercalate "、" ["`" <> o <> "`" | o <- options] | Just o' <- [opts], options@(_ : _) <- [splitOptions o']]
          pure (IRNoted dropped (IRFigure (FigureFile path alt warnMissing caption)))

        table sp pos spec parts = do
          let (aligns, droppedColumns) = tabularColumns spec
              (rows, droppedGaps) = tabularRows parts
              colCount = maximum (length aligns : map length rows)
              padded r = take colCount (r <> repeat "")
          cells <- mapM (mapM renderCell) rows
          dropped <- leftOut sp "tabular" (["縦の位置 `[" <> p <> "]`" | Just p <- [pos]] <> droppedColumns <> droppedGaps <> ["横罫 `\\hline`" | TexRowRule "\\hline" `elem` parts])
          pure (IRNoted dropped (IRTable (take colCount (aligns <> repeat AlignNone)) (map padded cells)))

        renderTexInlines :: [TexNode] -> State TexEnv Text
        renderTexInlines nodes = proseWithMath <$> texInlines InHeading nodes

        renderCell :: [TexNode] -> State TexEnv Text
        renderCell nodes = stripText . proseWithMath <$> texInlines InCell nodes

        renderTexSlot :: Text -> [TexNode] -> State TexEnv Text
        renderTexSlot open nodes = proseWithMath <$> texSlot open nodes

        -- the prose of a slot is escaped by itself, and the commands in it are not
        texSlot :: Text -> [TexNode] -> State TexEnv [ProsePart]
        texSlot open nodes = (\parts -> [Markup open] <> parts <> [Markup "]"]) <$> texInlines InSlot nodes

        texInlines :: TexTextPlace -> [TexNode] -> State TexEnv [ProsePart]
        texInlines at nodes = concat <$> mapM (renderTexInline at) (joinedText nodes)

        -- two characters that TeX reads apart can be one notation of Golem, such as %%
        joinedText = \case
          TexText sp a : rest | (between, TexText _ b : after) <- span (\case TexComment _ -> True; _ -> False) rest -> joinedText (TexText sp (a <> b) : between <> after)
          n : rest -> n : joinedText rest
          [] -> []

        renderTexInline :: TexTextPlace -> TexNode -> State TexEnv [ProsePart]
        renderTexInline at = \case
          TexComment _ -> pure []
          TexText _ t -> pure [Prose (escapeAt at (collapseTeXSpaces t))]
          TexEmph _ xs -> texSlot (Command.inline Command.Italic <> ": ") xs
          TexStrong _ xs -> texSlot (Command.inline Command.Strong <> ": ") xs
          TexFootnote sp xs -> do
            name <- addNote (toByteSpan sp) xs
            pure [Markup (Command.inline Command.NoteCall <> " " <> name <> "]")]
          TexLabel sp _ -> mark (toByteSpan sp) "見出し、図、表、式、定理のどれにも付いていないラベルです"
          TexRef sp lbl
            | lost lbl -> mark (toByteSpan sp) "行き先が、変換できなかった箇所の中にあります"
            | otherwise -> pure [Markup (Command.inline Command.RefNumber <> " " <> labelName lbl <> "]")]
          TexHref _ url xs -> texSlot (Command.inline Command.Link <> " " <> quoted url <> ": ") xs
          TexUrl _ url -> pure [Markup (Command.inline Command.Link <> " " <> quoted url <> "]")]
          TexInlineMath _ body -> pure [Markup (mathCommand body)]
          TexCite _ keys -> pure [Markup (Command.inline Command.Cite <> " " <> T.unwords (map (word . T.strip) (T.splitOn "," keys)) <> "]")]
          TexVerb _ body
            | T.null body -> pure []
            | otherwise -> pure [Markup (Command.inline Command.Code <> ": "), Prose (escapeSlot body), Markup "]"]
          TexRuby _ base reading -> texSlot (Command.inline Command.Ruby <> " " <> argument (T.strip reading) <> ": ") base
          TexLineBreak _ | at == InParagraph -> pure [Markup "\\\n"]
          n@(TexDropped _ _) -> [] <$ dropCommand n
          TexRaw sp why -> mark (toByteSpan sp) why
          -- a figure or another block has no place in a line of text
          other -> mark (toByteSpan (texNodeSpan other)) "文の中には置けません"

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
          TikzRaw sp reason -> Just . IRBlock (toByteSpan sp) <$> rawBlock sp reason

-- | Whether a block is a displayed formula, its label before it or not.
formula :: IRBlockValue -> Bool
formula = \case
  IRMath _ -> True
  IRAttributed _ value -> formula value
  _ -> False

-- | An argument that is a word only when it starts with a letter: a number is no name.
word :: Text -> Text
word t = case T.uncons t of
  Just (c, _) | isAsciiLower c || isAsciiUpper c -> argument t
  _ -> quoted t

-- | The text without the spaces at its ends; a CR is part of a reference to an 'Unwritten'.
stripText :: Text -> Text
stripText = T.dropAround (\c -> isSpace c && c /= '\r')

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
        -- repetitions in one another would grow without end
        | c == '*', Just (n, afterN) <- group rest, Just (inner, after) <- group afterN, Just k <- count n, k * T.length inner <= 1000 -> go (T.replicate k inner <> after)
        | c `elem` ("pmbXwW" :: String) ->
            let (args, after) = groups rest
                (as, r, ws, os) = go after
             in (AlignNone : as, r, [T.cons c args | not (T.null args)] <> ws, os)
        | isSpace c -> go rest
        | otherwise ->
            let (run, afterRun)
                  | c == '\\' = commandName rest
                  | unknown c = T.span unknown rest
                  | otherwise = ("", rest)
                (args, after) = groups afterRun
                (as, r, ws, os) = go after
             in (as, r, ws, T.cons c (run <> args) : os)
    -- characters with no meaning in columns are shown as they are written, in one piece
    unknown c = not (isSpace c || c `elem` ("lcr|*pmbXwW@!<>{}\\" :: String))
    -- the letters of the name of a command are no columns
    commandName t = case T.span (\x -> isAsciiLower x || isAsciiUpper x || x == '@') t of
      ("", _) -> T.splitAt 1 t
      name -> name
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
