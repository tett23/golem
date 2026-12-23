{- | The rules of golem migrate (root ADR 0657), each on small inputs. The
expectations of ruby-0511 and index-levels-0511 are those of the tests of
golem fmt before root ADR 0544 (commit 2d17a6aab, root ADR 0511 I9); those
of the other rules are those of golem fmt before root ADR 0657, without
the spaces the formatter made.
-}
module MigrateSpec (migrateTests, oldNotations) where

import Control.Monad (forM_)
import Data.Text (Text)
import Golem.Fmt.Migrate
import Golem.Parser (noDelimiters)
import Golem.Syntax (Diagnostic (..), DiagnosticCode (..), Severity (..), SrcSpan (..))
import Test.Tasty hiding (after)
import Test.Tasty.HUnit

none :: Overrides
none = Overrides [] [] noDelimiters

-- | The source after the rules, the diagnostics shown when they fail.
after :: Overrides -> [Rule] -> Text -> IO (Text, [Diagnostic])
after overrides rs src = case migrate overrides rs src of
  Right r -> pure r
  Left ds -> assertFailure (show (src, map diagCode ds))

same :: Text -> (Text, Text)
same src = (src, src)

-- | What each rule makes of each source; a source it leaves is mapped to itself.
cases :: Rule -> [(Text, Text)]
cases = \case
  IndexLevels0511 ->
    [ ("[index reading=くみはん/わぶん: 組版/和文]\n", "[index reading=くみはん sub=和文 sub-reading=わぶん: 組版]\n"),
      ("[index reading=わぶんくみはん see=組版/和文組版: 和文組版]\n", "[index reading=わぶんくみはん see=組版 see-sub=和文組版: 和文組版]\n"),
      ("[index reading=くみはん/わぶん range=begin: 組版/和文]\n", "[index reading=くみはん sub=和文 sub-reading=わぶん range=begin: 組版]\n"),
      same "[index reading=くみはん: 組版]\n",
      same "[index reading=えー: a\\/b]\n"
    ]
  ImportStar0451 ->
    [ ("@import common/values.gm as v\n\n[= v.price]\n", "@import common/values.gm * as v\n\n[= v.price]\n"),
      ("@import   \"a b.gm\"   as   v\n", "@import   \"a b.gm\" *   as   v\n"),
      ("@label x\n@import f.emet as f\n", "@label x\n@import f.emet * as f\n"),
      same "@import f.emet * as f\n",
      same "@import f.emet %%注%% as f\n",
      same "@import f.emet as\n",
      same "@import f.emet { a }\n"
    ]
  ImportAlias0458 ->
    [ ("@import f.emet { total as total }\n", "@import f.emet { total }\n"),
      ("@import f.emet { as as as, a }\n", "@import f.emet { as, a }\n"),
      ("@import f.emet {a as a,b}\n", "@import f.emet {a,b}\n"),
      ("@import f.emet {  x   as   x }\n", "@import f.emet {  x }\n"),
      same "@import f.emet { a as b }\n",
      same "@import f.emet { a as }\n",
      same "@import f.emet { a as b as c }\n",
      same "@import f.emet { as as }\n",
      same "@import f.emet %%注%% { a as a }\n",
      same "@import f.emet * as f\n"
    ]
  Ruby0511 ->
    [ ("[ruby: 東/京|とう/きょう]\n", "[ruby とう: 東][ruby きょう: 京]\n"),
      ("[ruby side=both: 東/京|とう/きょう|Tō/kyō]\n", "[ruby とう other=Tō: 東][ruby きょう other=kyō: 京]\n"),
      ("[ruby: お/父/さん|/とう/]\n", "お[ruby とう: 父]さん\n"),
      ("[ruby: 五月雨|さみだれ]\n", "[ruby さみだれ: 五月雨]\n"),
      ("[ruby: 漢字|]\n", "[ruby \"\": 漢字]\n"),
      ("[ruby side=after size=0.5zw: 東/京|とう/きょう]\n", "[ruby とう side=after size=0.5zw: 東][ruby きょう side=after size=0.5zw: 京]\n"),
      ("[ruby: 東|[kenten: とう]]\n", "[ruby [kenten: とう]: 東]\n"),
      ("[ruby: 東京タワー|Tokyo Tower]\n", "[ruby \"Tokyo Tower\": 東京タワー]\n"),
      ("[ruby: 字|\"か\\\\な\"]\n", "[ruby \"\\\"か\\\\な\\\"\": 字]\n"),
      ("[ruby: a\\/b|えー]\n", "[ruby えー: a\\/b]\n"),
      ("[ruby: [bold: 東]/京|とう/きょう]\n", "[ruby とう: [bold: 東]][ruby きょう: 京]\n"),
      ("前[strong: [ruby: 東/京|とう/きょう]]後\n", "前[strong: [ruby とう: 東][ruby きょう: 京]]後\n"),
      same "@import f.emet { ruby }\n\n[ruby: 東/京 | とう/きょう]\n",
      same "[ruby とう: 東]\n"
    ]
  TableStyle0542 ->
    [ ("@table-style grid\n| a |\n|---|\n| b |\n", "@style grid\n| a |\n|---|\n| b |\n"),
      ("@table-style grid\n@table t.csv\n", "@style grid\n@table t.csv\n"),
      ("@table-style   grid\n|a|\n|---|\n|b|\n", "@style   grid\n|a|\n|---|\n|b|\n"),
      same "@table-style grid\n本文。\n",
      same "@import f.emet { table-style }\n\n@table-style grid\n| a |\n|---|\n| b |\n"
    ]
  IndexEscape0544 ->
    [ ("[index reading=えー: a\\/b]\n", "[index reading=えー: a/b]\n"),
      same "[index reading=くみはん/わぶん: 組版/和文]\n",
      same "[index reading=くみはん sub=和文 sub-reading=わぶん: 組版]\n",
      same "@import f.emet { index }\n\n[index reading=えー: a\\/b]\n",
      same "[index reading=えー: a[strong: \\/]b]\n"
    ]

