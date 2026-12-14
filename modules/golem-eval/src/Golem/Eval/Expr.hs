{- | The expression evaluator (golem-eval ADR 0001, docs/adr ADR 0101).
Pure; every failure is a diagnostic at the position of the offending
expression. Numbers are natural numbers, integers and rationals, and
every operation is exact.
-}
module Golem.Eval.Expr
  ( Env (..),
    plainEnv,
    builtinExpressionNames,
    featureConstructorNames,
    splitNamespace,
    callsFunction,
    evalExpr,
    evalExpected,
    evalExprAll,
    evalExpectedAll,
    keywordDiagnostics,
    embedValue,
    freeNames,
    overLimit,
    tooBigDiagnostic,
    naturalDiagnostic,
    digitsDiagnostic,
    rangeEndDiagnostic,
    rangeEndValueDiagnostic,
    valueText,
    BinaryOp (..),
    binaryAt,
    divAt,
  )
where

import Control.Monad (zipWithM)
import Control.Monad.State.Strict (StateT, get, lift, modify', runStateT)
import Data.Bifunctor (first)
import Data.Char (isAlphaNum, isAscii)
import Data.Either (lefts)
import Data.Foldable (traverse_)
import Data.List.NonEmpty (NonEmpty (..))
import Data.List.NonEmpty qualified as NE
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Maybe (fromMaybe, isJust)
import Data.Ratio (denominator, numerator, (%))
import Data.Set (Set)
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Text qualified as T
import GHC.Num.Integer (integerLog2)
import Golem.Eval.Functions
import Golem.Eval.Number
import Golem.Eval.Value
import Golem.Parser.AST
import Golem.Syntax
import Golem.Syntax.OpenType (maxFeatureValue)

data Env = Env
  { envVars :: !(Map Name Value),
    envNamespaces :: !(Map Name (Map Name Value)),
    -- | the namespaces of the .emet a file imports (docs/adr/0162)
    envFunctions :: !(Map Name FunctionRef),
    -- | the pub fn an @import lists, called without a namespace (root ADR 0451)
    envListed :: !(Map Name FunctionRef),
    -- | the names an @import of a variable file lists that the evaluation does not resolve (root ADR 0455)
    envUnresolvedVars :: !(Set Name),
    -- | the namespaces of such @import lines; a reference through them is G02281 (root ADR 0461)
    envUnresolvedNamespaces :: !(Set Name)
  }

-- | An environment of variables and namespaces of variables, without functions.
plainEnv :: Map Name Value -> Map Name (Map Name Value) -> Env
plainEnv vars nss = Env vars nss Map.empty Map.empty Set.empty Set.empty

-- | The namespace and the name of @ns.f@, a function of a .emet (docs/adr/0162).
splitNamespace :: Name -> Maybe (Name, Name)
splitNamespace f = case T.breakOn "." f of
  (ns, rest) | not (T.null ns), Just n <- T.stripPrefix "." rest, not (T.null n) -> Just (ns, n)
  _ -> Nothing

-- | Whether an expression calls a function of a .emet.
callsFunction :: Located Expr -> Bool
callsFunction (Located _ e) = case e of
  ECall f xs kws | builtinConstructor f -> any callsFunction (xs <> map (snd . locValue) kws)
  ECall f xs kws -> isJust (splitNamespace f) || any callsFunction (xs <> map (snd . locValue) kws)
  EArray xs -> any callsFunction xs
  EHash kvs -> any (callsFunction . snd) kvs
  EUnary _ x -> callsFunction x
  EBinary _ a b -> callsFunction a || callsFunction b
  ERange a b -> callsFunction a || callsFunction b
  _ -> False

{- | An evaluation, or its diagnostics: one, but a call with keyword
arguments reports every error it finds before it would be called (root
ADR 0613).
-}
type Eval = Either (NonEmpty Diagnostic)

-- | One diagnostic as an evaluation that fails.
one :: Either Diagnostic a -> Eval a
one = first pure

err :: Text -> Located a -> Text -> Eval b
err code at msg = Left (pure (diagnostic code Error (locSpan at) msg))

typeErr :: Located a -> Text -> Eval b
typeErr = err "G02001"

{- | The numerator and the denominator of a number are below 2^4096 in
absolute value (docs/adr ADR 0035, ADR 0101); a larger one is G02086.
-}
intLimit :: Integer
intLimit = 2 ^ (4096 :: Int)

-- | Whether a number is past the limit of 'intLimit'.
overLimit :: Rational -> Bool
overLimit q = abs (numerator q) >= intLimit || denominator q >= intLimit

tooBig :: Located a -> Eval b
tooBig at = Left (pure (tooBigDiagnostic (locSpan at)))

-- | G02086 at a span: a number past the limit of 'intLimit'.
tooBigDiagnostic :: SrcSpan -> Diagnostic
tooBigDiagnostic sp = diagnostic "G02086" Error sp "数が大きすぎます（整数と、分数の分子と分母の絶対値は 2 の 4096 乗未満に限ります）"

-- | A number of a type, or G02086 when it is too large.
checked :: Located a -> NumType -> Rational -> Eval Value
checked at t q
  | overLimit q = tooBig at
  | otherwise = pure (mkNumber t q)

-- | The value of a number that is an integer, of any type.
integral :: Value -> Maybe (NumType, Integer)
integral v = case numberOf v of
  Just (t, q) | denominator q == 1 -> Just (t, numerator q)
  _ -> Nothing

builtinExpressionNames :: [Name]
builtinExpressionNames = ["pi", "e", "sqrt", "floor", "ceil", "round", "fixed", "abs", "min", "max", "len", "div", "join"]

featureConstructorNames :: [Name]
featureConstructorNames = ["Feature.Enable", "Feature.Disable", "Feature.Select"]

builtinConstructor :: Name -> Bool
builtinConstructor f = f `elem` ("FontTag.Tag" : "PathFill.Gradient" : featureConstructorNames)

-- | Names referenced by an expression (first segment of each variable).
freeNames :: Located Expr -> [Name]
freeNames (Located _ e) = case e of
  EVar name | Just _ <- nullaryChoice name -> []
  EVar (n : _) -> [n]
  EArray xs -> concatMap freeNames xs
  EHash kvs -> concatMap (freeNames . snd) kvs
  ECall _ xs kws -> concatMap freeNames (xs <> map (snd . locValue) kws)
  EUnary _ x -> freeNames x
  EBinary _ a b -> freeNames a <> freeNames b
  ERange a b -> freeNames a <> freeNames b
  _ -> []

-- | The value of an expression, or its first diagnostic.
evalExpr :: Env -> Located Expr -> Either Diagnostic Value
evalExpr env = evalExpected env Nothing

evalExpected :: Env -> Maybe ArgType -> Located Expr -> Either Diagnostic Value
evalExpected env expected = first NE.head . evaluate env expected

{- | The value of an expression, or all its diagnostics in order: several
only for a call with keyword arguments (root ADR 0613).
-}
evalExprAll :: Env -> Located Expr -> Either [Diagnostic] Value
evalExprAll env = evalExpectedAll env Nothing

evalExpectedAll :: Env -> Maybe ArgType -> Located Expr -> Either [Diagnostic] Value
evalExpectedAll env expected = first NE.toList . evaluate env expected

evaluate :: Env -> Maybe ArgType -> Located Expr -> Eval Value
evaluate env expected le@(Located _ e) = case e of
  ENat n -> checked le TNat (toRational n)
  EInt i -> checked le TInt (fromInteger i)
  ERat q -> checked le TRat q
  EString s -> pure (VString s)
  ESymbol s -> pure (VSymbol s)
  EBool b -> pure (VBool b)
  ENil -> pure VNil
  EArray xs -> VArray <$> traverse (evaluate env element) xs
    where
      element = case expected of
        Just (ArgList ty) -> Just ty
        _ -> Nothing
  EHash kvs -> VHash . Map.fromList <$> traverse (\(k, x) -> (k,) <$> evaluate env Nothing x) kvs
  EVar [n] -> case Map.lookup n (envVars env) of
    Just v -> pure v
    Nothing
      | Set.member n (envUnresolvedVars env) -> unresolved le n
      | n == "pi" -> pure (VRat piValue)
      | n == "e" -> pure (VRat eValue)
      | otherwise -> err "G02002" le ("未定義の名前 " <> n <> " です")
  EVar name | Just choice <- nullaryChoice name -> pure (VChoice choice)
  EVar (ns : rest) | Set.member ns (envUnresolvedNamespaces env) -> unresolved le (T.intercalate "." (ns : rest))
  EVar (ns : rest) -> case Map.lookup ns (envNamespaces env) of
    Nothing -> err "G02002" le ("未定義の名前空間 " <> ns <> " です")
    Just m -> lookupMember le (VHash m) rest
  EVar [] -> err "G02002" le "名前がありません"
  EUnary Negate x ->
    evaluate env Nothing x >>= \v -> case numberOf v of
      Just (t, q) -> checked le (max TInt t) (negate q)
      Nothing -> typeErr le ("- は " <> typeName v <> " に使えません")
  EBinary op a b -> do
    x <- evaluate env Nothing a
    y <- evaluate env Nothing b
    binary le op x y
  -- a built-in constructor takes no keyword argument (root ADR 0613)
  ECall f args (kw : more) | builtinConstructor f -> rejectKeywords env f args (kw :| more)
  ECall "PathFill.Gradient" args _ -> do
    values <- traverse (evaluate env Nothing) args
    case values of
      [VSymbol name] -> pure (VChoice (GradientFillChoice name))
      _ -> typeErr le "PathFill.Gradient にはグラデーションの名前を Symbol で一つ渡します"
  ECall "FontTag.Tag" args _ -> do
    vs <- traverse (evaluate env Nothing) args
    case vs of
      [VString text] | Just tag <- makeFontTag text -> pure (VChoice (FontTagChoice tag))
      _ -> typeErr le "FontTag.Tag には英数字 4 文字のタグを一つ渡します"
  ECall f args _ | f `elem` featureConstructorNames -> do
    values <- traverse (evaluate env Nothing) args
    VChoice . FeatureChoice <$> case (f, values) of
      ("Feature.Enable", [VChoice (FontTagChoice tag)]) -> pure (FeatureEnable tag)
      ("Feature.Disable", [VChoice (FontTagChoice tag)]) -> pure (FeatureDisable tag)
      ("Feature.Select", [VChoice (FontTagChoice tag), n])
        | Just (_, number) <- integral n,
          number >= 0,
          number <= toInteger maxFeatureValue ->
            pure (FeatureSelect tag (fromIntegral number))
      ("Feature.Select", _) -> typeErr le "Feature.Select には FontTag と 0 から 65535 の整数を渡します"
      _ -> typeErr le (f <> " には FontTag を一つ渡します")
  ECall f args kws
    | Just (ns, name) <- splitNamespace f ->
        callFunction env expected le ns name args kws
  ECall f args kws | Set.member f (envUnresolvedVars env) -> traverse_ (evaluate env Nothing) (args <> keywordValues kws) >> unresolved le f
  ECall f args kws
    | Just ref <- Map.lookup f (envListed env) ->
        callRef env expected le f ref f args kws
  -- a built-in function takes no keyword argument (root ADR 0613)
  ECall f args (kw : more) -> rejectKeywords env f args (kw :| more)
  ECall f args [] -> do
    vs <- traverse (evaluate env Nothing) args
    case (args, vs) of
      ([_, d], [_, dv]) | Just diag <- digitsDiagnostic f d dv -> Left (pure diag)
      _ -> call le f vs
  ERange a b -> do
    x <- evaluate env Nothing a >>= one . rangeEnd le
    y <- evaluate env Nothing b >>= one . rangeEnd le
    if x > y
      then err "G02106" le ("範囲の始め " <> T.pack (show x) <> " が終わり " <> T.pack (show y) <> " より大きくなっています")
      else pure (VRange x y)
  EError -> err "G01020" le "式を解釈できません"

{- | An end of a range (docs/adr ADR 0113): a number of an integral value.
One that is no number is G02175 (root ADR 0547), one that is not an
integer G02104, at the range.
-}
rangeEnd :: Located Expr -> Value -> Either Diagnostic Integer
rangeEnd le v = case numberOf v of
  Nothing -> Left (rangeEndValueDiagnostic (locSpan le) (valueText v))
  Just (_, q)
    | denominator q /= 1 -> Left (diagnostic "G02104" Error (locSpan le) ("範囲の端には整数を書きます（書かれた値 " <> exactText q <> " は整数ではありません）"))
    | otherwise -> pure (numerator q)

-- | G02110 at a span: an end of a range written that is missing or cannot be read (docs/adr ADR 0113).
rangeEndDiagnostic :: SrcSpan -> Text -> Diagnostic
rangeEndDiagnostic sp t = diagnostic "G02110" Error sp ("範囲の端には数を書きます: " <> t)

-- | G02175 at a span: an end of a range whose value is no number (root ADR 0547).
rangeEndValueDiagnostic :: SrcSpan -> Text -> Diagnostic
rangeEndValueDiagnostic sp t = diagnostic "G02175" Error sp ("範囲の端の値が数ではありません: " <> t)

{- | A value as the messages write it: a number exactly, a string in
quotes, true, false and nil, a range as a...b, and the others by the name
of their type.
-}
valueText :: Value -> Text
valueText v = case (numberOf v, v) of
  (Just (_, q), _) -> exactText q
  (_, VString s) -> "\"" <> s <> "\""
  (_, VBool b) -> if b then "true" else "false"
  (_, VNil) -> "nil"
  (_, VRange a b) -> T.pack (show a) <> "..." <> T.pack (show b)
  _ -> typeName v

lookupMember :: Located Expr -> Value -> [Name] -> Eval Value
lookupMember _ v [] = pure v
lookupMember le (VHash m) (k : ks) = case Map.lookup k m of
  Just v -> lookupMember le v ks
  Nothing -> err "G02002" le ("未定義の名前 " <> k <> " です")
lookupMember le v _ = typeErr le (typeName v <> " の要素は参照できません")

{- | A number at a place that takes a natural number (docs/adr ADR 0102):
G02103 for a negative one, G02104 for one that is not an integer, with
the value written exactly; Nothing for a natural number. @what@ names
the place; a space comes between it and the Japanese when it ends in a
Latin letter (@listing の lines には).
-}
naturalDiagnostic :: Text -> SrcSpan -> Rational -> Maybe Diagnostic
naturalDiagnostic what sp q
  | q < 0 = Just (diagnostic "G02103" Error sp (place <> "には 0 以上の整数を書きます（書かれた値は " <> exactText q <> "）"))
  | denominator q /= 1 = Just (diagnostic "G02104" Error sp (place <> "には 0 以上の整数を書きます（書かれた値 " <> exactText q <> " は整数ではありません）"))
  | otherwise = Nothing
  where
    place = case T.unsnoc what of
      Just (_, c) | isAscii c && isAlphaNum c -> what <> " "
      _ -> what

{- | The number of digits of round and fixed, the second argument, when it
is a number that is no natural number; Nothing otherwise.
-}
digitsDiagnostic :: Name -> Located Expr -> Value -> Maybe Diagnostic
digitsDiagnostic f d v
  | f `elem` ["round", "fixed"], Just (_, q) <- numberOf v = naturalDiagnostic (f <> " の桁数") (locSpan d) q
  | otherwise = Nothing

-- | The order of two numbers, by their values whatever their types.
compareNum :: Value -> Value -> Maybe Ordering
compareNum a b = compare . snd <$> numberOf a <*> (snd <$> numberOf b)

{- | A binary operator of the expression context on two values, with its
diagnostics at a span: the numeric rules shared with the functions of
.emet (docs/adr/0160).
-}
binaryAt :: SrcSpan -> BinaryOp -> Value -> Value -> Either Diagnostic Value
binaryAt sp op a b = first NE.head (binary (Located sp ENil) op a b)

-- | @div@ of the expression context on two values, as 'binaryAt'.
divAt :: SrcSpan -> Value -> Value -> Either Diagnostic Value
divAt sp a b = first NE.head (call (Located sp ENil) "div" [a, b])

binary :: Located Expr -> BinaryOp -> Value -> Value -> Eval Value
binary le op x y = case op of
  Add -> arith (+) max
  Sub -> arith (-) (\s t -> max TInt (max s t))
  Mul -> arith (*) max
  Div -> case (numberOf x, numberOf y) of
    (Just _, Just (_, 0)) -> err "G02003" le "0 で割っています"
    (Just (_, a), Just (_, b)) -> checked le TRat (a / b)
    _ -> mismatch
  Mod -> case (integral x, integral y) of
    (Just _, Just (_, 0)) -> err "G02003" le "0 で割っています"
    -- the remainder has the sign of the divisor: of 0 or more for a natural one
    (Just (_, a), Just (t, b)) -> checked le (if t == TNat then TNat else TInt) (fromInteger (floorMod a b))
    _ -> typeErr le "% は整数にだけ使えます"
  Pow -> case numberOf y of
    Just (_, k) | denominator k /= 1 -> err "G02006" le "** の指数は整数に限ります"
    _ -> case (numberOf x, integral y) of
      (Just (s, a), Just (t, k)) -> power le (if t == TNat then s else TRat) a k
      _ -> mismatch
  OpEq -> pure (VBool (equal x y))
  OpNe -> pure (VBool (not (equal x y)))
  OpLt -> VBool . (== LT) <$> compareV
  OpLe -> VBool . (/= GT) <$> compareV
  OpGt -> VBool . (== GT) <$> compareV
  OpGe -> VBool . (/= LT) <$> compareV
  where
    mismatch = typeErr le (typeName x <> " と " <> typeName y <> " にこの演算子は使えません")
    arith :: (Rational -> Rational -> Rational) -> (NumType -> NumType -> NumType) -> Eval Value
    arith f ty = case (numberOf x, numberOf y) of
      (Just (s, a), Just (t, b)) -> checked le (ty s t) (f a b)
      _ -> mismatch
    compareV = case (x, y) of
      (VString a, VString b) -> pure (compare (T.unpack a) (T.unpack b))
      _ -> maybe mismatch pure (compareNum x y)

{- | @a ** k@ for an integer @k@, exact (docs/adr ADR 0101). The size is
judged before the power is computed: with @a@ the numerator or the
denominator of the base in absolute value, @(bits of a - 1) × |k|@ of
4096 or more is G02086. The base is in lowest terms, so the power is too,
and the numerator and the denominator are raised apart.
-}
power :: Located Expr -> NumType -> Rational -> Integer -> Eval Value
power le t a k
  | k == 0 = checked le t 1
  | a == 0, k > 0 = checked le t 0
  | a == 0 = err "G02003" le "0 で割っています"
  | any (\m -> bitsLess1 m * abs k >= 4096) [abs n, d] = tooBig le
  | otherwise =
      let n' = n ^ abs k
          d' = d ^ abs k
       in checked le t (if k > 0 then n' % d' else d' % n')
  where
    n = numerator a
    d = denominator a
    bitsLess1 m = toInteger (integerLog2 m)

-- | Equality by value: numbers whatever their types, inside arrays and hashes too.
equal :: Value -> Value -> Bool
equal a b = case (numberOf a, numberOf b) of
  (Just (_, p), Just (_, q)) -> p == q
  _ -> case (a, b) of
    (VArray xs, VArray ys) -> length xs == length ys && and (zipWith equal xs ys)
    (VHash m, VHash n) -> Map.keys m == Map.keys n && and (zipWith equal (Map.elems m) (Map.elems n))
    _ -> a == b

{- | A function of the expression context of a .emet (docs/adr/0162):
@pub fn@ of the .emet of a namespace. A name of a function that is no
@pub fn@ is G02100 with why, one through a namespace of variables of a
.gm is G02160 (root ADR 0547); a call through a namespace whose .emet could
not be loaded is G02279 (root ADR 0461).
-}
callFunction :: Env -> Maybe ArgType -> Located Expr -> Name -> Name -> [Located Expr] -> [Located (Name, Located Expr)] -> Eval Value
callFunction env expected le ns name args kws = case Map.lookup ns (envFunctions env) of
  Nothing -> do
    traverse_ (evaluate env Nothing) (args <> keywordValues kws)
    if Map.member ns (envNamespaces env)
      then err "G02160" le ("名前空間 " <> ns <> " は .gm の変数の取り込みで、関数を持ちません: " <> qualified)
      else err "G02002" le ("未定義の名前空間 " <> ns <> " です: " <> qualified)
  Just ref -> callRef env expected le qualified ref name args kws
  where
    qualified = ns <> "." <> name

{- | A call of an exported .emet function or constructor. The concrete
expected type of a parameter is available when evaluating the argument.
The positional values come first, then the values of the keyword
arguments in the order of the signature (root ADR 0613).
-}
callRef :: Env -> Maybe ArgType -> Located Expr -> Name -> FunctionRef -> Name -> [Located Expr] -> [Located (Name, Located Expr)] -> Eval Value
callRef env expected le qualified ref name args kws = case ref of
  Unloaded why -> traverse_ (evaluate env Nothing) (args <> keywordValues kws) >> Left (pure (unloadedDiagnostic why (locSpan le) qualified))
  Loaded fns -> case Map.lookup name (fnExpr fns) of
    Just (ExprFunction params _ _ callEmet) -> do
      fitted <- callArgs params
      one (callEmet fitted (locSpan le))
    Just (ExprConstructor params (ArgAdt typeKey []) _ key) ->
      VPublicAdt typeKey [] key <$> callArgs params
    Just fun -> evalTypedCall env expected le qualified fun args kws
    Nothing -> do
      traverse_ (evaluate env Nothing) (args <> keywordValues kws)
      case Map.lookup name (fnOthers fns) of
        Just why -> err "G02100" le (qualified <> " は pub fn ではないので、式からは呼べません（" <> why <> "）")
        Nothing -> err "G02002" le ("未定義の関数 " <> qualified <> " です")
  where
    -- without keyword arguments, the first error of the values, as before root ADR 0613
    evaluateArgs types = (if null kws then sequence else gather) (zipWith (evaluate env) types args)
    fitArguments params = either (Left . pure . argErrorDiagnostic (locSpan le) qualified) Right . positionalValues params
    positional params =
      evaluateArgs (map Just (prPositional params) <> repeat (prVarargs params)) >>= fitArguments params
    callArgs params = uncurry (<>) <$> both (positional params) (keywordArgs env qualified (prKeywords params) kws)

{- | The values of the keyword arguments of a call in the order of the
signature, the default for each one not written (root ADR 0613); or every
error of them in the order of the call: G02119 at the name of one the
signature has not, G02077 at each one after the first of a name, which
is not evaluated, and the errors of the value of the first one, or
G02121 at it when its type does not fit.
-}
keywordArgs :: Env -> Name -> [KeywordParam] -> [Located (Name, Located Expr)] -> Eval [Value]
keywordArgs env name params kws = case NE.nonEmpty (concatMap fst results) of
  Just ds -> Left ds
  Nothing ->
    let given = [x | (_, Just x) <- results]
     in Right [fromMaybe (kpDefault kp) (lookup (kpName kp) given) | kp <- params]
  where
    known = map kpName params
    results = zipWith check [0 :: Int ..] kws
    check i kw@(Located ksp (k, v)) =
      let repeated = k `elem` [n | Located _ (n, _) <- take i kws]
          duplicate = [diagnostic "G02077" Error ksp ("同じキーを二度書いています: " <> k) | repeated]
       in case [kp | kp <- params, kpName kp == k] of
            [] -> (unknownKeywordDiagnostic (keywordNameSpan kw) name known k : duplicate, Nothing)
            kp : _
              | repeated -> (duplicate, Nothing)
              | otherwise -> case evaluate env (Just (kpType kp)) v of
                  Left ds -> (NE.toList ds, Nothing)
                  Right x -> case fitValue (kpType kp) x of
                    Nothing -> ([keywordTypeDiagnostic (locSpan v) name k (kpType kp) x], Nothing)
                    Just fitted -> ([], Just (k, fitted))

-- | The values of the keyword arguments as written.
keywordValues :: [Located (Name, Located Expr)] -> [Located Expr]
keywordValues kws = [v | Located _ (_, v) <- kws]

{- | A call of a built-in function or constructor with keyword arguments
(root ADR 0613): the errors of its positional values and those of the
keyword arguments, in the order of the call. It is not called.
-}
rejectKeywords :: Env -> Name -> [Located Expr] -> NonEmpty (Located (Name, Located Expr)) -> Eval a
rejectKeywords env f args kws = Left (NE.sortWith (spanStart . diagSpan) (appendErrors (gather (map (evaluate env Nothing) args)) (rejected f kws)))
  where
    appendErrors = \case
      Left ds -> (ds <>)
      Right _ -> id

{- | The errors of the keyword arguments of a function that takes none:
G02119 at the name of each, and G02077 at each one after the first of a
name (root ADR 0613).
-}
rejected :: Name -> NonEmpty (Located (Name, Located Expr)) -> NonEmpty Diagnostic
rejected f (kw :| more) = unknown kw :| concat [unknown k : [duplicate k | repeated i k] | (i, k) <- zip [1 ..] more]
  where
    names = map (fst . locValue) (kw : more)
    repeated i k = fst (locValue k) `elem` take i names
    unknown k = unknownKeywordDiagnostic (keywordNameSpan k) f [] (fst (locValue k))
    duplicate (Located ksp (k, _)) = diagnostic "G02077" Error ksp ("同じキーを二度書いています: " <> k)

{- | The diagnostics of the keyword arguments of the calls in an
expression, at any depth, for a call of a function that takes none: one
that is no function of a .emet (root ADR 0613).
-}
keywordDiagnostics :: Located Expr -> [Diagnostic]
keywordDiagnostics (Located _ e) = case e of
  ECall f xs kws -> concatMap keywordDiagnostics (xs <> keywordValues kws) <> maybe [] (NE.toList . rejected f) (NE.nonEmpty kws)
  EArray xs -> concatMap keywordDiagnostics xs
  EHash kvs -> concatMap (keywordDiagnostics . snd) kvs
  EUnary _ x -> keywordDiagnostics x
  EBinary _ a b -> keywordDiagnostics a <> keywordDiagnostics b
  ERange a b -> keywordDiagnostics a <> keywordDiagnostics b
  _ -> []

-- | All the values, or the errors of all those that fail, in order.
gather :: [Eval a] -> Eval [a]
gather es = case NE.nonEmpty (concatMap NE.toList (lefts es)) of
  Just ds -> Left ds
  Nothing -> sequence es

-- | Both values, or the errors of both, in the order of their positions.
both :: Eval a -> Eval b -> Eval (a, b)
both a b = case (a, b) of
  (Right x, Right y) -> Right (x, y)
  (Left ds, Right _) -> Left ds
  (Right _, Left ds) -> Left ds
  (Left ds, Left es) -> Left (NE.sortWith (spanStart . diagSpan) (ds <> es))

-- A value that has already crossed the nominal boundary fixes its type
-- arguments. A constructor expression can still specialize its fields from
-- evidence in a sibling argument.
data CallConstraints = CallConstraints
  { nextTypeVariable :: !Int,
    exactTypes :: ![(ArgType, ArgType)],
    observedTypes :: ![(ArgType, ArgType)]
  }

type Plan = StateT CallConstraints Eval

{- | A planned value, given the bindings of the type variables. A planned
call gives its function, to call with the values of its keyword arguments.
-}
type PlannedValue = Map Int ArgType -> Eval Value

type PlannedCall = Map Int ArgType -> Eval ([Value] -> Eval Value)

evalTypedCall :: Env -> Maybe ArgType -> Located Expr -> Name -> ExprFunction -> [Located Expr] -> [Located (Name, Located Expr)] -> Eval Value
evalTypedCall env expected at name fn args kws = do
  let planned = do
        (finish, constraints) <- runStateT (planCall env expected at name fn args) (CallConstraints 0 [] [])
        bindings <- maybe (typeArgumentsError at name) pure (solveArgConstraints (exactTypes constraints) (observedTypes constraints))
        finish bindings
  (apply, keywords) <- both planned (keywordArgs env name (prKeywords (efParams fn)) kws)
  apply keywords

planCall :: Env -> Maybe ArgType -> Located Expr -> Name -> ExprFunction -> [Located Expr] -> Plan PlannedCall
planCall env expected at name fn args = do
  let params = efParams fn
      applyErr :: Either ArgError a -> Eval a
      applyErr = either (Left . pure . argErrorDiagnostic (locSpan at) name) Right
  lift (applyErr (checkPositionalCount params (length args)))
  first' <- nextTypeVariable <$> get
  let rename = renameVariables first'
  positional <- traverse rename (prPositional params)
  varargs <- traverse rename (prVarargs params)
  result <- rename (efResult fn)
  traverse_ (`observeType` result) expected
  values <- zipWithM (planArgument env) (positional <> maybe [] repeat varargs) args
  pure $ \bindings -> do
    let resolve ty = maybe (typeArgumentsError at name) pure (instantiateBoundType bindings ty)
    resultType <- resolve result
    fixed <- traverse resolve positional
    variable <- traverse resolve varargs
    actual <- traverse (\finish -> finish bindings) values
    fitted <- applyErr (positionalValues (params {prPositional = fixed, prVarargs = variable}) actual)
    pure $ \keywords -> case (fn, resultType) of
      (ExprConstructor {efConstructorKey = key}, ArgAdt typeKey ts) -> pure (VPublicAdt typeKey ts key (fitted <> keywords))
      (ExprPolymorphic {efCallAtType = apply}, _) -> one (apply resultType (fitted <> keywords) (locSpan at))
      (ExprFunction {efCall = apply}, _) -> one (apply (fitted <> keywords) (locSpan at))
      _ -> typeArgumentsError at name

renameVariables :: Int -> ArgType -> Plan ArgType
renameVariables firstVariable = \case
  ArgTypeVar n -> do
    let fresh = firstVariable + n
    modify' (\st -> st {nextTypeVariable = max (nextTypeVariable st) (fresh + 1)})
    pure (ArgTypeVar fresh)
  ArgList t -> ArgList <$> renameVariables firstVariable t
  ArgAdt key ts -> ArgAdt key <$> traverse (renameVariables firstVariable) ts
  t -> pure t

planArgument :: Env -> ArgType -> Located Expr -> Plan PlannedValue
planArgument env want at@(Located _ expr) = case expr of
  EArray xs -> do
    element <- listElement want
    values <- traverse (planArgument env element) xs
    pure (\bindings -> VArray <$> traverse (\finish -> finish bindings) values)
  -- a nested call with keyword arguments is evaluated as a whole, with all its errors (root ADR 0613)
  ECall name args []
    | not (builtinConstructor name),
      Just fun <- importedExpression env name -> do
        finish <- planCall env (Just want) at name fun args
        pure $ \bindings -> do
          apply <- finish bindings
          keywordArgs env name (prKeywords (efParams fun)) [] >>= apply
  _
    | Just concrete <- instantiateBoundType Map.empty want ->
        pure (const (evaluate env (Just concrete) at))
  _ -> do
    value <- lift (evaluate env Nothing at)
    observeValue want value
    pure (const (pure value))

importedExpression :: Env -> Name -> Maybe ExprFunction
importedExpression env name = do
  (ref, local) <- case splitNamespace name of
    Just (ns, member) -> (,member) <$> Map.lookup ns (envFunctions env)
    Nothing
      | Set.member name (envUnresolvedVars env) -> Nothing
      | otherwise -> (,name) <$> Map.lookup name (envListed env)
  case ref of
    Loaded fn -> Map.lookup local (fnExpr fn)
    Unloaded _ -> Nothing

typeArgumentsError :: Located Expr -> Name -> Eval a
typeArgumentsError at name = err "G02121" at (name <> " の型引数を期待型と引数から確定できません")

constrainType :: ArgType -> ArgType -> Plan ()
constrainType want actual = modify' (\st -> st {exactTypes = (want, actual) : exactTypes st})

listElement :: ArgType -> Plan ArgType
listElement ty = case ty of
  ArgList element -> pure element
  _ -> do
    n <- nextTypeVariable <$> get
    modify' (\st -> st {nextTypeVariable = n + 1})
    let element = ArgTypeVar n
    constrainType ty (ArgList element)
    pure element

observeType :: ArgType -> ArgType -> Plan ()
observeType want actual = case actual of
  ArgList ty -> listElement want >>= \element -> observeType element ty
  ArgTypeVar _ -> constrainType want actual
  ArgAdt {} -> constrainType want actual
  _ -> modify' (\st -> st {observedTypes = (want, actual) : observedTypes st})

observeValue :: ArgType -> Value -> Plan ()
observeValue want = \case
  VArray xs -> listElement want >>= \element -> traverse_ (observeValue element) xs
  VPublicAdt key ts _ _ -> constrainType want (ArgAdt key ts)
  VNat _ -> observeType want ArgNat
  VInt _ -> observeType want ArgInt
  VRat _ -> observeType want ArgRat
  VString _ -> observeType want ArgString
  VSymbol _ -> observeType want ArgSymbol
  VBool _ -> observeType want ArgBool
  _ -> pure ()

{- | A reference to a variable of an @import the evaluation does not
resolve, outside a project (root ADR 0455): G02281 (root ADR 0461).
-}
unresolved :: Located Expr -> Name -> Eval Value
unresolved le n = Left (pure (unloadedDiagnostic NoManifest (locSpan le) n))

call :: Located Expr -> Name -> [Value] -> Eval Value
call le f args = case (f, args) of
  ("sqrt", [v]) ->
    num v >>= \(_, q) ->
      if q < 0 then err "G02101" le "負の数の平方根は求められません" else checked le TRat (sqrtRational q)
  ("floor", [v]) | Just (t, q) <- numberOf v -> checked le (min TInt t) (fromInteger (floor q))
  ("ceil", [v]) | Just (t, q) <- numberOf v -> checked le (min TInt t) (fromInteger (ceiling q))
  ("round", [v]) | Just (t, q) <- numberOf v -> checked le (min TInt t) (fromInteger (roundHalfAway q))
  ("round", [_, d]) | Just (_, n) <- integral d, n > maxFractionDigits -> tooManyDigits
  ("fixed", [_, d]) | Just (_, n) <- integral d, n > maxFractionDigits -> tooManyDigits
  ("round", [v, d]) | Just (_, n) <- integral d, n >= 0 -> num v >>= \(t, q) -> checked le t (roundTo n q)
  ("fixed", [v, d]) | Just (_, n) <- integral d, n >= 0 -> num v >>= \(_, q) -> pure (VString (renderFixed n (roundTo n q)))
  ("abs", [v]) | Just (t, q) <- numberOf v -> checked le (if t == TRat then TRat else TNat) (abs q)
  ("min", v : vs) -> extreme LT v vs
  ("max", v : vs) -> extreme GT v vs
  ("len", [VString s]) -> pure (VNat (fromIntegral (T.length s)))
  ("len", [VArray xs]) -> pure (VNat (fromIntegral (length xs)))
  ("div", [a, b]) -> case (integral a, integral b) of
    (Just _, Just (_, 0)) -> err "G02003" le "0 で割っています"
    (Just (s, x), Just (t, y)) -> checked le (if s == TNat && t == TNat then TNat else TInt) (fromInteger (floorDiv x y))
    _ -> typeErr le "div は整数にだけ使えます"
  -- the strings of an array with a separator between them (docs/adr ADR 0033)
  ("join", [VArray xs, VString s])
    | Just ts <- traverse (\case VString t -> Just t; _ -> Nothing) xs -> pure (VString (T.intercalate s ts))
    | otherwise -> typeErr le "join の配列には文字列だけを並べます"
  ("join", [_, _]) -> typeErr le "join は文字列の配列と区切りの文字列に使えます"
  _
    | f `elem` builtinExpressionNames -> err "G02007" le (f <> " の引数が不正です")
    | otherwise -> err "G02061" le ("未定義の関数 " <> f <> " です")
  where
    tooManyDigits = err "G02173" le "小数の桁数が多すぎます（1000 桁までです）"
    num v = maybe (typeErr le (typeName v <> " は数ではありません")) pure (numberOf v)
    -- min and max with no argument are G02007 above; the values are compared
    -- exactly, the earlier of equal ones is kept, and it is widened to the
    -- widest type of the arguments (docs/adr ADR 0101)
    extreme better v vs = do
      ns <- traverse num (v : vs)
      let pick (s, a) (t, b) = if compare b a == better then (t, b) else (s, a)
          (_, q) = foldl1 pick ns
      checked le (maximum (map fst ns)) q

{- | Text for embedding a value in prose; only numbers and strings. A
number is written by its value alone (docs/adr ADR 0101); one of more than
1000 fractional digits is G02102.
-}
embedValue :: SrcSpan -> Value -> Either Diagnostic Text
embedValue sp v = case (numberOf v, v) of
  (Just (_, q), _) -> case renderNumber q of
    Right t -> Right t
    Left _ -> Left (diagnostic "G02102" Error sp "小数点以下が 1000 桁を超える数は本文に埋め込めません。round か fixed で桁数を決めます")
  (_, VString s) -> Right s
  _ -> Left (diagnostic "G02008" Error sp (typeName v <> " は本文に埋め込めません"))
