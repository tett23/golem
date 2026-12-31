module EmbedSpec (embedTests) where

import Codec.CBOR.Term (Term (..))
import Control.Exception (bracket)
import Control.Monad (filterM, forM_, when)
import Data.ByteString qualified as BS
import Data.ByteString.Unsafe qualified as BU
import Data.IORef (modifyIORef', newIORef, readIORef)
import Data.List (nub, sort)
import Data.Map.Strict qualified as Map
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.IO qualified as TIO
import Foreign.Marshal.Alloc (alloca, free)
import Foreign.Ptr (castPtr, nullPtr)
import Foreign.Storable (peek)
import Golem.Doc.Cbor (blocksTerm)
import Golem.Doc.IR qualified as D
import Golem.Emet.Embed
import Golem.Emet.Embed.Prelude (golemPreludeFiles)
import Golem.Emet.IR (decodeBlocksValue, decodeInlinesValue, emptyCarried, encodeInlinesValue, runEnc)
import Golem.Syntax.Span (FileId (..), SrcSpan, mkSpan)
import System.Directory (doesFileExist, listDirectory)
import System.FilePath ((</>))
import System.IO.Temp (withSystemTempDirectory)
import System.IO.Unsafe (unsafePerformIO)
import Test.Tasty
import Test.Tasty.HUnit

-- | The value of a call, without its steps.
callEntry :: EmbedEntry -> Text -> [EmbedArg] -> IO (Either EmbedError EmbedValue)
callEntry entry name args = fmap fst <$> callEntryWithConfig entry defaultEmbedCallConfig name args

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
        withEntry "src/main.emet" (Map.singleton "src/main.emet" emetSrc) $ \entry -> do
          forM_ ["", "a", "ab"] $ \input -> do
            newText <- callEntry entry "mkText" [ArgString input]
            case newText of
              Right (ValInlines xs) -> map stripInlineSpan xs @?= [D.Text zeroSpan input]
              other -> assertFailure ("unexpected mkText: " <> show other)

            newPlain <- callEntry entry "mkPlain" [ArgString input]
            case newPlain of
              Right (ValString ns) -> ns @?= input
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
            other -> assertFailure ("expected spread limit failure, got: " <> show other),
      testCase "root ADR 0851: the forms of [ref-number] survive the round trip of the values of Emet, and Emet reads and writes them" $ do
        let refs = [D.Ref zeroSpan kind "a" | kind <- [minBound .. maxBound]]
            kinds is = [(kind, l) | D.Ref _ kind l <- is]
            (value, carried) = runEnc (encodeInlinesValue refs)
        fmap kinds (decodeInlinesValue carried zeroSpan value) @?= Right (kinds refs)
        let src =
              T.unlines
                [ "swap :: RefKind -> RefKind",
                  "swap k = case k of {",
                  "  RefNumberFull -> RefNumberBare",
                  "  RefNumberBare -> RefNumberFull",
                  "  _ -> k",
                  "}",
                  "",
                  "pub forms :: String -> List Inline",
                  "forms s = [Ref (swap RefNumberFull) s, Ref (swap RefNumberBare) s, Ref (swap RefNumber) s]"
                ]
        withEntry "src/main.emet" (Map.singleton "src/main.emet" src) $ \entry -> do
          (raw, _) <- callEntryCollecting entry defaultEmbedCallConfig "forms" [ArgString "a"]
          case raw of
            Right (val, _) -> fmap kinds (decodeInlinesValue emptyCarried zeroSpan val) @?= Right [(D.RefNumberBare, "a"), (D.RefNumberFull, "a"), (D.RefNumber, "a")]
            Left err -> assertFailure ("call forms failed: " <> show err),
      testCase "root ADR 0739 I1: Emet style constructors map only to style-ref without raw layout data" $ do
        let src =
              T.unlines
                [ "pub mkIndex :: String -> List Inline",
                  "mkIndex s = [IndexMark [[Upright s], List.concat [inline::text s, inline::style :em (inline::text s)]] [s, s] IndexPoint]",
                  "",
                  "pub mkChar :: String -> List Inline",
                  "mkChar s = inline::style :em (inline::text s)",
                  "",
                  "pub mkPara :: String -> List Block",
                  "mkPara s = block::styled :quote (inline::text s)",
                  "",
                  "pub mkKeyedPara :: String -> List Block",
                  "mkKeyedPara s = [KeyedParagraph :quote [StyleKey \"line-pitch\" (StyleString \"16pt\"), StyleKey \"indent\" (StyleWord \"2zw\")] (inline::text s)]",
                  "",
                  "pub mkKeyedParaReversed :: String -> List Block",
                  "mkKeyedParaReversed s = [KeyedParagraph :quote [StyleKey \"indent\" (StyleWord \"2zw\"), StyleKey \"line-pitch\" (StyleString \"16pt\")] (inline::text s)]",
                  "",
                  "pub mkKeyedTable :: String -> List Block",
                  "mkKeyedTable s = [KeyedTableBlock (Table [AlignDefault] [] Nothing False (Just :quote) [] [[inline::text s]]) [StyleKey \"indent\" (StyleWord \"2zw\")]]",
                  "",
                  "pub mkKeyedTheorem :: String -> List Block",
                  "mkKeyedTheorem s = [KeyedTheoremBlock \"theorem\" [StyleKey \"indent\" (StyleWord \"2zw\")] (TheoremHead \"定理\" Nothing False) (inline::text s)]",
                  "",
                  "pub mkDuplicateKey :: String -> List Block",
                  "mkDuplicateKey s = [KeyedParagraph :quote [StyleKey \"indent\" (StyleWord \"2zw\"), StyleKey \"indent\" (StyleWord \"3zw\")] (inline::text s)]"
                ]
        withEntry "src/main.emet" (Map.singleton "src/main.emet" src) $ \entry -> do
          let callInlines fn = do
                (raw, _) <- callEntryCollecting entry defaultEmbedCallConfig fn [ArgString "x"]
                case raw of
                  Right (val, _) -> pure (decodeInlinesValue emptyCarried zeroSpan val)
                  Left err -> assertFailure ("call " <> T.unpack fn <> " failed: " <> show err)
              callBlocks fn = do
                (raw, _) <- callEntryCollecting entry defaultEmbedCallConfig fn [ArgString "x"]
                case raw of
                  Right (val, _) -> pure (decodeBlocksValue emptyCarried zeroSpan val)
                  Left err -> assertFailure ("call " <> T.unpack fn <> " failed: " <> show err)
          -- root ADR 0789 I7: round-trip marked-up terms
          callInlines "mkIndex" >>= \case
            Right [D.IndexMark _ (D.IndexEntry [[D.Upright _ "x"], [D.Text _ "x", D.CharStyle _ "em" [D.Text _ "x"]]] ["x", "x"] D.IndexPoint)] -> pure ()
            other -> assertFailure ("unexpected mkIndex: " <> show other)
          callInlines "mkChar" >>= \case
            Right [D.CharStyle _ "em" [D.Text _ "x"]] -> pure ()
            other -> assertFailure ("unexpected mkChar: " <> show other)
          callBlocks "mkPara" >>= \case
            Right [D.Block _ Nothing Nothing (D.Paragraph (Just ref) [D.Text _ "x"])] ->
              ref @?= D.StyleRef "quote" Map.empty
            other -> assertFailure ("unexpected mkPara: " <> show other)
          kp1 <- callBlocks "mkKeyedPara"
          kp2 <- callBlocks "mkKeyedParaReversed"
          case (kp1, kp2) of
            (Right bs1@[D.Block _ Nothing Nothing (D.Paragraph (Just ref1) [D.Text _ "x"])], Right bs2) -> do
              ref1 @?= D.StyleRef "quote" (Map.fromList [("indent", D.StyleWord "2zw"), ("line-pitch", D.StyleString "16pt")])
              blocksTerm bs1 @?= blocksTerm bs2
              case blocksTerm bs1 of
                TList [TList [_, TNull, TNull, TList (TInteger 10 : TList [TString "quote", TList [TList [TString "indent", TList [TInteger 0, TString "2zw"]], TList [TString "line-pitch", TList [TInteger 1, TString "16pt"]]]] : _)]] -> pure ()
                other -> assertFailure ("unexpected CBOR style-ref term: " <> show other)
            other -> assertFailure ("unexpected keyed paragraph: " <> show other)
          callBlocks "mkKeyedTable" >>= \case
            Right [D.Block _ Nothing Nothing (D.TableBlock tbl)] ->
              D.tableStyle tbl @?= Just (D.StyleRef "quote" (Map.fromList [("indent", D.StyleWord "2zw")]))
            other -> assertFailure ("unexpected mkKeyedTable: " <> show other)
          callBlocks "mkKeyedTheorem" >>= \case
            Right [D.Block _ Nothing Nothing (D.TheoremBlock ref _ [D.Text _ "x"])] ->
              ref @?= D.StyleRef "theorem" (Map.fromList [("indent", D.StyleWord "2zw")])
            other -> assertFailure ("unexpected mkKeyedTheorem: " <> show other)
          callBlocks "mkDuplicateKey" >>= \case
            Left msg -> assertBool ("expected duplicate key error, got: " <> T.unpack msg) ("二度" `T.isInfixOf` msg)
            Right bs -> assertFailure ("expected duplicate key rejection, got: " <> show bs),
      testCase "root_adr0752_a2_explain_emet_code_roundtrip" $ do
        explainEmetCode "E01001" >>= \case
          Right ee -> do
            eeCode ee @?= "E01001"
            assertBool ("expected non-empty eeTitle: " <> show ee) (not (T.null (eeTitle ee)))
            assertBool ("expected non-empty eeText: " <> show ee) (not (T.null (eeText ee)))
            assertBool ("expected E01001 in eeText: " <> T.unpack (eeText ee)) ("E01001" `T.isInfixOf` eeText ee)
          Left err -> assertFailure ("expected Right for E01001, got: " <> show err)
        explainEmetCode "e01001" >>= \case
          Right ee -> eeCode ee @?= "E01001"
          Left err -> assertFailure ("expected Right for e01001, got: " <> show err)
        explainEmetCode "E99999" >>= \case
          Left (ExplainUnknownCode _) -> pure ()
          other -> assertFailure ("expected ExplainUnknownCode for E99999, got: " <> show other)
        forM_ ["", "   ", "bad"] $ \invalid ->
          explainEmetCode invalid >>= \case
            Left (ExplainInvalidCode _) -> pure ()
            other -> assertFailure ("expected ExplainInvalidCode for " <> show invalid <> ", got: " <> show other),
      testCase "ideLint: golem_host and <GolemFile> produce no injected-prelude E07101 or false host error" $ do
        let src =
              T.unlines
                [ "import golem_host",
                  "",
                  "pub readDirect :: String -> <GolemFile> String",
                  "readDirect p = perform GolemFile.read p"
                ]
        ideLint (Map.singleton "src/main.emet" src) >>= \case
          Left err -> assertFailure ("ideLint failed: " <> show err)
          Right diags ->
            assertEqual ("expected no diagnostics, got: " <> show diags) [] diags,
      testCase "ideLint: file using golem_host and auto-prelude file::read emits no E07101" $ do
        let src =
              T.unlines
                [ "import golem_host",
                  "",
                  "pub readHelper :: String -> <GolemFile> String",
                  "readHelper p = file::read p"
                ]
        ideLint (Map.singleton "src/main.emet" src) >>= \case
          Left err -> assertFailure ("ideLint failed: " <> show err)
          Right diags ->
            assertEqual ("expected no diagnostics, got: " <> show diags) [] diags,
      testCase "ideLint: empty file emits no E07101 from injected prelude imports" $ do
        ideLint (Map.singleton "src/main.emet" "") >>= \case
          Left err -> assertFailure ("ideLint failed: " <> show err)
          Right diags ->
            assertEqual ("expected no diagnostics, got: " <> show diags) [] diags,
      testCase "ideLint: explicit unused user import golem::inline still reports E07101" $ do
        let src =
              T.unlines
                [ "import golem::inline",
                  "",
                  "pub idInt :: Int -> Int",
                  "idInt x = x"
                ]
        ideLint (Map.singleton "src/main.emet" src) >>= \case
          Left err -> assertFailure ("ideLint failed: " <> show err)
          Right diags ->
            assertBool
              ("expected E07101 for explicit unused import, got: " <> show diags)
              (any (\d -> edCode d == "emet/E07101") diags),
      testCase "ideLint: disallowed Time effect is reported via allowed_effects" $ do
        let src =
              T.unlines
                [ "pub badTime :: String -> <Time> String",
                  "badTime s = if False then perform Time.now () else s"
                ]
        ideLint (Map.singleton "src/main.emet" src) >>= \case
          Left err -> assertFailure ("ideLint failed: " <> show err)
          Right diags ->
            assertBool
              ("expected diagnostic for disallowed Time effect, got: " <> show diags)
              (not (null diags)),
      testCase "root_adr0753_i2_ide_inlay_hints_filters_prelude" $ do
        let src =
              T.unlines
                [ "pub greet :: String -> String",
                  "greet s = y",
                  "  where {",
                  "    y = s",
                  "  }"
                ]
            srcLines = T.splitOn "\n" src
            lastLineIdx = length srcLines - 1
            lastLineLen = maybe 0 T.length (case reverse srcLines of x : _ -> Just x; [] -> Nothing)
        res <- ideInlayHints (Map.singleton "src/main.emet" src) "src/main.emet" 0 0 lastLineIdx lastLineLen
        case res of
          Left err -> assertFailure ("ideInlayHints failed: " <> show err)
          Right hints -> do
            assertBool ("expected at least one inlay hint, got: " <> show hints) (not (null hints))
            assertBool
              ("expected all hints to start with \":: \", got: " <> show hints)
              (all (T.isPrefixOf ":: " . eiihLabel) hints)
            assertBool
              ("expected hint for local binder `y` on line 3 col 5, got: " <> show hints)
              (any (\h -> eiihLine h == 3 && eiihCharacter h == 5 && "String" `T.isInfixOf` eiihLabel h) hints)
        -- Query far past EOF to confirm appended prelude lines never produce hints.
        farRes <- ideInlayHints (Map.singleton "src/main.emet" src) "src/main.emet" 0 0 999 999
        case farRes of
          Left err -> assertFailure ("ideInlayHints far query failed: " <> show err)
          Right hints ->
            assertBool
              ("expected no hints outside user file bounds, got: " <> show hints)
              (all (\h -> eiihLine h < lastLineIdx || (eiihLine h == lastLineIdx && eiihCharacter h <= lastLineLen)) hints)
        -- Empty file yields no hints (prelude only).
        emptyRes <- ideInlayHints (Map.singleton "src/main.emet" "") "src/main.emet" 0 0 999 999
        emptyRes @?= Right [],
      testCase "root ADR 0803 I1: no two modules of the prelude declare a type or a constructor of the same name" $ do
        let declared = [(name, path) | (path, src) <- Map.toList golemPreludeFiles, ".emet" `T.isSuffixOf` path, name <- declaredNames src]
            clashes = [(name, paths) | name <- nub (map fst declared), let paths = nub [path | (name', path) <- declared, name' == name], length paths > 1]
        -- the names are read at all, of types and of constructors in one line and in several
        forM_ [Left "Inline", Left "Inlines", Left "Segment", Left "Operator", Right "Text", Right "Fill", Right "MoveTo", Right "TheoremHead", Right "Rect"] $ \name ->
          assertBool (show name) (name `elem` map fst declared)
        sort clashes @?= [],
      testCase "root ADR 0803 I2: under golem_host each old and each new name is a constructor of one type" $ do
        let valueOf expr typ = "import golem_host\n\npub value :: " <> typ <> "\nvalue = " <> expr <> "\n"
            loads expr typ =
              loadEntry "src/main.emet" (Map.singleton "src/main.emet" (valueOf expr typ)) >>= \case
                Right entry -> True <$ closeEntry entry
                Left (EmbedLoadFailed _) -> pure False
                Left err -> assertFailure ("unexpected error: " <> show err)
            owners = ["Inline", "Stroke", "Segment", "Operator"]
        forM_
          [ ("Fill", "Inline"),
            ("Stroke :key 1", "Stroke"),
            ("MoveTo 0 0", "Segment"),
            ("LineTo 5 5", "Segment"),
            ("CurveTo 0 0 1 1 2 2", "Segment"),
            ("ClosePath", "Segment"),
            ("PdfFill", "Operator"),
            ("PdfStroke", "Operator"),
            ("PdfMoveTo 0 0", "Operator"),
            ("PdfLineTo 5 5", "Operator"),
            ("PdfCurveTo 0 0 1 1 2 2", "Operator"),
            ("PdfClosePath", "Operator")
          ]
          $ \(expr, owner) -> do
            found <- filterM (loads expr) owners
            assertEqual (T.unpack expr) [owner] found,
      testCase "root ADR 0860 I2, I3: a root without a public function has no exports and no notices" $
        withEntry "src/main.emet" (Map.singleton "src/main.emet" "f :: Int -> Int\nf n = n\n") $ \entry -> do
          entryExports entry @?= []
          notices entry @?= [],
      testCase "root ADR 0860 I2, I3: the exports of a root without where" $ do
        let src =
              T.unlines
                [ "@inline(\"em-note\")",
                  "pub makeNote :: String -> List Inline",
                  "makeNote s = inline::text s",
                  "",
                  "pub add :: Int -> Int -> Int",
                  "add a b = a + b"
                ]
        withEntry "src/main.emet" (Map.singleton "src/main.emet" src) $ \entry -> do
          [(exName e, exArity e, exVisibility e, map eaName (exAnnotations e), length (exParams e), exDeclarationLine e) | e <- entryExports entry]
            @?= [("makeNote", 1, "pub", ["inline"], 1, 1), ("add", 2, "pub", [], 2, 5)]
          notices entry @?= [],
      testCase "root ADR 0860 I3: an unused where binding of the root is at its place in the file" $
        withEntry "src/main.emet" (Map.singleton "src/main.emet" unusedWhere) $ \entry -> do
          map exName (entryExports entry) @?= ["f"]
          notices entry @?= [("emet/E02109", "src/main.emet", 4, 5)],
      testCase "root ADR 0860 I3: an unused where binding of an imported file is at its place in that file"
        $ withEntry
          "src/main.emet"
          ( Map.fromList
              [ ("src/main.emet", "import \"./helper.emet\"\n\npub g :: Int -> Int\ng n = f n\n"),
                ("src/helper.emet", unusedWhere)
              ]
          )
        $ \entry -> do
          map exName (entryExports entry) @?= ["g"]
          notices entry @?= [("emet/E02109", "src/helper.emet", 4, 5)],
      testCase "root ADR 0860 I1, I3: a root with an error of types has only the diagnostics of the load" $ do
        res <- loadEntry "src/main.emet" (Map.singleton "src/main.emet" ("pub bad :: Int\nbad = \"text\"\n\n" <> unusedWhere))
        case res of
          Left (EmbedLoadFailed diags) -> do
            assertBool "an error" (any ((== "Error") . edSeverity) diags)
            [(edFile d, edLine d, edColumn d) | d <- diags, edCode d == "emet/E02109"] @?= [("src/main.emet", 7, 5)]
          Left err -> assertFailure ("unexpected error: " <> show err)
          Right entry -> closeEntry entry >> assertFailure "expected loadEntry to fail",
      testCase "root ADR 0860 A4: a source without a kept tree is parsed by the grammar of the pinned emet" $
        -- Main gives the suite an empty cache, so nothing keeps the tree of this source
        withEntry "src/main.emet" (Map.singleton "src/main.emet" "pub onlyHere0860 :: Int\nonlyHere0860 = 860\n") $ \entry ->
          map exName (entryExports entry) @?= ["onlyHere0860"],
      testCase "root ADR 0860 I4: the kept trees need no interpreter" $
        withSystemTempDirectory "golem-emet-cst" $ \dir -> do
          let kept = [("a = 1\n", (0, "tree a")), ("b = \n", (1, "tree b"))]
          forM_ kept $ uncurry (writeDiskCst dir)
          memory <- newIORef Map.empty
          -- once from the disk and once from the memory
          forM_ (kept <> kept) $ \(src, tree) ->
            callParser (error "the interpreter is made") (Just dir) memory src >>= (@?= tree),
      testCase "root ADR 0860 I4: two sources without a kept tree make the interpreter once" $ do
        made <- newIORef (0 :: Int)
        memory <- newIORef Map.empty
        let interpreter = unsafePerformIO (modifyIORef' made (+ 1) >> pure Nothing)
            {-# NOINLINE interpreter #-}
        forM_ ["a = 1\n", "b = 1\n"] $ \src ->
          callParser interpreter Nothing memory src >>= (@?= (2, ""))
        readIORef made >>= (@?= 1),
      testCase "root ADR 0860 I5: without an interpreter a source without a kept tree fails with the status 2" $
        parseSource Nothing "a = 1\n" @?= (2, ""),
      testCase "root ADR 0860 I5: without an interpreter a kept tree is given and a failure is not kept on the disk" $
        withSystemTempDirectory "golem-emet-cst" $ \dir -> do
          writeDiskCst dir "a = 1\n" (0, "tree a")
          memory <- newIORef Map.empty
          callParser Nothing (Just dir) memory "a = 1\n" >>= (@?= (0, "tree a"))
          callParser Nothing (Just dir) memory "b = 1\n" >>= (@?= (2, ""))
          files <- listDirectory dir
          length files @?= 1
    ]
  where
    -- the status and the tree that emet receives from the callback
    callParser interpreter dir memory src =
      BU.unsafeUseAsCStringLen src $ \(ptr, len) ->
        alloca $ \outPtr -> alloca $ \outLen -> do
          status <- inProcessParser interpreter dir memory (castPtr ptr) (fromIntegral len) outPtr outLen
          buf <- peek outPtr
          size <- peek outLen
          tree <- if buf == nullPtr then pure "" else BS.packCStringLen (castPtr buf, fromIntegral size)
          free buf
          pure (fromIntegral status :: Int, tree)

    -- the binding on the line 4 is not used
    unusedWhere :: Text
    unusedWhere = "pub f :: Int -> Int\nf n = n\n  where {\n    unused = 1\n  }\n"

    -- without the errors, which Golem.Emet.Gm does not show for a loaded root
    notices :: EmbedEntry -> [(Text, Text, Int, Int)]
    notices entry = [(edCode d, edFile d, edLine d, edColumn d) | d <- entryDiagnostics entry, edSeverity d /= "Error"]

    -- the names of the types (Left) and of the constructors (Right) of a module of the prelude
    declaredNames :: Text -> [Either Text Text]
    declaredNames src = concatMap names (declarations (T.lines src))
      where
        names decl
          | Just rest <- T.stripPrefix "pub type " decl = [Left name | name : _ <- [T.words rest]]
          | Just rest <- T.stripPrefix "pub data " decl =
              let (lhs, rhs) = T.breakOn "=" rest
               in [Left name | name : _ <- [T.words lhs]] <> [Right name | name : _ <- map T.words (T.splitOn "|" (T.drop 1 rhs))]
          | otherwise = []
    -- each line at column 0 with the indented lines after it
    declarations :: [Text] -> [Text]
    declarations = \case
      [] -> []
      line : rest -> let (more, rest') = span (" " `T.isPrefixOf`) rest in T.unwords (line : more) : declarations rest'

    zeroSpan :: SrcSpan
    zeroSpan = mkSpan (FileId 0) 0 0

    stripInlineSpan = \case
      D.Text _ s -> D.Text zeroSpan s
      other -> other
