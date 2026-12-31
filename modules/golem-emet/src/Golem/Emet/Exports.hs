{- | The functions and the data types of a .emet as .gm uses them: the types
of golem-eval for the types of emet, the arguments of a function by their
kinds (docs/adr/0162), the constructors of the public data types and their
values (root ADR 0583), and the errors of the declarations (E06100 to
E06110).
-}
module Golem.Emet.Exports
  ( -- * The data types
    PublicTypes,
    publicTypes,
    PublicConstructor (..),
    publicConstructors,
    toEmbedArg,
    fromEmbedValue,
    foreignData,

    -- * The functions
    ExportArg (..),
    exportArgs,
    exportResult,
    typeVariables,
    isProse,
    isBody,

    -- * The declarations
    declarationErrors,
    misplacedAnnotations,
  )
where

import Codec.CBOR.Term (Term (..))
import Control.Monad (guard, zipWithM)
import Data.Bifunctor (second)
import Data.ByteString qualified as BS
import Data.Char (isAlphaNum, isAsciiLower, isAsciiUpper, isDigit, isSpace)
import Data.List (elemIndex, nub)
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Maybe (fromMaybe, isJust, isNothing, listToMaybe, mapMaybe)
import Data.Set (Set)
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Golem.Emet.Embed hiding (EmbedArg (..))
import Golem.Emet.Embed qualified as Embed
import Golem.Eval.Functions (instantiateBoundType, solveArgConstraints)
import Golem.Eval.Value (ArgType (..), Value (..))

{- | The data types that the modules of one entry declare. The key of a type
is the path of its file, @#@ and its name, and the key of a constructor is
that of its type, a tab and its name: a module has another name in each
entry, and a file has one path in all of them (emet ADR 0184).
-}
data PublicTypes = PublicTypes
  { ptKeys :: !(Map (Text, Text) Text),
    ptModules :: !(Map Text Text),
    -- | the types whose values cross to .gm
    ptCrossing :: !(Set Text),
    ptConstructors :: !(Map Text PublicConstructor)
  }

-- | A constructor of a public data type whose fields all cross to .gm (root ADR 0583).
data PublicConstructor = PublicConstructor
  { pcFile :: !FilePath,
    pcName :: !Text,
    pcKey :: !Text,
    pcType :: !Text,
    -- | the arguments of the type in the type that the constructor makes
    pcTypeArgs :: ![ArgType],
    pcFields :: ![ArgType],
    pcFieldNames :: !(Maybe [Text])
  }

publicConstructors :: PublicTypes -> Map Text PublicConstructor
publicConstructors = ptConstructors

{- | The types of an entry. A type crosses to .gm when it is public and every
field of its constructors is of a type that crosses; the set is narrowed to a
fixed point, so that a recursive type crosses too.
-}
publicTypes :: [EmbedDataType] -> PublicTypes
publicTypes declared = PublicTypes keys modules crossing (Map.fromList [(pcKey c, c) | (key, t) <- candidates, Set.member key crossing, c <- fromMaybe [] (constructorsOf crossing key t)])
  where
    keyOf t = dtFile t <> "#" <> dtName t
    keys = Map.fromList [((dtModule t, dtName t), keyOf t) | t <- declared]
    modules = Map.fromList [(keyOf t, dtModule t) | t <- declared]
    candidates = [(keyOf t, t) | t <- declared, dtVisibility t == "pub"]
    crossing = narrow (Set.fromList (map fst candidates))
    narrow types =
      let next = Set.fromList [key | (key, t) <- candidates, Set.member key types, isJust (constructorsOf types key t)]
       in if next == types then types else narrow next
    constructorsOf types key t = traverse (constructorOf types key t) (dtConstructors t)
    constructorOf types key t c = do
      let vars = typeVariables [dcResult c]
          crossed = argTypeOf keys types vars
      made <- crossed (dcResult c)
      fields <- traverse crossed (dcFields c)
      case made of
        ArgAdt _ typeArgs -> Just (PublicConstructor (T.unpack (dtFile t)) (dcName c) (key <> "\t" <> dcName c) key typeArgs fields (dcFieldNames c))
        _ -> Nothing

