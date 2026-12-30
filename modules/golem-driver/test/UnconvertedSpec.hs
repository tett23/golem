{- | The tags of the places that the import did not convert, in the PDF of
dev (root ADR 0834): what they say, that the source is not in them, and
their ground and ink, in horizontal and vertical text.
-}
module UnconvertedSpec (unconvertedTests) where

import Control.Monad (forM_)
import Data.ByteString qualified as BS
import Data.ByteString.Char8 qualified as BC
import Data.List (isSuffixOf, sort)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Golem.Markdown.Convert (Dialect (..), importManuscript)
import Golem.Syntax (FileId (..))
import Support
import System.Directory (listDirectory)
import System.FilePath ((</>))
import Test.Tasty
import Test.Tasty.HUnit

{- | A mark in the text, in a heading, in emphasis, in a note and in a cell,
and one of a block.
-}
everywhere :: T.Text
everywhere =
  T.unlines
    [ "# 題" <> mark "term" 1,
      "",
      "前" <> mark "term" 2 <> "後[strong: 強" <> mark "term" 3 <> "]注[note: 脚" <> mark "term" 4 <> "]",
      "",
      "| 表 | 値 |",
      "|---|---|",
      "| あ | " <> mark "term" 5 <> " |",
      "",
      "@unconverted source=\"m.tex:6:1\"",
      "```tex",
      "\\begin{lemma}[secret]",
      "目印です。",
      "\\end{lemma}",
      "```"
    ]
  where
    mark name line = "[unconverted \"\\\\" <> name <> "{目印}\" source=\"m.tex:" <> T.pack (show (line :: Int)) <> ":1\"]"

unconvertedTests :: TestTree
unconvertedTests =
  testGroup
    "the tags of the places not converted (root ADR 0834)"
    [ testCase "root ADR 0834 I5, I6: the PDF has a tag for each mark and nothing of the source of the marks" $
        forM_ styles $ \(name, style) -> do
          (_, pl) <- layoutOk style everywhere fakeFontFiles
          let text = T.concat (lineTexts pl)
          forM_ ["目印", "secret"] $ \hidden -> assertBool (name <> ": " <> T.unpack text) (not (hidden `T.isInfixOf` text))
          assertBool (name <> ": " <> T.unpack text) (T.count "未変換：`\\term`（m.tex:" text >= 3)
          T.count "未変換：`\\begin{lemma}`（m.tex:6:1）" text @?= 1,
      testCase "root ADR 0834: the ground of a tag is K100 and its characters are white, whatever the swatches are" $
        forM_ styles $ \(name, style) -> do
          let source = "前[unconverted \"\\\\term{x}\" source=\"m.tex:1:1\"]後\n"
              swatches = "\n[color.swatches]\nblack = { cmyk = [40, 0, 0, 0] }\nwhite = { cmyk = [0, 40, 0, 0] }\n"
          content <- BS.concat <$> (miniPdf fakeProvider True (style <> fakeBody <> swatches) source fakeFontFiles >>= inflateAll)
          plain <- BS.concat <$> (miniPdf fakeProvider True (style <> fakeBody <> swatches) "前後\n" fakeFontFiles >>= inflateAll)
          let filled = length . filter (" re f" `BS.isInfixOf`) . BC.lines
              has colour = any (colour `BS.isInfixOf`) . BC.lines
          assertBool (name <> ": no white without a tag") (not (has "0 0 0 0 k" plain))
          assertBool (name <> ": the characters are white") (has "0 0 0 0 k" content)
          assertBool (name <> ": the ground is filled in black") (filled content > filled plain)
          assertBool (name <> ": the ground is K100") (has "0 0 0 1 k" content),
      testCase "root ADR 0834 A2, I6: in the PDF of the examples of the research the commands are in the tags only" $ do
        names <- sort . filter (".body.tex" `isSuffixOf`) <$> listDirectory examples
        length names @?= 19
        forM_ names $ \name -> do
          -- a table with a caption takes its number from its chapter (root ADR 0835)
          source <- (TE.encodeUtf8 "\\chapter{章}\n" <>) <$> BS.readFile (examples </> name)
          let (converted, _, _) = importManuscript Latex [] (T.pack name) (FileId 0) source
              gm = maybe "" TE.decodeUtf8 converted
          (_, pl) <- layoutOk horizontalStyle gm fakeFontFiles
          let text = withoutTags (T.concat (lineTexts pl))
          assertBool (name <> ": " <> T.unpack text) (not ("\\" `T.isInfixOf` text))
    ]
  where
    styles = [("horizontal", horizontalStyle), ("vertical", pdfStyle)]
    examples = "../golem-cli/test/fixtures/latex-template-import"
    -- a tag of a command ends after the name and the place
    withoutTags t = case T.breakOn "未変換：`" t of
      (before, rest)
        | T.null rest -> before
        | otherwise -> before <> withoutTags (T.drop 1 (T.dropWhile (/= '`') (T.drop (T.length "未変換：`") rest)))
