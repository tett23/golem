{- | The redlines of a book at preflight (root ADR 0678): the unresolved
tickets of .golem/redlines/ and the proposals whose application cannot be
confirmed stop a submission. The fixtures are written for Golem until the
data shared with Aleph ADR 0246 exists (the roadmap).
-}
module RedlinesSpec (tests) where

import Data.ByteString qualified as BS
import Data.List (isSuffixOf, sort)
import Data.Map.Strict qualified as Map
import Data.Text (Text)
import Data.Text qualified as T
import Golem.Preflight.Redlines
import Golem.Preflight.Rules
import Golem.Syntax
import System.Directory (doesDirectoryExist, listDirectory)
import System.FilePath ((</>))
import Test.Tasty
import Test.Tasty.HUnit

fixtures :: FilePath
fixtures = "test/fixtures/redlines"

-- | The tickets of a fixture as golem preflight lists them, in the order given.
entriesOf :: FilePath -> IO [(FilePath, Entry)]
entriesOf root = do
  let dir = root </> redlinesDir
  exists <- doesDirectoryExist dir
  names <- if exists then listDirectory dir else pure []
  mapM (\n -> (redlinesDir <> "/" <> n,) <$> if ".json" `isSuffixOf` n then EntryBytes <$> BS.readFile (dir </> n) else pure (EntryUnreadable "想定外のファイル")) names

-- | The manuscripts the tickets of a fixture name.
manuscriptsOf :: FilePath -> [(FilePath, Entry)] -> IO (Map.Map FilePath BS.ByteString)
manuscriptsOf root es = Map.fromList <$> mapM (\t -> (t,) <$> BS.readFile (root </> t)) (ticketTargets es)

findingsOf :: String -> IO [Finding]
findingsOf name = do
  let root = fixtures </> name
  es <- entriesOf root
  ms <- manuscriptsOf root es
  pure (findings es ms)

codesOf :: [Finding] -> [(Text, Maybe Text)]
codesOf = map (\f -> (fiCode f, fiId f))

rl :: Int -> Text
rl n = "rl-01937a2b-0000-7000-8000-" <> T.justifyRight 12 '0' (T.pack (show n))

diagnosticsOf :: Level -> [Finding] -> [Diagnostic]
diagnosticsOf level = redlineDiagnostics level (const (FileId 0))

-- | Every text a diagnostic shows: the message and the facts.
shown :: Diagnostic -> [Text]
shown d = diagMessage d : concatMap (\(k, v) -> k : factTexts v) (diagFacts d)
  where
    factTexts = \case
      FactText t -> [t]
      FactTexts ts -> ts
      FactInt _ -> []
      FactInts _ -> []
      FactBool _ -> []

