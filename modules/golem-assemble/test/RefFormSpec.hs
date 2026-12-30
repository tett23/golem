-- | The forms of the number a [ref-number] sets, form=auto, full and bare (root ADR 0851).
module RefFormSpec (tests) where

import Control.Monad (forM_)
import Data.Map.Strict qualified as Map
import Data.Text (Text)
import Data.Text qualified as T
import Golem.Assemble
import Golem.Doc.IR
import Golem.Numerals.Format (formatNumber)
import Golem.Numerals.Numbering (NoteNumbering (..))
import Golem.Syntax
import Test.Tasty
import Test.Tasty.HUnit

-- | Every number format of the configuration is the one given.
configWith :: Text -> AssembleConfig
configWith fmt = AssembleConfig (Map.fromList [(l, fmt) | l <- [1 .. 6]]) fmt Map.empty NumberPerFile [] fmt fmt Map.empty 16 NumberPerChapter (Map.fromList theorems) fmt
  where
    theorems =
      [ ("theorem", TheoremSpec "theorem" True fmt "theorem-name" False),
        ("remark", TheoremSpec "theorem" False fmt "theorem-name" False)
      ]

sp :: Int -> SrcSpan
sp s = mkSpan (FileId 1) s (s + 1)

noEval :: DocValues -> SrcSpan -> DeferredExpr -> Either Diagnostic Text
noEval _ _ _ = Right ""

codes :: [Diagnostic] -> [Text]
codes = map (\d -> let DiagnosticCode c = diagCode d in c)

-- | Where the target labelled t is in every document of the tests.
targetAt :: SrcSpan
targetAt = sp 50

labelled :: BlockBody -> Block
labelled = Block targetAt (Just "t") Nothing

heading :: Int -> Int -> Block
heading s l = Block (sp s) Nothing Nothing (Heading l noHeadingAttrs [Text (sp s) "題"])

-- | What a document of the blocks, then a reference of the kind to the label t, gives: the book, the codes, and the references as resolved.
refer :: AssembleConfig -> [Block] -> RefKind -> (Book, [Text], [Inline])
refer cfg bs kind =
  let refSpan = sp 90
      (book, ds) = assemble cfg noEval [Document (FileId 1) (bs <> [Block refSpan Nothing Nothing (Paragraph Nothing [Ref refSpan kind "t"])])]
   in (book, codes ds, [x | Block s _ _ (Paragraph _ is) <- concatMap docBlocks (bookDocs book), s == refSpan, x <- is])

-- | The text of a [ref-number] of the kind, or the codes of what is wrong with it.
numberOf :: AssembleConfig -> [Block] -> RefKind -> Either [Text] Text
numberOf cfg bs kind = case refer cfg bs kind of
  (_, [], [Resolved _ k "t" [Text _ t]]) | k == kind -> Right t
  (_, [], [Resolved _ k "t" [Number _ n Nothing]]) | k == kind, kind == RefNumber -> Right (T.pack (show (truncate n :: Integer)))
  (_, ds, _) -> Left ds

-- | A chapter 1, then a heading of the level labelled t: 1, 1.1, 1.1.1, ... with a second sibling before it.
headingTarget :: Int -> [Block]
headingTarget l = [heading 1 1 | l > 1] <> [heading (10 + k) k | k <- [2 .. l - 1]] <> [heading 30 l | l > 1] <> [labelled (Heading l noHeadingAttrs [Text targetAt "題"])]

-- | The numbers of the levels of the target of 'headingTarget'.
headingNumbers :: Int -> [Integer]
headingNumbers l = replicate (l - 1) 1 <> [if l > 1 then 2 else 1]

-- | The numbered elements but the headings, each as the first of its kind in chapter 2.
others :: [(String, Bool -> BlockBody)]
others =
  [ ("figure", \n -> FigureBlock (Figure (FigureFile "a.png") Nothing "alt" Nothing Nothing [] Nothing False (not n) Nothing noPlacement)),
    ("table", \n -> TableBlock (plainTable [AlignDefault] [[Text targetAt "a"]] []) {tableCaption = Just [Text targetAt "表題"], tableNoNumber = not n}),
    ("code block", \n -> CodeBlock (Code Nothing Nothing Nothing (Just [Text targetAt "例"]) False [] (not n))),
    ("theorem", \n -> TheoremBlock (StyleRef (if n then "theorem" else "remark") Map.empty) (TheoremHead (Just (TheoremTitle "定理" Nothing)) False) [Text targetAt "a"])
  ]

