{- | The causes of manifest.toml and style.toml that root ADR 0547 moves
off G03001, G03006, G03013, G03014, G03015, G03017, G03020, G03022,
G03024 and G03256, each to a code of its own, by the reviewed table
(docs/research/2026-12-08-adr-0547-diagnostic-split-table.md): each cause
alone gives its code (I2), the causes left on an old code keep it, and two
causes in one input give each code once (I2). The severity stays an error
(I3).
-}
module DiagnosticSplitSpec (tests) where

import Data.List (sort)
import Data.Text (Text)
import Data.Text qualified as T
import Golem.Length (Sp (..))
import Golem.Project (parseManifest)
import Golem.Project.Style.Checks (parseStyle)
import Golem.Project.Style.Types (Dim (..), oversizedDim, parseDim, parseSignedDim)
import Golem.Syntax
import Test.Tasty
import Test.Tasty.HUnit

-- | The codes of the diagnostics, all of them errors (I3).
codesOf :: Either [Diagnostic] a -> [Text]
codesOf = \case
  Left ds | all ((== Error) . diagSeverity) ds -> map ((\(DiagnosticCode c) -> c) . diagCode) ds
  Left ds -> map (\d -> let DiagnosticCode c = diagCode d in c <> " (not an error)") ds
  Right _ -> []

manifestCodes :: Text -> [Text]
manifestCodes = codesOf . parseManifest (FileId 0)

styleCodes :: Text -> [Text]
styleCodes = codesOf . parseStyle (FileId 0)

-- | A manifest of one chapter and an HTML target, with lines added to [metadata].
manifest :: Text -> Text
manifest metadata =
  T.unlines
    [ "chapters = [\"a.gm\"]",
      "",
      "[metadata]",
      "id = \"urn:uuid:00000000-0000-4000-8000-000000000000\"",
      "title = \"テスト\"",
      "language = \"ja\"",
      "date = 2026-10-11",
      metadata,
      "",
      "[targets.html]"
    ]

-- | An aki set of one rule.
akiRule :: Text -> Text
akiRule r = "[aki-sets.a]\nrules = [" <> r <> "]\n"

tests :: TestTree
tests =
  testGroup
    "root ADR 0547 G03"
    [ manifestTests,
      styleTests,
      referenceTests,
      pageTests,
      akiTests,
      valueTests,
      restTests,
      readTests
    ]

manifestTests :: TestTree
manifestTests =
  testGroup
    "manifest.toml"
    [ testCase "root ADR 0547 I2, I3: a missing required key is G03135" $
        manifestCodes (T.replace "title = \"テスト\"\n" "" (manifest "")) @?= ["G03135"],
      testCase "root ADR 0547 I2, I3: an unknown key is G03136" $
        manifestCodes (manifest "nosuch = 1") @?= ["G03136"],
      testCase "root ADR 0547 I2, I3: a role out of its words, a pdfa it does not take and a wrong type are G03137" $ do
        manifestCodes (manifest "creators = [{ name = \"a\", role = \"x\" }]") @?= ["G03137"]
        manifestCodes (manifest "" <> "\n[targets.pdf]\npdfa = \"1b\"\n") @?= ["G03137"]
        manifestCodes (T.replace "title = \"テスト\"" "title = 1" (manifest "")) @?= ["G03137"],
      testCase "root ADR 0547 I2, I3: no output target is G03138" $
        manifestCodes (T.replace "[targets.html]" "[targets]" (manifest "")) @?= ["G03138"],
      testCase "root ADR 0744 A2: a manifest without [targets] reads the HTML target, and is not G03138" $
        manifestCodes (T.replace "[targets.html]" "" (manifest "")) @?= [],
      testCase "root ADR 0547 I2, I3: printings out of their order are G03140" $
        manifestCodes (manifest "printings = [{ edition = 1, printing = 2, date = 2026-01-01 }, { edition = 1, printing = 1, date = 2026-01-02 }]") @?= ["G03140"],
      testCase "root ADR 0547 I2, I3: elements of silence-notices that are no code or no string are G03158" $
        manifestCodes (manifest "" <> "\n[diagnostics]\nsilence-notices = [\"x\", 1]\n") @?= ["G03158", "G03158"],
      testCase "root ADR 0547 I2, I3: a code of the other list is G03159, an error G03024" $ do
        manifestCodes (manifest "" <> "\n[diagnostics]\nsilence-notices = [\"G07047\"]\n") @?= ["G03159"]
        manifestCodes (manifest "" <> "\n[diagnostics]\nsilence-info = [\"G02062\"]\n") @?= ["G03159"]
        manifestCodes (manifest "" <> "\n[diagnostics]\nsilence-notices = [\"G01001\"]\n") @?= ["G03024"],
      testCase "root ADR 0547 I2: an element that is no code and a code of the other list are G03158 and G03159 once each" $
        manifestCodes (manifest "" <> "\n[diagnostics]\nsilence-notices = [\"x\", \"G07047\"]\n") @?= ["G03158", "G03159"],
      testCase "root ADR 0547 I3: a TOML syntax error stays G03001" $
        manifestCodes "[metadata\n" @?= ["G03001"]
    ]

