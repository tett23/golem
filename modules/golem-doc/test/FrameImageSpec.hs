-- | The checks of a frame that holds a figure in the semantic IR (root ADR 0527).
module FrameImageSpec (tests) where

import Golem.Doc.IR
import Golem.Doc.Validate
import Golem.Syntax.Span
import Test.Tasty
import Test.Tasty.HUnit

sp :: SrcSpan
sp = SrcSpan (FileId 0) 0 1

block :: BlockBody -> Block
block = Block sp Nothing Nothing

size :: FileId -> Maybe Int
size _ = Just 10

-- | A figure with no caption and no argument that places it.
photo :: Figure
photo = Figure (FigureFile "photo.png") Nothing "写真" Nothing Nothing [] Nothing False False Nothing noPlacement

paragraph :: Block
paragraph = block (Paragraph Nothing [Text sp "文"])

tests :: TestTree
tests =
  testGroup
    "frames of a figure (root ADR 0527)"
    [ testCase "root ADR 0527: a frame of paragraphs or of one figure is valid" $ do
        validateBlocks size [] [block (FrameBlock "photo" [paragraph, paragraph])] @?= []
        validateBlocks size [] [block (FrameBlock "photo" [block (FigureBlock photo)])] @?= [],
      testCase "root ADR 0527: a frame of a figure and a paragraph, or of two figures, is refused" $ do
        validateBlocks size [] [block (FrameBlock "photo" [block (FigureBlock photo), paragraph])] @?= ["フレームの中身は段落の列か、図版一つです"]
        validateBlocks size [] [block (FrameBlock "photo" [block (FigureBlock photo), block (FigureBlock photo)])] @?= ["フレームの中身は段落の列か、図版一つです"],
      testCase "root ADR 0527: a figure in a frame with a caption or an argument that places it is refused" $ do
        validateBlocks size [] [block (FrameBlock "photo" [block (FigureBlock photo {figCaption = [paragraph]})])] @?= ["フレームの中の図版はキャプションと配置の引数を持てません"]
        validateBlocks size [] [block (FrameBlock "photo" [block (FigureBlock photo {figWidth = Just "50%"})])] @?= ["フレームの中の図版はキャプションと配置の引数を持てません"]
        validateBlocks size [] [block (FrameBlock "photo" [block (FigureBlock photo {figRotate = True})])] @?= ["フレームの中の図版はキャプションと配置の引数を持てません"]
        validateBlocks size [] [block (FrameBlock "photo" [block (FigureBlock photo {figPlacement = noPlacement {fpSpread = True}})])] @?= ["フレームの中の図版はキャプションと配置の引数を持てません"]
    ]