-- | A block of formulas whose one row has the label t.
formula :: Bool -> Maybe Text -> Block
formula numbered tag = Block (sp 40) Nothing Nothing (MathBlock (MathBlockBody "x" "" [MathRow targetAt "x" [MathAtom "x"] numbered tag (Just "t")]))

-- | The numbered elements in chapter 2, and the number each shows in the book.
numberedOthers :: [(String, [Block], Book -> Maybe Text)]
numberedOthers =
  [(name, chapters <> [labelled (body True)], shownNumber) | (name, body) <- others]
    <> [("formula", chapters <> [formula True Nothing], shownTag)]
  where
    chapters = [heading 1 1, heading 2 1]

-- | The number the book writes at the target, whatever its kind.
shownNumber :: Book -> Maybe Text
shownNumber book = case [n | m <- [bookFigures book, bookListings book, bookTables book], Just n <- [Map.lookup targetAt m]] of
  n : _ -> Just n
  [] -> case [n | Block s _ _ (TheoremBlock _ hd _) <- concatMap docBlocks (bookDocs book), s == targetAt, Just title <- [thTitle hd], Just n <- [ttNumber title]] of
    n : _ -> Just n
    [] -> Nothing

-- | The tag the book writes at the row of a formula, after the character that says it is whole.
shownTag :: Book -> Maybe Text
shownTag book = case [T.drop 1 t | Block _ _ _ (MathBlock m) <- concatMap docBlocks (bookDocs book), r <- mathBlockRows m, Just t <- [mathRowTag r]] of
  t : _ -> Just t
  [] -> Nothing

-- | Characters before the first slot, a format from its first slot to its last, and characters after it.
affixes :: [(Text, Text)]
affixes = [("", ""), ("第", ""), ("", "章"), ("第", "章"), ("(", ")")]

cores :: [Text]
cores = ["{n}", "{n:kanji}", "{n:upper-alpha}", "{chapter}-{n}", "{chapter:kanji}・{n}", "{1}.{n}"]

right :: (Show e) => Either e a -> a
right = either (error . show) id

