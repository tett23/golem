{- | The functions of a program as .gm uses them (docs/adr/0162): the table
of golem-eval of each module, whose calls give the values of .gm to the
functions and put back what they return, and the filters.

The values of .gm become values of .emet as the table of the ADR maps
them (golem-eval checks them first), the prose slots and the body become
values of the data types of the IR ('Golem.Emet.IR'), and what a
function returns is checked by the invariants of the IR as the output of
a plugin is (E06104).
-}
module Golem.Emet.Gm
  ( EmbedProgram (..),
    loadEmbedProgram,
    embedProgramExports,
    embedProgramRequirements,
    embedFunctionNamespaces,
    embedSeparatorFunction,
    embedFilterOf,
    embedBookFilterOf,
    embedDiagToGolem,
  )
where

import Codec.CBOR.Term (Term (..))
import Control.Applicative ((<|>))
import Control.Monad.State.Strict (State, evalState, get, modify', put, runState)
import Data.Bifunctor (first, second)
import Data.ByteString (ByteString)
import Data.ByteString qualified as BS
import Data.Char (isAlphaNum, isSpace)
import Data.Either (partitionEithers)
import Data.Functor.Const (Const (..))
import Data.IORef (atomicModifyIORef', modifyIORef', newIORef, readIORef, writeIORef)
import Data.Int (Int64)
import Data.List (find, sortOn)
import Data.List.NonEmpty qualified as NE
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Maybe (catMaybes, fromMaybe, isJust, isNothing, listToMaybe, mapMaybe)
import Data.Ratio ((%))
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Golem.Doc.IR
import Golem.Doc.Made (settleMade, traverseFormulas)
import Golem.Doc.Validate (inlineSpan, pathErrors, validateCommandBlocks, validateDocument, validateInlines)
import Golem.Emet.Embed hiding (EmbedArg (..), EmbedExport (..))
import Golem.Emet.Embed qualified as Embed
import Golem.Emet.Host (Handlers (..), Req (..), SourceProblem (..), stepLimit)
import Golem.Emet.IR
import Golem.Emet.Path (normalizePath)
import Golem.Eval.Functions
import Golem.Eval.Value (Value (..))
import Golem.Syntax
import System.FilePath (takeDirectory, (</>))
import System.IO.Unsafe (unsafePerformIO)
import Text.Read (readMaybe)

{- | A block a block command makes, at the top of its output: a figure
whose image is an SVG in its source (root ADR 0439), or a block of the
kinds of 'blockKind'.
-}
madeKind :: Block -> [Text]
madeKind b@(Block _ _ _ body) = case body of
  FigureBlock f -> dataFigure f
  _ -> blockKind b

{- | Why a figure a block command makes is refused (root ADR 0439): its
source is an SVG after @data:image/svg+xml,@ (the evaluation puts it
among the images of the plugins), and it has no web image. A figure of a
file of the project is written with \@figure.
-}
dataFigure :: Figure -> [Text]
dataFigure f = case figSource f of
  FigureFile src ->
    ["ブロックコマンドが返す図版の src は data:image/svg+xml, で始まります: " <> T.take 40 src | not (svgDataPrefix `T.isPrefixOf` src)]
      <> ["ブロックコマンドが返す図版は web を持てません" | Just _ <- [figWeb f]]
  FigureTikz {} ->
    ["ブロックコマンドが返す図版の src は data:image/svg+xml, で始まります"]
      <> ["ブロックコマンドが返す図版は web を持てません" | Just _ <- [figWeb f]]

{- | The kinds of blocks a block command makes, at any depth, as those of
a plugin (docs/adr/0122): no heading, no list of a channel, no break and
no blank lines; and no figure below the top of the output, nor one of a
separator, whose image the evaluation has not read.
-}
blockKind :: Block -> [Text]
blockKind (Block _ _ _ body) = case body of
  Paragraph _ _ -> []
  TableBlock _ -> []
  CodeBlock _ -> []
  BulletList items -> concatMap (concatMap blockKind . itemBlocks) items
  OrderedList items -> concatMap (concatMap blockKind . itemBlocks) items
  DefList gs -> concatMap (concatMap (concatMap blockKind) . dgDefs) gs
  Heading {} -> refuse "見出し"
  FigureBlock _ -> refuse "図版"
  ChannelOutput _ -> refuse "一覧の出力"
  ForcedBreak _ -> refuse "改ページ"
  PageControl _ -> refuse "改ページの制御"
  BlankLines _ -> refuse "行アキ"
  Separator _ -> []
  -- a frame takes no room in the flow, and holds paragraphs (root ADR 0438)
  FrameBlock _ bs -> concatMap blockKind bs
  QuoteBlock bs -> concatMap blockKind bs
  TocBlock _ _ -> refuse "一覧の出力"
  -- a path takes no room in the flow; one declared is checked as @path when it is taken (root ADR 0525)
  PathBlock _ -> []
  -- a master page takes no room in the flow (root ADR 0530)
  MasterBlock _ -> []
  HideBlock {} -> []
  HidePage {} -> []
  -- a picture drawn with characters (root ADR 0602)
  TextArtBlock _ -> []
  MathBlock _ -> []
  TheoremBlock {} -> []
  where
    refuse k = ["ブロックコマンドが返せないブロックです: " <> k]

{- | The most steps of a filter over a .gm of this many bytes (docs/adr/0162):
the limit of a command and 10000 steps for each byte, as the fuel of the
filters of plugins (docs/adr/0124). Found as an Integer, at most the
largest Int64, so that it does not wrap round where Int has 32 bits
(wasm32, docs/adr/0223).
-}
filterFuel :: Int -> Int64
filterFuel bytes = fromInteger (min (toInteger (maxBound :: Int64)) (toInteger stepLimit + 10000 * toInteger bytes))

-- | The blocks and the blocks inside them, in order.
allBlocks :: [Block] -> [Block]
allBlocks = concatMap (\b -> b : allBlocks (inner b))
  where
    inner (Block _ _ _ body) = case body of
      BulletList items -> concatMap itemBlocks items
      OrderedList items -> concatMap itemBlocks items
      DefList gs -> concat (concatMap dgDefs gs)
      FigureBlock f -> figCaption f
      FrameBlock _ bs -> bs
      QuoteBlock bs -> bs
      TocBlock _ bs -> NE.toList bs
      _ -> []

{- | Restore original span/label/lang on blocks passed through Emet unchanged
(since $in is stripped for pattern matching). A block with a place of its
own, which @at@ or @inherit@ gave, keeps that place and its label.
-}
restoreBlocks :: (Block -> Bool) -> [Block] -> [Block] -> [Block]
restoreBlocks placed inputs outputs = restoreRows (evalState (traverse restoreOne outputs) inputs)
  where
    restoreOne b
      | placed b = keepPlace b <$> matchOne b
      | otherwise = matchOne b
    keepPlace b restored =
      restored
        { blockSpan = blockSpan b,
          blockLabel = blockLabel b <|> blockLabel restored,
          blockLang = blockLang b <|> blockLang restored
        }
    -- the rows of a formula in a paragraph or a block that was made anew, from those of the formula as written that came in
    restoreRows bs = docBlocks (evalState (traverseFormulas restoreRow (Document (FileId 0) bs)) (formulasOf inputs))
    formulasOf = getConst . traverseFormulas (\m -> Const [m]) . Document (FileId 0)
    restoreRow m = do
      left <- get
      let rows = map mathRowSpan . mathBlockRows
          taking same = [(orig, pre <> post) | (pre, orig : post) <- [break same left]]
      case taking ((== rows m) . rows) <> taking ((== stripRows m) . stripRows) of
        (orig, rest) : _ -> orig <$ put rest
        [] -> pure m
    -- a filter that gives as many headings of a level as came in gives them in their order
    sameHeadings lv = count inputs == count outputs
      where
        count bs = length [() | Block _ _ _ (Heading l _ _) <- bs, l == lv]
    isLevel lv = \case
      Block _ _ _ (Heading l _ _) -> l == lv
      _ -> False
    headingSpan orig = case blockBody orig of
      Heading _ _ (x : _) -> inlineSpan x
      _ -> blockSpan orig
    matchOne b@(Block _ _ _ body) = do
      remInputs <- get
      case break (\orig -> stripBlockMeta orig == stripBlockMeta b) remInputs of
        (pre, orig : post) -> do
          put (pre <> post)
          pure orig
        _ -> case break (\orig -> blockKindKey orig == blockKindKey b && blockPlainText orig == blockPlainText b) remInputs of
          (pre, orig : post) -> do
            put (pre <> post)
            case (body, blockBody orig) of
              (Heading {}, _) -> pure b {blockSpan = headingSpan orig}
              (TableBlock tbl, TableBlock origTbl) ->
                pure
                  b
                    { blockSpan = blockSpan orig,
                      blockLabel = blockLabel orig,
                      blockLang = blockLang orig,
                      blockBody = TableBlock tbl {tableStyleName = tableStyleName origTbl, tableRuleRow = tableRuleRow origTbl}
                    }
              _ -> pure b {blockSpan = blockSpan orig, blockLabel = blockLabel orig, blockLang = blockLang orig}
          _ -> case break (\orig -> stripBlockMeta orig == stripBlockMeta b) inputs of
            (_, orig : _) -> pure orig
            _ -> case body of
              Heading lv _ _
                | isJust (madeBy (blockSpan b)),
                  sameHeadings lv,
                  (pre, orig : post) <- break (isLevel lv) remInputs -> do
                    put (pre <> post)
                    pure b {blockSpan = headingSpan orig}
              BulletList items -> do
                items' <- traverse restoreItem items
                pure b {blockBody = BulletList items'}
              OrderedList items -> do
                items' <- traverse restoreItem items
                pure b {blockBody = OrderedList items'}
              FrameBlock n bs -> do
                bs' <- traverse restoreOne bs
                pure b {blockBody = FrameBlock n bs'}
              QuoteBlock bs -> do
                bs' <- traverse restoreOne bs
                pure b {blockBody = QuoteBlock bs'}
              TocBlock depth bs -> do
                bs' <- traverse restoreOne bs
                pure b {blockBody = TocBlock depth bs'}
              DefList items -> do
                items' <- traverse (\dg -> (\ds -> dg {dgDefs = ds}) <$> traverse (traverse restoreOne) (dgDefs dg)) items
                pure b {blockBody = DefList items'}
              FigureBlock fig -> do
                cap' <- traverse restoreOne (figCaption fig)
                pure b {blockBody = FigureBlock fig {figCaption = cap'}}
              TableBlock tbl ->
                case [origTbl | Block _ _ _ (TableBlock origTbl) <- remInputs, length (tableHeader origTbl) == length (tableHeader tbl), length (tableRows origTbl) == length (tableRows tbl)] of
                  origTbl : _ -> pure b {blockBody = TableBlock tbl {tableStyleName = tableStyleName origTbl, tableRuleRow = tableRuleRow origTbl}}
                  [] -> pure b
              _ -> pure b
    restoreItem it = do
      bs' <- traverse restoreOne (itemBlocks it)
      pure it {itemBlocks = bs'}
    blockKindKey :: Block -> (Text, Text)
    blockKindKey (Block _ _ _ bd) = case bd of
      Paragraph st _ -> ("P", maybe "" styleRefName st)
      Heading lv _ _ -> ("H", T.pack (show lv))
      _ -> ("O", "")
    blockPlainText (Block _ _ _ bd) = case bd of
      Paragraph _ is -> T.concat (map inlinePlain is)
      Heading _ _ is -> T.concat (map inlinePlain is)
      _ -> ""
    inlinePlain :: InlineF r -> Text
    inlinePlain = \case
      Text _ t -> t
      Kenten _ _ is -> T.concat (map inlinePlain is)
      Color _ _ is -> T.concat (map inlinePlain is)
      CharStyle _ _ is -> T.concat (map inlinePlain is)
      Tcy _ (TcyLiteral t) -> t
      Tcy _ _ -> ""
      Link _ _ is -> T.concat (map inlinePlain is)
      Lang _ _ is -> T.concat (map inlinePlain is)
      Resolved _ _ _ is -> T.concat (map inlinePlain is)
      Outlined _ is -> T.concat (map inlinePlain is)
      Boxed _ _ is -> T.concat (map inlinePlain is)
      Distribute _ _ is -> T.concat (map inlinePlain is)
      OpenTypeFeatures _ _ _ is -> T.concat (map inlinePlain is)
      FontAxes _ _ _ is -> T.concat (map inlinePlain is)
      FontFallback _ _ is -> T.concat (map inlinePlain is)
      _ -> ""
    zeroSp = mkSpan (FileId 0) 0 0
    stripBlockMeta (Block _ _ _ bd) = Block zeroSp Nothing Nothing (stripBodyMeta bd)
    stripBodyMeta = \case
      Paragraph st is -> Paragraph st (map stripInlineMeta is)
      Heading lv atts is ->
        Heading
          lv
          atts {haTocTitle = map stripInlineMeta <$> haTocTitle atts}
          (map stripInlineMeta is)
      BulletList its -> BulletList [it {itemBlocks = map stripBlockMeta (itemBlocks it)} | it <- its]
      OrderedList its -> OrderedList [it {itemBlocks = map stripBlockMeta (itemBlocks it)} | it <- its]
      DefList items ->
        DefList
          [ DefGroup (map (map stripInlineMeta) (dgTerms dg)) (map (map stripBlockMeta) (dgDefs dg))
          | dg <- items
          ]
      TableBlock tbl ->
        TableBlock
          tbl
            { tableCaption = map stripInlineMeta <$> tableCaption tbl,
              tableHeader = map (map stripInlineMeta) (tableHeader tbl),
              tableRows = map (map (map stripInlineMeta)) (tableRows tbl),
              tableStyleName = Nothing,
              tableRuleRow = False
            }
      CodeBlock c ->
        CodeBlock
          c
            { codeCaption = map stripInlineMeta <$> codeCaption c,
              codeLines = [cl {clSpan = Nothing} | cl <- codeLines c]
            }
      FigureBlock f ->
        FigureBlock
          f
            { figCaption = map stripBlockMeta (figCaption f),
              figOutline = Nothing,
              figPlacement = noPlacement
            }
      FrameBlock n bs -> FrameBlock n (map stripBlockMeta bs)
      QuoteBlock bs -> QuoteBlock (map stripBlockMeta bs)
      TocBlock depth bs -> TocBlock depth (fmap stripBlockMeta bs)
      TheoremBlock st hd is -> TheoremBlock st hd (map stripInlineMeta is)
      MathBlock m -> MathBlock (stripRows m)
      other -> other
    stripRows m = m {mathBlockRows = [r {mathRowSpan = zeroSp} | r <- mathBlockRows m]}
    stripInlineMeta :: InlineF r -> InlineF r
    stripInlineMeta = \case
      Text _ t -> Text zeroSp t
      Ruby _ r ann -> Ruby zeroSp r ann {raBase = map stripInlineMeta (raBase ann)}
      Kenten _ sh is -> Kenten zeroSp sh (map stripInlineMeta is)
      Color _ c is -> Color zeroSp c (map stripInlineMeta is)
      CharStyle _ n is -> CharStyle zeroSp n (map stripInlineMeta is)
      Tcy _ c -> Tcy zeroSp c
      Warichu _ t -> Warichu zeroSp t
      Upright _ t -> Upright zeroSp t
      Number _ r s -> Number zeroSp r s
      Ref _ k l -> Ref zeroSp k l
      Deferred _ d -> Deferred zeroSp d
      Note _ _ l bs -> Note zeroSp 0 l (map stripBlockMeta bs)
      Sidenote _ _ l bs -> Sidenote zeroSp 0 l (map stripBlockMeta bs)
      Endnote _ _ l bs -> Endnote zeroSp 0 l (map stripBlockMeta bs)
      IndexMark _ e -> IndexMark zeroSp e {ieTerms = map (map stripInlineMeta) (ieTerms e)}
      Cite _ cs -> Cite zeroSp cs
      ProofComment _ t -> ProofComment zeroSp t
      LineBreak _ -> LineBreak zeroSp
      Aki _ a -> Aki zeroSp a
      Kern _ k -> Kern zeroSp k
      VariationGlyph _ a b c -> VariationGlyph zeroSp a b c
      DirectCid _ (_, a) (_, b) (_, c) d -> DirectCid zeroSp (zeroSp, a) (zeroSp, b) (zeroSp, c) d
      OpenTypeFeatures _ fs s is -> OpenTypeFeatures zeroSp [(zeroSp, f) | (_, f) <- fs] s (map stripInlineMeta is)
      FontAxes _ a xs is -> FontAxes zeroSp ((\(_, t) -> (zeroSp, t)) <$> a) [(zeroSp, k, v) | (_, k, v) <- xs] (map stripInlineMeta is)
      FontFallback _ xs is -> FontFallback zeroSp [(r, zeroSp, f) | (r, _, f) <- xs] (map stripInlineMeta is)
      Outlined _ is -> Outlined zeroSp (map stripInlineMeta is)
      InlineUnit _ u t -> InlineUnit zeroSp u t
      Fill _ -> Fill zeroSp
      Distribute _ a is -> Distribute zeroSp a (map stripInlineMeta is)
      HideInline _ a -> HideInline zeroSp a
      Boxed _ bx is -> Boxed zeroSp bx (map stripInlineMeta is)
      MathInline _ t m -> MathInline zeroSp t m
      DisplayMath _ l m -> DisplayMath zeroSp l (stripRows m)
      TikzInline _ alt body opts -> TikzInline zeroSp alt [l {locSpan = zeroSp} | l <- body] ((\l -> l {locSpan = zeroSp}) <$> opts)
      ChannelItem _ c -> ChannelItem zeroSp c
      Link _ u is -> Link zeroSp u (map stripInlineMeta is)
      Lang _ l is -> Lang zeroSp l (map stripInlineMeta is)
      Resolved _ k l is -> Resolved zeroSp k l (map stripInlineMeta is)
      QuoteMark _ s t -> QuoteMark zeroSp s t
      JoinLeft _ -> JoinLeft zeroSp
      JoinUp _ -> JoinUp zeroSp

-- | Checked @tett23/emet@ program loaded per root module (root ADR 0732).
data ExportArg
  = ArgPositional !ArgType
  | -- | @Varargs a@: the rest of the positional values
    ArgVarargs !ArgType
  | -- | a keyword argument: its name in .gm, its type and its default
    ArgKeyword !Text !ArgType !Value
  | -- | a prose slot of an inline command
    ArgProse
  | -- | the body of a block command, the document of a filter, and the chapters of a book filter (root ADR 0610)
    ArgBody

data EmbedProgram = EmbedProgram
  { epEntries :: !(Map FilePath EmbedEntry),
    epExports :: !(Map FilePath [ResolvedExport]),
    epExprExports :: !(Map FilePath [Embed.EmbedExport]),
    epRequirements :: ![(Req, SrcSpan)],
    epFileIds :: !(Map FilePath (FileId, LineIndex)),
    epSources :: !(Map FilePath Text)
  }

embedProgramExports :: EmbedProgram -> Map FilePath [ResolvedExport]
embedProgramExports = epExports

embedProgramRequirements :: EmbedProgram -> [(Req, SrcSpan)]
embedProgramRequirements = epRequirements

-- | Load and typecheck root @.emet@ files and their transitive imports via 'Golem.Emet.Embed'.
loadEmbedProgram ::
  (FilePath -> IO (Either SourceProblem (FileId, ByteString))) ->
  [FilePath] ->
  IO ([Diagnostic], Maybe EmbedProgram)
loadEmbedProgram source roots = do
  cacheRef <- newIORef Map.empty
  fileIdxRef <- newIORef Map.empty
  diagsRef <- newIORef []
  let readCached via path = do
        cache <- readIORef cacheRef
        case Map.lookup path cache of
          Just cached -> pure cached
          Nothing -> do
            res <- source path
            out <- case res of
              Left problem -> do
                let sp = fromMaybe (mkSpan (FileId 0) 0 0) via
                    d = case problem of
                      MissingFile -> diagnostic "G03002" Error sp ("ファイルがありません: " <> T.pack path)
                      OutsideRoot -> diagnostic "G03003" Error sp ("プロジェクトルートの外を指しています: " <> T.pack path)
                modifyIORef' diagsRef (d :)
                pure Nothing
              Right (fid, bytes) -> do
                let txt = TE.decodeUtf8Lenient bytes
                    li = mkLineIndex txt
                modifyIORef' fileIdxRef (Map.insert path (fid, li))
                pure (Just (fid, li, txt))
            modifyIORef' cacheRef (Map.insert path out)
            pure out
      collectClosure _ acc [] = pure acc
      collectClosure visited acc ((via, path) : rest)
        | Set.member path visited = collectClosure visited acc rest
        | otherwise =
            readCached via path >>= \case
              Nothing -> collectClosure (Set.insert path visited) acc rest
              Just (fid, _, txt) ->
                let imps = [(Just (mkSpan fid 0 0), p) | raw <- extractImportPaths txt, Right p <- [normalizePath (takeDirectory path </> T.unpack raw)]]
                 in collectClosure (Set.insert path visited) (Map.insert path txt acc) (rest <> imps)
  entriesAndExports <-
    fmap concat
      . mapM
        ( \root -> do
            closure <- collectClosure Set.empty Map.empty [(Nothing, root)]
            if Map.notMember root closure
              then pure []
              else do
                loadEntry root closure >>= \case
                  Left (EmbedLoadFailed eds) -> do
                    fileIdx <- readIORef fileIdxRef
                    let ds = map (embedDiagToGolem fileIdx root) eds
                    modifyIORef' diagsRef (<> ds)
                    pure []
                  Left err -> do
                    fileIdx <- readIORef fileIdxRef
                    let fid = maybe (FileId 0) fst (Map.lookup root fileIdx)
                    modifyIORef' diagsRef (diagnostic "G03401" Error (mkSpan fid 0 0) (T.pack (show err)) :)
                    pure []
                  Right entry -> do
                    let resolved = mapM resolveExportKind (entryExports entry)
                    case resolved of
                      Left (EmbedCallFailed _ eds) -> do
                        fileIdx <- readIORef fileIdxRef
                        modifyIORef' diagsRef (<> map (embedDiagToGolem fileIdx root) eds)
                        pure []
                      Left err -> do
                        fileIdx <- readIORef fileIdxRef
                        let fid = maybe (FileId 0) fst (Map.lookup root fileIdx)
                        modifyIORef' diagsRef (diagnostic "G03401" Error (mkSpan fid 0 0) (T.pack (show err)) :)
                        pure []
                      Right items -> do
                        fileIdx <- readIORef fileIdxRef
                        let loadDiags = map (embedDiagToGolem fileIdx root) (filter (\d -> edSeverity d /= "Error") (entryDiagnostics entry))
                        modifyIORef' diagsRef (reverse loadDiags <>)
                        let resolvedList = catMaybes items
                            exprList = [ex | (ex, Nothing) <- zip (entryExports entry) items]
                         in pure [(root, entry, resolvedList, exprList)]
        )
      $ roots
  fileIdx <- readIORef fileIdxRef
  cache <- readIORef cacheRef
  let reqs =
        [(req, sp) | (Just req, sp) <- calls]
      calls = concat [scanSourceCalls fid txt | (_, Just (fid, _, txt)) <- Map.toList cache]
      hasFileReq = any (\(r, _) -> case r of Just (ReqSetting _) -> False; _ -> True) calls
      unusedFileInfos =
        [ diagnostic "E05108" Info sp "シグネチャの GolemFile 要求を本体で使っていません"
        | not hasFileReq,
          (root, _, resolvedList, exprList) <- entriesAndExports,
          ex <- map reExport resolvedList <> exprList,
          "GolemFile" `T.isInfixOf` Embed.exSignature ex,
          Just (fid, li) <- [Map.lookup root fileIdx],
          let off = emetOffset li (Embed.exDeclarationLine ex) 1
              sp = mkSpan fid off off
        ]
      diags = reverse <$> readIORef diagsRef
      commandDiags =
        [ diagnostic "E05110" Error sp ("要求 command は @filter の関数と種類の注釈の無い関数にだけ書けます: @" <> kind <> " " <> Embed.exName ex)
        | (root, _, resolvedList, _) <- entriesAndExports,
          ex <- map reExport resolvedList,
          effect `T.isInfixOf` Embed.exSignature ex,
          kind : _ <- [[eaName a | a <- Embed.exAnnotations ex, eaName a `elem` ["inline", "block", "book"]]],
          Just (Just (fid, li, txt)) <- [Map.lookup root cache],
          let off = emetOffset li (Embed.exDeclarationLine ex) 1
              start = off + BS.length (fst (BS.breakSubstring (TE.encodeUtf8 effect) (BS.drop off (TE.encodeUtf8 txt))))
              sp = mkSpan fid start (start + T.length effect)
        ]
      effect = "GolemCommand"
      -- the later functions of a kind with the name of another (docs/adr/0162, root ADR 0610)
      nameDiags =
        [ diagnostic "E06106" Error sp ("同じ名前の" <> kindNoun (reKind r) <> "を二度出しています: " <> rePublicName r)
        | (root, _, resolvedList, _) <- entriesAndExports,
          let declared = sortOn (Embed.exDeclarationLine . reExport) resolvedList,
          (i, r) <- zip [0 ..] declared,
          any (\o -> reKind o == reKind r && rePublicName o == rePublicName r) (take i declared),
          Just (fid, li) <- [Map.lookup root fileIdx],
          let off = emetOffset li (declarationLine li (reExport r)) 5
              sp = mkSpan fid off (off + BS.length (TE.encodeUtf8 (reSourceName r)))
        ]
      kindNoun = \case
        ExportInline -> "インラインのコマンド"
        ExportBlock -> "ブロックコマンド"
        ExportFilter -> "フィルタ"
        ExportBook -> "本のフィルタ"
  ds <- (<> nameDiags <> commandDiags <> unusedFileInfos) <$> diags
  let entryMap = Map.fromList [(r, e) | (r, e, _, _) <- entriesAndExports]
      exportMap = Map.fromList [(r, xs) | (r, _, xs, _) <- entriesAndExports]
      exprMap = Map.fromList [(r, exs) | (r, _, _, exs) <- entriesAndExports]
      srcMap = Map.mapMaybe (fmap (\(_, _, txt) -> txt)) cache
      prog = EmbedProgram entryMap exportMap exprMap reqs fileIdx srcMap
  pure (ds, if any isError ds then Nothing else Just prog)

extractImportPaths :: Text -> [Text]
extractImportPaths = mapMaybe parseLine . T.lines
  where
    parseLine line =
      let trimmed = T.stripStart line
       in if "import \"" `T.isPrefixOf` trimmed
            then Just (T.takeWhile (/= '"') (T.drop 8 trimmed))
            else Nothing

-- | What a call in the source of a .emet asks for: a file or a setting; Nothing for a file whose path is no text of the source.
type SourceCall = (Maybe Req, SrcSpan)

{- | The calls of @file::read@ and of the settings in the source of a .emet,
outside its comments and its texts. A path is the text that is the whole
argument, in parentheses or not.
-}
scanSourceCalls :: FileId -> Text -> [SourceCall]
scanSourceCalls fid = go 0
  where
    go at txt = case T.uncons txt of
      Nothing -> []
      Just (c, rest)
        | "--" `T.isPrefixOf` txt -> skip (T.takeWhile (/= '\n') txt)
        | c == '"' -> skip (literal txt)
        | c == '\'', Just taken <- character rest -> skip (T.cons c taken)
        | isNameChar c ->
            let name = T.takeWhile (\x -> isNameChar x || x == ':' || x == '.') txt
             in called at name (T.drop (T.length name) txt) <> skip name
        | otherwise -> skip (T.singleton c)
      where
        skip taken = go (at + bytes taken) (T.drop (T.length taken) txt)
    called at name after = case name of
      _ | name `elem` ["file::read", "File.read"] -> [readOf (at + bytes name) after]
      "setting::writingMode" -> [setting "writing-mode"]
      "Setting.writingMode" -> [setting "writing-mode"]
      "setting::verticalNumbers" -> [setting "vertical-numbers"]
      "Setting.verticalNumbers" -> [setting "vertical-numbers"]
      _ -> []
      where
        setting n = (Just (ReqSetting n), mkSpan fid at (at + bytes name))
    readOf from after =
      let before = T.takeWhile (\c -> isSpace c || c == '(') after
          parens = T.length (T.filter (== '(') before)
          text = literal (T.drop (T.length before) after)
          start = from + bytes before
          closing = T.filter (not . isSpace) (T.takeWhile (\c -> isSpace c || c == ')') (T.drop (T.length before + T.length text) after))
       in if T.length text >= 2 && T.length closing >= parens
            then (Just (ReqFile (T.dropEnd 1 (T.drop 1 text))), mkSpan fid start (start + bytes text))
            else (Nothing, mkSpan fid from from)
    bytes = BS.length . TE.encodeUtf8
    isNameChar c = isAlphaNum c || c == '_' || c == '\''
    -- the text from its quotation mark to the other; empty where there is none
    literal t = case T.uncons t of
      Just ('"', rest) -> T.take (1 + textLength rest) t
      _ -> ""
    textLength t = case T.uncons t of
      Nothing -> 0
      Just ('"', _) -> 1
      Just ('\\', rest) -> 1 + min 1 (T.length rest) + textLength (T.drop 1 rest)
      Just (_, rest) -> 1 + textLength rest
    character t = case T.uncons t of
      Just ('\\', rest) -> Just (T.take (2 + T.length (T.takeWhile (/= '\'') (T.drop 1 rest)) + 1) t)
      Just (_, rest) | "'" `T.isPrefixOf` rest -> Just (T.take 2 t)
      _ -> Nothing

embedDiagToGolem :: Map FilePath (FileId, LineIndex) -> FilePath -> EmbedDiagnostic -> Diagnostic
embedDiagToGolem fileIdx fallbackPath ed =
  let path = if T.null (edFile ed) then fallbackPath else T.unpack (edFile ed)
      sp = case Map.lookup path fileIdx <|> Map.lookup fallbackPath fileIdx of
        Nothing -> mkSpan (FileId 0) 0 0
        Just (f, li) ->
          let off = emetOffset li (edLine ed) (edColumn ed)
           in mkSpan f off off
      rawCode = edCode ed
      code
        | Just stripped <- T.stripPrefix "emet/" rawCode,
          stripped `elem` ["E02109", "E04100", "E04101", "E04102"] =
            stripped
        | rawCode `elem` ["E02109", "E04100", "E04101", "E04102"] = rawCode
        | "G03" `T.isPrefixOf` rawCode || "E0" `T.isPrefixOf` rawCode || "emet/" `T.isPrefixOf` rawCode = rawCode
        | otherwise = "emet/" <> rawCode
      sev
        | code == "E02109" || edSeverity ed == "Notice" = Notice
        | edSeverity ed == "Warning" = Warning
        | otherwise = Error
   in diagnostic code sev sp (edMessage ed)

-- | The offset of a line and a column of emet, which count from 1; Golem counts from 0.
emetOffset :: LineIndex -> Int -> Int -> Int
emetOffset li line column = fromMaybe 0 (lineColToOffset li (LineCol (max 0 (line - 1)) (max 0 (column - 1))))

-- | The line of the declaration of a function; emet counts from its first annotation.
embedDeclSpan :: EmbedProgram -> FilePath -> ResolvedExport -> SrcSpan -> SrcSpan
embedDeclSpan prog path rex fallback =
  case Map.lookup path (epFileIds prog) of
    Nothing -> fallback
    Just (fid, li) ->
      let off = emetOffset li (declarationLine li (reExport rex)) 1
       in mkSpan fid off off

-- | The line of the signature of a function, below its annotations.
declarationLine :: LineIndex -> Embed.EmbedExport -> Int
declarationLine li ex = fromMaybe from (find (T.isPrefixOf "pub " . lineText li . subtract 1) [from .. lineCount li])
  where
    from = max 1 (Embed.exDeclarationLine ex)

embedMapCallError :: EmbedProgram -> FilePath -> ResolvedExport -> Int64 -> SrcSpan -> EmbedError -> [Diagnostic]
embedMapCallError prog path rex limit caller = \case
  EmbedCallFailed msg eds
    | any (\d -> edCode d == ("emet/" <> "E04" <> "107") || edCode d == ("E04" <> "107")) eds ->
        let decl = embedDeclSpan prog path rex caller
            d = diagnostic "E04103" Error decl ("関数が返した値の延べの大きさが上限（" <> T.pack (show limit) <> "）を超えました: " <> reSourceName rex)
         in [d {diagRelated = [(caller, "呼び出しの元")]}]
    | any (\d -> edCode d `elem` ["E04100", "emet/E04100", "E04101", "emet/E04101", "E04102", "emet/E04102"]) eds ->
        [(whileRunning ed) {diagRelated = [(caller, "呼び出しの元")]} | ed <- eds]
    | not (null eds) ->
        map whileRunning eds
    | otherwise ->
        [diagnostic "E04100" Error caller msg]
  EmbedUnconvertibleData tName mName ->
    let d = diagnostic "E06101" Error caller ("変換できないデータ型です: " <> tName <> maybe "" (" (" <>) mName <> maybe "" (const ")") mName)
     in [d {diagRelated = [(embedDeclSpan prog path rex caller, "関数の宣言")]}]
  EmbedDecodeFailed msg ->
    [diagnostic "E06104" Error caller msg]
  EmbedLoadFailed eds ->
    map (embedDiagToGolem (epFileIds prog) path) eds
  EmbedRefused d -> [d]
  where
    -- emet gives the top of the file for an error without a place, and then it is at the function (root ADR 0609)
    whileRunning ed
      | (edLine ed, edColumn ed) == (1, 1) = d {diagSpan = embedDeclSpan prog path rex caller}
      | otherwise = d
      where
        d = embedDiagToGolem (epFileIds prog) path ed

embedFunctionNamespaces :: Handlers -> EmbedProgram -> Map FilePath FunctionNamespace
embedFunctionNamespaces hs prog =
  Map.mapWithKey
    ( \path entry ->
        let exports = Map.findWithDefault [] path (epExports prog)
            exprExports = Map.findWithDefault [] path (epExprExports prog)
         in FunctionNamespace
              { fnInline = Map.fromList [(rePublicName r, embedInlineFunction hs prog path entry r) | r <- exports, reKind r == ExportInline],
                fnBlock = Map.fromList [(rePublicName r, embedBlockFunction hs prog path entry r) | r <- exports, reKind r == ExportBlock],
                fnExpr = Map.fromList [(Embed.exName ex, f) | ex <- exprExports, let r = ResolvedExport (Embed.exName ex) (Embed.exName ex) ExportInline ex, Just f <- [embedExprFunction hs prog path entry r]],
                fnOthers =
                  Map.fromList
                    [ ( rePublicName r,
                        case reKind r of
                          ExportInline -> "inline のコマンドです"
                          ExportBlock -> "block のコマンドです"
                          ExportFilter -> "filter です"
                          ExportBook -> "book フィルタです"
                      )
                    | r <- exports
                    ]
              }
    )
    (epEntries prog)

embedExportArgs :: ResolvedExport -> [ExportArg]
embedExportArgs rex =
  let ex = reExport rex
      hasVarargs = any (\a -> eaName a == "varargs") (Embed.exAnnotations ex)
      paramTypes = Embed.exParams ex
      isSlot t = isProseStruct t || isBodyStruct t
      (trailingSlotRev, leadingRev) = span isSlot (reverse paramTypes)
      slotTypes = reverse trailingSlotRev
      nonSlotTypes = reverse leadingRev
      defaultPairs =
        [ (k, v)
        | a <- Embed.exAnnotations ex,
          eaName a `elem` ["defaults", "default"],
          EmbedAnnotationArg (Just k) v <- eaArgs a
        ]
      nDefaults = min (length defaultPairs) (length nonSlotTypes)
      nNonKw = length nonSlotTypes - nDefaults
      (nonKwTypes, kwTypes) = splitAt nNonKw nonSlotTypes
      (posTypes, varType) =
        if hasVarargs && not (null nonKwTypes)
          then case reverse nonKwTypes of
            (TyList t : restRev) -> (reverse restRev, Just (tsToArgType t))
            (TyCon "List" [t] : restRev) -> (reverse restRev, Just (tsToArgType t))
            _ -> (nonKwTypes, Nothing)
          else (nonKwTypes, Nothing)
      kwParams =
        [ ArgKeyword k (tsToArgType t) (embedArgToValue (termToArg val))
        | ((k, val), t) <- zip defaultPairs kwTypes
        ]
      toExportArg t
        | isProseStruct t = ArgProse
        | isBodyStruct t = ArgBody
        | otherwise = ArgPositional (tsToArgType t)
   in map toExportArg posTypes <> kwParams <> [ArgVarargs vt | Just vt <- [varType]] <> map toExportArg slotTypes
  where
    termToArg TNull = Embed.ArgUnit
    termToArg (TBool b) = Embed.ArgBool b
    termToArg (TString s) = Embed.ArgString s
    termToArg (TInt i) = Embed.ArgInt (fromIntegral i)
    termToArg (TInteger i) = Embed.ArgInt i
    termToArg (THalf f) = Embed.ArgValue (ValRat (toRational f))
    termToArg (TFloat f) = Embed.ArgValue (ValRat (toRational f))
    termToArg (TDouble d) = Embed.ArgValue (ValRat (toRational d))
    termToArg (TList xs) = Embed.ArgList (map termToArg xs)
    termToArg (TMap [(TString "$nat", TString s)]) = maybe Embed.ArgUnit Embed.ArgInt (readMaybe (T.unpack s))
    termToArg (TMap [(TString "$int", TString s)]) = maybe Embed.ArgUnit Embed.ArgInt (readMaybe (T.unpack s))
    termToArg (TMap [(TString "$rat", TString s)]) = maybe Embed.ArgUnit (Embed.ArgValue . ValRat) (parseRat s)
    termToArg (TMap [(TString "$symbol", TString s)]) = Embed.ArgSymbol s
    termToArg _ = Embed.ArgUnit
    parseRat s = case T.splitOn "/" s of
      [numT, denT] -> do
        n <- readMaybe (T.unpack numT)
        d <- readMaybe (T.unpack denT)
        if d == 0 then Nothing else Just (n % d)
      _ -> Nothing

embedParamsOf :: ResolvedExport -> Params
embedParamsOf rex =
  let args = embedExportArgs rex
   in Params
        [t | ArgPositional t <- args]
        (case [t | ArgVarargs t <- args] of t : _ -> Just t; [] -> Nothing)
        [KeywordParam n t d | ArgKeyword n t d <- args]

isProseStruct :: EmbedTypeStruct -> Bool
isProseStruct = \case
  TyCon "Inlines" [] -> True
  TyQualCon ["golem", "types"] "Inlines" [] -> True
  TyList (TyCon "Inline" []) -> True
  TyList (TyQualCon ["golem", "types"] "Inline" []) -> True
  TyCon "List" [TyCon "Inline" []] -> True
  TyCon "List" [TyQualCon ["golem", "types"] "Inline" []] -> True
  _ -> False

isBodyStruct :: EmbedTypeStruct -> Bool
isBodyStruct = \case
  TyCon "Blocks" [] -> True
  TyQualCon ["golem", "types"] "Blocks" [] -> True
  TyList (TyCon "Block" []) -> True
  TyList (TyQualCon ["golem", "types"] "Block" []) -> True
  TyCon "List" [TyCon "Block" []] -> True
  TyCon "List" [TyQualCon ["golem", "types"] "Block" []] -> True
  _ -> False

tsToArgType :: EmbedTypeStruct -> ArgType
tsToArgType = \case
  TyCon "Nat" [] -> ArgNat
  TyCon "Int" [] -> ArgInt
  TyCon "Rat" [] -> ArgRat
  TyCon "Bool" [] -> ArgBool
  TyCon "String" [] -> ArgString
  TyCon "Symbol" [] -> ArgSymbol
  TyCon "Color" [] -> ArgSymbol
  TyCon "Path" [] -> ArgString
  TyList t -> ArgList (tsToArgType t)
  TyCon "List" [t] -> ArgList (tsToArgType t)
  _ -> ArgString

embedArgToValue :: Embed.EmbedArg -> Value
embedArgToValue = \case
  Embed.ArgUnit -> VNil
  Embed.ArgBool b -> VBool b
  Embed.ArgInt i -> if i >= 0 then VNat (fromInteger i) else VInt i
  Embed.ArgNat n -> VNat n
  Embed.ArgString s -> VString s
  Embed.ArgSymbol s -> VSymbol s
  Embed.ArgList xs -> VArray (map embedArgToValue xs)
  Embed.ArgValue v -> fromMaybe VNil (embedValueToGolemValue ArgString v)

valueToEmbedArg :: Value -> Embed.EmbedArg
valueToEmbedArg = \case
  VNil -> Embed.ArgUnit
  VBool b -> Embed.ArgBool b
  VNat n -> Embed.ArgNat n
  VInt i -> Embed.ArgInt i
  VRat r -> Embed.ArgValue (ValRat r)
  VString s -> Embed.ArgString s
  VSymbol s -> Embed.ArgSymbol s
  VArray xs -> Embed.ArgList (map valueToEmbedArg xs)
  VPublicAdt _ _ key fields -> Embed.ArgValue (ValCon key (map valueToEmbedVal fields))
  _ -> Embed.ArgUnit

valueToEmbedVal :: Value -> EmbedValue
valueToEmbedVal = \case
  VNil -> ValUnit
  VBool b -> ValBool b
  VNat n -> ValInt (toInteger n)
  VInt i -> ValInt i
  VRat r -> ValRat r
  VString s -> ValString s
  VSymbol s -> ValSymbol s
  VArray xs -> ValList (map valueToEmbedVal xs)
  VPublicAdt _ _ key fields -> ValCon key (map valueToEmbedVal fields)
  _ -> ValUnit

embedValueToGolemValue :: ArgType -> EmbedValue -> Maybe Value
embedValueToGolemValue ty val = case (ty, val) of
  (ArgNat, ValInt i) | i >= 0 -> Just (VNat (fromInteger i))
  (ArgInt, ValInt i) -> Just (VInt i)
  (ArgRat, ValRat r) -> Just (VRat r)
  (ArgRat, ValInt i) -> Just (VRat (fromInteger i))
  (ArgBool, ValBool b) -> Just (VBool b)
  (ArgString, ValString s) -> Just (VString s)
  (ArgSymbol, ValSymbol s) -> Just (VSymbol s)
  (ArgList t, ValList xs) -> VArray <$> traverse (embedValueToGolemValue t) xs
  (_, ValString s) -> Just (VString s)
  (_, ValBool b) -> Just (VBool b)
  (_, ValInt i) -> Just (if i >= 0 then VNat (fromInteger i) else VInt i)
  (_, ValRat r) -> Just (VRat r)
  _ -> Nothing

embedArguments :: ResolvedExport -> [Value] -> [Enc EmbedValue] -> Enc [Embed.EmbedArg]
embedArguments rex = go (embedExportArgs rex)
  where
    go [] _ _ = pure []
    go (a : as) vs rs = case a of
      ArgProse -> slot as vs rs
      ArgBody -> slot as vs rs
      _ -> case vs of
        v : more -> (valueToEmbedArg v :) <$> go as more rs
        [] -> go as [] rs
    slot as vs = \case
      r : more -> (\v rest -> Embed.ArgValue v : rest) <$> r <*> go as vs more
      [] -> go as vs []

embedInvalid :: SrcSpan -> FilePath -> ResolvedExport -> Text -> Diagnostic
embedInvalid sp path rex why =
  diagnostic "E06104" Error sp ("関数の出力が意味論 IR の規則に反しています（" <> T.pack path <> " の " <> reSourceName rex <> "）: " <> why)

embedInlineFunction :: Handlers -> EmbedProgram -> FilePath -> EmbedEntry -> ResolvedExport -> InlineFunction
embedInlineFunction hs prog path entry rex =
  let params = embedParamsOf rex
      proseCount = length [() | ArgProse <- embedExportArgs rex]
   in MeteredInlineFunction params proseCount (Embed.exSignature (reExport rex)) call callMetered
  where
    call vals slots sp = let (out, _, _) = callMetered Nothing vals slots sp in out
    callMetered mLimit vals slots sp = unsafePerformIO $ do
      let limit = fromMaybe stepLimit mLimit
          (args, carried) = runEnc (embedArguments rex vals (map encodeInlinesValue slots))
          cfg = EmbedCallConfig hs {handleCaller = Just sp} (Just limit) (Just limit) Nothing
      (res, warnings) <- Embed.callEntryCollecting entry cfg (reSourceName rex) args
      pure $ case res of
        Left err -> (Left (embedMapCallError prog path rex limit sp err), warnings, 0)
        Right (val, spent) ->
          let (val', hostErrs, hostWarns) = resolveHostValues sp Map.empty carried val
              decoded = case val' of
                ValInlines out -> Right out
                ValList [] -> Right []
                _ -> decodeInlinesValue carried sp val'
              found = warnings <> hostWarns
           in case decoded of
                _ | not (null hostErrs) -> (Left hostErrs, found, spent)
                Left why -> (Left [embedInvalid sp path rex why], found, spent)
                Right out -> case validateInlines (const (Just maxBound)) (carriedDeferred carried) out of
                  [] -> (Right out, found, spent)
                  errs -> (Left [embedInvalid sp path rex (T.intercalate "、" errs)], found, spent)

embedBlockFunction :: Handlers -> EmbedProgram -> FilePath -> EmbedEntry -> ResolvedExport -> BlockFunction
embedBlockFunction hs prog path entry rex
  | isDrawingType (Embed.exReturnType (reExport rex)) =
      DrawingBlockFunction params hasProse hasBody (Embed.exSignature (reExport rex)) (callDrawing decodeDrawingValue)
  | isPdfProgramType (Embed.exReturnType (reExport rex)) =
      DrawingBlockFunction params hasProse hasBody (Embed.exSignature (reExport rex)) (callDrawing decodePdfProgramValue)
  | otherwise =
      MeteredBlockFunction params hasProse hasBody (Embed.exSignature (reExport rex)) call callMetered
  where
    params = embedParamsOf rex
    exportArgs = embedExportArgs rex
    hasProse = not (null [() | ArgProse <- exportArgs])
    hasBody = not (null [() | ArgBody <- exportArgs])
    isDrawingType (TyCon "Drawing" []) = True
    isDrawingType (TyQualCon ["golem", "layout"] "Drawing" []) = True
    isDrawingType _ = False
    isPdfProgramType (TyCon "Program" []) = True
    isPdfProgramType (TyQualCon ["golem", "pdf"] "Program" []) = True
    isPdfProgramType _ = False
    slotsFor mProse body =
      [encodeInlinesValue prose | ArgProse <- exportArgs, Just prose <- [mProse]]
        <> [encodeBlocksValue body | ArgBody <- exportArgs]
    callDrawing decode mLimit vals mProse body sp = unsafePerformIO $ do
      let limit = fromMaybe stepLimit mLimit
          (args, _) = runEnc (embedArguments rex vals (slotsFor mProse body))
          cfg = EmbedCallConfig hs {handleCaller = Just sp} (Just limit) (Just limit) Nothing
      res <- callEntryWithConfig entry cfg (reSourceName rex) args
      pure $ case res of
        Left err -> (Left (embedMapCallError prog path rex limit sp err), 0)
        Right (val, spent) -> case decode val of
          Left why -> (Left [embedInvalid sp path rex why], spent)
          Right drawing -> (Right drawing, spent)
    call vals mProse body sp = let (out, _, _) = callMetered Nothing vals mProse body sp in out
    callMetered mLimit vals mProse body sp = unsafePerformIO $ do
      let limit = fromMaybe stepLimit mLimit
          (args, carried) = runEnc (embedArguments rex vals (slotsFor mProse body))
          cfg = EmbedCallConfig hs {handleCaller = Just sp} (Just limit) (Just limit) Nothing
      (res, warnings) <- Embed.callEntryCollecting entry cfg (reSourceName rex) args
      pure $ case res of
        Left err -> (Left (embedMapCallError prog path rex limit sp err), warnings, 0)
        Right (val, spent) ->
          let (val', hostErrs, hostWarns) = resolveHostValues sp Map.empty carried val
              decoded = case val' of
                ValBlocks out -> Right out
                ValList [] -> Right []
                _ -> decodeBlocksValue carried sp val'
              found = warnings <> hostWarns
           in case decoded of
                _ | not (null hostErrs) -> (Left hostErrs, found, spent)
                Left why -> (Left [embedInvalid sp path rex why], found, spent)
                Right out0 ->
                  let out = restoreBlocks ((/= sp) . blockSpan) body out0
                      made = filter (`notElem` body) out
                      errs = concatMap madeKind made <> validateCommandBlocks (const (Just maxBound)) (carriedDeferred carried) out <> pathErrors (pathNumbers body) out
                   in if null errs
                        then (Right out, found, spent)
                        else (Left [embedInvalid sp path rex (T.intercalate "、" errs)], found, spent)

embedSeparatorFunction :: Handlers -> EmbedProgram -> SrcSpan -> FilePath -> ResolvedExport -> BlockFunction
embedSeparatorFunction hs prog site path rex =
  BlockFunction (embedParamsOf rex) False False (Embed.exSignature (reExport rex)) $ \_ _ _ sp ->
    case Map.lookup path (epEntries prog) of
      Nothing -> Left [embedInvalid sp path rex "モジュールが見つかりません"]
      Just entry -> unsafePerformIO $ do
        let cfg = EmbedCallConfig hs {handleCaller = Just site} (Just stepLimit) (Just stepLimit) Nothing
        (res, warnings) <- Embed.callEntryCollecting entry cfg (reSourceName rex) []
        pure $ case res of
          Left err -> Left (warnings <> embedMapCallError prog path rex stepLimit site err)
          Right (val, _) ->
            let (val', hostErrs, _) = resolveHostValues sp Map.empty emptyCarried val
                decoded = case val' of
                  ValBlocks out -> Right out
                  ValList [] -> Right []
                  _ -> decodeBlocksValue emptyCarried sp val'
             in case decoded of
                  _ | not (null hostErrs) -> Left hostErrs
                  Left why -> Left [embedInvalid sp path rex why]
                  Right out ->
                    let kinds = concatMap (\b -> case blockBody b of BlankLines _ -> []; PathBlock _ -> ["区切りの定義はパスを返せません"]; _ -> blockKind b) out
                        recursive = ["区切りの定義から区切りを返せません" | any hasSeparator out]
                        errs = kinds <> recursive <> map snd (validateDocument (const (Just maxBound)) [] (Document (spanFile sp) out))
                     in if null errs then Right out else Left [embedInvalid sp path rex (T.intercalate "、" errs)]
  where
    hasSeparator b = case blockBody b of
      Separator _ -> True
      BulletList xs -> any (any hasSeparator . itemBlocks) xs
      OrderedList xs -> any (any hasSeparator . itemBlocks) xs
      DefList xs -> any (any (any hasSeparator) . dgDefs) xs
      FigureBlock f -> any hasSeparator (figCaption f)
      FrameBlock _ bs -> any hasSeparator bs
      QuoteBlock bs -> any hasSeparator bs
      TocBlock _ bs -> any hasSeparator bs
      _ -> False

embedExprFunction :: Handlers -> EmbedProgram -> FilePath -> EmbedEntry -> ResolvedExport -> Maybe ExprFunction
embedExprFunction hs prog path entry rex =
  let params = embedParamsOf rex
      retTy = tsToArgType (Embed.exReturnType (reExport rex))
      sig = Embed.exSignature (reExport rex)
   in Just (ExprFunction params retTy sig invoke)
  where
    invoke values sp = unsafePerformIO $ do
      let (args, _) = runEnc (embedArguments rex values [])
          cfg = EmbedCallConfig hs {handleCaller = Just sp} (Just stepLimit) (Just stepLimit) Nothing
      res <- callEntryWithConfig entry cfg (reSourceName rex) args
      pure $ case res of
        Left err -> Left (fromMaybe (embedInvalid sp path rex "評価に失敗しました") (listToMaybe (embedMapCallError prog path rex stepLimit sp err)))
        Right (val, _) -> case embedValueToGolemValue (tsToArgType (Embed.exReturnType (reExport rex))) val of
          Just v -> Right v
          Nothing ->
            let d = diagnostic "E06101" Error sp ("関数が .gm の値に写せない値を返しました: " <> reSourceName rex)
             in Left d {diagRelated = [(embedDeclSpan prog path rex sp, "関数の宣言")]}

embedFilterOf ::
  Handlers ->
  EmbedProgram ->
  FilePath ->
  Text ->
  Maybe (Maybe SrcSpan -> Int -> CommandHandler -> Document -> Either [Diagnostic] (Document, [Diagnostic], CommandHandler))
embedFilterOf hs prog path name = do
  entry <- Map.lookup path (epEntries prog)
  rex <- listToMaybe [r | r <- Map.findWithDefault [] path (epExports prog), reKind r == ExportFilter, rePublicName r == name]
  Just $ \site bytes commands0 doc -> unsafePerformIO $ do
    let top = mkSpan (docFile doc) 0 0
        caller = fromMaybe top site
        decl = embedDeclSpan prog path rex caller
        limit = filterFuel bytes
        (arg, carried0) = runEnc (encodeBlocksValue (docBlocks doc))
    commandSteps <- newIORef 0
    stateRef <- newIORef (commands0, carried0, 1 :: Integer, Map.empty :: Map.Map Integer [EmbedValue])
    let runCommandCall place payload = case decodeCallPayload payload of
          Nothing -> pure (Right (0, []))
          Just (cmdName, cargs) -> do
            (h, c, nextId, callMap) <- readIORef stateRef
            case resolveHostSpan caller callMap c place of
              Left d -> pure (Left d)
              Right given -> do
                before <- readIORef commandSteps
                let CommandCall out ds steps h' = chCall h (limit - before) (fromMaybe caller given) cmdName cargs
                    (r, c') = runEncWith c (encodeInlines out)
                    vals = case resultToEmbedValue r of
                      ValList vs -> vs
                      other -> [other]
                atomicModifyIORef' stateRef (const ((h', c', nextId + 1, Map.insert nextId vals callMap), ()))
                writeIORef commandSteps (before + steps)
                pure (if before + steps > limit then Left overSteps else Right (nextId, ds))
        overSteps = (diagnostic "E04100" Error decl ("関数の評価の手数が上限（" <> T.pack (show limit) <> " 手）を超えました: " <> reSourceName rex)) {diagRelated = [(caller, "呼び出しの元")]}
        hs' = hs {handleCaller = Just caller, handleCommand = Just runCommandCall}
        cfg = EmbedCallConfig hs' (Just limit) (Just limit) Nothing
    (res, warnings) <- Embed.callEntryCollecting entry cfg (reSourceName rex) [Embed.ArgValue arg]
    (commands', carried1, _, callMap) <- readIORef stateRef
    byCommands <- readIORef commandSteps
    pure $ case res of
      Left err -> Left (warnings <> embedMapCallError prog path rex limit caller err)
      Right (_, spent) | spent + byCommands > limit -> Left (warnings <> [overSteps])
      Right (val, _) ->
        let (val', hostErrs, hostWarns) = resolveHostValues decl callMap carried1 val
         in if not (null hostErrs)
              then Left hostErrs
              else
                let decoded = case val' of
                      ValBlocks out0 -> Right out0
                      ValList [] -> Right []
                      _ -> decodeFilterBlocksValue carried1 top decl val'
                 in case decoded of
                      Left why -> Left [embedInvalid top path rex why]
                      Right out0 ->
                        let doc' = settleMade (Document (docFile doc) (restoreBlocks hasOwnPlace (docBlocks doc) out0))
                            out = docBlocks doc'
                            figures = [b | b@(Block _ _ _ (FigureBlock _)) <- allBlocks (docBlocks doc)]
                            newFigures = [bsp | b@(Block bsp _ _ (FigureBlock _)) <- allBlocks out, b `notElem` figures]
                         in case [(bsp, "フィルタが作った図版です") | bsp <- newFigures]
                              <> validateDocument (const (Just maxBound)) (carriedDeferred carried1) doc'
                              <> map (top,) (pathErrors (pathNumbers (docBlocks doc)) out) of
                              [] -> Right (doc', warnings <> hostWarns, commands')
                              errs -> Left [embedInvalid at path rex why | (at, why) <- errs]

embedBookFilterOf ::
  Handlers ->
  EmbedProgram ->
  FilePath ->
  Text ->
  Maybe (Maybe SrcSpan -> Int -> [Document] -> Either [Diagnostic] ([Document], [Diagnostic]))
embedBookFilterOf hs prog path name = do
  entry <- Map.lookup path (epEntries prog)
  rex <- listToMaybe [r | r <- Map.findWithDefault [] path (epExports prog), reKind r == ExportBook, rePublicName r == name]
  Just $ \site bytes docs -> unsafePerformIO $ do
    let declared = embedDeclSpan prog path rex (mkSpan (FileId 0) 0 0)
        limit = filterFuel bytes
        caller = fromMaybe declared site
        top = case docs of
          d : _ -> mkSpan (docFile d) 0 0
          [] -> caller
        (args, carried) = runEnc (traverse (encodeBlocksValue . docBlocks) docs)
        hs' = hs {handleCaller = Just caller}
        cfg = EmbedCallConfig hs' (Just limit) (Just limit) Nothing
        count n = T.pack (show n)
        miscounted m =
          let d = diagnostic "E06120" Error caller ("本のフィルタが返した一覧の要素の数（" <> count m <> "）が、章のファイルの数（" <> count (length docs) <> "）と違います: " <> rePublicName rex)
           in d {diagRelated = [(declared, "pub book の宣言")]}
        declaresPath = \case
          PathNumber _ -> False
          _ -> True
        element doc x =
          let fileTop = mkSpan (docFile doc) 0 0
              (x', hostErrs, hostWarns) = resolveHostValues declared Map.empty carried x
              decoded = case x' of
                ValBlocks out0 -> Right out0
                ValList [] -> Right []
                _ -> decodeFilterBlocksValue carried fileTop declared x'
           in case decoded of
                _ | not (null hostErrs) -> Left hostErrs
                Left why -> Left [embedInvalid fileTop path rex why]
                Right out0 ->
                  let doc' = settleMade (Document (docFile doc) (restoreBlocks hasOwnPlace (concatMap docBlocks docs) out0))
                      out = allBlocks (docBlocks doc')
                      known = pathNumbers (docBlocks doc)
                      numbers = [(bsp, n) | Block bsp _ _ (PathBlock (PathNumber n)) <- out]
                   in case [(bsp, "本のフィルタが作った図版です") | b@(Block bsp _ _ (FigureBlock _)) <- out, b `notElem` [fb | d <- docs, fb@(Block _ _ _ (FigureBlock _)) <- allBlocks (docBlocks d)]]
                        <> validateDocument (const (Just maxBound)) (carriedDeferred carried) doc'
                        <> [(bsp, "本のフィルタはパスを宣言できません") | Block bsp _ _ (PathBlock ref) <- out, declaresPath ref]
                        <> [(bsp, "原稿の形の表にないパスの番号です: " <> count n) | (bsp, n) <- numbers, n `notElem` known]
                        <> [(bsp, "同じ番号のパスが二つあります: " <> count n) | (i, (bsp, n)) <- zip [0 :: Int ..] numbers, n `elem` map snd (take i numbers)] of
                        [] -> Right (doc', hostWarns)
                        errs -> Left [embedInvalid at path rex why | (at, why) <- errs]
    (res, warnings) <- Embed.callEntryCollecting entry cfg (reSourceName rex) [Embed.ArgValue (ValList args)]
    pure $ case res of
      Left err -> Left (warnings <> embedMapCallError prog path rex limit caller err)
      Right (ValList xs, _)
        | length xs /= length docs -> Left [miscounted (length xs)]
        | otherwise -> case partitionEithers (zipWith element docs xs) of
            ([], made) -> Right (map fst made, warnings <> concatMap snd made)
            (errs, _) -> Left (concat errs)
      Right _ -> Left [embedInvalid top path rex "本のフィルタの戻り値が一覧ではありません"]

-- | The name and the arguments of a command that @inline::call@ writes.
decodeCallPayload :: Text -> Maybe (Text, [CommandArg])
decodeCallPayload payload = case T.splitOn "\t" payload of
  nameRaw : argRaws -> (unescapeField nameRaw,) <$> traverse parseArg argRaws
  _ -> Nothing
  where
    parseArg t
      | Just rest <- T.stripPrefix "W:" t = Just (CommandWord (unescapeField rest))
      | Just rest <- T.stripPrefix "K:" t =
          let (k, v) = T.breakOn "=" rest
           in if T.null v
                then Nothing
                else Just (CommandKeyword (unescapeField k) (unescapeField (T.drop 1 v)))
      | otherwise = Nothing
    unescapeField = go . T.unpack
      where
        go [] = ""
        go ('\\' : '\\' : xs) = "\\" <> go xs
        go ('\\' : 't' : xs) = "\t" <> go xs
        go ('\\' : 'n' : xs) = "\n" <> go xs
        go (x : xs) = T.singleton x <> go xs

-- | Whether a block that a filter returns has a place that @at@ or @inherit@ gave.
hasOwnPlace :: Block -> Bool
hasOwnPlace = isNothing . madeBy . blockSpan

-- | The errors and the warnings that the values for Golem give, in reverse.
type Host = State ([Diagnostic], [Diagnostic])

{- | A value that a function returns, with what its values for Golem ask for
done: the results of the commands, the nodes of @at@ and @inherit@ and the
texts with a warning. With it are the errors that stop the function and the
diagnostics to report. A node comes with the index of what it carried in
(@$in@), and it keeps the index only below @at@ and @inherit@; the others are
found again by 'restoreBlocks'.
-}
resolveHostValues :: SrcSpan -> Map Integer [EmbedValue] -> Carried -> EmbedValue -> (EmbedValue, [Diagnostic], [Diagnostic])
resolveHostValues fallback calls carried root =
  let (val, (errs, found)) = runState (hostValue fallback calls carried root) ([], [])
   in (val, reverse errs, reverse found)

-- | The place that a value of @InlineSpan@ stands for, nothing for a node without a place in the source.
resolveHostSpan :: SrcSpan -> Map Integer [EmbedValue] -> Carried -> EmbedValue -> Either Diagnostic (Maybe SrcSpan)
resolveHostSpan fallback calls carried place = case runState (hostPlace fallback calls carried place) ([], []) of
  (_, (d : _, _)) -> Left d
  (sp, _) -> Right sp

hostValue :: SrcSpan -> Map Integer [EmbedValue] -> Carried -> EmbedValue -> Host EmbedValue
hostValue fallback calls carried = go
  where
    go = \case
      ValList xs -> ValList . coalesceTexts . concat <$> traverse element xs
      ValTuple xs -> ValTuple <$> traverse go xs
      ValCon c fields -> ValCon c <$> traverse go (fst (ownFields fields))
      other -> pure other
    element v
      | forHost v = hostNodes fallback calls carried v
      | otherwise = (: []) <$> go v
    coalesceTexts :: [EmbedValue] -> [EmbedValue]
    coalesceTexts (ValCon "Text" (ValString a : restA) : ValCon "Text" (ValString b : _) : rest) =
      coalesceTexts (ValCon "Text" (ValString (a <> b) : restA) : rest)
    coalesceTexts (x : rest) = x : coalesceTexts rest
    coalesceTexts [] = []

-- | The nodes that a node of a function stands for, with what each carries after its fields; a command gives any number.
hostNodes :: SrcSpan -> Map Integer [EmbedValue] -> Carried -> EmbedValue -> Host [EmbedValue]
hostNodes fallback calls carried = nodes
  where
    nodes = \case
      ValCon "HostCall" [ValInt hid] -> pure (Map.findWithDefault [] hid calls)
      ValCon "HostDiag" [ValString code, place, ValString txt] -> do
        sp <- placeOf place
        let msg = case code of
              "G02348" -> "表に無い絵文字の短縮名です: " <> txt
              "G02350" -> "数の糖衣構文の形が合いません: " <> txt
              "G02351" -> "ルビの糖衣構文に親文字か読みがありません: " <> txt
              _ -> txt
        report (diagnostic code Warning (fromMaybe fallback sp) msg)
        pure [putAt sp (ValCon "Text" [ValString txt])]
      ValCon "InlineAt" [place, x] -> at place x
      ValCon "BlockAt" [place, x] -> at place x
      ValCon "InlineInherit" [old, new] -> inherit "Inline.inherit" old new
      ValCon "BlockInherit" [old, new] -> inherit "Block.inherit" old new
      ValCon c fields -> do
        let (own, carries) = ownFields fields
        inner <- traverse (hostValue fallback calls carried) own
        pure [ValCon c (inner <> carries)]
      other -> pure [other]
    placeOf = hostPlace fallback calls carried
    report d = modify' (second (d :))
    at place x = do
      sp <- placeOf place
      map (putAt sp) <$> nodes x
    putAt = \case
      Just sp -> \case
        ValCon c fields -> ValCon c (fields <> [atField sp])
        other -> other
      Nothing -> id
    atField sp = let FileId f = spanFile sp in ValCon "$at" (map (ValInt . toInteger) [f, spanStart sp, spanEnd sp])
    inherit name old new = do
      olds <- nodesRead fallback calls carried old
      news <- nodes new
      case olds of
        [ValCon co fo] | Just sp <- sourceOf carried fo -> traverse (inheritOne name sp co fo) news
        _ -> pure news
    -- the rules of root ADR 0608 for a node made anew from one with a place in the source
    inheritOne :: Text -> SrcSpan -> Text -> [EmbedValue] -> EmbedValue -> Host EmbedValue
    inheritOne name sp co fo = \case
      new@(ValCon cn fnew)
        | co /= cn -> new <$ report (diagnostic "G02353" Error (plainSpan sp) (name <> " の二つのノードの構成子が違います: " <> co <> " と " <> cn))
        | otherwise ->
            let (ownOld, carries) = ownFields fo
                (own, _) = ownFields fnew
             in pure (ValCon cn (own <> carries <> [atField sp | co == "Text", ownOld /= own]))
      other -> pure other

-- | The place of a value of @InlineSpan@ (root ADR 0609).
hostPlace :: SrcSpan -> Map Integer [EmbedValue] -> Carried -> EmbedValue -> Host (Maybe SrcSpan)
hostPlace fallback calls carried = \case
  ValCon "InlineSpan" [x, ValInt i, ValInt j] ->
    nodesRead fallback calls carried x >>= \case
      [ValCon "Text" fields@(ValString t : _)]
        | i < 0 || i > j || j > toInteger (T.length t) -> do
            let d = diagnostic "G02355" Error fallback ("Inline.spanOf の範囲が地の文の外です: " <> T.pack (show i) <> " から " <> T.pack (show j) <> "（地の文の長さ " <> T.pack (show (T.length t)) <> "）")
            modify' (first (d {diagRelated = [(plainSpan sp, "地の文") | Just sp <- [sourceOf carried fields]]} :))
            pure Nothing
        | otherwise -> pure (sourceOf carried fields >>= \sp -> originSpan sp t (fromInteger i) (fromInteger j))
      [ValCon _ fields] -> pure (sourceOf carried fields)
      _ -> pure Nothing
  ValCon "BlockSpan" [x] ->
    nodesRead fallback calls carried x >>= \case
      [ValCon _ fields] -> pure (sourceOf carried fields)
      _ -> pure Nothing
  _ -> pure Nothing

-- | The nodes read for their place alone, which are not in the output and report nothing.
nodesRead :: SrcSpan -> Map Integer [EmbedValue] -> Carried -> EmbedValue -> Host [EmbedValue]
nodesRead fallback calls carried x
  | forHost x = do
      before <- get
      xs <- hostNodes fallback calls carried x
      xs <$ put before
  | otherwise = pure [x]

-- | Whether a value stands for nodes that Golem makes.
forHost :: EmbedValue -> Bool
forHost = \case
  ValCon c _ -> c `elem` ["HostCall", "HostDiag", "InlineAt", "InlineInherit", "BlockAt", "BlockInherit"]
  _ -> False

-- | The fields of a node and what it carries after them.
ownFields :: [EmbedValue] -> ([EmbedValue], [EmbedValue])
ownFields = break $ \case
  ValCon c _ -> c `elem` ["$in", "$at"]
  _ -> False

-- | The place in the source of a node of these fields: the last that @at@ gave, or its own when it is not borrowed.
sourceOf :: Carried -> [EmbedValue] -> Maybe SrcSpan
sourceOf carried fields = case reverse carries of
  ValCon "$at" [ValInt f, ValInt s, ValInt e] : _ -> Just (mkSpan (FileId (fromInteger f)) (fromInteger s) (fromInteger e))
  _ -> case [i | ValCon "$in" [ValInt i] <- carries] of
    i : _ | Just sp <- hiddenSpan carried i, isNothing (madeBy sp) -> Just sp
    _ -> Nothing
  where
    (_, carries) = ownFields fields
