-- | Math and theorem IR nodes in the plugin ABI (root ADR 0700, root ADR 0723).
module MathSpec (tests) where

import CborDecode (decodeDocument)
import Codec.CBOR.Term (Term (..), encodeTerm)
import Codec.CBOR.Write (toStrictByteString)
import Data.ByteString (ByteString)
import Data.Map.Strict qualified as Map
import Data.Ratio ((%))
import Golem.Doc.Cbor
import Golem.Doc.IR
import Golem.Doc.Validate
import Golem.Syntax.Span
import Test.Tasty
import Test.Tasty.HUnit

sp :: SrcSpan
sp = SrcSpan (FileId 0) 0 1

spT :: Term
spT = TList [TInt 0, TInt 0, TInt 1]

docBytes :: [Term] -> ByteString
docBytes bodies =
  toStrictByteString (encodeTerm (TList [TInt abiVersion, TInt 0, TList [TList [spT, TNull, TNull, b] | b <- bodies]]))

inlBytes :: Term -> ByteString
inlBytes t = toStrictByteString (encodeTerm (TList [t]))

display :: Inline
display = DisplayMath sp (Just "eq:d") (MathBlockBody "x" "" [MathRow sp "x" [MathAtom "x"] False Nothing Nothing])

tests :: TestTree
tests =
  testGroup
    "math and theorem nodes (root ADR 0700, root ADR 0723)"
    [ testCase "root ADR 0700 I1: preserve existing document nodes" $ do
        let nodes =
              [ Kern sp (1 % 4),
                VariationGlyph sp '葛' '\xE0100' Nothing,
                DirectCid sp (sp, 123) (sp, "body") (sp, "Adobe-Japan1") "葛",
                OpenTypeFeatures sp [(sp, "smcp")] Nothing [Text sp "a"],
                FontAxes sp (Just (sp, "Bold")) [(sp, "wght", 700 % 1)] [Text sp "b"]
              ]
            doc = Document (FileId 0) [Block sp Nothing Nothing (Paragraph Nothing nodes)]
        decodeDocument (encodeDocument doc) @?= Right doc,
      testCase "root ADR 0700 I2: round trip math and theorem nodes across SDKs" $ do
        let scriptExpr = MathScript (MathAtom "x") Nothing (Just (MathAtom "2"))
            inlineMath = MathInline sp "x^2" scriptExpr
            alignBlock =
              Block
                sp
                (Just "eq:align")
                Nothing
                ( MathBlock
                    ( MathBlockBody
                        "a &= b \\\\\n  &= c"
                        "align"
                        [ MathRow sp "a &= b" [MathAtom "a", MathAtom "b"] True (Just "(1)") (Just "eq:first"),
                          MathRow sp "  &= c" [MathSeq [], MathAtom "c"] False Nothing Nothing
                        ]
                    )
                )
            theoremNoNum =
              Block
                sp
                (Just "thm:1")
                (Just "ja")
                ( TheoremBlock
                    (StyleRef "theorem" (Map.singleton "indent" (StyleWord "0")))
                    (TheoremHead (Just (TheoremTitle "定理" Nothing)) True)
                    [inlineMath]
                )
            doc =
              Document
                (FileId 0)
                [ Block sp Nothing Nothing (Paragraph Nothing [inlineMath]),
                  alignBlock,
                  theoremNoNum
                ]
        decodeDocument (encodeDocument doc) @?= Right doc
        validateDocument (const (Just 10)) [] doc @?= [],
      testCase "root ADR 0700 I3: reject malformed math and theorem nodes" $ do
        -- tag 36 in block-body position
        assertBool "tag 36 in block-body" (isLeft (decodeDocument (docBytes [TList [TInt 36, spT, TInt 0, TList [TInt 1, TInt 1], TNull, TList []]])))
        -- MathOp with integer operation name
        assertBool "integer op name" (isLeft (decodeInlines (inlBytes (TList [TInt 37, spT, TString "x", TList [TInt 2, TInt 42, TList []]]))))
        -- MathBlock with empty rows
        assertBool "empty math rows" (isLeft (decodeDocument (docBytes [TList [TInt 37, TString "x", TString "equation", TList []]])))
        -- MathRow with empty cells
        assertBool
          "empty math cells"
          ( isLeft
              ( decodeDocument
                  ( docBytes
                      [ TList
                          [ TInt 37,
                            TString "x",
                            TString "equation",
                            TList [TList [spT, TString "x", TList [], TBool True, TNull, TNull]]
                          ]
                      ]
                  )
              )
          ),
      testCase "root ADR 0723 I1: distinguish regex box tag 36 and math-inline tag 37" $ do
        let boxed = Boxed sp (InlineBox BoxFit (2 % 1) (Just 100)) [Text sp "AB"]
            math = MathInline sp "x+y" (MathOp "+" [MathAtom "x", MathAtom "y"])
            doc = Document (FileId 0) [Block sp Nothing Nothing (Paragraph Nothing [boxed, math])]
        decodeDocument (encodeDocument doc) @?= Right doc
        validateDocument (const (Just 10)) [] doc @?= [],
      testCase "root ADR 0723 I2, I3: round trip and reject misplaced math tags" $ do
        let mathBlockTerm = TList [TInt 37, TString "x", TString "equation", TList [TList [spT, TString "x", TList [TList [TInt 0, TString "x"]], TBool True, TNull, TNull]]]
            mathInlineTerm = TList [TInt 37, spT, TString "x", TList [TInt 0, TString "x"]]
            theoremTerm = TList [TInt 38, TString "theorem", TList [TString "定理", TNull, TBool False], TList []]
        -- block-body position with math-inline shape
        assertBool "math-inline in block-body" (isLeft (decodeDocument (docBytes [mathInlineTerm])))
        -- inline-no-ruby position with math-block-body shape
        assertBool "math-block-body in inline-no-ruby" (isLeft (decodeInlines (inlBytes mathBlockTerm)))
        -- inline-no-ruby position with theorem-body tag 38
        assertBool "theorem-body in inline-no-ruby" (isLeft (decodeInlines (inlBytes theoremTerm)))
        -- valid block-body 37 and 38 succeed
        assertBool "valid math-block-body" (not (isLeft (decodeDocument (docBytes [mathBlockTerm]))))
        assertBool "valid theorem-body" (not (isLeft (decodeDocument (docBytes [theoremTerm])))),
      testCase "root ADR 0783 I4: a displayed formula round trips in a paragraph and a theorem paragraph" $ do
        let doc =
              Document
                (FileId 0)
                [ Block sp Nothing Nothing (Paragraph Nothing [Text sp "a", display, Text sp "b"]),
                  Block sp Nothing Nothing (TheoremBlock "proof" (TheoremHead (Just (TheoremTitle "証明" Nothing)) True) [display])
                ]
        decodeDocument (encodeDocument doc) @?= Right doc
        validateDocument (const (Just 10)) [] doc @?= [],
      testCase "root ADR 0786 I12: a picture in the line round trips everywhere an inline goes" $ do
        let line a b = LocatedText (SrcSpan (FileId 0) a b)
            pictures =
              [ TikzInline sp "図 \"a\"" [line 0 1 "\\draw (0,0);", line 1 1 ""] (Just (line 0 0 "scale=2")),
                TikzInline sp "" [] Nothing
              ]
            block = Block sp Nothing Nothing
            doc =
              Document
                (FileId 0)
                [ block (Paragraph Nothing (pictures <> [CharStyle sp "strong" pictures, Note sp 1 Nothing [block (Paragraph Nothing pictures)]])),
                  block (Heading 1 (HeadingAttrs (Just pictures) Nothing False False) pictures)
                ]
        decodeDocument (encodeDocument doc) @?= Right doc
        validateDocument (const (Just 1)) [] doc @?= []
        assertBool "a span out of the file" (not (null (validateDocument (const (Just 1)) [] (Document (FileId 0) [block (Paragraph Nothing [TikzInline sp "" [line 0 9 "x"] Nothing])]))))
        fmap encodeInlines (either (const Nothing) Just (decodeInlines (inlBytes (TList [TInt 53, spT, TString "a", TList [TInt 0, TList [TList [spT, TString "x"]], TNull]])))) @?= Just (encodeInlines [TikzInline sp "a" [LocatedText sp "x"] Nothing]),
      testCase "root ADR 0783 I4: a displayed formula anywhere else is an error of the IR" $ do
        let messages bs = map snd (validateDocument (const (Just 10)) [] (Document (FileId 0) [Block sp Nothing Nothing b | b <- bs]))
            figure = Figure (FigureFile "a.svg") Nothing "" Nothing Nothing [paragraph] Nothing False False Nothing noPlacement
            only = ["ディスプレイの数式は段落の直下にだけ置けます"]
            paragraph = Block sp Nothing Nothing (Paragraph Nothing [display])
        messages [Heading 1 noHeadingAttrs [display]] @?= only
        messages [Paragraph Nothing [CharStyle sp "a" [display]]] @?= only
        messages [Paragraph Nothing [Note sp 1 Nothing [paragraph]]] @?= only
        messages [FrameBlock "f" [paragraph]] @?= only
        messages [DefList [DefGroup [[display]] []]] @?= only
        messages [BulletList [ListItem Nothing [paragraph]], QuoteBlock [paragraph]] @?= []
        messages [FigureBlock figure] @?= only,
      testCase "root ADR 0783 I4: line breaks are between the inlines of one part of the text" $ do
        let messages is = map snd (validateDocument (const (Just 10)) [] (Document (FileId 0) [Block sp Nothing Nothing (Paragraph Nothing is)]))
        messages [Text sp "a", LineBreak sp, Text sp "b", display, Text sp "c"] @?= []
        length (messages [Text sp "a", LineBreak sp, display, Text sp "c"]) @?= 1,
      testCase "root ADR 0783 I5: a paragraph that goes on with a theorem round trips, and no plugin may make one" $ do
        let doc = Document (FileId 0) [Block sp Nothing Nothing (TheoremBlock "proof" (TheoremHead Nothing True) [Text sp "a"])]
        decodeDocument (encodeDocument doc) @?= Right doc
        map snd (validateDocument (const (Just 10)) [] doc) @?= ["頭書きのない定理の段落は文書の組み立てだけが作ります"]
    ]
  where
    isLeft (Left _) = True
    isLeft (Right _) = False
