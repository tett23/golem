{- | What the language server shows in a .emet (docs/adr/0162), as pure
functions over the text of the file and the checked program, in UTF-8
byte offsets: completion, hover and the declaration of a name.

The text the editor has may not parse while it is typed. Completion
parses the text as it is, then with the rest of the line of the cursor
cut and a placeholder in its place, then with that line removed, and
takes the first that parses; names come from the program as the last
evaluation checked it.
-}
module Golem.Emet.Ide
  ( IdeKind (..),
    emetCompletions,
    emetHover,
    emetLocalHover,
    emetSyntaxHover,
    emetDefinition,
    emetTypeDefinitions,
    emetFunctionTypeDefinitions,
    emetExportAt,
    nameAt,
  )
where

import Control.Monad (guard)
import Data.ByteString qualified as BS
import Data.Char (isAlphaNum, isUpper)
import Data.List (nub, sortOn)
import Data.Map.Strict qualified as Map
import Data.Maybe (fromMaybe, isJust, listToMaybe, mapMaybe)
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Golem.Emet
import Golem.Emet.Check (GolemModule (..), coreModuleNames, golemLibrary, golemQualifiers, namedTypeNames)
import Golem.Emet.Path (normalizePath)
import Golem.Emet.Rename (Ns (..), Ref (..), declaredTypeName, localDefinition, resolvedOccurrences)
import Golem.Emet.Syntax
import Golem.Emet.Types (Scheme (..), Ty (..), pureRow)
import Golem.Syntax

-- | What a name completed is.
data IdeKind = IdeFunction | IdeConstructor | IdeType | IdeModule | IdeVariable | IdeRequirement | IdeKeyword
  deriving stock (Eq, Show)

-- | The text before an offset.
before :: Text -> Int -> Text
before text off = TE.decodeUtf8Lenient (BS.take off (TE.encodeUtf8 text))

{- | The name at an offset, with its module when it is qualified
(@List.map@), and its range.
-}
nameAt :: Text -> Int -> Maybe (Maybe Text, Text, Int, Int)
nameAt text off =
  let bytes = TE.encodeUtf8 text
      isName b = b < 128 && (isAlphaNum (toEnum (fromIntegral b)) || b == 95 || b == 46)
      start = off - BS.length (BS.takeWhileEnd isName (BS.take off bytes))
      end = off + BS.length (BS.takeWhile isName (BS.drop off bytes))
      word = TE.decodeUtf8Lenient (BS.take (end - start) (BS.drop start bytes))
   in case T.breakOnEnd "." word of
        _ | T.null word -> Nothing
        ("", n) -> Just (Nothing, n, start, end)
        (q, n) -> Just (Just (T.dropEnd 1 q), n, start, end)

-- | The module of the file parsed, trying the text as it is, then with the rest of the line cut, then without the line.
parsedNear :: Text -> Int -> Maybe Module
parsedNear text off =
  listToMaybe (mapMaybe parsed [text, cut "0", cut ""])
  where
    parsed t = either (const Nothing) Just (parseModule (FileId 0) t)
    pre = before text off
    lineStart = T.dropWhileEnd (/= '\n') pre
    typed = T.takeWhileEnd (/= '\n') pre
    after = T.drop (T.length pre) text
    rest = T.dropWhile (/= '\n') after
    partial = T.dropWhileEnd (\c -> isAlphaNum c || c == '_' || c == '.') typed
    cut placeholder
      | T.null placeholder = lineStart <> rest
      | otherwise = lineStart <> partial <> placeholder <> rest

-- | The modules a file imports, by their normalised paths.
importsOf :: Module -> [FilePath]
importsOf (Module decls) = [p | DImport _ (ImportPath raw) _ <- decls, Right p <- [normalizePath (T.unpack raw)]]

-- | The module of a path: from the text given for the file itself, from the program for the others.
infoOf :: Program -> FilePath -> Maybe ModInfo
infoOf p path = Map.lookup path (programModInfos p)

{- | The qualifiers of the modules of the Golem library a file sees: those
its @import Golem.X@ lines name, and all in the REPL (root ADR 0616).
-}
golemSeen :: FilePath -> Maybe Module -> [Name]
golemSeen path m
  | path == sessionPath = golemQualifiers
  | otherwise = [glQualifier g | Just (Module decls) <- [m], DImport _ (ImportModule n) _ <- decls, g <- golemLibrary, glName g == n]