-- | The type of golem-eval for a type of emet, where .gm has values of it (docs/adr/0162).
argTypeOf :: Map (Text, Text) Text -> Set Text -> [Text] -> EmbedTypeStruct -> Maybe ArgType
argTypeOf keys crossing vars = go
  where
    go t = case t of
      TyCon "Nat" [] -> Just ArgNat
      TyCon "Int" [] -> Just ArgInt
      TyCon "Rat" [] -> Just ArgRat
      TyCon "Bool" [] -> Just ArgBool
      TyCon "String" [] -> Just ArgString
      TyCon "Symbol" [] -> Just ArgSymbol
      TyData m n args -> do
        key <- Map.lookup (m, n) keys
        guard (Set.member key crossing)
        ArgAdt key <$> traverse go args
      TyVar v -> ArgTypeVar <$> elemIndex v vars
      _ -> listElement t >>= fmap ArgList . go

-- | The type of the elements of a list.
listElement :: EmbedTypeStruct -> Maybe EmbedTypeStruct
listElement = \case
  TyList t -> Just t
  TyCon "List" [t] -> Just t
  _ -> Nothing

-- | The type variables of types, in the order in which they first occur.
typeVariables :: [EmbedTypeStruct] -> [Text]
typeVariables = nub . concatMap go
  where
    go = \case
      TyVar v -> [v]
      TyCon _ ts -> concatMap go ts
      TyQualCon _ _ ts -> concatMap go ts
      TyData _ _ ts -> concatMap go ts
      TyArrow a b -> go a <> go b
      TyList t -> go t
      TyTuple ts -> concatMap go ts
      TyUnit -> []
      TyOther _ -> []

{- | The type of an argument or of a result. One that .gm has no values of is
a data type without constructors that is named as emet writes the type:
no value of .gm fits it, and G02121 tells it (docs/adr/0162).
-}
argTypeOr :: PublicTypes -> [Text] -> EmbedTypeStruct -> ArgType
argTypeOr types vars t = fromMaybe (ArgAdt (typeText t) []) (argTypeIn types vars t)

argTypeIn :: PublicTypes -> [Text] -> EmbedTypeStruct -> Maybe ArgType
argTypeIn types = argTypeOf (ptKeys types) (ptCrossing types)

{- | A value of .gm as an argument of emet. A type that the entry does not
declare, which a function hands on by a type variable, has its key as its
module.
-}
toEmbedArg :: PublicTypes -> Value -> Embed.EmbedArg
toEmbedArg types = go
  where
    go = \case
      VBool b -> Embed.ArgBool b
      VNat n -> Embed.ArgNat n
      VInt i -> Embed.ArgInt i
      VRat r -> Embed.ArgValue (ValRat r)
      VString s -> Embed.ArgString s
      VSymbol s -> Embed.ArgSymbol s
      VArray xs -> Embed.ArgList (map go xs)
      VPublicAdt key _ constructor fields ->
        Embed.ArgData (Map.findWithDefault key key (ptModules types)) (afterLast "#" key) (afterLast "\t" constructor) (Map.lookup constructor (ptConstructors types) >>= pcFieldNames) (map go fields)
      _ -> Embed.ArgUnit
    afterLast sep = snd . T.breakOnEnd sep

