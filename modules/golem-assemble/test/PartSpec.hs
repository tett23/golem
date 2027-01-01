-- | S1 of some sheets of a book before the whole of it is evaluated (root ADR 0872).
module PartSpec (tests) where

import Control.Monad (forM_)
import Data.List (tails)
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Maybe (fromMaybe)
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Text qualified as T
import Golem.Assemble
import Golem.Assemble.Numbering
import Golem.Doc.Citation (citationText)
import Golem.Doc.IR
import Golem.Numerals.Numbering (NoteNumbering (..))
import Golem.Syntax
import Test.Tasty
import Test.Tasty.HUnit

cfg :: NoteNumbering -> AssembleConfig
cfg notes = AssembleConfig (Map.fromList [(1, "第{n}章")]) "図 {chapter}.{n}" Map.empty notes [0, 1, 1, 2] "リスト {chapter}.{n}" "表 {chapter}.{n}" Map.empty 16 notes Map.empty "({chapter}.{n})"

sp :: Int -> Int -> SrcSpan
sp f s = mkSpan (FileId f) s (s + 1)

heading :: Int -> Int -> Int -> Text -> Text -> Block
heading f s l lbl t = Block (sp f s) (Just lbl) Nothing (Heading l noHeadingAttrs [Text (sp f s) t])

para :: Int -> Int -> [Inline] -> Block
para f s = Block (sp f s) Nothing Nothing . Paragraph Nothing

fig :: Int -> Int -> Text -> Block
fig f s lbl = Block (sp f s) (Just lbl) Nothing (FigureBlock (Figure (FigureFile "a.png") Nothing "代替" Nothing Nothing [] Nothing False False Nothing noPlacement))

note :: Int -> Int -> Inline
note f s = Note (sp f s) 1 (Just ("n" <> T.pack (show f))) (noteBody (sp f s) [Text (sp f s) "注"])

cite :: Int -> Int -> [Text] -> Inline
cite f s keys = Cite (sp f s) [CiteItem k Nothing [] [] | k <- keys]

ref :: Int -> Int -> RefKind -> Text -> Inline
ref f s = Ref (sp f s)

chapters :: DocValues -> SrcSpan -> DeferredExpr -> Either Diagnostic Text
chapters dv _ _ = Right (T.pack (show (dvChapterCount dv)))

-- | A chapter, a chapter in two files, and a chapter that refers to the others.
book0 :: [Document]
book0 =
  [ Document (FileId 0) [Block (sp 0 0) Nothing Nothing (MasterBlock "plain"), heading 0 1 1 "one" "一", fig 0 2 "f0", para 0 3 [note 0 4, cite 0 5 ["K1"]]],
    Document (FileId 1) [heading 1 1 1 "two" "二", fig 1 2 "f1", para 1 3 [note 1 4, cite 1 5 ["K2", "K1"], ref 1 6 RefNumber "one", ref 1 7 RefTitle "three", Deferred (sp 1 8) (DeferredExpr undefined)]],
    Document (FileId 2) [fig 2 1 "f2", heading 2 2 2 "sec" "節", para 2 3 [note 2 4, ref 2 5 RefNumberFull "f0", ref 2 6 RefNumberBare "f1", ref 2 7 RefNumber "n0"]],
    Document (FileId 3) [heading 3 1 1 "three" "三", para 3 2 [note 3 3, cite 3 4 ["K3"], ref 3 5 RefNumber "sec"]]
  ]

whole :: NoteNumbering -> Book
whole notes = fst (assemble (cfg notes) chapters book0)

recordOf :: Book -> Numbering FileId
recordOf book = fromMaybe (error "a whole book has a record") (bookNumbering book)

-- | S1 of the documents from one place to another, the rest without their blocks.
part :: NoteNumbering -> [Int] -> Maybe (Numbering FileId) -> [Document] -> (Book, [Diagnostic])
part notes places record docs =
  assemblePart (cfg notes) chapters (Part (Set.fromList places) record) [if i `elem` places then d else d {docBlocks = []} | (i, d) <- zip [0 ..] docs]

