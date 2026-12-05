-- | Select the actual font files before producing an embedded output (root ADR 0587).
module Golem.Driver.FontEmbedding (fontEmbeddingPlans) where

import Control.Applicative ((<|>))
import Control.Exception (IOException, try)
import Data.List (nub)
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Maybe (fromMaybe, isJust)
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Text qualified as T
import Golem.Font (Font, FontError (..), loadFont)
import Golem.Project.Files (Files (..))
import Golem.Project.Paths (normalizeRelative)
import Golem.Project.Style.Types
  ( FontEmbedding (..),
    FontRole (..),
    FontEmbeddingSelection (..),
    Style (..),
    UnicodeFontRule (..),
    fontEmbeddingSides,
  )
import Golem.Syntax (Diagnostic, FileId, Severity (Error), SrcSpan, diagnostic, mkSpan)

-- | Each side retains the path and license from the same candidate.
data Face = Face
  { facePath :: FilePath,
    faceLicense :: Maybe FilePath,
    facePolicy :: Maybe FontEmbedding
  }

faces :: FontRole -> [(Text, Face)]
faces fr =
  [ (side, Face path license policy)
  | ((side, Just path, policy), license) <- zip (fontEmbeddingSides fr) [frJaLicense fr, frLatinLicense fr]
  ]

setFaces :: Maybe Face -> Maybe Face -> FontRole -> FontRole
setFaces ja latin fr =
  fr
    { frJa = facePath <$> ja,
      frLatin = facePath <$> latin,
      frJaLicense = ja >>= faceLicense,
      frLatinLicense = latin >>= faceLicense
    }

