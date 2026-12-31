{- | The values that a function gives to Golem to act on: the places of the
nodes of the source, the nodes made anew from them, the files and the
commands.
-}
module HostValuesSpec (hostValuesTests) where

import Data.Int (Int64)
import Data.Map.Strict qualified as Map
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Golem.Doc.IR
import Golem.Emet.Gm
import Golem.Emet.Host (Handlers, Req (..), SourceProblem (..), fileHandlers, noHandlers)
import Golem.Eval.Functions hiding (ArgList)
import Golem.Eval.Value (Value (..))
import Golem.Syntax
import Golem.Syntax.Span (verbatimOrigins)
import Test.Tasty
import Test.Tasty.HUnit

hostValuesTests :: TestTree
hostValuesTests =
  testGroup
    "what a function gives to Golem to act on"
    [ testGroup
        "file::read (docs/adr/0161)"
        [ testCase "docs/adr/0161: a path that a function makes and [functions.requires] has not is E05104 at the call, not an empty text" $ do
            prog <- program (T.unlines ["import golem_host", "pub size :: String -> <GolemFile> String", "size name = file::read (\"data/\" ++ name)"])
            let size hs name = efCall (expression hs prog "size") [VString name] here
                files = fileHandlers (Map.singleton "data/a.txt" "あ")
            size files "a.txt" @?= Right (VString "あ")
            case size files "b.txt" of
              Left d -> do
                diagCode d @?= DiagnosticCode "E05104"
                diagSpan d @?= here
                assertBool "it names the file" ("data/b.txt" `T.isInfixOf` diagMessage d)
              Right v -> assertFailure ("a text for a file that is not there: " <> show v)
        ],
      testGroup
        "the files that a .emet reads, found in its source (docs/adr/0161)"
        [ testCase "docs/adr/0161: a path in a comment or in a text is not read, and one after spaces or in parentheses is" $ do
            let src =
                  T.unlines
                    [ "import golem_host",
                      "-- file::read \"comment.txt\"",
                      "pub f :: Nat -> <GolemFile> String",
                      "f _ = \"file::read \\\"text.txt\\\"\" ++ file::read  \"spaces.txt\" ++ file::read (\"parens.txt\") ++ file::read (\"half\" ++ \".txt\") ++ (file::read \"plain.txt\")"
                    ]
            prog <- program src
            [(p, range sp) | (ReqFile p, sp) <- embedProgramRequirements prog]
              @?= [(p, rangeOf ("\"" <> p <> "\"") src) | p <- ["spaces.txt", "parens.txt", "plain.txt"]],
          testCase "docs/adr/0161: E05108 is for a function that reads no file, not for one that makes the path" $ do
            let infos body = map diagCode . fst <$> load (T.unlines ["import golem_host", "pub f :: String -> <GolemFile> String", "f s = " <> body])
            made <- infos "file::read (\"data/\" ++ s)"
            made @?= []
            unused <- infos "s"
            unused @?= [DiagnosticCode "E05108"]
        ],
      testGroup
        "the names given to .gm (docs/adr/0162)"
        [ testCase "docs/adr/0162, root ADR 0610 I13: two functions of a kind with one name are E06106 at the later function" $ do
            let src = T.unlines ["@inline(\"dup\")", "pub one :: Nat -> Inlines", "one _ = []", "@inline(\"dup\")", "pub two :: Nat -> Inlines", "two _ = []"]
            (ds, _) <- load src
            [(diagCode d, range (diagSpan d), diagMessage d) | d <- ds] @?= [(DiagnosticCode "E06106", rangeOf "two" src, "同じ名前のインラインのコマンドを二度出しています: dup")],
          testCase "docs/adr/0162, root ADR 0610 I13: one name of two kinds is no error" $ do
            (ds, _) <-
              load $
                T.unlines
                  ( ["@inline(\"dup\")", "pub a :: Nat -> Inlines", "a _ = []", "@block(\"dup\")", "pub b :: Nat -> Blocks", "b _ = []"]
                      <> ["@filter(\"dup\")", "pub c :: Blocks -> Blocks", "c bs = bs", "@book(\"dup\")", "pub d :: List Blocks -> List Blocks", "d bs = bs"]
                  )
            ds @?= []
        ],
      testCase "an argument that calls the same file is evaluated before the call, and does not wait for it" $ do
        prog <- program (T.unlines ["import golem_host", "pub twice :: String -> String", "twice s = s ++ s"])
        let twice t = efCall (expression noHandlers prog "twice") [VString t] here
            inner = case twice "あ" of
              Right (VString t) -> t
              _ -> ""
        twice inner @?= Right (VString "ああああ"),
      testGroup
        "the place of a node (root ADR 0609)"
        [ testCase "root ADR 0609: inline::spanOf tells two texts of the same characters apart" $ do
            (_, ds) <- filtered noCommands warnTexts [paragraph 10 "同じ", paragraph 30 "同じ"]
            map (range . diagSpan) ds @?= [(10, 16), (30, 36)],
          testCase "root ADR 0609: block::spanOf gives the place of a block of any kind, and tells two of the same text apart" $ do
            let list = Block (at 50 70) Nothing Nothing (BulletList [ListItem Nothing [paragraph 52 "項"]])
            (_, ds) <- filtered noCommands warnBlocks [paragraph 10 "同じ", paragraph 30 "同じ", list]
            map (range . diagSpan) ds @?= [(10, 16), (30, 36), (50, 70)],
          testCase "root ADR 0609 I6: block::at puts the place on the block and keeps the label" $ do
            (bs, _) <- filtered noCommands (blockFilter ["swap [a, b] = [block::at (block::spanOf b) a, block::at (block::spanOf a) b]", "swap bs = bs"]) [labelled "l" (paragraph 10 "一"), paragraph 30 "二"]
            [(range (blockSpan b), blockLabel b) | b <- bs] @?= [((30, 33), Just "l"), ((10, 13), Nothing)],
          testCase "root ADR 0609 I6: block::at of a block that a filter made leaves a block as it is" $ do
            (bs, _) <- filtered noCommands (blockFilter ["swap [a] = [block::at (block::spanOf (Paragraph Nothing [Text \"新\"])) a]", "swap bs = bs"]) [labelled "l" (paragraph 10 "一")]
            [(range (blockSpan b), blockLabel b) | b <- bs] @?= [((10, 13), Just "l")],
          testCase "root ADR 0608 I9: a command that a filter calls is at the text given, not at the first of the same characters" $ do
            (bs, _) <- filtered echoPlace callEach [paragraph 10 "同じ", paragraph 30 "同じ"]
            [t | Block _ _ _ (Paragraph _ [Text _ t]) <- bs] @?= ["10", "30"],
          testCase "root ADR 0609: the functions of an inline and a block command take at and inherit" $ do
            prog <-
              program $
                T.unlines
                  [ "@inline",
                    "pub again :: Inlines -> Inlines",
                    "again xs = List.map (\\x -> inline::at (inline::spanOf x 0 1) (Text \"新\")) xs",
                    "@block",
                    "pub anew :: Blocks -> Blocks",
                    "anew bs = List.map (\\b -> block::inherit b (Paragraph Nothing [Text \"新\"])) bs"
                  ]
            let functions = namespace noHandlers prog
            case Map.lookup "again" (fnInline functions) of
              Just f -> ifCall f [] [[Text (at 10 16) "同じ"]] here @?= Right [Text (at 10 16) "新"]
              Nothing -> assertFailure "no inline command"
            case Map.lookup "anew" (fnBlock functions) of
              Just f -> (map (\b -> (range (blockSpan b), blockLabel b)) <$> bfCall f [] Nothing [labelled "l" (paragraph 10 "同じ")] here) @?= Right [((10, 16), Just "l")]
              Nothing -> assertFailure "no block command"
        ],
      testGroup
        "inherit (root ADR 0608)"
        [ testCase "root ADR 0608 I1: inherit of two paragraphs of the same text keeps the label of the one given" $ do
            (bs, _) <- filtered noCommands (blockFilter ["swap [a, b] = [block::inherit b (Paragraph Nothing [Text \"新\"])]", "swap bs = bs"]) [labelled "a" (paragraph 10 "同じ"), labelled "b" (paragraph 30 "同じ")]
            [(range (blockSpan b), blockLabel b) | b <- bs] @?= [((30, 36), Just "b")],
          testCase "root ADR 0608 I2: inherit from a node that a filter made gives no diagnostic" $ do
            (bs, ds) <- filtered noCommands (blockFilter ["swap [a] = [block::inherit (Paragraph Nothing [Text \"新\"]) (BulletList []), a]", "swap bs = bs"]) [paragraph 10 "一"]
            length bs @?= 2
            ds @?= [],
          testCase "root ADR 0608 I3: block::inherit of two kinds is G02353 at the old block, and the new block has no label of it" $ do
            (bs, ds) <- filtered noCommands (blockFilter ["swap [a] = [block::inherit a (QuoteBlock [Paragraph Nothing [Text \"新\"]])]", "swap bs = bs"]) [labelled "l" (paragraph 10 "一")]
            [(diagCode d, diagSeverity d, range (diagSpan d)) | d <- ds] @?= [(DiagnosticCode "G02353", Error, (10, 13))]
            map diagMessage ds @?= ["Block.inherit の二つのノードの構成子が違います: Paragraph と QuoteBlock"]
            map blockLabel bs @?= [Nothing],
          testCase "root ADR 0608 I3: inline::inherit of two kinds is G02353 at the old inline" $ do
            (_, ds) <- filtered noCommands (blockFilter ["swap [Paragraph s [x]] = [Paragraph s [inline::inherit x (Kenten Nothing [Text \"新\"])]]", "swap bs = bs"]) [paragraph 10 "一"]
            [(diagCode d, range (diagSpan d), diagMessage d) | d <- ds] @?= [(DiagnosticCode "G02353", (10, 13), "Inline.inherit の二つのノードの構成子が違います: Text と Kenten")]
        ],
      testGroup
        "the requirement command (root ADR 0608)"
        [ testCase (T.unpack ("root ADR 0608 I14: @" <> kind <> " with GolemCommand is E05110 at the requirement")) $ do
            let src = T.unlines ["-- 注釈", "import golem_host", "@" <> kind, "pub f :: " <> arguments <> "<GolemCommand> " <> result, "f _ = " <> body]
            (ds, _) <- load src
            [(diagCode d, range (diagSpan d)) | d <- ds] @?= [(DiagnosticCode "E05110", rangeOf "GolemCommand" src)]
        | (kind, arguments, result, body) <-
            [ ("inline", "String -> ", "Inlines", "[]"),
              ("block", "String -> ", "Blocks", "[]"),
              ("book", "List Blocks -> ", "List Blocks", "[]")
            ]
        ],
      testGroup
        "the requirement command where it is right (root ADR 0608)"
        [ testCase "root ADR 0608 I14: @filter and a function without a kind may have it" $ do
            (ds, _) <- load (T.unlines ["import golem_host", "pub f :: String -> <GolemCommand> Inlines", "f _ = []", "@filter", "pub g :: Blocks -> <GolemCommand> Blocks", "g bs = bs"])
            ds @?= [],
          testCase "root ADR 0608: a function without a kind that calls a command outside a filter is E05109 at the call" $ do
            prog <- program (T.unlines ["import golem_host", "pub f :: String -> <GolemCommand> Inlines", "f s = inline::call SpanOpaque s []"])
            case Map.lookup "f" (fnInline (namespace noHandlers prog)) of
              Just f -> either (map (\d -> (diagCode d, diagSpan d))) (const []) (ifCall f [VString "x"] [] here) @?= [(DiagnosticCode "E05109", here)]
              Nothing -> assertFailure "no inline command"
        ],
      testGroup
        "the limits and the places of what stops a filter"
        [ testCase "root ADR 0608: the steps of the commands are added to those of the filter, and stop it with E04100 at the filter" $ do
            (bs, _) <- filtered (costly 60000000) callEach [paragraph 10 "同じ"]
            length bs @?= 1
            ds <- stopped (costly 60000000) callEach [paragraph 10 "同じ", paragraph 30 "同じ"]
            [(diagCode d, spanStart (diagSpan d), map snd (diagRelated d)) | d <- ds] @?= [(DiagnosticCode "E04100", fst (rangeOf "pub f" callEach), ["呼び出しの元"])],
          testCase "root ADR 0609 I19: G02355 has the text of the source in its related place" $ do
            ds <- stopped noCommands (T.replace "x 0 2" "x 0 9" warnTexts) [paragraph 10 "同じ"]
            [(diagCode d, map (range . fst) (diagRelated d)) | d <- ds] @?= [(DiagnosticCode "G02355", [(10, 16)])],
          testCase "the diagnostics given before a call stops are reported with the one that stops it" $ do
            prog <-
              program $
                T.unlines
                  [ "import golem_host",
                    "pub f :: Nat -> <GolemInline> Inlines",
                    "f n = case inline::unknownEmojiShortcode \"絵\" of { [Text s] -> [Text (s ++ spin n)]; _ -> [] }",
                    "spin :: Nat -> String",
                    "spin n = spin (n + 1)"
                  ]
            case Map.lookup "f" (fnInline (namespace noHandlers prog)) of
              Just f -> do
                let (out, found, _) = runInlineWithBudget (Just 10000) f [VNat 1] [] here
                either (map diagCode) (const []) out @?= [DiagnosticCode "E04100"]
                map diagCode found @?= [DiagnosticCode "G02348"]
              Nothing -> assertFailure "no inline command"
        ],
      testGroup
        "the records of golem::types"
        [ testCase "a record is made and taken apart by the names of its fields" $ do
            let table = Block (at 10 40) Nothing Nothing (TableBlock (Table [AlignLeft] [] Nothing False Nothing [[Text (at 12 15) "頭"]] [[[Text (at 20 23) "一"]]] Nothing True))
            (bs, _) <-
              filtered
                noCommands
                (blockFilter ["swap [TableBlock (Table { aligns = a, header = h, rows = r })] = [TableBlock (Table { aligns = a, widths = [], caption = Just [Text \"題\"], nonumber = False, style = Nothing, header = h, rows = r })]", "swap bs = bs"])
                [table]
            [fmap (map plain) (tableCaption t) | Block _ _ _ (TableBlock t) <- bs] @?= [Just ["題"]]
        ],
      testGroup
        "the place of an error in a .emet (root ADR 0609)"
        [ testCase "root ADR 0609: an unknown name in the second line is an error at that name" $ do
            let src = T.unlines ["pub a :: Nat -> Nat", "a n = foo n"]
            (ds, _) <- load src
            [(diagCode d, spanStart (diagSpan d)) | d <- ds] @?= [(DiagnosticCode "emet/E02102", fst (rangeOf "foo" src))]
        ]
    ]
  where
    plain = \case
      Text _ t -> t
      _ -> ""

