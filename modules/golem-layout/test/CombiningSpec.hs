{- | Combining characters (golem-driver ADR 0036): a base character and
the combining characters after it (general category Mn, Mc or Me) are one
box, whose character class is that of the base.
-}
module CombiningSpec (combiningTests) where

import Data.Text (Text)
import Data.Text qualified as T
import Fixtures (compose, fs, sp)
import Golem.Doc.IR qualified as IR
import Golem.Layout.Hyphenation.EnUs (englishUS)
import Golem.Layout.Japanese
import Golem.Layout.KnuthPlass
import Golem.Layout.Look (InlineGlyph (..), Look (..))
import Golem.Syntax.Span
import Test.Tasty
import Test.Tasty.HUnit

-- | Advances that ignore combining characters, so that boxes with and without them compare equal.
markless :: ComposeEnv
markless = (defaultComposeEnv fs) {ceWordAdvance = \lk t -> ceWordAdvance (defaultComposeEnv fs) lk (T.filter (not . isExtending) t)}

-- | The items with the combining characters removed from the box texts.
stripMarks :: Item -> Item
stripMarks = \case
  Box w c -> Box w c {bcText = T.filter (not . isExtending) (bcText c)}
  it -> it

boxTexts :: [Item] -> [Text]
boxTexts items = [bcText c | Box _ c <- items]

tracked :: [(Int, Int, Int)] -> SrcSpan
tracked pieces = withOrigins (map piece pieces) (mkSpan fid 0 40)
  where
    fid = FileId 0
    site = SourceNode [AnchorStep "NParagraph" 0] (mkSpan fid 0 40)
    piece (start, end, count) =
      Segment OneToOneSegment count ((mkSpan fid start end) {spanSourceNode = Just site})

boxesOf :: Line -> [BoxContent]
boxesOf line = [c | Box _ c <- lineItems line]

originalRanges :: BoxContent -> [Maybe (Int, Int)]
originalRanges box =
  map (fmap (\p -> (spanStart p, spanEnd p))) (sourceCharacters (snd (bcSource box)) (bcText box))

