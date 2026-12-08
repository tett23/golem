{-# LANGUAGE GADTs #-}

module HostSpec (hostTests) where

import Control.Monad (forM_)
import Data.Int (Int64)
import Data.Text (Text)
import Golem.Doc.IR qualified as IR
import Golem.Doc.Validate (validateInlines)
import Golem.Emet (runBundled, runBundledBodyWithLimit, runBundledInlinesWithLimit, runBundledWithLimit)
import Golem.Emet.Host
import Golem.Emet.IR qualified as Codec
import Golem.Syntax
import Support qualified as S
import Test.Tasty
import Test.Tasty.HUnit

hostTests :: TestTree
hostTests =
  testGroup
    "bundled commands"
    [ testCase "root ADR 0570 I1: a missing phase handler cannot perform an operation" $ do
        let (result, events, _) = runBundled BuildTable CollectDependencies handler S.callSpan []
        fmap diagCode (either Right (const (Left ())) result) @?= Right (DiagnosticCode "E05109")
        events @?= [],
      testCase "root ADR 0570 I2: import lookup precedes binding and carries the lookup result" $ do
        let (result, events, _) = runBundled BindImport EvaluateManuscript handler S.callSpan []
        result @?= Right []
        events @?= ["lookup", "bind unreadable"],
      testCase "root ADR 0583 I1: host-owned import tags match all bundled import outcomes" $
        forM_ [ImportFound, ImportMissing, ImportUnreadable] $ \lookupResult -> do
          let importHandler :: BundledHandler (Maybe ImportLookup)
              importHandler = BundledHandler $ \request current -> case request of
                LookupImportExports -> (Right lookupResult, current, [])
                BindImportExports bound -> (Right (), Just bound, [])
                _ -> (Left fatal, current, [])
              (result, boundResult, ds) = runBundled BindImport EvaluateManuscript importHandler S.callSpan Nothing
          result @?= Right []
          boundResult @?= Just lookupResult
          ds @?= [],
      testCase "root ADR 0570 I4: discard state on failure and retain reported diagnostics" $ do
        let (result, events, reports) = runBundled BindImport EvaluateManuscript failingHandler S.callSpan []
        result @?= Left fatal
        events @?= []
        reports @?= [reported],
      testCase "root ADR 0570 I5: the bundled command builds a table without changing its cells" $ do
        let (result, events, _) = runBundled BuildTable EvaluateManuscript handler S.callSpan []
        result @?= Right [IR.Block S.callSpan Nothing Nothing (IR.TableBlock table)]
        events @?= ["read"],
      testCase "root ADR 0570 I5: driver tables retain style metadata at the table and body boundaries" $ do
        let styled = table {IR.tableStyleName = Just "data-table"}
            tableBlock = IR.Block S.callSpan Nothing Nothing (IR.TableBlock styled)
            tableHandler :: BundledHandler ()
            tableHandler = BundledHandler $ \request st -> case request of
              ReadTable -> (Right (TableReady [styled]), st, [])
              EvaluateBodyContents _ _ -> (Right ([tableBlock], 0), st, [])
              _ -> (Left fatal, st, [])
            (tableResult, _, _) = runBundled BuildTable EvaluateManuscript tableHandler S.callSpan ()
            (bodyResult, _, _, _) = runBundledBodyWithLimit 100 tableHandler S.callSpan (Just "en") ()
        tableResult @?= Right [tableBlock]
        bodyResult @?= Right [tableBlock],
      testCase "root ADR 0570 I6: ordinary Emet can still pattern-match a table cell" $ do
        let input = [IR.Block S.callSpan Nothing Nothing (IR.TableBlock table)]
            (encoded, carried) = Codec.runEnc (Codec.encodeBlocks input)
            source = "import Golem.Inline\nimport Golem.Block\ncell :: Blocks -> Inlines\ncell blocks = case blocks of {\n  [Block.TableBlock (Block.Table _ _ _ _ _ _ [[xs]])] -> xs\n  _ -> []\n}\n"
        result <- S.call source "cell" [encoded] >>= S.ok
        Codec.decodeInlines carried S.callSpan result @?= Right [IR.Text (mkSpan (FileId 72) 8 11) "value"],
      testCase "root ADR 0570 I4, I5: Emet emits the table diagnostics in order" $ do
        let (result, events, reports) = runBundled BuildTable EvaluateManuscript reportingHandler S.callSpan []
        result @?= Right []
        events @?= ["read", "reported", "another"]
        reports @?= [reported, another],
      testCase "root ADR 0570 I3: body evaluation inherits the remaining budget and returns its cost" $ do
        let body = [IR.Block S.callSpan Nothing Nothing (IR.Paragraph Nothing [])]
            bodyHandler :: Int64 -> BundledHandler [(Int64, Maybe Text)]
            bodyHandler consumed = BundledHandler $ \request recorded -> case request of
              EvaluateBodyContents remaining language ->
                (Right (body, consumed), recorded <> [(remaining, language)], [])
              _ -> (Left fatal, recorded, [])
            (result, events, reports, used) = runBundledBodyWithLimit 100 (bodyHandler 3) S.callSpan (Just "en") []
            (_, _, _, unused) = runBundledBodyWithLimit 100 (bodyHandler 0) S.callSpan (Just "en") []
        result @?= Right body
        reports @?= []
        used @?= unused + 3
        case events of
          [(remaining, Just "en")] -> assertBool "entry and effect have already consumed steps" (remaining > 0 && remaining < 100)
          _ -> assertFailure (show events),
      testCase "root ADR 0570 I5: bundled inline note keeps the returned source positions" $ do
        let notes = [IR.Text (mkSpan (FileId 72) 8 11) "note"]
            notesHandler :: BundledHandler [Text]
            notesHandler = BundledHandler $ \request recorded -> case request of
              ReferenceNamedNote -> (Right notes, recorded <> ["reference"], [])
              _ -> (Left fatal, recorded, [])
            (result, events, _, _) = runBundledInlinesWithLimit 100 ReferenceNote EvaluateManuscript notesHandler S.callSpan []
        result @?= Right notes
        events @?= ["reference"],
      testCase "root ADR 0570 I5: the driver resolves named footnotes and endnotes after bundled commands return" $ do
        let src = mkSpan (FileId 72) 8 11
            notes = [IR.Note src 1 (Just "chapter-note") [], IR.Endnote src 2 Nothing []]
            body = [IR.Block src Nothing Nothing (IR.Paragraph Nothing [IR.Color src "red" notes])]
            noteHandler :: BundledHandler ()
            noteHandler = BundledHandler $ \request st -> case request of
              ReferenceNamedNote -> (Right notes, st, [])
              EvaluateBodyContents _ _ -> (Right (body, 0), st, [])
              LookupFrameValue -> (Right (Just ("box", body)), st, [])
              _ -> (Left fatal, st, [])
            (inlineResult, _, _, _) = runBundledInlinesWithLimit 100 ReferenceNote EvaluateManuscript noteHandler S.callSpan ()
            (bodyResult, _, _, _) = runBundledBodyWithLimit 100 noteHandler S.callSpan (Just "en") ()
            (frameResult, _, _) = runBundled BuildFrameValue EvaluateManuscript noteHandler S.callSpan ()
        inlineResult @?= Right notes
        bodyResult @?= Right body
        frameResult @?= Right [IR.Block S.callSpan Nothing Nothing (IR.FrameBlock "box" body)],
      testCase "root ADR 0570 I5: a malformed note without a driver number still fails validation" $ do
        let malformedHandler :: BundledHandler ()
            malformedHandler = BundledHandler $ \request st -> case request of
              ReferenceNamedNote -> (Right [IR.Note S.callSpan 0 Nothing []], st, [])
              _ -> (Left fatal, st, [])
            (result, _, _, _) = runBundledInlinesWithLimit 100 ReferenceNote EvaluateManuscript malformedHandler S.callSpan ()
        fmap diagCode (either Right (const (Left ())) result) @?= Right (DiagnosticCode "E06104"),
      testCase "root ADR 0570 I6: ordinary Emet still rejects an empty footnote passed through as input" $ do
        let (input, carried) = Codec.runEnc (Codec.encodeInlines [IR.Note S.callSpan 1 Nothing []])
        output <- S.call "import Golem.Inline\nidentity :: Inlines -> Inlines\nidentity xs = xs\n" "identity" [input] >>= S.ok
        case Codec.decodeInlines carried S.callSpan output of
          Left err -> assertFailure (show err)
          Right inlines ->
            validateInlines (const (Just maxBound)) (Codec.carriedDeferred carried) inlines @?= ["脚注の本文は一つ以上の段落です"],
      testCase "root ADR 0570 I3, I4: a variable and named note inherit the budget and may update state with no blocks" $ do
        let countedHandler :: Int64 -> BundledHandler [(Text, Int64)]
            countedHandler consumed = BundledHandler $ \request recorded -> case request of
              BindVariableValue remaining -> (Right consumed, recorded <> [("variable", remaining)], [])
              RegisterNamedNote remaining -> (Right consumed, recorded <> [("definition", remaining)], [])
              _ -> (Left fatal, recorded, [])
            run action consumed = runBundledWithLimit 100 action EvaluateManuscript (countedHandler consumed) S.callSpan []
            assertCounted action expectedName = do
              let (result, events, reports, used) = run action 5
                  (_, _, _, unused) = run action 0
                  (exhausted, rolledBack, _, exhaustedSteps) = run action 100
              fmap diagCode (either Right Left exhausted) @?= Right (DiagnosticCode "E04100")
              rolledBack @?= []
              exhaustedSteps @?= 101
              result @?= Right []
              reports @?= []
              used @?= unused + 5
              case events of
                [(event, remaining)] -> do
                  event @?= expectedName
                  assertBool "entry and effect have already consumed steps" (remaining > 0 && remaining < 100)
                _ -> assertFailure (show events)
        assertCounted SetVariable "variable"
        assertCounted DefineNote "definition",
      testCase "root ADR 0570 I5: bundled frame preserves the input body beneath its new block" $ do
        let (result, events, _) = runBundled BuildFrameValue EvaluateManuscript handler S.callSpan []
        result @?= Right [IR.Block S.callSpan Nothing Nothing (IR.FrameBlock "box" frameBody)]
        events @?= ["frame"],
      testCase "root ADR 0570 I5: bundled printings choose the available style before using the default" $ do
        let src = mkSpan (FileId 72) 8 11
            (result, events, _) = runBundled BuildPrintings EvaluateManuscript handler S.callSpan []
        result @?= Right [IR.Block S.callSpan Nothing Nothing (IR.Paragraph Nothing [IR.Text src "default"])]
        events @?= ["style", "context"],
      testCase "root ADR 0570 I6: bundled IR includes channel outputs" $ do
        let (result, events, _) = runBundled BuildContents EvaluateManuscript handler S.callSpan []
        result @?= Right [IR.Block S.callSpan Nothing Nothing (IR.ChannelOutput (IR.TocOutput 2))]
        events @?= [],
      testCase "root ADR 0570 I6: a project module cannot name a bundled requirement" $ do
        let src = "readAsset :: Nat -> <asset> Nat\nreadAsset x = x\n"
            diags = fst (S.load src)
        map diagCode (filter isError diags) @?= [DiagnosticCode "E05100"],
      testCase "root ADR 0570 I3, I6: a project module cannot fabricate a private source reference" $ do
        let (diags, program) = S.load "import Golem.Block\nescape :: Blocks\nescape = List.map Block.TableBlock (Host.readTable Host.TableSource)\n"
        assertBool "the ordinary prelude does not contain the driver's Host module" (any isError diags)
        assertBool "no checked program" (case program of Nothing -> True; Just _ -> False)
    ]

handler :: BundledHandler [Text]
handler = BundledHandler $ \request events -> case request of
  DeclareImport -> (Right (), events <> ["declare"], [])
  LookupImportExports -> (Right ImportUnreadable, events <> ["lookup"], [])
  BindImportExports ImportUnreadable -> (Right (), events <> ["bind unreadable"], [])
  BindImportExports _ -> (Left fatal, events, [])
  ReadTable -> (Right (TableReady [table]), events <> ["read"], [])
  ReportDiagnostic d -> (Right (), events <> [diagMessage d], [d])
  LookupFrameValue -> (Right (Just ("box", frameBody)), events <> ["frame"], [])
  LookupPrintingStyle -> (Right Nothing, events <> ["style"], [])
  ReadPrintingContext -> (Right [[IR.Text (mkSpan (FileId 72) 8 11) "default"]], events <> ["context"], [])
  _ -> (Left fatal, events, [])

reportingHandler :: BundledHandler [Text]
reportingHandler = BundledHandler $ \request events -> case request of
  ReadTable -> (Right TableRejected, events <> ["read"], [reported, another])
  _ -> runHostRequest handler request events

failingHandler :: BundledHandler [Text]
failingHandler = BundledHandler $ \request events -> case request of
  BindImportExports _ -> (Left fatal, events <> ["bind"], [reported])
  _ -> runHostRequest handler request events

frameBody :: [IR.Block]
frameBody = [IR.Block (mkSpan (FileId 72) 8 11) Nothing Nothing (IR.Paragraph Nothing [])]

table :: IR.Table
table =
  let sp = mkSpan (FileId 72) 8 11
   in IR.plainTable [IR.AlignRight] [[IR.Text sp "header"]] [[[IR.Text sp "value"]]]

fatal :: Diagnostic
fatal = diagnostic "G02279" Error S.callSpan "failed"

reported :: Diagnostic
reported = diagnostic "G02102" Warning S.callSpan "reported"

another :: Diagnostic
another = diagnostic "G02101" Notice S.callSpan "another"