-- * The programs

-- | The file of the functions, and the file of the source.
functionsFile, sourceFile :: FileId
functionsFile = FileId 9
sourceFile = FileId 1

-- | The call in the source.
here :: SrcSpan
here = at 200 210

at :: Int -> Int -> SrcSpan
at = mkSpan sourceFile

range :: SrcSpan -> (Int, Int)
range sp = (spanStart sp, spanEnd sp)

-- | The bytes of the first occurrence of a piece of a text.
rangeOf :: Text -> Text -> (Int, Int)
rangeOf piece src = (start, start + T.length piece)
  where
    start = T.length (T.concat (map wide (T.unpack (fst (T.breakOn piece src)))))
    -- as many characters as the character has bytes in UTF-8
    wide c = if c < '\x80' then "x" else "xxx"

load :: Text -> IO ([Diagnostic], Maybe EmbedProgram)
load src = loadEmbedProgram source ["f.emet"]
  where
    source path = pure (if path == "f.emet" then Right (functionsFile, TE.encodeUtf8 src) else Left MissingFile)

program :: Text -> IO EmbedProgram
program src =
  load src >>= \case
    (_, Just prog) -> pure prog
    (ds, Nothing) -> assertFailure (show [(diagCode d, diagMessage d) | d <- ds])

namespace :: Handlers -> EmbedProgram -> FunctionNamespace
namespace hs prog = Map.findWithDefault (error "no f.emet") "f.emet" (embedFunctionNamespaces hs prog)

