-- | G03308: a line pitch smaller than the size it sets (root ADR 0489).
module LinePitchWarningSpec (tests) where

import Data.ByteString qualified as BS
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Golem.Project.Style.Checks (parseStyle)
import Golem.Project.Style.Fonts (linePitchDiagnostics)
import Golem.Syntax
import Test.Tasty
import Test.Tasty.HUnit

-- | A page of free (or grid) placement with the grid size and pitch.
page :: Text -> Text -> Text
page alignment fontSize = "[page]\nsize = \"B6\"\n[page.grid]\nfont-size = \"" <> fontSize <> "\"\ncharacters = 20\nlines = 20\nline-pitch = \"16pt\"\nposition = { top = \"18mm\", gutter = \"20mm\" }\nalignment = \"" <> alignment <> "\"\n"

free :: Text
free = page "free" "10pt"

-- | The G03308 of a style.toml: none when it does not read (its errors stop the build).
warnings :: Text -> [Diagnostic]
warnings src = either (const []) (linePitchDiagnostics (FileId 0) src) (parseStyle (FileId 0) src)

g03308 :: Text -> [Diagnostic]
g03308 = filter ((== DiagnosticCode "G03308") . diagCode) . warnings

count :: Text -> Int
count = length . g03308

-- | Where the value of line-pitch of a table starts, in bytes.
pitchAt :: Text -> Text -> Int
pitchAt src table =
  let (before, rest) = T.breakOn ("[" <> table <> "]") src
      (inside, _) = T.breakOn "line-pitch = " rest
   in BS.length (TE.encodeUtf8 (before <> inside <> "line-pitch = "))

paraMessage :: Text -> Text
paraMessage n = "段落スタイル " <> n <> " の行送り（line-pitch）が文字の大きさ（size）より小さいので、この段落スタイルの段落は行の字面が重なります"

headingMessage :: Int -> Text -> Text
headingMessage level n = "見出し " <> T.pack (show level) <> " の行送り（段落スタイル " <> n <> " の line-pitch）が文字の大きさ（size）より小さいので、二行以上の見出しは行の字面が重なります"

