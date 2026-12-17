{- | The book filters of .emet (root ADR 0610): the kind pub book, its
type, its names, the reserved word book, the limit of its steps, the
checks of its output, and the bound of the expanded size of what it
returns (root ADR 0612).
-}
module BookSpec (bookTests) where

import Control.Monad (void)
import Data.Int (Int64)
import Data.Text (Text)
import Data.Text qualified as T
import Golem.Doc.IR qualified as D
import Golem.Emet
import Golem.Emet.Gm (bookFilterOf, filterFuel)
import Golem.Syntax
import SpreadSpec (lengthsFor, paragraph, paragraphBase, sharedList)
import Support (codes, loadMany, stepsOf)
import Test.Tasty
import Test.Tasty.HUnit

-- | The program of main.emet; fails the test when it does not load.
program :: Text -> IO Program
program src = case loadMany [("main.emet", src)] of
  (ds, Just p) | not (any isError ds) -> pure p
  (ds, _) -> assertFailure (show ds) >> fail "unreachable"

codesOf :: [Diagnostic] -> [Text]
codesOf ds = [c | DiagnosticCode c <- map diagCode ds]

-- | The place of the value filter of an item of [[book-filters]].
site :: SrcSpan
site = mkSpan (FileId 0) 40 40

-- | A chapter of one paragraph of a text, in the file given.
chapter :: Int -> Text -> D.Document
chapter n t = let sp = mkSpan (FileId n) 0 3 in D.Document (FileId n) [D.Block sp Nothing Nothing (D.Paragraph Nothing [D.Text sp t])]

-- | Runs the book filter f of the source over the chapters, with the bytes given.
runBook :: Text -> Int -> [D.Document] -> IO (Either [Diagnostic] ([D.Document], [Diagnostic]))
runBook src bytes docs = do
  p <- program src
  case bookFilterOf noHandlers p "main.emet" "f" of
    Just run -> pure (run (Just site) bytes docs)
    Nothing -> assertFailure "no book filter f" >> fail "unreachable"

header :: Text
header = "import Golem.Inline\nimport Golem.Block\n"