styleTests :: TestTree
styleTests =
  testGroup
    "style.toml"
    [ testCase "root ADR 0744 A2: a gap of [lists] in the form of a name refers to [values] (G03257), and a negative gap is G03022" $ do
        styleCodes "[lists]\ngap = \"wide\"\n" @?= ["G03257"]
        styleCodes "[lists]\ngap = \"-1zw\"\n" @?= ["G03022"],
      testCase "root ADR 0547 I2, I3: unknown keys of style.toml, [page.size], [aki-sets] and [lists] are G03136" $ do
        styleCodes "[page]\nsize = \"A5\"\nnosuch = 1\n" @?= ["G03136"]
        styleCodes "[page.size]\nwidth = \"100mm\"\nheight = \"100mm\"\nnosuch = 1\n" @?= ["G03136"]
        styleCodes "[aki-sets.x]\nnosuch = 1\n" @?= ["G03136"]
        styleCodes "[lists]\nnosuch = 1\n" @?= ["G03136"],
      testCase "root ADR 0547 I2, I3: a value of a wrong type is G03142" $
        styleCodes "[paragraph-styles.quote]\nbased-on = 1\n" @?= ["G03142"],
      testCase "root ADR 0547 I2, I3: values out of their range are G03143" $ do
        styleCodes "[color.swatches.red]\ncmyk = [0, 101, 0, 0]\n" @?= ["G03143"]
        styleCodes "[composition]\nexplicit-hyphen-penalty = 10001\n" @?= ["G03143"],
      testCase "root ADR 0869 I6: a length of 2^40 - 1 sp is read, one of 2^40 sp is G03143, either way" $ do
        let below = "16777215.9999847412109375pt"
            over = "16777216pt"
            free = "[page]\nsize = \"B6\"\n[page.grid]\nfont-size = \"10pt\"\ncharacters = 20\nlines = 20\nline-pitch = \"16pt\"\nposition = { top = \"18mm\", gutter = \"20mm\" }\nalignment = \"free\"\n"
        parseDim below @?= Just (Abs (Sp (2 ^ (40 :: Int) - 1)))
        parseSignedDim ("-" <> below) @?= Just (Abs (Sp (1 - 2 ^ (40 :: Int))))
        [parseDim over, parseSignedDim ("-" <> over)] @?= [Nothing, Nothing]
        [oversizedDim t | t <- [below, "-" <> below, over, "-" <> over, "8388607.9zw", "8388608zw", "16777216", "広い"]] @?= [False, False, True, True, False, True, False, False]
        let places =
              [ \t -> "[paragraph-styles.x]\nindent = \"" <> t <> "\"\n",
                \t -> "[values.length]\nx = \"" <> t <> "\"\n",
                \t -> "[character-styles.x]\nunderline = { weight = \"" <> t <> "\" }\n",
                \t -> "[character-styles.x]\nunderline = { offset = \"-" <> t <> "\" }\n",
                \t -> free <> "[paragraph-styles.x]\nline-pitch = \"" <> t <> "\"\n",
                \t -> free <> "[paragraph-styles.x]\nspace-before = \"" <> t <> "\"\n"
              ]
        [filter (`elem` ["G03006", "G03143"]) (styleCodes (at below)) | at <- places] @?= map (const []) places
        [styleCodes (at over) | at <- places] @?= map (const ["G03143"]) places,
      testCase "root ADR 0547 I2, I3: two keys that do not go together are G03144" $ do
        styleCodes "[page]\nsize = \"A5\"\n[page.grid]\nfont-size = \"13Q\"\nline-pitch = \"20Q\"\ncharacters = 20\nlines = 20\ncolumns = 2\nposition = { top = \"20mm\", gutter = \"20mm\" }\n" @?= ["G03144"]
        styleCodes "[paragraph-styles.code]\nline-pitch = \"20Q\"\n" @?= ["G03144"],
      testCase "root ADR 0547 I2, I3: retired tables and keys are G03145" $ do
        styleCodes "[emphasis]\nbold-font = \"b.otf\"\n" @?= ["G03145"]
        styleCodes "[verse]\nindent = \"1zw\"\n" @?= ["G03145"]
        styleCodes "[sidenotes]\nwidth = \"30mm\"\ngap = \"5mm\"\nsize = \"10Q\"\n" @?= ["G03145"],
      testCase "root ADR 0547 I2, I3: a name of a style or a gradient of the wrong form is G03146" $ do
        styleCodes "[character-styles.\"a b\"]\nsize = \"10Q\"\n" @?= ["G03146"]
        styleCodes "[color.swatches.red]\ncmyk = [0, 100, 100, 0]\n[gradients.Bad]\nkind = \"linear\"\nfrom = [\"0pt\", \"0pt\"]\nto = [\"20pt\", \"20pt\"]\nstops = [{ at = 0, color = \"red\" }, { at = 1, color = \"red\" }]\n" @?= ["G03146"],
      testCase "root ADR 0547 I2: an unknown key and a value out of its range are G03136 and G03143 once each" $
        styleCodes "[color.swatches.red]\ncmyk = [0, 101, 0, 0]\nnosuch = 1\n" @?= ["G03143", "G03136"],
      testCase "root ADR 0547 I3: a TOML syntax error stays G03006" $
        styleCodes "[page\n" @?= ["G03006"]
    ]

