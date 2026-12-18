module EmbedSpec (embedTests) where

import Control.Exception (bracket)
import Control.Monad (forM_, when)
import Data.Map.Strict qualified as Map
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.IO qualified as TIO
import Golem.Doc.IR qualified as D
import Golem.Emet (Result (..))
import Golem.Emet.Embed
import Golem.Emet.IR qualified as IR
import Golem.Eval.Value (Value (..))
import Support qualified as S
import System.Directory (doesFileExist, listDirectory)
import System.FilePath ((</>))
import Test.Tasty
import Test.Tasty.HUnit

withEntry :: FilePath -> Map.Map FilePath Text -> (EmbedEntry -> IO a) -> IO a
withEntry entryPath files action = do
  res <- loadEntry entryPath files
  case res of
    Left err -> assertFailure ("loadEntry failed unexpectedly: " <> show err)
    Right entry -> bracket (pure entry) closeEntry action

embedTests :: TestTree
embedTests =
  testGroup
    "root ADR 0659: embedded tett23/emet"
    [ testCase "I1: empty .emet sees prelude without diagnostics" $ do
        withEntry "src/main.emet" (Map.singleton "src/main.emet" "") $ \_ -> pure (),
      testCase "I1: prelude functions are visible without explicit golem:: import" $ do
        let src =
              T.unlines
                [ "pub greet :: String -> Inlines",
                  "greet s = inline::text s"
                ]
        withEntry "src/main.emet" (Map.singleton "src/main.emet" src) $ \entry -> do
          res <- callEntry entry "greet" [ArgString "hello"]
          case res of
            Right (ValInlines [D.Text _ "hello"]) -> pure ()
            other -> assertFailure ("unexpected result: " <> show other),
      testCase "I2: import golem::prelude () disables auto-prelude" $ do
        let src =
              T.unlines
                [ "import golem::prelude ()",
                  "",
                  "pub f :: String -> List Inline",
                  "f s = inline::text s"
                ]
        res <- loadEntry "src/main.emet" (Map.singleton "src/main.emet" src)
        case res of
          Left (EmbedLoadFailed diags) ->
            assertBool "expected diagnostics when prelude is opted out" (not (null diags))
          Left err -> assertFailure ("unexpected error: " <> show err)
          Right entry -> closeEntry entry >> assertFailure "expected loadEntry to fail",
      testCase "I2: import golem::prelude () with import golem::inline exposes inline only" $ do
        let src =
              T.unlines
                [ "import golem::prelude ()",
                  "import golem::inline",
                  "",
                  "pub ok :: String -> String",
                  "ok s = inline::plain (inline::text s)"
                ]
        withEntry "src/main.emet" (Map.singleton "src/main.emet" src) $ \entry -> do
          res <- callEntry entry "ok" [ArgString "abc"]
          res @?= Right (ValString "abc"),
      testCase "I2: import golem::inline::{text} exposes only text" $ do
        let src =
              T.unlines
                [ "import golem::inline::{text}",
                  "import golem::types::*",
                  "",
                  "pub ok :: String -> List Inline",
                  "ok s = text s"
                ]
        withEntry "src/main.emet" (Map.singleton "src/main.emet" src) $ \entry -> do
          res <- callEntry entry "ok" [ArgString "x"]
          case res of
            Right (ValInlines [D.Text _ "x"]) -> pure ()
            other -> assertFailure ("unexpected result: " <> show other),
      testCase "I1, I2: closure file without golem:: import keeps auto-prelude when entry opts out" $ do
        let mainSrc =
              T.unlines
                [ "import golem::prelude ()",
                  "import \"./helper.emet\"",
                  "",
                  "pub run :: String -> String",
                  "run s = wrap s"
                ]
            helperSrc =
              T.unlines
                [ "pub wrap :: String -> String",
                  "wrap s = inline::plain (inline::text s)"
                ]
        withEntry
          "src/main.emet"
          (Map.fromList [("src/main.emet", mainSrc), ("src/helper.emet", helperSrc)])
          $ \entry -> do
            res <- callEntry entry "run" [ArgString "ok"]
            res @?= Right (ValString "ok"),
      testCase "I3: diagnostic on line 1 preserves line 1" $ do
        let src = "bad :: Int\nbad = \"not an int\"\n"
        res <- loadEntry "src/main.emet" (Map.singleton "src/main.emet" src)
        case res of
          Left (EmbedLoadFailed (d : _)) -> edLine d @?= 2
          Left err -> assertFailure ("expected load failure, got: " <> show err)
          Right entry -> closeEntry entry >> assertFailure "expected load failure, got Right",
      testCase "I3: trailing -- comment without LF does not swallow appended prelude" $ do
        let src = "pub f :: String -> Inlines\nf s = inline::text s\n-- trailing comment"
        withEntry "src/main.emet" (Map.singleton "src/main.emet" src) $ \entry -> do
          res <- callEntry entry "f" [ArgString "hi"]
          case res of
            Right (ValInlines [D.Text _ "hi"]) -> pure ()
            other -> assertFailure ("unexpected result: " <> show other),
      testCase "I3: unclosed string at EOF reports diagnostic inside user file" $ do
        let src = "pub s :: String\ns = \"unclosed"
        res <- loadEntry "src/main.emet" (Map.singleton "src/main.emet" src)
        case res of
          Left (EmbedLoadFailed (d : _)) -> assertBool "line <= 2" (edLine d <= 2)
          Left err -> assertFailure ("expected load failure, got: " <> show err)
          Right entry -> closeEntry entry >> assertFailure "expected load failure, got Right",
      testCase "I4: diagnostic on appended prelude lines relocates to end of user file" $ do
        let src = "pub data Inline = UserInline String"
            d = EmbedDiagnostic "emet/E03009" "Error" "conflict" "src/main.emet" 5 1
            relocated = relocateDiagnostic src d
        edLine relocated @?= 1
        edColumn relocated @?= T.length src + 1,
      testCase "I5: repeated calls with same arguments are deterministic" $ do
        let src =
              T.unlines
                [ "pub f :: String -> Inlines",
                  "f s = inline::style :em (inline::text s)"
                ]
        withEntry "src/main.emet" (Map.singleton "src/main.emet" src) $ \entry -> do
          r1 <- callEntry entry "f" [ArgString "same"]
          r2 <- callEntry entry "f" [ArgString "same"]
          r1 @?= r2,
      testCase "I6: user-defined Inline returned from callEntry is rejected as unconvertible" $ do
        let src =
              T.unlines
                [ "import golem::prelude ()",
                  "",
                  "pub data Inline = UserText String",
                  "",
                  "pub mk :: String -> Inline",
                  "mk s = UserText s"
                ]
        withEntry "src/main.emet" (Map.singleton "src/main.emet" src) $ \entry -> do
          res <- callEntry entry "mk" [ArgString "x"]
          case res of
            Left (EmbedUnconvertibleData "Inline" _) -> pure ()
            other -> assertFailure ("expected EmbedUnconvertibleData, got: " <> show other),
      testCase "I7: golem::inline pure functions match golem-emet Golem.Inline" $ do
        let emetSrc =
              T.unlines
                [ "pub mkText :: String -> Inlines",
                  "mkText s = inline::text s",
                  "",
                  "pub mkRuby :: String -> String -> Inlines",
                  "mkRuby r b = inline::ruby r (inline::text b)",
                  "",
                  "pub mkPlain :: String -> String",
                  "mkPlain s = inline::plain (inline::ruby \"r\" (inline::text s))"
                ]
            oldSrc =
              T.unlines
                [ "import Golem.Inline",
                  "mkText :: String -> Inlines",
                  "mkText s = Inline.text s",
                  "mkRuby :: String -> String -> Inlines",
                  "mkRuby r b = Inline.ruby r (Inline.text b)",
                  "mkPlain :: String -> String",
                  "mkPlain s = Inline.plain (Inline.ruby \"r\" (Inline.text s))"
                ]
        withEntry "src/main.emet" (Map.singleton "src/main.emet" emetSrc) $ \entry -> do
          forM_ ["", "a", "ab"] $ \input -> do
            newText <- callEntry entry "mkText" [ArgString input]
            oldTextRes <- S.call oldSrc "mkText" [S.str input] >>= S.ok
            oldInlines <- either (assertFailure . T.unpack) pure (IR.decodeInlines IR.emptyCarried S.callSpan oldTextRes)
            case newText of
              Right (ValInlines xs) -> map stripInlineSpan xs @?= map stripInlineSpan oldInlines
              other -> assertFailure ("unexpected mkText: " <> show other)

            newPlain <- callEntry entry "mkPlain" [ArgString input]
            oldPlain <- S.call oldSrc "mkPlain" [S.str input] >>= S.ok
            case (newPlain, oldPlain) of
              (Right (ValString ns), RPrim (VString os)) -> ns @?= os
              other -> assertFailure ("unexpected mkPlain: " <> show other),
      testCase "I8: emet diagnostic codes are prefixed with emet/E" $ do
        let src = "bad :: Int\nbad = \"str\"\n"
        res <- loadEntry "src/main.emet" (Map.singleton "src/main.emet" src)
        case res of
          Left (EmbedLoadFailed (d : _)) ->
            assertBool ("expected emet/E prefix, got " <> T.unpack (edCode d)) ("emet/E" `T.isPrefixOf` edCode d)
          Left err -> assertFailure ("expected load failure, got: " <> show err)
          Right entry -> closeEntry entry >> assertFailure "expected load failure, got Right",
      testCase "I9: built-in emet effects (Time, File) are rejected at loadEntry time even in unused branches" $ do
        let src =
              T.unlines
                [ "pub f :: String -> <Time> String",
                  "f s = if False then perform Time.now () else s"
                ]
        res <- loadEntry "src/main.emet" (Map.singleton "src/main.emet" src)
        case res of
          Left (EmbedLoadFailed diags) ->
            assertBool "expected diagnostic for disallowed Time effect" (not (null diags))
          Left err -> assertFailure ("unexpected error: " <> show err)
          Right entry -> closeEntry entry >> assertFailure "expected loadEntry to reject Time effect",
      testCase "P1: Golem host effect GolemSetting callbacks work from embedded emet" $ do
        let src =
              T.unlines
                [ "import golem_host",
                  "import golem::setting::*",
                  "",
                  "pub mode :: Unit -> <GolemSetting> String",
                  "mode _ = case writingMode () of {",
                  "  Vertical -> \"Vertical\"",
                  "  Horizontal -> \"Horizontal\"",
                  "}"
                ]
        withEntry "src/main.emet" (Map.singleton "src/main.emet" src) $ \entry -> do
          res <- callEntry entry "mode" [ArgUnit]
          res @?= Right (ValString "Horizontal"),
      testCase "root_adr0730_i1_export_kind_and_alias_resolution" $ do
        let src =
              T.unlines
                [ "@inline(\"em-note\")",
                  "pub makeNote :: String -> List Inline",
                  "makeNote s = inline::text s",
                  "",
                  "pub paraFallback :: String -> List Block",
                  "paraFallback s = block::paragraph (inline::text s)",
                  "",
                  "@filter",
                  "pub rewriteInlines :: List Inline -> List Inline",
                  "rewriteInlines xs = xs",
                  "",
                  "pub helper :: Int -> Int",
                  "helper n = n + 1"
                ]
        withEntry "src/main.emet" (Map.singleton "src/main.emet" src) $ \entry -> do
          let resolved = mapM resolveExportKind (entryExports entry)
          case resolved of
            Left err -> assertFailure ("resolveExportKind failed: " <> show err)
            Right items -> do
              let byName = Map.fromList [(reSourceName r, (rePublicName r, reKind r)) | Just r <- items]
              Map.lookup "makeNote" byName @?= Just ("em-note", ExportInline)
              Map.lookup "paraFallback" byName @?= Just ("paraFallback", ExportBlock)
              Map.lookup "rewriteInlines" byName @?= Just ("rewriteInlines", ExportFilter)
              Map.lookup "helper" byName @?= Nothing,
      testCase "root_adr0730_i2_named_args_and_default_values" $ do
        let src =
              T.unlines
                [ "@inline(\"tag\")",
                  "@defaults(label = \"note\", suffix = \"!\")",
                  "pub tagText :: String -> String -> List Inline",
                  "tagText label suffix = inline::text (label ++ \":\" ++ suffix)"
                ]
        withEntry "src/main.emet" (Map.singleton "src/main.emet" src) $ \entry -> do
          res1 <- callEntryNamed entry "tag" [] [("label", ArgString "warn")]
          case res1 of
            Right (ValInlines [D.Text _ "warn:!"]) -> pure ()
            other -> assertFailure ("expected warn:!, got: " <> show other)
          res2 <- callEntryNamed entry "tag" [] [("unknown", ArgString "x")]
          case res2 of
            Left (EmbedCallFailed _ (d : _)) ->
              assertBool ("expected G03xxx, got " <> T.unpack (edCode d)) ("G03" `T.isPrefixOf` edCode d)
            other -> assertFailure ("expected boundary diagnostic for unknown arg, got: " <> show other),
      testCase "root_adr0731_i3_diagnostic_code_table_disjoint" $ do
        let boundaryCodes :: Set.Set Text
            boundaryCodes =
              Set.fromList ["G03003", "G03401", "G03402", "G03403", "E06130", "E06131", "E06132", "E06133", "E06134"]
            legacyCodes :: Set.Set Text
            legacyCodes =
              Set.fromList ["E01105", "E02103", "E05104", "E05109"]
            emetSampleCodes :: Set.Set Text
            emetSampleCodes =
              Set.fromList ["emet/E01001", "emet/E01009", "emet/E01014", "emet/E02101", "emet/E02103"]
        assertBool "emet/ codes must not intersect boundary codes" (Set.disjoint emetSampleCodes boundaryCodes)
        assertBool "emet/ codes must not intersect legacy codes" (Set.disjoint emetSampleCodes legacyCodes)
        assertBool "boundary codes must not intersect legacy codes" (Set.disjoint boundaryCodes legacyCodes),
      testCase "root_adr0731_a2_all_repo_emet_files_load_via_embed" $ do
        let recipesRoot = "../../extensions/recipes"
        dirs <- listDirectory recipesRoot
        forM_ dirs $ \dir -> do
          let recipePath = recipesRoot </> dir </> "recipe.emet"
          exists <- doesFileExist recipePath
          when exists $ do
            src <- TIO.readFile recipePath
            withEntry "recipe.emet" (Map.singleton "recipe.emet" src) $ \entry ->
              assertBool ("expected exports for " <> dir) (not (null (entryExports entry))),
      testCase "root_adr0732_i2_step_and_expanded_size_limits" $ do
        let src =
              T.unlines
                [ "pub spin :: Nat -> Nat",
                  "spin n = spin (n + 1)",
                  "",
                  "pub big :: Int -> List Int",
                  "big n = List.range 1 n"
                ]
        withEntry "src/main.emet" (Map.singleton "src/main.emet" src) $ \entry -> do
          let stepCfg = defaultEmbedCallConfig {eccStepLimit = Just 50}
          stepRes <- callEntryWithConfig entry stepCfg "spin" [ArgNat 0]
          case stepRes of
            Left (EmbedCallFailed _ ds) ->
              assertBool ("expected E04100, got " <> show ds) (any (\d -> edCode d == "emet/E04100") ds)
            other -> assertFailure ("expected step limit failure, got: " <> show other)
          let spreadCfg = defaultEmbedCallConfig {eccMaxReturnSpread = Just 20}
          spreadRes <- callEntryWithConfig entry spreadCfg "big" [ArgInt 100]
          case spreadRes of
            Left (EmbedCallFailed _ ds) ->
              assertBool ("expected E04107, got " <> show ds) (any (\d -> edCode d == "emet/E04107") ds)
            other -> assertFailure ("expected spread limit failure, got: " <> show other)
    ]
  where
    stripInlineSpan = \case
      D.Text _ s -> D.Text S.callSpan s
      other -> other