expression :: Handlers -> EmbedProgram -> Text -> ExprFunction
expression hs prog name = Map.findWithDefault (error "no function") name (fnExpr (namespace hs prog))

-- | What the filter f gives for the blocks of the source.
filtered :: CommandHandler -> Text -> [Block] -> IO ([Block], [Diagnostic])
filtered commands src bs =
  runFilter commands src bs >>= either (\ds -> assertFailure (show [(diagCode d, diagMessage d) | d <- ds])) pure

-- | The errors of the filter f, which it stops with.
stopped :: CommandHandler -> Text -> [Block] -> IO [Diagnostic]
stopped commands src bs = runFilter commands src bs >>= either pure (\_ -> assertFailure "the filter is not stopped")

runFilter :: CommandHandler -> Text -> [Block] -> IO (Either [Diagnostic] ([Block], [Diagnostic]))
runFilter commands src bs = do
  prog <- program src
  case embedFilterOf noHandlers prog "f.emet" "f" of
    Nothing -> assertFailure "no filter"
    Just run -> pure ((\(doc, ds, _) -> (docBlocks doc, ds)) <$> run Nothing 1000 commands (Document sourceFile bs))

-- | A filter whose function @swap@ gives the blocks.
blockFilter :: [Text] -> Text
blockFilter equations = T.unlines (["@filter", "pub f :: Blocks -> Blocks", "f bs = swap bs", "swap :: Blocks -> Blocks"] <> equations)

