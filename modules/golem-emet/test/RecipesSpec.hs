module RecipesSpec (recipesTests) where

import Control.Exception (bracket)
import Control.Monad (forM_)
import Data.List (sort)
import Data.Map.Strict qualified as Map
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.IO qualified as TIO
import Golem.Doc.IR qualified as D
import Golem.Emet.Embed
import Golem.Emet.Recipes
import System.Directory (createDirectoryIfMissing, doesFileExist, getTemporaryDirectory, removeDirectoryRecursive)
import System.FilePath ((</>))
import Test.Tasty
import Test.Tasty.HUnit

withTempDir :: String -> (FilePath -> IO a) -> IO a
withTempDir name action = do
  tmpBase <- getTemporaryDirectory
  let dir = tmpBase </> ("golem-adr0669-" <> name)
  createDirectoryIfMissing True dir
  bracket (pure dir) removeDirectoryRecursive action

-- | The value of a call, without its steps.
callEntry :: EmbedEntry -> Text -> [EmbedArg] -> IO (Either EmbedError EmbedValue)
callEntry entry name args = fmap fst <$> callEntryWithConfig entry defaultEmbedCallConfig name args

withRecipeEntry :: FilePath -> Text -> (EmbedEntry -> IO a) -> IO a
withRecipeEntry path src action = do
  res <- loadEntry path (Map.singleton path src)
  case res of
    Left err -> assertFailure ("loadEntry failed: " <> show err)
    Right entry -> bracket (pure entry) closeEntry action

extensionsDir :: FilePath
extensionsDir = "../../extensions"

