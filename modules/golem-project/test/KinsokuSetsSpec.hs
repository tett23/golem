-- | Named kinsoku sets in style.toml (root ADR 0675).
module KinsokuSetsSpec (tests) where

import Data.Either (fromLeft)
import Data.Map.Strict qualified as Map
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Unsafe (lengthWord8)
import Golem.Project.Style.Checks (parseStyle)
import Golem.Project.Style.Schema (styleSchema)
import Golem.Project.Style.Types (Composition (..), KinsokuChoice (..), KinsokuSet (..), ParaStyleDef (..), Style (..), paraStyle, resolveKinsokuSet)
import Golem.Project.TomlSchema (Leaf (..), Namespace (..), Node (..), nodeAt)
import Golem.Syntax
import Test.Tasty
import Test.Tasty.HUnit

tests :: TestTree
tests =
  testGroup
    "kinsoku sets (root ADR 0675)"
    [ testCase "root_adr0675_a1_help: a valid set allows combined graphemes and none as a choice" $
        diagnostics
          ( source "start-add = [\"が\", \"👩\x200d\&💻\"]\nend-remove = [\"ー\"]\n"
              <> "[composition]\nkinsoku = \"loose\"\nkinsoku-set = \"a-1\"\n"
              <> "[paragraph-styles.dialogue]\nkinsoku-set = \"none\"\n"
          )
          @?= [],
      testCase "root_adr0675_a1_help: G03395 distinguishes forbidden, invalid and unknown names" $ do
        let cases =
              [ ("[kinsoku-sets.none]\n", "予約"),
                ("[kinsoku-sets.Bad]\n", "名前の形式"),
                ("[composition]\nkinsoku-set = \"missing\"\n", "定義されていません"),
                ("[paragraph-styles.dialogue]\nkinsoku-set = \"missing\"\n", "定義されていません")
              ]
        mapM_
          ( \(src, reason) -> case diagnostics src of
              [d] -> do
                diagCode d @?= DiagnosticCode "G03395"
                assertBool (T.unpack (diagMessage d)) (reason `T.isInfixOf` diagMessage d)
              ds -> assertFailure (show ds)
          )
          cases,
      testCase "root_adr0675_i2_sets: G03396 points to a removal that conflicts on the same side" $ do
        let src = source "start-add = [\"★\"]\nstart-remove = [\"★\"]\nend-add = [\"★\"]\n"
            removeValue = lengthWord8 (fst (T.breakOn "start-remove = " src) <> "start-remove = [")
        locations src @?= [(DiagnosticCode "G03396", removeValue)],
      testCase "opposite sides and distinct normalization forms do not conflict" $
        diagnostics (source "start-add = [\"が\", \"★\"]\nstart-remove = [\"が\"]\nend-remove = [\"★\"]\n") @?= [],
      testCase "G03397 rejects empty, multiple, newline and non-string elements" $
        mapM_
          (\elt -> map diagCode (diagnostics (source ("start-add = [" <> elt <> "]\n"))) @?= [DiagnosticCode "G03397"])
          ["\"\"", "\"二字\"", "\"\\n\"", "\"\\r\\n\"", "\"\\u2028\"", "1"],
      testCase "an unknown set key remains G03006" $
        map diagCode (diagnostics (source "unrecognized = []\n")) @?= [DiagnosticCode "G03006"],
      testCase "root_adr0675_i1_default: omission and an empty named set resolve to the same delta" $ do
        let resolveBook style = resolveKinsokuSet style InheritKinsoku
        fmap resolveBook (parseStyle (FileId 0) "") @?= Right emptySet
        fmap resolveBook (parseStyle (FileId 0) (source "" <> "[composition]\nkinsoku-set = \"a-1\"\n")) @?= Right emptySet,
      testCase "a paragraph inherits a named or reset choice before resolving the book delta" $ do
        let src =
              source "start-add = [\"★\"]\n"
                <> "[kinsoku-sets.note]\nend-add = [\"※\"]\n"
                <> "[composition]\nkinsoku = \"loose\"\nkinsoku-set = \"a-1\"\n"
                <> "[paragraph-styles.note]\nkinsoku-set = \"note\"\n"
                <> "[paragraph-styles.child]\nbased-on = \"note\"\n"
                <> "[paragraph-styles.reset]\nbased-on = \"note\"\nkinsoku-set = \"none\"\n"
                <> "[paragraph-styles.plain-child]\nbased-on = \"reset\"\n"
            inspect style =
              ( compKinsokuStrict (stComposition style),
                [ (\p -> (psKinsokuSet p, resolveKinsokuSet style (psKinsokuSet p))) <$> paraStyle style name
                | name <- [Nothing, Just "child", Just "reset", Just "plain-child"]
                ]
              )
        fmap inspect (parseStyle (FileId 0) src)
          @?= Right
            ( False,
              map
                Just
                [ (InheritKinsoku, emptySet {ksStartAdd = ["★"]}),
                  (NamedKinsoku "note", emptySet {ksEndAdd = ["※"]}),
                  (ResetKinsoku, emptySet),
                  (ResetKinsoku, emptySet)
                ]
            ),
      testCase "root_adr0675_i2_sets: the four deltas preserve original graphemes in sorted unique order" $ do
        let first = source "start-add = [\"★\", \"a\", \"★\", \"が\"]\nstart-remove = [\"が\"]\nend-add = [\"※\"]\nend-remove = [\"ー\"]\n"
            second = source "end-remove = [\"ー\"]\nstart-add = [\"a\", \"が\", \"★\"]\nend-add = [\"※\"]\nstart-remove = [\"が\"]\n"
            expected = Right (Map.singleton "a-1" (KinsokuSet ["a", "★", "が"] ["が"] ["※"] ["ー"]))
        fmap stKinsokuSets (parseStyle (FileId 0) first) @?= expected
        fmap stKinsokuSets (parseStyle (FileId 0) second) @?= expected,
      testCase "schema names all four fields and completes the reset and named choices" $ do
        let at = nodeAt styleSchema
            choice = Just (NEither [NValue (LEnum ["none"]), NValue (LRef KinsokuSets)])
        at ["composition", "kinsoku-set"] @?= choice
        at ["paragraph-styles", "a-1", "kinsoku-set"] @?= choice
        mapM_
          (\key -> at ["kinsoku-sets", "a-1", key] @?= Just (NArray (NValue LString)))
          ["start-add", "start-remove", "end-add", "end-remove"]
    ]

source :: Text -> Text
source = ("[kinsoku-sets.a-1]\n" <>)

diagnostics :: Text -> [Diagnostic]
diagnostics = fromLeft [] . parseStyle (FileId 0)

locations :: Text -> [(DiagnosticCode, Int)]
locations = map (\d -> (diagCode d, spanStart (diagSpan d))) . diagnostics

emptySet :: KinsokuSet
emptySet = KinsokuSet [] [] [] []