{- | Completion at an offset: the requirements in a row; the modules of the
Golem library after @import Golem.@; the names of a built-in module after
its name and a dot, for a module of the Golem library only when the file
imports it; otherwise the names the place sees: the variables of the
patterns around it, the bindings of where, the declarations of the file,
the public names of its imports, the modules of the core and of the Golem
library the file imports, the built-in types, the aliases the file sees,
and the built-in constructors (root ADR 0616).
-}
emetCompletions :: Maybe Program -> FilePath -> Text -> Int -> [(Text, IdeKind)]
emetCompletions program path text off
  | inRow = [("file", IdeRequirement), ("setting", IdeRequirement)]
  | qualifier == Just "Golem", T.strip (T.dropEnd (T.length typed) line) == "import" = [(glQualifier g, IdeModule) | g <- golemLibrary]
  | Just q <- qualifier =
      if q `elem` golemQualifiers && q `notElem` seen
        then []
        else maybe [] publicOf (program >>= \p -> Map.lookup q (programBuiltins p))
  | otherwise =
      nub $
        locals
          <> own
          <> concatMap publicOf imported
          <> [(b, IdeModule) | b <- coreModuleNames <> seen]
          <> [(t, IdeType) | inSignature, t <- ["Nat", "Int", "Rat", "Bool", "Char", "String", "List", "Maybe"] <> aliases]
          <> [(c, IdeConstructor) | c <- ["True", "False", "Nothing", "Just"]]
          <> [("div", IdeFunction)]
  where
    pre = before text off
    line = T.takeWhileEnd (/= '\n') pre
    -- an open < on a line of a signature
    inRow =
      let afterOpen = T.takeWhileEnd (/= '<') line
       in "::" `T.isInfixOf` line && T.any (== '<') line && not (T.any (== '>') afterOpen)
    inSignature = "::" `T.isInfixOf` line
    typed = T.takeWhileEnd (\c -> isAlphaNum c || c == '_' || c == '.') line
    qualifier = case T.breakOnEnd "." typed of
      (q, _) | not (T.null q), Just (c, _) <- T.uncons q, isUpper c -> Just (T.dropEnd 1 q)
      _ -> Nothing
    m = parsedNear text off
    seen = golemSeen path m
    golemAliases = concatMap glAliases golemLibrary
    aliases = [a | g <- golemLibrary, glQualifier g `elem` seen, a <- glAliases g] <> filter (`notElem` golemAliases) namedTypeNames
    ownInfo = program >>= (`infoOf` path)
    own =
      maybe [] (\mi -> [(n, IdeFunction) | n <- Map.keys (miFuns mi)] <> [(n, IdeType) | inSignature, n <- Map.keys (miTypes mi)] <> [(n, IdeConstructor) | n <- Map.keys (miCons mi)]) ownInfo
        <> maybe [] declared m
    imported = [mi | Just p <- [program], Just md <- [m], target <- importsOf md, Just mi <- [infoOf p target]]
    publicOf mi =
      [(n, IdeFunction) | (n, fi) <- Map.toList (miFuns mi), fiPub fi]
        <> [(n, IdeType) | (n, td) <- Map.toList (miTypes mi), tdPub td]
        <> [(n, IdeConstructor) | (n, ci) <- Map.toList (miCons mi), ciPub ci]
    declared (Module decls) =
      [(sigName s, IdeFunction) | DSig s <- decls]
        <> [(n, IdeType) | inSignature, DData _ _ n _ _ <- decls]
        <> [(conNameOf c, IdeConstructor) | DData _ _ _ _ cs <- decls, c <- cs]
    conNameOf = \case
      ConPos _ n _ -> n
      ConRec _ n _ -> n
    locals = case m of
      Just (Module decls) -> [(n, IdeVariable) | n <- localsAt decls off]
      Nothing -> []

