-- | The grammars of data that a project adds (root ADR 0873).
module DataSpec (tests) where

import Control.Monad (forM_)
import Data.Either (fromRight, isLeft)
import Data.Text (Text)
import Data.Text qualified as T
import Golem.Highlight
import Test.Tasty (TestTree, testGroup)
import Test.Tasty.HUnit (assertBool, assertEqual, assertFailure, testCase, (@?=))

tests :: TestTree
tests =
  testGroup
    "root ADR 0873: the grammars of data"
    [ testCase "I5: a name of an added grammar has its colours, in any case of letters" $ do
        languages <- added "nim" (grammar ["Toks <- (Kw<'if'> / Pl<.>)*"])
        forM_ ["nim", "Nim", "NIM"] $ \name ->
          colours languages name "if x" @?= Right [[Token (Just Keyword) "if", Token Nothing " x"]],
      testCase "I4: a name golem has keeps the grammar of golem" $ do
        languages <- added "Rust" (grammar ["Toks <- Er<.*>"])
        colours languages "rust" "fn" @?= colours builtIn "rust" "fn",
      testCase "I1: text outside the templates has no kind, and the outermost template gives the kind" $ do
        languages <- added "x" (grammar ["Toks <- (A / B / .)*", "A <- St<'<' Kw<'a'> '>'>", "B <- Pl<'(' Kw<'b'> ')'>"])
        colours languages "x" "a<a>(b)" @?= Right [[Token Nothing "a", Token (Just String') "<a>", Token Nothing "(b)"]],
      testCase "I1: every template has its kind" $ do
        languages <- added "x" (grammar ["Toks <- " <> T.intercalate " " [t <> "<'" <> t <> "'>" | (t, _) <- templates]])
        colours languages "x" (foldMap fst templates) @?= Right [[Token kind t | (t, kind) <- templates]],
      testCase "I1: %syntax, %token and %inline change no colour" $ do
        languages <- added "x" "%module X\n%import Kinds.hpeg\n%syntax\n%token A\n%inline B\nToks <- A B\nA <- Kw<'a'>\nB <- St<'b'>\n"
        colours languages "x" "ab" @?= Right [[Token (Just Keyword) "a", Token (Just String') "b"]],
      testCase "I1: the lines of the code, one of them empty" $ do
        languages <- added "x" (grammar ["Toks <- Co<.*>"])
        colours languages "x" "" @?= Right [[]]
        colours languages "x" "\n\n" @?= Right [[], [], []]
        colours languages "x" "a\n\nb" @?= Right [[Token (Just Comment) "a"], [], [Token (Just Comment) "b"]],
      testCase "I1: a grammar that does not read the code to its end tells where it stopped" $ do
        languages <- added "x" (grammar ["Toks <- Kw<'a'>? '\\n'? 'b'?"])
        colours languages "x" "a\nbc" @?= Left (Unread 2 2)
        colours languages "x" "zz" @?= Left (Unread 1 1),
      testCase "I1: in Markdown, code that is not read has no colours, and the rest has its own" $ do
        languages <- added "one" (grammar ["Toks <- Kw<.>"])
        let blockOf name body = [Token Nothing body] `elem` fromRight [] (colours languages "markdown" ("```" <> name <> "\n" <> body <> "\n```\n"))
        assertBool "two characters" (blockOf "one" "ab")
        either (const []) (filter (== [Token (Just Keyword) "a"])) (colours languages "markdown" "```one\na\n```\n") @?= [],
      testCase "I1: Markdown gives the code of an added language its colours" $ do
        languages <- added "one" (grammar ["Toks <- (Kw<'a'> / Pl<.>)*"])
        assertBool "a keyword" ([Token (Just Keyword) "a"] `elem` fromRight [] (colours languages "markdown" "```one\na\n```\n")),
      testGroup
        "I4: what a grammar of data cannot have is an error at its line and column"
        [ errorOf "a repetition of what may be empty" ["Toks <- ('a'?)*"] 3 $ \case Rejected m -> "empty" `T.isInfixOf` m; _ -> False,
          errorOf "a rule with parameters in left recursion" ["Toks <- A(1)", "A(n :: Int) :: ()", "A <- A(n) 'a' / 'b'"] 5 $ \case Rejected m -> "left" `T.isInfixOf` m; _ -> False,
          errorOf "an action" ["Toks <- 'a' { () }"] 3 (== HaskellCode),
          errorOf "a block of Haskell" ["%{", "import Data.Char", "}%", "Toks <- 'a'"] 4 (== HaskellCode),
          errorOf "a predicate that is no comparison of integers" ["Toks <- &{ isGood } 'a'"] 3 $ \case Rejected m -> "isGood" `T.isInfixOf` m; _ -> False,
          errorOf "an argument that is no integer" ["Toks <- A(size x)", "A(n :: Int) :: ()", "A <- &{ n == 1 } 'a'"] 3 $ \case Rejected m -> "size x" `T.isInfixOf` m; _ -> False,
          errorOf "%nomemo" ["%nomemo A", "Toks <- A", "A <- 'a'"] 3 (== NotMemoised "%nomemo"),
          errorOf "%nomemo-repeat" ["%nomemo-repeat Toks 1", "Toks <- 'a'*"] 3 (== NotMemoised "%nomemo-repeat"),
          errorOf "an import of another file" ["%import other/Lex.hpeg", "Toks <- 'a'"] 3 (== OtherImport "other/Lex.hpeg"),
          errorOf "a rule that takes the name of a template" ["Toks <- Kw", "Kw <- 'a'"] 4 (== TemplateName "Kw"),
          errorOf "a rule that is not there" ["Toks <- 'a'", "  Nowhere"] 4 $ \case Rejected m -> "Nowhere" `T.isInfixOf` m; _ -> False,
          errorOf "a syntax error" ["Toks <- ("] 4 $ \case Rejected _ -> True; _ -> False
        ],
      testCase "I4: every error of a grammar is told of, in the order of the text" $
        case addGrammar "x" (grammar ["%nomemo A", "Toks <- A { x }", "A <- 'a' { y }"]) builtIn of
          Left es -> map geLine es @?= [3, 4, 5]
          Right _ -> assertFailure "no error",
      testCase "I4: a grammar needs %module" $
        assertBool "an error" (isLeft (addGrammar "x" "Toks <- 'a'\n" builtIn)),
      testCase "names: those golem has and those added, in lower case" $ do
        languages <- added "Nim" (grammar ["Toks <- .*"])
        assertBool "nim and rust" (all (`elem` languageNames languages) ["nim", "rust", "ini"])
        assertBool "no nim" ("nim" `notElem` languageNames builtIn)
    ]
  where
    grammar rules = T.unlines (["%module X", "%import Kinds.hpeg"] <> rules)
    added name source = either (assertFailure . show) pure (addGrammar name source builtIn)
    errorOf name rules line problem = testCase name $
      case addGrammar "x" (grammar rules) builtIn of
        Left (e : _) -> do
          assertEqual (show e) line (geLine e)
          assertBool (show e) (problem (geProblem e))
        _ -> assertFailure "no error"
    templates :: [(Text, Maybe TokenKind)]
    templates =
      ("Pl", Nothing)
        : zip
          (T.words "Kw Dt Dv Bn Fl Ch St Co Ot Al Fu Re Er Cn Sc Vs Ss Im Do An Cv Va Cf Op Bu Ex Pp At In Wa")
          (map Just tokenKinds)

-- | The tokens of a code by the name of its language.
colours :: Languages -> Text -> Text -> Either Unread [[Token]]
colours languages name code = maybe (Left (Unread 0 0)) (\language -> tokenize languages language code) (languageOf languages name)
