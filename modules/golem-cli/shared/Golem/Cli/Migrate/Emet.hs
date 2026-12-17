-- | Migration rules for @.emet@ files toward @tett23/emet@ compatibility (root ADR 0731).
module Golem.Cli.Migrate.Emet
  ( migrateEmet,
    emetRuleName,
    emetRuleSummary,
    emetRuleAdr,
  )
where

import Data.ByteString qualified as BS
import Data.Char (isAlphaNum, isSpace)
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Golem.Syntax (Diagnostic, FileId (..), Severity (..), diagnostic, mkSpan)

emetRuleName :: Text
emetRuleName = "emet-tett23-0731"

emetRuleSummary :: Text
emetRuleSummary = ".emet の公開注釈・既定値・import を tett23/emet 互換へ書き換える"

emetRuleAdr :: Text
emetRuleAdr = "root ADR 0731"

{- | Migrate a @.emet@ source toward @tett23/emet@ compatibility (root ADR 0731 I1, I2).
Returns 'Left' with source-positioned diagnostics when an unconvertible construct
is encountered, without modifying the input.
-}
migrateEmet :: Text -> Either [Diagnostic] Text
migrateEmet src =
  case refusedDiagnostics src of
    ds@(_ : _) -> Left ds
    [] ->
      let ls = T.splitOn "\n" src
          rewritten = rewriteLines ls
       in Right (T.intercalate "\n" rewritten)

refusedDiagnostics :: Text -> [Diagnostic]
refusedDiagnostics src = go 0 (T.splitOn "\n" src)
  where
    go _ [] = []
    go offset (l : ls) =
      let lineBytes = BS.length (TE.encodeUtf8 l)
          sp = mkSpan (FileId 0) offset (offset + lineBytes)
          stripped = T.stripStart l
          diags =
            [ diagnostic "G03403" Error sp "Varargs は自動移行できません（List 引数へ書き換えてください）"
            | isPubSigLine stripped,
              hasWord "Varargs" stripped
            ]
              <> [ diagnostic "G03403" Error sp "pub book / pub fn は自動移行できません"
                 | any (`T.isPrefixOf` stripped) ["pub book ", "pub fn "]
                 ]
              <> [ diagnostic "G03403" Error sp "三項演算子 ? : は自動移行できません（if ... then ... else ... へ書き換えてください）"
                 | hasTernaryOutsideLiterals l
                 ]
       in diags <> go (offset + lineBytes + 1) ls

isPubSigLine :: Text -> Bool
isPubSigLine t =
  "pub " `T.isPrefixOf` t && ("::" `T.isInfixOf` t || "Varargs" `T.isInfixOf` t)

hasWord :: Text -> Text -> Bool
hasWord w txt =
  let parts = T.split (not . isIdentChar) txt
   in w `elem` parts

isIdentChar :: Char -> Bool
isIdentChar c = isAlphaNum c || c == '_' || c == '\''

hasTernaryOutsideLiterals :: Text -> Bool
hasTernaryOutsideLiterals = scan False False . T.unpack
  where
    scan _ _ [] = False
    scan False False ('-' : '-' : _) = False
    scan False False ('"' : cs) = scan True False cs
    scan True False ('\\' : _ : cs) = scan True False cs
    scan True False ('"' : cs) = scan False False cs
    scan False False ('\'' : '\\' : _ : '\'' : cs) = scan False False cs
    scan False False ('\'' : _ : '\'' : cs) = scan False False cs
    scan False False (' ' : '?' : ' ' : _) = True
    scan inStr inChr (_ : cs) = scan inStr inChr cs

rewriteLines :: [Text] -> [Text]
rewriteLines [] = []
rewriteLines (l : ls)
  | Just imp <- rewriteImport l = imp : rewriteLines ls
  | Just (kindAnn, restDecl) <- rewritePubHeader l =
      let (contLines, remaining) = span isIndentedCont ls
          (cleanedDecl, defs) = extractParamDefaults (restDecl : contLines)
          defLine =
            [ "@defaults(" <> T.intercalate ", " [k <> " = " <> v | (k, v) <- defs] <> ")"
            | not (null defs)
            ]
       in defLine <> [kindAnn] <> cleanedDecl <> rewriteLines remaining
  | otherwise = l : rewriteLines ls
  where
    isIndentedCont line =
      not (T.null line)
        && T.head line == ' '
        && not ("@" `T.isPrefixOf` T.stripStart line)