referenceTests :: TestTree
referenceTests =
  testGroup
    "references of style.toml"
    [ testCase "root ADR 0547 I2, I3: a missing style of a separator and a missing swatch of a stop are G03013" $ do
        styleCodes "[separators.star]\nkind = \"text\"\ntext = \"*\"\ncharacter-style = \"nosuch\"\n" @?= ["G03013"]
        styleCodes "[gradients.g]\nkind = \"linear\"\nfrom = [\"0pt\", \"0pt\"]\nto = [\"20pt\", \"20pt\"]\nstops = [{ at = 0, color = \"nosuch\" }, { at = 1, color = \"nosuch\" }]\n" @?= ["G03013"],
      testCase "root ADR 0793 I6: stops of different overprints and more than 32 plates are G03435" $ do
        let plates n = T.concat ["[[plate]]\nname = \"P" <> number i <> "\"\nrole = \"spot\"\ncmyk = [0, 0, 0, 65535]\n" | i <- [1 .. n]]
            number = T.pack . show :: Int -> Text
            spread from to = "{ plates = { " <> T.intercalate ", " ["P" <> number i <> " = 65535" | i <- [from .. to]] <> " } }"
            gradient swatches stops =
              "[color.swatches]\n" <> T.concat [n <> " = " <> v <> "\n" | (n, v) <- swatches] <> "[gradients.g]\nkind = \"linear\"\nfrom = [\"0pt\", \"0pt\"]\nto = [\"20pt\", \"20pt\"]\nstops = [" <> T.intercalate ", " ["{ at = " <> at <> ", color = \"" <> n <> "\" }" | (at, n) <- zip ["0", "1"] stops] <> "]\n"
            ink = "cmyk = [0, 50, 0, 0]"
            two a b = styleCodes (gradient [("a", "{ " <> ink <> a <> " }"), ("b", "{ " <> ink <> b <> " }")] ["a", "b"])
        two ", overprint-fill = true" "" @?= ["G03435"]
        two ", overprint-fill = true, overprint-mode = 1" ", overprint-fill = true, overprint-mode = 0" @?= ["G03435"]
        two ", overprint-fill = true, overprint-mode = 1" ", overprint-fill = true, overprint-mode = 1" @?= []
        two ", overprint-stroke = true, overprint-mode = 1" "" @?= []
        two ", overprint-fill = false, overprint-mode = 1" ", overprint-fill = false, overprint-mode = 0" @?= []
        -- every plate alone; then with the four process colours
        [styleCodes (plates n <> gradient [("a", spread 1 16), ("b", spread 17 n)] ["a", "b"]) | n <- [32, 33]] @?= [[], ["G03435"]]
        [styleCodes (plates n <> gradient [("a", spread 1 n), ("b", "{ " <> ink <> " }")] ["a", "b"]) | n <- [28, 29]] @?= [[], ["G03435"]],
      testCase "root ADR 0547 I2, I3: based-on in a cycle is G03147" $
        styleCodes "[character-styles.a]\nbased-on = \"b\"\n[character-styles.b]\nbased-on = \"a\"\n" @?= ["G03147"],
      testCase "root ADR 0547 I2, I3: based-on on body and on code is G03148" $ do
        styleCodes "[paragraph-styles.body]\nbased-on = \"quote\"\n[paragraph-styles.quote]\nsize = \"10Q\"\n" @?= ["G03148"]
        styleCodes "[paragraph-styles.quote]\nbased-on = \"code\"\n" @?= ["G03148"],
      testCase "root ADR 0547 I3: a missing based-on stays G03013" $
        styleCodes "[character-styles.a]\nbased-on = \"nosuch\"\n" @?= ["G03013"],
      testCase "root ADR 0547 I2: a missing based-on and a cycle are G03013 and G03147" $
        styleCodes "[character-styles.a]\nbased-on = \"b\"\n[character-styles.b]\nbased-on = \"a\"\n[character-styles.c]\nbased-on = \"nosuch\"\n" @?= ["G03013", "G03147"]
    ]

