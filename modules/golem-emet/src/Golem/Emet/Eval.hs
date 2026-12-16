{- | The evaluator of .emet (docs/adr/0160): strict, but the bindings of a
@where@ are evaluated when first used, once. It is an abstract machine
whose continuation is an explicit stack, so that the depth of calls does
not depend on the stack of the runtime: a call in a tail position
replaces the frame of its caller, and only the others count towards the
limit of depth (E04101). Every reduction counts towards the limit of
steps (E04100), and so does the length of every string or list a
built-in operation makes. That length is found, as an Integer, before
the value is made, and a value longer than the steps left is not made
(docs/adr/0223); the steps are an Int64 on every target. Both limits are
counted by the meaning of the program alone, so where evaluation stops
does not depend on the machine.

The operators of the three predicates of the checker (numbers, types that
compare, types that join) are called through a table of their
implementations by the type of the operand ('instancesOf'), as a type
class passes its dictionary: a type class would add the instances of the
users to the table.

@File.read@ (docs/adr/0161) calls the handler the driver gives, which
returns the text it read when the project was loaded: the evaluator
touches no file system, and the same path gives the same text in every
call.
-}
module Golem.Emet.Eval
  ( Result (..),
    Globals,
    Handlers (..),
    BookSettings (..),
    defaultBookSettings,
    noHandlers,
    evalCall,
    evalCallCounted,
    evalCallLimited,
    evalCallWarned,
    Calls (..),
    evalCallFiltered,
    evalExpressionLimited,
    evalCallBundled,
    HostValue (..),
    stepLimit,
    depthLimit,
  )
where

