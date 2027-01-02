{- | golem import latex in its wasm module (root ADR 0883): the module of
golem against the conversion in the process, and modules made here in the
place of one that its manuscript has taken over.
-}
module LatexImportWasmSpec (latexImportWasmTests) where

import Control.Monad (forM_)
import Data.Bits (shiftR)
import Data.ByteString (ByteString)
import Data.ByteString qualified as BS
import Data.IORef
import Data.List (isPrefixOf, sort)
import Data.Maybe (isJust)
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Data.Word (Word64)
import Golem.Cli.LatexImport
import Golem.Cli.LatexImport.Module (latexImportModule)
import Golem.Markdown.Convert (ByteSpan (..), ConversionWarning (..), LatexFile (..), LatexImport (..), LatexTheorem (..), importLatex)
import Golem.Markdown.LaTeX.Exchange (encodeAnswer, largestSource)
import Golem.Plugin.Import (Limits (..))
import Golem.Syntax.Diagnostic (Diagnostic (..), DiagnosticCode (..), Severity (..))
import Golem.Syntax.Span (FileId (..), mkSpan)
import Golem.TestSupport.Wat (needsWat2wasm, watToWasm)
import MachineCode (compileImport)
import Numeric (showHex)
import System.Directory (createDirectory, createDirectoryIfMissing, createFileLink, listDirectory)
import System.Environment (lookupEnv)
import System.FilePath (takeExtension, (</>))
import System.IO.Temp (withSystemTempDirectory)
import System.Info (os)
import Test.Tasty
import Test.Tasty.HUnit

