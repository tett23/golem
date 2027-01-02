{- | The grammars of colours that a project adds with [code.grammars] of
style.toml (root ADR 0873).
-}
module Golem.Evaluate.Grammars
  ( LoadedGrammars (..),
    grammarPaths,
    loadGrammars,
  )
where

import Control.Monad (forM)
import Data.Bifunctor (first)
import Data.ByteString qualified as BS
import Data.List (nub, sortOn)
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Maybe (fromMaybe, isJust)
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Golem.Evaluate.Version (golemVersion)
import Golem.Highlight (GrammarError (..), GrammarProblem (..), Languages, addGrammar, builtIn, languageOf)
import Golem.Parser.Read (ReadFailure (..), readInfo, readSourceFile)
import Golem.Project.Files (Files (..))
import Golem.Project.Paths (PathError (..), pathErrorMessage)
import Golem.Project.Style.Checks (styleKeySpanAt, styleSpanAt)
import Golem.Project.Style.Types (CodeStyle (..))
import Golem.Syntax
import Toml.Schema (Scope (..))

data LoadedGrammars = LoadedGrammars
  { -- | the errors, and the warnings of the names golem has colours for
    lgDiagnostics :: ![Diagnostic],
    lgLanguages :: !Languages,
    {- | every file named, where the diagnostics point; one that is not there
    has no text, so that the LSP watches it too
    -} lgSources :: !(Map FileId SourceInfo),
    -- | the texts by the paths, inputs of the instance ID
    lgTexts :: !(Map FilePath Text)
  }

-- | The files of [code.grammars], each once: two names may be of one file.
grammarPaths :: CodeStyle -> [FilePath]
grammarPaths = Set.toAscList . Set.fromList . Map.elems . cdGrammars

{- | Reads the files of [code.grammars], used by the book or not, and adds
their languages: the files of the project, the texts of the editor by their
paths, the first FileId of the grammars, and style.toml, where a name and a
missing file are told of (G03446, G03448). An error of a grammar is G03447
in its file.
-}
loadGrammars :: Files -> Map FilePath Text -> FileId -> FileId -> Text -> CodeStyle -> IO LoadedGrammars
loadGrammars files overlay (FileId base) styleFid styleText style = do
  found <- Map.fromList <$> forM (zip [base ..] (grammarPaths style)) (\(n, path) -> (path,) <$> readFrom (FileId n) path)
  let (languages, problems) = foldl' (add found) (builtIn, []) (Map.toAscList (cdGrammars style))
  pure
    LoadedGrammars
      { lgDiagnostics = sortOn ((\sp -> (spanFile sp, spanStart sp)) . diagSpan) (nub problems),
        lgLanguages = languages,
        lgSources = Map.fromList [(fid, source) | (fid, source, _) <- Map.elems found],
        lgTexts = Map.mapMaybe (\(_, _, source) -> either (const Nothing) Just source) found
      }
  where
    readFrom fid path =
      filesResolve files path >>= \case
        Left e -> pure (fid, readInfo path BS.empty, Left (Left e))
        Right rel -> do
          bytes <- maybe (filesRead files rel) (pure . TE.encodeUtf8) (Map.lookup rel overlay)
          pure (fid, readInfo path bytes, first (Right . rfDiagnostics) (readSourceFile fid path bytes))
    add found (languages, problems) (name, path) =
      let atValue = styleSpanAt styleFid styleText [ScopeKey "code", ScopeKey "grammars", ScopeKey name]
          known = [diagnostic "G03446" Warning (styleKeySpanAt styleFid styleText ["code", "grammars"] name) ("言語 " <> name <> " の色分けは golem にあるので、[code.grammars] の行は要りません") | isJust (languageOf builtIn name)]
          failed ds = (languages, problems <> known <> ds)
       in case Map.lookup path found of
            Just (_, _, Left (Left Missing)) -> failed [diagnostic "G03448" Error atValue ("[code.grammars] のファイルがありません: " <> T.pack path)]
            Just (_, _, Left (Left e)) -> failed [diagnostic "G03003" Error atValue (T.pack (pathErrorMessage e <> ": " <> path))]
            Just (_, _, Left (Right ds)) -> failed ds
            Just (fid, info, Right source) -> case addGrammar name source languages of
              Left es -> failed (map (grammarDiagnostic fid info) es)
              Right languages' -> (languages', problems <> known)
            Nothing -> failed []

{- | G03447 where the grammar has the error. A grammar copied from another
version of golem may be one that this one does not read (root ADR 0887).
-}
grammarDiagnostic :: FileId -> SourceInfo -> GrammarError -> Diagnostic
grammarDiagnostic fid info (GrammarError line column problem) = diagnostic "G03447" Error (mkSpan fid at at) (message <> "。この文法は golem " <> golemVersion <> " で読めません。golem と一緒に配られた文法なら、同じ版のものに替えてください")
  where
    at = fromMaybe 0 (lineColToOffset (siLines info) (LineCol (line - 1) (column - 1)))
    message = case problem of
      HaskellCode -> "色分けの文法に、アクションと %{ … }% は書けません"
      NotMemoised directive -> "色分けの文法に、" <> directive <> " は書けません"
      OtherImport path -> "色分けの文法に取り込めるのは Kinds.hpeg だけです: " <> path
      TemplateName name -> "規則の名前が Kinds.hpeg の雛形と同じです: " <> name
      Rejected reason -> "色分けの文法が正しくありません: " <> reason
