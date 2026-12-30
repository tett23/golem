-- | @golem pdf replace@ as a command: the files, the report and the exit codes (root ADR 0799).
module PdfReplaceSpec (pdfReplaceTests) where

import Control.Monad (forM_)
import Data.Aeson (Value (..), eitherDecodeStrict')
import Data.Aeson.KeyMap qualified as KeyMap
import Data.ByteString (ByteString)
import Data.ByteString qualified as BS
import Data.ByteString.Char8 qualified as BC
import Data.Foldable (toList)
import Data.List (isInfixOf, sort)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Golem.Pdf (sha256)
import System.Directory (createDirectory, listDirectory)
import System.Exit (ExitCode (..))
import System.FilePath ((</>))
import System.IO.Temp (withSystemTempDirectory)
import System.Process (CreateProcess (..), proc, readCreateProcessWithExitCode)
import Test.Tasty (TestTree, testGroup)
import Test.Tasty.HUnit (assertBool, assertFailure, testCase, (@?=))
import Text.Printf (printf)

pdfReplaceTests :: TestTree
pdfReplaceTests =
  testGroup
    "golem pdf replace (root ADR 0799)"
    [ testCase "root ADR 0799: writes the PDF and the report, on the standard output and beside it, and exits with 0" $
        inDirectory [("book.pdf", pdf 3 "base"), ("fix.pdf", pdf 1 "fixed")] $ \dir -> do
          (code, out, err) <- replace dir ["book.pdf", "--page", "2=fix.pdf:1", "--output", "out.pdf"]
          (code, err) @?= (ExitSuccess, "")
          written <- BS.readFile (dir </> "out.pdf")
          assertBool "the page put in is there" ("%%EOF" `BS.isInfixOf` written)
          listDirectory dir >>= (@?= ["book.pdf", "fix.pdf", "out.pdf", "out.pdf.replaced.json"]) . sort
          forM_
            [ "差し替え: 1 ページ",
              "  2 ページめ ← fix.pdf の 1 ページめ（SHA-256: " <> hex (pdf 1 "fixed") <> "）",
              "警告 G08147: 2 ページめ",
              "ノンブル、柱、1 ページめと 3 ページめへの文のつながりを、目で確かめてください。",
              "出力: out.pdf（SHA-256: " <> hex written <> "）",
              "  shem separate --dpi 600 out.pdf plates-check"
            ]
            (\line -> assertBool (line <> "\n" <> out) (line `isInfixOf` out)),
      testCase "root ADR 0840 I8: replace refuses a split PDF" $ do
        let record digest = BC.pack ("{\"version\":1,\"printPdfSha256\":\"" <> digest <> "\",\"plates\":[]}")
            files = [("base/book.pdf", pdf 2 "base"), ("fix/fix.pdf", pdf 1 "fixed")]
            run extra expected = withSystemTempDirectory "golem-replace" $ \dir -> do
              mapM_ (createDirectory . (dir </>)) ["base", "fix"]
              forM_ (files <> extra) $ \(name, bytes) -> BS.writeFile (dir </> name) bytes
              (code, _, err) <- replace dir ["base/book.pdf", "--page", "2=fix/fix.pdf", "--output", "out.pdf"]
              case expected of
                Nothing -> (code, err) @?= (ExitSuccess, "")
                Just path -> do
                  code @?= ExitFailure 1
                  assertBool err ("G08164" `isInfixOf` err && path `isInfixOf` err)
                  listDirectory dir >>= (@?= ["base", "fix"]) . sort
        run [] Nothing
        run [("base/finishing-plates.json", record (hex (pdf 1 "fixed"))), ("fix/finishing-plates.json", record (hex (pdf 2 "base")))] Nothing
        run [("base/finishing-plates.json", "{")] Nothing
        run [("base/finishing-plates.json", record (hex (pdf 2 "base")))] (Just "base/book.pdf")
        run [("fix/finishing-plates.json", record (hex (pdf 1 "fixed")))] (Just "fix/fix.pdf"),
      testCase "root ADR 0799: --format json writes the report that is beside the PDF" $
        inDirectory [("book.pdf", pdf 2 "base"), ("fix.pdf", pdf 2 "fixed")] $ \dir -> do
          (code, _, err) <- replace dir ["book.pdf", "--page", "2=fix.pdf:2", "--output", "out.pdf", "--format", "json"]
          (code, err) @?= (ExitSuccess, "")
          report <- BS.readFile (dir </> "out.pdf.replaced.json")
          -- once more to another file: the same report but for the name
          (_, out, _) <- replace dir ["book.pdf", "--page", "2=fix.pdf:2", "--output", "two.pdf", "--format", "json"]
          T.replace "two.pdf" "out.pdf" (T.pack out) @?= TE.decodeUtf8 report
          written <- BS.readFile (dir </> "out.pdf")
          case eitherDecodeStrict' report of
            Right (Object o) -> do
              (KeyMap.lookup "output" o >>= key "sha256") @?= Just (String (T.pack (hex written)))
              (KeyMap.lookup "base" o >>= key "path") @?= Just (String "book.pdf")
              KeyMap.lookup "structureTreeRemoved" o @?= Just (Bool False)
            other -> assertFailure (show other),
      testCase "root ADR 0799: what cannot be checked and the signature are in both reports" $ do
        let deviceN = "/ColorSpace << /CS0 [/DeviceN [/Cyan /Black] /DeviceCMYK << /FunctionType 4 /Domain [0 1 0 1] /Range [0 1 0 1 0 1 0 1] >>] >>"
            signed = pdfOf "/Perms << /DocMDP << /Type /Sig >> >>" "" "[0 0 200 300]" 2 "base"
            unclear = pdfOf "" deviceN "[0 0 200 300]" 1 "/CS0 cs"
            signature = "電子署名は無効になります"
            report dir = eitherDecodeStrict' <$> BS.readFile (dir </> "out.pdf.replaced.json")
            unchecked = \case
              Right (Object o) -> (KeyMap.lookup "signatureInvalidated" o, KeyMap.lookup "unchecked" o >>= key "count", KeyMap.lookup "unchecked" o >>= key "items")
              _ -> (Nothing, Nothing, Nothing)
        inDirectory [("book.pdf", signed), ("fix.pdf", unclear)] $ \dir -> do
          (code, out, err) <- replace dir ["book.pdf", "--page", "1=fix.pdf", "--output", "out.pdf"]
          (code, err) @?= (ExitSuccess, "")
          forM_ [signature, "確かめられない箇所が、元の PDF より 1 件増えました", "  1 ページめの DeviceN（ISO 15930-7 の 6.4.3.4）"] $ \line -> assertBool (line <> "\n" <> out) (line `isInfixOf` out)
          report dir >>= \r -> case unchecked r of
            (Just (Bool True), Just (Number 1), Just (Array items)) | [Object item] <- toList items -> do
              KeyMap.lookup "page" item @?= Just (Number 1)
              KeyMap.lookup "requirement" item @?= Just (String "DeviceN")
            other -> assertFailure (show other)
        inDirectory [("book.pdf", pdf 2 "base"), ("fix.pdf", pdf 1 "fixed")] $ \dir -> do
          (_, out, _) <- replace dir ["book.pdf", "--page", "1=fix.pdf", "--output", "out.pdf"]
          forM_ [signature, "確かめられない箇所"] $ \line -> assertBool out (not (line `isInfixOf` out))
          report dir >>= \r -> unchecked r @?= (Just (Bool False), Just (Number 0), Just (Array mempty)),
      testCase "root ADR 0799 I6: the same input and arguments give the same bytes" $
        inDirectory [("book.pdf", pdf 2 "base"), ("fix.pdf", pdf 1 "fixed")] $ \dir -> do
          outs <- mapM (\o -> replace dir ["book.pdf", "--page", "1=fix.pdf", "--output", o] >> BS.readFile (dir </> o)) ["a.pdf", "b.pdf"]
          outs @?= replicate 2 (head' outs),
      testGroup
        "root ADR 0799 I4, I5: a refusal exits with 1, writes nothing and changes no input"
        [ refused name code files args
        | (name, code, files, args) <-
            [ ("page 0", "G08154", [], ["book.pdf", "--page", "0=fix.pdf", "--output", "out.pdf"]),
              ("the number of pages and one", "G08154", [], ["book.pdf", "--page", "3=fix.pdf", "--output", "out.pdf"]),
              ("a page the other PDF does not have", "G08154", [], ["book.pdf", "--page", "1=fix.pdf:2", "--output", "out.pdf"]),
              ("another MediaBox", "G08144", [("wide.pdf", wide)], ["book.pdf", "--page", "1=wide.pdf", "--output", "out.pdf"]),
              ("OUT is BASE", "G08153", [], ["book.pdf", "--page", "1=fix.pdf", "--output", "book.pdf"]),
              ("OUT is BASE by another path", "G08153", [], ["book.pdf", "--page", "1=fix.pdf", "--output", "./book.pdf"]),
              ("OUT is there", "G08153", [("out.pdf", "old")], ["book.pdf", "--page", "1=fix.pdf", "--output", "out.pdf"]),
              ("the report is there", "G08153", [("out.pdf.replaced.json", "old")], ["book.pdf", "--page", "1=fix.pdf", "--output", "out.pdf"]),
              ("plates.json is there", "G08153", [("plates.json", "{\"pdfSha256\":\"\"}")], ["book.pdf", "--page", "1=fix.pdf", "--output", "out.pdf", "--plates", "plates.json"]),
              ("the directory of OUT is not there", "G08153", [], ["book.pdf", "--page", "1=fix.pdf", "--output", "none/out.pdf"]),
              ("no such file", "G03002", [], ["book.pdf", "--page", "1=none.pdf", "--output", "out.pdf"]),
              ("not a PDF", "G08152", [("text.pdf", "text")], ["text.pdf", "--page", "1=fix.pdf", "--output", "out.pdf"])
            ]
        ],
      testCase "root ADR 0799 I4: plates.json that is not of the base is refused, and one that is gets the new SHA-256 beside OUT" $
        inDirectory [("book.pdf", pdf 2 "base"), ("fix.pdf", pdf 1 "fixed"), ("plates.json", plates "00"), ("right.json", plates (BC.pack (hex (pdf 2 "base"))))] $ \dir -> do
          createDirectory (dir </> "new")
          let run file = replace dir ["book.pdf", "--page", "1=fix.pdf", "--output", "new/out.pdf", "--plates", file]
          (wrong, _, err) <- run "plates.json"
          wrong @?= ExitFailure 1
          assertBool err ("G08156" `isInfixOf` err)
          listDirectory (dir </> "new") >>= (@?= [])
          (right, _, err') <- run "right.json"
          (right, err') @?= (ExitSuccess, "")
          written <- BS.readFile (dir </> "new/out.pdf")
          BS.readFile (dir </> "new/plates.json") >>= (@?= plates (BC.pack (hex written))),
      testGroup
        "root ADR 0799: wrong usage exits with 2"
        [ testCase (unwords args) $
            inDirectory [("book.pdf", pdf 2 "base"), ("fix.pdf", pdf 1 "fixed")] $ \dir -> do
              (code, _, err) <- replace dir args
              (code, null err) @?= (ExitFailure 2, False)
              listDirectory dir >>= (@?= ["book.pdf", "fix.pdf"]) . sort
        | args <-
            [ ["book.pdf", "--output", "out.pdf"],
              ["book.pdf", "--page", "1=fix.pdf"],
              ["book.pdf", "--page", "fix.pdf", "--output", "out.pdf"],
              ["book.pdf", "--page", "x=fix.pdf", "--output", "out.pdf"],
              ["book.pdf", "--page", "1=", "--output", "out.pdf"],
              ["book.pdf", "--page", "1=fix.pdf", "--page", "1=fix.pdf:1", "--output", "out.pdf"]
            ]
        ]
    ]
  where
    head' = \case
      x : _ -> x
      [] -> ""
    key k = \case
      Object o -> KeyMap.lookup k o
      _ -> Nothing
    plates digest = "{\"version\":1,\"pdfSha256\":\"" <> digest <> "\",\"plates\":[]}"

refused :: String -> String -> [(FilePath, ByteString)] -> [String] -> TestTree
refused name code extra args = testCase name $ inDirectory files $ \dir -> do
  (exit, out, err) <- replace dir args
  (exit, out) @?= (ExitFailure 1, "")
  assertBool err (code `isInfixOf` err)
  listDirectory dir >>= (@?= sort (map fst files)) . sort
  forM_ files $ \(path, bytes) -> BS.readFile (dir </> path) >>= (@?= bytes)
  where
    files = [("book.pdf", pdf 2 "base"), ("fix.pdf", pdf 1 "fixed")] <> extra

inDirectory :: [(FilePath, ByteString)] -> (FilePath -> IO a) -> IO a
inDirectory files act = withSystemTempDirectory "golem-pdf-replace" $ \dir -> do
  forM_ files $ \(path, bytes) -> BS.writeFile (dir </> path) bytes
  act dir

replace :: FilePath -> [String] -> IO (ExitCode, String, String)
replace dir args = readCreateProcessWithExitCode (proc "golem" (["pdf", "replace"] <> args)) {cwd = Just dir} ""

hex :: ByteString -> String
hex = concatMap (printf "%02x") . BS.unpack . sha256

-- | A PDF of so many pages, each with a black rectangle and a comment of its own.
pdf :: Int -> ByteString -> ByteString
pdf = pdfOf "" "" "[0 0 200 300]"

wide :: ByteString
wide = pdfOf "" "" "[0 0 201 300]" 1 "wide"

{- | With entries of the catalog, resources, a MediaBox and a number of
pages; the note begins the content when it is an operation.
-}
pdfOf :: ByteString -> ByteString -> ByteString -> Int -> ByteString -> ByteString
pdfOf catalog resources media n note = BS.concat (header : bodies) <> xref
  where
    header = "%PDF-1.6\n"
    number = BC.pack . show
    pages = [1 .. n]
    objects =
      [ "<< /Type /Catalog /Pages 2 0 R " <> catalog <> " >>",
        "<< /Type /Pages /Count " <> number n <> " /Kids [" <> BC.unwords [number (2 * i + 1) <> " 0 R" | i <- pages] <> "] >>"
      ]
        <> concat
          [ [ "<< /Type /Page /Parent 2 0 R /MediaBox " <> media <> " /Resources << " <> resources <> " >> /Contents " <> number (2 * i + 2) <> " 0 R >>",
              "<< /Length " <> number (BS.length content) <> " >>\nstream\n" <> content <> "\nendstream"
            ]
          | i <- pages,
            let content = (if BS.null resources then "0 0 0 1 k" else note <> " 1 0 scn") <> " 10 10 " <> number (10 * i + BS.length note) <> " 20 re f"
          ]
    bodies = [number i <> " 0 obj\n" <> body <> "\nendobj\n" | (i, body) <- zip [1 :: Int ..] objects]
    offsets = scanl (+) (BS.length header) (map BS.length bodies)
    size = number (length objects + 1)
    xref =
      BS.concat
        [ "xref\n0 " <> size <> "\n0000000000 65535 f \n",
          BS.concat [BC.pack (printf "%010d 00000 n \n" o) | o <- take (length objects) offsets],
          "trailer\n<< /Size " <> size <> " /Root 1 0 R >>\nstartxref\n" <> number (sum (map BS.length bodies) + BS.length header) <> "\n%%EOF\n"
        ]
