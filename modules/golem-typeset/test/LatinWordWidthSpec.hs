{- | I4 of root ADR 0628: outside a language span, the width of the box of
a Latin word, as the line breaking measures it, is the sum of the advances
of the runs of its characters as they are drawn, each run in its font.
The environment is that of the product: 'composeEnv' of a style.toml with
Noto Serif JP for Japanese and Source Sans Pro for Latin, horizontal and
vertical. The draw side is that of 'Golem.Typeset.Draw': the runs of
'runsOf', each shaped horizontally (a Latin word of vertical text is
turned) in the shaping of its first character with the role of its side.
-}
module LatinWordWidthSpec (latinWordWidthTests) where

import Data.ByteString qualified as BS
import Data.Text (Text)
import Data.Text qualified as T
import Golem.Doc.IR qualified as IR
import Golem.Layout.Japanese (BoxKind (..), ComposeEnv (..), boxKind, composeInlines)
import Golem.Layout.KnuthPlass (BoxContent (..), Item (..))
import Golem.Layout.Look (Look (..))
import Golem.Length (Sp, zwToSp)
import Golem.LayoutSpec (pageGeometry)
import Golem.Project.Files (Files (..))
import Golem.Project.Style.Checks (parseStyle)
import Golem.Syntax (FileId (..), mkSpan, spanStart)
import Golem.Typeset (FontProvider (..), LoadedFonts (..), Shaped (..), Shaping (..), shapingForFonts)
import Golem.Typeset.Flow.Build (emptyAssumed)
import Golem.Typeset.Flow.Types (composeEnv, paraLook)
import Golem.Typeset.FontProvider (golemFontProvider)
import Golem.Typeset.Fonts (runsOf)
import Hedgehog (Gen, annotateShow, evalIO, forAll, property, (===))
import Hedgehog.Gen qualified as Gen
import Hedgehog.Range qualified as Range
import Test.Tasty
import Test.Tasty.HUnit
import Test.Tasty.Hedgehog (testProperty)

-- | The files of the disk at the paths as written, from the directory of the package.
relativeFiles :: Files
relativeFiles =
  Files
    { filesResolve = pure . Right,
      filesRead = BS.readFile,
      filesSize = fmap (toInteger . BS.length) . BS.readFile
    }

-- | A page, horizontal or vertical, and the body role in Noto Serif JP and Source Sans Pro.
styleOf :: Bool -> Text
styleOf vertical =
  T.concat
    [ "[page]\nsize = \"A5\"\n",
      if vertical then "binding = \"right\"\nwriting-mode = \"vertical\"\n" else "binding = \"left\"\nwriting-mode = \"horizontal\"\n",
      "\n[page.grid]\nfont-size = \"10pt\"\ncharacters = 30\nlines = 20\nline-pitch = \"15pt\"\ncolumns = 1\nposition = { top = \"18mm\", gutter = \"20mm\" }\n",
      "\n[fonts.body]\nja = \"../../examples/driver/kanikosen/fonts/NotoSerifJP-Regular.otf\"\nlatin = \"../golem-font/test/fonts/SourceSansPro-Regular.otf\"\n"
    ]

-- | The composition environment of the product and its fonts.
setupOf :: Bool -> IO (ComposeEnv, LoadedFonts)
setupOf vertical = do
  style <- either (assertFailure . show) pure (parseStyle (FileId 0) (styleOf vertical))
  geom <- either (assertFailure . show) pure (pageGeometry (FileId 0) False style)
  fonts <- loadFonts golemFontProvider relativeFiles (FileId 0) style [] >>= either (assertFailure . show) pure
  let look = fst (paraLook style geom Nothing)
      env = (composeEnv "ja" style geom fonts emptyAssumed look) {ceSourceAt = \s _ k -> spanStart s + k}
  pure (env, fonts)

-- | The boxes of the Latin words of a paragraph of one text: those with a Latin letter.
wordBoxes :: ComposeEnv -> Text -> [(Sp, BoxContent)]
wordBoxes env t =
  [ (w, c)
  | Box w c <- fst (composeInlines env [IR.Text (mkSpan (FileId 0) 0 (T.length t)) t]),
    boxKind c `elem` [KindText, KindRotated],
    T.any (`elem` ['A' .. 'Z'] <> ['a' .. 'z']) (bcText c)
  ]

-- | The width of a text as it is drawn: each run of 'runsOf' in its role, shaped horizontally, and the tracking.
drawnWidth :: LoadedFonts -> Look -> Text -> Sp
drawnWidth fonts look t =
  zwToSp
    (lkSize look)
    ( sum
        [ shAdvance g
        | (role, r, _) <- runsOf fonts look t,
          Just (c, _) <- [T.uncons r],
          g <- lfShape fonts ((shapingForFonts fonts False look c) {shRole = role, shVertical = False}) r
        ]
    )
    + fromIntegral (T.length t) * zwToSp (lkSize look) (toRational (lkTracking look) / 1000)

-- | Checks I4 on a paragraph: each box of a Latin word is as wide as it is drawn.
checkWords :: (Monad m) => (String -> Sp -> Sp -> m ()) -> ComposeEnv -> LoadedFonts -> Text -> m ()
checkWords same env fonts t = mapM_ (\(w, c) -> same (T.unpack (bcText c)) (drawnWidth fonts (bcLook c) (bcText c)) w) (wordBoxes env t)

-- | The words of the table of root ADR 0628.
tableWords :: [Text]
tableWords = ["He said “Tokyo” and ‘yes’.", "“Tokyo”", "’tis", "“Tokyo、東京”", "lime‐tree—and 1990–2000"]

-- | A paragraph of Latin letters and the characters of both scripts that join a word, with a kanji or not around it.
paragraphs :: Gen Text
paragraphs = do
  word <- Gen.text (Range.linear 1 8) (Gen.element ("Tokyoaz‘’“”—–‐" :: String))
  pre <- Gen.element ["", "東" :: Text]
  post <- Gen.element ["", "京" :: Text]
  pure (pre <> word <> post)

latinWordWidthTests :: TestTree
latinWordWidthTests =
  testGroup
    "the width of a Latin word outside a span is as it is drawn (root ADR 0628)"
    ( [ testCase ("root ADR 0628 I4: the words of the table, " <> (if vertical then "vertical" else "horizontal")) $ do
          (env, fonts) <- setupOf vertical
          mapM_ (checkWords (\w drawn measured -> assertEqual w drawn measured) env fonts) tableWords
      | vertical <- [False, True]
      ]
        <> [ testProperty ("root ADR 0628 I4: Latin letters and characters of both scripts, " <> (if vertical then "vertical" else "horizontal")) $ property $ do
               (env, fonts) <- evalIO (setupOf vertical)
               t <- forAll paragraphs
               checkWords (\w drawn measured -> annotateShow w >> drawn === measured) env fonts t
           | vertical <- [False, True]
           ]
    )