-- | The variables a place inside the equations sees: the patterns of its equation and of the alternatives around it, and the bindings of where.
localsAt :: [Decl] -> Int -> [Text]
localsAt decls off =
  concat
    [ equationLocals q
    | DEq q <- decls,
      inside (eqLoc q)
    ]
  where
    inside (Loc s e) = s <= off && off <= e + 1
    equationLocals q =
      concatMap patVarNames (eqPats q)
        <> whereNames q
        <> rhsLocals (eqRhs q)
        <> concat [equationLocals b | Where _ bs <- eqWheres q, BEq b <- bs, inside (eqLoc b)]
    whereNames q = [eqName b | Where _ bs <- eqWheres q, BEq b <- bs] <> [n | Where _ bs <- eqWheres q, BEq b <- bs, inside (eqLoc b), n <- concatMap patVarNames (eqPats b)]
    rhsLocals = \case
      Plain e -> exprLocals e
      Guarded gs -> concat [exprLocals (guardBody g) | (g, _) <- gs]
    exprLocals = \case
      ECase _ e as -> exprLocals e <> concat [patVarNames (altPat a) <> rhsLocals (altRhs a) | a <- as, inside (altLoc a)]
      EApp f x -> exprLocals f <> exprLocals x
      EBin _ _ a b -> exprLocals a <> exprLocals b
      ETernary _ c a b -> exprLocals c <> exprLocals a <> exprLocals b
      EParen _ e -> exprLocals e
      EList _ es -> concatMap exprLocals es
      ETuple _ es -> concatMap exprLocals es
      _ -> []

patVarNames :: Pat -> [Text]
patVarNames = \case
  PVar _ n -> [n]
  PCon _ _ ps -> concatMap patVarNames ps
  PRec _ _ fs -> concatMap (patVarNames . snd) fs
  PList _ ps -> concatMap patVarNames ps
  PCons _ a b -> patVarNames a <> patVarNames b
  PTuple _ ps -> concatMap patVarNames ps
  _ -> []

{- | The type of the function at an offset: of the file, of an import, or
of a built-in module, as its signature writes it.
-}
emetHover :: Program -> FilePath -> Text -> Int -> Maybe Text
emetHover p path text off = do
  (q, n, _, _) <- nameAt text off
  let own = [(True, mi) | Just mi <- [infoOf p path]]
      imported = [(False, mi) | Just md <- [parsedNear text off], target <- importsOf md, Just mi <- [infoOf p target]]
      modules = case q of
        Just mname -> [(True, mi) | Just mi <- [Map.lookup mname (programBuiltins p)]]
        Nothing -> own <> imported
      descriptions (local, mi) =
        [showScheme (fiScheme fi) | Just fi <- [Map.lookup n (miFuns mi)], local || fiPub fi]
          <> [constructorType ci | Just ci <- [Map.lookup n (miCons mi)], local || ciPub ci]
          <> [if isJust (tdAlias def) then "型の別名" else "データ型" | Just def <- [Map.lookup n (miTypes mi)], local || tdPub def]
      constructorType ci =
        let parameters = take (ciParams ci) [T.singleton c | c <- ['a' .. 'z']]
            result = TC (ciTypeKey ci) [TG i | i <- [0 .. ciParams ci - 1]]
         in showScheme (Scheme parameters pureRow (foldr (`TF` pureRow) result (ciArgs ci)))
  ((n <> " :: ") <>) <$> listToMaybe (concatMap descriptions modules)

