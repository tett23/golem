{- | The sample library of .emet functions (../../examples/driver/emet-samples):
twenty functions an editor or an operator of a Japanese book would write,
of every kind. The book builds without diagnostics, its plain text shows
what each function gives, and the IR has what the text does not show.
-}
module EmetSamplesSpec (emetSamplesTests) where

import Data.ByteString qualified as BS
import Data.Map.Strict qualified as Map
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Data.Text.IO qualified as TIO
import Golem.Assemble.Plain (inlineText)
import Golem.Doc.IR
import Golem.Driver
import Golem.Eval.File.Context (EvalResult (..))
import Golem.Project (Project (..), ProjectFailure (..), SourceFile (..))
import Golem.Syntax
import Support (copyTree)
import System.Directory (copyFile)
import System.FilePath ((</>))
import System.IO.Temp (withSystemTempDirectory)
import Test.Tasty
import Test.Tasty.HUnit

emetSamplesTests :: TestTree
emetSamplesTests =
  testGroup
    "the sample library of .emet functions (fixtures/emet-samples)"
    [ testCase "the book builds without diagnostics, and its plain text shows what each function gives" $
        withSamples $ \tmp -> do
          r <- build (defaultOptions tmp)
          map diagCode (brDiagnostics r) @?= []
          mapM_
            ( \(name, expected) -> do
                got <- TE.decodeUtf8 <$> BS.readFile (tmp </> "build" </> "text" </> "horizontal" </> name)
                T.lines got @?= expected
            )
            plainTexts,
      testCase "the IR of the functions whose output the plain text does not show" $
        withSamples $ \tmp -> do
          e <- evaluateProject Dev tmp >>= either (\f -> assertFailure (show (pfDiagnostics f)) >> fail "unreachable") pure
          map diagCode (evDiagnostics e) @?= []
          let numbers = inlinesOf (blocksOf e "numbers.gm")
              text = blocksOf e "text.gm"
              blocks = blocksOf e "blocks.gm"
              filters = blocksOf e "filters.gm"
          -- 7. auto-tcy: two digits as tate-chu-yoko
          [t | Tcy _ t <- numbers] @?= [TcyLiteral "12"]
          -- 9. unit: a quarter-em aki between the value and the unit
          [a | Aki _ a <- numbers] @?= [AkiZw 0.25]
          -- 6. mono: a ruby a character (root ADR 0511)
          [segment a | Ruby _ _ a <- inlinesOf text] @?= [("漢", "かん"), ("字", "じ")]
          -- 10. see: a reference to the page of a label
          [(k, l) | Ref _ k l <- inlinesOf text] @?= [(RefPage, "terms")]
          [l | Block _ (Just l) Nothing _ <- text] @?= ["terms"]
          -- 11. term: an index entry with its reading, and the index
          [(map (foldMap inlineText) (ieTerms i), ieReadings i) | IndexMark _ i <- inlinesOf text] @?= [(["組版"], ["くみはん"])]
          [() | Block _ _ _ (ChannelOutput IndexOutput) <- text] @?= [()]
          -- 12. box: the title and the body in their paragraph styles
          [(s, plainOf is) | Block _ _ _ (Paragraph s is) <- blocks]
            @?= [ (Just "box-title", "【注意】"),
                  (Just "box", "刷り直しのたびに奥付を確かめます。"),
                  (Just "box-title", "【コラム】"),
                  (Just "box", "活版の時代には、組版は職人の仕事でした。")
                ]
          -- 13. glossary: a definition list whose terms have ruby
          [[segment a | [Ruby _ _ a] <- ts] | Block _ _ _ (DefList gs) <- blocks, DefGroup ts _ <- gs]
            @?= [[("組版", "くみはん")], [("禁則", "きんそく")], [("校正", "こうせい")]]
          -- 14. price-table: the numeric columns aligned right
          [as | Block _ _ _ (TableBlock Table {tableAligns = as}) <- blocks] @?= [[AlignDefault, AlignRight, AlignRight]]
          -- 15. checklist: a bullet list of four items
          [length items | Block _ _ _ (BulletList items) <- blocks] @?= [4]
          -- 18. first-ruby: the first occurrence of each word, the longest word first
          [segment a | Ruby _ _ a <- inlinesOf filters]
            @?= [("薔薇", "ばら"), ("檸檬水", "れもんすい"), ("檸檬", "れもん"), ("苺", "いちご")]
          -- 20. halfwidth: the code block is left alone
          [map clText (codeLines c) | Block _ _ _ (CodeBlock c) <- filters] @?= [["ＧＯＬＥＭ"]],
      testCase "root ADR 0694 I1: horizontal leaves the document unchanged" $
        withDigitTcySample "horizontal" $
          \original filtered -> filtered @?= original,
      testCase "root ADR 0694 I2, I3: only isolated two-digit text in vertical prose" $
        withDigitTcySample "vertical" $ \original filtered -> do
          case drop 1 filtered of
            firstBlock@(Block _ _ _ (Paragraph firstStyle first)) : Block _ _ _ (Paragraph secondStyle second) : _ -> do
              firstStyle @?= Just (StyleRef "example" Map.empty)
              secondStyle @?= Just (StyleRef "example" (Map.singleton "indent" (StyleWord "1zw")))
              pieces first @?= [Left "第", Right "12", Left "回、", Right "09", Left "巻"]
              pieces second
                @?= [Left "1、123、3.14、x86、2026/12、１２、１12、+12、12%、ab_12、12:30、12-34、12,345、", Right "12", Left "時", Right "30", Left "分"]
              blockLabel firstBlock @?= Just "round"
              blockLang firstBlock @?= Just "ja"
            _ -> assertFailure "expected two top-level prose paragraphs after the heading"
          let paragraphMetadata = map (\b -> (blockSpan b, blockLabel b, blockLang b)) . take 2 . drop 1
          paragraphMetadata filtered @?= paragraphMetadata original
          take 1 filtered @?= take 1 original
          drop 3 filtered @?= drop 3 original,
      testCase "root ADR 0695 I1: the auto-tcy-digits sample keeps the rule row of its | table" $ do
        let ruleRows bs = [(tableStyleName t, tableRuleRow t) | Block _ _ _ (TableBlock t) <- bs]
        withDigitTcySample "horizontal" $ \original filtered -> do
          ruleRows original @?= [(Nothing, True)]
          ruleRows filtered @?= ruleRows original
        withDigitTcySample "vertical" $ \original filtered -> do
          ruleRows original @?= [(Nothing, True)]
          ruleRows filtered @?= ruleRows original
    ]

