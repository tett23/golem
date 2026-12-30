-- | [ref-number] and [ref-title] after the assembly in the IR (docs/adr/0215).
module ResolvedSpec (tests) where

import Codec.CBOR.Term (Term (..), encodeTerm)
import Codec.CBOR.Write (toStrictByteString)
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

size :: FileId -> Maybe Int
size (FileId 0) = Just 10
size _ = Nothing

tests :: TestTree
tests =
  testGroup
    "resolved references (docs/adr/0215)"
    [ testCase "a resolved reference survives the CBOR round trip as [22, span, ref-kind, label, inlines]" $ do
        let r = Resolved sp RefTitle "design" [Text sp "設計", Ruby sp () (RubyAnnotation [Text sp "組版"] "くみはん" Nothing defaultRubyOptions)]
        decodeInlines (encodeInlines [r]) @?= Right [r]
        let n = Resolved sp RefNumber "h" [Number sp 2 Nothing]
            bytes = toStrictByteString (encodeTerm (TList [TList [TInt 22, spT, TInt 0, TString "h", TList [TList [TInt 9, spT, TTagged 30 (TList [TInt 2, TInt 1]), TNull]]]]))
        encodeInlines [n] @?= bytes
        decodeInlines bytes @?= Right [n]
        -- the kind of a reference is 0..4
        decodeInlines (toStrictByteString (encodeTerm (TList [TList [TInt 22, spT, TInt 5, TString "h", TList []]]))) @?= Left "スキーマに合いません: 列挙の範囲",
      testCase "root ADR 0851: the forms of [ref-number] are the kinds 3 and 4, after those of before, in a Ref and a Resolved" $
        mapM_
          ( \(kind, n) -> do
              let bytes = toStrictByteString (encodeTerm (TList [TList [TInt 10, spT, TInt n, TString "h"], TList [TInt 22, spT, TInt n, TString "h", TList []]]))
              encodeInlines [Ref sp kind "h", Resolved sp kind "h" []] @?= bytes
              decodeInlines bytes @?= Right [Ref sp kind "h", Resolved sp kind "h" []]
          )
          [(RefNumber, 0), (RefTitle, 1), (RefPage, 2), (RefNumberFull, 3), (RefNumberBare, 4)],
      testCase "a plugin does not put out a resolved reference, which only the assembly makes" $ do
        validateInlines size [] [Resolved sp RefNumber "h" [Text sp "1"]] @?= ["解決した参照は文書の組み立てだけが作ります"]
        validateInlines size [] [CharStyle sp "strong" [Resolved sp RefTitle "h" [Text sp "題"]]] @?= ["解決した参照は文書の組み立てだけが作ります"],
      testCase "the IR functions go inside a resolved reference as inside a link" $ do
        let mark = IndexMark sp (IndexEntry [[Text sp "組"]] ["くみ"] IndexPoint)
        withoutAnchors [Resolved sp RefTitle "h" [Text sp "題", mark] :: Inline] @?= [Resolved sp RefTitle "h" [Text sp "題"]]
        noRuby (Resolved sp RefTitle "h" [Text sp "題"]) @?= Just (Resolved sp RefTitle "h" [Text sp "題"])
        noRuby (Resolved sp RefTitle "h" [Ruby sp () (RubyAnnotation [Text sp "組"] "く" Nothing defaultRubyOptions)]) @?= Nothing
    ]
