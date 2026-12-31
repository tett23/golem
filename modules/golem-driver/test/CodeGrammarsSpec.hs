{- | [code.grammars] of style.toml (root ADR 0873): the files of the grammars
of colours that a project adds, their errors, and the languages they give to
the code blocks.
-}
module CodeGrammarsSpec (codeGrammarTests) where

import Control.Monad (forM_)
import Data.ByteString qualified as BS
import Data.List (sort)
import Data.Map.Strict qualified as Map
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Golem.Driver
import Golem.Driver.Version (golemVersion)
import Golem.Project (ProjectFailure (..))
import Golem.Project.Files (memoryFiles)
import Golem.Syntax
import Golem.TestSupport.Manifest (TestManifest (..), manifestToml, testManifest)
import Test.Tasty
import Test.Tasty.HUnit

codeGrammarTests :: TestTree
codeGrammarTests =
  testGroup
    "[code.grammars] (root ADR 0873)"
    [ testCase "I5: an added language has no G04109, in any case of letters" $
        forM_ ["nim", "Nim", "NIM"] $ \name ->
          found (book ["nim = \"g/nim.hpeg\""] (block name "if x") [("g/nim.hpeg", nim)]) >>= (@?= []),
      testCase "I4: a file that is not there is G03448 at its value" $
        found (book ["nim = \"g/nim.hpeg\""] "本文。\n" [])
          >>= (@?= [("G03448", Error, "style.toml", 5, 7, "[code.grammars] のファイルがありません: g/nim.hpeg")]),
      testCase "I4: a path out of the root is G03003 at its value" $
        found (book ["nim = \"../nim.hpeg\""] "本文。\n" [])
          >>= (@?= [("G03003", Error, "style.toml", 5, 7, "プロジェクトルートの外を指しています: ../nim.hpeg (code.grammars.nim)")]),
      testCase "I4: a name written twice in two cases of letters is G03445 at its key" $
        found (book ["Nim = \"g/nim.hpeg\"", "nim = \"g/nim.hpeg\""] "本文。\n" [("g/nim.hpeg", nim)])
          >>= (@?= [("G03445", Error, "style.toml", 6, 1, "[code.grammars] に、同じ言語が二つあります: Nim と nim (code.grammars.nim)")]),
      testCase "I4: text and plain are G03445 at the key" $
        forM_ ["text", "Plain"] $ \name ->
          found (book [name <> " = \"g/nim.hpeg\""] "本文。\n" [("g/nim.hpeg", nim)])
            >>= (@?= [("G03445", Error, "style.toml", 5, 1, "[code.grammars] に、色なしで組む言語は書けません: " <> name <> " (code.grammars." <> name <> ")")]),
      testCase "I4: a language of golem is one warning, G03446, at its key" $
        found (book ["rust = \"g/nim.hpeg\""] (block "rust" "fn") [("g/nim.hpeg", nim)])
          >>= (@?= [("G03446", Warning, "style.toml", 5, 1, "言語 rust の色分けは golem にあるので、[code.grammars] の行は要りません")]),
      testCase "I4: an error of a grammar that the book does not use is G03447 in its file" $ do
        let of' rules = found (book ["nim = \"g/nim.hpeg\""] "本文。\n" [("g/nim.hpeg", grammar rules)])
            at line column message = [("G03447", Error, "g/nim.hpeg", line, column, message <> otherVersion)]
        of' ["Toks <- 'a' { () }"] >>= (@?= at 3 14 "色分けの文法に、アクションと %{ … }% は書けません")
        of' ["%nomemo Toks", "Toks <- 'a'"] >>= (@?= at 3 1 "色分けの文法に、%nomemo は書けません")
        of' ["%import other.hpeg", "Toks <- 'a'"] >>= (@?= at 3 1 "色分けの文法に取り込めるのは Kinds.hpeg だけです: other.hpeg")
        forM_ [["Toks <- ('a'?)*"], ["Toks <- &{ f x } 'a'"]] $ \rules -> do
          ds <- of' rules
          [(c, s, p, l) | (c, s, p, l, _, _) <- ds] @?= [("G03447", Error, "g/nim.hpeg", 3)]
          assertBool "root ADR 0887 I5: the version and what to do" (all (\(_, _, _, _, _, m) -> otherVersion `T.isSuffixOf` m) ds),
      testCase "I4: an error of a file that two names share is told of once" $ do
        ds <- found (book ["nim = \"g/nim.hpeg\"", "nims = \"g/nim.hpeg\""] "本文。\n" [("g/nim.hpeg", grammar ["Toks <- Nowhere"])])
        [(c, p, l) | (c, _, p, l, _, _) <- ds] @?= [("G03447", "g/nim.hpeg", 3)],
      testCase "I4: a grammar that is not UTF-8 is G01001 in its file" $ do
        ds <- found (Map.insert "g/nim.hpeg" "\xff" (book ["nim = \"g/nim.hpeg\""] "本文。\n" []))
        [(c, p) | (c, _, p, _, _, _) <- ds] @?= [("G01001", "g/nim.hpeg")],
      testCase "I1, I4: code that its grammar does not read to its end is one warning for each block, G04110, at the language" $ do
        let source = block "one" "a" <> "\n" <> block "one" "x\nab" <> "\n" <> block "One" "ab"
        found (book ["one = \"g/one.hpeg\""] source [("g/one.hpeg", grammar ["Toks <- 'x\\n' / Kw<.>"])])
          >>= ( @?=
                  [ ("G04110", Warning, "a.gm", 5, 4, unread "one" 2 1),
                    ("G04110", Warning, "a.gm", 10, 4, unread "One" 1 2)
                  ]
              )
        -- as G04109: not in a book without colours, nor of the code in Markdown
        found (Map.insert "style.toml" (TE.encodeUtf8 "[code.grammars]\none = \"g/one.hpeg\"\n") (book [] source [("g/one.hpeg", grammar ["Toks <- Kw<.>"])]))
          >>= (@?= [])
        found (book ["one = \"g/one.hpeg\""] (block "markdown" "~~~one\nab\n~~~") [("g/one.hpeg", grammar ["Toks <- Kw<.>"])])
          >>= (@?= []),
      testCase "G04109: a name one slip from an added one, and what to do about a name that is near none" $ do
        let messages name = map (\(_, _, _, _, _, m) -> m) <$> found (book ["nim = \"g/nim.hpeg\""] (block name "x") [("g/nim.hpeg", nim)])
        messages "nimm" >>= (@?= ["言語 nimm の色分けはありません。コードを色なしで組みます。nim の書き誤りではありませんか"])
        messages "solidity" >>= (@?= ["言語 solidity の色分けはありません。コードを色なしで組みます。文法のファイルを style.toml の [code.grammars] に書くと、色が付きます"]),
      testCase "the files of the grammars are watched, one that is not there too" $ do
        r <- evaluated (book ["nim = \"g/./nim.hpeg\""] "本文。\n" [("g/nim.hpeg", nim)])
        either (const []) (filter (== "g/nim.hpeg") . foldr (:) [] . evTableFiles) r @?= ["g/nim.hpeg"]
        missing <- evaluated (book ["nim = \"g/nim.hpeg\""] "本文。\n" [])
        assertBool "in the sources" (either (elem "g/nim.hpeg" . map siPath . Map.elems . pfSources) (const False) missing)
    ]
  where
    -- root ADR 0887 I5
    otherVersion = "。この文法は golem " <> golemVersion <> " で読めません。golem と一緒に配られた文法なら、同じ版のものに替えてください"
    nim = grammar ["Toks <- (Kw<'if'> / Pl<.>)*"]
    grammar rules = T.unlines (["%module Nim", "%import Kinds.hpeg"] <> rules)
    block name code = "```" <> name <> "\n" <> code <> "\n```\n"
    unread name line column = "コードを言語 " <> name <> " の文法で最後まで読めないので、色なしで組みます（コードの " <> T.pack (show (line :: Int)) <> " 行 " <> T.pack (show (column :: Int)) <> " 桁）"

