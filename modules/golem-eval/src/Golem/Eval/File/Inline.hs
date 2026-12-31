{- | The inlines and the arguments of the commands in the evaluation of a
file (root ADR 0497), with the calls of the functions of .emet in an
inline, which evaluate inlines in turn.
-}
module Golem.Eval.File.Inline
  ( listedFunction,
    pluginArgs,
    staticPluginNumericArguments,
    functionArgs,
    staticFunctionArguments,
    functionInlineSlots,
    builtinInlineCall,
    builtinBlockedInHeading,
    langTag,
    withSpanLanguage,
    writtenLanguageTagDiagnostic,
    noteNameArgumentDiagnostic,
    labelDefinitionDiagnostic,
    writtenBlockLabelDiagnostic,
    validLabel,
    trimLine,
    blankEnd,
    noteRefs,
    evalInlines,
    evalCellInlines,
    mergeText,
    builtinInlineKeywordSignature,
    builtinKeywordDiagnostics,
    knownBuiltinArguments,
    prepareBuiltinArgs,
    expandBuiltinArgs,
    repeatedKeys,
    prepareArgs,
    spreadsOf,
    styleSpread,
    keywordAt,
    keywords,
    nameArg,
    writtenSymbolReference,
    staticInlineValueDiagnostics,
    argText,
    plainArgValue,
    choiceArgument,
    writtenChoice,
    unconvertedArguments,
    unconvertedDiagnostic,
    evalAnalysed,
    evalAnalysedAll,
    NaturalError (..),
    naturalArg,
    LineRange (..),
    lineRanges,
    numbersArg,
    outOfInt64,
    outOfInt64Diagnostic,
    pluginArgumentsFitInt64,
    outOfInt64Message,
    valueInts,
    intOf,
    styleMathMacroDiags,
  )
where

import Control.Applicative ((<|>))
import Control.Monad (forM, void, when)
import Control.Monad.State.Strict
import Data.ByteString qualified as BS
import Data.Char (chr, isAsciiLower, isDigit, isHexDigit, isSpace, ord)
import Data.Either (lefts, rights)
import Data.Functor ((<&>))
import Data.List (mapAccumL, nub, partition)
import Data.Map.Strict qualified as Map
import Data.Maybe (catMaybes, fromMaybe, isJust, isNothing, listToMaybe, maybeToList)
import Data.Ratio (denominator, numerator)
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Golem.Doc.IR
import Golem.Doc.Plain (deferredInline, inlineTextWith, placedInline)
import Golem.Doc.Unconverted (unconvertedInline, unconvertedMessage)
import Golem.Doc.Url (UrlProblem (..), checkUrl, linkElements, urlProblemMessage)
import Golem.Doc.Validate (langTagMessage)
import Golem.Eval.Analysis (analyse)
import Golem.Eval.Builtin
import Golem.Eval.CitationArgument (CitationArgument (..), CitationKeyword (..), decodeCitationArgument, validateCitationLocatorNames, validateCitationLocatorValue)
import Golem.Eval.Expr
import Golem.Eval.File.Context
import Golem.Eval.File.Functions
import Golem.Eval.Functions
import Golem.Eval.LiteralChecks
import Golem.Eval.Number (exactText, renderIRNumber)
import Golem.Eval.Value
import Golem.Length (Sp (..), readZw)
import Golem.Math.Syntax qualified as MS
import Golem.Parser.AST qualified as A
import Golem.Parser.Lower qualified as A (numberWord)
import Golem.Project.Style.Types (Dim (..), Style (stFonts, stQuotes), oversizedDim, oversizedDimText, parseAki, parseDim)
import Golem.Syntax
import Golem.Syntax.LanguageTag (isLanguageTag)
import Golem.Syntax.OpenType (featureText)
import Golem.Syntax.Span (tokenOrigins, verbatimOrigins)
import Golem.Syntax.Text (isSpaceTab, tshow)
import Golem.Unicode.CharClass (CharClass (..), charClass, isDualCharacter)
import Golem.Unicode.Grapheme (graphemeClusters)
import Golem.Unicode.Kana (voicedKana)
import Numeric (readHex)
import Numeric.Natural (Natural)

