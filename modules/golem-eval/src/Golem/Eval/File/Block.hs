{- | File evaluation, S0 (golem-eval ADR 0002): one source file and its
imports become semantic IR. Values that need the whole document (S1) or
the layout (S2) are left as 'Ref' and 'Deferred' inlines.

The blocks, the commands written in a row, the languages, the paragraph
styles, and the figures, tables and listings (root ADR 0497).
-}
module Golem.Eval.File.Block
  ( evalFile,
    prepareFileEvaluation,
    collapseBlankLines,
    fileOverrides,
    receivesNextStyle,
    isBreakCommand,
    afterFilters,
    styleMathMacroDiags,
  )
where

import Control.Applicative ((<|>))
import Control.Monad (filterM, foldM, forM, forM_, unless, void, when)
import Control.Monad.State.Strict
import Data.Bifunctor qualified as Bi
import Data.ByteString (ByteString)
import Data.ByteString qualified as BS
import Data.Char (isAsciiLower, isAsciiUpper, isDigit, isSpace)
import Data.Either (rights)
import Data.List (nub, partition, sortOn, tails)
import Data.List.NonEmpty qualified as NonEmpty
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Maybe (catMaybes, fromMaybe, isJust, isNothing, listToMaybe, mapMaybe, maybeToList)
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Golem.Doc.Drawing qualified as D
import Golem.Doc.FigureWidth (FigureWidth (..), parseCaptionGap, parseFigureWidth, readFigureWidth)
import Golem.Doc.IR
import Golem.Doc.Paragraph (theoremGroups, withoutInnerTheorems, withoutTheorems)
import Golem.Eval.Builtin
import Golem.Eval.Expr
import Golem.Eval.File.Code
import Golem.Eval.File.Context
import Golem.Eval.File.Drawing (resolveDrawing)
import Golem.Eval.File.Functions
import Golem.Eval.File.Inline
import Golem.Eval.File.Table
import Golem.Eval.File.Text
import Golem.Eval.Functions
import Golem.Eval.LiteralChecks (proofCommentDiagnostic, tcyNumberNotice)
import Golem.Eval.Paths (PathSites (..), PathStyle (..), checkPath, takeDeclared)
import Golem.Eval.RegexStyle (applyInitialStyles, dropCapDiagnostics, regexRules, regexStylesWithMatches)
import Golem.Eval.Settings
import Golem.Eval.Value
import Golem.Math.Syntax qualified as MS
import Golem.Parser.AST qualified as A
import Golem.Parser.SourceSettings
import Golem.Project.Imports (ImportForm (..), ImportSite (..), ListedName (..), importNames, importSite, importsOf)
import Golem.Project.Paths (PathError (..), normalizeRelative)
import Golem.Project.Style.Local (LocalStyles (..), LocalValue (..), StyleKind (..), checkLocalStyles, localStyleDefWithValues, paraStyleKeys, paraStyleWith, withLocalStyles)
import Golem.Project.Style.Types (Dim (..), LineBreaks (..), ParaStyleDef (..), Style (stColumnSets, stFrames, stGradients, stMasters, stMathMacros, stOutlines, stPrintingsFormat, stSeparators, stTableStyles, stTheorems), TheoremStyle (..), gradientRef, headingParaStyle, parseDim, renderPrintingTemplate)
import Golem.Syntax
import Golem.Syntax.Sha256 (sha256)
import Golem.Syntax.Text (tshow)
import Numeric.Natural (Natural)

{- | The overrides of a file (root ADR 0471), told from its @import lines
of names and the plugins as the evaluation tells them ('listedImport'):
an alias of a built-in name that is not reserved, of a space of use the
.emet gives the name in (every space for a .emet that could not be
loaded), with the shape of the names of each of those spaces. A variable
file overrides nothing.
-}
fileOverrides :: FunctionTable -> PluginHook -> A.File -> Overrides
fileOverrides table hook file =
  Overrides
    (Set.fromList ([(InlineSpace, builtinName b) | b <- Map.keys (phOverrides hook)] <> [(BlockSpace, overridableBlockName b) | b <- Map.keys (phBlockOverrides hook)]))
    [ (s, a, spanEnd sp)
    | ImportSite path (ImportNames items) sp <- rights (importsOf file),
      ListedName n _ a _ <- items,
      a `notElem` reservedNames,
      Just spaces <- [sourceSpaces path n a],
      s <- spaces,
      overridable s a
    ]
  where
    sourceSpaces path n a
      | ".emet" `T.isSuffixOf` path = case normalizeRelative (T.unpack path) >>= \p -> maybe (Left Missing) Right (Map.lookup p (ftFiles table)) of
          Right fns
            | not (ftUnloaded table) ->
                let spaces = [InlineSpace | Map.member n (fnInline fns)] <> [BlockSpace | Map.member n (fnBlock fns)] <> [ExprSpace | Map.member n (fnExpr fns)]
                 in -- an alias not of the shape of the names of every one of them is G02278 and left out
                    Just (if all (`aliasShape` a) spaces then spaces else [])
          _ -> Just [InlineSpace, BlockSpace, ExprSpace]
      | otherwise = Nothing
    overridable s a = case s of
      InlineSpace -> isJust (parseBuiltin a)
      BlockSpace -> isJust (parseOverridableBlock a)
      ExprSpace -> False

evalFile :: EvalContext -> A.File -> EvalResult
evalFile ctx file = snd (prepareFileEvaluation ctx file) (ctxImports ctx)

{- | Compute source diagnostics before imports have exported their variables.
The continuation uses the same resolved file settings and static arities.
-}
prepareFileEvaluation :: EvalContext -> A.File -> ([Diagnostic], VarImports -> EvalResult)
prepareFileEvaluation ctx0 file@(A.File fid blocks0) =
  let -- the file settings (docs/adr ADR 0014): @manifest over the [source] of the context, and @style-def
      (header, rest) = fileHeader blocks0
      (source, settingDiags) = fileSettings sourceKeys (ctxSource ctx0) header
      (local0, styleDiags) = fileStyles (ctxStyle ctx0) header
      -- @hyphenation-exceptions (docs/adr ADR 0272)
      (exceptions, exceptionDiags) = fileHyphenationExceptions header
      local = local0 {lsHyphenationExceptions = exceptions}
      sourceContext = (withFileStyles local ctx0) {ctxSource = source}
      blocks = paragraphBlocks source rest
      -- the styles of style.toml with those of the file over them
      fileStyle = withLocalStyles (ctxStyle ctx0) local
      -- meta and vars, which every file reads without @import (docs/adr/0185)
      (staticCommands, staticArityErrors) = staticCommandChecks sourceContext file
      staticBlankDiags = writtenBlankLineDiagnostics sourceContext file
      evaluate imports =
        let ctx = sourceContext {ctxImports = imports}
            st0 = (fileState ctx file) {stDiags = settingDiags <> styleDiags <> exceptionDiags, stStaticArityErrors = staticArityErrors}
            (bsEval, st) = length staticCommands `seq` runState (nextStyled ctx fileStyle blocks) st0
            (bsCollapsed, blankDiags) = collapseBlankLines (stBlankCounts st) bsEval
            -- the notes written by name take their bodies (docs/adr/0263)
            (bsNotes, footDiags) = namedNotes FootKind (stNoteRefs st) (stNoteDefs st) bsCollapsed
            -- the endnotes written by name, apart from the notes (root ADR 0412)
            (bs0, endDiags) = namedNotes EndKind (stEndnoteRefs st) (stEndnoteDefs st) bsNotes
            noteDiags = footDiags <> endDiags
            (bs, nestedDiags) = nestedBreaks bs0
            breakDiags = reconcileStatic staticBlankDiags blankDiags <> nestedDiags <> conflictingBreaks bs
            doc0 = Document fid bs
            -- the calls of the filters start from the state of the evaluation (root ADR 0608)
            commands0 = filterCommands ctx file st
            (filtered, filterDiags0, commands) = case phApplyFilters (ctxPlugins ctx) commands0 (ctxPath ctx) doc0 of
              Left ds -> (doc0, ds, commands0)
              Right (d, ws, h) -> let (d', ds) = afterFilters ctx d in (d', ws <> ds, h)
            -- the paths the filters declared, checked as @path and numbered after those of the evaluation (root ADR 0525)
            (filterPathDiags, filterPaths, filteredBlocks) = takeDeclared (ctxStyle ctx) (Map.size (stPaths st)) (docBlocks filtered)
            doc = filtered {docBlocks = filteredBlocks}
            filterDiags = filterDiags0 <> filterPathDiags
            theoremDiags = joinedTheorems (stStyleOwners st) filteredBlocks
            -- the regex styles last, so that the text of filters is matched too (docs/adr ADR 0015)
            rules = regexRules fileStyle
            -- the first characters after them, so that the regex styles match the text as written (docs/adr/0374)
            (regexMatches, regexStyled) = regexStylesWithMatches rules doc
            styled = applyInitialStyles fileStyle regexStyled
         in EvalResult
              { erDocument = styled,
                erExports = stVars st,
                -- the use of the names after the filters, which may call the functions of @import (root ADR 0608)
                erUsage = Usage (stDefined st) (chRefs commands) (chNsRefs commands) (stImports st) (stListedSites st) (chListedRefs commands) (fileOverrides (ctxFunctions ctx) (ctxPlugins ctx) (A.File fid blocks0)),
                erDiagnostics = reconcileStatic staticCommands (withDefinitionPlaces (stFormulas st) (stDiags st) <> kernDiagnostics styled) <> noteDiags <> breakDiags <> filterDiags <> theoremDiags <> dropCapDiagnostics fileStyle styled <> unwritableText styled <> textArtAltWarnings styled,
                erSource = ctxSource ctx,
                erStyles = local,
                erNumberSites = stNumberSites st,
                erImages = stImages st,
                erDrawings = stDrawings st,
                erPaths = Map.union (stPaths st) filterPaths,
                erRegexMatches = regexMatches
              }
   in (staticCommands <> staticBlankDiags, evaluate)

{- | The handler of @Inline.call@ for the filters of a file (root ADR
0608). A call is an inline command written outside a heading at the range
given: the checks of the names and the arguments of 'staticCommandChecks'
first, and no evaluation after an error of a name or of the number of
arguments; then the evaluation from the state of the file as it is after
its evaluation, with the use of the names the calls before recorded. The
call keeps only the change of the use of the names; its diagnostics are
those it adds, at the range given when they point into the .gm, with the
range given as a related position when they point elsewhere (a .emet).
The steps of the call are its own (@stBuiltinFuel@). A call that changes
any other part of the state, or whose inlines hold a note, changes
nothing and gives nothing but G02354 at the range given.
-}
filterCommands :: EvalContext -> A.File -> St -> CommandHandler
filterCommands ctx file st = CommandHandler (stRefs st) (stNsRefs st) (stListedRefs st) call
  where
    call remaining sp name args =
      let written = A.Located sp (A.Command (A.Located sp name) (map (writtenArgument sp) args) [])
          start = st {stDiags = [], stBuiltinFuel = Just remaining, stStaticArityErrors = Map.empty}
          (static, arities) = staticChecksOf ctx file (Just (start, written))
          stops = [d | d <- static, diagSeverity d == Error, diagCode d `elem` map DiagnosticCode nameArityCodes]
       in if not (null stops)
            then CommandCall [] (map (placed sp) static) 0 (filterCommands ctx file st)
            else
              let (out, after) = runState (evalInlines ctx False [written]) start {stStaticArityErrors = arities}
                  spent = max 0 (remaining - fromMaybe remaining (stBuiltinFuel after))
                  kept = after {stDiags = stDiags st, stBuiltinFuel = stBuiltinFuel st, stStaticArityErrors = stStaticArityErrors st}
               in if changedOutsideUse st kept || any holdsNote out
                    then CommandCall [] [diagnostic "G02354" Error sp ("Inline.call で呼んだコマンドが、注を返したか、フィルタの前に決まった評価の状態を変えました: " <> name)] spent (filterCommands ctx file st)
                    else CommandCall out (map (placed sp) (reconcileStatic static (stDiags after))) spent (filterCommands ctx file kept)
    -- the errors after which the command is not evaluated: an unknown name, and the number of the arguments or slots
    nameArityCodes = ["G02009", "G02022", "G02160", "G02282", "G02120", "G02038", "G02152", "G02301"]
    placed sp d
      | spanFile (diagSpan d) == spanFile sp = d {diagSpan = sp}
      | sp `elem` map fst (diagRelated d) = d
      | otherwise = d {diagRelated = diagRelated d <> [(sp, "Inline.call の呼び出し")]}

-- | An argument of 'CommandArg' as a word written at a range.
writtenArgument :: SrcSpan -> CommandArg -> A.Located A.Argument
writtenArgument sp = \case
  CommandWord w -> A.Located sp (A.Positional (A.Word w))
  CommandKeyword k w -> A.Located sp (A.Keyword (A.Located sp k) (A.Word w))

{- | Whether a call changed the state other than the use of the names, its
diagnostics and its steps (root ADR 0608). The functions of the tables of
names are compared by their names, which no inline command adds.
-}
changedOutsideUse :: St -> St -> Bool
changedOutsideUse a b =
  or
    [ stVars a /= stVars b,
      stNamespaces a /= stNamespaces b,
      Map.keys (stFunctions a) /= Map.keys (stFunctions b),
      stDefined a /= stDefined b,
      stImports a /= stImports b,
      stNote a /= stNote b,
      stSidenote a /= stSidenote b,
      stEndnote a /= stEndnote b,
      stNumberSites a /= stNumberSites b,
      stImages a /= stImages b,
      stNoteRefs a /= stNoteRefs b,
      stNoteDefs a /= stNoteDefs b,
      stEndnoteRefs a /= stEndnoteRefs b,
      stEndnoteDefs a /= stEndnoteDefs b,
      stBlankCounts a /= stBlankCounts b,
      stFileImports a /= stFileImports b,
      stSetNames a /= stSetNames b,
      Map.keys (stListedFns a) /= Map.keys (stListedFns b),
      stListedVars a /= stListedVars b,
      stListedSites a /= stListedSites b,
      stUnresolvedVars a /= stUnresolvedVars b,
      stUnresolvedNamespaces a /= stUnresolvedNamespaces b,
      length (stBodyScopes a) /= length (stBodyScopes b),
      stPaths a /= stPaths b,
      stDrawings a /= stDrawings b
    ]

-- | Whether inlines hold a note, a sidenote or an endnote, at any depth.
holdsNote :: Inline -> Bool
holdsNote = \case
  Note {} -> True
  Sidenote {} -> True
  Endnote {} -> True
  Kenten _ _ xs -> any holdsNote xs
  Color _ _ xs -> any holdsNote xs
  CharStyle _ _ xs -> any holdsNote xs
  OpenTypeFeatures _ _ _ xs -> any holdsNote xs
  FontAxes _ _ _ xs -> any holdsNote xs
  FontFallback _ _ xs -> any holdsNote xs
  Outlined _ xs -> any holdsNote xs
  Distribute _ _ xs -> any holdsNote xs
  Link _ _ xs -> any holdsNote xs
  Lang _ _ xs -> any holdsNote xs
  Resolved _ _ _ xs -> any holdsNote xs
  _ -> False

-- | Start the two passes with the source-level declarations.
fileState :: EvalContext -> A.File -> St
fileState ctx file =
  (St Map.empty (Map.fromList [("meta", ctxMeta ctx), ("vars", ctxVars ctx)]) Map.empty [] Set.empty Map.empty [] 0 0 0 [] Map.empty Map.empty [] [] [] [] Map.empty [] Set.empty Map.empty Map.empty [] Set.empty Set.empty Set.empty [] Map.empty Map.empty Nothing Map.empty Nothing 0 Nothing (fst (MS.parseStyleMacros (stMathMacros (ctxStyle ctx)))) [] Map.empty)
    { stFileImports = rights (importsOf file),
      stSetNames = Set.fromList (concatMap setNames (A.fileBlocks file))
    }

{- | Give each G02802 the place of the first definition of its command in the
formulas of the file, which is for the formula that has it only (root ADR 0884).
-}
withDefinitionPlaces :: [(SrcSpan, Text)] -> [Diagnostic] -> [Diagnostic]
withDefinitionPlaces formulas = map withPlace
  where
    withPlace d
      | diagCode d == DiagnosticCode "G02802",
        Just at <- Map.lookup (diagMessage d) places =
          d {diagRelated = diagRelated d <> [(at, "この定義は、書いた式の中だけで適用されます")]}
      | otherwise = d
    places =
      Map.fromListWith
        min
        [ (MS.unknownCommandMessage name, mkSpan (spanFile sp) (spanStart sp + s) (spanStart sp + e))
        | (sp, src) <- formulas,
          (name, (s, e)) <- Map.toList (MS.formulaDefinitions src)
        ]

{- | Keep the order of diagnostics from checks the evaluation used to reach.
Add the static findings that an intervening error kept it from reaching.
-}
reconcileStatic :: [Diagnostic] -> [Diagnostic] -> [Diagnostic]
reconcileStatic static run = sourceOnly <> matched <> unvisited
  where
    key d = (diagCode d, diagSpan d, diagMessage d)
    (sourceOnly, calls) = partition (\d -> diagCode d `elem` map DiagnosticCode ["G02009", "G02022", "G02160", "G02183", "G02282", "G02339"]) static
    byKey = Map.fromList [(key d, d) | d <- calls]
    reached = Set.fromList (map key matched)
    sourceOnlyKeys = Set.fromList (map key sourceOnly)
    matched = keep Set.empty run
    keep _ [] = []
    keep seen (d : ds)
      | Set.member (key d) sourceOnlyKeys || Set.member (key d) seen = keep seen ds
      | otherwise =
          let seen' = if diagCode d `elem` [DiagnosticCode "G02047", DiagnosticCode "G02827"] && Map.member (key d) byKey then Set.insert (key d) seen else seen
           in matchingSource d : keep seen' ds
    -- These codes share a site for the argument shape and the invalid
    -- value. Keep the written value when both stages found that code.
    valueSite d = (diagCode d, diagSpan d)
    writtenValues = Map.fromList [(valueSite d, d) | d <- calls, diagCode d `elem` map DiagnosticCode ["G02017", "G02018", "G02055"]]
    matchingSource d = Map.findWithDefault (Map.findWithDefault d (key d) byKey) (valueSite d) writtenValues
    numberSites = Set.fromList [diagSpan d | d <- run, diagCode d == DiagnosticCode "G02019"]
    -- An invalid number and style can share the call's diagnostic code and span.
    unvisited =
      [ d
      | d <- calls,
        Set.notMember (key d) reached,
        diagCode d /= DiagnosticCode "G02019" || Set.notMember (diagSpan d) numberSites
      ]

{- | The names of command calls written in a file (root ADR 0514). Visit
arguments and bodies independently of whether the enclosing call runs.
Only import declarations change the state of this pass.
-}
staticCommandChecks :: EvalContext -> A.File -> ([Diagnostic], Map SrcSpan [Diagnostic])
staticCommandChecks ctx file = staticChecksOf ctx file Nothing

