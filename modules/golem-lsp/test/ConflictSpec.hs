-- | The conflicts Git leaves in an open manuscript (root ADR 0853).
module ConflictSpec (conflictTests) where

import Control.Monad (forM_)
import Data.Map.Strict qualified as Map
import Data.Maybe (fromMaybe)
import Data.Text (Text)
import Data.Text.IO.Utf8 qualified as TIO
import Golem.Lsp.Workspace
import Golem.Syntax
import Golem.TestSupport.Manifest (manifestToml, testManifest)
import Support (codesOf)
import System.Directory (canonicalizePath)
import System.FilePath ((</>))
import System.IO.Temp (withSystemTempDirectory)
import Test.Tasty
import Test.Tasty.HUnit

conflict :: Text
conflict = "<<<<<<< HEAD\n今日は晴れ。\n=======\n今日は雨。\n>>>>>>> feature\n"

-- | The code and the line, from 0, of each diagnostic of a.gm with the text.
linesOf :: Workspace -> Text -> [(Text, Int)]
linesOf ws text =
  [ (c, lcLine (offsetToLineCol (mkLineIndex text) (spanStart (diagSpan d))))
  | d@Diagnostic {diagCode = DiagnosticCode c} <- fromMaybe [] (Map.lookup "a.gm" (diagnosticsFor ws))
  ]

conflictTests :: TestTree
conflictTests =
  testGroup
    "conflicts of Git (root ADR 0853)"
    [ testCase "A5: an edit that puts a conflict in has its code at the line that opens, and one that takes it away clears it" $
        withBook [("a.gm", "一。\n")] $ \dir -> do
          ws0 <- openWorkspace dir
          linesOf ws0 "一。\n" @?= []
          let steps =
                [ ("一。\n\n" <> conflict, [("G01104", 2)]),
                  ("一。\n", []),
                  ("一。\n\n```text\n" <> conflict <> "```\n", [("G01105", 3)]),
                  ("一。\n\n```text conflict-example=true\n" <> conflict <> "```\n", []),
                  ("一。\n\n" <> conflict, [("G01104", 2)])
                ]
              go _ [] = pure ()
              go ws ((text, expected) : rest) = do
                next <- updateFile ws "a.gm" text
                linesOf next text @?= expected
                go next rest
          go ws0 steps,
      testCase "I6: a conflict in the row of @import is G01104, and not the file that one side imports" $
        withBook [("a.gm", "<<<<<<< HEAD\n@import missing.gm\n=======\n@import b.gm\n>>>>>>> feature\n"), ("b.gm", "@set x = 1\n")] $ \dir -> do
          ws <- openWorkspace dir
          codesOf ws "a.gm" @?= ["G01104"]
    ]
  where
    withBook :: [(FilePath, Text)] -> (FilePath -> IO a) -> IO a
    withBook files act = withSystemTempDirectory "golem-lsp-conflict" $ \tmp0 -> do
      tmp <- canonicalizePath tmp0
      forM_ (("manifest.toml", manifestToml testManifest) : files) $ \(p, text) -> TIO.writeFile (tmp </> p) text
      act tmp