tests :: TestTree
tests =
  testGroup
    "line pitch smaller than the size (root ADR 0489)"
    [ testCase "root ADR 0489 I1: no paragraph style, no G03308" $
        count free @?= 0,
      testCase "root ADR 0489 I1: size 10pt and line-pitch 1pt is one G03308, a warning at the line-pitch" $ do
        let src = free <> "[paragraph-styles.tight]\nsize = \"10pt\"\nline-pitch = \"1pt\"\n"
        map (\d -> (diagSeverity d, spanStart (diagSpan d), diagMessage d)) (g03308 src) @?= [(Warning, pitchAt src "paragraph-styles.tight", paraMessage "tight")],
      testCase "root ADR 0489 I1: line-pitch just below the size is one G03308" $
        count (free <> "[paragraph-styles.tight]\nsize = \"10pt\"\nline-pitch = \"9.99pt\"\n") @?= 1,
      testCase "root ADR 0489 I1: line-pitch equal to the size is no G03308" $
        count (free <> "[paragraph-styles.tight]\nsize = \"10pt\"\nline-pitch = \"10pt\"\n") @?= 0,
      testCase "root ADR 0489 I1: the size of the grid is inherited without size" $
        count (free <> "[paragraph-styles.tight]\nline-pitch = \"9pt\"\n") @?= 1,
      testCase "root ADR 0489 I1: 1zw is the size of the paragraph, no G03308" $
        count (free <> "[paragraph-styles.tight]\nsize = \"10pt\"\nline-pitch = \"1zw\"\n") @?= 0,
      testCase "root ADR 0489 I1: 0.9zw is smaller than the size, one G03308" $
        count (free <> "[paragraph-styles.tight]\nsize = \"10pt\"\nline-pitch = \"0.9zw\"\n") @?= 1,
      testCase "root ADR 0489 I1: an inherited line-pitch is one G03308 for the child, at the parent's line-pitch" $ do
        let src = free <> "[paragraph-styles.parent]\nsize = \"9pt\"\nline-pitch = \"9pt\"\n[paragraph-styles.child]\nbased-on = \"parent\"\nsize = \"10pt\"\n"
        map (\d -> (spanStart (diagSpan d), diagMessage d)) (g03308 src) @?= [(pitchAt src "paragraph-styles.parent", paraMessage "child")],
      testCase "root ADR 0489 I1: line-pitch auto of a grid pitch not below the grid size is no G03308" $
        count (free <> "[paragraph-styles.body]\nsize = \"10pt\"\nline-pitch = \"auto\"\n") @?= 0,
      testCase "root ADR 0489 I1: two paragraph styles with small pitches are two G03308" $
        count (free <> "[paragraph-styles.a]\nsize = \"10pt\"\nline-pitch = \"5pt\"\n[paragraph-styles.b]\nsize = \"8pt\"\nline-pitch = \"7pt\"\n[paragraph-styles.c]\nsize = \"8pt\"\nline-pitch = \"8pt\"\n") @?= 2,
      testCase "root ADR 0489 I1: a paragraph style the text does not use is warned too" $
        count (free <> "[paragraph-styles.body]\nsize = \"10pt\"\nline-pitch = \"12pt\"\n[paragraph-styles.unused]\nsize = \"10pt\"\nline-pitch = \"6pt\"\n") @?= 1,
      testCase "root ADR 0489 I1: a heading larger than the pitch of its paragraph style is one G03308, at the line-pitch" $ do
        let src = page "free" "12pt" <> "[paragraph-styles.h]\nsize = \"12pt\"\nline-pitch = \"14pt\"\n[headings.1]\nsize = \"16pt\"\nparagraph-style = \"h\"\n"
        map (\d -> (diagSeverity d, spanStart (diagSpan d), diagMessage d)) (g03308 src) @?= [(Warning, pitchAt src "paragraph-styles.h", headingMessage 1 "h")],
      testCase "root ADR 0489 I1: a paragraph style below its size and a heading above it are one G03308, for the style" $ do
        let src = page "free" "12pt" <> "[paragraph-styles.h]\nsize = \"12pt\"\nline-pitch = \"10pt\"\n[headings.1]\nsize = \"8pt\"\nparagraph-style = \"h\"\n"
        map diagMessage (g03308 src) @?= [paraMessage "h"],
      testCase "root ADR 0489 I1: a heading through a style that writes no line-pitch is no G03308" $
        count (page "free" "12pt" <> "[paragraph-styles.h]\nsize = \"12pt\"\n[headings.1]\nsize = \"20pt\"\nparagraph-style = \"h\"\n") @?= 0,
      testCase "root ADR 0489 I1: a heading through line-pitch auto smaller than it is one G03308" $
        count (page "free" "12pt" <> "[paragraph-styles.h]\nline-pitch = \"auto\"\n[headings.1]\nsize = \"20pt\"\nparagraph-style = \"h\"\n") @?= 1,
      testCase "root ADR 0489 I1: grid placement is no G03308" $
        count (page "grid" "12pt" <> "[paragraph-styles.h]\nline-pitch = \"auto\"\n[headings.1]\nsize = \"20pt\"\nparagraph-style = \"h\"\n") @?= 0,
      testCase "root ADR 0489 I1, root ADR 0547 I2: a dimension of line-pitch in grid placement is G03144, no G03308" $ do
        let src = page "grid" "10pt" <> "[paragraph-styles.tight]\nsize = \"10pt\"\nline-pitch = \"1pt\"\n"
        either (map diagCode) (const []) (parseStyle (FileId 0) src) @?= [DiagnosticCode "G03144"]
        count src @?= 0,
      testCase "root ADR 0489 I1: without [page.grid] there is no pitch, no G03308" $
        count "[paragraph-styles.body]\nsize = \"10pt\"\nline-pitch = \"auto\"\n[headings.1]\nsize = \"20pt\"\nparagraph-style = \"body\"\n" @?= 0
    ]
