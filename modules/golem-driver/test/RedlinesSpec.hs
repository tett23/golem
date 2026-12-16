{- | The redlines at golem preflight (root ADR 0678): golem preflight reads
.golem/redlines/ of the book, stops on the tickets left unresolved, gives
the same diagnostics whatever the order the files were written in, and the
build never reads the tickets. The tickets are the fixtures of
golem-preflight.
-}
module RedlinesSpec (redlinesTests) where

import Control.Monad (forM_)
import Data.ByteString qualified as BS
import Data.List (isSuffixOf, sort)
import Data.Text qualified as T
import Golem.Driver
import Golem.Syntax
import Support
import System.Directory (createDirectoryIfMissing, doesDirectoryExist, listDirectory, removeDirectoryRecursive)
import System.FilePath ((</>))
import System.IO.Temp (withSystemTempDirectory)
import Test.Tasty
import Test.Tasty.HUnit

ticketDir :: FilePath -> FilePath
ticketDir name = "../golem-preflight/test/fixtures/redlines" </> name </> ".golem/redlines"

-- | Writes the tickets of a fixture into the book, in the order given.
placeTickets :: FilePath -> [FilePath] -> FilePath -> IO ()
placeTickets name order tmp = do
  let dir = tmp </> ".golem/redlines"
  createDirectoryIfMissing True dir
  forM_ order $ \n -> BS.readFile (ticketDir name </> n) >>= BS.writeFile (dir </> n)

ticketsOf :: FilePath -> IO [FilePath]
ticketsOf name = sort <$> listDirectory (ticketDir name)

preflightIn :: FilePath -> IO PreflightResult
preflightIn tmp = preflight (defaultPreflightOptions tmp) {poFonts = fakeProvider}

redlineCodes :: [Diagnostic] -> [(T.Text, Severity)]
redlineCodes ds = [(c, diagSeverity d) | d <- ds, let DiagnosticCode c = diagCode d, c `elem` ["G09115", "G09116"]]

-- | The bytes a target of the build wrote.
builtBytes :: FilePath -> Target -> IO [BS.ByteString]
builtBytes tmp target = do
  r <- build (defaultOptions tmp) {optTargets = Just [target], optFonts = fakeProvider}
  mapM BS.readFile (sort [p | p <- brWritten r, not ("/" `isSuffixOf` p)])

redlinesTests :: TestTree
redlinesTests =
  testGroup
    "redlines at golem preflight (root ADR 0678)"
    [ testCase "root_adr0678_i1_gate: open tickets stop the print rules, a book without tickets passes" $ withSystemTempDirectory "golem-redlines" $ \tmp -> do
        writeProject tmp miniManifest horizontalStyle "本文\n" []
        before <- preflightIn tmp
        redlineCodes (prDiagnostics before) @?= []
        ticketsOf "open-kinds" >>= \ns -> placeTickets "open-kinds" ns tmp
        r <- preflightIn tmp
        redlineCodes (prDiagnostics r) @?= replicate 3 ("G09115", Error)
        BS.writeFile (tmp </> "preflight.toml") "[redlines]\nseverity = \"off\"\n"
        off <- preflightIn tmp
        redlineCodes (prDiagnostics off) @?= []
        BS.writeFile (tmp </> "preflight.toml") "based-on = \"basic\"\n"
        basic <- preflightIn tmp
        redlineCodes (prDiagnostics basic) @?= replicate 3 ("G09115", Warning),
      testCase "root_adr0678_i1_gate: the tickets are checked when no PDF can be made" $ withSystemTempDirectory "golem-redlines" $ \tmp -> do
        writeProject tmp "[book]\n" horizontalStyle "本文\n" []
        ticketsOf "broken" >>= \ns -> placeTickets "broken" ns tmp
        r <- preflightIn tmp
        prPdf r @?= Nothing
        map fst (redlineCodes (prDiagnostics r)) @?= replicate 8 "G09116",
      testCase "root_adr0678_i1_gate: a directory in .golem/redlines/ is G09116" $ withSystemTempDirectory "golem-redlines" $ \tmp -> do
        writeProject tmp miniManifest horizontalStyle "本文\n" []
        createDirectoryIfMissing True (tmp </> ".golem/redlines/nested")
        r <- preflightIn tmp
        redlineCodes (prDiagnostics r) @?= [("G09116", Error)],
      testCase "root_adr0678_i2_order: the tickets written in the reverse order, without Git, give the same bytes" $ withSystemTempDirectory "golem-redlines" $ \tmp -> do
        writeProject tmp miniManifest horizontalStyle "本文\n" []
        hasGit <- doesDirectoryExist (tmp </> ".git")
        hasGit @?= False
        names <- ticketsOf "broken"
        placeTickets "broken" names tmp
        forward <- preflightIn tmp
        removeDirectoryRecursive (tmp </> ".golem")
        placeTickets "broken" (reverse names) tmp
        backward <- preflightIn tmp
        length (redlineCodes (prDiagnostics forward)) @?= 8
        renderJson (prSources backward) (prDiagnostics backward) @?= renderJson (prSources forward) (prDiagnostics forward),
      testCase "root_adr0678_i3_output: the PDF and the EPUB do not change with the tickets" $ withSystemTempDirectory "golem-redlines" $ \tmp -> do
        writeProject tmp miniManifest horizontalStyle "本文\n" []
        pdf <- builtBytes tmp TargetPdf
        epub <- builtBytes tmp TargetEpub
        ticketsOf "resolved" >>= \ns -> placeTickets "resolved" ns tmp
        ticketsOf "open-kinds" >>= \ns -> placeTickets "open-kinds" ns tmp
        pdf' <- builtBytes tmp TargetPdf
        epub' <- builtBytes tmp TargetEpub
        (null pdf, null epub) @?= (False, False)
        (pdf', epub') @?= (pdf, epub),
      testCase "root_adr0711_i3_other_files: each non-.json file in .golem/redlines/ is one G09116" $ withSystemTempDirectory "golem-redlines" $ \tmp -> do
        writeProject tmp miniManifest horizontalStyle "本文\n" []
        let dir = tmp </> ".golem/redlines"
        createDirectoryIfMissing True dir
        BS.writeFile (dir </> "a.json.tmp") "tmp"
        BS.writeFile (dir </> "b.txt") "note"
        r <- preflightIn tmp
        redlineCodes (prDiagnostics r) @?= replicate 2 ("G09116", Error),
      testCase "root_adr0711_i4_reread: running preflight twice reads the updated tickets the second time" $ withSystemTempDirectory "golem-redlines" $ \tmp -> do
        writeProject tmp miniManifest horizontalStyle "本文\n" []
        ticketsOf "open-kinds" >>= \ns -> placeTickets "open-kinds" ns tmp
        first <- preflightIn tmp
        redlineCodes (prDiagnostics first) @?= replicate 3 ("G09115", Error)
        removeDirectoryRecursive (tmp </> ".golem/redlines")
        placeTickets "resolved" ["rl-01937a2b-0000-7000-8000-000000000013.json"] tmp
        second <- preflightIn tmp
        redlineCodes (prDiagnostics second) @?= []
    ]
