-- | Regex styles laid on the semantic IR (docs/adr ADR 0015).
module RegexStyleSpec (tests) where

import Data.Map.Strict qualified as Map
import Data.Text (Text)
import Data.Text qualified as T
import Golem.Doc.IR
import Golem.Doc.Validate (validateDocument)
import Golem.Eval.RegexStyle
import Golem.Project.Style.Types (ParaStyleDef (..), RegexStyleDef (..), Style (..), defaultStyle, noParaDef)
import Golem.Regex (compile)
import Golem.Syntax
import Hedgehog (Gen, forAll, property, (===))
import Hedgehog.Gen qualified as Gen
import Hedgehog.Range qualified as Range
import Test.Tasty
import Test.Tasty.HUnit
import Test.Tasty.Hedgehog (testProperty)

sp :: SrcSpan
sp = mkSpan (FileId 1) 0 0

t :: Text -> Inline
t = Text sp

cs :: Text -> [Inline] -> Inline
cs = CharStyle sp

-- | Rules from patterns, by paragraph style.
rules :: [(Text, [(Text, Text)])] -> RegexRules
rules xs = boxRules [(n, [(p, s', Nothing) | (p, s') <- rs]) | (n, rs) <- xs]

-- | Rules from patterns with boxes (root ADR 0661), by paragraph style.
boxRules :: [(Text, [(Text, Text, Maybe InlineBox)])] -> RegexRules
boxRules xs = Map.fromList [(n, [(either (error . show) id (compile p), s', b) | (p, s', b) <- rs]) | (n, rs) <- xs]

-- | A box along the line of a width in em.
fit :: Rational -> Maybe InlineBox
fit w = Just (InlineBox BoxFit w Nothing)

-- | The characters of inlines, boxes and character styles taken off (root ADR 0661 I1).
chars :: [Inline] -> Text
chars = T.concat . map one
  where
    one = \case
      Text _ x -> x
      CharStyle _ _ xs -> chars xs
      Kenten _ _ xs -> chars xs
      Boxed _ _ xs -> chars xs
      Ruby _ _ a -> T.concat [x | Text _ x <- raBase a]
      _ -> "\xFFFC"

-- | The ranges of the characters of the boxes of inlines, and the boxes, from a place (root ADR 0661 I2).
boxesIn :: Int -> [Inline] -> [((Int, Int), InlineBox)]
boxesIn _ [] = []
boxesIn p (x : xs) =
  let n = T.length (chars [x])
      here = case x of
        Boxed _ b ys -> ((p, p + n), b) : boxesIn p ys
        CharStyle _ _ ys -> boxesIn p ys
        Kenten _ _ ys -> boxesIn p ys
        _ -> []
   in here <> boxesIn (p + n) xs

-- | The matches of the one paragraph of body through the rules.
matchesOf :: RegexRules -> [Inline] -> [RegexCandidate]
matchesOf r is = concat (fst (regexStylesWithMatches r (doc [Paragraph Nothing is])))

digits :: RegexRules
digits = rules [("body", [("[0-9]+", "n")])]

-- | The regex styles laid on a document, without the matches.
applyRegexStyles :: RegexRules -> Document -> Document
applyRegexStyles r = snd . regexStylesWithMatches r

