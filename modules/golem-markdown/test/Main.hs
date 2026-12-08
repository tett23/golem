module Main (main) where

import CommonMark qualified as M
import Data.Map.Strict qualified as Map
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Text qualified as T
import Golem.Assemble
import Golem.Doc.IR
import Golem.Markdown
import Golem.Syntax.Span
import Golem.TestSupport.PackageDirectory (enterPackageDirectory)
import Hedgehog
import Hedgehog.Gen qualified as Gen
import Hedgehog.Range qualified as Range
import Test.Tasty
import Test.Tasty.HUnit
import Test.Tasty.Hedgehog (testProperty)

main :: IO ()
main = enterPackageDirectory >> defaultMain tests

config :: MarkdownConfig
config = MarkdownConfig "ja" False False Map.empty (T.unpack . figSource)

-- | A book of files at the paths, each of its blocks at offsets 0, 1, ...
bookOf :: [(FilePath, [BlockBody])] -> (FileTable, Book)
bookOf files =
  let (ft, docs) = foldl add (emptyFileTable, []) files
      add (t, ds) (path, bodies) =
        let (fid, t') = registerFile path t
         in (t', ds <> [Document fid [Block (mkSpan fid i (i + 1)) Nothing Nothing b | (i, b) <- zip [0 ..] bodies]])
   in ( ft,
        Book
          { bookDocs = docs,
            bookHeadings = Map.empty,
            bookFigures = Map.empty,
            bookListings = Map.empty,
            bookTables = Map.empty,
            bookToc = [],
            bookTocDepth = Nothing,
            bookIndexes = [],
            bookBibliographies = [],
            bookBibliographyEntries = Map.empty,
            bookBibliographyLabels = Map.empty,
            bookBibliographyHangingIndent = Nothing,
            bookCitationPieces = Map.empty,
            bookNoteCitationPieces = Map.empty,
            bookCiteMarks = Map.empty,
            bookLabels = Map.empty,
            bookReferenced = Set.empty,
            bookChapterOf = [],
            bookChannels = [],
            bookChannelDecls = Map.empty,
            bookTitleSeparators = Map.empty,
            bookTitleFormats = Map.empty,
            bookImages = Map.empty,
            bookDrawings = Map.empty,
            bookSeparators = Map.empty
          }
      )

render :: [(FilePath, [BlockBody])] -> [(FilePath, Text)]
render files = let (ft, book) = bookOf files in renderMarkdown config ft book

-- | The Markdown of one file of the blocks.
one :: [BlockBody] -> Text
one bodies = case render [("a.gm", bodies)] of
  [(_, t)] -> t
  other -> error ("not one file: " <> show other)

sp :: SrcSpan
sp = mkSpan (FileId 0) 0 1

txt :: Text -> Inline
txt = Text sp

para :: [Inline] -> BlockBody
para = Paragraph Nothing

-- | The characters of the boundary table (root ADR 0606).
boundaryChars :: String
boundaryChars = "*_[<`\\|"

-- | Starts of a line that are blocks in Markdown (root ADR 0606).
lineStarts :: [Text]
lineStarts = ["#", "# ", "-", "- ", "1.", "1. ", "1)", ">", "+ ", "* ", "=", "===", "---", "    ", "\t", "```", "~~~", "| a |", "<div>", "[^1]: ", "2. "]

genText :: Gen Text
genText = do
  start <- Gen.element ("" : lineStarts)
  xs <- Gen.list (Range.linear 0 20) genChar
  mixed <- Gen.shuffle (xs <> boundaryChars)
  end <- Gen.element ["", " ", "  ", "\\", "#", " #"]
  pure (start <> T.pack mixed <> end)
  where
    genChar =
      Gen.frequency
        [ (4, Gen.element ("\\`*_{}[]()<>#+-.!|~&=:;'\"^/0123456789 \t" :: String)),
          (3, Gen.alphaNum),
          (2, Gen.element ("あ漢字ルビ　「」、。（）" :: String)),
          (1, Gen.filter (\c -> c >= ' ' && c /= '\DEL') Gen.unicode)
        ]

-- | A code line: text without a line break.
genCode :: Gen Text
genCode = do
  xs <- Gen.list (Range.linear 0 12) (Gen.element ("`~ \tab*_<>\\|#-" :: String))
  fence <- Gen.element ["", "```", "````", "~~~"]
  pure (fence <> T.pack xs)

paragraphText :: [M.Block] -> Maybe Text
paragraphText = \case
  [M.Para is] -> M.plainText is
  _ -> Nothing

tests :: TestTree
tests =
  testGroup
    "golem-markdown"
    [ testCase "root ADR 0606 I2: the files of a book of 0, 1 and 2 files" $ do
        map fst (render []) @?= []
        map fst (render [("a.gm", [])]) @?= ["a.md"]
        map fst (render [("a.gm", []), ("chapters/02.gm", [])]) @?= ["a.md", "chapters/02.md"],
      testCase "root ADR 0606 I2: an empty source file is an empty Markdown file" $
        render [("a.gm", [])] @?= [("a.md", "")],
      testCase "root ADR 0606 I2, I4: one paragraph is its line and a newline" $ do
        one [para [txt "本文"]] @?= "本文\n"
        M.readMarkdown (one [para [txt "本文"]]) @?= [M.Para [M.Str "本文"]],
      testCase "root ADR 0606 I3, I4: a paragraph that starts as a block stays a paragraph" $
        mapM_
          (\t -> paragraphText (M.readMarkdown (one [para [txt t]])) @?= Just t)
          ["# 見出し", "- 項目", "1. 項目", "> 引用", "1) 項目", "===", "    字下げ", "| a | b |", "```", "* * *"],
      testProperty "root ADR 0606 I3, I4: text read back as a paragraph, a heading, an item and a cell is the same text" $ property $ do
        t <- forAll genText
        let read' = M.readMarkdown
        paragraphText (read' (one [para [txt t]])) === Just t
        case read' (one [Heading 1 noHeadingAttrs [txt t]]) of
          [M.Heading 1 is] -> M.plainText is === Just t
          other -> annotateShow other >> failure
        case read' (one [BulletList [ListItem Nothing [Block sp Nothing Nothing (para [txt t])]]]) of
          [M.BulletList [[M.Para is]]] -> M.plainText is === Just t
          other -> annotateShow other >> failure
        case read' (one [TableBlock (plainTable [AlignLeft, AlignLeft] [[txt "h"], [txt "i"]] [[[txt t], [txt "x"]]])]) of
          [M.Table [_, _] [[cell, _]]] -> M.plainText cell === Just t
          other -> annotateShow other >> failure,
      testCase "root ADR 0606 I3, I4: a cell with a pipe is not split" $
        case M.readMarkdown (one [TableBlock (plainTable [AlignLeft] [[txt "h"]] [[[txt "a|b"]]])]) of
          [M.Table [_] [[cell]]] -> M.plainText cell @?= Just "a|b"
          other -> assertFailure (show other),
      testCase "root ADR 0606 I6: a code block with three backticks has a fence of four, and its content back" $ do
        let code = CodeBlock (Code (Just "hs") Nothing Nothing Nothing False [CodeLine "```" Nothing Nothing False [] Nothing, CodeLine "x" Nothing Nothing False [] Nothing] False)
        T.lines (one [code]) @?= ["````hs", "```", "x", "````"]
        M.readMarkdown (one [code]) @?= [M.CodeBlock "hs" "```\nx\n"],
      testProperty "root ADR 0606 I6: the lines of a code block read back are the same" $ property $ do
        ls <- forAll (Gen.list (Range.linear 0 5) genCode)
        let code = CodeBlock (Code (Just "txt") Nothing Nothing Nothing False [CodeLine l Nothing Nothing False [] Nothing | l <- ls] False)
        M.readMarkdown (one [code]) === [M.CodeBlock "txt" (T.concat [l <> "\n" | l <- ls])],
      testCase "root ADR 0606 I6: inline code with one backtick is in two backticks, and its content back" $ do
        one [para [CharStyle sp "code" [txt "a`b"]]] @?= "``a`b``\n"
        M.readMarkdown (one [para [CharStyle sp "code" [txt "a`b"]]]) @?= [M.Para [M.Code "a`b"]],
      testProperty "root ADR 0606 I6: the content of inline code read back is the same" $ property $ do
        t <- forAll (Gen.filter (not . T.null) genCode)
        M.readMarkdown (one [para [txt "x", CharStyle sp "code" [txt t], txt "y"]]) === [M.Para [M.Str "x", M.Code t, M.Str "y"]],
      testCase "root ADR 0606 I4: two notes of a file are [^1] and [^2], defined at its end" $ do
        let note n body = Note sp n Nothing (noteBody sp [txt body])
            md = one [para [txt "本文", note 1 "一つめ", txt "と", note 2 "二つめ"]]
        M.readMarkdown md
          @?= [ M.Para [M.Str "本文", M.FootnoteRef "1", M.Str "と", M.FootnoteRef "2"],
                M.FootnoteDef "1" [M.Para [M.Str "一つめ"]],
                M.FootnoteDef "2" [M.Para [M.Str "二つめ"]]
              ],
      testCase "root ADR 0606: ruby, kenten, a language, emphasis and links" $ do
        let ruby = Ruby sp () (RubyAnnotation [Text sp "漢<字"] "かん" Nothing defaultRubyOptions)
        one [para [ruby]] @?= "<ruby>漢&lt;字<rp>（</rp><rt>かん</rt><rp>）</rp></ruby>\n"
        one [para [Kenten sp Nothing [txt "圏"]]] @?= "<span class=\"kenten kenten-sesame\">圏</span>\n"
        one [para [Lang sp "en" [txt "a*b"]]] @?= "<span lang=\"en\">a\\*b</span>\n"
        one [para [CharStyle sp "strong" [txt "強"], CharStyle sp "italic" [txt "斜"]]] @?= "**強***斜*\n"
        one [para [Link sp "https://example.com/" [txt "https://example.com/"]]] @?= "<https://example.com/>\n"
        one [para [Link sp "https://example.com/a b" [txt "例"]]] @?= "[例](<https://example.com/a b>)\n"
        one [para [Link sp "x(1).md" [txt "例"]]] @?= "[例](x\\(1\\).md)\n",
      testCase "root ADR 0606 I4: a heading, lists and their nesting are read as such" $ do
        let item bs = ListItem Nothing [Block sp Nothing Nothing b | b <- bs]
            md =
              one
                [ Heading 2 noHeadingAttrs [txt "節"],
                  BulletList [item [para [txt "a"], BulletList [item [para [txt "b"]]]], item [para [txt "c"]]],
                  OrderedList [ListItem (Just 3) [Block sp Nothing Nothing (para [txt "d"])], item [para [txt "e"], OrderedList [ListItem (Just 5) [Block sp Nothing Nothing (para [txt "f"])]]]]
                ]
        M.readMarkdown md
          @?= [ M.Heading 2 [M.Str "節"],
                M.BulletList [[M.Para [M.Str "a"], M.BulletList [[M.Para [M.Str "b"]]]], [M.Para [M.Str "c"]]],
                M.OrderedList 3 [[M.Para [M.Str "d"]], [M.Para [M.Str "e"], M.OrderedList 5 [[M.Para [M.Str "f"]]]]]
              ]
    ]
