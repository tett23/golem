-- | The markup in the terms of [index] (root ADR 0789).
module IndexTermSpec (tests) where

import Control.Monad (forM_)
import Data.Map.Strict qualified as Map
import Data.Text (Text)
import Data.Text qualified as T
import Golem.Doc.IR
import Golem.Doc.Made (withoutPlaces)
import Golem.Eval.Builtin (BuiltinInline (BIndex))
import Golem.Eval.File.Context (EvalContext (..), PluginCommand (..), PluginHook (..), noPlugins)
import Golem.Eval.Value (PluginArg (..), Value (..))
import Golem.Syntax
import Support
import Test.Tasty
import Test.Tasty.HUnit

-- | The entries of the index marks of a source without their places, and its diagnostics.
marksOf :: Text -> ([([[Inline]], [Text], IndexKind)], [(Text, Text)])
marksOf = marksIn baseCtx

marksIn :: EvalContext -> Text -> ([([[Inline]], [Text], IndexKind)], [(Text, Text)])
marksIn ctx src =
  let (ds, r) = evalSource ctx src
   in ([(map withoutPlaces ts, rs, k) | Paragraph _ xs <- resultBodies r, IndexMark _ (IndexEntry ts rs k) <- xs], [(diagCodeText d, diagMessage d) | d <- ds])

-- | The marks and the codes: the terms as inlines written alone, joined where they are text.
hasTerms :: Text -> [[Inline]] -> Assertion
hasTerms src terms = do
  let (marks, ds) = marksOf (src <> "\n")
  ds @?= []
  [map joined ts | (ts, _, _) <- marks] @?= [map (joined . withoutPlaces) terms]
  where
    joined = \case
      Text s a : Text _ b : rest -> joined (Text s (a <> b) : rest)
      x : rest -> x : joined rest
      [] -> []

p0 :: SrcSpan
p0 = mkSpan (FileId 0) 0 0

upright :: Inline
upright = Upright p0 "SM"

text :: Text -> Inline
text = Text p0

