-- | The output of diff: POSIX and the manual of GNU diffutils.
module DiffSpec (tests, opens) where

import Data.Text (Text)
import Golem.Highlight
import Support (gives, plain)
import Test.Tasty (TestTree, testGroup)

tests :: TestTree
tests =
  testGroup
    "Diff"
    [ gives Diff "POSIX, diff -u" "--- a/x\t2026\n+++ b/x\t2026\n@@ -1,2 +1 @@ f\n a\n-b\n+c" [(DataType, "--- a/x\t2026"), (DataType, "+++ b/x\t2026"), (DataType, "@@ -1,2 +1 @@ f"), (String', "-b"), (Variable, "+c")],
      plain Diff "POSIX, diff -u: lines of context" " a\n + b\n\n -c" ["a", "b", "c"],
      gives Diff "POSIX, diff -u: a deleted line that begins with dashes" "@@ -1 +0,0 @@\n--- comment\n a" [(String', "--- comment")],
      gives Diff "POSIX, the default form" "1,2c3\n< a\n---\n> b\n5a6,7\n8d9" [(DataType, "1,2c3"), (String', "< a"), (Keyword, "---"), (Variable, "> b"), (DataType, "5a6,7"), (DataType, "8d9")],
      gives Diff "POSIX, diff -c" "*** a\tx\n--- b\ty\n***************\n*** 1,2 ****\n! a\n- b\n--- 1 ----\n! c\n+ d" [(DataType, "*** a\tx"), (DataType, "--- b\ty"), (DataType, "***************"), (DataType, "*** 1,2 ****"), (String', "! a"), (String', "- b"), (DataType, "--- 1 ----"), (String', "! c"), (Variable, "+ d")],
      gives Diff "POSIX, comparing directories" "Only in a: b\ndiff -r a/c b/c\nCommon subdirectories: a/d and b/d" [(Keyword, "Only in a: b"), (Keyword, "diff -r a/c b/c"), (Keyword, "Common subdirectories: a/d and b/d")],
      plain Diff "GNU: a missing newline, omissions" "\\ No newline at end of file\n...\n 12 a" ["No", "...", "12"],
      gives Diff "a line of text and a command" "12\n1c1" [(DataType, "1c1")]
    ]

-- | The marks that open something, for the test of the depth (root ADR 0856 I3).
opens :: [Text]
opens = ["-", "+", "--- a\n", "*** a\n", "@@ ", "1,"]
