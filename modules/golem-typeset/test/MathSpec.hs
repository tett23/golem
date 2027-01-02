{- | Tests for root ADR 0761 (I1, I2, I5): typed 'MathBox' behavior,
Binary roundtrip of 'MathBox' and 'MathExpr' with V2 flow magic, and strict
math slot decoding.
-}
module MathSpec (mathTests) where

import Data.Binary (put)
import Data.Binary.Get (runGetOrFail)
import Data.Binary.Put (runPut)
import Data.ByteString qualified as BS
import Data.ByteString.Lazy qualified as BL
import Data.Char (ord)
import Data.IntMap.Strict qualified as IntMap
import Data.Map.Strict qualified as Map
import Data.Ratio ((%))
import Data.Text qualified as T
import Golem.Doc.IR (Block (..), BlockBody (..), InlineF (..), MathExpr (..), MathRow (..))
import Golem.Layout.Japanese (Anchor (..))
import Golem.Layout.KnuthPlass (AdjustOrder (..), BoxContent (..), Item (..), Line (..), MathBox (..), mathBoxMark, noLeaf)
import Golem.Layout.Look (SizeSource (..), noBoxSource, plainLook)
import Golem.Length (Sp (..))
import Golem.Math.Layout (MathFont (..), layoutDisplay, layoutInline, layoutInlinePieces, layoutRows)
import Golem.Math.Layout qualified as ML
import Golem.Math.Syntax (mathExprToNodes, mathExprToTex)
import Golem.Project.Style.Types (defaultStyle)
import Golem.Syntax (FileId (..), SrcSpan (..), mkSpan)
import Golem.Typeset.Flow.Types (Composed (..), Unit (..), UnitKind (..))
import Golem.Typeset.Flow.UnitId (unnumbered)
import Golem.Typeset.GalleyCache (ChapterFlowCache (..), chapterFlowKey, getMathBox, getMathExpr, loadChapterFlowCache, putMathBox, putMathExpr, saveChapterFlowCache)
import Golem.Typeset.Math (decodeMathSlot, displayMathBox, inlineMathBoxOf, inlineMathPieces, mathBoxAltText, mathBoxDisplayPosition, mathBoxSourceText, mathSlotKey, numberMathBox, phantomMathBox)
import System.Directory (createDirectoryIfMissing, removeDirectoryRecursive)
import System.FilePath ((</>))
import Test.Tasty
import Test.Tasty.HUnit

testMathFont :: MathFont
testMathFont =
  MathFont
    { mfFace = 1,
      mfConstantRaw = \case
        0 -> 70
        1 -> 50
        15 -> 250
        17 -> 400
        20 -> 200
        27 -> 50
        28 -> 400
        30 -> 400
        32 -> 100
        34 -> 100
        _ -> 100,
      mfUnitsPerEm = 1000,
      mfGlyph = \_ c -> Just (ord c),
      mfMetrics = const (1 % 2, (0, -(1 % 10), 1 % 2, 7 % 10)),
      mfItalic = const 0,
      mfTopAccent = const Nothing,
      mfVariants = \_ _ -> [],
      mfAssembly = \_ _ -> ([], 0),
      mfMinOverlap = const (1 % 10),
      mfKern = \_ _ _ -> 0,
      mfText = \t -> [(1, ord c, T.singleton c, 1 % 2, (0, 0, 1 % 2, 7 % 10)) | c <- T.unpack t]
    }

roundtripExpr :: MathExpr -> Either String MathExpr
roundtripExpr expr =
  case runGetOrFail getMathExpr (runPut (putMathExpr expr)) of
    Right (rest, _, out) | BL.null rest -> Right out
    Right _ -> Left "leftover bytes"
    Left (_, _, err) -> Left err

roundtripBox :: MathBox -> Either String MathBox
roundtripBox mb =
  case runGetOrFail getMathBox (runPut (putMathBox mb)) of
    Right (rest, _, out) | BL.null rest -> Right out
    Right _ -> Left "leftover bytes"
    Left (_, _, err) -> Left err