{- | Evaluates the sample of auto-tcy-digits with the writing mode given,
without and with the filter, and passes the blocks of the manuscript of
both to the check.
-}
withDigitTcySample :: Text -> ([Block] -> [Block] -> Assertion) -> Assertion
withDigitTcySample mode checkBlocks = withSystemTempDirectory "golem-emet-digit-tcy" $ \tmp -> do
  copyTree "../../examples/driver/emet-samples/auto-tcy-digits" tmp
  copyFile "../../extensions/auto-tcy-digits.emet" (tmp </> "auto-tcy-digits.emet")
  let manifest = tmp </> "manifest.toml"
      style = tmp </> "style.toml"
      evaluateBlocks = do
        e <- evaluateProject Dev tmp >>= either (assertFailure . show . pfDiagnostics) pure
        evDiagnostics e @?= []
        pure (blocksOf e "sample.gm")
  styleSource <- TIO.readFile style
  TIO.writeFile style (T.replace "\"vertical\"" ("\"" <> mode <> "\"") styleSource)
  configured <- TIO.readFile manifest
  TIO.writeFile manifest (fst (T.breakOn "\n[[filters]]\n" configured))
  original <- evaluateBlocks
  TIO.writeFile manifest configured
  filtered <- evaluateBlocks
  checkBlocks original filtered

-- | The text and the tate-chu-yoko of a paragraph, in order.
pieces :: [Inline] -> [Either Text Text]
pieces = map $ \case
  Text _ input -> Left input
  Tcy _ (TcyLiteral digits) -> Right digits
  inline -> Left (T.pack (show inline))

withSamples :: (FilePath -> IO a) -> IO a
withSamples k = withSystemTempDirectory "golem-emet-samples" $ \tmp -> do
  copyTree "../../examples/driver/emet-samples" tmp
  k tmp

