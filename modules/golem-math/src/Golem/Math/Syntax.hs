{- | TeX math subset parser, macro expander, and display math row/column
splitter (root ADR 0702, root ADR 0703).
-}
module Golem.Math.Syntax
  ( Node (..),
    FracKind (..),
    Style (..),
    MatrixKind (..),
    MathError (..),
    MathDiag (..),
    Macro (..),
    Display (..),
    DisplayRow (..),
    parseMathWithDiags,
    mathDiagnostic,
    parseDisplayWithDiags,
    formulaDefinitions,
    displayEnvironment,
    unknownCommandMessage,
    parseStyleMacros,
    nodesToMathExpr,
    restyle,
    nodeToMathExpr,
    mathExprToNodes,
    mathExprToTex,
  )
where

import Control.Applicative ((<|>))
import Data.ByteString qualified as BS
import Data.Char (isAsciiLower, isAsciiUpper, isDigit, isSpace)
import Data.List (intercalate)
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Maybe (fromMaybe, mapMaybe)
import Data.Set (Set)
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Golem.Doc.IR (MathExpr (..))
import Golem.Math.Chemistry
import Golem.Math.Symbols
import Golem.Math.Token
import Golem.Syntax.Diagnostic (Diagnostic (..), Severity (Error), diagnostic)
import Golem.Syntax.Span (SrcSpan (..), mkSpan)
import Text.Read (readMaybe)

data Style = SDisplay | SText | SScript | SScriptScript
  deriving stock (Eq, Ord, Show, Enum, Bounded)

data FracKind = FracRule | FracNoRule
  deriving stock (Eq, Show)

data MatrixKind = MPlain | MParen | MBracket | MBrace | MVert | MDoubleVert | MSmall | MCases | MAligned | MGathered | MArray
  deriving stock (Eq, Show)

data Node
  = -- | a character in an alphabet, and its class
    NChar !Variant !Char !AtomClass
  | NGroup [Node]
  | NScripts Node (Maybe [Node]) (Maybe [Node])
  | NFrac !FracKind !(Maybe Style) [Node] [Node]
  | NSqrt (Maybe [Node]) [Node]
  | NLeftRight !(Maybe Char) [Node] !(Maybe Char)
  | NMiddle !(Maybe Char)
  | NBig !Int !AtomClass !(Maybe Char)
  | -- | a large operator and whether it takes limits (Nothing: by the style)
    NBigOp !Char !Bool !(Maybe Bool)
  | -- | an operator name, its default limits and the forced ones
    NOpName !Text !Bool !(Maybe Bool)
  | NVariant !Variant [Node]
  | NText !Text
  | -- | upright letters that are one atom, as an element symbol is (root ADR 0806)
    NWord !Text
  | -- | a space in mu
    NSpace !Rational
  | NStyle !Style
  | NAccent !Char !Bool [Node]
  | NOverline [Node]
  | NUnderline [Node]
  | NMatrix !MatrixKind [[[Node]]]
  | NPhantom !Bool !Bool [Node]
  | NClass !AtomClass [Node]
  | NOver !AtomClass [Node] (Maybe [Node]) (Maybe [Node])
  | NXArrow !Char (Maybe [Node]) [Node]
  | NWideArrow !Char !Bool [Node]
  | NInfer (Maybe [Node]) [[Node]] [Node] (Maybe [Node])
  | -- | the extra space below a row asked by @\\\\[dim]@, in em (at 10 pt for absolute units)
    NRowGap !Rational
  | -- | an unknown or unsupported command, kept so that the output shows its place
    NError !Text
  deriving stock (Eq, Show)

data MathError
  = UnknownCommand !Text
  | Unsupported !Text
  | MissingArgument !Text
  | UnbalancedBraces
  | UnmatchedLeft
  | UnmatchedRight
  | UnknownEnvironment !Text
  | MismatchedEnd !Text !Text
  | AlignmentOutside
  | RowBreakOutside
  | MacroTooDeep
  | MacroDefinitionError !Text
  | -- | G02829: the macro of a definition that is not at the start of the formula (root ADR 0884)
    MisplacedDefinition !Text
  | -- | G02830: a formula that has definitions and nothing else (root ADR 0884)
    OnlyDefinitions
  | InlineAlignmentEnvironment !Text
  | BadDelimiter !Text
  | -- | G02818: a macro expanded to a display row/column/numbering/environment delimiter (root ADR 0702)
    MacroGeneratedDisplayStructure !Text
  | -- | G02826: why @\\ce@ cannot be read, and the place of the first characters that cannot be (root ADR 0806)
    UnreadableFormula !Text !Place
  deriving stock (Eq, Ord, Show)

-- | A math diagnostic with a diagnostic code, and the UTF-8 byte spans in the formula source of the error and of the definition of the macro, if one made it.
data MathDiag = MathDiag
  { mdCode :: !Text,
    mdError :: !MathError,
    mdSpan :: !(Int, Int),
    mdDefSpan :: !(Maybe (Int, Int))
  }
  deriving stock (Eq, Show)

mathDiagCode :: MathError -> Text
mathDiagCode = \case
  UnreadableFormula _ _ -> "G02826"
  MacroGeneratedDisplayStructure _ -> "G02818"
  MisplacedDefinition _ -> "G02829"
  OnlyDefinitions -> "G02830"
  _ -> ""

mkMathDiag :: MathError -> (Int, Int) -> Maybe (Int, Int) -> MathDiag
mkMathDiag e sp def = case e of
  -- it knows its place more closely than the formula or the cell
  UnreadableFormula _ (Place own ownDef) -> MathDiag (mathDiagCode e) e own ownDef
  _ -> MathDiag (mathDiagCode e) e sp def

-- | Convert a golem-math diagnostic to a Golem diagnostic with span and macro definition info (root ADR 0703).
mathDiagnostic :: SrcSpan -> MathDiag -> Diagnostic
mathDiagnostic baseSp (MathDiag _ errKind sp defSpan) =
  let (code, msg) = mathErrorCodeMsg errKind
      rel = [(at dsp, "マクロの定義位置") | Just dsp <- [defSpan]]
   in (diagnostic code Error (at sp) msg) {diagRelated = rel}
  where
    at (s, e) = mkSpan (spanFile baseSp) (spanStart baseSp + s) (spanStart baseSp + e)
    mathErrorCodeMsg = \case
      UnknownCommand cmd -> ("G02802", unknownCommandMessage cmd)
      Unsupported cmd -> ("G02803", "対象外の数式命令です: \\" <> cmd)
      MissingArgument ctxName -> ("G02804", "数式命令の引数が足りません: " <> ctxName)
      UnbalancedBraces -> ("G02805", "数式の波括弧が対応していません")
      UnmatchedLeft -> ("G02807", "対応する \\right がありません")
      UnmatchedRight -> ("G02808", "対応する \\left がありません")
      BadDelimiter d -> ("G02809", "不正な数式の区切り文字です: " <> d)
      UnknownEnvironment name -> ("G02810", "未知の数式環境です: " <> name)
      MismatchedEnd a b -> ("G02811", "数式環境の終端が一致しません: " <> a <> " と " <> b)
      AlignmentOutside -> ("G02812", "列区切り & の位置が不正です")
      RowBreakOutside -> ("G02813", "行区切り \\\\ の位置が不正です")
      MacroTooDeep -> ("G02814", "数式マクロの展開が深さの上限 64 を超えました")
      MacroDefinitionError cmd -> ("G02815", "原稿の数式マクロ定義が不正です: " <> cmd)
      InlineAlignmentEnvironment name -> ("G02817", "インライン数式では揃え環境を使えません: " <> name)
      UnreadableFormula reason _ -> ("G02826", "化学式を読めません: " <> reason)
      MacroGeneratedDisplayStructure sym -> ("G02818", "マクロの展開結果がディスプレイ数式の行や列の構造を作っています: " <> sym)
      MisplacedDefinition cmd -> ("G02829", "数式の中の定義は、式の先頭にだけ書けます: `" <> cmd <> "`")
      OnlyDefinitions -> ("G02830", "この式には定義しかありません。定義はほかの式に適用されないので、使う式の先頭か `style.toml` の `[math.macros]` に書きます")

-- | The message of G02802 for a command, by which the evaluator finds the definitions of its name in the file (root ADR 0884).
unknownCommandMessage :: Text -> Text
unknownCommandMessage cmd = "未知の数式命令です: \\" <> cmd

-- | A macro: its number of arguments, its body as written, and the UTF-8 byte span of its definition when the formula has it.
data Macro = Macro
  { macroArity :: !Int,
    macroBody :: !Text,
    macroDefSpan :: !(Maybe (Int, Int))
  }
  deriving stock (Eq, Show)

data SpannedTok = SpannedTok
  { stTok :: !Tok,
    stStart :: !Int,
    stEnd :: !Int
  }
  deriving stock (Eq, Show)

utf8Len :: Text -> Int
utf8Len = BS.length . TE.encodeUtf8

charUtf8Len :: Char -> Int
charUtf8Len = utf8Len . T.singleton

tokenize :: Text -> [Tok]
tokenize = map stTok . tokenizeSpanned