mathTests :: TestTree
mathTests =
  testGroup
    "typed MathBox without Read/Show roundtrip (root ADR 0761)"
    [ testCase "root ADR 0761 I1: MathBox equivalence with legacy key behavior" $ do
        let sp = mkSpan (FileId 0) 0 1
            emptySeq = MathSeq []
            emptyAtom = MathAtom ""
            multiExpr = MathSeq [MathAtom "a", MathOp "mo" [MathAtom "+"], MathAtom "b", MathOp "mo" [MathAtom "="], MathAtom "c"]
            row1 = MathRow sp "x = 1" [MathSeq [MathAtom "x"], MathSeq [MathAtom "=", MathAtom "1"]] True (Just "1") (Just "eq:1")
            row2 = MathRow sp "y = 2" [MathSeq [MathAtom "y"], MathSeq [MathAtom "=", MathAtom "2"]] False Nothing Nothing
            rows = [row1, row2]
            expectedTex = T.intercalate " \\\\ " [T.intercalate " & " (map mathExprToTex (mathRowCells r)) | r <- rows]
            disp0 = displayMathBox 0 "align" rows
            disp1 = displayMathBox 1 "align" rows
            ph = phantomMathBox "(12)"
            num = numberMathBox "(12)" "(1)"

        -- Empty inline math
        inlineMathBoxOf testMathFont (MathBoxPiece 0 emptySeq) @?= layoutInline testMathFont []
        inlineMathBoxOf testMathFont (MathBoxPiece 0 emptyAtom) @?= maybe (layoutInline testMathFont []) fst (case layoutInlinePieces testMathFont (mathExprToNodes emptyAtom) of p : _ -> Just p; [] -> Nothing)
        mathBoxSourceText (MathBoxPiece 0 emptySeq) @?= mathExprToTex emptySeq
        mathBoxAltText (MathBoxPiece 0 emptySeq) @?= mathExprToTex emptySeq
        mathBoxDisplayPosition (MathBoxPiece 0 emptySeq) @?= Nothing

        -- Multi-piece inline math: i == 0 emits TeX, i >= 1 emits empty string
        let pieces = inlineMathPieces testMathFont multiExpr
        assertBool "multi-piece inline math yields >= 2 pieces" (length pieces >= 2)
        case pieces of
          (mb0, _, _, _) : (mb1, _, _, _) : _ -> do
            mathBoxSourceText mb0 @?= mathExprToTex multiExpr
            mathBoxAltText mb0 @?= mathExprToTex multiExpr
            mathBoxSourceText mb1 @?= ""
            mathBoxAltText mb1 @?= ""
          _ -> assertFailure "expected at least 2 pieces"

        -- Display math rows, position, source/alt text
        case layoutRows testMathFont (map (map mathExprToNodes . mathRowCells) rows) of
          [box0, box1] -> do
            inlineMathBoxOf testMathFont disp0 @?= box0
            inlineMathBoxOf testMathFont disp1 @?= box1
          other -> assertFailure ("expected 2 display boxes, got " <> show (length other))
        mathBoxDisplayPosition disp0 @?= Just (0, 2)
        mathBoxDisplayPosition disp1 @?= Just (1, 2)
        mathBoxSourceText disp0 @?= expectedTex
        mathBoxAltText disp0 @?= expectedTex

        -- Single-cell display uses layoutDisplay
        let singleRow = MathRow sp "x" [MathAtom "x"] False Nothing Nothing
            singleDisp = displayMathBox 0 "equation*" [singleRow]
        inlineMathBoxOf testMathFont singleDisp @?= layoutDisplay testMathFont (mathExprToNodes (MathAtom "x"))
        mathBoxDisplayPosition singleDisp @?= Just (0, 1)

        -- Phantom and number boxes
        ML.bW (inlineMathBoxOf testMathFont ph) @?= 2
        mathBoxSourceText ph @?= ""
        mathBoxAltText ph @?= ""
        mathBoxDisplayPosition ph @?= Nothing
        ML.bW (inlineMathBoxOf testMathFont num) @?= 2
        mathBoxSourceText num @?= "(1)"
        mathBoxAltText num @?= ""
        mathBoxDisplayPosition num @?= Nothing,
      testCase "root ADR 0761 I2: MathBox and MathExpr Binary roundtrip" $ do
        let exprs =
              [ MathAtom "x",
                MathAtom "",
                MathSeq [],
                MathSeq [MathAtom "a", MathAtom "+", MathAtom "b"],
                MathOp "frac" [MathAtom "1", MathAtom "2"],
                MathScript (MathAtom "x") (Just (MathAtom "2")) (Just (MathAtom "i")),
                MathScript (MathAtom "y") Nothing (Just (MathAtom "0")),
                MathScript (MathAtom "z") (Just (MathAtom "n")) Nothing,
                MathScript (MathAtom "w") Nothing Nothing,
                MathMatrix "pmatrix" [[MathAtom "1", MathAtom "0"], [MathAtom "0", MathAtom "1"]]
              ]
            boxes =
              [ MathBoxDisplay 0 "align" [[MathAtom "x"], [MathSeq [MathAtom "y", MathAtom "z"]]] "x \\\\ y z",
                MathBoxPhantom "(99)",
                MathBoxNumber "(99)" "(1)",
                MathBoxPiece 2 (MathScript (MathAtom "a") (Just (MathAtom "2")) (Just (MathAtom "k")))
              ]
        mapM_ (\e -> roundtripExpr e @?= Right e) exprs
        mapM_ (\b -> roundtripBox b @?= Right b) boxes

        -- ChapterFlowCache V2 save/load preserves bcMath, and rejects V1 magic
        let tmpDir = "dist-newstyle" </> "tmp-adr0761-galley-test"
            key = BS.pack [1, 2, 3, 4]
            hex = "01020304"
            mb = MathBoxPiece 0 (MathOp "sqrt" [MathAtom "x"])
            bc = BoxContent mathBoxMark False 0 0 0 (plainLook "math" (Sp 655360)) 0 0 [] 0 0 noBoxSource Nothing noLeaf 0 Nothing Nothing (Just mb)
            ln = Line [Box (Sp 655360) bc] 0 (Sp 655360) 0 (0, 0) 0 (0, 0) Nothing AdjustUniform
            comp = Composed [ln] [] [] [] [] [] 0 [] 0 False Nothing Nothing 0 []
            cache = ChapterFlowCache [(0, comp)] [] []
        createDirectoryIfMissing True tmpDir
        saveChapterFlowCache tmpDir key cache
        loaded <- loadChapterFlowCache tmpDir key
        case loaded of
          Just (ChapterFlowCache [(_, cOut)] _ _) ->
            case cLines cOut of
              [Line [Box _ bcOut] _ _ _ _ _ _ _ _] -> bcMath bcOut @?= Just mb
              other -> assertFailure ("unexpected lines: " <> show other)
          _ -> assertFailure "expected V2 ChapterFlowCache hit"

        -- Units that differ only in their math boxes have different cache keys
        let unitWith = Unit (UGap 1) Nothing [MathInline (mkSpan (FileId 0) 0 1) (mathSlotKey 0) (MathAtom "")] (mkSpan (FileId 0) 0 1) (plainLook "body" (Sp 655360)) defaultStyle [] Nothing Nothing (Nothing, Nothing) Nothing SourceGrid [] unnumbered Nothing Nothing Nothing 0 Nothing
            keyOf mathBoxes = chapterFlowKey BS.empty Map.empty [] [unitWith mathBoxes Nothing]
            displayOf x = IntMap.singleton 0 (MathBoxDisplay 0 "equation" [[MathAtom x]] x)
        assertBool "units differing only in uMathBoxes share a cache key" (keyOf (displayOf "a") /= keyOf (displayOf "b"))

        -- Overwrite with V1 magic and verify cache miss
        let path = tmpDir </> "flow" </> (hex <> ".bin")
        BS.writeFile path (BL.toStrict (runPut (put ("GOLEM_GALLEY_FLOW_V1" :: BS.ByteString))))
        loadedV1 <- loadChapterFlowCache tmpDir key
        case loadedV1 of
          Nothing -> pure ()
          Just _ -> assertFailure "expected V1 cache file to be rejected"
        removeDirectoryRecursive tmpDir,
      testCase "root ADR 0810: the cache of lines keeps the orders of nodes at one place, and its key has them" $ do
        let tmpDir = "dist-newstyle" </> "tmp-adr0810-galley-test"
            at n = (mkSpan (FileId 0) 3 4) {spanNth = n}
            body = [Text (at 0) "a", Cite (at 1) [], Lang (at 0) "en" [Text (at 0) "b", Note (at 2) 1 Nothing [Block (at 0) Nothing Nothing (Paragraph Nothing [Cite (at 3) []])]]]
            anchors = [AnchorNote 0 1 (at 4) [body], AnchorSidenote 0 1 (at 5) [body], AnchorIndex 0 (at 6)]
            comp = (Composed [] [] [] [] [] [] 0 [] 0 False Nothing Nothing 0 []) {cAnchors = anchors}
            unitOf ins = Unit (UGap 1) Nothing ins (mkSpan (FileId 0) 0 1) (plainLook "body" (Sp 655360)) defaultStyle [] Nothing Nothing (Nothing, Nothing) Nothing SourceGrid [] unnumbered Nothing Nothing Nothing 0 Nothing mempty Nothing
            keyOf n = chapterFlowKey BS.empty Map.empty [] [unitOf [Cite (at n) []]]
        createDirectoryIfMissing True tmpDir
        saveChapterFlowCache tmpDir (BS.pack [8, 1, 0]) (ChapterFlowCache [(0, comp)] [] [])
        loaded <- loadChapterFlowCache tmpDir (BS.pack [8, 1, 0])
        removeDirectoryRecursive tmpDir
        case loaded of
          Just (ChapterFlowCache [(_, got)] _ _) -> cAnchors got @?= anchors
          _ -> assertFailure "expected a hit"
        assertBool "units that differ only in an order share a cache key" (keyOf 0 /= keyOf 1),
      testCase "root ADR 0761 I5: math slot decoding rejects malformed keys" $ do
        decodeMathSlot (mathSlotKey 0) @?= Just 0
        decodeMathSlot (mathSlotKey 42) @?= Just 42
        decodeMathSlot "" @?= Nothing
        decodeMathSlot "0" @?= Nothing
        decodeMathSlot "\0m\0" @?= Nothing
        decodeMathSlot "\0m\0-1" @?= Nothing
        decodeMathSlot "\0m\0+1" @?= Nothing
        decodeMathSlot "\0m\012abc" @?= Nothing
        decodeMathSlot "\0m\0 1" @?= Nothing
        decodeMathSlot "\0d\0(0,\"\",[],\"\")" @?= Nothing
        decodeMathSlot "\0m\0\xFF11" @?= Nothing
    ]
