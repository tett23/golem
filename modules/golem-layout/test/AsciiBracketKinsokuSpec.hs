{- | The bracket kinsoku of ASCII brackets beside Japanese text (root ADR
0650): an ASCII opening bracket, @(@, @[@ or @{@, whose character before
it is Japanese does not end a line, and an ASCII closing bracket, @)@,
@]@ or @}@, whose character after it is Japanese does not start one.

I1 sets the brackets at every place in lines of every width up to the
paragraph and checks the characters at the ends of the lines. I2 keeps
the items of the paragraphs the ADR does not change: their hashes were
recorded from the implementation before the ADR. The paragraphs without
brackets are also those of the enumeration of 'LineBreakEnum', whose
golden hashes stay as they were.
-}
module AsciiBracketKinsokuSpec
  ( asciiBracketKinsokuTests,
  )
where

import Data.Bits (xor)
import Data.Char (ord)
import Data.Text (Text)
import Data.Text qualified as T
import Data.Word (Word64)
import Fixtures (fs, sp)
import Golem.Doc.IR qualified as IR
import Golem.Layout.Japanese
import Golem.Layout.KnuthPlass
import LineBreakEnum (Setting (..), codeEnv, composeEnv)
import Numeric (showHex)
import Test.Tasty
import Test.Tasty.HUnit