pageTests :: TestTree
pageTests =
  testGroup
    "running heads, regular expressions and the page size"
    [ testCase "root ADR 0547 I2, I3: content with even is G03149, a content out of its words stays G03014" $ do
        styleCodes "[masters.m.running-head]\nposition = \"top-outside\"\ncontent = \"title\"\neven = \"title\"\n" @?= ["G03149"]
        styleCodes "[masters.m.running-head]\nposition = \"top-outside\"\ncontent = \"nosuch\"\n" @?= ["G03014"],
      testCase "root ADR 0547 I2, I3: a repetition over the limit is G03151, a lookahead outside the dialect stays G03015" $ do
        styleCodes "[character-styles.em]\nsize = \"10Q\"\n[[paragraph-styles.body.regex-styles]]\npattern = \"a{70000}\"\nstyle = \"em\"\n" @?= ["G03151"]
        styleCodes "[character-styles.em]\nsize = \"10Q\"\n[[paragraph-styles.body.regex-styles]]\npattern = \"(?<n>a)\"\nstyle = \"em\"\n" @?= ["G03015"],
      testCase "root ADR 0547 I2, I3: a page size without height is G03152" $
        styleCodes "[page.size]\nwidth = \"100mm\"\n" @?= ["G03152"],
      testCase "root ADR 0547 I2, I3: a page size of 0mm or in zw is G03153, an unknown name stays G03017" $ do
        styleCodes "[page.size]\nwidth = \"0mm\"\nheight = \"100mm\"\n" @?= ["G03153"]
        styleCodes "[page.size]\nwidth = \"10zw\"\nheight = \"100mm\"\n" @?= ["G03153"]
        styleCodes "[page]\nsize = \"Z9\"\n" @?= ["G03017"]
    ]

