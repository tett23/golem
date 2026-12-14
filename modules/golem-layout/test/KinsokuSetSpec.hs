{- | The named kinsoku set of a paragraph at the break candidates (root ADR
0675): a grapheme the set removes may stand at the line start or end, one
it adds may not, matched in the text as written; the other rules that keep
characters together are not changed.
-}
module KinsokuSetSpec (kinsokuSetTests) where

import Data.Text (Text)
import Data.Text qualified as T
import Fixtures (compose, fs)
import Golem.Layout.Japanese
import Golem.Layout.KnuthPlass
import Golem.Project.Style.Types (KinsokuSet (..))
import Test.Tasty
import Test.Tasty.HUnit

kinsokuSetTests :: TestTree
kinsokuSetTests =
  testGroup
    "named kinsoku sets at the break candidates (root ADR 0675)"
    [ testCase "root_adr0675_i1_default: no set and a set of graphemes not in the text give the candidates of the classes" $
        sequence_
          [ assertEqual (show (strict, vertical, t)) (candidates env t) (candidates env {ceKinsokuSet = absent} t)
          | strict <- [True, False],
            vertical <- [True, False],
            let env = (defaultComposeEnv fs) {ceKinsokuStrict = strict, ceVertical = vertical},
            t <- samples
          ],
      testCase "root_adr0675_i1_default: the empty set is the default of the environment" $
        ceKinsokuSet (defaultComposeEnv fs) @?= none,
      testGroup "root_adr0675_i2_sets" $
        [ testCase ("start-add keeps ★ off the line start " <> show vertical) $ do
            let env = (defaultComposeEnv fs) {ceVertical = vertical}
            elem "あ" (candidates env "あ★い") @?= True
            elem "あ" (candidates env {ceKinsokuSet = none {ksStartAdd = ["★"]}} "あ★い") @?= False
        | vertical <- [False, True]
        ]
          <> [ testCase "start-remove lets ー start a line under strict kinsoku, other breaks kept" $ do
                 let removed = (defaultComposeEnv fs) {ceKinsokuSet = none {ksStartRemove = ["ー"]}}
                 elem "あ" (candidates (defaultComposeEnv fs) "あーい") @?= False
                 (elem "あ" (candidates removed "あーい"), elem "あー" (candidates removed "あーい")) @?= (True, True),
               testCase "start-add keeps ー off the line start under loose kinsoku" $ do
                 let loose = (defaultComposeEnv fs) {ceKinsokuStrict = False}
                 elem "あ" (candidates loose "あーい") @?= True
                 elem "あ" (candidates loose {ceKinsokuSet = none {ksStartAdd = ["ー"]}} "あーい") @?= False,
               testCase "end-add keeps ※ off the line end, end-remove lets an opening bracket end a line" $ do
                 let env = defaultComposeEnv fs
                 elem "い※" (candidates env "い※あ") @?= True
                 elem "い※" (candidates env {ceKinsokuSet = none {ksEndAdd = ["※"]}} "い※あ") @?= False
                 elem "い（" (candidates env "い（あ）") @?= False
                 elem "い（" (candidates env {ceKinsokuSet = none {ksEndRemove = ["（"]}} "い（あ）") @?= True,
               testCase "a removal does not split two inseparable characters" $ do
                 let env = (defaultComposeEnv fs) {ceKinsokuSet = none {ksStartRemove = ["…"], ksEndRemove = ["…"]}}
                 elem "あ…" (candidates env "あ……い") @?= False,
               testCase "the set is matched in the text as written, not normalized" $ do
                 let env = (defaultComposeEnv fs) {ceKinsokuSet = none {ksEndAdd = ["か\x3099"]}}
                 elem "か\x3099" (candidates env "か\x3099い") @?= False
                 elem "が" (candidates env "がい") @?= True,
               testCase "across a space the same set applies" $ do
                 let env = defaultComposeEnv fs
                 elem "Golem" (candidates env "Golem ★です") @?= True
                 elem "Golem" (candidates env {ceKinsokuSet = none {ksStartAdd = ["★"]}} "Golem ★です") @?= False,
               testCase "the order of the entries does not change the candidates" $ do
                 let env s = (defaultComposeEnv fs) {ceKinsokuSet = s}
                 candidates (env none {ksStartAdd = ["★", "☆"], ksEndAdd = ["※", "〒"]}) "あ★い☆う※え〒お"
                   @?= candidates (env none {ksStartAdd = ["☆", "★"], ksEndAdd = ["〒", "※"]}) "あ★い☆う※え〒お"
             ]
    ]
  where
    none = KinsokuSet [] [] [] []
    absent = KinsokuSet ["☃"] ["☂"] ["☄"] ["☁"]
    samples = ["本「文」。", "あっあー", "あ……い", "東京–大阪", "日本Golem語です。", "（注）ゝゞ・、", "か\x3099い"]

-- | The text before each legal break of the paragraph.
candidates :: ComposeEnv -> Text -> [Text]
candidates env t =
  [T.concat [bcText c | Box _ c <- take i items] | i <- legal]
  where
    items = compose env t
    legal =
      [ i
      | (i, it) <- zip [0 ..] items,
        case it of
          Penalty _ p _ -> p < infPenalty
          Glue {} -> i > 0 && isBox (items !! (i - 1))
          Box {} -> False
      ]
    isBox = \case Box {} -> True; _ -> False