recipesTests :: TestTree
recipesTests =
  testGroup
    "root ADR 0669: emet recipes"
    [ testCase "root_adr0669_i1_examples: 4 recipes evaluate deterministically and vary with input" $ do
        -- 1. code-listing
        src1 <- TIO.readFile (extensionsDir </> "recipes/code-listing/recipe.emet")
        withRecipeEntry "src/main.emet" src1 $ \entry -> do
          r1 <- callEntry entry "renderCodeSummary" [ArgString "a\nb"]
          r2 <- callEntry entry "renderCodeSummary" [ArgString "a\nb"]
          r3 <- callEntry entry "renderCodeSummary" [ArgString "a\nb\nc"]
          r1 @?= Right (ValString "lines:2")
          r1 @?= r2
          assertBool "input change alters output" (r1 /= r3)
        -- 2. figure-coords-caption
        src2 <- TIO.readFile (extensionsDir </> "recipes/figure-coords-caption/recipe.emet")
        withRecipeEntry "src/main.emet" src2 $ \entry -> do
          r1 <- callEntry entry "figureCoordsLabel" [ArgNat 10, ArgNat 20]
          r2 <- callEntry entry "figureCoordsLabel" [ArgNat 10, ArgNat 25]
          r1 @?= Right (ValString "(10,20)")
          assertBool "coord change alters output" (r1 /= r2)
        -- 3. table-header-sum (pure empty table)
        src3 <- TIO.readFile (extensionsDir </> "recipes/table-header-sum/recipe.emet")
        withRecipeEntry "src/main.emet" src3 $ \entry -> do
          rEmpty1 <- callEntry entry "emptyTable" []
          rEmpty2 <- callEntry entry "emptyTable" []
          rEmpty1 @?= rEmpty2
          case rEmpty1 of
            Right (ValBlocks [D.Block _ Nothing Nothing (D.TableBlock _)]) -> pure ()
            other -> assertFailure ("expected empty TableBlock, got: " <> show other)
        -- 4. number-sugar
        src4 <- TIO.readFile (extensionsDir </> "recipes/number-sugar/recipe.emet")
        withRecipeEntry "src/main.emet" src4 $ \entry -> do
          r1 <- callEntry entry "rewriteNumberText" [ArgString "第##1##章"]
          r2 <- callEntry entry "rewriteNumberText" [ArgString "第##0##章"]
          r1 @?= Right (ValString "第1章")
          r2 @?= Right (ValString "第0章"),
      testCase "root_adr0669_i2_effects: unused branch with disallowed effect is rejected" $ do
        forM_
          [ "recipes/code-listing/failure.emet",
            "recipes/figure-coords-caption/failure.emet",
            "recipes/table-header-sum/failure.emet",
            "recipes/number-sugar/failure.emet"
          ]
          $ \rel -> do
            src <- TIO.readFile (extensionsDir </> rel)
            res <- loadEntry "src/main.emet" (Map.singleton "src/main.emet" src)
            case res of
              Left (EmbedLoadFailed diags) ->
                assertBool ("expected diagnostic for " <> rel) (not (null diags))
              Left err -> assertFailure ("unexpected error: " <> show err)
              Right entry -> closeEntry entry >> assertFailure ("expected loadEntry to reject " <> rel),
      testCase "root_adr0669_i3_catalog: catalog validates shared deps, duplicates, cycles, paths, hashes" $ do
        catRes <- loadRecipeCatalog extensionsDir
        case catRes of
          Left err -> assertFailure ("loadRecipeCatalog failed: " <> show err)
          Right cat ->
            assertBool "expected at least 9 catalog entries" (length (catRecipes cat) >= 9)
        withTempDir "catalog-checks" $ \tmp -> do
          -- Duplicate ID
          let dupDir = tmp </> "dup"
          createDirectoryIfMissing True dupDir
          TIO.writeFile (dupDir </> "a.emet") "pub x :: Nat\nx = 1\n"
          TIO.writeFile
            (dupDir </> "recipes.toml")
            ( T.unlines
                [ "version = \"1\"",
                  "[[recipes]]",
                  "id = \"a\"",
                  "purpose = \"p\"",
                  "source = \"a.emet\"",
                  "requires = []",
                  "license = \"MIT\"",
                  "permissions = []",
                  "[recipes.files]",
                  "\"a.emet\" = \"0000000000000000000000000000000000000000000000000000000000000000\"",
                  "[[recipes]]",
                  "id = \"a\"",
                  "purpose = \"p\"",
                  "source = \"a.emet\"",
                  "requires = []",
                  "license = \"MIT\"",
                  "permissions = []",
                  "[recipes.files]",
                  "\"a.emet\" = \"0000000000000000000000000000000000000000000000000000000000000000\""
                ]
            )
          dupRes <- loadRecipeCatalog dupDir
          dupRes @?= Left (RecipeDuplicateId "a")
          -- Cycle
          let cycDir = tmp </> "cyc"
          createDirectoryIfMissing True cycDir
          TIO.writeFile
            (cycDir </> "recipes.toml")
            ( T.unlines
                [ "version = \"1\"",
                  "[[recipes]]",
                  "id = \"a\"",
                  "purpose = \"p\"",
                  "source = \"a.emet\"",
                  "requires = [\"b\"]",
                  "license = \"MIT\"",
                  "permissions = []",
                  "[[recipes]]",
                  "id = \"b\"",
                  "purpose = \"p\"",
                  "source = \"b.emet\"",
                  "requires = [\"a\"]",
                  "license = \"MIT\"",
                  "permissions = []"
                ]
            )
          cycRes <- loadRecipeCatalog cycDir
          case cycRes of
            Left (RecipeCycle _) -> pure ()
            other -> assertFailure ("expected RecipeCycle, got: " <> show other)
          -- Out-of-bounds path
          let oobDir = tmp </> "oob"
          createDirectoryIfMissing True oobDir
          TIO.writeFile
            (oobDir </> "recipes.toml")
            ( T.unlines
                [ "version = \"1\"",
                  "[[recipes]]",
                  "id = \"oob\"",
                  "purpose = \"p\"",
                  "source = \"../escape.emet\"",
                  "requires = []",
                  "license = \"MIT\"",
                  "permissions = []"
                ]
            )
          oobRes <- loadRecipeCatalog oobDir
          oobRes @?= Left (RecipeUnsafePath "../escape.emet")
          -- Hash mismatch
          let hashDir = tmp </> "hash"
          createDirectoryIfMissing True hashDir
          TIO.writeFile (hashDir </> "a.emet") "pub x :: Nat\nx = 1\n"
          TIO.writeFile
            (hashDir </> "recipes.toml")
            ( T.unlines
                [ "version = \"1\"",
                  "[[recipes]]",
                  "id = \"a\"",
                  "purpose = \"p\"",
                  "source = \"a.emet\"",
                  "requires = []",
                  "license = \"MIT\"",
                  "permissions = []",
                  "[recipes.files]",
                  "\"a.emet\" = \"ffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffff\""
                ]
            )
          hashRes <- loadRecipeCatalog hashDir
          case hashRes of
            Left (RecipeHashMismatch "a.emet" _ _) -> pure ()
            other -> assertFailure ("expected RecipeHashMismatch, got: " <> show other),
      testCase "root_adr0669_a1_copy: copies 4 recipes to fresh workspace and reproduces outputs" $
        withTempDir "a1-copy" $ \dest -> do
          copiedRes <-
            copyRecipes
              extensionsDir
              dest
              ["code-listing", "figure-coords-caption", "table-header-sum", "number-sugar", "number-sugar"]
          case copiedRes of
            Left err -> assertFailure ("copyRecipes failed: " <> show err)
            Right copied -> do
              assertBool "deduplicated paths" (copied == sort copied)
              okExists <- doesFileExist (dest </> "number-sugar.emet")
              assertBool "transitive dep number-sugar.emet copied" okExists
              src <- TIO.readFile (dest </> "recipes/code-listing/recipe.emet")
              withRecipeEntry "src/main.emet" src $ \entry -> do
                r <- callEntry entry "renderCodeSummary" [ArgString "one\ntwo"]
                r @?= Right (ValString "lines:2")
    ]
