module Main (main) where

import CborDecode (decodeDocument)
import CborExprSpec qualified
import CiteSpec qualified
import Codec.CBOR.Term (Term (..), encodeTerm)
import Codec.CBOR.Write (toStrictByteString)
import Control.Exception (ErrorCall, evaluate, try)
import Data.Bifunctor (bimap)
import Data.ByteString qualified as BS
import Data.List.NonEmpty (NonEmpty (..))
import Data.Ratio ((%))
import Data.Text (Text)
import Data.Text qualified as T
import FigureSourceSpec qualified
import FrameImageSpec qualified
import Golem.Doc.Cbor
import Golem.Doc.IR
import Golem.Doc.Validate
import Golem.Parser.AST qualified as AST
import Golem.Syntax.Span
import Golem.TestSupport.ExternalTool (needsTool)
import Golem.TestSupport.PackageDirectory (enterPackageDirectory)
import Golem.TestSupport.Skipped (defaultMainReportingSkips)
import IndexSpec qualified
import LangSpec qualified
import LinkSpec qualified
import MathSpec qualified
import NoteSpec qualified
import PathBlockSpec qualified
import ResolvedSpec qualified
import StyleRefSpec qualified
import System.Directory (findExecutable)
import System.Environment (lookupEnv)
import System.Exit (ExitCode (..))
import System.FilePath ((</>))
import System.IO.Temp (withSystemTempDirectory)
import System.Process (readProcessWithExitCode)
import TableSpec qualified
import UnconvertedSpec qualified
import Test.Tasty
import Test.Tasty.HUnit

main :: IO ()
main = enterPackageDirectory >> defaultMainReportingSkips (const tests)

sp :: SrcSpan
sp = SrcSpan (FileId 0) 0 1

-- | The external CDDL validator (golem-doc ADR 0001): GOLEM_CDDL or cddl on PATH.
cddlValidator :: IO (Maybe FilePath)
cddlValidator = do
  env <- lookupEnv "GOLEM_CDDL"
  case env of
    Just p -> pure (Just p)
    Nothing -> findExecutable "cddl"

tests :: TestTree
tests =
  testGroup "golem-doc" [unifiedTcyTests, rationalNumberTests, cbor, CborExprSpec.tests, verticalNumbers, int64Tests, LinkSpec.tests, LangSpec.tests, ResolvedSpec.tests, TableSpec.tests, UnconvertedSpec.tests, StyleRefSpec.tests, NoteSpec.tests, PathBlockSpec.tests, FrameImageSpec.tests, FigureSourceSpec.tests, CiteSpec.tests, IndexSpec.tests, MathSpec.tests, headingLevelTests, dropInitialTests]

-- | The levels of a heading are 1 to 6 (docs/adr/0188).
headingLevelTests :: TestTree
headingLevelTests =
  testGroup
    "the levels of a heading are 1 to 6 (docs/adr/0188)"
    [ testCase "Validate takes the levels 1 to 6 and rejects 0 and 7" $ do
        let errs l = map snd (validateDocument (const (Just 1)) [] (Document (FileId 0) [Block sp Nothing Nothing (Heading l noHeadingAttrs [Text sp "a"])]))
        mapM_ (\l -> (l, errs l) @?= (l, [])) [1 .. 6]
        errs 7 @?= ["見出しの階層が範囲外です: 7"]
        errs 0 @?= ["見出しの階層が範囲外です: 0"]
    ]

-- | The integers of the IR are int64 (golem-doc ADR 0006).
int64Tests :: TestTree
int64Tests =
  testGroup
    "the integers of the IR are int64 (golem-doc ADR 0006)"
    [ testGroup
        "I8: inInt64 n holds when, and only when, -2^63 <= n <= 2^63 - 1, on every target (docs/adr ADR 0247)"
        [ testCase ("I8: inInt64 " <> show n <> " is " <> show ok) (inInt64 n @?= ok)
        | (n, ok) <-
            [ (2 ^ (31 :: Int) - 1, True),
              (2 ^ (31 :: Int), True),
              (2 ^ (63 :: Int) - 1, True),
              (2 ^ (63 :: Int), False),
              (negate (2 ^ (63 :: Int)), True),
              (negate (2 ^ (63 :: Int)) - 1, False)
            ]
        ],
      testCase "root ADR 0379 I1: both readings and inline overrides survive CBOR" $ do
        let segment = RubyAnnotation [Text sp "漢"] "かん" (Just "Kan") (RubyOptions RubyAfter RubyOverhangStart (Just (RubySizeRelative (3 / 4))) (Just "start") [] [])
            input = [Ruby sp () segment]
        decodeInlines (encodeInlines input) @?= Right input,
      testCase "root ADR 0379 I1: plugin ruby rejects inconsistent sides and nonpositive sizes" $ do
        let seg = RubyAnnotation [Text sp "漢"] "かん" Nothing defaultRubyOptions
            check other opts = validateInlines (const (Just 100)) [] [Ruby sp () seg {raOtherReading = other, raOptions = opts}]
        assertBool "a reading on the other side is not empty" (not (null (check (Just "") defaultRubyOptions)))
        assertBool "a size is positive" (not (null (check Nothing defaultRubyOptions {roSize = Just (RubySizeAbsolute 0)}))),
      testCase "the ends of int64 survive the CBOR round trip" $ do
        let is = [Number sp n Nothing | n <- [2 ^ (63 :: Int) - 1, negate (2 ^ (63 :: Int))]]
        decodeInlines (encodeInlines is) @?= Right is,
      testCase "a Number of 2^63 is out of range" $
        inl (TList [TInt 9, spT, TTagged 30 (TList [TInteger (2 ^ (63 :: Int)), TInt 1]), TNull]) @?= Left outOfRange,
      testCase "a Number of -2^63 - 1 is out of range" $
        inl (TList [TInt 9, spT, TTagged 30 (TList [TInteger (negate (2 ^ (63 :: Int)) - 1), TInt 1]), TNull]) @?= Left outOfRange,
      testCase "a Number as a bignum (tag 2 and 3) is out of range" $ do
        inl (TList [TInt 9, spT, TTagged 30 (TList [TInteger (2 ^ (70 :: Int)), TInt 1]), TNull]) @?= Left outOfRange
        inl (TList [TInt 9, spT, TTagged 30 (TList [TInteger (negate (2 ^ (70 :: Int))), TInt 1]), TNull]) @?= Left outOfRange,
      testCase "the start of a span at 2^64 + 5 is not read as 5" $
        inl (TList [TInt 0, TList [TInt 0, TInteger (2 ^ (64 :: Int) + 5), TInteger (2 ^ (64 :: Int) + 6)], TString "a"]) @?= Left outOfRange,
      testCase "the other integers: @number, aki, a code line, an expression" $ do
        let big = TInteger (2 ^ (63 :: Int))
            doc body = decodeDocument (toStrictByteString (encodeTerm (TList [TInt abiVersion, TInt 0, TList [TList [spT, TNull, TNull, body]]])))
        doc (TList [TInt 1, TInt 1, TList [TNull, big, TBool False, TBool False], TList []]) @?= Left outOfRange
        doc (TList [TInt 6, TList [TNull, TNull, TNull, TNull, TBool False, TList [TList [TString "a", big, TNull, TBool False, TList [], TNull]], TBool False]]) @?= Left outOfRange
        inl (TList [TInt 18, spT, TNull, big]) @?= Left outOfRange
        inl (TList [TInt 18, spT, TList [TInt 1, big], TNull]) @?= Left outOfRange
        inl (TList [TInt 11, spT, TList [TInt 0, spT, big]]) @?= Left outOfRange,
      testCase "encoding an integer out of range is a bug of the host" $ do
        r <- try (evaluate (BS.length (encodeInlines [Number sp (2 ^ (63 :: Int)) Nothing])))
        case r of
          Left (_ :: ErrorCall) -> pure ()
          Right _ -> assertFailure "encoded"
    ]
  where
    spT = TList [TInt 0, TInt 0, TInt 1]
    inl t = decodeInlines (toStrictByteString (encodeTerm (TList [t])))
    outOfRange = "スキーマに合いません: 整数が範囲の外です"

