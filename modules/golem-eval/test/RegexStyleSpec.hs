-- | Regex styles laid on the semantic IR (docs/adr ADR 0015).
module RegexStyleSpec (tests) where

import Data.Map.Strict qualified as Map
import Data.Text (Text)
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
rules xs = Map.fromList [(n, [(either (error . show) id (compile p), s) | (p, s) <- rs]) | (n, rs) <- xs]

digits :: RegexRules
digits = rules [("body", [("[0-9]+", "n")])]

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
    [ testProperty "ADR 0368 I1: inv1_regex_style_scope_property: headings, terms and note paragraphs match one paragraph at a time, as body does" $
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
        para digits [ruby [(["東京12"], Just "とうきょう")]] @?= [ruby' [([Text sp "東京", CharStyle sp "n" [Text sp "12"]], Just "とうきょう")]],
      testCase "a ruby whose whole base matches is wrapped as a whole" $
        para digits [ruby [(["12"], Just "じゅうに")]] @?= [cs "n" [ruby [(["12"], Just "じゅうに")]]],
      testCase "the text of a link is matched; the link is not split (docs/adr ADR 0182)" $ do
        let l = Link sp "https://example.com/"
        para digits [l [t "第12章"]] @?= [l [t "第", cs "n" [t "12"], t "章"]]
        para digits [l [t "12"]] @?= [cs "n" [l [t "12"]]],
      testCase "the reading is not matched" $
        para digits [ruby [(["東京"], Just "12")]] @?= [ruby [(["東京"], Just "12")]],
      testCase "a ruby of several segments split by the match" $
        para digits [ruby [(["a"], Just "x"), (["1"], Just "y")]] @?= [ruby' [([Text sp "a"], Just "x"), ([CharStyle sp "n" [Text sp "1"]], Just "y")]],
      testCase "tcy is one replacement character" $ do
        para digits [t "a", Tcy sp (TcyLiteral "12"), t "b"] @?= [t "a", Tcy sp (TcyLiteral "12"), t "b"]
        para (rules [("body", [(".", "n")])]) [Tcy sp (TcyLiteral "12")] @?= [cs "n" [Tcy sp (TcyLiteral "12")]]
        para (rules [("body", [("a.b", "n")])]) [t "a", Number sp 3 Nothing, t "b"] @?= [cs "n" [t "a", Number sp 3 Nothing, t "b"]],
      testCase "the body of a note is matched separately" $
        para digits [t "a", Note sp 1 Nothing (noteBody sp [t "12"])] @?= [t "a", Note sp 1 Nothing (noteBody sp [cs "n" [t "12"]])],
      testCase "a note is not wrapped and cuts a run" $
        para (rules [("body", [(".+", "n")])]) [t "a", Note sp 1 Nothing (noteBody sp [t "x"]), t "b"] @?= [cs "n" [t "a"], Note sp 1 Nothing (noteBody sp [cs "n" [t "x"]]), cs "n" [t "b"]],
      testCase "an index mark and a proof comment cut a run" $
        para (rules [("body", [(".+", "n")])]) [t "a", IndexMark sp (IndexEntry ["k"] [] IndexPoint), t "b"]
          @?= [cs "n" [t "a"], IndexMark sp (IndexEntry ["k"] [] IndexPoint), cs "n" [t "b"]],
      testCase "the body of a sidenote has the rules of sidenote" $ do
        let r = rules [("body", [("[0-9]+", "n")]), ("sidenote", [("[a-z]+", "m")])]
        para r [t "1", Sidenote sp 1 Nothing (noteBody sp [t "2b"])] @?= [cs "n" [t "1"], Sidenote sp 1 Nothing (noteBody sp [t "2", cs "m" [t "b"]])],
      testCase "a caption has the rules of caption, not of body" $ do
        let r = rules [("body", [("[0-9]+", "n")]), ("caption", [("[a-z]+", "m")])]
            fig = FigureBlock (Figure "a.png" Nothing "" Nothing Nothing [Block sp Nothing Nothing (Paragraph Nothing [t "1a"])] Nothing False False Nothing noPlacement)
        bodies r [fig] @?= [FigureBlock (Figure "a.png" Nothing "" Nothing Nothing [Block sp Nothing Nothing (Paragraph Nothing [t "1", cs "m" [t "a"]])] Nothing False False Nothing noPlacement)],
      testCase "a line break is not wrapped and cuts a run" $ do
        let r = rules [("body", [("[0-9\\n]+", "n")])]
            out = para r [t "a1", LineBreak sp, t "2b"]
        out @?= [t "a", cs "n" [t "1"], LineBreak sp, cs "n" [t "2"], t "b"]
        validateDocument (const (Just 100)) [] (doc [Paragraph Nothing out]) @?= [],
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
                    Map.insert "body" noParaDef {psRegexStyles = Just [RegexStyleDef "[0-9]+" "bold"]}
                      $ Map.insert "quote" noParaDef {psBasedOn = Just "body"}
                      $ Map.insert "plain" noParaDef {psRegexStyles = Just []} (stParaStyles defaultStyle)
                }
            r = regexRules st
        -- toc-1 to toc-6 are based on body too (docs/adr/0264)
        Map.keys r @?= ["body", "caption", "quote", "sidenote", "table", "toc-1", "toc-2", "toc-3", "toc-4", "toc-5", "toc-6", "verse"]
        map snd (Map.findWithDefault [] "quote" r) @?= ["bold"]
    ]
  where
    ruby segs = Ruby sp () [RubySegment [Text sp b | b <- bs] rd | (bs, rd) <- segs]
    ruby' segs = Ruby sp () [RubySegment bs rd | (bs, rd) <- segs]