combiningTests :: TestTree
combiningTests =
  testGroup
    "combining characters (golem-driver ADR 0036)"
    [ testCase "root ADR 0663 I2, I4: repeated Latin words keep the source of every ligature member" $ do
        let env = (defaultComposeEnv fs) {ceSourceAt = \_ _ i -> 100 + i}
            origin = tracked [(0, 3, 3), (9, 10, 1), (17, 20, 3)]
            items = fst (composeInlines env [IR.Text origin "ffi ffi"])
            boxes = [c | Box _ c <- items]
        map bcText boxes @?= ["ffi", "ffi"]
        map bcAt boxes @?= [100, 104]
        map originalRanges boxes @?= [map Just [(0, 1), (1, 2), (2, 3)], map Just [(17, 18), (18, 19), (19, 20)]]
        case fitItems env (8 * fs) items of
          Just (fitted, _) -> [orig | Box _ c <- fitted, orig <- originalRanges c] @?= map Just [(0, 1), (1, 2), (2, 3), (17, 18), (18, 19), (19, 20)]
          Nothing -> assertFailure "the words did not fit",
      testCase "root ADR 0663 I2, I4: a repeated grapheme on the next line keeps its own original start" $ do
        let env = markless
            origin = tracked [(0, 6, 2), (7, 13, 2)]
            items = fst (composeInlines env [IR.Text origin "か\x3099か\x3099"])
            lines' = brLines (breakParagraph defaultParams (const fs) items)
        map (map originalRanges . boxesOf) lines' @?= [[map Just [(0, 3), (3, 6)]], [map Just [(7, 10), (10, 13)]]],
      testCase "root ADR 0663 I2: written tate-chu-yoko keeps both characters and a generated number has neither" $ do
        let env = (defaultComposeEnv fs) {ceVertical = True}
            origin = tracked [(7, 8, 1), (17, 18, 1)]
            items = fst (composeInlines env [IR.Tcy origin (IR.TcyLiteral "12"), IR.Tcy origin (IR.TcyNumber 12)])
            boxes = [c | Box _ c <- items, boxKind c == KindTcy]
        map originalRanges boxes @?= [[Just (7, 8), Just (17, 18)], [Nothing, Nothing]],
      testCase "isExtending: Mn, Mc and Me, variation selectors included" $ do
        map isExtending "\x301\x308\x3099\xFE00\xE0100" @?= replicate 5 True
        map isExtending "eか\x309B\x200D" @?= replicate 4 False,
      testCase "cafe◌́ au lait: the first box is cafe◌́, with nothing inside it" $ do
        let items = compose (defaultComposeEnv fs) "cafe\x301 au lait"
        case items of
          Box _ c : Glue {} : _ -> bcText c @?= "cafe\x301"
          other -> assertFailure (show (take 3 other)),
      testCase "か◌゙が: two boxes, the first as wide as its whole shaped" $ do
        let env = (defaultComposeEnv fs) {ceWordAdvance = \_ t -> if t == "か\x3099" then 9 / 8 else 1}
            items = compose env "か\x3099が"
        boxTexts items @?= ["か\x3099", "が"]
        take 1 [w | Box w _ <- items] @?= [fs + Sp (unSp fs `div` 8)],
      testCase "か◌゙。: the spacing and the kinsoku of か。" $
        map stripMarks (compose markless "か\x3099。") @?= compose markless "か。",
      testCase "root_adr0673_i1_advance: a kana with U+3099 keeps the width and the kinsoku of the kana" $
        mapM_ (\(voiced, plain) -> map stripMarks (compose markless voiced) @?= compose markless plain) [("あャ\x3099", "あャ"), ("ン\x3099っ\x3099", "ンっ"), ("ゝ\x3099。", "ゝ。")],
      testCase "a combining character at the paragraph start is a box of its own" $
        take 1 (boxTexts (compose (defaultComposeEnv fs) "\x301\&a")) @?= ["\x301"],
      testCase "re◌́sume◌́s: hyphenated as resumes, no box starts with a combining character" $ do
        let env = (defaultComposeEnv fs) {cePatterns = const (Just englishUS)}
            breaks is = length [() | Penalty _ _ (PatternHyphen _) <- is]
            items = compose env "re\x301sume\x301s"
        assertBool (show (boxTexts items)) (not (any (maybe False (isExtending . fst) . T.uncons) (boxTexts items)))
        breaks items @?= breaks (compose env "resumes")
        T.concat (boxTexts items) @?= "re\x301sume\x301s",
      testCase "a ruby base of one base and its combining character is mono ruby" $ do
        let ruby segs = [boxKind c | Box _ c <- fst (composeInlines (defaultComposeEnv fs) [IR.Ruby sp () (IR.RubyAnnotation [IR.Text sp b] r Nothing IR.defaultRubyOptions) | (b, r) <- segs])]
        ruby [("e\x301", "x")] @?= [KindRuby]
        ruby [("e\x301", "x"), ("a", "y")] @?= [KindRuby, KindRuby],
      testCase "root ADR 0582 I1: an explicit IVS is one cluster measured as a sequence" $ do
        let text = "葛\xE0100"
            env = (defaultComposeEnv fs) {ceWordAdvance = \_ t -> if t == text then 3 / 2 else 1}
            (items, _) = composeInlines env [IR.VariationGlyph sp '葛' '\xE0100' Nothing]
        [(w, bcText c, lkInlineGlyph (bcLook c)) | Box w c <- items]
          @?= [(Sp (unSp fs * 3 `div` 2), text, Just (VariationRequest sp '葛' '\xE0100'))],
      testCase "root ADR 0582 I2: CID uses its advance in vertical Latin text and retains the grapheme" $ do
        let text = "a\x0301"
            request = CidRequest (sp, 321) (sp, "drawn") (sp, "Adobe-Japan1")
            env =
              (defaultComposeEnv fs)
                { ceVertical = True,
                  ceCellRatio = 2,
                  ceWordAdvance = \lk t -> if lkInlineGlyph lk == Just request && t == text then 3 / 2 else 1
                }
            (items, _) = composeInlines env [IR.DirectCid sp (sp, 321) (sp, "drawn") (sp, "Adobe-Japan1") text]
        [(w, bcText c, boxKind c, lkInlineGlyph (bcLook c)) | Box w c <- items]
          @?= [(Sp (unSp fs * 3 `div` 2), text, KindText, Just request)],
      testCase "root ADR 0549 I4: a selected ZWJ emoji stays in one box" $ do
        let emoji = "\x1f469\x200d\x1f469\x200d\x1f467\x200d\x1f466"
            env =
              (defaultComposeEnv fs)
                { ceUnicodeFont = Just (const (== emoji)),
                  ceWordAdvance = \_ text -> if text == emoji then 3 / 2 else 1
                }
            source = "あ" <> emoji <> "い"
            boxes e = [(w, bcText c, boxKind c) | Box w c <- compose e source]
        drop 1 (take 2 (boxes env)) @?= [(Sp (unSp fs * 3 `div` 2), emoji, KindText)]
        drop 1 (take 2 (boxes env {ceVertical = True, ceCellRatio = 2})) @?= [(fs, emoji, KindUpright)]
    ]
