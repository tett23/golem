{- | The builtins of root ADR 0608 called directly: Block.inherit and
Inline.inherit (I1, I2, I3), Symbol.name (I5), and the requirement command
of Inline.call in the types (I13, I14).
-}
module InheritSpec (inheritTests) where

import Data.Text (Text)
import Data.Text qualified as T
import Golem.Doc.IR qualified as D
import Golem.Doc.Validate (inlineSpan)
import Golem.Emet
import Golem.Emet.IR qualified as IR
import Golem.Eval.Value (Value (..))
import Golem.Syntax
import Golem.Syntax.Span (verbatimOrigins)
import Support (callSpan, codes, load, loadMany)
import Test.Tasty
import Test.Tasty.HUnit

inheritSrc :: Text
inheritSrc =
  T.unlines
    [ "import Golem.Inline",
      "import Golem.Block",
      "toParagraph :: Block.Block -> Block.Block",
      "toParagraph old = Block.inherit old (Block.Paragraph Nothing [Inline.Text \"new\"])",
      "toHeading :: Block.Block -> Block.Block",
      "toHeading old = Block.inherit old (Block.Heading 1 (Block.HeadingAttrs Nothing Nothing False False) [Inline.Text \"new\"])",
      "madeToHeading :: Block.Block",
      "madeToHeading = toHeading (Block.Paragraph Nothing [])",
      "madeToParagraph :: Block.Block",
      "madeToParagraph = toParagraph (Block.Paragraph Nothing [])",
      "toNote :: Inline.Inline -> Inline.Inline",
      "toNote old = Inline.inherit old (Inline.Note [Block.Paragraph Nothing [Inline.Text \"new\"]])",
      "toText :: Inline.Inline -> Inline.Inline",
      "toText old = Inline.inherit old (Inline.Text \"abcde\")",
      "toOtherText :: Inline.Inline -> Inline.Inline",
      "toOtherText old = Inline.inherit old (Inline.Text \"xy\")",
      "toTable :: Block.Block -> Block.Block",
      "toTable old = Block.inherit old (Block.TableBlock (Block.Table [Block.AlignDefault, Block.AlignDefault] [] Nothing False Nothing [[], []] [[[], []]]))",
      "symbolName :: Symbol -> String",
      "symbolName s = Symbol.name s"
    ]

-- | Calls a function of inheritSrc with nodes that came in, as a filter gives them: the value, the warnings and what came in.
callNodes :: Text -> [IR.Enc Result] -> IO (Either Diagnostic Result, [Diagnostic], IR.Carried)
callNodes f nodes = do
  let (args, carried) = IR.runEnc (sequence nodes)
      hs = noHandlers {handleNode = IR.hiddenSpan carried}
  case loadMany [("main.emet", inheritSrc)] of
    (_, Just p) ->
      let (r, _, ws) = callFunctionWarned stepLimit hs p callSpan "main.emet" f (map one args)
       in pure (r, ws, carried)
    (ds, Nothing) -> assertFailure (show ds) >> fail "unreachable"
  where
    one = \case
      RList [x] -> x
      x -> x

-- | A paragraph of the source at bytes 30 to 40, with a label and a language.
paragraph :: D.Block
paragraph = D.Block (mkSpan (FileId 1) 30 40) (Just "sec") (Just "ja") (D.Paragraph Nothing [D.Text (mkSpan (FileId 1) 31 36) "abcde"])

-- | A heading of the source at bytes 0 to 12, with a label.
heading :: D.Block
heading = D.Block (mkSpan (FileId 1) 0 12) (Just "h1") Nothing (D.Heading 1 D.noHeadingAttrs [D.Text (mkSpan (FileId 1) 2 12) "title"])

-- | A note of the source at bytes 50 to 60, its number 3 and its label.
note :: D.Inline
note = D.Note (mkSpan (FileId 1) 50 60) 3 (Just "n1") [D.Block (mkSpan (FileId 1) 51 59) Nothing Nothing (D.Paragraph Nothing [D.Text (mkSpan (FileId 1) 51 59) "body"])]

-- | The blocks a filter gives back, read back.
blocksBack :: IR.Carried -> Result -> Either Text [D.Block]
blocksBack carried r = IR.decodeFilterBlocks carried (mkSpan (FileId 1) 0 0) (mkSpan (FileId 9) 0 0) (RList [r])

inlinesBack :: IR.Carried -> Result -> Either Text [D.Inline]
inlinesBack carried r = IR.decodeInlines carried callSpan (RList [r])

