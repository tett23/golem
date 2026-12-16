{- | golem kinsoku --schema 2 and --snapshot-stdin (root ADR 0675): the
named kinsoku sets, the choice of the book and of each paragraph style and
what they resolve to, read from the disk or from the unsaved files an
editor passes on standard input. Each test runs golem as a process in a
project in a temporary directory.
-}
module KinsokuSetsSpec (kinsokuSetsTests) where

import Control.Exception (IOException, try)
import Data.Aeson qualified as J
import Data.Aeson.Key qualified as Key
import Data.Aeson.KeyMap qualified as KeyMap
import Data.Aeson.Types (parseMaybe)
import Data.ByteString qualified as BS
import Data.ByteString.Lazy qualified as BL
import Data.Char (isDigit)
import Data.List (isInfixOf)
import Data.Map.Strict qualified as Map
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Golem.Doc.IR qualified as IR
import Golem.Driver (Evaluated (..), evaluateProject)
import Golem.Layout.Japanese (ComposeEnv (..), composeInlines, defaultComposeEnv)
import Golem.Layout.KnuthPlass (BoxContent (..), Item (..), infPenalty)
import Golem.Project (ProjectFailure (..))
import Golem.Project.Style.Types (KinsokuSet (..), Style (..))
import Golem.Syntax (Diagnostic (..), FileId (..), Profile (..), mkSpan)
import Golem.TestSupport.Manifest (TestManifest (..), manifestToml, testManifest)
import Golem.Typeset.Flow.Types (kinsokuSetOf)
import System.Directory (createDirectoryIfMissing)
import System.Exit (ExitCode (..))
import System.FilePath (takeDirectory, (</>))
import System.IO (hClose)
import System.IO.Temp (withSystemTempDirectory)
import System.Process (CreateProcess (..), StdStream (..), createProcess, proc, waitForProcess)
import Test.Tasty
import Test.Tasty.HUnit

