{- | The contents of @\\ce{…}@ (root ADR 0806): only the notation whose reading
the order of the characters settles. What mhchem would guess at is an error.
-}
module Golem.Math.Chemistry
  ( Reaction,
    Term (..),
    Operator (..),
    ArrowKind (..),
    Part (..),
    BondKind (..),
    Unreadable (..),
    readReaction,
  )
where

import Data.Bifunctor (first)
import Data.Char (isAsciiLower, isAsciiUpper, isDigit)
import Data.Maybe (isJust, isNothing)
import Data.Text (Text)
import Data.Text qualified as T
import Golem.Math.Token

type Reaction = [Term]

data Term
  = Operator !Operator
  | -- | an arrow, with what is above and below it
    Arrow !ArrowKind !(Maybe Reaction) !(Maybe Reaction)
  | -- | a formula and its coefficient
    Formula !(Maybe Text) [Part]
  deriving stock (Eq, Show)

data Operator = Plus | Minus | Equals
  deriving stock (Eq, Show)

data ArrowKind = ToRight | ToLeft | Both | Equilibrium
  deriving stock (Eq, Show)

data Part
  = -- | letters, their subscript and their superscript
    Symbol !Text !(Maybe Text) !(Maybe Text)
  | -- | the mass number and the atomic number before a symbol
    Nuclide !(Maybe Text) !(Maybe Text)
  | Bracket !Char !(Maybe Text) !(Maybe Text)
  | Bond !BondKind
  | -- | the dot of an addition compound, and the coefficient after it
    Dot !(Maybe Text)
  deriving stock (Eq, Show)

data BondKind = Single | Double | Triple
  deriving stock (Eq, Show)

-- | Why the contents cannot be read, and the characters that cannot be; none for empty contents.
data Unreadable = Unreadable !Text [Placed]
  deriving stock (Eq, Show)

type Reading a = Either Unreadable a

-- | What stands before a term.
data Before = AtStart | AfterOperand | AfterOperator !Placed | AfterArrow

data Where = InFormula | AtArrow
  deriving stock (Eq)

readReaction :: [Placed] -> Reading Reaction
readReaction = reaction InFormula