-- | The vertical style of the numbers of a book (golem-parser ADR 0011).
verticalNumbers :: TestTree
verticalNumbers =
  testGroup
    "verticalStyleOf (golem-parser ADR 0011)"
    [ testCase "auto: two digits or fewer in tate-chu-yoko, the others in kanji" $ do
        map (verticalStyleOf (VerticalAuto StyleKanji)) [0, 9, 10, 99] @?= replicate 4 StyleTcy
        map (verticalStyleOf (VerticalAuto StyleKanji)) [100, -1] @?= [StyleKanji, StyleKanji],
      testCase "auto-digits: three digits in kanji digits" $
        verticalStyleOf (VerticalAuto StyleKanjiDigits) 100 @?= StyleKanjiDigits,
      testCase "a fixed style for every number" $
        mapM_ (\st -> map (verticalStyleOf (VerticalFixed st)) [-1, 0, 9, 99, 100, 12345] @?= replicate 6 st) [minBound .. maxBound],
      testCase "the names of [numbers] vertical" $
        map verticalNumbersNamed ["kanji", "kanji-digits", "tcy", "auto", "auto-digits"]
          @?= [VerticalFixed StyleKanji, VerticalFixed StyleKanjiDigits, VerticalFixed StyleTcy, VerticalAuto StyleKanji, VerticalAuto StyleKanjiDigits]
    ]

{- | The bodies of a block whose natural number (docs/adr ADR 0102) is the
given term: heading and list item numbers, the page of a figure, the
number of a line of code, the sp and the zw numerator of an aki.
-}
naturalFields :: [(String, Term -> Term)]
naturalFields =
  [ ("heading number", \n -> TList [TInt 1, TInt 1, attrs n, TList []]),
    ("list item number", \n -> TList [TInt 3, TList [TList [n, TList []]]]),
    ("figure page", \n -> TList [TInt 7, figure n]),
    ("code line number", \n -> TList [TInt 6, codeLine n]),
    ("aki sp", \n -> para (TList [TInt 18, zeroSpanT, TNull, n])),
    ("aki zw numerator", \n -> para (TList [TInt 18, zeroSpanT, TList [n, TInt 5], TNull]))
  ]
  where
    para i = TList [TInt 10, TNull, TList [i]]
    attrs n = TList [TNull, n, TBool False, TBool False]
    figure p = TList [TString "a.pdf", TString "a.png", TString "alt", TNull, TNull, TList [], p, TBool False, TBool False]
    codeLine n = TList [TNull, TNull, TNull, TNull, TBool False, TList [TList [TString "x", n, TNull, TBool False, TList [], TNull]], TBool False]

-- | The CBOR of a document of one block with the body.
naturalFieldDocument :: Term -> BS.ByteString
naturalFieldDocument body = toStrictByteString (encodeTerm (TList [TInt abiVersion, TInt 0, TList [TList [zeroSpanT, TNull, TNull, body]]]))

-- | The span [0, 0, 1].
zeroSpanT :: Term
zeroSpanT = TList [TInt 0, TInt 0, TInt 1]

-- | Whether a decoding failed.
isLeftE :: Either e a -> Bool
isLeftE = either (const True) (const False)

{- | The CBOR of documents the ABI does not take (root ADR 0738 I3), each
with its name: a block or an inline of a retired tag of golem-doc.cddl,
and a document of the ABI version before or after this one.
-}
rejectedDocuments :: [(String, BS.ByteString)]
rejectedDocuments =
  [("block tag " <> show t, doc [block body]) | (t, body) <- retiredBlocks]
    <> [("inline tag " <> show t, doc [block (TList [TInt 10, TNull, TList [TList [TInt t, zeroSpanT, TList [text]]]])]) | t <- [1, 2, 3, 12, 13, 15]]
    <> [("ABI version " <> show v, bytesOf (TList [TInt v, TInt 0, TList []])) | v <- [abiVersion - 1, abiVersion + 1]]
  where
    bytesOf = toStrictByteString . encodeTerm
    doc bs = bytesOf (TList [TInt abiVersion, TInt 0, TList bs])
    block body = TList [zeroSpanT, TNull, TNull, body]
    text = TList [TInt 0, zeroSpanT, TString "a"]
    retiredBlocks =
      [ (0 :: Int, TList [TInt 0, TList [text]]),
        (5, TList [TInt 5, TList [TList [TList [text]]]]),
        (9, TList [TInt 9, TList [TList [TList [text]]]])
      ]

