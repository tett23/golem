module FigureSourceSpec (tests) where

import CborDecode (decodeDocument)
import Codec.CBOR.Term (Term (..), encodeTerm)
import Codec.CBOR.Write (toStrictByteString)
import Data.Text (Text)
import Golem.Doc.Cbor (encodeDocument)
import Golem.Doc.IR
import Golem.Syntax.Span (FileId (..), SrcSpan (..))
import Test.Tasty
import Test.Tasty.HUnit

sp :: SrcSpan
sp = SrcSpan (FileId 0) 10 25

spOpt :: SrcSpan
spOpt = SrcSpan (FileId 0) 2 9

fileFig :: Text -> Figure
fileFig path =
  Figure
    { figSource = FigureFile path,
      figWeb = Nothing,
      figAlt = "photo",
      figWrap = Nothing,
      figWidth = Nothing,
      figCaption = [],
      figPage = Nothing,
      figRotate = False,
      figNoNumber = False,
      figOutline = Nothing,
      figPlacement = noPlacement
    }

tikzFig :: [LocatedText] -> Maybe LocatedText -> Figure
tikzFig body opts =
  Figure
    { figSource = FigureTikz body opts,
      figWeb = Nothing,
      figAlt = "diagram",
      figWrap = Just WrapEnd,
      figWidth = Just "10zw",
      figCaption = [],
      figPage = Nothing,
      figRotate = True,
      figNoNumber = False,
      figOutline = Nothing,
      figPlacement = noPlacement
    }

docWith :: Maybe Text -> Figure -> Document
docWith lbl f = Document (FileId 0) [Block sp lbl Nothing (FigureBlock f)]

tests :: TestTree
tests =
  testGroup
    "root ADR 0701 figure sources"
    [ testCase "root ADR 0701 I1: file figure source preserves CBOR wire bytes" $ do
        let d = docWith Nothing (fileFig "images/photo.jpg")
            bytes = encodeDocument d
            expected =
              toStrictByteString
                ( encodeTerm
                    ( TList
                        [ TInt abiVersion,
                          TInt 0,
                          TList
                            [ TList
                                [ TList [TInt 0, TInt 10, TInt 25],
                                  TNull,
                                  TNull,
                                  TList
                                    [ TInt 7,
                                      TList
                                        [ TString "images/photo.jpg",
                                          TNull,
                                          TString "photo",
                                          TNull,
                                          TNull,
                                          TList [],
                                          TNull,
                                          TBool False,
                                          TBool False,
                                          TNull
                                        ]
                                    ]
                                ]
                            ]
                        ]
                    )
                )
        bytes @?= expected
        decodeDocument bytes @?= Right d,
      testCase "root ADR 0701 I2: tikz figure source preserves body, options, spans, and attributes" $ do
        let body = [LocatedText (SrcSpan (FileId 0) 12 20) "\\draw (0,0) -- (1,0);", LocatedText (SrcSpan (FileId 0) 21 25) "\\node {};"]
            opts = Just (LocatedText spOpt "scale=1.2")
            d1 = docWith (Just "fig:diag") (tikzFig body opts)
            d2 = docWith Nothing (tikzFig body Nothing)
        decodeDocument (encodeDocument d1) @?= Right d1
        decodeDocument (encodeDocument d2) @?= Right d2,
      testCase "root ADR 0701 I1, I2: malformed tikz figure source is rejected" $ do
        let wire srcTerm =
              toStrictByteString
                ( encodeTerm
                    ( TList
                        [ TInt abiVersion,
                          TInt 0,
                          TList
                            [ TList
                                [ TList [TInt 0, TInt 10, TInt 25],
                                  TNull,
                                  TNull,
                                  TList
                                    [ TInt 7,
                                      TList [srcTerm, TNull, TString "x", TNull, TNull, TList [], TNull, TBool False, TBool False, TNull]
                                    ]
                                ]
                            ]
                        ]
                    )
                )
        case decodeDocument (wire (TList [TInt 1, TList [], TNull])) of
          Left _ -> pure ()
          Right ok -> assertFailure ("expected rejection for unknown tag, got: " <> show ok)
        case decodeDocument (wire (TList [TInt 0, TList [TList [TList [TInt 0, TInt 5, TInt 2], TString "x"]], TNull])) of
          Left _ -> pure ()
          Right ok -> assertFailure ("expected rejection for invalid span, got: " <> show ok)
    ]
