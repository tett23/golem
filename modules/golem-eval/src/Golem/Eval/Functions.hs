{- | The table of the functions of .emet that a .gm file uses (docs/adr/0162):
for each .emet, by its path from the root of the project, the inline
commands, the block commands and the functions of the expression context
it gives, with what they take. golem-eval holds the types and resolves
the names of a namespace of @import through them; golem-driver fills the
table from golem-emet, so golem-eval does not depend on golem-emet.

The values .gm passes are checked here, before a function is called: the
number of the positional arguments (G02120), the type of each value
(G02121) and the keyword arguments the signature has not (G02119).
-}
module Golem.Eval.Functions
  ( ArgType (..),
    argTypeText,
    KeywordParam (..),
    Params (..),
    InlineFunction (..),
    BlockFunction (..),
    runInlineWithBudget,
    runBlockWithBudget,
    ExprFunction (..),
    FunctionNamespace (..),
    svgDataPrefix,
    FunctionTable (..),
    noFunctions,
    FunctionRef (..),
    Unloaded (..),
    unloadedDiagnostic,
    ArgError (..),
    argErrorDiagnostic,
    positionalValues,
    fitValue,
    instantiateArgType,
    inferArgTypes,
    inferArgBindings,
    instantiateBoundType,
  )
where

import Control.Monad (foldM)
import Data.Int (Int64)
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Set (Set)
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Text qualified as T
import Golem.Doc.Drawing (DeclaredDrawing)
import Golem.Doc.IR (Block, Inline)
import Golem.Eval.Value
import Golem.Syntax

-- | A keyword argument of a command: its name in .gm, its type and the value when it is left out.
data KeywordParam = KeywordParam
  { kpName :: !Text,
    kpType :: !ArgType,
    kpDefault :: !Value
  }
  deriving stock (Eq, Show)

{- | What a function takes from .gm: the positional arguments, the type of
the variable arguments after them (@Varargs a@), and the keyword
arguments.
-}
data Params = Params
  { prPositional :: ![ArgType],
    prVarargs :: !(Maybe ArgType),
    prKeywords :: ![KeywordParam]
  }
  deriving stock (Eq, Show)

{- | An inline command: what it takes, the number of its prose slots, and
the call with the values (the positional ones, the variable ones as an
array, then the keyword ones in the order of the signature), the slots
evaluated, and the span of the call.
-}
data InlineFunction
  = InlineFunction
      { ifParams :: !Params,
        ifSlots :: !Int,
        ifSignature :: !Text,
        ifCall :: [Value] -> [[Inline]] -> SrcSpan -> Either [Diagnostic] [Inline]
      }
  | MeteredInlineFunction
      { ifParams :: !Params,
        ifSlots :: !Int,
        ifSignature :: !Text,
        ifCall :: [Value] -> [[Inline]] -> SrcSpan -> Either [Diagnostic] [Inline],
        ifCallMetered :: Int64 -> [Value] -> [[Inline]] -> SrcSpan -> (Either [Diagnostic] [Inline], Int64)
      }

runInlineWithBudget :: Int64 -> InlineFunction -> [Value] -> [[Inline]] -> SrcSpan -> (Either [Diagnostic] [Inline], Int64)
runInlineWithBudget budget fun values slots at = case fun of
  MeteredInlineFunction {ifCallMetered = call} -> call budget values slots at
  InlineFunction {ifCall = call} -> (call values slots at, 0)

{- | The start of the source of a figure a block command returns (root ADR
0439): the SVG follows it as it is. The evaluation puts the SVG among the
images of the plugins (docs/adr/0123).
-}
svgDataPrefix :: Text
svgDataPrefix = "data:image/svg+xml,"

-- | A block command: whether it takes the indented body.
data BlockFunction
  = BlockFunction
      { bfParams :: !Params,
        bfBody :: !Bool,
        bfSignature :: !Text,
        bfCall :: [Value] -> [Block] -> SrcSpan -> Either [Diagnostic] [Block]
      }
  | MeteredBlockFunction
      { bfParams :: !Params,
        bfBody :: !Bool,
        bfSignature :: !Text,
        bfCall :: [Value] -> [Block] -> SrcSpan -> Either [Diagnostic] [Block],
        bfCallMetered :: Int64 -> [Value] -> [Block] -> SrcSpan -> (Either [Diagnostic] [Block], Int64)
      }
  | DrawingBlockFunction
      { bfParams :: !Params,
        bfBody :: !Bool,
        bfSignature :: !Text,
        bfCallDrawing :: Maybe Int64 -> [Value] -> [Block] -> SrcSpan -> (Either [Diagnostic] DeclaredDrawing, Int64)
      }