kinsokuSetsTests :: TestTree
kinsokuSetsTests =
  testGroup
    "golem kinsoku --schema 2 (root ADR 0675)"
    [ testCase "root_adr0675_a1_help: the usage and the options" $ inTemp $ \tmp -> do
        (code, out, _) <- golemIn tmp ["kinsoku", "--help"] ""
        code @?= ExitSuccess
        mapM_
          (\l -> assertBool l (l `isInfixOf` out))
          [ "使い方: golem kinsoku [PATH] [--schema 1|2] [--snapshot-stdin]",
            "PATH",
            "プロジェクトを探す起点（既定は現在のディレクトリ）",
            "--schema 1|2",
            "出力する JSON の版（既定は 1）",
            "--snapshot-stdin",
            "標準入力の変更を重ねる（版 2 のみ）",
            "-h,--help"
          ],
      testCase "root_adr0675_a1_help: a missing value, an unknown schema and an unknown option are refused" $ inTemp $ \tmp -> do
        writeProject tmp sample
        mapM_
          ( \args -> do
              (code, out, err) <- golemIn tmp ("kinsoku" : args) "{\"revision\":1,\"files\":{}}"
              assertBool (show args <> err) (code /= ExitSuccess && out == "" && err /= "")
          )
          [["--schema"], ["--schema", "3"], ["--unknown"]],
      testCase "root_adr0675_a1_help: golem kinsoku --schema 2 . gives the sets, the choices and what they resolve to" $ inTemp $ \tmp -> do
        writeProject tmp sample
        (code, out, err) <- golemIn tmp ["kinsoku", "--schema", "2", "."] ""
        (code, err) @?= (ExitSuccess, "")
        let prefix =
              "{\"schema\":2,\"revision\":null,\"project\":"
                <> show' tmp
                <> ",\"composition\":{\"kinsoku\":\"strict\",\"hangingPunctuation\":false,\"kinsokuSet\":{\"kind\":\"named\",\"name\":\"a-1\"},\"effective\":"
                <> starSet
                <> "},\"sets\":{\"a-1\":"
                <> starSet
                <> "},\"paragraphs\":{"
        take (length prefix) out @?= prefix
        style <- evaluatedStyle tmp
        fmap (\case J.Object o -> map Key.toText (KeyMap.keys o); _ -> []) (field ["paragraphs"] out) @?= Just (Map.keys (stParaStyles style))
        field ["paragraphs", "body"] out @?= J.decodeStrict (TE.encodeUtf8 (T.pack ("{\"choice\":" <> inherit <> ",\"effective\":" <> starSet <> "}")))
        field ["paragraphs", "dialogue"] out @?= J.decodeStrict (TE.encodeUtf8 (T.pack ("{\"choice\":{\"kind\":\"none\"},\"effective\":" <> emptySet <> "}"))),
      testCase "root_adr0675_a1_help: a definition of none and an unknown reference are G03395" $ inTemp $ \tmp -> do
        mapM_
          ( \style -> do
              writeProject tmp style
              (code, out, err) <- golemIn tmp ["kinsoku", "--schema", "2"] ""
              (code, out) @?= (ExitFailure 1, "")
              assertBool err ("G03395" `isInfixOf` err)
          )
          ["[kinsoku-sets.none]\n", "[composition]\nkinsoku-set = \"missing\"\n"],
      testCase "root_adr0675_a1_help: --snapshot-stdin reads the unsaved style.toml and chapter and gives the revision back" $ inTemp $ \tmp -> do
        writeProject tmp "[composition]\nkinsoku = \"loose\"\n"
        let edits = "{\"revision\":7,\"files\":{\"style.toml\":" <> J.encode (T.pack sample) <> ",\"chapters/01.gm\":" <> J.encode ("★本文。\n" :: Text) <> "}}"
        (code, out, err) <- golemIn tmp ["kinsoku", "--schema", "2", "--snapshot-stdin"] (BL.toStrict edits)
        (code, err) @?= (ExitSuccess, "")
        field ["revision"] out @?= Just (J.Number 7)
        field ["composition", "kinsoku"] out @?= Just (J.String "strict")
        field ["sets", "a-1", "start-add"] out @?= Just (J.toJSON ["★" :: Text]),
      testCase "root_adr0707_i1_choice_kinds: every choice has kind inherit, none or named (with name only)" $ inTemp $ \tmp -> do
        let styleWithNamed = sample <> "\n[paragraph-styles.caption]\nkinsoku-set = \"a-1\"\n"
        writeProject tmp styleWithNamed
        (code, out, err) <- golemIn tmp ["kinsoku", "--schema", "2", "."] ""
        (code, err) @?= (ExitSuccess, "")
        field ["composition", "kinsokuSet"] out @?= J.decodeStrict (TE.encodeUtf8 (T.pack "{\"kind\":\"named\",\"name\":\"a-1\"}"))
        field ["paragraphs", "body", "choice"] out @?= J.decodeStrict (TE.encodeUtf8 (T.pack inherit))
        field ["paragraphs", "dialogue", "choice"] out @?= J.decodeStrict (TE.encodeUtf8 (T.pack "{\"kind\":\"none\"}"))
        field ["paragraphs", "caption", "choice"] out @?= J.decodeStrict (TE.encodeUtf8 (T.pack "{\"kind\":\"named\",\"name\":\"a-1\"}"))
        let validChoice v = case v of
              J.Object o -> case KeyMap.toAscList o of
                [("kind", J.String "inherit")] -> True
                [("kind", J.String "none")] -> True
                [("kind", J.String "named"), ("name", J.String n)] -> not (T.null n)
                _ -> False
              _ -> False
        assertBool "composition.kinsokuSet is valid choice" (maybe False validChoice (field ["composition", "kinsokuSet"] out))
        case field ["paragraphs"] out of
          Just (J.Object ps) ->
            mapM_
              ( \(k, pv) -> case pv of
                  J.Object po -> assertBool (T.unpack (Key.toText k)) (maybe False validChoice (KeyMap.lookup "choice" po))
                  _ -> assertFailure ("expected object for paragraph " <> T.unpack (Key.toText k))
              )
              (KeyMap.toList ps)
          _ -> assertFailure "expected paragraphs object",
      testCase "root_adr0707_i2_same_bytes: repeated schema 2 runs emit identical bytes" $ inTemp $ \tmp -> do
        writeProject tmp sample
        (c1, out1, err1) <- golemIn tmp ["kinsoku", "--schema", "2", "."] ""
        (c2, out2, err2) <- golemIn tmp ["kinsoku", "--schema", "2", "."] ""
        (c1, err1) @?= (ExitSuccess, "")
        (c2, err2) @?= (ExitSuccess, "")
        out1 @?= out2
        let edits = "{\"revision\":4,\"files\":{\"style.toml\":" <> J.encode (T.pack sample) <> "}}"
        (s1, sout1, serr1) <- golemIn tmp ["kinsoku", "--schema", "2", "--snapshot-stdin"] (BL.toStrict edits)
        (s2, sout2, serr2) <- golemIn tmp ["kinsoku", "--schema", "2", "--snapshot-stdin"] (BL.toStrict edits)
        (s1, serr1) @?= (ExitSuccess, "")
        (s2, serr2) @?= (ExitSuccess, "")
        sout1 @?= sout2,
      testCase "root_adr0707_i3_i4_refusals: snapshot errors exit 1, --snapshot-stdin without --schema 2 exits 2, single line on stderr without diagnostic code" $ inTemp $ \tmp -> do
        writeProject tmp sample
        mapM_
          ( \edits -> do
              (code, out, err) <- golemIn tmp ["kinsoku", "--schema", "2", "--snapshot-stdin"] edits
              assertBool (show edits <> " code=" <> show code <> " err=" <> err) (code == ExitFailure 1 && out == "" && isSingleLine err && not (hasDiagCode err))
          )
          [ "",
            "{\"revision\":1,\"files\":{\"style.toml\":\"\",\"./style.toml\":\"\"}}",
            "{\"revision\":1,\"files\":{\"style.toml\":\"\",\"style.toml\":\"\"}}",
            "{\"revision\":1,\"files\":{\"/etc/style.toml\":\"\"}}",
            "{\"revision\":1,\"files\":{\"../style.toml\":\"\"}}",
            "{\"revision\":-1,\"files\":{}}",
            "{\"files\":{}}",
            "not json"
          ]
        mapM_
          ( \args -> do
              (code, out, err) <- golemIn tmp ("kinsoku" : args) "{\"revision\":1,\"files\":{}}"
              assertBool (show args <> " code=" <> show code <> " err=" <> err) (code == ExitFailure 2 && out == "" && isSingleLine err && not (hasDiagCode err))
          )
          [["--snapshot-stdin"], ["--schema", "1", "--snapshot-stdin"]],
      testCase "root_adr0675_i1_default: schema 1 stays as it was, with sets written or not" $ inTemp $ \tmp -> do
        writeProject tmp sample
        (code, out, err) <- golemIn tmp ["kinsoku"] ""
        (code, err) @?= (ExitSuccess, "")
        out @?= "{\"schema\":1,\"project\":" <> show' tmp <> ",\"composition\":{\"kinsoku\":\"strict\",\"hangingPunctuation\":false}}\n"
        (_, explicit, _) <- golemIn tmp ["kinsoku", "--schema", "1"] ""
        explicit @?= out,
      testCase "root_adr0675_a1_panel: the saved set, read again and in the composition of the build, breaks alike" $ inTemp $ \tmp -> do
        writeProject tmp "[composition]\nkinsoku = \"loose\"\n"
        let edits = "{\"revision\":3,\"files\":{\"style.toml\":" <> J.encode (T.pack sample) <> "}}"
        (_, unsaved, _) <- golemIn tmp ["kinsoku", "--schema", "2", "--snapshot-stdin"] (BL.toStrict edits)
        -- the panel saves the set, and golem reads it again from the disk
        writeProject tmp sample
        (_, saved, _) <- golemIn tmp ["kinsoku", "--schema", "2"] ""
        field ["paragraphs"] unsaved @?= field ["paragraphs"] saved
        style <- evaluatedStyle tmp
        mapM_
          ( \name -> do
              let shown = effective name saved
              shown @?= Just (kinsokuSetOf style (Just name))
              let breaks = maybe [] (\set -> candidates (defaultComposeEnv 655360) {ceKinsokuSet = set} "あ★い") shown
              (name, "あ" `elem` breaks) @?= (name, name == "dialogue")
          )
          ["body", "dialogue"]
    ]
  where
    sample = "[kinsoku-sets.a-1]\nstart-add = [\"★\"]\n\n[composition]\nkinsoku-set = \"a-1\"\n\n[paragraph-styles.dialogue]\nkinsoku-set = \"none\"\n"
    inherit = "{\"kind\":\"inherit\"}"
    starSet = "{\"start-add\":[\"★\"],\"start-remove\":[],\"end-add\":[],\"end-remove\":[]}"
    emptySet = "{\"start-add\":[],\"start-remove\":[],\"end-add\":[],\"end-remove\":[]}"
    show' p = T.unpack (TE.decodeUtf8 (BL.toStrict (J.encode p)))