akiTests :: TestTree
akiTests =
  testGroup
    "aki"
    [ testCase "root ADR 0547 I2, I3: amounts out of their order are G03154" $
        styleCodes (akiRule "{ before = \"kana\", after = \"kana\", optimum = \"四分\", minimum = \"二分\" }") @?= ["G03154"],
      testCase "root ADR 0547 I2, I3: wrong classes are G03155" $ do
        styleCodes (akiRule "{ before = \"nosuch\", after = \"kana\", optimum = \"四分\" }") @?= ["G03155"]
        styleCodes (akiRule "{ before = \"line-end\", after = \"kana\", optimum = \"四分\" }") @?= ["G03155"]
        styleCodes (akiRule "{ before = [], after = \"kana\", optimum = \"四分\" }") @?= ["G03155"]
        styleCodes (akiRule "{ before = 1, after = \"kana\", optimum = \"四分\" }") @?= ["G03155"],
      testCase "root ADR 0547 I2, I3: a set of the name of a built-in set is G03156" $
        styleCodes "[aki-sets.gyomatsu-yakumono-zenkaku]\n" @?= ["G03156"],
      testCase "root ADR 0547 I2, I3: an aki name in a dimension is G03157" $
        styleCodes "[paragraph-styles.quote]\nindent = \"二分\"\n" @?= ["G03157"],
      testCase "root ADR 0547 I3: an amount it cannot read stays G03020" $
        styleCodes (akiRule "{ before = \"kana\", after = \"kana\", optimum = \"十分\" }") @?= ["G03020"]
    ]

valueTests :: TestTree
valueTests =
  testGroup
    "[values]"
    [ testCase "root ADR 0547 I2, I3: a cycle of declarations is G03162" $
        styleCodes "[values.length]\na = \"b\"\nb = \"a\"\n" @?= ["G03162"],
      testCase "root ADR 0547 I2, I3: values that are no table and a kind that is no table are G03163" $ do
        styleCodes "values = 1\n" @?= ["G03163"]
        styleCodes "[values]\nlength = 1\n" @?= ["G03163"],
      testCase "root ADR 0547 I3: a declared value out of its kind stays G03256" $
        styleCodes "[values.length]\na = true\n" @?= ["G03256"]
    ]

-- | A page with a grid of 30 characters of 10pt in facing mode.
gridPage :: Text
gridPage = "[page]\nsize = \"A5\"\n[page.grid]\nfont-size = \"10pt\"\ncharacters = 30\nlines = 30\nline-pitch = \"16pt\"\nposition = { top = \"20mm\", gutter = \"20mm\" }\n"

