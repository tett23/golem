-- | The paths of @import@ of a .emet count from the file that writes them (root ADR 0890).
module ImportPathSpec (importPathTests) where

import Data.ByteString qualified as BS
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Golem.Emet.Gm
import Golem.Emet.Host (SourceProblem (..), noHandlers)
import Golem.Eval.Expr (Env (..), evalExpr, plainEnv)
import Golem.Eval.Functions (FunctionRef (..))
import Golem.Eval.Value (Value (..))
import Golem.Parser (parseAst)
import Golem.Parser.AST qualified as A
import Golem.Syntax
import System.FilePath ((</>))
import Test.Tasty
import Test.Tasty.HUnit

importPathTests :: TestTree
importPathTests =
  testGroup
    "the paths of import (root ADR 0890)"
    [ testCase "root ADR 0890 I1: an import counts from the file that writes it" $ do
        value "fn/a.emet" [("fn/a.emet", uses "lib.emet"), ("fn/lib.emet", lib 1), ("lib.emet", lib 9)] @@?= Right (VNat 1)
        value "fn/a.emet" [("fn/a.emet", uses "./lib.emet"), ("fn/lib.emet", lib 1), ("lib.emet", lib 9)] @@?= Right (VNat 1)
        value "fn/sub/a.emet" [("fn/sub/a.emet", uses "../lib.emet"), ("fn/lib.emet", lib 1), ("lib.emet", lib 9)] @@?= Right (VNat 1)
        value "a.emet" [("a.emet", uses "fn/lib.emet"), ("fn/lib.emet", lib 1), ("lib.emet", lib 9)] @@?= Right (VNat 1)
        -- a file at the same path from the root changes nothing
        value "fn/a.emet" [("fn/a.emet", uses "fn/lib.emet"), ("fn/fn/lib.emet", lib 1), ("fn/lib.emet", lib 9)] @@?= Right (VNat 1),
      testCase "root ADR 0890 I2: a folder of functions moves without changes" $ do
        let folder = [("a.emet", uses "sub/b.emet"), ("sub/b.emet", "import \"../lib.emet\"\npub one :: Nat -> Nat\none n = two n\n"), ("lib.emet", "pub two :: Nat -> Nat\ntwo n = n + 2\n")]
            at dir = value (dir </> "a.emet") [(dir </> path, src) | (path, src) <- folder]
        at "fn" @@?= Right (VNat 2)
        at "other/functions" @@?= Right (VNat 2),
      testCase "root ADR 0890 I4: the hint appears only for a path from the root" $ do
        missing "fn/a.emet" [("fn/a.emet", uses "fn/lib.emet"), ("fn/lib.emet", lib 1)]
          @@?= ["ファイルがありません: fn/fn/lib.emet\n  = import のパスは、書いたファイルから数えます。\"lib.emet\" と書きます"]
        missing "fn/a.emet" [("fn/a.emet", uses "fn/lib.emet"), ("fn/fn/lib.emet", lib 1), ("fn/lib.emet", lib 9)] @@?= []
        missing "fn/a.emet" [("fn/a.emet", uses "fn/lib.emet")] @@?= ["ファイルがありません: fn/fn/lib.emet"],
      testCase "root ADR 0890 I4: the hint writes the shortest path from the file" $ do
        missing "fn/sub/a.emet" [("fn/sub/a.emet", uses "./fn/lib.emet"), ("fn/lib.emet", lib 1)]
          @@?= ["ファイルがありません: fn/sub/fn/lib.emet\n  = import のパスは、書いたファイルから数えます。\"../lib.emet\" と書きます"]
        missing "fn/a.emet" [("fn/a.emet", uses "lib/x/lib.emet"), ("lib/x/lib.emet", lib 1)]
          @@?= ["ファイルがありません: fn/lib/x/lib.emet\n  = import のパスは、書いたファイルから数えます。\"../lib/x/lib.emet\" と書きます"],
      testCase "root ADR 0890 I4: a file already read, a file at the root and a path out of the root" $ do
        missing "fn/a.emet" [("fn/a.emet", "import \"lib.emet\"\n" <> uses "fn/lib.emet"), ("fn/lib.emet", lib 1)]
          @@?= ["ファイルがありません: fn/fn/lib.emet\n  = import のパスは、書いたファイルから数えます。\"lib.emet\" と書きます"]
        missing "a.emet" [("a.emet", uses "lib.emet")] @@?= ["ファイルがありません: lib.emet"]
        missing "fn/a.emet" [("fn/a.emet", uses "../lib.emet"), ("fn/lib.emet", lib 1)] @@?= ["ファイルがありません: lib.emet"],
      testCase "root ADR 0890 I4: the hint is a line below the message" $ do
        let sources = [("fn/a.emet", uses "fn/lib.emet"), ("fn/lib.emet", lib 1)]
            infos = Map.fromList [(fid, SourceInfo path (mkLineIndex (TE.decodeUtf8 bytes))) | (path, (fid, bytes)) <- Map.toList (filesOf sources)]
        (ds, _) <- load "fn/a.emet" sources
        take 2 (T.lines (renderHuman infos [d | d <- ds, diagCode d == DiagnosticCode "G03002"]))
          @?= [ "fn/a.emet:1:1: error[G03002]: ファイルがありません: fn/fn/lib.emet",
                "  = import のパスは、書いたファイルから数えます。\"lib.emet\" と書きます"
              ]
    ]
  where
    uses path = "import \"" <> path <> "\"\npub f :: Nat -> Nat\nf n = one n\n"
    lib n = "pub one :: Nat -> Nat\none n = n + " <> T.pack (show (n :: Int)) <> "\n"

(@@?=) :: (Eq a, Show a) => IO a -> a -> Assertion
act @@?= want = act >>= (@?= want)

filesOf :: [(FilePath, Text)] -> Map FilePath (FileId, BS.ByteString)
filesOf sources = Map.fromList [(path, (FileId i, TE.encodeUtf8 src)) | (i, (path, src)) <- zip [1 ..] sources]

load :: FilePath -> [(FilePath, Text)] -> IO ([Diagnostic], Maybe EmbedProgram)
load root sources = loadEmbedProgram (\path -> pure (maybe (Left MissingFile) Right (Map.lookup path (filesOf sources)))) [root]

-- | The messages of the files that are missing.
missing :: FilePath -> [(FilePath, Text)] -> IO [Text]
missing root sources = do
  (ds, _) <- load root sources
  pure [diagMessage d | d <- ds, diagCode d == DiagnosticCode "G03002"]

-- | The value of the function f of the root at 0, or the errors.
value :: FilePath -> [(FilePath, Text)] -> IO (Either [(DiagnosticCode, Text)] Value)
value root sources = do
  (ds, loaded) <- load root sources
  pure $ case loaded of
    Nothing -> Left (summary ds)
    Just prog ->
      let env = (plainEnv Map.empty Map.empty) {envFunctions = Map.singleton "m" (Loaded (embedFunctionNamespaces noHandlers prog Map.! root))}
       in either (Left . summary . pure) Right (call env)
  where
    summary ds = [(diagCode d, diagMessage d) | d <- ds]
    call env = case parseAst (FileId 9) "[= m.f(0)]\n" of
      (A.File _ [A.Located _ (A.Paragraph [A.Located _ (A.Expr expr)])], _, []) -> evalExpr env expr
      other -> error (show other)