tests :: TestTree
tests =
  testGroup
    "the forms of [ref-number] (root ADR 0851)"
    [ testCase "root ADR 0851 I1, I2, I3: the forms of a heading by its level and format, the rows of the table of the ADR" $
        [ [numberOf (configWith "{n}") {acHeadingFormats = Map.singleton l fmt} (headingTarget l) k | k <- [RefNumber, RefNumberFull, RefNumberBare]]
        | (l, fmt) <- [(1, "第{n}章"), (1, "第{n:kanji}章"), (1, "付録{n:upper-alpha}"), (2, "{n}"), (2, "{1}.{n}")]
        ]
          @?= map
            (map Right)
            [ ["1", "第1章", "1"],
              ["1", "第一章", "一"],
              ["1", "付録A", "A"],
              ["1.2", "2", "2"],
              ["1.2", "1.2", "1.2"]
            ],
      testCase "root ADR 0851 I1: a heading without form= gives its numbers joined by ., whatever its format, at every level" $
        forM_ [(l, pre <> core <> post) | l <- [1 .. 6], (pre, post) <- affixes, core <- cores] $ \(l, fmt) ->
          assertEqual (show (l, fmt)) (Right (T.intercalate "." (map (T.pack . show) (headingNumbers l)))) (numberOf (configWith fmt) (headingTarget l) RefNumber),
      testCase "root ADR 0851 I2: form=full of a heading is the text of its number, at every level" $
        forM_ [(l, pre <> core <> post) | l <- [1 .. 6], (pre, post) <- affixes, core <- cores] $ \(l, fmt) -> do
          let (book, _, _) = refer (configWith fmt) (headingTarget l) RefNumberFull
          assertEqual (show (l, fmt)) (hiNumberText =<< Map.lookup targetAt (bookHeadings book)) (either (const Nothing) Just (numberOf (configWith fmt) (headingTarget l) RefNumberFull)),
      testCase "root ADR 0851 I3: form=bare of a heading is its number in the format without the characters around the slots" $
        forM_ [(l, a, core) | l <- [1 .. 6], a <- affixes, core <- cores] $ \(l, (pre, post), core) ->
          assertEqual (show (l, pre, core, post)) (Right (right (formatNumber core (headingNumbers l) (Just 1)))) (numberOf (configWith (pre <> core <> post)) (headingTarget l) RefNumberBare),
      testCase "root ADR 0851 I2, I3: full and bare are equal when the format begins and ends with a slot" $
        forM_ [(l, core) | l <- [1 .. 6], core <- cores] $ \(l, core) ->
          assertEqual (show (l, core)) (numberOf (configWith core) (headingTarget l) RefNumberFull) (numberOf (configWith core) (headingTarget l) RefNumberBare),
      testCase "root ADR 0851 I3, I4: bare is auto, and full the number shown, for a figure, a table, a code block, a theorem and a formula" $
        forM_ [(t, a, core) | t <- numberedOthers, a <- affixes, core <- filter (/= "{1}.{n}") cores] $ \((name, bs, shown), (pre, post), core) -> do
          let cfg = configWith (pre <> core <> post)
              at = show (name, pre, core, post)
              (book, _, _) = refer cfg bs RefNumberFull
          assertEqual at (Right (right (formatNumber core [1] (Just 2)))) (numberOf cfg bs RefNumberBare)
          assertEqual at (numberOf cfg bs RefNumberBare) (numberOf cfg bs RefNumber)
          assertEqual at (shown book) (either (const Nothing) Just (numberOf cfg bs RefNumberFull)),
      testCase "root ADR 0851 I3, I4: 図{chapter}-{n} of a figure, and ({chapter}.{n}) of a formula with \\tag{A}" $ do
        let chapters = [heading s 1 | s <- [1 .. 3]]
            figure = chapters <> [labelled (FigureBlock (Figure (FigureFile "a.png") Nothing "alt" Nothing Nothing [] Nothing False False Nothing noPlacement))]
            tagged = chapters <> [formula True (Just "A")]
            forms fmt bs = [numberOf (configWith fmt) bs k | k <- [RefNumber, RefNumberFull, RefNumberBare]]
        forms "図{chapter}-{n}" figure @?= [Right "3-1", Right "図3-1", Right "3-1"]
        forms "({chapter}.{n})" tagged @?= [Right "A", Right "(A)", Right "A"],
      testCase "root ADR 0851 I5: an element without a number is G04005 once, whatever the form" $
        forM_ [(t, k) | t <- withoutNumber, k <- [RefNumber, RefNumberFull, RefNumberBare]] $ \((name, bs), k) ->
          assertEqual (show (name, k)) (Left ["G04005"]) (numberOf (configWith "第{n}章") bs k),
      testCase "root ADR 0851 I6: form=full and form=bare to a note are one G04019 each, and the note keeps its number without them" $
        forM_ [("note", Note), ("sidenote", Sidenote), ("endnote", Endnote)] $ \(name, constructor) -> do
          let bs = [Block (sp 1) Nothing Nothing (Paragraph Nothing [constructor targetAt 0 (Just "t") (noteBody targetAt [Text targetAt "注"])])]
          assertEqual name [Right "1", Left ["G04019"], Left ["G04019"]] [numberOf (configWith "{n}") bs k | k <- [RefNumber, RefNumberFull, RefNumberBare]],
      testCase "root ADR 0851 I2, I3: the references in the base of a ruby take their forms too" $ do
        let refSpan = sp 90
            body k = Paragraph Nothing [Ruby refSpan () (RubyAnnotation [Ref refSpan k "t"] "よみ" Nothing defaultRubyOptions)]
            base k = [(kind, t) | Block _ _ _ (Paragraph _ [Ruby _ _ a]) <- concatMap docBlocks (bookDocs (fst (assemble (configWith "第{n:kanji}章") noEval [Document (FileId 1) (headingTarget 1 <> [Block refSpan Nothing Nothing (body k)])]))), Resolved _ kind _ [Text _ t] <- raBase a]
        [base k | k <- [RefNumberFull, RefNumberBare]] @?= [[(RefNumberFull, "第一章")], [(RefNumberBare, "一")]]
    ]
  where
    withoutNumber =
      [ ("a heading with @nonumber", [labelled (Heading 1 noHeadingAttrs {haNoNumber = True} [Text targetAt "題"])]),
        ("a paragraph", [labelled (Paragraph Nothing [Text targetAt "段落"])]),
        ("a table without a caption", [labelled (TableBlock (plainTable [AlignDefault] [[Text targetAt "a"]] []))]),
        ("a formula without a number", [formula False Nothing])
      ]
        <> [(name <> " without a number", [labelled (body False)]) | (name, body) <- others]