cbor :: TestTree
cbor =
  testGroup
    "golem-doc (ADR 0001)"
    [ needsTool "cddl" cddlValidator $ \cddl ->
        testCase "the cddl CLI rejects a document of another ABI version" $ do
          exe <- cddl
          (code, _, _) <- withSystemTempDirectory "golem-doc" $ \dir -> do
            let path = dir </> "bad.cbor"
            BS.writeFile path (BS.pack [0x83, 0x01, 0x00, 0x80])
            readProcessWithExitCode exe ["--ci", "validate", "--cddl", "schema/golem-doc.cddl", "--cbor", path] ""
          assertBool "rejected" (code /= ExitSuccess),
      needsTool "cddl" cddlValidator $ \cddl ->
        testCase "root ADR 0379 I1: the schema accepts both readings and extended formatting" $ do
          exe <- cddl
          let seg = RubyAnnotation [Text sp "漢"] "かん" (Just "Kan") defaultRubyOptions {roSize = Just (RubySizeRelative (3 / 4)), roReadingKenten = [Just "dot", Nothing]}
              document = Document (FileId 0) [Block sp Nothing Nothing (Paragraph Nothing [Ruby sp () seg])]
          (code, out, err) <- withSystemTempDirectory "golem-ruby" $ \dir -> do
            let path = dir </> "ruby.cbor"
            BS.writeFile path (encodeDocument document)
            readProcessWithExitCode exe ["--ci", "validate", "--cddl", "schema/golem-doc.cddl", "--cbor", path] ""
          assertEqual (out <> err) ExitSuccess code,
      testCase "root ADR 0738 I3: retired tags and mismatched abiVersion are rejected by the decoder" $
        mapM_ (\(name, bytes) -> assertBool name (isLeftE (decodeDocument bytes))) rejectedDocuments,
      needsTool "cddl" cddlValidator $ \cddl ->
        testCase "root ADR 0738 I3: retired tags and mismatched abiVersion are rejected by the cddl CLI" $ do
          exe <- cddl
          mapM_
            ( \(name, bytes) -> do
                (code, _, _) <- withSystemTempDirectory "golem-doc" $ \dir -> do
                  let path = dir </> "rejected.cbor"
                  BS.writeFile path bytes
                  readProcessWithExitCode exe ["--ci", "validate", "--cddl", "schema/golem-doc.cddl", "--cbor", path] ""
                assertBool name (code /= ExitSuccess)
            )
            rejectedDocuments,
      testCase "small integers use their shortest form" $
        BS.length (toStrictByteString (encodeTerm (TInteger 1))) @?= 1,
      testCase "ruby inside ruby is rejected by the decoder" $ do
        let zeroSpan = TList [TInt 0, TInt 0, TInt 1]
            options = TList [TInt 0, TInt 3, TNull, TNull, TList [], TList []]
            -- a ruby: its span, base, reading, reading on the other side and options (root ADR 0511)
            ruby base = TList [TInt 4, zeroSpan, TList base, TString "よみ", TNull, options]
            inner = ruby []
            outer = ruby [inner]
            bytes = toStrictByteString (encodeTerm (TList [outer]))
        decodeInlines bytes @?= Left "ルビの中にルビがあります"
        -- the same ruby at the top level is accepted
        decodeInlines (toStrictByteString (encodeTerm (TList [inner]))) @?= Right [Ruby sp () (RubyAnnotation [] "よみ" Nothing defaultRubyOptions)]
        -- a ruby whose base has a ruby is rejected however deep the inner one is
        let deep = ruby [TList [TInt 7, zeroSpan, TString "strong", TList [inner]]]
        decodeInlines (toStrictByteString (encodeTerm (TList [deep]))) @?= Left "ルビの中にルビがあります",
      testCase "wrong ABI version is rejected" $ do
        let bytes = toStrictByteString (encodeTerm (TList [TInt 99, TInt 0, TList []]))
        decodeDocument bytes @?= Left "ABI のバージョンが異なります: 99",
      testCase "a document of ABI version 2 is rejected (docs/adr ADR 0005)" $ do
        let bytes = toStrictByteString (encodeTerm (TList [TInt 2, TInt 0, TList []]))
        decodeDocument bytes @?= Left "ABI のバージョンが異なります: 2",
      testCase "retired tags are rejected (docs/adr ADR 0005)" $ do
        let spT = TList [TInt 0, TInt 0, TInt 1]
            text = TList [TInt 0, spT, TString "a"]
            doc body = toStrictByteString (encodeTerm (TList [TInt abiVersion, TInt 0, TList [TList [spT, TNull, TNull, body]]]))
            one body = Right (Document (FileId 0) [Block sp Nothing Nothing body])
        decodeDocument (doc (TList [TInt 10, TString "verse", TList [text]])) @?= one (Paragraph (Just "verse") [Text sp "a"])
        decodeDocument (doc (TList [TInt 10, TNull, TList [text, TList [TInt 17, spT], text]])) @?= one (Paragraph Nothing [Text sp "a", LineBreak sp, Text sp "a"])
        decodeDocument (doc (TList [TInt 0, TList [text]])) @?= Left "スキーマに合いません: ブロックの種類"
        decodeDocument (doc (TList [TInt 9, TList [TList [TList [text]]]])) @?= Left "スキーマに合いません: ブロックの種類"
        mapM_
          (\t -> decodeInlines (toStrictByteString (encodeTerm (TList [TList [TInt t, spT, TList [text]]]))) @?= Left "スキーマに合いません: インラインの種類")
          [1, 2, 3],
      testCase "root ADR 0473 I1, I3: separate paragraph blocks retain all fields through CBOR" $ do
        let site = mkSpan (FileId 0)
            first = Block (site 0 5) (Just "first") (Just "en") (Paragraph Nothing [Text (site 0 5) "Alpha"])
            second = Block (site 6 10) Nothing Nothing (Paragraph (Just "lead") [Text (site 6 10) "Beta"])
            input = Document (FileId 0) [first, second]
        decodeDocument (encodeDocument input) @?= Right input
        map blockSpan (docBlocks input) @?= [site 0 5, site 6 10],
      testCase "root ADR 0473 I1: a hard line break stays inside its paragraph through CBOR" $ do
        let input = Document (FileId 0) [Block sp Nothing Nothing (Paragraph Nothing [Text sp "Alpha", LineBreak sp, Text sp "Beta"]), Block sp Nothing Nothing (Paragraph Nothing [Text sp "Gamma"])]
        decodeDocument (encodeDocument input) @?= Right input
        map snd (validateDocument (const (Just 100)) [] input) @?= [],
      testCase "line breaks only between inlines at the top of a paragraph (docs/adr ADR 0005)" $ do
        let size (FileId 0) = Just 10
            size _ = Nothing
            para st is = Document (FileId 0) [Block sp Nothing Nothing (Paragraph st is)]
            a = Text sp "a"
            br = LineBreak sp
        map snd (validateDocument size [] (para (Just "verse") [a, br, a])) @?= []
        map snd (validateDocument size [] (para Nothing [CharStyle sp "strong" [a, br, a]])) @?= ["改行は段落の最上位のインラインの間にだけ置けます"]
        map snd (validateDocument size [] (para Nothing [br, a])) @?= ["改行は段落の最上位のインラインの間にだけ置けます"]
        map snd (validateDocument size [] (para Nothing [a, br])) @?= ["改行は段落の最上位のインラインの間にだけ置けます"]
        map snd (validateDocument size [] (para Nothing [a, br, br, a])) @?= ["改行は段落の最上位のインラインの間にだけ置けます"]
        map snd (validateDocument size [] (para (Just "body") [a])) @?= ["段落スタイル body は null で表します"]
        validateInlines size [] [a, br, a] @?= ["改行は段落の最上位のインラインの間にだけ置けます"],
      testCase "the ABI version is 9 and version 8 is rejected (docs/adr/0262)" $ do
        abiVersion @?= 9
        let bytes = toStrictByteString (encodeTerm (TList [TInt 8, TInt 0, TList []]))
        decodeDocument bytes @?= Left "ABI のバージョンが異なります: 8"
        -- the next version is not accepted either
        decodeDocument (toStrictByteString (encodeTerm (TList [TInt 10, TInt 0, TList []]))) @?= Left "ABI のバージョンが異なります: 10",
      testCase "a figure with its page and rotate survives the CBOR round trip (golem-pdf ADR 0008, golem-driver ADR 0034)" $ do
        let fig = Figure (FigureFile "images/a.pdf") (Just "images/a.png") "alt" Nothing Nothing [] (Just 3) True False Nothing noPlacement
            doc = Document (FileId 1) [Block (mkSpan (FileId 1) 0 1) Nothing Nothing (FigureBlock fig)]
        decodeDocument (encodeDocument doc) @?= Right doc,
      testCase "a figure and a code block with nonumber survive the CBOR round trip (docs/adr/0200)" $ do
        let fig = Figure (FigureFile "images/a.png") Nothing "alt" Nothing Nothing [] Nothing False True Nothing noPlacement
            code = Code Nothing Nothing Nothing Nothing (Just [Text sp "例"]) False [CodeLine "a" (Just 1) Nothing False [] Nothing] True
            doc = Document (FileId 0) [Block sp Nothing Nothing (FigureBlock fig), Block sp Nothing Nothing (CodeBlock code)]
        decodeDocument (encodeDocument doc) @?= Right doc,
      testCase "nonumber on a code block without a caption is invalid (docs/adr/0200)" $ do
        let size (FileId 0) = Just 10
            size _ = Nothing
            code cap nn = Document (FileId 0) [Block sp Nothing Nothing (CodeBlock (Code Nothing Nothing Nothing Nothing cap False [] nn))]
        map snd (validateDocument size [] (code Nothing True)) @?= ["キャプションのないコードブロックは番号を持たないので、@nonumber は要りません"]
        map snd (validateDocument size [] (code (Just [Text sp "例"]) True)) @?= []
        map snd (validateDocument size [] (code Nothing False)) @?= [],
      testCase "a code block survives the CBOR round trip (golem-driver ADR 0023)" $ do
        let code =
              Code
                { codeLang = Just "haskell",
                  codeLangSpan = Nothing,
                  codeNumbers = Just True,
                  codeFile = Just "src/Main.hs",
                  codeCaption = Just [Text sp "設定の", CharStyle sp "code" [Text sp "x"]],
                  codeDiff = True,
                  codeLines =
                    [ CodeLine "a" (Just 10) (Just DiffAdded) True [1, 2] Nothing,
                      CodeLine "b" Nothing (Just DiffRemoved) False [] Nothing,
                      CodeLine "" (Just 11) (Just DiffContext) False [50] Nothing
                    ],
                  codeNoNumber = False
                }
            doc = Document (FileId 0) [Block sp (Just "l") Nothing (CodeBlock code)]
        decodeDocument (encodeDocument doc) @?= Right doc,
      testCase "a code line with and without its span survives the CBOR round trip (docs/adr/0218)" $ do
        let code = Code Nothing Nothing Nothing Nothing Nothing False [CodeLine "a" (Just 1) Nothing False [] (Just (mkSpan (FileId 0) 4 5)), CodeLine "b" (Just 2) Nothing False [] Nothing] False
            doc = Document (FileId 0) [Block sp Nothing Nothing (CodeBlock code)]
        decodeDocument (encodeDocument doc) @?= Right doc,
      testCase "a code line of five elements is not of the schema (docs/adr/0218)" $ do
        let spT = TList [TInt 0, TInt 0, TInt 1]
            codeT ls = TList [TNull, TNull, TNull, TNull, TBool False, TList ls, TBool False]
            docT ls = TList [TInt abiVersion, TInt 0, TList [TList [spT, TNull, TNull, TList [TInt 6, codeT ls]]]]
            five = TList [TString "a", TInt 1, TNull, TBool False, TList []]
            six = TList [TString "a", TInt 1, TNull, TBool False, TList [], TNull]
        decodeDocument (toStrictByteString (encodeTerm (docT [five]))) @?= Left "スキーマに合いません: コードの行"
        decodeDocument (toStrictByteString (encodeTerm (docT [six]))) @?= Right (Document (FileId 0) [Block sp Nothing Nothing (CodeBlock (Code Nothing Nothing Nothing Nothing Nothing False [CodeLine "a" (Just 1) Nothing False [] Nothing] False))]),
      testCase "the span of a code line from a plugin is checked as the other spans (docs/adr/0218)" $ do
        let size (FileId 0) = Just 10
            size _ = Nothing
            doc l = Document (FileId 0) [Block sp Nothing Nothing (CodeBlock (Code Nothing Nothing Nothing Nothing Nothing False [l] False))]
        map snd (validateDocument size [] (doc (CodeLine "a" Nothing Nothing False [] (Just (mkSpan (FileId 0) 2 20))))) @?= ["ソース位置がファイルの範囲外です"]
        map snd (validateDocument size [] (doc (CodeLine "a" Nothing Nothing False [] (Just (mkSpan (FileId 3) 0 1))))) @?= ["存在しないファイルの位置です"]
        map snd (validateDocument size [] (doc (CodeLine "a" Nothing Nothing False [] (Just (mkSpan (FileId 0) 2 3))))) @?= [],
      testCase "root ADR 0582 I1, I2, I3, root ADR 0587 I5: nested font controls round-trip spans and fallbacks" $ do
        let at i = mkSpan (FileId 0) i (i + 1)
            pick :: Inline
            pick = DirectCid sp (at 1, 1234) (at 2, "body") (at 3, "Adobe-Japan1") "葛"
            option = FontAxes sp (Just (at 4, "Semibold")) [(at 5, "wght", 650), (at 6, "opsz", 25 / 2)] [pick]
            is = [VariationGlyph sp '葛' '\xE0100' (Just "木"), OpenTypeFeatures sp [(at 7, "salt=2"), (at 8, "-liga")] (Just "A") [option]]
            fileSize (FileId 0) = Just 20
            fileSize _ = Nothing
        validateInlines fileSize [] is @?= []
        decodeInlines (encodeInlines is) @?= Right is
        let noFallback = [VariationGlyph sp '葛' '\xE0100' Nothing, OpenTypeFeatures sp [(at 7, "salt=2")] Nothing [option]]
        decodeInlines (encodeInlines noFallback) @?= Right noFallback
        validateInlines fileSize [] [VariationGlyph sp '葛' '\xE0100' (Just " ")] @?= ["代替文字は空でない文字列でなければなりません"]
        splitInitialText [pick, Text sp "body"] @?= Just ([pick], [Text sp "body"]),
      testCase "root ADR 0551: the signed kern amount round-trips in the IR" $ do
        let is = [Kern sp (-(1 / 20)), Kern sp 0, Kern sp (1 / 10)]
        decodeInlines (encodeInlines is) @?= Right is,
      testCase "aki survives the CBOR round trip as tag 18 (docs/adr ADR 0019)" $ do
        let is = [Aki sp (AkiZw (1 / 5)), Aki sp (AkiZw 0), Aki sp (AkiAbs 185795)]
        decodeInlines (encodeInlines is) @?= Right is
        let spT = TList [TInt 0, TInt 0, TInt 1]
            inl t = decodeInlines (toStrictByteString (encodeTerm (TList [t])))
        inl (TList [TInt 18, spT, TList [TInt 1, TInt 5], TNull]) @?= Right [Aki sp (AkiZw (1 / 5))]
        inl (TList [TInt 18, spT, TNull, TInt 65536]) @?= Right [Aki sp (AkiAbs 65536)]
        inl (TList [TInt 18, spT, TList [TInt 1, TInt 5], TInt 65536]) @?= Left "スキーマに合いません: インラインの種類"
        inl (TList [TInt 18, spT, TNull, TNull]) @?= Left "スキーマに合いません: 整数"
        inl (TList [TInt 18, spT, TList [TInt 1, TInt 0], TNull]) @?= Left "スキーマに合いません: アキの分母"
        inl (TList [TInt 18, spT, TList [TInt 1, TInt (-5)], TNull]) @?= Left "スキーマに合いません: アキの分母"
        -- the numerator and the denominator are read in lowest terms
        inl (TList [TInt 18, spT, TList [TInt 2, TInt 10], TNull]) @?= Right [Aki sp (AkiZw (1 / 5))],
      testCase "root ADR 0491: fill and distribute survive the CBOR round trip as tags 29 and 30" $ do
        let is = [Fill sp, Distribute sp (AkiZw 5) [Text sp "東京都"], Distribute sp (AkiAbs 65536) [Fill sp]]
        decodeInlines (encodeInlines is) @?= Right is
        let spT = TList [TInt 0, TInt 0, TInt 1]
            inl t = decodeInlines (toStrictByteString (encodeTerm (TList [t])))
        inl (TList [TInt 29, spT]) @?= Right [Fill sp]
        inl (TList [TInt 29, spT, TNull]) @?= Left "スキーマに合いません: インラインの種類"
        inl (TList [TInt 30, spT, TList [TInt 10, TInt 2], TNull, TList []]) @?= Right [Distribute sp (AkiZw 5) []]
        inl (TList [TInt 30, spT, TNull, TInt 65536, TList []]) @?= Right [Distribute sp (AkiAbs 65536) []]
        inl (TList [TInt 30, spT, TList [TInt 1, TInt 0], TNull, TList []]) @?= Left "スキーマに合いません: distribute の幅の分母"
        inl (TList [TInt 30, spT, TList [TInt 1, TInt 5], TInt 3, TList []]) @?= Left "スキーマに合いません: インラインの種類",
      testCase "root ADR 0491: a distribute of a width not greater than 0 is invalid" $ do
        let size (FileId 0) = Just 10
            size _ = Nothing
        validateInlines size [] [Fill sp, Distribute sp (AkiZw (1 / 5)) [], Distribute sp (AkiAbs 1) []] @?= []
        validateInlines size [] [Distribute sp (AkiZw 0) []] @?= ["distribute の幅が 0 以下です"]
        validateInlines size [] [Distribute sp (AkiAbs 0) []] @?= ["distribute の幅が 0 以下です"]
        validateInlines size [] [Distribute sp (AkiAbs 1) [Aki sp (AkiAbs (-1))]] @?= ["アキの量が負です"],
      testCase "a negative aki is invalid (docs/adr ADR 0019)" $ do
        let size (FileId 0) = Just 10
            size _ = Nothing
        validateInlines size [] [Aki sp (AkiZw (1 / 5)), Aki sp (AkiAbs 10)] @?= []
        validateInlines size [] [Aki sp (AkiZw (-1))] @?= ["アキの量が負です"]
        validateInlines size [] [Aki sp (AkiAbs (-1))] @?= ["アキの量が負です"],
      testCase "every kind of forced break survives the CBOR round trip (docs/adr ADR 0017)" $ do
        let d = Document (FileId 0) [Block sp Nothing Nothing (ForcedBreak k) | k <- [minBound .. maxBound]]
        decodeDocument (encodeDocument d) @?= Right d
        [minBound .. maxBound :: BreakKind] @?= [BreakPage, BreakRecto, BreakVerso, BreakColumn],
      testCase "forced breaks only at the top of a document, without a label (docs/adr ADR 0017)" $ do
        let size (FileId 0) = Just 10
            size _ = Nothing
            brk = Block sp Nothing Nothing (ForcedBreak BreakPage)
            doc = Document (FileId 0)
            msgNested = "改ページは文書の最上位にだけ置けます"
            msgLabel = "改ページはラベルを持てません"
        map snd (validateDocument size [] (doc [brk])) @?= []
        map snd (validateDocument size [] (doc [Block sp Nothing Nothing (BulletList [ListItem Nothing [brk]])])) @?= [msgNested]
        map snd (validateDocument size [] (doc [Block sp Nothing Nothing (DefList [DefGroup [[]] [[brk]]])])) @?= [msgNested]
        -- a caption holds paragraphs only (docs/adr/0144)
        map snd (validateDocument size [] (doc [Block sp Nothing Nothing (FigureBlock (Figure (FigureFile "a.png") Nothing "a" Nothing Nothing [brk] Nothing False False Nothing noPlacement))])) @?= ["図版のキャプションには段落だけを置けます"]
        map snd (validateDocument size [] (doc [Block sp (Just "x") Nothing (ForcedBreak BreakRecto)])) @?= [msgLabel],
      testCase "a caption holds paragraphs only (docs/adr/0144)" $ do
        let size (FileId 0) = Just 10
            size _ = Nothing
            fig c = Block sp Nothing Nothing (FigureBlock (Figure (FigureFile "a.png") Nothing "a" Nothing Nothing c Nothing False False Nothing noPlacement))
            par = Block sp Nothing Nothing (Paragraph Nothing [Text sp "a"])
            msg = "図版のキャプションには段落だけを置けます"
        mapM_
          ( \b -> do
              map snd (validateDocument size [] (Document (FileId 0) [fig [par, b]])) @?= [msg]
              validateBlocks size [] [fig [b]] @?= [msg]
          )
          [ fig [],
            Block sp Nothing Nothing (BulletList [ListItem Nothing [par]]),
            Block sp Nothing Nothing (CodeBlock (Code Nothing Nothing Nothing Nothing Nothing False [] False))
          ]
        map snd (validateDocument size [] (Document (FileId 0) [fig [par, par]])) @?= []
        validateBlocks size [] [fig [par]] @?= [],
      testCase "every page control survives the CBOR round trip (docs/adr ADR 0030)" $ do
        let d = Document (FileId 0) [Block sp Nothing Nothing (PageControl c) | c <- [NoBreak, NeedLines 5, AdjustLines 1, AdjustLines (-2)]]
        decodeDocument (encodeDocument d) @?= Right d,
      testCase "page controls only at the top of a document, without a label, with valid counts (docs/adr ADR 0030)" $ do
        let size (FileId 0) = Just 10
            size _ = Nothing
            ctl = Block sp Nothing Nothing (PageControl NoBreak)
            doc = Document (FileId 0)
        map snd (validateDocument size [] (doc [ctl, Block sp Nothing Nothing (PageControl (NeedLines 1)), Block sp Nothing Nothing (PageControl (AdjustLines (-1)))])) @?= []
        map snd (validateDocument size [] (doc [Block sp Nothing Nothing (BulletList [ListItem Nothing [ctl]])])) @?= ["改ページの制御は文書の最上位にだけ置けます"]
        map snd (validateDocument size [] (doc [Block sp (Just "x") Nothing (PageControl NoBreak)])) @?= ["改ページの制御はラベルを持てません"]
        map snd (validateDocument size [] (doc [Block sp Nothing Nothing (PageControl (NeedLines 0))])) @?= ["@need-lines の行数は 1 以上です"]
        map snd (validateDocument size [] (doc [Block sp Nothing Nothing (PageControl (AdjustLines 0))])) @?= ["@page-lines の増減は 0 でない整数です"],
      testCase "root ADR 0850: the body of a table of contents holds what may stand where the table does, and keeps in CBOR" $ do
        let b = Block sp Nothing Nothing
            text = b (Paragraph Nothing [Text sp "項目"])
            toc depth = b (TocBlock depth (text :| [b (ForcedBreak BreakPage), b (BlankLines 1), text]))
            size (FileId 0) = Just 10
            size _ = Nothing
            messages bs = map snd (validateDocument size [] (Document (FileId 0) bs))
        map (\d -> messages [toc d]) [1, 6] @?= [[], []]
        messages [toc 0] @?= ["目次の深さが範囲外です: 0"]
        messages [toc 7] @?= ["目次の深さが範囲外です: 7"]
        messages [b (BulletList [ListItem Nothing [toc 2]])] @?= ["改ページは文書の最上位にだけ置けます", "行アキは文書の最上位にだけ置けます"]
        let d = Document (FileId 0) [toc 2]
        decodeDocument (encodeDocument d) @?= Right d
        let spT = TList [TInt 0, TInt 0, TInt 1]
            written body = decodeDocument (toStrictByteString (encodeTerm (TList [TInt abiVersion, TInt 0, TList [TList [spT, TNull, TNull, TList [TInt 25, TInt 2, TList body]]]])))
            textT = TList [spT, TNull, TNull, TList [TInt 13, TInt 1]]
        written [textT] @?= Right (Document (FileId 0) [b (TocBlock 2 (b (BlankLines 1) :| []))])
        assertBool "an empty body" (either (const True) (const False) (written [])),
      testCase "blank lines survive the CBOR round trip as tag 13 (docs/adr ADR 0046)" $ do
        let d = Document (FileId 0) [Block sp Nothing Nothing (BlankLines n) | n <- [1, 9223372036854775807]]
            spT = TList [TInt 0, TInt 0, TInt 1]
        decodeDocument (encodeDocument d) @?= Right d
        decodeDocument (toStrictByteString (encodeTerm (TList [TInt abiVersion, TInt 0, TList [TList [spT, TNull, TNull, TList [TInt 13, TInt 2]]]])))
          @?= Right (Document (FileId 0) [Block sp Nothing Nothing (BlankLines 2)]),
      testCase "root ADR 0398 I5: named separators survive the CBOR round trip" $ do
        let d = Document (FileId 0) [Block sp Nothing Nothing (Separator "scene")]
        decodeDocument (encodeDocument d) @?= Right d,
      testCase "blank lines only at the top of a document, without a label, of one line or more (docs/adr ADR 0046)" $ do
        let size (FileId 0) = Just 10
            size _ = Nothing
            blank = Block sp Nothing Nothing (BlankLines 1)
            doc = Document (FileId 0)
        map snd (validateDocument size [] (doc [blank, Block sp Nothing Nothing (BlankLines 3)])) @?= []
        map snd (validateDocument size [] (doc [Block sp Nothing Nothing (BlankLines 0)])) @?= ["行アキの行数は 1 以上です"]
        map snd (validateDocument size [] (doc [Block sp Nothing Nothing (BulletList [ListItem Nothing [blank]])])) @?= ["行アキは文書の最上位にだけ置けます"]
        map snd (validateDocument size [] (doc [Block sp (Just "x") Nothing (BlankLines 1)])) @?= ["行アキはラベルを持てません"],
      testCase "trailing bytes are rejected" $
        decodeInlines (encodeInlines [] <> "\0") @?= Left "CBOR の後に余分なバイト列があります",
      testCase "an enumeration out of its range is rejected (forced breaks)" $ do
        let spT = TList [TInt 0, TInt 0, TInt 1]
            doc body = decodeDocument (toStrictByteString (encodeTerm (TList [TInt abiVersion, TInt 0, TList [TList [spT, TNull, TNull, body]]])))
        doc (TList [TInt 11, TInt 3]) @?= Right (Document (FileId 0) [Block sp Nothing Nothing (ForcedBreak BreakColumn)])
        doc (TList [TInt 11, TInt 4]) @?= Left "スキーマに合いません: 列挙の範囲"
        doc (TList [TInt 11, TInt (-1)]) @?= Left "スキーマに合いません: 列挙の範囲",
      -- docs/adr ADR 0102
      testCase "the fields of natural numbers reject -1" $ do
        let doc = decodeDocument . naturalFieldDocument
            accepted r = assertBool (show r) (either (const False) (const True) r)
        mapM_
          ( \(name, mk) -> do
              accepted (doc (mk (TInt 1)))
              assertBool name (either (const True) (const False) (doc (mk (TInt (-1)))))
          )
          naturalFields,
      -- the audit of 2026-10-28, F-10: the schema rejects them too
      needsTool "cddl" cddlValidator $ \cddl ->
        testCase "the cddl CLI rejects -1 in the fields of natural numbers, and takes 1" $ do
          exe <- cddl
          let validate bs = withSystemTempDirectory "golem-doc" $ \dir -> do
                let path = dir </> "doc.cbor"
                BS.writeFile path bs
                (code, _, _) <- readProcessWithExitCode exe ["--ci", "validate", "--cddl", "schema/golem-doc.cddl", "--cbor", path] ""
                pure code
          mapM_
            ( \(name, mk) -> do
                validate (naturalFieldDocument (mk (TInt 1))) >>= (@?= ExitSuccess)
                code <- validate (naturalFieldDocument (mk (TInt (-1))))
                assertBool name (code /= ExitSuccess)
            )
            naturalFields,
      needsTool "cddl" cddlValidator $ \cddl ->
        testCase "the cddl CLI takes a code line with its span or null, not one of five elements (docs/adr/0218)" $ do
          exe <- cddl
          let validate bs = withSystemTempDirectory "golem-doc" $ \dir -> do
                let path = dir </> "doc.cbor"
                BS.writeFile path bs
                (code, _, _) <- readProcessWithExitCode exe ["--ci", "validate", "--cddl", "schema/golem-doc.cddl", "--cbor", path] ""
                pure code
              codeDoc l = encodeDocument (Document (FileId 0) [Block sp Nothing Nothing (CodeBlock (Code Nothing Nothing Nothing Nothing Nothing False [l] False))])
              spT = TList [TInt 0, TInt 0, TInt 1]
              five = toStrictByteString (encodeTerm (TList [TInt abiVersion, TInt 0, TList [TList [spT, TNull, TNull, TList [TInt 6, TList [TNull, TNull, TNull, TNull, TBool False, TList [TList [TString "a", TInt 1, TNull, TBool False, TList []]], TBool False]]]]]))
          validate (codeDoc (CodeLine "a" (Just 1) Nothing False [] (Just sp))) >>= (@?= ExitSuccess)
          validate (codeDoc (CodeLine "a" (Just 1) Nothing False [] Nothing)) >>= (@?= ExitSuccess)
          code <- validate five
          assertBool "five elements" (code /= ExitSuccess),
      testCase "a span that ends before it starts, or starts before 0, is rejected" $ do
        let inl t = decodeInlines (toStrictByteString (encodeTerm (TList [t])))
        inl (TList [TInt 0, TList [TInt 0, TInt 3, TInt 3], TString "a"]) @?= Right [Text (SrcSpan (FileId 0) 3 3) "a"]
        inl (TList [TInt 0, TList [TInt 0, TInt 3, TInt 2], TString "a"]) @?= Left "スキーマに合いません: 位置の範囲"
        inl (TList [TInt 0, TList [TInt 0, TInt (-1), TInt 2], TString "a"]) @?= Left "スキーマに合いません: 位置の範囲",
      testCase "validation: spans, deferred expressions, index levels" $ do
        let size (FileId 0) = Just 10
            size _ = Nothing
            e = DeferredExpr (AST.Located sp (AST.EVar ["doc", "chapters", "count"]))
        validateInlines size [] [Text (SrcSpan (FileId 0) 5 20) "x"] @?= ["ソース位置がファイルの範囲外です"]
        validateInlines size [] [Deferred sp e] @?= ["プラグインが新しい遅延式を作っています"]
        validateInlines size [e] [Deferred sp e] @?= []
        validateInlines size [] [IndexMark sp (IndexEntry [[Text sp "a"], [Text sp "b"], [Text sp "c"]] ["a", "b", "c"] IndexPoint)] @?= ["索引の項目の段の数が不正です"]
    ]

