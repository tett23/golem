-- | The requirement @setting@ and the module @Golem.Setting@ (root ADR 0614).
module SettingSpec (settingTests) where

import Data.ByteString qualified as BS
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Golem.Emet
import Golem.Emet.Ide (IdeKind (..), emetCompletions)
import Golem.Syntax
import Support
import Test.Tasty
import Test.Tasty.HUnit

settingTests :: TestTree
settingTests =
  testGroup
    "the requirement setting (root ADR 0614)"
    [ notationTests,
      kindTests,
      flowTests,
      handlerTests,
      replTests,
      completionTests
    ]

-- | The codes of the errors and the infos of a source, by severity.
codesWith :: Text -> [(Text, Severity)]
codesWith src = [(c, diagSeverity d) | d <- fst (load src), let DiagnosticCode c = diagCode d]

-- | A function of one argument whose row is written, and that returns its argument.
rowOnly :: Text -> Text
rowOnly row = "f :: Nat -> <" <> row <> "> Nat\nf x = x\n"

reader :: Text
reader =
  T.unlines
    [ "import Golem.Setting",
      "mode :: Nat -> <setting \"writing-mode\"> Setting.WritingMode",
      "mode n = Setting.writingMode",
      "",
      "numbers :: Nat -> <setting \"vertical-numbers\"> Setting.VerticalNumbers",
      "numbers n = Setting.verticalNumbers",
      "",
      "both :: Nat -> <setting \"writing-mode\", setting \"vertical-numbers\"> String",
      "both n = case Setting.writingMode of {",
      "  Setting.Vertical -> vertical",
      "  Setting.Horizontal -> \"h\"",
      "}",
      "",
      "vertical :: <setting \"vertical-numbers\"> String",
      "vertical = case Setting.verticalNumbers of {",
      "  Setting.Tcy -> \"v-tcy\"",
      "  _ -> \"v\"",
      "}"
    ]

notationTests :: TestTree
notationTests =
  testGroup
    "notation"
    [ testCase "root ADR 0614 I3: setting \"writing-mode\" and setting \"vertical-numbers\" are no error" $
        noDiagnostics reader,
      testCase "root ADR 0614 I3: setting \"language\" is one E05111 at the requirement, with the names there are, and no E05100" $ do
        let src = rowOnly "setting \"language\""
            ds = fst (load src)
        [c | d <- ds, let { DiagnosticCode c = diagCode d }] @?= ["E05111"]
        case ds of
          [d] -> do
            diagMessage d @?= "知らない設定の名前です: language（読める設定: vertical-numbers、writing-mode）"
            let start = T.length (fst (T.breakOn "setting" src))
            spanStart (diagSpan d) @?= start
          _ -> assertFailure (show ds),
      testCase "root ADR 0614 I3: two unknown names are two E05111, one at each requirement" $ do
        let src = rowOnly "setting \"language\", setting \"medium\""
            ds = fst (load src)
        [c | d <- ds, let { DiagnosticCode c = diagCode d }] @?= ["E05111", "E05111"]
        map (spanStart . diagSpan) ds @?= [T.length (fst (T.breakOn "setting \"language" src)), T.length (fst (T.breakOn "setting \"medium" src))],
      testCase "root ADR 0614 I3, root ADR 0547 I2: setting without one name is E02114" $ do
        codes (rowOnly "setting") @?= ["E02114"]
        codes (rowOnly "setting \"writing-mode\" \"x\"") @?= ["E02114"]
    ]

kindTests :: TestTree
kindTests =
  testGroup
    "the kinds of the users"
    [ testCase "root ADR 0614 I5: bindings, context, set and vars are E05100 in the .emet of a user" $
        mapM_ (\row -> (row, codes (rowOnly row)) @?= (row, ["E05100"])) ["bindings", "context", "set \"x\"", "vars \"x\""]
    ]

