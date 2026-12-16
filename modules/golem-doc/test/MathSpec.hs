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
                    (TheoremHead "定理" Nothing True)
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
        assertBool "valid theorem-body" (not (isLeft (decodeDocument (docBytes [theoremTerm]))))
    ]
  where
    isLeft (Left _) = True
    isLeft (Right _) = False
