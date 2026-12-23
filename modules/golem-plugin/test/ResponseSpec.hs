{- | The response of a plugin as the host reads it (golem-plugin ADR 0001):
the diagnostics a plugin returns with its output, and the malformed
responses and descriptions that the host rejects as bad output. The
plugin is fixed.wat, which answers every call with the bytes the test
puts into it.
-}
module ResponseSpec (responseTests) where

import Codec.CBOR.Term (Term (..))
import Control.Monad (void)
import Data.ByteString (ByteString)
import Data.ByteString qualified as BS
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.IO qualified as TIO
import Golem.Doc.Cbor (documentTerm, inlinesTerm)
import Golem.Doc.IR
import Golem.Eval.Value (PluginArg (..), Value (..))
import Golem.Plugin
import Golem.Syntax
import Golem.Syntax.Span (textSegments, tokenOrigins, verbatimOrigins, withOrigins)
import Golem.TestSupport.Wat (needsWat2wasm, watToWasm)
import Support (callSpan, cbor)
import Test.Tasty
import Test.Tasty.HUnit
import Text.Printf (printf)

{- | The usual description: one command, shout, one filter, upper, and two
channels, glossary in reading order and people in document order with
locators (golem-doc ADR 0007).
-}
shoutAndUpper :: ByteString
shoutAndUpper = cbor (TMap [(TString "commands", TList [TString "shout"]), (TString "filters", TList [TString "upper"]), (TString "channels", TList [decl "glossary" 1 False, decl "people" 0 True])])
  where
    decl n o l = TList [TString n, TInt o, TBool l]

{- | fixed.wat filled with a description and a response; the ABI version
is the host's.
-}
fixedPlugin :: ByteString -> ByteString -> IO ByteString
fixedPlugin describe response = do
  src <- TIO.readFile "test/plugins/fixed.wat"
  let escape = T.pack . concatMap (printf "\\%02x") . BS.unpack
      filled =
        T.replace "{{ABI}}" (T.pack (show Golem.Plugin.abiVersion))
          . T.replace "{{DESCRIBE}}" (escape describe)
          . T.replace "{{DESCRIBE_LEN}}" (T.pack (show (BS.length describe)))
          . T.replace "{{RESPONSE}}" (escape response)
          . T.replace "{{RESPONSE_LEN}}" (T.pack (show (BS.length response)))
          $ src
  watToWasm filled >>= either (assertFailure . T.unpack) pure

-- | A plugin that answers every call with the response.
answering :: ByteString -> IO Plugin
answering response = do
  wasm <- fixedPlugin shoutAndUpper response
  loadPlugin wasm >>= either (assertFailure . show) pure

-- | The command shout, called at callSpan with one slot.
shout :: Plugin -> Either PluginError ([Inline], [Diagnostic])
shout p = callCommand p "shout" [PluginPositional (VString "x")] [[Text callSpan "slot"]] callSpan

-- | A response of the inlines [Text callSpan "SLOT"] with the diagnostics.
withDiagnostics :: [Term] -> ByteString
withDiagnostics ds = cbor (TList [inlinesTerm [Text callSpan "SLOT"], TList ds])

-- | A plugin-diagnostic of the CDDL: [code, severity, span, message].
pluginDiagnostic :: Text -> Int -> Text -> Term
pluginDiagnostic code severity msg = TList [TString code, TInt severity, TList [TInt 1, TInt 10, TInt 20], TString msg]