-- | A warning at each text of the paragraphs.
warnTexts :: Text
warnTexts = blockFilter ["swap bs = List.map warn bs", "warn :: Block -> Block", "warn (Paragraph s [x]) = Paragraph s (inline::unknownEmojiShortcodeAt (inline::spanOf x 0 2) \"絵\")", "warn b = b"]

-- | A warning at each block, in a paragraph.
warnBlocks :: Text
warnBlocks = blockFilter ["swap bs = List.map (\\b -> Paragraph Nothing (inline::unknownEmojiShortcodeAt (block::spanOf b) \"絵\")) bs"]

-- | A command at the text of each paragraph.
callEach :: Text
callEach =
  T.unlines
    [ "import golem_host",
      "@filter",
      "pub f :: Blocks -> <GolemCommand> Blocks",
      "f bs = List.map one bs",
      "one :: Block -> <GolemCommand> Block",
      "one (Paragraph s [x]) = Paragraph s (inline::call (inline::spanOf x 0 2) \"place\" [])",
      "one b = b"
    ]

noCommands :: CommandHandler
noCommands = commandHandler (const [])

-- | A command whose text is where it is.
echoPlace :: CommandHandler
echoPlace = commandHandler (\sp -> [Text sp (T.pack (show (spanStart sp)))])

-- | A command without a text that takes so many steps.
costly :: Int64 -> CommandHandler
costly = commandHandlerOf (const [])

commandHandler :: (SrcSpan -> [Inline]) -> CommandHandler
commandHandler out = commandHandlerOf out 1

commandHandlerOf :: (SrcSpan -> [Inline]) -> Int64 -> CommandHandler
commandHandlerOf out steps = handler
  where
    handler = CommandHandler mempty mempty mempty (\_ sp _ _ -> CommandCall (out sp) [] steps handler)

paragraph :: Int -> Text -> Block
paragraph start t = Block sp Nothing Nothing (Paragraph Nothing [Text sp t])
  where
    -- three bytes for each character of the tests
    sp = verbatimOrigins (at start (start + 3 * T.length t)) t

labelled :: Text -> Block -> Block
labelled l b = b {blockLabel = Just l}