tokenizeSpanned :: Text -> [SpannedTok]
tokenizeSpanned = go 0
  where
    go :: Int -> Text -> [SpannedTok]
    go off t = case T.uncons t of
      Nothing -> []
      Just ('\\', rest) -> case T.uncons rest of
        Nothing -> [SpannedTok (TChar '\\') off (off + 1)]
        Just (c, rest')
          | isLetter c ->
              let (name, after) = T.span isLetter rest
                  (sp, after') = T.span (== ' ') after
                  cmdEnd = off + 1 + utf8Len name
                  nextOff = cmdEnd + utf8Len sp
               in SpannedTok (TCs name) off cmdEnd : go nextOff after'
          | isSpace c ->
              let cl = charUtf8Len c
               in SpannedTok (TCs " ") off (off + 1 + cl) : go (off + 1 + cl) rest'
          | otherwise ->
              let cl = charUtf8Len c
               in SpannedTok (TCs (T.singleton c)) off (off + 1 + cl) : go (off + 1 + cl) rest'
      Just ('{', rest) -> SpannedTok TBegin off (off + 1) : go (off + 1) rest
      Just ('}', rest) -> SpannedTok TEnd off (off + 1) : go (off + 1) rest
      Just ('^', rest) -> SpannedTok TSup off (off + 1) : go (off + 1) rest
      Just ('_', rest) -> SpannedTok TSub off (off + 1) : go (off + 1) rest
      Just ('&', rest) -> SpannedTok TAmp off (off + 1) : go (off + 1) rest
      Just ('#', rest)
        | Just (d, rest') <- T.uncons rest,
          isDigit d ->
            SpannedTok (TParam (fromEnum d - fromEnum '0')) off (off + 2) : go (off + 2) rest'
      Just ('%', rest) ->
        let (comment, after) = T.span (/= '\n') rest
         in go (off + 1 + utf8Len comment) after
      Just (c, rest)
        | isSpace c ->
            let (sp, after) = T.span isSpace rest
                endOff = off + charUtf8Len c + utf8Len sp
             in SpannedTok TSpace off endOff : go endOff after
      Just ('~', rest) -> SpannedTok (TCs " ") off (off + 1) : go (off + 1) rest
      Just (c, rest) ->
        let cl = charUtf8Len c
         in SpannedTok (TChar c) off (off + cl) : go (off + cl) rest
    isLetter c = isAsciiLower c || isAsciiUpper c

-- | Validate @[math.macros]@ entries from @style.toml@, returning valid macros and @(name, reason)@ errors for G02816 (root ADR 0639).
parseStyleMacros :: Map Text Text -> (Map Text Macro, [(Text, Text)])
parseStyleMacros = Map.foldrWithKey step (Map.empty, [])
  where
    step name body (ms, errs)
      | T.null name || not (T.all (\c -> isAsciiLower c || isAsciiUpper c) name) =
          (ms, (name, "マクロ名は空でない英字列にします") : errs)
      | not (bracesBalanced (tokenize body)) =
          (ms, (name, "マクロ本体の波括弧が対応していません") : errs)
      | 0 `elem` params = (ms, (name, "マクロ本体の引数は #1 から #9 で書きます") : errs)
      -- the largest number in the body is the number of arguments (root ADR 0884)
      | otherwise = (Map.insert name (Macro (maximum (0 : params)) body Nothing) ms, errs)
      where
        params = [n | TParam n <- tokenize body]
    bracesBalanced = go (0 :: Int)
      where
        go d [] = d == 0
        go d (TBegin : r) = go (d + 1) r
        go d (TEnd : r) = d > 0 && go (d - 1) r
        go d (_ : r) = go d r

-- | A formula and the macros it defines, which are for this formula only (root ADR 0884).
data Definitions = Definitions
  { dsMacros :: !(Map Text Macro),
    -- | the formula without the definitions
    dsRest :: [SpannedTok],
    dsDiags :: [MathDiag],
    -- | the names of the definitions with an error, which are not also G02802
    dsRejected :: !(Set Text)
  }

-- | One @\\newcommand@, @\\renewcommand@ or @\\DeclareMathOperator@ as written.
data Definition = Definition
  { dfCommand :: !SpannedTok,
    dfName :: !(Maybe Text),
    -- | the name, the number of arguments and how the body is written, or why it is G02815
    dfMeaning :: Either Text (Text, Int, [SpannedTok] -> Text),
    dfBody :: [SpannedTok],
    dfSpan :: !(Int, Int)
  }

{- | Take the definitions out of a formula. Those before anything else define
macros; each of the others is G02829, also in a group, in a cell, in the body
of a macro, and in a formula in @\\text@.
-}
splitDefinitions :: Text -> Definitions
splitDefinitions src = atStart Map.empty [] [] (tokenizeSpanned (T.map (\c -> if c == '\x1e' then ' ' else c) src))
  where
    whole = (0, utf8Len src)
    atStart ms errs rejected toks = case readDefinition (skipSpannedSp toks) of
      Just (df, rest) ->
        let (body, inner) = misplaced (dfBody df)
            wrong why = atStart ms (errs <> [mkMathDiag (MacroDefinitionError why) whole Nothing] <> map outOfPlace inner) (df : inner <> rejected) rest
         in case dfMeaning df of
              Left why -> wrong why
              Right (name, arity, bodyOf)
                | Map.member name ms -> wrong ("`\\" <> name <> "` は、この式の中で定義済みです")
                | otherwise -> atStart (Map.insert name (Macro arity (bodyOf body) (Just (dfSpan df))) ms) (errs <> map outOfPlace inner) (inner <> rejected) rest
      Nothing ->
        let (rest, found) = misplaced toks
            diags = errs <> map outOfPlace found
            only = [mkMathDiag OnlyDefinitions whole Nothing | not (Map.null ms), null diags, all ((== TSpace) . stTok) rest]
         in Definitions ms rest (diags <> only) (Set.fromList (mapMaybe dfName (found <> rejected)))
    outOfPlace df = mkMathDiag (MisplacedDefinition (written df)) (stStart (dfCommand df), stEnd (dfCommand df)) Nothing
    written df = maybe (commandText (stTok (dfCommand df))) ("\\" <>) (dfName df)

    -- the definitions in the tokens, with those in their bodies, and the other tokens
    misplaced toks = case readDefinition toks of
      Just (df, after) -> let (_, inner) = misplaced (dfBody df); (rest, found) = misplaced after in (rest, df : inner <> found)
      Nothing -> case toks of
        t : after -> let (rest, found) = misplaced after in (t : rest, found)
        [] -> ([], [])

-- | A command as it is written.
commandText :: Tok -> Text
commandText = T.strip . untok . pure

-- | The definition that the tokens start with, and the tokens after it.
readDefinition :: [SpannedTok] -> Maybe (Definition, [SpannedTok])
readDefinition = \case
  written@(SpannedTok (TCs c) _ _) : rest
    | c `elem` ["newcommand", "renewcommand"] ->
        let (name, r1) = csArg (skipSpannedSp rest)
            (options, r2) = brackets (skipSpannedSp r1)
         in Just (definition written name (arityOf options) (untok . map stTok) r2)
    | c == "DeclareMathOperator" ->
        let (name, r1) = csArg (skipSpannedSp rest)
         in Just (definition written name (Right 0) (\body -> "\\operatorname{" <> untok (map stTok body) <> "}") (skipSpannedSp r1))
  _ -> Nothing
  where
    definition written@(SpannedTok tok start end) name arity bodyOf toks =
      let (body, rest) = groupArg toks
          consumed = take (length toks - length rest) toks
          bodyEnd = if null consumed then end else snd (spanOfToks consumed)
       in ( Definition
              { dfCommand = written,
                dfName = name,
                dfMeaning = case (name, arity, body) of
                  (Just n, Left why, _) -> Left ("`\\" <> n <> "` " <> why)
                  (Just n, Right count, Just _) -> Right (n, count, bodyOf)
                  _ -> Left (commandText tok),
                dfBody = fromMaybe [] body,
                dfSpan = (start, bodyEnd)
              },
            rest
          )
    csArg = \case
      SpannedTok (TCs n) _ _ : r -> (Just n, r)
      SpannedTok TBegin _ _ : SpannedTok (TCs n) _ _ : SpannedTok TEnd _ _ : r -> (Just n, r)
      -- not a name: what is in its place is not the body, nor the formula
      SpannedTok (TChar '*') _ _ : r -> (Nothing, snd (csArg (skipSpannedSp r)))
      SpannedTok TBegin _ _ : r -> (Nothing, snd (balancedSpanned 0 r))
      r -> (Nothing, r)
    -- the brackets between the name and the body: the number of arguments, and the default value of the first
    brackets = \case
      SpannedTok (TChar '[') _ _ : r ->
        let (inside, after) = bracket (0 :: Int) r
            (more, rest) = brackets (skipSpannedSp after)
         in (inside : more, rest)
      r -> ([], r)
    bracket depth = \case
      SpannedTok (TChar ']') _ _ : r | depth == 0 -> ([], r)
      r@(SpannedTok TEnd _ _ : _) | depth == 0 -> ([], r)
      t : r ->
        let depth' = case stTok t of TBegin -> depth + 1; TEnd -> depth - 1; _ -> depth
            (inside, after) = bracket depth' r
         in (stTok t : inside, after)
      [] -> ([], [])
    arityOf = \case
      [] -> Right 0
      [[TChar d]] | isDigit d -> Right (fromEnum d - fromEnum '0')
      [_] -> Left "の引数の数は [0] から [9] の形で書きます"
      _ -> Left "の引数には既定値を書けません"
    groupArg = \case
      SpannedTok TBegin _ _ : r -> let (inside, after) = balancedSpanned 0 r in (Just inside, after)
      -- the end of the group that has the definition is not its body
      r@(SpannedTok TEnd _ _ : _) -> (Nothing, r)
      t : r -> (Just [t], r)
      [] -> (Nothing, [])

-- | The macros that a formula defines, each with the UTF-8 byte span of its definition (root ADR 0884).
formulaDefinitions :: Text -> Map Text (Int, Int)
formulaDefinitions = Map.mapMaybe macroDefSpan . dsMacros . splitDefinitions

-- | The name of the environment that a display formula is, after its definitions, and an empty name for a formula with none.
displayEnvironment :: Text -> Text
displayEnvironment src = case skipSpannedSp (dsRest (splitDefinitions src)) of
  SpannedTok (TCs "begin") _ _ : rest -> fst (envNameSpanned rest)
  _ -> ""

-- | The errors of a formula, without G02802 of the names whose definition has an error.
withDefinitionDiags :: Definitions -> [MathDiag] -> [MathDiag]
withDefinitionDiags ds found = dsDiags ds <> filter (not . defined . mdError) found
  where
    defined = \case
      UnknownCommand name -> Set.member name (dsRejected ds)
      _ -> False

skipSp :: [Tok] -> [Tok]
skipSp = dropWhile (== TSpace)

skipSpannedSp :: [SpannedTok] -> [SpannedTok]
skipSpannedSp = dropWhile ((== TSpace) . stTok)

trimSpannedSp :: [SpannedTok] -> [SpannedTok]
trimSpannedSp = reverse . skipSpannedSp . reverse . skipSpannedSp

-- | The tokens up to the matching end of a group, and those after it.
balanced :: Int -> [Tok] -> ([Tok], [Tok])
balanced = balancedOn id

balancedSpanned :: Int -> [SpannedTok] -> ([SpannedTok], [SpannedTok])
balancedSpanned = balancedOn stTok

balancedOn :: (a -> Tok) -> Int -> [a] -> ([a], [a])
balancedOn tokOf = go
  where
    go depth = \case
      t : r | tokOf t == TEnd, depth == 0 -> ([], r)
      t : r ->
        let depth' = case tokOf t of TBegin -> depth + 1; TEnd -> depth - 1; _ -> depth
            (a, b) = go depth' r
         in (t : a, b)
      [] -> ([], [])

untok :: [Tok] -> Text
untok = T.concat . map one
  where
    one = \case
      TCs n | T.all isAsciiLetter n -> "\\" <> n <> " "
      TCs n -> "\\" <> n
      TChar c -> T.singleton c
      TBegin -> "{"
      TEnd -> "}"
      TSup -> "^"
      TSub -> "_"
      TAmp -> "&"
      TParam n -> "#" <> T.pack (show n)
      TSpace -> " "
      TFormula _ ps -> "\\ce {" <> untok (map plTok ps) <> "}"
    isAsciiLetter c = isAsciiLower c || isAsciiUpper c

-- | Expand the macros, to a depth of 64.
expand :: Map Text Macro -> [SpannedTok] -> ([Tok], [MathError])
expand ms sts = let (ps, es) = go (0 :: Int) (map placed sts) in (gatherFormulas ps, es)
  where
    go depth = \case
      [] -> ([], [])
      Placed (TCs n) at : rest
        | Just m <- Map.lookup n ms ->
            if depth > 64
              then ([], [MacroTooDeep])
              else
                let (body, rest', _) = callMacro m at rest
                 in go (depth + 1) (body <> rest')
      p : rest -> let (ps, es) = go depth rest in (p : ps, es)

placed :: SpannedTok -> Placed
placed (SpannedTok t s e) = Placed t (Place (s, e) Nothing)

{- | The body of a macro with its arguments, the tokens after the call, and the
end of the call. The tokens of the body are at the call; an argument keeps
the places of its own.
-}
callMacro :: Macro -> Place -> [Placed] -> ([Placed], [Placed], Int)
callMacro (Macro k body defSpan) at rest0 =
  let (args, rest, callEnd) = takeArgs k (snd (placeSpan at)) (skipPlacedSp rest0)
      -- a macro called by the body of another is at the outermost call
      bodyAt = case placeDef at of
        Just _ -> at
        Nothing -> Place (fst (placeSpan at), max (snd (placeSpan at)) callEnd) defSpan
      subst = \case
        TParam i | i >= 1, i <= length args -> args !! (i - 1)
        t -> [Placed t bodyAt]
   in (concatMap subst (tokenize body), rest, callEnd)
  where
    takeArgs :: Int -> Int -> [Placed] -> ([[Placed]], [Placed], Int)
    takeArgs 0 end r = ([], r, end)
    takeArgs n end r = case skipPlacedSp r of
      Placed TBegin _ : r' ->
        let (a, after) = balancedOn plTok 0 r'
            (as, final, end') = takeArgs (n - 1) (if null a then end else endOf (last a) + 1) after
         in (a : as, final, end')
      p : r' -> let (as, final, end') = takeArgs (n - 1) (endOf p) r' in ([p] : as, final, end')
      [] -> ([], [], end)
    endOf = snd . placeSpan . plPlace

skipPlacedSp :: [Placed] -> [Placed]
skipPlacedSp = dropWhile ((== TSpace) . plTok)

{- | Drop the places, except in the argument of @\\ce@, which becomes one token.
A @\\ce@ without an argument, or whose brace is not closed, is left for 'command'.
-}
gatherFormulas :: [Placed] -> [Tok]
gatherFormulas = \case
  Placed (TCs "ce") at : rest | Just (inside, end, after) <- group rest -> TFormula at {placeSpan = (fst (placeSpan at), max (snd (placeSpan at)) end)} inside : gatherFormulas after
  p : rest -> plTok p : gatherFormulas rest
  [] -> []
  where
    group toks = case skipPlacedSp toks of
      Placed TBegin _ : r -> close (0 :: Int) [] r
      p : r | plTok p `notElem` [TEnd, TAmp, TCs "\\", TCs "right", TCs "end"] -> Just ([p], snd (placeSpan (plPlace p)), r)
      _ -> Nothing
    close depth acc = \case
      [] -> Nothing
      p : r -> case plTok p of
        TEnd | depth == 0 -> Just (reverse acc, snd (placeSpan (plPlace p)), r)
        TEnd -> close (depth - 1) (p : acc) r
        TBegin -> close (depth + 1) (p : acc) r
        _ -> close depth (p : acc) r

-- | Expand macros in a cell while tracking call sites for G02818.
expandTracked :: Map Text Macro -> [SpannedTok] -> ([Tok], [MathDiag])
expandTracked ms sts = let (ps, ds) = goTop (map placed sts) in (gatherFormulas ps, ds)
  where
    goTop = \case
      [] -> ([], [])
      Placed (TCs n) at : rest
        | Just m <- Map.lookup n ms ->
            let (body, rest', callEnd) = callMacro m at rest
                (callStart, _) = placeSpan at
                defSpan = macroDefSpan m
                (expandedBody, es) = expandBody (0 :: Int) body
                diags0 = [mkMathDiag e (callStart, callEnd) defSpan | e <- es]
                (badToks, diags1) = checkDisplayStructure callStart callEnd defSpan (map plTok expandedBody)
                (restToks, restDiags) = goTop rest'
                safeExpanded = if null badToks then expandedBody else []
             in (safeExpanded <> restToks, diags0 <> diags1 <> restDiags)
      p : rest ->
        let (ps, ds) = goTop rest
         in (p : ps, ds)

    expandBody depth = \case
      [] -> ([], [])
      Placed (TCs n) at : rest
        | Just m <- Map.lookup n ms ->
            if depth > 64
              then ([], [MacroTooDeep])
              else
                let (body, rest', _) = callMacro m at rest
                 in expandBody (depth + 1) (body <> rest')
      p : rest -> let (ps, es) = expandBody depth rest in (p : ps, es)

    checkDisplayStructure :: Int -> Int -> Maybe (Int, Int) -> [Tok] -> ([Text], [MathDiag])
    checkDisplayStructure callStart callEnd defSpan = goCheck (0 :: Int)
      where
        goCheck depth = \case
          [] -> ([], [])
          TBegin : r -> goCheck (depth + 1) r
          TEnd : r -> goCheck (max 0 (depth - 1)) r
          TCs "begin" : r ->
            let (name, _) = envName r
                (moreNames, moreDiags) = goCheck (depth + 1) r
             in if depth == 0 && isOuterDisplayEnv name
                  then ("\\begin{" <> name <> "}" : moreNames, mkMathDiag (MacroGeneratedDisplayStructure ("\\begin{" <> name <> "}")) (callStart, callEnd) defSpan : moreDiags)
                  else (moreNames, moreDiags)
          TCs "end" : r ->
            let (name, _) = envName r
                (moreNames, moreDiags) = goCheck (max 0 (depth - 1)) r
             in if depth == 0 && isOuterDisplayEnv name
                  then ("\\end{" <> name <> "}" : moreNames, mkMathDiag (MacroGeneratedDisplayStructure ("\\end{" <> name <> "}")) (callStart, callEnd) defSpan : moreDiags)
                  else (moreNames, moreDiags)
          t : r
            | depth == 0,
              Just sym <- displayStructTok t ->
                let (moreNames, moreDiags) = goCheck depth r
                 in (sym : moreNames, mkMathDiag (MacroGeneratedDisplayStructure sym) (callStart, callEnd) defSpan : moreDiags)
            | otherwise -> goCheck depth r

    displayStructTok = \case
      TCs "\\" -> Just "\\\\"
      TAmp -> Just "&"
      TCs "tag" -> Just "\\tag"
      TCs "label" -> Just "\\label"
      TCs "notag" -> Just "\\notag"
      TCs "nonumber" -> Just "\\nonumber"
      _ -> Nothing

isOuterDisplayEnv :: Text -> Bool
isOuterDisplayEnv name =
  name `elem` ["align", "align*", "gather", "gather*", "equation", "equation*", "multline", "multline*", "prooftree", "mathpar"]

-- | Read inline math returning diagnostics with source byte spans.
parseMathWithDiags :: Map Text Macro -> Text -> ([Node], [MathDiag])
parseMathWithDiags ms src =
  let defs = splitDefinitions src
      (expanded, es) = expand (Map.union (dsMacros defs) ms) (dsRest defs)
      (nodes, rest, es') = parseList expanded
      extra = [UnbalancedBraces | not (null rest)]
      fullSpan = (0, utf8Len src)
   in (nodes, withDefinitionDiags defs [mkMathDiag e fullSpan Nothing | e <- es <> es' <> extra])

-- | A display formula: its rows, each with its cells (split at @&@), tag and label.
newtype Display = Display [DisplayRow]
  deriving stock (Eq, Show)

data DisplayRow = DisplayRow
  { drSpan :: !(Int, Int),
    drSource :: !Text,
    drCells :: [[Node]],
    drNumbered :: !Bool,
    drTag :: !(Maybe Text),
    drLabel :: !(Maybe Text),
    drCentred :: !Bool
  }
  deriving stock (Eq, Show)

{- | Read a display formula, splitting rows and columns from the unexpanded
source tokens so that row byte spans and row source strings preserve the
author's text and macro calls, while flagging macro-generated display structure
with G02818 (root ADR 0702).
-}
parseDisplayWithDiags :: Map Text Macro -> Text -> (Display, [MathDiag])
parseDisplayWithDiags ms src =
  let defs = splitDefinitions src
      macros = Map.union (dsMacros defs) ms
      srcBytes = TE.encodeUtf8 src
      (disp, bodyDiags) = case skipSpannedSp (dsRest defs) of
        SpannedTok (TCs "begin") _ _ : rest
          | (name, rest') <- envNameSpanned rest,
            name == "prooftree" ->
              let (body, _) = envBodySpanned name rest'
                  bodyTrim = trimSpannedSp body
                  rSpan = spanOfToks bodyTrim
                  rSrc = sliceBytes srcBytes rSpan
                  (expanded, ds1) = expandTracked macros bodyTrim
                  (n, es') = proofTree expanded
               in ( Display [DisplayRow rSpan rSrc [[n]] False Nothing Nothing True],
                    ds1 <> [mkMathDiag e rSpan Nothing | e <- es']
                  )
          | (name, rest') <- envNameSpanned rest,
            name == "mathpar" ->
              let (body, _) = envBodySpanned name rest'
                  rawRows = filter (not . null) (map trimSpannedSp (splitRowsSpanned body))
                  items = [i | r <- rawRows, i <- splitTopSpanned ((== TCs "and") . stTok) r, not (all ((== TSpace) . stTok) i)]
                  (expandedItems, itemDiags) = unzip [expandTracked macros it | it <- items]
                  rows = packItems expandedItems
                  row is =
                    let ps = [let (ns, _, e) = parseList i in (ns, e) | i <- is]
                        rSpan = spanOfToks body
                        rSrc = sliceBytes srcBytes rSpan
                     in (DisplayRow rSpan rSrc [intercalate [NSpace 36] (map fst ps)] False Nothing Nothing True, concatMap snd ps)
                  built = map row rows
               in ( Display (map fst built),
                    concat itemDiags <> [mkMathDiag e (0, utf8Len src) Nothing | (_, es) <- built, e <- es]
                  )
          | (name, rest') <- envNameSpanned rest,
            Just starred <- lookup name alignEnvs ->
              let (body, _) = envBodySpanned name rest'
                  rows = filter (not . null) (map trimSpannedSp (splitRowsSpanned body))
                  centred = name `elem` ["gather", "gather*", "multline", "multline*"]
                  allowCols = name `elem` ["align", "align*"]
                  parsed = [parseDisplayRow srcBytes macros starred centred allowCols r | r <- rows]
               in (Display (map fst parsed), concatMap snd parsed)
        toks ->
          let trimmed = trimSpannedSp toks
              (row, ds) = parseDisplayRow srcBytes macros False False False trimmed
           in (Display [row], ds)
   in (disp, withDefinitionDiags defs bodyDiags)
  where
    alignEnvs = [("align", False), ("align*", True), ("gather", False), ("gather*", True), ("equation", False), ("equation*", True), ("multline", False), ("multline*", True)]

parseDisplayRow :: BS.ByteString -> Map Text Macro -> Bool -> Bool -> Bool -> [SpannedTok] -> (DisplayRow, [MathDiag])
parseDisplayRow srcBytes macros starred centred allowCols toks0 =
  let rSpan@(rStart, rEnd) = spanOfToks toks0
      toks = starTagsSpanned toks0
      (tagStar, rm1, t0) = takeCommandArgSpanned "tag*" toks
      (tagPlain, rm2, t1) = takeCommandArgSpanned "tag" t0
      (qedSpans, t1') = extractCmdSpanned "qedhere" t1
      (label, rm3, t2) = takeCommandArgSpanned "label" t1'
      (noNumSpans1, t2') = extractCmdSpanned "notag" t2
      (noNumSpans2, t3) = extractCmdSpanned "nonumber" t2'
      qed = not (null qedSpans)
      noNumber = not (null noNumSpans1) || not (null noNumSpans2)
      tag = fmap (("\x1d" <>) . untok . map stTok) tagStar <|> fmap (untok . map stTok) tagPlain <|> (if qed then Just "\x1d\x25A1" else Nothing)
      removedSpans = rm1 <> rm2 <> qedSpans <> rm3 <> noNumSpans1 <> noNumSpans2
      rSource = removeSpansFromRow srcBytes rStart rEnd removedSpans
      cells = if allowCols then splitTopSpanned ((== TAmp) . stTok) t3 else [t3]
      (cellNodes, cellDiags) = unzip (map parseCell cells)
   in ( DisplayRow
          { drSpan = rSpan,
            drSource = rSource,
            drCells = cellNodes,
            drNumbered = not starred && not noNumber,
            drTag = tag,
            drLabel = untok . map stTok <$> label,
            drCentred = centred
          },
        concat cellDiags
      )
  where
    parseCell cToks =
      let (expanded, ds1) = expandTracked macros cToks
          (ns, rest, es) = parseList expanded
          extra = [UnbalancedBraces | not (null rest)]
          cSpan = if null cToks then (fst (spanOfToks toks0), fst (spanOfToks toks0)) else spanOfToks cToks
       in (ns, ds1 <> [mkMathDiag e cSpan Nothing | e <- es <> extra])

    starTagsSpanned = \case
      SpannedTok (TCs "tag") s _ : SpannedTok (TChar '*') _ e : r -> SpannedTok (TCs "tag*") s e : starTagsSpanned r
      t : r -> t : starTagsSpanned r
      [] -> []

spanOfToks :: [SpannedTok] -> (Int, Int)
spanOfToks [] = (0, 0)
spanOfToks (t : ts) = (stStart t, stEnd (foldl (\_ x -> x) t ts))

sliceBytes :: BS.ByteString -> (Int, Int) -> Text
sliceBytes bs (s, e)
  | e <= s = ""
  | otherwise = TE.decodeUtf8 (BS.take (e - s) (BS.drop s bs))

removeSpansFromRow :: BS.ByteString -> Int -> Int -> [(Int, Int)] -> Text
removeSpansFromRow bs rStart rEnd spansToRemove =
  let sorted = filter (\(s, e) -> e > s) (sortSpans spansToRemove)
      pieces = go rStart sorted
   in T.strip (T.concat pieces)
  where
    go cur [] = [sliceBytes bs (cur, rEnd)]
    go cur ((s, e) : rest)
      | s <= cur = go (max cur e) rest
      | otherwise =
          let before = sliceBytes bs (cur, s)
              afterChunk = go e rest
           in before : afterChunk
    sortSpans [] = []
    sortSpans (x : xs) =
      let smaller = sortSpans [y | y <- xs, fst y <= fst x]
          larger = sortSpans [y | y <- xs, fst y > fst x]
       in smaller <> [x] <> larger

extractCmdSpanned :: Text -> [SpannedTok] -> ([(Int, Int)], [SpannedTok])
extractCmdSpanned name = go (0 :: Int)
  where
    go depth = \case
      [] -> ([], [])
      SpannedTok (TCs n) s e : rest
        | depth == 0,
          n == name ->
            let (rs, rest') = go depth rest
             in ((s, e) : rs, rest')
      t : rest ->
        let depth' = updateDepth depth t
            (rs, rest') = go depth' rest
         in (rs, t : rest')

takeCommandArgSpanned :: Text -> [SpannedTok] -> (Maybe [SpannedTok], [(Int, Int)], [SpannedTok])
takeCommandArgSpanned name = go (0 :: Int)
  where
    go depth = \case
      [] -> (Nothing, [], [])
      SpannedTok (TCs n) s _ : rest
        | depth == 0,
          n == name,
          SpannedTok TBegin _ _ : r <- skipSpannedSp rest ->
            let (a, after) = balancedSpanned 0 r
                argEnd = if null a then s else stEnd (last a) + 1
             in (Just a, [(s, argEnd)], after)
      t : rest ->
        let depth' = updateDepth depth t
            (a, rs, r) = go depth' rest
         in (a, rs, t : r)

updateDepth :: Int -> SpannedTok -> Int
updateDepth depth t = case stTok t of
  TBegin -> depth + 1
  TEnd -> max 0 (depth - 1)
  TCs "begin" -> depth + 1
  TCs "end" -> max 0 (depth - 1)
  _ -> depth

envNameSpanned :: [SpannedTok] -> (Text, [SpannedTok])
envNameSpanned toks = case skipSpannedSp toks of
  SpannedTok TBegin _ _ : r -> let (a, after) = balancedSpanned 0 r in (untok (map stTok a), after)
  r -> ("", r)

envBodySpanned :: Text -> [SpannedTok] -> ([SpannedTok], [SpannedTok])
envBodySpanned name = go (0 :: Int)
  where
    go depth = \case
      SpannedTok (TCs "end") _ _ : rest | depth == 0 -> let (_, after) = envNameSpanned rest in ([], after)
      t@(SpannedTok (TCs "end") _ _) : rest -> let (a, b) = go (max 0 (depth - 1)) rest in (t : a, b)
      t@(SpannedTok (TCs "begin") _ _) : rest -> let (a, b) = go (depth + 1) rest in (t : a, b)
      t : rest -> let (a, b) = go depth rest in (t : a, b)
      [] -> ([], [])
    _ = name

splitRowsSpanned :: [SpannedTok] -> [[SpannedTok]]
splitRowsSpanned = moveGaps . splitTopSpanned ((== TCs "\\") . stTok)
  where
    moveGaps = \case
      r1 : r2 : rest
        | SpannedTok (TChar '[') s _ : more <- skipSpannedSp r2,
          (dim, SpannedTok (TChar ']') _ e : after) <- break ((== TChar ']') . stTok) more ->
            (r1 <> [SpannedTok (TCs "golem@rowgap") s e, SpannedTok TBegin s s] <> dim <> [SpannedTok TEnd e e]) : moveGaps (after : rest)
      r : rest -> r : moveGaps rest
      [] -> []

splitTopSpanned :: (SpannedTok -> Bool) -> [SpannedTok] -> [[SpannedTok]]
splitTopSpanned isSep = go (0 :: Int) []
  where
    go depth acc = \case
      [] -> [reverse acc]
      t : rest
        | depth == 0, isSep t -> reverse acc : go depth [] rest
        | otherwise -> go (updateDepth depth t) (t : acc) rest

packItems :: [[Tok]] -> [[[Tok]]]
packItems = go [] 0
  where
    width i = fromIntegral (length (filter (/= TSpace) i)) / 2 :: Rational
    go acc w = \case
      [] -> [reverse acc | not (null acc)]
      i : more
        | null acc -> go [i] (width i) more
        | w + 2 + width i <= 30 -> go (i : acc) (w + 2 + width i) more
        | otherwise -> reverse acc : go [i] (width i) more

proofTree :: [Tok] -> (Node, [MathError])
proofTree = go [] Nothing Nothing
  where
    go stack left right toks = case skipSp toks of
      TCs c : r
        | c `elem` ["AxiomC", "Axiom"] -> text r $ \a -> go (a : stack) left right
        | Just n <- lookup c [("UnaryInfC", 1), ("UnaryInf", 1), ("BinaryInfC", 2), ("BinaryInf", 2), ("TrinaryInfC", 3), ("TrinaryInf", 3), ("QuaternaryInfC", 4)] ->
            text r $ \a ->
              let (ps, stack') = splitAt n stack
               in go (NInfer left (map pure (reverse ps)) [a] right : stack') Nothing Nothing
        | c == "RightLabel" -> text r $ \a -> go stack left (Just [a])
        | c == "LeftLabel" -> text r $ \a -> go stack (Just [a]) right
        | otherwise -> go stack left right r
      _ : r -> go stack left right r
      [] -> case stack of
        n : _ -> (n, [])
        [] -> (NGroup [], [MissingArgument "prooftree"])
    text r next =
      let (raw, r') = rawArgument r
          (a, es) = textMath raw
          (n, es') = next a r'
       in (n, es <> es')

envName :: [Tok] -> (Text, [Tok])
envName toks = case skipSp toks of
  TBegin : r -> let (a, after) = balanced 0 r in (untok a, after)
  r -> ("", r)

envBody :: Text -> [Tok] -> ([Tok], [Tok])
envBody name = go (0 :: Int)
  where
    go depth = \case
      TCs "end" : rest | depth == 0 -> let (_, after) = envName rest in ([], after)
      TCs "end" : rest -> let (a, b) = go (depth - 1) rest in (TCs "end" : a, b)
      TCs "begin" : rest -> let (a, b) = go (depth + 1) rest in (TCs "begin" : a, b)
      t : rest -> let (a, b) = go depth rest in (t : a, b)
      [] -> ([], [])
    _ = name

splitRows :: [Tok] -> [[Tok]]
splitRows = moveGaps . splitTop (== TCs "\\")
  where
    moveGaps = \case
      r1 : r2 : rest
        | TChar '[' : more <- skipSp r2,
          (dim, TChar ']' : after) <- break (== TChar ']') more ->
            (r1 <> [TCs "golem@rowgap", TBegin] <> dim <> [TEnd]) : moveGaps (after : rest)
      r : rest -> r : moveGaps rest
      [] -> []

splitCells :: [Tok] -> [[Tok]]
splitCells = splitTop (== TAmp)

splitTop :: (Tok -> Bool) -> [Tok] -> [[Tok]]
splitTop isSep = go (0 :: Int) []
  where
    go depth acc = \case
      [] -> [reverse acc]
      t : rest
        | depth == 0, isSep t -> reverse acc : go depth [] rest
        | otherwise ->
            let depth' = case t of
                  TBegin -> depth + 1
                  TEnd -> depth - 1
                  TCs "begin" -> depth + 1
                  TCs "end" -> depth - 1
                  _ -> depth
             in go depth' (t : acc) rest

-- | Read nodes until the end of the group; the tokens after it.
parseList :: [Tok] -> ([Node], [Tok], [MathError])
parseList toks = case toks of
  [] -> ([], [], [])
  TEnd : _ -> ([], toks, [])
  TCs "right" : _ -> ([], toks, [])
  TCs "end" : _ -> ([], toks, [])
  TCs "\\" : rest -> let (ns, r, es) = parseList rest in (ns, r, RowBreakOutside : es)
  TAmp : rest -> let (ns, r, es) = parseList rest in (ns, r, AlignmentOutside : es)
  TSpace : rest -> parseList rest
  TSup : rest -> attach True (NGroup []) rest
  TSub : rest -> attach False (NGroup []) rest
  _ ->
    let (atom, rest, es) = parseAtom toks
        (scripted, rest', es') = scripts atom rest
        (more, rest'', es'') = parseList rest'
     in (scripted : more, rest'', es <> es' <> es'')
  where
    attach up base rest =
      let (scripted, rest', es) = scripts base ((if up then TSup else TSub) : rest)
          (more, rest'', es') = parseList rest'
       in (scripted : more, rest'', es <> es')

-- | The scripts after a nucleus; primes are superscripts.
scripts :: Node -> [Tok] -> (Node, [Tok], [MathError])
scripts base = go Nothing Nothing
  where
    go sup sub toks = case skipSp toks of
      TChar '\'' : rest -> go (Just (fromMaybe [] sup <> [NChar VUpright '′' Ord])) sub rest
      TSup : rest ->
        let (arg, rest', es) = argument rest
            (n, r, es') = go (Just (fromMaybe [] sup <> arg)) sub rest'
         in (n, r, es <> es')
      TSub : rest ->
        let (arg, rest', es) = argument rest
            (n, r, es') = go sup (Just (fromMaybe [] sub <> arg)) rest'
         in (n, r, es <> es')
      TCs "limits" : rest -> go sup sub rest `withBase` setLimits (Just True)
      TCs "nolimits" : rest -> go sup sub rest `withBase` setLimits (Just False)
      rest -> (finish sup sub, rest, [])
      where
        withBase (n, r, es) f = (f n, r, es)
    finish Nothing Nothing = base
    finish sup sub = NScripts base sup sub
    setLimits l = \case
      NScripts b sup sub -> NScripts (setLimits l b) sup sub
      NBigOp c d _ -> NBigOp c d l
      NOpName t d _ -> NOpName t d l
      n -> n

limWord :: Node
limWord = NVariant VUpright [NChar VNormal c Ord | c <- "lim"]

classOfNodes :: [Node] -> AtomClass
classOfNodes = \case
  [NChar _ _ c] -> c
  [NClass c _] -> c
  [NBigOp {}] -> Op
  _ -> Ord

{- | Text with formulas between dollar signs. Of the errors in the formulas only
those of @\\ce@ are reported (root ADR 0806).
-}
textMath :: [Tok] -> (Node, [MathError])
textMath toks = case splitTop (== TChar '$') toks of
  [t] -> (NText (plain t), [])
  pieces ->
    let (nodes, errs) = unzip [if odd i then formulaIn p else (NText (plain p), []) | (i, p) <- zip [0 :: Int ..] pieces, not (null p)]
     in (NGroup nodes, concat errs)
  where
    formulaIn p = let (ns, _, es) = parseList p in (NGroup ns, [e | e@(UnreadableFormula _ _) <- es])
    plain = T.replace "\x2010" "-" . untok

modWord :: Node
modWord = NVariant VUpright [NChar VNormal c Ord | c <- "mod"]

argument :: [Tok] -> ([Node], [Tok], [MathError])
argument toks = case skipSp toks of
  TBegin : rest ->
    let (ns, rest', es) = parseList rest
     in case rest' of
          TEnd : after -> (ns, after, es)
          _ -> (ns, rest', es <> [UnbalancedBraces])
  [] -> ([], [], [MissingArgument "argument"])
  t : rest -> let (n, rest', es) = parseAtom (t : rest) in ([n], rest', es)

rawArgument :: [Tok] -> ([Tok], [Tok])
rawArgument toks = case skipSp toks of
  TBegin : rest -> balanced 0 rest
  t : rest -> ([t], rest)
  [] -> ([], [])

optional :: [Tok] -> (Maybe [Node], [Tok], [MathError])
optional toks = case skipSp toks of
  TChar '[' : rest ->
    let (inside, after) = break (== TChar ']') rest
        (ns, r, es) = parseList inside
     in (Just ns, drop 1 after, es <> [UnbalancedBraces | not (null r)])
  _ -> (Nothing, toks, [])

parseAtom :: [Tok] -> (Node, [Tok], [MathError])
parseAtom toks = case toks of
  TBegin : rest ->
    let (ns, rest', es) = parseList rest
     in case rest' of
          TEnd : after -> (NGroup ns, after, es)
          _ -> (NGroup ns, rest', es <> [UnbalancedBraces])
  TChar '-' : rest -> (NChar VNormal '\x2212' Bin, rest, [])
  TChar '*' : rest -> (NChar VNormal '\x2217' Bin, rest, [])
  TChar c : rest
    | Just (BigOp ch lim) <- bigOperatorChar c -> (NBigOp ch lim Nothing, rest, [])
    | otherwise -> (NChar VNormal c (charClass c), rest, [])
  TCs name : rest -> command name rest
  TFormula at inside : rest -> case readReaction inside of
    Right terms -> (NGroup (reactionNodes terms), rest, [])
    Left (Unreadable reason ps) -> (NError "ce", rest, [UnreadableFormula reason (placeOf at ps)])
  TEnd : rest -> (NGroup [], rest, [UnbalancedBraces])
  t : rest -> (NGroup [], rest, [Unsupported (T.pack (show t))])
  [] -> (NGroup [], [], [MissingArgument "atom"])

-- | The place of the tokens, or that of the whole @\\ce@ when there are none.
placeOf :: Place -> [Placed] -> Place
placeOf whole = \case
  [] -> whole
  ps@(p : _) -> (plPlace p) {placeSpan = (fst (placeSpan (plPlace p)), maximum (map (snd . placeSpan . plPlace) ps))}

-- | The nodes of a chemical formula or a reaction (root ADR 0806).
reactionNodes :: Reaction -> [Node]
reactionNodes = concatMap term
  where
    term = \case
      Operator op -> [case op of Plus -> NChar VNormal '+' Bin; Minus -> NChar VNormal '\x2212' Bin; Equals -> NChar VNormal '=' Rel]
      Arrow kind Nothing Nothing -> [NChar VNormal (arrowChar kind) Rel]
      Arrow kind above below -> [NXArrow (arrowChar kind) (reactionNodes <$> below) (maybe [] reactionNodes above)]
      Formula coefficient ps -> coefficientNodes coefficient <> partNodes ps
    arrowChar = \case ToRight -> '→'; ToLeft -> '←'; Both -> '↔'; Equilibrium -> '⇌'
    coefficientNodes = maybe [] (\t -> textNodes t <> [NSpace 3])
    partNodes = \case
      Nuclide mass atomic : more -> NScripts (NGroup []) (textNodes <$> mass) (textNodes <$> atomic) : partNodes more
      Symbol t sub up : more -> withScripts (word t) sub up : partNodes more
      Bracket c sub up : more -> withScripts (ordinary c) sub up : partNodes more
      Bond kind : more -> ordinary (case kind of Single -> '\x2212'; Double -> '='; Triple -> '≡') : partNodes more
      Dot coefficient : more -> NChar VNormal '⋅' Bin : coefficientNodes coefficient <> partNodes more
      [] -> []
    -- the superscript goes after the subscript, not above it
    withScripts base sub up =
      let lowered = maybe base (NScripts base Nothing . Just . textNodes) sub
       in maybe lowered (\u -> NScripts lowered (Just (textNodes u)) Nothing) up
    word t = case T.unpack t of
      [c] -> NChar VUpright c Ord
      _ -> NWord t
    textNodes = map group . T.groupBy (\a b -> isAsciiUpper a && isAsciiUpper b)
    group t = case T.unpack t of
      [c]
        | c == '-' -> ordinary '\x2212'
        | c == '+' -> ordinary c
        | not (isAsciiUpper c) -> NChar VNormal c Ord
      _ -> word t
    -- a charge or a bond, without the space of an operator; or a bracket, which MathML would stretch over the scripts
    ordinary c = NChar VUpright c Ord

command :: Text -> [Tok] -> (Node, [Tok], [MathError])
command name rest
  | name == "qed" = (NGroup [NSpace 18, NChar VNormal '\x25A1' Ord], rest, [])
  | name == "qedhere" = (NGroup [], rest, [])
  | name == "colon" = (NClass Punct [NSpace 2, NChar VNormal ':' Ord, NSpace 3], rest, [])
  | Just (c, cls) <- symbolOf name = (NChar VNormal c cls, rest, [])
  | Just (BigOp c lim) <- bigOperator name = (NBigOp c lim Nothing, rest, [])
  | Just (t, lim) <- operatorName name = (NOpName t lim Nothing, rest, [])
  | Just mu <- spaceOf name = (NSpace mu, rest, [])
  | Just (c, stretch) <- accentOf name = one (NAccent c stretch)
  | name == "operatorname" || name == "operatorname*" = opname False rest
  | Just v <- variantOf name = one (NVariant v)
  | name == "bmod" = (NGroup [NSpace 5, modWord, NSpace 5], rest, [])
  | name == "pmod" = let (a, r, es) = argument rest in (NGroup ([NSpace 8, NChar VNormal '(' Open, modWord, NSpace 6] <> a <> [NChar VNormal ')' Close]), r, es)
  | name == "mod" = let (a, r, es) = argument rest in (NGroup ([NSpace 12, modWord, NSpace 6] <> a), r, es)
  | otherwise = case name of
      "frac" -> two (NFrac FracRule Nothing)
      "dfrac" -> two (NFrac FracRule (Just SDisplay))
      "tfrac" -> two (NFrac FracRule (Just SText))
      "binom" -> two (\a b -> NLeftRight (Just '(') [NFrac FracNoRule Nothing a b] (Just ')'))
      "dbinom" -> two (\a b -> NLeftRight (Just '(') [NFrac FracNoRule (Just SDisplay) a b] (Just ')'))
      "tbinom" -> two (\a b -> NLeftRight (Just '(') [NFrac FracNoRule (Just SText) a b] (Just ')'))
      "sqrt" ->
        let (idx, r1, es1) = optional rest
            (body, r2, es2) = argument r1
         in (NSqrt idx body, r2, es1 <> es2)
      "left" ->
        let (open, r1, es1) = delim rest
            (body, r2, es2) = parseList r1
         in case r2 of
              TCs "right" : r3 ->
                let (close, r4, es3) = delim r3
                 in (NLeftRight open body close, r4, es1 <> es2 <> es3)
              _ -> (NLeftRight open body Nothing, r2, es1 <> es2 <> [UnmatchedLeft])
      "middle" -> let (d, r, es) = delim rest in (NMiddle d, r, es)
      "right" -> (NGroup [], rest, [UnmatchedRight])
      "text" -> textArg
      "mbox" -> textArg
      "textrm" -> textArg
      "overline" -> one NOverline
      "underline" -> one NUnderline
      "golem@rowgap" -> case skipSp rest of
        TBegin : r ->
          let (a, after) = balanced 0 r
           in case dimension (untok a) of
                Just em -> (NRowGap em, after, [])
                Nothing -> (NGroup [], after, [Unsupported ("\\\\[" <> untok a <> "]")])
        _ -> (NGroup [], rest, [])
      "phantom" -> one (NPhantom True True)
      "textsf" -> textArg
      "textsc" -> textArg
      "textit" -> textArg
      "textbf" -> textArg
      "textup" -> textArg
      "textnormal" -> textArg
      "texttt" -> textArg
      "emph" -> textArg
      "hline" -> (NGroup [], rest, [])
      "overset" -> two (\a b -> NOver (classOfNodes b) b (Just a) Nothing)
      "underset" -> two (\a b -> NOver (classOfNodes b) b Nothing (Just a))
      "stackrel" -> two (\a b -> NOver Rel b (Just a) Nothing)
      "xrightarrow" -> xarrow '→'
      "xleftarrow" -> xarrow '←'
      "xRightarrow" -> xarrow '⇒'
      "xLeftarrow" -> xarrow '⇐'
      "xleftrightarrow" -> xarrow '↔'
      "xLeftrightarrow" -> xarrow '⇔'
      "xmapsto" -> xarrow '↦'
      "overrightarrow" -> one (NWideArrow '→' True)
      "overleftarrow" -> one (NWideArrow '←' True)
      "overleftrightarrow" -> one (NWideArrow '↔' True)
      "underrightarrow" -> one (NWideArrow '→' False)
      "underleftarrow" -> one (NWideArrow '←' False)
      "varprojlim" -> (NClass Op [NWideArrow '←' False [limWord]], rest, [])
      "varinjlim" -> (NClass Op [NWideArrow '→' False [limWord]], rest, [])
      "varliminf" -> (NClass Op [NUnderline [limWord]], rest, [])
      "varlimsup" -> (NClass Op [NOverline [limWord]], rest, [])
      "inferrule" -> inferrule
      "inferrule*" -> inferrule
      "infer" ->
        let (lbl, r1, es1) = optional rest
            (concl, r2) = rawArgument r1
            (prem, r3) = rawArgument r2
            (ps, es2) = unzip [parsed t | t <- splitTop (== TAmp) prem, not (all (== TSpace) t)]
            (c, es3) = parsed concl
         in (NInfer Nothing ps c lbl, r3, es1 <> concat es2 <> es3)
      "mathord" -> one (NClass Ord)
      "mathop" -> one (NClass Op)
      "mathbin" -> one (NClass Bin)
      "mathrel" -> one (NClass Rel)
      "mathopen" -> one (NClass Open)
      "mathclose" -> one (NClass Close)
      "mathpunct" -> one (NClass Punct)
      "mathinner" -> one (NClass Inner)
      "hphantom" -> one (NPhantom True False)
      "vphantom" -> one (NPhantom False True)
      "displaystyle" -> (NStyle SDisplay, rest, [])
      "textstyle" -> (NStyle SText, rest, [])
      "scriptstyle" -> (NStyle SScript, rest, [])
      "scriptscriptstyle" -> (NStyle SScriptScript, rest, [])
      "begin" -> environment rest
      -- the argument is missing or not closed: a complete one is a 'TFormula'
      "ce" -> case skipSp rest of
        TBegin : _ -> (NError "ce", [], [UnbalancedBraces])
        _ -> (NError "ce", rest, [MissingArgument "ce"])
      "not" -> let (n, r, es) = parseAtom rest in (NGroup [n, NSpace (-9), NChar VUpright '/' Rel], r, es)
      _
        | Just (k, cls) <- lookup name bigs -> let (d, r, es) = delim rest in (NBig k cls d, r, es)
        | name `elem` unsupported -> (NError name, rest, [Unsupported name])
        | otherwise -> (NError name, rest, [UnknownCommand name])
  where
    one f = let (a, r, es) = argument rest in (f a, r, es)
    two f =
      let (a, r1, es1) = argument rest
          (b, r2, es2) = argument r1
       in (f a b, r2, es1 <> es2 <> [MissingArgument name | null (skipSp r1) && null b])
    textArg = let (raw, r) = rawArgument rest; (n, es) = textMath raw in (n, r, es)
    xarrow c =
      let (below, r1, es1) = optional rest
          (above, r2, es2) = argument r1
       in (NXArrow c below above, r2, es1 <> es2)
    parsed t = let (ns, _, es) = parseList t in (ns, es)
    inferrule =
      let r0 = case rest of
            TChar '*' : r -> r
            _ -> rest
          (nm, r1) = case skipSp r0 of
            TChar '[' : more -> let (inside, after) = break (== TChar ']') more in (Just (optionName inside), drop 1 after)
            r -> (Nothing, r)
          (prem, r2) = rawArgument r1
          (concl, r3) = rawArgument r2
          (ps, es1) = unzip [parsed t | t <- splitRows prem, not (all (== TSpace) t)]
          (c, es2) = parsed concl
          (label, es3) = maybe (Nothing, []) (\raw -> let (n, es) = textMath raw in (Just [n], es)) nm
       in (NInfer label ps c Nothing, r3, es3 <> concat es1 <> es2)
    optionName toks = case break (== TChar '=') toks of
      (_, TChar '=' : v) -> v
      _ -> toks
    opname _ r = case r of
      TChar '*' : r2 -> let (raw, r') = rawArgument r2 in (NOpName (untok raw) True Nothing, r', [])
      _ ->
        let (raw, r') = rawArgument r
         in (NOpName (untok raw) (name == "operatorname*") Nothing, r', [])
    bigs = [(n <> s, (k, c)) | (n, k) <- [("big", 1), ("Big", 2), ("bigg", 3), ("Bigg", 4)], (s, c) <- [("", Ord), ("l", Open), ("r", Close), ("m", Rel)]]
    unsupported = ["def", "let", "catcode", "expandafter", "color", "textcolor", "hbox", "vbox", "raisebox", "setmathfont", "AxiomC"]

delim :: [Tok] -> (Maybe Char, [Tok], [MathError])
delim toks = case skipSp toks of
  TChar c : r -> res (Right c) r
  TCs n : r -> res (Left n) r
  r -> (Nothing, r, [BadDelimiter ""])
  where
    res d r = case delimiterOf d of
      Just c -> (c, r, [])
      Nothing -> (Nothing, r, [BadDelimiter (either id T.singleton d)])

environment :: [Tok] -> (Node, [Tok], [MathError])
environment toks =
  let (name, rest) = envName toks
      (rest', _) = case (name, skipSp rest) of
        ("array", TBegin : r) -> let (_, aft) = balanced 0 r in (aft, ())
        _ -> (rest, ())
      (body, after) = envBody name rest'
      rows = filter (not . all (== TSpace)) (splitRows body)
      cells = [[let (ns, _, errs) = parseList c in (ns, errs) | c <- splitCells r] | r <- rows]
      es = concat [e | row <- cells, (_, e) <- row]
      matrix = map (map fst) cells
   in case lookup name kinds of
        _ | name == "prooftree" -> let (n, es') = proofTree body in (n, after, es')
        _ | name `elem` displayOnlyEnvs -> (NError name, after, InlineAlignmentEnvironment name : es)
        Just k -> (NMatrix k matrix, after, es)
        Nothing -> (NError name, after, UnknownEnvironment name : es)
  where
    displayOnlyEnvs = ["equation", "equation*", "align", "align*", "gather", "gather*", "multline", "multline*", "split"]
    kinds =
      [ ("matrix", MPlain),
        ("pmatrix", MParen),
        ("bmatrix", MBracket),
        ("Bmatrix", MBrace),
        ("vmatrix", MVert),
        ("Vmatrix", MDoubleVert),
        ("smallmatrix", MSmall),
        ("cases", MCases),
        ("aligned", MAligned),
        ("gathered", MGathered),
        ("array", MArray),
        ("split", MAligned)
      ]

dimension :: Text -> Maybe Rational
dimension t0 =
  let t = T.strip t0
      (num, unit) = T.span (\c -> isDigit c || c == '.' || c == '-') t
      perEm = lookup (T.strip unit) [("em", 1), ("ex", 0.45), ("mu", 1 / 18), ("pt", 0.1), ("bp", 0.10037), ("mm", 0.28453), ("cm", 2.8453), ("in", 7.227)]
   in case (reads (fixNum (T.unpack num)) :: [(Double, String)], perEm) of
        -- one whose length 64 bits could not hold is not read, as 'Golem.Length.readZw' (root ADR 0869)
        ([(x, "")], Just u) | let r = toRational x * u, abs r < 2 ^ (23 :: Int) -> Just r
        _ -> Nothing
  where
    fixNum = \case
      '.' : more -> "0." <> more
      '-' : '.' : more -> "-0." <> more
      n -> n

{- | The nodes in an alphabet, down to the letters: a letter with an alphabet
of its own keeps it.
-}
restyle :: Variant -> Node -> Node
restyle v = \case
  -- PROTOTYPE: a hyphen in a sans-serif or monospace name (a rule name such as T-App) is a hyphen, not a minus
  NChar VNormal '\x2212' Bin | v `elem` [VSans, VMono] -> NChar v '-' Ord
  NChar VNormal c cls -> NChar v c cls
  NGroup ns -> NGroup (go ns)
  NClass cls ns -> NClass cls (go ns)
  NScripts b sup sub -> NScripts (restyle v b) (go <$> sup) (go <$> sub)
  NFrac kind st a b -> NFrac kind st (go a) (go b)
  NSqrt i b -> NSqrt (go <$> i) (go b)
  NLeftRight l b r -> NLeftRight l (go b) r
  NAccent c stretch b -> NAccent c stretch (go b)
  NOverline b -> NOverline (go b)
  NUnderline b -> NUnderline (go b)
  NMatrix kind rows -> NMatrix kind (map (map go) rows)
  NPhantom w h b -> NPhantom w h (go b)
  NOver cls b up lo -> NOver cls (go b) (go <$> up) (go <$> lo)
  NXArrow c lo up -> NXArrow c (go <$> lo) (go up)
  NWideArrow c over b -> NWideArrow c over (go b)
  n -> n
  where
    go = map (restyle v)

-- | Convert a list of parsed math AST nodes into the semantic IR 'MathExpr'.
nodesToMathExpr :: [Node] -> MathExpr
nodesToMathExpr = \case
  [n] -> nodeToMathExpr n
  ns -> MathSeq (map nodeToMathExpr ns)

-- | Convert a single parsed math AST node into the semantic IR 'MathExpr'.
nodeToMathExpr :: Node -> MathExpr
nodeToMathExpr = \case
  NChar v c cls ->
    let sc = styleChar v c
     in case cls of
          Ord
            | isDigit c -> MathOp "mn" [MathAtom (T.singleton sc)]
            -- a letter that an atom would set in italics
            | styleChar VNormal sc /= sc -> MathOp "mathrm" [MathAtom (T.singleton sc)]
            -- a sign that is not an operator, as a charge or a bond is, or a bracket that does not stretch
            | v == VUpright, charClass c `elem` [Bin, Rel, Open, Close] -> MathOp "mi" [MathAtom (T.singleton sc)]
            | otherwise -> MathAtom (T.singleton sc)
          _ -> MathOp "mo" [MathAtom (T.singleton sc)]
  NGroup ns -> nodesToMathExpr ns
  NScripts b sup sub -> MathScript (nodeToMathExpr b) (nodesToMathExpr <$> sup) (nodesToMathExpr <$> sub)
  NFrac kind st a b ->
    let tag = case (kind, st) of
          (FracRule, Nothing) -> "frac"
          (FracRule, Just SDisplay) -> "dfrac"
          (FracRule, Just SText) -> "tfrac"
          (FracNoRule, Nothing) -> "frac-norule"
          (FracNoRule, Just SDisplay) -> "dfrac-norule"
          (FracNoRule, Just SText) -> "tfrac-norule"
          (FracRule, _) -> "frac"
          (FracNoRule, _) -> "frac-norule"
     in MathOp tag [nodesToMathExpr a, nodesToMathExpr b]
  NSqrt Nothing b -> MathOp "sqrt" [nodesToMathExpr b]
  NSqrt (Just i) b -> MathOp "mroot" [nodesToMathExpr b, nodesToMathExpr i]
  NLeftRight l b r -> MathOp "leftright" [MathAtom (maybe "" T.singleton l), nodesToMathExpr b, MathAtom (maybe "" T.singleton r)]
  NMiddle d -> MathOp "middle" [MathAtom (maybe "" T.singleton d)]
  NBig _ _ d -> MathOp "big" [MathAtom (maybe "" T.singleton d)]
  NBigOp c _ _ -> MathOp "bigop" [MathAtom (T.singleton c)]
  NOpName t _ _ -> MathOp "op" [MathAtom t]
  NVariant v ns -> nodesToMathExpr (map (restyle v) ns)
  NText t -> MathOp "mtext" [MathAtom t]
  NWord t -> MathOp "mathrm" [MathAtom t]
  NSpace mu -> MathOp "mspace" [MathAtom (T.pack (show (fromRational (mu / 18) :: Double)) <> "em")]
  NStyle _ -> MathSeq []
  NAccent c _ b -> MathOp "mover-accent" [nodesToMathExpr b, MathAtom (T.singleton c)]
  NOverline b -> MathOp "overline" [nodesToMathExpr b]
  NUnderline b -> MathOp "underline" [nodesToMathExpr b]
  NMatrix kind rows -> MathMatrix (matrixKindName kind) (map (map nodesToMathExpr) rows)
  NPhantom _ _ b -> MathOp "mphantom" [nodesToMathExpr b]
  NClass _ ns -> nodesToMathExpr ns
  NOver _ b up lo -> MathOp "munderover" [nodesToMathExpr b, maybe (MathSeq []) nodesToMathExpr lo, maybe (MathSeq []) nodesToMathExpr up]
  NXArrow c lo up -> MathOp "munderover" [MathOp "mo" [MathAtom (T.singleton c)], maybe (MathSeq []) nodesToMathExpr lo, nodesToMathExpr up]
  NWideArrow c over b -> MathOp (if over then "mover" else "munder") [nodesToMathExpr b, MathOp "mo" [MathAtom (T.singleton c)]]
  NInfer _ ps c _ -> MathOp "frac" [MathSeq (map nodesToMathExpr ps), nodesToMathExpr c]
  NRowGap _ -> MathSeq []
  NError t -> MathOp "merror" [MathAtom ("\\" <> t)]
  where
    matrixKindName = \case
      MPlain -> "matrix"
      MParen -> "pmatrix"
      MBracket -> "bmatrix"
      MBrace -> "Bmatrix"
      MVert -> "vmatrix"
      MDoubleVert -> "Vmatrix"
      MSmall -> "smallmatrix"
      MCases -> "cases"
      MAligned -> "aligned"
      MGathered -> "gathered"
      MArray -> "array"

-- | Convert a semantic IR 'MathExpr' back to layout 'Node's (root ADR 0640).
mathExprToNodes :: MathExpr -> [Node]
mathExprToNodes = \case
  MathSeq xs -> concatMap mathExprToNodes xs
  other -> [mathExprToNode other]

mathExprToNode :: MathExpr -> Node
mathExprToNode = \case
  MathAtom t -> textToNode Ord t
  MathSeq xs -> NGroup (concatMap mathExprToNodes xs)
  MathScript b sup sub ->
    NScripts (mathExprToNode b) (mathExprToNodes <$> sup) (mathExprToNodes <$> sub)
  MathMatrix envNm rows ->
    NMatrix (parseMatrixKind envNm) (map (map mathExprToNodes) rows)
  MathOp tag args -> case (tag, args) of
    ("mn", [MathAtom t]) -> textToNode Ord t
    ("mathrm", [MathAtom t]) | [c] <- T.unpack t -> NChar VUpright c Ord
    ("mathrm", [MathAtom t]) -> NWord t
    ("mi", [MathAtom t]) | [c] <- T.unpack t, charClass c `elem` [Bin, Rel, Open, Close] -> NChar VUpright c Ord
    ("mo", [MathAtom t]) -> textToNode (maybe Ord (charClass . fst) (T.uncons t)) t
    ("frac", [a, b]) -> NFrac FracRule Nothing (mathExprToNodes a) (mathExprToNodes b)
    ("dfrac", [a, b]) -> NFrac FracRule (Just SDisplay) (mathExprToNodes a) (mathExprToNodes b)
    ("tfrac", [a, b]) -> NFrac FracRule (Just SText) (mathExprToNodes a) (mathExprToNodes b)
    ("frac-norule", [a, b]) -> NFrac FracNoRule Nothing (mathExprToNodes a) (mathExprToNodes b)
    ("dfrac-norule", [a, b]) -> NFrac FracNoRule (Just SDisplay) (mathExprToNodes a) (mathExprToNodes b)
    ("tfrac-norule", [a, b]) -> NFrac FracNoRule (Just SText) (mathExprToNodes a) (mathExprToNodes b)
    ("sqrt", [b]) -> NSqrt Nothing (mathExprToNodes b)
    ("mroot", [b, i]) -> NSqrt (Just (mathExprToNodes i)) (mathExprToNodes b)
    ("leftright", [MathAtom l, b, MathAtom r]) ->
      NLeftRight (fst <$> T.uncons l) (mathExprToNodes b) (fst <$> T.uncons r)
    ("middle", [MathAtom d]) -> NMiddle (fst <$> T.uncons d)
    ("big", [MathAtom d]) -> NBig 1 Ord (fst <$> T.uncons d)
    ("bigop", [MathAtom t]) -> let c = maybe '\x2211' fst (T.uncons t) in NBigOp c (maybe False boLimits (bigOperatorChar c)) Nothing
    ("op", [MathAtom t]) -> NOpName t (operatorLimits t) Nothing
    ("mtext", [MathAtom t]) -> NText t
    ("mover-accent", [b, MathAtom c]) -> NAccent (maybe '^' fst (T.uncons c)) False (mathExprToNodes b)
    ("overline", [b]) -> NOverline (mathExprToNodes b)
    ("underline", [b]) -> NUnderline (mathExprToNodes b)
    ("mphantom", [b]) -> NPhantom True True (mathExprToNodes b)
    ("munderover", [b, lo, up]) -> NOver Op (mathExprToNodes b) (Just (mathExprToNodes up)) (Just (mathExprToNodes lo))
    ("mover", [b, up]) -> NOver Op (mathExprToNodes b) (Just (mathExprToNodes up)) Nothing
    ("munder", [b, lo]) -> NOver Op (mathExprToNodes b) Nothing (Just (mathExprToNodes lo))
    ("merror", [MathAtom t]) -> NError (T.dropWhile (== '\\') t)
    ("mspace", [MathAtom t]) ->
      let em = fromMaybe 0 (T.stripSuffix "em" t >>= readMaybe . T.unpack :: Maybe Double)
       in NSpace (toRational em * 18)
    _ -> NGroup (concatMap mathExprToNodes args)
  where
    textToNode cls t = case T.uncons t of
      Just (c, rest) | T.null rest -> NChar VNormal c cls
      _ -> NGroup [NChar VNormal c cls | c <- T.unpack t]
    parseMatrixKind = \case
      "pmatrix" -> MParen
      "bmatrix" -> MBracket
      "Bmatrix" -> MBrace
      "vmatrix" -> MVert
      "Vmatrix" -> MDoubleVert
      "smallmatrix" -> MSmall
      "cases" -> MCases
      "aligned" -> MAligned
      "gathered" -> MGathered
      "array" -> MArray
      _ -> MPlain

-- | Render an expanded semantic IR 'MathExpr' back to TeX string for ActualText and alttext (root ADR 0643).
mathExprToTex :: MathExpr -> Text
mathExprToTex = \case
  MathAtom t -> t
  MathSeq xs -> T.intercalate " " (filter (not . T.null) (map mathExprToTex (words' xs)))
  MathScript b sup sub ->
    mathExprToTex b
      <> maybe "" (\s -> "^{" <> mathExprToTex s <> "}") sup
      <> maybe "" (\s -> "_{" <> mathExprToTex s <> "}") sub
  MathMatrix envNm rows ->
    "\\begin{"
      <> envNm
      <> "} "
      <> T.intercalate " \\\\ " [T.intercalate " & " (map mathExprToTex r) | r <- rows]
      <> " \\end{"
      <> envNm
      <> "}"
  MathOp tag args -> case (tag, args) of
    ("mn", [MathAtom t]) -> t
    ("mo", [MathAtom t]) -> t
    ("mathrm", [MathAtom t]) -> "\\mathrm{" <> t <> "}"
    ("frac", [a, b]) -> "\\frac{" <> mathExprToTex a <> "}{" <> mathExprToTex b <> "}"
    ("dfrac", [a, b]) -> "\\dfrac{" <> mathExprToTex a <> "}{" <> mathExprToTex b <> "}"
    ("tfrac", [a, b]) -> "\\tfrac{" <> mathExprToTex a <> "}{" <> mathExprToTex b <> "}"
    ("frac-norule", [a, b]) -> "\\binom{" <> mathExprToTex a <> "}{" <> mathExprToTex b <> "}"
    ("dfrac-norule", [a, b]) -> "\\dbinom{" <> mathExprToTex a <> "}{" <> mathExprToTex b <> "}"
    ("tfrac-norule", [a, b]) -> "\\tbinom{" <> mathExprToTex a <> "}{" <> mathExprToTex b <> "}"
    ("sqrt", [b]) -> "\\sqrt{" <> mathExprToTex b <> "}"
    ("mroot", [b, i]) -> "\\sqrt[" <> mathExprToTex i <> "]{" <> mathExprToTex b <> "}"
    ("leftright", [MathAtom l, b, MathAtom r]) ->
      "\\left" <> (if T.null l then "." else l) <> " " <> mathExprToTex b <> " \\right" <> (if T.null r then "." else r)
    ("middle", [MathAtom d]) -> "\\middle" <> (if T.null d then "." else d)
    ("big", [MathAtom d]) -> "\\big" <> d
    ("bigop", [MathAtom c]) -> c
    ("op", [MathAtom t]) -> "\\operatorname{" <> t <> "}"
    ("mtext", [MathAtom t]) -> "\\text{" <> t <> "}"
    ("overline", [b]) -> "\\overline{" <> mathExprToTex b <> "}"
    ("underline", [b]) -> "\\underline{" <> mathExprToTex b <> "}"
    ("mphantom", [b]) -> "\\phantom{" <> mathExprToTex b <> "}"
    ("merror", [MathAtom t]) -> t
    _ -> T.intercalate " " (map mathExprToTex args)
  where
    -- the upright letters side by side are one word, whose scripts are those of its last letter
    words' = \case
      MathOp "mathrm" [MathAtom a] : MathOp "mathrm" [MathAtom b] : more -> words' (upright (a <> b) : more)
      MathOp "mathrm" [MathAtom a] : MathScript (MathOp "mathrm" [MathAtom b]) sup sub : more -> MathScript (upright (a <> b)) sup sub : words' more
      x : more -> x : words' more
      [] -> []
    upright t = MathOp "mathrm" [MathAtom t]