latexImportWasmTests :: TestTree
latexImportWasmTests =
  testGroup
    "import latex in its wasm module (root ADR 0883)"
    [ testCase "root ADR 0883 I1, I5: the module converts each fixture as the process does" $ do
        names <- fixtures
        assertBool (show names) (length names >= 25)
        forM_ names $ \name -> do
          bytes <- BS.readFile name
          native <- importLatex beside [] "main.tex" (FileId 3) bytes
          inModule <- importLatexWith importLimits beside [] "main.tex" (FileId 3) bytes
          assertEqual name (seen native) (seen inModule),
      testCase "root ADR 0883 I5: the names, the alternative texts and the files are handed over" $ do
        let bytes = TE.encodeUtf8 "\\newtheorem{thm}{定理}\n\\begin{document}\n\\includegraphics{a.png}\\input{b}\\begin{thm}甲\\end{thm}\n\\end{document}\n"
            reader path = pure (if path == "b.tex" then LatexFile (TE.encodeUtf8 "\\unknown 乙") else LatexFileMissing)
        native <- importLatex reader ["代替"] "ch/main.tex" (FileId 0) bytes
        inModule <- importLatexWith importLimits reader ["代替"] "ch/main.tex" (FileId 0) bytes
        map fst (liFiles inModule) @?= ["ch/main.tex", "ch/b.tex"]
        map ltStyle (liTheorems inModule) @?= ["thm"]
        seen inModule @?= seen native,
      testCase "root ADR 0883 I5: the files that go over a limit stop the module as they stop the process" $
        forM_ [("too many", 1001, "x"), ("too large together", 5, BS.replicate (4 * 1024 * 1024 - 1) 0x78), ("one too large", 1, BS.replicate (4 * 1024 * 1024 + 1) 0x78)] $ \(name, count, content) -> do
          let bytes = TE.encodeUtf8 (T.concat ["\\input{f" <> T.pack (show n) <> "}\n" | n <- [1 .. count :: Int]])
              reader path = pure (if "f" `isPrefixOf` path then if BS.length content > 4 * 1024 * 1024 then LatexFileTooLarge else LatexFile content else LatexFileMissing)
          native <- importLatex reader [] "main.tex" (FileId 0) bytes
          inModule <- importLatexWith importLimits reader [] "main.tex" (FileId 0) bytes
          codes inModule @?= ["G10108"]
          assertEqual name (codes native, map diagMessage (liDiagnostics native)) (codes inModule, map diagMessage (liDiagnostics inModule)),
      testCase "root ADR 0883 I6, I4: a small manuscript uses the same fuel everywhere, and stops with one less" $ do
        bytes <- BS.readFile "test/fixtures/latex-import/kinds.tex"
        (whole, fuel) <- importLatexUsing latexImportModule importLimits missing [] "main.tex" (FileId 0) bytes
        codes whole `shouldLack` "G10110"
        (exact, _) <- importLatexUsing latexImportModule importLimits {limitFuel = fuel} missing [] "main.tex" (FileId 0) bytes
        seen exact @?= seen whole
        (short, _) <- importLatexUsing latexImportModule importLimits {limitFuel = fuel - 1} missing [] "main.tex" (FileId 0) bytes
        stopsWith "G10110" "変換に使う計算の量の上限を超えたので、変換を止めました。原稿は変えていません。章ごとに分けて取り込むか、--no-resource-limits を付けてください" short
        -- windows.yml compares what Linux and Windows write here
        lookupEnv "GOLEM_IMPORT_FUEL_FILE" >>= mapM_ (`writeFile` show fuel)
        onCI <- isJust <$> lookupEnv "GITHUB_ACTIONS"
        assertBool (show fuel <> " is not near " <> show fuelOfKinds) (max fuel fuelOfKinds - min fuel fuelOfKinds < (if onCI then 200 else 1000)),
      testCase "root ADR 0883 I8: without the limits, a definition that calls itself still stops by the number of expansions" $ do
        bytes <- BS.readFile "test/fixtures/latex-import/recursive.tex"
        native <- importLatex missing [] "main.tex" (FileId 0) bytes
        inModule <- importLatexWith wasmLimits missing [] "main.tex" (FileId 0) bytes
        codes inModule @?= ["G10108"]
        seen inModule @?= seen native,
      needsWat2wasm . testCase "root ADR 0883 I2: the time is 0, there is no environment, and no file can be read or written" $ do
        code <- moduleOf (answers good) {imports = askedImports, starts = askedStart}
        (r, _) <- importLatexUsing code importLimits missing [] "main.tex" (FileId 0) "x"
        liSource r @?= Just body,
      needsWat2wasm . testCase "root ADR 0883 I3: a path out of the folder of the manuscript is outside, however a module asks for it" $
        withSystemTempDirectory "golem-latex-import" $ \dir -> do
          let folder = dir </> "book"
          createDirectory folder
          writeText (dir </> "secret") "秘密"
          writeText (folder </> "there") "中身"
          links <-
            if os == "mingw32"
              then pure []
              else ["link", "deep/../link"] <$ (createDirectoryIfMissing True (folder </> "deep") >> createFileLink (dir </> "secret") (folder </> "link"))
          forM_ ([("there", 0)] <> [(p, 2) | p <- ["../secret", T.pack (dir </> "secret"), "./../secret"] <> links]) $ \(path, kind) -> do
            code <- moduleOf (asks path 1) {gives = "(if (i32.ne (local.get $kind) (i32.const " <> tshow kind <> ")) (then (unreachable)))"}
            (r, _) <- importLatexUsing code importLimits (readBeside (const Nothing) folder) [] "main.tex" (FileId 0) "x"
            assertEqual (show (path, liDiagnostics r)) (Just body) (liSource r),
      needsWat2wasm . testCase "root ADR 0883 I3, I4: a thousand files are handed over, and the next one is not" $ do
        let reader handed path = LatexFile (TE.encodeUtf8 (T.pack path)) <$ modifyIORef' handed (+ (1 :: Int))
            contents = "(if (i32.ne (local.get $kind) (select (i32.const 0) (i32.const 4) (i32.lt_u (global.get $count) (i32.const 1000)))) (then (unreachable)))"
        forM_ [(1000, True), (1001, False), (1002, False)] $ \(n, whole) -> do
          handed <- newIORef 0
          code <- moduleOf (asks "00000" n) {gives = contents}
          (r, _) <- importLatexUsing code importLimits (reader handed) [] "main.tex" (FileId 0) "x"
          if whole then liSource r @?= Just body else brokenBy "読むファイルの上限" r
          readIORef handed >>= (@?= min 1001 n),
      needsWat2wasm . testCase "root ADR 0883 I3, I4: no more than 16 MiB are handed over, and one path has one content" $ do
        let large = BS.replicate (4 * 1024 * 1024) 0x78
        reads' <- newIORef (0 :: Int)
        code <- moduleOf (asks "00000" 5) {pages = 512}
        (r, _) <- importLatexUsing code importLimits (const (LatexFile large <$ modifyIORef' reads' (+ 1))) [] "main.tex" (FileId 0) "x"
        brokenBy "読むファイルの上限" r
        same <- moduleOf (asks "00000" 9) {pages = 1024, next = ""}
        writeIORef reads' 0
        (r', _) <- importLatexUsing same importLimits (const (LatexFile large <$ modifyIORef' reads' (+ 1))) [] "main.tex" (FileId 0) "x"
        liSource r' @?= Just body
        readIORef reads' >>= (@?= 1),
      needsWat2wasm . testCase "root ADR 0883 I4: no more than 16 MiB of paths are asked for, and one path counts once" $ do
        let longer n made = made {starts = "(i32.store (i32.const 65536) (i32.const " <> tshow n <> ")) " <> starts made}
            -- 279 paths of 60,000 bytes are within the limit, and the next one is not
            cases = [(longer 60000 (asks "00000" 279), True, 279), (longer 60000 (asks "00000" 280), False, 279), (longer 60000 (asks "00000" 1000) {next = ""}, True, 1), (longer (16 * 1024 * 1024 + 1) (asks "a" 1) {pages = 512}, False, 0)]
        forM_ cases $ \(made, whole, asked) -> do
          reads' <- newIORef (0 :: Int)
          code <- moduleOf made
          (r, _) <- importLatexUsing code importLimits (const (LatexFileMissing <$ modifyIORef' reads' (+ 1))) [] "main.tex" (FileId 0) "x"
          if whole then liSource r @?= Just body else brokenBy "頼まれたパスの長さの上限" r
          readIORef reads' >>= (@?= asked),
      testGroup
        "root ADR 0883 I4: an answer that is not one of the module of golem gives no source"
        [ needsWat2wasm . testCase name $ do
            code <- moduleOf (answers answer)
            (r, _) <- importLatexUsing code importLimits missing [] "main.tex" (FileId 0) (TE.encodeUtf8 "本文")
            brokenBy why r
        | (name, answer, why) <- wrongAnswers
        ],
      needsWat2wasm . testCase "root ADR 0883 I4: a module that ends by itself, or without its exports, gives no source" $
        forM_ [(answers good) {starts = "(unreachable)"}, (answers good) {starts = "(i32.const 9)"}, (answers good) {result = "(i32.const -8)"}] $ \m -> do
          code <- moduleOf m
          (r, _) <- importLatexUsing code importLimits missing [] "main.tex" (FileId 0) "x"
          codes r @?= ["G10111"]
          liSource r @?= Nothing,
      needsWat2wasm . testCase "root ADR 0883 I4: the end of the heap is an answer of the module, with and without the limits" $ do
        code <- moduleOf (answers good) {starts = "(i32.const 2)"}
        (r, _) <- importLatexUsing code importLimits missing [] "main.tex" (FileId 0) "x"
        stopsWith "G10110" "変換に使うメモリーの上限を超えたので、変換を止めました。原稿は変えていません。章ごとに分けて取り込むか、--no-resource-limits を付けてください" r
        (r', _) <- importLatexUsing code wasmLimits missing [] "main.tex" (FileId 0) "x"
        stopsWith "G10110" "変換に使うメモリーが、wasm の使える上限を超えたので、変換を止めました。原稿は変えていません。章ごとに分けて取り込んでください" r',
      needsWat2wasm . testCase "root ADR 0883 I7: a loop that allocates nothing stops by its fuel" $ do
        code <- moduleOf (answers good) {starts = "(loop $forever (br $forever)) (i32.const 0)"}
        (r, fuel) <- importLatexUsing code importLimits {limitFuel = 1_000_000_000} missing [] "main.tex" (FileId 0) "x"
        codes r @?= ["G10110"]
        fuel @?= 1_000_000_000,
      needsWat2wasm . testCase "root ADR 0883 I7: a module gets no memory over the limit" $ do
        code <- moduleOf (answers good) {starts = "(if (i32.ne (memory.grow (i32.const 16384)) (i32.const -1)) (then (unreachable))) (i32.const 0)"}
        (r, _) <- importLatexUsing code importLimits missing [] "main.tex" (FileId 0) "x"
        liSource r @?= Just body
    ]
  where
    fixtures = do
      let folder = "test/fixtures/latex-import"
      names <- sort <$> listDirectory folder
      pure ([folder </> name | name <- names, takeExtension name == ".tex"] <> ["../../examples/migration-latex-tikz/manuscript.tex"])
    beside = readBeside (const Nothing) "test/fixtures/latex-import"
    missing = const (pure LatexFileMissing)
    shouldLack found code = assertBool (show found) (code `notElem` found)

{- | About the fuel of kinds.tex. A change of the conversion or of the wasm
toolchain changes it: write the new value here. Two builds of the module from
the same source are not the same bytes and have differed by 77, so CI takes
what is nearer than 200: one more letter in kinds.tex costs 33,611. A module
that is built on macOS may be a little further away.
That one module uses the same fuel on Linux and Windows is for the job
compare of windows.yml (root ADR 0883 I6).
-}
fuelOfKinds :: Word64
fuelOfKinds = 31_317_238

-- | All of an import but what became of each byte, which stays in the module.
seen :: LatexImport -> (Maybe ByteString, [ConversionWarning], [Diagnostic], [(Text, ByteString)], [LatexTheorem])
seen r = (liSource r, liWarnings r, liDiagnostics r, liFiles r, liTheorems r)

codes :: LatexImport -> [Text]
codes r = [c | Diagnostic {diagCode = DiagnosticCode c} <- liDiagnostics r]

-- | One error at the start of the manuscript, and nothing to write.
stopsWith :: Text -> Text -> LatexImport -> Assertion
stopsWith code message r = do
  liSource r @?= Nothing
  [(c, diagSeverity d, diagSpan d, diagMessage d) | d@Diagnostic {diagCode = DiagnosticCode c} <- liDiagnostics r] @?= [(code, Error, mkSpan (FileId 0) 0 0, message)]
  length (liTheorems r) @?= 0

brokenBy :: Text -> LatexImport -> Assertion
brokenBy why = stopsWith "G10111" ("変換の結果が正しくないので、何も書きませんでした（" <> why <> "）。Golem の不具合です。原稿を添えて報告してください")

-- | The answer of a conversion that is right.
good :: ByteString
good = encodeAnswer (imported (TE.decodeUtf8 body))

body :: ByteString
body = TE.encodeUtf8 "本文。\n"

imported :: Text -> LatexImport
imported source = LatexImport (Just (TE.encodeUtf8 source)) [] [] [("main.tex", "")] [] []

wrongAnswers :: [(String, ByteString, Text)]
wrongAnswers =
  [ ("no bytes", "", "答えの形"),
    ("bytes after the answer", good <> "x", "答えの形"),
    ("a list of more than there is", BS.replicate 4 0xff, "答えの形"),
    ("bytes that are not UTF-8", encodeAnswer (imported "") {liSource = Just "\xff\n"}, ".gm の文字コード"),
    ("a source of more than 64 MiB", encodeAnswer (imported "") {liSource = Just (BS.replicate (largestSource + 1) 0x61)}, ".gm の大きさ"),
    ("a source that does not parse", source "[strong: 甲\n", ".gm の構文"),
    ("a command of a line that the conversion does not write", source "@frame x\n\n本文。\n", ".gm の命令 @frame"),
    ("one in a list", source "- 甲\n\n  @frame x\n", ".gm の命令 @frame"),
    ("a command of the text that the conversion does not write", source "甲[upright: 乙]\n", ".gm の命令 [upright]"),
    ("one in another", source "甲[strong: [upright: 乙]]\n", ".gm の命令 [upright]"),
    ("one in a cell of a table", source "| 甲 |\n|---|\n| [upright: 乙] |\n", ".gm の命令 [upright]"),
    ("a variable", source "@set x = 1\n\n本文。\n", ".gm の命令 @set"),
    ("a code of a warning that no import of LaTeX has", encodeAnswer (imported "") {liWarnings = [warning {cwCode = "G02001"}]}, "警告のコード G02001"),
    ("a warning after the end of its file", encodeAnswer (imported "") {liWarnings = [warning {cwSource = ByteSpan 0 7}]}, "位置"),
    ("a warning that ends before it starts", encodeAnswer (imported "") {liWarnings = [warning {cwSource = ByteSpan 2 1}]}, "位置"),
    ("a warning in a file that is not there", encodeAnswer (imported "") {liWarnings = [warning {cwFile = 1}]}, "位置"),
    ("a warning after the end of the source", encodeAnswer (imported "") {liWarnings = [warning {cwOutput = ByteSpan 0 9}]}, "警告の出力の位置"),
    ("a file that golem did not hand over", encodeAnswer (imported "") {liFiles = [("main.tex", ""), ("b.tex", "")]}, "渡していないファイル"),
    ("another manuscript", encodeAnswer (imported "") {liFiles = [("b.tex", "")]}, "渡していないファイル"),
    ("a style that would be more than a name in style.toml", encodeAnswer (imported "") {liTheorems = [theorem {ltStyle = "a]\nx = 1\n[b"}]}, "段落スタイルの名前 a]\nx = 1\n[b"),
    ("a stop without a reason", encodeAnswer (imported "") {liSource = Nothing}, "理由のない停止"),
    ("a stop with a code that no import of LaTeX has", encodeAnswer (imported "") {liSource = Nothing, liDiagnostics = [Diagnostic (DiagnosticCode "G02001") Error (mkSpan (FileId 0) 0 0) "" [] [] []]}, "エラーのコード G02001")
  ]
  where
    source = encodeAnswer . imported
    warning = ConversionWarning "G10104" 0 (ByteSpan 0 0) (ByteSpan 0 0) "" Nothing
    theorem = LatexTheorem {ltEnvironment = "a", ltStyle = "a", ltName = "甲", ltNumbered = True, ltGroup = "a", ltUsed = True, ltAt = (0, 0), ltEnd = 0, ltRemarks = []}

-- | A module with the exports of that of golem, whose functions have the bodies given here.
data Made = Made
  { imports :: !Text,
    pages :: !Int,
    path :: !Text,
    answer' :: !ByteString,
    starts :: !Text,
    -- | what import_give does with $kind before it counts
    gives :: !Text,
    -- | what it does to the path at 65536 before it asks again
    next :: !Text,
    -- | the files after which it answers
    files :: !Int,
    result :: !Text
  }

-- | A module that answers at once.
answers :: ByteString -> Made
answers bytes = Made {imports = "", pages = 0, path = "", answer' = bytes, starts = "(i32.const 0)", gives = "", next = "", files = 0, result = "(select (i32.const 65536) (i32.const 131072) (global.get $asking))"}

{- | A module that asks for a path, whose last character but the digits that
it counts in are kept, until it has asked so many times.
-}
asks :: Text -> Int -> Made
asks p n = (answers good) {path = p, files = n, starts = "(global.set $asking (i32.const 1)) (i32.const 1)", next = counted}
  where
    -- the number of five digits after the length of the path
    counted =
      T.concat
        [ "(i32.store8 (i32.const " <> tshow (65540 + at) <> ") (i32.add (i32.const 48) (i32.rem_u (i32.div_u (global.get $count) (i32.const " <> tshow (10 ^ (4 - at) :: Int) <> ")) (i32.const 10))))"
        | p == "00000",
          at <- [0 .. 4 :: Int]
        ]

-- | The machine code of a made module: the path is at 65536 and the answer at 131072, each after its length, and what it is given comes after both.
moduleOf :: Made -> IO ByteString
moduleOf m = either (assertFailure . T.unpack) pure =<< compileImport =<< assembled text
  where
    text =
      T.unlines
        [ "(module",
          imports m,
          "(memory (export \"memory\") " <> tshow (max (pages m) (3 + (BS.length (answer' m) + 65536) `div` 65536)) <> ")",
          "(global $asking (mut i32) (i32.const 0))",
          "(global $count (mut i32) (i32.const 0))",
          "(data (i32.const 65536) \"" <> framed (TE.encodeUtf8 (path m)) <> "\")",
          "(data (i32.const 131072) \"" <> framed (answer' m) <> "\")",
          "(func (export \"_initialize\"))",
          "(func (export \"import_init\") (param i32))",
          "(func (export \"import_alloc\") (param i32) (result i32) (i32.const " <> tshow given <> "))",
          "(func (export \"import_start\") (param i32 i32) (result i32) " <> starts m <> ")",
          "(func (export \"import_give\") (param $kind i32) (param i32 i32) (result i32)",
          gives m,
          "(global.set $count (i32.add (global.get $count) (i32.const 1)))",
          next m,
          "(if (result i32) (i32.eq (global.get $count) (i32.const " <> tshow (files m) <> "))",
          "(then (global.set $asking (i32.const 0)) (i32.const 0)) (else (i32.const 1))))",
          "(func (export \"import_result\") (result i32) " <> result m <> "))"
        ]
    -- a page for a request or a small file, and all of the memory for a large one
    given = if pages m > 0 then 196608 else 0 :: Int
    framed bytes = escaped (BS.pack [fromIntegral (BS.length bytes `shiftR` k) | k <- [0, 8, 16, 24]] <> bytes)
    escaped = T.pack . concatMap (\b -> '\\' : (if b < 16 then "0" else "") <> showHex b "") . BS.unpack

assembled :: Text -> IO ByteString
assembled text = watToWasm text >>= either (assertFailure . T.unpack) pure

-- | Imports that golem answers, and a start that ends the module when one says more than nothing.
askedImports, askedStart :: Text
askedImports =
  "(import \"wasi_snapshot_preview1\" \"clock_time_get\" (func $clock (param i32 i64 i32) (result i32)))\
  \(import \"wasi_snapshot_preview1\" \"environ_sizes_get\" (func $environ (param i32 i32) (result i32)))\
  \(import \"wasi_snapshot_preview1\" \"path_open\" (func $open (param i32 i32 i32 i32 i32 i64 i64 i32 i32) (result i32)))\
  \(import \"wasi_snapshot_preview1\" \"fd_write\" (func $write (param i32 i32 i32 i32) (result i32)))"
askedStart =
  "(i64.store (i32.const 8) (i64.const -1)) (i64.store (i32.const 16) (i64.const -1))\
  \(if (call $clock (i32.const 0) (i64.const 1) (i32.const 8)) (then (unreachable)))\
  \(if (i32.eqz (i64.eqz (i64.load (i32.const 8)))) (then (unreachable)))\
  \(if (call $environ (i32.const 16) (i32.const 20)) (then (unreachable)))\
  \(if (i32.eqz (i64.eqz (i64.load (i32.const 16)))) (then (unreachable)))\
  \(if (i32.eqz (call $open (i32.const 3) (i32.const 0) (i32.const 65540) (i32.const 1) (i32.const 0) (i64.const 2) (i64.const 0) (i32.const 0) (i32.const 24))) (then (unreachable)))\
  \(if (i32.eqz (call $write (i32.const 1) (i32.const 8) (i32.const 1) (i32.const 24))) (then (unreachable)))\
  \(i32.const 0)"

tshow :: Int -> Text
tshow = T.pack . show

writeText :: FilePath -> Text -> IO ()
writeText file = BS.writeFile file . TE.encodeUtf8