{- | The checks of 'staticCommandChecks' over the whole file, or over one
inline call in a state (root ADR 0608), whose names a filter calls
after the evaluation of the file.
-}
staticChecksOf :: EvalContext -> A.File -> Maybe (St, A.Located A.Inline) -> ([Diagnostic], Map SrcSpan [Diagnostic])
staticChecksOf ctx file one =
  let checked = case one of
        Nothing -> execState (mapM_ (visitBlock True False) (A.fileBlocks file)) (fileState staticCtx file)
        Just (st, call) -> execState (visitInline False call) st
      commands = filter (\d -> diagCode d `elem` map DiagnosticCode structuralCodes) (stDiags checked)
   in (commands, stStaticArityErrors checked)
  where
    staticCtx = ctx {ctxImports = UnresolvedImports, ctxMeta = Map.empty, ctxVars = Map.empty, ctxBuiltinImport = Nothing}
    headerSettings = Set.fromList (map A.locSpan (fst (fileHeader (A.fileBlocks file))))
    structuralCodes =
      ["G02023", "G02049", "G02275", "G02091", "G02086", "G02105", "G02106", "G02113", "G02251", "G02005", "G02017", "G02025", "G02058", "G02070", "G02092", "G02099", "G02156", "G02124", "G02125", "G02126", "G02127", "G02148", "G02289", "G02298", "G02299", "G02019", "G02027", "G03289", "G04105", "G02018", "G02039", "G02063", "G02009", "G02022", "G02282", "G02038", "G02096", "G02097", "G02119", "G02120", "G02121", "G02122", "G02123", "G02131", "G02152", "G02301", "G02339", "G02342", "G02343", "G02346", "G02347", "G02357", "G02820", "G03008", "G02032", "G02034", "G02036", "G02130", "G02158", "G02318", "G02250", "G02252", "G02253", "G02255", "G02028", "G02029", "G02030", "G02031", "G02073", "G02074", "G02075", "G02087", "G02133", "G02285", "G02286", "G02047", "G02076", "G02098", "G02090", "G02026", "G02142", "G02144", "G02060", "G02055", "G02132", "G02080", "G02084", "G02135", "G02064", "G02079", "G02103", "G02104", "G02116", "G02160", "G02161", "G02162", "G02165", "G02171", "G02174", "G02176", "G02177", "G02178", "G02183", "G02827", "G02828"]
    visitBlock top held node@(A.Located sp b) = case b of
      A.Paragraph inlines -> visitInlines False inlines
      A.Heading _ inlines -> visitInlines True inlines
      A.BulletList items -> mapM_ (mapM_ (visitBlock False held)) items
      A.OrderedList items -> mapM_ (mapM_ (visitBlock False held)) items
      A.DefList groups -> forM_ groups $ \(A.DefGroup terms bodies) -> do
        mapM_ (visitInlines False) terms
        mapM_ (mapM_ (visitBlock False held)) bodies
      A.Table _ headers rows -> mapM_ (visitInlines False) headers >> mapM_ (mapM_ (visitInlines False)) rows
      A.CodeBlock _ args _ -> checkWrittenCodeNumbers staticCtx sp args >> visitArguments args
      A.SetVar name _ -> checkVariableName name
      A.Attributed commands target -> do
        checkWrittenKeepLines node
        bodyHeld <- foldM (visitCommand top target) held (zip commands (drop 1 (tails commands)))
        checkAttachedLang commands target
        checkFencedBody sp commands target
        -- a mark on a fence is one, however often its paragraph is evaluated (root ADR 0834)
        forM_ target $ \case
          A.Located _ (A.CodeBlock _ _ ls) ->
            forM_ [(csp, args) | A.Located csp (A.BlockCommand (A.Located _ "unconverted") args _ _) <- commands] $ \(csp, args) ->
              report (either id (uncurry (unconvertedDiagnostic csp)) (unconvertedArguments csp (unconvertedFence csp args ls)))
          _ -> pure ()
        mapM_ (visitBlock top bodyHeld) target
      A.Fenced _ body -> mapM_ (visitBlock False held) body
      A.Quoted body -> mapM_ (visitBlock False held) body
      A.ProseFence body -> mapM_ (visitBlock False held) body
      A.BlockCommand name args prose body -> do
        when (A.locValue name == "style" && not (null body)) (checkWrittenKeepLines node)
        when (isSettingCommand node && Set.notMember sp headerSettings) $
          err "G02049" sp "@manifest、@style-def、@hyphenation-exceptions はファイルの最初に置きます"
        case name of
          A.Located nsp "set" ->
            -- Scalar declarations are SetVar; a command-form set needs one name.
            case A.contentVariableName args of
              Just variable -> checkVariableName variable
              -- not a matter of names, so not G02282 when a plugin fails (root ADR 0547)
              Nothing -> err "G02183" nsp "@set には変数の名前を一つ書きます"
          A.Located _ "import" -> do
            case importSite sp args of
              Right site -> checkImportNames (isForm site)
              Left _ -> pure ()
            when top (void (builtinBlock staticCtx sp name args Nothing []))
          _ -> checkName BlockSpace name
        checkBlockCall held sp (A.locValue name) args prose body
        visitArguments args
        mapM_ (visitInlines False . A.locValue) prose
        mapM_ (visitBlock False (held || holdsFrameContent b)) body
      _ -> pure ()
    checkVariableName (A.Located nsp n) =
      when (n `elem` reservedNames) $
        err "G02023" nsp ("予約語は変数の名前に使えません: " <> n)
    checkImportNames = \case
      ImportAll ns nsp ->
        when (ns `elem` reservedNames) $
          err "G02023" nsp ("予約語は名前空間に使えません: " <> ns)
      ImportNames names ->
        forM_ names $ \item ->
          when (lnAlias item `elem` reservedNames) $
            err "G02275" (lnAliasSpan item) ("予約語は取り込む名前に使えません: " <> lnAlias item)
    checkWrittenKeepLines node = do
      isBuiltin <- builtinBlockAt staticCtx
      when (isBuiltin "style" && Map.notMember "style" (phBlocks (ctxPlugins ctx))) $
        mapM_ knownParagraphs (paragraphBlocks (ctxSource staticCtx) [node])
      where
        knownParagraphs = \case
          A.Located _ (A.Attributed [A.Located sp (A.BlockCommand (A.Located _ "style") args _ [])] (Just target)) ->
            checked sp args [target]
          A.Located sp (A.BlockCommand (A.Located _ "style") args _ body) ->
            checked sp args body
          _ -> pure ()
        checked sp args blocks = when (null (spreadsOf args)) $ do
          ref <- gets (evalState (styleName staticCtx sp args))
          when ((ref >>= paragraphLineBreaks staticCtx) == Just KeepLines) $
            forM_ (concatMap (\b -> fromMaybe [b] (paragraphPartsWritten b)) blocks) $ \case
              A.Located at (A.Paragraph inlines) -> mapM_ report (keptWhitespaceDiagnostics (keptParagraphLines at inlines))
              _ -> pure ()
    visitCommand top target held (cmd@(A.Located csp command), later) = do
      isBuiltin <- builtinBlockAt staticCtx
      case command of
        A.BlockCommand name args _ []
          | builtinCommand isBuiltin cmd == Just "figure",
            null later,
            Just (A.Located _ (A.Fenced _ body)) <- target -> do
              checkName BlockSpace name
              checkBlockCall held csp "figure" args Nothing body
              visitArguments args
        _ -> visitBlock top held cmd
      case command of
        A.BlockCommand _ args _ []
          | not held,
            isStyleCommand isBuiltin cmd,
            not (any (isStyleCommand isBuiltin) later) ->
              checkWrittenStyle staticCtx csp args (followingBody csp later target)
        _ -> pure ()
      pure (held || holdsFrameContent command)
    followingBody _ [] (Just (A.Located _ (A.Fenced _ body))) = body
    followingBody _ [] target = maybeToList target
    followingBody _ [command] Nothing = [command]
    followingBody sp commands target = [A.Located sp (A.Attributed commands target)]
    holdsFrameContent = \case
      A.BlockCommand (A.Located _ "frame") _ _ _ -> True
      A.BlockCommand (A.Located _ "set") args _ _ -> isJust (A.contentVariableName args)
      _ -> False
    visitInlines inHeading inlines = do
      when (any (inlineCallsFontControl . A.locValue) inlines) $ do
        names <- filterM isBuiltinInline (fontControlNames <> ["color", "style", "strong", "bold", "italic", "kenten", "link", "lang"])
        forM_ (writtenFontBoundaries (`elem` names) inlines) $ \d -> do
          reported <- gets (any (\other -> diagCode other == diagCode d && diagSpan other == diagSpan d) . stDiags)
          unless reported (report d)
      mapM_ (visitInline inHeading) inlines
    inlineCallsFontControl = \case
      A.Command (A.Located _ name) _ slots -> name `elem` fontControlNames || any (any (inlineCallsFontControl . A.locValue)) slots
      _ -> False
    fontControlNames = ["ivs", "cid", "ot-features", "font-axes"]
    isBuiltinInline name = do
      fromSource <- sourceFunction InlineSpace name
      pure (isNothing fromSource && maybe True (`Map.notMember` phOverrides (ctxPlugins ctx)) (parseBuiltin name))
    visitInline inHeading (A.Located sp inline) = case inline of
      A.Command name args slots -> do
        checkName InlineSpace name
        checkInlineCall inHeading sp (A.locValue name) args slots
        visitArguments args
        mapM_ (visitInlines inHeading) slots
      A.ProofComment _ -> mapM_ report (proofCommentDiagnostic (ctxProfile ctx) sp)
      _ -> pure ()
    visitArguments = mapM_ $ \(A.Located _ arg) -> case arg of
      A.Positional (A.CommandArg inline) -> visitInlines False [inline]
      A.Keyword _ (A.CommandArg inline) -> visitInlines False [inline]
      A.Keyword _ (A.CaptionArg inlines) -> visitInlines False inlines
      _ -> pure ()
    checkInlineCall inHeading sp name args slots
      | Just b <- parseBuiltin name, Map.member b (phOverrides (ctxPlugins ctx)) = checkPluginNumbers sp args
      | Just p <- pluginCommandName name, Map.member p (phCommands (ctxPlugins ctx)) = checkPluginNumbers sp args
      | otherwise =
          sourceFunction InlineSpace name >>= \case
            Just (Loaded fns, n) -> forM_ (Map.lookup n (fnInline fns)) $ \f -> do
              checkFunctionArguments sp name (ifParams f) args
              mapM_ report (functionInlineSlots sp name f (length slots))
            Just _ -> pure ()
            Nothing -> forM_ (parseBuiltin name) $ \b -> do
              -- the values that are text of the source (root ADR 0789)
              forM_ [(is, ds) | A.Located _ (A.Keyword _ (A.ProseArg _ is ds)) <- args] $ \(is, ds) ->
                mapM_ report ds >> visitInlines False is
              let signature = builtinInlineKeywordSignature b
                  knownArgs = maybe args (`knownBuiltinArguments` args) signature
              forM_ signature $ \sig -> mapM_ report (builtinKeywordDiagnostics name sig args)
              unless (inHeading && builtinBlockedInHeading b) $ do
                mapM_ report (builtinInlineCall sp b knownArgs (length slots))
                case (b, slots) of
                  (BTcy, [written]) -> case traverse plainTcyPart (A.plainEscapes written) of
                    Just text -> mapM_ report (tcyNumberNotice sp (T.concat text))
                    Nothing -> pure ()
                  _ -> pure ()
              staticInlineValueDiagnostics staticCtx sp b knownArgs slots >>= mapM_ report
    plainTcyPart (A.Located _ part) = case part of
      A.Text t -> Just t
      A.SoftBreak -> Just ""
      _ -> Nothing
    checkBlockCall held sp name args prose body
      | Just b <- parseOverridableBlock name,
        Map.member b (phBlockOverrides (ctxPlugins ctx)) = do
          checkPluginNumbers sp args
          mapM_ report (unexpectedBlockProse sp ("@" <> name) prose)
      | Map.member name (phBlocks (ctxPlugins ctx)) = do
          checkPluginNumbers sp args
          mapM_ report (unexpectedBlockProse sp ("@" <> name) prose)
      | otherwise =
          sourceFunction BlockSpace name >>= \case
            Just (Loaded fns, n) -> forM_ (Map.lookup n (fnBlock fns)) $ \f -> do
              checkFunctionArguments sp name (bfParams f) args
              mapM_ report (functionBlockProse sp ("@" <> name) f prose)
              mapM_ report (functionBlockBody sp ("@" <> name) f body)
            Just _ -> pure ()
            Nothing -> do
              mapM_ report (unexpectedBlockProse sp ("@" <> name) prose)
              let signature = builtinBlockKeywordSignature name
                  checkedArgs = maybe args (`knownBuiltinArguments` args) signature
              forM_ signature $ \sig -> mapM_ report (builtinKeywordDiagnostics ("@" <> name) sig args)
              mapM_ report (builtinBlockCall sp name checkedArgs body)
              mapM_ report (blockStyleNameDiagnostic (ctxStyle staticCtx) sp name checkedArgs)
              case name of
                "style" | not held -> checkWrittenStyle staticCtx sp checkedArgs body
                "channel" -> checkWrittenChannel staticCtx sp checkedArgs
                "printings" -> mapM_ report (printingsNameDiagnostics ctx sp)
                _ -> pure ()
              mapM_ report (writtenBlockLabelDiagnostic name sp checkedArgs)
              when (name `elem` ["figure", "table", "listing"]) $
                let positional = listToMaybe [p | A.Located _ (A.Positional p) <- checkedArgs] >>= nameArg
                    web = if name == "figure" then keywordAt "web" checkedArgs >>= nameArg . A.locValue else Nothing
                 in mapM_ report (mapMaybe (writtenAssetPathDiagnostic sp) (catMaybes [positional, web]))
              when (name == "toc") $
                forM_ (signature >>= signatureNaturalKeyword) $ \rule@(key, _, _) ->
                  forM_ (keywordAt key checkedArgs) $ \written ->
                    when (isJust (nameArg (A.locValue written))) $
                      void (checkTocDepth staticCtx sp rule written)
              forM_ (blockSignature name >>= signaturePaginationArgument) $ \rule ->
                case [written | written@(A.Located _ (A.Positional _)) <- checkedArgs] of
                  written@(A.Located at (A.Positional value)) : _
                    | isJust (nameArg value) -> case rule of
                        BlankLineCount -> do
                          void (blankLineCount staticCtx sp [written] body)
                          unless (null body) $
                            void (naturalArg staticCtx "@blank-line の引数" sp (A.Located at value))
                        _ -> void (paginationCommand staticCtx sp name rule [written] [])
                  _ -> pure ()
              when (name == "number") $
                case [A.Located asp value | A.Located asp (A.Positional value) <- checkedArgs] of
                  written@(A.Located _ value) : _
                    | isJust (nameArg value) ->
                        void (headingNumber staticCtx sp [A.Located (A.locSpan written) (A.Positional value)])
                  _ -> pure ()
              when (name == "lang") $
                mapM_ report (writtenLanguageTagDiagnostic sp checkedArgs)
              forM_ (signature >>= signatureTableKeywords) $ \reading ->
                mapM_ report (tableLiteralDiagnostics reading checkedArgs)
              when (name == "column-widths") $
                forM_ checkedArgs $ \case
                  A.Located asp (A.Positional value)
                    | Just t <- nameArg value ->
                        mapM_ report (either Just (const Nothing) (columnWidthArg asp t))
                  _ -> pure ()
              when (name == "listing") $ do
                forM_ (keywordAt "lines" checkedArgs) $ \written ->
                  when (isJust (nameArg (A.locValue written))) $
                    void (listingLineRanges staticCtx written)
                checkWrittenCodeNumbers staticCtx sp checkedArgs
              when (name == "figure") $
                staticFigureArguments staticCtx sp (if held then filter (not . framePlacementArgument) checkedArgs else checkedArgs)
    checkPluginNumbers sp args = staticPluginNumericArguments staticCtx sp args >>= mapM_ report
    checkFunctionArguments sp name params args = do
      findings <- staticFunctionArguments staticCtx sp name params args
      let arityErrors = filter ((== DiagnosticCode "G02120") . diagCode) findings
      unless (null arityErrors) $
        modify' (\s -> s {stStaticArityErrors = Map.insert sp arityErrors (stStaticArityErrors s)})
      mapM_ report findings
    sourceFunction space name = case splitNamespace name of
      Just (namespace, member) -> gets (fmap (,member) . Map.lookup namespace . stFunctions)
      Nothing -> gets (fmap (,name) . Map.lookup (space, name) . stListedFns)
    checkFencedBody sp commands (Just (A.Located _ A.Fenced {})) = do
      isBuiltin <- builtinBlockAt staticCtx
      kinds <- traverse (commandKind staticCtx) (filter (\c -> not (isSettingCommand c || isBreakCommand isBuiltin c)) commands)
      when (TakesBody `notElem` kinds && case reverse kinds of [] -> True; k : _ -> k `elem` [PutsOut, Unresolved]) $
        err "G02123" sp "本体を受け取らないコマンドに ::: で囲んだ本体があります"
    checkFencedBody _ _ _ = pure ()
    checkAttachedLang commands target = do
      isBuiltin <- builtinBlockAt staticCtx
      forM_ (zip commands (drop 1 (tails commands))) $ \(A.Located sp command, later) -> case command of
        A.BlockCommand (A.Located _ "lang") args _ []
          | isBuiltin "lang" && (isJust target || not (null later)) ->
              mapM_ report (builtinInlineCall sp BLang args 1)
        _ -> pure ()
    checkName space (A.Located sp name)
      | known space name = pure ()
      | Just (namespace, member) <- splitNamespace name =
          functionNamespace code sp namespace shown >>= \case
            Left d -> unknownName staticCtx shown d
            Right (Unloaded _) -> pure ()
            Right (Loaded functions)
              | hasMember space member functions -> pure ()
              | otherwise -> unknownName staticCtx shown (diagnostic code Error sp (namespaceMessage space namespace member functions))
      | otherwise = do
          exists <- gets (Map.member (space, name) . stListedFns)
          unless exists (unknownName staticCtx shown (diagnostic code Error sp (bareMessage <> shown <> markupOnly)))
      where
        (code, shown, bareMessage) = case space of
          BlockSpace -> ("G02009", "@" <> name, "未知のブロックコマンドです: ")
          _ -> ("G02022", name, "未知のコマンドです: ")
        -- the commands of the markup of a frame of style.toml (root ADR 0809)
        markupOnly = if code == "G02022" && name `elem` ["folio", "running-head"] then "。[" <> name <> "] は、マスターページのフレームの markup で使う命令です" else ""
    known BlockSpace name = name `elem` builtinBlockCommands || Map.member name (phBlocks (ctxPlugins ctx))
    known _ name = isJust (parseBuiltin name) || maybe False (`Map.member` phCommands (ctxPlugins ctx)) (pluginCommandName name)
    hasMember BlockSpace name = Map.member name . fnBlock
    hasMember _ name = Map.member name . fnInline
    namespaceMessage space namespace member functions =
      let call = namespace <> "." <> member
       in case space of
            BlockSpace ->
              "名前空間 "
                <> namespace
                <> " にないブロックコマンドです: @"
                <> call
                <> if hasMember InlineSpace member functions then "（インラインのコマンドの [" <> call <> "] はあります）" else ""
            _ ->
              "名前空間 "
                <> namespace
                <> " にないインラインのコマンドです: "
                <> call
                <> if hasMember BlockSpace member functions then "（ブロックコマンドの @" <> call <> " はあります）" else ""

{- | The blocks at the top of a file evaluated in order (docs/adr/0374):
a paragraph without a paragraph style written takes the next-style of the
paragraph style of the block right before it in the result, when that
block is a paragraph. A block that puts out nothing (a variable) is not
counted; any other block between them, a break of the attributes of the
paragraph included, leaves the paragraph in body. The paragraph is
evaluated as the body form of @style, so that a style that keeps its
lines keeps those of the paragraph.

Paragraph boundaries have already been fixed by 'paragraphBlocks'
(root ADR 0473). Each block is normalized right before evaluation, so
that the names earlier @import lines override are known (root ADR 0471).
-}
nextStyled :: EvalContext -> Style -> [A.Located A.Block] -> M [Block]
nextStyled ctx style = nextStyledFrom ctx style Nothing