-- | The causes left on G03006 after the table, decided on 2026-12-09.
restTests :: TestTree
restTests =
  testGroup
    "G03006 decided on 2026-12-09"
    [ testCase "root ADR 0547 I2, I3: a missing required key of style.toml is G03166" $
        styleCodes "[character-styles.em]\nsize = \"10Q\"\n[[paragraph-styles.body.regex-styles]]\npattern = \"a\"\n" @?= ["G03166"],
      testCase "root ADR 0547 I2, I3: facing mode without a gutter is G03166, with left G03144" $ do
        styleCodes (T.replace "gutter = \"20mm\"" "" gridPage) @?= ["G03166"]
        styleCodes (T.replace "gutter = \"20mm\"" "gutter = \"20mm\", left = \"20mm\"" gridPage) @?= ["G03144"],
      testCase "root ADR 0547 I2, I3: a rule of a separator longer than the line is G03143" $ do
        styleCodes (gridPage <> "[separators.r]\nkind = \"rule\"\n[separators.r.rule]\nlength = \"40zw\"\n") @?= ["G03143"]
        styleCodes (gridPage <> "[separators.r]\nkind = \"rule\"\n[separators.r.rule]\nlength = \"20zw\"\n") @?= [],
      testCase "root ADR 0547 I2, I3: a negative padding and border-radius are G03143, a border-width in zw stays G03006" $ do
        styleCodes "[paragraph-styles.code]\npadding = \"-1zw\"\n" @?= ["G03143"]
        styleCodes "[paragraph-styles.quote]\nborder-radius = \"-1pt\"\n" @?= ["G03143"]
        styleCodes "[character-styles.code]\npadding = \"-1pt\"\n" @?= ["G03143"]
        styleCodes "[paragraph-styles.quote]\nborder-width = \"1zw\"\n" @?= ["G03006"],
      testCase "root ADR 0547 I2, I3: keys a style cannot take are G03144" $ do
        styleCodes "[paragraph-styles.caption]\nrule-before = { weight = \"1pt\" }\n" @?= ["G03144"]
        styleCodes "[paragraph-styles.caption]\npadding = \"1zw\"\n" @?= ["G03144"]
        styleCodes "[paragraph-styles.table]\nindent = \"1zw\"\n" @?= ["G03144"]
        styleCodes "[character-styles.term]\npadding = \"1pt\"\n" @?= ["G03144"]
        styleCodes "[character-styles.term]\nwrap-mark = \"→\"\n" @?= ["G03144"]
        styleCodes "[color.swatches.x]\ncmyk = [0, 0, 0, 10]\n[paragraph-styles.quote]\nbackground = \"x\"\nrule-before = { weight = \"1pt\" }\n" @?= ["G03144"],
      testCase "root ADR 0547 I2, I3: a rule left with no length by its indents is G03143" $
        styleCodes (gridPage <> "[paragraph-styles.section]\nrule-before = { weight = \"1pt\", start-indent = \"30zw\" }\n") @?= ["G03143"],
      testCase "root ADR 0547 I2: a key a style cannot take and a negative padding are G03144 and G03143 once each" $
        sort (styleCodes "[character-styles.term]\nwrap-mark = \"→\"\n[character-styles.code]\npadding = \"-1pt\"\n") @?= ["G03143", "G03144"]
    ]