-- | What the sheets at the places show of the numbers.
shown :: [Int] -> Book -> ([Document], [Map SrcSpan Text], Map SrcSpan (Maybe Text), [[Text]])
shown places book =
  ( [d | (i, d) <- zip [0 ..] (bookDocs book), i `elem` places],
    map here [bookFigures book, bookListings book, bookTables book],
    hiNumberText <$> here (bookHeadings book),
    [[T.pack (show (citeNumber book at k)) | CiteItem {citKey = k} <- items] | (at, items) <- bookCitationItems book, inPlaces at]
  )
  where
    here :: Map SrcSpan a -> Map SrcSpan a
    here = Map.filterWithKey (\at _ -> inPlaces at)
    inPlaces at = spanFile at `elem` map FileId places

-- | Every run of places that follow one another.
runs :: [[Int]]
runs = [take n rest | rest <- tails [0 .. 3], n <- [1 .. length rest]]

noteModes :: [NoteNumbering]
noteModes = [NumberPerFile, NumberPerChapter, NumberPerBook, NumberPerPage]

-- | The texts of the inlines of the paragraphs of a document, a note as its number.
texts :: Document -> [Text]
texts d = [text i | Block _ _ _ (Paragraph _ is) <- docBlocks d, i <- is]
  where
    text = \case
      Text _ t -> t
      Number _ n _ -> T.pack (show (truncate n :: Int))
      Note _ n _ _ -> "note " <> T.pack (show n)
      Resolved _ _ _ is -> T.concat (map text is)
      Cite _ is -> T.intercalate "," (map citKey is)
      _ -> ""

codes :: [Diagnostic] -> [DiagnosticCode]
codes = map diagCode

