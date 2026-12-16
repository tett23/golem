{- | golem fmt rewrites the old notation of ruby and index (root ADR 0511
I9) as exercised by the golden from the version before root ADR 0511.
For index entries with old separators, use the output of the old formatter
as input to the current formatter (root ADR 0544).
-}
module FmtRubySpec (fmtRubyTests) where

import Data.ByteString qualified as BS
import Data.ByteString.Lazy qualified as BL
import Data.Map.Strict qualified as Map
import Data.Maybe (fromMaybe)
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Golem.Doc.IR
import Golem.Driver (Evaluated (..), evaluateProject)
import Golem.Eval.File.Context (EvalResult (..))
import Golem.Fmt (FormatResult (..), formatWithOptions)
import Golem.Parser (defaultParserOptions)
import Golem.Project (ProjectFailure (..))
import Golem.Syntax (Diagnostic (..), Profile (..))
import Golem.TestSupport.Manifest (TestManifest (..), manifestToml, testManifest)
import System.FilePath ((</>))
import System.IO.Temp (withSystemTempDirectory)
import Test.Tasty
import Test.Tasty.Golden (goldenVsString)
import Test.Tasty.HUnit (assertFailure)

-- | The manuscripts of the old notation, a paragraph each.
oldManuscripts :: [Text]
oldManuscripts =
  [ "[ruby: 東/京|とう/きょう]",
    "[ruby side=both: 東/京|とう/きょう|Tō/kyō]",
    "[ruby: お/父/さん|/とう/]",
    "[ruby: 五月雨|さみだれ]",
    "[ruby: 漢字|]",
    "[ruby side=after size=0.5zw align=start overhang-side=none: 東/京|とう/きょう]",
    "[ruby: 東|[kenten: とう]]",
    "[ruby: 東/京|[kenten shape=dot: とう]/きょう]",
    "[ruby side=both: 東|とう|[kenten: East]]",
    "[ruby: [bold: 東]/京|とう/きょう]",
    "[ruby: 東京タワー|Tokyo Tower]",
    "[ruby: 字|\"か\\\\な\"]",
    "[ruby: a\\/b|えー]",
    "[ruby: 漢字|かん\\/じ]",
    "[ruby: 第##1##|だいいち]",
    "前[ruby: 東/京|とう/きょう]後",
    "[index reading=くみはん: 組版]",
    "[index reading=くみはん/わぶん: 組版/和文]",
    "[index reading=わぶんくみはん see=組版/和文組版: 和文組版]",
    "[index reading=くみはん/わぶん range=begin: 組版/和文]",
    "[index reading=えー: a\\/b]"
  ]

-- | The rubies and index marks of the paragraphs of the manuscript, as golem-driver evaluates it.
described :: Text -> IO Text
described src = withSystemTempDirectory "golem-0511" $ \tmp -> do
  BS.writeFile (tmp </> "manifest.toml") (TE.encodeUtf8 (manifestToml testManifest {tmChapters = ["a.gm"]}))
  BS.writeFile (tmp </> "style.toml") ""
  -- Keep the golden's original inputs while evaluating the migrated ones.
  let migrated = migratedIndex src <> "\n"
      written = case formatWithOptions defaultParserOptions [] [] migrated of
        Formatted out -> out
        Unformattable _ -> migrated
  BS.writeFile (tmp </> "a.gm") (TE.encodeUtf8 written)
  evaluateProject Dev tmp >>= \case
    Left f -> assertFailure (show (map diagMessage (pfDiagnostics f)))
    Right e ->
      pure (T.unlines (src : filter (not . T.null) [describe x | r <- Map.elems (evResults e), Block _ _ _ (Paragraph _ xs) <- docBlocks (erDocument r), x <- xs]))

-- | Output of the pre-v1 formatter for the old two-level examples.
migratedIndex :: Text -> Text
migratedIndex = \case
  "[index reading=くみはん/わぶん: 組版/和文]" ->
    "[index reading=くみはん sub=和文 sub-reading=わぶん: 組版]"
  "[index reading=わぶんくみはん see=組版/和文組版: 和文組版]" ->
    "[index reading=わぶんくみはん see=組版 see-sub=和文組版: 和文組版]"
  "[index reading=くみはん/わぶん range=begin: 組版/和文]" ->
    "[index reading=くみはん sub=和文 sub-reading=わぶん range=begin: 組版]"
  src -> src

-- | A ruby segment that has a reading, or an index mark; nothing for the rest.
describe :: Inline -> Text
describe = \case
  Ruby _ _ a ->
    let o = raOptions a
     in "  ruby " <> T.intercalate " " [plain (raBase a), raReading a, fromMaybe "-" (raOtherReading a), shown (roReadingKenten o), shown (roOtherKenten o), sideOf (roSide o), shown (roOverhangSide o), shown (roSize o), shown (roAlign o)]
  IndexMark _ (IndexEntry ts rs k) -> "  index " <> T.intercalate "|" ts <> " " <> T.intercalate "|" rs <> " " <> kindOf k
  _ -> ""
  where
    sideOf = \case
      RubyAfter -> "after"
      RubyBefore -> "before"
    kindOf = \case
      IndexSee _ target -> "see " <> T.intercalate "|" target
      other -> shown other

-- | The base of a ruby without its spans.
plain :: [InlineNoRuby] -> Text
plain = T.concat . map one
  where
    one = \case
      Text _ t -> t
      CharStyle _ s xs -> "<" <> s <> ">" <> plain xs <> "</" <> s <> ">"
      Number _ n _ -> "#" <> shown n
      x -> shown x

shown :: (Show a) => a -> Text
shown = T.pack . show

fmtRubyTests :: TestTree
fmtRubyTests =
  goldenVsString
    "root ADR 0544 I2: migrated index terms and legacy rubies keep the recorded evaluation"
    "test/golden/adr-0511-i9.txt"
    (BL.fromStrict . TE.encodeUtf8 . T.concat <$> mapM described oldManuscripts)