-- | A function listed by @import in a space of use, its use noted for the lint (G05003, root ADR 0451).
listedFunction :: Space -> Text -> M (Maybe FunctionRef)
listedFunction space name = do
  r <- gets (Map.lookup (space, name) . stListedFns)
  when (isJust r) (modify' (\s -> s {stListedRefs = Set.insert name (stListedRefs s)}))
  pure r

{- | The arguments of a call of a plugin: a keyword with its name
(docs/adr/0110). A spread is already expanded by 'prepareArgs'
(docs/adr/0112), so a plugin never gets one.
-}
pluginArgs :: EvalContext -> SrcSpan -> [A.Located A.Argument] -> M [Either Diagnostic PluginArg]
pluginArgs ctx sp args = forM (firstKeywords args) $ \(A.Located _ a) -> case a of
  A.Positional v -> fmap PluginPositional <$> argValue ctx sp v
  A.Keyword (A.Located _ k) v -> fmap (PluginKeyword k) <$> argValue ctx sp v
  _ -> pure (Right (PluginPositional VNil))

{- | A resolved plugin receives literal numbers and ranges in the same form
as during evaluation. Do not inspect expressions or expand arguments here.
-}
staticPluginNumericArguments :: EvalContext -> SrcSpan -> [A.Located A.Argument] -> M [Diagnostic]
staticPluginNumericArguments ctx sp args = do
  values <- pluginArgs ctx sp (filter written (firstKeywords args))
  pure (nub (filter isWrittenNumericError (lefts values)) <> [outOfInt64Diagnostic sp | not (pluginArgumentsFitInt64 (rights values))])
  where
    written (A.Located _ argument) = case argument of
      A.Positional (A.Word _) -> True
      A.Keyword _ (A.Word _) -> True
      _ -> False

pluginArgumentsFitInt64 :: [PluginArg] -> Bool
pluginArgumentsFitInt64 = all (all inInt64 . valueInts . pluginArgValue)

isWrittenNumericError :: Diagnostic -> Bool
isWrittenNumericError d =
  diagCode d `elem` map DiagnosticCode ["G02086", "G02091", "G02106", "G02113"]

{- | A plugin receives the first value of a repeated key, as before ADR 0351;
diagnostics are collected from the complete list before this call.
-}
firstKeywords :: [A.Located A.Argument] -> [A.Located A.Argument]
firstKeywords args =
  [ a
  | (i, a) <- zip [0 :: Int ..] args,
    let previous = take i args,
    case a of
      A.Located _ (A.Keyword (A.Located _ k) _) -> k `notElem` [p | A.Located _ (A.Keyword (A.Located _ p) _) <- previous]
      _ -> True
  ]

{- | The values of the arguments of a command of a .emet (docs/adr/0162),
fitted to what it takes: the positional ones, the variable ones as an
array, and the keyword ones in the order of the signature, a left out one
with its default. G02119 for a keyword argument the signature has not,
G02120 for the number of the positional ones, G02121 for a value of
another type. Nothing after an error, which is reported.
-}
functionArgs :: EvalContext -> SrcSpan -> Text -> Params -> [A.Located A.Argument] -> M (Maybe [Value])
functionArgs _ sp name ps args = do
  let positionalTypes = map Just (prPositional ps) <> repeat (prVarargs ps)
  vals <- sequence (snd (mapAccumL readArgument positionalTypes args))
  -- Reuse the static reports at this call's place in the evaluation order.
  staticArity <- gets (Map.lookup sp . stStaticArityErrors)
  let errors = lefts vals <> functionArgumentDiagnostics True staticArity sp name ps args (map (either (const Nothing) (Just . snd)) vals)
  mapM_ report errors
  if not (null errors) || not (null (repeatedKeys args))
    then pure Nothing
    else case sequence vals of
      Left _ -> pure Nothing
      Right vs -> do
        let given = [(k, v) | (Just k, v) <- vs]
            keyword kp = maybe (kpDefault kp) (fromMaybe (kpDefault kp) . fitValue (kpType kp)) (lookup (kpName kp) given)
        case positionalValues ps [v | (Nothing, v) <- vs] of
          Left _ -> pure Nothing
          Right pos -> pure (Just (pos <> map keyword (prKeywords ps)))
  where
    keywordTypes = Map.fromList [(kpName p, kpType p) | p <- prKeywords ps]
    readArgument expected (A.Located at argument) = case argument of
      A.Positional v ->
        let (wanted, rest) = case expected of
              t : ts -> (t, ts)
              [] -> (Nothing, [])
         in (rest, readTyped Nothing wanted v)
      A.Keyword (A.Located _ key) v -> (expected, readTyped (Just key) (Map.lookup key keywordTypes) v)
      _ -> (expected, pure (Right (Nothing, VNil)))
      where
        readTyped key wanted v = fmap (key,) <$> plainArgValueAtType sp wanted (A.Located at v)

{- | Evaluate only argument literals in the static pass. Expressions and
embedded commands are not run, and spreads leave the argument order open.
-}
staticFunctionArguments :: EvalContext -> SrcSpan -> Text -> Params -> [A.Located A.Argument] -> M [Diagnostic]
staticFunctionArguments ctx sp name ps args = do
  let (_, knownArguments) = mapAccumL knownValue True args
  readArguments <- sequence knownArguments
  let values = map fst readArguments
      numericErrors = nub (concatMap snd readArguments)
  pure (numericErrors <> functionArgumentDiagnostics (null (spreadsOf args)) Nothing sp name ps args values)
  where
    knownValue fixedPosition (A.Located asp a) = case a of
      A.Positional v -> (fixedPosition, literal fixedPosition asp v)
      A.Keyword _ v -> (fixedPosition, literal True asp v)
      A.SplatPositional _ -> (False, pure (Nothing, []))
      _ -> (fixedPosition, pure (Nothing, []))
    literal knownPosition asp v
      | isJust (nameArg v) =
          plainArgValue ctx sp (A.Located asp v) >>= \case
            Left d -> pure (Nothing, [d | isWrittenNumericError d])
            Right value -> pure (if knownPosition then Just value else Nothing, [])
      | otherwise = pure (Nothing, [])

functionArgumentDiagnostics :: Bool -> Maybe [Diagnostic] -> SrcSpan -> Text -> Params -> [A.Located A.Argument] -> [Maybe Value] -> [Diagnostic]
functionArgumentDiagnostics checkArity staticArity sp name ps args vals =
  let known = map kpName (prKeywords ps)
      unknown = [(ksp, k) | A.Located _ (A.Keyword (A.Located ksp k) _) <- args, k `notElem` known]
      unknownDiagnostic (ksp, k) = unknownKeywordDiagnostic ksp name known k
      positionalArguments = [(asp, result) | (A.Located asp (A.Positional _), result) <- zip args vals]
      positional = [(i, asp, v) | (i, (asp, Just v)) <- zip [1 ..] positionalArguments]
      positionalCount = length positionalArguments
      requiredCount = length (prPositional ps)
      missingSite = mkSpan (spanFile sp) (spanEnd sp) (spanEnd sp)
      countError = argErrorDiagnostic missingSite name (WrongCount positionalCount requiredCount (isJust (prVarargs ps)))
      countErrors
        | positionalCount < requiredCount =
            [ countError {diagMessage = diagMessage countError <> "。" <> tshow index <> " 番目の位置引数がありません"}
            | index <- [positionalCount + 1 .. requiredCount]
            ]
        | positionalCount > requiredCount && isNothing (prVarargs ps) = [countError]
        | otherwise = []
      positionalTypeErrors =
        [ argErrorDiagnostic asp name (WrongType i expected v)
        | (i, asp, v) <- positional,
          Just expected <- [if i <= requiredCount then Just (prPositional ps !! (i - 1)) else prVarargs ps],
          isNothing (fitValue expected v)
        ]
      keywordValues =
        [ (valueSpan asp ksp, k, v)
        | (A.Located asp (A.Keyword (A.Located ksp k) _), Just v) <- zip args vals
        ]
      keywordTypeErrors =
        [ keywordTypeDiagnostic vsp name k (kpType kp) v
        | (vsp, k, v) <- keywordValues,
          Just kp <- [lookupKeyword k],
          isNothing (fitValue (kpType kp) v)
        ]
   in (if checkArity then map unknownDiagnostic unknown <> fromMaybe countErrors staticArity else []) <> positionalTypeErrors <> keywordTypeErrors
  where
    lookupKeyword k = listToMaybe [kp | kp <- prKeywords ps, kpName kp == k]
    valueSpan asp ksp = mkSpan (spanFile asp) (spanEnd ksp + 1) (spanEnd asp)

-- | An inline command of a .emet (docs/adr/0162); after any error, the function is not called.
functionInline :: EvalContext -> Bool -> SrcSpan -> SrcSpan -> Text -> Text -> [A.Located A.Argument] -> [[A.Located A.Inline]] -> M [Inline]
functionInline ctx inHeading sp nsp ns n args slots =
  functionNamespace "G02022" nsp ns qualified >>= \case
    Left _ -> pure []
    Right (Unloaded why) -> unloadedCall why nsp qualified
    Right (Loaded fns) -> case Map.lookup n (fnInline fns) of
      Nothing -> pure []
      Just f -> callInline ctx inHeading sp qualified f args slots
  where
    qualified = ns <> "." <> n

-- | The call of an inline command of a .emet, by the name it is written with; after any error, the function is not called.
callInline :: EvalContext -> Bool -> SrcSpan -> Text -> InlineFunction -> [A.Located A.Argument] -> [[A.Located A.Inline]] -> M [Inline]
callInline ctx inHeading sp qualified f args slots = do
  vals <- functionArgs ctx sp qualified (ifParams f) args
  case vals of
    Nothing -> pure []
    Just vs
      | Just d <- functionInlineSlots sp qualified f (length slots) -> report d >> pure []
      | otherwise -> do
          slots' <- mapM (evalInlines ctx inHeading) slots
          fuel <- gets stBuiltinFuel
          let (result, warnings, spent) = runInlineWithBudget fuel f vs slots' sp
          modify' (\st -> st {stBuiltinFuel = fmap (max 0 . subtract spent) fuel})
          mapM_ report warnings
          case result of
            Left ds -> mapM_ report ds >> pure []
            Right out -> do
              let out' = map (fillKenten ctx) out
              ok <- outputChecked ctx sp out' []
              pure (if ok then out' else [])

functionInlineSlots :: SrcSpan -> Text -> InlineFunction -> Int -> Maybe Diagnostic
functionInlineSlots sp name f count
  | count == ifSlots f = Nothing
  | otherwise = Just (diagnostic "G02122" Error sp ("散文スロットの数が合いません: " <> name <> " は " <> tshow (ifSlots f) <> " 個の散文スロットを取りますが、" <> tshow count <> " 個あります"))

{- | The tag of [lang] and @lang (docs/adr ADR 0187): one positional
argument, a word or a string, and no keyword argument, else G02131, or
G02116 for one written as an expression or a command (root ADR 0547); a
tag of the form of BCP 47, else G02132. Nothing after an error.
-}
langTag :: SrcSpan -> [A.Located A.Argument] -> M (Maybe Text)
langTag sp args = case langArgument args of
  Just t -> case languageTagDiagnostic sp t of
    Just d -> report d >> pure Nothing
    Nothing -> pure (Just t)
  Nothing -> report (langArgumentDiagnostic sp args) >> pure Nothing

-- | The error of the arguments of [lang] and @lang when they are not one tag written as a word or a string.
langArgumentDiagnostic :: SrcSpan -> [A.Located A.Argument] -> Diagnostic
langArgumentDiagnostic sp args
  | acceptsPositionals (signaturePositionals (inlineSignature BLang)) (length args),
    [A.Located _ (A.Positional _)] <- args =
      diagnostic "G02116" Error sp "lang の言語のタグは語か文字列で書きます"
  | otherwise = diagnostic "G02131" Error sp "lang には言語のタグを一つ書きます"

languageTagDiagnostic :: SrcSpan -> Text -> Maybe Diagnostic
languageTagDiagnostic sp tag
  | isLanguageTag tag = Nothing
  | otherwise = Just (diagnostic "G02132" Error sp (langTagMessage tag))

writtenLanguageTagDiagnostic :: SrcSpan -> [A.Located A.Argument] -> Maybe Diagnostic
writtenLanguageTagDiagnostic sp args = firstWrittenPositional args >>= languageTagDiagnostic sp

{- | Read the first explicit position of a unary command without requiring
that its remaining arguments and body are valid.
-}
firstWrittenPositional :: [A.Located A.Argument] -> Maybe Text
firstWrittenPositional args = listToMaybe [v | A.Located _ (A.Positional v) <- args] >>= nameArg

langArgument :: [A.Located A.Argument] -> Maybe Text
langArgument args
  | acceptsPositionals (signaturePositionals (inlineSignature BLang)) (length args),
    [A.Located _ (A.Positional v)] <- args =
      nameArg v
  | otherwise = Nothing

{- | @[lang タグ: 散文]@ (docs/adr ADR 0187): the prose in a language span;
a slot that is not one is G02038. With a wrong tag the prose stays,
without a span.
-}
langSpan :: EvalContext -> Bool -> SrcSpan -> [A.Located A.Argument] -> [[A.Located A.Inline]] -> M [Inline]
langSpan ctx inHeading sp args slots = do
  tag <- langTag sp args
  case slots of
    [s] -> do
      is <- withSpanLanguage tag (evalInlines ctx inHeading s)
      pure (maybe is (\t -> [Lang sp t is]) tag)
    _ -> err "G02038" sp "lang には散文スロットが一つ必要です" >> pure []

{- | Evaluate inside the span of a language, when there is one (root ADR
0631): the [q] inside take their default marks from it.
-}
withSpanLanguage :: Maybe Text -> M a -> M a
withSpanLanguage Nothing action = action
withSpanLanguage (Just tag) action = do
  outer <- gets stSpanLanguage
  modify' (\s -> s {stSpanLanguage = Just tag})
  out <- action
  modify' (\s -> s {stSpanLanguage = outer})
  pure out

{- | @[q: 散文]@ and @[q "ab": 散文]@ (root ADR 0631): the prose between an
opening and a closing quotation mark. Without an argument the marks are
those of the depth of the nesting (the number of [q] outside, from 0) in
the table of the language of the place: the innermost [lang] or @lang,
else the book's. A [q] with an error in its arguments or its slots puts
the prose alone. Each mark at the opening or the closing bracket of the
command.
-}
quoteSpan :: EvalContext -> Bool -> SrcSpan -> [A.Located A.Argument] -> [[A.Located A.Inline]] -> M [Inline]
quoteSpan ctx inHeading sp args slots = do
  marks <- either (\d -> report d >> pure Nothing) (pure . Just) (quoteMarksArgument sp args)
  mapM_ report (builtinSlotDiagnostic sp BQuote args (length slots))
  depth <- gets stQuoteDepth
  language <- gets (\s -> stSpanLanguage s <|> bookLanguage)
  modify' (\s -> s {stQuoteDepth = depth + 1})
  body <- concat <$> mapM (evalInlines ctx inHeading) slots
  modify' (\s -> s {stQuoteDepth = depth})
  pure $ case (slots, marks) of
    ([_], Just written) ->
      let (open, close) = fromMaybe (defaultQuoteMarks (stQuotes (ctxStyle ctx)) language depth) written
       in mergeText ([quoteMark (at (spanStart sp)) QuoteOpening open] <> body <> [quoteMark (at (spanEnd sp - 1)) QuoteClosing close])
    _ -> body
  where
    at start = mkSpan (spanFile sp) start (start + 1)
    bookLanguage = case Map.lookup "language" (ctxMeta ctx) of
      Just (VString t) -> Just t
      _ -> Nothing

{- | The marks written for [q] (root ADR 0631): none, or one positional
argument, a word or a string of two graphemes. Two positional arguments
or more, or a keyword argument, is G02181; one written as an expression
or a command G02116; a string of other than two graphemes G02182.
-}
quoteMarksArgument :: SrcSpan -> [A.Located A.Argument] -> Either Diagnostic (Maybe (Text, Text))
quoteMarksArgument sp = \case
  [] -> Right Nothing
  [A.Located _ (A.Positional v)] -> case nameArg v of
    Just t
      | [open, close] <- graphemeClusters t -> Right (Just (open, close))
      | otherwise -> Left (diagnostic "G02182" Error sp ("q の引用符は開きと閉じの二つの字で書きます: " <> t))
    Nothing -> Left (diagnostic "G02116" Error sp "q の引用符は語か文字列で書きます")
  [A.Located _ (A.SplatPositional _)] -> Left (diagnostic "G02116" Error sp "q の引用符は語か文字列で書きます")
  _ -> Left (diagnostic "G02181" Error sp "q には引用符の文字列を一つだけ書き、キーワード引数は書きません")

{- | The default marks of [q] at a depth in a language (root ADR 0631):
those of [quotes] of style.toml for the primary language, else 「」 and
『』 for ja and “” and ‘’ for any other, the list repeated from its start.
-}
defaultQuoteMarks :: Map.Map Text [Text] -> Maybe Text -> Int -> (Text, Text)
defaultQuoteMarks quotes language depth = case graphemeClusters (table !! (depth `mod` length table)) of
  [open, close] -> (open, close)
  _ -> ("“", "”")
  where
    primary = T.toLower (T.takeWhile (/= '-') (fromMaybe "" language))
    table = case Map.lookup primary quotes of
      Just marks@(_ : _) -> marks
      _ | primary == "ja" -> ["「」", "『』"]
      _ -> ["“”", "‘’"]

{- | A mark [q] places (root ADR 0631): the text written directly when it
is a bracket or a character of both scripts, so that it is set as that
text; else a 'QuoteMark', set as a bracket of its side.
-}
quoteMark :: SrcSpan -> QuoteSide -> Text -> Inline
quoteMark sp side t = case T.uncons t of
  Just (c, _) | isDualCharacter c || charClass c `elem` [Opening, Closing] -> Text sp t
  _ -> QuoteMark sp side t

-- | The label and note-name diagnostics of written arguments.
labelDefinitionDiagnostic :: SrcSpan -> Diagnostic
labelDefinitionDiagnostic sp =
  diagnostic "G02026" Error sp "@label にはラベルの名前を一つ書きます。名前は英小文字、数字、-、_ で書きます"

referenceLabelDiagnostic :: SrcSpan -> Diagnostic
referenceLabelDiagnostic sp =
  diagnostic "G02026" Error sp "参照にはラベルの名前を一つ書きます。名前は英小文字、数字、-、_ で書きます"

noteLabelDiagnostic :: SrcSpan -> Diagnostic
noteLabelDiagnostic sp =
  diagnostic "G02026" Error sp "注の label にはラベルの名前を一つ書きます。名前は英小文字、数字、-、_ で書きます"

noteNameDiagnostic :: SrcSpan -> Diagnostic
noteNameDiagnostic sp =
  diagnostic "G02142" Error sp "注の名前を一つの語で書きます。名前は英小文字、数字、-、_ で書きます"

-- | G02178: a name of a note of characters it does not take (root ADR 0547).
noteNameCharactersDiagnostic :: SrcSpan -> Diagnostic
noteNameCharactersDiagnostic sp =
  diagnostic "G02178" Error sp "注の名前に使えない字があります。名前は英小文字、数字、-、_ で書きます"

{- | The error of the arguments of a note by name when they are not one
name it takes: G02142 for no name or two, G02116 for one written as an
expression or a command, and G02178 for one of characters it does not take
(root ADR 0547).
-}
noteNameArgumentDiagnostic :: SrcSpan -> [A.Located A.Argument] -> Diagnostic
noteNameArgumentDiagnostic sp = \case
  [A.Located _ (A.Positional v)] -> case nameArg v of
    Just _ -> noteNameCharactersDiagnostic sp
    Nothing -> diagnostic "G02116" Error sp "注の名前は語か文字列で書きます"
  _ -> noteNameDiagnostic sp

writtenBlockLabelDiagnostic :: Text -> SrcSpan -> [A.Located A.Argument] -> [Diagnostic]
writtenBlockLabelDiagnostic command sp args = case command of
  "label" -> bad labelDefinitionDiagnostic
  "note" -> bad noteNameCharactersDiagnostic
  "endnote" -> bad noteNameCharactersDiagnostic
  _ -> []
  where
    bad finding = [finding sp | Just t <- [firstWrittenPositional args], not (validLabel t)]

validLabel :: Text -> Bool
validLabel l = not (T.null l) && T.all (\c -> c `elem` ("-_" :: String) || isAsciiLower c || isDigit c) l

{- | Spaces and tabs at the start and the end of a line are not text,
escaped ones included (golem-parser ADR 0012). It runs before
'A.plainEscapes', so that the 'A.Text' it cuts has no escape in it and its
span shrinks by the characters cut.
-}
trimLine :: [A.Located A.Inline] -> [A.Located A.Inline]
trimLine = trimEnd . trimStart
  where
    trimStart = \case
      (x : rest) | blankEnd x -> trimStart rest
      (A.Located tsp (A.Text t) : rest) ->
        let t' = T.dropWhile isSpaceTab t
            removed = T.length t - T.length t'
            tsp' = cutOrigins tsp t removed (T.length t) (mkSpan (spanFile tsp) (spanStart tsp + removed) (spanEnd tsp))
         in [A.Located tsp' (A.Text t') | not (T.null t')] <> rest
      is -> is
    trimEnd is = case reverse is of
      (x : rest) | blankEnd x -> trimEnd (reverse rest)
      (A.Located tsp (A.Text t) : rest) ->
        let t' = T.dropWhileEnd isSpaceTab t
            remaining = T.length t'
            tsp' = cutOrigins tsp t 0 remaining (mkSpan (spanFile tsp) (spanStart tsp) (spanEnd tsp - (T.length t - remaining)))
         in reverse rest <> [A.Located tsp' (A.Text t') | not (T.null t')]
      _ -> is

-- | A text of spaces and tabs only, or an escaped space or tab.
blankEnd :: A.Located A.Inline -> Bool
blankEnd = \case
  A.Located _ (A.Text t) -> T.all isSpaceTab t
  A.Located _ (A.Escaped c) -> isSpaceTab c
  _ -> False

noteRefs :: A.Located A.Expr -> M ()
noteRefs e = do
  let names = freeNames e
  modify' (\s -> s {stRefs = Set.union (stRefs s) (Set.fromList names)})
  let nsRefs = nsRefsOf e
  modify' (\s -> s {stNsRefs = Map.unionWith Set.union (stNsRefs s) nsRefs})
  -- the names listed by @import that the expression uses (G05003, root ADR 0451)
  modify' $ \s ->
    let listed = Map.keysSet (stListedVars s) <> Set.fromList [n | (ExprSpace, n) <- Map.keys (stListedFns s)]
     in s {stListedRefs = Set.union (stListedRefs s) (Set.intersection listed (Set.fromList (names <> callsOf e)))}
  where
    callsOf (A.Located _ x) = case x of
      A.ECall f xs kws | isNothing (splitNamespace f) -> f : concatMap callsOf (xs <> map (snd . A.locValue) kws)
      A.ECall _ xs kws -> concatMap callsOf (xs <> map (snd . A.locValue) kws)
      A.EArray xs -> concatMap callsOf xs
      A.EHash kvs -> concatMap (callsOf . snd) kvs
      A.EUnary _ a -> callsOf a
      A.EBinary _ a b -> callsOf a <> callsOf b
      A.ERange a b -> callsOf a <> callsOf b
      _ -> []
    nsRefsOf (A.Located _ x) = case x of
      A.EVar name | isJust (nullaryChoice name) -> Map.empty
      A.EVar (ns : n : _) -> Map.singleton ns (Set.singleton n)
      A.EArray xs -> Map.unionsWith Set.union (map nsRefsOf xs)
      A.EHash kvs -> Map.unionsWith Set.union (map (nsRefsOf . snd) kvs)
      -- a function of a .emet uses its namespace (docs/adr/0162)
      A.ECall f xs kws | f `elem` ("FontTag.Tag" : "PathFill.Gradient" : featureConstructorNames) -> Map.unionsWith Set.union (map nsRefsOf (xs <> map (snd . A.locValue) kws))
      A.ECall f xs kws | Just (ns, n) <- splitNamespace f -> Map.unionsWith Set.union (Map.singleton ns (Set.singleton n) : map nsRefsOf (xs <> map (snd . A.locValue) kws))
      A.ECall _ xs kws -> Map.unionsWith Set.union (map nsRefsOf (xs <> map (snd . A.locValue) kws))
      A.EUnary _ a -> nsRefsOf a
      A.EBinary _ a b -> Map.unionWith Set.union (nsRefsOf a) (nsRefsOf b)
      A.ERange a b -> Map.unionWith Set.union (nsRefsOf a) (nsRefsOf b)
      _ -> Map.empty

evalInlines :: EvalContext -> Bool -> [A.Located A.Inline] -> M [Inline]
evalInlines ctx inHeading is = mergeText . concat <$> mapM (evalInline ctx inHeading) (A.plainEscapes is)

{- | The inlines of a table cell (root ADR 0636). A command at the top of
the cell may be [br], [join-left] or [join-up]; a mark of a join with
anything but blanks beside it is G02184 and dropped; a [br] that leaves a
line without content (at the start or the end of the cell, or after
another) is G02057 and dropped.
-}
evalCellInlines :: EvalContext -> [A.Located A.Inline] -> M [Inline]
evalCellInlines ctx is = do
  out <- mergeText . concat <$> mapM top (A.plainEscapes is)
  let marks = concatMap mark out
      rest = filter (\x -> null (mark x) && not (blank x)) out
  joined <- case (marks, rest) of
    ([(_, _, m)], []) -> pure [m]
    ([], _) -> pure out
    _ -> do
      mapM_ (\(s, name, _) -> err "G02184" s (name <> " は表のセルにただ一つの中身として書きます")) marks
      pure (filter (null . mark) out)
  breakLines joined
  where
    top located@(A.Located sp i) = case i of
      A.Command (A.Located _ n) _ _
        | n `elem` ["br", "join-left", "join-up"] -> do
            before <- gets stCellCommand
            modify' (\s -> s {stCellCommand = Just sp})
            out <- evalInline ctx False located
            modify' (\s -> s {stCellCommand = before})
            pure out
      _ -> evalInline ctx False located
    mark :: Inline -> [(SrcSpan, Text, Inline)]
    mark = \case
      x@(JoinLeft s) -> [(s, "[join-left]", x)]
      x@(JoinUp s) -> [(s, "[join-up]", x)]
      _ -> []
    blank = \case
      Text _ t -> T.all isSpace t
      _ -> False
    {- the lines between the breaks: a break is kept when the line just
    before it has content and a line with content comes after it, so of
    breaks written in a row the first is kept and the rest are G02057 -}
    breakLines xs = case splitAtLineBreaks xs of
      [_] -> pure xs
      ls -> do
        let breaks = [s | LineBreak s <- xs]
            full = map (not . all blank) ls
            later = drop 1 (scanr (||) False full)
            kept = zipWith3 (\b before after -> (b, before && after)) breaks full later
            contentLines = [l | (l, True) <- zip ls full]
        mapM_ (\(b, k) -> if k then pure () else err "G02057" b "強制改行の前後に文字がありません") kept
        pure (concat (take 1 contentLines) <> concat (zipWith (\b l -> LineBreak b : l) [b | (b, True) <- kept] (drop 1 contentLines)))

{- | Each run of neighbouring texts joined into one at once (root ADR 0617):
the texts in a row, the range from the start of the first to the end of
the last, and the tables of the texts in a row (root ADR 0609). The range
is checked as 'mkSpan' checks the start of the first with the end of each
other text in turn, and the error is that of the first one that fails.
-}
mergeText :: [Inline] -> [Inline]
mergeText = \case
  Text a x : rest@(Text _ _ : _) ->
    let (run, after) = span isText rest
        pieces = (a, x) : [(b, y) | Text b y <- run]
        start = spanStart a
        end = case [e | e <- map (spanEnd . fst) (drop 1 pieces), start < 0 || e < start] of
          bad : _ -> bad
          [] -> spanEnd (fst (last pieces))
        sp = joinOrigins pieces (mkSpan (spanFile a) start end)
     in seq sp (Text sp (T.concat (map snd pieces)) : mergeText after)
  x : rest -> x : mergeText rest
  [] -> []
  where
    isText = \case
      Text {} -> True
      _ -> False

-- | Whether an expression needs document structure (refers to doc).
usesDoc :: A.Located A.Expr -> Bool
usesDoc e = "doc" `elem` freeNames e

-- | Replace S0 names by their values so that only doc stays free.
substitute :: Env -> A.Located A.Expr -> A.Located A.Expr
substitute en le@(A.Located sp e) = case e of
  A.EVar ("doc" : _) -> le
  A.EVar _ -> either (const le) (valueToExpr le) (evalExpr en le)
  A.EArray xs -> A.Located sp (A.EArray (map (substitute en) xs))
  A.EHash kvs -> A.Located sp (A.EHash [(k, substitute en v) | (k, v) <- kvs])
  A.ECall f xs kws -> A.Located sp (A.ECall f (map (substitute en) xs) [A.Located ksp (k, substitute en v) | A.Located ksp (k, v) <- kws])
  A.EUnary o a -> A.Located sp (A.EUnary o (substitute en a))
  A.EBinary o a b -> A.Located sp (A.EBinary o (substitute en a) (substitute en b))
  A.ERange a b -> A.Located sp (A.ERange (substitute en a) (substitute en b))
  _ -> le

evalInline :: EvalContext -> Bool -> A.Located A.Inline -> M [Inline]
evalInline ctx inHeading (A.Located sp i) = case i of
  -- a text written as it is maps each character to its own bytes (root ADR 0609)
  A.Text t -> pure [Text (verbatimOrigins sp t) t]
  -- evalInlines has made it text already; this is for safety (golem-parser ADR 0010)
  A.Escaped c -> pure [Text (tokenOrigins sp) (T.singleton c)]
  A.SoftBreak -> pure []
  -- the hard breaks of a paragraph are split off before; this one is in a prose slot
  A.HardBreak -> err "G02056" sp "強制改行は段落の中にだけ書けます。コマンドの中では使えません" >> pure []
  A.ErrorInline -> pure []
  A.MathInline src -> do
    macros <- gets stFileMathMacros
    let localMacros = MS.newCommandsWithSpan sp src
        (nodes, diags) = MS.parseMathWithDiags macros src
        ds = map (MS.mathDiagnostic sp) diags
    mapM_ report ds
    when (null ds) $ modify' (\st -> st {stFileMathMacros = Map.union localMacros (stFileMathMacros st)})
    pure [MathInline sp src (MS.nodesToMathExpr nodes)]
  -- a picture of TikZ in the line (root ADR 0786)
  A.TikzInline alt body opts -> case alt of
    Nothing -> err "G02028" sp "図版には alt の代替テキストが必要です" >> pure []
    Just t -> pure [TikzInline sp t (map located body) (located <$> opts)]
    where
      located (A.Located lsp l) = LocatedText lsp l
  A.ProofComment t -> case proofCommentDiagnostic (ctxProfile ctx) sp of
    Just d -> report d >> pure []
    Nothing -> pure [ProofComment sp t]
  A.Expr e -> do
    noteRefs e
    en <- env
    -- the analysis before the evaluation (docs/adr ADR 0102): an expression
    -- with a diagnostic is not evaluated, nor deferred
    case analyse en e of
      Just d -> report d >> pure []
      Nothing -> exprInline en e
  A.Command n args slots -> do
    builtinCommand <- resolvedBuiltinInline ctx (A.locValue n)
    let signature = builtinCommand >>= builtinInlineKeywordSignature
        prepare
          -- what is not [math: …] is one error, whatever its arguments (root ADR 0786)
          | builtinCommand == Just BMath = pure . Just
          | otherwise = maybe prepareArgs (prepareBuiltinArgs (A.locValue n)) signature
    prepare args >>= maybe (pure []) (\args' -> evalCommand ctx inHeading sp n args' slots)
  where
    exprInline en e =
      -- a function of a .emet runs at S0 alone, and doc is no value there (docs/adr/0162)
      if usesDoc e && not (callsFunction e)
        then
          if inHeading
            then err "G02014" sp "見出しの中では doc を参照できません" >> pure []
            else
              let e' = substitute en e
               in -- G02086: a literal past the limit of the evaluator (docs/adr ADR 0101);
                  -- G02091: an integer of the IR out of int64 (golem-doc ADR 0006)
                  if any overLimit (exprNumbers e')
                    then report (tooBigDiagnostic sp) >> pure []
                    else -- keyword arguments here are of functions that take none: errors known now (root ADR 0613)
                      case keywordDiagnostics e of
                        ds@(_ : _) -> mapM_ report ds >> pure []
                        []
                          | all (all inInt64 . ratioInts) (exprNumbers e') -> pure [Deferred sp (DeferredExpr e')]
                          | otherwise -> outOfInt64 sp >> pure []
        else case evalExprAll en e >>= either (Left . pure) Right . embedValue sp of
          Left ds -> mapM_ report ds >> pure []
          Right t -> pure [Text sp t]

-- | An inline command, its repeated keys dropped (golem-parser ADR 0013).
evalCommand :: EvalContext -> Bool -> SrcSpan -> A.Located A.Name -> [A.Located A.Argument] -> [[A.Located A.Inline]] -> M [Inline]
evalCommand ctx inHeading sp (A.Located nsp name) prose slots
  | Just b <- parsed, b `elem` fixedInlineCommands = builtin ctx inHeading sp b prose slots
  | Just o <- parsed, Just pc <- Map.lookup o (phOverrides (ctxPlugins ctx)) = plugin pc
  -- a built-in command a name listed by @import overrides (root ADR 0453, root ADR 0471)
  | Just b <- parsed = listedFunction InlineSpace name >>= maybe (builtin ctx inHeading sp b prose slots) listed
  | Just pc <- pluginCommandName name >>= (`Map.lookup` phCommands (ctxPlugins ctx)) = plugin pc
  | Just (ns, n) <- splitNamespace name = functionInline ctx inHeading sp nsp ns n args slots
  | otherwise =
      -- an inline command listed by @import (root ADR 0451)
      listedFunction InlineSpace name >>= maybe (pure []) listed
  where
    parsed = parseBuiltin name
    -- a command in the place of a built-in one has its values as written (root ADR 0789)
    args = map (fmap A.writtenArgument) prose
    listed = \case
      Loaded fns | Just f <- Map.lookup name (fnInline fns) -> callInline ctx inHeading sp name f args slots
      Unloaded why -> unloadedCall why nsp name
      Loaded _ -> pure []
    plugin pc = do
      vals <- pluginArgs ctx sp args
      slots' <- mapM (evalInlines ctx inHeading) slots
      case sequence vals of
        Left d -> report d >> pure []
        -- G02091: the plugin is not called (golem-doc ADR 0006)
        Right vs | not (pluginArgumentsFitInt64 vs) -> outOfInt64 sp >> pure []
        Right vs -> case pcCall pc vs slots' sp of
          Left ds -> mapM_ report ds >> pure []
          Right (out, ds) -> do
            mapM_ report ds
            ok <- fontRolesChecked ctx sp out []
            pure (if ok then out else [])

{- | A built-in command. A command that takes no prose slot ('takesNoSlot',
golem-eval ADR 0003) reports a slot as G02038, before the arguments, and
after G02014 for a reference in a heading.
-}
builtin :: EvalContext -> Bool -> SrcSpan -> BuiltinInline -> [A.Located A.Argument] -> [[A.Located A.Inline]] -> M [Inline]
builtin ctx inHeading sp b args slots
  | inHeading && builtinBlockedInHeading b = err "G02014" sp "見出しの中では相互参照を使えません" >> pure []
  | takesNoSlot b, Just d <- builtinSlotDiagnostic sp b args (length slots) = report d >> pure []
  | otherwise = builtinWith ctx inHeading sp b args slots

builtinBlockedInHeading :: BuiltinInline -> Bool
builtinBlockedInHeading b = b `elem` [BRefNumber, BRefTitle, BRefPage]

-- | The independent structural checks for a source-level inline call.
builtinInlineCall :: SrcSpan -> BuiltinInline -> [A.Located A.Argument] -> Int -> [Diagnostic]
builtinInlineCall sp b args slots =
  maybe [] pure (builtinSlotDiagnostic sp b args slots)
    <> [d | null (spreadsOf args), Just d <- [builtinInlineArgument sp b args]]

builtinSlotDiagnostic :: SrcSpan -> BuiltinInline -> [A.Located A.Argument] -> Int -> Maybe Diagnostic
builtinSlotDiagnostic sp BMath args count = Just . diagnostic "G02038" Error sp $ case args of
  -- the parser leaves a formula with an alternate text as a command (root ADR 0786)
  [A.Located _ (A.Keyword (A.Located _ "alt") (A.StringLit _))] | count == 1 -> "alt は TikZ の図にだけ書けます"
  _ -> "数式は [math: 式]、図は [math alt=\"…\": 図] と書きます"
builtinSlotDiagnostic sp b args count = case signatureSlots (inlineSignature b) of
  NoSlots | takesNoSlot b && count /= 0 -> bad (name <> " は散文スロットを取りません")
  OneSlot | b /= BDistribute && count /= 1 -> bad (name <> " には散文スロットが一つ必要です")
  OptionalSlot | count > 1 -> bad "link の散文スロットは一つまでです"
  OneOrMoreSlots | count == 0 || not (null args) && null (spreadsOf args) -> bad "cites は引数を取らず、各スロットに単一キーの cite を一つずつ書きます"
  NamedNoteSlot
    | count > 0 && any ordinary args -> bad (name <> " は名前を書くと散文スロットを取りません")
    | count > 1 -> bad (name <> " には散文スロットが一つ必要です")
  _ -> Nothing
  where
    name = builtinName b
    bad = Just . diagnostic "G02038" Error sp
    ordinary (A.Located _ a) = case a of
      A.Positional _ -> True
      A.Keyword (A.Located _ key) _ -> key /= "label"
      _ -> False

builtinInlineArgument :: SrcSpan -> BuiltinInline -> [A.Located A.Argument] -> Maybe Diagnostic
builtinInlineArgument sp b args
  | b == BLang && isNothing (langArgument args) = Just (langArgumentDiagnostic sp args)
  | b == BQuote = either Just (const Nothing) (quoteMarksArgument sp args)
  | not (acceptsPositionals (signaturePositionals (inlineSignature b)) (length args)) = case b of
      BShy -> bad "G02152" "shy は引数を取りません。[shy] とだけ書きます"
      BFill -> bad "G02301" "fill は引数を取りません"
      _ -> Nothing
  | otherwise = Nothing
  where
    bad code = Just . diagnostic code Error sp

-- | Read the named value rule from the signature during evaluation.
builtinNameValueDiagnostic :: EvalContext -> SrcSpan -> BuiltinInline -> Text -> Maybe Diagnostic
builtinNameValueDiagnostic ctx sp command name = do
  argument <- signatureInlineArgument (inlineSignature command)
  rule <- case argument of
    FirstPositionalName r -> Just r
    KeywordName _ r -> Just r
    PositionalUrl -> Nothing
    PositionalLanguageTag -> Nothing
    PositionalAkiAmount -> Nothing
    PositionalDistributeWidth -> Nothing
    RubySizeKeyword _ -> Nothing
    PositionalLabel -> Nothing
    LabelAndNumberForm _ _ -> Nothing
    NoteLabels _ -> Nothing
    IndexRangeKeyword _ -> Nothing
    CitationKeywordValues _ -> Nothing
    NumberTextStyleKeyword _ _ -> Nothing
  inlineNameDiagnostic ctx sp rule name

inlineNameDiagnostic :: EvalContext -> SrcSpan -> NameRule -> Text -> Maybe Diagnostic
inlineNameDiagnostic ctx sp rule = literalNameDiagnostic rule known sp
  where
    known = case rule of
      KentenShapeName -> (`elem` kentenShapes)
      SwatchName -> (`Set.member` ctxSwatches ctx)
      CharacterStyleName -> (`Set.member` ctxCharStyles ctx)

-- | Check written values from the signature without evaluating an expression.
staticInlineValueDiagnostics :: EvalContext -> SrcSpan -> BuiltinInline -> [A.Located A.Argument] -> [[A.Located A.Inline]] -> M [Diagnostic]
staticInlineValueDiagnostics ctx sp command args slots
  | isFontControl command && length slots == 1 && null (spreadsOf args) =
      pure (lefts [fontControl ctx command sp args slots writtenValue])
  where
    writtenValue v@(A.Located _ value) = case value of
      A.CommandArg _ -> Left (fontControlDiagnostic (A.locSpan v) "引数の型が不正です")
      A.CaptionArg _ -> Left (fontControlDiagnostic (A.locSpan v) "引数の型が不正です")
      A.ProseArg {} -> Left (fontControlDiagnostic (A.locSpan v) "引数の型が不正です")
      A.ExprArg (A.Located _ (A.ESymbol name))
        | command == BFontFallback -> Right (Just (FontControlText name))
        | command == BCid, Just font <- keywordAt "font" args, A.locValue font == value -> Right (Just (FontControlText name))
        | otherwise -> Left (fontControlDiagnostic (A.locSpan v) "この引数には Symbol を渡せません")
      _ -> Right (FontControlText <$> nameArg value)
staticInlineValueDiagnostics _ sp BUnconverted args _ =
  pure [either id (uncurry (unconvertedDiagnostic sp)) (unconvertedArguments sp args)]
staticInlineValueDiagnostics _ sp BDakuten _ slots@[_] =
  pure [dakutenDiagnostic sp | isNothing (dakutenText slots)]
staticInlineValueDiagnostics ctx sp command args slots =
  case signatureInlineArgument signature of
    Just (FirstPositionalName rule) ->
      let written = listToMaybe [v | A.Located _ (A.Positional v) <- args]
          reference = case rule of
            SwatchName -> written >>= writtenSymbolReference
            CharacterStyleName -> written >>= writtenSymbolReference
            _ -> written >>= nameArg
       in pure (maybeToList (reference >>= inlineNameDiagnostic ctx sp rule))
    Just (KeywordName key KentenShapeName) ->
      pure [d | Just argument <- [keywordAt key args], Just result <- [writtenKenten sp (A.locValue argument)], Left d <- [result]]
    Just (KeywordName key rule) ->
      pure (maybe [] (nameDiagnostic rule . A.locValue) (keywordAt key args))
    Just PositionalUrl ->
      pure $
        [d | null (spreadsOf args), Left d <- [linkArgument signature sp args slots]]
          <> case positionals of
            A.StringLit url : _ -> maybeToList (linkUrlDiagnostic sp url)
            _ -> []
    Just PositionalLanguageTag ->
      pure (maybeToList (writtenLanguageTagDiagnostic sp args))
    Just PositionalAkiAmount ->
      pure $ case akiAmountArgument sp <$> firstWrittenPositional args of
        Just (Left d) -> [d]
        Just (Right amount) | not (akiAmountInInt64 amount) -> [outOfInt64Diagnostic sp]
        _ -> []
    Just PositionalDistributeWidth ->
      pure $ case firstWrittenPositional args of
        Just t
          | oversizedDim t -> [oversizedDiagnostic sp t]
          | Right amount <- distributeAmount t, not (akiAmountInInt64 amount) -> [outOfInt64Diagnostic sp]
        _ -> []
    Just (RubySizeKeyword key) ->
      pure $ case A.locValue <$> keywordAt key args of
        Just v
          | Just t <- nameArg v, oversizedDim t -> [oversizedDiagnostic sp t]
          | isJust (nameArg v), Right opts <- rubyOptions [(key, v)], Just size <- roSize opts, not (rubySizeInInt64 size) -> [outOfInt64Diagnostic sp]
        _ -> []
    Just PositionalLabel ->
      pure [referenceLabelDiagnostic sp | invalidPosition]
    Just (LabelAndNumberForm key forms) ->
      pure $
        [referenceLabelDiagnostic sp | invalidPosition]
          <> [ d
             | Just argument <- [keywordAt key args],
               isNothing (writtenChoice (A.locValue argument)),
               Just value <- [nameArg (A.locValue argument)],
               Left d <- [numberFormNamed sp forms value]
             ]
    Just (NoteLabels acceptsName) ->
      pure $
        [noteNameCharactersDiagnostic sp | acceptsName, invalidPosition]
          <> [noteLabelDiagnostic sp | Just value <- [keywordAt "label" args >>= nameArg . A.locValue], not (validLabel value)]
    Just (IndexRangeKeyword choices) ->
      pure
        [ diagnostic "G02144" Error sp (indexRangeMessage value)
        | Just argument <- [keywordAt "range" args],
          isNothing (writtenChoice (A.locValue argument)),
          Just value <- [nameArg (A.locValue argument)],
          isNothing (lookup value choices)
        ]
    Just (CitationKeywordValues _) -> do
      keywords' <- mapM (citationKeywordValue ctx signature) [arg | arg@(_, _, _, value) <- citationKeywordArguments args, isJust (nameArg value)]
      pure
        ( concat
            [ either (\d -> [d | isWrittenNumericError d]) (citationValueProblems signature) result
            | Just result <- keywords'
            ]
        )
    Just (NumberTextStyleKeyword key choices) -> do
      number <- case writtenPositionals of
        written@(A.Located _ value) : _ | isJust (nameArg value) -> do
          parsed <- numberTextNumber ctx sp written
          pure [d | Left d <- [parsed], diagCode d == DiagnosticCode "G02019" || isWrittenNumericError d]
        _ -> pure []
      let style = case keywordAt key args of
            Just (A.Located _ value) | isNothing (writtenChoice value), Just t <- nameArg value -> either pure (const []) (numberTextStyle sp choices (Just t))
            _ -> []
      let countWrong = null (spreadsOf args) && not (acceptsPositionals (signaturePositionals signature) (length positionals))
      pure $
        if countWrong
          then numberTextCountDiagnostic sp : filter isWrittenNumericError number
          else number <> style
    Nothing -> pure []
  where
    signature = inlineSignature command
    writtenPositionals = [A.Located asp v | A.Located asp (A.Positional v) <- args]
    positionals = map A.locValue writtenPositionals
    invalidPosition = maybe False (not . validLabel) (firstWrittenPositional args)
    nameDiagnostic rule value = maybeToList (nameArg value >>= inlineNameDiagnostic ctx sp rule)

builtinWith :: EvalContext -> Bool -> SrcSpan -> BuiltinInline -> [A.Located A.Argument] -> [[A.Located A.Inline]] -> M [Inline]
builtinWith ctx inHeading sp b args slots = do
  let pos = [v | A.Located _ (A.Positional v) <- args]
      plainComposition = plainCompositionWith oneSlot
      plainCompositionWith slot constructor = slot $ \xs ->
        if all isPlain xs
          then
            let pieces = [(range, t) | Text range t <- xs]
             in pure [constructor (joinOrigins pieces sp) (T.concat (map snd pieces))]
          else err "G02040" sp (builtinName b <> " の中身は地の文に限ります") >> pure []
      isPlain Text {} = True
      isPlain _ = False
      oneSlot = oneSlotIn ""
      withKnownName name out = case builtinNameValueDiagnostic ctx sp b name of
        Just d -> report d >> pure []
        Nothing -> oneSlot (pure . pure . out)
      -- the slot of a place that takes no [fill] nor [distribute] (root ADR 0491)
      oneSlotIn place k = case builtinSlotDiagnostic sp b args (length slots) of
        Just d -> report d >> pure []
        Nothing -> case slots of
          [s] -> evalInlines ctx inHeading s >>= (if T.null place then pure else withoutFill place) >>= k
          _ -> pure []
  case b of
    -- the built-in character styles (docs/adr ADR 0005)
    BStrong -> oneSlot (pure . pure . CharStyle sp "strong")
    BBold -> oneSlot (pure . pure . CharStyle sp "bold")
    BItalic -> oneSlot (pure . pure . CharStyle sp "italic")
    -- [code: ...] is [style code: ...] (golem-driver ADR 0017)
    BCode -> oneSlot (pure . pure . CharStyle sp "code")
    BKenten -> case keywordAt "shape" args of
      Nothing -> oneSlot (pure . pure . Kenten sp (Just (ctxDefaultKenten ctx)))
      Just argument -> do
        shape <- case writtenKenten sp (A.locValue argument) of
          Just result -> pure result
          Nothing -> do
            value <- plainArgValue ctx sp argument
            pure (value >>= kentenFromValue sp (A.locSpan argument))
        case shape of
          Left d -> report d >> pure []
          Right constructor -> oneSlot (pure . pure . Kenten sp (Just (kentenShapeWire constructor)))
    BColor -> namedStyle withKnownName Color "G02161" "color にはスウォッチの名前を一つ書きます"
    BStyle -> namedStyle withKnownName CharStyle "G02161" "style には文字スタイルの名前を一つ書きます"
    BWarichu -> plainCompositionWith (oneSlotIn "割注") Warichu
    BUpright -> plainComposition Upright
    BTcy -> oneSlotIn "縦中横" $ \case
      [Text range t] -> mapM_ report (tcyNumberNotice sp t) >> pure [Tcy (joinOrigins [(range, t)] sp) (TcyLiteral t)]
      [] -> pure []
      _ -> err "G02040" sp "縦中横の中身は地の文に限ります" >> pure []
    BNumberText -> case [A.Located asp v | A.Located asp (A.Positional v) <- args] of
      [lv]
        | Just (NumberTextStyleKeyword key choices) <- signatureInlineArgument (inlineSignature b) -> do
            val <- numberTextNumber ctx sp lv
            style <- case keywordAt key args of
              Nothing -> pure (Right Nothing)
              Just argument -> choiceArgument ctx sp argument (numberTextStyle sp choices . Just) $ \case
                NumberStyleChoice numberStyle -> Just (Just numberStyle)
                _ -> Nothing
            case (,) <$> val <*> style of
              -- the number (G02019) and the style (G02162) are two causes, each reported (root ADR 0547)
              Left _ -> mapM_ report (lefts [void val, void style]) >> pure []
              Right (n, Just StyleTcy) -> pure [Tcy sp (TcyNumber n)]
              Right (n, st) -> pure [Number sp n st]
      _ -> report (numberTextCountDiagnostic sp) >> pure []
    BRefNumber
      | Just (LabelAndNumberForm key forms) <- signatureInlineArgument (inlineSignature b) -> do
          kind <- maybe (pure (Right RefNumber)) (numberFormArgument ctx sp forms) (keywordAt key args)
          case kind of
            Right k -> refTo k pos
            -- the label (G02026) and the form are two causes, each reported (root ADR 0547)
            Left d -> refTo RefNumber pos >> report d >> pure []
      | otherwise -> refTo RefNumber pos
    BRefTitle -> refTo RefTitle pos
    BRefPage -> refTo RefPage pos
    -- [note: body], or [note name] of the body of @note name (docs/adr/0263); label= gives it a label (root ADR 0422)
    BNote -> noteLabel $ \lbl rest -> case (rest, slots) of
      ([], [_]) -> oneSlot $ \body -> do
        n <- gets ((+ 1) . stNote)
        modify' (\s -> s {stNote = n})
        pure [Note sp n lbl (noteBody sp body)]
      (_ : _, _ : _) -> err "G02038" sp "note は名前を書くと散文スロットを取りません" >> pure []
      ([A.Located _ (A.Positional v)], [])
        | Just name <- nameArg v,
          validLabel name -> namedNoteRef $ do
            n <- gets ((+ 1) . stNote)
            modify' (\s -> s {stNote = n, stNoteRefs = stNoteRefs s <> [(sp, name)]})
            pure [Note sp n lbl []]
      (_, []) -> report (noteNameArgumentDiagnostic sp rest) >> pure []
      _ -> err "G02038" sp (builtinName b <> " には散文スロットが一つ必要です") >> pure []
    -- [endnote: body], or [endnote name] of the body of @endnote name (root ADR 0412), a label as a note (root ADR 0422)
    BEndnote -> noteLabel $ \lbl rest -> case (rest, slots) of
      ([], [_]) -> oneSlot $ \body -> do
        n <- gets ((+ 1) . stEndnote)
        modify' (\s -> s {stEndnote = n})
        pure [Endnote sp n lbl (noteBody sp body)]
      (_ : _, _ : _) -> err "G02038" sp "endnote は名前を書くと散文スロットを取りません" >> pure []
      ([A.Located _ (A.Positional v)], [])
        | Just name <- nameArg v,
          validLabel name -> namedNoteRef $ do
            n <- gets ((+ 1) . stEndnote)
            modify' (\s -> s {stEndnote = n, stEndnoteRefs = stEndnoteRefs s <> [(sp, name)]})
            pure [Endnote sp n lbl []]
      (_, []) -> report (noteNameArgumentDiagnostic sp rest) >> pure []
      _ -> err "G02038" sp (builtinName b <> " には散文スロットが一つ必要です") >> pure []
    BSidenote -> noteLabel $ \lbl _ -> oneSlot $ \body -> do
      n <- gets ((+ 1) . stSidenote)
      modify' (\s -> s {stSidenote = n})
      pure [Sidenote sp n lbl (noteBody sp body)]
    BIndex -> indexMark ctx inHeading sp args slots
    BCite -> cite ctx inHeading (inlineSignature b) sp args
    BCites -> cites ctx inHeading sp args slots
    BRuby -> ruby ctx sp args slots
    BAki -> aki sp args slots
    BKern -> kern sp args slots
    BIvs -> font
    BCid -> font
    BOtFeatures -> font
    BFontAxes -> font
    BFontFallback -> font
    BOutline -> oneSlot (\xs -> pure [Outlined sp xs | not (null xs)])
    BDakuten -> case builtinSlotDiagnostic sp b args (length slots) of
      Just d -> report d >> pure []
      Nothing -> case dakutenText slots of
        Just t -> pure [Text sp t]
        Nothing -> report (dakutenDiagnostic sp) >> pure []
    BLink -> link ctx inHeading (inlineSignature b) sp args slots
    BLang -> langSpan ctx inHeading sp args slots
    BQuote -> quoteSpan ctx inHeading sp args slots
    -- a soft hyphen, as U+00AD written in the source (docs/adr ADR 0272)
    BShy -> marker (Text sp "\xAD")
    -- a space in the line that stretches without bound (root ADR 0491)
    BFill -> marker (Fill sp)
    -- a line break and the marks of the joins, at the top of a table cell only (root ADR 0636)
    BBr -> cellCommand (LineBreak sp) "G02186" "[br] は表のセルの最上位にだけ書けます。段落の中の改行は行末の \\ で書きます"
    BJoinLeft -> cellCommand (JoinLeft sp) "G02184" "[join-left] は表のセルにただ一つの中身として書きます"
    BJoinUp -> cellCommand (JoinUp sp) "G02184" "[join-up] は表のセルにただ一つの中身として書きます"
    BDistribute -> distribute ctx inHeading sp args slots
    -- a tag in place of what an import could not convert (root ADR 0834)
    BUnconverted -> case unconvertedArguments sp args of
      Left d -> report d >> pure []
      Right (raw, source) -> do
        report (unconvertedDiagnostic sp raw source)
        pure [unconvertedInline sp raw source]
    -- builtinSlotDiagnostic is never empty for it
    BMath -> oneSlot (const (pure []))
    BHide
      | [_ : _] <- slots,
        all (\(A.Located _ a) -> case a of A.Keyword {} -> True; _ -> False) args,
        Just width <- maybe (Just (AkiZw 4)) (either (const Nothing) Just . distributeAmount . argText . A.locValue) (keywordAt "width" args),
        akiAmountInInt64 width ->
          pure [HideInline sp width]
      | otherwise -> err "G02346" sp "hide には空でないスロットと、必要に応じて正の width を書きます" >> pure []
  where
    cellCommand x code message =
      gets stCellCommand >>= \case
        Just at | at == sp -> pure [x]
        _ -> err code sp message >> pure []
    namedStyle withKnownName constructor code message = case [A.Located at value | A.Located at (A.Positional value) <- args] of
      [argument] -> case nameArg (A.locValue argument) of
        Just name -> withKnownName name (constructor sp name)
        Nothing ->
          plainArgValue ctx sp argument >>= \case
            Right (VSymbol name) -> withKnownName name (constructor sp name)
            Left d -> report d >> pure []
            _ -> invalidName
      _ -> invalidName
      where
        invalidName = err code sp message >> pure []
    font = case builtinSlotDiagnostic sp b args (length slots) of
      Just d -> report d >> pure []
      Nothing -> do
        values <- traverse readArgument (fontControlArguments args)
        case fontControl ctx b sp args slots (fromMaybe (Right Nothing) . (`lookup` values)) of
          Left d -> report d >> pure []
          Right (Just wrap) -> concat <$> traverse (fmap (pure . wrap) . evalInlines ctx inHeading) slots
          Right Nothing -> pure []
    readArgument (key, v@(A.Located asp value)) =
      (v,) <$> case nameArg value of
        Just text | b /= BFontFallback -> pure (Right (Just (FontControlText text)))
        _ -> do
          result <- plainArgValue ctx sp v
          pure $ do
            val <- result
            let number = b == BCid && isNothing key
                asTextResult = Right . Just . FontControlText
            case val of
              VString text | not number && b /= BFontFallback -> asTextResult text
              VSymbol name | b == BFontFallback -> asTextResult name
              VSymbol name | b == BCid && key == Just "font" -> asTextResult name
              VNat n | number -> asTextResult (tshow n)
              VInt n | number -> asTextResult (tshow n)
              VArray xs@(_ : _)
                | b == BOtFeatures ->
                    Just . FontControlFeatures <$> traverse (asFeature asp) xs
                | b == BFontAxes,
                  key == Just "axes" ->
                    Just . FontControlAxes <$> traverse asAxisCoordinate (zip (arrayArgumentSpans v) xs)
              _ -> Left (fontControlDiagnostic asp "引数の型が不正です")
    asFeature asp = \case
      VChoice (FeatureChoice feature) -> Right feature
      other -> Left (fontControlDiagnostic asp ("ot-features の配列には Feature を並べます。渡された型は " <> typeName other <> " です"))
    asAxisCoordinate (at, val) = case val of
      VArray [VChoice (FontTagChoice tag), number]
        | Just (_, q) <- numberOf number, axisRatioFits q -> Right (at, AxisCoordinate tag q)
      _ -> Left (fontControlDiagnostic at "axes には FontTag と有限な十進数の組を並べます")
    marker out = case builtinInlineArgument sp b args of
      Just d -> report d >> pure []
      Nothing -> pure [out]
    refTo k = \case
      [v] | validLabel (argText v) -> pure [Ref sp k (argText v)]
      _ -> report (referenceLabelDiagnostic sp) >> pure []
    namedNoteRef action = maybe action (\runNote -> runNote sp action) (ctxBuiltinNoteRef ctx)
    -- the label of a note, written label=, by the rule of the characters of @label (root ADR 0422); the other arguments
    noteLabel k = case partition isLabel args of
      ([], rest) -> k Nothing rest
      ([A.Located _ (A.Keyword _ v)], rest) | Just l <- nameArg v, validLabel l -> k (Just l) rest
      -- the note stays, without a label, so that the build reports what comes after it
      (_, rest) -> report (noteLabelDiagnostic sp) >> k Nothing rest
    isLabel = \case
      A.Located _ (A.Keyword (A.Located _ "label") _) -> True
      _ -> False

{- | @[aki 量]@ (docs/adr ADR 0019): one amount, an aki name, zw, a
percentage or an absolute dimension, and no prose slot; otherwise G02055.
No amount, two or more, or a keyword argument is G02165, and a prose
slot G02038 (root ADR 0547).
-}
aki :: SrcSpan -> [A.Located A.Argument] -> [[A.Located A.Inline]] -> M [Inline]
aki sp args slots = case (args, slots) of
  (_, _ : _) -> err "G02038" sp "aki は散文スロットを取りません" >> pure []
  ([A.Located _ (A.Positional v)], []) -> case nameArg v of
    Just t -> case akiAmountArgument sp t of
      Right a | akiAmountInInt64 a -> pure [Aki sp a]
      Right _ -> outOfInt64 sp >> pure []
      Left d -> report d >> pure []
    Nothing -> report (akiDiagnostic sp "aki には量を一つ書きます") >> pure []
  _ -> err "G02165" sp "aki に書く量の数が違います。量を一つだけ書き、キーワード引数は書きません" >> pure []

{- | Both the components of a relative amount and the sp of an absolute
amount are integer fields of the IR (golem-doc ADR 0006).
-}
akiAmountInInt64 :: AkiAmount -> Bool
akiAmountInInt64 = \case
  AkiZw r -> inInt64 (numerator r) && inInt64 (denominator r)
  AkiAbs x -> inInt64 (unSp x)

akiAmountArgument :: SrcSpan -> Text -> Either Diagnostic AkiAmount
akiAmountArgument sp t = case (parseAki t, parseDim t) of
  (Just r, _) -> Right (AkiZw r)
  (_, Just (Abs x)) -> Right (AkiAbs x)
  _ | oversizedDim t -> Left (oversizedDiagnostic sp t)
  _ -> Left (akiDiagnostic sp ("アキの量を読めません: " <> t))

akiDiagnostic :: SrcSpan -> Text -> Diagnostic
akiDiagnostic sp why = diagnostic "G02055" Error sp (why <> "。" <> akiAmounts)

-- | An import and a plugin can each override a built-in inline command.
resolvedBuiltinInline :: EvalContext -> Text -> M (Maybe BuiltinInline)
resolvedBuiltinInline ctx name = case parseBuiltin name of
  Just b | b `elem` fixedInlineCommands -> pure (Just b)
  Just b | Map.notMember b (phOverrides (ctxPlugins ctx)) -> do
    listed <- gets (Map.member (InlineSpace, name) . stListedFns)
    pure (if listed then Nothing else Just b)
  _ -> pure Nothing

{- | Commands whose existing argument validation reports illegal keywords
keep their diagnostics (root ADR 0567). For other commands, the generic
check reports keywords that their evaluators would otherwise ignore.
-}
builtinInlineKeywordSignature :: BuiltinInline -> Maybe CommandSignature
builtinInlineKeywordSignature = \case
  BRuby -> Nothing -- G02157
  BCite -> Nothing -- G02297
  BCites -> Nothing -- G02038
  BNote -> Nothing -- G02038 or G02142
  BEndnote -> Nothing -- G02038 or G02142
  BAki -> Nothing -- G02055
  BLink -> Nothing -- G02124
  BLang -> Nothing -- G02131
  BQuote -> Nothing -- G02181
  BShy -> Nothing -- G02152
  BFill -> Nothing -- G02301
  BDistribute -> Nothing -- G02302
  BMath -> Nothing -- G02038
  b -> Just (inlineSignature b)

{- | The source of a mark and where it was, from the arguments of
@[unconverted "source" source="where"]@ (root ADR 0834). A keyword other
than source is left to the check of the keywords.
-}
unconvertedArguments :: SrcSpan -> [A.Located A.Argument] -> Either Diagnostic (Text, Maybe Text)
unconvertedArguments sp args = case [v | A.Located _ (A.Positional v) <- args] of
  [v]
    | null (spreadsOf args),
      Just raw <- nameArg v,
      not (T.null raw),
      Right source <- unconvertedSource args ->
        Right (raw, source)
  _ -> Left (diagnostic "G02828" Error sp "unconverted には、原文の文字列を一つと、必要に応じて source の文字列を書きます")

-- | The source= of a mark, a text written in the source; Nothing without one.
unconvertedSource :: [A.Located A.Argument] -> Either () (Maybe Text)
unconvertedSource args = maybe (Right Nothing) (maybe (Left ()) (Right . Just) . nameArg . A.locValue) (keywordAt "source" args)

{- | A mark that is left in the manuscript (root ADR 0834): a warning in
dev, an error in prod and with --force-print.
-}
unconvertedDiagnostic :: SrcSpan -> Text -> Maybe Text -> Diagnostic
unconvertedDiagnostic sp raw source =
  (diagnostic "G02827" Warning sp (unconvertedMessage raw source)) {diagFacts = [("unconverted", FactBool True)]}

-- The argument position expects a Kenten value. A quoted spelling is
-- always a legacy name, even when it contains the built-in namespace.
writtenKenten :: SrcSpan -> A.ArgValue -> Maybe (Either Diagnostic KentenShape)
writtenKenten sp = \case
  A.Word name
    | Just constructor <- T.stripPrefix "Kenten." name ->
        Just (maybe (Left (unknownKenten sp name)) Right (kentenConstructor constructor))
  A.Word name -> Just (legacy name)
  A.StringLit name -> Just (legacy name)
  _ -> Nothing
  where
    legacy name = maybe (Left (unknownKenten sp name)) Right (legacyKentenShape name)

unknownKenten :: SrcSpan -> Text -> Diagnostic
unknownKenten sp name = diagnostic "G02039" Error sp ("未知の圏点の形です: " <> name)

kentenFromValue :: SrcSpan -> SrcSpan -> Value -> Either Diagnostic KentenShape
kentenFromValue sp argument = \case
  VChoice (KentenChoice shape) -> Right shape
  VString name -> maybe (Left (unknownKenten sp name)) Right (legacyKentenShape name)
  other -> Left (diagnostic "G02039" Error argument ("shape には Kenten の構築子を渡します。渡された型は " <> typeName other <> " です"))

{- | The text of @[dakuten: ...]@ (root ADR 0673): one kana written as plain
text in the one slot, with its voiced sound mark; Nothing otherwise (G02820).
-}
dakutenText :: [[A.Located A.Inline]] -> Maybe Text
dakutenText = \case
  [xs] -> traverse plain (A.plainEscapes xs) >>= voicedKana . T.concat
  _ -> Nothing
  where
    plain (A.Located _ inline) = case inline of
      A.Text t -> Just t
      _ -> Nothing

dakutenDiagnostic :: SrcSpan -> Diagnostic
dakutenDiagnostic sp = diagnostic "G02820" Error sp "dakuten には濁点を付ける仮名を一字だけ書きます"

isFontControl :: BuiltinInline -> Bool
isFontControl b = b `elem` [BIvs, BCid, BOtFeatures, BFontAxes, BFontFallback]

fontControlDiagnostic :: SrcSpan -> Text -> Diagnostic
fontControlDiagnostic = diagnostic "G02342" Error

fontControlArguments :: [A.Located A.Argument] -> [(Maybe Text, A.Located A.ArgValue)]
fontControlArguments args =
  [(Nothing, A.Located asp value) | A.Located asp (A.Positional value) <- args]
    <> [(Just key, A.Located (valueSpan asp key value) value) | A.Located asp (A.Keyword (A.Located _ key) value) <- args]
  where
    valueSpan asp key = \case
      A.Word text -> clipped (utf8Size text)
      A.StringLit text | spanLength asp == utf8Size key + utf8Size text + 3 -> clipped (utf8Size text + 2)
      A.ExprArg (A.Located at _) -> at
      _ -> asp
      where
        clipped len = asp {spanStart = max (spanStart asp) (spanEnd asp - len)}

utf8Size :: Text -> Int
utf8Size = BS.length . TE.encodeUtf8

data FontControlValue
  = FontControlText !Text
  | FontControlFeatures ![OpenTypeFeature]
  | FontControlAxes ![(SrcSpan, AxisCoordinate)]

data AxisCoordinate = AxisCoordinate !FontTag !Rational

axisRatioFits :: Rational -> Bool
axisRatioFits q =
  all inInt64 [numerator q, denominator q] && stripFactor 5 (stripFactor 2 (denominator q)) == 1
  where
    stripFactor factor value = case quotRem value factor of
      (quotient, 0) -> stripFactor factor quotient
      _ -> value

arrayArgumentSpans :: A.Located A.ArgValue -> [SrcSpan]
arrayArgumentSpans (A.Located at (A.ExprArg (A.Located _ (A.EArray items)))) =
  map A.locSpan items <> repeat at
arrayArgumentSpans arg = repeat (A.locSpan arg)

-- Read the known part of a call. During static checking an expression has
-- no value yet, while the count, slots and other arguments are already known.
fontControl ::
  EvalContext ->
  BuiltinInline ->
  SrcSpan ->
  [A.Located A.Argument] ->
  [[A.Located A.Inline]] ->
  (A.Located A.ArgValue -> Either Diagnostic (Maybe FontControlValue)) ->
  Either Diagnostic (Maybe ([Inline] -> Inline))
fontControl ctx command sp args slots getValue = do
  slot <- case slots of
    [xs] | any hasContent xs -> Right xs
    _ -> Left (bad sp "空でない散文スロットを一つ書きます")
  case (command, pos) of
    (BIvs, [arg]) -> do
      text <- cluster slot
      base <- case T.uncons text of
        Just (c, rest) | T.null rest && not (isSpace c || selector c) -> Right c
        _ -> Left (bad sp "基底文字にはセレクタの付いていない空白以外の一文字を使います")
      vs <- argument arg "異体字セレクタの符号位置が不正です" readSelector
      alt <- fallback
      pure (const <$> (VariationGlyph sp base <$> vs <*> alt))
    (BCid, [arg]) -> do
      text <- cluster slot
      case A.locValue arg of
        A.StringLit _ -> Left (bad (A.locSpan arg) "CID は引用符で囲まずに書きます")
        _ -> pure ()
      cid <- argument arg "CID には 1 から 65535 の十進整数を書きます" readCid
      role <- required "font" "フォントの役割名が空です" nonEmpty
      case role of
        Just (at, name)
          | Map.notMember name (stFonts (ctxStyle ctx)) ->
              Left (unknownFontRole at name)
        _ -> pure ()
      collection <- required "collection" "CID の集合を Registry-Ordering の形式で書きます" readCollection
      pure (makeCid text . (A.locSpan arg,) <$> cid <*> role <*> collection)
    (BOtFeatures, [arg]) -> do
      value <- getValue arg
      features <- traverse (readFeatures arg) value
      alt <- fallback
      pure (OpenTypeFeatures sp <$> features <*> alt)
    (BFontAxes, []) | any (isJust . key) ["instance", "axes"] -> do
      name <- traverse (\arg -> fmap (A.locSpan arg,) <$> argument arg "インスタンス名が空です" nonEmpty) (key "instance")
      axes <- traverse (\arg -> getValue arg >>= traverse (readAxes arg)) (key "axes")
      pure (FontAxes sp <$> sequence name <*> fmap (fromMaybe []) (sequence axes))
    (BFontFallback, []) | not (null named) -> do
      roles <- traverse fallbackRole named
      pure (Just (FontFallback sp (catMaybes roles)))
    _ -> Left (bad sp "引数の数が不正です")
  where
    bad at detail = fontControlDiagnostic at (builtinName command <> " の指定が不正です。 " <> detail)
    named = fontControlArguments args
    pos = [value | (Nothing, value) <- named]
    key k = lookup (Just k) named
    argument arg message parse = do
      written <- textArgument arg
      traverse (maybe (Left (bad (A.locSpan arg) message)) Right . parse) written
    textArgument arg =
      getValue arg
        >>= traverse
          ( \case
              FontControlText text -> Right text
              _ -> Left (bad (A.locSpan arg) "文字列の引数が必要です")
          )
    fallback = case key "fallback" of
      Nothing -> Right (Just Nothing)
      Just arg -> fmap Just <$> argument arg "代替文字は空でない文字列で書きます" nonEmpty
    fallbackRole (Just target, arg) =
      fmap (target,A.locSpan arg,) <$> argument arg "フォントの役割名が空です" nonEmpty
    fallbackRole _ = Left (bad sp "出力先をキーワードで指定します")
    required k message parse = case key k of
      Just arg -> fmap (A.locSpan arg,) <$> argument arg message parse
      Nothing -> Left (bad sp (k <> " は必須です"))
    cluster xs = case traverse plain (A.plainEscapes xs) of
      Just parts | let text = T.concat parts, [_] <- graphemeClusters text, not (T.all isSpace text) -> Right text
      _ -> Left (bad sp "スロットには命令を含まない書記素クラスタを一つ書きます")
    plain (A.Located _ inline) = case inline of
      A.Text t -> Just t
      A.SoftBreak -> Just ""
      _ -> Nothing
    hasContent (A.Located _ inline) = case inline of
      A.Text t -> not (T.all isSpace t)
      A.SoftBreak -> False
      _ -> True
    makeCid text cid role collection _ = DirectCid sp cid role collection text
    nonEmpty t = if T.null (T.strip t) then Nothing else Just t
    readCollection t = case T.splitOn "-" t of
      [registry, ordering] | not (T.null registry || T.null ordering) && not (T.any isSpace t) -> Just t
      _ -> Nothing
    readCid t
      | not (T.null t) && T.all isDigit t,
        let n = T.foldl' (\total c -> min 65536 (10 * total + ord c - ord '0')) 0 t,
        n >= 1 && n <= 65535 =
          Just n
      | otherwise = Nothing
    selector c = c >= '\xFE00' && c <= '\xFE0F' || c >= '\xE0100' && c <= '\xE01EF'
    readSelector t = do
      hex <- T.stripPrefix "U+" t
      case readHex (T.unpack hex) of
        [(n, "")] | T.length hex `elem` [4, 5], T.all isHexDigit hex, let v = chr n, selector v -> Just v
        _ -> Nothing
    readFeatures arg value = do
      features <- case value of
        FontControlFeatures typed -> Right (zip (arrayArgumentSpans arg) typed)
        FontControlText text -> traverse readFeature (locatedCommaValues arg text)
        _ -> Left (bad (A.locSpan arg) "Feature の配列が必要です")
      pure (map (fmap (featureText . featureSetting)) features)
    readFeature (at, text) = case legacyFeature text of
      Just feature -> Right (at, feature)
      Nothing -> Left (bad at "OpenType の機能はタグと値をコンマで区切って指定します")
    readAxes arg value = do
      axes <- case value of
        FontControlAxes typed -> Right typed
        FontControlText text -> traverse readAxisEntry (locatedCommaValues arg text)
        _ -> Left (bad (A.locSpan arg) "軸の座標の配列が必要です")
      let tags = [tag | (_, AxisCoordinate tag _) <- axes]
          duplicates = [(at, tag) | (previous, (at, AxisCoordinate tag _)) <- zip (scanl (flip Set.insert) Set.empty tags) axes, Set.member tag previous]
      case duplicates of
        (at, tag) : _ -> Left (bad at ("軸のタグが重複しています: " <> fontTagText tag))
        [] -> Right [(at, fontTagText tag, q) | (at, AxisCoordinate tag q) <- axes]
    readAxisEntry (at, value) = case readAxis value of
      Just axes -> Right (at, axes)
      Nothing -> Left (bad at "軸は四文字のタグと有限な十進数で指定します")
    readAxis input = do
      let (tagText, rest) = T.breakOn "=" input
      tag <- makeFontTag tagText
      t <- T.stripPrefix "=" rest
      let decimal = fromMaybe t (T.stripPrefix "+" t)
          unsigned = fromMaybe decimal (T.stripPrefix "-" decimal)
      if T.all (\c -> isDigit c || c == '.') unsigned
        then do
          q <- A.numberWord decimal
          if axisRatioFits q then Just (AxisCoordinate tag q) else Nothing
        else Nothing

-- Spans of the elements of a plain quoted list. For an expression or an
-- escaped string use the whole argument, which is the origin of its value.
locatedCommaValues :: A.Located A.ArgValue -> Text -> [(SrcSpan, Text)]
locatedCommaValues (A.Located sp arg) text =
  let pieces = T.splitOn "," text
      locate start written =
        let strippedStart = T.stripStart written
            trimmed = T.stripEnd strippedStart
            first = start + utf8Size written - utf8Size strippedStart
         in (start + utf8Size written + 1, (sp {spanStart = first, spanEnd = first + utf8Size trimmed}, trimmed))
   in case arg of
        A.StringLit _ | spanLength sp == utf8Size text + 2 -> snd (mapAccumL locate (spanStart sp + 1) pieces)
        _ -> [(sp, T.strip piece) | piece <- pieces]

-- | One decimal in zw, or the literal 0 (root ADR 0551).
kern :: SrcSpan -> [A.Located A.Argument] -> [[A.Located A.Inline]] -> M [Inline]
kern sp args slots =
  case ([v | A.Located _ (A.Positional v) <- args], slots) of
    ([A.Word text], [])
      | Just q <- amount text,
        isJust (readZw q),
        inInt64 (numerator q),
        inInt64 (denominator q) ->
          pure [Kern sp q | null [() | A.Located _ (A.Keyword _ _) <- args]]
    _ -> err "G02340" sp "kern には符号付きの zw の十進数か単位のない 0 を一つ書きます。散文スロットは使えません" >> pure []
  where
    amount "0" = Just 0
    amount t = do
      decimal <- T.stripSuffix "zw" t
      let numeric = T.all (\c -> isDigit c || c == '.')
      case T.uncons decimal of
        Just ('+', unsigned) | numeric unsigned -> A.numberWord unsigned
        Just ('-', unsigned) | numeric unsigned -> A.numberWord decimal
        _ | numeric decimal -> A.numberWord decimal
        _ -> Nothing

numberTextCountDiagnostic :: SrcSpan -> Diagnostic
numberTextCountDiagnostic sp = diagnostic "G02019" Error sp "number-text には数値を一つ書きます"

numberTextNumber :: EvalContext -> SrcSpan -> A.Located A.ArgValue -> M (Either Diagnostic Rational)
numberTextNumber ctx sp arg = do
  parsed <- plainArgValue ctx sp arg
  pure $ do
    value <- parsed
    case numberOf value of
      Just (_, n) | inInt64 (numerator n) && inInt64 (denominator n) -> Right n
      Just _ -> Left (outOfInt64Diagnostic sp)
      _ -> Left (diagnostic "G02019" Error sp "number-text に渡せるのは数値だけです")

numberTextStyle :: SrcSpan -> [(Text, NumberStyle)] -> Maybe Text -> Either Diagnostic (Maybe NumberStyle)
numberTextStyle _ _ Nothing = Right Nothing
numberTextStyle sp choices (Just t) =
  case lookup t choices of
    Just style -> Right (Just style)
    Nothing -> Left (diagnostic "G02162" Error sp ("style は kanji、kanji-digits、tcy のいずれかです: " <> t))

{- | @[link "URL": 文字]@ (docs/adr ADR 0182): one positional argument, a
string literal or an expression of a string, and no keyword argument;
otherwise G02124; one URL that is no string is G02176 (root ADR 0547),
with a hint to quote a URL written as a word before a slot that starts
with //. A URL that fails the checks is G02125, G02126
or G02127, and an element inside that is a link itself G02128; then no
link is made. Without a slot, the text is the URL in the character
style url.
-}
link :: EvalContext -> Bool -> CommandSignature -> SrcSpan -> [A.Located A.Argument] -> [[A.Located A.Inline]] -> M [Inline]
link ctx inHeading signature sp args slots = case slots of
  _ : _ : _ -> err "G02038" sp "link の散文スロットは一つまでです" >> pure []
  _ -> case linkArgument signature sp args slots of
    Left d -> report d >> pure []
    Right (WrittenUrl u) -> build u
    Right (ComputedUrl expression) ->
      argValue ctx sp (A.ExprArg expression) >>= \case
        Right (VString u) -> build u
        Right _ -> report (linkUrlNotStringDiagnostic sp args slots) >> pure []
        Left d -> report d >> pure []
  where
    build u = case linkUrlDiagnostic sp u of
      Just d -> report d >> pure []
      Nothing -> do
        body <- case slots of
          [s] -> evalInlines ctx inHeading s
          _ -> pure [CharStyle sp "url" [Text sp u]]
        case linkElements body of
          [] -> pure [Link sp u body]
          es -> mapM_ (\e -> err "G02128" sp ("リンクの中にリンクになる要素は置けません: " <> e)) es >> pure []

data LinkArgument = WrittenUrl !Text | ComputedUrl !(A.Located A.Expr)

linkArgument :: CommandSignature -> SrcSpan -> [A.Located A.Argument] -> [[A.Located A.Inline]] -> Either Diagnostic LinkArgument
linkArgument signature sp args slots
  | signatureInlineArgument signature == Just PositionalUrl,
    acceptsPositionals (signaturePositionals signature) (length args),
    [A.Located _ (A.Positional value)] <- args = case value of
      A.StringLit u -> Right (WrittenUrl u)
      A.ExprArg expression -> Right (ComputedUrl expression)
      _ -> Left (linkUrlNotStringDiagnostic sp args slots)
  | otherwise = Left (linkArgumentDiagnostic sp)

-- | G02124: the arguments of a link are not one URL.
linkArgumentDiagnostic :: SrcSpan -> Diagnostic
linkArgumentDiagnostic sp = diagnostic "G02124" Error sp "link の引数が誤っています"

-- | G02176: the URL of a link is no string (root ADR 0547).
linkUrlNotStringDiagnostic :: SrcSpan -> [A.Located A.Argument] -> [[A.Located A.Inline]] -> Diagnostic
linkUrlNotStringDiagnostic sp args slots = diagnostic "G02176" Error sp ("link の URL は文字列で書きます" <> hint)
  where
    -- [link https://...: ...]: the : after the scheme opened the slot
    hint = case (args, slots) of
      ([A.Located _ (A.Positional (A.Word _))], [A.Located _ (A.Text t) : _])
        | "//" `T.isPrefixOf` t -> "。URL は \"https://...\" のように引用符で囲みます"
      _ -> ""

linkUrlDiagnostic :: SrcSpan -> Text -> Maybe Diagnostic
linkUrlDiagnostic sp u = do
  problem <- checkUrl u
  let code = case problem of
        UrlMalformed -> "G02125"
        UrlScheme -> "G02126"
        UrlHost -> "G02127"
  pure (diagnostic code Error sp (urlProblemMessage problem u))

{- | @[distribute 幅: 語句]@ (root ADR 0491): one positional argument, a
dimension greater than 0 whose zw is the size of the type there, and one
prose slot of a phrase that is not empty; otherwise G02302, the phrase,
if there is one, put as it is. A fill, a distribute and a line break in
the phrase are G02303 ('withoutFill').
-}
distribute :: EvalContext -> Bool -> SrcSpan -> [A.Located A.Argument] -> [[A.Located A.Inline]] -> M [Inline]
distribute ctx inHeading sp args slots = case slots of
  [s] -> do
    phrase <- evalInlines ctx inHeading s >>= withoutFillIn True "distribute の語句"
    if all blank phrase
      then wrong "distribute には語句を書きます" []
      else case width of
        Right w
          | akiAmountInInt64 w -> pure [Distribute sp w phrase]
          | otherwise -> outOfInt64 sp >> pure phrase
        Left _ | Just t <- written, oversizedDim t -> report (oversizedDiagnostic sp t) >> pure phrase
        Left why -> wrong why phrase
  _ -> case width of
    Left why -> wrong why []
    Right _ -> wrong "distribute には語句を書きます" []
  where
    width = case args of
      [A.Located _ (A.Positional _)] | Just t <- written -> distributeAmount t
      _ -> Left "distribute には幅を一つ書きます"
    written = case args of
      [A.Located _ (A.Positional v)] -> nameArg v
      _ -> Nothing
    blank = \case
      Text _ t -> T.all isSpaceTab t
      _ -> False
    wrong why phrase = err "G02302" sp (why <> "。[distribute 5zw: 語句] のように、幅を一つと語句を書きます") >> pure phrase

distributeAmount :: Text -> Either Text AkiAmount
distributeAmount t = case parseDim t of
  Just (Zw r) | r > 0 -> Right (AkiZw r)
  Just (Abs x) | x > 0 -> Right (AkiAbs x)
  Just _ -> nonPositive
  Nothing
    | Just rest <- T.stripPrefix "-" t, isJust (parseDim rest) -> nonPositive
    | otherwise -> Left ("幅を読めません: " <> t)
  where
    nonPositive = Left ("幅は 0 より大きくします: " <> t)

{- | The inlines of a place that takes no [fill] nor [distribute] (root ADR
0491), at any depth: G02303 for each, a fill left out and a distribute
put as its phrase, the texts joined again.
-}
withoutFill :: Text -> [Inline] -> M [Inline]
withoutFill = withoutFillIn False

{- | 'withoutFill', and with @True@, the phrase of a distribute: a line
break is G02303 there too, and left out.
-}
withoutFillIn :: Bool -> Text -> [Inline] -> M [Inline]
withoutFillIn phrase place = fmap (mergeText . concat) . mapM one
  where
    go = withoutFillIn phrase place
    one = \case
      Fill s -> err "G02303" s (place <> "には fill を置けません") >> pure []
      Distribute s _ xs -> err "G02303" s (place <> "には distribute を置けません") >> go xs
      LineBreak s | phrase -> err "G02303" s (place <> "には強制改行を置けません") >> pure []
      Kenten s sh xs -> pure . Kenten s sh <$> go xs
      Color s c xs -> pure . Color s c <$> go xs
      CharStyle s c xs -> pure . CharStyle s c <$> go xs
      OpenTypeFeatures s features fallback xs -> pure . OpenTypeFeatures s features fallback <$> go xs
      FontAxes s instanceName axes xs -> pure . FontAxes s instanceName axes <$> go xs
      FontFallback s roles xs -> pure . FontFallback s roles <$> go xs
      Outlined s xs -> pure . Outlined s <$> go xs
      Link s u xs -> pure . Link s u <$> go xs
      Lang s l xs -> pure . Lang s l <$> go xs
      Resolved s k l xs -> pure . Resolved s k l <$> go xs
      x -> pure [x]

-- | What the amount of an [aki] may be (the message of G02055).
akiAmounts :: Text
akiAmounts = "量には、ベタ、全角、二分、三分、四分、五分、六分、八分、二分四分のどれか、単位のない 0、0.2zw のような zw、25% のような百分率、1mm のような寸法のどれかを書きます"

plainText :: [Inline] -> Maybe Text
plainText is = T.concat <$> traverse (\case Text _ t -> Just t; _ -> Nothing) is

data RubyReading = RubyReading
  { readingSpan :: !SrcSpan,
    readingText :: !Text,
    readingMarks :: [Maybe Text]
  }

rubyReading :: SrcSpan -> [Inline] -> Maybe RubyReading
rubyReading sp xs = do
  chunks <- traverse readPart xs
  let pieces = concatMap fst chunks
      marks = concatMap snd chunks
  pure (RubyReading (joinOrigins pieces sp) (T.concat (map snd pieces)) (if all isNothing marks then [] else marks))
  where
    readPart (Text range t) = Just ([(range, t)], replicate (T.length t) Nothing)
    readPart (Kenten _ shape ys) = do
      t <- plainText ys
      pure ([(range, text) | Text range text <- ys], replicate (T.length t) (Just (fromMaybe "sesame" shape)))
    readPart _ = Nothing

-- | The dimensions cross the same int64 boundary as the rest of the IR.
rubySizeInInt64 :: RubySize -> Bool
rubySizeInInt64 = \case
  RubySizeAbsolute n -> inInt64 (unSp n)
  RubySizeRelative r -> all inInt64 (ratioInts r)

{- | The overrides of a ruby (root ADR 0379): side is before or after, the
reading on the other side is the argument other (root ADR 0511).
-}
rubyOptions :: [(Text, A.ArgValue)] -> Either Text RubyOptions
rubyOptions kw = do
  case [k | (k, _) <- kw, k `notElem` ["side", "overhang-side", "size", "align", "other"]] of
    k : _ -> Left ("ruby の未知の指定です: " <> k)
    [] -> pure ()
  side <- case value "side" of
    Just "both" -> Left "ruby の side は before か after です。反対側の読みは other= に書きます"
    _ -> choice "side" RubyBefore [("before", RubyBefore), ("after", RubyAfter)]
  overhang <- choice "overhang-side" RubyOverhangBoth [("none", RubyOverhangNone), ("start", RubyOverhangStart), ("end", RubyOverhangEnd), ("both", RubyOverhangBoth)]
  size <- case value "size" of
    Nothing -> Right Nothing
    Just t -> case parseDim t of
      Just (Abs n) | n > 0 -> Right (Just (RubySizeAbsolute n))
      Just (Zw n) | n > 0 -> Right (Just (RubySizeRelative n))
      _ -> Left "ruby の size は正の寸法です"
  align <- case value "align" of
    Nothing -> Right Nothing
    Just t | t `elem` ["center", "start", "1-2-1", "0-1-0"] -> Right (Just t)
    _ -> Left "ruby の align は center、start、1-2-1、0-1-0 のいずれかです"
  pure (RubyOptions side overhang size align [] [])
  where
    value k = argText <$> lookup k kw
    choice k def options = case value k of
      Nothing -> Right def
      Just t -> maybe (Left ("ruby の " <> k <> " の値が不正です: " <> t)) Right (lookup t options)

{- | A ruby (root ADR 0511): the reading in its one positional argument, the
base in its one slot, the reading on the other side in other. Another
number of positional arguments is G02304 and of slots G02038, both when
both are wrong; the ruby is set only without an error. The readings are
text and kenten, as in prose; another inline is G02043, an empty other
G02317. A / splits nothing.
-}
ruby :: EvalContext -> SrcSpan -> [A.Located A.Argument] -> [[A.Located A.Inline]] -> M [Inline]
ruby ctx sp args slots = do
  kw <- keywords ctx args
  let positional = [(asp, v) | A.Located asp (A.Positional v) <- args]
  when (length positional /= 1) $
    err "G02304" sp "ruby には読みを位置引数に一つ書き、親文字を : の後に書きます（[ruby よみ: 親文字]）。旧記法は golem migrate で書き換えられます"
  when (length slots /= 1) $ err "G02038" sp "ruby には散文スロットが一つ必要です"
  options <- case rubyOptions kw of
    Left _ | Just t <- argText <$> lookup "size" kw, oversizedDim t -> report (oversizedDiagnostic sp t) >> pure Nothing
    Left message -> err "G02157" sp message >> pure Nothing
    Right o
      | maybe True rubySizeInInt64 (roSize o) -> pure (Just o)
      | otherwise -> outOfInt64 sp >> pure Nothing
  reading <- case positional of
    [(asp, v)] -> readingOf asp v
    _ -> pure Nothing
  other <- case [(asp, v) | A.Located asp (A.Keyword (A.Located _ "other") v) <- args] of
    [] -> pure (Just Nothing)
    (asp, v) : _ ->
      readingOf asp v >>= \case
        Just r | T.null (readingText r) -> err "G02317" asp "ruby の other には空でない読みを書きます" >> pure Nothing
        r -> pure (Just <$> r)
  -- no [fill] nor [distribute] in the base (root ADR 0491)
  base <- case slots of
    [s] ->
      evalInlines ctx False s >>= withoutFill "ルビの親文字" >>= withoutRubyKerns >>= \xs -> case traverse noRuby xs of
        Nothing -> err "G02016" sp "ルビの中にルビは入れられません" >> pure Nothing
        b -> pure b
    _ -> pure Nothing
  pure $ case (base, reading, other, options) of
    (Just b, Just r, Just o, Just opts)
      | length positional == 1 ->
          let origins = joinOrigins [(readingSpan part, readingText part) | part <- r : maybeToList o] sp
              rubyOpts = opts {roReadingKenten = readingMarks r, roOtherKenten = maybe [] readingMarks o}
           in [Ruby origins () (RubyAnnotation b (readingText r) (readingText <$> o) rubyOpts)]
    _ -> []
  where
    -- a reading as prose: text and kenten, without [fill] nor [distribute]
    readingOf asp v =
      evalInlines ctx False (argInlines asp v) >>= withoutFill "ルビの読み" >>= withoutRubyKerns >>= \xs -> case rubyReading asp xs of
        Nothing -> err "G02043" asp "ルビの読みは地の文に限ります" >> pure Nothing
        r -> pure r

{- | A reading has no inline IR, so report the forbidden kern before
turning it into text. Use the same rule for the base (root ADR 0551).
-}
withoutRubyKerns :: [Inline] -> M [Inline]
withoutRubyKerns = fmap concat . mapM one
  where
    one = \case
      Kern sp _ -> err "G02341" sp "kern は同じ段落で隣り合う二文字の境界に書きます" >> pure []
      Kenten sp sh xs -> pure . Kenten sp sh <$> withoutRubyKerns xs
      Color sp c xs -> pure . Color sp c <$> withoutRubyKerns xs
      CharStyle sp n xs -> pure . CharStyle sp n <$> withoutRubyKerns xs
      OpenTypeFeatures sp features fallback xs -> pure . OpenTypeFeatures sp features fallback <$> withoutRubyKerns xs
      FontAxes sp instanceName axes xs -> pure . FontAxes sp instanceName axes <$> withoutRubyKerns xs
      FontFallback sp roles xs -> pure . FontFallback sp roles <$> withoutRubyKerns xs
      Outlined sp xs -> pure . Outlined sp <$> withoutRubyKerns xs
      Link sp u xs -> pure . Link sp u <$> withoutRubyKerns xs
      Lang sp l xs -> pure . Lang sp l <$> withoutRubyKerns xs
      x -> pure [x]

{- | The value of an argument as prose (root ADR 0511): a word and a string
are text, a command and an expression themselves.
-}
argInlines :: SrcSpan -> A.ArgValue -> [A.Located A.Inline]
argInlines asp = \case
  A.Word t -> [A.Located asp (A.Text t)]
  A.StringLit t -> [A.Located asp (A.Text t)]
  A.CommandArg i -> [i]
  A.CaptionArg is -> is
  A.ProseArg _ is _ -> is
  A.ExprArg e -> [A.Located asp (A.Expr e)]

{- | [index] (root ADR 0511): the term of the main entry in the slot, its
reading in reading, the subentry in sub and sub-reading, and the target of
a reference in see and see-sub. A slash is literal (root ADR 0544). The
terms are inlines as in the text; the readings and the targets are
characters (root ADR 0789).
-}
indexMark :: EvalContext -> Bool -> SrcSpan -> [A.Located A.Argument] -> [[A.Located A.Inline]] -> M [Inline]
indexMark ctx inHeading sp args slots = case slots of
  [s] -> do
    kw <- keywords ctx args
    term <- evalInlines ctx inHeading s
    values <- forM [(k, asp, v) | A.Located asp (A.Keyword (A.Located _ k) v) <- args] $ \(k, asp, v) -> do
      mapM_ report (case v of A.ProseArg _ _ ds -> ds; _ -> [])
      (,) k <$> evalInlines ctx inHeading (argInlines asp v)
    let given k = lookup k values
        word k = plainText <$> given k
        -- a text known only with the numbers of the book is no target
        target k = (\is -> if any placedInline is || any deferredInline is then Nothing else Just (foldMap (inlineTextWith renderIRNumber) is)) <$> given k
        present k = isJust (lookup k kw)
        terms = term : maybe [] pure (given "sub")
        emptyTerm is = not (any deferredInline is) && T.null (foldMap (inlineTextWith renderIRNumber) is)
    result <- case word "reading" of
      Nothing -> err "G02020" sp "索引には reading が必要です" >> pure Nothing
      Just reading
        | any (any placedInline) terms -> err "G02041" sp "索引の語には、注、索引の印、引用、相互参照、改行を書けません" >> pure Nothing
        | present "sub" /= present "sub-reading" -> err "G02042" sp "索引の sub と sub-reading は両方を書くか、両方を書きません" >> pure Nothing
        | any emptyTerm terms || any (maybe True T.null) (reading : maybe [] pure (word "sub-reading")) -> err "G02163" sp "索引の語と読みは空にできません" >> pure Nothing
        | otherwise -> do
            let readings = fromMaybe "" reading : maybe [] (pure . fromMaybe "") (word "sub-reading")
            range <- traverse (\argument -> choiceArgument ctx sp argument readRange indexRange) (keywordAt "range" args)
            case indexKindOf sp range (target "see") (target "see-sub") of
              Right k -> pure (Just (IndexEntry terms readings k))
              Left d -> report d >> pure Nothing
    pure [IndexMark sp e | Just e <- [result]]
  _ -> err "G02038" sp "index には散文スロットが一つ必要です" >> pure []
  where
    readRange name = maybe (Left (diagnostic "G02144" Error sp (indexRangeMessage name))) Right (lookup name indexRangeValues)
    indexRange (IndexRangeChoice kind) = Just kind
    indexRange _ = Nothing

{- | G02077 for each keyword argument whose key a keyword argument before it
already has (golem-parser ADR 0013). A keyword splat is not expanded yet,
so it has no keys.
-}
duplicateKeys :: [A.Located A.Argument] -> [Diagnostic]
duplicateKeys args = [diagnostic "G02077" Error asp ("同じキーを二度書いています: " <> k) | (asp, k) <- repeatedKeys args]

-- | The keyword arguments whose key comes before them, with their keys.
repeatedKeys :: [A.Located A.Argument] -> [(SrcSpan, Text)]
repeatedKeys args = [(asp, k) | (i, (asp, k)) <- zip [0 :: Int ..] keyed, k `elem` map snd (take i keyed)]
  where
    keyed = [(asp, k) | A.Located asp (A.Keyword (A.Located _ k) _) <- args]

-- | Report every repeated keyword while retaining every occurrence (ADR 0351 I7).
uniqueKeys :: [A.Located A.Argument] -> M [A.Located A.Argument]
uniqueKeys args = do
  mapM_ report (duplicateKeys args)
  pure args

{- | The arguments of a command with *[式] and **[式] spread (docs/adr ADR 0112)
and the repeated keys reported ('uniqueKeys'). Each element of a spread is
the argument written as a literal: a string as a string literal, another
value as [= value]; the keys of a hash in code point order. A spread of
the wrong type is G02111 or G02112 at the spread; then, as for an error of
its expression, Nothing: the command is not run.
-}
prepareArgs :: [A.Located A.Argument] -> M (Maybe [A.Located A.Argument])
prepareArgs args = expandArgs (const (const (pure ()))) args >>= traverse uniqueKeys

-- | The explicitly written keywords have a name span in the source.
builtinKeywordDiagnostics :: Text -> CommandSignature -> [A.Located A.Argument] -> [Diagnostic]
builtinKeywordDiagnostics name signature args =
  [ diagnostic "G02339" Error ksp (name <> " に指定できないキーワード引数です: " <> key)
  | A.Located _ (A.Keyword (A.Located ksp key) _) <- args,
    key `notElem` signatureKeywords signature
  ]

knownBuiltinArguments :: CommandSignature -> [A.Located A.Argument] -> [A.Located A.Argument]
knownBuiltinArguments signature = filter $ \case
  A.Located _ (A.Keyword (A.Located _ key) _) -> key `elem` signatureKeywords signature
  _ -> True

-- | Remove unknown keys before checking duplicates and evaluating the known arguments.
prepareBuiltinArgs :: Text -> CommandSignature -> [A.Located A.Argument] -> M (Maybe [A.Located A.Argument])
prepareBuiltinArgs name signature args = do
  expanded <- expandBuiltinArgs name signature args
  case expanded of
    Nothing -> pure Nothing
    Just values
      -- [kern] suppresses the kern when any keyword was supplied.
      | name == "kern" -> pure expanded
      | otherwise -> do
          let known = knownBuiltinArguments signature values
          unique <- uniqueKeys known
          if maybe False isFontControl (parseBuiltin name) && length unique /= length values
            then pure Nothing
            else pure (Just unique)

-- | Only keywords from a spread need a diagnostic during evaluation.
expandBuiltinArgs :: Text -> CommandSignature -> [A.Located A.Argument] -> M (Maybe [A.Located A.Argument])
expandBuiltinArgs name signature = expandArgs checkSpread
  where
    checkSpread original expanded = case A.locValue original of
      A.SplatKeyword _ -> mapM_ report (builtinKeywordDiagnostics name signature expanded)
      _ -> pure ()

expandArgs :: (A.Located A.Argument -> [A.Located A.Argument] -> M ()) -> [A.Located A.Argument] -> M (Maybe [A.Located A.Argument])
expandArgs check args = fmap concat . sequence <$> mapM checked args
  where
    checked arg = do
      expanded <- one arg
      mapM_ (check arg) expanded
      pure expanded
    one la@(A.Located asp a) = case a of
      A.SplatPositional e -> withValue e $ \case
        VArray xs -> Right [A.Located asp (A.Positional (literalArg e x)) | x <- xs]
        v -> Left (diagnostic "G02111" Error asp ("*[式] の値は配列でなければなりません: " <> typeName v))
      A.SplatKeyword e -> withValue e $ \case
        VHash m -> Right [A.Located asp (A.Keyword (A.Located asp k) (literalArg e x)) | (k, x) <- Map.toAscList m]
        v -> Left (diagnostic "G02112" Error asp ("**[式] の値は連想配列でなければなりません: " <> typeName v))
      _ -> pure (Just [la])
    withValue e k = do
      noteRefs e
      en <- env
      case evalAnalysed en e >>= k of
        Left d -> report d >> pure Nothing
        Right xs -> pure (Just xs)
    literalArg e = \case
      VString s -> A.StringLit s
      VSymbol s -> A.ExprArg (A.Located (A.locSpan e) (A.ESymbol s))
      v -> A.ExprArg (valueToExpr e v)

-- | The spans of the arguments *[式] and **[式].
spreadsOf :: [A.Located A.Argument] -> [SrcSpan]
spreadsOf args = [asp | A.Located asp a <- args, isSpread a]
  where
    isSpread = \case
      A.SplatPositional _ -> True
      A.SplatKeyword _ -> True
      _ -> False

{- | G02114 for @style: whether its body keeps its lines is decided from
the name before the evaluation, so the name is not spread (docs/adr ADR
0112). One for each spread, in the order written (docs/adr ADR 0143).
-}
styleSpread :: SrcSpan -> Diagnostic
styleSpread sp = diagnostic "G02114" Error sp "@style は評価の前に読むので、*[式] と **[式] を書けません"

{- | A citation (docs/adr/0266): every positional argument a key of the
bibliography in the order written, and @page@ the page of the one key.
Each cause in the order written, and no citation when there is one:
G02150 for an argument that is no key, G02147 for a key written twice,
G02021 for a key the bibliography does not have, G02148 for a page that
is no page, G02149 for a page of two keys or more, G02151 for no key. A
prefix or a suffix has the inlines of the text, as the sub of [index]
(root ADR 0790).
-}
cite :: EvalContext -> Bool -> CommandSignature -> SrcSpan -> [A.Located A.Argument] -> M [Inline]
cite ctx inHeading signature sp args = do
  -- a key is a name, or a string as written or as the value of [= ...]
  positional <- mapM (\(A.Located asp v) -> maybe (keyValue asp v) (pure . Right . Just) (nameArg v)) [A.Located asp v | A.Located asp (A.Positional v) <- args]
  let (keys, keyErrors) = foldl' key ([], []) positional
      key (ks, es) = \case
        Left d -> (ks, es <> [Left d])
        Right Nothing -> (ks, es <> [Right ("G02150", "cite のキーは名前か文字列で書きます")])
        Right (Just k)
          | k `elem` ks -> (ks, es <> [Right ("G02147", "一つの引用に同じキーを二度書いています: " <> k)])
          | not (Set.member k (ctxCiteKeys ctx)) -> (ks <> [k], es <> [Right ("G02021", "書誌データにないキーです: " <> k)])
          | otherwise -> (ks <> [k], es)
  let namedArgs = citationKeywordArguments args
  affixes <- mapM citationAffix namedArgs
  namedValues <- forM (zip affixes namedArgs) $ \(affix, arg) -> if isJust affix then pure Nothing else citationKeywordValue ctx signature arg
  let successful = [keyword | Just (Right keyword) <- namedValues]
      valueProblems = zipWith (<>) [[d | Just (Left d) <- [affix]] | affix <- affixes] (map (maybe [] (either pure (citationValueProblems signature))) namedValues)
      nameProblems = validateCitationLocatorNames [(nameAt, name) | (_, nameAt, name, _) <- namedArgs]
      keywordProblems = concat (zipWith (<>) nameProblems valueProblems)
      locator = listToMaybe [value | keyword <- successful, Just (CitationLocator value) <- [decodeCitationArgument (ckName keyword) (ckValue keyword)]]
      hasPage = any (\(_, _, name, _) -> name == "page") namedArgs
      otherLocators = [nameAt | (_, nameAt, name, _) <- namedArgs, name /= "page", isJust (locatorLabelNamed name)]
      manyKeys
        | length keys < 2 = []
        | hasPage = [Right ("G02149", "page は文献を一つだけ引く cite に書きます")]
        | at : _ <- otherLocators = [Left (diagnostic "G02300" Error at "位置を指定する cite には文献を一つだけ書きます")]
        | otherwise = []
      noKey = [Right ("G02151", "cite には書誌データのキーを書きます") | null positional]
      affixNamed name = concat (zipWith (affixInlines name) affixes namedValues)
      affixInlines name affix value = case (affix, value) of
        (Just (Right (name', is)), _) | name' == name -> is
        (_, Just (Right keyword)) | ckName keyword == name, VString text <- ckValue keyword -> [Text (ckValueSpan keyword) text]
        _ -> []
      problems = keyErrors <> map Left keywordProblems <> manyKeys <> noKey
  mapM_ (either report (\(code, msg) -> err code sp msg)) problems
  -- root ADR 0470 keeps the ordinary citation after an invalid form;
  -- all other citation errors still remove it.
  let constructor = case signatureInlineArgument signature of
        Just (CitationKeywordValues form) | any (\keyword -> ckName keyword == "form" && ckValue keyword == VString form) successful -> CiteYearItem
        _ -> CiteItem
  pure [Cite sp [constructor k locator (affixNamed "prefix") (affixNamed "suffix") | k <- keys] | not (any blocking problems)]
  where
    blocking (Left d) = diagCode d /= DiagnosticCode "G02289"
    blocking (Right _) = True
    -- the value of a prefix or a suffix with markup, Nothing for another value
    citationAffix (asp, _, name, value)
      | name `elem` ["prefix", "suffix"],
        markedUp value = do
          mapM_ report (case value of A.ProseArg _ _ ds -> ds; _ -> [])
          is <- evalInlines ctx inHeading (argInlines asp value)
          pure . Just $
            if any placedInline is
              then Left (diagnostic "G02299" Error (argValueSite asp value) ("cite の " <> name <> " には、注、索引の印、引用、相互参照、改行を書けません"))
              else Right (name, is)
      | otherwise = pure Nothing
    markedUp = \case
      A.ProseArg {} -> True
      A.CommandArg {} -> True
      _ -> False
    keyValue asp v = fmap keyOf <$> argValue ctx asp v
    keyOf = \case
      VString k -> Just k
      _ -> Nothing

citationKeywordArguments :: [A.Located A.Argument] -> [(SrcSpan, SrcSpan, Text, A.ArgValue)]
citationKeywordArguments args =
  [(asp, nameAt, name, value) | A.Located asp (A.Keyword (A.Located nameAt name) value) <- args]

citationKeywordValue :: EvalContext -> CommandSignature -> (SrcSpan, SrcSpan, Text, A.ArgValue) -> M (Maybe (Either Diagnostic CitationKeyword))
citationKeywordValue ctx signature (asp, nameAt, name, value)
  | name `notElem` signatureKeywords signature = pure Nothing
  | otherwise = do
      result <- argValue ctx asp value
      pure (Just (CitationKeyword nameAt (argValueSite asp value) name <$> result))

-- | The place of a value in its argument.
argValueSite :: SrcSpan -> A.ArgValue -> SrcSpan
argValueSite at = \case
  A.ExprArg (A.Located valueAt _) -> valueAt
  A.CommandArg (A.Located valueAt _) -> valueAt
  A.CaptionArg _ -> at
  A.ProseArg v _ _ -> argValueSite at v
  A.Word word -> mkSpan (spanFile at) (max (spanStart at) (spanEnd at - T.length word)) (spanEnd at)
  A.StringLit _ -> at

-- | The written and computed citation values use the same value rules.
citationValueProblems :: CommandSignature -> CitationKeyword -> [Diagnostic]
citationValueProblems signature keyword =
  case ckName keyword of
    "form" -> case signatureInlineArgument signature of
      Just (CitationKeywordValues form)
        | ckValue keyword /= VString form ->
            [diagnostic "G02289" Error (ckValueSpan keyword) ("cite の form は " <> form <> " だけを書けます: " <> valueText (ckValue keyword))]
      _ -> []
    name | name `elem` ["prefix", "suffix"] -> case ckValue keyword of
      VString _ -> []
      _ -> [diagnostic "G02299" Error (ckValueSpan keyword) ("cite の " <> name <> " には文字列を書きます")]
    _ -> validateCitationLocatorValue keyword

{- | Each cites slot contains one single-key cite (root ADR 0385).
The original item, including its locator and affixes, moves as a whole.
Duplicate keys are reported at the repeated key, not at the outer command.
-}
cites :: EvalContext -> Bool -> SrcSpan -> [A.Located A.Argument] -> [[A.Located A.Inline]] -> M [Inline]
cites ctx inHeading sp args slots
  | not (null args) || null slots = malformed sp >> pure []
  | otherwise = do
      parsed <- walk Set.empty slots
      pure [Cite sp (map snd located) | Just located <- [sequence parsed]]
  where
    malformed at = err "G02038" at "cites は引数を取らず、各スロットに単一キーの cite を一つずつ書きます"
    walk _ [] = pure []
    walk seen (slot : rest) = do
      item <- one slot
      checked <- case item of
        Just (at, value)
          | citKey value `Set.member` seen ->
              err "G02147" at ("一つの引用に同じキーを二度書いています: " <> citKey value) >> pure Nothing
        _ -> pure item
      let seen' = maybe seen (\(_, value) -> Set.insert (citKey value) seen) item
      remaining <- walk seen' rest
      pure (checked : remaining)
    one slot = case trimLine slot of
      [node@(A.Located commandSpan (A.Command (A.Located _ "cite") childArgs _))] -> do
        before <- gets (length . stDiags)
        result <- evalInlines ctx inHeading [node]
        problems <- gets (any (\d -> isError d && diagCode d /= DiagnosticCode "G02289") . drop before . stDiags)
        case result of
          [Cite _ [item]]
            | not problems ->
                pure (Just (fromMaybe commandSpan (listToMaybe [at | A.Located at (A.Positional _) <- childArgs]), item))
          _ | problems -> pure Nothing
          _ -> malformed commandSpan >> pure Nothing
      _ -> malformed (maybe sp (\(A.Located at _) -> at) (listToMaybe slot)) >> pure Nothing

-- | The first keyword argument @k@, at the position of the argument.
keywordAt :: Text -> [A.Located A.Argument] -> Maybe (A.Located A.ArgValue)
keywordAt k args = listToMaybe [A.Located asp v | A.Located asp (A.Keyword (A.Located _ k') v) <- args, k' == k]

keywords :: EvalContext -> [A.Located A.Argument] -> M [(Text, A.ArgValue)]
keywords _ args = pure [(k, v) | A.Located _ (A.Keyword (A.Located _ k) v) <- args]

-- | A name written as a word or a string literal.
nameArg :: A.ArgValue -> Maybe Text
nameArg = \case
  A.Word t -> Just t
  A.StringLit t -> Just t
  _ -> Nothing

writtenSymbolReference :: A.ArgValue -> Maybe Text
writtenSymbolReference (A.ExprArg (A.Located _ (A.ESymbol name))) = Just name
writtenSymbolReference value = nameArg value

{- | The kind of an index mark by its range, see and see-sub (docs/adr/0265,
root ADR 0511): a point without them, an end of a range by range, a
reference to the main entry of see, and to its subentry of see-sub; range
and see both, another range, or a see-sub without see, an empty target or
one that is not text are the codes of their causes. Nothing of see and
see-sub is not written, Just Nothing not text.
-}
indexKindOf :: SrcSpan -> Maybe (Either Diagnostic IndexKind) -> Maybe (Maybe Text) -> Maybe (Maybe Text) -> Either Diagnostic IndexKind
indexKindOf sp range see seeSub = case (range, see, seeSub) of
  (_, Nothing, Just _) -> bad "G02146" "see-sub は see と一緒に書きます"
  (Just _, Just _, _) -> bad "G02145" "一つの索引の印に see と range は書けません"
  (Just r, Nothing, _) -> r
  (Nothing, Just target, sub)
    | Just t <- target,
      not (T.null t),
      Just levels <- maybe (Just []) (fmap pure . nonEmptyText) sub ->
        Right (IndexSee SeeAuto (t : levels))
    | otherwise -> bad "G02146" "see と see-sub の参照先の語は、空でない地の文です"
  (Nothing, Nothing, _) -> Right IndexPoint
  where
    bad code = Left . diagnostic code Error sp
    nonEmptyText = \case
      Just u | not (T.null u) -> Just u
      _ -> Nothing

-- | The kind of a [ref-number] by the value of its form= (root ADR 0851).
numberFormNamed :: SrcSpan -> [(Text, RefKind)] -> Text -> Either Diagnostic RefKind
numberFormNamed sp forms value =
  maybe (Left (diagnostic "G02357" Error sp ("ref-number の form は auto、full、bare のどれかです: " <> value))) Right (lookup value forms)

-- | The value of form= of [ref-number]: a word, or a string of an expression (root ADR 0851).
numberFormArgument :: EvalContext -> SrcSpan -> [(Text, RefKind)] -> A.Located A.ArgValue -> M (Either Diagnostic RefKind)
numberFormArgument ctx sp forms argument = case writtenChoice value of
  Just choice -> pure (named (builtinChoiceName choice))
  Nothing -> case value of
    A.ExprArg _ -> plainArgValue ctx sp argument <&> (>>= fromValue)
    _ -> pure (named (argText value))
  where
    value = A.locValue argument
    named = numberFormNamed sp forms
    fromValue = \case
      VString name -> named name
      other -> named (typeName other)

indexRangeMessage :: Text -> Text
indexRangeMessage r = "range は begin か end です: " <> r

argText :: A.ArgValue -> Text
argText = \case
  A.Word t -> t
  A.StringLit t -> t
  _ -> ""

-- | A typed constructor written directly as an argument or expression.
writtenChoice :: A.ArgValue -> Maybe BuiltinChoice
writtenChoice = \case
  A.Word name -> nullaryChoice (T.splitOn "." name)
  A.ExprArg (A.Located _ (A.EVar parts)) -> nullaryChoice parts
  _ -> Nothing

-- | Project a built-in choice and decode old words at the input boundary.
choiceArgument :: EvalContext -> SrcSpan -> A.Located A.ArgValue -> (Text -> Either Diagnostic a) -> (BuiltinChoice -> Maybe a) -> M (Either Diagnostic a)
choiceArgument ctx sp argument legacy project =
  case writtenChoice value of
    Just choice -> pure (typed choice)
    Nothing -> case value of
      A.ExprArg _ -> plainArgValue ctx sp argument <&> (>>= fromValue)
      _ -> pure (legacy (argText value))
  where
    value = A.locValue argument
    typed choice = maybe (legacy (builtinChoiceName choice)) Right (project choice)
    fromValue (VChoice choice) = typed choice
    fromValue _ = legacy (argText value)

argValueRaw :: A.ArgValue -> Value
argValueRaw = \case
  A.Word t -> fromMaybe (VString t) (wordNumber t)
  A.StringLit t -> VString t
  A.ProseArg v _ _ -> argValueRaw v
  _ -> VNil

{- | A word that is a number literal of the expression language, with one
leading - (docs/adr ADR 0111): the value of the same text in an expression,
of the same type (docs/adr ADR 0101). Digits are a natural number, -
and digits an integer, a decimal or an exponent a rational. Nothing for
another word, which stays a string.
-}
wordNumber :: Text -> Maybe Value
wordNumber t = case T.stripPrefix "-" t of
  Just rest -> negateNumber <$> unsigned rest
  Nothing -> unsigned t
  where
    unsigned u
      | T.null u || "-" `T.isPrefixOf` u = Nothing
      | T.all isDigit u = Just (VNat (read (T.unpack u)))
      | otherwise = VRat <$> A.numberWord u
    negateNumber = \case
      VNat n -> VInt (negate (toInteger n))
      VRat q -> VRat (negate q)
      v -> v

{- | The value of an argument. A word that is a number literal past the
limit of the evaluator is G02086 at @sp@, as the same literal in an
expression is (docs/adr ADR 0101; the audit of 2026-10-28, F-01;
docs/adr ADR 0111). A word of a closed range literal is the range of the
same text in an expression (docs/adr ADR 0113, ADR 0111): a place that
takes no range reads its arguments with 'plainArgValue'.
-}
argValue :: EvalContext -> SrcSpan -> A.ArgValue -> M (Either Diagnostic Value)
argValue _ sp = argValueAtType sp Nothing

argValueAtType :: SrcSpan -> Maybe ArgType -> A.ArgValue -> M (Either Diagnostic Value)
argValueAtType sp expected = \case
  A.ExprArg e -> do
    noteRefs e
    en <- env
    -- the errors of a call after the first are reported here (root ADR 0613)
    case maybe (evalExpectedAll en expected e) (Left . pure) (analyse en e) of
      Left (d : ds) -> mapM_ report ds >> pure (Left d)
      Left [] -> pure (evalExpected en expected e)
      Right v -> pure (Right v)
  A.Word w | Just (a, b) <- rangeWord w -> case [q | Just (_, q) <- map numberOf [a, b], overLimit q] of
    _ : _ -> pure (Left (tooBigDiagnostic sp))
    [] -> do
      en <- env
      let lit = valueToExpr (A.Located sp A.ENil)
      pure (evalAnalysed en (A.Located sp (A.ERange (lit a) (lit b))))
  v ->
    pure
      ( case argValueRaw v of
          val | Just (_, q) <- numberOf val, overLimit q -> Left (tooBigDiagnostic sp)
          val -> Right val
      )

{- | The value of an argument where no range is taken (docs/adr ADR
0111): its 'argValue' at @sp@, and a range is G02113 at the argument
(the audit of 2026-11-04, F-16), with the text of a word as written. A
word of a closed range literal is first the range of
the same text in an expression, so one that is no range has the code of
that expression: G02104, G02106 or G02086 (docs/adr ADR 0135).
-}
plainArgValue :: EvalContext -> SrcSpan -> A.Located A.ArgValue -> M (Either Diagnostic Value)
plainArgValue _ sp = plainArgValueAtType sp Nothing

plainArgValueAtType :: SrcSpan -> Maybe ArgType -> A.Located A.ArgValue -> M (Either Diagnostic Value)
plainArgValueAtType sp expected (A.Located asp v) =
  argValueAtType sp expected v >>= \case
    Right r@(VRange _ _) -> pure (Left (rangeDiagnostic asp (written r)))
    other -> pure other
  where
    written r = case v of
      A.Word w -> w
      _ -> valueText r

{- | The ends of a word of a closed range literal, @<number>...<number>@
with each end a number literal (docs/adr ADR 0113, ADR 0111). Nothing
for another word: @1...@, @a...3@ and @1...2...3@ are none.
-}
rangeWord :: Text -> Maybe (Value, Value)
rangeWord w = case T.breakOn "..." w of
  (a, rest) | not (T.null rest) -> (,) <$> wordNumber a <*> wordNumber (T.drop 3 rest)
  _ -> Nothing

-- | G02113: a range where the argument takes no range (docs/adr ADR 0111).
rangeDiagnostic :: SrcSpan -> Text -> Diagnostic
rangeDiagnostic sp w = diagnostic "G02113" Error sp ("範囲を受け取らない引数に範囲を書いています: " <> w)

-- | The evaluation of an expression after the analysis (docs/adr ADR 0102).
evalAnalysed :: Env -> A.Located A.Expr -> Either Diagnostic Value
evalAnalysed en e = maybe (evalExpr en e) Left (analyse en e)

-- | As 'evalAnalysed', with every error of a call with keyword arguments (root ADR 0613).
evalAnalysedAll :: Env -> A.Located A.Expr -> Either [Diagnostic] Value
evalAnalysedAll en e = maybe (evalExprAll en e) (Left . pure) (analyse en e)

-- | Why an argument is no natural number (docs/adr ADR 0102).
data NaturalError
  = -- | it is no number, nor a word read as one: the place reports it with its own code
    NotANumber
  | -- | its diagnostic is reported (G02103, G02104, or one of its expression)
    NaturalReported

{- | An argument at a place that takes a natural number (docs/adr ADR
0102): a word read as a number literal, a leading - allowed, or an
expression evaluated after the analysis. A negative number is G02103 and
one that is not an integer G02104, at @sp@; @what@ names the place. A
word of a closed range literal, as an expression, is read with
'plainArgValue' (docs/adr ADR 0135).
-}
naturalArg :: EvalContext -> Text -> SrcSpan -> A.Located A.ArgValue -> M (Either NaturalError Natural)
naturalArg ctx what sp lv@(A.Located _ v) = case v of
  A.Word w | Nothing <- rangeWord w -> maybe (pure (Left NotANumber)) check (A.numberWord w)
  A.Word _ -> fromValue
  A.ExprArg _ -> fromValue
  _ -> pure (Left NotANumber)
  where
    fromValue =
      plainArgValue ctx sp lv >>= \case
        Left d -> report d >> pure (Left NaturalReported)
        Right val -> maybe (pure (Left NotANumber)) (check . snd) (numberOf val)
    check q = case naturalOf what sp q of
      Left d -> report d >> pure (Left NaturalReported)
      Right n -> pure (Right n)

{- | A number at a place that takes a natural number: G02086 past the
limit of the evaluator, as the same literal in an expression is (docs/adr
ADR 0101; the audit of 2026-10-28, F-01), then G02103 or G02104 (docs/adr
ADR 0102).
-}
naturalOf :: Text -> SrcSpan -> Rational -> Either Diagnostic Natural
naturalOf what sp q
  | overLimit q = Left (tooBigDiagnostic sp)
  | Just d <- naturalDiagnostic what sp q = Left d
  | otherwise = Right (fromInteger (numerator q))

-- | A range of lines, both ends included; the first is not after the last (ADR 0342).
data LineRange = LineRange !Natural !Natural

-- | An item of a word or a string of ranges, with its ends as written.
data RangeItem
  = -- | one line, @3@
    ItemLine Rational
  | -- | the closed range @3...5@
    ItemRange Rational Rational
  | -- | the obsolete range @3-5@ (G02251), and its ends as written
    ItemDash Text Text Rational Rational

-- | Why an item is not read (docs/adr ADR 0113, ADR 0115).
data ItemError
  = -- | G02110: an end is missing or cannot be read
    ItemBadEnd
  | -- | G02103: the first end read from the start of the item is negative (root ADR 0419)
    ItemNegative Rational
  | -- | G01103: the reserved ..
    ItemReserved
  | -- | G02105: neither a line nor a range
    ItemNeither

{- | An argument of lines (lines= of @listing, highlight= of a code
block; docs/adr ADR 0113): Nothing when a diagnostic is reported, else
the text of the value, for the messages of the place, and the ranges in
the order written. @what@ names the place; @sp@ is the argument.

A word or a string is items separated by commas: a line @3@ or a range
@3...5@. The obsolete range @3-5@ is G02251 once per argument.
A written negative end is G02103, as an evaluated one (root ADR 0419). An expression is a range, a number
(one line), a string (read as a word), or an array of numbers and ranges.
Evaluated ends must be positive integers.
-}
lineRanges :: EvalContext -> Text -> SrcSpan -> A.ArgValue -> M (Maybe (Text, [LineRange]))
lineRanges ctx what sp = \case
  A.Word t -> ofText t
  A.StringLit t -> ofText t
  -- a range written in the argument: its ends are checked as natural numbers
  -- before its direction, as the ends of a word are (lines=[= 3...0 - 1] is G02103)
  A.ExprArg e@(A.Located esp (A.ERange a b)) -> do
    noteRefs e
    en <- env
    case analyse en e of
      Just d -> report d >> pure Nothing
      Nothing -> case (,) <$> evalExpr en a <*> evalExpr en b of
        Left d -> report d >> pure Nothing
        Right (x, y) -> case (numberOf x, numberOf y) of
          (Just (_, p), Just (_, q)) -> naturals [(p, q)] >>= maybe (pure Nothing) (done (rangeText p q))
          _ -> report (rangeEndValueDiagnostic esp (valueText (if isJust (numberOf x) then y else x))) >> pure Nothing
  v@(A.ExprArg _) ->
    argValue ctx sp v >>= \case
      Left d -> report d >> pure Nothing
      Right val -> ofValue val
  A.CommandArg _ -> neither ""
  A.CaptionArg _ -> neither ""
  A.ProseArg {} -> neither ""
  where
    -- U+0020 spaces only after a comma (ADR 0342)
    ofText t = case traverse rangeItem (afterCommas (T.splitOn "," t)) of
      Left (ItemBadEnd, i) -> report (rangeEndDiagnostic sp i) >> pure Nothing
      Left (ItemNegative q, _) -> either report (const (pure ())) (naturalOf what sp q) >> pure Nothing
      Left (ItemReserved, _) -> err "G01103" sp "範囲の区切りの .. は予約された記法です。両端を含む範囲は ... で区切ります" >> pure Nothing
      Left (ItemNeither, i) -> neither i
      Right items -> case [(x, y) | ItemDash x y _ _ <- items] of
        (x, y) : _ -> err "G02251" sp ("- で区切った範囲は使えません。" <> x <> "..." <> y <> " のように両端を残して ... で区切ります") >> pure Nothing
        [] -> naturals (map ends items) >>= maybe (pure Nothing) (done t)
    ofValue = \case
      VString s -> ofText s
      VArray vs -> case traverse valueEnds vs of
        Just es -> naturals es >>= maybe (pure Nothing) (done (T.intercalate "," (map valueText vs)))
        Nothing -> neither (T.intercalate "," [valueText x | x <- vs, isNothing (valueEnds x)])
      val | Just es <- valueEnds val -> naturals [es] >>= maybe (pure Nothing) (done (valueText val))
      val -> neither (valueText val)
    valueEnds = \case
      VRange a b -> Just (fromInteger a, fromInteger b)
      val -> (\(_, q) -> (q, q)) <$> numberOf val
    ends = \case
      ItemLine q -> (q, q)
      ItemRange p q -> (p, q)
      ItemDash _ _ p q -> (p, q)
    -- the ends as natural numbers, then the direction
    naturals es = case traverse (\(p, q) -> (,) <$> naturalOf what sp p <*> naturalOf what sp q) es of
      Left d -> report d >> pure Nothing
      Right ns -> case [(a, b) | (a, b) <- ns, a > b] of
        (a, b) : _ -> err "G02106" sp ("範囲の始め " <> tshow a <> " が終わり " <> tshow b <> " より大きくなっています") >> pure Nothing
        [] -> pure (Just [LineRange a b | (a, b) <- ns])
    done t rs = pure (Just (t, rs))
    afterCommas = \case
      i : is -> i : map (T.dropWhile (== ' ')) is
      [] -> []
    rangeText p q = exactText p <> "..." <> exactText q
    neither v = err "G02105" sp (what <> " には行の番号か範囲を書きます: " <> v) >> pure Nothing

{- | An item of a word or a string of ranges (docs/adr ADR 0113), with
the item for the message when it is not read. The ends are read from the
start, and the first error is the one of the item: a negative end is
G02103 (root ADR 0419), and @-0@ is 0.
-}
rangeItem :: Text -> Either (ItemError, Text) RangeItem
rangeItem i
  | (a, rest) <- T.breakOn "..." i,
    not (T.null rest) =
      ItemRange <$> end a <*> end (T.drop 3 rest)
  | Just q <- rangeEndWord i = ItemLine <$> natural q
  | "-" `T.isPrefixOf` i = case rangeEnds i of
      -- the start is negative, or -0 of an obsolete range
      Just (a : _) | Just q <- rangeEndWord a -> natural q >> dash
      _ -> Left (ItemBadEnd, i)
  | otherwise = dash
  where
    dash
      | ".." `T.isInfixOf` i = Left (ItemReserved, i)
      | Just [a, b] <- rangeEnds i = case (rangeEndWord a, rangeEndWord b) of
          (Just p, Just q) -> ItemDash a b p <$> natural q
          _ | "-" `T.isPrefixOf` b -> Left (ItemBadEnd, i)
          _ -> Left (ItemNeither, i)
      | otherwise = Left (ItemNeither, i)
    end w = maybe (Left (ItemBadEnd, i)) natural (rangeEndWord w)
    natural q
      | q < 0 = Left (ItemNegative q, i)
      | otherwise = Right q

{- | An end of a range written in a word: a number literal. A dot is between digits, as in an
expression: @.2@ and @2.@ are no ends.
-}
rangeEndWord :: Text -> Maybe Rational
rangeEndWord w
  | any badDot (T.breakOnAll "." body) || "." `T.isPrefixOf` body = Nothing
  | otherwise = A.numberWord w
  where
    body = fromMaybe w (T.stripPrefix "-" w)
    badDot (_, after) = not (startsWithDigit (T.drop 1 after))
    startsWithDigit t = maybe False (isDigit . fst) (T.uncons t)

{- | The value of numbers= of a code block (docs/adr ADR 0113): true,
false or a natural number, as a word, a string or an expression. Another
value is G02166 (root ADR 0547); a number that is no natural number is
G02086, G02103 or G02104.
-}
numbersArg :: EvalContext -> SrcSpan -> A.ArgValue -> M (Maybe (Either Bool Integer))
numbersArg ctx sp = \case
  A.Word t | Just b <- boolWord t -> pure (Just (Left b))
  A.StringLit t | Just b <- boolWord t -> pure (Just (Left b))
  A.StringLit t -> natural (A.Word t) t
  v@(A.ExprArg _) ->
    plainArgValue ctx sp (A.Located sp v) >>= \case
      Left d -> report d >> pure Nothing
      Right (VBool b) -> pure (Just (Left b))
      Right val | Just (_, q) <- numberOf val -> either (\d -> report d >> pure Nothing) (pure . Just . Right . toInteger) (naturalOf what sp q)
      Right val -> bad (valueText val)
  v -> natural v (argText v)
  where
    what = "コードブロックの numbers"
    boolWord = \case
      "true" -> Just True
      "false" -> Just False
      _ -> Nothing
    natural v t =
      naturalArg ctx what sp (A.Located sp v) >>= \case
        Right n -> pure (Just (Right (toInteger n)))
        Left NaturalReported -> pure Nothing
        Left NotANumber -> bad t
    bad t = err "G02166" sp ("numbers の値が正しくありません: " <> t) >> pure Nothing

{- | The ends of one range of - of an argument, @3@ or @3-5@, which is to
be retired (docs/adr ADR 0113): an end is a leading - and the text up to
the next - that does not follow an e (the exponent of @1e-3@). Nothing
for more than two ends, or an empty one.
-}
rangeEnds :: Text -> Maybe [Text]
rangeEnds t = case end t of
  (a, rest)
    | T.null a -> Nothing
    | T.null rest -> Just [a]
    | Just r <- T.stripPrefix "-" rest, (b, rest') <- end r, not (T.null b), T.null rest' -> Just [a, b]
    | otherwise -> Nothing
  where
    end s =
      let (sign, body) = maybe ("", s) ("-",) (T.stripPrefix "-" s)
          n = upTo 0 ' ' (T.unpack body)
       in (sign <> T.take n body, T.drop n body)
    upTo :: Int -> Char -> String -> Int
    upTo i prev = \case
      c : cs | c /= '-' || prev == 'e' -> upTo (i + 1) c cs
      _ -> i

{- | G02091: an integer out of int64 for a field of the IR (golem-doc ADR
0006).
-}
outOfInt64 :: SrcSpan -> M ()
outOfInt64 = report . outOfInt64Diagnostic

outOfInt64Diagnostic :: SrcSpan -> Diagnostic
outOfInt64Diagnostic sp = diagnostic "G02091" Error sp outOfInt64Message

-- | A length too large to be read (root ADR 0869), where the numbers the IR does not hold are G02091.
oversizedDiagnostic :: SrcSpan -> Text -> Diagnostic
oversizedDiagnostic sp = diagnostic "G02091" Error sp . oversizedDimText

outOfInt64Message :: Text
outOfInt64Message = "数が意味論 IR に書ける範囲を超えています（整数と、分数の分子と分母は -2 の 63 乗以上、2 の 63 乗未満に限ります）"

-- | The number literals of an expression.
exprNumbers :: A.Located A.Expr -> [Rational]
exprNumbers (A.Located _ e) = case e of
  A.ENat n -> [toRational n]
  A.EInt i -> [fromInteger i]
  A.ERat q -> [q]
  A.EArray xs -> concatMap exprNumbers xs
  A.EHash kvs -> concatMap (exprNumbers . snd) kvs
  A.ECall _ xs kws -> concatMap exprNumbers (xs <> map (snd . A.locValue) kws)
  A.EUnary _ a -> exprNumbers a
  A.EBinary _ a b -> exprNumbers a <> exprNumbers b
  A.ERange a b -> exprNumbers a <> exprNumbers b
  _ -> []

-- | The integers a number is written with in the IR: its numerator and denominator.
ratioInts :: Rational -> [Integer]
ratioInts q = [numerator q, denominator q]

-- | The integers of a value as a plugin gets it.
valueInts :: Value -> [Integer]
valueInts = \case
  VArray vs -> concatMap valueInts vs
  VRange a b -> [a, b]
  v -> maybe [] (ratioInts . snd) (numberOf v)

{- | The value of a number that is an integer, of any of the three types
(the narrowing of docs/adr ADR 0101).
-}
intOf :: Value -> Maybe Integer
intOf v = case numberOf v of
  Just (_, q) | denominator q == 1 -> Just (numerator q)
  _ -> Nothing

-- | Validate @[math.macros]@ in @style.toml@, returning G02816 diagnostics (root ADR 0639).
styleMathMacroDiags :: FileId -> Map.Map Text Text -> [Diagnostic]
styleMathMacroDiags fid rawMacros =
  [ diagnostic "G02816" Error (mkSpan fid 0 0) ("style.toml の [math.macros] の定義が不正です（" <> name <> "）: " <> reason)
  | (name, reason) <- snd (MS.parseStyleMacros rawMacros)
  ]
