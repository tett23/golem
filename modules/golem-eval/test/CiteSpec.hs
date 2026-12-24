-- | Citations of several keys and of a page (docs/adr/0266).
module CiteSpec (tests) where

import Control.Monad (forM_)
import Data.List (permutations, sort)
import Data.Map.Strict qualified as Map
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Text qualified as T
import Golem.Doc.IR
import Golem.Doc.Plain (inlineTextWith)
import Golem.Eval.Builtin (BuiltinInline (..))
import Golem.Eval.File.Context (EvalContext (..), PluginCommand (..), PluginHook (..), noPlugins)
import Golem.Eval.Number (renderIRNumber)
import Golem.Eval.Value (PluginArg (..), Value (..))
import Golem.Parser (parseAst)
import Golem.Syntax
import Support
import Test.Tasty
import Test.Tasty.HUnit

-- | An item of a key alone, a helper of the tests (root ADR 0495).
citeItem :: Text -> CiteItem r
citeItem k = CiteItem k Nothing [] []

ctx :: EvalContext
ctx = baseCtx {ctxCiteKeys = Set.fromList ["a", "b", "c", "d"]}

-- | The citations of a source and the codes and messages of its diagnostics.
citesOf :: Text -> ([[CiteItem ()]], [(Text, Text)])
citesOf src =
  let (ds, r) = evalSource ctx src
   in ([is | Paragraph _ xs <- resultBodies r, Cite _ is <- xs], [(diagCodeText d, diagMessage d) | d <- ds])

-- | The codes of the diagnostics of a source.
codes :: Text -> [Text]
codes = map fst . snd . citesOf

staticDiagnostics :: Text -> [Diagnostic]
staticDiagnostics src =
  let (file, _, _) = parseAst (FileId 1) src
   in staticCommandDiagnostics ctx file

page :: LocatorValue -> Maybe Locator
page = Just . Locator LocatorPage