inheritTests :: TestTree
inheritTests =
  testGroup
    "inherit, Symbol.name and the requirement command (root ADR 0608)"
    [ testCase "root ADR 0608 I1: a paragraph of the source keeps its range, label and language in a new paragraph" $ do
        (r, ws, carried) <- callNodes "toParagraph" [IR.encodeBlocks [paragraph]]
        ws @?= []
        case r >>= first' . blocksBack carried of
          Right [D.Block sp lbl lang (D.Paragraph Nothing [D.Text _ "new"])] -> (plainSpan sp, lbl, lang) @?= (mkSpan (FileId 1) 30 40, Just "sec", Just "ja")
          other -> assertFailure (show other),
      testCase "root ADR 0608 I1: a heading of the source keeps its range and label in a new heading" $ do
        (r, ws, carried) <- callNodes "toHeading" [IR.encodeBlocks [heading]]
        ws @?= []
        case r >>= first' . blocksBack carried of
          Right [D.Block sp lbl _ (D.Heading 1 _ [D.Text _ "new"])] -> (plainSpan sp, lbl) @?= (mkSpan (FileId 1) 0 12, Just "h1")
          other -> assertFailure (show other),
      testCase "root ADR 0608 I1: a note of the source keeps its range, number and label in a new note" $ do
        (r, ws, carried) <- callNodes "toNote" [IR.encodeInlines [note]]
        ws @?= []
        case r >>= first' . inlinesBack carried of
          Right [D.Note sp n lbl [D.Block _ _ _ (D.Paragraph Nothing [D.Text _ "new"])]] -> (plainSpan sp, n, lbl) @?= (mkSpan (FileId 1) 50 60, 3, Just "n1")
          other -> assertFailure (show other),
      testCase "root ADR 0608 I1: a text of the same string keeps the table of its origins" $ do
        let five = D.Text (verbatimOrigins (mkSpan (FileId 1) 10 15) "abcde") "abcde"
        (r, ws, carried) <- callNodes "toText" [IR.encodeInlines [five]]
        ws @?= []
        case r >>= first' . inlinesBack carried of
          Right [D.Text sp "abcde"] -> (plainSpan sp, spanOrigins sp) @?= (mkSpan (FileId 1) 10 15, spanOrigins (inlineSpan five))
          other -> assertFailure (show other),
      testCase "root ADR 0608 I1: a text of another string is at the whole range of the old one" $ do
        let five = D.Text (verbatimOrigins (mkSpan (FileId 1) 10 15) "abcde") "abcde"
        (r, ws, carried) <- callNodes "toOtherText" [IR.encodeInlines [five]]
        ws @?= []
        case r >>= first' . inlinesBack carried of
          Right [D.Text sp "xy"] -> plainSpan sp @?= mkSpan (FileId 1) 10 15
          other -> assertFailure (show other),
      testCase "root ADR 0695 I1: a table rebuilt with Block.inherit keeps the rule row and the table style of the input table" $ do
        let old = D.Block (mkSpan (FileId 1) 0 10) Nothing Nothing (D.TableBlock (D.plainTable [D.AlignDefault] [[]] [[[]]]) {D.tableStyleName = Just "grid", D.tableRuleRow = True})
        (r, ws, carried) <- callNodes "toTable" [IR.encodeBlocks [old]]
        ws @?= []
        case r >>= first' . blocksBack carried of
          Right [D.Block sp _ _ (D.TableBlock t)] -> (plainSpan sp, length (D.tableAligns t), D.tableStyleName t, D.tableRuleRow t) @?= (mkSpan (FileId 1) 0 10, 2, Just "grid", True)
          other -> assertFailure (show other),
      testCase "root ADR 0608 I2: a paragraph a filter made as old gives the heading as it is, without a diagnostic" $ do
        (r, ws, _) <- callNodes "madeToHeading" []
        ws @?= []
        case r of
          Right (RCon "Heading" (_ : _ : RList [RCon "Text" (RPrim (VString "new") : _)] : rest)) -> [c | RCon c _ <- rest, c == "$in"] @?= []
          other -> assertFailure (show other),
      testCase "root ADR 0608 I2: a made paragraph as old gives the new paragraph as it is" $ do
        (r, ws, _) <- callNodes "madeToParagraph" []
        ws @?= []
        case r of
          Right (RCon "Paragraph" (_ : RList [RCon "Text" (RPrim (VString "new") : _)] : rest)) -> [c | RCon c _ <- rest, c == "$in"] @?= []
          other -> assertFailure (show other),
      testCase "root ADR 0608 I2: a paragraph whose range was borrowed is no node of the source" $ do
        let borrowed = paragraph {D.blockSpan = (mkSpan (FileId 1) 30 40) {spanMade = Borrowed (mkSpan (FileId 9) 1 2)}}
        (r, ws, _) <- callNodes "toHeading" [IR.encodeBlocks [borrowed]]
        ws @?= []
        case r of
          Right (RCon "Heading" fs) -> [c | RCon c _ <- fs, c == "$in"] @?= []
          other -> assertFailure (show other),
      testCase "root ADR 0608 I3: a paragraph of the source as old of a heading is one G02353 at the paragraph" $ do
        (r, ws, _) <- callNodes "toHeading" [IR.encodeBlocks [paragraph]]
        map (\d -> (diagCode d, diagSeverity d, diagSpan d)) ws @?= [(DiagnosticCode "G02353", Error, mkSpan (FileId 1) 30 40)]
        case r of
          Right (RCon "Heading" fs) -> [c | RCon c _ <- fs, c == "$in"] @?= []
          other -> assertFailure (show other),
      testCase "root ADR 0608 I3: a note of the source as old of a text is one G02353 at the note" $ do
        (r, ws, _) <- callNodes "toText" [IR.encodeInlines [note]]
        map (\d -> (diagCode d, diagSpan d)) ws @?= [(DiagnosticCode "G02353", mkSpan (FileId 1) 50 60)]
        case r of
          Right (RCon "Text" (RPrim (VString "abcde") : rest)) -> [c | RCon c _ <- rest, c == "$in"] @?= []
          other -> assertFailure (show other),
      testCase "root ADR 0608 I5: Symbol.name of code and emphasis is \"code\" and \"emphasis\"" $
        case loadMany [("main.emet", inheritSrc)] of
          (_, Just p) ->
            mapM_
              ( \n -> do
                  let (r, _, _) = callFunctionWarned stepLimit noHandlers p callSpan "main.emet" "symbolName" [RPrim (VSymbol n)]
                  r @?= Right (RPrim (VString n))
              )
              ["code", "emphasis"]
          (ds, Nothing) -> assertFailure (show ds),
      testCase "root ADR 0608 I13: a function that uses Inline.call without command in its signature is one E05101" $
        filter (`elem` ["E05101", "E05110"]) (codes "import Golem.Inline\nf :: Inline.Span -> Inlines\nf sp = Inline.call sp \"number-text\" [Inline.Word \"6\"]\n") @?= ["E05101"],
      testCase "root ADR 0608 I13: a function that uses Inline.call with command in its signature checks" $
        codes "import Golem.Inline\nf :: Inline.Span -> <command> Inlines\nf sp = Inline.call sp \"number-text\" [Inline.Word \"6\", Inline.Keyword \"style\" \"kanji\"]\n" @?= [],
      testCase "root ADR 0608 I13: a function that calls one that uses Inline.call has command in its type" $
        filter (== "E05101") (codes "import Golem.Inline\nf :: Inline.Span -> <command> Inlines\nf sp = Inline.call sp \"x\" []\ng :: Inline.Span -> Inlines\ng sp = f sp\n") @?= ["E05101"],
      testCase "root ADR 0608 I14: pub inline, pub block and pub fn with command are one E05110 each, at the requirement" $ do
        let check src = do
              let ds = [d | d <- fst (load src), diagCode d == DiagnosticCode "E05110"]
                  at = T.length (fst (T.breakOn "command" src))
              map (\d -> (diagSeverity d, spanStart (diagSpan d), spanEnd (diagSpan d))) ds @?= [(Error, at, at + 7)]
        check "import Golem.Inline\npub inline f :: String -> <command> Inlines\nf s = Inline.text s\n"
        check "import Golem.Inline\nimport Golem.Block\npub block g :: String -> <command> Blocks\ng s = Block.paragraph (Inline.text s)\n"
        check "pub fn h :: Nat -> <command> Nat\nh n = n\n"
        check "import Golem.Inline\npub inline \"k\" k :: <command> Inlines\nk = Inline.text \"x\"\n",
      testCase "root ADR 0608 I14: pub filter and a function of no kind with command are no E05110" $ do
        filter (== "E05110") (codes "import Golem.Block\npub filter \"f\" f :: Blocks -> <command> Blocks\nf bs = bs\n") @?= []
        filter (== "E05110") (codes "import Golem.Inline\ng :: String -> <command> Inlines\ng s = Inline.text s\n") @?= []
    ]
  where
    first' = either (Left . diagnostic "decode" Error (mkSpan (FileId 0) 0 0)) Right
