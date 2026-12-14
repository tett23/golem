module BibtexImportSpec (bibtexImportTests) where

import Control.Monad (forM_)
import Data.ByteString qualified as BS
import Data.List (isInfixOf, isPrefixOf, sort)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Golem.TestSupport.Manifest (TestManifest (..), manifestToml, testManifest)
import System.Directory (listDirectory)
import System.Exit (ExitCode (..))
import System.FilePath ((</>))
import System.IO.Temp (withSystemTempDirectory)
import System.Process (CreateProcess (..), proc, readCreateProcessWithExitCode)
import Test.Tasty (TestTree, testGroup)
import Test.Tasty.HUnit (assertBool, assertEqual, testCase, (@?=))

bibtexImportTests :: TestTree
bibtexImportTests =
  testGroup
    "import bibtex"
    [ testCase "root ADR 0682 I1: an empty file imports the empty CSL array" $
        withInput "" $ \root -> do
          importAt root "refs.json" >>= (@?= (ExitSuccess, "", ""))
          BS.readFile (root </> "refs.json") >>= (@?= "[]\n"),
      testCase "root ADR 0682 I1: kinds, fields, names, and source order survive CSL readback"
        $ withInput
          ( utf8
              ( T.unlines
                  [ "@comment{Nested {metadata}}",
                    "@ARTICLE{Z, JOURNAL={誌}, Title = \"A {Nested \\\"}\" , author={{A and B} and Doe, J and Jane Roe}, ext.note={ignored},}",
                    "@book{a, editor={{山田}, 太郎}, publisher={社}, address={東京都}}",
                    "@incollection{b, booktitle={Volume}, pages={8--10}}",
                    "@inproceedings{c, number=3, volume={IV}, isbn={123}, issn={456}}",
                    "@phdthesis{d, school={東大}, year=1}",
                    "@mastersthesis{e, year=9999}",
                    "@techreport{f, institution={研究所}, doi={10.1/r}}",
                    "@misc{g, url={https://example.com}}"
                  ]
              )
          )
        $ \root -> do
          (code, out, diagnostics) <- importAt root "refs.json"
          assertEqual diagnostics (ExitSuccess, "") (code, out)
          let positions = map (takeWhile (/= ' ')) (lines diagnostics)
          length positions @?= 2
          assertBool diagnostics (all ("refs.bib:2:" `isPrefixOf`) positions)
          assertBool diagnostics ("ext.note" `isInfixOf` diagnostics)
          BS.readFile (root </> "refs.json")
            >>= ( @?=
                    utf8
                      ( "[{\"author\":[{\"literal\":\"A and B\"},{\"family\":\"Doe\",\"given\":\"J\"},{\"family\":\"Roe\",\"given\":\"Jane\"}],\"container-title\":\"誌\",\"id\":\"Z\",\"title\":\"A {Nested \\\\\\\"}\",\"type\":\"article-journal\"}"
                          <> ",{\"editor\":[{\"family\":\"山田\",\"given\":\"太郎\"}],\"id\":\"a\",\"publisher\":\"社\",\"publisher-place\":\"東京都\",\"type\":\"book\"}"
                          <> ",{\"container-title\":\"Volume\",\"id\":\"b\",\"page\":\"8--10\",\"type\":\"chapter\"}"
                          <> ",{\"ISBN\":\"123\",\"ISSN\":\"456\",\"id\":\"c\",\"issue\":\"3\",\"type\":\"paper-conference\",\"volume\":\"IV\"}"
                          <> ",{\"genre\":\"phdthesis\",\"id\":\"d\",\"issued\":{\"date-parts\":[[1]]},\"publisher\":\"東大\",\"type\":\"thesis\"}"
                          <> ",{\"genre\":\"mastersthesis\",\"id\":\"e\",\"issued\":{\"date-parts\":[[9999]]},\"type\":\"thesis\"}"
                          <> ",{\"DOI\":\"10.1/r\",\"id\":\"f\",\"publisher\":\"研究所\",\"type\":\"report\"}"
                          <> ",{\"URL\":\"https://example.com\",\"id\":\"g\",\"type\":\"document\"}]\n"
                      )
                ),
      testCase "root ADR 0682 I1: an ambiguous name is preserved and warned about at its field" $
        forM_ ["Ludwig van Beethoven", "Doe,, J"] $ \name ->
          withInput (utf8 ("@book{a, author={" <> name <> "}}")) $ \root -> do
            (code, out, diagnostics) <- importAt root "refs.json"
            assertEqual diagnostics (ExitSuccess, "") (code, out)
            assertBool diagnostics ("refs.bib:1:10: warning:" `isPrefixOf` diagnostics)
            BS.readFile (root </> "refs.json") >>= (@?= utf8 ("[{\"author\":[{\"literal\":\"" <> name <> "\"}],\"id\":\"a\",\"type\":\"book\"}]\n")),
      testCase "root ADR 0682 I2: invalid source creates no file and keeps the input byte-for-byte" $
        forM_ invalidInputs $ \source -> withInput source $ \root -> do
          (code, out, diagnostics) <- importAt root "refs.json"
          assertEqual diagnostics (ExitFailure 1, "") (code, out)
          assertBool diagnostics ("refs.bib:" `isPrefixOf` diagnostics && ": error:" `isInfixOf` diagnostics)
          BS.readFile (root </> "refs.bib") >>= (@?= source)
          listDirectory root >>= (@?= ["refs.bib"]),
      testCase "root ADR 0682 I2: a duplicate cites the second entry and reports diagnostics in source order" $
        withInput "@book{a, extra={unknown}}\n@book{a, title={B}}\n" $ \root -> do
          (code, _, diagnostics) <- importAt root "refs.json"
          code @?= ExitFailure 1
          map (takeWhile (/= ' ')) (lines diagnostics) @?= ["refs.bib:1:10:", "refs.bib:2:1:"]
          listDirectory root >>= (@?= ["refs.bib"]),
      testCase "root ADR 0682 I2: the input path and an existing destination are never replaced" $
        withInput "@book{a}" $ \root -> do
          BS.writeFile (root </> "refs.json") "occupied"
          forM_ ["refs.bib", "refs.json"] $ \output -> do
            (code, _, _) <- importAt root output
            code @?= ExitFailure 1
          BS.readFile (root </> "refs.bib") >>= (@?= "@book{a}")
          BS.readFile (root </> "refs.json") >>= (@?= "occupied")
          listDirectory root >>= (@?= ["refs.bib", "refs.json"]) . sort,
      testCase "root ADR 0682 I3: quote, reverse solidus, controls, LF, and UTF-8 have fixed bytes" $
        withInput (utf8 "@book{a, sChOoL={校}, YEAR=0026, TITLE={A\"\\B\t\r\n書}}") $ \root -> do
          (code, _, diagnostics) <- importAt root "refs.json"
          assertEqual diagnostics ExitSuccess code
          BS.readFile (root </> "refs.json") >>= (@?= utf8 "[{\"id\":\"a\",\"issued\":{\"date-parts\":[[26]]},\"publisher\":\"校\",\"title\":\"A\\\"\\\\B\\u0009\\u000d\\u000a書\",\"type\":\"book\"}]\n"),
      testCase "root ADR 0682 A1: a converted reference is cited and formatted by golem build" $
        withInput "@book{a, title={Imported Reference}, year=2026}" $ \root -> do
          importAt root "refs.json" >>= (@?= (ExitSuccess, "", ""))
          let manifest = manifestToml testManifest {tmLanguage = "en", tmTargets = ["text"]}
          BS.writeFile (root </> "manifest.toml") ("bibliography = [\"refs.json\"]\n" <> utf8 manifest)
          BS.writeFile (root </> "style.toml") ""
          BS.writeFile (root </> "a.gm") "As shown in [cite a].\n\n@bibliography\n"
          (inspected, ir, inspectDiagnostics) <- golemAt root ["inspect", "a.gm", "--as", "ir"]
          assertEqual inspectDiagnostics ExitSuccess inspected
          assertBool ir ("CiteItem {citKey = \"a\"" `isInfixOf` ir)
          assertBool ir ("ChannelOutput BibliographyOutput" `isInfixOf` ir)
          (code, _, diagnostics) <- golemAt root ["build", "--target", "text", "--no-notices"]
          assertEqual diagnostics ExitSuccess code
          plain <- TE.decodeUtf8 <$> BS.readFile (root </> "build/text/horizontal/a.txt")
          assertBool (T.unpack plain) ("As shown in [1]." `T.isInfixOf` plain)
          assertBool (T.unpack plain) ("[1] Imported Reference. 2026." `T.isInfixOf` plain)
    ]

