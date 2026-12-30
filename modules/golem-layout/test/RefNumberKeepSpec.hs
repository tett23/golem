{- | No break between the number of a [ref-number] and the character right
before it when that character is an ideograph (root ADR 0653), and no
stretch there.

The reference of I2 and I3 is the same paragraph with the number written
as plain text: before the ADR a resolved [ref-number] was set as what it
holds ('piecesAll'), so its breaks, glue and penalties were those of the
plain text.
-}
module RefNumberKeepSpec
  ( refNumberKeepTests,
  )
where

import Data.Text (Text)
import Data.Text qualified as T
import Fixtures (fs, sp)
import Golem.Doc.IR qualified as IR
import Golem.Layout.Japanese
import Golem.Layout.KnuthPlass
import LineBreakEnum (Setting (..), composeEnv)
import Test.Tasty
import Test.Tasty.HUnit

refNumberKeepTests :: TestTree
refNumberKeepTests =
  testGroup
    "no break between [ref-number] and an ideograph before it (root ADR 0653)"
    [ testCase "root ADR 0653 I1: an ideograph and the first character of the number are on one line, at every place in lines of 2 to 8 em" $
        [ (v, w, t, ls)
        | v <- [False, True],
          s <- settings,
          before <- ["図", "表", "式", "第", "定理"],
          number <- numbers,
          pre <- [0 .. 8],
          let t = (T.replicate pre "あ" <> before, number, "いいいい"),
          w <- [2 .. 8],
          let ls = linesOf v s w (withRef t),
          not (sameLine (T.takeEnd 1 before) number ls)
        ]
          @?= [],
      testCase "root ADR 0653 I1: no break candidate between the ideograph and the number, and the glue between them does not stretch" $
        [ (before, number, gaps)
        | before <- ["図", "式", "第"],
          number <- numbers,
          let gaps = between' (itemsOf False plain (withRef ("あ" <> before, number, "い"))) before number,
          breakIn gaps || or [y > 0 | Glue _ y _ _ _ <- gaps]
        ]
          @?= [],
      testCase "root ADR 0653 I1: 図 right at the end of a line goes to the next line" $
        -- ああああ図 fills a line of 5 em: 図 goes with 3-1
        linesOf False plain 5 (withRef ("ああああ図", "3-1", "いい")) @?= ["ああああ", "図3-1いい"],
      testCase "root ADR 0653 I1: 式 and ( of (2.4) are on one line" $
        [ls | w <- [2 .. 8], let ls = linesOf False plain w (withRef ("ああ式", "(2.4)", "い")), not (sameLine "式" "(2.4)" ls)] @?= [],
      testCase "root ADR 0851: a number of form=full or form=bare is set as one of form=auto, not apart from an ideograph before it" $
        [ (kind, t, v)
        | kind <- [IR.RefNumberFull, IR.RefNumberBare],
          v <- [False, True],
          s <- settings,
          before <- ["図", "これは"],
          number <- "第一章" : numbers,
          let t = (before, number, "で"),
          shapes (itemsOf v s (withRefOf kind t)) /= shapes (itemsOf v s (withRef t))
        ]
          @?= [],
      testCase "root ADR 0653 I3: after a kana, a space or punctuation, the breaks are those of the number as plain text" $
        [ (t, v)
        | v <- [False, True],
          s <- settings,
          before <- ["これは", "図 ", "図、", "「", "A"],
          number <- numbers,
          let t = (before, number, "で"),
          shapes (itemsOf v s (withRef t)) /= shapes (itemsOf v s (plainText t))
        ]
          @?= [],
      testCase "root ADR 0653 I2: a paragraph without [ref-number] is set as before, 図1-1 written in the text included" $
        [ t
        | t <- ["図1-1を見よ", "図１を見よ", "第3章", "式(2.4)"],
          shapes (itemsOf False plain [IR.Text sp t]) /= shapes (itemsOf False plain [IR.Text sp (T.take 1 t), IR.Text sp (T.drop 1 t)])
        ]
          @?= []
    ]
  where
    numbers = ["3", "3-1", "12", "(2.4)", "５", "IV"]
    settings = [plain, plain {sStrict = False}, plain {sLang = Just "ja"}]

-- | The default setting: strict kinsoku, no hanging, no protrusion, no span.
plain :: Setting
plain = Setting True False False Nothing

-- | The text before, a [ref-number] resolved to the number, and the text after.
withRef :: (Text, Text, Text) -> [IR.Inline]
withRef = withRefOf IR.RefNumber

-- | 'withRef' with the kind of the reference.
withRefOf :: IR.RefKind -> (Text, Text, Text) -> [IR.Inline]
withRefOf kind (a, n, b) = [IR.Text sp a | not (T.null a)] <> [IR.Resolved sp kind "x" [IR.Text sp n], IR.Text sp b]

-- | The same text with the number written as plain text.
plainText :: (Text, Text, Text) -> [IR.Inline]
plainText (a, n, b) = [IR.Text sp a | not (T.null a)] <> [IR.Text sp n, IR.Text sp b]

itemsOf :: Bool -> Setting -> [IR.Inline] -> [Item]
itemsOf v s is = fst (composeInlines (composeEnv v s) is)

-- | The text of each line of a paragraph set in lines of n em.
linesOf :: Bool -> Setting -> Int -> [IR.Inline] -> [Text]
linesOf v s n is =
  [T.concat [bcText c | Box _ c <- lineItems l] | l <- brLines (breakParagraph defaultParams (const (fromIntegral n * fs)) (itemsOf v s is))]

-- | Whether the last character given and the start of the number are on one line.
sameLine :: Text -> Text -> [Text] -> Bool
sameLine before number = any (\l -> (before <> T.take 1 number) `T.isInfixOf` l)

-- | The items between the box that ends with the first text and the next box, which starts with the second.
between' :: [Item] -> Text -> Text -> [Item]
between' its a b = case [k | (k, (Box _ x, Box _ y)) <- pairs, a `T.isSuffixOf` bcText x, T.take 1 b `T.isPrefixOf` bcText y] of
  k : _ -> takeWhile (not . isBox) (drop (k + 1) its)
  [] -> error ("no boxes " <> show (a, b))
  where
    boxes = [(i, x) | (i, x@Box {}) <- zip [0 :: Int ..] its]
    pairs = [(i, (x, y)) | ((i, x), (_, y)) <- zip boxes (drop 1 boxes)]
    isBox = \case
      Box {} -> True
      _ -> False

-- | Whether the items between two boxes hold a legal break: a penalty below infinity, or a glue right after the box.
breakIn :: [Item] -> Bool
breakIn gaps = case gaps of
  Glue {} : _ -> True
  _ -> or [p < infPenalty | Penalty _ p _ <- gaps]

-- | What the tests compare of an item: the boxes by their characters, the widths, stretch and shrink, the penalties.
shapes :: [Item] -> [(Int, Integer, Integer, Integer, Text)]
shapes = map $ \case
  Box w c -> (0, unSp w, 0, 0, bcText c)
  Glue w y z _ _ -> (1, unSp w, unSp y, unSp z, "")
  Penalty w p _ -> (2, unSp w, toInteger p, 0, "")
