{- | Nested kagi brackets set in short glyphs (root ADR 0632): which
brackets of the characters of a paragraph are short, and the CID of each.
-}
module NestedKagiSpec (nestedKagiTests) where

import Control.Monad (forM_, replicateM)
import Data.Text (Text)
import Fixtures (sp)
import Golem.Doc.IR qualified as IR
import Golem.Layout.Japanese
import Golem.Layout.KnuthPlass
import Golem.Layout.Look (InlineGlyph (..), Look (..))
import Golem.Layout.NestedKagi (shortKagi, shortKagiCid)
import Test.Tasty
import Test.Tasty.HUnit

-- | The indices of the characters set short.
shortAt :: String -> [Int]
shortAt s = [i | (i, True) <- zip [0 ..] (shortKagi s)]

{- | The steps of the ADR, written again apart from the implementation: an
explicit stack of the opening brackets, read from the front.
-}
reference :: String -> [Int]
reference = go [] 0
  where
    go _ _ [] = []
    go stack i (c : cs)
      | c `elem` ("「『" :: String) = [i | not (null stack)] <> go (c : stack) (i + 1) cs
      | Just o <- lookup c [('」', '「'), ('』', '『')] = case stack of
          top : rest | top == o -> [i | not (null rest)] <> go rest (i + 1) cs
          _ -> go stack (i + 1) cs
      | otherwise = go stack (i + 1) cs

-- | The texts of the boxes and whether each is set short, by its look.
shortBoxes :: Bool -> [IR.Inline] -> [(Text, Bool)]
shortBoxes nested inls =
  let env = (defaultComposeEnv (10 * 65536)) {ceNestedKagi = nested}
      (items, _) = composeInlines env inls
      short c = case lkInlineGlyph (bcLook c) of
        Just ShortKagiRequest {} -> True
        _ -> False
   in [(bcText c, short c) | Box _ c <- items]

nestedKagiTests :: TestTree
nestedKagiTests =
  testGroup
    "nested kagi brackets in short glyphs (root ADR 0632)"
    [ testCase "root ADR 0632 I2: the table of the ADR" $ do
        shortAt "東京は晴れ" @?= []
        shortAt "「東京」" @?= []
        shortAt "「彼は『海』と言った」" @?= [3, 5]
        shortAt "「彼は「海」と言った」" @?= [3, 5]
        shortAt "「a『b「c」』」" @?= [2, 4, 6, 7]
        shortAt "」「東京」" @?= []
        shortAt "「東京』」" @?= []
        shortAt "（「東京」）" @?= []
        shortAt "" @?= [],
      testCase "root ADR 0632 I2: every sequence of 「」『』 and a character up to six long agrees with the steps of the stack" $
        forM_ [0 .. 6] $ \n ->
          forM_ (replicateM n ("「」『』a" :: String)) $ \s ->
            (s, shortAt s) @?= (s, reference s),
      testCase "root ADR 0632 I2: the result has one flag for each character, and no character but a kagi bracket is short" $
        forM_ (replicateM 5 ("「」『』（a" :: String)) $ \s -> do
          length (shortKagi s) @?= length s
          [c | (c, True) <- zip s (shortKagi s), c `notElem` ("「」『』" :: String)] @?= [],
      testCase "root ADR 0632 I3: the CIDs of the short brackets, horizontal and vertical" $ do
        map (shortKagiCid False) "「」『』" @?= map Just [12123, 12124, 12125, 12126]
        map (shortKagiCid True) "「」『』" @?= map Just [12133, 12134, 12135, 12136]
        map (shortKagiCid False) "（）〔a" @?= replicate 4 Nothing,
      testCase "root ADR 0632 I1, I2: only the nested brackets of a paragraph take the short request, and none with normal" $ do
        let inls = [IR.Text sp "「彼は『海』と言った」"]
        [t | (t, True) <- shortBoxes True inls] @?= ["『", "』"]
        [t | (t, True) <- shortBoxes False inls] @?= []
        map fst (shortBoxes True inls) @?= map fst (shortBoxes False inls),
      testCase "root ADR 0632 I2: the brackets of the paragraph are one sequence across styles" $ do
        let inls = [IR.Text sp "「a", IR.CharStyle sp "em" [IR.Text sp "「b」"], IR.Text sp "」"]
        [t | (t, True) <- shortBoxes True inls] @?= ["「", "」"],
      testCase "root ADR 0632 I2: a bracket of [cid] counts but keeps its glyph; the bracket closing it is short" $ do
        let cid = IR.DirectCid sp (sp, 12123) (sp, "body") (sp, "Adobe-Japan1") "「"
            env = (defaultComposeEnv (10 * 65536)) {ceNestedKagi = True}
            (items, _) = composeInlines env [IR.Text sp "「a", cid, IR.Text sp "b」」"]
            glyphOf c = case lkInlineGlyph (bcLook c) of
              Just CidRequest {} -> "cid"
              Just ShortKagiRequest {} -> "short"
              _ -> "" :: Text
        [(bcText c, glyphOf c) | Box _ c <- items, bcText c `elem` ["「", "」"]]
          @?= [("「", ""), ("「", "cid"), ("」", "short"), ("」", "")]
    ]