bookTests :: TestTree
bookTests =
  testGroup
    "the book filters of .emet (root ADR 0610)"
    [ testCase "root ADR 0610 I8: a pub book of another type is E06101" $ do
        codes (header <> "pub book f :: List Blocks -> Blocks\nf bs = []\n") @?= ["E06101"]
        codes (header <> "pub book f :: Blocks -> Blocks\nf bs = bs\n") @?= ["E06101"]
        codes (header <> "pub book f :: List Blocks -> List Inlines\nf bs = []\n") @?= ["E06101"]
        codes (header <> "pub book f :: List Blocks -> List Blocks\nf bs = bs\n") @?= []
        codes (header <> "import Golem.File\npub book f :: List Blocks -> <file \"x\"> List Blocks\nf bs = (File.read \"x\" == \"\") ? bs : bs\n") @?= [],
      testCase "root ADR 0610 I9: a pub book that requires command is E05110" $
        filter (== "E05110") (codes (header <> "pub book f :: List Blocks -> <command> List Blocks\nf bs = bs\n")) @?= ["E05110"],
      testCase "root ADR 0610 I13: keyword arguments, varargs and names of pub book" $ do
        codes (header <> "pub book f :: (n :: Nat = 1) -> List Blocks -> List Blocks\nf _ bs = bs\n") @?= ["E06103"]
        codes (header <> "pub book f :: Varargs Nat -> List Blocks -> List Blocks\nf _ bs = bs\n") @?= ["E06105"]
        codes (header <> "pub book \"a\" f :: List Blocks -> List Blocks\nf bs = bs\n\npub book \"a\" g :: List Blocks -> List Blocks\ng bs = bs\n") @?= ["E06106"]
        codes (header <> "pub filter \"a\" f :: Blocks -> Blocks\nf bs = bs\n\npub book \"a\" g :: List Blocks -> List Blocks\ng bs = bs\n") @?= [],
      testCase "root ADR 0610 I14: book is a reserved word" $ do
        codes "book :: Nat\nbook = 1\n" @?= ["E01102"]
        codes "f :: Nat -> Nat\nf book = book\n" @?= ["E01102"]
        codes "f :: Nat\nf = x\n  where {\n    book = 1\n    x = 2\n  }\n" @?= ["E01102"],
      testCase "root ADR 0610 I17: a pub book may require anything but command" $ do
        codes (header <> "import Golem.File\npub book f :: List Blocks -> <file \"x\"> List Blocks\nf bs = List.map (withText (File.read \"x\")) bs\nwithText :: String -> Blocks -> Blocks\nwithText s b = b ++ Block.paragraph (Inline.text s)\n") @?= []
        filter (== "E05110") (codes (header <> "pub book f :: List Blocks -> <command> List Blocks\nf bs = bs\n")) @?= ["E05110"],
      testCase "root ADR 0610: a pub book is a book filter and no filter, and a pub filter no book filter" $ do
        p <- program (header <> "pub book \"b\" f :: List Blocks -> List Blocks\nf bs = bs\n\npub filter \"g\" g :: Blocks -> Blocks\ng bs = bs\n")
        void (bookFilterOf noHandlers p "main.emet" "b") @?= Just ()
        void (bookFilterOf noHandlers p "main.emet" "g") @?= Nothing,
      testCase "root ADR 0610: a pub book is a function the other .emet call" $
        codesOf (fst (loadMany [("main.emet", "import \"lib.emet\"\nimport Golem.Block\ng :: List Blocks -> List Blocks\ng bs = f bs\n"), ("lib.emet", header <> "pub book f :: List Blocks -> List Blocks\nf bs = bs\n")])) @?= [],
      testCase "root ADR 0610 I3: the identity returns each chapter as it is, in its file" $ do
        let docs = [chapter 1 "一", chapter 2 "二", chapter 3 "三"]
        r <- runBook (header <> "pub book f :: List Blocks -> List Blocks\nf bs = bs\n") 30 docs
        either (Left . codesOf) (Right . fst) r @?= Right docs,
      testCase "root ADR 0610 I3, I4: an element of no blocks is no error" $ do
        r <- runBook (header <> "pub book f :: List Blocks -> List Blocks\nf bs = List.map clear bs\nclear :: Blocks -> Blocks\nclear _ = []\n") 30 [chapter 1 "一", chapter 2 "二"]
        either (Left . codesOf) (Right . map D.docBlocks . fst) r @?= Right [[], []],
      testCase "root ADR 0610 I4, I12: one more element and one less are one E06120 each, at the value filter" $ do
        let src = header <> "pub book f :: List Blocks -> List Blocks\nf bs = bs ++ [[]]\n"
        more <- runBook src 30 [chapter 1 "一", chapter 2 "二"]
        case more of
          Left [d] -> do
            diagCode d @?= DiagnosticCode "E06120"
            diagSpan d @?= site
            map (spanFile . fst) (diagRelated d) @?= [FileId 100]
            assertBool (show (diagMessage d)) ("3" `T.isInfixOf` diagMessage d && "2" `T.isInfixOf` diagMessage d)
          other -> assertFailure (show other)
        less <- runBook (header <> "pub book f :: List Blocks -> List Blocks\nf bs = List.drop 1 bs\n") 30 [chapter 1 "一", chapter 2 "二"]
        either codesOf (const []) less @?= ["E06120"],
      testCase "root ADR 0610 I11, I12: a figure a book filter makes is E06104 at the figure" $ do
        let fig = "Block.FigureBlock (Block.Figure (Block.FigureFile \"data:image/svg+xml,<svg xmlns=\\\"http://www.w3.org/2000/svg\\\"></svg>\") Nothing \"x\" Nothing Nothing [] Nothing False True)"
        r <- runBook (header <> "pub book f :: List Blocks -> List Blocks\nf bs = List.map withFigure bs\nwithFigure :: Blocks -> Blocks\nwithFigure b = b ++ [" <> fig <> "]\n") 30 [chapter 1 "一"]
        case r of
          Left ds -> do
            codesOf ds @?= ["E06104"]
            map (\d -> spanStart (diagSpan d) == 0 && spanEnd (diagSpan d) == 0) ds @?= [False]
          Right _ -> assertFailure "no E06104",
      testCase "root ADR 0610 I11: a path a book filter makes is E06104" $ do
        r <- runBook (header <> "pub book f :: List Blocks -> List Blocks\nf bs = List.map withPath bs\nwithPath :: Blocks -> Blocks\nwithPath b = b ++ [Block.PathBlock (Block.PathDeclared \"M 0 0 L 10 0\" \"mm\" \"left\" Nothing)]\n") 30 [chapter 1 "一", chapter 2 "二"]
        either codesOf (const []) r @?= ["E06104", "E06104"],
      testCase "root ADR 0610 I10: the limit of a book filter is the sum of the bytes of the chapters" $ do
        -- rounds of a loop for the most of the steps, each a copy of a string of a million characters,
        -- and a range for the rest: builtins take steps by the size of what they make (S5 of LanguageSpec),
        -- in much less time than reductions
        let src :: Int64 -> Int64 -> Text
            src n r = header <> "pub book f :: List Blocks -> List Blocks\nf bs = spin " <> T.pack (show n) <> " (grow 6 \"x\") (pad " <> T.pack (show r) <> " bs)\ngrow :: Int -> String -> String\ngrow k s\n  | k == 0 = s\n  | otherwise = grow (k - 1) (String.replace \"x\" \"xxxxxxxxxx\" s)\nspin :: Int -> String -> List Blocks -> List Blocks\nspin n s bs\n  | n == 0 = bs\n  | otherwise = spin (n - 1) s ((String.length (String.replace \"x\" \"y\" s) == 0) ? [] : bs)\npad :: Int -> List Blocks -> List Blocks\npad r bs = (List.length (List.range 1 r) < 0) ? [] : bs\n"
            steps n r = snd <$> stepsOf (src n r) "f" [RList [RList [], RList []]]
        base <- steps 0 0
        perRound <- subtract base <$> steps 1 0
        perElement <- subtract base <$> steps 0 1
        let -- the bytes of the two chapters, which the limit sums
            bytes = 3
            limit = filterFuel bytes
            rounds = (limit - base) `div` perRound
            rest = (limit - base) `mod` perRound
            twoChapters = [D.Document (FileId 1) [], D.Document (FileId 2) []]
        perElement @?= 1
        assertBool ("a round takes many steps: " <> show perRound) (perRound > 1000000)
        -- the counts add up: the program of the limit takes the limit exactly
        steps 2 2 >>= (@?= base + 2 * perRound + 2)
        atLimit <- runBook (src rounds rest) bytes twoChapters
        either codesOf (const []) atLimit @?= []
        over <- runBook (src rounds (rest + 1)) bytes twoChapters
        case over of
          Left [d] -> do
            diagCode d @?= DiagnosticCode "E04100"
            spanFile (diagSpan d) @?= FileId 100
            map fst (diagRelated d) @?= [site]
          other -> assertFailure (show (either codesOf (const []) other)),
      testCase "root ADR 0610 I12: a call deeper than the limit is E04101 in the .emet, with the value filter as related" $ do
        r <- runBook (header <> "pub book f :: List Blocks -> List Blocks\nf bs = deep 100000000 bs\ndeep :: Int -> List Blocks -> List Blocks\ndeep n bs\n  | n == 0 = bs\n  | otherwise = List.drop 0 (deep (n - 1) bs)\n") 0 [D.Document (FileId 1) []]
        case r of
          Left [d] -> do
            diagCode d @?= DiagnosticCode "E04101"
            spanFile (diagSpan d) @?= FileId 100
            map fst (diagRelated d) @?= [site]
          other -> assertFailure (show (either codesOf (const []) other)),
      testCase "root ADR 0610 I12: a binding of where that needs itself is E04102 in the .emet" $ do
        r <- runBook (header <> "pub book f :: List Blocks -> List Blocks\nf bs = xs\n  where {\n    xs = List.drop 0 xs\n  }\n") 0 [D.Document (FileId 1) []]
        case r of
          Left [d] -> do
            diagCode d @?= DiagnosticCode "E04102"
            spanFile (diagSpan d) @?= FileId 100
          other -> assertFailure (show (either codesOf (const []) other)),
      testCase "root ADR 0612 I3, I9: a book filter over the expanded size of its limit is E04103 at the declaration, with the value filter as related" $ do
        let src = header <> "pub book f :: List Blocks -> List Blocks\nf bs = [[Block.Paragraph Nothing [nest 70 (Inline.Text \"a\")]]]\nnest :: Int -> Inline.Inline -> Inline.Inline\nnest k t\n  | k <= 0 = t\n  | otherwise = nest (k - 1) (Inline.Lang \"ja\" [t, t])\n"
        r <- runBook src 0 [D.Document (FileId 1) []]
        case r of
          Left [d] -> do
            diagCode d @?= DiagnosticCode "E04103"
            spanFile (diagSpan d) @?= FileId 100
            diagRelated d @?= [(site, "呼び出しの元")]
            assertBool (show (diagMessage d)) (("関数が返した値の延べの大きさが上限（" <> T.pack (show (filterFuel 0 :: Int64)) <> "）を超えました: f（main.emet:") `T.isPrefixOf` diagMessage d)
          other -> assertFailure (show (either codesOf (const []) other)),
      testCase "root ADR 0612 I2, I3, I9: a book filter of the expanded size of its limit passes, one more is E04103 at the value filter" $ do
        base <- paragraphBase
        let bytes = 10
            limit = filterFuel bytes
            -- the outer List of one chapter adds 1 to the spread of items
            (n, m') = lengthsFor base 10000 (toInteger limit - 1)
            source m'' = header <> sharedList paragraph "Block.Block" n 10000 m'' <> "pub book f :: List Blocks -> List Blocks\nf bs = [items]\n"
            doc = D.Document (FileId 1) []
        atLimit <- runBook (source m') bytes [doc]
        either (Left . codesOf) (Right . map (length . D.docBlocks) . fst) atLimit @?= Right [fromInteger n + 1]
        over <- runBook (source (m' + 1)) bytes [doc]
        case over of
          Left [d] -> do
            diagCode d @?= DiagnosticCode "E04103"
            spanFile (diagSpan d) @?= FileId 100
            diagRelated d @?= [(site, "呼び出しの元")]
          other -> assertFailure (show (either codesOf (const []) other))
    ]
