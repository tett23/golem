-- | PGF math expression evaluator using platform-independent IEEE 754 math (root ADR 0642).
module Golem.Tikz.Expr
  ( Value,
    evalExpr,
    evalNumber,
    showNum,
    cm,
    sinD,
    cosD,
  )
where

import Data.Char (isAlpha, isDigit, isSpace)
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Text (Text)
import Data.Text qualified as T
import Golem.Tikz.Math

-- | A number and whether it carries a unit (in points).
type Value = (Double, Bool)

cm :: Double
cm = 72.27 / 2.54

data Tok = TNum !Double !Bool | TId !Text | TOp !Text
  deriving stock (Eq, Show)

-- | The number of an expression, its unit dropped.
evalNumber :: Map Text Double -> Text -> Either Text Double
evalNumber vars t = fst <$> evalExpr vars t

-- | A number as TikZ would read it back: an integer without a point.
showNum :: Double -> Text
showNum v
  | isNaN v = "nan"
  | abs (v - fromIntegral r) < 1e-9 = T.pack (show r)
  | otherwise = T.pack (show v)
  where
    r = round v :: Integer

evalExpr :: Map Text Double -> Text -> Either Text Value
evalExpr vars src = do
  toks <- tokens (T.unpack src)
  (v@(val, _), rest) <- cond toks
  case rest of
    []
      | isNaN val || isInfinite val -> Left ("G08816: TikZ の計算結果が範囲外です: " <> src)
      | otherwise -> pure v
    _ -> Left ("TikZ の式を読めません: " <> src)
  where
    tokens :: String -> Either Text [Tok]
    tokens = \case
      [] -> pure []
      c : cs
        | isSpace c -> tokens cs
        | isDigit c || (c == '.' && startsDigit cs) ->
            let (n0, rest0) = span (\x -> isDigit x || x == '.') (c : cs)
                (n, rest) = case rest0 of
                  'e' : '-' : d : more | isDigit d -> let (ds, after) = span isDigit (d : more) in (n0 <> "e-" <> ds, after)
                  'e' : '+' : d : more | isDigit d -> let (ds, after) = span isDigit (d : more) in (n0 <> "e" <> ds, after)
                  'e' : d : more | isDigit d -> let (ds, after) = span isDigit (d : more) in (n0 <> "e" <> ds, after)
                  _ -> (n0, rest0)
                (u, rest') = span isAlpha (dropWhile isSpace rest)
                v = read (fixNum n) :: Double
             in case lookup u units of
                  Just k -> (TNum (v * k) True :) <$> tokens rest'
                  Nothing -> (TNum v False :) <$> tokens rest
        | isAlpha c || c == '\\' ->
            let (n, rest) = span (\x -> isAlpha x || isDigit x || x == '_') cs
             in (TId (T.pack (if c == '\\' then n else c : n)) :) <$> tokens rest
        | d0 : d : more <- c : cs, [d0, d] `elem` ["<=", ">=", "==", "!=", "&&", "||"] -> (TOp (T.pack [d0, d]) :) <$> tokens more
        | c `elem` ("+-*/^(){}<>?:,!" :: String) -> (TOp (case c of '{' -> "("; '}' -> ")"; x -> T.singleton x) :) <$> tokens cs
        | otherwise -> Left ("TikZ の式の文字を読めません: " <> T.singleton c)
    startsDigit = \case
      d : _ -> isDigit d
      [] -> False
    fixNum n = (if take 1 n == "." then "0" else "") <> n <> (if take 1 (reverse n) == "." then "0" else "")
    units = [("cm", cm), ("mm", cm / 10), ("pt", 1), ("in", 72.27), ("bp", 72.27 / 72), ("sp", 1 / 65536), ("em", 10), ("ex", 4.3), ("pc", 12)]
    cond ts = do
      (c, rest) <- orE ts
      case rest of
        TOp "?" : r1 -> do
          (a, r2) <- cond r1
          case r2 of
            TOp ":" : r3 -> do
              (b, r4) <- cond r3
              pure (if fst c /= 0 then a else b, r4)
            _ -> Left "TikZ の式の ? に : がありません"
        _ -> pure (c, rest)
    orE ts = andE ts >>= uncurry more
      where
        more acc = \case
          TOp "||" : rest -> andE rest >>= \(v, r') -> more (bool (fst acc /= 0 || fst v /= 0)) r'
          rest -> pure (acc, rest)
    andE ts = cmpE ts >>= uncurry more
      where
        more acc = \case
          TOp "&&" : rest -> cmpE rest >>= \(v, r') -> more (bool (fst acc /= 0 && fst v /= 0)) r'
          rest -> pure (acc, rest)
    cmpE ts = do
      (a, rest) <- expr ts
      case rest of
        TOp o : r1 | Just f <- lookup o cmps -> do
          (b, r2) <- expr r1
          pure (bool (f (fst a) (fst b)), r2)
        _ -> pure (a, rest)
    cmps = [("<", (<)), (">", (>)), ("<=", (<=)), (">=", (>=)), ("==", \a b -> abs (a - b) < 1e-9), ("!=", \a b -> abs (a - b) >= 1e-9)]
    bool b = (if b then 1 else 0, False)
    expr ts = term ts >>= uncurry more
      where
        more acc = \case
          TOp "+" : rest -> term rest >>= \(v, r') -> more (lift2 (+) acc v) r'
          TOp "-" : rest -> term rest >>= \(v, r') -> more (lift2 (-) acc v) r'
          rest -> pure (acc, rest)
    term ts = unary ts >>= uncurry more
      where
        more acc = \case
          TOp "*" : rest -> unary rest >>= \(v, r') -> more (lift2 (*) acc v) r'
          TOp "/" : rest -> unary rest >>= \(v, r') -> more (lift2 (/) acc v) r'
          rest -> pure (acc, rest)
    unary = \case
      TOp "-" : rest -> unary rest >>= \((v, u), r') -> pure ((negate v, u), r')
      TOp "+" : rest -> unary rest
      TOp "!" : rest -> unary rest >>= \((v, _), r') -> pure (bool (v == 0), r')
      ts -> power ts
    power ts = do
      (b, rest) <- postfix ts
      case rest of
        TOp "^" : rest' -> do
          (e, rest'') <- unary rest'
          pure ((powD (fst b) (fst e), snd b), rest'')
        _ -> pure (b, rest)
    powD b e
      | abs (e - fromIntegral (round e :: Integer)) < 1e-12 = b ^^ (round e :: Integer)
      | b > 0 = expD (e * lnD b)
      | b == 0 && e > 0 = 0
      | otherwise = 0 / 0
    postfix ts = do
      (v, rest) <- atom ts
      case rest of
        TId "r" : rest' -> pure ((fst v * 180 / piD, snd v), rest')
        _ -> pure (v, rest)
    atom = \case
      TNum v u : rest -> pure ((v, u), rest)
      TOp "(" : rest -> do
        (v, rest') <- cond rest
        case rest' of
          TOp ")" : rest'' -> pure (v, rest'')
          _ -> Left "TikZ の式の ( と ) が合いません"
      TId "pi" : rest -> pure ((piD, False), rest)
      TId "e" : rest | not (startsCall rest) -> pure ((eD, False), rest)
      TId "true" : rest -> pure ((1, False), rest)
      TId "false" : rest -> pure ((0, False), rest)
      TId f : TOp "(" : rest | Just g <- lookup f funcs -> do
        (args, rest') <- callArgs rest
        v <- g (map fst args)
        pure ((v, f `elem` ["min", "max", "abs", "veclen"] && any snd args), rest')
      TId f : rest | Just g <- lookup f funcs -> do
        ((v, _), rest') <- postfix rest
        r' <- g [v]
        pure ((r', False), rest')
      TId n : rest | Just v <- Map.lookup n vars -> pure ((v, False), rest)
      TId n : _ -> Left ("TikZ の式の名前を知りません: " <> n)
      t : _ -> Left ("TikZ の式を読めません: " <> T.pack (show t))
      [] -> Left "TikZ の式が途中で終わっています"
    startsCall = \case
      TOp "(" : _ -> True
      _ -> False
    callArgs ts = do
      (v, rest) <- cond ts
      case rest of
        TOp "," : r1 -> do
          (vs, r2) <- callArgs r1
          pure (v : vs, r2)
        TOp ")" : r1 -> pure ([v], r1)
        _ -> Left "TikZ の式の関数の引数を読めません"
    one name f = \case
      [a] -> Right (f a)
      _ -> Left ("TikZ の式の " <> name <> " の引数の数が違います")
    two name f = \case
      [a, b] -> Right (f a b)
      _ -> Left ("TikZ の式の " <> name <> " の引数の数が違います")
    funcs :: [(Text, [Double] -> Either Text Double)]
    funcs =
      [ ("sin", one "sin" sinDeg),
        ("cos", one "cos" cosDeg),
        ("tan", one "tan" tanDeg),
        ("cot", one "cot" (\a -> cosDeg a / sinDeg a)),
        ("sec", one "sec" (\a -> 1 / cosDeg a)),
        ("cosec", one "cosec" (\a -> 1 / sinDeg a)),
        ("asin", one "asin" (\a -> asinD a * 180 / piD)),
        ("acos", one "acos" (\a -> acosD a * 180 / piD)),
        ("atan", one "atan" (\a -> atanD a * 180 / piD)),
        ("atan2", two "atan2" (\y x -> atan2D y x * 180 / piD)),
        ("exp", one "exp" expD),
        ("ln", one "ln" lnD),
        ("log10", one "log10" (\a -> lnD a / lnD 10)),
        ("log2", one "log2" (\a -> lnD a / lnD 2)),
        ("sqrt", one "sqrt" sqrtD),
        ("abs", one "abs" abs),
        ("sign", one "sign" signum),
        ("floor", one "floor" (fromIntegral . (floor :: Double -> Integer))),
        ("ceil", one "ceil" (fromIntegral . (ceiling :: Double -> Integer))),
        ("round", one "round" (fromIntegral . (round :: Double -> Integer))),
        ("int", one "int" (fromIntegral . (truncate :: Double -> Integer))),
        ("frac", one "frac" (\a -> a - fromIntegral (truncate a :: Integer))),
        ("deg", one "deg" (\a -> a * 180 / piD)),
        ("rad", one "rad" (\a -> a * piD / 180)),
        ("sinh", one "sinh" (\a -> (expD a - expD (negate a)) / 2)),
        ("cosh", one "cosh" (\a -> (expD a + expD (negate a)) / 2)),
        ("tanh", one "tanh" (\a -> let ea = expD a; ena = expD (negate a) in (ea - ena) / (ea + ena))),
        ("pow", two "pow" powD),
        ("mod", two "mod" (\a b -> a - b * fromIntegral (truncate (a / b) :: Integer))),
        ("Mod", two "Mod" (\a b -> a - b * fromIntegral (floor (a / b) :: Integer))),
        ("veclen", two "veclen" (\a b -> sqrtD (a * a + b * b))),
        ("min", \case [] -> Left "TikZ の式の min に引数がありません"; xs -> Right (minimum xs)),
        ("max", \case [] -> Left "TikZ の式の max に引数がありません"; xs -> Right (maximum xs))
      ]
    lift2 f (a, u) (b, w) = (f a b, u || w)

sinD, cosD :: Double -> Double
sinD = sinDeg
cosD = cosDeg