{- | A value of emet as a value of .gm of a concrete type, with the
constructors of the program by their keys.
-}
fromEmbedValue :: Map Text PublicConstructor -> PublicTypes -> ArgType -> EmbedValue -> Maybe Value
fromEmbedValue constructors types = go
  where
    go ty val = case (ty, val) of
      (ArgNat, ValInt i) | i >= 0 -> Just (VNat (fromInteger i))
      (ArgInt, ValInt i) -> Just (VInt i)
      (ArgRat, ValRat r) -> Just (VRat r)
      (ArgRat, ValInt i) -> Just (VRat (fromInteger i))
      (ArgBool, ValBool b) -> Just (VBool b)
      (ArgString, ValString s) -> Just (VString s)
      (ArgSymbol, ValSymbol s) -> Just (VSymbol s)
      (ArgList t, ValList xs) -> VArray <$> traverse (go t) xs
      (ArgAdt key typeArgs, ValData m n constructor fields) -> do
        -- a module that is no module of the entry is the key that 'toEmbedArg' wrote
        guard (Map.findWithDefault m (m, n) (ptKeys types) == key)
        c <- Map.lookup (key <> "\t" <> constructor) constructors
        fieldTypes <- instantiated c typeArgs
        guard (length fieldTypes == length fields)
        VPublicAdt key typeArgs (pcKey c) <$> zipWithM go fieldTypes fields
      _ -> Nothing

-- | The types of the fields of a constructor in a type of these arguments.
instantiated :: PublicConstructor -> [ArgType] -> Maybe [ArgType]
instantiated c typeArgs = do
  guard (length (pcTypeArgs c) == length typeArgs)
  bindings <- solveArgConstraints (zip (pcTypeArgs c) typeArgs) []
  traverse (instantiateBoundType bindings) (pcFields c)

-- | The first data type of the user in a value: its name and its module.
foreignData :: EmbedValue -> Maybe (Text, Text)
foreignData = \case
  ValData m n _ _ -> Just (n, m)
  ValCon _ xs -> firstOf xs
  ValList xs -> firstOf xs
  ValTuple xs -> firstOf xs
  _ -> Nothing
  where
    firstOf = listToMaybe . mapMaybe foreignData

-- | What a function takes, by the kinds of docs/adr/0162.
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

{- | The arguments in the order of the signature. The names of @\@defaults@
are those of the last of the arguments that are no slots, and with
@\@varargs@ the last of the others is the list of the variable arguments.
-}
exportArgs :: PublicTypes -> Embed.EmbedExport -> [ExportArg]
exportArgs types ex = map argOf (shapes ex)
  where
    vars = typeVariables (exParams ex)
    argOf = \case
      Positional t -> ArgPositional (argTypeOr types vars t)
      Variable t -> ArgVarargs (argTypeOr types vars t)
      Keyword name value t ->
        let ty = argTypeOr types vars t
         in ArgKeyword name ty (fromMaybe VNil (literal types ty value))
      Prose -> ArgProse
      Body -> ArgBody

-- | The type of the result of a function of expressions, with the type variables of 'exportArgs' first.
exportResult :: PublicTypes -> Embed.EmbedExport -> ArgType
exportResult types ex = argTypeOr types (typeVariables (exParams ex <> [exReturnType ex])) (exReturnType ex)

data Shape
  = Positional !EmbedTypeStruct
  | -- | the type of the elements
    Variable !EmbedTypeStruct
  | Keyword !Text !Term !EmbedTypeStruct
  | Prose
  | Body

shapes :: Embed.EmbedExport -> [Shape]
shapes ex = zipWith shape [0 ..] (exParams ex)
  where
    values = [i | (i, t) <- zip [0 :: Int ..] (exParams ex), not (isProse t || isBody t)]
    defaults = defaultsOf ex
    keywordPlaces = Map.fromList (zip (drop (length values - length defaults) values) defaults)
    variable
      | hasVarargs ex = listToMaybe (reverse (take (length values - length defaults) values))
      | otherwise = Nothing
    shape i t
      | isProse t = Prose
      | isBody t = Body
      | Just (name, _, value) <- Map.lookup i keywordPlaces = Keyword name value t
      | variable == Just i, Just e <- listElement t = Variable e
      | otherwise = Positional t