fontEmbeddingPlans :: Files -> FileId -> Style -> [Text] -> [(Text, SrcSpan, Text)] -> (Text -> Bool) -> [Text] -> IO (Map Text (Style, [Diagnostic]))
fontEmbeddingPlans files fid style used scoped needsBase targets
  | null targets = pure Map.empty
  | otherwise = do
      inventory <- Map.fromList <$> traverse inspect paths
      availableLicenses <- Set.fromList . map fst . filter (either (const False) (const True) . snd) <$> traverse (\p -> (p,) <$> filesResolve files p) licensePaths
      let identity p = maybe (either (const p) id (normalizeRelative p)) fst (Map.lookup p inventory)
          policies = Map.fromListWith (<>) [(identity (facePath face), [policy]) | face <- allFaces, Just policy <- [facePolicy face]]
          policyOf face = facePolicy face <|> (listFirst =<< Map.lookup (identity (facePath face)) policies)
          conflicts =
            nub
              [ problemAt policy "同じフォントファイルに異なる埋め込み許可があります: " path
              | face <- allFaces,
                let path = facePath face,
                Just policy <- [facePolicy face],
                other <- Map.findWithDefault [] (identity path) policies,
                feAllow other /= feAllow policy
              ]
          makePlan target =
            let arguments = [(at, candidate) | (t, at, candidate) <- scoped, t == target]
                selected = Map.mapWithKey (selectRole target policyOf inventory availableLicenses arguments (needsBase target)) roles
                scopeRoles = Map.unions [rs | (_, _, rs) <- Map.elems selected]
             in ( style {stFonts = Map.map (\(fr, _, _) -> fr) selected, stFontEmbeddingSelection = Just (FontEmbeddingSelection target scopeRoles)},
                  conflicts <> concat [ds | (_, ds, _) <- Map.elems selected]
                )
      pure (Map.fromList [(t, makePlan t) | t <- targets])
  where
    roles = stFonts style
    allFaces = concatMap (map snd . faces) (Map.elems roles)
    paths = nub (map facePath allFaces <> [ufFont u | fr <- Map.elems roles, u <- frUnicodeFonts fr])
    licensePaths = nub [p | face <- allFaces, Just p <- [faceLicense face]]
    inspect path = do
      resolved <- filesResolve files path
      case resolved of
        Left _ -> pure (path, (path, Left "ファイルがありません"))
        Right rel -> do
          loaded <- try (filesRead files rel >>= loadFont) :: IO (Either IOException (Either FontError Font))
          pure (path, (rel, case loaded of
            Left _ -> Left "ファイルを読み込めません"
            Right (Left (EmbeddingRestricted fsType)) -> Left ("fsType " <> T.pack (show fsType) <> " が埋め込みを禁じています")
            Right (Left _) -> Left "フォントを解釈できません"
            Right (Right _) -> Right ()))
    problemAt policy message path =
      diagnostic "G08124" Error (fromMaybe (mkSpan fid 0 0) (feAllowSite policy)) (message <> T.pack path)
    listFirst [] = Nothing
    listFirst (x : _) = Just x
    selectRole target policyOf inventory availableLicenses arguments needsNormal role fr =
      let (ja, jaErrors, jaRoles) = select "ja"
          (latin, latinErrors, latinRoles) = select "latin"
          (unicode, unicodeErrors) = unzip (map selectOverride (frUnicodeFonts fr))
          override fr' = fr' {frUnicodeFonts = [u | Just u <- unicode]}
       in (override (setFaces ja latin fr), jaErrors <> latinErrors <> concat unicodeErrors, Map.fromList (jaRoles <> latinRoles))
      where
        select side = case lookup side (faces fr) of
          Nothing -> (Nothing, [], [])
          Just original
            | target == "pdf" && not (isJust (policyOf original)) && (null arguments || not (restricted original)) -> (Just original, [], [])
            | not (isJust (policyOf original)) && not (restricted original) -> (Just original, [], [])
            | role `notElem` used ->
                let neededScope = any ((== role) . snd) arguments
                 in (if neededScope && checkFace True original == Right () then Just original else Nothing, [], [])
            | Right () <- checkFace False original -> (Just original, [], [])
            | otherwise ->
                let candidates = maybe [] (Map.findWithDefault [] target . feFallback) (policyOf original)
                    checked = [(name, checkCandidate side name) | name <- candidates]
                    local = [(name, checkCandidate side name) | (_, name) <- arguments]
                    validLocal = [face | (_, Right face) <- local]
                    scopes =
                      [ ((role, name, side == "latin"), name)
                      | (name, Right _) <- local
                      ]
                 in case [face | (_, Right face) <- checked] of
                      face : _ -> (Just face, [], scopes)
                      []
                        | not needsNormal,
                          length validLocal == length arguments,
                          face : _ <- validLocal -> (Just face, [], scopes)
                        | otherwise -> (Nothing, [denial original checked (if needsNormal then Nothing else listFirst arguments)], scopes)
        selectOverride rule
          | target /= "pdf" = (Just rule, [])
          | Just p <- policyOf original, target `Set.notMember` feAllow p =
              let candidates = Map.findWithDefault [] target (feFallback p)
                  checked = [(name, checkCandidate "ja" name) | name <- candidates]
               in case [facePath f | (_, Right f) <- checked] of
                    path : _ -> (Just rule {ufFont = path}, [])
                    [] | role `elem` used -> (Nothing, [denial original checked Nothing])
                    [] -> (Nothing, [])
          | otherwise = (Just rule, [])
          where
            original = Face (ufFont rule) Nothing Nothing
        checkCandidate side name = do
          candidate <- maybe (Left "対応するフォントファイルがありません") Right (Map.lookup name roles >>= candidateFace side)
          checkFace True candidate
          pure candidate
        candidateFace side fr' =
          let names = faces fr'
           in lookup side names <|> listFirst (map snd names)
        restricted face = case Map.lookup (facePath face) inventory of
          Just (_, Left reason) -> "fsType " `T.isPrefixOf` reason
          _ -> False
        checkFace explicit face = do
          case policyOf face of
            Nothing | explicit -> Left "埋め込みの許可を明記していません"
            Just p | target `Set.notMember` feAllow p -> Left "出力先への埋め込みを許可していません"
            _ -> Right ()
          maybe (Left "フォントファイルがありません") snd (Map.lookup (facePath face) inventory)
          if target == "pdf"
            then Right ()
            else case faceLicense face of
              Nothing -> Left "ライセンス文書を指定していません"
              Just license
                | license `Set.member` availableLicenses -> Right ()
                | otherwise -> Left ("ライセンス文書がありません: " <> T.pack license)
        denial original checked attemptedInline =
          diagnostic "G08124" Error at
            (target <> " にフォントを埋め込めません: " <> T.pack (facePath original) <> "（" <> reason <> "）" <> detail)
          where
            reason = either id (const "埋め込み不可") (checkFace False original)
            at = fromMaybe (mkSpan fid 0 0) $
              (fst <$> attemptedInline) <|> do
                policy <- policyOf original
                Map.lookup target (feFallbackSites policy) <|> feAllowSite policy
            pending = maybe [] (\(_, name) -> [(name, checkCandidate "ja" name)]) attemptedInline
            detail = T.concat ["、" <> role' <> "（" <> why <> "）" | (role', Left why) <- pending <> checked]
