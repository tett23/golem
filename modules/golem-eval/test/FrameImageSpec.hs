-- | A figure as the content of a frame (root ADR 0527).
module FrameImageSpec (tests) where

import Data.ByteString qualified as BS
import Data.List (sort)
import Data.Map.Strict qualified as Map
import Data.Maybe (fromMaybe)
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Golem.Doc.IR
import Golem.Eval.File.Context (Asset (..), EvalContext (..), EvalResult (..), VarImports (..))
import Golem.Syntax
import Support
import Test.Tasty
import Test.Tasty.HUnit

-- | A context with the images x.png, y.png and z.png.
fctx :: EvalContext
fctx = baseCtx {ctxAssets = Map.fromList [(p, AssetPresent) | p <- ["x.png", "y.png", "z.png"]]}

-- | The kinds of the blocks of the frames (p for a paragraph, figure for a figure, each frame by its name) and the codes.
run :: Text -> ([Text], [Text])
run src = let (ds, r) = evalSource fctx src in (concatMap kind (resultBodies r), map diagCodeText ds)
  where
    kind = \case
      FrameBlock n bs -> [n <> ":" <> T.intercalate "," (map (inner . blockBody) bs)]
      _ -> []
    inner = \case
      Paragraph _ _ -> "p"
      FigureBlock f -> "figure " <> fromMaybe "" (figureFileSource (figSource f)) <> " " <> figAlt f
      _ -> "other"

-- | Where each diagnostic of a source starts, in bytes.
starts :: Text -> [Int]
starts src = [spanStart (diagSpan d) | d <- fst (evalSource fctx src)]

-- | The length of a text in bytes.
bytes :: Text -> Int
bytes = BS.length . TE.encodeUtf8