nextStyledFrom :: EvalContext -> Style -> Maybe Text -> [A.Located A.Block] -> M [Block]
nextStyledFrom ctx style = go
  where
    go _ [] = pure []
    go next (b : bs) = do
      isBuiltin <- builtinBlockAt ctx
      (out, next') <- lines' isBuiltin next [b]
      (out <>) <$> go next' bs
    lines' _ next [] = pure ([], next)
    lines' isBuiltin next (b : bs) = do
      let b' = case next of
            Just n | receivesNextStyle isBuiltin b -> withStyle n b
            _ -> b
      out <- evalBlock ctx (normalizeBlock isBuiltin b')
      let next' = followingStyle style next out
      Bi.first (out <>) <$> lines' isBuiltin next' bs

-- | Whether the paragraph can inherit the style from the preceding block.
receivesNextStyle :: (Text -> Bool) -> A.Located A.Block -> Bool
receivesNextStyle isBuiltin = \case
  A.Located _ (A.Attributed cmds (Just b)) | isParagraph b -> not (any (\c -> isStyleCommand isBuiltin c || isBreakCommand isBuiltin c || isSettingCommand c) cmds)
  b -> isParagraph b
  where
    isParagraph = \case
      A.Located _ (A.Paragraph _) -> True
      b -> isJust (paragraphPartsWritten b)

-- | The last emitted paragraph or heading supplies the next paragraph style; empty output leaves it alone.
followingStyle :: Style -> Maybe Text -> [Block] -> Maybe Text
followingStyle style previous out = case reverse out of
  [] -> previous
  Block {blockBody = Paragraph st _} : _ -> paraStyleWith style (styleRefNameOf st) (maybe [] refValues st) >>= psNextStyle
  Block {blockBody = TheoremBlock st _ _} : _ -> paraStyleWith style (Just (styleRefName st)) (refValues st) >>= psNextStyle
  Block {blockBody = Heading level _ _} : _ -> headingParaStyle style level >>= psNextStyle
  _ -> Nothing

-- | The synthetic built-in @style cannot be overridden by a source command.
styleCommand :: SrcSpan -> Text -> [A.Located A.Block] -> A.Block
styleCommand sp n = A.BlockCommand (A.Located sp nextStyleName) [A.Located sp (A.Positional (A.Word n))] Nothing

withStyle :: Text -> A.Located A.Block -> A.Located A.Block
withStyle n lb@(A.Located sp b) = A.Located sp $ case b of
  A.Paragraph _ -> styleCommand sp n [lb]
  A.BlockCommand {} | Just _ <- paragraphPartsWritten lb -> styleCommand sp n [lb]
  A.Attributed cmds t -> A.Attributed (cmds <> [A.Located sp (styleCommand sp n [])]) t
  other -> other

evalBlock :: EvalContext -> A.Located A.Block -> M [Block]
evalBlock ctx lb@(A.Located sp (A.BlockCommand name args _ body))
  | not (null body),
    isNothing (paragraphPartsWritten lb) = do
      existing <- gets (listToMaybe . stBodyScopes)
      if maybe False (\scope -> scopeCommand scope == sp && scopeInput scope == body) existing
        then evalBlockRaw ctx lb
        else
          let delimited = if A.locValue name == "set" && isJust (A.contentVariableName args) then Just sp else Nothing
           in withBodyScope sp delimited False body (evalBlockRaw ctx lb)
evalBlock ctx lb = evalBlockRaw ctx lb

evalBlockRaw :: EvalContext -> A.Located A.Block -> M [Block]
evalBlockRaw ctx lb@(A.Located sp b) = case b of
  _ | Just parts <- paragraphPartsWritten lb -> paragraphOf ctx sp Nothing parts
  A.Separator name -> pure [block sp (Separator name)]
  -- items, definitions and captions break their lines by the same rule (docs/adr ADR 0016)
  A.Paragraph is -> styledParagraph ctx sp Nothing is
  A.Heading l is -> one . Heading l noHeadingAttrs <$> evalInlines ctx True is
  A.BulletList items -> one . BulletList <$> mapM (fmap (ListItem Nothing) . evalBlocks ctx) items
  A.OrderedList items -> one . OrderedList <$> mapM (fmap (ListItem Nothing) . evalBlocks ctx) items
  A.DefList gs -> one . DefList <$> mapM (\(A.DefGroup ts ds) -> DefGroup <$> mapM (evalInlines ctx False) ts <*> mapM (evalBlocks ctx) ds) gs
  A.Table al h rows -> do
    h' <- mapM (evalCellInlines ctx) h
    rows' <- mapM (mapM (evalCellInlines ctx)) rows
    {- joins that do not make rectangles are G02185, once for the table,
    which is set without any join (root ADR 0636) -}
    (h'', rows'') <- case tableSpans h' rows' of
      Right _ -> pure (h', rows')
      Left _ -> do
        err "G02185" sp "表の結合の領域が長方形ではありません。結合の無い表として組みます"
        let unjoined is = if cellJoin is == CellContent then is else []
        pure (map unjoined h', map (map unjoined) rows')
    -- a table written with | has its rule row (root ADR 0637)
    pure [block sp (TableBlock ((plainTable (map alignment al) h'' rows'') {tableRuleRow = True}))]
  A.CodeBlock lang args0 ls ->
    prepareArgs args0 >>= \case
      Nothing -> pure []
      Just args -> do
        ca <- codeArgs ctx sp [] args
        c <- codeOf sp ca Nothing ((\(A.Located lsp l) -> (lsp, l)) <$> lang) True [(lsp, t) | A.Located lsp t <- ls]
        pure [block sp (CodeBlock c)]
  A.SetVar name e -> defineVariable ctx sp name $ do
    noteRefs e
    en <- env
    case evalAnalysedAll en e of
      Left ds -> mapM_ report ds >> pure Nothing
      Right value -> pure (Just value)
  A.BlockCommand name@(A.Located _ n) args prose body
    | n == "set",
      Just variable <- A.contentVariableName args ->
        defineVariable ctx sp variable (contentValue ctx sp body)
    -- @manifest and @style-def read their own arguments (docs/adr ADR 0132)
    | n `elem` settingCommands -> standalone ctx sp name args prose body
    -- @import is read as written, as the project reads it: a spread is G03009 (docs/adr ADR 0142)
    | n == "import" -> standalone ctx sp name args prose body
    | otherwise -> do
        -- the checks of the arguments of @style and @listing, when the built-in command is called (root ADR 0471)
        called' <- (\isBuiltin -> builtinCommand isBuiltin (A.Located sp b)) <$> builtinBlockAt ctx
        case called' of
          -- @style is read before the evaluation for the lines of its body: G02114 at each spread (docs/adr ADR 0112, ADR 0143)
          -- the body is put out without the style, as the next block of the attribute form was (root ADR 0459)
          Just "style" | ssps@(_ : _) <- spreadsOf args -> mapM_ (report . styleSpread) ssps >> evalBlocks ctx body
          Just "listing"
            | srcDuplicates@(_ : _) <- [(asp, k) | (asp, k) <- repeatedKeys args, k == "src"] -> do
                mapM_ (\(asp, k) -> err "G02077" asp ("同じキーを二度書いています: " <> k)) srcDuplicates
                pure []
          -- the paths a plugin or Emet declared take numbers of the table of the file (root ADR 0525)
          _ -> maybe prepareArgs prepareBlockArgs called' args >>= maybe (pure []) (\args' -> standalone ctx sp name args' prose body) >>= takePaths ctx
  A.Attributed cmds target -> attributed ctx Nothing sp cmds target
  A.Fenced _ bs -> evalBlocks ctx bs
  -- a quote holds its paragraphs; a fence of prose puts them out as they are (root ADR 0696)
  A.Quoted bs -> one . QuoteBlock <$> evalBlocks ctx bs
  A.ProseFence bs -> evalBlocks ctx bs
  A.ErrorBlock -> pure []
  where
    one x = withoutInnerTheorems [block sp x]

{- | The fence after @math (root ADR 0784): its language says how it is
read, a displayed formula without one, with tex or with math, and a figure
with tikz. Another language is G02824, and the fence stays code.
-}
mathFence :: EvalContext -> SrcSpan -> Maybe (A.Located Text) -> [A.Located A.Argument] -> [A.Located Text] -> M [Block]
mathFence ctx sp lang args0 ls = case A.locValue <$> lang of
  Just "tikz" -> prepareArgs args0 >>= maybe (pure []) (\args -> tikzFigureBlock ctx sp args ls)
  Just other | other `notElem` ["tex", "math"] -> do
    err "G02824" sp "@math の囲みの言語は tex、math、tikz のどれかにするか、省きます"
    evalBlock ctx (A.Located sp (A.CodeBlock lang args0 ls))
  _ -> do
    let src = T.intercalate "\n" (map A.locValue ls)
        bodySpan = case ls of
          (l : _) -> mkSpan (spanFile sp) (spanStart (A.locSpan l)) (spanEnd (A.locSpan (foldl (\_ x -> x) l ls)))
          [] -> sp
    macros <- gets stBookMathMacros
    let (MS.Display dRows, diags) = MS.parseDisplayWithDiags macros src
    mapM_ (report . MS.mathDiagnostic bodySpan) diags
    modify' (\st -> st {stFormulas = (bodySpan, src) : stFormulas st})
    let irRows =
          [ MathRow
              (mkSpan (spanFile bodySpan) (spanStart bodySpan + s) (spanStart bodySpan + e))
              (MS.drSource r)
              (map MS.nodesToMathExpr (MS.drCells r))
              (MS.drNumbered r)
              (MS.drTag r)
              (MS.drLabel r)
          | r <- dRows,
            let (s, e) = MS.drSpan r
          ]
        safeRows = if null irRows then [MathRow sp src [MathSeq []] False Nothing Nothing] else irRows
    pure [block sp (MathBlock (MathBlockBody src (MS.displayEnvironment src) safeRows))]

{- | The arguments of the mark of a fence after @unconverted (root ADR 0834):
the lines of the fence as the text, before the arguments of the command.
-}
unconvertedFence :: SrcSpan -> [A.Located A.Argument] -> [A.Located Text] -> [A.Located A.Argument]
unconvertedFence sp args ls = A.Located sp (A.Positional (A.StringLit (T.intercalate "\n" (map A.locValue ls)))) : args

-- | Both forms of @set share the same file scope and definition checks.
defineVariable :: EvalContext -> SrcSpan -> A.Located A.Name -> M (Maybe Value) -> M [Block]
defineVariable ctx sp (A.Located nsp n) value = do
  unless (n `elem` reservedNames) $
    maybe register (\runSet -> runSet sp register) (ctxBuiltinSet ctx)
  pure []
  where
    register = do
      defined <- gets (Map.member n . stVars)
      if defined
        then err "G02024" nsp ("変数を二度定義しています: " <> n)
        else value >>= mapM_ (\v -> modify' (\s -> s {stVars = Map.insert n v (stVars s), stDefined = stDefined s <> [(n, nsp)]}))

evalBlocks :: EvalContext -> [A.Located A.Block] -> M [Block]
evalBlocks ctx bs = concat <$> mapM (evalBlock ctx) bs

prepareBlockArgs :: Text -> [A.Located A.Argument] -> M (Maybe [A.Located A.Argument])
prepareBlockArgs name = maybe prepareArgs (prepareBuiltinArgs ("@" <> name)) (builtinBlockKeywordSignature name)

-- | Validate the arguments of an attribute before applying it to the target.
prepareAttribute :: A.Located A.Block -> M (Maybe (A.Located A.Block))
prepareAttribute = \case
  A.Located _ (A.BlockCommand (A.Located _ "style") args _ _) | ssps@(_ : _) <- spreadsOf args -> mapM_ (report . styleSpread) ssps >> pure Nothing
  A.Located sp (A.BlockCommand n args prose body) ->
    fmap (\args' -> A.Located sp (A.BlockCommand n args' prose body)) <$> prepareBlockArgs (A.locValue n) args
  other -> pure (Just other)

{- | Keep the existing checks of keywords and argument forms (root ADR 0567).
The rest-of-line arguments of @caption and @toc-title are prose.
-}
builtinBlockKeywordSignature :: Text -> Maybe CommandSignature
builtinBlockKeywordSignature = \case
  "printings" -> Nothing -- G02096
  "separator" -> Nothing -- G02158
  "page-break" -> Nothing -- G02058
  "column-break" -> Nothing -- G02096
  "no-page-break" -> Nothing -- G02096
  "need-lines" -> Nothing -- G02070
  "page-lines" -> Nothing -- G02099
  "blank-line" -> Nothing -- G02092
  "frame" -> Nothing -- G02255
  "master" -> Nothing -- G02333
  "columns" -> Nothing -- G02821
  "note" -> Nothing -- G02142
  "endnote" -> Nothing -- G02142
  "style" -> Nothing -- G02288 or G02328
  "path" -> Nothing -- G02324
  "lang" -> Nothing -- G02131
  "table" -> keepRetiredSource <$> blockSignature "table"
  "listing" -> Nothing -- G02069, G02250 and G02253
  "manifest" -> Nothing -- G02050, G02164, G02077 and G02116 before evaluation
  "style-def" -> Nothing -- the settings validation depends on the declared kind
  "hyphenation-exceptions" -> Nothing -- G02153 before evaluation
  "import" -> Nothing -- parsed before evaluation
  "math" -> Nothing -- G02824
  "set" -> Nothing -- G02183 for a malformed declaration
  "label" -> Nothing -- G02026
  "number" -> Nothing -- G02027
  "column-widths" -> Nothing -- G02135
  "table-style" -> Nothing -- G02319
  "caption" -> Nothing
  "toc-title" -> Nothing
  name -> blockSignature name
  where
    -- Preserve src for the migration check (root ADR 0343).
    keepRetiredSource sig = sig {signatureKeywords = "src" : signatureKeywords sig}

alignment :: A.Alignment -> Alignment
alignment = \case
  A.AlignDefault -> AlignDefault
  A.AlignLeft -> AlignLeft
  A.AlignCenter -> AlignCenter
  A.AlignRight -> AlignRight

{- | A block command that is not an attribute of another block. An
overridable built-in one is looked up first in the overrides of the
plugins, then among the names the file lists by @import (root ADR 0453,
root ADR 0471): a listed name that puts out nothing does not fall back to
the built-in one. The @style the evaluation makes for a next-style calls
the built-in one whatever the file overrides (root ADR 0471).
-}
standalone :: EvalContext -> SrcSpan -> A.Located A.Name -> [A.Located A.Argument] -> Maybe (A.Located [A.Located A.Inline]) -> [A.Located A.Block] -> M [Block]
standalone ctx sp lname@(A.Located nsp name) args prose body
  | name == nextStyleName = builtinBlock ctx sp (A.Located nsp "style") args prose body
  | Just o <- parseOverridableBlock name,
    Just pb <- Map.lookup o (phBlockOverrides (ctxPlugins ctx)) =
      maybe (pluginBlock ctx sp pb args body) (\d -> report d >> pure []) (unexpectedBlockProse sp ("@" <> name) prose)
  | Just _ <- parseOverridableBlock name =
      listedFunction BlockSpace name >>= \case
        Nothing -> builtinBlock ctx sp lname args prose body
        Just (Loaded fns) | Just f <- Map.lookup name (fnBlock fns) -> callBlock ctx sp ("@" <> name) f args prose body
        Just (Unloaded why) -> unloadedCall why nsp ("@" <> name)
        Just (Loaded _) -> pure []
  | otherwise = builtinBlock ctx sp lname args prose body

{- | Whether a block command of a name calls the built-in command where it
is evaluated (root ADR 0471): neither a plugin's block-overrides nor a
name listed by @import before it overrides the name. The handling of the
built-in commands by their names is applied only then. The @style of a
next-style is the built-in one.
-}
builtinBlockAt :: EvalContext -> M (Text -> Bool)
builtinBlockAt ctx = do
  listedFns <- gets stListedFns
  let overridden n = isJust (parseOverridableBlock n >>= (`Map.lookup` phBlockOverrides (ctxPlugins ctx))) || Map.member (BlockSpace, n) listedFns
  pure (\n -> n == nextStyleName || not (overridden n))

-- | A written or evaluated TOC depth, checked against the signature's range.
checkTocDepth :: EvalContext -> SrcSpan -> (Text, Natural, Natural) -> A.Located A.ArgValue -> M (Maybe Natural)
checkTocDepth ctx sp (key, least, greatest) value = do
  depth <- naturalArg ctx ("@toc の " <> key) sp value
  case depth of
    Right d | least <= d && d <= greatest -> pure (Just d)
    Left NaturalReported -> pure Nothing
    _ -> do
      err
        "G02025"
        sp
        ("@toc の " <> key <> " は " <> tshow least <> " から " <> tshow greatest <> " の整数です")
      pure Nothing

-- | A block command of the language, a plugin or a function, after the overrides.
builtinBlock :: EvalContext -> SrcSpan -> A.Located A.Name -> [A.Located A.Argument] -> Maybe (A.Located [A.Located A.Inline]) -> [A.Located A.Block] -> M [Block]
builtinBlock ctx sp (A.Located nsp name) args prose body
  | Just d <- unexpectedBlockProse sp ("@" <> name) prose,
    isNothing (splitNamespace name) =
      listedFunction BlockSpace name >>= \case
        Just (Loaded fns) | Just f <- Map.lookup name (fnBlock fns) -> callBlock ctx sp ("@" <> name) f args prose body
        Just (Unloaded why) -> unloadedCall why nsp ("@" <> name)
        Just (Loaded _) -> pure []
        Nothing -> report d >> pure []
  | otherwise = case name of
      "import" -> do
        case importSite sp args of
          Right site -> do
            let getExports = pure (lookupImportExports ctx (isPath site))
                bind = bindImportSite ctx site
            case ctxBuiltinImport ctx of
              Just runImport -> runImport (isSpan site) getExports bind
              Nothing -> getExports >>= bind
          Left d -> report d
        pure []
      "hide" -> hideCommand ctx sp args body
      "toc" -> do
        depth <- case blockSignature "toc" >>= signatureNaturalKeyword of
          Just rule@(key, _, _) -> maybe (pure (Just 2)) (checkTocDepth ctx sp rule) (keywordAt key args)
          Nothing -> pure (Just 2)
        previous <- gets (length . stDiags)
        case fromIntegral <$> depth of
          Just d | null body -> pure [block sp (ChannelOutput (TocOutput d))]
          -- set by hand (root ADR 0850); an error in the body is told alone
          d -> bodyValues body (evalBlocks ctx body) $ \held -> case NonEmpty.nonEmpty held of
            Just bs -> pure [block sp (TocBlock n bs) | Just n <- [d]]
            Nothing -> do
              errors <- gets (any ((== Error) . diagSeverity) . drop previous . stDiags)
              unless (errors || null body) $ tocWithoutBlocks sp
              pure []
      -- the body of a note of more than one paragraph (docs/adr/0263)
      "note" -> noteDefinition ctx FootKind sp args body
      -- the body of an endnote of more than one paragraph (root ADR 0412)
      "endnote" -> noteDefinition ctx EndKind sp args body
      "index" -> withoutBody body (pure [block sp (ChannelOutput IndexOutput)])
      "bibliography" -> withoutBody body (pure [block sp (ChannelOutput BibliographyOutput)])
      "channel" -> withoutBody body (channelBlock ctx sp args)
      "printings" -> printingsBlock ctx sp args body
      "separator" -> case separatorName args body of
        Just name' -> pure [block sp (Separator name')]
        Nothing -> report (separatorDiagnostic sp) >> pure []
      -- a text frame named in style.toml, holding paragraphs (root ADR 0438)
      "frame" -> frameBlock ctx sp args body
      -- a path of the manuscript without a @style before it (root ADR 0525)
      "path" -> withoutBody body (pathCommand ctx sp sp NoPathStyle args)
      {- the master page of the pages after it in the file (root ADR 0530): one
      name and no body (G02333), of [masters] (G02334); else dropped -}
      "master" -> case (map A.locValue args, body) of
        ([A.Positional v], [])
          | Just name' <- writtenSymbolReference v,
            not (T.null name') ->
              if Map.member name' (stMasters (ctxStyle ctx))
                then pure [block sp (MasterBlock name')]
                else err "G02334" sp ("[masters] にないマスターページです: " <> name') >> pure []
        _ -> err "G02333" sp "@master にはマスターページの名前を一つ書き、本体は付けません" >> pure []
      -- the set of columns of what follows (root ADR 0717)
      "columns" -> columnsCommand ctx sp args body
      "column-break"
        | Just d <- blockArgumentDiagnostic sp name args -> report d >> mapM_ report (blockBodyDiagnostic name body) >> pure []
        | otherwise -> breakCommand sp name body (Right (ForcedBreak BreakColumn))
      _ | Just rule <- blockSignature name >>= signaturePaginationArgument -> paginationCommand ctx sp name rule args body
      "figure" -> figure ctx sp args body
      "table" -> withoutBody body (csvTable ctx sp args)
      "listing" -> withoutBody body (listing ctx sp args)
      "style" -> styleBody ctx sp (nsp /= sp) (maximum (spanEnd nsp : map (spanEnd . A.locSpan) args)) args body
      "lang" | not (null body) -> langBody ctx sp args body
      -- the file settings are read before the blocks; elsewhere they are errors (docs/adr ADR 0014)
      _ | name `elem` settingCommands -> pure []
      _
        | name `elem` attributeCommands -> err "G02010" sp ("@" <> name <> " の後にブロックがありません") >> pure []
        | Just pb <- Map.lookup name (phBlocks (ctxPlugins ctx)) ->
            maybe (pluginBlock ctx sp pb args body) (\d -> report d >> pure []) (unexpectedBlockProse sp ("@" <> name) prose)
        | Just (ns, n) <- splitNamespace name -> functionBlock ctx sp nsp ns n args prose body
        | otherwise ->
            -- a block command listed by @import (root ADR 0451)
            listedFunction BlockSpace name >>= \case
              Nothing -> maybe (pure []) (\d -> report d >> pure []) (unexpectedBlockProse sp ("@" <> name) prose)
              Just (Loaded fns) | Just f <- Map.lookup name (fnBlock fns) -> callBlock ctx sp ("@" <> name) f args prose body
              Just (Unloaded why) -> unloadedCall why nsp ("@" <> name)
              Just (Loaded _) -> pure []

{- | The output of a built-in command that takes no body: nothing when the
call has one, which the static pass reports as G02097 (root ADR 0515).
-}
withoutBody :: [A.Located A.Block] -> M [Block] -> M [Block]
withoutBody body = fmap (\blocks -> if null body then blocks else [])

{- | The names of the variables a file sets, wherever they are, for G02274
(root ADR 0451): an @import clashes with a @set before it or after it.
-}
setNames :: A.Located A.Block -> [Text]
setNames (A.Located _ b) = case b of
  A.SetVar (A.Located _ n) _ -> [n]
  A.BulletList items -> concatMap (concatMap setNames) items
  A.OrderedList items -> concatMap (concatMap setNames) items
  A.DefList gs -> concatMap (concatMap (concatMap setNames) . A.dgDefs) gs
  A.BlockCommand (A.Located _ name) args _ body ->
    [A.locValue v | name == "set", Just v <- [A.contentVariableName args]] <> concatMap setNames body
  A.Attributed cmds t -> concatMap setNames cmds <> maybe [] setNames t
  A.Fenced _ bs -> concatMap setNames bs
  _ -> []

{- | What the path at an @import gives (root ADR 0451): the
functions of a .emet, the variables of a .gm, or nothing to check for a
.emet that could not be loaded, with why its names cannot be called, and
for a variable file whose @import the evaluation does not resolve, whose
references in the expressions are G02281 (root ADR 0455, root ADR 0461).
-}
lookupImportExports :: EvalContext -> Text -> ImportExports
lookupImportExports ctx path
  | ".emet" `T.isSuffixOf` path =
      let table = ctxFunctions ctx
       in case normalizeRelative (T.unpack path) >>= \p -> maybe (Left Missing) Right (Map.lookup p (ftFiles table)) of
            Right fns | not (ftUnloaded table) -> FromEmet fns
            _ -> Unchecked (loadFailure ctx)
  | otherwise = maybe UnresolvedVars FromVars (importedVars ctx path)

{- | Apply one positioned declaration. Both empty IR and unloaded bindings
are valid results of the import command (root ADR 0570).
-}
bindImportSite :: EvalContext -> ImportSite -> ImportExports -> M ()
bindImportSite ctx (ImportSite path form sp) exports = case form of
  ImportNames items -> listedImport ctx sp path exports items
  ImportAll ns _
    | ns `elem` reservedNames -> pure ()
    | otherwise -> case exports of
        FromEmet fns -> bindFunctions (Loaded fns)
        Unchecked why -> bindFunctions (Unloaded why)
        FromVars vars -> bindVars (Just vars)
        UnresolvedVars -> bindVars Nothing
    where
      record s = s {stImports = stImports s <> [(ns, T.unpack path, sp)]}
      bindFunctions ref = modify' (\s -> record s {stFunctions = Map.insert ns ref (stFunctions s)})
      -- A reference to an unresolved variable namespace is G02281 (root ADR 0461).
      bindVars vars =
        let unresolved = if isNothing vars then Set.insert ns else Set.delete ns
         in modify' (\s -> record s {stNamespaces = Map.insert ns (fromMaybe Map.empty vars) (stNamespaces s), stUnresolvedNamespaces = unresolved (stUnresolvedNamespaces s)})

-- | The spaces of use a source gives a name in; Nothing for one that is not checked.
listedSpaces :: ImportExports -> Text -> Maybe [Space]
listedSpaces src n = case src of
  FromEmet fns -> Just ([InlineSpace | Map.member n (fnInline fns)] <> [BlockSpace | Map.member n (fnBlock fns)] <> [ExprSpace | Map.member n (fnExpr fns)])
  FromVars vals -> Just [ExprSpace | Map.member n vals]
  Unchecked _ -> Nothing
  UnresolvedVars -> Nothing

{- | The names of the built-in commands a listed name may not override, by
space of use (G02270, root ADR 0453).
-}
builtinNamesIn :: Space -> [Text]
builtinNamesIn = \case
  InlineSpace -> map builtinName fixedInlineCommands
  BlockSpace -> fixedBlockCommands
  ExprSpace -> []

{- | An @import of names (root ADR 0451, root ADR 0458): each item is
checked, then its alias is put in the spaces of use its source gives the
original name, bound to the definition of the original name. The checks
of an item stop at the first that falls: a reserved alias already has
G02275 from the static pass, an original name the source does not give G02276, an alias that breaks the
rules of the names of a space of use of the original name G02278 (none
for a source that is not checked). Otherwise each kind of clash of the
alias gives its code once: a built-in command (G02270), a command of a
plugin (G02271), an alias another @import lists (G02272, at both), an
alias before it in the list (G02273), a variable the file sets (G02274),
a built-in name of the expressions (G02277). An alias that clashes with
another @import is put in as one whose calls are G02280, so that the
order of the @import lines changes nothing; one that clashes with a name
of the language or a variable is left out of that space.
-}
listedImport :: EvalContext -> SrcSpan -> Text -> ImportExports -> [ListedName] -> M ()
listedImport ctx sp path src items = do
  others <- gets (filter ((/= sp) . isSpan) . stFileImports)
  set <- gets stSetNames
  let -- the overrides the plugins declare count as their commands (root ADR 0453)
      pluginNames = \case
        InlineSpace -> map unPluginCommandName (Map.keys (phCommands (ctxPlugins ctx))) <> map builtinName (Map.keys (phOverrides (ctxPlugins ctx)))
        BlockSpace -> Map.keys (phBlocks (ctxPlugins ctx)) <> map overridableBlockName (Map.keys (phBlockOverrides (ctxPlugins ctx)))
        ExprSpace -> []
      -- the spaces of use of the items of the other @import lines under an alias, of those that pass their own checks
      otherSpaces a = concat [spaces | o <- others, l <- importNames o, lnAlias l == a, Just spaces <- [admitted (lookupImportExports ctx (isPath o)) l]]
      one (i, l@(ListedName n nsp a asp))
        | a `elem` reservedNames = pure ()
        | otherwise = case listedSpaces src n of
            -- a variable of an @import not resolved: only its references in the expressions are G02281 (root ADR 0455, root ADR 0461)
            Nothing | UnresolvedVars <- src -> do
              note l
              modify' (\st -> st {stUnresolvedVars = Set.insert a (stUnresolvedVars st)})
            Nothing -> do
              note l
              mapM_ (\s -> put' s a (Unloaded (uncheckedWhy src))) [InlineSpace, BlockSpace, ExprSpace]
            Just [] -> err "G02276" nsp (path <> " が公開していない名前です: " <> n)
            Just spaces
              | not (all (`aliasShape` a) spaces) -> err "G02278" asp ("別名の形が不正です: " <> a)
              | otherwise -> do
                  note l
                  let earlier = or [True | e <- take i items, lnAlias e == a, isJust (admitted src e)]
                      clashes s =
                        [("G02270", "上書きできない組み込みのコマンドと同じ名前は取り込めません: " <> a) | a `elem` builtinNamesIn s]
                          <> [("G02271", "プラグインのコマンドと同じ名前は取り込めません: " <> a) | a `elem` pluginNames s]
                          <> [("G02272", "ほかの @import が並べた名前と同じです: " <> a) | s `elem` otherSpaces a]
                          <> [("G02273", "同じ並びに二度書いた名前です: " <> a) | earlier]
                          <> [("G02274", "@set の変数と同じ名前は取り込めません: " <> a) | s == ExprSpace, a `Set.member` set]
                          <> [("G02277", "組み込みの式の名前と同じ名前は取り込めません: " <> a) | s == ExprSpace, a `elem` builtinExpressionNames]
                      codes = concatMap clashes spaces
                  mapM_ (\(c, m) -> err c asp m) (Map.toList (Map.fromList codes))
                  forM_ spaces $ \s -> do
                    let cs = map fst (clashes s) :: [Text]
                        kept
                          | any (`elem` cs) ["G02270", "G02271", "G02274", "G02277"] = pure ()
                          | "G02272" `elem` cs = put' s a (Unloaded ImportClash)
                          | otherwise = case src of
                              FromEmet fns -> put' s a (Loaded (renamed n a fns))
                              FromVars vals -> mapM_ (\v -> modify' (\st -> st {stListedVars = Map.insert a v (stListedVars st)})) (Map.lookup n vals)
                              Unchecked _ -> pure ()
                              UnresolvedVars -> pure ()
                    kept
  mapM_ one (zip [0 :: Int ..] items)
  where
    note (ListedName n _ a asp) = modify' (\s -> s {stListedSites = stListedSites s <> [(a, n, T.unpack path, asp)]})
    uncheckedWhy = \case
      Unchecked why -> why
      _ -> EmetErrors
    put' s a ref = modify' (\st -> st {stListedFns = Map.insert (s, a) ref (stListedFns st)})

{- | The spaces of use an item of a source is put in under its alias, when
it passes the checks of its own (G02275, G02276, G02278); an empty list
for a source that is not checked (root ADR 0458).
-}
admitted :: ImportExports -> ListedName -> Maybe [Space]
admitted src (ListedName n _ a _)
  | a `elem` reservedNames = Nothing
  | otherwise = case listedSpaces src n of
      Nothing -> Just []
      Just [] -> Nothing
      Just spaces
        | all (`aliasShape` a) spaces -> Just spaces
        | otherwise -> Nothing

{- | Whether an alias keeps the rules of the names of a space of use (root
ADR 0458, G02278): those of the commands of .gm in the inline and the
block spaces (a lowercase letter, then lowercase letters, digits and -),
those of the expressions in theirs (a letter or _, then letters, digits
and _).
-}
aliasShape :: Space -> Text -> Bool
aliasShape s a = case (s, T.uncons a) of
  (ExprSpace, Just (c, rest)) -> (letter c || c == '_') && T.all (\x -> letter x || isDigit x || x == '_') rest
  (_, Just (c, rest)) -> isAsciiLower c && T.all (\x -> isAsciiLower x || isDigit x || x == '-') rest
  (_, Nothing) -> False
  where
    letter x = isAsciiLower x || isAsciiUpper x

{- | The definitions of the original name of a .emet under an alias (root
ADR 0458): a call under the alias finds the function of the original
name, and no other.
-}
renamed :: Text -> Text -> FunctionNamespace -> FunctionNamespace
renamed n a fns = FunctionNamespace (pick (fnInline fns)) (pick (fnBlock fns)) (pick (fnExpr fns)) (pick (fnOthers fns))
  where
    pick :: Map Text v -> Map Text v
    pick m = maybe Map.empty (Map.singleton a) (Map.lookup n m)

{- | A block command of a plugin (docs/adr/0122): its arguments as a plugin
command's, its body evaluated as blocks. An argument beyond int64 is
G02091 and the plugin is not called.
-}
pluginBlock :: EvalContext -> SrcSpan -> PluginBlockCommand -> [A.Located A.Argument] -> [A.Located A.Block] -> M [Block]
pluginBlock ctx sp pb args body = do
  vals <- pluginArgs ctx sp args
  bodyValues body (evalBlocks ctx body) $ \body' -> case sequence vals of
    Left d -> report d >> pure []
    Right vs | not (pluginArgumentsFitInt64 vs) -> outOfInt64 sp >> pure []
    Right vs -> case pbCall pb vs body' sp of
      Left ds -> mapM_ report ds >> pure []
      Right (out, imgs, ds) -> do
        mapM_ report ds
        -- a table it returned with a table style that is not there (root ADR 0526)
        out' <- forM out $ \b ->
          if b `elem` body'
            then pure b
            else let (tds, b') = tableStylesKnown ctx b in mapM_ report tds >> pure b'
        ok <- fontRolesChecked ctx sp [] out'
        if ok then concat <$> mapM (memoryFigure ctx sp body' imgs) out' else pure []

{- | A figure a block command made, whose image is in memory (docs/adr/0123,
root ADR 0439), goes through the checks of @figure (checkFigure), its
image found among the images of the command; one that fails gives no
block, as @figure, and its image is not kept. A paragraph style in its
caption is G02013, and is dropped, as @figure does. A block of the body,
and a block that is no figure, passes as it is.
-}
memoryFigure :: EvalContext -> SrcSpan -> [Block] -> Map Text ByteString -> Block -> M [Block]
memoryFigure ctx sp body imgs b = case b of
  Block bsp lbl lang (FigureBlock f) | b `notElem` body -> do
    mapM_ (\_ -> err "G02013" sp "@style は図版のキャプションには付けられません") [() | Block _ _ _ (Paragraph (Just _) _) <- figCaption f]
    let unstyle = \case
          Block csp clbl clang (Paragraph (Just _) is) -> Block csp clbl clang (Paragraph Nothing is)
          c -> c
        f' = f {figCaption = map unstyle (figCaption f)}
    ok <- checkFigure (ctxStyle ctx) sp (pure . (`Map.member` imgs)) f'
    if ok
      then do
        modify' (\s -> s {stImages = Map.union (stImages s) (Map.restrictKeys imgs (Set.fromList (maybeToList (figureFileSource (figSource f')) <> maybe [] pure (figWeb f'))))})
        pure [Block bsp lbl lang (FigureBlock f' {figOutline = knownFigureOutline (ctxStyle ctx) (figWrap f') (figOutline f')})]
      else pure []
  _ -> pure [b]

{- | The images of the figures a block command of a .emet made (root ADR
0439): the SVG after 'svgDataPrefix' in the source of each, as UTF-8,
named as the image of a plugin is, by the SHA-256 of its bytes, with the
sources of the figures set to the names. golem-emet has refused any other
figure the command made (E06104); a block of the body passes as it is.
-}
dataImages :: [Block] -> [Block] -> ([Block], Map Text ByteString)
dataImages body = foldr place ([], Map.empty)
  where
    place b@(Block bsp lbl lang (FigureBlock f)) (bs, imgs)
      | b `notElem` body,
        FigureFile src <- figSource f,
        Just svg <- T.stripPrefix svgDataPrefix src =
          let bytes = TE.encodeUtf8 svg
              name = pluginImagePrefix <> hexOf (sha256 bytes) <> ".svg"
           in (Block bsp lbl lang (FigureBlock f {figSource = FigureFile name}) : bs, Map.insert name bytes imgs)
    place b (bs, imgs) = (b : bs, imgs)
    hexOf = T.pack . concatMap (\w -> [hexDigit (w `div` 16), hexDigit (w `mod` 16)]) . BS.unpack
    hexDigit w = "0123456789abcdef" !! fromIntegral w

-- | A block command of a .emet (docs/adr/0162); after any error, the function is not called.
functionBlock :: EvalContext -> SrcSpan -> SrcSpan -> Text -> Text -> [A.Located A.Argument] -> Maybe (A.Located [A.Located A.Inline]) -> [A.Located A.Block] -> M [Block]
functionBlock ctx sp nsp ns n args prose body =
  functionNamespace "G02009" nsp ns ("@" <> qualified) >>= \case
    Left _ -> pure []
    Right (Unloaded why) -> unloadedCall why nsp ("@" <> qualified)
    Right (Loaded fns) -> case Map.lookup n (fnBlock fns) of
      Nothing -> pure []
      Just f -> callBlock ctx sp ("@" <> qualified) f args prose body
  where
    qualified = ns <> "." <> n

-- | The call of a block command of a .emet, by the name it is written with (@ included); after any error, the function is not called.
callBlock :: EvalContext -> SrcSpan -> Text -> BlockFunction -> [A.Located A.Argument] -> Maybe (A.Located [A.Located A.Inline]) -> [A.Located A.Block] -> M [Block]
callBlock ctx sp shown f args prose body = do
  vals <- functionArgs ctx sp (T.drop 1 shown) (bfParams f) args
  case vals of
    Nothing -> pure []
    Just vs
      | Just d <- functionBlockProse sp shown f prose -> report d >> pure []
      | Just d <- functionBlockBody sp shown f body -> report d >> pure []
      | otherwise -> do
          prose' <- traverse (evalInlines ctx False . A.locValue) prose
          bodyValues body (evalBlocks ctx body) $ \body' -> case f of
            DrawingBlockFunction {bfCallDrawing = run} -> do
              fuel <- gets stBuiltinFuel
              let (out, spent) = run fuel vs prose' body' sp
              modify' (\st -> st {stBuiltinFuel = fmap (max 0 . subtract spent) fuel})
              case out of
                Left ds -> mapM_ report ds >> pure []
                Right drawing -> placeDrawing ctx sp drawing
            _ -> ordinary vs prose' body'
  where
    ordinary vs prose' body' = do
      fuel <- gets stBuiltinFuel
      let (result, warnings, spent) = runBlockWithBudget fuel f vs prose' body' sp
      modify' (\st -> st {stBuiltinFuel = fmap (max 0 . subtract spent) fuel})
      mapM_ report warnings
      case result of
        Left ds -> mapM_ report ds >> pure []
        Right out -> do
          let out' = map (fillKentenBlock ctx) out
          ok <- outputChecked ctx sp [] out'
          if ok
            then let (placed, imgs) = dataImages body' out' in concat <$> mapM (memoryFigure ctx sp body' imgs) placed
            else pure []

placeDrawing :: EvalContext -> SrcSpan -> D.DeclaredDrawing -> M [Block]
placeDrawing ctx sp drawing = case resolveDrawing style sp drawing of
  Left ds -> mapM_ report ds >> pure []
  Right resolved -> do
    index <- gets (Map.size . stDrawings)
    let FileId file = spanFile sp
        source = "golem-layout:" <> tshow file <> "-" <> tshow index
        drawingFigure = Figure (FigureFile source) Nothing (D.drawingAlt resolved) Nothing Nothing [] Nothing False True Nothing noPlacement
    modify' (\st -> st {stDrawings = Map.insert source resolved (stDrawings st)})
    pure [block sp (FigureBlock drawingFigure)]
  where
    base = ctxStyle ctx
    style = base {stGradients = Map.union (lsGradients (ctxLocalStyles ctx)) (stGradients base)}

functionBlockBody :: SrcSpan -> Text -> BlockFunction -> [A.Located A.Block] -> Maybe Diagnostic
functionBlockBody sp name f body
  | not (bfBody f) && not (null body) = Just (diagnostic "G02123" Error sp ("本体を受け取らない関数のブロックコマンドに本体があります: " <> name))
  | otherwise = Nothing

functionBlockProse :: SrcSpan -> Text -> BlockFunction -> Maybe (A.Located [A.Located A.Inline]) -> Maybe Diagnostic
functionBlockProse sp name f prose = case (bfProse f, prose) of
  (False, Nothing) -> Nothing
  (True, Just _) -> Nothing
  (True, Nothing) -> Just (diagnostic "G02122" Error sp ("散文スロットの数が合いません: " <> name <> " は 1 個の散文スロットを取りますが、0 個あります"))
  (False, Just _) -> Just (diagnostic "G02122" Error sp ("散文スロットの数が合いません: " <> name <> " は 0 個の散文スロットを取りますが、1 個あります"))

unexpectedBlockProse :: SrcSpan -> Text -> Maybe (A.Located [A.Located A.Inline]) -> Maybe Diagnostic
unexpectedBlockProse sp name = \case
  Nothing -> Nothing
  Just _ -> Just (diagnostic "G02122" Error sp ("散文スロットの数が合いません: " <> name <> " は 0 個の散文スロットを取りますが、1 個あります"))

{- | What a command written in a row with others does with what follows it
(root ADR 0459), by what its name resolves to where it is written.
-}
data CommandKind
  = -- | takes the result of the commands after it, or the body, as its body
    TakesBody
  | -- | an attribute of the first block of that result
    Attribute
  | -- | accepts only an explicit fenced body (the caption of a figure, the table of contents set by hand of root ADR 0850)
    ExplicitBody
  | -- | puts out blocks of its own and takes no body
    PutsOut
  | {- | a name the evaluation cannot call (a .emet not loaded, a name of G02272): it puts out nothing, and
    counts as a command that puts out blocks for G02011 and G02123 (root ADR 0461)
    -}
    Unresolved
  deriving stock (Eq)

{- | The paragraph style a @style passes to the blocks of its body (root
ADR 0460): the name and the keys of its named
arguments (root ADR 0467; Nothing after G02047, as body).
-}
newtype Passed = Passed
  { psRef :: Maybe StyleRef
  }

-- | The kind of a command of a group, looked up as 'standalone' and 'builtinBlock' look it up, without noting any use.
commandKind :: EvalContext -> A.Located A.Block -> M CommandKind
commandKind ctx (A.Located _ b) =
  gets stListedFns >>= \listedFns -> case b of
    A.BlockCommand (A.Located _ name) args _ _
      | name == "set", isJust (A.contentVariableName args) -> pure TakesBody
      -- the @style of a next-style is the built-in one (root ADR 0471)
      | name == nextStyleName -> pure TakesBody
      | Just o <- parseOverridableBlock name, Map.member o (phBlockOverrides (ctxPlugins ctx)) -> pure TakesBody
      -- an overridden built-in command is the function listed (root ADR 0471)
      | isJust (parseOverridableBlock name), Just ref <- Map.lookup (BlockSpace, name) listedFns -> pure (listedKind name ref)
      | name `elem` ["note", "endnote", "frame", "style", "lang", "hide"] -> pure TakesBody
      | name `elem` ["figure", "toc"] -> pure ExplicitBody
      | name `elem` attributeCommands -> pure Attribute
      | name `elem` builtinBlockCommands || name `elem` settingCommands -> pure PutsOut
      | Map.member name (phBlocks (ctxPlugins ctx)) -> pure TakesBody
      | Just (ns, n) <- splitNamespace name ->
          gets (Map.lookup ns . stFunctions) >>= \case
            Just (Loaded fns) -> pure (maybe PutsOut functionKind (Map.lookup n (fnBlock fns)))
            Just (Unloaded _) -> pure Unresolved
            Nothing -> pure PutsOut
      | otherwise -> case Map.lookup (BlockSpace, name) listedFns of
          Nothing -> pure PutsOut
          Just ref -> pure (listedKind name ref)
    _ -> pure PutsOut
  where
    functionKind f = if bfBody f then TakesBody else PutsOut
    listedKind name = \case
      Loaded fns | Just f <- Map.lookup name (fnBlock fns) -> functionKind f
      _ -> Unresolved

{- | The commands written in a row and their body (root ADR 0459): ignore
misplaced file settings already checked in the source, then the breaks go
before the rest (docs/adr ADR 0017); the rest is one command, the later
ones inside the earlier ones ('commandRow'). The body is the next block,
or the blocks between ::: lines.
-}
attributed :: EvalContext -> Maybe Passed -> SrcSpan -> [A.Located A.Block] -> Maybe (A.Located A.Block) -> M [Block]
attributed ctx passed sp cmds0 target
  -- a file setting inside a group is out of place (docs/adr ADR 0014)
  | any isSettingCommand cmds0 = attributed ctx passed sp (filter (not . isSettingCommand) cmds0) target
  | otherwise = do
      isBuiltin <- builtinBlockAt ctx
      attributedWith isBuiltin ctx passed sp cmds0 target

-- | 'attributed' after the file settings, the built-in commands told where the group is (root ADR 0471).
attributedWith :: (Text -> Bool) -> EvalContext -> Maybe Passed -> SrcSpan -> [A.Located A.Block] -> Maybe (A.Located A.Block) -> M [Block]
attributedWith isBuiltin ctx passed sp cmds0 target
  -- the breaks that call the built-in commands (root ADR 0471)
  | let (outside, inside) = break keepsBreaksInBody cmds0,
    (breaks@(_ : _), rest) <- partition (isBreakCommand isBuiltin) outside = do
      bs <- concat <$> mapM (evalBlock ctx) breaks
      (bs <>) <$> attributed ctx passed sp (rest <> inside) target
  | null cmds0 = case target of
      Nothing -> pure []
      Just (A.Located _ (A.Fenced _ inner)) -> do
        err "G02123" sp "本体を受け取らないコマンドに ::: で囲んだ本体があります"
        concat <$> mapM (evalWith ctx passed) inner
      Just t -> evalWith ctx passed t
  | otherwise = commandRow ctx passed sp cmds0 target

{- | A content declaration keeps the commands that follow it in its body.
A frame with a content argument discards all of those commands with the body.
-}
keepsBreaksInBody :: A.Located A.Block -> Bool
keepsBreaksInBody (A.Located _ (A.BlockCommand (A.Located _ "set") args _ _)) = isJust (A.contentVariableName args)
keepsBreaksInBody (A.Located _ (A.BlockCommand (A.Located _ "frame") [_, arg] _ _)) = isJust (A.variableReference arg)
keepsBreaksInBody _ = False

-- | A block evaluated with the paragraph style of a @style around it, or as it is.
evalWith :: EvalContext -> Maybe Passed -> A.Located A.Block -> M [Block]
evalWith ctx = maybe (evalBlock ctx) (evalStyled ctx)

{- | The commands of a group, without its settings and breaks, as one
command (root ADR 0459): a command that takes a body takes the commands
after it with the body; an attribute goes to the first block of what
follows; a command that puts out blocks is evaluated where it is written,
its blocks before the rest. G02013 for an attribute, @style or @lang
outside @note and @endnote, which are left out; G02012 for each one
written again, all but the last left out (root ADR 0462); G02011 once for the group when a command
that puts out blocks has an attribute outside it, or the next block after
it; G02123 for the blocks between ::: lines after it. A name the
evaluation cannot call counts as a command that puts out blocks for them,
in the nested groups too (root ADR 0461).
-}
commandRow :: EvalContext -> Maybe Passed -> SrcSpan -> [A.Located A.Block] -> Maybe (A.Located A.Block) -> M [Block]
commandRow ctx passed sp cmds0 target = do
  isBuiltin <- builtinBlockAt ctx
  let isNote c = builtinCommand isBuiltin c `elem` [Just "note", Just "endnote"]
      isStyleCommand' = isStyleCommand isBuiltin
      isLangCommand' = isLangCommand isBuiltin
      -- the already normalized body blocks, independent of its style (root ADR 0473)
      bodyBlocks = case target of
        Nothing -> []
        Just (A.Located _ (A.Fenced _ bs)) -> bs
        Just t -> [t]
      evalBody = concat <$> mapM (evalWith ctx passed) bodyBlocks
      -- the commands after one that takes a body, with the body
      inner = \case
        [] -> bodyBlocks
        [(_, c)] | isNothing target -> [c]
        rest@((_, A.Located csp _) : _) -> [A.Located (mkSpan (spanFile sp) (spanStart csp) (spanEnd sp)) (A.Attributed (map snd rest) target)]
      go = \case
        [] -> ([],) <$> evalBody
        xs@((Attribute, _) : _) -> do
          let (attrs, rest) = span ((== Attribute) . fst) xs
          case target of
            -- @math and the fence are read together (root ADR 0784)
            Just (A.Located tsp (A.CodeBlock lang args ls))
              | null rest,
                maths@(_ : _) <- filter isMath attrs -> do
                  forM_ maths $ \case
                    (_, A.Located asp (A.BlockCommand _ (_ : _) _ _)) -> err "G02824" asp "@math に引数は書けません"
                    _ -> pure ()
                  r <- mathFence ctx tsp lang args ls
                  ([],) <$> attach ctx (map snd (filter (not . isMath) attrs)) r
            -- the fence is the source of the mark, which is a paragraph of the tag (root ADR 0834)
            Just (A.Located _ (A.CodeBlock _ _ ls))
              | null rest,
                (_, A.Located csp (A.BlockCommand _ args _ _)) : _ <- filter (isNamed "unconverted") attrs -> do
                  r <- evalWith ctx passed (A.Located sp (A.Paragraph [A.Located csp (A.Command (A.Located csp "unconverted") (unconvertedFence csp args ls) [])]))
                  ([],) <$> attach ctx (map snd (filter (not . isNamed "unconverted") attrs)) r
            _ -> attributes attrs rest
        ((TakesBody, c) : rest) -> ([],) <$> applyBody True c (inner rest)
        ((ExplicitBody, c) : rest)
          -- an empty body of @toc is no list either (root ADR 0850)
          | null rest,
            Just (A.Located fsp (A.Fenced _ [])) <- target,
            A.Located _ (A.BlockCommand (A.Located _ "toc") _ _ []) <- c -> do
              tocWithoutBlocks fsp
              pure ([], [])
          | null rest, Just (A.Located _ (A.Fenced _ _)) <- target -> ([],) <$> applyBody False c bodyBlocks
        ((_, c) : rest)
          | null rest -> do
              out <- evalWith ctx passed c
              after <- case passed of
                Just _ -> evalBody
                Nothing -> nextStyledFrom ctx (withLocalStyles (ctxStyle ctx) (ctxLocalStyles ctx)) (followingStyle (withLocalStyles (ctxStyle ctx) (ctxLocalStyles ctx)) Nothing out) bodyBlocks
              pure ([], out <> after)
          | otherwise -> do
              out <- evalWith ctx passed c
              let style = withLocalStyles (ctxStyle ctx) (ctxLocalStyles ctx)
                  refresh entry@(_, A.Located csp (A.BlockCommand (A.Located _ n) _ _ _))
                    | n == nextStyleName, not (null out) = fmap (\st -> (TakesBody, A.Located csp (styleCommand csp st []))) (followingStyle style Nothing out)
                    | otherwise = Just entry
                  refresh entry = Just entry
              (pre, r) <- go (mapMaybe refresh rest)
              pure (out <> pre, r)
      attributes attrs rest = do
        (pre, r) <- go rest
        when (null r && null pre && isNothing target && Unresolved `notElem` map fst rest) $
          err "G02010" sp "属性の後にブロックがありません"
        (pre,) <$> attach ctx (map snd attrs) r
      isMath = isNamed "math"
      isNamed name = \case
        (_, A.Located _ (A.BlockCommand (A.Located _ n) _ _ _)) -> n == name
        _ -> False
      readsFence x = isMath x || isNamed "unconverted" x
      -- @math, as @unconverted, goes to the fence over the @style and the @lang after it, as the other attributes do
      mathLast xs = case (target, break readsFence xs) of
        (Just (A.Located _ A.CodeBlock {}), (before, math : after)) | all wrapper after -> before <> after <> [math]
        _ -> xs
      wrapper (k, c) = k == Attribute || isStyleCommand' c || isLangCommand' c
  kinds0 <- mapM (commandKind ctx) cmds0
  let tagged0 = zip kinds0 cmds0
      (outside, fromNote) = break (isNote . snd) tagged0
      noteName = case fromNote of
        ((_, A.Located _ (A.BlockCommand (A.Located _ n) _ _ _)) : _) -> n
        _ -> "note"
      misplaced = if null fromNote then [] else filter wrapper outside
  forM_ misplaced $ \case
    (_, A.Located asp (A.BlockCommand (A.Located _ n) _ _ _)) -> err "G02013" asp ("@" <> n <> " は @" <> noteName <> " には付けられません")
    _ -> pure ()
  let tagged1 = (if null fromNote then outside else filter (not . wrapper) outside) <> fromNote
      once = [(n, i) | (i, (k, c@(A.Located _ (A.BlockCommand (A.Located _ n) _ _ _)))) <- zip [0 :: Int ..] tagged1, k == Attribute || isStyleCommand' c || isLangCommand' c]
      repeated = [i | (j, (n, i)) <- zip [0 :: Int ..] once, n `elem` map fst (take j once)]
      -- of a command written twice, the one written last is kept (root ADR 0462)
      dropped = [i | (j, (n, i)) <- zip [0 :: Int ..] once, n `elem` map fst (drop (j + 1) once)]
  mapM_ (\(_, (_, A.Located asp _)) -> err "G02012" asp "同じ属性を二度書いています") [x | x@(i, _) <- zip [0 :: Int ..] tagged1, i `elem` repeated]
  let distinct = [x | (i, x) <- zip [0 :: Int ..] tagged1, i `notElem` dropped]
      -- The table and all its attributes are evaluated together before applying the style.
      (styles, others) = partition (isStyleCommand' . snd) distinct
      isAttribute = (== Attribute) . fst
      isTableRow = case target of
        Just (A.Located _ A.Table {}) -> all isAttribute others
        Nothing -> case reverse others of
          ((_, lastCommand) : attrs) -> builtinCommand isBuiltin lastCommand == Just "table" && all isAttribute attrs
          [] -> False
        _ -> False
      tagged = if isTableRow then styles <> others else mathLast distinct
      -- a name the evaluation cannot call is one that puts out blocks (root ADR 0461)
      kinds = [if k == Unresolved then PutsOut else k | (k, _) <- tagged]
      nextBlock = case target of
        Just (A.Located _ (A.Fenced _ _)) -> False
        Just _ -> True
        Nothing -> False
      fenced = isJust target && not nextBlock
      -- G02011 for the commands of a list: an attribute before a command
      -- that puts out blocks and is not the last, or the next block after
      -- the last that puts out blocks
      g02011 ks = case reverse ks of
        [] -> False
        (lastK : before) ->
          let earlier = reverse before
           in or [Attribute `elem` take i earlier | (i, k) <- zip [0 ..] earlier, k `elem` [PutsOut, ExplicitBody]]
                || (lastK `elem` [PutsOut, ExplicitBody] && nextBlock)
      -- the commands inside the first that takes a body report for themselves
      suffix = case break (== TakesBody) kinds of
        (_, _ : rest@(_ : _)) -> Just rest
        _ -> Nothing
  when (g02011 kinds && not (maybe False g02011 suffix)) $
    err "G02011" sp "属性のまとまりに属性でないコマンドがあります"
  when (TakesBody `notElem` kinds && fenced && lastOf kinds == Just PutsOut) $
    err "G02123" sp "本体を受け取らないコマンドに ::: で囲んだ本体があります"
  (pre, r) <- go tagged
  pure (pre <> r)
  where
    lastOf ks = case reverse ks of
      (k : _) -> Just k
      [] -> Nothing
    applyBody canOmit c body = case c of
      A.Located csp (A.BlockCommand n args prose own) ->
        let input = own <> body
            fence = case target of Just (A.Located fsp (A.Fenced _ _)) -> Just fsp; _ -> Nothing
            closed = case target of Just (A.Located _ (A.Fenced isClosed _)) -> isClosed; _ -> False
         in withBodyScope csp fence (canOmit && closed) input (evalWith ctx passed (A.Located csp (A.BlockCommand n args prose input)))
      other -> evalWith ctx passed other

{- | The attributes on the first of the blocks (docs/adr ADR 0005, golem-eval
ADR 0003): its label, the attributes of its kind (G02013 for the others),
G02134 for @nonumber on a code block or a table without a caption.
-}
attach :: EvalContext -> [A.Located A.Block] -> [Block] -> M [Block]
attach ctx attrs0 bs = do
  attrs <- catMaybes <$> mapM prepareAttribute attrs0
  let named = [(n, asp) | A.Located asp (A.BlockCommand (A.Located _ n) _ _ _) <- attrs]
  case bs of
    (Block bsp label0 lang0 body : rest) -> do
      -- where G04007 points: the @number line (golem-syntax ADR 0002)
      case [asp | ("number", asp) <- named] of
        (asp : _) -> modify' (\s -> s {stNumberSites = Map.insert bsp asp (stNumberSites s)})
        [] -> pure ()
      (label, body') <- foldl (\acc x -> acc >>= \a -> applyAttr ctx a x) (pure (label0, body)) attrs
      -- G02134: @nonumber on a code block without a caption, whichever line comes first (docs/adr/0200)
      body'' <- case body' of
        CodeBlock c
          | codeNoNumber c,
            Nothing <- codeCaption c -> do
              mapM_ (\asp -> err "G02134" asp "キャプションのないコードブロックは番号を持たないので、@nonumber は要りません") (take 1 [asp | ("nonumber", asp) <- named])
              pure (CodeBlock c {codeNoNumber = False})
        -- likewise a table (docs/adr/0262)
        TableBlock tb
          | tableNoNumber tb,
            Nothing <- tableCaption tb -> do
              mapM_ (\asp -> err "G02134" asp "キャプションのない表は番号を持たないので、@nonumber は要りません") (take 1 [asp | ("nonumber", asp) <- named])
              pure (TableBlock tb {tableNoNumber = False})
        _ -> pure body'
      pure (Block bsp label lang0 body'' : rest)
    [] -> pure []

{- | A block of the paragraph style body of @style (root ADR 0460): the
paragraphs of lists and those inside @lang and attributes are evaluated
in the style. Other block commands have their output paragraphs styled
afterwards. Tables, headings, @frame, @note, @endnote and an inner @style
keep their own styles (root ADR 0573).
-}
evalStyled :: EvalContext -> Passed -> A.Located A.Block -> M [Block]
evalStyled ctx ps lb@(A.Located sp b) =
  builtinBlockAt ctx >>= \isBuiltin -> case b of
    _ | Just parts <- paragraphPartsWritten lb -> paragraphOf ctx sp (psRef ps) parts
    A.Paragraph is -> styledParagraph ctx sp (psRef ps) is
    A.BulletList items -> one . BulletList <$> mapM (fmap (ListItem Nothing) . inner) items
    A.OrderedList items -> one . OrderedList <$> mapM (fmap (ListItem Nothing) . inner) items
    A.DefList gs -> one . DefList <$> mapM (\(A.DefGroup ts ds) -> DefGroup <$> mapM (evalInlines ctx False) ts <*> mapM inner ds) gs
    A.Attributed cmds t -> attributed ctx (Just ps) sp cmds t
    A.Fenced _ bs -> inner bs
    A.Quoted bs -> one . QuoteBlock <$> inner bs
    A.ProseFence bs -> inner bs
    -- the built-in commands alone (root ADR 0471): an overridden name puts out blocks in the style
    A.BlockCommand _ args _ body
      | builtinCommand isBuiltin lb `elem` map Just ["style", "frame", "note", "endnote"] -> evalBlock ctx lb
      | isLangCommand isBuiltin lb, not (null body) -> prepareArgs args >>= maybe (pure []) (\args' -> langBodyWith ctx inner sp args' body)
      | otherwise -> evalBlock ctx lb >>= mapM (styledOutput ctx ps)
    _ -> evalBlock ctx lb
  where
    inner = fmap concat . mapM (evalStyled ctx ps)
    -- a paragraph in a list or a quote takes the look of the style alone (root ADR 0783)
    one x = withoutInnerTheorems [block sp x]

{- | The paragraph style of a @style on a block a command put out (root ADR
0460): its paragraphs without a style, those of its lists too. An
unknown style is G02047.
-}
styledOutput :: EvalContext -> Passed -> Block -> M Block
styledOutput ctx ps b = case blockBody b of
  Paragraph Nothing is -> case psRef ps of
    Just r
      | Just d <- paragraphStyleDiagnostic ctx (blockSpan b) (styleRefName r) -> report d >> pure b
      | otherwise -> pure b {blockBody = paragraphBlockBody ctx (paragraphRef r) is}
    Nothing -> pure b
  BulletList items -> (\xs -> b {blockBody = BulletList xs}) <$> mapM item items
  OrderedList items -> (\xs -> b {blockBody = OrderedList xs}) <$> mapM item items
  DefList gs -> (\xs -> b {blockBody = DefList xs}) <$> mapM (\(DefGroup ts ds) -> DefGroup ts <$> mapM (fmap withoutTheorems . mapM (styledOutput ctx ps)) ds) gs
  _ -> pure b
  where
    -- the look of the style alone, no theorem (root ADR 0783)
    item (ListItem n bs) = ListItem n . withoutTheorems <$> mapM (styledOutput ctx ps) bs

-- | Whether some block has a paragraph or a table, in its lists too (G02046, root ADR 0460).
hasParagraphOrTable :: [Block] -> Bool
hasParagraphOrTable = any $ \b -> case blockBody b of
  Paragraph {} -> True
  TheoremBlock {} -> True
  TableBlock _ -> True
  BulletList items -> any (hasParagraphOrTable . itemBlocks) items
  OrderedList items -> any (hasParagraphOrTable . itemBlocks) items
  DefList gs -> any (any hasParagraphOrTable . dgDefs) gs
  _ -> False

{- | @channel, the list of a channel a plugin declares (golem-doc ADR
0007): one declared name, G02090 otherwise, G02174 for no name or two
(root ADR 0547); style= the paragraph style of its
entries, body by default, G02047 when it is not defined.
-}
channelBlock :: EvalContext -> SrcSpan -> [A.Located A.Argument] -> M [Block]
channelBlock ctx sp args = do
  kw <- keywords ctx args
  resolveChannelName ctx sp args >>= \case
    Nothing -> pure []
    Just n -> case argText <$> lookup "style" kw of
      Nothing -> pure [block sp (ChannelOutput (CustomOutput n Nothing))]
      Just "body" -> pure [block sp (ChannelOutput (CustomOutput n Nothing))]
      Just st -> case paragraphStyleDiagnostic ctx sp st of
        Nothing -> pure [block sp (ChannelOutput (CustomOutput n (Just st)))]
        Just d -> report d >> pure []

resolveChannelName :: EvalContext -> SrcSpan -> [A.Located A.Argument] -> M (Maybe Text)
resolveChannelName ctx sp args = case positionalArgs args of
  [v] | Just n <- nameArg v, Map.member n (phChannels (ctxPlugins ctx)) -> pure (Just n)
  [v] -> unknownName ctx (argText v) (diagnostic "G02090" Error sp ("宣言されていないチャネルです: " <> argText v)) >> pure Nothing
  _ -> err "G02174" sp "@channel にはチャネルの名前を一つ書きます" >> pure Nothing

positionalArgs :: [A.Located A.Argument] -> [A.ArgValue]
positionalArgs args = [value | A.Located _ (A.Positional value) <- args]

{- | Keyword spreads do not supply the channel name, and a literal style
can still be checked when an unrelated argument cannot be evaluated.
-}
checkWrittenChannel :: EvalContext -> SrcSpan -> [A.Located A.Argument] -> M ()
checkWrittenChannel ctx sp args = do
  let positionalSpread (A.Located _ A.SplatPositional {}) = True
      positionalSpread _ = False
      nameIsWritten = case positionalArgs args of
        [value] -> isJust (nameArg value)
        _ -> True
  when (not (any positionalSpread args) && nameIsWritten) (void (resolveChannelName ctx sp args))
  forM_ (keywordAt "style" args >>= nameArg . A.locValue) $ \style ->
    when (style /= "body") (mapM_ report (paragraphStyleDiagnostic ctx sp style))

-- | A block that calls a built-in break, page control, blank line or separator (root ADR 0471).
isBreakCommand :: (Text -> Bool) -> A.Located A.Block -> Bool
isBreakCommand isBuiltin c = maybe False (`elem` ["page-break", "column-break", "no-page-break", "need-lines", "page-lines", "columns", "blank-line", "separator"]) (builtinCommand isBuiltin c)

{- | @printings: one paragraph for each printing of meta.printings, as
@2026年10月16日　初版第1刷発行@; the year in kanji-digits, the other
numbers by the default of [numbers] (docs/adr ADR 0033). Each cause
has its own code and every cause found is reported, in this order:
G02096 for arguments, G02097 for a body, G02076 for a book not in Japanese,
G02098 without printings (docs/adr ADR 0056).
-}
printingsBlock :: EvalContext -> SrcSpan -> [A.Located A.Argument] -> [A.Located A.Block] -> M [Block]
printingsBlock ctx sp args body = case (errors, Map.lookup "printings" (ctxMeta ctx)) of
  ([], Just (VArray ps)) ->
    let defaults = mapMaybe defaultLine ps
        custom = fmap (\pieces -> mapMaybe (customLine pieces) ps) format
     in case ctxBuiltinPrintings ctx of
          Just render -> render sp defaults custom
          Nothing -> pure [block sp (Paragraph Nothing line) | line <- fromMaybe defaults custom]
  _ -> mapM_ report errors >> pure []
  where
    errors =
      catMaybes [blockArgumentDiagnostic sp "printings" args, blockBodyDiagnostic "printings" body]
        <> printingsNameDiagnostics ctx sp
    format = stPrintingsFormat (ctxStyle ctx)
    field h name = case Map.lookup name h of
      Just (VString t) -> t
      Just (VInt n) -> T.pack (show n)
      _ -> ""
    customLine pieces = \case
      VHash row -> Just [txt (renderPrintingTemplate (field row) pieces)]
      _ -> Nothing
    defaultLine = \case
      VHash h
        | Just [e, n, y, m, d] <- traverse (\k -> Map.lookup k h >>= intOf) ["edition", "number", "year", "month", "day"] ->
            Just $
              [num y (Just StyleKanjiDigits), txt "年", num m Nothing, txt "月", num d Nothing, txt "日\x3000"]
                <> (if e == 1 then [txt "初版"] else [txt "第", num e Nothing, txt "版"])
                <> [txt "第", num n Nothing, txt "刷発行"]
      _ -> Nothing
    num n = Number sp (fromInteger n)
    txt = Text sp

-- | The manifest and style conditions are independent of the call arguments.
printingsNameDiagnostics :: EvalContext -> SrcSpan -> [Diagnostic]
printingsNameDiagnostics ctx sp =
  [diagnostic "G02076" Error sp "@printings は日本語の本（language の主の副タグが ja）でだけ使えます" | not japaneseBook, isNothing (stPrintingsFormat (ctxStyle ctx))]
    <> [diagnostic "G02098" Error sp "マニフェストに [[metadata.printings]] がありません" | not printings]
  where
    printings = case Map.lookup "printings" (ctxMeta ctx) of
      Just (VArray (_ : _)) -> True
      _ -> False
    japaneseBook = case Map.lookup "language" (ctxMeta ctx) of
      Just (VString lang) -> T.toLower (T.takeWhile (/= '-') lang) == "ja"
      _ -> False

{- | The message of G02096, an argument to a command that takes none, and of
G02097, a body under a command that cannot have one (docs/adr ADR 0056).
-}
takesNoArguments, takesNoBody :: Text -> Text
takesNoArguments name = "@" <> name <> " は引数を取りません"
takesNoBody name = "@" <> name <> " は本体を持てません"

{- | The structural errors that require neither values of expressions nor
the result of evaluating the body.
-}
builtinBlockCall :: SrcSpan -> Text -> [A.Located A.Argument] -> [A.Located A.Block] -> [Diagnostic]
builtinBlockCall sp name args body = argument <> bodyError
  where
    plain = null (spreadsOf args)
    argument
      | name == "separator" && (not (null body) || plain && isNothing (separatorName args body)) = [separatorDiagnostic sp]
      | not plain = []
      | name == "table" = maybe [] pure (tableCallDiagnostic sp args)
      | name == "listing" && "src" `notElem` map snd (repeatedKeys args) = either pure (const []) (listingPath sp args)
      | name == "lang" && not (null body) = builtinInlineCall sp BLang args 1
      | name == "figure", not (blockAcceptsPositionals name positions) = [figurePathDiagnostic sp]
      | name == "figure",
        positions == 0 = case body of
          [] -> [figurePathDiagnostic sp]
          A.Located _ A.BlockCommand {} : _ -> []
          firstBlock : _ -> [figureDrawingDiagnostic (A.locSpan firstBlock)]
      | name == "frame" && isNothing (frameArguments args) = [frameNameDiagnostic sp]
      | otherwise = maybe [] pure (blockArgumentDiagnostic sp name args)
    bodyError = maybe [] pure (blockBodyDiagnostic name body)
    positions = length [() | A.Located _ (A.Positional _) <- args]

hideCommand :: EvalContext -> SrcSpan -> [A.Located A.Argument] -> [A.Located A.Block] -> M [Block]
hideCommand ctx sp args body
  | any positionalArgument args = invalid
  | Just page <- keywordAt "page" args =
      if not (null body)
        then invalid
        else
          naturalArg ctx "@hide の page" sp page >>= \case
            Right n
              | n > 0,
                n <= fromIntegral (maxBound :: Int),
                Just (Abs x) <- dimension "x",
                Just (Abs y) <- dimension "y",
                Just (Abs w) <- dimension "width",
                Just (Abs h) <- dimension "height",
                x >= 0,
                y >= 0,
                w > 0,
                h > 0 ->
                  pure [block sp (HidePage (fromIntegral n) x y w h)]
            _ -> invalid
  | not (null body),
    isNothing (keywordAt "x" args),
    isNothing (keywordAt "y" args),
    Just h <- dimension "height" >>= positive,
    Just w <- traverse (\arg -> parseDim (argText (A.locValue arg)) >>= positive) (keywordAt "width" args) =
      pure [block sp (HideBlock w h)]
  | otherwise = invalid
  where
    dimension key = keywordAt key args >>= parseDim . argText . A.locValue
    positive (Abs x) | x > 0 = Just (AkiAbs x)
    positive (Zw x) | x > 0 = Just (AkiZw x)
    positive _ = Nothing
    positionalArgument (A.Located _ A.Positional {}) = True
    positionalArgument _ = False
    invalid = err "G02347" sp "@hide には空でない本体と正の height を書くか、本体なしで page、x、y、width、height を絶対座標で書きます" >> pure []

headingNumber :: EvalContext -> SrcSpan -> [A.Located A.Argument] -> M (Maybe Natural)
headingNumber ctx sp args
  | blockAcceptsPositionals "number" (length args),
    [A.Located asp (A.Positional value)] <- args =
      naturalArg ctx "@number の引数" sp (A.Located asp value) >>= \case
        Right n | inInt64 (toInteger n) -> pure (Just n)
        Right _ -> outOfInt64 sp >> pure Nothing
        Left NaturalReported -> pure Nothing
        Left NotANumber -> wrong
  | otherwise = wrong
  where
    wrong = err "G02027" sp "@number には整数を一つ書きます" >> pure Nothing

-- | Check the written name independently of the remaining arguments and body.
blockStyleNameDiagnostic :: Style -> SrcSpan -> Text -> [A.Located A.Argument] -> Maybe Diagnostic
blockStyleNameDiagnostic style sp command args = case command of
  "frame"
    | Just name <- firstPositional >>= frameNameArgument,
      Map.notMember name (stFrames style) ->
        Just (diagnostic "G03289" Error sp ("[frames] にないフレームの名前です: " <> name))
  "separator"
    | Just name <- firstPositional >>= separatorNameArgument,
      name /= "default",
      Map.notMember name (stSeparators style) ->
        Just (diagnostic "G04105" Error sp ("区切りスタイルがありません: " <> name))
  _ -> Nothing
  where
    firstPositional = listToMaybe [value | A.Located _ (A.Positional value) <- args]

blockAcceptsPositionals :: Text -> Int -> Bool
blockAcceptsPositionals name count =
  maybe False (\sig -> acceptsPositionals (signaturePositionals sig) count) (blockSignature name)

blockArgumentDiagnostic :: SrcSpan -> Text -> [A.Located A.Argument] -> Maybe Diagnostic
blockArgumentDiagnostic sp name args
  | name `elem` ["column-break", "printings"],
    not (blockAcceptsPositionals name (length args)) =
      bad (takesNoArguments name)
  | name == "no-page-break",
    not (blockAcceptsPositionals name (length args) && all isPositional args) =
      bad "@no-page-break の引数には行数を一つだけ指定できます"
  | otherwise = Nothing
  where
    bad = Just . diagnostic "G02096" Error sp
    isPositional (A.Located _ a) = case a of A.Positional _ -> True; _ -> False

blockBodyDiagnostic :: Text -> [A.Located A.Block] -> Maybe Diagnostic
blockBodyDiagnostic name (A.Located bsp _ : _)
  | name `elem` ["printings", "page-break", "column-break", "no-page-break", "need-lines", "page-lines", "index", "bibliography", "channel", "table", "listing", "import", "path"],
    Just signature <- blockSignature name,
    not (signatureBody signature) =
      Just (diagnostic "G02097" Error bsp (takesNoBody name))
blockBodyDiagnostic _ _ = Nothing

separatorName :: [A.Located A.Argument] -> [A.Located A.Block] -> Maybe Text
separatorName args body
  | blockAcceptsPositionals "separator" (length args),
    null body,
    [A.Located _ (A.Positional v)] <- args =
      separatorNameArgument v
  | otherwise = Nothing

separatorNameArgument :: A.ArgValue -> Maybe Text
separatorNameArgument value
  | Just name <- writtenSymbolReference value, not (T.null name) = Just name
  | otherwise = Nothing

separatorDiagnostic :: SrcSpan -> Diagnostic
separatorDiagnostic sp = diagnostic "G02158" Error sp "@separator には名前を一つ書き、本体は付けません"

figurePathDiagnostic :: SrcSpan -> Diagnostic
figurePathDiagnostic sp = diagnostic "G02032" Error sp "@figure には画像のパスを一つ書きます"

figureDrawingDiagnostic :: SrcSpan -> Diagnostic
figureDrawingDiagnostic sp = diagnostic "G02032" Error sp "図版の本体の先頭には Layout.Drawing を返す Emet のブロックコマンドを書きます"

frameNameDiagnostic :: SrcSpan -> Diagnostic
frameNameDiagnostic sp = diagnostic "G02255" Error sp "@frame にはフレームの名前と、必要なら内容の変数の名前を書きます"

frameArguments :: [A.Located A.Argument] -> Maybe (Text, Maybe (A.Located A.Expr))
frameArguments args
  | blockAcceptsPositionals "frame" (length args),
    A.Located _ (A.Positional v) : rest <- args,
    Just name <- frameNameArgument v =
      case rest of
        [] -> Just (name, Nothing)
        [content] -> (name,) . Just <$> A.variableReference content
        _ -> Nothing
  | otherwise = Nothing

frameNameArgument :: A.ArgValue -> Maybe Text
frameNameArgument v
  | Just name <- writtenSymbolReference v,
    Just (c, suffix) <- T.uncons name,
    isAsciiLower c && T.all (\x -> isAsciiLower x || isDigit x || x == '-') suffix =
      Just name
  | otherwise = Nothing

{- | A page-break command: the error of its arguments, if any, then G02097
at the first block of its body, if any; the block only if neither
(docs/adr ADR 0060).
-}
breakCommand :: SrcSpan -> Text -> [A.Located A.Block] -> Either (Text, Text) BlockBody -> M [Block]
breakCommand sp name body parsed = do
  either (\(c, m) -> err c sp m) (const (pure ())) parsed
  mapM_ report (blockBodyDiagnostic name body)
  pure [block sp b | null body, Right b <- [parsed]]

-- | Both the source and evaluation read pagination value rules from the signatures.
paginationCommand :: EvalContext -> SrcSpan -> Text -> PaginationArgument -> [A.Located A.Argument] -> [A.Located A.Block] -> M [Block]
paginationCommand ctx sp name rule args body = case rule of
  PageBreakSide sides -> do
    let bad = diagnostic "G02058" Error sp "@page-break の引数は recto か verso です"
        written side = maybe (Left bad) Right (lookup side sides)
        typed (BreakKindChoice side)
          | side == BreakPage || side `elem` map snd sides = Just side
        typed _ = Nothing
    parsed <- case args of
      [] -> pure (Right BreakPage)
      [A.Located asp (A.Positional value)] -> choiceArgument ctx sp (A.Located asp value) written typed
      -- the number of the arguments is another cause (root ADR 0547)
      _ -> pure (Left (diagnostic "G02165" Error sp "@page-break に書く引数の数が違います。recto か verso を一つまで書きます"))
    case parsed of
      Left d -> report d >> mapM_ report (blockBodyDiagnostic name body) >> pure []
      Right side -> breakCommand sp name body (Right (ForcedBreak side))
  NoBreakLineCount -> noPageBreak ctx sp args body
  RequiredLineCount lo hi -> needLines ctx sp name lo hi args body
  SignedLineAdjustment maxDigits -> pageControl sp name maxDigits args body
  BlankLineCount -> blankLine ctx sp args body

-- | @page-lines takes a signed, nonzero integer (docs/adr ADR 0060).
pageControl :: SrcSpan -> Text -> Int -> [A.Located A.Argument] -> [A.Located A.Block] -> M [Block]
pageControl sp name maxDigits args body = breakCommand sp name body . fmap PageControl $ case map A.locValue args of
  [A.Positional v]
    | Just w <- nameArg v,
      Just (s, digits) <- T.uncons w,
      s `elem` ['+', '-'],
      Just n <- count digits,
      n /= 0 ->
        Right (AdjustLines (if s == '-' then negate n else n))
    | otherwise -> Left ("G02099", "@page-lines の引数は +1 や -1 のように符号を付けた 0 でない整数です")
  -- the number of the arguments is another cause (root ADR 0547)
  _ -> Left ("G02165", "@page-lines に書く引数の数が違います。+1 や -1 のような行数を一つだけ書きます")
  where
    -- ASCII digits that fit in an Int
    count w
      | not (T.null w) && T.all isDigit w && T.length w <= maxDigits = Just (read (T.unpack w))
      | otherwise = Nothing

noPageBreak :: EvalContext -> SrcSpan -> [A.Located A.Argument] -> [A.Located A.Block] -> M [Block]
noPageBreak ctx sp args body
  | Just d <- blockArgumentDiagnostic sp "no-page-break" args = report d >> reportBody >> pure []
  | otherwise = case args of
      [] -> finish (Right (PageControl NoBreak))
      [A.Located asp (A.Positional v)] ->
        naturalArg ctx "@no-page-break の引数" sp (A.Located asp v) >>= \case
          Right n | inInt64 (toInteger n) -> finish (Right (PageControl (NoBreakLines n)))
          Right _ -> finish (Left ("G02091", outOfInt64Message))
          Left NotANumber -> finish (Left ("G02156", "@no-page-break の行数には 0 以上の整数を書きます"))
          Left NaturalReported -> reportBody >> pure []
      _ -> pure []
  where
    finish = breakCommand sp "no-page-break" body
    reportBody = mapM_ report (blockBodyDiagnostic "no-page-break" body)

{- | @columns and @columns NAME (root ADR 0717): what follows in a set of
columns of [column-sets], or in the columns of the page. More than one
argument or a body is G02821, a name [column-sets] does not have G03398;
either drops it.
-}
columnsCommand :: EvalContext -> SrcSpan -> [A.Located A.Argument] -> [A.Located A.Block] -> M [Block]
columnsCommand ctx sp args body = case (map A.locValue args, body) of
  ([], []) -> pure [block sp (PageControl (ColumnSwitch Nothing))]
  ([A.Positional v], [])
    | Just name <- nameArg v,
      not (T.null name) ->
        if Map.member name (stColumnSets (ctxStyle ctx))
          then pure [block sp (PageControl (ColumnSwitch (Just name)))]
          else err "G03398" sp ("[column-sets] にない段組みです: " <> name) >> pure []
  _ -> err "G02821" sp "@columns には段組みの名前を一つ書くか何も書かず、本体は付けません" >> pure []

{- | @need-lines N (docs/adr ADR 0030): a natural number of 1 or more and
of at most 9 digits, G02070 otherwise; a negative number or one that is
not an integer is G02103 or G02104 (docs/adr ADR 0102). Not one
positional argument is G02165 (root ADR 0547).
-}
needLines :: EvalContext -> SrcSpan -> Text -> Natural -> Natural -> [A.Located A.Argument] -> [A.Located A.Block] -> M [Block]
needLines ctx sp name lo hi args body = case args of
  [A.Located asp (A.Positional v)] ->
    naturalArg ctx "@need-lines の引数" sp (A.Located asp v) >>= \case
      Right n | lo <= n && n <= hi -> breakCommand sp name body (Right (PageControl (NeedLines (fromIntegral n))))
      Left NaturalReported -> mapM_ report (blockBodyDiagnostic name body) >> pure []
      _ -> usage
  _ -> breakCommand sp name body (Left ("G02165", "@need-lines に書く引数の数が違います。行数を一つだけ書きます"))
  where
    usage = breakCommand sp name body (Left ("G02070", "@need-lines の引数は 1 以上の整数です"))

{- | @blank-line and @blank-line N (docs/adr ADR 0046, ADR 0345): one positional
natural number; zero is kept until adjacent commands are combined. G02091 out of int64; a
negative number or one that is not an integer is G02103 or G02104
(docs/adr ADR 0102). A word is G02092, more than one argument or a
keyword argument G02165, and a body G02097 (root ADR 0547).
-}
blankLine :: EvalContext -> SrcSpan -> [A.Located A.Argument] -> [A.Located A.Block] -> M [Block]
blankLine ctx sp args body =
  blankLineCount ctx sp args body >>= \case
    Just (asp, n) -> do
      modify' (\st -> st {stBlankCounts = Map.insert sp (asp, n) (stBlankCounts st)})
      pure [block sp (BlankLines (if n < 2 ^ (63 :: Int) then fromInteger n else 0))]
    Nothing -> pure []

blankLineCount :: EvalContext -> SrcSpan -> [A.Located A.Argument] -> [A.Located A.Block] -> M (Maybe (SrcSpan, Integer))
blankLineCount ctx sp args body
  | not (null body) = err "G02097" sp "@blank-line は本体を持てません" >> pure Nothing
  | otherwise = countOf
  where
    countOf = case args of
      [] -> pure (Just (sp, 1))
      [A.Located asp (A.Positional v)] ->
        naturalArg ctx "@blank-line の引数" sp (A.Located asp v) >>= \case
          Right n -> pure (Just (asp, toInteger n))
          Left NaturalReported -> pure Nothing
          Left NotANumber -> err "G02092" sp "@blank-line の引数は 0 以上の整数を一つだけ書きます" >> pure Nothing
      _ -> err "G02165" sp "@blank-line に書く引数の数が違います。行数を一つまで書きます" >> pure Nothing

data WrittenBlankUnit
  = WrittenBlank !SrcSpan !SrcSpan !Integer
  | WrittenBoundary
  | UnknownBoundary

{- | Check a run whose written commands determine the necessary parts of
the IR. An uncertain boundary can leave zero lines in a larger run.
-}
writtenBlankLineDiagnostics :: EvalContext -> A.File -> [Diagnostic]
writtenBlankLineDiagnostics ctx file =
  let (_, blocks) = fileHeader (A.fileBlocks file)
   in checkRuns True (concatMap writtenBlock (paragraphBlocks (ctxSource ctx) blocks))
  where
    overrides = fileOverrides (ctxFunctions ctx) (ctxPlugins ctx) file
    initialState = fileState ctx file
    writtenBlock node = case A.locValue node of
      A.Attributed commands target
        | Just members <- traverse writtenCommand commands ->
            concat members <> maybe [] writtenBlock target
      A.Paragraph inlines | any hasText inlines -> [WrittenBoundary]
      -- a paragraph with displayed formulas always puts out a block (root ADR 0783)
      _ | Just _ <- paragraphPartsWritten node -> [WrittenBoundary]
      A.Heading {} -> [WrittenBoundary]
      A.Separator {} -> [WrittenBoundary]
      _ -> fromMaybe [UnknownBoundary] (writtenCommand node)
    hasText (A.Located _ (A.Text t)) = T.any (not . isSpace) t
    hasText _ = False
    writtenCommand (A.Located sp (A.BlockCommand (A.Located nsp name) args _ []))
      | callsBuiltin overrides BlockSpace name (spanStart nsp),
        Map.notMember name (phBlocks (ctxPlugins ctx)) =
          case name of
            "blank-line" -> Just [if all literal args then writtenCount sp args else UnknownBoundary]
            "no-page-break" -> Just []
            "need-lines" -> Just []
            "page-lines" -> Just []
            "columns" -> Just []
            _ -> Nothing
    writtenCommand _ = Nothing
    literal (A.Located _ (A.Positional v)) = isJust (nameArg v)
    literal _ = False
    writtenCount sp args = case evalState (blankLineCount ctx sp args []) initialState of
      Just (asp, n) -> WrittenBlank sp asp n
      Nothing -> UnknownBoundary
    checkRuns leftKnown units =
      let (run, rest) = span isWrittenBlank units
          positives = [sp | WrittenBlank sp _ n <- run, n > 0]
          counts = [(asp, n) | WrittenBlank _ asp n <- run]
          overflow
            | leftKnown = blankLineOverflow counts
            | otherwise = listToMaybe [asp | (asp, n) <- counts, not (inInt64 n)]
          rightKnown = case rest of
            UnknownBoundary : _ -> False
            _ -> True
          findings = case run of
            WrittenBlank sp _ _ : _ | leftKnown, rightKnown, null positives -> [zeroBlankLineInfo sp]
            _ -> map blankLineNotice (drop 1 positives)
       in findings <> [outOfInt64Diagnostic asp | Just asp <- [overflow]] <> case rest of
            [] -> []
            boundary : more -> checkRuns (known boundary) more
    isWrittenBlank WrittenBlank {} = True
    isWrittenBlank _ = False
    known WrittenBoundary = True
    known _ = False

blankLineNotice :: SrcSpan -> Diagnostic
blankLineNotice sp = notice "G02094" sp "続けて書いた @blank-line は @blank-line <N> にまとめて書けます"

zeroBlankLineInfo :: SrcSpan -> Diagnostic
zeroBlankLineInfo sp = infoDiagnostic "G02254" sp "行アキは 0 行です"

{- | A run of @blank-line commands becomes one IR block (Golem ADR 0345,
root ADR 0740). Shares 'stackRole' with 'conflictingBreaks' and
"Golem.Assemble" (G04009, G04010, G04011): 'RoleSoftControl' keeps its
order without dividing the run, while 'RoleHardBreak' and 'RoleBarrier'
end the run.
-}
collapseBlankLines :: Map.Map SrcSpan (SrcSpan, Integer) -> [Block] -> ([Block], [Diagnostic])
collapseBlankLines counts = go
  where
    go [] = ([], [])
    go bs = case span inRun bs of
      ([], b : rest) ->
        let (own, ownDiags) = tocBody b
            (out, ds) = go rest
         in (own <> out, ownDiags <> ds)
      (run, rest) ->
        let (out, ds) = collapseRun run
            (following, later) = go rest
         in (out <> following, ds <> later)

    -- the body of @toc is set at the top of the document (root ADR 0850)
    tocBody b = case blockBody b of
      TocBlock depth held ->
        let (held', ds) = go (NonEmpty.toList held)
         in ([b {blockBody = TocBlock depth left} | Just left <- [NonEmpty.nonEmpty held']], ds)
      _ -> ([b], [])

    inRun b = case stackRole (blockBody b) of
      RoleSoftControl -> True
      RoleVerticalGap -> True
      RoleHardBreak -> False
      RoleBarrier -> False

    collapseRun run =
      let blanks = [(b, n) | b <- run, BlankLines n <- [blockBody b]]
          values = [(b, maybe (toInteger n) snd (Map.lookup (blockSpan b) counts)) | (b, n) <- blanks]
          positives = [b | (b, n) <- values, n > 0]
          total = sum [n | (_, n) <- values]
          over = blankLineOverflow values
          notices =
            map (blankLineNotice . blockSpan) (drop 1 positives)
          infoDiags = case (blanks, positives) of
            ((b, _) : _, []) -> [zeroBlankLineInfo (blockSpan b)]
            _ -> []
          errorDiags = case over of
            Just b -> [outOfInt64Diagnostic (maybe (blockSpan b) fst (Map.lookup (blockSpan b) counts))]
            Nothing -> []
          output = case (over, positives) of
            (Just _, _) -> filter (not . isBlank) run
            (Nothing, []) -> filter (not . isBlank) run
            (Nothing, first : _) -> mapMaybe (combine first (fromInteger total)) run
       in (output, infoDiags <> notices <> errorDiags)

    isBlank b = case blockBody b of
      BlankLines _ -> True
      _ -> False
    combine first total b = case blockBody b of
      BlankLines _
        | blockSpan b == blockSpan first -> Just b {blockBody = BlankLines total}
        | otherwise -> Nothing
      _ -> Just b

-- | G02010: a @toc whose body has no block (root ADR 0850).
tocWithoutBlocks :: SrcSpan -> M ()
tocWithoutBlocks sp = err "G02010" sp "@toc の本体にブロックがありません"

-- | The first line that makes a run too large for the IR.
blankLineOverflow :: [(a, Integer)] -> Maybe a
blankLineOverflow = go 0
  where
    go _ [] = Nothing
    go n ((value, count) : rest)
      | not (inInt64 (n + count)) = Just value
      | otherwise = go (n + count) rest

{- | G02072: a no-break next to a page or column break on the same boundary
run (docs/adr ADR 0030, root ADR 0740). Shares 'stackRole' with
'collapseBlankLines' and "Golem.Assemble" (G04009, G04010, G04011), so
'RoleSoftControl' and 'RoleVerticalGap' do not break the boundary while
'RoleBarrier' (including 'Separator') does.
-}
conflictingBreaks :: [Block] -> [Diagnostic]
conflictingBreaks written =
  [ diagnostic "G02072" Error sp ("@no-page-break と " <> breakName k <> " が同じ位置にあります")
  | (i, Block sp _ _ (PageControl control)) <- zip [0 :: Int ..] bs,
    keepsPageBreak control,
    side <- [reverse (take i bs), drop (i + 1) bs],
    Block _ _ _ (ForcedBreak k) : _ <- [dropWhile soft side]
  ]
  where
    -- the PDF sets the body of @toc in its place (root ADR 0850)
    bs = withTocBodies written
    soft b = case stackRole (blockBody b) of
      RoleSoftControl -> True
      RoleVerticalGap -> True
      RoleHardBreak -> False
      RoleBarrier -> False
    breakName = \case
      BreakColumn -> "@column-break"
      _ -> "@page-break"

{- | The body form of @lang (docs/adr ADR 0187): each block at the top of
the body takes the language, unless it has one of its own; no block wraps
them. A forced break, a page control, blank lines and a separator of the
body stay where they are, without a language; 'nestedBreaks' reports them
if that is not the top of the document (root ADR 0462).
-}
langBody :: EvalContext -> SrcSpan -> [A.Located A.Argument] -> [A.Located A.Block] -> M [Block]
langBody ctx = langBodyWith ctx (evalBlocks ctx)

-- | The body form of @lang, its blocks evaluated by the function given (the body of @style passes its paragraph style, root ADR 0460).
langBodyWith :: EvalContext -> ([A.Located A.Block] -> M [Block]) -> SrcSpan -> [A.Located A.Argument] -> [A.Located A.Block] -> M [Block]
langBodyWith ctx evalBody sp args body = do
  tag <- langTag sp args
  -- the language of the body is that of the [q] inside it (root ADR 0631)
  let evaluate requested = bodyValues body (withSpanLanguage requested (evalBody body)) $ \bs ->
        pure [if isBreakBlock (blockBody b) then b else withLang requested b | b <- bs]
  maybe (evaluate tag) (\runBody -> runBody sp tag evaluate) (ctxBuiltinBody ctx)

-- | A forced break, a page control, blank lines or a separator: a point between the blocks, not a block of text.
isBreakBlock :: BlockBody -> Bool
isBreakBlock = \case
  ForcedBreak _ -> True
  PageControl _ -> True
  BlankLines _ -> True
  Separator _ -> True
  _ -> False

-- | A block with a language, unless it has one of its own (docs/adr ADR 0187).
withLang :: Maybe Text -> Block -> Block
withLang l b = b {blockLang = blockLang b <|> l}

{- | Forced breaks below the top of the document are dropped with G02059
(docs/adr ADR 0017), the controls of page breaks with G02071 (docs/adr ADR
0030), and blank lines with G02093 (docs/adr ADR 0046).
-}
nestedBreaks :: [Block] -> ([Block], [Diagnostic])
nestedBreaks bs = let (ds, bs') = concat <$> traverse top bs in (bs', ds)
  where
    top b
      | isBreakBlock (blockBody b) = ([], [b])
      -- the body of @toc is set at the top (root ADR 0850)
      | TocBlock depth held <- blockBody b = withTocBody b depth <$> traverse top (NonEmpty.toList held)
      | otherwise = belowTop b

-- | A table of contents with what is left of its body, none without a block (root ADR 0850).
withTocBody :: Block -> Int -> [[Block]] -> [Block]
withTocBody b depth held = [b {blockBody = TocBlock depth left} | Just left <- [NonEmpty.nonEmpty (concat held)]]

-- | The diagnostics and what is left of a block below the top of the document ('nestedBreaks').
belowTop :: Block -> ([Diagnostic], [Block])
belowTop = inner
  where
    inner :: Block -> ([Diagnostic], [Block])
    inner b@(Block sp lbl lang body) = case body of
      ForcedBreak _ -> ([diagnostic "G02059" Error sp "@page-break と @column-break は文書の最上位にだけ置けます"], [])
      PageControl (ColumnSwitch _) -> ([diagnostic "G02071" Error sp "@columns は文書の最上位にだけ置けます"], [])
      PageControl _ -> ([diagnostic "G02071" Error sp "@no-page-break、@need-lines、@page-lines は文書の最上位にだけ置けます"], [])
      BlankLines _ -> ([diagnostic "G02093" Error sp "@blank-line は文書の最上位にだけ置けます"], [])
      Separator _ -> ([diagnostic "G02159" Error sp "区切りは文書の最上位にだけ置けます"], [])
      BulletList items -> rebuild BulletList <$> traverse item items
      OrderedList items -> rebuild OrderedList <$> traverse item items
      DefList gs -> rebuild DefList <$> traverse (\(DefGroup ts ds) -> DefGroup ts <$> traverse nested ds) gs
      FigureBlock f -> rebuild (\c -> FigureBlock f {figCaption = c}) <$> nested (figCaption f)
      FrameBlock name bs' -> rebuild (FrameBlock name) <$> nested bs'
      QuoteBlock bs' -> rebuild QuoteBlock <$> nested bs'
      TocBlock depth held -> withTocBody b depth <$> traverse inner (NonEmpty.toList held)
      _ -> ([], [b])
      where
        rebuild f x = [Block sp lbl lang (f x)]
    item (ListItem n bs') = ListItem n <$> nested bs'
    nested bs' = concat <$> traverse inner bs'

applyAttr :: EvalContext -> (Maybe Text, BlockBody) -> A.Located A.Block -> M (Maybe Text, BlockBody)
applyAttr ctx (label, body) (A.Located sp cmd) = case cmd of
  A.BlockCommand (A.Located _ name) args _ _ -> case (name, body) of
    ("label", _) -> case map A.locValue args of
      [A.Positional v] | Just l <- nameArg v, validLabel l -> pure (Just l, body)
      _ -> report (labelDefinitionDiagnostic sp) >> pure (label, body)
    -- the short title: the rest of the line, inlines included, as the text of @caption (docs/markup.md)
    ("toc-title", Heading l a is) -> do
      t <- evalInlines ctx True (A.captionInlines args)
      pure (label, Heading l a {haTocTitle = Just t} is)
    ("number", Heading l a is) -> withNumber $ \n -> Heading l a {haNumber = Just n} is
    ("number", OrderedList (ListItem _ bs : rest)) -> withNumber $ \n -> OrderedList (ListItem (Just n) bs : rest)
    ("nonumber", Heading l a is) -> pure (label, Heading l a {haNoNumber = True} is)
    -- a figure and a code block without a number (docs/adr/0200); G02134 is decided after every attribute
    ("nonumber", FigureBlock f) -> pure (label, FigureBlock f {figNoNumber = True})
    ("nonumber", CodeBlock c) -> pure (label, CodeBlock c {codeNoNumber = True})
    ("nonumber", TableBlock t) -> pure (label, TableBlock t {tableNoNumber = True})
    ("notoc", Heading l a is) -> pure (label, Heading l a {haNoToc = True} is)
    -- the style of a paragraph is applied when the paragraph is evaluated
    ("style", Paragraph {}) -> pure (label, body)
    ("column-widths", TableBlock t) -> (\ws -> (label, TableBlock t {tableWidths = ws})) <$> columnWidths sp (length (tableHeader t)) args
    -- the language goes to any block, after the other attributes (docs/adr ADR 0187)
    ("lang", _) -> pure (label, body)
    -- the caption of a code block: the rest of the line, inlines included (golem-driver ADR 0023)
    ("caption", CodeBlock c)
      | null args -> err "G02170" sp "@caption には本文を書きます" >> pure (label, body)
      | otherwise -> do
          is <- evalInlines ctx False (A.captionInlines args)
          pure (label, CodeBlock c {codeCaption = Just is})
    -- the caption of a table, as that of a code block (docs/adr/0262)
    ("caption", TableBlock t)
      | null args -> err "G02170" sp "@caption には本文を書きます" >> pure (label, body)
      | otherwise -> do
          is <- evalInlines ctx False (A.captionInlines args)
          pure (label, TableBlock t {tableCaption = Just is})
    ("caption", FigureBlock f)
      | null args -> err "G02170" sp "@caption には本文を書きます" >> pure (label, body)
      | otherwise -> do
          is <- evalInlines ctx False (A.captionInlines args)
          pure (label, FigureBlock f {figCaption = [Block sp Nothing Nothing (Paragraph Nothing is)]})
    _ -> err "G02013" sp ("@" <> name <> " はこのブロックには付けられません") >> pure (label, body)
    where
      withNumber f = do
        n <- headingNumber ctx sp args
        pure (label, maybe body f n)
  _ -> pure (label, body)

-- | The name of a table style when its arguments are one name (root ADR 0542).
oneTableStyle :: [A.Located A.Argument] -> Maybe Text
oneTableStyle = \case
  [A.Located _ (A.Positional v)] -> writtenSymbolReference v
  _ -> Nothing

{- | The widths of @column-widths for a table of @n@ columns (docs/adr/0262):
auto, a length or a percentage each; G02135 at each value that is none of
them, G02177 at a width of 0, G02116 at a value written as an expression
or a command (root ADR 0547), G02136 when there are neither one nor @n@
values, and no widths (every column auto) after any.
-}
columnWidths :: SrcSpan -> Int -> [A.Located A.Argument] -> M [ColumnWidth]
columnWidths sp n args = do
  read' <- mapM one args
  case sequence read' of
    Nothing -> pure []
    Just ws
      | [w] <- ws -> pure (replicate n w)
      | length ws == n, n > 0 -> pure ws
      | otherwise -> err "G02136" sp ("@column-widths の値の数が表の列の数と違います。値を一つか列の数（" <> tshow n <> "）だけ書きます") >> pure []
  where
    one (A.Located asp a) =
      either (\d -> report d >> pure Nothing) (pure . Just) $ case a of
        A.Positional value | Just t <- nameArg value -> columnWidthArg asp t
        A.Positional _ -> Left (diagnostic "G02116" Error asp "@column-widths の値は語か文字列で書きます")
        _ -> columnWidthArg asp "[= ...]"

columnWidthArg :: SrcSpan -> Text -> Either Diagnostic ColumnWidth
columnWidthArg sp t = case columnWidthOf t of
  Just w -> Right w
  Nothing
    | isJust (readFigureWidth t) -> Left (zeroWidthDiagnostic sp ("@column-widths の幅は 0 より大きくします: " <> t))
    | otherwise -> Left (diagnostic "G02135" Error sp ("@column-widths の値が読めません。auto、寸法（10zw、30mm など）、割合（50% など）で書きます: " <> t))

-- | G02177: a width of a figure or a column that is 0 (root ADR 0547).
zeroWidthDiagnostic :: SrcSpan -> Text -> Diagnostic
zeroWidthDiagnostic = diagnostic "G02177" Error

-- | A width of a column as written: auto, or a width as that of a figure (docs/adr/0190, docs/adr/0262).
columnWidthOf :: Text -> Maybe ColumnWidth
columnWidthOf t
  | T.strip t == "auto" = Just ColumnAuto
  | otherwise =
      flip fmap (parseFigureWidth t) $ \case
        WidthLength x -> ColumnAbs x
        WidthZw q -> ColumnZw q
        WidthPercent q -> ColumnPercent q

{- | The two kinds of notes written by name: the notes (docs/adr/0263) and
the endnotes (root ADR 0412), each with names of its own.
-}
data NoteKind = FootKind | EndKind
  deriving stock (Eq)

-- | The name of the command of a kind of notes.
kindCommand :: NoteKind -> Text
kindCommand = \case
  FootKind -> "note"
  EndKind -> "endnote"

-- | The definitions of a kind of notes so far.
kindDefs :: NoteKind -> St -> [(Text, SrcSpan, [Block])]
kindDefs = \case
  FootKind -> stNoteDefs
  EndKind -> stEndnoteDefs

{- | @note name with its body (docs/adr/0263): the body evaluated here,
its paragraphs the body of the note; G02142 for no name or two, G02116
for one written as an expression, G02178 for one of characters it does not
take (root ADR 0547),
G02140 for a name already defined (the first wins), G02141 at each block
of the body that is not a paragraph, which is dropped, G02143 for no body,
G02013 for @style on a paragraph of the body, whose style is dropped.
It puts out nothing where it is.
-}
noteDefinition :: EvalContext -> NoteKind -> SrcSpan -> [A.Located A.Argument] -> [A.Located A.Block] -> M [Block]
noteDefinition ctx kind sp args body = case args of
  [A.Located _ (A.Positional v)]
    | Just name <- nameArg v,
      validLabel name -> do
        maybe (register name) (\runNote -> runNote sp (register name)) (ctxBuiltinNote ctx)
        pure []
  _ -> report (noteNameArgumentDiagnostic sp args) >> pure []
  where
    register name = do
      defined <- gets (any (\(n, _, _) -> n == name) . kindDefs kind)
      when defined $ err "G02140" sp ("同じ名前の注の本文を二度書いています: " <> name)
      when (null body) $ err "G02143" sp ("@" <> kindCommand kind <> " に本文がありません: " <> name)
      let paragraphs = concat <$> mapM (paragraphsOnly ctx ("G02141", "注の本文には段落だけを書けます") "@style は注の本文には付けられません") body
      withBodyValues () body paragraphs $ \bs ->
        unless defined $ modify' $ \s -> case kind of
          FootKind -> s {stNoteDefs = stNoteDefs s <> [(name, sp, bs)]}
          EndKind -> s {stEndnoteDefs = stEndnoteDefs s <> [(name, sp, bs)]}

{- | The body of a block that holds paragraphs only (@note, @endnote,
@frame): the code given at each block of the body that is not a
paragraph, and at each break, page control, blank line and separator of a
group, which are dropped (root ADR 0462); G02013 for @style on a
paragraph of the body, whose style is dropped.
-}
paragraphsOnly :: EvalContext -> (Text, Text) -> Text -> A.Located A.Block -> M [Block]
paragraphsOnly ctx (code, message) styleMessage lb0 = builtinBlockAt ctx >>= \isBuiltin -> inBody isBuiltin lb0
  where
    inBody isBuiltin lb@(A.Located bsp b) =
      let isStyleCommand' = isStyleCommand isBuiltin
       in case b of
            A.Attributed cmds t | (breaks@(_ : _), rest) <- partition (isBreakCommand isBuiltin) cmds -> do
              mapM_ (\(A.Located csp _) -> err code csp message) breaks
              if null rest then maybe (pure []) (inBody isBuiltin) t else inBody isBuiltin (A.Located bsp (A.Attributed rest t))
            A.Paragraph _ -> unstyled <$> evalBlock ctx lb
            A.Attributed cmds t@(Just (A.Located _ (A.Paragraph _))) | any isStyleCommand' cmds -> do
              mapM_ (\(A.Located csp _) -> err "G02013" csp styleMessage) (filter isStyleCommand' cmds)
              unstyled <$> evalBlock ctx (A.Located bsp (A.Attributed (filter (not . isStyleCommand') cmds) t))
            A.Attributed _ (Just (A.Located _ (A.Paragraph _))) -> unstyled <$> evalBlock ctx lb
            -- the body form of the built-in @style: G02013, its paragraphs without the style, its other blocks the code given
            A.BlockCommand _ _ _ inner | isStyleCommand' lb -> do
              err "G02013" bsp styleMessage
              concat <$> mapM (inBody isBuiltin . joined) inner
            A.ErrorBlock -> pure []
            _ -> err code bsp message >> pure []
    joined = \case
      A.Located psp (A.Paragraph is) -> A.Located psp (A.Paragraph (joinSoftBreaks is))
      other -> other
    -- a paragraph with a style (a body form of @style) loses it
    unstyled = concatMap $ \case
      Block bsp l lang (Paragraph _ is) -> [Block bsp l lang (Paragraph Nothing is)]
      _ -> []

{- | @frame NAME and its paragraphs or its figure (root ADR 0438, root ADR
0527): a frame of style.toml that takes no room in the flow. The name is
one word of the letters of a style name (G02255); the body holds
paragraphs, without @style (G02013), as the body of a @note, or one figure
('figureInFrame'). Any other block is G02256 and dropped, and not counted
below. A figure with a paragraph is G02329 once at the @frame, a figure
after the first G02330 at each, and either leaves the frame out. Whether
[frames] has the name is checked once the style is known (G03289).
-}
frameBlock :: EvalContext -> SrcSpan -> [A.Located A.Argument] -> [A.Located A.Block] -> M [Block]
frameBlock ctx sp args body = case frameArguments args of
  Just (name, Nothing) ->
    frameContent ctx sp pure body >>= \case
      Nothing -> pure []
      Just bs -> pure [block sp (FrameBlock name bs)]
  Just (name, Just ref) -> do
    unless (null body) $ err "G02337" sp "内容の変数を渡した @frame に本体は付けられません"
    case ctxBuiltinFrameValue ctx of
      Just render -> render sp name (lookupContent ref)
      Nothing -> maybe [] (pure . block sp . FrameBlock name) <$> lookupContent ref
  Nothing -> report (frameNameDiagnostic sp) >> pure []
  where
    lookupContent ref = do
      noteRefs ref
      en <- env
      case evalExpr en ref of
        Left d -> report d >> pure Nothing
        Right (VContent contents) ->
          pure $ Just $ case contents of
            ContentParagraphs paragraphs -> NonEmpty.toList paragraphs
            ContentFigure figure' -> [block (A.locSpan ref) (FigureBlock figure')]
        Right _ -> err "G02338" (A.locSpan ref) "@frame の二つ目の引数には内容の変数の名前を書きます" >> pure Nothing

-- | The paragraph or figure body shared by the two built-in commands.
frameContent :: EvalContext -> SrcSpan -> (Block -> M Block) -> [A.Located A.Block] -> M (Maybe [Block])
frameContent ctx sp paragraph body = do
  isBuiltin <- builtinBlockAt ctx
  let isFigure lb = builtinCommand isBuiltin lb == Just "figure"
      figures = filter isFigure body
      one lb
        | isFigure lb = figureInFrame ctx lb
        | otherwise = paragraphsOnly ctx ("G02256", "中身には段落か図版一つだけを書けます") "@style は中身の段落には付けられません" lb >>= mapM paragraph
  withBodyValues Nothing body (concat <$> mapM one body) $ \bs -> do
    let paragraphs = [() | Block _ _ _ (Paragraph _ _) <- bs]
        mixed = not (null figures) && not (null paragraphs)
    when mixed $ err "G02329" sp "中身には、図版と段落を混ぜられません。文字か画像のどちらか一方を書きます"
    mapM_ (\(A.Located fsp _) -> err "G02330" fsp "中身に書ける図版は一つだけです") (drop 1 figures)
    pure (if mixed || length figures > 1 then Nothing else Just bs)

-- | Evaluate reusable content at its declaration, without allocating note numbers.
contentValue :: EvalContext -> SrcSpan -> [A.Located A.Block] -> M (Maybe Value)
contentValue _ sp [] = err "G02336" sp "内容の変数を宣言する @set には本体を書きます" >> pure Nothing
contentValue ctx sp body = do
  before <- get
  content <- frameContent ctx sp stripMarks body
  modify' $ \s ->
    s
      { stNote = stNote before,
        stSidenote = stSidenote before,
        stEndnote = stEndnote before,
        stNoteRefs = stNoteRefs before,
        stEndnoteRefs = stEndnoteRefs before
      }
  case content of
    Just [Block _ _ _ (FigureBlock f)] -> pure (Just (VContent (ContentFigure f)))
    Just bs -> pure (VContent . ContentParagraphs <$> NonEmpty.nonEmpty bs)
    Nothing -> pure Nothing
  where
    stripMarks b@Block {blockBody = Paragraph st is} = do
      when (isJust (blockLabel b)) $ mark (blockSpan b)
      is' <- clean is
      pure b {blockLabel = Nothing, blockBody = Paragraph st is'}
    stripMarks b = pure b
    mark at = err "G02335" at "内容の変数の段落にはラベル、注の印、索引の印を付けられません"

    clean =
      fmap concat
        . mapM
          ( \case
              Note at _ _ _ -> mark at >> pure []
              Sidenote at _ _ _ -> mark at >> pure []
              Endnote at _ _ _ -> mark at >> pure []
              IndexMark at _ -> mark at >> pure []
              Kenten at sh xs -> pure . Kenten at sh <$> clean xs
              Color at c xs -> pure . Color at c <$> clean xs
              CharStyle at c xs -> pure . CharStyle at c <$> clean xs
              OpenTypeFeatures at features fallback xs -> pure . OpenTypeFeatures at features fallback <$> clean xs
              FontAxes at instanceName axes xs -> pure . FontAxes at instanceName axes <$> clean xs
              FontFallback at roles xs -> pure . FontFallback at roles <$> clean xs
              Outlined at xs -> pure . Outlined at <$> clean xs
              Link at u xs -> pure . Link at u <$> clean xs
              Lang at l xs -> pure . Lang at l <$> clean xs
              Distribute at w xs -> pure . Distribute at w <$> clean xs
              Boxed at w xs -> pure . Boxed at w <$> clean xs
              other -> pure [other]
          )

{- | A figure in the body of a @frame (root ADR 0527): a figure as any
other, its file, alt, web and page checked as those of a figure, but with
no caption (G02331, once) and none of the arguments that place a figure
(G02332 at each, which is left out). It takes no figure number, as the
numbering does not go into frames.
-}
figureInFrame :: EvalContext -> A.Located A.Block -> M [Block]
figureInFrame ctx = \case
  A.Located fsp (A.BlockCommand _ fargs _ caption) -> do
    case caption of
      A.Located csp _ : _ -> err "G02331" csp "フレームの中の図版には、キャプションを付けられません"
      [] -> pure ()
    prepareFigure fargs >>= \case
      Nothing -> pure []
      Just args -> do
        mapM_ (\(A.Located asp a) -> err "G02332" asp ("フレームの中の図版には、配置の引数を書けません: " <> placementKey a)) (filter framePlacementArgument args)
        figure ctx fsp (filter (not . framePlacementArgument) args) []
  _ -> pure []
  where
    -- Keep all placement arguments for G02332, even repeated ones.
    prepareFigure args = case blockSignature "figure" of
      Nothing -> pure (Just args)
      Just signature -> fmap (knownBuiltinArguments signature) <$> expandBuiltinArgs "@figure" signature args
    placementKey = \case
      A.Keyword (A.Located _ k) _ -> k
      _ -> ""

framePlacementArgument :: A.Located A.Argument -> Bool
framePlacementArgument = \case
  A.Located _ (A.Keyword (A.Located _ k) _) -> k `elem` framePlacementKeys
  _ -> False

-- | The arguments of a figure that place it and its caption, which a figure in a frame cannot have (root ADR 0527).
framePlacementKeys :: [Text]
framePlacementKeys = ["width", "wrap", "rotate", "outline", "split", "spread", "extent", "caption-position", "caption-align", "caption-gap"]

{- | @path d=... unit=... x-from=... fill=... (root ADR 0525 and 0576): a path of the
manuscript, which takes no room in the flow. Its coordinates go to the
table of the shapes of the file under the next number, and the semantic
IR keeps that number alone. No d is G02323 and an argument but d, unit, x-from
and fill G02324 for each, which is left out; the checks of the values
and of the line style are those of 'checkPath'. A path that is not put
gives no block.
-}
pathCommand :: EvalContext -> SrcSpan -> SrcSpan -> PathStyle -> [A.Located A.Argument] -> M [Block]
pathCommand ctx sp styleSp lineStyle args = do
  let known = ["d", "unit", "x-from", "fill"]
      value k = listToMaybe [(asp, v) | A.Located asp (A.Keyword (A.Located _ k') v) <- args, k' == k]
  forM_ args $ \case
    A.Located _ (A.Keyword (A.Located _ k) _) | k `elem` known -> pure ()
    A.Located asp _ -> err "G02324" asp "@path に書ける引数は d、unit、x-from、fill です"
  let site k = maybe sp fst (value k)
      text k = fmap (\(_, v) -> fromMaybe "" (nameArg v)) (value k)
      sites = PathSites sp (site "d") (site "unit") (site "x-from") styleSp (site "fill")
      style = ctxStyle ctx
      scoped = style {stGradients = Map.union (lsGradients (ctxLocalStyles ctx)) (stGradients style)}
  case value "d" of
    Nothing -> err "G02323" sp "@path には d でパスのデータを書きます" >> pure []
    Just _ -> do
      fill <- traverse (uncurry pathFill) (value "fill")
      let (ds, row) = checkPath scoped sites (text "d") (text "unit") (text "x-from") fill lineStyle
      mapM_ report ds
      case row of
        Nothing -> pure []
        Just r -> do
          n <- gets ((+ 1) . Map.size . stPaths)
          modify' (\s -> s {stPaths = Map.insert n r (stPaths s)})
          pure [block sp (PathBlock (PathNumber n))]
  where
    pathFill asp arg
      | Just syntax <- nameArg arg =
          pure (maybe (Left (diagnostic "G02326" Error asp "@path の fill は gradient:<名前> と書きます")) Right (gradientRef syntax))
      | otherwise =
          fmap (>>= gradientName) (plainArgValue ctx sp (A.Located asp arg))
      where
        gradientName (VChoice (GradientFillChoice name)) = Right name
        gradientName _ = Left (diagnostic "G02326" Error asp "@path の fill には PathFill.Gradient を指定します")

{- | The paths a plugin or Emet declared in what a command put out (root
ADR 0525): checked as @path at the span of their block, the call or the
request, each that passes numbered after the paths of the file so far;
one that does not pass is left out.
-}
takePaths :: EvalContext -> [Block] -> M [Block]
takePaths ctx bs = do
  used <- gets (Map.size . stPaths)
  let style = ctxStyle ctx
      scoped = style {stGradients = Map.union (lsGradients (ctxLocalStyles ctx)) (stGradients style)}
      (ds, rows, bs') = takeDeclared scoped used bs
  mapM_ report ds
  modify' (\s -> s {stPaths = Map.union (stPaths s) rows})
  pure bs'

{- | The notes written by name take the bodies of their @note
(docs/adr/0263): G02137 for a name no @note of the file defines, G02139
for a second [note] of the same name, which puts out nothing, as one of
a body left without a paragraph does; G02138 for a @note no [note]
names.
-}
namedNotes :: NoteKind -> [(SrcSpan, Text)] -> [(Text, SrcSpan, [Block])] -> [Block] -> ([Block], [Diagnostic])
namedNotes kind refs defs bs
  | null refs && null defs = (bs, [])
  | otherwise = (mapBlockInlines fill bs, refDiags <> unused)
  where
    bodies = Map.fromList [(n, body) | (n, _, body) <- defs]
    firsts = Map.fromListWith (\_ a -> a) [(n, sp) | (sp, n) <- refs]
    refDiags =
      concat
        [ case Map.lookup n bodies of
            Nothing -> [diagnostic "G02137" Error sp ("定義されていない注の名前です: " <> n)]
            Just _
              | Map.lookup n firsts /= Just sp -> [diagnostic "G02139" Error sp ("一つの注の本文を二つ以上の [" <> kindCommand kind <> "] が指しています: " <> n)]
              | otherwise -> []
        | (sp, n) <- refs
        ]
    unused = [diagnostic "G02138" Error sp ("使われない注の本文です: " <> n) | (n, sp, _) <- defs, Map.notMember n firsts]
    names = Map.fromList refs
    fill = \case
      Note sp k lbl []
        | kind == FootKind,
          Just n <- Map.lookup sp names ->
            case Map.lookup n bodies of
              Just body@(_ : _) | Map.lookup n firsts == Just sp -> [Note sp k lbl body]
              _ -> []
      -- an endnote written by name (root ADR 0412)
      Endnote sp k lbl []
        | kind == EndKind,
          Just n <- Map.lookup sp names ->
            case Map.lookup n bodies of
              Just body@(_ : _) | Map.lookup n firsts == Just sp -> [Endnote sp k lbl body]
              _ -> []
      other -> [other]

{- | Blocks with each inline at any depth replaced by what a function
gives for it, inside lists, definition lists, tables, captions and the
containers of inlines (docs/adr/0263).
-}
mapBlockInlines :: (Inline -> [Inline]) -> [Block] -> [Block]
mapBlockInlines f = map blk
  where
    blk b = b {blockBody = body (blockBody b)}
    body = \case
      Paragraph st is -> Paragraph st (inls is)
      Heading l a is -> Heading l a {haTocTitle = inls <$> haTocTitle a} (inls is)
      BulletList items -> BulletList [i {itemBlocks = map blk (itemBlocks i)} | i <- items]
      OrderedList items -> OrderedList [i {itemBlocks = map blk (itemBlocks i)} | i <- items]
      DefList gs -> DefList [DefGroup (map inls ts) (map (map blk) ds) | DefGroup ts ds <- gs]
      TableBlock t -> TableBlock t {tableCaption = inls <$> tableCaption t, tableHeader = map inls (tableHeader t), tableRows = map (map inls) (tableRows t)}
      CodeBlock c -> CodeBlock c {codeCaption = inls <$> codeCaption c}
      FigureBlock fig -> FigureBlock fig {figCaption = map blk (figCaption fig)}
      FrameBlock name bs -> FrameBlock name (map blk bs)
      QuoteBlock bs -> QuoteBlock (map blk bs)
      TocBlock depth bs -> TocBlock depth (fmap blk bs)
      TheoremBlock st hd is -> TheoremBlock st hd (inls is)
      other -> other
    inls = concatMap (f . inner)
    inner = \case
      Kenten sp sh xs -> Kenten sp sh (inls xs)
      Color sp c xs -> Color sp c (inls xs)
      CharStyle sp c xs -> CharStyle sp c (inls xs)
      OpenTypeFeatures sp features fallback xs -> OpenTypeFeatures sp features fallback (inls xs)
      FontAxes sp instanceName axes xs -> FontAxes sp instanceName axes (inls xs)
      FontFallback sp roles xs -> FontFallback sp roles (inls xs)
      Outlined sp xs -> Outlined sp (inls xs)
      Link sp u xs -> Link sp u (inls xs)
      Lang sp l xs -> Lang sp l (inls xs)
      Resolved sp k l xs -> Resolved sp k l (inls xs)
      Distribute sp w xs -> Distribute sp w (inls xs)
      Boxed sp w xs -> Boxed sp w (inls xs)
      other -> other

{- | The paragraph style of @style: the name, and the keys of its named
arguments over it (root ADR 0467, 'styleKeys'); G02047 and body when it
has not one name. code is the style of code blocks: G02066 and body
(golem-driver ADR 0017).
-}
styleName :: EvalContext -> SrcSpan -> [A.Located A.Argument] -> M (Maybe StyleRef)
styleName ctx sp args = case paragraphStyleArgument args of
  Just name -> use name
  Nothing -> case [A.Located at value | A.Located at (A.Positional value@A.ExprArg {}) <- args] of
    [argument]
      | length (positionalArgs args) == 1,
        null (spreadsOf args) ->
          plainArgValue ctx sp argument >>= \case
            Right (VSymbol name) -> use name
            Left d -> report d >> pure Nothing
            _ -> invalid
    _ -> invalid
  where
    use "code" = err "G02066" sp "code はコードブロックの段落スタイルです。コードは ``` か @listing で書きます" >> pure Nothing
    use name = Just . StyleRef name <$> styleKeys ctx sp name args
    invalid = err "G02161" sp "@style には段落スタイルの名前を一つ書きます" >> pure Nothing

paragraphStyleArgument :: [A.Located A.Argument] -> Maybe Text
paragraphStyleArgument args
  | [v] <- positionalArgs args,
    blockAcceptsPositionals "style" 1,
    null (spreadsOf args) =
      writtenSymbolReference v
  | otherwise = Nothing

paragraphStyleDiagnostic :: EvalContext -> SrcSpan -> Text -> Maybe Diagnostic
paragraphStyleDiagnostic ctx sp name
  | Map.member name (ctxParaStyles ctx) = Nothing
  | otherwise = Just (diagnostic "G02047" Error sp ("定義されていない段落スタイルです: " <> name))

{- | Check a written @style with the namespace of its known target
(root ADR 0573). Blocks produced by a command still use the evaluated checks.
-}
checkWrittenStyle :: EvalContext -> SrcSpan -> [A.Located A.Argument] -> [A.Located A.Block] -> M ()
checkWrittenStyle ctx commandSpan args body = do
  isBuiltin <- builtinBlockAt ctx
  let blocks = paragraphBlocks (ctxSource ctx) body
      targetOf = styleTarget isBuiltin
      sites lb@(A.Located sp b) = case b of
        A.Paragraph _ -> [sp]
        -- once for the paragraph, where its first part is
        _ | Just parts <- paragraphPartsWritten lb -> take 1 (map A.locSpan parts)
        A.BulletList items -> concatMap (concatMap sites) items
        A.OrderedList items -> concatMap (concatMap sites) items
        A.DefList gs -> concat [concatMap sites bs | A.DefGroup _ definitions <- gs, bs <- definitions]
        A.Fenced _ bs -> concatMap sites bs
        A.Quoted bs -> concatMap sites bs
        A.ProseFence bs -> concatMap sites bs
        A.BlockCommand _ _ _ bs | isLangCommand isBuiltin lb -> concatMap sites bs
        A.Attributed commands target
          | not (any startsNewScope commands) -> maybe [] sites target
        _ -> []
      startsNewScope c = builtinCommand isBuiltin c `elem` map Just ["style", "frame", "note", "endnote"]
  case blocks of
    [target] | targetOf target == Just "table" -> mapM_ report (oneTableStyle args >>= tableStyleDiagnostic ctx commandSpan)
    _ | any (isJust . targetOf) blocks -> pure ()
    _ -> forM_ finding $ \d -> mapM_ (\sp -> report d {diagSpan = sp}) (nub (concatMap sites blocks))
  where
    finding = do
      name <- paragraphStyleArgument args
      if name == "code" then Nothing else paragraphStyleDiagnostic ctx commandSpan name

{- | The keys of the named arguments of @style (root ADR 0467): the keys
of a paragraph style that @style-def takes but based-on, each value
checked as @style-def checks it, with its codes. based-on and any other
name is G02288 at its argument; a value that is no word nor string is
G02116; a key written twice, which the reading of the arguments has
reported (G02077), is left out as @style-def leaves it out. A wrong key is
left out and the others take effect. The keys are then checked together
as a definition of the style with them over it; an error there is at the
@style, and leaves every key out.
-}
styleKeys :: EvalContext -> SrcSpan -> Text -> [A.Located A.Argument] -> M (Map Text StyleValue)
styleKeys ctx sp name args = do
  let kws = [(k, ksp, v) | A.Located ksp (A.Keyword (A.Located _ k) v) <- args]
      keys = [k | (k, _, _) <- kws]
      twice k = length (filter (== k) keys) > 1
  read' <- fmap catMaybes . forM kws $ \(k, ksp, v) ->
    if k == "based-on" || k `notElem` paraStyleKeys
      then err "G02288" ksp ("@style の名前付き引数に書けない名前です: " <> k) >> pure Nothing
      else case styleDefValue k v of
        Nothing -> report (notWordDiagnostic ksp) >> pure Nothing
        Just lv
          | twice k -> pure Nothing
          | otherwise -> case localStyleDefWithValues (ctxStyle ctx) ParagraphKind [(k, lv)] of
              Left ms -> mapM_ (\(code, m) -> report (styleDefValueDiagnostic "@style" code ksp m)) ms >> pure Nothing
              Right _ -> pure (Just (k, lv, ()))
  let local = ctxLocalStyles ctx
      before = checkLocalStyles (ctxStyle ctx) local
      -- the style as @style-def paragraph KEY based-on=NAME with the keys defines it, KEY a name no style has
      taken = Map.keysSet (ctxParaStyles ctx)
      key = fromMaybe name (listToMaybe [k | i <- [1 :: Int ..], let k = name <> "-" <> tshow i, Set.notMember k taken])
      wrong = case localStyleDefWithValues (ctxStyle ctx) ParagraphKind [(k, lv) | (k, lv, _) <- read'] of
        Right (Right overrides) ->
          let over = local {lsParaStyles = Map.insert key overrides {psBasedOn = Just name} (lsParaStyles local)}
           in [(code, T.replace key name m) | c@(code, _, m) <- checkLocalStyles (ctxStyle ctx) over, c `notElem` before, code /= "G03100"]
        Right (Left _) -> []
        Left ms -> ms
      keysOf = Map.fromList [(k, styleValue lv) | (k, lv, _) <- read']
  if null read' || Map.notMember name (ctxParaStyles ctx) || null wrong
    then pure keysOf
    else mapM_ (\(code, m) -> err code sp m) wrong >> pure Map.empty
  where
    styleValue = \case
      LocalWord w -> StyleWord w
      LocalString t -> StyleString t

{- | The style of a paragraph of @style (root ADR 0467): body without keys
is Nothing, as before the ADR.
-}
paragraphRef :: StyleRef -> Maybe StyleRef
paragraphRef r = if r == "body" then Nothing else Just r

-- | The keys of a paragraph style as the values @style-def reads (root ADR 0467).
refValues :: StyleRef -> [(Text, LocalValue)]
refValues r = [(k, case v of StyleWord w -> LocalWord w; StyleString t -> LocalString t) | (k, v) <- Map.toAscList (styleRefKeys r)]

-- | The namespace of a known written target of the built-in @style (root ADR 0542).
styleTarget :: (Text -> Bool) -> A.Located A.Block -> Maybe Text
styleTarget isBuiltin target@(A.Located _ node) = case node of
  A.Table {} -> Just "table"
  A.Attributed cmds child ->
    let attribute = maybe False (`elem` attributeCommands) . builtinCommand isBuiltin
     in case child of
          Just next | all attribute cmds -> styleTarget isBuiltin next
          Nothing | end : attrs <- reverse cmds, all attribute attrs -> styleTarget isBuiltin end
          _ -> Nothing
  _ -> case builtinCommand isBuiltin target of
    Just name | name `elem` ["table", "path"] -> Just name
    _ -> Nothing

hasTableStyle :: EvalContext -> Text -> Bool
hasTableStyle ctx name = name == "default" || Map.member name (stTableStyles (ctxStyle ctx))

tableStyleDiagnostic :: EvalContext -> SrcSpan -> Text -> Maybe Diagnostic
tableStyleDiagnostic ctx sp name
  | hasTableStyle ctx name = Nothing
  | otherwise = Just (diagnostic "G02318" Error sp ("定義されていない表のスタイルです: " <> name))

{- | The body form of @style (docs/adr ADR 0005): the blocks of the body in
order, with the paragraph style passed to them (root ADR 0460,
'evalStyled'). G02046 when the result has neither a paragraph nor a
table; the blocks are put out all the same. The @style of the source, not
that of a next-style, owns the theorems it makes (root ADR 0783).
-}
styleBody :: EvalContext -> SrcSpan -> Bool -> Int -> [A.Located A.Argument] -> [A.Located A.Block] -> M [Block]
styleBody ctx sp written headerEnd args body
  -- no body at all, or a body of comments only (the command spans more than its line)
  | null body && spanEnd sp <= headerEnd + 1 = dispatch StyleEmptyLine
  | null body = dispatch StyleEmptyBody
  | otherwise = do
      isBuiltin <- builtinBlockAt ctx
      case body of
        [target]
          | styleTarget isBuiltin target == Just "table" ->
              dispatchWith StyleTableTarget (tableStyled target)
        [target@(A.Located _ (A.BlockCommand _ pathArgs _ pathBody))]
          | styleTarget isBuiltin target == Just "path" ->
              dispatchWith StylePathTarget (prepareArgs pathArgs >>= maybe (pure []) (\args' -> lineStyleOf >>= \st -> withoutBody pathBody (pathCommand ctx (A.locSpan target) sp st args')))
        _
          | any (isJust . styleTarget isBuiltin) body ->
              dispatchWith StyleMixedTarget (fmap concat (mapM (evalBlock ctx) body))
        [target]
          | outputCommand isBuiltin target ->
              dispatchWith StyleCommandTarget (commandStyled target)
        _ -> dispatchWith StyleParagraphTarget paragraphStyled
  where
    dispatch kind = dispatchWith kind (pure [])
    dispatchWith kind action = case ctxBuiltinStyle ctx of
      Just runStyle -> runStyle sp kind (const action)
      Nothing -> do
        case kind of
          StyleEmptyLine -> err "G02010" sp "@style の後にブロックがありません"
          StyleEmptyBody -> err "G02046" sp "@style の本体に段落がありません"
          StyleMixedTarget -> err "G02013" sp mixedMessage
          _ -> pure ()
        action
    mixedMessage = "@style の本体では表やパスをほかのブロックと混ぜられません"
    -- the name is checked before the table, so that its diagnostic comes before those of the attributes
    tableStyled target = checkTableStyle >> map (applyTableStyle (oneTableStyle args)) <$> evalBlock ctx target
    tablesStyled bs = checkTableStyle >> pure (map (applyTableStyle (oneTableStyle args)) bs)
    checkTableStyle = case oneTableStyle args of
      Nothing -> err "G02319" sp "表に当てる @style には表のスタイルの名前を一つ書きます"
      Just n -> mapM_ report (tableStyleDiagnostic ctx sp n)
    {- the output of a block command of .emet or a plugin, by what it is
    (root ADR 0635): one table takes the name as its table style, as a
    table of the source; a table with other blocks is G02013, and the
    output is put out without the style; an output without a table takes
    the paragraph style, as after 'evalStyled'. G02046 as 'paragraphStyled' -}
    commandStyled target = bodyValues body (evalBlock ctx target) $ \bs -> do
      unless (hasParagraphOrTable bs) $ err "G02046" sp "@style の本体に段落がありません"
      case bs of
        [Block _ _ _ (TableBlock _)] -> tablesStyled bs
        _
          | any isTable bs -> err "G02013" sp mixedMessage >> pure bs
          | otherwise -> styleName ctx sp args >>= \ref -> mapM (styledOutput ctx (Passed ref)) bs >>= owned ref
    isTable b = case blockBody b of
      TableBlock _ -> True
      _ -> False
    -- a call of a function of .emet or of a block command of a plugin, after its attributes
    outputCommand isBuiltin target@(A.Located _ node) = case node of
      A.BlockCommand (A.Located _ n) _ _ _ -> case builtinCommand isBuiltin target of
        Nothing -> True
        Just _ -> isJust (splitNamespace n) || Map.member n (phBlocks (ctxPlugins ctx))
      A.Attributed cmds child ->
        let attribute = maybe False (`elem` attributeCommands) . builtinCommand isBuiltin
         in case child of
              Just next | all attribute cmds -> outputCommand isBuiltin next
              Nothing | end : attrs <- reverse cmds, all attribute attrs -> outputCommand isBuiltin end
              _ -> False
      _ -> False
    applyTableStyle (Just name) block'
      | hasTableStyle ctx name,
        TableBlock t <- blockBody block' =
          block' {blockBody = TableBlock t {tableStyleName = Just name}}
    applyTableStyle _ block' = block'
    {- the @style of a @path names a line style of [line-styles] (root ADR
    0525): a named argument is G02328 for each, and left out -}
    lineStyleOf = do
      forM_ [asp | A.Located asp (A.Keyword _ _) <- args] $ \asp -> err "G02328" asp "@path に当てる @style には名前付き引数を書けません"
      case [v | A.Located _ (A.Positional v) <- args] of
        [v] | Just n <- writtenSymbolReference v -> pure (PathStyleNamed n)
        _ -> err "G02161" sp "@path に当てる @style には線のスタイルの名前を一つ書きます" >> pure PathStyleUnread
    paragraphStyled = do
      ref <- styleName ctx sp args
      -- The body is validated before styling can become a successful result.
      bodyValues body (concat <$> mapM (evalStyled ctx (Passed ref)) body) $ \bs -> do
        unless (hasParagraphOrTable bs) $ err "G02046" sp "@style の本体に段落がありません"
        owned ref bs
    -- an outer @style of the same style ends later, and takes the paragraphs of an inner one
    owned ref bs = do
      let theorems = [blockSpan b | b <- bs, TheoremBlock st _ _ <- [blockBody b], Just (styleRefName st) == (styleRefName <$> ref)]
      when written $ modify' (\st -> st {stStyleOwners = Map.union (Map.fromList (map (,sp) theorems)) (stStyleOwners st)})
      pure bs

{- | G02825 at each @style of the source whose theorem goes on with that of
an @style before it (root ADR 0783): for a theorem of a style with qed, at
the owners of its paragraphs but the first in the source.
-}
joinedTheorems :: Map SrcSpan SrcSpan -> [Block] -> [Diagnostic]
joinedTheorems owners bs =
  [ (diagnostic "G02825" Warning sp ("前の @style " <> styleRefName st <> " と一つの定理になるので、頭書きが出ません。別の定理なら前に @blank-line を書き、続きなら一つの @style の ::: に入れます")) {diagRelated = [(first, "この @style と一つの定理になります")]}
  | theorem@(Block _ _ _ (TheoremBlock st hd _) : _) <- theoremGroups (withTocBodies bs),
    thQed hd,
    first : others <- [nub (sortOn spanStart [o | b <- theorem, Just o <- [Map.lookup (blockSpan b) owners]])],
    sp <- others
  ]

{- | A paragraph in a paragraph style (docs/adr ADR 0005). An unknown style
is G02047 and the paragraph is body. With line-breaks = "keep" each line
of the source is a line, joined by 'LineBreak'; a paragraph with no line
left is dropped.
-}
styledParagraph :: EvalContext -> SrcSpan -> Maybe StyleRef -> [A.Located A.Inline] -> M [Block]
styledParagraph ctx sp mref is = paragraphOf ctx sp mref [A.Located sp (A.Paragraph is)]

-- | The paragraph of its parts in order, paragraphs of text and fences with @math (root ADR 0783).
paragraphOf :: EvalContext -> SrcSpan -> Maybe StyleRef -> [A.Located A.Block] -> M [Block]
paragraphOf ctx sp mref parts = case mref of
  Nothing -> joined Nothing
  Just ref -> case paragraphLineBreaks ctx ref of
    Nothing -> mapM_ report (paragraphStyleDiagnostic ctx (maybe sp A.locSpan (listToMaybe parts)) (styleRefName ref)) >> joined Nothing
    Just JoinLines -> joined (paragraphRef ref)
    Just KeepLines -> (\xs -> [block sp (paragraphBlockBody ctx (paragraphRef ref) xs) | not (null xs)]) <$> evaluated keptLines
  where
    joined st = (\xs -> [block sp (paragraphBlockBody ctx st xs)]) <$> evaluated (hardLines ctx)
    evaluated text = fmap concat . forM parts $ \case
      A.Located psp (A.Paragraph is) -> text psp is
      formula -> concatMap displayed <$> evalBlock ctx formula
    displayed b = [DisplayMath (blockSpan b) (blockLabel b) m | MathBlock m <- [blockBody b]]
    keptLines psp is = do
      let lines' = keptParagraphLines psp is
      mapM_ report (keptWhitespaceDiagnostics lines')
      ls <- filter (not . null . snd) <$> mapM (\(bsp, l) -> (bsp,) <$> evalInlines ctx False (A.plainEscapes (trimLine l))) lines'
      pure $ case ls of
        [] -> []
        ((_, first) : rest) -> first <> concat [LineBreak bsp : l | (bsp, l) <- rest]

paragraphBlockBody :: EvalContext -> Maybe StyleRef -> [Inline] -> BlockBody
paragraphBlockBody ctx (Just st) is
  | Just ts <- Map.lookup (styleRefName st) (stTheorems (ctxStyle ctx)) =
      TheoremBlock st (TheoremHead (Just (TheoremTitle (tsName ts) Nothing)) (tsQed ts)) is
paragraphBlockBody _ st is = Paragraph st is

-- | An inline line-breaks key overrides a known paragraph style.
paragraphLineBreaks :: EvalContext -> StyleRef -> Maybe LineBreaks
paragraphLineBreaks ctx ref = case Map.lookup "line-breaks" (styleRefKeys ref) of
  Just (StyleWord "keep") -> KeepLines <$ own
  Just (StyleString "keep") -> KeepLines <$ own
  Just (StyleWord "join") -> JoinLines <$ own
  Just (StyleString "join") -> JoinLines <$ own
  _ -> own
  where
    own = Map.lookup (styleRefName ref) (ctxParaStyles ctx)

-- | The span of a line is its preceding newline, or the paragraph for its first line.
keptParagraphLines :: SrcSpan -> [A.Located A.Inline] -> [(SrcSpan, [A.Located A.Inline])]
keptParagraphLines before xs = case break (\x -> isSoftBreak x || isHardBreak x) xs of
  (l, []) -> [(before, l)]
  (l, A.Located next _ : rest) -> (before, l) : keptParagraphLines next rest

{- | An escaped space at either edge is dropped, with a notice at the escape.
A line of blanks only has no trailing notice (golem-parser ADR 0012).
-}
keptWhitespaceDiagnostics :: [(SrcSpan, [A.Located A.Inline])] -> [Diagnostic]
keptWhitespaceDiagnostics lines' =
  mapMaybe (escapedIndent . snd) lines' <> mapMaybe (escapedTrailing . snd) lines'
  where
    escapeSite tsp = mkSpan (spanFile tsp) (spanStart tsp) (spanStart tsp + 1)
    escapedIndent = \case
      A.Located tsp (A.Escaped c) : _
        | c == ' ' || c == '\t' ->
            Just (notice "G02064" (escapeSite tsp) "行頭のエスケープした空白は無視されます。字下げには全角の空白を使います")
      _ -> Nothing
    escapedTrailing l = case [tsp | A.Located tsp (A.Escaped _) <- reverse (takeWhile blankEnd (reverse l))] of
      (tsp : _) | not (all blankEnd l) -> Just (notice "G02079" (escapeSite tsp) "行末のエスケープした空白は無視されます")
      _ -> Nothing

{- | The inlines of a paragraph that joins its lines, broken at its hard
breaks (docs/adr ADR 0016): the lines joined by 'LineBreak'. A line left
empty, or whose first source line has nothing in it, is G02057; an empty
line goes with the break before it.
-}
hardLines :: EvalContext -> SrcSpan -> [A.Located A.Inline] -> M [Inline]
hardLines ctx sp is = do
  let ls = splitHard Nothing is
  evaluated <- mapM (\(bsp, l) -> (bsp,l,) <$> evalInlines ctx False (joinSoftBreaks l)) ls
  let breaks = [bsp | (Just bsp, _, _) <- evaluated]
      -- where an empty line is reported: the break before it, or after it for the first line
      at = \case
        Just bsp -> bsp
        Nothing -> case breaks of
          (b : _) -> b
          [] -> sp
      emptyStart = \case
        (A.Located _ A.SoftBreak : _) -> True
        _ -> False
      bad (_, l, x) = null x || emptyStart l
  unless (null breaks) $
    mapM_ (\(bsp, _, _) -> err "G02057" (at bsp) "強制改行の前後に文字がありません") (filter bad evaluated)
  pure $ case [(bsp, x) | (bsp, _, x) <- evaluated, not (null x)] of
    [] -> []
    ((_, first) : rest) -> first <> concat [maybe [] (pure . LineBreak) bsp <> x | (bsp, x) <- rest]
  where
    splitHard before xs = case break isHardBreak xs of
      (l, []) -> [(before, l)]
      (l, A.Located bsp _ : rest) -> (before, l) : splitHard (Just bsp) rest

{- | The checks and rewrites of a document after its filters, in the
context of its file: the table styles known (G02318), the kenten of .emet
filled, the names and paragraph styles checked (docs/adr/0162), and the
font roles, of a plugin's filter too (G03008, root ADR 0877). The book filters take the same, element by element (root ADR 0610).
-}
afterFilters :: EvalContext -> Document -> (Document, [Diagnostic])
afterFilters ctx d =
  let (d', tds) = knownTableStyles ctx d
   in (fillFilterKenten ctx d', unknownParaStyles ctx d <> tds <> functionFilterNames ctx d <> [unknownFontRole sp role | (sp, role) <- unknownFontRoles (ctxStyle ctx) d])

{- | Paragraph styles a filter made up (docs/adr ADR 0005), and the keys of
a style that @style could not take (G02288, root ADR 0467).
-}
unknownParaStyles :: EvalContext -> Document -> [Diagnostic]
unknownParaStyles ctx (Document _ bs) = concatMap go bs
  where
    ref sp r =
      [diagnostic "G02047" Error sp ("定義されていない段落スタイルです: " <> styleRefName r) | Map.notMember (styleRefName r) (ctxParaStyles ctx)]
        <> [diagnostic "G02288" Error sp ("@style の名前付き引数に書けない名前です: " <> k) | k <- Map.keys (styleRefKeys r), k == "based-on" || k `notElem` paraStyleKeys]
    go (Block sp _ _ body) = case body of
      Paragraph (Just r) _ -> ref sp r
      TheoremBlock r _ _ -> ref sp r
      TableBlock Table {tableStyle = Just r} -> ref sp r
      BulletList items -> concatMap (concatMap go . itemBlocks) items
      OrderedList items -> concatMap (concatMap go . itemBlocks) items
      DefList gs -> concatMap (concatMap (concatMap go) . dgDefs) gs
      FigureBlock f -> concatMap go (figCaption f)
      FrameBlock _ inner -> concatMap go inner
      QuoteBlock inner -> concatMap go inner
      TocBlock _ inner -> concatMap go inner
      _ -> []

{- | The tables a plugin returned whose table style is not there (root ADR
0526): G02318 for each, and the table without the name, so that it takes
that of [tables] table-style. A table of the source has a name only when
it is there.
-}
knownTableStyles :: EvalContext -> Document -> (Document, [Diagnostic])
knownTableStyles ctx (Document fid bs) = let (ds, bs') = traverse (tableStylesKnown ctx) bs in (Document fid bs', ds)

-- | A block of a plugin with the tables in it checked as 'knownTableStyles' checks them (root ADR 0526).
tableStylesKnown :: EvalContext -> Block -> ([Diagnostic], Block)
tableStylesKnown ctx = go
  where
    known n = n == "default" || Map.member n (stTableStyles (ctxStyle ctx))
    go :: Block -> ([Diagnostic], Block)
    go b@(Block sp lbl lang body) = case body of
      TableBlock t
        | Just n <- tableStyleName t,
          not (known n) ->
            ([diagnostic "G02318" Error sp ("定義されていない表のスタイルです: " <> n)], Block sp lbl lang (TableBlock t {tableStyleName = Nothing}))
      BulletList items -> rebuild BulletList <$> traverse item items
      OrderedList items -> rebuild OrderedList <$> traverse item items
      DefList gs -> rebuild DefList <$> traverse (\(DefGroup ts ds) -> DefGroup ts <$> traverse (traverse go) ds) gs
      FigureBlock f -> rebuild (\c -> FigureBlock f {figCaption = c}) <$> traverse go (figCaption f)
      FrameBlock name inner -> rebuild (FrameBlock name) <$> traverse go inner
      QuoteBlock inner -> rebuild QuoteBlock <$> traverse go inner
      TocBlock depth inner -> rebuild (TocBlock depth) <$> traverse go inner
      _ -> ([], b)
      where
        rebuild f x = Block sp lbl lang (f x)
    item (ListItem n bs') = ListItem n <$> traverse go bs'

{- | The checks on a figure produced by a function or a plugin. An error
in its page, images or format does not stop the checks of other arguments
(root ADR 0517).
-}
checkFigure :: Style -> SrcSpan -> (Text -> M Bool) -> Figure -> M Bool
checkFigure style sp exists f = case figSource f of
  FigureFile path -> do
    let web = figWeb f
        errors =
          figureFormatErrors sp (Just path) web
            <> [ if isPdfFigure path then figurePageError sp (tshow n) else figureNotPdfPageError sp (tshow n)
               | Just n <- [figPage f],
                 not (isPdfFigure path) || not (figurePageInRange (toInteger n))
               ]
            <> [figureNeedsWebError sp | figureNeedsWeb path web]
            <> [diagnostic "G02312" Error sp "rotate と wrap は一緒に書けません" | figRotate f, isJust (figWrap f)]
            <> maybeToList (figureLayoutError sp sp (figWrap f) (figWidth f))
            <> figureOutlineErrors style sp (isNothing (figWrap f)) (figOutline f)
    mapM_ report errors
    files <- and <$> sequence [exists path, maybe (pure True) exists web]
    pure (not (any fatalFigureDiagnostic errors) && files)
  FigureTikz {} -> do
    let errors =
          [diagnostic "G02312" Error sp "rotate と wrap は一緒に書けません" | figRotate f, isJust (figWrap f)]
            <> maybeToList (figureLayoutError sp sp (figWrap f) (figWidth f))
            <> figureOutlineErrors style sp (isNothing (figWrap f)) (figOutline f)
    mapM_ report errors
    pure (not (any fatalFigureDiagnostic errors))

-- | G02029: a PDF figure without a web image.
figureNeedsWebError :: SrcSpan -> Diagnostic
figureNeedsWebError sp = diagnostic "G02029" Error sp "PDF の図版には web の代替画像が必要です"

-- | G02074 for an image that is not PDF, PNG, JPEG or SVG; G02073 for a web image that is not PNG, JPEG or SVG.
figureFormatErrors :: SrcSpan -> Maybe Text -> Maybe Text -> [Diagnostic]
figureFormatErrors sp source web =
  [diagnostic "G02074" Error sp ("図版の形式は PDF、PNG、JPEG、SVG です: " <> path) | Just path <- [source], figureExtension path `notElem` [".pdf", ".png", ".jpg", ".jpeg", ".svg"]]
    <> [diagnostic "G02073" Error sp ("web の代替画像は PNG、JPEG、SVG です: " <> w) | Just w <- [web], figureExtension w `notElem` [".png", ".jpg", ".jpeg", ".svg"]]

-- | G02075 with the page as written.
figurePageError :: SrcSpan -> Text -> Diagnostic
figurePageError sp p = diagnostic "G02075" Error sp ("page は PDF の図版のページを 1 から数えた整数で書きます: " <> p)

-- | G02171: a page of a figure that is no PDF, as written (root ADR 0547).
figureNotPdfPageError :: SrcSpan -> Text -> Diagnostic
figureNotPdfPageError sp p = diagnostic "G02171" Error sp ("page は PDF の図版にだけ書けます: " <> p)

-- | The pages of a PDF figure: from 1, below 10^9.
figurePageInRange :: Integer -> Bool
figurePageInRange n = n >= 1 && n < 10 ^ (9 :: Int)

isPdfFigure :: Text -> Bool
isPdfFigure path = figureExtension path == ".pdf"

-- | A PDF figure needs a web image (G02029).
figureNeedsWeb :: Text -> Maybe Text -> Bool
figureNeedsWeb path web = isPdfFigure path && isNothing web

{- | G02031 for a wrapped
figure without a width, G02133 at the width (@wsp@) for a width that is
neither a length nor a percentage of the measure (docs/adr/0190), and
G02177 for a width of 0 (root ADR 0547).
-}
figureLayoutError :: SrcSpan -> SrcSpan -> Maybe Wrap -> Maybe Text -> Maybe Diagnostic
figureLayoutError sp wsp wr width
  | isJust wr && isNothing width = Just (diagnostic "G02031" Error sp "回り込む図版には width が必要です")
  | Just w <- width, isNothing (parseFigureWidth w), isJust (readFigureWidth w) = Just (zeroWidthDiagnostic wsp ("図版の width は 0 より大きくします: " <> w))
  | Just w <- width, isNothing (parseFigureWidth w) = Just (diagnostic "G02133" Error wsp ("図版の width が読めません。寸法（10zw、50mm など）か行長の割合（50% など）で書きます: " <> w))
  | otherwise = Nothing

{- | Checks whose inputs can be known even when other arguments are not
available. For a spread, absence of a keyword is not known in the
static pass. In evaluation, every argument has been prepared.
-}
figureIndependentErrors :: Style -> SrcSpan -> Maybe Text -> (Text -> Maybe (A.Located Text)) -> (Text -> Bool) -> [Diagnostic]
figureIndependentErrors style sp path named missing =
  figureFormatErrors sp path (value "web")
    <> [diagnostic "G02028" Error sp "図版には alt の代替テキストが必要です" | missing "alt"]
    <> [figureNeedsWebError sp | missing "web", Just p <- [path], figureNeedsWeb p Nothing]
    <> widthErrors
    <> outlineErrors
  where
    value k = A.locValue <$> named k
    wrap = value "wrap" >>= figureWrap
    widthErrors = case named "width" of
      Just (A.Located wsp width) -> maybeToList (figureLayoutError sp wsp Nothing (Just width))
      Nothing | missing "width" -> maybeToList (figureLayoutError sp sp wrap Nothing)
      Nothing -> []
    outlineErrors = case named "outline" of
      Nothing -> []
      Just (A.Located osp name) -> figureOutlineErrors style osp (missing "wrap") (Just name)

figureOutlineErrors :: Style -> SrcSpan -> Bool -> Maybe Text -> [Diagnostic]
figureOutlineErrors style sp wrapMissing outline =
  [diagnostic "G02285" Error sp ("輪郭 " <> name <> " がありません") | Just name <- [outline], Map.notMember name (stOutlines style)]
    <> [diagnostic "G02286" Warning sp "outline は wrap のある図版にだけ使います" | isJust outline, wrapMissing]

knownFigureOutline :: Style -> Maybe Wrap -> Maybe Text -> Maybe Text
knownFigureOutline style wrap outline = do
  _ <- wrap
  name <- outline
  name <$ Map.lookup name (stOutlines style)

-- G02285 keeps the figure, with the shape of a rectangle (root ADR 0464).
fatalFigureDiagnostic :: Diagnostic -> Bool
fatalFigureDiagnostic d = diagSeverity d == Error && diagCode d /= DiagnosticCode "G02285"

figureWrap :: Text -> Maybe Wrap
figureWrap "start" = Just WrapStart
figureWrap "end" = Just WrapEnd
figureWrap _ = Nothing

figureWrapRotateErrors :: SrcSpan -> (Text -> Maybe Text) -> [Diagnostic]
figureWrapRotateErrors sp value =
  [diagnostic "G02030" Error sp ("wrap は start か end です: " <> w) | Just w <- [value "wrap"], isNothing (figureWrap w)]
    <> [diagnostic "G02087" Error sp ("rotate は true か false です: " <> r) | Just r <- [value "rotate"], r `notElem` ["true", "false"]]

-- | The written arguments of a built-in @figure (root ADR 0517).
staticFigureArguments :: EvalContext -> SrcSpan -> [A.Located A.Argument] -> M ()
staticFigureArguments ctx sp args = do
  let path = case traverse literalPositional args of
        Just xs | [value] <- catMaybes xs -> nameArg value
        _ -> Nothing
      named k = do
        A.Located at value <- keywordAt k args
        A.Located at <$> nameArg value
      hasPath = any (\case A.Located _ (A.Positional _) -> True; _ -> False) args
      missing k = (k /= "alt" || hasPath) && null [() | A.Located _ A.SplatKeyword {} <- args] && isNothing (keywordAt k args)
      fileNamed k
        | k == "web" && not hasPath = Nothing
        | otherwise = named k
  mapM_ report (figureWrapRotateErrors sp (fmap A.locValue . named) <> figureIndependentErrors (ctxStyle ctx) sp path fileNamed missing)
  forM_ ((,) <$> path <*> (keywordAt "page" args >>= \v -> v <$ nameArg (A.locValue v))) $ \(p, v) ->
    void (figurePageArgument ctx sp p (Just v))
  where
    literalPositional (A.Located _ (A.Positional value)) = Just (Just value)
    literalPositional (A.Located _ A.SplatPositional {}) = Nothing
    literalPositional _ = Just Nothing

figurePageArgument :: EvalContext -> SrcSpan -> Text -> Maybe (A.Located A.ArgValue) -> M (Either () (Maybe Natural))
figurePageArgument _ _ _ Nothing = pure (Right Nothing)
figurePageArgument ctx sp path (Just lp@(A.Located _ p))
  | not (isPdfFigure path) = report (figureNotPdfPageError sp (argText p)) >> pure (Left ())
  | otherwise =
      naturalArg ctx "@figure の page" sp lp >>= \case
        Right n | figurePageInRange (toInteger n) -> pure (Right (Just n))
        Left NaturalReported -> pure (Left ())
        _ -> wrongPage
  where
    wrongPage = report (figurePageError sp (argText p)) >> pure (Left ())

{- | The arguments of root ADR 0509 that place a figure and its caption,
each at its argument, with an error for each that cannot be read:
caption-position (G02305), caption-align (G02306), caption-gap that is no
dimension (G02307) or is negative (G02308), split that is no integer
(G02309) or is less than 2 (G02310), and each pair of arguments written
together that cannot be (G02312).
-}
figurePlacementArgs :: EvalContext -> SrcSpan -> [A.Located A.Argument] -> M ([Diagnostic], FigurePlacement)
figurePlacementArgs ctx sp args = do
  let named k names what = case keywordAt k args of
        Nothing -> ([], Nothing)
        Just (A.Located asp v) -> case lookup (argText v) names of
          Just x -> ([], Just x)
          Nothing -> ([what asp (argText v)], Nothing)
      checked k names project what = case keywordAt k args of
        Nothing -> pure ([], Nothing)
        Just argument ->
          let legacy value = maybe (Left (what (A.locSpan argument) value)) Right (lookup value names)
           in either (\d -> ([d], Nothing)) (\value -> ([], Just value)) <$> choiceArgument ctx sp argument legacy project
      captionPosition (FigureCaptionPositionChoice position) = Just position
      captionPosition _ = Nothing
      captionAlign (FigureCaptionAlignChoice setting) = Just setting
      captionAlign _ = Nothing
  (posErrs, cpos) <- checked "caption-position" figureCaptionPositionNames captionPosition $ \asp v -> diagnostic "G02305" Error asp ("caption-position は above、below、side のどれかです: " <> v)
  (alignErrs, calign) <- checked "caption-align" figureCaptionAlignNames captionAlign $ \asp v -> diagnostic "G02306" Error asp ("caption-align は start、center、end のどれかです: " <> v)
  let (gapErrs, cgap) = case keywordAt "caption-gap" args of
        Nothing -> ([], Nothing)
        Just (A.Located asp v)
          | isJust (parseCaptionGap g) -> ([], Just g)
          | Just rest <- T.stripPrefix "-" (T.strip g), Just w <- parseCaptionGap rest -> if isZero w then ([], Just rest) else ([diagnostic "G02308" Error asp ("caption-gap は 0 以上の寸法です: " <> g)], Nothing)
          | otherwise -> ([diagnostic "G02307" Error asp ("caption-gap が読めません。寸法（1zw、3mm など）で書きます: " <> g)], Nothing)
          where
            g = argText v
      isZero = \case
        WidthLength x -> x == 0
        WidthZw r -> r == 0
        WidthPercent r -> r == 0
      -- split: an integer of 2 or more (G02309, G02310)
      (splitErrs, split) = case keywordAt "split" args of
        Nothing -> ([], Nothing)
        Just (A.Located asp v) -> case integerText (argText v) of
          Nothing -> ([diagnostic "G02309" Error asp ("split は整数です: " <> argText v)], Nothing)
          Just k
            | k < 2 -> ([diagnostic "G02310" Error asp ("split は 2 以上です: " <> argText v)], Nothing)
            | otherwise -> ([], Just (fromInteger k))
      (extentErrs, extent) = named "extent" figureExtentNames $ \asp v -> diagnostic "G02311" Error asp ("extent は trim か bleed です: " <> v)
      -- the values of wrap, rotate and spread, each wrong one reported (root ADR 0524)
      value k = argText <$> listToMaybe [v | A.Located _ (A.Keyword (A.Located _ k') v) <- args, k' == k]
      valueErrs =
        figureWrapRotateErrors sp value
          <> [diagnostic "G02314" Error sp ("spread は true か false です: " <> s) | Just s <- [value "spread"], s `notElem` ["true", "false"]]
      spread = value "spread" == Just "true"
      -- each pair of arguments that cannot be written together, at the later of the two (G02312, root ADR 0513);
      -- none when a value cannot be read (root ADR 0524)
      written k = [asp | A.Located asp (A.Keyword (A.Located _ k') _) <- args, k' == k]
      pairs = incompatibleFigureArguments <> [("rotate", "wrap") | value "rotate" == Just "true"]
      pairErrs =
        [ diagnostic "G02312" Error (max a b) (a' <> " と " <> b' <> " は一緒に書けません")
        | null valueErrs,
          (a', b') <- pairs,
          a <- take 1 (written a'),
          b <- take 1 (written b')
        ]
      -- a caption beside a figure of a page of its own (G02313)
      sideErrs =
        [ diagnostic "G02313" Error asp "extent か spread の図版のキャプションは横に置けません"
        | cpos == Just FigCaptionSide,
          spread || isJust extent,
          A.Located asp _ <- take 1 [l | l@(A.Located _ (A.Keyword (A.Located _ "caption-position") _)) <- args]
        ]
      (figAlignErrs, figAlign) = named "align" figureCaptionAlignNames $ \asp v -> diagnostic "G03430" Error asp ("align は start、center、end のどれかです: " <> v)
      spaceArg k = case keywordAt k args of
        Nothing -> ([], Nothing)
        Just (A.Located asp v) ->
          let t = T.strip (argText v)
           in case integerText t of
                Just n
                  | n >= 0 -> ([], Just t)
                  | otherwise -> ([diagnostic "G02308" Error asp (k <> " は 0 以上の整数または寸法です: " <> t)], Nothing)
                Nothing
                  | isJust (parseCaptionGap t) -> ([], Just t)
                  | Just rest <- T.stripPrefix "-" t,
                    Just w <- parseCaptionGap rest ->
                      if isZero w then ([], Just rest) else ([diagnostic "G02308" Error asp (k <> " は 0 以上の整数または寸法です: " <> t)], Nothing)
                  | otherwise -> ([diagnostic "G02307" Error asp (k <> " が読めません。整数または寸法（1zw、3mm など）で書きます: " <> t)], Nothing)
      (sbErrs, figSpaceBefore) = spaceArg "space-before"
      (saErrs, figSpaceAfter) = spaceArg "space-after"
  pure (posErrs <> alignErrs <> gapErrs <> splitErrs <> extentErrs <> sideErrs <> valueErrs <> pairErrs <> figAlignErrs <> sbErrs <> saErrs, FigurePlacement cpos calign cgap split spread extent (value "halftone") figAlign figSpaceBefore figSpaceAfter)

{- | The pairs of arguments of a figure that cannot be written together
(root ADR 0509), whatever their values (root ADR 0513): split with wrap,
rotate, spread and extent, and spread and extent with wrap, rotate and
width. rotate=true with wrap is one more (root ADR 0524).
-}
incompatibleFigureArguments :: [(Text, Text)]
incompatibleFigureArguments =
  [("split", k) | k <- ["wrap", "rotate", "spread", "extent"]]
    <> [(a, k) | a <- ["spread", "extent"], k <- ["wrap", "rotate", "width"]]

-- | An integer written as an optional - and digits.
integerText :: Text -> Maybe Integer
integerText t = case T.stripPrefix "-" t of
  Just rest -> negate <$> digits rest
  Nothing -> digits t
  where
    digits d
      | not (T.null d), T.all isDigit d = Just (read (T.unpack d))
      | otherwise = Nothing

-- | The extension of a path in lower case, with its dot.
figureExtension :: Text -> Text
figureExtension p = case T.breakOnEnd "." p of
  (before, after) | not (T.null before), not ("/" `T.isInfixOf` after) -> "." <> T.toLower after
  _ -> ""

figure :: EvalContext -> SrcSpan -> [A.Located A.Argument] -> [A.Located A.Block] -> M [Block]
figure ctx sp args body =
  case [v | A.Located _ (A.Positional v) <- args] of
    [src] -> fileFigure (argText src)
    [] -> nativeFigure
    _ -> report (figurePathDiagnostic sp) >> pure []
  where
    named k = fmap argText <$> keywordAt k args
    look k = A.locValue <$> named k
    wrap = look "wrap" >>= figureWrap
    rotate = look "rotate" == Just "true"
    outline = knownFigureOutline (ctxStyle ctx) wrap (look "outline")
    independent = figureIndependentErrors (ctxStyle ctx) sp
    makeFigure path web alt caption pages placement =
      block sp (FigureBlock (Figure path web alt wrap (look "width") caption pages rotate False outline placement))
    fileFigure path = do
      (placementErrs, placement) <- figurePlacementArgs ctx sp args
      let web = look "web"
          errors = independent (Just path) named (isNothing . named)
      mapM_ report (placementErrs <> errors)
      page <- figurePageArgument ctx sp path (keywordAt "page" args)
      files <- and <$> sequence [check path, maybe (pure True) check web]
      bodyValues body (readCaption body) $ \caption ->
        pure
          [ makeFigure (FigureFile path) web alt caption pages placement
          | null placementErrs,
            not (any fatalFigureDiagnostic errors),
            files,
            Just alt <- [look "alt"],
            Right pages <- [page]
          ]
    nativeFigure = do
      (placementErrs, placement) <- figurePlacementArgs ctx sp args
      let nativeNamed k
            | k == "web" = Nothing
            | otherwise = named k
          errors = independent Nothing nativeNamed (\k -> k /= "alt" && isNothing (nativeNamed k))
          fileOnly =
            [ diagnostic code Error (A.locSpan value) ("レイアウト図版には " <> key <> " を指定できません")
            | (key, code) <- [("page", "G02171"), ("web", "G02073")],
              Just value <- [keywordAt key args]
            ]
      mapM_ report (placementErrs <> errors <> fileOnly)
      bodyValues body nativeBody $ \case
        Block _ _ _ (FigureBlock inner) : caption
          | Just oldSource <- figureFileSource (figSource inner),
            null placementErrs,
            null fileOnly,
            not (any fatalFigureDiagnostic errors) -> do
              let source = D.figureDrawingSource oldSource
              modify' (\st -> st {stDrawings = renameDrawing source (Map.updateLookupWithKey (\_ _ -> Nothing) oldSource (stDrawings st))})
              pure [makeFigure (FigureFile source) Nothing (fromMaybe (figAlt inner) (look "alt")) caption Nothing placement]
        _ -> pure []
    renameDrawing source (found, drawings) = maybe drawings (\drawing -> Map.insert source drawing drawings) found
    nativeBody = case body of
      [] -> report (figurePathDiagnostic sp) >> pure []
      firstBlock : rest -> do
        previous <- gets (length . stDiags)
        found <- case firstBlock of
          A.Located _ A.BlockCommand {} -> evalBlock ctx firstBlock
          _ -> pure []
        drawings <- gets stDrawings
        case found of
          [chosen@(Block _ _ _ (FigureBlock f))]
            | Just src <- figureFileSource (figSource f),
              not (D.isFigureDrawingSource src),
              Map.member src drawings ->
                (chosen :) <$> readCaption rest
          _ -> do
            errors <- gets (any ((== Error) . diagSeverity) . drop previous . stDiags)
            unless errors $ report (figureDrawingDiagnostic (A.locSpan firstBlock))
            pure []
    check p = isJust <$> asset ctx sp p
    readCaption input = do
      isBuiltin <- builtinBlockAt ctx
      captionParagraphs =<< evalCaption . concat =<< mapM (unstyled isBuiltin) input
    {- the paragraphs of a caption by the line-breaks of caption (docs/adr/0367):
    with keep, each line of the source is a line, as in a paragraph of a style
    that keeps its lines; the paragraphs have no style of their own -}
    evalCaption bs
      | Map.lookup "caption" (ctxParaStyles ctx) == Just KeepLines = concat <$> mapM keptCaption bs
      | otherwise = evalBlocks ctx bs
    keptCaption = \case
      A.Located psp (A.Paragraph is) -> map unstyle <$> styledParagraph ctx psp (Just "caption") is
      other -> evalBlocks ctx [other]
    unstyle = \case
      Block bsp l g (Paragraph _ is) -> Block bsp l g (Paragraph Nothing is)
      other -> other
    -- a caption holds paragraphs only: G02118 at each other block, which is dropped (docs/adr/0144)
    captionParagraphs = fmap concat . mapM (\b -> maybe (pure [b]) (\k -> [] <$ err "G02118" (blockSpan b) ("図版のキャプションには段落だけを書けます: " <> k)) (notInCaption (blockBody b)))
    -- a forced break, a page control and blank lines are left to nestedBreaks (G02059, G02071, G02093)
    notInCaption = \case
      Paragraph _ _ -> Nothing
      ForcedBreak _ -> Nothing
      PageControl _ -> Nothing
      BlankLines _ -> Nothing
      Separator _ -> Nothing
      FigureBlock _ -> Just "図版"
      BulletList _ -> Just "箇条書き"
      OrderedList _ -> Just "番号付きリスト"
      DefList _ -> Just "定義リスト"
      TableBlock _ -> Just "表"
      CodeBlock _ -> Just "コードブロック"
      Heading {} -> Just "見出し"
      ChannelOutput _ -> Just "一覧の出力"
      TocBlock _ _ -> Just "一覧の出力"
      FrameBlock _ _ -> Just "フレーム"
      PathBlock _ -> Just "パス"
      MasterBlock _ -> Just "マスターページの指定"
      HideBlock {} -> Just "黒塗りブロック"
      HidePage {} -> Just "ページ座標の黒塗り"
      TextArtBlock _ -> Just "文字で描いた絵"
      QuoteBlock _ -> Just "引用"
      MathBlock _ -> Just "ディスプレイ数式"
      TheoremBlock {} -> Just "定理"
    -- a caption has no paragraph style of its own (docs/adr ADR 0005, golem-driver ADR 0010)
    noStyle csp = err "G02013" csp "@style は図版のキャプションには付けられません"
    -- the built-in @style alone (root ADR 0471)
    unstyled isBuiltin = \case
      A.Located asp (A.Attributed cs t) | any (isStyleCommand isBuiltin) cs -> do
        mapM_ (\(A.Located csp _) -> noStyle csp) (filter (isStyleCommand isBuiltin) cs)
        let rest = filter (not . isStyleCommand isBuiltin) cs
            t' = joinParagraph <$> t
        pure $ case rest of
          [] -> maybe [] pure t'
          _ -> [A.Located asp (A.Attributed rest t')]
      lb@(A.Located bsp (A.BlockCommand _ _ _ inner)) | isStyleCommand isBuiltin lb -> noStyle bsp >> pure (map joinParagraph inner)
      other -> pure [other]
    joinParagraph = \case
      A.Located psp (A.Paragraph is) -> A.Located psp (A.Paragraph (joinSoftBreaks is))
      other -> other

tikzFigureBlock :: EvalContext -> SrcSpan -> [A.Located A.Argument] -> [A.Located Text] -> M [Block]
tikzFigureBlock ctx sp args ls = do
  (placementErrs, placement) <- figurePlacementArgs ctx sp args
  let tikzLines = [LocatedText lsp t | A.Located lsp t <- ls]
      named k = fmap argText <$> keywordAt k args
      look k = A.locValue <$> named k
      allowed =
        [ "options",
          "alt",
          "caption",
          "width",
          "wrap",
          "rotate",
          "outline",
          "caption-position",
          "caption-align",
          "caption-gap",
          "align",
          "space-before",
          "space-after",
          "split",
          "spread",
          "extent",
          "halftone"
        ]
      keyErrs =
        concatMap
          ( \(A.Located asp a) -> case a of
              A.Keyword (A.Located _ k) _
                | k == "page" -> [diagnostic "G02171" Error asp "TikZ の図版には page を指定できません"]
                | k == "web" -> [diagnostic "G02073" Error asp "TikZ の図版には web を指定できません"]
                | k `elem` allowed -> []
                | otherwise -> [diagnostic "G02069" Error asp ("tikz ブロックに書けないキーです: " <> k)]
              _ -> [diagnostic "G02069" Error asp "tikz ブロックの開始の行には、言語の名前とキーワード引数だけを書けます"]
          )
          args
      wrap = look "wrap" >>= figureWrap
      rotate = look "rotate" == Just "true"
      outline = knownFigureOutline (ctxStyle ctx) wrap (look "outline")
      indErrs = figureIndependentErrors (ctxStyle ctx) sp Nothing (\k -> if k == "web" then Nothing else named k) (isNothing . named)
      wrErrs = figureWrapRotateErrors sp look
      allErrs = placementErrs <> keyErrs <> wrErrs <> indErrs
      mOpts = case keywordAt "options" args of
        Just (A.Located asp v) -> Just (LocatedText asp (argText v))
        Nothing -> Nothing
  caption <- concat <$> sequence [readCaption csp ksp v | A.Located csp (A.Keyword (A.Located ksp "caption") v) <- take 1 (filter isCaption args)]
  mapM_ report allErrs
  pure
    [ block sp (FigureBlock (Figure (FigureTikz tikzLines mOpts) Nothing alt wrap (look "width") caption Nothing rotate False outline placement))
    | null placementErrs,
      null keyErrs,
      null wrErrs,
      not (any fatalFigureDiagnostic indErrs),
      Just alt <- [look "alt"]
    ]
  where
    isCaption (A.Located _ a) = case a of
      A.Keyword (A.Located _ "caption") _ -> True
      _ -> False
    -- the text of caption= as that of @caption; an expanded string is text (root ADR 0782)
    readCaption csp ksp v
      | emptyCaption v = [] <$ err "G02170" (mkSpan (spanFile csp) (spanEnd ksp + 1) (spanEnd csp)) "caption には本文を書きます"
      | otherwise = do
          is <- evalInlines ctx False (A.captionInlines [A.Located csp (A.Positional v)])
          pure [Block csp Nothing Nothing (Paragraph Nothing is)]
    emptyCaption = \case
      A.CaptionArg is -> null is
      A.ProseArg _ is _ -> null is
      A.StringLit t -> T.null (T.strip t)
      _ -> False