responseTests :: TestTree
responseTests =
  testGroup
    "the response of a plugin (golem-plugin ADR 0001)"
    [ needsWat2wasm diagnosticTests,
      needsWat2wasm diagnosticCodeAndSpanTests,
      needsWat2wasm channelTests,
      needsWat2wasm malformedResponseTests,
      needsWat2wasm malformedDescriptionTests,
      needsWat2wasm invalidDocumentTests,
      -- docs/adr ADR 0182: the host reports bad output as G06009
      needsWat2wasm $ testCase "a link the plugin returns comes back; a URL that fails the checks, or a link inside a link, is bad output" $ do
        let ok = Link callSpan "https://example.com/" [Text callSpan "例"]
            respond is = cbor (TList [inlinesTerm is, TList []])
        p <- answering (respond [ok])
        fmap fst (shout p) @?= Right [ok]
        bad <- answering (respond [Link callSpan "javascript:alert(1)" [Text callSpan "x"]])
        shout bad @?= Left (BadOutput "リンクにできる URL は http と https だけです: javascript:alert(1)")
        nested <- answering (respond [Link callSpan "https://example.com/" [ok]])
        shout nested @?= Left (BadOutput "リンクの中にリンクになる要素は置けません: link"),
      needsWat2wasm $ testCase "a hash as an argument is bad output before the plugin runs" $ do
        p <- answering (withDiagnostics [])
        callCommand p "shout" [PluginPositional (VHash mempty)] [] callSpan @?= Left (BadOutput "ハッシュはプラグインに渡せません"),
      describeErrorTests,
      needsWat2wasm originTests
    ]

{- | The tables of the origins of texts across the ABI (root ADR 0609): a
text of ten characters at bytes 10 to 20, each character its own byte,
but the fifth, which is an escape of bytes 14 to 16.
-}
originText :: Inline
originText =
  let a = verbatimOrigins (mkSpan (FileId 1) 10 14) "abcd"
      b = tokenOrigins (mkSpan (FileId 1) 14 16)
      c = verbatimOrigins (mkSpan (FileId 1) 16 20) "fghi"
   in Text (withOrigins (concatMap (uncurry textSegments) [(a, "abcd"), (b, "#"), (c, "fghi")]) (mkSpan (FileId 1) 10 20)) "abcd#fghi"

{- | A document of a filter that Golem.Doc.Validate rejects (root ADR 0738
I4): a page control or blank lines inside an item of a list.
-}
invalidDocumentTests :: TestTree
invalidDocumentTests =
  testGroup
    "documents Validate rejects (root ADR 0738)"
    [ testCase "root ADR 0738 I4: a filter that returns a page control or blank lines inside a list item is not taken" $
        mapM_
          ( \inner -> do
              let at = mkSpan (FileId 1) 10 20
                  out = Document (FileId 1) [Block at Nothing Nothing (BulletList [ListItem Nothing [Block at Nothing Nothing inner]])]
              p <- answering (cbor (TList [documentTerm out, TList []]))
              case applyFilter p "upper" (mkSpan (FileId 0) 3 3) originDoc of
                Left (InvalidNodes (_ : _)) -> pure ()
                other -> assertFailure ("not rejected by Validate: " <> show other)
          )
          [PageControl NoBreak, BlankLines 1],
      testCase "root ADR 0783 I4: a filter returns a displayed formula at the top of a paragraph, and one in a heading or a character style is not taken" $ do
        let at = mkSpan (FileId 1) 10 20
            formula = DisplayMath at (Just "eq:one") (MathBlockBody "x" "" [MathRow at "x" [MathAtom "x"] False Nothing Nothing])
            written body = Document (FileId 1) [Block at Nothing Nothing body]
            filtered body = do
              p <- answering (cbor (TList [documentTerm (written body), TList []]))
              pure (applyFilter p "upper" (mkSpan (FileId 0) 3 3) originDoc)
            kept = Paragraph Nothing [Text at "前", formula, Text at "後"]
        filtered kept >>= (@?= Right (written kept, []))
        mapM_
          ( \body ->
              filtered body >>= \case
                Left (InvalidNodes (_ : _)) -> pure ()
                other -> assertFailure ("not rejected by Validate: " <> show other)
          )
          [Heading 1 noHeadingAttrs [formula], Paragraph Nothing [CharStyle at "strong" [formula]]],
      testCase "root ADR 0786 I12: a filter returns a picture in a line, in a heading and in a character style too" $ do
        let at = mkSpan (FileId 1) 10 20
            picture = TikzInline at "丸" [LocatedText (mkSpan (FileId 1) 12 14) "\\fill", LocatedText (mkSpan (FileId 1) 14 18) "(0,0);"] (Just (LocatedText (mkSpan (FileId 1) 11 12) "scale=2"))
        mapM_
          ( \body -> do
              let out = Document (FileId 1) [Block at Nothing Nothing body]
              p <- answering (cbor (TList [documentTerm out, TList []]))
              applyFilter p "upper" (mkSpan (FileId 0) 3 3) originDoc @?= Right (out, [])
          )
          [Paragraph Nothing [Text at "前", picture], Heading 1 noHeadingAttrs [picture], Paragraph Nothing [CharStyle at "strong" [picture]]]
    ]