-- | The names of @\@defaults@, whether each is written as a string, and the values.
defaultsOf :: Embed.EmbedExport -> [(Text, Bool, Term)]
defaultsOf ex = [(k, eaaKeyQuoted a, eaaValue a) | ann <- exAnnotations ex, eaName ann `elem` defaultNames, a <- eaArgs ann, Just k <- [eaaKey a]]

defaultNames :: [Text]
defaultNames = ["defaults", "default"]

hasVarargs :: Embed.EmbedExport -> Bool
hasVarargs = any ((== "varargs") . eaName) . exAnnotations

{- | The value of a default (docs/adr/0162): a literal of its type, a number
also of a wider one, and the name of a constructor without fields of a
public data type.
-}
literal :: PublicTypes -> ArgType -> Term -> Maybe Value
literal types ty term = case (ty, term) of
  (ArgBool, TBool b) -> Just (VBool b)
  (ArgString, TString s) -> Just (VString s)
  (ArgSymbol, TMap [(TString "$symbol", TString s)]) -> Just (VSymbol s)
  (ArgList t, TList xs) -> VArray <$> traverse (literal types t) xs
  (ArgList t, TListI xs) -> VArray <$> traverse (literal types t) xs
  (ArgAdt key typeArgs, TMap [(TString "$ident", TString name)]) -> do
    c <- Map.lookup (key <> "\t" <> name) (ptConstructors types)
    [] <- instantiated c typeArgs
    Just (VPublicAdt key typeArgs (pcKey c) [])
  (ArgNat, _) | Just i <- integer, i >= 0 -> Just (VNat (fromInteger i))
  (ArgInt, _) -> VInt <$> integer
  (ArgRat, TMap [(TString "$rat", TString s)]) -> VRat <$> parseRationalText s
  (ArgRat, _) -> VRat . fromInteger <$> integer
  _ -> Nothing
  where
    integer = case term of
      TInt i -> Just (toInteger i)
      TInteger i -> Just i
      TMap [(TString k, TString s)] | k `elem` ["$int", "$nat"], Just r <- parseRationalText s -> Just (truncate r)
      _ -> Nothing

isProse :: EmbedTypeStruct -> Bool
isProse t = maybe False (isGolem "Inline") (listElement t)

isBody :: EmbedTypeStruct -> Bool
isBody t = maybe False (isGolem "Block") (listElement t)

-- | Whether a type is the one of this name of the library of Golem.
isGolem :: Text -> EmbedTypeStruct -> Bool
isGolem name = \case
  TyCon n [] -> n == name
  TyQualCon ("golem" : _) n [] -> n == name
  _ -> False

-- | A type as .emet writes it, for the messages.
typeText :: EmbedTypeStruct -> Text
typeText = \case
  TyUnit -> "()"
  TyCon n ts -> applied n ts
  TyQualCon _ n ts -> applied n ts
  TyData _ n ts -> applied n ts
  TyVar v -> v
  TyArrow a b -> (case a of TyArrow _ _ -> "(" <> typeText a <> ")"; _ -> typeText a) <> " -> " <> typeText b
  t | isProse t -> "Inlines"
  t | isBody t -> "Blocks"
  TyList t -> applied "List" [t]
  TyTuple ts -> "(" <> T.intercalate ", " (map typeText ts) <> ")"
  TyOther t -> t
  where
    applied n ts = T.unwords (n : map nested ts)
    nested t = case t of
      TyTuple _ -> typeText t
      _ | " " `T.isInfixOf` typeText t -> "(" <> typeText t <> ")"
      _ -> typeText t

-- | Where an error of a declaration is.
data Site
  = AtName
  | AtAlias
  | AtArgument !Int
  | AtResult
  | AtType
  | AtDefaultName !Text
  | AtDefaultValue !Text
  | AtVarargs