{- | The causes a reader of style.toml finds when it reads a value, decided
on 2026-12-09: a value out of its range is G03143 and a value of a wrong
type G03142 there too, as after reading; a separator whose function is
outside the root is G03003, as when the build finds it; the other causes
of a separator take the code of the same cause elsewhere; G03006 keeps the
values written in a wrong form.
-}
readTests :: TestTree
readTests =
  testGroup
    "causes found when style.toml is read"
    [ testCase "root ADR 0547 I2, I3: a halftone, a hidden folio and a heading level out of their range are G03143" $ do
        styleCodes "[halftones.a]\ndpi = 100\n" @?= ["G03143"]
        styleCodes "[hidden-folio]\nsize = \"0pt\"\n" @?= ["G03143"]
        styleCodes "[headings.7]\n" @?= ["G03143"],
      testCase "root ADR 0547 I2, I3: a negative dimension where a dimension is not negative is G03143" $ do
        styleCodes "[paragraph-styles.quote]\nborder-width = \"-1pt\"\n" @?= ["G03143"]
        styleCodes "[paragraph-styles.quote]\nindent = \"-1zw\"\n" @?= ["G03143"],
      testCase "root ADR 0547 I2, I3: a gradient stop and a radius out of their range are G03143, from and to at one point G03144" $ do
        let swatch = "[color.swatches.red]\ncmyk = [0, 100, 100, 0]\n"
            radial written radius = swatch <> "[gradients.g]\nkind = \"radial\"\ncenter = [\"0pt\", \"0pt\"]\nradius = " <> radius <> "\nstops = " <> written <> "\n"
            stops = "[{ at = 0, color = \"red\" }, { at = 1, color = \"red\" }]"
        styleCodes (radial stops "\"0pt\"") @?= ["G03143"]
        styleCodes (radial "[{ at = 0, color = \"red\" }, { at = 2, color = \"red\" }]" "\"5pt\"") @?= ["G03143"]
        styleCodes (radial "[{ at = 0, color = \"red\" }, { at = \"1\", color = \"red\" }]" "\"5pt\"") @?= ["G03142"]
        styleCodes (swatch <> "[gradients.g]\nkind = \"linear\"\nfrom = [\"1pt\", \"1pt\"]\nto = [\"1pt\", \"1pt\"]\nstops = " <> stops <> "\n") @?= ["G03144"],
      testCase "root ADR 0547 I2, I3: a value of a wrong type that a reader of Golem rejects is G03142" $ do
        styleCodes "[hidden-folio]\nsize = 1\n" @?= ["G03142"]
        styleCodes "[paragraph-styles.quote]\nline-pitch = 1\n" @?= ["G03142"]
        styleCodes "[paragraph-styles.quote]\nrule-before = { length = \"10mm\", color = 1 }\n" @?= ["G03142"]
        styleCodes "[halftones.a]\ndpi = 600\n[halftones.a.c]\nlpi = 175\nangle = \"15\"\n" @?= ["G03142"],
      testCase "root ADR 0547 I3: values written in a wrong form stay G03006" $ do
        styleCodes "[hidden-folio]\nsize = \"12\"\n" @?= ["G03006"]
        styleCodes "[hidden-folio]\nsize = \"1zw\"\n" @?= ["G03006"]
        styleCodes "[paragraph-styles.quote]\nrule-before = true\n" @?= ["G03006"]
        styleCodes "[paragraph-styles.quote]\nborder-style = \"wavy\"\n" @?= ["G03006"],
      testCase "root ADR 0547 I2, I3: an unknown kind of [code.colors] is G03136" $
        styleCodes "[code.colors]\nnothere = \"x\"\n" @?= ["G03136"],
      testCase "root ADR 0547 I2, I3: a negative overhang of ruby is G03143" $
        styleCodes "[composition.ruby]\noverhang = \"-1pt\"\n" @?= ["G03143"],
      testCase "root ADR 0547 I2, I3: a separator outside the root is G03003" $ do
        styleCodes "[separators.s]\nfunction = \"../scene.emet\"\ncommand = \"scene\"\n" @?= ["G03003"]
        styleCodes "[separators.s]\nfunction = \"/abs/scene.emet\"\ncommand = \"scene\"\n" @?= ["G03003"],
      testCase "root ADR 0547 I2, I3: the causes of a separator have the codes of the same causes elsewhere" $ do
        let separator body = styleCodes ("[separators.s]\n" <> body)
        separator "kind = \"blank\"\n" @?= ["G03166"]
        separator "kind = \"blank\"\nlines = 0\n" @?= ["G03143"]
        separator "kind = \"blank\"\nlines = 1\ntext = \"*\"\n" @?= ["G03144"]
        separator "kind = \"rule\"\nspace-before = -1\n" @?= ["G03143"]
        separator "kind = \"rule\"\nalign = \"middle\"\n" @?= ["G03006"]
        separator "kind = \"rule\"\nlines = 1\n" @?= ["G03144"]
        separator "kind = \"text\"\n" @?= ["G03166"]
        separator "kind = \"text\"\ntext = \"\"\n" @?= ["G03006"]
        separator "kind = \"text\"\ntext = \"*\"\nrule = { length = \"1zw\" }\n" @?= ["G03144"]
        separator "kind = \"dots\"\n" @?= ["G03006"]
        separator "lines = 1\n" @?= ["G03166"]
        separator "function = \"scene.emet\"\n" @?= ["G03166"]
        separator "function = \"scene.txt\"\ncommand = \"scene\"\n" @?= ["G03006"]
        separator "kind = \"blank\"\nlines = 1\nfunction = \"scene.emet\"\ncommand = \"scene\"\n" @?= ["G03144"]
        separator "function = \"scene.emet\"\ncommand = \"scene\"\nlines = 1\n" @?= ["G03144"],
      testCase "root ADR 0547 I2: a value out of its range when it is read and an unknown key are G03143 and G03136 once each" $
        sort (styleCodes "[hidden-folio]\nsize = \"0pt\"\nnosuch = 1\n") @?= ["G03136", "G03143"]
    ]
