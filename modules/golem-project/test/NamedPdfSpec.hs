module NamedPdfSpec (tests) where

import Data.Either (isLeft, isRight)
import Data.Map.Strict qualified as Map
import Data.Text (Text)
import Data.Text qualified as T
import Golem.Project.Manifest
import Golem.Syntax (Diagnostic (..), DiagnosticCode (..), FileId (..))
import Test.Tasty (TestTree, testGroup)
import Test.Tasty.HUnit

manifest :: Text
manifest =
  T.unlines
    [ "chapters = [\"first.gm\"]",
      "[metadata]",
      "id = \"urn:uuid:00000000-0000-4000-8000-000000000000\"",
      "title = \"テスト\"",
      "language = \"ja\"",
      "date = 2026-10-11",
      "[targets.pdf]",
      "[targets.pdf-screen]",
      "pdfua = \"1\""
    ]

entry :: Text -> Text -> Text
entry name body = "[pdf-outputs.\"" <> name <> "\"]\n" <> body

tests :: TestTree
tests =
  testGroup
    "named PDF outputs (root ADR 0689)"
    [ testCase "root_adr0689_i2_named: print and screen definitions accept separate overrides"
        $ assertBool "valid named PDF outputs"
        $ isRight
        $ parseManifest (FileId 0)
        $ manifest
          <> entry "press-1" "from = \"pdf\"\npdf-version = \"default\"\npdfa = \"2a\"\n"
          <> entry "exchange" "from = \"pdf\"\npdf-version = \"2.0\"\nintent = \"none\"\npdfa = \"none\"\npdfua = \"none\"\n"
          <> entry "reader" "from = \"pdf-screen\"\npdfua = \"1\"\n",
      testCase "root_adr0689_i2_named: reject invalid, reserved, and duplicate names" $
        mapM_
          (\text -> assertBool (T.unpack text) (isLeft (parseManifest (FileId 0) (manifest <> text))))
          ( map (`entry` "from = \"pdf\"\n") ["", "x/y", "Upper", "0line", "con", "prn", "aux", "nul", "com1", "com9", "lpt1", "lpt9"]
              <> [entry "press" "from = \"pdf\"\n" <> entry "press" "from = \"pdf-screen\"\n"]
          ),
      testCase "root_adr0689_i3_profiles: reject bad bases, overrides, and print settings on screen" $
        mapM_
          (\text -> assertBool (T.unpack text) (isLeft (parseManifest (FileId 0) (manifest <> entry "edition" text))))
          ["", "from = \"text\"\n", "from = \"pdf\"\npdf-version = \"1.7\"\n", "from = \"pdf\"\nintent = \"print.icc\"\n", "from = \"pdf-screen\"\npdfa = \"2a\"\n", "from = \"pdf-screen\"\nintent = \"none\"\n"],
      testCase "root_adr0689_i3_profiles: resolve inherited, reset, and explicitly disabled values" $
        let source =
              T.replace "[targets.pdf]\n" "[targets.pdf]\npdfa = \"2a\"\npdfua = \"1\"\n" manifest
                <> entry "press" "from = \"pdf\"\n"
                <> entry "exchange" "from = \"pdf\"\npdf-version = \"2.0\"\nintent = \"none\"\npdfa = \"none\"\npdfua = \"none\"\n"
                <> entry "reader" "from = \"pdf-screen\"\npdf-version = \"default\"\n"
                <> entry "conflict" "from = \"pdf\"\npdf-version = \"2.0\"\n"
         in case parseManifest (FileId 0) source of
              Left ds -> assertFailure (show ds)
              Right m -> do
                let found name = pdfOutputName name >>= (`Map.lookup` manifestPdfOutputs m)
                    resolve = resolvePdfOutput (manifestTargets m) (Just "press.icc")
                fmap resolve (found "press") @?= Just (Right (ResolvedPdfOutput PdfBasePrint Pdf16 (Just PdfA2a) (Just PdfUa1) (Just "press.icc") SpeakRubyBoth))
                fmap resolve (found "exchange") @?= Just (Right (ResolvedPdfOutput PdfBasePrint Pdf20 Nothing Nothing Nothing SpeakRubyBase))
                fmap resolve (found "reader") @?= Just (Right (ResolvedPdfOutput PdfBaseScreen Pdf17 Nothing (Just PdfUa1) Nothing SpeakRubyBoth))
                fmap (isLeft . resolve) (found "conflict") @?= Just True,
      testCase "root ADR 0888 I5: ruby-speech of a named PDF is its own, then that of its target, then what its declarations give" $ do
        let written value = if T.null value then "" else "ruby-speech = \"" <> value <> "\"\n"
            names = [("", SpeakRubyBase), ("base", SpeakRubyBase), ("both", SpeakRubyBoth)]
            cases =
              [ (from, target, own, declared, if not (T.null own) then ownSpeech else if not (T.null target) then targetSpeech else if declared then SpeakRubyBoth else SpeakRubyBase)
              | from <- ["pdf", "pdf-screen"],
                (target, targetSpeech) <- names,
                (own, ownSpeech) <- names,
                declared <- [False, True]
              ]
        mapM_
          ( \(from, target, own, declared, expected) ->
              let source =
                    T.replace "[targets.pdf]\n" (if from == "pdf" then "[targets.pdf]\npdfua = \"1\"\n" <> written target else "[targets.pdf]\n") manifest
                      <> (if from == "pdf-screen" then written target else "")
                      <> entry "press" ("from = \"" <> from <> "\"\n" <> written own <> (if declared then "" else "pdfua = \"none\"\n"))
               in case parseManifest (FileId 0) source of
                    Left ds -> assertFailure (show ds)
                    Right m -> [resolvedPdfRubySpeech r | output <- Map.elems (manifestPdfOutputs m), Right r <- [resolvePdfOutput (manifestTargets m) Nothing output]] @?= [expected]
          )
          cases
        manifestChoiceValues ["pdf-outputs", "press", "ruby-speech"] False @?= ["base", "both"],
      testCase "root ADR 0888: any other ruby-speech of a named PDF is G03137" $
        mapM_
          (\value -> either (map diagCode) (const []) (parseManifest (FileId 0) (manifest <> entry "press" ("from = \"pdf\"\nruby-speech = " <> value <> "\n"))) @?= [DiagnosticCode "G03137"])
          ["\"none\"", "1"],
      testCase "root_adr0689_i1_legacy: the ID input preserves all other TOML bytes" $ do
        let before = manifest <> "\n# 脚注\n\n"
            suffix = "\n# 既存の注記\n\n[source]\nparagraph-separator = \"blank-line\"\n"
            named = entry "press" "from = \"pdf\" # named only\npdf-version = \"default\"\n"
        manifestForPdfId (before <> named <> suffix) @?= before <> suffix
        manifestForPdfId (before <> suffix) @?= before <> suffix
        manifestForPdfId (T.replace "テスト" "変更" (before <> named <> suffix)) @?= T.replace "テスト" "変更" (before <> suffix),
      testCase "root_adr0689_i1_legacy: blank separators within the added output definitions do not affect legacy bytes" $ do
        let added =
              entry "press" "from = \"pdf\"\n"
                <> "\n"
                <> entry "exchange" "from = \"pdf\"\npdf-version = \"2.0\"\n"
                <> "\n\n"
                <> entry "reader" "from = \"pdf-screen\"\n"
            suffix = "\n[source]\nparagraph-separator = \"blank-line\"\n"
        manifestForPdfId (manifest <> added) @?= manifest
        manifestForPdfId (manifest <> added <> suffix) @?= manifest <> suffix,
      testCase "root_adr0689_i1_legacy: dotted keys and multiline values are extracted by their TOML positions" $ do
        let added =
              "pdf-outputs.\"pr\\u0065ss\".from = \"\"\"\npdf\"\"\"\n"
                <> "pdf-outputs.press.pdf-version = 'default' # only this entry\n"
            src = added <> manifest
        case parseManifest (FileId 0) src of
          Right m -> map pdfOutputNameText (Map.keys (manifestPdfOutputs m)) @?= ["press"]
          Left ds -> assertFailure (show ds)
        manifestForPdfId src @?= manifest,
      testCase "root_adr0689_i1_legacy: strip a root inline table but keep a quoted lookalike" $ do
        let source = "pdf-outputs = { exchange = { from = \"pdf\" } }\n" <> manifest
            extra = "[vars]\nx = \"\"\"\n[pdf-outputs.lookalike]\nfrom = \"pdf\"\n\"\"\"\n"
        manifestForPdfId (source <> extra) @?= manifest <> extra
        manifestForPdfId ("pdf-outputs.exchange.from = \"pdf\"\n" <> manifest <> extra) @?= manifest <> extra
    ]