{- | The first error of each declaration of the functions .gm uses, with its
range in bytes of the source (docs/adr/0162, root ADR 0610 and 0613). A
function without an annotation may be one for other .emet alone, so it is
not checked here: a call from .gm that does not fit its types is G02121 or
E06101.
-}
declarationErrors :: PublicTypes -> Text -> [(Embed.EmbedExport, Maybe ResolvedExport)] -> [(Text, (Int, Int), Text)]
declarationErrors types src exports =
  [ (code, fromMaybe (dName d) (siteOf d site), message)
  | (ex, resolved) <- exports,
    annotated ex,
    Left (code, site, message) <- [checkExport types ex (reKind <$> resolved)],
    Just d <- [Map.lookup (exName ex) declared]
  ]
  where
    declared = Map.fromList [(textAt (dName d), d) | d <- declarations src, dPublic d]
    textAt (a, b) = TE.decodeUtf8Lenient (BS.take (b - a) (BS.drop a (TE.encodeUtf8 src)))
    annotated ex = or [eaName a `elem` (["inline", "block", "filter", "book", "varargs"] <> defaultNames) | a <- exAnnotations ex]
    siteOf d = \case
      AtName -> Nothing
      AtAlias -> listToMaybe [at | a <- dAnnotations d, nName a `elem` ["inline", "block", "filter", "book"], (Nothing, at) <- nArgs a]
      AtArgument i -> listToMaybe (drop i (dParams d))
      AtResult -> dResult d
      AtType -> dType d
      AtDefaultName k -> listToMaybe [at | (name, at, _) <- defaultSites d, name == k]
      AtDefaultValue k -> listToMaybe [at | (name, _, at) <- defaultSites d, name == k]
      AtVarargs -> listToMaybe [nAt a | a <- dAnnotations d, nName a == "varargs"]

{- | The keyword and the variable arguments of what is no public function,
which .gm does not call (E06103, E06105): one error for each declaration.
-}
misplacedAnnotations :: Text -> [(Text, (Int, Int), Text)]
misplacedAnnotations src = mapMaybe misplaced (declarations src)
  where
    misplaced d
      | dPublic d, isJust (dType d) = Nothing
      | otherwise = listToMaybe (mapMaybe (wrong (textAt (dName d))) (dAnnotations d))
    wrong name a
      | nName a `elem` defaultNames = Just ("E06103", maybe (nAt a) (\(_, at, _) -> at) (listToMaybe (keysOf a)), "キーワード引数は、.gm から呼ぶ公開の関数の引数にだけ書けます: " <> name)
      | nName a == "varargs" = Just ("E06105", nAt a, "可変長引数は、.gm から呼ぶ公開の関数の引数にだけ書けます: " <> name)
      | otherwise = Nothing
    textAt (a, b) = TE.decodeUtf8Lenient (BS.take (b - a) (BS.drop a (TE.encodeUtf8 src)))