tests :: TestTree
tests =
  testGroup
    "redlines (root ADR 0678)"
    [ testCase "root_adr0678_i1_gate: suggestion, comment and query open are G09115, one per ID" $ do
        fs <- findingsOf "open-kinds"
        codesOf fs @?= [("G09115", Just (rl n)) | n <- [1, 2, 3]]
        map fiKind fs @?= map Just ["suggestion", "comment", "query"]
        map fiStatus fs @?= replicate 3 (Just "open")
        map fiPath fs @?= replicate 3 "chapters/02.gm",
      testCase "root_adr0678_i1_gate: reopened after a rejection is G09115" $ do
        fs <- findingsOf "reopened"
        codesOf fs @?= [("G09115", Just (rl 4))],
      testCase "root_adr0678_i1_gate: rejected, answered, applied and confirmed, and merged pass" $ do
        fs <- findingsOf "resolved"
        codesOf fs @?= [],
      testCase "root_adr0678_i1_gate: a ticket applied over a manuscript rolled back is G09116" $ do
        fs <- findingsOf "rolled-back"
        codesOf fs @?= [("G09116", Just (rl 40))],
      testCase "root_adr0678_i1_gate: a status not replayed from the events is G09116" $ do
        fs <- findingsOf "forged-status"
        codesOf fs @?= [("G09116", Just (rl 20))],
      testCase "root_adr0678_i1_gate: broken JSON, an unknown version, a forged hash, a missing parent, a wrong name, a conflict, a changed quote and a temporary file are G09116" $ do
        fs <- findingsOf "broken"
        map fiCode fs @?= replicate 8 "G09116"
        map fiTicket fs @?= sort (map fiTicket fs)
        map fiId fs @?= [Nothing, Just (rl 31), Just (rl 32), Just (rl 33), Nothing, Just (rl 36), Just (rl 37), Nothing]
        map fiReason fs
          @?= [ "JSON のオブジェクトとして読めません",
                "未知の版です",
                "イベントのハッシュが一致しません",
                "親のイベントがありません",
                "ファイル名と redline_id が一致しません",
                "並行する変更が統合されていません",
                "反映後の引用の変更が再確認されていません",
                "想定外のファイル"
              ],
      testCase "root_adr0678_i1_gate: a book whose tickets were all deleted passes" $ do
        findings [] Map.empty @?= []
        es <- entriesOf (fixtures </> "no-such-book")
        es @?= [],
      testCase "root_adr0678_i1_gate: tickets that change during the check are G09116" $ do
        es <- entriesOf (fixtures </> "open-kinds")
        changedDuring es es @?= []
        changedDuring es (reverse es) @?= []
        map fiCode (changedDuring es (drop 1 es)) @?= ["G09116"]
        map fiCode (changedDuring es [(p, EntryBytes "{}") | (p, _) <- es]) @?= ["G09116"],
      testCase "root_adr0678_i1_gate: an unreadable path is G09116 with the path" $ do
        let fs = findings [(redlinesDir <> "/link.json", EntryUnreadable "リンク")] Map.empty
        codesOf fs @?= [("G09116", Nothing)]
        map fiPath fs @?= [T.pack (redlinesDir <> "/link.json")],
      testCase "root_adr0678_i1_gate: the levels of the built-in rules" $ do
        map ruRedlines [printRules, basicRules, noneRules] @?= [LevelError, LevelWarning, LevelOff]
        fs <- findingsOf "open-kinds"
        map diagSeverity (diagnosticsOf LevelError fs) @?= replicate 3 Error
        map diagSeverity (diagnosticsOf LevelWarning fs) @?= replicate 3 Warning
        diagnosticsOf LevelOff fs @?= [],
      testCase "root_adr0678_i1_gate: the diagnostics show no bodies, names nor replies" $ do
        fs <- concat <$> mapM findingsOf ["open-kinds", "broken", "rolled-back", "forged-status"]
        let texts = concatMap shown (diagnosticsOf LevelError fs)
            private = ["編集者の名前", "著者の名前", "返信の本文", "質問の本文", "u-editor", "u-author"]
        [t | t <- texts, p <- private, p `T.isInfixOf` t] @?= [],
      testCase "root_adr0678_i1_gate: the facts carry the ID, the path, the kind, the status and the reason" $ do
        fs <- findingsOf "reopened"
        map (map fst . diagFacts) (diagnosticsOf LevelError fs) @?= [["redline-id", "path", "kind", "status", "reason", "span"]],
      testCase "root_adr0678_i2_order: the same tickets in another order give the same diagnostics" $ do
        es <- concat <$> mapM (\n -> entriesOf (fixtures </> n)) ["broken"]
        ms <- manuscriptsOf (fixtures </> "broken") es
        let render = map (T.pack . show) . diagnosticsOf LevelError
        render (findings (reverse es) ms) @?= render (findings es ms),
      testCase "the rules read [redlines] severity" $ do
        fmap ruRedlines (parseRules (FileId 0) "[redlines]\nseverity = \"warning\"\n") @?= Right LevelWarning
        fmap ruRedlines (parseRules (FileId 0) "based-on = \"screen\"\n") @?= Right LevelWarning,
      testCase "root_adr0711_i1_unknown_type: an event with a type outside the eleven kinds is G09116" $ do
        fs <- findingsOf "unknown-type"
        codesOf fs @?= [("G09116", Just (rl 41))],
      testCase "root_adr0711_i2_parents: events whose parents do not match the event type are G09116" $ do
        fs <- findingsOf "bad-parents"
        codesOf fs @?= [("G09116", Just (rl 42)), ("G09116", Just (rl 43))]
    ]