invalidInputs :: [BS.ByteString]
invalidInputs =
  [ "@book{a, title={unclosed}",
    "@book{a, title=}",
    "@book{a, title={}}",
    "@book{a, title={T}, TITLE={U}}",
    "@book{a, publisher={P}, school={S}}",
    "@book{a, year=0}",
    "@book{a, year=10000}",
    "@book{a, year={01x}}",
    "@book{a, title={\x01}}",
    "@book{a, title=macro}",
    "@book{a, title={T} # {U}}",
    "@book{a, crossREF={b}}",
    "@book{a, author={A and  and B}}",
    "@book{, title={T}}",
    "@book{a b, title={T}}",
    "@unknown{a}",
    "@string{macro={T}}",
    "@preamble{{T}}",
    BS.pack [0x61, 0xff]
  ]

utf8 :: T.Text -> BS.ByteString
utf8 = TE.encodeUtf8

withInput :: BS.ByteString -> (FilePath -> IO ()) -> IO ()
withInput source action = withSystemTempDirectory "golem-bibtex" $ \root -> do
  BS.writeFile (root </> "refs.bib") source
  action root

importAt :: FilePath -> FilePath -> IO (ExitCode, String, String)
importAt root output = golemAt root ["import", "bibtex", "refs.bib", "--output", output]

golemAt :: FilePath -> [String] -> IO (ExitCode, String, String)
golemAt root args = readCreateProcessWithExitCode (proc "golem" args) {cwd = Just root} ""