tests :: TestTree
tests =
  testGroup
    "a figure as the content of a frame (root ADR 0527)"
    [ testCase "root ADR 0570 I4, I5: bundled set and frame content use the host binding and lookup" $ do
        let source = "@set n = 3\n\n@set title\n本文。\n\n@frame box title\n"
            rejected = fctx {ctxBuiltinSet = Just (\_ _ -> pure ())}
            override sp name readContent =
              readContent >>= \case
                Nothing -> pure []
                Just _ -> pure [Block sp Nothing Nothing (FrameBlock name [Block sp Nothing Nothing (Paragraph Nothing [Text sp "bundled"])])]
            bundled = fctx {ctxBuiltinFrameValue = Just override}
            (ds, result) = evalSource bundled source
            (_, rejectedResult) = evalSource rejected source
        erExports rejectedResult @?= Map.empty
        map diagCodeText ds @?= []
        case resultBodies result of
          [FrameBlock "box" [Block _ _ _ (Paragraph _ [Text _ content])]] -> content @?= "bundled"
          other -> assertFailure (show other),
      testCase "root ADR 0567 I1, I2: a frame figure checks expanded keys and keeps its placement diagnostic" $ do
        let src = "@frame box\n  @figure x.png alt=photo width=20mm width=30mm **[{typo: 1}]\n"
            (ds, _) = evalSource fctx src
        fst (run src) @?= ["box:figure x.png photo"]
        sort (map diagCodeText ds) @?= ["G02332", "G02332", "G02339"]
        [spanStart (diagSpan d) | d <- ds, diagCodeText d == "G02339"] @?= [bytes (fst (T.breakOn "**[" src))],
      testCase "root ADR 0531 I1, I2: a content declaration only contributes to the frame that uses it" $ do
        let (ds, result) = evalSource fctx "@set title\n本文。\n\n@frame box title\n"
        map diagCodeText ds @?= []
        case resultBodies result of
          [FrameBlock "box" [Block _ _ _ (Paragraph _ _)]] -> pure ()
          other -> assertFailure (show other),
      testCase "root ADR 0531 I2, I3: a declared figure can be used in two frames" $
        run "@set photo\n@figure x.png alt=写真\n\n@frame first photo\n\n@frame second photo\n"
          @?= (["first:figure x.png 写真", "second:figure x.png 写真"], []),
      testCase "root ADR 0531 I2: a frame can use an imported figure by its qualified name" $ do
        let (_, declared) = evalSource fctx "@set photo\n@figure x.png alt=写真\n"
            context = fctx {ctxImports = ResolvedImports (Map.singleton "common/values.gm" (erExports declared))}
            (ds, result) = evalSource context "@import common/values.gm * as ns\n\n@frame box ns.photo\n"
        map diagCodeText ds @?= []
        case resultBodies result of
          [FrameBlock "box" [Block _ _ _ (FigureBlock f)]] -> (figSource f, figAlt f) @?= (FigureFile "x.png", "写真")
          other -> assertFailure (show other),
      testCase "root ADR 0531 I2: a fenced content declaration keeps both paragraphs" $
        run "@set title\n:::\n前。\n\n後。\n:::\n\n@frame box title\n" @?= (["box:p,p"], []),
      testCase "root ADR 0531 I6: report missing content, missing names, and scalar arguments" $ do
        snd (run "@set title\n") @?= ["G02336"]
        snd (run "@frame box missing\n") @?= ["G02002"]
        snd (run "@set n = 1\n\n@frame box n\n") @?= ["G02338"],
      testCase "root ADR 0531 I6: a frame argument takes precedence over its body" $
        run "@set title\n本文。\n\n@frame box title\n  別の本文。\n" @?= (["box:p"], ["G02337"]),
      testCase "root ADR 0531 I6: a content declaration rejects a mix of paragraphs and figures" $
        snd (run "@set photo\n:::\n@figure x.png alt=写真\n\n本文。\n:::\n") @?= ["G02329"],
      testCase "root ADR 0531 I6: a content declaration rejects every extra figure" $
        snd (run "@set photo\n:::\n@figure x.png alt=a\n\n@figure y.png alt=b\n\n@figure z.png alt=c\n\n:::\n") @?= ["G02330", "G02330"],
      testCase "root ADR 0531 I2: a declaration can take two indented paragraphs" $
        run "@set title\n  前。\n\n  後。\n\n@frame box title\n" @?= (["box:p,p"], []),
      testCase "root ADR 0531 I6: drop each label, note and index mark in reusable content" $ do
        let src = "@set title\n:::\n@label heading\n本文[note: 注][index reading=ほんぶん: 本文]。\n:::\n\n@frame box title\n"
            (ds, result) = evalSource fctx src
        map diagCodeText ds @?= ["G02335", "G02335", "G02335"]
        case resultBodies result of
          [FrameBlock "box" [Block _ Nothing _ (Paragraph _ xs)]] -> T.concat [t | Text _ t <- xs] @?= "本文。"
          other -> assertFailure (show other),
      testCase "root ADR 0531 I6: report each block that does not belong in content" $ do
        run "@set title\n:::\n@page-break\n\n- 項目\n\n本文。\n:::\n\n@frame box title\n" @?= (["box:p"], ["G02256", "G02256"])
        run "@set title\n@page-break\n本文。\n\n@frame box title\n" @?= (["box:p"], ["G02256"]),
      testCase "root ADR 0566 I1: a table is diagnosed at its location and discarded from the content value" $ do
        let prefix = "@set title\n:::\n"
            src = prefix <> "| a |\n|---|\n| 1 |\n\n本文。\n:::\n\n@frame box title\n"
        run src @?= (["box:p"], ["G02256"])
        starts src @?= [bytes prefix],
      testCase "root ADR 0531 I6: malformed declarations and extra frame arguments retain their diagnostics" $ do
        snd (run "@set\n") @?= ["G02009"]
        snd (run "@set a b\n") @?= ["G02009"]
        snd (run "@frame box a b\n") @?= ["G02255"],
      testCase "root ADR 0531 I6: a content value cannot be embedded in a paragraph" $
        snd (run "@set title\n本文。\n\n[= title]\n") @?= ["G02008"],
      testCase "root ADR 0527 I9: @frame with one figure is a frame of the figure, without a diagnostic" $
        run "@frame photo\n  @figure x.png alt=写真\n" @?= (["photo:figure x.png 写真"], []),
      testCase "root ADR 0527 I9: a figure and a paragraph in the body of @frame are G02329 once, and the frame is not put" $ do
        run "@frame photo\n:::\n@figure x.png alt=写真\n\n本文。\n:::\n" @?= ([], ["G02329"])
        run "@frame photo\n:::\n前。\n\n@figure x.png alt=写真\n\n後。\n:::\n" @?= ([], ["G02329"])
        starts "@frame photo\n:::\n@figure x.png alt=写真\n\n本文。\n:::\n" @?= [0],
      testCase "root ADR 0527 I9: three figures in the body of @frame are G02330 twice, at the second and the third, and the frame is not put" $ do
        let src = "@frame photo\n:::\n@figure x.png alt=a\n\n@figure y.png alt=b\n\n@figure z.png alt=c\n\n:::\n"
        run src @?= ([], ["G02330", "G02330"])
        starts src @?= [bytes "@frame photo\n:::\n@figure x.png alt=a\n\n", bytes "@frame photo\n:::\n@figure x.png alt=a\n\n@figure y.png alt=b\n\n"],
      testCase "root ADR 0527 I9: a figure and a list in the body of @frame are G02256 once, and the frame of the figure is put" $
        run "@frame photo\n:::\n@figure x.png alt=写真\n\n- 項目\n:::\n" @?= (["photo:figure x.png 写真"], ["G02256"]),
      testCase "root ADR 0527 I9: a block G02256 drops is not counted for G02329 and G02330" $ do
        run "@frame photo\n:::\n- 項目\n\n@figure x.png alt=写真\n\n- 項目\n:::\n" @?= (["photo:figure x.png 写真"], ["G02256", "G02256"])
        run "@frame photo\n:::\n@figure x.png alt=a\n\n- 項目\n\n@figure y.png alt=b\n\n:::\n" @?= ([], ["G02256", "G02330"]),
      testCase "root ADR 0527 I9: a figure with a caption in a frame is G02331 once" $ do
        snd (run "@frame photo\n:::\n@figure x.png alt=写真\n  キャプション。\n:::\n") @?= ["G02331"]
        snd (run "@frame photo\n:::\n@figure x.png alt=写真\n  :::\n  一つ目。\n\n  二つ目。\n  :::\n:::\n") @?= ["G02331"],
      testCase "root ADR 0527 I9: each argument that places a figure is G02332 in a frame" $ do
        let src = "@frame photo\n  @figure x.png alt=写真 width=50% wrap=start caption-position=above\n"
        snd (run src) @?= ["G02332", "G02332", "G02332"]
        starts src @?= [bytes "@frame photo\n  @figure x.png alt=写真 " + k | k <- [0, bytes "width=50% ", bytes "width=50% wrap=start "]]
        mapM_ (\arg -> snd (run ("@frame photo\n  @figure x.png alt=写真 " <> arg <> "\n")) @?= ["G02332"]) ["rotate=true", "outline=o", "split=2", "spread=true", "extent=trim", "caption-align=center", "caption-gap=1zw"],
      testCase "root ADR 0527: the file, alt, web and page of a figure in a frame are checked as a figure's" $ do
        snd (run "@frame photo\n  @figure x.png\n") @?= ["G02028"]
        snd (run "@frame photo\n  @figure missing.png alt=a\n") @?= ["G02033"]
        sort (snd (run "@frame photo\n  @figure x.gif alt=a\n")) @?= ["G02033", "G02074"]
    ]