tests :: TestTree
tests =
  testGroup
    "citations (docs/adr/0266)"
    [ testCase "root ADR 0385 I1: source accepts every declared locator kind" $
        forM_ [minBound .. maxBound] $ \label ->
          citesOf ("[cite a " <> locatorLabelName label <> "=2]\n") @?= ([[CiteItem "a" (Just (Locator label (LocNumber 2))) [] []]], []),
      testCase "root ADR 0518 I1, I3: written citation values keep their dedicated diagnostics and sites" $
        forM_ [("page=-1", "G02103"), ("page=\"\"", "G02148"), ("chapter=-1", "G02298"), ("chapter=\"\"", "G02298"), ("form=author", "G02289"), ("form=\"author\"", "G02289"), ("prefix=7", "G02299"), ("suffix=2...3", "G02299")] $ \(arg, code) -> do
          let src = "[= missing]\n\n[cite a " <> arg <> "]\n"
              (evaluated, _) = evalSource ctx src
              site d = (diagCodeText d, diagSpan d, diagMessage d)
          map diagCodeText (staticDiagnostics src) @?= [code]
          map site (staticDiagnostics src) @?= map site (filter ((== code) . diagCodeText) evaluated)
          map diagCodeText evaluated @?= ["G02002", code],
      testCase "root ADR 0518 I1, I3: cite value checks survive unrelated slot and spread failures" $ do
        let wrongSlot = "[cite a page=-1 form=author: 例]\n"
            wrongSpread = "[cite a *[0] chapter=-1 prefix=7]\n"
        sort (map diagCodeText (staticDiagnostics wrongSlot)) @?= ["G02038", "G02103", "G02289"]
        sort (codes wrongSlot) @?= ["G02038", "G02103", "G02289"]
        sort (map diagCodeText (staticDiagnostics wrongSpread)) @?= ["G02298", "G02299"]
        sort (codes wrongSpread) @?= ["G02111", "G02298", "G02299"],
      testCase "root ADR 0518 I2, I3: citation values supplied by expressions or spreads still diagnose in evaluation" $
        forM_ [("page=[= -1]", "G02103"), ("**[{chapter: -1}]", "G02298"), ("form=[= \"author\"]", "G02289"), ("prefix=[= true]", "G02299")] $ \(arg, code) -> do
          let src = "[cite a " <> arg <> "]\n"
          map diagCodeText (staticDiagnostics src) @?= []
          codes src @?= [code],
      testCase "root ADR 0385 I1: source rejects conflicting and repeated locator kinds" $ do
        forM_ [minBound .. maxBound] $ \first -> do
          let name = locatorLabelName first
          codes ("[cite a " <> name <> "=1 " <> name <> "=2]\n") @?= ["G02077", "G02296"]
          forM_ [second | second <- [minBound .. maxBound], second /= first] $ \second ->
            codes ("[cite a " <> name <> "=1 " <> locatorLabelName second <> "=2]\n") @?= ["G02295"],
      testCase "root ADR 0385 I1: source rejects unknown keywords and invalid non-page values" $ do
        codes "[cite a pages=1]\n" @?= ["G02297"]
        codes "[cite a chapter=-1]\n" @?= ["G02298"]
        codes "[cite a chapter=[= nil]]\n" @?= ["G02298"]
        codes "[cite a b chapter=2]\n" @?= ["G02300"],
      testCase "root ADR 0385 I1: locator errors retain keyword and value spans" $
        forM_ [("[cite a pages=1]\n", "G02297", (8, 13)), ("[cite a chapter=-1]\n", "G02298", (16, 18)), ("[cite a page=1 chapter=2]\n", "G02295", (15, 22))] $ \(source, code, site) ->
          let (ds, _) = evalSource ctx source
           in [(diagCodeText d, (spanStart (diagSpan d), spanEnd (diagSpan d))) | d <- ds] @?= [(code, site)],
      testCase "root ADR 0470: invalid citation forms diagnose but preserve the ordinary citation" $
        forM_ ["author", "YEAR", "\"\"", "7", "[= true]", "[= nil]", "[= [1]]", "[= 1/2]", "2...4"] $ \value ->
          let (items, ds) = citesOf ("[cite a form=" <> value <> "]\n")
           in (items, map fst ds) @?= ([[citeItem "a"]], ["G02289"]),
      testCase "root ADR 0470: cites retains ordinary items after invalid forms" $
        let (items, ds) = citesOf "[cites: [cite a form=author]|[cite b]]\n"
         in (items, map fst ds) @?= ([[citeItem "a", citeItem "b"]], ["G02289"]),
      testCase "root ADR 0470: invalid forms interleave with blocking locator errors in input order" $
        forM_ [("form=author chapter=-1", ["G02289", "G02298"]), ("chapter=-1 form=author", ["G02298", "G02289"])] $ \(arguments, expected) ->
          let (items, ds) = citesOf ("[cite a " <> arguments <> "]\n")
           in (items, map fst ds) @?= ([], expected),
      testCase "root ADR 0470: invalid forms point at the evaluated value" $
        forM_ [("[cite a form=7]\n", (13, 14)), ("[cite a form=[= true]]\n", (13, 21))] $ \(source, expected) ->
          let (ds, _) = evalSource ctx source
           in [(diagCodeText d, (spanStart (diagSpan d), spanEnd (diagSpan d))) | d <- ds] @?= [("G02289", expected)],
      testCase "root ADR 0470: the valid year citation form has no invalid-form diagnostic" $
        citesOf "[cite a form=year]\n" @?= ([[CiteYearItem "a" Nothing [] []]], []),
      testCase "root ADR 0470: cites keeps each explicit form with its key and locator" $
        let (items, ds) = citesOf "[cites: [cite a form=year chapter=3 prefix=\"<see>& \" suffix=\"!\"]|[cite b]]\n"
         in (ds, [[(citKey item, citationYearOnly item, citLocator item, [text | Text _ text <- citPrefix item], [text | Text _ text <- citSuffix item]) | item <- xs] | xs <- items])
              @?= ([], [[("a", True, Just (Locator LocatorChapter (LocNumber 3)), ["<see>& "], ["!"]), ("b", False, Nothing, [], [])]]),
      testCase "root ADR 0475 I6: citation affixes are literal text, with escaped brackets, and empty strings" $
        forM_ ["", "<a>&[cite x]", "参照: {year}"] $ \literal ->
          let written = "\"" <> T.replace "]" "\\]" (T.replace "[" "\\[" literal) <> "\""
              source = "[cite a prefix=" <> written <> " suffix=" <> written <> "]\n"
              (items, ds) = citesOf source
           in (ds, [[(foldMap (inlineTextWith renderIRNumber) (citPrefix item), foldMap (inlineTextWith renderIRNumber) (citSuffix item)) | item <- xs] | xs <- items])
                @?= ([], [[(literal, literal)]]),
      testCase "root ADR 0790 I7: a prefix and a suffix without markup are one text, with their spaces" $
        forM_ [("\"see \"", "see "), ("\" \"", " "), ("see", "see"), ("\"\\\"参\\\" \"", "\"参\" "), ("[= \"[strong: x]\"]", "[strong: x]")] $ \(value, expected) ->
          let (items, ds) = citesOf ("[cite a prefix=" <> value <> " suffix=" <> value <> "]\n")
           in (ds, [[([t | Text _ t <- citPrefix item], [t | Text _ t <- citSuffix item]) | item <- xs] | xs <- items])
                @?= ([], [[([expected], [expected])]]),
      testCase "root ADR 0790: a prefix and a suffix have the inlines of the text" $
        forM_ ["\"[upright: SM] \"", "[upright: SM]"] $ \value ->
          let (items, ds) = citesOf ("[cite a prefix=" <> value <> " suffix=" <> value <> "]\n")
           in (ds, [[(any isUpright (citPrefix item), any isUpright (citSuffix item)) | item <- xs] | xs <- items]) @?= ([], [[(True, True)]]),
      testCase "root ADR 0790: an inline that stands for its place in an affix is G02299, at any depth" $
        forM_ ["prefix", "suffix"] $ \name ->
          forM_ ["[note: 注]", "[strong: [cite b]]", "[index reading=え: 語]", "[sidenote: 注]"] $ \value ->
            let (items, ds) = citesOf ("[cite a " <> name <> "=\"" <> value <> "\"]\n")
             in (items, ds) @?= ([], [("G02299", "cite の " <> name <> " には、注、索引の印、引用、相互参照、改行を書けません")]),
      testCase "root ADR 0475 I1, I6: every non-string affix reports G02299 and removes the citation" $
        forM_ ["prefix", "suffix"] $ \name ->
          forM_ ["7", "[= true]", "[= nil]", "[= [1]]", "[= 1/2]", "2...4"] $ \value ->
            let (items, ds) = citesOf ("[cite a " <> name <> "=" <> value <> "]\n")
             in (items, map fst ds) @?= ([], ["G02299"]),
      testCase "root ADR 0475 I6: each cites slot preserves its own affixes" $
        let (items, ds) = citesOf "[cites: [cite a prefix=\"A\" suffix=\"!\"]|[cite b prefix=\"B\" suffix=\"?\"]]\n"
         in (ds, [[(citKey item, [t | Text _ t <- citPrefix item], [t | Text _ t <- citSuffix item]) | item <- xs] | xs <- items])
              @?= ([], [[("a", ["A"], ["!"]), ("b", ["B"], ["?"])]]),
      testCase "root ADR 0475 I1, I6: affix errors point at numeric and expression values" $
        forM_ [("[cite a prefix=7]\n", (15, 16)), ("[cite a suffix=[= true]]\n", (15, 23))] $ \(source, expected) ->
          let (ds, _) = evalSource ctx source
           in [(diagCodeText d, (spanStart (diagSpan d), spanEnd (diagSpan d))) | d <- ds] @?= [("G02299", expected)],
      testCase "root ADR 0385 I1: cites aggregation preserves the locator and affix IR" $
        let command = PluginCommand $ \args _ at -> case args of
              [PluginPositional (VString key)] -> Right ([Cite at [CiteItem key (Just (Locator LocatorChapter (LocNumber 2))) [Text at "cf. "] [Text at "!"]]], [])
              _ -> Left []
            custom = ctx {ctxPlugins = noPlugins {phOverrides = Map.singleton BCite command}}
            (ds, result) = evalSource custom "[cites: [cite \"a\"]|[cite \"b\"]]\n"
            itemParts item = (citKey item, citLocator item, [t | Text _ t <- citPrefix item], [t | Text _ t <- citSuffix item])
         in (map diagCodeText ds, [[itemParts item | item <- items] | Paragraph _ xs <- resultBodies result, Cite _ items <- xs])
              @?= ([], [[(key, Just (Locator LocatorChapter (LocNumber 2)), ["cf. "], ["!"]) | key <- ["a", "b"]]]),
      testCase "root ADR 0385 I1: cites keeps each page across every four-key permutation" $
        forM_ (permutations [("a", 2), ("b", 5), ("c", 7), ("d", 11)]) $ \entries ->
          let source = "[cites: " <> T.intercalate "|" ["[cite " <> key <> " page=" <> T.pack (show (number :: Integer)) <> "]" | (key, number) <- entries] <> "]\n"
           in citesOf source @?= ([[CiteItem key (page (LocNumber number)) [] [] | (key, number) <- entries]], []),
      testCase "root ADR 0385 I1: cites accepts line wrapping around slot citations" $
        citesOf "[cites:\n [cite a] |\n [cite b]\n]\n" @?= ([[citeItem "a", citeItem "b"]], []),
      testCase "root ADR 0385 I1: a duplicate points at its repeated key" $
        let (ds, _) = evalSource ctx "[cites: [cite a]|[cite b]|[cite a]]\n"
         in [(spanStart (diagSpan d), spanEnd (diagSpan d)) | d <- ds] @?= [(32, 33)],
      testCase "root ADR 0385 I1: duplicate and child errors are all reported in source order" $
        codes "[cites: [cite a]|[cite a]|[cite x]]\n" @?= ["G02147", "G02021"],
      testCase "root ADR 0385 I1: cites combines single-key citations in written order" $
        citesOf "[cites: [cite c]|[cite a]]\n" @?= ([[citeItem "c", citeItem "a"]], []),
      testCase "root ADR 0385 I1: each cites item retains its own page" $
        citesOf "[cites: [cite a page=5]|[cite b page=7...9]]\n"
          @?= ([[CiteItem "a" (page (LocNumber 5)) [] [], CiteItem "b" (page (LocRange 7 9)) [] []]], []),
      testCase "root ADR 0385 I1: cites permits surrounding slot whitespace" $
        citesOf "[cites: [cite a] | [cite b] ]\n" @?= ([[citeItem "a", citeItem "b"]], []),
      testCase "root ADR 0385 I1: duplicate cites keys are G02147" $
        codes "[cites: [cite a]|[cite b]|[cite a]]\n" @?= ["G02147"],
      testCase "root ADR 0385 I1: cites slots require one single-key citation" $
        forM_ ["[cites]", "[cites:]", "[cites: text]", "[cites: [cite a b]]", "[cites: [cite a][cite b]]", "[cites: [cite a]|]", "[cites a: [cite a]]"] $ \source ->
          assertEqual (show source) ["G02038"] (codes (source <> "\n")),
      testCase "root ADR 0385 I1: child citation errors are retained once" $
        codes "[cites: [cite x]|[cite a]]\n" @?= ["G02021"],
      testCase "I6: no cause: a citation of as many items as keys, in the order written" $ do
        citesOf "[cite a]\n" @?= ([[citeItem "a"]], [])
        citesOf "[cite c a]\n" @?= ([[citeItem "c", citeItem "a"]], [])
        citesOf "[cite a b c d]\n" @?= ([map citeItem ["a", "b", "c", "d"]], [])
        citesOf "[cite \"b\" a]\n" @?= ([[citeItem "b", citeItem "a"]], []),
      testCase "I6: the keys spread from an array, and a string of [= ...]" $ do
        citesOf "[cite *[[\"b\", \"a\"]]]\n" @?= ([[citeItem "b", citeItem "a"]], [])
        citesOf "[cite [= \"c\"]]\n" @?= ([[citeItem "c"]], []),
      testCase "I6: page is a number, a range, or text" $ do
        citesOf "[cite a page=0]\n" @?= ([[CiteItem "a" (page (LocNumber 0)) [] []]], [])
        citesOf "[cite a page=5]\n" @?= ([[CiteItem "a" (page (LocNumber 5)) [] []]], [])
        citesOf "[cite a page=5...5]\n" @?= ([[CiteItem "a" (page (LocRange 5 5)) [] []]], [])
        citesOf "[cite a page=5...7]\n" @?= ([[CiteItem "a" (page (LocRange 5 7)) [] []]], [])
        citesOf "[cite a page=xii]\n" @?= ([[CiteItem "a" (page (LocText "xii")) [] []]], [])
        citesOf "[cite a page=\"5f.\"]\n" @?= ([[CiteItem "a" (page (LocText "5f.")) [] []]], []),
      testCase "I6: G02021 for a key the bibliography does not have, once each in the order written" $ do
        citesOf "[cite x]\n" @?= ([], [("G02021", "書誌データにないキーです: x")])
        citesOf "[cite a y x]\n" @?= ([], [("G02021", "書誌データにないキーです: y"), ("G02021", "書誌データにないキーです: x")]),
      testCase "I6: G02147 for a key written twice in one citation" $ do
        citesOf "[cite a a]\n" @?= ([], [("G02147", "一つの引用に同じキーを二度書いています: a")])
        citesOf "[cite a b a a]\n" @?= ([], [("G02147", "一つの引用に同じキーを二度書いています: a"), ("G02147", "一つの引用に同じキーを二度書いています: a")]),
      testCase "I6: G02148 for a page that is no page, root ADR 0547 I2: G02103 for a negative one and G02104 for one that is no integer" $
        forM_ [("\"\"", "G02148"), ("-1", "G02103"), ("[= 1/2]", "G02104"), ("[= true]", "G02148"), ("[= nil]", "G02148"), ("[= [1, 2]]", "G02148"), ("[= -1...3]", "G02103")] $ \(v, code) ->
          assertEqual (show v) [code] (codes ("[cite a page=" <> v <> "]\n")),
      testCase "I6: G02149 for a page of two keys or more" $ do
        citesOf "[cite a b page=5]\n" @?= ([], [("G02149", "page は文献を一つだけ引く cite に書きます")])
        codes "[cite a b c page=5]\n" @?= ["G02149"],
      testCase "I6: G02150 for an argument that is no key" $ do
        citesOf "[cite [= 1]]\n" @?= ([], [("G02150", "cite のキーは名前か文字列で書きます")])
        codes "[cite a [= true]]\n" @?= ["G02150"],
      testCase "I6: G02151 for no key" $ do
        citesOf "[cite]\n" @?= ([], [("G02151", "cite には書誌データのキーを書きます")])
        codes "[cite page=5]\n" @?= ["G02151"],
      testCase "I6, I8: several causes each in the order written, and no citation" $ do
        codes "[cite x a a]\n" @?= ["G02021", "G02147"]
        codes "[cite a x page=\"\"]\n" @?= ["G02021", "G02148", "G02149"]
        codes "[cite [= 1] y y]\n" @?= ["G02150", "G02021", "G02147"]
        codes "[cite page=-1]\n" @?= ["G02103", "G02151"]
        -- the same source, the same diagnostics in the same order
        citesOf "[cite x a a page=-1]\n" @?= citesOf "[cite x a a page=-1]\n",
      testCase "cite takes no prose slot, as before (G02038)" $
        codes "[cite a: x]\n" @?= ["G02038"]
    ]
  where
    isUpright = \case
      Upright {} -> True
      _ -> False