-- | The first error of a declaration; Nothing for the kind of a function of expressions.
checkExport :: PublicTypes -> Embed.EmbedExport -> Maybe EmbedExportKind -> Either (Text, Site, Text) ()
checkExport types ex kind = do
  checkName
  case kind of
    Just ExportFilter -> filterIs (\t -> isBody t) "Blocks"
    Just ExportBook -> filterIs (maybe False isBody . listElement) "List Blocks"
    Just ExportInline -> do
      resultIs "Inlines" (isProse result)
      arguments
    Just ExportBlock -> do
      resultIs "Blocks、Drawing、Program のどれか" (isBody result || isGolem "Drawing" result || isGolem "Program" result)
      arguments
    Nothing -> do
      let vars = typeVariables (exParams ex <> [result])
      check (isJust (argTypeIn types vars result)) "E06101" AtResult ("式の関数の戻り値は " <> crossingTypes <> "です: " <> name <> " の " <> typeText result)
      arguments
  where
    name = exName ex
    result = exReturnType ex
    defaults = defaultsOf ex
    check ok code site message = if ok then Right () else Left (code, site, message)
    crossingTypes = "Nat、Int、Rat、String、Symbol、Bool、すべての欄を渡せる公開データ型か、それらの List "
    word = maybe "" (\case ExportInline -> "@inline"; ExportBlock -> "@block"; ExportFilter -> "@filter"; ExportBook -> "@book") kind

    checkName = case [a | ann <- exAnnotations ex, eaName ann `elem` ["inline", "block", "filter", "book"], a <- eaArgs ann] of
      EmbedAnnotationArg {eaaValue = TString alias} : _ ->
        check (gmName alias) "E06100" AtAlias ("コマンドとフィルタの名前は、英小文字で始まり、英小文字、数字、- だけで書きます: \"" <> alias <> "\"")
      _ ->
        check
          (isNothing kind || gmName name)
          "E06100"
          AtName
          ("関数の名前 " <> name <> " は .gm のコマンドの名前になりません。" <> word <> "(\"" <> suggestion <> "\") のように、名前を文字列で書きます")
    suggestion = T.dropWhile (== '-') (T.toLower (T.concatMap (\c -> if isAsciiUpper c then T.pack ['-', c] else if c == '_' then "-" else T.singleton c) name))

    filterIs ok what = do
      let noun = if kind == Just ExportBook then "本のフィルタ" else "フィルタ"
      case defaults of
        (k, _, _) : _ -> Left ("E06103", AtDefaultName k, noun <> "はキーワード引数を持てません: " <> name)
        [] -> Right ()
      check (not (hasVarargs ex)) "E06105" AtVarargs (noun <> "は可変長引数を持てません: " <> name)
      check (map ok (exParams ex) == [True] && ok result) "E06101" AtType (word <> " の型は " <> what <> " -> " <> what <> " か、要求の列を付けた " <> what <> " -> <...> " <> what <> " です: " <> name)

    resultIs what ok = check ok "E06101" AtResult (word <> " の戻り値は " <> what <> "です: " <> name <> " の " <> typeText result)

    -- a type variable of a command is of no value of .gm
    argVars = if isNothing kind then typeVariables (exParams ex) else []
    crosses = argTypeIn types argVars
    passable i t = check (isJust (crosses t)) "E06102" (AtArgument i) (".gm から渡せない型の引数です（渡せるのは " <> crossingTypes <> "）: " <> name <> " の " <> typeText t)

    arguments = do
      go (0 :: Int) (zip3 [0 ..] (exParams ex) (shapes ex))
      check (not (hasVarargs ex) || or [True | Variable _ <- shapes ex]) "E06105" AtVarargs ("@varargs は、位置引数の最後が List の関数にだけ付けられます: " <> name)

    -- the stages of the arguments: values 0, prose or body 3
    go _ [] = Right ()
    go stage ((i, t, sh) : rest) = case sh of
      Positional _ -> do
        check (stage == 0) "E06108" (AtArgument i) ("Inlines と Blocks の引数は、ほかの型の引数の後ろに置きます: " <> name)
        check (not (lastPositional i && listBefore i)) "E06108" (AtArgument i) ("可変長引数の後ろに位置引数は置けません: " <> name)
        passable i t
        go 0 rest
      Variable e -> do
        check (stage == 0) "E06108" (AtArgument i) ("可変長引数は位置引数の最後に置きます: " <> name)
        passable i e
        go 0 rest
      Keyword k value _ -> do
        check (stage == 0) "E06108" (AtArgument i) ("キーワード引数は散文スロットと本体の前に置きます: " <> name)
        keywordName k
        passable i t
        check (maybe False (\ty -> isJust (literal types ty value)) (crosses t)) "E06110" (AtDefaultValue k) ("キーワード引数の既定の値は " <> typeText t <> " のリテラルに限ります: " <> k)
        go 0 rest
      Prose -> do
        check (kind `elem` [Just ExportInline, Just ExportBlock]) "E06109" (AtArgument i) ("Inlines を受け取れるのはインラインのコマンドとブロックコマンドだけです: " <> name)
        case [shape | (_, _, shape) <- rest] of
          Prose : _ | kind == Just ExportBlock, (j, _, _) : _ <- rest -> Left ("E06108", AtArgument j, "ブロックコマンドの Inlines は一つだけです: " <> name)
          _ -> go 3 rest
      Body -> do
        check (kind == Just ExportBlock) "E06109" (AtArgument i) ("Blocks を受け取れるのはブロックコマンドの本体だけです: " <> name)
        check (null rest) "E06108" (AtArgument i) ("本体の Blocks はブロックコマンドの最後の引数に置きます: " <> name)

    -- with @varargs, a list among the positional arguments that is not the last
    lastPositional i = hasVarargs ex && null [() | (j, Positional _) <- zip [0 ..] (shapes ex), j > i]
    listBefore i = or [isJust (listElement t) | (j, t, Positional _) <- zip3 [0 ..] (exParams ex) (shapes ex), j < i]

    keywordName k
      | isJust kind = check (gmName k) "E06100" (AtDefaultName k) ("キーワード引数の名前は、英小文字で始まり、英小文字、数字、- だけで書きます: " <> k)
      | otherwise = do
          check (null [() | (n, True, _) <- defaults, n == k]) "E06107" (AtDefaultName k) ("式の関数のキーワード引数の名前は、文字列で書けません: " <> k)
          check (gmName k && not ("-" `T.isInfixOf` k)) "E06100" (AtDefaultName k) ("式の関数のキーワード引数の名前は、英小文字で始まり、英小文字と数字だけで書きます: " <> k)