rewriteImport :: Text -> Maybe Text
rewriteImport line =
  let trimmed = T.stripEnd line
      mappings =
        [ ("import Golem.Inline", "import golem::inline"),
          ("import Golem.Block", "import golem::block"),
          ("import Golem.Layout", "import golem::layout"),
          ("import Golem.File", "import golem::file"),
          ("import Golem.Pdf", "import golem::pdf"),
          ("import Golem.Setting", "import golem::setting")
        ]
   in tryMappings trimmed mappings
  where
    tryMappings _ [] = Nothing
    tryMappings t ((old, new) : rest)
      | t == old = Just new
      | (old <> " as ") `T.isPrefixOf` t =
          Just (new <> T.drop (T.length old) t)
      | (old <> " (") `T.isPrefixOf` t,
        ")" `T.isSuffixOf` t =
          let inner = T.strip (T.drop (T.length old + 2) (T.dropEnd 1 t))
           in Just (new <> "::{" <> inner <> "}")
      | otherwise = tryMappings t rest

rewritePubHeader :: Text -> Maybe (Text, Text)
rewritePubHeader line =
  let (indent, rest) = T.span isSpace line
   in case tryKinds rest ["inline", "block", "filter"] of
        Nothing -> Nothing
        Just (kind, afterKind) ->
          let afterSp = T.stripStart afterKind
           in if "\"" `T.isPrefixOf` afterSp
                then case parseQuotedAlias afterSp of
                  Just (alias, afterAlias) ->
                    let fnRest = T.stripStart afterAlias
                     in Just (indent <> "@" <> kind <> "(\"" <> alias <> "\")", indent <> "pub " <> fnRest)
                  Nothing -> Nothing
                else Just (indent <> "@" <> kind, indent <> "pub " <> afterSp)
  where
    tryKinds _ [] = Nothing
    tryKinds txt (k : ks)
      | ("pub " <> k <> " ") `T.isPrefixOf` txt =
          Just (k, T.drop (4 + T.length k + 1) txt)
      | otherwise = tryKinds txt ks

parseQuotedAlias :: Text -> Maybe (Text, Text)
parseQuotedAlias txt =
  case T.uncons txt of
    Just ('"', rest) -> go "" rest
    _ -> Nothing
  where
    go acc r = case T.uncons r of
      Nothing -> Nothing
      Just ('"', afterQuote) -> Just (acc, afterQuote)
      Just ('\\', r2) -> case T.uncons r2 of
        Nothing -> Nothing
        Just (c, r3) -> go (acc <> T.pack ['\\', c]) r3
      Just (c, r2) -> go (acc <> T.singleton c) r2

extractParamDefaults :: [Text] -> ([Text], [(Text, Text)])
extractParamDefaults ls =
  let joined = T.intercalate "\n" ls
      (cleaned, defs) = rewriteParamGroups joined
   in (T.splitOn "\n" cleaned, defs)

rewriteParamGroups :: Text -> (Text, [(Text, Text)])
rewriteParamGroups = go "" []
  where
    go acc defs rest = case T.breakOn "(" rest of
      (before, afterParen)
        | T.null afterParen -> (acc <> before, reverse defs)
        | otherwise ->
            case extractBalanced (T.drop 1 afterParen) of
              Nothing -> (acc <> rest, reverse defs)
              Just (inner, tailText) ->
                case parseNamedParam inner of
                  Just (tyText, Just (pName, pVal)) ->
                    go (acc <> before <> tyText) ((pName, pVal) : defs) tailText
                  Just (tyText, Nothing) ->
                    go (acc <> before <> tyText) defs tailText
                  Nothing ->
                    go (acc <> before <> "(" <> inner <> ")") defs tailText

extractBalanced :: Text -> Maybe (Text, Text)
extractBalanced = go (1 :: Int) ""
  where
    go _ _ t | T.null t = Nothing
    go depth acc t = case T.uncons t of
      Nothing -> Nothing
      Just ('(', r) -> go (depth + 1) (acc <> "(") r
      Just (')', r)
        | depth == 1 -> Just (acc, r)
        | otherwise -> go (depth - 1) (acc <> ")") r
      Just (c, r) -> go depth (acc <> T.singleton c) r

parseNamedParam :: Text -> Maybe (Text, Maybe (Text, Text))
parseNamedParam inner =
  case T.breakOn "::" inner of
    (lhs, rhs)
      | T.null rhs -> Nothing
      | otherwise ->
          let pName = T.strip lhs
              afterColons = T.strip (T.drop 2 rhs)
           in if not (T.null pName) && T.all isIdentChar pName
                then case T.breakOn "=" afterColons of
                  (tyPart, eqRest)
                    | T.null eqRest -> Just (T.strip tyPart, Nothing)
                    | otherwise ->
                        let tyText = T.strip tyPart
                            defVal = T.strip (T.drop 1 eqRest)
                         in Just (tyText, Just (pName, defVal))
                else Nothing
