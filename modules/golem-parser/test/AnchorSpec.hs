module AnchorSpec (tests) where

import Data.ByteString qualified as BS
import Data.Foldable (traverse_)
import Data.Text.Encoding qualified as TE
import Golem.Parser.Anchor
import Test.Tasty
import Test.Tasty.HUnit

tests :: TestTree
tests =
  testGroup
    "anchor-v1 (root ADR 0663)"
    [ testCase "chooses the smallest containing node and indexes siblings of the same kind" $ do
        anchorV1 prose (9, 13)
          @?= Just (Anchor "216ff568cb8b2c87762efea4668cf541f012ca1902ff070369aa175326c1abbb" secondParagraph 2 6)
        resolveAnchorV1 prose secondParagraph @?= Just (7, 15),
      testCase "a selection across nodes uses their common ancestor" $
        anchorV1 prose (0, 13)
          @?= Just (Anchor "216ff568cb8b2c87762efea4668cf541f012ca1902ff070369aa175326c1abbb" [] 0 13),
      testCase "resolves a path against current source with updated offsets" $
        resolveAnchorV1 "longer first paragraph\n\nsecond\n" secondParagraph @?= Just (24, 31),
      testCase "descends through an inline node and resolves all path steps" $ do
        let source = "a [em: yes] and [em: no]\n"
            route = [AnchorStep "NParagraph" 0, AnchorStep "NInlineCommand" 1]
        fmap anchorPath (anchorV1 source (16, 23)) @?= Just route
        resolveAnchorV1 source route @?= Just (16, 24),
      testCase "counts bytes and hashes the original source with CRLF" $ do
        let source = TE.encodeUtf8 "漢😀\r\n\r\nabc\r\n"
        anchorV1 source (11, 14)
          @?= Just (Anchor "8970337c3987dd7f902ef61664734544e38f340d5a4207eba99d4cf0b6d35049" secondParagraph 0 3)
        resolveAnchorV1 source secondParagraph @?= Just (11, 16),
      testCase "a source span may select the original CRLF bytes" $ do
        let source = "abc\r\n\r\ndef\r\n"
        fmap (\a -> (anchorPath a, anchorStart a, anchorEnd a)) (anchorV1 source (3, 5))
          @?= Just ([AnchorStep "NParagraph" 0], 3, 5),
      testCase "a cursor at the start of a child belongs to that child" $
        fmap anchorPath (anchorV1 prose (7, 7)) @?= Just secondParagraph,
      testCase "the empty selection in an empty document uses the root" $ do
        fmap anchorPath (anchorV1 "" (0, 0)) @?= Just []
        resolveAnchorV1 "" [] @?= Just (0, 0),
      testCase "rejects invalid byte ranges and invalid UTF-8" $ do
        traverse_ (\range -> anchorV1 prose range @?= Nothing) [(-1, 0), (2, 1), (0, BS.length prose + 1)]
        anchorV1 (BS.pack [0xff]) (0, 1) @?= Nothing
        resolveAnchorV1 (BS.pack [0xff]) [] @?= Nothing,
      testCase "returns no span for missing, negative, or unknown path steps" $
        traverse_
          (\step -> resolveAnchorV1 prose [step] @?= Nothing)
          [AnchorStep "NParagraph" 2, AnchorStep "NParagraph" (-1), AnchorStep "KText" 0]
    ]
  where
    prose = TE.encodeUtf8 "first\n\n漢😀\n"
    secondParagraph = [AnchorStep "NParagraph" 1]
