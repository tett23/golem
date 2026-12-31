{- | golem/sheetPdf before the whole book is evaluated (root ADR 0872), by
golem lsp as a process: the pages against those of the whole book, what
page-values.json gives, and what the client is told. The order in which the
sheets are evaluated is tested in golem-lsp, and the colour of what is not
decided in golem-driver.
-}
module SheetFirstSpec (sheetFirstTests) where

import Control.Exception (evaluate)
import Control.Monad (forM_)
import Data.Aeson qualified as J
import Data.Aeson.KeyMap qualified as KeyMap
import Data.ByteString qualified as BS
import Data.ByteString.Lazy qualified as BL
import Data.Maybe (fromMaybe)
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import SheetPdfSpec
import System.Directory (createDirectoryIfMissing)
import System.FilePath ((</>))
import Test.Tasty
import Test.Tasty.HUnit

sheetFirstTests :: TestTree
sheetFirstTests =
  testGroup
    "golem/sheetPdf before the whole book (root ADR 0872)"
    [ testCase "root ADR 0872 I1, I3, I5: right after the start, each sheet of a book that did not change is drawn as in the whole book with the numbers recorded" $
        numberedBook $ \root -> do
          whole <- buildWhole root
          values <- valuesOf root
          forM_ ["a.gm", "b.gm", "c.gm", "d.gm"] $ \sheet -> firstServer root $ \client asks -> do
            r <- asks sheet (Just (valuesPath root)) >>= built
            assertEqual sheet (Just "provisional", Just "current", Just "current") (textAt ["numbers"] r, textAt ["pageNumbers"] r, textAt ["position"] r)
            let (first, count) = recorded sheet values
            drawn <- pagesOf (outDir root </> "layout-map.json")
            samePages sheet (take count (drop (first - 1) whole)) drawn
            told <- nextRefresh client 1
            told @?= J.object ["rootUri" J..= uriOf root]
            again <- asks sheet (Just (valuesPath root)) >>= built
            textAt ["numbers"] again @?= Just "current"
            pagesOf (outDir root </> "layout-map.json") >>= samePages sheet drawn
            refreshes client >>= (@?= 1) . length,
      testCase "root ADR 0872 I3: a sheet that cites and refers to other sheets has the same PDF before the whole book as after it, byte for byte, with the works listed in another sheet, per chapter and nowhere" $
        forM_ [("another sheet", "", "@bibliography\n"), ("per chapter", "@bibliography\n", "@bibliography\n"), ("nowhere", "", "")] $ \(what, atFirst, atLast) ->
          citingBook atFirst atLast $ \root -> do
            _ <- buildWhole root
            firstServer root $ \client asks -> do
              r <- asks "b.gm" (Just (valuesPath root)) >>= built
              assertEqual what (Just "provisional") (textAt ["numbers"] r)
              early <- pagesOf (outDir root </> "layout-map.json")
              pdf <- BS.readFile (outDir root </> "sheet.pdf")
              _ <- nextRefresh client 1
              again <- asks "b.gm" (Just (valuesPath root)) >>= built
              assertEqual what (Just "current") (textAt ["numbers"] again)
              pagesOf (outDir root </> "layout-map.json") >>= \late -> samePages what late early
              late <- BS.readFile (outDir root </> "sheet.pdf")
              assertBool (what <> ": the PDFs differ") (pdf == late),
      testCase "root ADR 0872 I1, I6, I9: without a record the first sheet is set, and a label of another sheet is no error" $
        numberedBook $ \root -> forM_ ["a.gm", "b.gm"] $ \sheet -> firstServer root $ \_ asks -> do
          r <- asks sheet Nothing >>= built
          (textAt ["numbers"] r, textAt ["pageNumbers"] r) @?= (Just "none", Just "none"),
      testCase "root ADR 0872 I1: a page-values.json of a golem that did not write the numbers gives the pages, and no number" $
        numberedBook $ \root -> do
          _ <- buildWhole root
          J.Object values <- valuesOf root
          assertBool "numbering" (KeyMap.member "numbering" values)
          BS.writeFile (root </> "old.json") (BL.toStrict (J.encode (J.Object (KeyMap.delete "numbering" values))))
          firstServer root $ \_ asks -> do
            r <- asks "c.gm" (Just (root </> "old.json")) >>= built
            (textAt ["numbers"] r, textAt ["pageNumbers"] r, textAt ["position"] r) @?= (Just "none", Just "current", Just "current"),
      testCase "root ADR 0872 I1, I9: a sheet that the record does not have is set without its numbers" $
        numberedBook $ \root -> do
          _ <- buildWhole root
          manifest <- BS.readFile (root </> "manifest.toml")
          BS.writeFile (root </> "manifest.toml") (TE.encodeUtf8 (T.replace "{ file = \"d.gm\"" "{ file = \"new.gm\", master = \"body\" }, { file = \"d.gm\"" (TE.decodeUtf8 manifest)))
          write root "new.gm" "@page-break recto\n\n# 本\n\n[ref-number last]\n"
          firstServer root $ \_ asks -> do
            r <- asks "new.gm" (Just (valuesPath root)) >>= built
            textAt ["numbers"] r @?= Just "none",
      testCase "root ADR 0872 I1, I5, I7: after a chapter is added before it, the sheet has the numbers recorded, and then those of the book" $
        numberedBook $ \root -> do
          _ <- buildWhole root
          write root "a.gm" ("# 文\n\n" <> textOf "a.gm")
          firstServer root $ \client asks -> do
            r <- asks "d.gm" (Just (valuesPath root)) >>= built
            textAt ["numbers"] r @?= Just "provisional"
            early <- BS.readFile (outDir root </> "sheet.pdf")
            _ <- nextRefresh client 1
            again <- asks "d.gm" (Just (valuesPath root)) >>= built
            textAt ["numbers"] again @?= Just "current"
            late <- BS.readFile (outDir root </> "sheet.pdf")
            assertBool "another number" (early /= late),
      testCase "root ADR 0872 I4, I6, I9: a label that no sheet has is an error only after the whole book is evaluated" $
        numberedBook $ \root -> do
          write root "c.gm" (textOf "c.gm" <> "\n[ref-number nowhere]\n")
          firstServer root $ \client asks -> do
            r <- asks "c.gm" Nothing >>= built
            textAt ["numbers"] r @?= Just "none"
            _ <- nextRefresh client 1
            again <- asks "c.gm" Nothing
            assertBool (show again) (refused again && "G04003" `T.isInfixOf` T.pack (show again)),
      testCase "root ADR 0872 I4, I5: an error in another sheet does not stop the sheet, and one of its own does" $
        numberedBook $ \root -> do
          write root "d.gm" (textOf "d.gm" <> "\n[nothing-of-this-name]\n")
          firstServer root $ \client asks -> do
            r <- asks "b.gm" Nothing >>= built
            textAt ["numbers"] r @?= Just "none"
            _ <- nextRefresh client 1
            again <- asks "b.gm" Nothing
            assertBool (show again) (refused again)
          firstServer root $ \_ asks -> do
            own <- asks "d.gm" Nothing
            assertBool (show own) (refused own),
      testCase "root ADR 0872 I1, I8: a client that declares nothing waits right after the start, and is not told" $
        numberedBook $ \root -> do
          _ <- buildWhole root
          inServerWith (J.object []) root $ \client -> do
            r <- ask client root "b.gm" (Just (valuesPath root)) >>= built
            textAt ["numbers"] r @?= Just "current"
            _ <- ask client root "b.gm" (Just (valuesPath root)) >>= built
            refreshes client >>= (@?= []),
      testCase "root ADR 0872 I1, I3, I5; root ADR 0848 I5: right after an edition is chosen, its sheet is drawn as in the whole edition with the numbers that the edition recorded, and without a number from those of the book" $
        numberedBook $ \root -> do
          let bunko = "editions/bunko.toml"
              dir = "build/editions/bunko/pdf"
              values = root </> dir </> "page-values.json"
              chosen client = send client "golem/setPublication" (J.object ["root" J..= uriOf root, "publication" J..= bunko])
          -- one more chapter before those of the book
          manifest <- TE.decodeUtf8 <$> BS.readFile (root </> "manifest.toml")
          write root "e.gm" "@page-break recto\n\n# 本\n"
          createDirectoryIfMissing True (root </> "editions")
          write root "editions/bunko-manifest.toml" (T.replace "{ file = \"a.gm\"" "{ file = \"e.gm\", master = \"body\" }, { file = \"a.gm\"" manifest)
          write root bunko "version = 1\n[selection]\nbook = \"bunko\"\n[profiles.bunko]\nkind = \"book\"\nmanifest = \"editions/bunko-manifest.toml\"\noutput = \"bunko\"\n"
          _ <- buildWhole root
          whole <- buildWith root ["--publication", bunko] dir
          (first, count) <- recorded "b.gm" <$> readJson values
          firstServer root $ \client asks -> do
            _ <- chosen client
            r <- asks "b.gm" (Just values) >>= built
            (textAt ["publication"] r, textAt ["numbers"] r, textAt ["pageNumbers"] r) @?= (Just (T.pack bunko), Just "provisional", Just "current")
            pagesOf (outDir root </> "layout-map.json") >>= samePages "b.gm" (take count (drop (first - 1) whole))
          firstServer root $ \client asks -> do
            _ <- chosen client
            r <- asks "b.gm" (Just (valuesPath root)) >>= built
            (textAt ["publication"] r, textAt ["numbers"] r) @?= (Just (T.pack bunko), Just "none")
    ]
  where
    -- the approval of the fonts takes their hashes, before the start, so that the first request is sent right after it
    firstServer root act = do
      approved <- approvedFonts root
      _ <- evaluate (BL.length (J.encode approved))
      inServerWith (J.object ["experimental" J..= J.object ["golem" J..= J.object ["provisionalNumbers" J..= True]]]) root $ \client ->
        act client (\sheet values -> askWith client root sheet values (outDir root) approved)
    write root path text = BS.writeFile (root </> path) (TE.encodeUtf8 text)
    -- the chapters and the sections have numbers
    numberedBook act = withBook book $ \root -> do
      BS.appendFile (root </> "style.toml") "\n[headings.1]\nnumber = \"{n}\"\n\n[headings.2]\nnumber = \"{1}.{n}\"\n"
      act root
    textOf path = fromMaybe "" (lookup path book)
    -- a chapter that cites between two others, with the lists of the works after the first and at the end
    citingBook atFirst atLast act = withBook citing $ \root -> do
      BS.appendFile (root </> "style.toml") "\n[headings.1]\nnumber = \"{n}\"\n"
      manifest <- BS.readFile (root </> "manifest.toml")
      BS.writeFile (root </> "manifest.toml") ("bibliography = [\"references.json\"]\n" <> manifest)
      write root "references.json" "[{\"id\":\"w1\",\"type\":\"book\",\"title\":\"本\"},{\"id\":\"w2\",\"type\":\"book\",\"title\":\"文\"}]"
      act root
      where
        citing =
          [ ("a.gm", "@page-break recto\n\n@label first\n# 本\\[文\\]字\n\n本文[cite w1]。\n\n" <> atFirst),
            ("b.gm", "@page-break recto\n\n# 文字\n\n" <> T.replicate 6 "本文[cite w2]文字文[cite w1 w2]本文文字[ref-title first]文[ref-number first]字[ref-number first form=full]本文[ref-title last]文字。" <> "\n"),
            ("z.gm", "@page-break recto\n\n@label last\n# 字\n\n" <> T.replicate 2000 "%% 注釈 %%\n" <> "\n本文\n\n" <> atLast)
          ]

{- | The sheets of the book of SheetPdfSpec, and one at its end that is long
to read, so that a request sent with the start comes before the end of the
evaluation.
-}
book :: [(FilePath, Text)]
book = severalSheets <> [("z.gm", "@page-break recto\n\n" <> T.replicate 2000 "%% 注釈 %%\n" <> "\n本文\n")]