runBlockWithBudget :: Int64 -> BlockFunction -> [Value] -> [Block] -> SrcSpan -> (Either [Diagnostic] [Block], Int64)
runBlockWithBudget budget fun values blocks at = case fun of
  MeteredBlockFunction {bfCallMetered = call} -> call budget values blocks at
  BlockFunction {bfCall = call} -> (call values blocks at, 0)
  DrawingBlockFunction {} -> (Left [diagnostic "E06104" Error at "レイアウト図版はこの位置で使えません"], 0)

-- | A function of the expression context (@pub fn@) and the type of what it returns.
data ExprFunction
  = ExprFunction
      { efParams :: !Params,
        efResult :: !ArgType,
        efSignature :: !Text,
        efCall :: [Value] -> SrcSpan -> Either Diagnostic Value
      }
  | ExprConstructor
      { efParams :: !Params,
        efResult :: !ArgType,
        efSignature :: !Text,
        efConstructorKey :: !Text
      }
  | ExprPolymorphic
      { efParams :: !Params,
        efResult :: !ArgType,
        efSignature :: !Text,
        efCallAtType :: ArgType -> [Value] -> SrcSpan -> Either Diagnostic Value
      }

{- | What one .emet gives .gm. @fnOthers@ are the names of the functions
that the expression context cannot call, with why, for G02002.
-}
data FunctionNamespace = FunctionNamespace
  { fnInline :: !(Map Text InlineFunction),
    fnBlock :: !(Map Text BlockFunction),
    fnExpr :: !(Map Text ExprFunction),
    fnOthers :: !(Map Text Text)
  }

{- | The .emet of a project by their paths from the root. @ftUnloaded@:
the .emet could not be loaded or checked, and their errors are reported
in them; each call through their namespaces is G02279 (root ADR 0461).
-}
data FunctionTable = FunctionTable
  { ftFiles :: !(Map FilePath FunctionNamespace),
    ftUnloaded :: !Bool,
    -- | the .gm a filter of a .emet applies to, whose names are checked after the filters
    ftFilterFiles :: !(Set FilePath)
  }

noFunctions :: FunctionTable
noFunctions = FunctionTable Map.empty False Set.empty

{- | A namespace of @import of a .emet in a .gm, or a name an @import
lists: its functions, or why the evaluation cannot call it (root ADR 0461).
-}
data FunctionRef = Loaded !FunctionNamespace | Unloaded !Unloaded

{- | Why the evaluation cannot call a name (root ADR 0461): the .emet could
not be loaded or checked, the name clashes with one another @import lists
(G02272), or the file is evaluated without manifest, which resolves no
@import.
-}
data Unloaded = EmetErrors | ImportClash | NoManifest
  deriving stock (Eq, Show)

{- | The diagnostic at a call or a reference of such a name, by the name it
is written with (root ADR 0461): G02279, G02280 and G02281, one for each
expression, inline command and block command.
-}
unloadedDiagnostic :: Unloaded -> SrcSpan -> Text -> Diagnostic
unloadedDiagnostic why sp name = case why of
  EmetErrors -> diagnostic "G02279" Error sp (".emet の誤りのため、この名前を呼べません: " <> name)
  ImportClash -> diagnostic "G02280" Error sp ("ほかの @import と重なった名前を呼んでいます: " <> name)
  NoManifest -> diagnostic "G02281" Error sp ("マニフェストの無いファイルでは、取り込んだ名前を解きません: " <> name)

-- | Why the values .gm passed do not fit what a function takes.
data ArgError
  = -- | the number of the positional values, and how many the function takes, at least when it has variable ones
    WrongCount !Int !Int !Bool
  | -- | the place from 1, the type it takes, and the value
    WrongType !Int !ArgType !Value
  deriving stock (Eq, Show)

{- | G02120 and G02121 at the span of a call of a function of a name. The
message of G02121 tells the place of the value, the type and the value.
-}
argErrorDiagnostic :: SrcSpan -> Text -> ArgError -> Diagnostic
argErrorDiagnostic sp name = \case
  WrongCount n want atLeast ->
    diagnostic "G02120" Error sp ("位置引数の数が合いません: " <> name <> " は " <> tshow want <> " 個" <> (if atLeast then "以上" else "") <> "の位置引数を取りますが、" <> tshow n <> " 個あります")
  WrongType i t v ->
    diagnostic "G02121" Error sp ("引数の型が合いません: " <> name <> " の " <> tshow i <> " 番目の値は " <> argTypeText t <> " を求めますが、" <> typeName v <> "です")
  where
    tshow :: Int -> Text
    tshow = T.pack . show