-- | Whether a string contains a Golem diagnostic code (G followed by 5 digits).
hasDiagCode :: String -> Bool
hasDiagCode ('G' : a : b : c : d : e : rest)
  | all isDigit [a, b, c, d, e] = True
  | otherwise = hasDiagCode (a : b : c : d : e : rest)
hasDiagCode (_ : rest) = hasDiagCode rest
hasDiagCode [] = False

-- | Whether stderr consists of exactly one non-empty line.
isSingleLine :: String -> Bool
isSingleLine s = case lines s of
  [l] -> not (null l)
  _ -> False

-- | The value at a path of keys of the JSON on stdout.
field :: [Text] -> String -> Maybe J.Value
field keys out = J.decodeStrict (TE.encodeUtf8 (T.pack out)) >>= go keys
  where
    go [] v = Just v
    go (k : ks) (J.Object o) = KeyMap.lookup (Key.fromText k) o >>= go ks
    go _ _ = Nothing

-- | The resolved set of a paragraph style in the JSON of schema 2.
effective :: Text -> String -> Maybe KinsokuSet
effective name out = do
  J.Object o <- field ["paragraphs", name, "effective"] out
  let side k = case KeyMap.lookup k o of
        Just v -> parseMaybe J.parseJSON v
        Nothing -> Nothing
  KinsokuSet <$> side "start-add" <*> side "start-remove" <*> side "end-add" <*> side "end-remove"