rationalNumberTests :: TestTree
rationalNumberTests =
  testGroup
    "root ADR 0478 rational Number CBOR"
    [ testCase "root ADR 0478 I6: IR validation also rejects out-of-range numerator and denominator" $ do
        let invalid q = validateInlines (const (Just 1)) [] [Number sp q Nothing]
        assertBool "numerator" (not (null (invalid (2 ^ (63 :: Int)))))
        assertBool "denominator" (not (null (invalid (1 % (2 ^ (63 :: Int)))))),
      testCase "root ADR 0478 I3: integers also encode as canonical rational tag 30" $
        encodeInlines [Number sp 1 Nothing] @?= wire (TTagged 30 (TList [TInt 1, TInt 1])),
      testCase "root ADR 0478 I3: a fraction decodes exactly" $
        case decodeInlines (wire (TTagged 30 (TList [TInt 1, TInt 3]))) of
          Right [Number _ n Nothing] -> toRational n @?= 1 % 3
          other -> assertFailure (show other),
      testCase "root ADR 0478 I6: reject old integer payload" $
        assertBool "old Number integer is not the new ABI" (rejected (TInt 1)),
      testCase "root ADR 0478 I6: reject invalid rational payloads" $
        mapM_
          (\t -> assertBool (show t) (rejected t))
          [TTagged 30 (TList [TInt 1, TInt 0]), TTagged 30 (TList [TInt 1, TInt (-1)]), TTagged 30 (TList [TInt 2, TInt 4]), TTagged 30 (TList [TInteger (2 ^ (63 :: Int)), TInt 1])]
    ]
  where
    wire value = toStrictByteString (encodeTerm (TList [TList [TInt 9, TList [TInt 0, TInt 0, TInt 1], value, TNull]]))
    rejected value = case decodeInlines (wire value) of Left _ -> True; Right _ -> False

