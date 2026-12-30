-- | Page references in outputs without pages (root ADR 0858).
module PageReferenceTitlesSpec (pageReferenceTitlesTests) where

import Data.ByteString qualified as BS
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import EndnotesSpec (baseStyle, buildIn, epubPage, fileText)
import Golem.Driver
import Golem.Syntax (Diagnostic (..), DiagnosticCode (..), isError)
import Golem.Syntax.Span (spanStart)
import Support hiding (codesOf)
import System.IO.Temp (withSystemTempDirectory)
import Test.Tasty
import Test.Tasty.HUnit

-- | The manuscript the ADR was measured with: each label, what is written of it and whether that is a title.
targets :: [(Text, Text, Text, Bool)]
targets =
  [ ("sub", "@label sub\n## 小見出し\n", "小見出し", True),
    ("para", "@label para\n段落。\n", "小見出し", True),
    ("list", "@label list\n- 項目\n", "小見出し", True),
    ("table", "@label table\n| 甲 |\n|---|\n| 乙 |\n", "小見出し", True),
    ("code", "@label code\n```\nx\n```\n", "小見出し", True),
    -- the number of a formula is that of its one numbered row (root ADR 0641); one without has none, as [ref-number] tells (G04005)
    ("math", "@label math\n@math\n```math\nx = 1\n```\n", "1.1", False),
    ("plain", "@label plain\n@math\n```math\n\\begin{equation}\nz = 1 \\notag\n\\end{equation}\n```\n", "小見出し", True),
    ("row", "@math\n```math\n\\begin{equation}\ny = 1 \\label{row}\n\\end{equation}\n```\n", "1.2", False),
    ("bare", "@label bare\n## \n", "1.2", False),
    ("after", "@label after\n後の段落。\n", "小見出し", True)
  ]

manuscript :: Text
manuscript = "# 章\n\n" <> T.intercalate "\n" [source | (_, source, _, _) <- targets] <> "\n" <> T.concat ["参照" <> name <> "は[ref-page " <> name <> "]。\n\n" | (name, _, _, _) <- targets]

told :: [Diagnostic] -> [(DiagnosticCode, Int)]
told ds = [(diagCode d, spanStart (diagSpan d)) | d <- ds, diagCode d == DiagnosticCode "G04108"]

pageReferenceTitlesTests :: [TestTree]
pageReferenceTitlesTests =
  [ testCase "root ADR 0858 A1, I1, I3: no page reference is empty in HTML, EPUB nor plain text, and all write the same" $
      withSystemTempDirectory "golem-page-references" $ \dir -> do
        (ds, files) <- buildIn dir [TargetHtml, TargetEpub, TargetText] miniManifest baseStyle [("a.gm", manuscript)]
        [diagCode d | d <- ds, isError d] @?= []
        told ds @?= []
        let html = fileText files "build/html/a.html"
            epub = epubPage files "OEBPS/a.xhtml"
            text = fileText files "build/text/horizontal/a.txt"
            linked page name = T.takeWhile (/= '<') (T.drop 1 (T.dropWhile (/= '>') (T.drop 1 (T.dropWhile (/= '<') (snd (T.breakOn ("参照" <> name <> "は") page))))))
        [(name, linked html name) | (name, _, _, _) <- targets] @?= [(name, t) | (name, _, t, _) <- targets]
        [(name, linked epub name) | (name, _, _, _) <- targets] @?= [(name, t) | (name, _, t, _) <- targets]
        [name | (name, _, t, titled) <- targets, T.count ("参照" <> name <> "は" <> (if titled then "「" <> t <> "」" else t) <> "。") text /= 1] @?= []
        T.count "\"></a>" html @?= 0
        T.count "「」" text @?= 0,
    testCase "a hidden block has its label: the links to it work in the PDF (root ADR 0267) and in HTML" $
      withSystemTempDirectory "golem-page-references" $ \dir -> do
        (ds, files) <- buildIn dir [TargetPdf, TargetHtml] miniManifest baseStyle [("a.gm", "# 章\n\n@label x\n@hide height=15mm\n秘密\n\n前[ref-page x]後\n")]
        map diagCode ds @?= []
        let html = fileText files "build/html/a.html"
        T.count "<div id=\"x\" role=\"img\" aria-label=\"黒塗り\"" html @?= 1
        T.count "前<a href=\"#x\">章</a>後" html @?= 1,
    testCase "root ADR 0858 I4, I5: a reference with nothing to write is told once in each build with an output without pages and in golem check, and not in one of the PDF or Markdown alone" $ do
      let source = "@label x\n段落。\n\n前[ref-page x]後[ref-page x]。\n"
          files = [("manifest.toml", miniManifest), ("style.toml", withBodyFont baseStyle), ("a.gm", TE.encodeUtf8 source)] <> bodyFontFiles baseStyle
          expected = [(DiagnosticCode "G04108", BS.length (TE.encodeUtf8 before)) | before <- ["@label x\n段落。\n\n前", "@label x\n段落。\n\n前[ref-page x]後"]]
          built targetsOf' = withSystemTempDirectory "golem-page-references" $ \dir -> buildIn dir targetsOf' miniManifest baseStyle [("a.gm", source)]
      mapM_ (\t -> built [t] >>= \(ds, _) -> assertEqual (show t) expected (told ds)) [TargetHtml, TargetEpub, TargetText]
      (all', outputs) <- built [TargetHtml, TargetEpub, TargetText]
      told all' @?= expected
      T.count "前後" (fileText outputs "build/html/a.html") @?= 1
      (markdown, _) <- built [TargetMarkdown]
      told markdown @?= []
      pdf <- buildNotified files id
      told (nDiagnostics pdf) @?= []
      checked <- buildNotified files (\opts -> opts {optCheckOnly = True, optTargets = Just [TargetPdf, TargetHtml]})
      told (nDiagnostics checked) @?= expected
  ]