tests :: TestTree
tests =
  testGroup
    "the markup in the terms of [index] (root ADR 0789)"
    [ testCase "root ADR 0789: a term has the inlines of the text" $ do
        hasTerms "[index reading=え: [upright: SM]]" [[upright]]
        hasTerms "[index reading=え: a[strong: b[upright: SM]]]" [[text "a", CharStyle p0 "strong" [text "b", upright]]]
        hasTerms "[index reading=え: [= \"[upright: SM]\"]]" [[text "[upright: SM]"]],
      testCase "root ADR 0789: sub= has the inlines of its value" $ do
        let sub v = "[index reading=み sub=" <> v <> " sub-reading=え: 店]"
        hasTerms (sub "\"[upright: SM]の店\"") [[text "店"], [upright, text "の店"]]
        hasTerms (sub "\"店の [upright: SM] \"") [[text "店"], [text "店の ", upright, text " "]]
        hasTerms (sub "[upright: SM]") [[text "店"], [upright]]
        hasTerms (sub "\"\\\"[upright: SM]\\\"\"") [[text "店"], [text "\"", upright, text "\""]]
        hasTerms (sub "[= \"[upright: SM]\"]") [[text "店"], [text "[upright: SM]"]]
        hasTerms (sub "SM") [[text "店"], [text "SM"]],
      testCase "root ADR 0789: see= and see-sub= are characters" $
        forM_ [("SM", "MS"), ("\"[upright: SM]\"", "\"[strong: M][upright: S]\""), ("[upright: SM]", "[upright: MS]")] $ \(a, b) -> do
          let (marks, ds) = marksOf ("[index reading=な see=" <> a <> " see-sub=" <> b <> ": 縄]\n")
          ds @?= []
          [k | (_, _, k) <- marks] @?= [IndexSee SeeAuto ["SM", "MS"]],
      testCase "root ADR 0789 I5: reject anchors in terms" $
        forM_ anchors $ \a -> forM_ [id, \x -> "[strong: 語" <> x <> "]", \x -> "[bold: [italic: " <> x <> "]]", \x -> "[ruby ご: " <> x <> "語]"] $ \wrap -> do
          let inner = wrap a
              escaped = T.replace "\"" "\\\"" inner
          forM_ ["[index reading=え: " <> inner <> "]\n", "[index reading=み sub=\"" <> escaped <> "\" sub-reading=え: 店]\n"] $ \src -> do
            let (marks, ds) = marksOf (src <> bodies)
            assertBool (T.unpack src) (null [() | (ts, _, _) <- marks, ts /= [[text "x"]]])
            assertBool (T.unpack src <> show ds) (any (\(code, _) -> code `elem` ["G02041", "G02043"]) ds)
            assertEqual (T.unpack src) (take 1 [m | ("G02041", m) <- ds]) [m | ("G02041", m) <- ds]
            forM_ [m | ("G02041", m) <- ds] (@?= "索引の語には、注、索引の印、引用、相互参照、改行を書けません"),
      -- [br] is a break only at the top of a table cell (root ADR 0636), so
      -- no term has one: what is left of the term is the mark
      testCase "root ADR 0789 I5: [br] in a term is G02186" $
        forM_ [("[index reading=え: 語[br]]", [[text "語"]]), ("[index reading=み sub=\"語[br]\" sub-reading=え: 店]", [[text "店"], [text "語"]])] $ \(src, terms) -> do
          let (marks, ds) = marksOf (src <> "\n")
          map fst ds @?= ["G02186"]
          [ts | (ts, _, _) <- marks] @?= [terms],
      testCase "root ADR 0789 I5: a term of no characters is empty" $
        forM_ ["[index reading=え: [strong: ]]", "[index reading=え: ]", "[index reading=み sub=\"[strong: ]\" sub-reading=え: 店]", "[index reading=み sub=\"\" sub-reading=え: 店]"] $ \src ->
          marksOf (src <> "\n") @?= ([], [("G02163", "索引の語と読みは空にできません")]),
      testCase "root ADR 0789: a target of no characters is G02146" $
        forM_ ["\"\"", "\"[strong: ]\"", "[strong: ]"] $ \v ->
          map fst (snd (marksOf ("[index reading=な see=" <> v <> ": 縄]\n"))) @?= ["G02146"],
      testCase "root ADR 0789: a reading is characters" $ do
        map fst (snd (marksOf "[index reading=[upright: SM]: 語]\n")) @?= ["G02163"]
        [rs | (_, rs, _) <- fst (marksOf "[index reading=\"[upright: SM]\": 語]\n")] @?= [["[upright: SM]"]],
      testCase "root ADR 0789: an error in a value is told once" $
        map fst (snd (marksOf "[index reading=み sub=\"う[color nothing: あ][unknown: い]\" sub-reading=え: 店]\n")) @?= ["G02022", "G02017"],
      testCase "root ADR 0789: a plugin in the place of [index] has the values as written" $ do
        let call vs _ _ = Right ([Text p0 (T.pack (show [(k, v) | PluginKeyword k (VString v) <- vs]))], [])
            ctx = baseCtx {ctxPlugins = noPlugins {phOverrides = Map.singleton BIndex (PluginCommand call)}}
            (ds, r) = evalSource ctx "[index reading=え sub=\"[unknown: SM]\": 語]\n"
        [t | Paragraph _ xs <- resultBodies r, Text _ t <- xs] @?= [T.pack (show [("reading" :: Text, "え" :: Text), ("sub", "[unknown: SM]")])]
        map diagCodeText ds @?= []
    ]
  where
    anchors = ["[note: 注]", "[sidenote: 注]", "[endnote: 注]", "[index reading=x: x]", "[ref-number a]", "[ref-title a]", "[ref-page a]"]
    bodies = "\n@label a\n# 章\n"