unifiedTcyTests :: TestTree
unifiedTcyTests =
  testGroup
    "root ADR 0479 common TCY CBOR"
    [ testCase "root ADR 0479 I4: literal payload preserves leading zeroes" $ roundtrip (TList [TInt 0, TString "001"]),
      testCase "root ADR 0479 I4: numeric payload preserves an exact rational" $ roundtrip (TList [TInt 1, TTagged 30 (TList [TInt 1, TInt 3])]),
      testCase "root ADR 0479 I4: legacy tag 8 string payload is rejected" $ rejected (wire (TString "001")),
      testCase "root ADR 0479 I4: malformed numeric TCY is rejected" $
        mapM_ (rejected . wire . TList . (TInt 1 :) . pure) [TString "0.1", TTagged 30 (TList [TInt 1, TInt 0]), TTagged 30 (TList [TInt 2, TInt 4]), TTagged 30 (TList [TInteger 9223372036854775808, TInt 1])],
      testCase "root ADR 0479 I3: Number with StyleTcy is rejected" $
        rejected (toStrictByteString (encodeTerm (TList [TList [TInt 9, spT, TTagged 30 (TList [TInt 1, TInt 1]), TInt 2]])))
    ]
  where
    spT = TList [TInt 0, TInt 0, TInt 1]
    wire value = toStrictByteString (encodeTerm (TList [TList [TInt 8, spT, value]]))
    roundtrip value = case decodeInlines (wire value) of
      Right nodes -> encodeInlines nodes @?= wire value
      Left e -> assertFailure (show e)
    rejected value = case decodeInlines value of Left _ -> pure (); Right nodes -> assertFailure (show nodes)