asciiBracketKinsokuTests :: TestTree
asciiBracketKinsokuTests =
  testGroup
    "the bracket kinsoku of ASCII brackets beside Japanese text (root ADR 0650)"
    [ testCase "root ADR 0650 I1: no break after an ASCII opening bracket after a Japanese character, nor before a closing one before one, in every setting" $
        [ (v, s, o, c)
        | v <- [False, True],
          s <- settings,
          (o, c) <- brackets,
          let its = itemsIn v s ("文字" <> o <> "かな" <> c <> "文字"),
          breakBetween its o "か" || breakBetween its "な" c
        ]
          @?= [],
      testCase "root ADR 0650 I1: no break at a space after such an opening bracket nor before such a closing one (golem-layout ADR 0028)" $
        [ (v, s, o, c, ls)
        | v <- [False, True],
          s <- settings,
          (o, c) <- brackets,
          let t = "文字" <> o <> " かな " <> c <> "文字",
          w <- [2 .. 8],
          let ls = linesIn v s w t,
          any (\l -> o `T.isSuffixOf` T.stripEnd l) (dropLast ls) || any (\l -> c `T.isPrefixOf` l) (drop 1 ls)
        ]
          @?= [],
      testCase "root ADR 0650 I1: the breaks beside the brackets on their outside are kept" $
        [ (o, c)
        | (o, c) <- brackets,
          let its = itemsIn False plain ("文字" <> o <> "かな" <> c <> "文字"),
          not (breakBetween its "字" o && breakBetween its c "文")
        ]
          @?= [],
      testCase "root ADR 0650 I1: with the brackets at every place in lines of 2 to 8 em, no line ends with the opening bracket nor starts with the closing one" $
        [ (w, t, ls)
        | v <- [False, True],
          s <- settings,
          (o, c) <- brackets,
          pre <- [0 .. 8],
          inner <- ["か", "かな", "かなかな"],
          let t = T.replicate pre "あ" <> "文字" <> o <> inner <> c <> "文字",
          w <- [2 .. 8],
          let ls = linesIn v s w t,
          any (\l -> o `T.isSuffixOf` l) (dropLast ls) || any (\l -> c `T.isPrefixOf` l) (drop 1 ls)
        ]
          @?= [],
      testCase "root ADR 0650 I1: ( right at the end of a line is sent to the next line" $
        -- あああ文字( is 5 em and a bit: the line breaks before (
        linesIn False plain 6 "あああ文字(かな)文字" @?= ["あああ文字", "(かな)文字"],
      testCase "root ADR 0650 I1: ) right at the start of a line goes back to the line before, or the character before it goes with it" $
        [ ls
        | w <- [2 .. 8],
          let ls = linesIn False plain w "文字(かな)文字",
          any (")" `T.isPrefixOf`) (drop 1 ls)
        ]
          @?= [],
      testCase "root ADR 0650 I2: the items of the paragraphs the ADR does not change are those before it" $
        [(t, hashOf (itemsIn False plain t)) | (t, _) <- recorded] @?= recorded,
      testCase "root ADR 0650 I2: brackets inside inline code keep the items before the ADR" $
        [(t, hashOf (codeItems t)) | (t, _) <- recordedCode] @?= recordedCode
    ]
  where
    brackets = [("(", ")"), ("[", "]"), ("{", "}")]
    settings = [plain, plain {sStrict = False}, plain {sLang = Just "en"}, plain {sLang = Just "ja"}]
    dropLast xs = take (length xs - 1) xs

-- | The default setting: strict kinsoku, no hanging, no protrusion, no span.
plain :: Setting
plain = Setting True False False Nothing

itemsIn :: Bool -> Setting -> Text -> [Item]
itemsIn v s t = fst (composeInlines (composeEnv v s) [IR.Text sp t])

-- | The items of a paragraph of 文字, the text given as inline code, and 文字.
codeItems :: Text -> [Item]
codeItems t = fst (composeInlines (codeEnv False plain) [IR.Text sp "文字", IR.CharStyle sp "code" [IR.Text sp t], IR.Text sp "文字"])

-- | The text of each line of a paragraph set in lines of n em.
linesIn :: Bool -> Setting -> Int -> Text -> [Text]
linesIn v s n t =
  [T.concat [bcText c | Box _ c <- lineItems l] | l <- brLines (breakParagraph defaultParams (const (fromIntegral n * fs)) (itemsIn v s t))]

-- | Whether a break is legal between the box ending with the first text and the next box starting with the second.
breakBetween :: [Item] -> Text -> Text -> Bool
breakBetween its a b =
  case [k | (k, (x, y)) <- zip [0 ..] (zip ts (drop 1 ts)), a `T.isSuffixOf` x, b `T.isPrefixOf` y] of
    k : _ -> breakAfterBox k
    [] -> error ("no boxes " <> show (a, b) <> " in " <> show ts)
  where
    ts = [bcText c | Box _ c <- its]
    breakAfterBox k = case drop k [i | (i, Box {}) <- zip [0 :: Int ..] its] of
      x : y : _ -> any legalAt [x + 1 .. y - 1]
      _ -> False
    legalAt i = case its !! i of
      Penalty _ p _ -> p < infPenalty
      Glue {} -> case its !! (i - 1) of
        Box {} -> True
        _ -> False
      Box {} -> False

-- | A hash of the items: the boxes by their characters, the widths, stretch and shrink, the penalties.
hashOf :: [Item] -> Text
hashOf its = T.pack (showHex (fnv (show (map shapeOf its))) "")
  where
    shapeOf = \case
      Box w c -> (0 :: Int, unSp w, 0, 0, bcText c)
      Glue w y z _ _ -> (1, unSp w, unSp y, unSp z, "")
      Penalty w p _ -> (2, unSp w, toInteger p, 0, "")

fnv :: String -> Word64
fnv = foldl (\h c -> (h `xor` fromIntegral (ord c)) * 0x100000001b3) 0xcbf29ce484222325

{- | The hashes of the items of paragraphs whose ASCII brackets have no
Japanese character beside them, and of paragraphs without brackets,
recorded from the implementation before the ADR.
-}
recorded :: [(Text, Text)]
recorded =
  [ ("文字 (abc) 文字", "8a7f79b8a9b4e0e2"),
    ("文字 (かな) 文字", "3e4d1ce593e44532"),
    ("関数 f(x) を", "ec01a09338390917"),
    ("関数f(x)を", "d97beecaf6aeb419"),
    ("(abc)", "bdfef2a205a531da"),
    ("a(b)c", "c63c060d22ea0138"),
    ("文字(abc", "e1079e0ac75b030f"),
    ("abc)文字", "f036125cfde52d4c"),
    ("漢字かな文字", "dde2bb504f557384"),
    ("「かな」文字", "8f969b776347fbd4"),
    ("文字（かな）文字", "bfef4a38002ce45c")
  ]

-- | The hashes of the items of 文字[code: …]文字, recorded from the implementation before the ADR.
recordedCode :: [(Text, Text)]
recordedCode =
  [ ("(x)", "fadbfb48f38eaf24"),
    ("(かな)", "c54cfa871f853524"),
    ("f(x)", "aefcb1f826c95cf4")
  ]
