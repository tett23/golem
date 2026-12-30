-- | The conflicts Git leaves in a manuscript or a table (root ADR 0853).
module ConflictSpec (tests) where

import Control.Monad (forM_)
import Data.ByteString qualified as BS
import Data.List (sort)
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Golem.Parser
import Golem.Parser.Read (readTableSource)
import Golem.Syntax
import Golem.Syntax.Conflict
import Hedgehog
import Hedgehog.Gen qualified as Gen
import Hedgehog.Range qualified as Range
import Test.Tasty
import Test.Tasty.HUnit
import Test.Tasty.Hedgehog

fid :: FileId
fid = FileId 0

-- | The conflict of the ADR, and the form of diff3.
conflict, diff3 :: Text
conflict = "<<<<<<< HEAD\n今日は晴れ。\n=======\n今日は雨。\n>>>>>>> feature\n"
diff3 = "<<<<<<< HEAD\n今日は晴れ。\n||||||| base\n今日は曇り。\n=======\n今日は雨。\n>>>>>>> feature\n"

codes :: Text -> [Text]
codes src = let (_, _, ds) = parseAst fid src in [c | Diagnostic {diagCode = DiagnosticCode c} <- ds]

-- | The code and the line of the first character of each diagnostic.
places :: Text -> [(Text, Int)]
places src = let (_, _, ds) = parseAst fid src in [(c, lineOf (diagSpan d)) | d@Diagnostic {diagCode = DiagnosticCode c} <- ds]
  where
    lineOf sp = lcLine (offsetToLineCol (mkLineIndex src) (spanStart sp))

fence :: Text -> Text -> Text
fence opening body = opening <> "\n" <> body <> "```\n"

-- | Pieces of a manuscript: the blocks a conflict is in, and lines between them.
pieces :: [Text]
pieces =
  [ "本文。\n",
    "\n",
    conflict,
    diff3,
    fence "```text" conflict,
    fence "```text conflict-example=true" conflict,
    fence "```quote" conflict,
    "@math\n" <> fence "```tikz" conflict,
    "```\n",
    "```text conflict-example=true\n",
    "<<<<<<< HEAD\n",
    "=======\n",
    ">>>>>>> feature\n",
    "- 箇条\n",
    "  ```text\n" <> conflict <> "  ```\n"
  ]

