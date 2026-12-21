-- | The path blocks of the semantic IR (root ADR 0525): their CBOR and their checks.
module PathBlockSpec (tests) where

import Codec.CBOR.Term (Term (..))
import Golem.Doc.Cbor
import Golem.Doc.IR
import Golem.Doc.Validate
import Golem.Syntax.Span
import Test.Tasty
import Test.Tasty.HUnit

sp :: SrcSpan
sp = SrcSpan (FileId 0) 0 1

spT :: Term
spT = TList [TInteger 0, TInteger 0, TInteger 1]

block :: BlockBody -> Block
block = Block sp Nothing Nothing

size :: FileId -> Maybe Int
size _ = Just 10

tests :: TestTree
tests =
  testGroup
    "path blocks (root ADR 0525)"
    [ testCase "root ADR 0525 I8: a path block by its number is [17, n], and holds no coordinates" $ do
        blocksTerm [block (PathBlock (PathNumber 3))] @?= TList [TList [spT, TNull, TNull, TList [TInteger 17, TInteger 3]]]
        termBlocksE (blocksTerm [block (PathBlock (PathNumber 3))]) @?= Right [block (PathBlock (PathNumber 3))],
      testCase "root ADR 0525: a path block declared is [17, d, unit, x-from, style / null]" $ do
        let declared st = block (PathBlock (PathDeclared (PathDecl "M 0 0 L 1 0" "mm" "left" st)))
        blocksTerm [declared (Just "rule")] @?= TList [TList [spT, TNull, TNull, TList [TInteger 17, TString "M 0 0 L 1 0", TString "mm", TString "left", TString "rule"]]]
        termBlocksE (blocksTerm [declared Nothing]) @?= Right [declared Nothing]
        termBlocksE (blocksTerm [declared (Just "rule")]) @?= Right [declared (Just "rule")],
      testCase "root ADR 0579 I1, I2: a painted path uses the extended declaration and round trips" $ do
        let painted = block (PathBlock (PathPainted (PathDecl "M 0 0 L 2 0 L 2 2 Z" "pt" "left" Nothing) "dusk"))
            wire = TList [TList [spT, TNull, TNull, TList [TInteger 17, TString "M 0 0 L 2 0 L 2 2 Z", TString "pt", TString "left", TNull, TString "dusk"]]]
        blocksTerm [painted] @?= wire
        termBlocksE wire @?= Right [painted],
      testCase "root ADR 0738 I5: multi-shape tag 17 decodes unambiguously" $ do
        let body fields = TList [TList [spT, TNull, TNull, TList (TInt 17 : fields)]]
            shapeOf = \case
              Right [Block _ _ _ (PathBlock r)] -> Just (case r of PathNumber _ -> "number"; PathDeclared _ -> "declared"; PathPainted _ _ -> "painted")
              _ -> Nothing
            five = [TString "M 0 0 L 1 0", TString "mm", TString "left", TNull]
        map (shapeOf . termBlocksE . body) [[TInt 3], five, five <> [TString "dusk"]] @?= [Just "number", Just "declared", Just ("painted" :: String)]
        mapM_
          (\fields -> shapeOf (termBlocksE (body fields)) @?= Nothing)
          [[TString "M 0 0 L 1 0", TString "mm"], take 3 five, five <> [TString "dusk", TNull]],
      testCase "root ADR 0525: a path block of three fields is not read" $
        either (const True) (const False) (termBlocksE (TList [TList [spT, TNull, TNull, TList [TInteger 17, TString "M 0 0", TString "mm"]]])) @? "refused",
      testCase "root ADR 0525: the number of a path is 1 or more" $
        validateBlocks size [] [block (PathBlock (PathNumber 0))] @?= ["パスの番号は 1 以上です: 0"],
      testCase "root ADR 0525: Validate refuses a number the table does not have, and the second of the same number" $ do
        pathErrors [1, 2] [block (PathBlock (PathNumber 1)), block (PathBlock (PathNumber 2))] @?= []
        pathErrors [1] [block (PathBlock (PathNumber 2))] @?= ["原稿の形の表にないパスの番号です: 2"]
        pathErrors [1] [block (PathBlock (PathNumber 1)), block (BulletList [ListItem Nothing [block (PathBlock (PathNumber 1))]])] @?= ["同じ番号のパスが二つあります: 1"]
        pathErrors [] [block (PathBlock (PathDeclared (PathDecl "M 0 0 L 1 0" "mm" "left" Nothing)))] @?= []
    ]