{- | The positional values fitted to the positional arguments: the values
of the arguments in order, and those of the variable arguments as one
array at the end.
-}
positionalValues :: Params -> [Value] -> Either ArgError [Value]
positionalValues ps vs =
  let fixed = prPositional ps
      n = length fixed
   in case prVarargs ps of
        Nothing
          | length vs /= n -> Left (WrongCount (length vs) n False)
          | otherwise -> sequence [fitAt i t v | (i, t, v) <- zip3 [1 ..] fixed vs]
        Just vt
          | length vs < n -> Left (WrongCount (length vs) n True)
          | otherwise -> do
              xs <- sequence [fitAt i t v | (i, t, v) <- zip3 [1 ..] fixed vs]
              rest <- sequence [fitAt i vt v | (i, v) <- zip [n + 1 ..] (drop n vs)]
              pure (xs <> [VArray rest])
  where
    fitAt i t v = maybe (Left (WrongType i t v)) Right (fitValue t v)

{- | A value of .gm as a value of a type, a narrower number widened to a
wider one (docs/adr ADR 0101); the words true and false are booleans.
Nothing when it does not fit.
-}
fitValue :: ArgType -> Value -> Maybe Value
fitValue t v = case (t, v) of
  (ArgNat, VNat _) -> Just v
  (ArgInt, VNat n) -> Just (VInt (toInteger n))
  (ArgInt, VInt _) -> Just v
  (ArgRat, _) | Just (_, q) <- numberOf v -> Just (VRat q)
  (ArgString, VString _) -> Just v
  (ArgSymbol, VSymbol _) -> Just v
  (ArgBool, VBool _) -> Just v
  (ArgBool, VString "true") -> Just (VBool True)
  (ArgBool, VString "false") -> Just (VBool False)
  (ArgList e, VArray xs) -> VArray <$> traverse (fitValue e) xs
  (ArgAdt expected args, VPublicAdt actual actualArgs _ _) | expected == actual && args == actualArgs -> Just v
  _ -> Nothing

-- | Substitute the type arguments chosen at a constructor call.
instantiateArgType :: [ArgType] -> ArgType -> Maybe ArgType
instantiateArgType args = instantiateBoundType (Map.fromAscList (zip [0 ..] args))

instantiateBoundType :: Map Int ArgType -> ArgType -> Maybe ArgType
instantiateBoundType bindings = go
  where
    go (ArgTypeVar n) = Map.lookup n bindings
    go (ArgList ty) = ArgList <$> go ty
    go (ArgAdt key ts) = ArgAdt key <$> traverse go ts
    go other = Just other

{- | Bind variables from the observed fields of a constructor. An empty
list contributes no element type. Repeated primitive numeric evidence
uses the same widening order as 'fitValue'.
-}
inferArgTypes :: [ArgType] -> [(ArgType, Value)] -> Maybe [ArgType]
inferArgTypes formals fields = do
  bindings <- inferArgBindings [] fields
  traverse (instantiateBoundType bindings) formals

-- | Type constraints from the expected result and the evaluated arguments.
inferArgBindings :: [(ArgType, ArgType)] -> [(ArgType, Value)] -> Maybe (Map Int ArgType)
inferArgBindings expected fields = do
  initial <- foldM (fromType False) Map.empty expected
  foldM fromField initial fields
  where
    fromField bindings (formal, val) = case (formal, val) of
      (ArgList element, VArray values) -> foldM fromField bindings [(element, v) | v <- values]
      (ArgTypeVar n, _) | Just observed <- valueKind val -> bind n observed bindings
      _ | Just observed <- valueKind val -> fromType False bindings (formal, observed)
      _ -> Just bindings

    fromType rigid bindings (formal, observed) = case (formal, observed) of
      (ArgTypeVar n, ty)
        | rigid, Just previous <- Map.lookup n bindings, previous /= ty -> Nothing
        | otherwise -> bind n ty bindings
      (ArgList element, ArgList actual) -> fromType rigid bindings (element, actual)
      (ArgAdt want ts, ArgAdt actual us)
        | want == actual,
          length ts == length us ->
            foldM (fromType True) bindings (zip ts us)
      _ -> Just bindings

    bind n observed bindings = case Map.lookup n bindings of
      Nothing -> Just (Map.insert n observed bindings)
      Just previous -> (\ty -> Map.insert n ty bindings) <$> commonKind previous observed

    valueKind = \case
      VNat _ -> Just ArgNat
      VInt _ -> Just ArgInt
      VRat _ -> Just ArgRat
      VString _ -> Just ArgString
      VSymbol _ -> Just ArgSymbol
      VBool _ -> Just ArgBool
      VPublicAdt key args _ _ -> Just (ArgAdt key args)
      VArray values ->
        ArgList <$> case [t | Just t <- map valueKind values] of
          t : ts -> foldM commonKind t ts
          [] -> Nothing
      _ -> Nothing

    commonKind a b
      | a == b = Just a
      | a `elem` numbers, b `elem` numbers = Just (if ArgRat `elem` [a, b] then ArgRat else ArgInt)
      | ArgList x <- a, ArgList y <- b = ArgList <$> commonKind x y
      | otherwise = Nothing
    numbers = [ArgNat, ArgInt, ArgRat]
