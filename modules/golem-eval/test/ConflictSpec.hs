-- | The conflicts Git leaves in the code of a manuscript (root ADR 0853).
module ConflictSpec (tests) where

import Control.Monad (forM_)
import Data.Map.Strict qualified as Map
import Data.Text (Text)
import Data.Text qualified as T
import Golem.Eval.File.Context (Asset (..), EvalContext (..), EvalResult (..))
import Golem.Syntax
import Support
import Test.Tasty
import Test.Tasty.HUnit

conflict :: Text
conflict = "<<<<<<< HEAD\na\n=======\nb\n>>>>>>> feature\n"

ctx :: EvalContext
ctx =
  baseCtx
    { ctxAssets =
        Map.fromList
          [ ("x.sh", AssetText listed ("one\n" <> conflict <> "seven\neight\n")),
            ("crlf.sh", AssetText listed (T.replace "\n" "\r\n" ("one\n" <> conflict))),
            ("both.csv", AssetTableUnreadable listed ("a\n" <> conflict)),
            ("large.csv", AssetTableTooLarge 99999999 (Just conflict))
          ]
    }

listed :: FileId
listed = FileId 22

codes :: Text -> [Text]
codes = map diagCodeText . fst . evalSource ctx

-- | The IR without its positions.
shownIR :: Text -> Text
shownIR = strip . T.pack . show . erDocument . evalResult ctx
  where
    strip t = case T.breakOn "SrcSpan {" t of
      (pre, rest)
        | T.null rest -> pre
        | otherwise -> pre <> strip (T.drop 1 (T.dropWhile (/= '}') rest))

tests :: TestTree
tests =
  testGroup
    "conflicts of Git (root ADR 0853)"
    [ testCase "I9: conflict-example changes nothing of the IR" $
        forM_
          [ ("```text", "\n" <> conflict <> "```\n"),
            ("```", "\n" <> conflict <> "```\n"),
            ("```text numbers=3 diff=true", "\n+a\n```\n"),
            ("@listing x.sh", "\n"),
            ("@listing x.sh lines=2...4 lang=sh", "\n"),
            ("@caption 例\n```text", "\nx\n```\n")
          ]
          $ \(opening, rest) ->
            forM_ ["true", "false"] $ \value ->
              shownIR (opening <> " conflict-example=" <> value <> rest) @?= shownIR (opening <> rest),
      testCase "conflict-example takes true and false as they are written; another value is G02166" $ do
        let block value = "```text conflict-example=" <> value <> "\nx\n```\n"
        forM_ ["true", "false", "\"true\""] $ \value -> codes (block value) @?= []
        map diagSite (fst (evalSource ctx (block "yes"))) @?= [("G02166", "conflict-example の値が正しくありません: yes", 8, 28)]
        codes (block "[= true]") @?= ["G02166"]
        codes "@listing x.sh lines=1 conflict-example=1\n" @?= ["G02166"],
      testCase "A4: a conflict in the lines of @listing is G01105 at the line of the file" $ do
        let (ds, _) = evalSource ctx "本文。\n\n@listing x.sh\n"
        map diagSite ds
          @?= [("G01105", "コードの中に Git の衝突の跡があります。跡なら印の行を消し、見せるための例なら conflict-example=true を書いてください", 4, 16)]
        map (spanFile . diagSpan) ds @?= [listed]
        map diagSeverity ds @?= [Warning]
        concatMap diagRelated ds @?= [(mkSpan listed 29 44, "ここまでが衝突の跡です"), (mkSpan (FileId 1) 11 25, "この @listing が取り込んでいます")]
        codes "@listing x.sh conflict-example=true\n" @?= [],
      testCase "a listing that takes a line of the conflict has it, and one that takes none does not" $ do
        [n | n <- [1 .. 8 :: Int], codes ("@listing x.sh lines=" <> T.pack (show n) <> "\n") == ["G01105"]] @?= [2 .. 6]
        codes "@listing x.sh lines=\"1, 7...8\"\n" @?= []
        codes "@listing x.sh lines=1...2\n" @?= ["G01105"],
      testCase "I3: a listing with CRLF, one of a table file, and one of a file too large for a table" $ do
        codes "@listing crlf.sh lines=6\n" @?= ["G01105"]
        codes "@listing both.csv\n" @?= ["G01105"]
        map diagSite (fst (evalSource ctx "@listing large.csv\n"))
          @?= [("G01105", "コードの中に Git の衝突の跡があります。跡なら印の行を消し、見せるための例なら conflict-example=true を書いてください", 0, 19)]
    ]