-- | The text before each legal break of a paragraph.
candidates :: ComposeEnv -> Text -> [Text]
candidates env t =
  [T.concat [bcText c | Box _ c <- take i items] | i <- legal]
  where
    items = fst (composeInlines env [IR.Text (mkSpan (FileId 0) 0 0) t])
    legal =
      [ i
      | (i, it) <- zip [0 ..] items,
        case it of
          Penalty _ p _ -> p < infPenalty
          Glue {} -> i > 0 && isBox (items !! (i - 1))
          Box {} -> False
      ]
    isBox = \case Box {} -> True; _ -> False

inTemp :: (FilePath -> IO a) -> IO a
inTemp = withSystemTempDirectory "golem-kinsoku-sets"

-- | The style of the project, as golem-driver evaluates it for a build.
evaluatedStyle :: FilePath -> IO Style
evaluatedStyle root =
  evaluateProject Dev root >>= \case
    Left f -> assertFailure (show (map diagMessage (pfDiagnostics f)))
    Right e -> pure (evStyle e)

-- | Run golem in a directory with the bytes on its standard input; stdout and stderr as UTF-8.
golemIn :: FilePath -> [String] -> BS.ByteString -> IO (ExitCode, String, String)
golemIn dir args input = do
  (Just i, Just o, Just e, h) <- createProcess (proc "golem" args) {cwd = Just dir, std_in = CreatePipe, std_out = CreatePipe, std_err = CreatePipe}
  -- golem may refuse its arguments before it reads its input
  _ <- try (BS.hPut i input >> hClose i) :: IO (Either IOException ())
  out <- BS.hGetContents o
  err <- BS.hGetContents e
  code <- waitForProcess h
  pure (code, utf8 out, utf8 err)
  where
    -- as a handle in text mode reads it: a CRLF of Windows is one newline
    utf8 = filter (/= '\r') . T.unpack . TE.decodeUtf8

-- | A project of one chapter with the given style.toml.
writeProject :: FilePath -> String -> IO ()
writeProject root style =
  mapM_
    ( \(p, c) -> do
        createDirectoryIfMissing True (takeDirectory (root </> p))
        BS.writeFile (root </> p) (TE.encodeUtf8 (T.pack c))
    )
    [ ("manifest.toml", T.unpack (manifestToml testManifest {tmChapters = ["chapters/01.gm"]})),
      ("chapters/01.gm", "本文。\n"),
      ("style.toml", style)
    ]