reaction :: Where -> [Placed] -> Reading Reaction
reaction here toks
  | null (skipSpace toks) = Left (Unreadable "中身がありません" [])
  | otherwise = go AtStart toks
  where
    go before ps = case skipSpace ps of
      [] -> [] <$ operandCame before
      p : rest
        | Just op <- operatorOf p,
          atGap rest ->
            if mayTakeOperator before
              then (Operator op :) <$> go (AfterOperator p) rest
              else Left (Unreadable "演算子は化学式と化学式のあいだに置きます" [p])
      ps'@(p : _)
        | (sign, rest) <- spanChars (`elem` ("<>-=" :: String)) ps',
          any (`elem` ("<>" :: String)) (charsOf sign) -> do
            operandCame before
            if here == AtArrow
              then Left (Unreadable "矢印の上と下には矢印を書けません" sign)
              else do
                (term, rest') <- arrow sign rest
                (term :) <$> go AfterArrow rest'
        | Just name <- loneArrow ps' -> Left (Unreadable ("一字の " <> T.pack (if plTok p == TSup then "^" else "v") <> " は読めません。矢印は \\ce の外に " <> name <> " と書きます") [p])
        | AfterOperand <- before -> Left (Unreadable "化学式と化学式のあいだには、演算子か矢印が要ります" [p])
        | otherwise -> do
            (term, rest) <- formula ps'
            (term :) <$> go AfterOperand rest
    -- mhchem's arrows for a precipitate and a gas
    loneArrow = \case
      p : rest | atGap rest -> case plTok p of
        TChar 'v' -> Just "\\downarrow"
        TSup -> Just "\\uparrow"
        _ -> Nothing
      _ -> Nothing
    operandCame = \case
      AfterOperator p -> Left (Unreadable "演算子の後に化学式がありません" [p])
      _ -> Right ()
    mayTakeOperator = \case
      AfterOperand -> True
      AtStart -> here == AtArrow
      _ -> False

arrow :: [Placed] -> [Placed] -> Reading (Term, [Placed])
arrow sign rest = case lookup (charsOf sign) kinds of
  Nothing -> Left (Unreadable "使える矢印は ->、<-、<->、<=> です" sign)
  Just kind -> do
    (above, r1) <- label kind rest
    (below, r2) <- maybe (pure (Nothing, r1)) (const (label kind r1)) above
    if atGap r2 then Right (Arrow kind above below, r2) else Left (Unreadable spaces (take 1 r2))
  where
    kinds = [("->", ToRight), ("<-", ToLeft), ("<->", Both), ("<=>", Equilibrium)]
    label kind = \case
      open@(Placed (TChar '[') _) : r
        | kind == Equilibrium -> Left (Unreadable "<=> の上と下には字を書けません" [open])
        | otherwise -> case bracketed (0 :: Int) r of
            Nothing -> Left (Unreadable "矢印の [ に対応する ] がありません" [open])
            Just (inside, close, after)
              | null (skipSpace inside) -> Left (Unreadable "矢印の [ ] に中身がありません" [open, close])
              | otherwise -> do
                  terms <- reaction AtArrow inside
                  pure (Just terms, after)
      r -> pure (Nothing, r)
    bracketed depth = \case
      [] -> Nothing
      p@(Placed (TChar ']') _) : r
        | depth == 0 -> Just ([], p, r)
        | otherwise -> consTo p <$> bracketed (depth - 1) r
      p@(Placed (TChar '[') _) : r -> consTo p <$> bracketed (depth + 1) r
      p : r -> consTo p <$> bracketed depth r
    consTo p (a, close, r) = (p : a, close, r)

-- | A formula: its coefficient, then its parts up to the end of the word.
formula :: [Placed] -> Reading (Term, [Placed])
formula toks = do
  (coefficient, rest) <- coefficientOf toks
  (parts, after) <- segment (0 :: Int) rest
  pure (Formula coefficient parts, after)

-- | A coefficient and the space after it. A formula has to follow it.
coefficientOf :: [Placed] -> Reading (Maybe Text, [Placed])
coefficientOf toks = case number toks of
  ([], _) -> Right (Nothing, toks)
  (ps, rest)
    | noFormula (skipSpace rest) -> Left (Unreadable "係数の後に化学式がありません" ps)
    | otherwise -> Right (Just (T.pack (charsOf ps)), skipSpace rest)
  where
    noFormula = \case
      [] -> True
      ps@(p : r) -> (isJust (operatorOf p) && atGap r) || isChar '*' p || isArrow ps
    isArrow ps = any (`elem` ("<>" :: String)) (charsOf (fst (spanChars (`elem` ("<>-=" :: String)) ps)))

-- | A whole number, a decimal or a fraction.
number :: [Placed] -> ([Placed], [Placed])
number toks = case spanChars isDigit toks of
  ([], _) -> ([], toks)
  (whole, p : r)
    | isChar '.' p || isChar '/' p,
      (more@(_ : _), rest) <- spanChars isDigit r ->
        (whole <> (p : more), rest)
  split -> split

{- | The parts from the start of a word, or from after a dot. @depth@ is the
number of open square brackets, in which a space does not end the word.
-}
segment :: Int -> [Placed] -> Reading ([Part], [Placed])
segment depth0 toks = do
  (nuclide, rest) <- nuclideOf toks
  case spanChars isAsciiLower rest of
    (letters@(_ : _), after) -> do
      (up, after') <- lowerCharge after
      if (isJust up || not (null nuclide)) && atGap after'
        then (\(more, end) -> (nuclide <> (Symbol (textOf letters) Nothing up : more), end)) <$> partsAfter depth0 True after'
        else Left (variable letters)
    _ -> do
      (more, end) <- first' nuclide rest
      pure (nuclide <> more, end)
  where
    first' nuclide rest = case rest of
      p : _
        | isUpper p || (null nuclide && any (`isChar` p) ("()[]" :: String)) -> partsAfter depth0 False rest
        | not (null nuclide) -> Left (Unreadable "質量数と原子番号の後には元素記号が要ります" [p])
        | otherwise -> Left (unexpected p)
      [] -> case toks of
        p : _ -> Left (Unreadable "質量数と原子番号の後には元素記号が要ります" [p])
        [] -> Left (Unreadable "中身がありません" [])
    lowerCharge ps = case ps of
      p : r
        | Just sign <- signOf p, atGap r -> Right (Just sign, r)
      Placed TSup _ : _ -> do
        (up, r) <- superscript ps
        pure (Just up, r)
      _ -> Right (Nothing, ps)

-- | The mass number and the atomic number at the start of a word, or after @{}@.
nuclideOf :: [Placed] -> Reading ([Part], [Placed])
nuclideOf = \case
  Placed TBegin _ : Placed TEnd _ : rest@(Placed t _ : _) | t `elem` [TSup, TSub] -> prescripts rest
  rest@(Placed t _ : _) | t `elem` [TSup, TSub] -> prescripts rest
  rest -> Right ([], rest)
  where
    prescripts = go Nothing Nothing
    go mass atomic = \case
      p@(Placed TSup _) : r | Nothing <- mass -> value p r >>= \(v, r') -> go (Just v) atomic r'
      p@(Placed TSub _) : r | Nothing <- atomic -> value p r >>= \(v, r') -> go mass (Just v) r'
      r -> Right ([Nuclide mass atomic], r)
    value p r = case r of
      Placed TBegin _ : inside
        | (ps, Placed TEnd _ : after) <- break ((== TEnd) . plTok) inside,
          isNumber (charsOf ps) (length ps) ->
            Right (textOf ps, after)
      _
        | (ps@(_ : _), after) <- spanChars isDigit r -> Right (textOf ps, after)
        | otherwise -> Left (Unreadable "質量数と原子番号は、数字か、^{…} と _{…} の中の符号付きの数字で書きます" (p : take 1 r))
    isNumber s n = length s == n && not (null (dropSign s)) && all isDigit (dropSign s)
    dropSign = \case
      c : cs | c `elem` ("+-" :: String) -> cs
      cs -> cs

-- | The parts after the start of a word. @joined@: a symbol or a closing bracket is just before.
partsAfter :: Int -> Bool -> [Placed] -> Reading ([Part], [Placed])
partsAfter depth joined toks = case toks of
  [] -> Right ([], [])
  p : rest
    | isUpper p ->
        let (small, r) = spanChars isAsciiLower rest
         in scripted' (Symbol (textOf (p : small))) depth r
    | isChar '(' p,
      (phase@(_ : _), close : r) <- spanChars isAsciiLower rest,
      isChar ')' close ->
        ([Bracket '(' Nothing Nothing, Symbol (textOf phase) Nothing Nothing] <>) `onParts` scripted' (Bracket ')') depth r
    | isChar '(' p -> (Bracket '(' Nothing Nothing :) `onParts` partsAfter depth False rest
    | isChar '[' p -> (Bracket '[' Nothing Nothing :) `onParts` partsAfter (depth + 1) False rest
    | isChar ')' p -> scripted' (Bracket ')') depth rest
    | isChar ']' p -> scripted' (Bracket ']') (max 0 (depth - 1)) rest
    | Placed TSpace _ <- p -> case skipSpace rest of
        star : r | isChar '*' star -> dot star r
        _ | depth > 0 -> Left (Unreadable "化学式の [ ] の中に空白は書けません" [p])
        _ -> Right ([], toks)
    | isChar '*' p -> dot p rest
    | Just kind <- bondOf p, joined, bondsTo rest -> (Bond kind :) `onParts` afterBond rest
    | Placed TBegin _ <- p,
      Placed TEnd _ : Placed t _ : _ <- rest,
      t `elem` [TSup, TSub] ->
        segment depth toks
    | otherwise -> Left (unexpected' p rest)
  where
    onParts f = fmap (first f)
    scripted' make depth' r = do
      (sub, up, r') <- scriptsOf r
      (make sub up :) `onParts` partsAfter depth' True r'
    dot star r
      | joined = do
          (coefficient, r') <- coefficientOf (skipSpace r)
          if null r' then Left (Unreadable "中黒の後に化学式がありません" [star]) else (Dot coefficient :) `onParts` segment depth r'
      | otherwise = Left (Unreadable "中黒の前に化学式がありません" [star])
    afterBond r = case r of
      Placed TBegin _ : _ -> segment depth r
      _ -> partsAfter depth False r
    bondsTo = \case
      p : _ | isUpper p || isChar '(' p || isChar '[' p -> True
      Placed TBegin _ : Placed TEnd _ : _ -> True
      _ -> False
    unexpected' p rest
      | (sign, _) <- spanChars (`elem` ("<>-=" :: String)) toks,
        any (`elem` ("<>" :: String)) (charsOf sign) =
          Unreadable spaces sign
      | Placed TSup _ <- p = case spanChars isDigit rest of
          (ds@(_ : _), _) -> midMass p ds
          _ -> unexpected p
      | isLower p = variable (fst (spanChars isAsciiLower toks))
      | isJust (bondOf p) = Unreadable "結合の前後には元素記号か括弧が要ります。演算子なら前後に空白を置きます" [p]
      | otherwise = unexpected p

-- | The subscript and the superscript after a symbol or a closing bracket.
scriptsOf :: [Placed] -> Reading (Maybe Text, Maybe Text, [Placed])
scriptsOf toks0 = case spanChars isDigit toks0 of
  (ds@(_ : _), rest) -> go (Just (textOf ds)) Nothing rest
  _ -> go Nothing Nothing toks0
  where
    go sub up toks = case toks of
      p@(Placed TSub _) : rest
        | Nothing <- sub -> do
            (v, r) <- subscript p rest
            go (Just v) up r
        | otherwise -> Left (Unreadable "下付きが二つあります" [p])
      p@(Placed TSup _) : rest
        | Nothing <- up -> do
            (v, r) <- superscript toks
            case (rest, sub, spanChars isDigit r) of
              -- the digits after a superscript in braces are a subscript
              (Placed TBegin _ : _, Nothing, (ds@(_ : _), r')) -> go (Just (textOf ds)) (Just v) r'
              _ -> go sub (Just v) r
        | otherwise -> Left (Unreadable "上付きが二つあります" [p])
      p : rest
        | Just sign <- signOf p,
          chargeEnds rest ->
            if isNothing up then Right (sub, Just sign, rest) else Left (Unreadable "上付きが二つあります" [p])
      _ -> Right (sub, up, toks)
    chargeEnds = \case
      [] -> True
      p : r
        | Placed TSpace _ <- p -> case r of
            star : _ -> not (isChar '*' star)
            [] -> True
        | otherwise -> isChar ')' p || isChar ']' p
    subscript p r = case r of
      Placed TBegin _ : _ -> braced "0123456789+-" "_{…} の中に書けるのは、数字、+、- です" r
      _
        | (ds@(_ : _), after) <- spanChars isDigit r -> Right (textOf ds, after)
        | (vs@(_ : _), _) <- spanChars isAsciiLower r -> Left (variable vs)
        | otherwise -> Left (Unreadable "下付きの数字がありません" [p])

-- | The superscript of a symbol or a closing bracket, from its @^@.
superscript :: [Placed] -> Reading (Text, [Placed])
superscript = \case
  Placed TSup _ : r@(Placed TBegin _ : _) -> braced "0123456789+-IVX" "^{…} の中に書けるのは、数字、+、-、ローマ数字の I、V、X です" r
  p : r -> case spanChars isDigit r of
    (ds, s : after) | Just sign <- signOf s -> Right (textOf ds <> sign, after)
    (ds@(_ : _), _) -> Left (midMass p ds)
    ([], _)
      | (vs@(_ : _), _) <- spanChars isAsciiLower r -> Left (variable vs)
      | otherwise -> Left (Unreadable "上付きには、2- のような電荷か ^{…} を書きます" [p])
  [] -> Left (Unreadable "上付きがありません" [])

braced :: String -> Text -> [Placed] -> Reading (Text, [Placed])
braced allowed reason toks = case toks of
  open : r -> case break ((== TEnd) . plTok) r of
    (ps, close : after)
      | null ps -> Left (Unreadable reason [open, close])
      | bad : _ <- filter (not . ok) ps -> Left (Unreadable reason [bad])
      | otherwise -> Right (textOf ps, after)
    _ -> Left (Unreadable reason [open])
  [] -> Left (Unreadable reason [])
  where
    ok = \case
      Placed (TChar c) _ -> c `elem` allowed
      _ -> False

variable :: [Placed] -> Unreadable
variable = Unreadable "この小文字は変数か元素記号か決まりません。変数は \\ce の外に書きます（n\\,\\ce{H2O}、\\ce{NO}_x）"

midMass :: Placed -> [Placed] -> Unreadable
midMass p ds = Unreadable "語の途中の数字だけの上付きは読めません。次の字の質量数は {}^3H、前の字の上付きは ^{3} と書きます" (p : ds)

-- | Why a token cannot stand where a part of a formula begins.
unexpected :: Placed -> Unreadable
unexpected p = Unreadable reason [p]
  where
    reason = case plTok p of
      TCs _ -> "\\ce の中に命令は書けません。\\ce の外に書きます"
      TBegin -> "\\ce の中に書ける波括弧は、^{…}、_{…}、{}^{…} です"
      TSup -> "上付きの前に元素記号か閉じ括弧が要ります"
      TSub -> "下付きの前に元素記号か閉じ括弧が要ります"
      TChar c
        | c == '+' -> spaces
        | c `elem` ("<>" :: String) -> spaces
        | c `elem` ("-=#" :: String) -> "結合の前後には元素記号か括弧が要ります。演算子なら前後に空白を置きます"
        | c == '.' -> "中黒は * で書きます"
        | c == '*' -> "中黒の前に化学式がありません"
        | c == '$' -> "\\ce の中に $…$ は書けません。\\ce の外に書きます"
        | isDigit c -> "この数字は係数でも下付きでもありません。数字の前に元素記号か閉じ括弧が要ります"
        | otherwise -> "\\ce の中に書けない字です: " <> T.singleton c
      _ -> "\\ce の中に書けない記号です"

spaces :: Text
spaces = "演算子と矢印は、前後に空白を置きます"

operatorOf :: Placed -> Maybe Operator
operatorOf p = case plTok p of
  TChar '+' -> Just Plus
  TChar '-' -> Just Minus
  TChar '=' -> Just Equals
  _ -> Nothing

bondOf :: Placed -> Maybe BondKind
bondOf p = case plTok p of
  TChar '-' -> Just Single
  TChar '=' -> Just Double
  TChar '#' -> Just Triple
  _ -> Nothing

signOf :: Placed -> Maybe Text
signOf p = case plTok p of
  TChar c | c `elem` ("+-" :: String) -> Just (T.singleton c)
  _ -> Nothing

-- | Whether the word ends here.
atGap :: [Placed] -> Bool
atGap = \case
  p : _ -> plTok p == TSpace
  [] -> True

skipSpace :: [Placed] -> [Placed]
skipSpace = dropWhile ((== TSpace) . plTok)

isChar :: Char -> Placed -> Bool
isChar c p = plTok p == TChar c

isUpper, isLower :: Placed -> Bool
isUpper p = any isAsciiUpper (charsOf [p])
isLower p = any isAsciiLower (charsOf [p])

spanChars :: (Char -> Bool) -> [Placed] -> ([Placed], [Placed])
spanChars ok = span (any ok . charsOf . pure)

charsOf :: [Placed] -> String
charsOf ps = [c | Placed (TChar c) _ <- ps]

textOf :: [Placed] -> Text
textOf = T.pack . charsOf