-- | Every source of the cases, for the formatter's test (root ADR 0657 I3).
oldNotations :: [Text]
oldNotations = [src | r <- allRules, (src, out) <- cases r, src /= out]

-- | What the rules must keep as written around a rewritten place.
around :: Text -> Text
around src = "前の  段落。   \n\n\n" <> src <> "\n\n後の段落[strong:x]  。  \n"

migrateTests :: TestTree
migrateTests =
  testGroup
    "golem migrate (root ADR 0657)"
    [ testCase "root ADR 0657: the rules by name, in the order of the table" $ do
        map ruleName allRules @?= ["index-levels-0511", "import-star-0451", "import-alias-0458", "ruby-0511", "table-style-0542", "index-escape-0544"]
        map ruleAdr allRules @?= ["root ADR 0511", "root ADR 0451", "root ADR 0458", "root ADR 0511", "root ADR 0542", "root ADR 0544"],
      testCase "root ADR 0657 I6: index-levels-0511 is the only rule not applied by default" $
        filter (not . ruleByDefault) allRules @?= [IndexLevels0511],
      testCase "root ADR 0657 I9: ruby-0511 writes what golem fmt wrote before root ADR 0657" $
        forM_ (cases Ruby0511) $
          \(src, out) -> after none [Ruby0511] src >>= (@?= (out, [])),
      testCase "root ADR 0657 I9: index-levels-0511 writes what golem fmt wrote before root ADR 0544" $
        forM_ (cases IndexLevels0511) $
          \(src, out) -> after none [IndexLevels0511] src >>= (@?= (out, [])),
      testCase "root ADR 0657 I2: import-star-0451 adds * and nothing else" $
        forM_ (cases ImportStar0451) $
          \(src, out) -> after none [ImportStar0451] src >>= (@?= (out, [])),
      testCase "root ADR 0657 I2: import-alias-0458 drops an alias written as the original name and nothing else" $
        forM_ (cases ImportAlias0458) $
          \(src, out) -> after none [ImportAlias0458] src >>= (@?= (out, [])),
      testCase "root ADR 0657 I2: table-style-0542 renames a sole built-in @table-style of a table" $
        forM_ (cases TableStyle0542) $
          \(src, out) -> after none [TableStyle0542] src >>= (@?= out) . fst,
      testCase "root ADR 0657 I2: index-escape-0544 writes \\/ of a built-in index term as /" $
        forM_ (cases IndexEscape0544) $
          \(src, out) -> after none [IndexEscape0544] src >>= (@?= (out, [])),
      testCase "root ADR 0657 I2: a rule keeps every byte around the places it rewrites" $
        forM_ allRules $
          \r -> forM_ (cases r) $ \(src, out) -> after none [r] (around src) >>= (@?= around out) . fst,
      testCase "root ADR 0657 I2: the other rules leave the old notation of a rule alone" $
        forM_ allRules $ \r -> forM_ (cases r) $ \(src, _) ->
          after none (filter (/= r) allRules) src >>= \(out, _) ->
            assertBool (show (r, src, out)) (out == src || any (any (\(s, o) -> s == src && o /= s) . cases) (filter (/= r) allRules)),
      testCase "root ADR 0691 I2, I4: report independent unmapped forms" $ do
        let src = "[ruby: 東/京 | とう] [ruby: 東 | と/う]\n\n@style body\n@table-style grid\n| a |\n|---|\n| b |\n"
        case migrate none allRules src of
          Left ds -> do
            map (\d -> (diagCode d, diagSeverity d)) ds @?= [(DiagnosticCode "G03337", Error), (DiagnosticCode "G03337", Error), (DiagnosticCode "G03333", Error)]
            assertBool (show ds) (and (zipWith (<) (map (spanStart . diagSpan) ds) (drop 1 (map (spanStart . diagSpan) ds))))
          Right result -> assertFailure (show result),
      testCase "root ADR 0691 I2: old rubies without a proven mapping stop migration"
        $ forM_
          [ "[ruby: 東/京 | とう]\n",
            "[ruby: 東 | と/う]\n",
            "[ruby: 東 | [bold: とう]]\n",
            "[ruby: 東 | と[kenten: う]]\n",
            "[ruby: [ruby: a | b] | c]\n",
            "[ruby: 東[fill] | とう]\n",
            "[ruby: 東 %%注%%/京 | とう/きょう]\n",
            "[ruby side=both: 東 | とう | ]\n"
          ]
        $ \src ->
          case migrate none [Ruby0511] src of
            Left ds -> assertBool (show ds) (not (null ds) && all ((== DiagnosticCode "G03337") . diagCode) ds)
            Right result -> assertFailure (show result),
      testCase "root ADR 0691 I2: find unmapped legacy rubies even inside another ruby" $
        case migrate none [Ruby0511] "[ruby: [ruby: 春/夏|はる]|季節]\n" of
          Left ds -> map (\d -> (diagCode d, spanStart (diagSpan d))) ds @?= [(DiagnosticCode "G03337", 0), (DiagnosticCode "G03337", 7)]
          Right result -> assertFailure (show result),
      testCase "root ADR 0691 I1, I2: explicit index levels are checked and named levels stay intact" $ do
        let legacy =
              "[index reading=あ/い/う: a/b/c]\n[index reading=あ: a/b]\n"
                <> "[index reading=あ/い see=[= target]: a/b]\n"
                <> "[index reading=あ/い sub=現行 sub-reading=げんこう: a/b]\n"
            named = "[index reading=あ sub=い sub-reading=い: a/b]\n"
        after none (filter ruleByDefault allRules) legacy >>= (@?= (legacy, []))
        after none [IndexLevels0511] named >>= (@?= (named, []))
        case migrate none [IndexLevels0511] legacy of
          Left ds -> map diagCode ds @?= replicate 4 (DiagnosticCode "G03337")
          Right result -> assertFailure (show result),
      testCase "root ADR 0691 I2: @table-style and @style give one G03333 error per table" $ do
        let table = "@style body\n@table-style grid\n| a |\n|---|\n| b |\n"
        case migrate none [TableStyle0542] (table <> "\n" <> table) of
          Left ds -> map (\d -> (diagCode d, diagSeverity d)) ds @?= replicate 2 (DiagnosticCode "G03333", Error)
          Right result -> assertFailure (show result)
        (_, ds') <- after none [Ruby0511] table
        ds' @?= [],
      testCase "root ADR 0657: several @table-style on a table without @style are a G03336 error at each from the second, and nothing is rewritten" $ do
        let two = "@table-style a\n@table-style b\n| a |\n|---|\n| b |\n"
            three = "@table-style a\n@table-style b\n@table-style c\n| a |\n|---|\n| b |\n"
            sole = "@table-style grid\n| a |\n|---|\n| b |\n"
            errorsOf src = case migrate none allRules src of
              Left ds -> pure [(diagCode d, diagSeverity d, spanStart (diagSpan d)) | d <- ds]
              Right r -> assertFailure (show r)
        errorsOf two >>= (@?= [(DiagnosticCode "G03336", Error, 16)])
        errorsOf three >>= (@?= [(DiagnosticCode "G03336", Error, 16), (DiagnosticCode "G03336", Error, 31)])
        errorsOf (sole <> "\n" <> two) >>= (@?= [(DiagnosticCode "G03336", Error, 53)])
        after none [Ruby0511] two >>= (@?= (two, []))
        after (Overrides [] ["table-style"] noDelimiters) allRules two >>= (@?= (two, []))
        case migrate none [TableStyle0542] ("@style body\n" <> two) of
          Left ds -> map diagCode ds @?= [DiagnosticCode "G03333"]
          Right result -> assertFailure (show result),
      testCase "root ADR 0657 I1: every rule, and the default rules together, rewrite nothing the second time" $
        forM_ ((filter ruleByDefault allRules, [a <> "\n" <> b | a <- oldNotations, b <- oldNotations]) : [([r], map fst (cases r)) | r <- allRules]) $ \(rs, sources) ->
          forM_ sources $ \src -> do
            (once, _) <- after none rs src
            (twice, _) <- after none rs once
            assertEqual (show (rs, src)) once twice,
      testCase "root ADR 0657 I10: no rule rewrites a command the project overrides" $ do
        let overridden = Overrides ["ruby", "index"] ["import", "table-style"] noDelimiters
        forM_ (concatMap cases allRules) $ \(src, _) -> after overridden allRules src >>= (@?= (src, []))
        after (Overrides [] ["style"] noDelimiters) allRules "@table-style grid\n| a |\n|---|\n| b |\n" >>= (@?= ("@table-style grid\n| a |\n|---|\n| b |\n", [])),
      testCase "root ADR 0657 I4: a source with a syntax error is not migrated, with its syntax diagnostics" $
        case migrate none allRules "[ruby: 東/京|とう/きょう]\n\n[strong: 閉じない\n" of
          Left ds -> assertBool (show (map diagCode ds)) (any ((== Error) . diagSeverity) ds)
          Right r -> assertFailure (show r),
      testCase "root ADR 0657 I7: the same source gives the same result" $
        forM_ oldNotations $ \src -> do
          a <- after none allRules src
          b <- after none allRules src
          a @?= b
    ]