-- | A name of a command of .gm: an ASCII small letter, and small letters, digits and @-@.
gmName :: Text -> Bool
gmName t = case T.uncons t of
  Just (c, rest) -> isAsciiLower c && T.all (\x -> isAsciiLower x || isDigit x || x == '-') rest
  Nothing -> False

type Range = (Int, Int)

-- | A declaration with annotations, by the ranges in bytes of its parts.
data Declared = Declared
  { dAnnotations :: ![Annotated],
    dPublic :: !Bool,
    dName :: !Range,
    -- | the type of a signature
    dType :: !(Maybe Range),
    dParams :: ![Range],
    dResult :: !(Maybe Range)
  }

data Annotated = Annotated
  { nName :: !Text,
    nAt :: !Range,
    -- | the name of each argument that has one, and its value
    nArgs :: ![(Maybe (Text, Range), Range)]
  }

keysOf :: Annotated -> [(Text, Range, Range)]
keysOf a = [(k, at, value) | (Just (k, at), value) <- nArgs a]

defaultSites :: Declared -> [(Text, Range, Range)]
defaultSites d = concat [keysOf a | a <- dAnnotations d, nName a `elem` defaultNames]

-- | The declarations of a source that emet has read without errors which have annotations.
declarations :: Text -> [Declared]
declarations = outside . tokens
  where
    outside = \case
      [] -> []
      ts@(t : rest)
        | tStarts t, tText t == "@" -> let (as, after) = annotations ts in maybe id (:) (declared as after) (outside after)
        | otherwise -> outside rest

    annotations = \case
      at : name : rest
        | tText at == "@" ->
            let (args, after) = case rest of
                  open : inner | tText open == "(" -> second (drop 1) (closing inner)
                  _ -> ([], rest)
                end = if null args then tEnd name else tEnd (last args)
                one = Annotated (tText name) (tFrom at, end) (mapMaybe argument (splitOn "," args))
             in case annotations after of
                  (more, left) -> (one : more, left)
      ts -> ([], ts)

    argument = \case
      key : eq : value@(_ : _) | tText eq == "=" -> Just (Just (unquoted (tText key), rangeOf [key]), rangeOf value)
      value@(_ : _) -> Just (Nothing, rangeOf value)
      [] -> Nothing
    unquoted t = fromMaybe t (T.stripPrefix "\"" t >>= T.stripSuffix "\"")

    declared as ts = case ts of
      p : rest | tText p == "pub" -> case rest of
        open : inner | tText open == "(" -> signature as True (drop 1 (snd (closing inner)))
        _ -> signature as True rest
      _ -> signature as False ts
    signature as public = \case
      name : rest -> case rest of
        colons : body
          | tText colons == "::" ->
              let whole = takeWhile (\t -> not (tStarts t) || tText t == "->") body
                  segments = map withoutRow (splitOn "->" (constrained whole))
               in Just $ case reverse segments of
                    result : params | not (null result) -> Declared as public (rangeOf [name]) (Just (rangeOf whole)) (map rangeOf (reverse params)) (Just (rangeOf result))
                    _ -> Declared as public (rangeOf [name]) Nothing [] Nothing
        _ -> Just (Declared as public (rangeOf [name]) Nothing [] Nothing)
      [] -> Nothing
    constrained ts = case splitOn "=>" ts of
      [] -> ts
      parts -> last parts
    -- the effects before a type
    withoutRow ts = case ts of
      open : rest | tText open == "<" -> drop 1 (dropWhile ((/= ">") . tText) rest)
      _ -> ts