flowTests :: TestTree
flowTests =
  testGroup
    "the checks of root ADR 0161"
    [ testCase "root ADR 0614 I9: Setting.writingMode in a function without a row is E05101" $
        codes "import Golem.Setting\nf :: Nat -> Setting.WritingMode\nf x = Setting.writingMode\n" @?= ["E05101"],
      testCase "root ADR 0614 I9: the same setting twice in a row is E05102" $
        codes (rowOnly "setting \"writing-mode\", setting \"writing-mode\"") @?= ["E05102"],
      testCase "root ADR 0614 I9: a setting of a closed row the body does not use is the info E05108" $
        codesWith (rowOnly "setting \"vertical-numbers\"") @?= [("E05108", Info)],
      testCase "root ADR 0614 I9: a function of every kind may have setting" $
        noDiagnostics
          ( T.unlines
              [ "import Golem.Inline",
                "import Golem.Block",
                "import Golem.Setting",
                "pub inline i :: <setting \"writing-mode\"> Inlines",
                "i = case Setting.writingMode of {",
                "  Setting.Vertical -> Inline.text \"v\"",
                "  Setting.Horizontal -> Inline.text \"h\"",
                "}",
                "pub block b :: <setting \"writing-mode\"> Blocks",
                "b = Block.paragraph i",
                "pub fn n :: Nat -> <setting \"vertical-numbers\"> String",
                "n x = case Setting.verticalNumbers of {",
                "  Setting.Kanji -> \"k\"",
                "  _ -> \"d\"",
                "}",
                "pub filter \"t\" t :: Blocks -> <setting \"writing-mode\"> Blocks",
                "t bs = b ++ bs"
              ]
          )
    ]

-- | The settings of a book: its writing mode and its numbers in vertical text.
settingsOf :: Text -> Text -> Handlers
settingsOf mode numbers = noHandlers {handleSettings = BookSettings mode numbers}

handlerTests :: TestTree
handlerTests =
  testGroup
    "the handler"
    [ testCase "root ADR 0614 I2: the values of the handler alone decide the result, whatever the argument" $ do
        let run hs f n = ok =<< callWith hs [("main.emet", reader)] f [nat n]
        mapM_ (\n -> run (settingsOf "horizontal" "kanji") "mode" n >>= (@?= RCon "Horizontal" [])) [0, 7]
        mapM_ (\n -> run (settingsOf "vertical" "kanji") "mode" n >>= (@?= RCon "Vertical" [])) [0, 7]
        run (settingsOf "vertical" "tcy") "both" 1 >>= (@?= str "v-tcy")
        run (settingsOf "vertical" "kanji") "both" 1 >>= (@?= str "v")
        run (settingsOf "horizontal" "tcy") "both" 1 >>= (@?= str "h"),
      testCase "root ADR 0614 I1, I2: each value of vertical-numbers is the constructor of its words" $
        mapM_
          (\(v, c) -> (ok =<< callWith (settingsOf "vertical" v) [("main.emet", reader)] "numbers" [nat 0]) >>= (@?= RCon c []))
          [("kanji", "Kanji"), ("kanji-digits", "KanjiDigits"), ("tcy", "Tcy"), ("auto", "Auto"), ("auto-digits", "AutoDigits")]
    ]

replTests :: TestTree
replTests =
  testGroup
    "the REPL"
    [ testCase "root ADR 0614 I10: Setting.writingMode and Setting.verticalNumbers are Horizontal and Kanji in the REPL" $ do
        let eval e = evaluateExpression Nothing stepLimit (TE.encodeUtf8 e)
        either (assertFailure . show) (@?= RCon "Horizontal" []) (eval "Setting.writingMode")
        either (assertFailure . show) (@?= RCon "Kanji" []) (eval "Setting.verticalNumbers")
    ]

completionTests :: TestTree
completionTests =
  testGroup
    "completion"
    [ testCase "root ADR 0614: setting is a completion in a row, and Setting after import Golem." $ do
        let row = "f :: Nat -> <"
        assertBool "setting" (("setting", IdeRequirement) `elem` emetCompletions Nothing "main.emet" row (BS.length (TE.encodeUtf8 row)))
        let imp = "import Golem."
        assertBool "Setting" (("Setting", IdeModule) `elem` emetCompletions Nothing "main.emet" imp (BS.length (TE.encodeUtf8 imp)))
    ]
