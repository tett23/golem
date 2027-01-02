{-# LANGUAGE DataKinds #-}

module FileMoveSpec (fileMoveTests) where

import Control.Concurrent (forkIO)
import Control.Exception (finally)
import Control.Monad (void)
import Data.Aeson (Value (..), object, toJSON, (.=))
import Data.Aeson.Key (fromText)
import Data.Aeson.KeyMap qualified as KM
import Data.ByteString qualified as BS
import Data.Proxy (Proxy (..))
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Data.Text.IO qualified as TIO
import Golem.Lsp.FileMove.Chapters (ByteEdit, ChapterTransfer (..), Partition, Placement (..), partitionChapters, partitionOutgoing, partitionTransfers, rebuildChapters)
import Golem.Lsp.FileRename (planWikiMove)
import Golem.Lsp.Server (runGolemLspWithHandles)
import Language.LSP.Protocol.Message qualified as M
import Language.LSP.Protocol.Types qualified as L
import Language.LSP.Test qualified as LT
import Support (noTypesetters)
import System.Directory (canonicalizePath, createDirectoryIfMissing, createFileLink, doesPathExist)
import System.FilePath ((</>))
import System.IO (hClose)
import System.IO.Temp (withSystemTempDirectory)
import System.Process (createPipe)
import Test.Tasty (TestTree, testGroup)
import Test.Tasty.HUnit (assertBool, assertFailure, testCase, (@?=))
import Toml.Syntax (parseRawToml)
import Toml.Syntax.Types (Expr (..), Val (..))

{- | Transfer complete chapter occurrences from a source manifest to a
destination, through the product's 'partitionChapters' and
'rebuildChapters'. Text between the value spans is assigned to the
adjacent chapters, including comments after commas.
-}
transferChapters :: (FilePath -> Either String (Maybe (FilePath, FilePath))) -> Text -> Maybe Text -> Either String ([ByteEdit], [ByteEdit], [ChapterTransfer])
transferChapters moved source destination = do
  part <- partitionChapters (\path -> path >>= fmap (maybe Keep (uncurry (Transfer () 0))) . moved) source
  if null (partitionTransfers part)
    then pure ([], [], [])
    else do
      replaceDestination <- traverse (append [node | (_, _, node) <- partitionOutgoing part]) destination
      pure (rebuildChapters part [], concat replaceDestination, [transfer | (_, _, transfer) <- partitionTransfers part])
  where
    append transferred text = do
      existing <- partitionChapters (const (Right Keep)) text
      pure (rebuildChapters (existing :: Partition ()) transferred)

fileMoveTests :: TestTree
fileMoveTests =
  testGroup
    "root ADR 0399"
    [ testCase "root ADR 0687 I1, I3, A1: version two changes Markdown destinations across projects" $
        fixture $ \root -> do
          let notes = "😀 [章](<../元 作品/章/a.gm#top> \"見出し\")\n![画像](<../元 作品/章/figure.png?rev=1#thumb>)\n[章参照][key]\n\n[key]: <../元 作品/章/a.gm#ref>\n"
              path = root </> "別 作品" </> "notes.md"
          createDirectoryIfMissing True (root </> "別 作品" </> "build")
          TIO.writeFile (root </> "元 作品" </> "章" </> "figure.png") "fixture"
          TIO.writeFile path notes
          BS.writeFile (root </> "別 作品" </> "build" </> "ignored.md") (BS.pack [0xff])
          createFileLink (root </> "notes.md") (root </> "別 作品" </> "alias.md")
          (caps, result) <- sessionVersion 2 root (request root True)
          look ["capabilities", "experimental", "golem", "planFileMove"] caps @?= Number 2
          case result of
            Left err -> assertFailure (show err)
            Right plan -> do
              look ["version"] plan @?= Number 2
              let edits = concatMap (values . look ["edits"]) (values (look ["groups"] plan))
                  changed = [values (look ["edits"] t) | t <- edits, look ["textDocument", "uri"] t == uri root "別 作品/notes.md"]
              case changed of
                [changes] -> do
                  map (look ["newText"]) changes @?= map String ["新章/a.gm", "新章/figure.png", "新章/a.gm"]
                  map (look ["range", "start", "line"]) changes @?= map Number [0, 1, 4]
                _ -> assertFailure (show changed)
              let docs = values (look ["snapshot", "documents"] plan)
              assertBool "Markdown document was snapshotted" (uri root "別 作品/notes.md" `elem` map (look ["uri"]) docs)
              assertBool "generated and symlink entries are excluded as sources" $
                all (\d -> look ["uri"] d `notElem` [uri root "別 作品/build/ignored.md", uri root "別 作品/alias.md"]) docs
          TIO.readFile path >>= (@?= notes)
          doesPathExist (root </> "元 作品" </> "章" </> "figure.png") >>= (@?= True)
          (_, legacy) <- session root (request root True)
          case legacy of
            Right p -> do
              look ["version"] p @?= Null
              let edits = concatMap (values . look ["edits"]) (values (look ["groups"] p))
              assertBool "v1 does not claim to edit ordinary Markdown" (uri root "別 作品/notes.md" `notElem` map (look ["textDocument", "uri"]) edits)
            Left e -> assertFailure (show e),
      testCase "root ADR 0687 I2: an invalid Markdown input or a missing moved target fails" $
        fixture $ \root -> do
          let path = root </> "元 作品" </> "章" </> "notes.md"
              rejected = do
                (_, result) <- sessionVersion 2 root (request root True)
                case result of
                  Left (M.TResponseError _ _ (Just payload)) ->
                    map (look ["uri"]) (values (look ["issues"] payload)) @?= [uri root "元 作品/章/notes.md"]
                  other -> assertFailure (show other)
          BS.writeFile path (BS.pack [0xff])
          rejected
          TIO.writeFile path "[missing](missing.png?rev=1#top)\n"
          rejected
          TIO.readFile path >>= (@?= "[missing](missing.png?rev=1#top)\n"),
      testCase "root ADR 0687 I1: version two keeps the references of version one and adds Markdown" $
        fixture $ \root -> do
          TIO.writeFile (root </> "元 作品" </> "named-plot.csv") "scene,file\none,章/a.gm\n"
          TIO.writeFile (root </> "別 作品" </> "notes.md") "[章](../元%20作品/章/a.gm)\n"
          let params = set "newUri" (uri root "元 作品/新章") $ set "projects" (jsonArray [object ["uri" .= uri root "元 作品", "plotCsv" .= uri root "元 作品/named-plot.csv"], object ["uri" .= uri root "別 作品", "plotCsv" .= Null]]) (request root True)
              changedDocs = fmap (map (look ["textDocument", "uri"]) . concatMap (values . look ["edits"]) . values . look ["groups"])
          (_, v1) <- session root params
          (_, v2) <- sessionVersion 2 root params
          case (changedDocs v1, changedDocs v2) of
            (Right old, Right new) -> do
              assertBool "every reference kind of version one is planned" (all (`elem` new) old)
              assertBool "the manifest, the plot and the Wiki link are among them" (all (`elem` old) [uri root "元 作品/manifest.toml", uri root "元 作品/named-plot.csv", uri root "notes.md", uri root "元 作品/章/a.gm"])
              assertBool "the Markdown link is added" (uri root "別 作品/notes.md" `elem` new && uri root "別 作品/notes.md" `notElem` old)
            other -> assertFailure (show other),
      testCase "root ADR 0687 I1: a rename in the same folder edits the image path and keeps the query and fragment" $
        fixture $ \root -> do
          TIO.writeFile (root </> "元 作品" </> "章" </> "figure.png") "fixture"
          TIO.writeFile (root </> "別 作品" </> "notes.md") "![画像](../元%20作品/章/figure.png?rev=1#thumb)\n"
          let params = set "oldUri" (uri root "元 作品/章/figure.png") $ set "newUri" (uri root "元 作品/章/図 2.png") $ request root True
          (_, result) <- sessionVersion 2 root params
          case result of
            Right plan -> do
              let edits = concatMap (values . look ["edits"]) (values (look ["groups"] plan))
              [map (look ["newText"]) (values (look ["edits"] t)) | t <- edits, look ["textDocument", "uri"] t == uri root "別 作品/notes.md"]
                @?= [[String "../元%20作品/章/図%202.png"]]
            Left err -> assertFailure (show err),
      testCase "root ADR 0687 I1: a destination in a table keeps no stray escape of its pipe" $
        fixture $ \root -> do
          TIO.writeFile (root </> "別 作品" </> "|old.png") "fixture"
          TIO.writeFile (root </> "別 作品" </> "notes.md") "| a |\n| - |\n| [x](\\|old.png) |\n"
          let params = set "oldUri" (uri root "別 作品/|old.png") $ set "newUri" (uri root "別 作品/new.png") $ request root True
          (_, result) <- sessionVersion 2 root params
          case result of
            Right plan -> do
              let edits = concatMap (values . look ["edits"]) (values (look ["groups"] plan))
              [map (\c -> (look ["range", "start"] c, look ["newText"] c)) (values (look ["edits"] t)) | t <- edits, look ["textDocument", "uri"] t == uri root "別 作品/notes.md"]
                @?= [[(object ["line" .= (2 :: Int), "character" .= (6 :: Int)], String "new.png")]]
            Left err -> assertFailure (show err),
      testCase "root ADR 0399 A1: a single request plans both manifests and returns the open Wiki snapshot" $
        fixture $ \root -> do
          (caps, result) <- session root (request root True)
          look ["capabilities", "experimental", "golem", "planFileMove"] caps @?= Number 1
          case result of
            Left err -> assertFailure (show err)
            Right plan -> do
              look ["complete"] plan @?= Bool True
              let groups = values (look ["groups"] plan)
                  chapters = values (look ["chapters"] plan)
              length groups @?= 3
              map (look ["sourceIndices"]) chapters
                @?= map (jsonArray . map Number) [[0, 0], [0, 1], [1]]
              let docs = values (look ["snapshot", "documents"] plan)
              assertBool "the unsaved Wiki snapshot is retained" $
                any (\doc -> look ["uri"] doc == uri root "notes.md" && look ["version"] doc == Number 12) docs
          doesPathExist (root </> "元 作品" </> "章") >>= (@?= True)
          doesPathExist (root </> "別 作品" </> "新章") >>= (@?= False),
      testCase "root ADR 0399 I5: incomplete inventory returns a structured error" $
        fixture $ \root -> do
          (_, result) <- session root (request root False)
          case result of
            Left (M.TResponseError _ _ (Just payload)) ->
              length (values (look ["issues"] payload)) @?= 1
            other -> assertFailure (show other),
      testCase "root ADR 0399 I2, root ADR 0495 I3: chapter partition keeps nested table attributes and comments" $ do
        let source = "# manifest\nchapters = [\n  # moving-group\n  [\n    \"sub/a.gm\", # moving-a\n    {file='sub/b.gm', master='special', page-numbering={start=3}},\n  ],\n  # staying\n  \"remain.gm\"\n]\n[metadata]\ntitle=\"Old\"\n"
            dest = "chapters = [\"existing.gm\"] # outside\n[metadata]\ntitle=\"New\"\n"
            move path
              | Just suffix <- T.stripPrefix "sub/" (T.pack path) =
                  Right (Just ("target/new/" <> T.unpack suffix, "new/" <> T.unpack suffix))
              | otherwise = Right Nothing
        case transferChapters move source (Just dest) of
          Right ([a], [b], summary) -> do
            map chapterIndices summary @?= [[0, 0], [0, 1]]
            let oldText = applyEdit source a
                newText = applyEdit dest b
            case (parseRawToml oldText, parseRawToml newText) of
              (Right _, Right _) -> pure ()
              _ -> assertFailure ("invalid modified manifests: " <> show (oldText, newText))
            assertBool "unmoved source commentary stays" ("# manifest" `T.isInfixOf` oldText && "# staying" `T.isInfixOf` oldText)
            assertBool "moved commentary, destination metadata and table attributes survive" $
              all (`T.isInfixOf` newText) ["# moving-group", "# moving-a", "master='special'", "page-numbering={start=3}", "# outside", "existing.gm"]
          other -> assertFailure (show other),
      testCase "root ADR 0399 I2, root ADR 0495 I3: array-table chapters retain attributes and attached comments" $ do
        let source = "title = 'other key'\n# moving\n[[chapters]]\nfile = 'a.gm' # line note\n[chapters.page-numbering]\nstart = 3\n\n[metadata]\ntitle = 'keep'\n"
            dest = "[[chapters]]\nfile = 'before.gm'\n"
            move _ = Right (Just ("destination/new/a.gm", "new/a.gm"))
        case transferChapters move source (Just dest) of
          Right (a, b, summary) -> do
            map chapterIndices summary @?= [[0]]
            let oldText = foldr (flip applyEdit) source a
                newText = foldr (flip applyEdit) dest b
            assertBool "unrelated keys are untouched" ("title = 'other key'" `T.isInfixOf` oldText && "title = 'keep'" `T.isInfixOf` oldText)
            assertBool "moved array table attributes and comments survive" $
              all (`T.isInfixOf` newText) ["# moving", "# line note", "page-numbering", "start = 3", "before.gm", "new/a.gm"]
            case (parseRawToml oldText, parseRawToml newText) of
              (Right _, Right _) -> pure ()
              _ -> assertFailure (show (oldText, newText))
          other -> assertFailure (show other),
      testCase "root ADR 0399 I1: moving a Wiki source preserves the closest basename target" $ do
        let move = [("p/note.md", "q/note.md")]
            sheets = [("p/note.md", Nothing), ("p/scene.md", Nothing), ("q/scene.md", Nothing)]
        planWikiMove move "p/note.md" sheets "[[scene#Heading|Label]]" @?= Right [(2, 7, "../p/scene.md")],
      testCase "root ADR 0399 I3, I5: a registered workspace without projects can return a complete empty plan" $
        withSystemTempDirectory "golem-move-no-project" $ \tmp -> do
          root <- canonicalizePath tmp
          createDirectoryIfMissing True (root </> "folder")
          TIO.writeFile (root </> "one.txt") "text"
          let params =
                object
                  [ "workspaceUri" .= uri root "",
                    "oldUri" .= uri root "one.txt",
                    "newUri" .= uri root "folder/one.txt",
                    "projects" .= ([] :: [Value]),
                    "wikiSheets" .= ([] :: [Value]),
                    "inventoryComplete" .= True,
                    "documents" .= ([] :: [Value])
                  ]
          (_, result) <- session root params
          case result of
            Left err -> assertFailure (show err)
            Right plan -> do
              look ["complete"] plan @?= Bool True
              look ["groups"] plan @?= jsonArray []
              length (values (look ["snapshot", "directories"] plan)) @?= 2,
      testCase "root ADR 0399 I1, I4: only explicitly listed plot files are edited" $
        fixture $ \root -> do
          let plot = "scene,file\none,章/a.gm\n"
          TIO.writeFile (root </> "元 作品" </> "named-plot.csv") plot
          TIO.writeFile (root </> "元 作品" </> "plot.csv") plot
          let params =
                set "newUri" (uri root "元 作品/新章")
                  $ set "projects" (jsonArray [object ["uri" .= uri root "元 作品", "plotCsv" .= uri root "元 作品/named-plot.csv"], object ["uri" .= uri root "別 作品", "plotCsv" .= Null]])
                  $ request root True
          (_, result) <- session root params
          case result of
            Left err -> assertFailure (show err)
            Right plan -> do
              let edits = concatMap (values . look ["edits"]) (values (look ["groups"] plan))
                  changedDocs = map (look ["textDocument", "uri"]) edits
              assertBool "enabled plot gets a path edit" (uri root "元 作品/named-plot.csv" `elem` changedDocs)
              assertBool "other CSV stays unchanged" (uri root "元 作品/plot.csv" `notElem` changedDocs),
      testCase "root ADR 0399 I6: individual manifest moves cannot create a nested project" $
        fixture $ \root -> do
          createDirectoryIfMissing True (root </> "別 作品" </> "notes")
          let params =
                set "oldUri" (uri root "元 作品/manifest.toml")
                  $ set "newUri" (uri root "別 作品/notes/manifest.toml")
                  $ request root True
          (_, result) <- session root params
          case result of
            Left (M.TResponseError _ _ (Just payload)) ->
              map (look ["uri"]) (values (look ["issues"] payload)) @?= [uri root "元 作品/manifest.toml"]
            other -> assertFailure (show other),
      testCase "root ADR 0399 I1, I5: a nested build directory can contain an Emet reference source" $
        fixture $ \root -> do
          createDirectoryIfMissing True (root </> "元 作品" </> "draft" </> "build")
          TIO.writeFile (root </> "元 作品" </> "a.txt") "asset"
          TIO.writeFile (root </> "元 作品" </> "draft" </> "build" </> "helper.emet") "r = File.read \"a.txt\"\n"
          let params =
                set "oldUri" (uri root "元 作品/a.txt")
                  $ set "newUri" (uri root "別 作品/a.txt")
                  $ request root True
          (_, result) <- session root params
          case result of
            Left (M.TResponseError _ _ (Just payload)) ->
              map (look ["uri"]) (values (look ["issues"] payload)) @?= [uri root "元 作品/draft/build/helper.emet"]
            other -> assertFailure (show other),
      testCase "root ADR 0399 I2, root ADR 0495 I3: chapter paths containing line breaks are valid TOML strings" $ do
        let source = "chapters=['x.gm']\n"
            target = "folder\nname/x.gm"
        case transferChapters (const (Right (Just (target, target)))) source (Just "chapters=[]\n") of
          Right (_, [edit], _) ->
            case parseRawToml (applyEdit "chapters=[]\n" edit) of
              Right [KeyValExpr _ (ValArray _ [ValString _ path])] -> path @?= T.pack target
              other -> assertFailure (show other)
          other -> assertFailure (show other),
      testCase "root ADR 0399 I1, I5: uppercase Markdown is included in the Wiki index" $
        fixture $ \root -> do
          TIO.writeFile (root </> "UPPER.MD") "[[元 作品/章/a.gm#heading|label]]\n"
          let sheets = values (look ["wikiSheets"] (request root True))
              params = set "wikiSheets" (jsonArray (sheets <> [object ["uri" .= uri root "UPPER.MD", "title" .= Null]])) (request root True)
          (_, result) <- session root params
          case result of
            Left err -> assertFailure (show err)
            Right plan -> do
              let edits = concatMap (values . look ["edits"]) (values (look ["groups"] plan))
              assertBool "uppercase Markdown gets an edit" (uri root "UPPER.MD" `elem` map (look ["textDocument", "uri"]) edits),
      testCase "root ADR 0399 I1, I6: cross-project image reference outside the destination fails with its range" $
        fixture $ \root -> do
          TIO.writeFile (root </> "元 作品" </> "image.svg") "<svg/>"
          TIO.writeFile (root </> "元 作品" </> "章" </> "a.gm") "@figure image.svg\n"
          (_, result) <- session root (request root True)
          case result of
            Left (M.TResponseError _ _ (Just payload)) -> do
              let issues = values (look ["issues"] payload)
              map (look ["uri"]) issues @?= [uri root "元 作品/章/a.gm"]
              map (look ["targetUri"]) issues @?= [uri root "元 作品/image.svg"]
              assertBool "range is attached" (all ((/= Null) . look ["range"]) issues)
            other -> assertFailure (show other),
      testCase "root ADR 0399 I3, I5: an undecodable indexed Emet document causes an error" $
        fixture $ \root -> do
          BS.writeFile (root </> "別 作品" </> "bad.emet") (BS.pack [0xff])
          (_, result) <- session root (request root True)
          case result of
            Left (M.TResponseError _ _ (Just payload)) ->
              map (look ["uri"]) (values (look ["issues"] payload)) @?= [uri root "別 作品/bad.emet"]
            other -> assertFailure (show other),
      testCase "root ADR 0399 I6: symlinks inside the move subtree are rejected" $
        fixture $ \root -> do
          createFileLink (root </> "notes.md") (root </> "元 作品" </> "章" </> "alias.md")
          (_, result) <- session root (request root True)
          case result of
            Left (M.TResponseError _ _ (Just payload)) ->
              map (look ["uri"]) (values (look ["issues"] payload)) @?= [uri root "元 作品/章/alias.md"]
            other -> assertFailure (show other),
      testCase "root ADR 0890 I3: the plan of a move keeps the target of every import" $
        fixture $ \root -> do
          createDirectoryIfMissing True (root </> "元 作品" </> "fn" </> "sub")
          createDirectoryIfMissing True (root </> "元 作品" </> "lib")
          createDirectoryIfMissing True (root </> "tools")
          TIO.writeFile (root </> "元 作品" </> "fn" </> "a.emet") "import \"lib.emet\"\nimport \"./sub/b.emet\"\n"
          TIO.writeFile (root </> "元 作品" </> "fn" </> "sub" </> "b.emet") "import \"../lib.emet\"\n"
          TIO.writeFile (root </> "元 作品" </> "fn" </> "lib.emet") "pub three :: Nat\nthree = 3\n"
          -- a .emet of no project reaches a file of a project
          TIO.writeFile (root </> "tools" </> "c.emet") "import \"../元 作品/fn/lib.emet\"\n"
          let planned old new = do
                (_, result) <- session root (set "oldUri" (uri root old) (set "newUri" (uri root new) (request root True)))
                case result of
                  Left err -> assertFailure (show err)
                  Right plan -> pure [(look ["textDocument", "uri"] t, map (look ["newText"]) (values (look ["edits"] t))) | t <- concatMap (values . look ["edits"]) (values (look ["groups"] plan))]
              has edits path texts = lookup (uri root path) edits @?= Just (map String texts)
          target <- planned "元 作品/fn/lib.emet" "元 作品/lib/lib.emet"
          has target "元 作品/fn/a.emet" ["\"../lib/lib.emet\""]
          has target "元 作品/fn/sub/b.emet" ["\"../../lib/lib.emet\""]
          has target "tools/c.emet" ["\"../元 作品/lib/lib.emet\""]
          length target @?= 3
          source <- planned "元 作品/fn/a.emet" "元 作品/a.emet"
          source @?= [(uri root "元 作品/fn/a.emet", map String ["\"fn/lib.emet\"", "\"./fn/sub/b.emet\""])]
          folder <- planned "元 作品/fn" "元 作品/functions"
          folder @?= [(uri root "tools/c.emet", [String "\"../元 作品/functions/lib.emet\""])]
          together <- planned "元 作品/fn" "別 作品/fn"
          together @?= [(uri root "tools/c.emet", [String "\"../別 作品/fn/lib.emet\""])]
    ]

applyEdit :: Text -> (Int, Int, Text) -> Text
applyEdit source (start, end, replacement) =
  let bytes = TE.encodeUtf8 source
   in TE.decodeUtf8 (BS.take start bytes) <> replacement <> TE.decodeUtf8 (BS.drop end bytes)

fixture :: (FilePath -> IO a) -> IO a
fixture action = withSystemTempDirectory "golem-move-protocol" $ \tmp -> do
  root <- canonicalizePath tmp
  createDirectoryIfMissing True (root </> "元 作品" </> "章")
  createDirectoryIfMissing True (root </> "別 作品")
  let metadata = "\n[metadata]\nid=\"urn:uuid:11111111-2222-4333-8444-555555555555\"\ntitle=\"T\"\nlanguage=\"ja\"\ndate=2026-10-11\n[targets.html]\n"
  mapM_
    (\(p, text) -> TIO.writeFile (root </> p) text)
    [ ("元 作品/manifest.toml", "chapters = [[\"章/a.gm\", { file = \"章/b.gm\", page-numbering = {start = 2} }], \"章/a.gm\"]" <> metadata),
      ("元 作品/章/a.gm", "@import \"章/b.gm\" * as b\n"),
      ("元 作品/章/b.gm", "# 子孫\n"),
      ("別 作品/manifest.toml", "chapters = [\"before.gm\"]" <> metadata),
      ("別 作品/before.gm", "# 既存章\n"),
      ("notes.md", "[[元 作品/章/a.gm]]\n")
    ]
  action root

uri :: FilePath -> FilePath -> Value
uri root rel = let L.Uri u = L.filePathToUri (if null rel then root else root </> rel) in String u

request :: FilePath -> Bool -> Value
request root complete =
  object
    [ "workspaceUri" .= uri root "",
      "oldUri" .= uri root "元 作品/章",
      "newUri" .= uri root "別 作品/新章",
      "projects" .= map (\p -> object ["uri" .= uri root p, "plotCsv" .= Null]) ["元 作品", "別 作品"],
      "wikiSheets" .= map (\p -> object ["uri" .= uri root p, "title" .= Null]) ["notes.md", "元 作品/章/a.gm", "元 作品/章/b.gm", "別 作品/before.gm"],
      "inventoryComplete" .= complete,
      "documents" .= [object ["uri" .= uri root "notes.md", "text" .= String "😀 [[元 作品/章/a.gm#見出し|章]]\n", "version" .= Number 12]]
    ]

session :: FilePath -> Value -> IO (Value, Either (M.TResponseError (M.Method_CustomMethod "golem/planFileMove" :: M.Method M.ClientToServer M.Request)) Value)
session = sessionVersion 1

sessionVersion :: Int -> FilePath -> Value -> IO (Value, Either (M.TResponseError (M.Method_CustomMethod "golem/planFileMove" :: M.Method M.ClientToServer M.Request)) Value)
sessionVersion version root params = do
  (serverIn, clientOut) <- createPipe
  (clientIn, serverOut) <- createPipe
  void (forkIO (void (runGolemLspWithHandles (const (pure Nothing)) noTypesetters serverIn serverOut)))
  let config = LT.defaultConfig {LT.messageTimeout = 10, LT.lspConfig = KM.singleton "golem" (object ["fileMove" .= object ["version" .= version, "workspaceUri" .= uri root ""]])}
  flip finally (hClose clientOut >> hClose clientIn) $
    LT.runSessionWithHandles clientOut clientIn config LT.fullLatestClientCaps root $ do
      M.TResponseMessage _ _ initResult <- LT.initializeResponse
      M.TResponseMessage _ _ result <- LT.request (M.SMethod_CustomMethod (Proxy @"golem/planFileMove")) params
      pure (either (const Null) (\(L.InitializeResult caps _) -> object ["capabilities" .= caps]) initResult, result)

set :: Text -> Value -> Value -> Value
set key value (Object fields) = Object (KM.insert (fromText key) value fields)
set _ _ value = value

look :: [Text] -> Value -> Value
look [] value = value
look (key : keys) (Object fields) = maybe Null (look keys) (KM.lookup (fromText key) fields)
look _ _ = Null

values :: Value -> [Value]
values (Array xs) = foldr (:) [] xs
values _ = []

jsonArray :: [Value] -> Value
jsonArray = toJSON