-- | The tokens up to the end of the parentheses they are in, and those from it on.
closing :: [Token] -> ([Token], [Token])
closing = go (0 :: Int)
  where
    go _ [] = ([], [])
    go depth ts@(t : rest)
      | tText t `elem` [")", "]"], depth == 0 = ([], ts)
      | otherwise =
          let depth' = depth + (if tText t `elem` ["(", "["] then 1 else 0) - (if tText t `elem` [")", "]"] then 1 else 0)
              (inner, after) = go depth' rest
           in (t : inner, after)

-- | The parts between a token outside brackets.
splitOn :: Text -> [Token] -> [[Token]]
splitOn sep = go (0 :: Int) []
  where
    go _ acc [] = [reverse acc | not (null acc)]
    go depth acc (t : rest)
      | tText t == sep, depth == 0 = reverse acc : go 0 [] rest
      | tText t `elem` ["(", "[", "<"] = go (depth + 1) (t : acc) rest
      | tText t `elem` [")", "]", ">"] = go (depth - 1) (t : acc) rest
      | otherwise = go depth (t : acc) rest

rangeOf :: [Token] -> Range
rangeOf = \case
  [] -> (0, 0)
  ts@(t : _) -> (tFrom t, tEnd (last ts))

data Token = Token
  { tFrom :: !Int,
    tEnd :: !Int,
    tText :: !Text,
    -- | whether it is at the head of a line
    tStarts :: !Bool
  }

-- | The tokens of a source without its comments: the names, the strings and the characters, and the signs.
tokens :: Text -> [Token]
tokens = go 0 True
  where
    go at starts txt = case T.uncons txt of
      Nothing -> []
      Just (c, rest)
        | c == '\n' -> go (at + 1) True rest
        | isSpace c -> skip (T.singleton c)
        | "--" `T.isPrefixOf` txt -> skip (T.takeWhile (/= '\n') txt)
        | c == '"' -> token (T.cons c (quoted '"' rest))
        | c == '\'' -> token (T.cons c (quoted '\'' rest))
        | nameChar c -> token (T.takeWhile nameChar txt)
        | Just sign <- listToMaybe [s | s <- ["->", "=>", "::"], s `T.isPrefixOf` txt] -> token sign
        | otherwise -> token (T.singleton c)
      where
        after taken = go (at + bytes taken) False (T.drop (T.length taken) txt)
        skip = after
        token taken = Token at (at + bytes taken) taken starts : after taken
    bytes = BS.length . TE.encodeUtf8
    nameChar c = isAlphaNum c || c == '_' || c == '\''
    -- the text up to its closing mark
    quoted mark t = case T.uncons t of
      Nothing -> ""
      Just ('\\', rest) -> T.cons '\\' (T.take 1 rest <> quoted mark (T.drop 1 rest))
      Just (c, rest)
        | c == mark -> T.singleton c
        | otherwise -> T.cons c (quoted mark rest)