-- | A book with colours, whose line 5 of style.toml is the first of [code.grammars].
book :: [Text] -> Text -> [(FilePath, Text)] -> Map.Map FilePath BS.ByteString
book grammars source files =
  Map.fromList
    [ (p, TE.encodeUtf8 t)
    | (p, t) <-
        [ ("manifest.toml", manifestToml testManifest {tmTargets = ["text"], tmChapters = ["a.gm"]}),
          ("style.toml", T.unlines (["[color]", "swatches = { kw = { cmyk = [100, 50, 0, 0] } }", "[code]", "[code.grammars]"] <> grammars <> ["[code.colors]", "keyword = \"kw\""])),
          ("a.gm", source)
        ]
          <> files
    ]

evaluated :: Map.Map FilePath BS.ByteString -> IO (Either ProjectFailure Evaluated)
evaluated files = evaluateProjectWith (memoryFiles files) Map.empty Dev "."

-- | The diagnostics but the notices, with the file, the line and the column of each.
found :: Map.Map FilePath BS.ByteString -> IO [(Text, Severity, FilePath, Int, Int, Text)]
found files = do
  r <- evaluated files
  let (ds, sources) = either (\f -> (pfDiagnostics f, pfSources f)) (\e -> (evDiagnostics e, withEvaluatedSources e (Map.insert (evStyleFile e) (SourceInfo "style.toml" (mkLineIndex (evStyleText e))) (sourceInfos (evProject e))))) r
  pure . sort $
    [ (c, diagSeverity d, siPath info, line + 1, column + 1, diagMessage d)
    | d <- ds,
      diagSeverity d `elem` [Error, Warning],
      let DiagnosticCode c = diagCode d,
      Just info <- [Map.lookup (spanFile (diagSpan d)) sources],
      let LineCol line column = offsetToLineCol (siLines info) (spanStart (diagSpan d))
    ]