tests :: TestTree
tests =
  testGroup
    "a part of a book (root ADR 0872)"
    [ testCase "root ADR 0872 I3: with the record of the book, every run of sheets has the numbers the book gives it" $
        forM_ noteModes $ \notes -> forM_ runs $ \places -> do
          let book = whole notes
              (alone, ds) = part notes places (Just (recordOf book)) book0
          codes ds @?= []
          assertEqual (show (notes, places)) (shown places book) (shown places alone),
      testCase "root ADR 0872 I3: the running heads and the master page before a run are those of the book" $ do
        let (alone, _) = part NumberPerFile [1] (Just (recordOf (whole NumberPerFile))) book0
        [(hiLevel h, hiNumberText h, hiTitle h) | (at, h) <- Map.toAscList (bookHeadings alone), spanFile at == FileId 0] @?= [(1, Just "第1章", [Text (mkSpan (FileId 0) 0 0) "一"])]
        [m | Document (FileId 0) bs <- bookDocs alone, Block _ _ _ (MasterBlock m) <- bs] @?= ["plain"],
      testCase "root ADR 0872 I1: the numbers of a part are no record of the book" $
        fmap nmChapters (bookNumbering (fst (part NumberPerFile [0] Nothing book0))) @?= Nothing,
      testCase "root ADR 0872 I1, I6, I9: without a record, a sheet that starts a chapter has ? for the chapter alone and counts what it starts" $ do
        let (alone, ds) = part NumberPerChapter [1] Nothing book0
        codes ds @?= []
        Map.elems (bookFigures alone) @?= ["図 \xFFFF.1"]
        [hiNumberText h | h <- Map.elems (bookHeadings alone)] @?= [Just "第\xFFFF章"]
        concatMap texts (bookDocs alone) @?= ["note 1", "K2,K1", "\xFFFF", "\xFFFF", "\xFFFF"]
        [citationText pieces | marks <- Map.elems (bookCitationPieces alone), (_, pieces) <- marks] @?= ["[\xFFFF, \xFFFF]"],
      testCase "root ADR 0872 I1, I9: without a record, a sheet inside a chapter has ? for every count" $ do
        let (alone, ds) = part NumberPerBook [2] Nothing book0
        codes ds @?= []
        Map.elems (bookFigures alone) @?= ["図 \xFFFF.\xFFFF"]
        [hiNumberText h | h <- Map.elems (bookHeadings alone)] @?= [Just "\xFFFF.\xFFFF"]
        -- a note whose number is not known has 0, which the layout sets as ?
        concatMap texts (bookDocs alone) @?= ["note 0", "\xFFFF", "\xFFFF", "\xFFFF"],
      testCase "root ADR 0872 I1, I9: a record without the sheet gives the labels it has, and no count to start from" $ do
        let record = (recordOf (whole NumberPerBook)) {nmSheets = [s | s <- nmSheets (recordOf (whole NumberPerBook)), snSheet s /= FileId 2]}
            (alone, ds) = part NumberPerBook [2] (Just record) book0
        codes ds @?= []
        Map.elems (bookFigures alone) @?= ["図 \xFFFF.\xFFFF"]
        concatMap texts (bookDocs alone) @?= ["note 0", "図 1.1", "2.1", "1"],
      testCase "root ADR 0872 I1, I7: a chapter added before the sheet since the record keeps the number of the record until the whole is evaluated" $ do
        let added = Document (FileId 9) [heading 9 0 1 "new" "新"] : book0
            record = recordOf (whole NumberPerFile)
            numberOf book = [hiNumberText h | (at, h) <- Map.toList (bookHeadings book), at == sp 1 1]
        numberOf (fst (part NumberPerFile [2] (Just record) added)) @?= [Just "第2章"]
        numberOf (fst (assemble (cfg NumberPerFile) chapters added)) @?= [Just "第3章"],
      testCase "root ADR 0872 I4, I6: a label neither the record nor the book has is ? in a part, and G04003 in the whole" $ do
        let docs = [if docFile d == FileId 3 then d {docBlocks = docBlocks d <> [para 3 9 [ref 3 9 RefNumber "none", ref 3 10 RefTitle "none", ref 3 11 RefNumberFull "none"]]} else d | d <- book0]
            (alone, ds) = part NumberPerFile [3] (Just (recordOf (whole NumberPerFile))) docs
        codes ds @?= []
        drop 3 (concatMap texts (bookDocs alone)) @?= ["\xFFFF", "\xFFFF", "\xFFFF"]
        codes (snd (assemble (cfg NumberPerFile) chapters docs)) @?= replicate 3 (DiagnosticCode "G04003"),
      testCase "root ADR 0872 I6: a figure outside every chapter is no error of a part" $ do
        let docs = [Document (FileId 0) [fig 0 1 "f"], Document (FileId 1) [fig 1 1 "g"]]
        forM_ [[0], [1]] $ \places -> do
          let (alone, ds) = part NumberPerFile places Nothing docs
          codes ds @?= []
          Map.elems (bookFigures alone) @?= [if places == [0] then "図 \xFFFF.1" else "図 \xFFFF.\xFFFF"]
        codes (snd (assemble (cfg NumberPerFile) chapters docs)) @?= replicate 2 (DiagnosticCode "G04004"),
      testCase "root ADR 0872 I1, I9: a book of one sheet decides every number itself" $ do
        let docs = [Document (FileId 1) (docBlocks (book0 !! 1) <> [heading 1 20 1 "three" "三", heading 1 21 1 "one" "一"])]
            (alone, ds) = part NumberPerBook [0] Nothing docs
            (book, _) = assemble (cfg NumberPerBook) chapters docs
        codes ds @?= []
        shown [1] alone @?= shown [1] book
        bookDocs alone @?= bookDocs book,
      testCase "root ADR 0872 I3: the last blank lines of a part stay unless it ends the book" $ do
        let blank f = Block (sp f 50) Nothing Nothing (BlankLines 1)
            docs = [d {docBlocks = docBlocks d <> [blank (let FileId f = docFile d in f)]} | d <- book0]
            blanks book = length [() | Document _ bs <- bookDocs book, Block _ _ _ (BlankLines _) <- bs]
        forM_ [[1], [3]] $ \places ->
          blanks (fst (part NumberPerFile places Nothing docs)) @?= (if places == [3] then 0 else 1)
    ]