-- | A paragraph of body through the rules.
para :: RegexRules -> [Inline] -> [Inline]
para r is = case map blockBody (docBlocks (applyRegexStyles r (doc [Paragraph Nothing is]))) of
  [Paragraph _ is'] -> is'
  other -> error (show other)

doc :: [BlockBody] -> Document
doc = Document (FileId 1) . map (Block sp Nothing Nothing)

bodies :: RegexRules -> [BlockBody] -> [BlockBody]
bodies r = map blockBody . docBlocks . applyRegexStyles r . doc

-- | The blocks whose inlines ADR 0368 brought under the regex styles.
data Target = AHeading | ATerm | ANote
  deriving (Bounded, Enum, Show)

-- | Rules whose matches can run over the end of a paragraph, nested and written by hand.
scopeRules :: RegexRules
scopeRules = rules [("body", [("1+2", "n"), ("2a?", "m"), ("^a", "f")])]

-- | A short paragraph: text of a small alphabet, sometimes inside a style written by hand.
genParagraph :: Gen [Inline]
genParagraph = Gen.list (Range.linear 0 3) piece
  where
    piece = Gen.choice [t <$> chunk, cs "manual" . pure . t <$> chunk]
    chunk = Gen.text (Range.linear 1 3) (Gen.element ("12a" :: String))

tests :: TestTree
tests =
  testGroup
    "regex styles (docs/adr ADR 0015)"
    [ boxTests,
      testProperty "ADR 0368 I1: inv1_regex_style_scope_property: headings, terms and note paragraphs match one paragraph at a time, as body does" $
        property $ do
          ps <- forAll (Gen.list (Range.linear 1 4) genParagraph)
          kind <- forAll (Gen.element [minBound .. maxBound :: Target])
          let asBody = para scopeRules
              notePara p = Block sp Nothing Nothing (Paragraph Nothing p)
          case kind of
            AHeading -> bodies scopeRules [Heading 1 noHeadingAttrs p | p <- ps] === [Heading 1 noHeadingAttrs (asBody p) | p <- ps]
            ATerm ->
              bodies scopeRules [DefList [DefGroup ps [map notePara ps]]]
                === [DefList [DefGroup (map asBody ps) [map (notePara . asBody) ps]]]
            ANote -> do
              -- the mark is one character of the paragraph around it; the body is matched apart
              let notesOf is = [bs | Note _ _ _ bs <- is]
                  restOf is = [i | i <- is, null (notesOf [i])]
                  out = para scopeRules [t "1", Note sp 1 Nothing (map notePara ps), t "2"]
              notesOf out === [map (notePara . asBody) ps]
              restOf out === restOf (para scopeRules [t "1", Note sp 1 Nothing [], t "2"]),
      testCase "ADR 0368 I1: inv1_regex_style_scope_case_1: a match within one paragraph: only the match" $ do
        bodies digits [Heading 1 noHeadingAttrs [t "第12章"]] @?= [Heading 1 noHeadingAttrs [t "第", cs "n" [t "12"], t "章"]]
        bodies digits [DefList [DefGroup [[t "a12"]] []]] @?= [DefList [DefGroup [[t "a", cs "n" [t "12"]]] []]]
        para digits [t "x", Note sp 1 Nothing (noteBody sp [t "b12"])] @?= [t "x", Note sp 1 Nothing (noteBody sp [t "b", cs "n" [t "12"]])],
      testCase "ADR 0368 I1: inv1_regex_style_scope_case_2: a match only across two paragraphs: none" $ do
        let onlyPair = rules [("body", [("12", "n")])]
            definition = DefList [DefGroup [[t "1"], [t "2"]] [[Block sp Nothing Nothing (Paragraph Nothing [t "2"])]]]
            notes = [Block sp Nothing Nothing (Paragraph Nothing [t "1"]), Block sp Nothing Nothing (Paragraph Nothing [t "2"])]
            headings = [Heading 1 noHeadingAttrs [t "1"], Heading 2 noHeadingAttrs [t "2"]]
        bodies onlyPair headings @?= headings
        bodies onlyPair [definition] @?= [definition]
        para onlyPair [Note sp 1 Nothing notes] @?= [Note sp 1 Nothing notes]
        -- the mark of a note and its body are apart: the mark is one replacement character
        para onlyPair [t "1", Note sp 1 Nothing (noteBody sp [t "2"])] @?= [t "1", Note sp 1 Nothing (noteBody sp [t "2"])],
      testCase "ADR 0368 I1: the hand-written styles stay inside and the generated number of a heading is not matched" $ do
        let attrs = noHeadingAttrs {haNumber = Just 12}
        bodies digits [Heading 1 attrs [cs "manual" [t "34"]]] @?= [Heading 1 attrs [cs "n" [cs "manual" [t "34"]]]]
        bodies digits [Heading 1 attrs [t "a"]] @?= [Heading 1 attrs [t "a"]]
        para digits [Note sp 1 Nothing (noteBody sp [cs "manual" [t "56"]])] @?= [Note sp 1 Nothing (noteBody sp [cs "n" [cs "manual" [t "56"]]])],
      testCase "ADR 0368: headings, terms and notes take the rules of body, not those of another paragraph style" $ do
        let other = rules [("memo", [("[0-9]+", "n")])]
        bodies other [Heading 1 noHeadingAttrs [t "1"], DefList [DefGroup [[t "2"]] []]] @?= [Heading 1 noHeadingAttrs [t "1"], DefList [DefGroup [[t "2"]] []]]
        bodies other [Paragraph (Just "memo") [t "3", Note sp 1 Nothing (noteBody sp [t "4"])]] @?= [Paragraph (Just "memo") [cs "n" [t "3"], Note sp 1 Nothing (noteBody sp [t "4"])]],
      testCase "a match is wrapped in the character style" $
        para digits [t "第12章"] @?= [t "第", cs "n" [t "12"], t "章"],
      testCase "a later rule is inside an earlier one" $
        para (rules [("body", [("[0-9]+", "n"), ("2", "m")])]) [t "12"] @?= [cs "n" [t "1"], cs "n" [cs "m" [t "2"]]],
      testCase "a style written by hand goes inside the regex style" $
        para digits [t "a1", cs "x" [t "2b"]] @?= [t "a", cs "n" [t "1", cs "x" [t "2"]], cs "x" [t "b"]],
      testCase "kenten and colour are split at the boundary and copied" $ do
        para digits [Kenten sp Nothing [t "a1"]] @?= [Kenten sp Nothing [t "a"], cs "n" [Kenten sp Nothing [t "1"]]]
        para digits [Color sp "accent" [t "1a"]] @?= [cs "n" [Color sp "accent" [t "1"]], Color sp "accent" [t "a"]],
      testCase "a match inside a ruby base is wrapped inside the base" $
        para digits [ruby ["東京12"] "とうきょう"] @?= [ruby' [Text sp "東京", CharStyle sp "n" [Text sp "12"]] "とうきょう"],
      testCase "a ruby whose whole base matches is wrapped as a whole" $
        para digits [ruby ["12"] "じゅうに"] @?= [cs "n" [ruby ["12"] "じゅうに"]],
      testCase "the text of a link is matched; the link is not split (docs/adr ADR 0182)" $ do
        let l = Link sp "https://example.com/"
        para digits [l [t "第12章"]] @?= [l [t "第", cs "n" [t "12"], t "章"]]
        para digits [l [t "12"]] @?= [cs "n" [l [t "12"]]],
      testCase "the reading is not matched" $
        para digits [ruby ["東京"] "12"] @?= [ruby ["東京"] "12"],
      testCase "adjacent rubies are matched each (root ADR 0511)" $
        para digits [ruby ["a"] "x", ruby ["1"] "y"] @?= [ruby ["a"] "x", cs "n" [ruby ["1"] "y"]],
      testCase "tcy is one replacement character" $ do
        para digits [t "a", Tcy sp (TcyLiteral "12"), t "b"] @?= [t "a", Tcy sp (TcyLiteral "12"), t "b"]
        para (rules [("body", [(".", "n")])]) [Tcy sp (TcyLiteral "12")] @?= [cs "n" [Tcy sp (TcyLiteral "12")]]
        para (rules [("body", [("a.b", "n")])]) [t "a", Number sp 3 Nothing, t "b"] @?= [cs "n" [t "a", Number sp 3 Nothing, t "b"]],
      testCase "the body of a note is matched separately" $
        para digits [t "a", Note sp 1 Nothing (noteBody sp [t "12"])] @?= [t "a", Note sp 1 Nothing (noteBody sp [cs "n" [t "12"]])],
      testCase "a note is not wrapped and cuts a run" $
        para (rules [("body", [(".+", "n")])]) [t "a", Note sp 1 Nothing (noteBody sp [t "x"]), t "b"] @?= [cs "n" [t "a"], Note sp 1 Nothing (noteBody sp [cs "n" [t "x"]]), cs "n" [t "b"]],
      testCase "an index mark and a proof comment cut a run" $
        para (rules [("body", [(".+", "n")])]) [t "a", IndexMark sp (IndexEntry [[t "k"]] [] IndexPoint), t "b"]
          @?= [cs "n" [t "a"], IndexMark sp (IndexEntry [[t "k"]] [] IndexPoint), cs "n" [t "b"]],
      testCase "the body of a sidenote has the rules of sidenote" $ do
        let r = rules [("body", [("[0-9]+", "n")]), ("sidenote", [("[a-z]+", "m")])]
        para r [t "1", Sidenote sp 1 Nothing (noteBody sp [t "2b"])] @?= [cs "n" [t "1"], Sidenote sp 1 Nothing (noteBody sp [t "2", cs "m" [t "b"]])],
      testCase "a caption has the rules of caption, not of body" $ do
        let r = rules [("body", [("[0-9]+", "n")]), ("caption", [("[a-z]+", "m")])]
            fig = FigureBlock (Figure (FigureFile "a.png") Nothing "" Nothing Nothing [Block sp Nothing Nothing (Paragraph Nothing [t "1a"])] Nothing False False Nothing noPlacement)
        bodies r [fig] @?= [FigureBlock (Figure (FigureFile "a.png") Nothing "" Nothing Nothing [Block sp Nothing Nothing (Paragraph Nothing [t "1", cs "m" [t "a"]])] Nothing False False Nothing noPlacement)],
      testCase "a line break is not wrapped and cuts a run" $ do
        let r = rules [("body", [("[0-9\\n]+", "n")])]
            out = para r [t "a1", LineBreak sp, t "2b"]
        out @?= [t "a", cs "n" [t "1"], LineBreak sp, cs "n" [t "2"], t "b"]
        map snd (validateDocument (const (Just 100)) [] (doc [Paragraph Nothing out])) @?= [],
      testCase "headings and terms use body; table cells use table" $ do
        let h = Heading 1 noHeadingAttrs [t "1"]
            tbl = TableBlock (plainTable [AlignDefault] [[t "1"]] [[[t "2"]]])
            dl = DefList [DefGroup [[t "1"]] [[Block sp Nothing Nothing (Paragraph Nothing [t "2"])]]]
            ul = BulletList [ListItem Nothing [Block sp Nothing Nothing (Paragraph Nothing [t "3"])]]
        bodies digits [h, tbl, dl, ul]
          @?= [ Heading 1 noHeadingAttrs [cs "n" [t "1"]],
                tbl,
                DefList [DefGroup [[cs "n" [t "1"]]] [[Block sp Nothing Nothing (Paragraph Nothing [cs "n" [t "2"]])]]],
                BulletList [ListItem Nothing [Block sp Nothing Nothing (Paragraph Nothing [cs "n" [t "3"]])]]
              ],
      testCase "a paragraph style uses its own rules" $ do
        let r = rules [("body", [("[0-9]+", "n")]), ("quote", [("[a-z]+", "m")])]
        bodies r [Paragraph (Just "quote") [t "1a"]] @?= [Paragraph (Just "quote") [t "1", cs "m" [t "a"]]]
        bodies r [Paragraph (Just "verse") [t "1a"]] @?= [Paragraph (Just "verse") [t "1a"]],
      testCase "the span of a wrapper runs from its first to its last element" $ do
        let a = Text (mkSpan (FileId 1) 0 2) "1"
            b = Text (mkSpan (FileId 1) 5 7) "2"
        para digits [a, Kenten (mkSpan (FileId 1) 3 8) Nothing [b]] @?= [CharStyle (mkSpan (FileId 1) 0 8) "n" [a, Kenten (mkSpan (FileId 1) 3 8) Nothing [b]]],
      testCase "the regex styles of a paragraph style come through based-on, and an empty list has none" $ do
        let st =
              defaultStyle
                { stParaStyles =
                    Map.insert "body" noParaDef {psRegexStyles = Just [RegexStyleDef "[0-9]+" "bold" Nothing Nothing]}
                      $ Map.insert "quote" noParaDef {psBasedOn = Just "body"}
                      $ Map.insert "plain" noParaDef {psRegexStyles = Just []} (stParaStyles defaultStyle)
                }
            r = regexRules st
        -- toc-1 to toc-6 are based on body too (docs/adr/0264)
        Map.keys r @?= ["body", "caption", "display-math", "quote", "sidenote", "table", "toc-1", "toc-2", "toc-3", "toc-4", "toc-5", "toc-6", "verse"]
        [s' | (_, s', _) <- Map.findWithDefault [] "quote" r] @?= ["bold"]
    ]
  where
    ruby bs rd = Ruby sp () (RubyAnnotation [Text sp b | b <- bs] rd Nothing defaultRubyOptions)
    ruby' bs rd = Ruby sp () (RubyAnnotation bs rd Nothing defaultRubyOptions)

-- | The boxes of regex styles (root ADR 0661).
boxTests :: TestTree
boxTests =
  testGroup
    "the boxes of regex styles (root ADR 0661)"
    [ testProperty "root_adr0661_i1_text: the characters with the boxes taken off are those before" $
        property $ do
          is <- forAll genBoxParagraph
          chars (para boxed is) === chars is,
      testCase "root_adr0661_i1_text: ISBN in a box of two characters, kana and digits in one of 1.5" $ do
        let r = boxRules [("body", [("[A-Z]+", "latin", fit 2), ("[ぁ-ん]+[0-9]+", "mixed", fit (3 / 2))])]
            out = para r [t "番号ISBN、", t "かな12。"]
        chars out @?= "番号ISBN、かな12。"
        [(range, ibWidth b) | (range, b) <- boxesIn 0 out] @?= [((2, 6), 2), ((7, 11), 3 / 2)]
        out @?= [t "番号", cs "latin" [Boxed sp (InlineBox BoxFit 2 Nothing) [t "ISBN"]], t "、", cs "mixed" [Boxed sp (InlineBox BoxFit (3 / 2) Nothing) [t "かな12"]], t "。"],
      testCase "root_adr0661_i1_text: three dashes make one box and one dash, the tracking inside kept" $ do
        let r = boxRules [("body", [("[―—ー]{2}", "dash", Just (InlineBox BoxFit 1 (Just (-50))))])]
            out = para r [t "あ―――い"]
        chars out @?= "あ―――い"
        out @?= [t "あ", cs "dash" [Boxed sp (InlineBox BoxFit 1 (Just (-50))) [t "――"]], t "―い"],
      testCase "root_adr0661_i2_overlap: an empty match makes no box" $
        para (boxRules [("body", [("a*", "n", fit 1)])]) [t "bbb"] @?= [t "bbb"],
      testCase "root_adr0661_i2_overlap: the later regex style takes the box when two overlap by one character" $ do
        let r = boxRules [("body", [("ab", "m", fit 1), ("bc", "n", fit 1)])]
        boxesIn 0 (para r [t "abc"]) @?= [((1, 3), InlineBox BoxFit 1 Nothing)]
        [(rcRule c, rcBoxed c, rcReason c, rcConflict c) | c <- matchesOf r [t "abc"]] @?= [(0, False, "overlap", Just 1), (1, True, "boxed", Nothing)]
        chars (para r [t "abc"]) @?= "abc",
      testCase "root_adr0661_i2_overlap: boxes next to each other are both taken" $
        map fst (boxesIn 0 (para (boxRules [("body", [("ab", "m", fit 1), ("cd", "n", fit 1)])]) [t "abcd"])) @?= [(0, 2), (2, 4)],
      testCase "root_adr0661_i2_overlap: a note, a ruby, a replacement character and a style by hand make no box" $ do
        let anyThree = boxRules [("body", [("a.b", "n", fit 1)])]
            noted = [t "a", Note sp 1 Nothing (noteBody sp [t "axb"]), t "b"]
        -- the mark is a replacement character; the body of the note is matched alone
        boxesIn 0 (para anyThree noted) @?= []
        [boxesIn 0 is | Note _ _ _ bs <- para anyThree noted, Block _ _ _ (Paragraph _ is) <- bs] @?= [[((0, 3), InlineBox BoxFit 1 Nothing)]]
        [rcReason c | c <- matchesOf anyThree noted] @?= ["replacement", "boxed"]
        boxesIn 0 (para anyThree [t "a", Tcy sp (TcyLiteral "12"), t "b"]) @?= []
        let r = boxRules [("body", [("bc", "n", fit 1)])]
        boxesIn 0 (para r [ruby ["ab"] "えーびー", t "c"]) @?= []
        [rcReason c | c <- matchesOf r [ruby ["ab"] "えーびー", t "c"]] @?= ["ruby"]
        para r [cs "manual" [t "b"], t "c"] @?= [cs "n" [cs "manual" [t "b"], t "c"]]
        [rcReason c | c <- matchesOf r [cs "manual" [t "b"], t "c"]] @?= ["manual"]
        [rcReason c | c <- matchesOf r [t "b", IndexMark sp (IndexEntry [[t "k"]] [] IndexPoint), t "c"]] @?= ["manual"],
      testCase "root_adr0710_i3_ruby: a match inside a ruby base or crossing a ruby boundary makes no box" $ do
        let inside = boxRules [("body", [("ab", "n", fit 1)])]
            cross = boxRules [("body", [("bc", "n", fit 1)])]
        boxesIn 0 (para inside [ruby ["ab"] "えーびー"]) @?= []
        [rcReason c | c <- matchesOf inside [ruby ["ab"] "えーびー"]] @?= ["ruby"]
        boxesIn 0 (para cross [ruby ["ab"] "えーびー", t "c"]) @?= []
        [rcReason c | c <- matchesOf cross [ruby ["ab"] "えーびー", t "c"]] @?= ["ruby"],
      testCase "root_adr0661_i2_overlap: a run that splits a grapheme makes no box" $
        [rcReason c | c <- matchesOf (boxRules [("body", [("a", "n", fit 1)])]) [t "a\x0301"]] @?= ["grapheme"],
      testProperty "root_adr0661_i2_overlap: the boxes do not cross and are the matches recorded as boxed" $
        property $ do
          is <- forAll genBoxParagraph
          let ranges = map fst (boxesIn 0 (para boxed is))
          and [b <= c || d <= a | (k, (a, b)) <- zip [0 :: Int ..] ranges, (c, d) <- drop (k + 1) ranges] === True
          ranges === [(rcFrom c, rcTo c) | c <- matchesOf boxed is, rcBoxed c],
      testCase "root_adr0661_i2_overlap: the bytes of the source of a match and the width of its box" $ do
        -- a text written as it is in a paragraph of the source (root ADR 0663)
        let a = Text ((mkSpan (FileId 1) 10 14) {spanSourceNode = Just (SourceNode [AnchorStep "NParagraph" 0] (mkSpan (FileId 1) 10 14))}) "abcd"
        [(rcRule c, rcSpans c, rcWidth c, rcStyled c) | c <- matchesOf (boxRules [("body", [("bc", "n", fit 2)])]) [a]]
          @?= [(0, [mkSpan (FileId 1) 11 13], Just 2, True)]
    ]
  where
    boxed = boxRules [("body", [("1+2", "n", fit 1), ("2a?", "m", Just (InlineBox BoxTcy (3 / 2) Nothing)), ("a1", "o", Nothing)])]
    ruby bs rd = Ruby sp () (RubyAnnotation [Text sp b | b <- bs] rd Nothing defaultRubyOptions)

-- | A short paragraph: text of a small alphabet, sometimes inside a style by hand, a tate-chu-yoko or a combining mark.
genBoxParagraph :: Gen [Inline]
genBoxParagraph = Gen.list (Range.linear 0 4) piece
  where
    piece = Gen.choice [t <$> chunk, cs "manual" . pure . t <$> chunk, pure (Tcy sp (TcyLiteral "12")), pure (t "1\x0301")]
    chunk = Gen.text (Range.linear 1 4) (Gen.element ("12a" :: String))