originDoc :: Document
originDoc = Document (FileId 1) [Block (mkSpan (FileId 1) 10 20) Nothing Nothing (Paragraph Nothing [originText])]

originTests :: TestTree
originTests =
  testGroup
    "the tables of the origins of texts (root ADR 0609)"
    [ testCase "root ADR 0609 I14: a filter that returns the document it receives keeps the tables of its texts" $ do
        src <- TIO.readFile "test/plugins/identity.wat"
        p <- watToWasm src >>= either (assertFailure . T.unpack) pure >>= loadPlugin >>= either (assertFailure . show) pure
        case applyFilter p "same" (mkSpan (FileId 0) 3 3) originDoc of
          Right (doc', []) -> do
            doc' @?= originDoc
            [spanOrigins s | Block _ _ _ (Paragraph _ is) <- docBlocks doc', Text s _ <- is] @?= [spanOrigins s | Text s _ <- [originText]]
          other -> assertFailure (show other),
      testCase "root ADR 0609 I15: a node and a diagnostic at ranges the table of a text gives are no error" $ do
        -- the characters b to # (bytes 11 to 16) and the escape alone
        let part = Text (mkSpan (FileId 1) 11 16) "bcd#"
            out = Document (FileId 1) [Block (mkSpan (FileId 1) 10 20) Nothing Nothing (Paragraph Nothing [part])]
        p <- answering (cbor (TList [documentTerm out, TList [diagnosticAt "part" [1, 14, 16]]]))
        applyFilter p "upper" (mkSpan (FileId 0) 3 3) originDoc @?= Right (out, [diagnostic "part" Error (mkSpan (FileId 1) 14 16) "m"]),
      testCase "root ADR 0609 I15: a range inside a character that maps to a token is an error" $ do
        p <- answering (cbor (TList [documentTerm originDoc, TList [diagnosticAt "part" [1, 15, 16]]]))
        applyFilter p "upper" (mkSpan (FileId 0) 3 3) originDoc @?= Left (BadOutput "診断が要求にないソース位置を指しています"),
      testCase "root ADR 0609: the message of a trap names the wasm function and the offset in it" $ do
        src <- TIO.readFile "test/plugins/trap-filter.wat"
        p <- watToWasm src >>= either (assertFailure . T.unpack) pure >>= loadPlugin >>= either (assertFailure . show) pure
        case applyFilter p "crash" (mkSpan (FileId 0) 3 3) originDoc of
          Left (Trapped m) -> assertBool (T.unpack m) ("（関数 4 のオフセット " `T.isInfixOf` m)
          other -> assertFailure (show other),
      testCase "root ADR 0609 I15: a range inside a text without a table is an error" $ do
        let plain = Document (FileId 1) [Block (mkSpan (FileId 1) 10 20) Nothing Nothing (Paragraph Nothing [Text (mkSpan (FileId 1) 10 20) "abcd#fghi"])]
        p <- answering (cbor (TList [documentTerm plain, TList [diagnosticAt "part" [1, 11, 12]]]))
        applyFilter p "upper" (mkSpan (FileId 0) 3 3) plain @?= Left (BadOutput "診断が要求にないソース位置を指しています")
    ]

diagnosticTests :: TestTree
diagnosticTests =
  testGroup
    "diagnostics returned by a plugin"
    [ testCase "a warning of a command comes back with its code, span and message" $ do
        p <- answering (withDiagnostics [pluginDiagnostic "x0001" 1 "読みが推測です"])
        shout p @?= Right ([Text callSpan "SLOT"], [diagnostic "x0001" Warning callSpan "読みが推測です"]),
      testCase "severity 0 is an error" $ do
        p <- answering (withDiagnostics [pluginDiagnostic "x0002" 0 "読めません"])
        fmap snd (shout p) @?= Right [diagnostic "x0002" Error callSpan "読めません"],
      testCase "several diagnostics keep the order of the response" $ do
        p <- answering (withDiagnostics [pluginDiagnostic "x0003" 1 "二つ目より前", pluginDiagnostic "x0001" 0 "後"])
        fmap (map diagCode . snd) (shout p) @?= Right [DiagnosticCode "x0003", DiagnosticCode "x0001"],
      testCase "a filter returns its diagnostics with the document" $ do
        let doc = Document (FileId 1) [Block callSpan Nothing Nothing (Paragraph Nothing [Text callSpan "a"])]
        p <- answering (cbor (TList [documentTerm doc, TList [pluginDiagnostic "x0004" 1 "総ルビにしました"]]))
        applyFilter p "upper" (mkSpan (FileId 0) 0 0) doc @?= Right (doc, [diagnostic "x0004" Warning callSpan "総ルビにしました"])
    ]

-- | A plugin-diagnostic with its span.
diagnosticAt :: Text -> [Int] -> Term
diagnosticAt code sp = TList [TString code, TInt 0, TList (map TInt sp), TString "m"]

{- | The code of a plugin's diagnostic is lowercase letters, digits and -,
which the host puts after the name of the plugin; its span is one of the
request, or for a filter the top of the file of the document too
(docs/adr/0108).
-}
diagnosticCodeAndSpanTests :: TestTree
diagnosticCodeAndSpanTests =
  testGroup
    "the codes and spans of a plugin's diagnostics (docs/adr/0108)"
    [ testCase "a code of lowercase letters, digits and - comes back as it is" $ do
        p <- answering (withDiagnostics [diagnosticAt "no-key-2" [1, 10, 20]])
        fmap (map diagCode . snd) (shout p) @?= Right [DiagnosticCode "no-key-2"],
      testCase "a code of Golem, an upper case letter, a / or nothing is bad output" $
        mapM_
          ( \c -> do
              p <- answering (withDiagnostics [diagnosticAt c [1, 10, 20]])
              shout p @?= Left (BadOutput ("診断のコードの形が不正です: " <> c))
          )
          -- a code starts with a lowercase letter (docs/adr/0139)
          ["G02022", "Lookup/x", "a/b", "", "no_key", "-", "-x", "0", "404", "2x"],
      testCase "a code starting with a letter, with digits and - after it, comes back as it is (docs/adr/0139)" $
        mapM_
          ( \c -> do
              p <- answering (withDiagnostics [diagnosticAt c [1, 10, 20]])
              fmap (map diagCode . snd) (shout p) @?= Right [DiagnosticCode c]
          )
          ["no-key-2", "a", "a-"],
      testCase "a command's diagnostic in another file is bad output" $ do
        p <- answering (withDiagnostics [diagnosticAt "x" [2, 10, 20]])
        shout p @?= Left (BadOutput "診断が要求にないソース位置を指しています"),
      testCase "a command's diagnostic out of the request is bad output" $ do
        p <- answering (withDiagnostics [diagnosticAt "x" [1, 100, 200]])
        shout p @?= Left (BadOutput "診断が要求にないソース位置を指しています"),
      testCase "a command's diagnostic at the top of the file is bad output" $ do
        p <- answering (withDiagnostics [diagnosticAt "x" [1, 0, 0]])
        shout p @?= Left (BadOutput "診断が要求にないソース位置を指しています"),
      testCase "a filter's diagnostic at the top of the file of the document comes back" $ do
        p <- answering (cbor (TList [documentTerm filtered, TList [diagnosticAt "bad-tsv" [1, 0, 0]]]))
        applyFilter p "upper" (mkSpan (FileId 0) 0 0) filtered @?= Right (filtered, [diagnostic "bad-tsv" Error (mkSpan (FileId 1) 0 0) "m"]),
      testCase "a filter's diagnostic at the top of another file is bad output" $ do
        p <- answering (cbor (TList [documentTerm filtered, TList [diagnosticAt "bad-tsv" [2, 0, 0]]]))
        applyFilter p "upper" (mkSpan (FileId 0) 0 0) filtered @?= Left (BadOutput "診断が要求にないソース位置を指しています"),
      testCase "a filter's diagnostic out of the document is bad output" $ do
        p <- answering (cbor (TList [documentTerm filtered, TList [diagnosticAt "bad-tsv" [1, 30, 40]]]))
        applyFilter p "upper" (mkSpan (FileId 0) 0 0) filtered @?= Left (BadOutput "診断が要求にないソース位置を指しています")
    ]
  where
    filtered = Document (FileId 1) [Block callSpan Nothing Nothing (Paragraph Nothing [Text callSpan "a"])]

malformedResponseTests :: TestTree
malformedResponseTests =
  testGroup
    "malformed responses are bad output"
    [ testCase "severity 2" $ do
        p <- answering (withDiagnostics [pluginDiagnostic "x0001" 2 "m"])
        shout p @?= Left (BadOutput "診断の重大度が不正です"),
      testCase "a diagnostic without its message" $ do
        p <- answering (withDiagnostics [TList [TString "x0001", TInt 1, TList [TInt 1, TInt 10, TInt 20]]])
        shout p @?= Left (BadOutput "診断の形が不正です"),
      testCase "a diagnostic whose code is a number" $ do
        p <- answering (withDiagnostics [TList [TInt 1, TInt 1, TList [TInt 1, TInt 10, TInt 20], TString "m"]])
        shout p @?= Left (BadOutput "診断の形が不正です"),
      testCase "a diagnostic whose span ends before it starts" $ do
        p <- answering (withDiagnostics [TList [TString "x0001", TInt 1, TList [TInt 1, TInt 20, TInt 10], TString "m"]])
        shout p @?= Left (BadOutput "スキーマに合いません: 位置の範囲"),
      testCase "a response of three elements" $ do
        p <- answering (cbor (TList [inlinesTerm [Text callSpan "SLOT"], TList [], TList []]))
        shout p @?= Left (BadOutput "応答の形が不正です"),
      testCase "a response whose diagnostics are not a list" $ do
        p <- answering (cbor (TList [inlinesTerm [Text callSpan "SLOT"], TInt 0]))
        shout p @?= Left (BadOutput "応答の形が不正です"),
      testCase "bytes after the CBOR of the response" $ do
        p <- answering (withDiagnostics [] <> BS.pack [0x00])
        shout p @?= Left (BadOutput "CBOR の後ろに余分なバイトがあります"),
      testCase "a Number out of int64 is out of range, G06009 (golem-doc ADR 0006)" $ do
        let numberOf n = TList [TList [TInt 9, TList [TInt 1, TInt 10, TInt 20], TTagged 30 (TList [TInteger n, TInt 1]), TNull]]
        mapM_
          ( \n -> do
              p <- answering (cbor (TList [numberOf n, TList []]))
              shout p @?= Left (BadOutput "スキーマに合いません: 整数が範囲の外です")
          )
          [2 ^ (63 :: Int), 2 ^ (70 :: Int), negate (2 ^ (63 :: Int)) - 1]
        p <- answering (cbor (TList [numberOf (2 ^ (63 :: Int) - 1), TList []]))
        fmap fst (shout p) @?= Right [Number callSpan (2 ^ (63 :: Int) - 1) Nothing],
      testCase "a filter that answers with inlines instead of a document" $ do
        let doc = Document (FileId 1) [Block callSpan Nothing Nothing (Paragraph Nothing [Text callSpan "a"])]
        p <- answering (withDiagnostics [])
        case applyFilter p "upper" (mkSpan (FileId 0) 0 0) doc of
          Left (BadOutput _) -> pure ()
          other -> assertFailure (show other)
    ]

-- | The channels of a plugin (golem-doc ADR 0007).
channelTests :: TestTree
channelTests =
  testGroup
    "the channels of a plugin (golem-doc ADR 0007)"
    [ testCase "the channels field of the description gives the channels" $ do
        p <- answering (withDiagnostics [])
        pluginChannels p @?= [ChannelDecl "glossary" OrderReading False, ChannelDecl "people" OrderDocument True],
      testCase "a description of two lists is bad output" $ do
        wasm <- fixedPlugin (cbor (TList [TList [TString "shout"], TList [TString "upper"]])) (withDiagnostics [])
        loadPlugin wasm >>= (@?= Left (BadOutput "golem_describe の形が不正です")) . void,
      testCase "an item of a channel the plugin declares comes back" $ do
        let it = item "glossary" (Just "かな") [Text callSpan "語"]
        p <- answering (itemsResponse [it])
        fmap fst (shout p) @?= Right [it],
      testCase "an item of a channel the plugin does not declare is bad output" $ do
        p <- answering (itemsResponse [item "other" Nothing [Text callSpan "語"]])
        shout p @?= Left (BadOutput "宣言していないチャネルです: other"),
      testCase "an item of a channel in reading order without a reading is bad output" $ do
        p <- answering (itemsResponse [item "glossary" Nothing [Text callSpan "語"]])
        shout p @?= Left (BadOutput "読みの順のチャネルの項目には読みが要ります: glossary")
        p' <- answering (itemsResponse [item "glossary" (Just "") [Text callSpan "語"]])
        shout p' @?= Left (BadOutput "読みの順のチャネルの項目には読みが要ります: glossary"),
      testCase "an item whose body holds a note is bad output" $ do
        p <- answering (itemsResponse [item "people" Nothing [Note callSpan 1 Nothing (noteBody callSpan [Text callSpan "注"])]])
        shout p @?= Left (BadOutput "チャネルの項目の本文に置けない要素があります")
    ]
  where
    item c r body = ChannelItem callSpan (ChannelItemData c (Just "k") r body)
    itemsResponse is = cbor (TList [inlinesTerm is, TList []])

malformedDescriptionTests :: TestTree
malformedDescriptionTests =
  testGroup
    "a malformed golem_describe is rejected when loading"
    [ testCase "a description of one list" $ do
        wasm <- fixedPlugin (cbor (TList [TList [TString "shout"]])) (withDiagnostics [])
        loadPlugin wasm >>= (@?= Left (BadOutput "golem_describe の形が不正です")) . void,
      testCase "a command name that is not a string" $ do
        wasm <- fixedPlugin (cbor (TMap [(TString "commands", TList [TInt 1])])) (withDiagnostics [])
        loadPlugin wasm >>= (@?= Left (BadOutput "名前が文字列ではありません")) . void,
      testCase "a filter name that is not a string" $ do
        wasm <- fixedPlugin (cbor (TMap [(TString "filters", TList [TBool True])])) (withDiagnostics [])
        loadPlugin wasm >>= (@?= Left (BadOutput "名前が文字列ではありません")) . void
    ]

-- | The reasons of G06005 and G06009 as golem-plugin ADR 0003 writes them.
describeErrorTests :: TestTree
describeErrorTests =
  testGroup
    "describePluginError (golem-plugin ADR 0003)"
    [ testCase "CompileFailed" $ describePluginError (CompileFailed "d") @?= "プラグインを読み込めません: d",
      testCase "HasImports" $ describePluginError (HasImports ["env.now", "env.rand"]) @?= "プラグインが import を要求しています: env.now, env.rand",
      testCase "AbiMismatch" $ describePluginError (AbiMismatch 5) @?= "プラグインの ABI のバージョンが異なります: 5",
      testCase "MissingExport" $ describePluginError (MissingExport "golem_invoke") @?= "プラグインが関数を公開していません: golem_invoke",
      testCase "OutOfFuel" $ describePluginError (OutOfFuel "detail") @?= "プラグインの実行が命令数の上限を超えました",
      testCase "Trapped" $ describePluginError (Trapped "d") @?= "プラグインの実行が失敗しました（メモリの上限を超えた場合を含む）: d",
      testCase "InstantiateFailed" $ describePluginError (InstantiateFailed "d") @?= "プラグインを起動できません: d",
      testCase "BadOutput" $ describePluginError (BadOutput "d") @?= "プラグインの出力が不正です: d"
    ]
