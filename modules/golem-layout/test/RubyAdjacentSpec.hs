{- | Adjacent rubies (root ADR 0511): with adjacent = "jukugo", rubies next
to each other in a list of inlines are set as one ruby of their segments;
with "separate", and for rubies that are not next to each other, each is
set alone.
-}
module RubyAdjacentSpec (rubyAdjacentTests) where

import Data.Text (Text)
import Fixtures (fs, sp)
import Golem.Doc.IR qualified as IR
import Golem.Layout.Japanese
import Golem.Layout.KnuthPlass
import Test.Tasty
import Test.Tasty.HUnit

-- | A ruby of a base and a reading.
ruby :: Text -> Text -> IR.Inline
ruby base reading = IR.Ruby sp () (IR.RubyAnnotation [IR.Text sp base] reading Nothing IR.defaultRubyOptions)

-- | A ruby with overrides and a reading on the other side.
rubyWith :: IR.RubyOptions -> Maybe Text -> Text -> Text -> IR.Inline
rubyWith options other base reading = IR.Ruby sp () (IR.RubyAnnotation [IR.Text sp base] reading other options)

-- | The ruby boxes of inlines: the width, the kind and the text of each.
rubyBoxes :: IR.RubyAdjacent -> [IR.Inline] -> [(Sp, BoxKind, Text)]
rubyBoxes adjacent is =
  [ (w, boxKind c, bcText c)
  | Box w c <- fst (composeInlines (defaultComposeEnv fs) {ceRubyAdjacent = adjacent} is),
    boxKind c `elem` [KindRuby, KindGroupRuby]
  ]

-- | The kind and the text of the ruby boxes of each ruby set alone, one after another.
alone :: [IR.Inline] -> [(BoxKind, Text)]
alone is = [(k, t) | i <- is, (_, k, t) <- rubyBoxes IR.RubyAdjacentSeparate [i]]

rubyAdjacentTests :: TestTree
rubyAdjacentTests =
  testGroup
    "adjacent rubies (root ADR 0511)"
    [ testCase "root ADR 0511 I4: jukugo sets two adjacent rubies whose readings do not fit as one group ruby" $
        [(k, t) | (_, k, t) <- rubyBoxes IR.RubyAdjacentJukugo [ruby "東" "とう", ruby "京" "きょう"]] @?= [(KindGroupRuby, "東京|とうきょう")],
      testCase "root ADR 0511 I5: separate sets adjacent rubies one by one" $
        sequence_
          [ [(k, t) | (_, k, t) <- rubyBoxes IR.RubyAdjacentSeparate rubies] @?= alone rubies
          | rubies <- [[ruby "東" "とう", ruby "京" "きょう"], [ruby "東" "とう", ruby "京" "きょう", ruby "都" "と"], [ruby "漢" "かん", ruby "字" "じ"]]
          ],
      testCase "root ADR 0511 I6: rubies not next to each other are set as with separate, whatever adjacent is" $
        sequence_
          [ rubyBoxes IR.RubyAdjacentJukugo is @?= rubyBoxes IR.RubyAdjacentSeparate is
          | is <-
              [ [ruby "東" "とう", IR.Text sp " ", ruby "京" "きょう"],
                [ruby "東" "とう", IR.IndexMark sp (IR.IndexEntry [[IR.Text sp "東"]] ["とう"] IR.IndexPoint), ruby "京" "きょう"],
                [IR.CharStyle sp "bold" [ruby "東" "とう"], ruby "京" "きょう"],
                [ruby "東" "とう", IR.Kenten sp Nothing [ruby "京" "きょう"]],
                [rubyWith IR.defaultRubyOptions {IR.roSize = Just (IR.RubySizeRelative 0.5)} Nothing "東" "とう", ruby "京" "きょう"],
                [rubyWith IR.defaultRubyOptions {IR.roSide = IR.RubyAfter} Nothing "東" "とう", ruby "京" "きょう"],
                [rubyWith IR.defaultRubyOptions (Just "Tō") "東" "とう", ruby "京" "きょう"],
                [ruby "東" "", ruby "京" "きょう"]
              ]
          ]
    ]