{- | Fallback hover from local syntax and explicit type signatures of the
file itself when no checked @Program@ is available (e.g. manifest or
cross-file errors). Returns top-level or enclosing-@where@ signatures, data
types, and type aliases, never unannotated local variables.
-}
emetSyntaxHover :: Text -> Int -> Maybe Text
emetSyntaxHover text off = do
  (Nothing, n, _, _) <- nameAt text off
  Module decls <- parsedNear text off
  let bytes = TE.encodeUtf8 text
      inside (Loc s e) = s <= off && off <= e + 1
      sigText sig =
        let Loc s e = sigLoc sig
            raw = T.strip (TE.decodeUtf8Lenient (BS.take (e - s) (BS.drop s bytes)))
         in case T.breakOn "::" raw of
              (_, rest) | not (T.null rest) -> sigName sig <> " " <> T.strip rest
              _ -> raw
      whereMatches (Where _ bs) =
        [sigText sig | BSig sig <- bs, sigName sig == n]
          <> [x | BEq b <- bs, inside (eqLoc b), w <- eqWheres b, x <- whereMatches w]
      guardedMatches (Guarded gs) = [x | (_, ws) <- gs, w <- ws, x <- whereMatches w]
      guardedMatches (Plain _) = []
      localSigs =
        [ x
        | DEq q <- decls,
          inside (eqLoc q),
          x <- concatMap whereMatches (eqWheres q) <> guardedMatches (eqRhs q)
        ]
      topMatches =
        concatMap
          ( \case
              DSig sig | sigName sig == n -> [sigText sig]
              DData _ _ tn _ _ | tn == n -> [tn <> " :: データ型"]
              DType _ _ tn _ _ | tn == n -> [tn <> " :: 型の別名"]
              _ -> []
          )
          decls
  listToMaybe (localSigs <> topMatches)

{- | The type of the local name at an offset (docs/adr/0170): a variable
of a pattern or a binding of where, where it is bound or named. Only when
the text is the one the program last checked: in another text the
offsets may fall on another name.
-}
emetLocalHover :: Program -> FilePath -> Text -> Int -> Maybe Text
emetLocalHover p path text off = do
  (_, checked, _) <- Map.lookup path (programModules p)
  if checked /= text
    then Nothing
    else listToMaybe [t | (s, e, t) <- sortOn (\(s, e, _) -> e - s) (localTypes p path), s <= off, off <= e]

{- | The declaration of the name at an offset: a function, a data type or
a constructor of the file or of an import, as a path and a range.
-}
emetDefinition :: Program -> FilePath -> Text -> Int -> Maybe (FilePath, Int, Int)
emetDefinition p path text off = do
  (Nothing, n, _, _) <- nameAt text off
  md <- parsedNear text off
  listToMaybe
    ( [(path, s, e) | Right current <- [parseModule (FileId 0) text], Just (Loc s e) <- [localDefinition path text current off]]
        <> [(path, s, e) | Loc s e <- declarationOf md n]
        <> [ (target, s, e)
           | target <- importsOf md,
             Just (_, _, tm) <- [Map.lookup target (programModules p)],
             Loc s e <- declarationOf tm n
           ]
    )