-- | The lines of the plain text of each chapter, set horizontally.
plainTexts :: [(FilePath, [Text])]
plainTexts =
  [ ( "numbers.txt",
      [ "1\12288数",
        "",
        "税込みの価格は2178円です。",
        "",
        "総額は1,234,567円です。",
        "",
        "漢数字は千二百三十四、二万、二〇二六です。",
        "",
        "丸数字は③、⑳、(21)です。",
        "",
        "縦中横は12、二千二十六です。",
        "",
        "寸法は10mmです。",
        "",
        "範囲はpp. 12–15とp. 12です。"
      ]
    ),
    ( "dates.txt",
      [ "2\12288日付",
        "",
        "今年は令和八年、改元の年は令和元年、平成元年は平成元年一月八日、その前日は昭和六十四年一月七日です。",
        "",
        "発行日は2026年11月6日です。日付でない文字列は近刊のままです。"
      ]
    ),
    ( "text.txt",
      [ "3\12288文字",
        "",
        "漢字（かんじ）には一字ずつルビを付けます。",
        "",
        "この節は原稿用紙で1枚、8字です。",
        "",
        "組版の語は索引に載ります。",
        "",
        "用語は→ p.「文字」を見てください。"
      ]
    ),
    ( "blocks.txt",
      [ "4\12288ブロック",
        "",
        "【注意】",
        "",
        "刷り直しのたびに奥付を確かめます。",
        "",
        "【コラム】",
        "",
        "活版の時代には、組版は職人の仕事でした。",
        "",
        "組版（くみはん）",
        "\12288文字と図版をページに配置すること。",
        "禁則（きんそく）",
        "\12288行頭や行末に置けない文字を避ける規則。",
        "校正（こうせい）",
        "\12288校正刷りを原稿と突き合わせて誤りを正すこと。",
        "",
        "品名\t部数\t単価",
        "四六判並製\t3,000\t1,980",
        "A5判上製\t500\t12,800",
        "文庫\t20,000\t880",
        "",
        "・☐ 初校",
        "・☐ 再校",
        "・☐ 索引",
        "・☐ 奥付"
      ]
    ),
    ( "filters.txt",
      [ "5\12288フィルタ",
        "",
        "薔薇（ばら）の花と檸檬水（れもんすい）。薔薇も檸檬（れもん）も好きです。",
        "",
        "・檸檬の木と苺（いちご）の畑",
        "",
        "ここに書いてください。それはできる。",
        "",
        "GOLEM\12288" <> "2026年版を使います。",
        "",
        "ＧＯＬＥＭ"
      ]
    )
  ]

-- | The blocks of a file of the project.
blocksOf :: Evaluated -> FilePath -> [Block]
blocksOf e path = concat [docBlocks (erDocument r) | (fid, sf) <- Map.toList (projectSources (evProject e)), sfPath sf == path, Just r <- [Map.lookup fid (evResults e)]]

-- | Every inline of the blocks, in paragraphs, lists, definition lists and tables, and the inlines in them.
inlinesOf :: [Block] -> [Inline]
inlinesOf = concatMap (\(Block _ _ _ b) -> inBody b)
  where
    inBody = \case
      Paragraph _ is -> deep is
      Heading _ _ is -> deep is
      BulletList items -> concatMap (inlinesOf . itemBlocks) items
      OrderedList items -> concatMap (inlinesOf . itemBlocks) items
      DefList gs -> concat [concatMap deep ts <> concatMap inlinesOf ds | DefGroup ts ds <- gs]
      TableBlock Table {tableHeader = h, tableRows = rows} -> concatMap deep h <> concatMap (concatMap deep) rows
      _ -> []
    deep = concatMap (\i -> i : children i)
    children = \case
      Kenten _ _ xs -> deep xs
      Color _ _ xs -> deep xs
      CharStyle _ _ xs -> deep xs
      Note _ _ _ bs -> concatMap deep (noteParagraphs bs)
      Sidenote _ _ _ bs -> concatMap deep (noteParagraphs bs)
      _ -> []

-- | The base and the reading of a ruby.
segment :: RubyAnnotation -> (Text, Text)
segment a = (T.concat [t | Text _ t <- raBase a], raReading a)

plainOf :: [Inline] -> Text
plainOf is = T.concat [t | Text _ t <- is]