-- | The shared first-grapheme boundary of PDF, HTML and diagnostics (root ADR 0465).
dropInitialTests :: TestTree
dropInitialTests =
  testGroup
    "root ADR 0465 initial grapheme"
    [ testCase "root ADR 0465 I1: empty text has no drop cap" $ do
        result [] @?= Nothing
        result [Text sp ""] @?= Nothing,
      testCase "root ADR 0465 I2: only the first grapheme is split off" $
        result [Text sp "あいう"] @?= Just ("あ", "いう"),
      testCase "root ADR 0465 I2: combining marks remain with their base" $
        result [Text sp "a\x0301\&b"] @?= Just ("a\x0301", "b"),
      testCase "root ADR 0465 I2: a grapheme crosses an inline style boundary" $
        result [Text sp "a", CharStyle sp "accent" [Text sp "\x0301\&b"]] @?= Just ("a\x0301", "b"),
      testCase "root ADR 0465 I2: an emoji ZWJ sequence remains one initial" $
        result [Text sp "👩", CharStyle sp "accent" [Text sp "\x200D\&💻b"]] @?= Just ("👩\x200D\&💻", "b"),
      testCase "root ADR 0465 I5: ruby and tate-chu-yoko are not text initials" $ do
        result [Ruby sp () (RubyAnnotation [Text sp "漢"] "かん" Nothing defaultRubyOptions), Text sp "後"] @?= Nothing
        result [Tcy sp (TcyLiteral "12"), Text sp "月"] @?= Nothing,
      testCase "root ADR 0465 I5: references remain non-text after they resolve" $ do
        result [Ref sp RefTitle "h"] @?= Nothing
        result [Resolved sp RefTitle "h" [Text sp "題"]] @?= Nothing,
      testCase "root ADR 0465 I2: text wrappers are copied on both parts" $ do
        case splitInitialText [CharStyle sp "lead" [Text sp "abc"]] of
          Just ([CharStyle _ a _], [CharStyle _ b _]) -> (a, b) @?= ("lead", "lead")
          other -> assertFailure (show (other :: Maybe ([Inline], [Inline])))
    ]
  where
    result :: [Inline] -> Maybe (Text, Text)
    result xs = bimap textOf textOf <$> splitInitialText xs
    textOf =
      T.concat
        . map
          ( \case
              Text _ t -> t
              CharStyle _ _ ys -> textOf ys
              Color _ _ ys -> textOf ys
              Lang _ _ ys -> textOf ys
              Link _ _ ys -> textOf ys
              Resolved _ _ _ ys -> textOf ys
              Kenten _ _ ys -> textOf ys
              _ -> ""
          )