tests :: TestTree
tests =
  testGroup
    "conflicts of Git (root ADR 0853)"
    [ testCase "I5 I6: the inputs of the table" $
        [(src, codes src) | (src, _) <- table] @?= table,
      testCase "I3 I5: the same codes at the same lines with CRLF" $
        forM_ table $
          \(src, _) -> places (T.replace "\n" "\r\n" src) @?= places src,
      testProperty "I5 I6: each conflict of a manuscript is G01104, G01105 or in an example, one of them" $ property $ do
        src <- forAll (T.concat <$> Gen.list (Range.linear 0 8) (Gen.element pieces))
        let (_, _, ds) = parseAst fid src
            at code = [(spanStart (diagSpan d), spanEnd (diagSpan d)) | d <- ds, diagCode d == DiagnosticCode code]
            regions = map crOpen (conflictRegions src)
            -- without the argument, a conflict of an example is G01105
            (_, _, bareDs) = parseAst fid (T.replace " conflict-example=true" " file=aaaaaaaaaaaaaaaa" src)
            examples = [r | r <- regions, r `notElem` at "G01104" <> at "G01105"]
        sort (at "G01104" <> at "G01105" <> examples) === sort regions
        sort (at "G01105" <> examples) === sort [(spanStart (diagSpan d), spanEnd (diagSpan d)) | d <- bareDs, diagCode d == DiagnosticCode "G01105"]
        if null (at "G01104")
          then success
          else length ds === length (at "G01104" <> at "G01105")
        -- the two entry points give the same conflicts
        [d | d <- snd (parseWith noDelimiters fid src), diagCode d `elem` conflictCodes] === [d | d <- ds, diagCode d `elem` conflictCodes],
      testCase "I4 I5: the marks after a space are no conflict" $
        [c | c <- codes (T.unlines (map (" " <>) (T.lines conflict))), c `elem` ["G01104", "G01105"]] @?= [],
      testCase "G01104: the message, the line that opens, and the line that closes as the related position" $ do
        let (_, _, ds) = parseAst fid ("前。\n\n" <> conflict)
        ds
          @?= [ (diagnostic "G01104" Error (mkSpan fid 8 20) "Git の衝突の跡が残っています。残す文を決めて、<<<<<<< から >>>>>>> までの印の行を消してください")
                  { diagRelated = [(mkSpan fid 64 79, "ここまでが衝突の跡です")]
                  }
              ],
      testCase "G01105: a warning, with its message" $ do
        let (_, _, ds) = parseAst fid (fence "```text" conflict)
        [(diagSeverity d, diagMessage d, map snd (diagRelated d)) | d <- ds]
          @?= [(Warning, "コードの中に Git の衝突の跡があります。跡なら印の行を消し、見せるための例なら conflict-example=true を書いてください", ["ここまでが衝突の跡です"])],
      testCase "a CSV or TSV is not read with a conflict: G01104 each, with LF and CRLF" $ do
        let table1 = "a,b\n" <> conflict <> "1,2\n" <> conflict
            read' t = case readTableSource fid (TE.encodeUtf8 t) of
              Left ds -> [(c, slice t (diagSpan d)) | d@Diagnostic {diagCode = DiagnosticCode c} <- ds]
              Right _ -> []
        read' table1 @?= [("G01104", "<<<<<<< HEAD"), ("G01104", "<<<<<<< HEAD")]
        read' (T.replace "\n" "\r\n" table1) @?= read' table1
        read' "a,b\n1,2\n=======,x\n" @?= [],
      testCase "the text of a setting is read without looking for conflicts" $ do
        let (_, _, ds) = parseMarkupWith noDelimiters fid conflict
        [c | Diagnostic {diagCode = DiagnosticCode c} <- ds] @?= []
    ]
  where
    conflictCodes = map DiagnosticCode ["G01104", "G01105"]
    slice t sp = TE.decodeUtf8 (BS.take (spanEnd sp - spanStart sp) (BS.drop (spanStart sp) (TE.encodeUtf8 t)))
    table =
      [ ("", []),
        ("=======\n", []),
        ("<<<<<<<\n", []),
        ("<<<<<<<\n=======\n>>>>>>>\n", ["G01104"]),
        ("<<<<<<< HEAD\n本文。\n=======\n本文。\n", []),
        (T.dropEnd 1 conflict, ["G01104"]),
        (diff3, ["G01104"]),
        ("<<<<<<\n=======\n>>>>>>\n", []),
        ("<<<<<<<<\n=======\n>>>>>>>>\n", []),
        ("<<<<<<<HEAD\n=======\n>>>>>>>\n", []),
        ("<<<<<<<\n======= x\n>>>>>>>\n", []),
        ("<<<<<<<\n=======\n本文。\n=======\n>>>>>>>\n", ["G01104"]),
        ("<<<<<<<\n" <> conflict, ["G01104"]),
        (conflict <> conflict, ["G01104", "G01104"]),
        -- in code
        (fence "```text" conflict, ["G01105"]),
        (fence "```" diff3, ["G01105"]),
        (fence "```text" (conflict <> "x\n" <> conflict), ["G01105", "G01105"]),
        (fence "```text conflict-example=true" (conflict <> conflict), []),
        (fence "```text conflict-example=\"true\"" conflict, []),
        (fence "```text numbers=3 conflict-example=true file=a" conflict, []),
        (fence "```text conflict-example=false" conflict, ["G01105"]),
        (fence "```text conflict-example=yes" conflict, ["G01105"]),
        (fence "```text conflict-example=[= true]" conflict, ["G01105"]),
        ("@caption 例\n" <> fence "```text" conflict, ["G01105"]),
        ("- 箇条\n\n  ```text\n" <> conflict <> "  ```\n", ["G01105"]),
        ("- 箇条\n\n  ```text\n" <> T.unlines (map ("  " <>) (T.lines conflict)) <> "  ```\n", []),
        -- not in one code block
        ("<<<<<<< HEAD\n" <> fence "```text" "a\n" <> "=======\n>>>>>>> feature\n", ["G01104"]),
        ("<<<<<<< HEAD\n```text\na\n=======\nb\n>>>>>>> feature\n```\n", ["G01104"]),
        (fence "```text conflict-example=true" "<<<<<<< HEAD\na\n" <> "\n" <> fence "```text conflict-example=true" "=======\nb\n>>>>>>> feature\n", ["G01104"]),
        (fence "```quote" conflict, ["G01104"]),
        (fence "```prose" conflict, ["G01104"]),
        ("@math\n" <> fence "```tikz" conflict, ["G01104"]),
        ("@caption 図\n@math\n" <> fence "```tikz conflict-example=true" conflict, ["G01104"]),
        -- only the tikz fence of @math is a drawing; the other fences after it, and tikz without it, are code blocks
        ("@math\n" <> fence "```" conflict, ["G01105"]),
        ("@math\n" <> fence "```tex" conflict, ["G01105"]),
        ("@math\n" <> fence "```math" conflict, ["G01105"]),
        ("@math\n" <> fence "```python" conflict, ["G01105"]),
        (fence "```tikz" conflict, ["G01105"]),
        -- the other diagnostics of the syntax are left with G01105 only
        ("[bold: 閉じない\n\n" <> conflict, ["G01104"]),
        ("[bold: 閉じない\n\n" <> fence "```text" conflict, ["G01017", "G01105"]),
        (conflict <> "\n" <> fence "```text" conflict, ["G01104", "G01105"]),
        ("[index a sub=\"[bold: x\"]\n\n" <> conflict, ["G01104"])
      ]
