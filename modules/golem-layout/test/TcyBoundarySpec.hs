{-# LANGUAGE GHC2021 #-}
{-# LANGUAGE LambdaCase #-}
{-# LANGUAGE OverloadedStrings #-}

{- | The outside of tate-chu-yoko is one ideograph in vertical text (root
ADR 0479); in horizontal text a literal one is plain text (root ADR 0859).
-}
module TcyBoundarySpec (tcyBoundaryTests) where

import Control.Monad (forM_, replicateM, when)
import Data.Bifunctor (first)
import Data.Text (Text)
import Data.Text qualified as T
import Fixtures (fs, sp, sp0)
import Golem.Doc.IR
import Golem.Layout.Aki qualified as A
import Golem.Layout.Hyphenation.EnUs (englishUS)
import Golem.Layout.Japanese
import Golem.Layout.KnuthPlass
import Golem.Layout.Look (Look (..))
import Golem.Layout.PageLabel (plainLabel)
import Golem.Syntax (FileId (..), SrcSpan, mkSpan, spanEnd, spanStart)
import Test.Tasty (TestTree, testGroup)
import Test.Tasty.HUnit

-- Kept at one site so the IR migration can change the payload independently.
literal :: Text -> Inline
literal = Tcy sp . TcyLiteral

number :: Integer -> Inline
number n = Tcy sp (TcyNumber (fromInteger n))

-- Only dimensions and break decisions are compared, not glyph identity or source sites.
trace :: ComposeEnv -> [Inline] -> [(String, String)]
trace config = map view . fst . composeInlines config
  where
    view = \case
      Box w c -> ("box", show (w, bcEdgeStart c, bcEdgeEnd c))
      Glue w grow shrink kind zw -> ("glue", show (w, grow, shrink, kind, zw))
      Penalty w cost hyphen -> ("penalty", show (w, cost, hyphen))

env :: Bool -> ComposeEnv
env vertical = (defaultComposeEnv fs) {ceVertical = vertical}

han :: Inline
han = sp0 "漢"

tcyBoundaryTests :: TestTree
tcyBoundaryTests =
  testGroup "root ADR 0479 outer tate-chu-yoko boundaries" $
    [ testCase "root ADR 0479 I1, I2: literal outside equals an ideograph in vertical text" $
        forM_ ["1", "12", "123", "001", "ab", "!?", "（", "）", "。", "ー", "一", "%", ""] $ \inside ->
          forM_ [("あ", "い"), ("a", "b"), ("（", "）"), ("「", "。」"), ("1", "月"), ("第", "1"), ("", "月"), ("あ", "")] $ \(before, after) -> do
            let surround middle = [sp0 before, middle, sp0 after]
            assertEqual (show (inside, before, after)) (trace (env True) (surround han)) (trace (env True) (surround (literal inside)))
    ]
      <> [ testCase "root ADR 0479 I4, I5: Ruby parents preserve normalized literal/numeric equivalence" $ do
             let ruby content = Ruby sp () (RubyAnnotation [Tcy sp content] "よみ" Nothing defaultRubyOptions)
                 surround x = [sp0 "あ", x, sp0 "い"]
             forM_ [False, True] $ \vertical ->
               trace (env vertical) (surround (ruby (TcyLiteral "0.1"))) @?= trace (env vertical) (surround (ruby (TcyNumber (1 / 10)))),
           testCase "root ADR 0479 I1, I5: resolved page-number TCY uses the same ideograph box" $ do
             let e = (env True) {cePageOf = const (Just (plainLabel 12)), ceRefPageNumbers = Just (VerticalFixed StyleTcy)}
                 its = fst (composeInlines e [sp0 "あ", Ref sp RefPage "page", sp0 "い"])
             [w | Box w c <- its, boxKind c == KindTcy] @?= [fs]
             [w | Glue w _ _ JapaneseWesternGlue _ <- its] @?= [],
           testCase "root ADR 0479 I5: literal and numeric boxes share tracking, explicit aki, size, and link handling" $
             forM_ [-100, 0, 100] $ \tracking -> do
               let e = (env True) {ceLook = (ceLook (env True)) {lkTracking = tracking}, ceRestyle = \lk i -> case i of CharStyle {} -> lk {lkSize = 2 * fs}; _ -> lk}
                   surround middle = [sp0 "あ", Aki sp (AkiZw (1 / 5)), Link sp "https://example.com/" [CharStyle sp "large" [middle]], Aki sp (AkiAbs 12345), sp0 "い"]
               trace e (surround (literal "12")) @?= trace e (surround (number 12)),
           testCase "root ADR 0479 I5: note markers keep their attachment after either TCY content" $
             forM_ [(False, sp0 "12"), (True, han)] $ \(vertical, same) -> do
               let note = Note sp 1 Nothing (noteBody sp [literal "001", number 12])
                   surround middle = [sp0 "あ", middle, note, sp0 "い"]
               trace (env vertical) (surround (literal "12")) @?= trace (env vertical) (surround same)
               when vertical $ trace (env vertical) (surround (number 12)) @?= trace (env vertical) (surround han),
           testCase "root ADR 0479 I1, I2: explicit numeric tcy has ideograph boundaries" $
             forM_ [-123, -1, 0, 1, 12, 123] $ \n ->
               forM_ [("あ", "い"), ("a", "b"), ("1", "月"), ("（", "）")] $ \(before, after) -> do
                 let surround middle = [sp0 before, middle, sp0 after]
                 trace (env True) (surround (number n)) @?= trace (env True) (surround han),
           testCase "root ADR 0479 I2: only outside digits participate in the configured number-unit penalty" $ do
             let e = (env True) {ceNumberUnitPenalty = 42}
             forM_ [("1", "%", "月"), ("第", "1", "月"), ("$", "12", ""), ("あ", "1", "月")] $ \(before, inside, after) -> do
               trace e [sp0 before, literal inside, sp0 after] @?= trace e [sp0 before, han, sp0 after],
           testCase "root ADR 0479 I1, I2: automatically selected numeric tcy has ideograph boundaries" $
             forM_ [VerticalFixed StyleTcy, VerticalAuto StyleKanji] $ \notation ->
               forM_ [0, 1, 12, 99] $ \n -> do
                 let e = (env True) {ceVerticalNumbers = notation}
                 trace e [sp0 "あ", Number sp n Nothing, sp0 "月"] @?= trace e [sp0 "あ", han, sp0 "月"],
           testCase "root ADR 0479 I2, I5: links and a larger character style keep ideograph boundaries" $
             forM_ [(False, id), (True, const han)] $ \(vertical, same) -> do
               let e = (env vertical) {ceRestyle = \lk i -> case i of CharStyle {} -> lk {lkSize = 2 * fs}; _ -> lk}
                   linked middle = [sp0 "あ", Link sp "https://example.com/" [middle], sp0 "い"]
                   styled middle = [sp0 "（", CharStyle sp "large" [middle], sp0 "）"]
               trace e (linked (literal "!?")) @?= trace e (linked (same (sp0 "!?")))
               trace e (styled (literal "001")) @?= trace e (styled (same (sp0 "001"))),
           testCase "root ADR 0479 I1, I2: one to three adjacent literal boxes have ideograph boundaries" $
             forM_ [1 .. 3] $ \count ->
               forM_ (replicateM count ["12", "ab", "!?", "）"]) $ \contents ->
                 trace (env True) (map literal contents) @?= trace (env True) (replicate count han),
           testCase "root ADR 0479 I2, I5: custom ideograph aki applies outside tcy" $ do
             let custom = A.withAkiRule [A.AkiChar Ideograph] [A.AkiChar Ideograph] (A.Aki (1 / 8) (1 / 3) (1 / 2)) A.defaultAkiSet
                 e = (env True) {ceAkiSet = custom}
             trace e [sp0 "あ", literal "12", sp0 "い"] @?= trace e [sp0 "あ", han, sp0 "い"],
           testCase "root ADR 0479 I5: explicit aki is kept next to tcy" $
             forM_ [(False, sp0 "12"), (True, han)] $ \(vertical, same) -> do
               let surround middle = [sp0 "あ", Aki sp (AkiAbs 12345), middle, Aki sp (AkiZw (1 / 5)), sp0 "い"]
               trace (env vertical) (surround (literal "12")) @?= trace (env vertical) (surround same),
           testCase "root ADR 0479 I5: positive and negative tracking is once per outer box and returned at line end" $
             forM_ [-100, 0, 100] $ \tracking -> do
               let e = (env True) {ceLook = (ceLook (env True)) {lkTracking = tracking}}
               trace e [sp0 "あ", literal "12", sp0 "い"] @?= trace e [sp0 "あ", han, sp0 "い"]
               trace e [literal "12"] @?= trace e [han],
           testCase "root ADR 0479 I5: horizontal numeric tcy keeps its ordinary three-digit width" $ do
             let boxes xs = [(w, boxKind c, bcText c) | Box w c <- fst (composeInlines (env False) xs)]
             boxes [number 123] @?= boxes [sp0 "123"]
             trace (env False) [sp0 "あ", number 123, sp0 "い"] @?= trace (env False) [sp0 "あ", sp0 "123", sp0 "い"]
             boxes [literal "123"] @?= boxes [sp0 "123"]
         ]
      <> plainTcyTests

{- | A literal tate-chu-yoko of horizontal text as the same text without the
command (root ADR 0859). Every span is 'sp' but in the tests of sources, so
the items are compared whole: the boxes with their looks, glue, penalties.
-}
plainTcyTests :: [TestTree]
plainTcyTests =
  [ testCase "root ADR 0859 I1: horizontal, every text of 0 to 4 characters between neighbours is the plain text" $
      forM_ texts $ \t -> do
        composeInlines patterned [literal t] `same` (t, composeInlines patterned [sp0 t])
        forM_ neighbours $ \(before, after) ->
          composeInlines patterned [sp0 before, literal t, sp0 after] `same` (t, composeInlines patterned [sp0 (before <> t <> after)]),
    testCase "root ADR 0859 I1: horizontal, an empty tate-chu-yoko sets nothing" $ do
      composeInlines (env False) [literal ""] @?= composeInlines (env False) [sp0 ""]
      composeInlines (env False) [sp0 "あ", literal "", sp0 "い"] @?= composeInlines (env False) [sp0 "あい"],
    testCase "root ADR 0859 I1: horizontal, the rows of the table: 1, 12 with 月, !? and ABCDEFGH" $
      forM_ [("あ", "1", "い"), ("1", "2", "月"), ("か", "!?", "と"), ("あ", "ABCDEFGH", "い")] $ \(before, t, after) ->
        composeInlines (env False) [sp0 before, literal t, sp0 after] @?= composeInlines (env False) [sp0 (before <> t <> after)],
    testCase "root ADR 0859 I1: horizontal, the hyphenation points are those of the joined word" $ do
      let word = composeInlines patterned [sp0 "hyphenation"]
      assertBool "the word has a pattern break" (not (null [() | Penalty _ 50 _ <- fst word]))
      composeInlines patterned [sp0 "hyp", literal "hena", sp0 "tion"] @?= word
      composeInlines patterned [literal "hyp", literal "hena", literal "tion"] @?= word,
    testCase "root ADR 0859 I1: horizontal, the same inside a link, a style, kenten, a language and a ruby" $
      forM_ [Link sp "https://example.com/", CharStyle sp "large", Kenten sp Nothing, Lang sp "en", \xs -> Ruby sp () (RubyAnnotation (map bare xs) "よみ" Nothing defaultRubyOptions)] $ \around ->
        composeInlines styledEnv [sp0 "あ", around [sp0 "1", literal "2", sp0 "x"], sp0 "い"] @?= composeInlines styledEnv [sp0 "あ", around [sp0 "12x"], sp0 "い"],
    testCase "root ADR 0859 I1: horizontal, a text of another look is another word, as without the command" $
      composeInlines styledEnv [CharStyle sp "large" [sp0 "1"], literal "2", sp0 "月"] @?= composeInlines styledEnv [CharStyle sp "large" [sp0 "1"], sp0 "2月"],
    testCase "root ADR 0859 I1: horizontal, a character of both scripts reads the tate-chu-yoko beside it as text" $
      forM_ ["a", "1", "漢"] $ \t -> do
        composeInlines styledEnv [literal t, sp0 "’", literal t] @?= composeInlines styledEnv [sp0 (t <> "’" <> t)]
        composeInlines styledEnv [CharStyle sp "large" [literal t], sp0 "’"] @?= composeInlines styledEnv [CharStyle sp "large" [sp0 t], sp0 "’"],
    testCase "root ADR 0859 I1: horizontal, the tracking and [aki] around are those of plain text" $
      forM_ [-100, 0, 100] $ \tracking -> do
        let e = (env False) {ceLook = (ceLook (env False)) {lkTracking = tracking}}
        composeInlines e [sp0 "あ", literal "12", Aki sp (AkiZw (1 / 5)), sp0 "い"] @?= composeInlines e [sp0 "あ12", Aki sp (AkiZw (1 / 5)), sp0 "い"],
    testCase "root ADR 0859 I1: horizontal, no box is a tate-chu-yoko" $
      forM_ texts $ \t ->
        [bcText c | Box _ c <- fst (composeInlines (env False) [sp0 "あ", literal t, sp0 "い"]), boxKind c == KindTcy] @?= [],
    testCase "root ADR 0859: the boxes of a joined run keep the places of its texts in the source" $ do
      let at' = mkSpan (FileId 0)
          e = (env False) {ceSourceAt = \s _ i -> spanStart s + i}
          boxes = [(bcText c, bcAt c, ends (snd (bcSource c))) | Box _ c <- fst (composeInlines e [Text (at' 0 1) "1", Tcy (at' 1 9) (TcyLiteral "2"), Text (at' 9 11) "月日"]), not (T.null (bcText c))]
          ends :: SrcSpan -> (Int, Int)
          ends s = (spanStart s, spanEnd s)
      boxes @?= [("12", 0, (0, 11)), ("月", 9, (0, 11)), ("日", 10, (0, 11))],
    testCase "root ADR 0859 I1: texts of two files, or out of order, are joined too" $
      forM_ [(mkSpan (FileId 0) 5 6, mkSpan (FileId 1) 0 1), (mkSpan (FileId 0) 5 6, mkSpan (FileId 0) 0 1)] $ \(a, b) ->
        [bcText c | Box _ c <- fst (composeInlines (env False) [Text a "1", Tcy b (TcyLiteral "2")])] @?= ["12"],
    testCase "root ADR 0859 I3: vertical, every text of 0 to 4 characters is one box of one em, set beside its neighbours as a kanji in tate-chu-yoko" $
      forM_ neighbours $ \(before, after) -> do
        let set t = composeInlines (env True) [sp0 before, literal t, sp0 after]
            -- the box with another text in it
            holding t = \case
              Box w c | boxKind c == KindTcy -> Box w c {bcText = t}
              i -> i
        forM_ texts $ \t -> do
          set t `same` (t, first (map (holding t)) (set "漢"))
          [(w, bcText c) | Box w c <- fst (set t), boxKind c == KindTcy] @?= [(fs, t)]
  ]
  where
    texts = concat [map T.concat (replicateM n ["1", "a", "-", "漢", "（"]) | n <- [0 .. 4]]
    -- with a character of each class on both sides, and with none
    neighbours = [("", ""), ("1", "2"), ("a", "b"), ("-", "-"), ("漢", "字"), ("（", "）")]
    patterned = (env False) {cePatterns = const (Just englishUS)}
    styledEnv = (env False) {ceRestyle = \lk i -> case i of CharStyle {} -> lk {lkSize = 2 * fs}; _ -> lk}
    same actual (t, expected) = assertEqual (show t) expected actual
    bare :: Inline -> InlineNoRuby
    bare = \case
      Tcy s c -> Tcy s c
      Text s t -> Text s t
      other -> error (show other)
