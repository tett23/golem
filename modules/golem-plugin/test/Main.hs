module Main (main) where

import BlockSpec (blockTests)
import CheckDataSpec (checkDataTests)
import Codec.CBOR.Term (Term (..))
import ConcurrencySpec (concurrencyTests)
import ContextSpec (contextTests)
import Control.Concurrent.Async
  ( async,
    cancel,
    mapConcurrently,
  )
import Control.Exception (finally)
import Control.Monad (forM_, void)
import Data.ByteString (ByteString)
import Data.ByteString qualified as BS
import Data.ByteString.Lazy qualified as BL
import Data.Default (def)
import Data.Either (isLeft)
import Data.IORef (IORef, modifyIORef', newIORef, readIORef, writeIORef)
import Data.Map.Strict qualified as Map
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Data.Text.IO qualified as TIO
import DataSpec (dataTests, describeTests)
import FuelSpec (fuelTests, fuelTimeTests)
import Golem.Doc.Cbor (documentTerm, inlinesTerm)
import Golem.Doc.IR
import Golem.Eval.Value (PluginArg (..), Value (..))
import Golem.Parser.AST qualified as A
import Golem.Plugin
import Golem.Plugin.Lock
import Golem.Syntax
import Golem.TestSupport.ExternalTool (needsTool)
import Golem.TestSupport.Skipped (defaultMainReportingSkips)
import Golem.TestSupport.Wat (needsWat2wasm, watToWasm)
import ImportSpec (importTests)
import Network.Connection (TLSSettings (..))
import Network.HTTP.Client (newManager)
import Network.HTTP.Client.TLS (mkManagerSettings)
import Network.HTTP.Types qualified as H
import Network.Socket
import Network.Wai qualified as W
import Network.Wai.Handler.Warp qualified as Warp
import Network.Wai.Handler.WarpTLS qualified as WT
import NumbersSpec (numberTests)
import QuoteFilterSpec (quoteFilterTests)
import ResponseSpec (responseTests)
import Support (callSpan, cbor)
import System.Directory
  ( doesFileExist,
    findExecutable,
    listDirectory,
  )
import System.Environment (lookupEnv, setEnv, unsetEnv)
import System.Exit (ExitCode (..))
import System.IO.Temp (withSystemTempDirectory)
import System.Process (readProcessWithExitCode)
import Test.Tasty
import Test.Tasty.HUnit
import Text.Printf (printf)

{- | The tests that load a plugin written in wat need wat2wasm, and are a
SKIP without it (root ADR 0495).
-}
main :: IO ()
main = defaultMainReportingSkips (const (dependentTestGroup "golem-plugin" AllFinish [testGroup "beside each other" [abiVersionTests, needsWat2wasm tests, lockTests, httpsTests, rootCertTests, responseTests, needsWat2wasm concurrencyTests, numberTests, needsWat2wasm dataTests, needsWat2wasm describeTests, needsWat2wasm checkDataTests, needsWat2wasm contextTests, needsWat2wasm blockTests, needsWat2wasm fuelTests, needsWat2wasm importTests, needsWat2wasm quoteFilterTests, needsWat2wasm manualTests], needsWat2wasm fuelTimeTests]))

{- | The three places of the ABI version (root ADR 0738 I1): the IR, the
host, and the literal of the document rule of the CDDL of golem-doc.
-}
abiVersionTests :: TestTree
abiVersionTests =
  testCase "root ADR 0738 I1: IR.hs, Plugin.hs, and golem-doc.cddl share the same abiVersion" $ do
    schema <- TIO.readFile "../golem-doc/schema/golem-doc.cddl"
    let literal =
          [ T.takeWhile (/= ',') rest
          | line <- T.lines schema,
            Just rest <- [T.stripPrefix "document = [abi-version: " line]
          ]
    literal @?= [T.pack (show Golem.Doc.IR.abiVersion)]
    toInteger Golem.Plugin.abiVersion @?= toInteger Golem.Doc.IR.abiVersion

wat :: FilePath -> IO Text
wat name = TIO.readFile ("test/plugins/" <> name)

compile :: Text -> IO ByteString
compile src = watToWasm src >>= either (assertFailure . T.unpack) pure

escape :: ByteString -> Text
escape = T.pack . concatMap (printf "\\%02x") . BS.unpack

-- | The ABI version of the host, as the fixed-response plugin's argument.
abi :: Int
abi = fromIntegral Golem.Plugin.abiVersion

-- | The fixed-response plugin with a response and an ABI version.
fixed :: Int -> ByteString -> IO ByteString
fixed = fixedFrom "fixed.wat"

-- | A fixed-response plugin of a file with a response and an ABI version.
fixedFrom :: FilePath -> Int -> ByteString -> IO ByteString
fixedFrom file ver response = do
  src <- wat file
  let describe = cbor (TMap [(TString "commands", TList [TString "shout"]), (TString "filters", TList [TString "upper"])])
      filled =
        T.replace "{{ABI}}" (T.pack (show ver))
          . T.replace "{{DESCRIBE}}" (escape describe)
          . T.replace "{{DESCRIBE_LEN}}" (T.pack (show (BS.length describe)))
          . T.replace "{{RESPONSE}}" (escape response)
          . T.replace "{{RESPONSE_LEN}}" (T.pack (show (BS.length response)))
          $ src
  compile filled

{- | A module whose one function has a br_table of @n@ targets besides the
default, the shape of wasmtime's tests/all/br_table.rs (docs/adr ADR 0156).
-}
brTableModule :: Int -> Text
brTableModule n =
  T.concat
    [ "(module\n  (func (export \"f\") (param i32) (result i32) (local $r i32)\n    (block $exit\n      (block $t\n        (br_table\n",
      T.replicate n "0 ",
      "\n          1 (local.get 0)))\n      (local.set $r (i32.const 5)))\n    (local.get $r)))\n"
    ]

{- | The wat example of the chapter on plugins of the developer manual
(docs/adr ADR 0235), read from the file of the manual by its path from the
directory of this package: the one code block of the language wat.
-}
manualPlugins :: FilePath
manualPlugins = "../../manual-dev/part1/05-plugins.gm"

-- | The code blocks of the language wat in the lines of a manual.
watBlocks :: [Text] -> [Text]
watBlocks ls = case break opens ls of
  (_, []) -> []
  (_, _ : rest) ->
    let (body, closing) = break (== "```") rest
     in T.unlines body : watBlocks (drop 1 closing)
  where
    opens l = l == "```wat" || "```wat " `T.isPrefixOf` l

manualWat :: IO Text
manualWat = do
  src <- TIO.readFile manualPlugins
  case watBlocks (T.lines src) of
    [b] -> pure b
    bs -> assertFailure (manualPlugins <> " has " <> show (length bs) <> " code blocks of wat, not one: fix the test of the manual (docs/adr ADR 0235)")

-- | The tests of the wat example of the developer manual (docs/adr ADR 0235).
manualTests :: TestTree
manualTests =
  testGroup
    "the wat example of the developer manual (docs/adr ADR 0235)"
    [ testCase "I1 the example loads and its filter same returns the document of the identity.wat test unchanged" $ do
        p <- load =<< compile =<< manualWat
        fmap fst (applyFilter p "same" (mkSpan (FileId 0) 0 0) codeBlockDoc) @?= Right codeBlockDoc,
      -- the length of the CBOR of golem_describe one byte short: the
      -- test reads the example of the manual only if this copy fails
      testCase "I1 the example with the length of the CBOR of golem_describe changed by one byte is rejected" $ do
        src <- manualWat
        T.count "(i64.const 15)" src @?= 1
        w <- compile (T.replace "(i64.const 15)" "(i64.const 14)" src)
        r <- loadPlugin w
        assertBool "loadPlugin accepts a golem_describe one byte short" (isLeft r)
    ]

load :: ByteString -> IO Plugin
load wasm = loadPlugin wasm >>= either (assertFailure . show) pure

{- | The document of one code block that the filter same of identity.wat
returns unchanged (golem-driver ADR 0023); the wat example of the manual
is tested with the same one (docs/adr ADR 0235).
-}
codeBlockDoc :: Document
codeBlockDoc = Document (FileId 1) [Block callSpan (Just "l") Nothing (CodeBlock code)]
  where
    code = Code (Just "haskell") Nothing (Just True) (Just "a.hs") (Just [Text callSpan "c"]) True [CodeLine "a" (Just 1) (Just DiffAdded) True [1] Nothing, CodeLine "b" Nothing (Just DiffRemoved) False [] Nothing] False

-- | A response whose output is the given inlines.
responseWith :: Term -> ByteString
responseWith out = cbor (TList [out, TList []])

shout :: Plugin -> Either PluginError ([Inline], [Diagnostic])
shout p = callCommand p "shout" [PluginPositional (VString "x")] [[Text callSpan "slot"]] callSpan

-- | Replaces the first occurrence of a subterm.
replaceTerm :: Term -> Term -> Term -> Term
replaceTerm from to t
  | t == from = to
  | otherwise = case t of
      TList xs -> TList (go xs)
      other -> other
  where
    go [] = []
    go (x : xs) =
      let x' = replaceTerm from to x
       in if x' /= x then x' : xs else x : go xs

tests :: TestTree
tests =
  testGroup
    "golem-plugin (ADR 0001)"
    [ testCase "a valid plugin describes itself and answers" $ do
        p <- load =<< fixed abi (responseWith (inlinesTerm [Text callSpan "SLOT"]))
        (pluginCommands p, pluginFilters p) @?= (["shout"], ["upper"])
        fmap fst (shout p) @?= Right [Text callSpan "SLOT"],
      -- golem-doc ADR 0007
      testCase "channels.wat declares two channels and sends the slot to them" $ do
        p <- load =<< compile =<< wat "channels.wat"
        map channelName (pluginChannels p) @?= ["glossary", "people"]
        let slot = [Text callSpan "語"]
            itemOf c k r = ChannelItem callSpan (ChannelItemData c k r slot)
        fmap fst (callCommand p "term" [PluginPositional (VString "k"), PluginPositional (VString "よみ")] [slot] callSpan) @?= Right (slot <> [itemOf "glossary" (Just "k") (Just "よみ")])
        fmap fst (callCommand p "person" [PluginPositional (VString "甲")] [slot] callSpan) @?= Right (slot <> [itemOf "people" (Just "甲") Nothing])
        fmap fst (callCommand p "person" [] [slot] callSpan) @?= Right (slot <> [itemOf "people" Nothing Nothing]),
      -- docs/adr ADR 0031
      testCase "a plugin without golem_dealloc loads and answers" $ do
        p <- load =<< fixedFrom "no-dealloc.wat" abi (responseWith (inlinesTerm [Text callSpan "SLOT"]))
        fmap fst (shout p) @?= Right [Text callSpan "SLOT"],
      testCase "a module that asks for imports is rejected when loading" $ do
        w <- compile =<< wat "imports.wat"
        loadPlugin w >>= (@?= Left (HasImports ["env.now"])) . void,
      testCase "a different ABI version is rejected when loading" $ do
        w <- fixed 1 (responseWith (TList []))
        loadPlugin w >>= (@?= Left (AbiMismatch 1)) . void,
      testCase "a plugin of ABI version 2 is rejected (docs/adr ADR 0005)" $ do
        w <- fixed 2 (responseWith (TList []))
        loadPlugin w >>= (@?= Left (AbiMismatch 2)) . void,
      testCase "the ABI version is 9 and a plugin of version 8 is rejected (docs/adr/0262)" $ do
        (Golem.Plugin.abiVersion, Golem.Doc.IR.abiVersion) @?= (9, 9)
        w <- fixed 8 (responseWith (TList []))
        loadPlugin w >>= (@?= Left (AbiMismatch 8)) . void,
      testCase "a code block survives a filter unchanged (golem-driver ADR 0023)" $ do
        p <- load =<< compile =<< wat "identity.wat"
        fmap fst (applyFilter p "same" (mkSpan (FileId 0) 0 0) codeBlockDoc) @?= Right codeBlockDoc,
      testCase "root ADR 0398 A3: a named separator survives a plugin filter unchanged" $ do
        p <- load =<< compile =<< wat "identity.wat"
        let doc = Document (FileId 1) [Block callSpan Nothing Nothing (Separator "scene")]
        fmap fst (applyFilter p "same" (mkSpan (FileId 0) 0 0) doc) @?= Right doc,
      testCase "root ADR 0398 A3: a plugin may remove a separator" $ do
        let doc = Document (FileId 1) [Block callSpan Nothing Nothing (Separator "scene")]
            empty = Document (FileId 1) []
        p <- load =<< fixed abi (responseWith (documentTerm empty))
        fmap fst (applyFilter p "upper" (mkSpan (FileId 0) 0 0) doc) @?= Right empty,
      testCase "root ADR 0398 A3: a language on a separator returned by a plugin is rejected" $ do
        let doc = Document (FileId 1) [Block callSpan Nothing Nothing (Separator "scene")]
            invalid = Document (FileId 1) [Block callSpan Nothing (Just "en") (Separator "scene")]
        p <- load =<< fixed abi (responseWith (documentTerm invalid))
        case applyFilter p "upper" (mkSpan (FileId 0) 0 0) doc of
          -- an error of the IR is at its node (root ADR 0609)
          Left (InvalidNodes [(nodeAt, why)]) -> (nodeAt, why) @?= (callSpan, "区切りは言語を持てません")
          other -> assertFailure (show other),
      testCase "a paragraph with aki survives a filter unchanged (docs/adr ADR 0019)" $ do
        p <- load =<< compile =<< wat "identity.wat"
        let doc = Document (FileId 1) [Block callSpan Nothing Nothing (Paragraph Nothing [Text callSpan "a", Aki callSpan (AkiZw (1 / 5)), Aki callSpan (AkiAbs 65536)])]
        fmap fst (applyFilter p "same" (mkSpan (FileId 0) 0 0) doc) @?= Right doc,
      testCase "a document with forced breaks survives a filter unchanged (docs/adr ADR 0017)" $ do
        p <- load =<< compile =<< wat "identity.wat"
        let blk k = Block callSpan Nothing Nothing (ForcedBreak k)
            doc = Document (FileId 1) ([blk k | k <- [minBound .. maxBound]] <> [Block callSpan Nothing Nothing (Paragraph Nothing [Text callSpan "a"])])
        fmap fst (applyFilter p "same" (mkSpan (FileId 0) 0 0) doc) @?= Right doc,
      testCase "a document with page controls survives a filter unchanged (docs/adr ADR 0030)" $ do
        p <- load =<< compile =<< wat "identity.wat"
        let doc = Document (FileId 1) ([Block callSpan Nothing Nothing (PageControl c) | c <- [NoBreak, NeedLines 3, AdjustLines (-1)]] <> [Block callSpan Nothing Nothing (Paragraph Nothing [Text callSpan "a"])])
        fmap fst (applyFilter p "same" (mkSpan (FileId 0) 0 0) doc) @?= Right doc,
      testCase "a filter that puts a page control below the top gives bad output (docs/adr ADR 0030)" $ do
        let para = Block callSpan Nothing Nothing (Paragraph Nothing [Text callSpan "a"])
            nested = Document (FileId 1) [Block callSpan Nothing Nothing (BulletList [ListItem Nothing [Block callSpan Nothing Nothing (PageControl NoBreak)]])]
        p <- load =<< fixed abi (responseWith (documentTerm nested))
        case applyFilter p "upper" (mkSpan (FileId 0) 0 0) (Document (FileId 1) [para]) of
          -- an error of the IR is at its node (root ADR 0609)
          Left (InvalidNodes [(nodeAt, why)]) -> (nodeAt, why) @?= (callSpan, "改ページの制御は文書の最上位にだけ置けます")
          other -> assertFailure (show other),
      testCase "a filter that puts a forced break below the top gives bad output (docs/adr ADR 0017)" $ do
        let para = Block callSpan Nothing Nothing (Paragraph Nothing [Text callSpan "a"])
            nested = Document (FileId 1) [Block callSpan Nothing Nothing (BulletList [ListItem Nothing [Block callSpan Nothing Nothing (ForcedBreak BreakPage)]])]
        p <- load =<< fixed abi (responseWith (documentTerm nested))
        case applyFilter p "upper" (mkSpan (FileId 0) 0 0) (Document (FileId 1) [para]) of
          -- an error of the IR is at its node (root ADR 0609)
          Left (InvalidNodes [(nodeAt, why)]) -> (nodeAt, why) @?= (callSpan, "改ページは文書の最上位にだけ置けます")
          other -> assertFailure (show other),
      testCase "an endless loop runs out of fuel, at the same place every time" $ do
        w <- compile =<< wat "loop.wat"
        p <- loadPluginWith 100000 defaultMemoryLimit w >>= either (assertFailure . show) pure
        let r1 = invokeRaw p "x"
            r2 = invokeRaw p "x"
        case r1 of
          Left (OutOfFuel _) -> pure ()
          other -> assertFailure (show other)
        r1 @?= r2,
      testCase "memory beyond the limit is an error" $ do
        w <- compile =<< wat "memory.wat"
        p <- loadPluginWith defaultFuel (4 * 1024 * 1024) w >>= either (assertFailure . show) pure
        case invokeRaw p "x" of
          Left (Trapped _) -> pure ()
          other -> assertFailure (show other),
      testCase "a table beyond the limit on table elements cannot be instantiated (docs/adr ADR 0035)" $ do
        w <- compile =<< wat "table.wat"
        loadPlugin w >>= \case
          Left (InstantiateFailed _) -> pure ()
          other -> assertFailure (show (void other)),
      testCase "a table of exactly the limit on table elements can be instantiated (docs/adr ADR 0068)" $ do
        w <- fixedFrom "table-1000000.wat" abi (responseWith (TList []))
        loadPlugin w >>= \case
          Right _ -> pure ()
          other -> assertFailure (show (void other)),
      testCase "a table of one element beyond the limit cannot be instantiated (docs/adr ADR 0068)" $ do
        w <- fixedFrom "table-1000001.wat" abi (responseWith (TList []))
        loadPlugin w >>= \case
          Left (InstantiateFailed _) -> pure ()
          other -> assertFailure (show (void other)),
      -- docs/adr ADR 0156: wasmtime rejects it before making machine code,
      -- so this compiles nothing that runs, on any architecture
      testCase "a br_table of 65521 targets is rejected when compiling (docs/adr ADR 0156)" $ do
        w <- compile (brTableModule 65521)
        loadPlugin w >>= \case
          Left (CompileFailed m) -> assertBool (T.unpack m) ("exceeds the implementation limit of 65520" `T.isInfixOf` m)
          other -> assertFailure (show (void other)),
      testCase "a br_table of 65520 targets compiles, and lacks the ABI functions (docs/adr ADR 0156)" $ do
        w <- compile (brTableModule 65520)
        loadPlugin w >>= \case
          Left (MissingExport _) -> pure ()
          other -> assertFailure (show (void other)),
      testCase "a result of the wrong type is bad output, every time (docs/adr ADR 0035)" $ do
        w <- compile =<< wat "describe-i32.wat"
        loadPlugin w >>= (@?= Left (BadOutput "golem_describe の戻り値の型が不正です")) . void,
      testCase "a sha256 that is not 64 lowercase hexadecimal digits is G06011 (docs/adr ADR 0035)" $
        forM_ ["../../../../tmp/x", "00", T.toUpper (hashHex "AAA"), hashHex "AAA" <> "0", T.take 63 (hashHex "AAA") <> "g", T.replicate 64 "/"] $ \h ->
          case parseLock (FileId 0) ("[plugins.a]\nurl = \"https://example.com/a.wasm\"\nsha256 = \"" <> h <> "\"\n") of
            Left ds -> do
              map diagCode ds @?= [DiagnosticCode "G06011"]
              map diagMessage ds @?= ["plugins.a.sha256 は 64 文字の小文字の 16 進数で書きます"]
            Right m -> assertFailure (show m),
      testCase "NaN results are the same bytes on every run" $ do
        w <- compile =<< wat "nan.wat"
        p <- load w
        let runs = [invokeRaw p "x" | _ <- [1 :: Int .. 5]]
        assertBool "same" (all (== head' runs) runs)
        fmap BS.length (head' runs) @?= Right 8,
      testGroup
        "output validation"
        [ testCase "broken CBOR" $ do
            p <- load =<< fixed abi (BS.pack [0xff, 0x00])
            assertBool "error" (isLeft (shout p)),
          testCase "CBOR that does not match the schema" $ do
            p <- load =<< fixed abi (cbor (TList [TInt 1, TInt 2]))
            assertBool "error" (isLeft (shout p)),
          testCase "nested ruby" $ do
            let inner = inlinesTerm [Ruby callSpan () (RubyAnnotation [Text callSpan "漢"] "かん" Nothing defaultRubyOptions)]
                textT = case inlinesTerm [Text callSpan "漢"] of
                  TList [t] -> t
                  t -> t
                rubyT = case inner of
                  TList [t] -> t
                  t -> t
                nested = replaceTerm textT rubyT inner
            assertBool "the term changed" (nested /= inner)
            p <- load =<< fixed abi (responseWith nested)
            assertBool "error" (isLeft (shout p)),
          testCase "a DeferredExpr the request did not contain" $ do
            let d = DeferredExpr (A.Located callSpan (A.EVar ["doc", "chapters", "count"]))
            p <- load =<< fixed abi (responseWith (inlinesTerm [Deferred callSpan d]))
            case shout p of
              Left (BadOutput _) -> pure ()
              other -> assertFailure (show other),
          testCase "a source position outside the request" $ do
            p <- load =<< fixed abi (responseWith (inlinesTerm [Text (mkSpan (FileId 1) 900 901) "x"]))
            case shout p of
              Left (BadOutput _) -> pure ()
              other -> assertFailure (show other)
        ],
      testCase "parallel calls give the same results as sequential ones" $ do
        p <- load =<< fixed abi (responseWith (inlinesTerm [Text callSpan "SLOT"]))
        let calls = replicate 16 ()
        par <- mapConcurrently (\_ -> pure $! either (const 0) (length . fst) (shout p)) calls
        par @?= map (\_ -> either (const 0) (length . fst) (shout p)) calls
    ]
  where
    head' (x : _) = x
    head' [] = Left (BadOutput "none")

-- | A fake distribution server: URL → bytes, with a request log.
fakeServer :: IORef (Map.Map Text ByteString) -> IORef Int -> Fetcher
fakeServer files hits url = do
  modifyIORef' hits (+ 1)
  m <- readIORef files
  pure (maybe (Left ("404: " <> url)) Right (Map.lookup url m))

urlA, urlB :: Text
urlA = "https://example.com/releases/a.wasm"
urlB = "https://example.com/releases/b.wasm"

lockTests :: TestTree
lockTests =
  testGroup
    "distribution and lock (ADR 0002)"
    [ testCase "lock writes hashes sorted by name and fills the cache" $ withSystemTempDirectory "cache" $ \cache -> do
        files <- newIORef (Map.fromList [(urlA, "AAA"), (urlB, "BBB")])
        hits <- newIORef 0
        Right lock <- lockPlugins (fakeServer files hits) cache (Map.fromList [("zeta", urlB), ("alpha", urlA)])
        renderLock lock
          @?= T.unlines
            [ "[plugins.alpha]",
              "url = \"https://example.com/releases/a.wasm\"",
              "sha256 = \"" <> hashHex "AAA" <> "\"",
              "",
              "[plugins.zeta]",
              "url = \"https://example.com/releases/b.wasm\"",
              "sha256 = \"" <> hashHex "BBB" <> "\""
            ]
        parseLock (FileId 0) (renderLock lock) @?= Right lock
        listDirectory cache >>= (@?= 2) . length,
      testCase "a lock reads back what it writes, quotes and backslashes in a URL too" $ do
        let lock = Map.fromList [("q", LockEntry "https://example.com/a\"b\\c.wasm" (T.replicate 64 "f")), ("p", LockEntry "https://example.com/p.wasm" (T.replicate 64 "0"))]
        renderLock lock @?= "[plugins.p]\nurl = \"https://example.com/p.wasm\"\nsha256 = \"" <> T.replicate 64 "0" <> "\"\n\n[plugins.q]\nurl = \"https://example.com/a\\\"b\\\\c.wasm\"\nsha256 = \"" <> T.replicate 64 "f" <> "\"\n"
        parseLock (FileId 0) (renderLock lock) @?= Right lock,
      testCase "hashHex is the SHA-256 in lowercase hexadecimal" $
        hashHex "abc" @?= "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad",
      testCase "an unknown key of plugins.lock is G06011 in Japanese (golem-project ADR 0007)" $
        case parseLock (FileId 0) "[plugins.a]\nurl = \"https://example.com/a.wasm\"\nsha256 = \"00\"\nsha = \"00\"\n" of
          Left ds -> do
            map diagCode ds @?= [DiagnosticCode "G06011"]
            assertBool (show (map diagMessage ds)) (all (("知らないキーです: " `T.isPrefixOf`) . diagMessage) ds)
          Right m -> assertFailure (show m),
      testCase "a plugin removed from the manifest leaves the lock" $ withSystemTempDirectory "cache" $ \cache -> do
        files <- newIORef (Map.fromList [(urlA, "AAA"), (urlB, "BBB")])
        hits <- newIORef 0
        Right lock <- lockPlugins (fakeServer files hits) cache (Map.fromList [("alpha", urlA)])
        Map.keys lock @?= ["alpha"],
      testCase "with a cache, fetch needs no network; without, it downloads" $ withSystemTempDirectory "cache" $ \cache -> do
        files <- newIORef (Map.fromList [(urlA, "AAA")])
        hits <- newIORef 0
        let lock = Map.fromList [("alpha", LockEntry urlA (hashHex "AAA"))]
        readCached cache (lock Map.! "alpha") >>= (@?= Left NotCached)
        fetchPlugins (fakeServer files hits) cache lock >>= (@?= Right ())
        readIORef hits >>= (@?= 1)
        fetchPlugins (fakeServer files hits) cache lock >>= (@?= Right ())
        readIORef hits >>= (@?= 1)
        readCached cache (lock Map.! "alpha") >>= (@?= Right "AAA"),
      testCase "a replaced artifact fails fetch and never enters the cache" $ withSystemTempDirectory "cache" $ \cache -> do
        files <- newIORef (Map.fromList [(urlA, "AAA")])
        hits <- newIORef 0
        let lock = Map.fromList [("alpha", LockEntry urlA (hashHex "AAA"))]
        writeIORef files (Map.fromList [(urlA, "EVIL")])
        r <- fetchPlugins (fakeServer files hits) cache lock
        assertBool "error" (isLeft r)
        exists <- doesFileExist (cachePath cache (hashHex "EVIL"))
        exists @?= False
        readCached cache (lock Map.! "alpha") >>= (@?= Left NotCached),
      testCase "HTTP URLs and redirects to HTTP are errors" $ withSystemTempDirectory "cache" $ \cache -> do
        files <- newIORef Map.empty
        hits <- newIORef 0
        r <- lockPlugins (fakeServer files hits) cache (Map.fromList [("x", "http://example.com/x.wasm")])
        assertBool "http" (isLeft r)
        readIORef hits >>= (@?= 0)
        assertBool "to http" (isLeft (nextRedirect urlA (Just "http://evil.example/x.wasm")))
        nextRedirect urlA (Just "https://objects.example/x.wasm") @?= Right "https://objects.example/x.wasm"
        nextRedirect urlA (Just "/other.wasm") @?= Right "https://example.com/other.wasm"
        fetcher <- httpsFetcher
        r' <- fetcher "http://example.com/x.wasm"
        assertBool "fetcher refuses http" (isLeft r')
    ]

{- | A local HTTPS server with a self-signed certificate (made with the
openssl CLI at the given path), serving files from an IORef, plus redirects.
-}
withHttpsServer :: IO FilePath -> IORef (Map.Map Text ByteString) -> (Int -> Fetcher -> IO ()) -> IO ()
withHttpsServer openssl files k = do
  exe <- openssl
  withSystemTempDirectory "golem-https" $ \dir -> do
    let cert = dir <> "/cert.pem"
        key = dir <> "/key.pem"
    (code, _, err) <- readProcessWithExitCode exe ["req", "-x509", "-newkey", "rsa:2048", "-nodes", "-keyout", key, "-out", cert, "-days", "1", "-subj", "/CN=localhost"] ""
    assertEqual ("openssl req: " <> err) ExitSuccess code
    sock <- socket AF_INET Stream defaultProtocol
    bind sock (SockAddrInet 0 (tupleToHostAddress (127, 0, 0, 1)))
    listen sock 16
    port <- fromIntegral <$> socketPort sock
    let base = "https://127.0.0.1:" <> T.pack (show port)
        app req respond = do
          m <- readIORef files
          let path = TE.decodeUtf8 (W.rawPathInfo req)
          respond $ case path of
            "/redirect" -> W.responseLBS (H.mkStatus 302 "Found") [(H.hLocation, TE.encodeUtf8 (base <> "/a.wasm"))] ""
            "/to-http" -> W.responseLBS (H.mkStatus 302 "Found") [(H.hLocation, TE.encodeUtf8 ("http://127.0.0.1:" <> T.pack (show port) <> "/a.wasm"))] ""
            _ -> case Map.lookup path m of
              Just b -> W.responseLBS H.status200 [] (BL.fromStrict b)
              Nothing -> W.responseLBS H.status404 [] ""
    server <- async (WT.runTLSSocket (WT.tlsSettings cert key) Warp.defaultSettings sock app)
    manager <- newManager (mkManagerSettings (TLSSettingsSimple True False False def) Nothing)
    k port (httpsFetcherWith manager) `finally` cancel server

httpsTests :: TestTree
httpsTests =
  needsTool "openssl" (findExecutable "openssl") $ \openssl ->
    testGroup
      "distribution over a local HTTPS server (ADR 0002)"
      [ testCase "lock from the server; a replaced artifact fails fetch; redirects stay on HTTPS" $ do
          files <- newIORef (Map.fromList [("/a.wasm", "PLUGIN-A")])
          withHttpsServer openssl files $ \port fetch -> withSystemTempDirectory "cache" $ \cache -> do
            let base = "https://127.0.0.1:" <> T.pack (show port)
            Right lock <- lockPlugins fetch cache (Map.fromList [("a", base <> "/a.wasm")])
            renderLock lock @?= "[plugins.a]\nurl = \"" <> base <> "/a.wasm\"\nsha256 = \"" <> hashHex "PLUGIN-A" <> "\"\n"
            -- through an HTTPS redirect
            fetch (base <> "/redirect") >>= (@?= Right "PLUGIN-A")
            -- a redirect to HTTP is refused
            r <- fetch (base <> "/to-http")
            assertBool (show r) (isLeft r)
            -- the server replaces the artifact: fetch into an empty cache fails
            writeIORef files (Map.fromList [("/a.wasm", "EVIL")])
            withSystemTempDirectory "cache2" $ \cache2 -> do
              f <- fetchPlugins fetch cache2 lock
              assertBool "mismatch" (isLeft f)
              readCached cache2 (lock Map.! "a") >>= (@?= Left NotCached)
      ]

{- | With no root certificates, httpsFetcher fails before it connects and
says how to fix it (docs/adr/0004).

The test sets SSL_CERT_FILE, and changing the environment while another
thread starts a process can break the start (posix_spawnp read the
environment as it changed: "Bad address"). tasty runs tests at once, so
this one waits for the HTTPS tests, which start openssl.
-}
rootCertTests :: TestTree
rootCertTests =
  after AllFinish "/local HTTPS server/" $
    testGroup
      "TLS root certificates (docs/adr/0004)"
      [ testCase "an empty certificate store fails before connecting" $ withSystemTempDirectory "golem-certs" $ \dir -> do
          let empty = dir <> "/empty.pem"
          BS.writeFile empty ""
          sock <- socket AF_INET Stream defaultProtocol
          bind sock (SockAddrInet 0 (tupleToHostAddress (127, 0, 0, 1)))
          listen sock 16
          port <- socketPort sock
          old <- lookupEnv "SSL_CERT_FILE"
          r <-
            ( do
                setEnv "SSL_CERT_FILE" empty
                fetch <- httpsFetcher
                fetch ("https://127.0.0.1:" <> T.pack (show port) <> "/a.wasm")
            )
              `finally` maybe (unsetEnv "SSL_CERT_FILE") (setEnv "SSL_CERT_FILE") old
          -- a connection of the test's own after the fetch: the listening
          -- socket queues connections in order, so the first one accepted is
          -- the fetcher's if it connected, without waiting for a timeout
          own <- socket AF_INET Stream defaultProtocol
          connect own (SockAddrInet port (tupleToHostAddress (127, 0, 0, 1)))
          ownAddr <- getSocketName own
          (conn, peer) <- accept sock
          mapM_ close [conn, own, sock]
          case r of
            Left msg -> assertBool (T.unpack msg) ("SSL_CERT_FILE" `T.isInfixOf` msg && "ca-certificates" `T.isInfixOf` msg)
            Right _ -> assertFailure "fetched with no root certificates"
          assertEqual "the first connection to the server is the test's own" ownAddr peer
      ]