-- | Where a module declares a name: the name of its signature, its data type or a constructor.
declarationOf :: Module -> Text -> [Loc]
declarationOf (Module decls) n =
  [sigNameLoc s | DSig s <- decls, sigName s == n]
    <> [l | DData l _ t _ _ <- decls, t == n]
    <> [l | DType l _ t _ _ <- decls, t == n]
    <> [conLoc c | DData _ _ _ _ cs <- decls, c <- cs, conName' c == n]
  where
    conLoc = \case
      ConPos l _ _ -> l
      ConRec l _ _ -> l
    conName' = \case
      ConPos _ c _ -> c
      ConRec _ c _ -> c

-- | The type declarations of the name at an offset, in the checked text only.
emetTypeDefinitions :: Program -> FilePath -> Text -> Int -> [(FilePath, Int, Int)]
emetTypeDefinitions p path text off = fromMaybe [] $ do
  (_, checked, md) <- Map.lookup path (programModules p)
  guard (checked == text)
  let occs = checkedOccurrences p path checked md
  (_, _, ref) <- listToMaybe (sortOn (\(s, e, _) -> e - s) [o | o@(s, e, _) <- occs, s <= off, off < e])
  pure $ case ref of
    RTop owner NsType n -> typeLocations p [(owner, n)]
    RTop owner NsValue n -> emetFunctionTypeDefinitions p owner n
    RTop owner NsCon n -> constructorTypeDefinitions p owner n
    RLocal binder ->
      let inferred =
            [ (T.unpack (T.dropEnd 1 prefix), n)
            | (s, e, keys) <- localTypeKeys p path,
              s <= off,
              off < e,
              key <- keys,
              let (prefix, n) = T.breakOnEnd "#" key,
              not (T.null prefix)
            ]
       in typeLocations p (maybe inferred (writtenTypes occs) (localWrittenType md occs binder))
    RBuiltin -> []

-- | The signature of a local function or the written type of a bare parameter.
localWrittenType :: Module -> [(Int, Int, Ref)] -> Int -> Maybe TypeE
localWrittenType (Module decls) occs binder =
  listToMaybe
    ( [sigType sig | BSig sig <- bindings, refAt (sigNameLoc sig) == Just (RLocal binder)]
        <> [ ty
           | (q, sig) <- signedEquations,
             (PVar l _, ty) <- zip (eqPats q) (arguments (sigType sig)),
             locStart l == binder
           ]
    )
  where
    refs = Map.fromList [(s, name) | (s, _, name) <- occs]
    refAt l = Map.lookup (locStart l) refs
    equations = [q | DEq q <- decls]
    bindings = [b | q <- equations, Where _ bs <- eqWheres q <> guardWheres (eqRhs q), b <- bs]
    signedEquations =
      [(q, sig) | q <- equations, DSig sig <- decls, eqName q == sigName sig]
        <> [(q, sig) | BEq q <- bindings, BSig sig <- bindings, refAt (eqNameLoc q) == refAt (sigNameLoc sig)]
    guardWheres = \case
      Guarded gs -> concatMap snd gs
      Plain _ -> []
    arguments = \case
      TFun arg _ result -> arg : arguments result
      _ -> []

{- | The type declarations in a function's signature, using the module that
wrote the signature. In particular, an alias stays an alias here even though
the checker expands it for type equality (root ADR 0554).
-}
emetFunctionTypeDefinitions :: Program -> FilePath -> Name -> [(FilePath, Int, Int)]
emetFunctionTypeDefinitions p path n = fromMaybe [] $ do
  (_, text, md@(Module decls)) <- Map.lookup path (programModules p)
  sig <- listToMaybe [s | DSig s <- decls, sigName s == n]
  pure (typeLocations p (writtenTypes (checkedOccurrences p path text md) (sigType sig)))

constructorTypeDefinitions :: Program -> FilePath -> Name -> [(FilePath, Int, Int)]
constructorTypeDefinitions p path n = fromMaybe [] $ do
  (_, text, md@(Module decls)) <- Map.lookup path (programModules p)
  (t, args) <-
    listToMaybe
      [ (t, args)
      | DData _ _ t _ constructors <- decls,
        con <- constructors,
        let (c, args) = case con of
              ConPos _ name ts -> (name, ts)
              ConRec _ name fields -> (name, map snd fields),
        c == n
      ]
  let occs = checkedOccurrences p path text md
  pure (typeLocations p (concatMap (writtenTypes occs) args <> [(path, t)]))

checkedOccurrences :: Program -> FilePath -> Text -> Module -> [(Int, Int, Ref)]
checkedOccurrences p = resolvedOccurrences (Map.map (\(_, _, md) -> md) (programModules p))

writtenTypes :: [(Int, Int, Ref)] -> TypeE -> [(FilePath, Name)]
writtenTypes occs = go
  where
    -- A type reference's head starts at the first byte of its application.
    -- Using the resolved reference excludes built-ins and respects imports.
    names = Map.fromList [(s, (path, n)) | (s, _, RTop path NsType n) <- occs]
    go = \case
      TCon l _ args -> maybe [] pure (Map.lookup (locStart l) names) <> concatMap go args
      TFun arg _ result -> go arg <> go result
      TTuple _ ts -> concatMap go ts
      TNamed _ _ ty _ -> go ty
      TVar {} -> []

typeLocations :: Program -> [(FilePath, Name)] -> [(FilePath, Int, Int)]
typeLocations p refs =
  [ (path, s, e)
  | (path, n) <- nub refs,
    Just (_, text, md) <- [Map.lookup path (programModules p)],
    Just (s, e) <- [declaredTypeName text md n]
  ]

{- | The function .gm uses whose name in the file is at an offset (in its
signature or one of its equations), for the references of its calls.
-}
emetExportAt :: Program -> FilePath -> Text -> Int -> Maybe Export
emetExportAt p path text off = do
  (Nothing, n, _, _) <- nameAt text off
  listToMaybe (sortOn exName [e | e <- Map.findWithDefault [] path (programExports p), exFunction e == n])
