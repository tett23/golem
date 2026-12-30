-- | Notes in titles that are copied to other places (root ADR 0857).
module TitleNotesSpec (titleNotesTests) where

import Data.ByteString qualified as BS
import Data.List (nub, (\\))
import Data.Map.Strict qualified as Map
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import EndnotesSpec (baseStyle, buildIn, epubPage, fileText)
import Golem.Driver
import Golem.Layout.KnuthPlass (BoxContent (..), Item (..), Line (..))
import Golem.Syntax (Diagnostic (..), DiagnosticCode (..), isError)
import Golem.Syntax.Span (spanStart)
import Golem.Typeset (PartLine (..), PdfLayout (..), PlacedSidenote (..), SetLine (..))
import Support hiding (codesOf)
import System.IO.Temp (withSystemTempDirectory)
import Test.Tasty
import Test.Tasty.HUnit

-- | The manuscript the ADR was measured with, an endnote and a page reference added.
manuscript :: Text
manuscript =
  T.unlines
    [ "@toc",
      "",
      "@label hh",
      "# 見出し[sidenote label=sl: 甲本文]と脚[note label=nl: 乙本文]と後[endnote label=el: 丙本文]",
      "",
      "題は「[ref-title hh]」で、番号は[ref-number sl]と[ref-number nl]と[ref-number el]、場所は[ref-page hh]。"
    ]

-- | The ids of a page of HTML, in order.
idsOf :: Text -> [Text]
idsOf page = [T.takeWhile (/= '"') rest | rest <- drop 1 (T.splitOn " id=\"" page)]

codesAt :: [Diagnostic] -> [(DiagnosticCode, Int)]
codesAt ds = [(diagCode d, spanStart (diagSpan d)) | d <- ds, diagCode d `elem` map DiagnosticCode ["G04006", "G04107"]]

outputs :: BS.ByteString -> Text -> IO ([Diagnostic], [(FilePath, BS.ByteString)])
outputs style source = withSystemTempDirectory "golem-title-notes" $ \dir ->
  buildIn dir [TargetHtml, TargetEpub, TargetText] miniManifest style [("a.gm", source)]

titleNotesTests :: [TestTree]
titleNotesTests =
  [ testCase "root ADR 0857 A1, I1, I2: each note of a heading is once in HTML, EPUB and plain text, and no id is twice in a page" $ do
      (ds, files) <- outputs baseStyle manuscript
      [diagCode d | d <- ds, isError d] @?= []
      let html = fileText files "build/html/a.html"
          epub = epubPage files "OEBPS/a.xhtml"
          text = fileText files "build/text/horizontal/a.txt"
      assertBool "the page has ids" (length (idsOf html) > 3)
      idsOf html \\ nub (idsOf html) @?= []
      idsOf epub \\ nub (idsOf epub) @?= []
      [T.count body page | page <- [html, epub, text], body <- ["甲本文", "乙本文", "丙本文"]] @?= replicate 9 1
      -- the reference copies the title alone
      T.count "「見出しと脚と後」で" text @?= 1
      T.count "場所は「見出しと脚と後」" text @?= 1,
    testCase "root ADR 0857 I1: each note of a heading is once in the PDF" $ do
      (_, layout) <- layoutMini baseStyle manuscript [] >>= either (assertFailure . show) pure
      let texts line = T.concat [bcText c | Box _ c <- lineItems line]
          body = T.concat (concat [map texts (slLine sl : concatMap snd (slNotes sl)) | sl <- Map.elems (plLines layout)])
          beside = T.concat [texts (ptLine part) | placed <- concat (Map.elems (plSidenotes layout)), part <- psLines placed]
      map (`T.count` (body <> beside)) ["甲本文", "乙本文", "丙本文"] @?= [1, 1, 1],
    testCase "root ADR 0857 I2: a heading of a note alone is its number in the table of contents, and no title for [ref-title]" $ do
      (ds, _) <- outputs horizontalStyle "@label h\n# [note: 注]\n\n[ref-title h]\n"
      map fst (codesAt ds) @?= [DiagnosticCode "G04006"]
      (listed, files) <- outputs horizontalStyle "@toc\n\n# [note: 注]\n"
      codesAt listed @?= []
      let html = fileText files "build/html/a.html"
          entries = fst (T.breakOn "</nav>" (snd (T.breakOn "<nav" html)))
      T.count "<li" entries @?= 1
      T.count "noteref" entries @?= 0
      T.count "role=\"doc-footnote\"" html @?= 1,
    testCase "root ADR 0857 I5: a note of @toc-title is one G04107, in every target and in golem check" $ do
      let source = "@toc-title 短い[note: 甲]題[sidenote: 乙]\n# 題\n"
          files = [("manifest.toml", miniManifest), ("style.toml", withBodyFont baseStyle), ("a.gm", TE.encodeUtf8 source)] <> bodyFontFiles baseStyle
          expected = [(DiagnosticCode "G04107", BS.length (TE.encodeUtf8 before)) | before <- ["@toc-title 短い", "@toc-title 短い[note: 甲]題"]]
      (ds, _) <- outputs baseStyle source
      codesAt ds @?= expected
      pdf <- buildNotified files id
      codesAt (nDiagnostics pdf) @?= expected
      checked <- buildNotified files (\opts -> opts {optCheckOnly = True})
      codesAt (nDiagnostics checked) @?= expected
  ]