import Control.Monad.ST (ST, runST)
import Data.Int (Int64)
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Maybe (fromMaybe)
import Data.STRef (STRef, modifySTRef', newSTRef, readSTRef, writeSTRef)
import Data.Text (Text)
import Data.Text qualified as T
import Golem.Emet.Core
import Golem.Emet.Host (HostReference)
import Golem.Emet.Prim (PrimStop (..), PrimValue (..), runPrim)
import Golem.Emet.Syntax (BinOp (..), Loc (..), Name, binOpText)
import Golem.Emet.Types (CompatibleName (..))
import Golem.Eval.Expr (binaryAt)
import Golem.Eval.Expr qualified as E
import Golem.Eval.Functions (CommandArg (..))
import Golem.Eval.Value (NumType (..), Value (..), kentenConstructor, legacyKentenShape, mkNumber, numberOf)
import Golem.Syntax

{- | A value that a call returns or takes: a value of the expression
context, a character, a constructor and its fields, a list or a tuple. A
function cannot be passed in or out.
-}
data Result
  = RPrim !Value
  | RChar !Char
  | RCon !Text ![Result]
  | RList ![Result]
  | RTuple ![Result]
  | -- | a function, which cannot leave the evaluator
    RFun
  deriving stock (Eq, Show)

type Globals = Map GKey Global

{- | The most steps of one call from .gm (docs/adr/0160): about three times
the largest work measured, a tail recursion of ten million calls.
-}
stepLimit :: Int64
stepLimit = 100000000

-- | The most frames of calls that are not tail calls.
depthLimit :: Int
depthLimit = 10000

{- | Values accepted and returned by the driver dispatch. The opaque
alternative is distinct from every constructor Emet can build.
-}
data HostValue
  = HostData !Result
  | HostOpaque !HostReference
  | HostConstructor !Text ![HostValue]
  | HostList ![HostValue]

data V s
  = VP !Value
  | VOpaque !HostReference
  | VCh !Char
  | VC !Text ![V s]
  | VL ![V s]
  | VT ![V s]
  | VF !(Fn s) ![V s]

data Fn s
  = FnClo !(Clo s)
  | FnPrim !Text !Int
  | -- | a constructor, its arity, and the construction position of the node of the IR it makes (root ADR 0609)
    FnCon !Text !Int !(Maybe SrcSpan)

compatibleName :: CompatibleName -> V s -> Maybe (V s, Int64)
compatibleName name value = case (name, value) of
  (StyleSymbol, VP (VSymbol _)) -> Just (value, 0)
  (StyleSymbol, VP (VString text)) -> Just (VP (VSymbol text), 1)
  (KentenShape, VC tag []) -> (value, 0) <$ kentenConstructor tag
  (KentenShape, VP (VString text)) -> do
    shape <- legacyKentenShape text
    pure (VC (T.pack (show shape)) [], 1)
  (OptionalName _, VC "Nothing" []) -> Just (value, 0)
  (OptionalName inner, VC "Just" [item]) -> do
    (new, cost) <- compatibleName inner item
    pure (VC "Just" [new], cost)
  _ -> Nothing

-- | A function: its name, the path of its module, the line of its declaration and its place (root ADR 0609).
data FunMeta = FunMeta !Name !FilePath !Int !Loc

data Clo s = Clo
  { cloMeta :: !FunMeta,
    cloArity :: !Int,
    cloEqs :: ![CEq],
    cloWhere :: ![CBind],
    -- | the bindings of the where it belongs to, which see each other
    cloEnv :: Env s
  }

type Env s = Map Name (Slot s)

data Slot s = SV !(V s) | SC !(STRef s (Cell s))

-- | A binding of where: not evaluated (with the function it belongs to), being evaluated, or its value.
data Cell s = Pending !FunMeta !(Env s) !CBind | Busy | Done !(V s)

-- | What is left to choose: equations (or alternatives) against values.
data Sel s = Sel !(Env s) ![CEq] ![V s]

data Ctl s = Eval !(Env s) !CExpr | Ret !(V s) | Fail !Diagnostic | Choose !(Sel s)

data Frame s
  = KArgs !Loc !(Env s) ![V s] ![CExpr]
  | KBinL !Loc !BinOp !(Env s) !CExpr
  | KBinR !Loc !BinOp !(V s)
  | KAndOr !BinOp !(Env s) !CExpr
  | KNeg !Loc
  | KCompatibleName !CompatibleName
  | KCase !(Env s) ![CAlt]
  | KTern !(Env s) !CExpr !CExpr
  | KList !(Env s) ![V s] ![CExpr]
  | KTuple !(Env s) ![V s] ![CExpr]
  | KCall !FunMeta
  | -- | a binding of where being evaluated, and the function it belongs to
    KUpdate !Name !FunMeta !(STRef s (Cell s))
  | KMore !Loc ![V s]
  | -- | a guard's condition: its body, the guards after it, and the rest of the choice
    KGuard !(Env s) !CExpr ![(Maybe CExpr, CExpr)] !(Sel s)

-- | What applying a function does: the next control and stack, the steps and the change of depth.
data Step s = Step !(Ctl s) ![Frame s] !Int64 !Int

{- | The handlers of the requirements (docs/adr/0161), which the driver
gives: @file@ returns the text of a file by its path from the root, read
when the project was loaded, or Nothing for a path it was not given.
@node@ gives the span of a node that came in by its index, for
@Inline.spanOf@ and @Block.spanOf@, and @caller@ the place that called
the function when it is not the span of the call: the value of @filter@
of the item of [[filters]] for a filter (root ADR 0609). @settings@ are
the settings of the book the requirement @setting@ reads (root ADR 0614).
-}
data Handlers = Handlers
  { handleFile :: Text -> Maybe Text,
    handleNode :: Integer -> Maybe SrcSpan,
    handleCaller :: Maybe SrcSpan,
    handleSettings :: !BookSettings
  }

{- | The settings of the book that @Setting.writingMode@ and
@Setting.verticalNumbers@ read (root ADR 0614): the values of
@writing-mode@ and @vertical-numbers@ as the context of a plugin has them
(docs/adr/0121), @horizontal@ and @kanji-digits@ for instance.
-}
data BookSettings = BookSettings
  { bookWritingMode :: !Text,
    bookVerticalNumbers :: !Text
  }
  deriving stock (Eq, Show)

-- | The built-in default of the settings: horizontal writing and kanji (root ADR 0614).
defaultBookSettings :: BookSettings
defaultBookSettings = BookSettings "horizontal" "kanji"

{- | The constructor of @Golem.Setting@ of a value of a setting: its words
between @-@, each with its head in upper case, joined (@kanji-digits@ is
@KanjiDigits@, root ADR 0614).
-}
settingConstructor :: Text -> Text
settingConstructor = T.concat . map (\w -> T.toUpper (T.take 1 w) <> T.drop 1 w) . T.splitOn "-"

{- | No file: every File.read is E05104; no node came in; the settings are
the built-in default, as in the REPL (root ADR 0614).
-}
noHandlers :: Handlers
noHandlers = Handlers (const Nothing) (const Nothing) Nothing defaultBookSettings

{- | Calls a top-level function with arguments. @at@ is the span of the
call in .gm, where the limits and the cycles of bindings are reported;
other errors point into the .emet, whose file ids @files@ gives. Nothing
comes out of a call that fails.
-}
evalCall :: Handlers -> Globals -> Map FilePath FileId -> SrcSpan -> GKey -> [Result] -> Either Diagnostic Result
evalCall hs globals files at key args = fst (evalCallCounted hs globals files at key args)

-- | 'evalCall' with the steps the call took, to measure the work of functions against 'stepLimit'.
evalCallCounted :: Handlers -> Globals -> Map FilePath FileId -> SrcSpan -> GKey -> [Result] -> (Either Diagnostic Result, Int64)
evalCallCounted = evalCallLimited stepLimit

{- | 'evalCallCounted' with another limit of steps: that of a filter grows
with the document (docs/adr/0162).
-}
evalCallLimited :: Int64 -> Handlers -> Globals -> Map FilePath FileId -> SrcSpan -> GKey -> [Result] -> (Either Diagnostic Result, Int64)
evalCallLimited limit hs globals files at key args =
  let (result, used, _) = evalCallWarned limit hs globals files at key args
   in (result, used)

{- | 'evalCallLimited' with the warnings the call gave, in order: those of
the built-in functions that warn (root ADR 0602), at the call.
-}
evalCallWarned :: Int64 -> Handlers -> Globals -> Map FilePath FileId -> SrcSpan -> GKey -> [Result] -> (Either Diagnostic Result, Int64, [Diagnostic])
evalCallWarned limit hs globals files at key args =
  evaluateEntry limit hs globals files at key (Left args)

{- | The calls of the inline commands of a filter with @Inline.call@
(root ADR 0608), which the driver handles: its state, and the call given
the steps left, the range to report at, the name and the arguments,
which gives the inlines as a value of .emet, the diagnostics, the steps
it took and the next state.
-}
data Calls st = Calls st (Int64 -> SrcSpan -> Text -> [CommandArg] -> st -> (Result, [Diagnostic], Int64, st))

-- | 'evalCallWarned' with the handler of the requirement @command@ (root ADR 0608), and its state after the call.
evalCallFiltered :: Int64 -> Handlers -> Globals -> Map FilePath FileId -> SrcSpan -> GKey -> [Result] -> Calls st -> (Either Diagnostic Result, Int64, [Diagnostic], st)
evalCallFiltered limit hs globals files at key args (Calls initial run) = runST $ do
  ref <- newSTRef initial
  let call remaining sp name cargs = do
        st <- readSTRef ref
        let (r, ds, cost, st') = run remaining sp name cargs st
        writeSTRef ref st'
        pure (r, ds, cost)
  warnings <- newSTRef []
  (result, used) <- evaluateWith warnings (\_ _ _ -> pure Nothing) (Just call) limit hs globals files at key (Left (map fromResult args))
  given <- readSTRef warnings
  final <- readSTRef ref
  pure (result, used, reverse given, final)

-- | A checked REPL expression starts before its first reduction, with no implicit call.
evalExpressionLimited :: Int64 -> Globals -> Map FilePath FileId -> SrcSpan -> GKey -> CExpr -> Either Diagnostic Result
evalExpressionLimited limit globals files at key expr =
  let (result, _, _) = evaluateEntry limit noHandlers globals files at key (Right expr) in result

evaluateEntry :: Int64 -> Handlers -> Globals -> Map FilePath FileId -> SrcSpan -> GKey -> Either [Result] CExpr -> (Either Diagnostic Result, Int64, [Diagnostic])
evaluateEntry limit hs globals files at key entry = runST $ do
  warnings <- newSTRef []
  (result, used) <- evaluateWith warnings (\_ _ _ -> pure Nothing) Nothing limit hs globals files at key (either (Left . map fromResult) Right entry)
  given <- readSTRef warnings
  pure (result, used, reverse given)

{- | Run one private command with a driver-supplied state. The command
wrapper validates the result before committing the returned state.
-}
evalCallBundled ::
  Int64 ->
  Globals ->
  SrcSpan ->
  GKey ->
  [HostValue] ->
  (Int64 -> Text -> [HostValue] -> state -> Maybe (Either Diagnostic HostValue, Int64, state)) ->
  state ->
  (Either Diagnostic Result, state, Int64)
evalCallBundled limit globals at key args dispatch initial = runST $ do
  ref <- newSTRef initial
  let handle remaining name values = do
        st <- readSTRef ref
        case dispatch remaining name values st of
          Nothing -> pure Nothing
          Just (result, used, st') -> writeSTRef ref st' >> pure (Just (result, used))
  warnings <- newSTRef []
  (result, used) <- evaluateWith warnings handle Nothing (max 0 (min stepLimit limit)) noHandlers globals Map.empty at key (Left (map fromHostValue args))
  final <- readSTRef ref
  pure (result, final, used)

evaluateWith ::
  forall s.
  STRef s [Diagnostic] ->
  (Int64 -> Text -> [HostValue] -> ST s (Maybe (Either Diagnostic HostValue, Int64))) ->
  Maybe (Int64 -> SrcSpan -> Text -> [CommandArg] -> ST s (Result, [Diagnostic], Int64)) ->
  Int64 ->
  Handlers ->
  Globals ->
  Map FilePath FileId ->
  SrcSpan ->
  GKey ->
  Either [V s] CExpr ->
  ST s (Either Diagnostic Result, Int64)
evaluateWith warnings dispatch commandCall limit hs globals files at key entry = do
  (result, used) <- case entry of
    Right expr -> loop (Eval Map.empty expr) [] 0 0
    Left args -> case Map.lookup key globals of
      Nothing -> pure (Left (diagnostic "E02100" Error at ("未定義の関数 " <> snd key <> " です")), 0)
      Just g -> do
        Step c k n d <- apply 0 (Loc 0 0) (globalValue g) args []
        loop c k n d
  pure (toResult <$> result, used)
  where
    stop steps d = pure (Left d, steps)

    spanAt :: FilePath -> Loc -> SrcSpan
    spanAt path (Loc s e) = mkSpan (Map.findWithDefault (spanFile at) path files) s (max s e)

    loop :: Ctl s -> [Frame s] -> Int64 -> Int -> ST s (Either Diagnostic (V s), Int64)
    loop ctl k !steps !depth
      | steps > limit = stop (limit + 1) (overLimit k)
      | depth > depthLimit = stop steps (inEmet k (diagnostic "E04101" Error at ("末尾でない呼び出しの深さが上限（" <> T.pack (show depthLimit) <> "）を超えました: " <> current k)))
      | otherwise = case ctl of
          Eval env e -> evalE env e k steps depth
          Ret v -> ret v k steps depth
          Fail d -> stop steps d
          Choose sel -> select sel k steps depth

    -- E04100, whether a reduction or the size of a value is over the limit (S6)
    overLimit k = inEmet k (diagnostic "E04100" Error at ("関数の評価の手数が上限（" <> T.pack (show limit) <> " 手）を超えました: " <> current k))

    {- a limit or a cycle in the .emet (root ADR 0609): at the innermost
    frame of the stack with a place, or the declaration of the function
    being evaluated without one, and the caller as the related position -}
    inEmet k d =
      let here = case innermost k of
            Just sp -> sp
            Nothing -> declaration k
       in d {diagSpan = here, diagRelated = diagRelated d <> [(fromMaybe at (handleCaller hs), "呼び出しの元")]}

    -- the place of the declaration of the function being evaluated
    declaration k = case [m | m <- map metaOf k, Just _ <- [m]] of
      Just (FunMeta _ p _ l) : _ | Map.member p files -> spanAt p l
      _ -> case Map.lookup key globals of
        Just (GFun f) | Map.member (cfPath f) files -> spanAt (cfPath f) (cfLoc f)
        _ -> at

    -- the function a frame belongs to: a call, or a binding of where being evaluated
    metaOf = \case
      KCall m -> Just m
      KUpdate _ m _ -> Just m
      _ -> Nothing

    -- the place of a frame of the stack
    placeOf = \case
      KArgs l _ _ _ -> Just l
      KBinL l _ _ _ -> Just l
      KBinR l _ _ -> Just l
      KNeg l -> Just l
      KMore l _ -> Just l
      _ -> Nothing

    {- the innermost frame with a place in a .emet of the project, each frame
    in the module of the function it belongs to: the nearest call or binding
    at it or below it, or the function called first -}
    innermost k =
      case [spanAt p l | (i, fr) <- zip [0 :: Int ..] k, let p = ownerPath (drop i k), Map.member p files, Just l <- [placeOf fr]] of
        sp : _ -> Just sp
        [] -> Nothing

    ownerPath ks = case [p | Just (FunMeta _ p _ _) <- map metaOf ks] of
      p : _ -> p
      [] -> fst key

    -- the construction position of a node of the IR made at a place (root ADR 0609)
    madeAt k l
      | Map.member (pathOf k) files = Just (spanAt (pathOf k) l)
      | otherwise = innermost k

    madeMark = \case
      Just sp -> [VC "$made" (spanFields sp)]
      Nothing -> []

    {- the steps left before one more step: a value longer than this is not
    made (docs/adr/0223), and the steps of the call are then limit + 1 (S5) -}
    roomAt :: Int64 -> Integer
    roomAt steps = toInteger limit - toInteger steps - 1

    current k = case [m | KCall m <- k] of
      m : _ -> metaText m
      [] -> snd key

    metaText (FunMeta n p l _) = n <> "（" <> T.pack p <> ":" <> T.pack (show l) <> "）"

    -- an error of an operation, at its place in the .emet
    fault k l d = Fail (d {diagSpan = spanAt (pathOf k) l})

    pathOf k = case [p | KCall (FunMeta _ p _ _) <- k] of
      p : _ -> p
      [] -> fst key

    evalE env e k steps depth = case e of
      CLit (LValue v) -> loop (Ret (VP v)) k steps depth
      CCompatibleName name nameExpr -> loop (Eval env nameExpr) (KCompatibleName name : k) steps depth
      CLit (LChar c) -> loop (Ret (VCh c)) k steps depth
      CLocal n -> case Map.lookup n env of
        Just (SV v) -> loop (Ret v) k steps depth
        Just (SC ref) -> force n ref k steps depth
        Nothing -> stop steps (diagnostic "E02100" Error at ("未定義の名前 " <> n <> " です"))
      CGlobal l g -> case Map.lookup g globals of
        -- a function of no arguments is called where it is named
        Just gl@(GFun f) | cfArity f == 0 -> do
          Step c k' n d <- apply steps l (globalValue gl) [] k
          loop c k' (steps + n) (depth + d)
        -- and so is a primitive of none: Setting.writingMode (root ADR 0614)
        Just gl@(GPrim _ 0) -> do
          Step c k' n d <- apply steps l (globalValue gl) [] k
          loop c k' (steps + n) (depth + d)
        Just gl -> loop (Ret (globalValue gl)) k steps depth
        Nothing -> stop steps (diagnostic "E02100" Error at ("未定義の関数 " <> snd g <> " です"))
      CConV c 0 made -> loop (Ret (VC c (madeMark (made >>= madeAt k)))) k steps depth
      CConV c n made -> loop (Ret (VF (FnCon c n (made >>= madeAt k)) [])) k steps depth
      CList [] -> loop (Ret (VL [])) k steps depth
      CList (x : xs) -> loop (Eval env x) (KList env [] xs : k) steps depth
      CTuple [] -> loop (Ret (VT [])) k steps depth
      CTuple (x : xs) -> loop (Eval env x) (KTuple env [] xs : k) steps depth
      CApp l f as -> loop (Eval env f) (KArgs l env [] as : k) steps depth
      CBin l op a b -> case op of
        OpAnd -> loop (Eval env a) (KAndOr op env b : k) steps depth
        OpOr -> loop (Eval env a) (KAndOr op env b : k) steps depth
        _ -> loop (Eval env a) (KBinL l op env b : k) steps depth
      CNeg l x -> loop (Eval env x) (KNeg l : k) steps depth
      CCase s alts -> loop (Eval env s) (KCase env alts : k) steps depth
      CTern c a b -> loop (Eval env c) (KTern env a b : k) steps depth

    -- a binding of where: its value, or its evaluation now
    force n ref k steps depth =
      readSTRef ref >>= \case
        Done v -> loop (Ret v) k steps depth
        -- a binding that needs its own value never ends
        Busy ->
          let chain = reverse (n : takeUntil ref k)
              owner = case [m | KUpdate _ m r <- k, r == ref] of
                FunMeta f p l _ : _ -> "（" <> f <> "、" <> T.pack p <> ":" <> T.pack (show l) <> "）"
                [] -> ""
           in stop steps (inEmet k $ diagnostic "E04102" Error at ("where の束縛が評価の途中で自分自身の値を求めました: " <> T.intercalate " → " chain <> owner))
        Pending meta env b -> do
          writeSTRef ref Busy
          select (Sel env (cbEqs b) []) (KUpdate n meta ref : k) (steps + 1) depth

    -- the names of the bindings being evaluated, from the latest to the one of the reference
    takeUntil ref = \case
      [] -> []
      KUpdate m _ r : rest
        | r == ref -> [m]
        | otherwise -> m : takeUntil ref rest
      _ : rest -> takeUntil ref rest

    ret v k steps depth = case k of
      [] -> pure (Right v, steps)
      fr : rest -> case fr of
        KCall _ -> loop (Ret v) rest steps (depth - 1)
        KCompatibleName name -> case compatibleName name v of
          Just (converted, cost) -> loop (Ret converted) rest (steps + cost) depth
          Nothing -> loop (Fail (diagnostic "G02001" Error at "スタイルの名前か圏点の形が正しくありません")) rest steps depth
        KUpdate _ _ ref -> writeSTRef ref (Done v) >> loop (Ret v) rest steps depth
        KArgs l _ done [] -> case reverse (v : done) of
          f : as -> do
            Step c k' n d <- apply steps l f as rest
            loop c k' (steps + n) (depth + d)
          [] -> loop (Ret v) rest steps depth
        KArgs l env done (x : xs) -> loop (Eval env x) (KArgs l env (v : done) xs : rest) steps depth
        KList _ done [] -> loop (Ret (VL (reverse (v : done)))) rest (steps + 1) depth
        KList env done (x : xs) -> loop (Eval env x) (KList env (v : done) xs : rest) steps depth
        KTuple _ done [] -> loop (Ret (VT (reverse (v : done)))) rest (steps + 1) depth
        KTuple env done (x : xs) -> loop (Eval env x) (KTuple env (v : done) xs : rest) steps depth
        KAndOr op env b -> case (op, v) of
          (OpAnd, VP (VBool False)) -> loop (Ret v) rest (steps + 1) depth
          (OpOr, VP (VBool True)) -> loop (Ret v) rest (steps + 1) depth
          _ -> loop (Eval env b) rest (steps + 1) depth
        KBinL l op env b -> loop (Eval env b) (KBinR l op v : rest) steps depth
        KBinR l op a
          -- the size first: a value longer than the steps left is not made (docs/adr/0223)
          -- (a size of 0 is caught by the check of the next step, as a reduction)
          | size > 0 && size > roomAt steps -> loop (Fail (overLimit rest)) rest (limit + 1) depth
          | otherwise -> case binop op a v of
              Right r -> loop (Ret r) rest (steps + 1 + fromInteger size) depth
              Left d -> loop (fault rest l d) rest steps depth
          where
            size = binopSize op a v
        KNeg l -> case v of
          VP x | Just (t, q) <- numberOf x -> loop (Ret (VP (mkNumber (max TInt t) (negate q)))) rest (steps + 1) depth
          _ -> loop (fault rest l (diagnostic "G02001" Error at "- は数にだけ使えます")) rest steps depth
        KTern env a b -> case v of
          VP (VBool True) -> loop (Eval env a) rest (steps + 1) depth
          _ -> loop (Eval env b) rest (steps + 1) depth
        KCase env alts -> select (Sel env [CEq [p] r | CAlt p r <- alts] [v]) rest (steps + 1) depth
        KMore l more -> do
          Step c k' n d <- apply steps l v more rest
          loop c k' (steps + n) (depth + d)
        KGuard env body guards sel -> case v of
          VP (VBool True) -> loop (Eval env body) rest steps depth
          _ -> runGuards env guards sel rest steps depth

    -- the first equation whose patterns match
    select (Sel env eqs vs) k steps depth = case eqs of
      [] -> stop steps (diagnostic "E03100" Error at "どの等式にも当たりません")
      CEq ps rhs : rest -> case matchAll ps vs of
        Nothing -> select (Sel env rest vs) k steps depth
        Just binds -> do
          let env' = Map.union (Map.map SV binds) env
          case rhs of
            CPlain e -> loop (Eval env' e) k (steps + 1) depth
            CGuards gs -> runGuards env' gs (Sel env rest vs) k (steps + 1) depth

    runGuards env guards sel k steps depth = case guards of
      [] -> select sel k steps depth
      (Nothing, body) : _ -> loop (Eval env body) k steps depth
      (Just c, body) : more -> loop (Eval env c) (KGuard env body more sel : k) steps depth

    -- applying a function value to arguments
    apply :: Int64 -> Loc -> V s -> [V s] -> [Frame s] -> ST s (Step s)
    apply steps l f given k = case f of
      VF fn held -> do
        let all' = held <> given
            n = arity fn
        if length all' < n
          then pure (Step (Ret (VF fn all')) k 0 0)
          else do
            let (now, more) = splitAt n all'
                k' = if null more then k else KMore l more : k
            enter steps l fn now k'
      _ -> pure (Step (Ret f) k 0 0)

    arity = \case
      FnClo c -> cloArity c
      FnPrim _ n -> n
      FnCon _ n _ -> n

    enter steps l fn vs k = case fn of
      FnCon c _ made -> pure (Step (Ret (VC c (vs <> madeMark made))) k 1 0)
      {- the range of the source of a node (root ADR 0609): that of a text
      from its table of origins, G02355 for a range outside the text -}
      FnPrim "Inline.spanOf" _ -> pure $ case vs of
        [VC c fs, VP sv, VP ev]
          | Just s <- natOf sv,
            Just e <- natOf ev ->
              let src = nodeSource fs
               in case (c, fs) of
                    ("Text", VP (VString t) : _)
                      | s > e || e > toInteger (T.length t) ->
                          let d = diagnostic "G02355" Error at ("Inline.spanOf の範囲が地の文の外です: " <> T.pack (show s) <> " から " <> T.pack (show e) <> "（地の文の長さ " <> T.pack (show (T.length t)) <> "）")
                           in Step (fault k l d {diagRelated = [(plainSpan sp, "地の文の原稿の位置") | Just sp <- [src]]}) k 1 0
                      | otherwise -> Step (Ret (spanValue (src >>= \sp -> originSpan sp t (fromInteger s) (fromInteger e)))) k 1 0
                    _ -> Step (Ret (spanValue src)) k 1 0
        _ -> Step (fault k l (diagnostic "G02007" Error at "Inline.spanOf の引数が不正です")) k 1 0
      FnPrim "Block.spanOf" _ -> pure $ case vs of
        [VC _ fs] -> Step (Ret (spanValue (nodeSource fs))) k 1 0
        _ -> Step (fault k l (diagnostic "G02007" Error at "Block.spanOf の引数が不正です")) k 1 0
      -- a node at a range of the source; the empty Span leaves it as it is (root ADR 0609)
      FnPrim name _ | name `elem` ["Inline.at", "Block.at"] -> pure $ case vs of
        [VC "$span" [], x] -> Step (Ret x) k 1 0
        [VC "$span" fields, VC c fs] -> Step (Ret (VC c (fs <> [VC "$at" fields]))) k 1 0
        _ -> Step (fault k l (diagnostic "G02007" Error at (name <> " の引数が不正です"))) k 1 0
      -- a setting of the book the handler has (root ADR 0614): one step
      FnPrim "Setting.writingMode" _ -> pure (Step (Ret (VC (settingConstructor (bookWritingMode (handleSettings hs))) [])) k 1 0)
      FnPrim "Setting.verticalNumbers" _ -> pure (Step (Ret (VC (settingConstructor (bookVerticalNumbers (handleSettings hs))) [])) k 1 0)
      -- the text the driver read (docs/adr/0161): one step, as it makes no new string
      FnPrim "File.read" _ -> pure $ case vs of
        [VP (VString p)] -> case handleFile hs p of
          Just t -> Step (Ret (VP (VString t))) k 1 0
          Nothing -> Step (Fail (diagnostic "E05104" Error at ("manifest.toml の [functions.requires] の file にないファイルです: " <> p))) k 1 0
        _ -> Step (fault k l (diagnostic "G02007" Error at "File.read の引数が不正です")) k 1 0
      {- a shortcode the table of emoji does not have (root ADR 0602): the
      text as it is, and G02348 at the call, one for each -}
      FnPrim "Inline.unknownEmojiShortcode" _ -> case vs of
        [VP (VString t)] -> do
          modifySTRef' warnings (diagnostic "G02348" Warning at ("表に無い絵文字の短縮名です: " <> t) :)
          pure (Step (Ret (VL [VC "Text" [VP (VString t)]])) k 1 0)
        _ -> pure (Step (fault k l (diagnostic "G02007" Error at "Inline.unknownEmojiShortcode の引数が不正です")) k 1 0)
      {- a number sugar of a wrong form and a ruby sugar without a base or
      a reading, in the sample filters (root ADR 0603): the text as it is,
      and G02350 or G02351 at the call, one for each -}
      {- the same at a range of the source, for a filter (root ADR 0608):
      at the range given, or at the call in the .emet for the empty Span -}
      FnPrim "Inline.unknownEmojiShortcodeAt" _ -> warnAt "G02348" "表に無い絵文字の短縮名です: "
      FnPrim "Inline.malformedNumberSugar" _ -> warnAt "G02350" "数の糖衣構文の形が合いません: "
      FnPrim "Inline.malformedRubySugar" _ -> warnAt "G02351" "ルビの糖衣構文に親文字か読みがありません: "
      {- an inline command called from a filter (root ADR 0608), by the
      handler of the requirement command; its steps are those of the
      filter, and its diagnostics come in the order of the calls -}
      FnPrim "Inline.call" _ -> case vs of
        [VC "$span" spf, VP (VString name), VL argVs]
          | Just cargs <- traverse commandArg argVs -> case commandCall of
              Nothing -> pure (Step (fault k l (diagnostic "E05109" Error at "この段階では使えない組み込みの要求です: command")) k 1 0)
              Just run
                | steps >= limit -> pure (Step (Fail (overLimit k)) k 1 0)
                | otherwise -> do
                    let remaining = limit - steps - 1
                        sp = fromMaybe (spanAt (pathOf k) l) (spanOfFields spf)
                    (r, ds, cost) <- run remaining sp name cargs
                    if cost > remaining
                      then pure (Step (Fail (overLimit k)) k (limit + 1 - steps) 0)
                      else do
                        modifySTRef' warnings (reverse ds <>)
                        pure (Step (Ret (fromResult r)) k (1 + max 0 cost) 0)
        _ -> pure (Step (fault k l (diagnostic "G02007" Error at "Inline.call の引数が不正です")) k 1 0)
      {- the hidden fields of a node for a node of the same constructor
      (root ADR 0608): nothing for an old node made by a filter, G02353 at
      the old node for another constructor; a text of another string is
      at the whole range of the old one -}
      FnPrim name _ | name `elem` ["Inline.inherit", "Block.inherit"] -> case vs of
        [VC co fo, new@(VC cn fnew)] -> case nodeSource fo of
          Nothing -> pure (Step (Ret new) k 1 0)
          Just osp
            | co /= cn -> do
                modifySTRef' warnings (diagnostic "G02353" Error (plainSpan osp) (name <> " の二つのノードの構成子が違います: " <> co <> " と " <> cn) :)
                pure (Step (Ret new) k 1 0)
            | otherwise ->
                let whole = [VC "$at" (spanFields (plainSpan osp)) | co == "Text", ownFields fo `differs` ownFields fnew]
                 in pure (Step (Ret (VC cn (ownFields fnew <> hiddenFields fo <> whole))) k 1 0)
        _ -> pure (Step (fault k l (diagnostic "G02007" Error at (name <> " の引数が不正です"))) k 1 0)
      {- a positional argument of the kunojiten other than voiced, in the
      sample function (root ADR 0604): nothing, and the error G02352 at the
      call, one for each call -}
      FnPrim "Inline.unknownKunojiArgument" _ -> case vs of
        [VP (VString t)] -> do
          modifySTRef' warnings (diagnostic "G02352" Error at ("kunoji の位置引数は voiced だけです: " <> t) :)
          pure (Step (Ret (VL [])) k 1 0)
        _ -> pure (Step (fault k l (diagnostic "G02007" Error at "Inline.unknownKunojiArgument の引数が不正です")) k 1 0)
      FnPrim name _
        | "Host." `T.isPrefixOf` name ->
            if steps >= limit
              then pure (Step (Fail (overLimit k)) k 1 0)
              else do
                let remaining = limit - steps - 1
                outcome <- dispatch remaining name (map toHostValue vs)
                pure $ case outcome of
                  Just (_, cost) | cost > remaining -> Step (Fail (overLimit k)) k (limit + 1 - steps) 0
                  Just (_, cost) | cost < 0 -> Step (Fail (diagnostic "E06133" Error at ("同梱の命令のハンドラが負の評価の手数を返しました（" <> name <> "）。Golem の誤りです。この入力を添えて報告してください"))) k 1 0
                  Just (Right value, cost) -> Step (Ret (fromHostValue value)) k (1 + cost) 0
                  Just (Left d, cost) -> Step (Fail d) k (1 + cost) 0
                  Nothing -> Step (Fail (diagnostic "E05109" Error at ("この段階では使えない組み込み命令の要求です: " <> name))) k 1 0
      FnPrim name _ -> pure $ case runPrim (roomAt steps) name (map toPrim vs) of
        Right (pv, size) -> Step (Ret (fromPrim pv)) k (1 + size) 0
        Left (PrimFailed d) -> Step (fault k l d) k 1 0
        -- not made: the call stops at limit + 1 steps
        Left PrimOverLimit -> Step (Fail (overLimit k)) k (limit + 1 - steps) 0
      FnClo c -> do
        let meta = cloMeta c
            (k', d) = case k of
              KCall _ : rest -> (KCall meta : rest, 0)
              _ -> (KCall meta : k, 1)
        env <- whereEnv (cloEnv c) (cloWhere c) meta
        pure (Step (Choose (Sel env (cloEqs c) vs)) k' 1 d)
      where
        -- a warning of a sample filter at the range given, or at the call in the .emet for the empty Span (root ADR 0608)
        warnAt code message = case vs of
          [VC "$span" spf, VP (VString t)] -> do
            let sp = fromMaybe (spanAt (pathOf k) l) (spanOfFields spf)
            modifySTRef' warnings (diagnostic code Warning sp (message <> t) :)
            pure (Step (Ret (VL [VC "Text" [VP (VString t)]])) k 1 0)
          _ -> pure (Step (fault k l (diagnostic "G02007" Error at (primName fn <> " の引数が不正です"))) k 1 0)
        primName = \case
          FnPrim n _ -> n
          _ -> ""

    -- an argument of Inline.call (root ADR 0608), whatever it carries after its fields
    commandArg = \case
      VC "Word" (VP (VString w) : _) -> Just (CommandWord w)
      VC "Keyword" (VP (VString kw) : VP (VString w) : _) -> Just (CommandKeyword kw w)
      _ -> Nothing

    -- what a node carries after its fields (root ADR 0609), and its own fields
    isHiddenField = \case
      VC name _ -> name `elem` ["$in", "$made", "$at"]
      _ -> False
    hiddenFields fs = reverse (takeWhile isHiddenField (reverse fs))
    ownFields fs = reverse (dropWhile isHiddenField (reverse fs))
    differs a b = case (a, b) of
      ([VP (VString x)], [VP (VString y)]) -> x /= y
      _ -> True

    {- the range of the source of a node from what it carries after its fields
    (root ADR 0609): the last range given with at, or the span of the node
    that came in when it has a range of its own; none for a node made, or
    one whose range was borrowed -}
    nodeSource fs =
      let hidden = reverse (takeWhile isHidden (reverse fs))
          isHidden = \case
            VC name _ -> name `elem` ["$in", "$made", "$at"]
            _ -> False
       in case [xs | VC "$at" xs <- reverse hidden] of
            xs : _ -> spanOfFields xs
            [] -> case [i | VC "$in" [VP (VNat i)] <- hidden] of
              i : _ | Just sp <- handleNode hs (toInteger i), spanMade sp == Unmade -> Just sp
              _ -> Nothing

    spanOfFields = \case
      [VP (VNat f), VP (VNat a), VP (VNat b)] | a <= b -> Just (mkSpan (FileId (fromIntegral f)) (fromIntegral a) (fromIntegral b))
      _ -> Nothing

    spanValue = \case
      Just sp -> VC "$span" (spanFields sp)
      Nothing -> VC "$span" []

    natOf = \case
      VNat n -> Just (toInteger n)
      VInt n | n >= 0 -> Just n
      _ -> Nothing

    -- the bindings of a where for one call: cells for values, closures for local functions
    whereEnv base binds meta@(FunMeta _ path _ _) = do
      cells <- mapM (\b -> (b,) <$> newSTRef Busy) [b | b <- binds, cbArity b == 0]
      let refs = Map.fromList [(cbName b, r) | (b, r) <- cells]
          env = foldl' add base binds
          add m b = case Map.lookup (cbName b) refs of
            Just r -> Map.insert (cbName b) (SC r) m
            Nothing -> Map.insert (cbName b) (SV (VF (FnClo (Clo (FunMeta (cbName b) path (cbLine b) (cbLoc b)) (cbArity b) (cbEqs b) [] env)) [])) m
      mapM_ (\(b, r) -> writeSTRef r (Pending meta env b)) cells
      pure env

    binop op a b = case op of
      OpCons -> case b of
        VL xs -> Right (VL (a : xs))
        _ -> bad
      OpAppend -> maybe bad Right (instConcat (instancesOf a) >>= \f -> f a b)
      _ | Just test <- cmpOf op -> maybe bad (\c -> Right (VP (VBool (test (c a b))))) (instOrd (instancesOf a))
      _ -> case (a, b, golemOp op) of
        (VP x, VP y, Just o) | Just arith <- instNum (instancesOf a) -> VP <$> arith o x y
        _ -> bad
      where
        bad = Left (diagnostic "G02001" Error at (binOpText op <> " を使えない値です"))

    -- the table of the instances of the predicates, by the type of a value
    instancesOf :: V s -> Instances s
    instancesOf = \case
      VP v | Just _ <- numberOf v -> Instances (Just (binaryAt at)) (Just numOrder) Nothing
      VP (VBool _) -> Instances Nothing (Just boolOrder) Nothing
      VP (VString _) -> Instances Nothing (Just stringOrder) (Just stringJoin)
      VCh _ -> Instances Nothing (Just charOrder) Nothing
      VL _ -> Instances Nothing Nothing (Just listJoin)
      _ -> Instances Nothing Nothing Nothing

{- | The implementations of the operators for one type: arithmetic,
comparison, and joining.
-}
data Instances s = Instances
  { instNum :: !(Maybe (E.BinaryOp -> Value -> Value -> Either Diagnostic Value)),
    instOrd :: !(Maybe (V s -> V s -> Ordering)),
    instConcat :: !(Maybe (V s -> V s -> Maybe (V s)))
  }

{- | The size of what an operator makes, found before it is made
(docs/adr/0223): 1 for the cell of @:@, the length of what @++@ makes,
nothing for the others.
-}
binopSize :: BinOp -> V s -> V s -> Integer
binopSize op a b = case (op, a, b) of
  (OpCons, _, _) -> 1
  (OpAppend, VP (VString x), VP (VString y)) -> toInteger (T.length x) + toInteger (T.length y)
  (OpAppend, VL x, VL y) -> toInteger (length x) + toInteger (length y)
  _ -> 0

-- | Numbers by their values, whatever their types.
numOrder :: V s -> V s -> Ordering
numOrder (VP a) (VP b) | Just (_, x) <- numberOf a, Just (_, y) <- numberOf b = compare x y
numOrder _ _ = EQ

boolOrder :: V s -> V s -> Ordering
boolOrder (VP (VBool a)) (VP (VBool b)) = compare a b
boolOrder _ _ = EQ

-- | Strings by their code points, as in the expression context.
stringOrder :: V s -> V s -> Ordering
stringOrder (VP (VString a)) (VP (VString b)) = compare (T.unpack a) (T.unpack b)
stringOrder _ _ = EQ

charOrder :: V s -> V s -> Ordering
charOrder (VCh a) (VCh b) = compare a b
charOrder _ _ = EQ

stringJoin :: V s -> V s -> Maybe (V s)
stringJoin (VP (VString x)) (VP (VString y)) = Just (VP (VString (x <> y)))
stringJoin _ _ = Nothing

listJoin :: V s -> V s -> Maybe (V s)
listJoin (VL x) (VL y) = Just (VL (x <> y))
listJoin _ _ = Nothing

cmpOf :: BinOp -> Maybe (Ordering -> Bool)
cmpOf = \case
  OpEq -> Just (== EQ)
  OpNe -> Just (/= EQ)
  OpLt -> Just (== LT)
  OpLe -> Just (/= GT)
  OpGt -> Just (== GT)
  OpGe -> Just (/= LT)
  _ -> Nothing

golemOp :: BinOp -> Maybe E.BinaryOp
golemOp = \case
  OpAdd -> Just E.Add
  OpSub -> Just E.Sub
  OpMul -> Just E.Mul
  OpDiv -> Just E.Div
  OpMod -> Just E.Mod
  OpPow -> Just E.Pow
  _ -> Nothing

-- | The fields of a range, as values of the evaluator.
spanFields :: SrcSpan -> [V s]
spanFields sp = let FileId f = spanFile sp in map (VP . VNat . fromIntegral) [f, spanStart sp, spanEnd sp]

globalValue :: Global -> V s
globalValue = \case
  GFun f -> VF (FnClo (Clo (FunMeta (cfName f) (cfPath f) (cfLine f) (cfLoc f)) (cfArity f) (cfEqs f) (cfWhere f) Map.empty)) []
  GPrim name n -> VF (FnPrim name n) []

matchAll :: [CPat] -> [V s] -> Maybe (Map Name (V s))
matchAll = matchIn Map.empty

matchIn :: Map Name (V s) -> [CPat] -> [V s] -> Maybe (Map Name (V s))
matchIn m0 ps vs = foldl' (\acc (p, v) -> acc >>= \m -> match m p v) (Just m0) (zip ps vs)

match :: Map Name (V s) -> CPat -> V s -> Maybe (Map Name (V s))
match m p v = case (p, v) of
  (CPVar n, _) -> Just (Map.insert n v m)
  (CPWild, _) -> Just m
  (CPLit (LValue l), VP x) -> if litEq l x then Just m else Nothing
  (CPLit (LChar c), VCh d) -> if c == d then Just m else Nothing
  (CPCon c ps, VC d vs) | c == d -> matchIn m ps vs
  (CPList ps, VL vs) | length ps == length vs -> matchIn m ps vs
  (CPCons h t, VL (x : xs)) -> match m h x >>= \m' -> match m' t (VL xs)
  (CPTuple ps, VT vs) | length ps == length vs -> matchIn m ps vs
  _ -> Nothing

litEq :: Value -> Value -> Bool
litEq a b = case (numberOf a, numberOf b) of
  (Just (_, x), Just (_, y)) -> x == y
  _ -> a == b

toPrim :: V s -> PrimValue
toPrim = \case
  VP v -> PV v
  VCh c -> PCh c
  VC c vs -> PC c (map toPrim vs)
  -- the length of the list itself, so that a size does not convert its elements
  VL vs -> PL (toInteger (length vs)) (map toPrim vs)
  VT vs -> PT (map toPrim vs)
  VF {} -> PFun
  VOpaque {} -> PFun

fromPrim :: PrimValue -> V s
fromPrim = \case
  PV v -> VP v
  PCh c -> VCh c
  PC c vs -> VC c (map fromPrim vs)
  PL _ vs -> VL (map fromPrim vs)
  PT vs -> VT (map fromPrim vs)
  PFun -> VP VNil

toResult :: V s -> Result
toResult = \case
  VP v -> RPrim v
  VCh c -> RChar c
  VC c vs -> RCon c (map toResult vs)
  VL vs -> RList (map toResult vs)
  VT vs -> RTuple (map toResult vs)
  VF {} -> RFun
  VOpaque {} -> RFun

toHostValue :: V s -> HostValue
toHostValue (VOpaque ref) = HostOpaque ref
toHostValue value = HostData (toResult value)

fromHostValue :: HostValue -> V s
fromHostValue = \case
  HostData result -> fromResult result
  HostOpaque ref -> VOpaque ref
  HostConstructor name values -> VC name (map fromHostValue values)
  HostList values -> VL (map fromHostValue values)

fromResult :: Result -> V s
fromResult = \case
  RPrim v -> VP v
  RChar c -> VCh c
  RCon c vs -> VC c (map fromResult vs)
  RList vs -> VL (map fromResult vs)
  RTuple vs -> VT (map fromResult vs)
  RFun -> VP VNil
