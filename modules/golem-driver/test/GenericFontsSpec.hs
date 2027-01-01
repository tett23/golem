{- | HTML and EPUB without font files, naming generic families (root ADR
0423): fonts of [targets.html] and [targets.epub], generic-family of the
roles.
-}
module GenericFontsSpec (genericFontsTests) where

import Codec.Archive.Zip (eRelativePath, findEntryByPath, fromEntry, toArchive, zEntries)
import Control.Applicative ((<|>))
import Control.Monad (forM_, when)
import Data.ByteString qualified as BS
import Data.ByteString.Lazy qualified as BL
import Data.IORef (newIORef, readIORef, writeIORef)
import Data.List (isPrefixOf, isSuffixOf, nub, sort)
import Data.Maybe (fromMaybe)
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Data.Text.IO qualified as TIO
import Golem.Driver
import Golem.Pdf qualified as PDF
import Golem.Project.Files (Files (..))
import Golem.Syntax
import Golem.TestSupport.Manifest (TestManifest (..), manifestToml, testManifest)
import Support
import System.Directory (doesDirectoryExist, doesFileExist, listDirectory)
import System.FilePath ((</>))
import System.IO.Temp (withSystemTempDirectory)
import Test.Tasty
import Test.Tasty.HUnit

genericFontsTests :: [TestTree]
genericFontsTests =
  [ testCase "root ADR 0589 I1, A1: suppressed manuscript bytes and nested commands never reach Web outputs" $
      withProjectOf (manifestOf "[targets.html]\nfonts = \"generic\"\n\n[targets.epub]\nfonts = \"generic\"\n") horizontalStyle [] $ \tmp -> do
        BS.writeFile (tmp </> "a.gm") "Visible [hide width=2zw: SECRET_INLINE [never-call: x]] remains.\n\n@hide height=12pt\n:::\n@figure \"SECRET_FILE.svg\"\n\nSECRET_BLOCK\n:::\n"
        r <- build (defaultOptions tmp) {optTargets = Just [TargetHtml, TargetEpub]}
        filter isError (brDiagnostics r) @?= []
        html <- TIO.readFile (tmp </> "build/html/a.html")
        page <- epubText tmp "OEBPS/a.xhtml"
        forM_ [html, page] $ \output -> do
          assertBool "only fixed accessible labels" ("aria-label=\"黒塗り\"" `T.isInfixOf` output)
          assertBool "no original markers" (not ("SECRET_" `T.isInfixOf` output))
          assertBool "visible surroundings" ("Visible " `T.isInfixOf` output && " remains." `T.isInfixOf` output),
    testCase "root ADR 0589 I1, I5: malformed boundaries and errors outside private slots do not echo private bytes" $
      withProjectOf (manifestOf "[targets.html]\nfonts = \"generic\"\n") horizontalStyle [] $ \tmp -> do
        let opts = (defaultOptions tmp) {optTargets = Just [TargetHtml]}
        forM_
          [ "Before [hide: PRIVATE_UNCLOSED_INLINE",
            "@hide height=12pt\n:::\nPRIVATE_UNCLOSED_FENCE\n",
            "Before [hide: PRIVATE_VALID_INLINE] [never-command: visible]\n"
          ]
          $ \source -> do
            BS.writeFile (tmp </> "a.gm") source
            r <- build opts
            assertBool "the source has an error" (any isError (brDiagnostics r))
            assertBool "no private diagnostic excerpt" (not ("PRIVATE_" `T.isInfixOf` renderHuman (brSources r) (brDiagnostics r)))
            brWritten r @?= [],
    testCase "root ADR 0589 I1, I2: a glyph-free inline rectangle is drawn and its width ignores the private slot" $ do
      let pdfOf secret = do
            (errs, binary) <- buildMini fakeProvider False (horizontal30 "") ("Before [hide width=6zw: " <> secret <> "] after.\n") []
            errs @?= []
            case binary of
              Just pdf -> pure pdf
              Nothing -> assertFailure "expected a PDF" >> fail "expected a PDF"
      first <- pdfOf "PRIVATE_SHORT"
      second <- pdfOf "PRIVATE_LONG_WITH_MANY_MORE_CHARACTERS"
      first @?= second
      content <- BS.concat <$> pageContents first
      assertBool "fixed 60pt by 10pt rectangle" (" 60 10 re f" `BS.isInfixOf` content)
      assertBool "only surrounding text is extractable" (not ("PRIVATE" `T.isInfixOf` T.concat (pdfLeafRuns first))),
    testCase "root ADR 0589 I3, I5, A2: intersecting clusters disappear and a rejected rebuild preserves the PDF" $
      withProjectOf miniManifest (withBodyFont (horizontal30 "")) (bodyFontFiles (horizontal30 "")) $ \tmp -> do
        let opts = (defaultOptions tmp) {optTargets = Just [TargetPdf], optFonts = fakeProvider}
            source = "Public above.\n\nGEOMETRICSECRET\n\nPublic below.\n\n"
        BS.writeFile (tmp </> "a.gm") (source <> "@hide page=1 x=18mm y=24mm width=72mm height=1mm\n")
        checked <- build opts {optCheckOnly = True, optTargets = Just allTargets}
        filter isError (brDiagnostics checked) @?= []
        ok <- build opts
        filter isError (brDiagnostics ok) @?= []
        pdfPath <- case filter (T.isSuffixOf ".pdf" . T.pack) (brWritten ok) of
          [path] -> pure path
          paths -> assertFailure (show paths) >> fail "PDF required"
        previous <- BS.readFile pdfPath
        let extracted = T.concat (pdfLeafRuns previous)
        assertBool "the intersecting clusters and their extraction are gone" (not ("GEOMETRICSECRET" `T.isInfixOf` extracted))
        -- the spaces between words are glue, not drawn, so the extraction has none
        assertBool ("the other lines retain their text: " <> show extracted) ("Publicabove." `T.isInfixOf` extracted && "Publicbelow." `T.isInfixOf` extracted)
        BS.writeFile (tmp </> "a.gm") (source <> "@hide page=999 x=18mm y=24mm width=72mm height=1mm\n")
        forM_ [True, False] $ \checkOnly -> do
          stopped <- build opts {optCheckOnly = checkOnly, optProfile = Prod}
          map diagCode (filter isError (brDiagnostics stopped)) @?= [DiagnosticCode "G07166"]
          brWritten stopped @?= []
        BS.readFile pdfPath >>= (@?= previous),
    testCase "root ADR 0589 I4, I5, A3: changing the filename does not hide a shared imported asset" $ do
      picture <- BS.readFile "../../examples/driver/figures/images/chart.pdf"
      thumbnail <- BS.readFile "../../examples/driver/figures/images/trns-rgb.png"
      let style = horizontal30 "\n[figures]\nnumber = \"Figure {n}\"\n"
          source = "@figure \"first.pdf\" width=18pt web=thumbnail.png alt=CONCEALED_ALT\n\n@page-break\n\n"
          rect = "\n\n@hide page=1 x=18mm y=18mm width=20mm height=20mm\n"
      withProjectOf miniManifest (withBodyFont style) (bodyFontFiles style <> [("first.pdf", picture), ("copy.pdf", picture), ("thumbnail.png", thumbnail)]) $ \tmp -> do
        let opts = (defaultOptions tmp) {optTargets = Just [TargetPdf], optFonts = fakeProvider}
        BS.writeFile (tmp </> "a.gm") (source <> "Public." <> rect)
        ok <- build opts
        filter isError (brDiagnostics ok) @?= []
        forM_ (filter (T.isSuffixOf ".pdf" . T.pack) (brWritten ok)) $ \path -> do
          pdf <- BS.readFile path
          assertBool "the removed Form is not allocated" (not ("/Subtype /Form" `BS.isInfixOf` pdf))
          assertBool "the removed alt is gone" (not ("CONCEALED_ALT" `BS.isInfixOf` pdf))
        BS.writeFile (tmp </> "a.gm") (source <> "@figure \"copy.pdf\" width=18pt web=thumbnail.png alt=PUBLIC_ALT" <> rect)
        forM_ [True, False] $ \checkOnly -> do
          stopped <- build opts {optCheckOnly = checkOnly}
          map diagCode (filter isError (brDiagnostics stopped)) @?= [DiagnosticCode "G07166"]
          brWritten stopped @?= [],
    testCase "root ADR 0589 I5: switching to page coordinates cannot update a Web output" $
      withProjectOf (manifestOf "[targets.html]\nfonts = \"generic\"\n") horizontalStyle [] $ \tmp -> do
        let opts = (defaultOptions tmp) {optTargets = Just [TargetHtml]}
            path = tmp </> "build/html/a.html"
        BS.writeFile (tmp </> "a.gm") "Visible.\n"
        good <- build opts
        filter isError (brDiagnostics good) @?= []
        previous <- BS.readFile path
        BS.writeFile (tmp </> "a.gm") "@hide page=1 x=5pt y=5pt width=5pt height=5pt\n\nReplacement.\n"
        denied <- build opts
        map diagCode (filter isError (brDiagnostics denied)) @?= [DiagnosticCode "G08130"]
        BS.readFile path >>= (@?= previous),
    testCase "root ADR 0589 I1, A1: plain text outputs [黒塗り] and never leaks private slots or bodies" $
      withProjectOf (manifestOf "[targets.text]\nvariants = [\"horizontal\"]\n") horizontalStyle [] $ \tmp -> do
        BS.writeFile (tmp </> "a.gm") "Visible [hide width=2zw: SECRET_INLINE] end.\n\n@hide height=12pt\n:::\nSECRET_BLOCK\n:::\n"
        r <- build (defaultOptions tmp) {optTargets = Just [TargetText]}
        filter isError (brDiagnostics r) @?= []
        txt <- TIO.readFile (tmp </> "build/text/horizontal/a.txt")
        assertBool "contains [黒塗り]" ("[黒塗り]" `T.isInfixOf` txt)
        assertBool "no original markers" (not ("SECRET_" `T.isInfixOf` txt))
        assertBool "visible surroundings" ("Visible " `T.isInfixOf` txt && " end." `T.isInfixOf` txt),
    testCase "root ADR 0589 I1, I2: block hide draws a fixed rectangle and ignores its body in PDF" $ do
      let pdfOf secret = do
            (errs, binary) <- buildMini fakeProvider False (horizontal30 "") ("Before.\n\n@hide height=12pt\n:::\n" <> secret <> "\n:::\n\nAfter.\n") []
            errs @?= []
            case binary of
              Just pdf -> pure pdf
              Nothing -> assertFailure "expected a PDF" >> fail "expected a PDF"
      first <- pdfOf "PRIVATE_SHORT"
      second <- pdfOf "PRIVATE_LONG_WITH_MANY_MORE_CHARACTERS"
      first @?= second
      assertBool "only surrounding text is extractable" (not ("PRIVATE" `T.isInfixOf` T.concat (pdfLeafRuns first))),
    testCase "root ADR 0589 I3, I4: overlapping rectangles on one page and across pages remove intersecting units once" $
      withProjectOf miniManifest (withBodyFont (horizontal30 "")) (bodyFontFiles (horizontal30 "")) $ \tmp -> do
        let opts = (defaultOptions tmp) {optTargets = Just [TargetPdf], optFonts = fakeProvider}
            source = "Page1Public.\n\nPage1Secret [link \"https://secret.example/1\": SecretLink1]\n\n@page-break\n\nPage2Public.\n\nPage2Secret\n\n"
            hides = "@hide page=1 x=18mm y=24mm width=40mm height=4mm\n@hide page=1 x=30mm y=24mm width=40mm height=4mm\n@hide page=2 x=18mm y=24mm width=72mm height=4mm\n"
        BS.writeFile (tmp </> "a.gm") (source <> hides)
        r <- build opts
        filter isError (brDiagnostics r) @?= []
        pdfPath <- case filter (T.isSuffixOf ".pdf" . T.pack) (brWritten r) of
          [path] -> pure path
          paths -> assertFailure (show paths) >> fail "PDF required"
        pdf <- BS.readFile pdfPath
        let extracted = T.concat (pdfLeafRuns pdf)
        assertBool "page 1 secret gone" (not ("Page1Secret" `T.isInfixOf` extracted))
        assertBool "page 2 secret gone" (not ("Page2Secret" `T.isInfixOf` extracted))
        assertBool "secret link URI gone" (not ("https://secret.example/1" `BS.isInfixOf` pdf))
        assertBool ("public text kept: " <> show extracted) ("Page1Public." `T.isInfixOf` extracted && "Page2Public." `T.isInfixOf` extracted),
    testCase "root ADR 0589 I5: page coordinates fail text output and keep the existing text file" $
      withProjectOf (manifestOf "[targets.text]\nvariants = [\"horizontal\"]\n") horizontalStyle [] $ \tmp -> do
        let opts = (defaultOptions tmp) {optTargets = Just [TargetText]}
            path = tmp </> "build/text/horizontal/a.txt"
        BS.writeFile (tmp </> "a.gm") "Visible.\n"
        good <- build opts
        filter isError (brDiagnostics good) @?= []
        previous <- BS.readFile path
        BS.writeFile (tmp </> "a.gm") "@hide page=1 x=5pt y=5pt width=5pt height=5pt\n\nReplacement.\n"
        denied <- build opts
        map diagCode (filter isError (brDiagnostics denied)) @?= [DiagnosticCode "G08130"]
        BS.readFile path >>= (@?= previous),
    testCase "root ADR 0423 I1: fonts = \"generic\" embeds no font file and writes no @font-face in HTML and EPUB" $
      withFontProject (Just "generic") Nothing Nothing fakeFontFiles $ \tmp -> do
        r <- build (defaultOptions tmp) {optTargets = Just [TargetHtml, TargetEpub]}
        map diagCode (brDiagnostics r) @?= []
        assertNoFonts tmp,
    testCase "root ADR 0423 I8: without fonts, HTML and EPUB embed no font file" $
      withFontProject Nothing Nothing Nothing fakeFontFiles $ \tmp -> do
        r <- build (defaultOptions tmp) {optTargets = Just [TargetHtml, TargetEpub]}
        map diagCode (brDiagnostics r) @?= []
        assertNoFonts tmp,
    testCase "root ADR 0423 I8: a book without fonts and one with fonts = \"generic\" are the same HTML and EPUB" $ do
      a <- withFontProject Nothing Nothing Nothing fakeFontFiles webOutput
      b <- withFontProject (Just "generic") Nothing Nothing fakeFontFiles webOutput
      a @?= b,
    testCase "root ADR 0423 I5: fonts = \"embed\" embeds the fonts with @font-face as before" $
      withFontProject (Just "embed") Nothing Nothing fakeFontFiles $ \tmp -> do
        r <- build (defaultOptions tmp) {optTargets = Just [TargetHtml, TargetEpub]}
        map diagCode (brDiagnostics r) @?= []
        css <- TIO.readFile (tmp </> "build/html/style.css")
        assertBool "@font-face" ("@font-face { font-family: \"golem-body-ja\"; src: url(\"fonts/b.otf\"); }" `T.isInfixOf` css)
        doesFileExist (tmp </> "build/html/fonts/b.otf") >>= assertBool "the font in HTML"
        names <- epubEntries tmp
        assertBool (show names) ("OEBPS/fonts/b.otf" `elem` names)
        opf <- epubText tmp "OEBPS/package.opf"
        assertBool "the font in the manifest" ("media-type=\"font/otf\"" `T.isInfixOf` opf),
    testCase "root ADR 0423 I5: fonts may differ between HTML and EPUB" $
      withFontProject' "[targets.html]\nfonts = \"embed\"\n\n[targets.epub]\n" Nothing Nothing fakeFontFiles $ \tmp -> do
        r <- build (defaultOptions tmp) {optTargets = Just [TargetHtml, TargetEpub]}
        map diagCode (brDiagnostics r) @?= []
        doesFileExist (tmp </> "build/html/fonts/b.otf") >>= assertBool "the font in HTML"
        names <- epubEntries tmp
        assertBool (show names) (not (any ("OEBPS/fonts/" `isPrefixOf`) names))
        epubCss <- epubText tmp "OEBPS/style.css"
        assertBool "no @font-face in EPUB" (not ("@font-face" `T.isInfixOf` epubCss)),
    testCase "root ADR 0423 I4: with fonts = \"generic\", missing font files are no diagnostic in dev and prod, and the outputs are written" $
      forM_ [Dev, Prod] $ \p ->
        withFontProject (Just "generic") Nothing Nothing [] $ \tmp -> do
          r <- build (defaultOptions tmp) {optTargets = Just [TargetHtml, TargetEpub], optProfile = p}
          (p, map diagCode (brDiagnostics r)) @?= (p, [])
          doesFileExist (tmp </> "build/html/style.css") >>= assertBool "HTML"
          doesFileExist (tmp </> "build/epub/book.epub") >>= assertBool "EPUB",
    testCase "root ADR 0423 I4: golem check reports nothing for missing fonts with fonts = \"generic\"" $
      withFontProject (Just "generic") Nothing Nothing [] $ \tmp -> do
        r <- build (defaultOptions tmp) {optTargets = Just [TargetHtml, TargetEpub], optCheckOnly = True, optProfile = Prod}
        map diagCode (brDiagnostics r) @?= [],
    testCase "root ADR 0423 I4: the diagnostics of HTML and EPUB with fonts = \"generic\" do not depend on the font files" $ do
      with' <- withFontProject (Just "generic") Nothing Nothing fakeFontFiles $ \tmp -> map diagCode . brDiagnostics <$> build (defaultOptions tmp) {optTargets = Just [TargetHtml, TargetEpub], optProfile = Prod}
      without <- withFontProject (Just "generic") Nothing Nothing [] $ \tmp -> map diagCode . brDiagnostics <$> build (defaultOptions tmp) {optTargets = Just [TargetHtml, TargetEpub], optProfile = Prod}
      with' @?= without,
    testCase "root ADR 0599 I1, I2 (root ADR 0582): generic axis CSS does not require a local face and names report their source" $
      forM_ [[], fakeFontFiles] $ \files ->
        withFontProject (Just "generic") Nothing Nothing files $ \tmp -> do
          let opts = (defaultOptions tmp) {optTargets = Just [TargetHtml, TargetEpub]}
          BS.writeFile (tmp </> "a.gm") "[font-axes axes=\"wght=610\": first [font-axes axes=\"wght=700,wdth=80\": second] third]\n"
          report <- build opts
          map diagCode (brDiagnostics report) @?= []
          let range = "font-variation-settings: &quot;wdth&quot; 80, &quot;wght&quot; 700"
          html <- TIO.readFile (tmp </> "build/html/a.html")
          xhtml <- epubText tmp "OEBPS/a.xhtml"
          forM_ [html, xhtml] $ \page -> assertBool "both properties in the inner scope" (range `T.isInfixOf` page)
          BS.writeFile (tmp </> "a.gm") "[font-axes instance=\"Bold\": second]\n"
          checked <- build opts {optCheckOnly = True}
          written <- build opts
          let errors = filter isError . brDiagnostics
          map diagCode (errors checked) @?= [DiagnosticCode "G08110"]
          errors written @?= errors checked
          doesFileExist (tmp </> "build/html/a.html") >>= assertBool "stale HTML removed" . not
          doesFileExist (tmp </> "build/epub/book.epub") >>= assertBool "stale EPUB removed" . not,
    testCase "root ADR 0599 I3, A2 (root ADR 0582): a name unresolvable in generic Web still produces a PDF" $ do
      serif <- BS.readFile "../../samples/tempest/fonts/SourceSerifVariable-Roman.ttf"
      let manifest = manifestOf "[targets.pdf]\n\n[targets.html]\nfonts = \"generic\"\n\n[targets.epub]\nfonts = \"generic\"\n"
          style = horizontalStyle <> "\n[fonts.body]\nlatin = \"fonts/serif.ttf\"\n"
      withProjectOf manifest style [("fonts/serif.ttf", serif)] $ \tmp -> do
        BS.writeFile (tmp </> "a.gm") "[font-axes instance=\"Bold\": Bold]\n"
        report <- build (defaultOptions tmp) {optTargets = Just [TargetPdf, TargetHtml, TargetEpub]}
        map diagCode (filter isError (brDiagnostics report)) @?= [DiagnosticCode "G08110"]
        assertBool "one PDF was written" (length (filter (T.isSuffixOf ".pdf" . T.pack) (brWritten report)) == 1)
        doesFileExist (tmp </> "build/html/a.html") >>= assertBool "no HTML written" . not
        doesFileExist (tmp </> "build/epub/book.epub") >>= assertBool "no EPUB written" . not,
    testCase "root ADR 0423 I4: with fonts = \"generic\", a font outside the project is still G03279" $
      withProjectOf (manifestOf "[targets.html]\nfonts = \"generic\"\n\n[targets.epub]\nfonts = \"generic\"\n") (horizontalStyle <> "\n[fonts.body]\nja = \"../fonts/a.otf\"\n") [] $ \tmp -> do
        r <- build (defaultOptions tmp) {optTargets = Just [TargetHtml, TargetEpub]}
        map diagCode (brDiagnostics r) @?= [DiagnosticCode "G03279"],
    testCase "root ADR 0423 I5: with fonts = \"embed\", each missing font entry is one G03010 (root ADR 0718)" $
      withFontProject (Just "embed") Nothing Nothing [] $ \tmp -> do
        r <- build (defaultOptions tmp) {optTargets = Just [TargetHtml, TargetEpub]}
        sort [(diagMessage d, diagSeverity d) | d <- brDiagnostics r, diagCode d == DiagnosticCode "G03010"]
          @?= [("フォントのファイルがないので、HTML と EPUB に同梱しません: fonts/" <> f, Warning) | f <- ["b.otf", "h.otf", "h.otf", "w.otf"]]
        map diagCode (brDiagnostics r) @?= replicate 4 (DiagnosticCode "G03010"),
    testCase "root ADR 0423 I6: fonts and generic-family do not change the PDF" $ do
      let pdfOf fonts generic = withProjectOf (manifestOf ("[targets.pdf]\n\n" <> targetsWith fonts)) (fontStyle generic generic) fakeFontFiles $ \tmp -> do
            r <- build (defaultOptions tmp) {optTargets = Just [TargetPdf], optFonts = fakeProvider}
            map diagCode (filter isError (brDiagnostics r)) @?= []
            files <- listDirectory (tmp </> "build/pdf")
            pdfs <- mapM (\f -> BS.readFile (tmp </> "build/pdf" </> f)) [f | f <- sort files, ".pdf" `T.isSuffixOf` T.pack f]
            pure (map withoutId pdfs)
      base <- pdfOf Nothing Nothing
      forM_ [(f, g) | f <- [Just "generic", Just "embed"], g <- [Nothing, Just "sans-serif", Just "monospace"]] $ \(f, g) -> do
        other <- pdfOf f g
        assertBool (show (f, g)) (other == base),
    testCase "root ADR 0423 I6: fonts and generic-family do not change the diagnostics of the PDF" $ do
      let codesOf' fonts generic = withProjectOf (manifestOf ("[targets.pdf]\n\n" <> targetsWith fonts)) (fontStyle generic generic) [] $ \tmp ->
            map diagCode . brDiagnostics <$> build (defaultOptions tmp) {optTargets = Just [TargetPdf], optFonts = fakeProvider}
      base <- codesOf' Nothing Nothing
      forM_ [(f, g) | f <- [Just "generic", Just "embed"], g <- [Nothing, Just "serif"]] $ \(f, g) -> do
        other <- codesOf' f g
        (f, g, other) @?= (f, g, base),
    testCase "root ADR 0423 I6: a role with generic-family and no file is still G08007 for the PDF" $
      withProjectOf (manifestOf "[targets.pdf]\n") (horizontalStyle <> "\n[fonts.body]\ngeneric-family = \"serif\"\n") [] $ \tmp -> do
        r <- build (defaultOptions tmp) {optTargets = Just [TargetPdf], optFonts = fakeProvider}
        assertBool (show (map diagCode (brDiagnostics r))) (DiagnosticCode "G08007" `elem` map diagCode (brDiagnostics r)),
    testCase "root ADR 0423: the EPUB of fonts = \"generic\" and of fonts = \"embed\" is the same bytes in another directory" $
      forM_ [Just "generic", Just "embed"] $ \f -> do
        a <- withFontProject f Nothing Nothing fakeFontFiles epubBytes
        b <- withFontProject f Nothing Nothing fakeFontFiles epubBytes
        assertBool (show f) (a == b),
    testCase "root ADR 0746 I1, I2, I3, I5, A1, A3: embed HTML and EPUB bundle one variable font, emit role and inline font-variation-settings deterministically" $ do
      serif <- BS.readFile "../../samples/tempest/fonts/SourceSerifVariable-Roman.ttf"
      let manifest = manifestOf "[targets.html]\nfonts = \"embed\"\n\n[targets.epub]\nfonts = \"embed\"\n"
          style =
            horizontalStyle
              <> "\n[fonts.body]\nlatin = \"fonts/serif.ttf\"\nlatin-license = \"fonts/OFL.txt\"\ninstance = \"Bold\"\naxes = { wght = 650 }\n"
              <> "\n[fonts.alt]\nlatin = \"fonts/serif.ttf\"\nlatin-license = \"fonts/OFL.txt\"\naxes = { wght = 500 }\n"
              <> "\n[character-styles.alt]\nfont = \"alt\"\n"
          files = [("fonts/serif.ttf", serif)]
          runOnce = withProjectOf manifest style files $ \tmp -> do
            BS.writeFile (tmp </> "a.gm") "Hello [font-axes axes=\"wght=700\": inner] back [style alt: alt].\n"
            r <- build (defaultOptions tmp) {optTargets = Just [TargetHtml, TargetEpub]}
            map diagCode (filter isError (brDiagnostics r)) @?= []
            htmlFonts <- filter (".ttf" `isSuffixOf`) <$> listDirectory (tmp </> "build/html/fonts")
            epubFonts <- filter (\p -> "OEBPS/fonts/" `isPrefixOf` p && ".ttf" `isSuffixOf` p) <$> epubEntries tmp
            length htmlFonts @?= 1
            length epubFonts @?= 1
            htmlCss <- TIO.readFile (tmp </> "build/html/style.css")
            epubCss <- epubText tmp "OEBPS/style.css"
            htmlPage <- TIO.readFile (tmp </> "build/html/a.html")
            epubPage <- epubText tmp "OEBPS/a.xhtml"
            forM_ [htmlCss, epubCss] $ \sheet -> do
              assertBool ("body has font-variation-settings 650: " <> T.unpack sheet) ("body {" `T.isInfixOf` sheet && "font-variation-settings:" `T.isInfixOf` sheet && "\"wght\" 650" `T.isInfixOf` sheet)
              assertBool ("alt role has font-variation-settings 500: " <> T.unpack sheet) ("font-variation-settings:" `T.isInfixOf` sheet && "\"wght\" 500" `T.isInfixOf` sheet)
            forM_ [htmlPage, epubPage] $ \page -> do
              assertBool ("inline inner 700: " <> T.unpack page) ("font-variation-settings:" `T.isInfixOf` page && "&quot;wght&quot; 700" `T.isInfixOf` page)
              assertBool ("outer 650: " <> T.unpack page) ("font-variation-settings:" `T.isInfixOf` page && "&quot;wght&quot; 650" `T.isInfixOf` page)
            epub <- BS.readFile (tmp </> "build/epub/book.epub")
            pure (htmlCss, epubCss, epub)
      a <- runOnce
      b <- runOnce
      a @?= b,
    testCase "root ADR 0746 I4: embed HTML and EPUB standalone builds report G08110, G08111, G08112 even for an unused role and stop output" $ do
      serif <- BS.readFile "../../samples/tempest/fonts/SourceSerifVariable-Roman.ttf"
      let manifest = manifestOf "[targets.html]\nfonts = \"embed\"\n\n[targets.epub]\nfonts = \"embed\"\n"
          style =
            horizontalStyle
              <> "\n[fonts.body]\nlatin = \"fonts/serif.ttf\"\nlatin-license = \"fonts/OFL.txt\"\n"
              <> "\n[fonts.unused]\nlatin = \"fonts/serif.ttf\"\nlatin-license = \"fonts/OFL.txt\"\ninstance = \"Heavy\"\naxes = { wdth = 90, wght = 1000 }\n"
      withProjectOf manifest style [("fonts/serif.ttf", serif)] $ \tmp -> do
        BS.writeFile (tmp </> "a.gm") "Plain text.\n"
        r <- build (defaultOptions tmp) {optTargets = Just [TargetHtml, TargetEpub]}
        sort (map diagCode (filter isError (brDiagnostics r))) @?= map DiagnosticCode ["G08110", "G08111", "G08112"]
        doesFileExist (tmp </> "build/html/a.html") >>= assertBool "no HTML" . not
        doesFileExist (tmp </> "build/epub/book.epub") >>= assertBool "no EPUB" . not
  ]
    <> familyTests
    <> approvalTests
    <> embeddingTests

approvalTests :: [TestTree]
approvalTests =
  [ testCase "root ADR 0594 I5: a build with approved fonts stops at a bitmap emoji (G08132)" $ do
      noto <- BS.readFile "../../samples/kanikosen/fonts/NotoSerifJP-Regular.otf"
      emoji <- BS.readFile "test/fixtures/colour-fonts/NotoColorEmoji-subset.ttf"
      let style = horizontalStyle <> "\n[fonts.body]\nja = 'fonts/body.otf'\nunicode-fonts = [{match = ['emoji'], font = 'fonts/emoji.ttf'}]\n"
      withProjectOf (manifestOf "[targets.pdf]\n") style [("fonts/body.otf", noto), ("fonts/emoji.ttf", emoji)] $ \tmp -> do
        BS.writeFile (tmp </> "a.gm") (TE.encodeUtf8 "本文\x1F600\n")
        withSystemTempDirectory "golem-font-stage" $ \stage -> do
          (r, _) <- buildWithFontApproval stage (\_ _ -> pure True) (defaultOptions tmp) {optTargets = Just [TargetPdf]}
          map diagCode (filter isError (brDiagnostics r)) @?= [DiagnosticCode "G08132"],
    testCase "root ADR 0596 I5: a build with approved fonts stops at a colour glyph drawn as an image (G08132), not at one in vectors" $ do
      noto <- BS.readFile "../../samples/kanikosen/fonts/NotoSerifJP-Regular.otf"
      colour <- BS.readFile "test/fixtures/colour-fonts/test_glyphs-glyf_colr_1.ttf"
      let style = horizontalStyle <> "\n[fonts.body]\nja = 'fonts/body.otf'\nunicode-fonts = [{match = ['U+F0000..U+F1FFF'], font = 'fonts/colour.ttf'}]\n"
      forM_ [("\xF0E00", []), ("\xF0200", [DiagnosticCode "G08132"])] $ \(glyph, expected) ->
        withProjectOf (manifestOf "[targets.pdf]\n") style [("fonts/body.otf", noto), ("fonts/colour.ttf", colour)] $ \tmp -> do
          BS.writeFile (tmp </> "a.gm") (TE.encodeUtf8 ("本文" <> glyph <> "\n"))
          withSystemTempDirectory "golem-font-stage" $ \stage -> do
            (r, _) <- buildWithFontApproval stage (\_ _ -> pure True) (defaultOptions tmp) {optTargets = Just [TargetPdf]}
            map diagCode (filter isError (brDiagnostics r)) @?= expected,
    testCase "root ADR 0591 I1: generic outputs send an empty plan" $
      withFontProject (Just "generic") Nothing Nothing fakeFontFiles $ \tmp ->
        withSystemTempDirectory "golem-font-stage" $ \stage -> do
          let verify targets fonts = do
                targets @?= [TargetHtml, TargetEpub]
                fonts @?= []
                pure True
          (r, _) <- buildWithFontApproval stage verify (defaultOptions tmp) {optTargets = Just [TargetHtml, TargetEpub]}
          filter isError (brDiagnostics r) @?= []
          assertNoFonts stage,
    testCase "root ADR 0591 I1, I3: whole-file Web bundling names every collection face"
      $ withProjectOf
        (manifestOf (targetsWith (Just "embed")))
        (horizontalStyle <> "\n[fonts.body]\nlatin = \"fonts/collection.ttc\"\nlatin-license = \"fonts/OFL.txt\"\n")
        [("fonts/collection.ttc", collectionHeader)]
      $ \tmp ->
        withSystemTempDirectory "golem-font-stage" $ \stage -> do
          BS.writeFile (tmp </> "a.gm") "Hello fonts.\n"
          let verify _ fonts = do
                let identities = [(pfTarget f, pfPath f, pfFace f) | f <- fonts]
                identities @?= [(target, "fonts/collection.ttc", face) | target <- ["epub", "html"], face <- [0, 1]]
                length (nub (map pfSha256 fonts)) @?= 1
                pure True
          (r, _) <- buildWithFontApproval stage verify (defaultOptions tmp) {optTargets = Just [TargetHtml, TargetEpub]}
          filter isError (brDiagnostics r) @?= []
          BS.readFile (stage </> "build/html/fonts/collection.ttc") >>= (@?= collectionHeader),
    testCase "root ADR 0591 I1, I3: the PDF plan distinguishes a subset from a whole program" $
      forM_ [False, True] $ \whole ->
        withProjectOf (manifestOf "[targets.pdf]\n") (horizontalStyle <> fakeBody) fakeFontFiles $ \tmp ->
          withSystemTempDirectory "golem-font-stage" $ \stage -> do
            let provider = FontProvider $ \files _ _ _ -> do
                  input <- filesRead files "fonts/b.otf"
                  let embed ix vertical glyphs = do
                        result <- lfEmbed fakeFonts ix vertical glyphs
                        pure $
                          if whole
                            then fmap (\(f, _) -> (f {PDF.fontProgram = PDF.TrueTypeProgram input}, True)) result
                            else result
                  pure (Right fakeFonts {lfEmbed = embed})
                expected = if whole then "pdf-whole" else "pdf-subset"
                verify _ fonts = do
                  nub [(pfTarget f, pfPath f, pfFace f, pfUse f) | f <- fonts] @?= [("pdf", "fonts/b.otf", 0, expected)]
                  pure True
                opts = (defaultOptions tmp) {optTargets = Just [TargetPdf], optFonts = provider}
            (r, _) <- buildWithFontApproval stage verify opts
            filter isError (brDiagnostics r) @?= [],
    testCase "root ADR 0591 I3, I4, root ADR 0600 I2: a font or license changed after approval is not published, with G08126 only" $
      forM_ ["fonts/b.otf", "fonts/OFL.txt"] $ \path ->
        withFontProject (Just "embed") Nothing Nothing fakeFontFiles $ \tmp ->
          withSystemTempDirectory "golem-font-stage" $ \stage -> do
            accepted <- newIORef False
            let opts = (defaultOptions tmp) {optTargets = Just [TargetHtml]}
                disk = optFiles opts
                readThenReplace file = do
                  before <- filesRead disk file
                  replace <- readIORef accepted
                  when (replace && file == path) $ do
                    BS.writeFile (tmp </> file) "new bytes"
                    writeIORef accepted False
                  pure before
                approve _ _ = writeIORef accepted True >> pure True
            (r, _) <- buildWithFontApproval stage approve opts {optFiles = disk {filesRead = readThenReplace}}
            map diagCode (filter isError (brDiagnostics r)) @?= [DiagnosticCode "G08126"]
            filter ((== DiagnosticCode "G08128") . diagCode) (brDiagnostics r) @?= []
            brWritten r @?= []
            listDirectory stage >>= (@?= [])
  ]
  where
    -- The Web writer copies the collection as a whole. This minimal collection
    -- directory is enough for that test and needs no shaping backend.
    collectionHeader = "ttcf" <> BS.pack [0, 1, 0, 0, 0, 0, 0, 2, 0, 0, 0, 20, 0, 0, 0, 24, 0, 0, 0, 0]

embeddingTests :: [TestTree]
embeddingTests =
  [ testCase "root ADR 0591 I1, A1: the approved plan names each target's actual fallback" $
      withEmbeddingProject rules $ \tmp ->
        withSystemTempDirectory "golem-font-stage" $ \stage -> do
          let verify _ fonts = do
                sort (nub [(pfTarget f, pfPath f, pfUse f) | f <- fonts])
                  @?= [("epub", "fonts/ebook.otf", "epub-bundle"), ("html", "fonts/web.otf", "html-bundle"), ("pdf", "fonts/print.ttf", "pdf-subset")]
                pure True
          (r, _) <- buildWithFontApproval stage verify (defaultOptions tmp) {optTargets = Just [TargetPdf, TargetHtml, TargetEpub]}
          filter isError (brDiagnostics r) @?= [],
    testCase "root ADR 0587 I1, I3, A1: PDF retains its face and each Web target embeds the permitted face" $
      withEmbeddingProject rules $ \tmp -> do
        r <- build (defaultOptions tmp) {optTargets = Just [TargetPdf, TargetHtml, TargetEpub]}
        map diagCode (filter isError (brDiagnostics r)) @?= []
        case filter (T.isSuffixOf ".pdf" . T.pack) (brWritten r) of
          [pdf] -> do
            bytes <- BS.readFile pdf
            assertBool "PDF includes the print face" ("SourceSerif" `BS.isInfixOf` bytes)
            assertBool "PDF excludes the Web face" (not ("SourceSansPro" `BS.isInfixOf` bytes))
          files -> assertFailure (show files)
        css <- TIO.readFile (tmp </> "build/html/style.css")
        assertBool "HTML selects the Web face" ("fonts/web.otf" `T.isInfixOf` css)
        assertBool "HTML does not reference the print face" (not ("fonts/print.ttf" `T.isInfixOf` css))
        doesFileExist (tmp </> "build/html/fonts/web.otf") >>= assertBool "HTML contains its face"
        doesFileExist (tmp </> "build/html/fonts/print.ttf") >>= assertBool "HTML excludes the print face" . not
        entries <- epubEntries tmp
        assertBool (show entries) ("OEBPS/fonts/ebook.otf" `elem` entries && "OEBPS/fonts/print.ttf" `notElem` entries && "OEBPS/fonts/web.otf" `notElem` entries),
    testCase "root ADR 0587 I2, A2: the innermost HTML fallback does not change the EPUB face" $
      withEmbeddingProject rules $ \tmp -> do
        BS.writeFile (tmp </> "a.gm") "before [font-fallback html=:alternate : outer [font-fallback html=:web : inner] outer] after\n"
        r <- build (defaultOptions tmp) {optTargets = Just [TargetHtml, TargetEpub]}
        map diagCode (filter isError (brDiagnostics r)) @?= []
        html <- TIO.readFile (tmp </> "build/html/a.html")
        assertBool ("expected alternate face in outer scope: " <> T.unpack html) ("golem-alternate-latin" `T.isInfixOf` html)
        entries <- epubEntries tmp
        assertBool (show entries) ("OEBPS/fonts/ebook.otf" `elem` entries && "OEBPS/fonts/alternate.otf" `notElem` entries),
    testCase "root ADR 0587 I1, I4, A3: denial and missing license also fail check in dev and prod" $
      forM_ [Dev, Prod] $ \profile ->
        forM_ [noFallback, noLicense] $ \style ->
          withEmbeddingProject style $ \tmp -> do
            let opts = (defaultOptions tmp) {optTargets = Just [TargetPdf, TargetHtml], optProfile = profile}
            check <- build opts {optCheckOnly = True}
            r <- build opts
            let errors = filter isError . brDiagnostics
            assertBool "HTML error has target and original file" (any (\d -> all (`T.isInfixOf` diagMessage d) ["html", "print.ttf"]) (errors r))
            errors check @?= errors r
            assertBool "valid PDF produced" (any (T.isSuffixOf ".pdf" . T.pack) (brWritten r))
            doesFileExist (tmp </> "build/html/fonts/print.ttf") >>= assertBool "denied font absent" . not,
    testCase "root ADR 0587 I1, A3: a denied font is removed from a previous dev build" $
      withEmbeddingProject rules $ \tmp -> do
        let opts = (defaultOptions tmp) {optTargets = Just [TargetHtml, TargetEpub]}
        before <- build opts
        assertBool "initial build succeeds" (not (any isError (brDiagnostics before)))
        doesFileExist (tmp </> "build/html/fonts/web.otf") >>= assertBool "initial font installed"
        BS.writeFile (tmp </> "style.toml") (horizontalStyle <> TE.encodeUtf8 noFallback)
        checked <- build opts {optCheckOnly = True}
        assertBool "check rejects HTML" (any isError (brDiagnostics checked))
        doesFileExist (tmp </> "build/html/fonts/web.otf") >>= assertBool "check leaves build alone"
        rebuilt <- build opts
        filter isError (brDiagnostics rebuilt) @?= filter isError (brDiagnostics checked)
        doesFileExist (tmp </> "build/html/fonts/web.otf") >>= assertBool "failed build clears old font" . not
        doesFileExist (tmp </> "build/epub/book.epub") >>= assertBool "EPUB still written",
    testCase "root ADR 0587 I2, I4: an unusable scoped candidate identifies its argument" $
      withEmbeddingProject noFallback $ \tmp -> do
        BS.writeFile (tmp </> "a.gm") "[font-fallback html=:ebook : Scoped.]\n"
        checked <- build (defaultOptions tmp) {optTargets = Just [TargetHtml], optCheckOnly = True}
        let errors = filter isError (brDiagnostics checked)
        map diagCode errors @?= [DiagnosticCode "G08124"]
        assertBool "candidate and reason present" (any (T.isInfixOf "ebook" . diagMessage) errors)
        map (spanStart . diagSpan) errors @?= [20],
    testCase "root ADR 0587 I2, A2: a permitted scope can supply the face for all of the manuscript" $
      withEmbeddingProject noFallback $ \tmp -> do
        BS.writeFile (tmp </> "a.gm") "[font-fallback html=:alternate : Scoped.]\n"
        r <- build (defaultOptions tmp) {optTargets = Just [TargetHtml]}
        filter isError (brDiagnostics r) @?= []
        doesFileExist (tmp </> "build/html/fonts/alternate.otf") >>= assertBool "scoped face copied"
        doesFileExist (tmp </> "build/html/fonts/print.ttf") >>= assertBool "print face excluded" . not,
    testCase "root ADR 0587 I3: PDF uses the fallback instance instead of the original font's axes" $
      withEmbeddingProject pdfInstanceRules $ \tmp -> do
        let opts = (defaultOptions tmp) {optTargets = Just [TargetPdf]}
        checked <- build opts {optCheckOnly = True}
        filter isError (brDiagnostics checked) @?= []
        r <- build opts
        filter isError (brDiagnostics r) @?= []
        case filter (T.isSuffixOf ".pdf" . T.pack) (brWritten r) of
          [pdf] -> BS.readFile pdf >>= assertBool "PDF uses the static fallback" . BS.isInfixOf "SourceSansPro"
          files -> assertFailure (show files),
    testCase "root ADR 0587 I3: HTML and EPUB use each fallback face's own variable axes" $
      withEmbeddingProject webInstanceRules $ \tmp -> do
        variable <- BS.readFile (tmp </> "fonts/print.ttf")
        BS.writeFile (tmp </> "fonts/latin.ttf") variable
        BS.writeFile (tmp </> "fonts/ja.ttf") variable
        BS.writeFile (tmp </> "a.gm") (TE.encodeUtf8 "Latin。\n")
        r <- build (defaultOptions tmp) {optTargets = Just [TargetHtml, TargetEpub]}
        filter isError (brDiagnostics r) @?= []
        html <- TIO.readFile (tmp </> "build/html/a.html")
        xhtml <- epubText tmp "OEBPS/a.xhtml"
        forM_ [html, xhtml] $ \page -> do
          assertBool "Japanese uses its configured weight" ("&quot;wght&quot; 580" `T.isInfixOf` page)
          assertBool "Latin uses its configured weight" ("&quot;wght&quot; 720" `T.isInfixOf` page),
    testCase "root ADR 0587 I1: aliases cannot declare different permissions and fallbacks cannot cycle" $
      forM_ [rules <> "\n[fonts.alias]\nlatin = \"fonts/print.ttf\"\n[fonts.alias.latin-embedding]\nallow = [\"html\"]\n", rules <> "\n[fonts.web.latin-embedding.fallback]\nhtml = [\"body\"]\n"] $ \style ->
        withEmbeddingProject style $ \tmp -> do
          r <- build (defaultOptions tmp) {optTargets = Just [TargetHtml], optCheckOnly = True}
          assertBool "configuration error" (any isError (brDiagnostics r))
  ]
  where
    noFallback = T.replace "html = [\"web\"]\n" "" rules
    noLicense = T.replace "latin-license = \"fonts/OFL.txt\"\n[fonts.web.latin-embedding]" "[fonts.web.latin-embedding]" rules
    rules =
      "\n[fonts.body]\nlatin = \"fonts/print.ttf\"\n[fonts.body.latin-embedding]\nallow = [\"pdf\"]\n[fonts.body.latin-embedding.fallback]\nhtml = [\"web\"]\nepub = [\"ebook\"]\n"
        <> T.concat
          [ "\n[fonts." <> name <> "]\nlatin = \"fonts/" <> name <> ".otf\"\nlatin-license = \"fonts/OFL.txt\"\n[fonts." <> name <> ".latin-embedding]\nallow = [\"" <> target <> "\"]\n"
          | (name, target) <- [("web", "html"), ("alternate", "html"), ("ebook", "epub")]
          ]
    pdfInstanceRules =
      "\n[fonts.body]\nlatin = \"fonts/print.ttf\"\ninstance = \"Bold\"\n[fonts.body.latin-embedding]\nallow = []\n[fonts.body.latin-embedding.fallback]\npdf = [\"web\"]\n"
        <> "\n[fonts.web]\nlatin = \"fonts/web.otf\"\n[fonts.web.latin-embedding]\nallow = [\"pdf\"]\n"
    webInstanceRules =
      "\n[fonts.body]\nja = \"fonts/print.ttf\"\nlatin = \"fonts/print.ttf\"\ninstance = \"Bold\"\n"
        <> T.concat
          [ "\n[fonts.body."
              <> side
              <> "-embedding]\nallow = [\"pdf\"]\n[fonts.body."
              <> side
              <> "-embedding.fallback]\nhtml = [\""
              <> side
              <> "-face\"]\nepub = [\""
              <> side
              <> "-face\"]\n"
              <> "\n[fonts."
              <> side
              <> "-face]\n"
              <> side
              <> " = \"fonts/"
              <> side
              <> ".ttf\"\n"
              <> side
              <> "-license = \"fonts/OFL.txt\"\naxes = { wght = "
              <> weight
              <> " }\n[fonts."
              <> side
              <> "-face."
              <> side
              <> "-embedding]\nallow = [\"html\", \"epub\"]\n"
          | (side, weight) <- [("ja", "580"), ("latin", "720")]
          ]
    withEmbeddingProject style action = do
      printFont <- BS.readFile "../../samples/tempest/fonts/SourceSerifVariable-Roman.ttf"
      webFont <- BS.readFile "../golem-font/test/fonts/SourceSansPro-Regular.otf"
      let manifest = manifestOf ("[targets.pdf]\n\n" <> targetsWith (Just "embed"))
      withProjectOf manifest (horizontalStyle <> TE.encodeUtf8 style) (("fonts/print.ttf", printFont) : [("fonts" </> name <> ".otf", webFont) | name <- ["web", "alternate", "ebook"]]) $ \tmp -> do
        BS.writeFile (tmp </> "a.gm") "Hello fonts.\n"
        action tmp

{- | The generic family that ends each font-family of the CSS (root ADR
0423 I2, I3): every place of the table, with each value of generic-family
on the role of the place and on body, and none.
-}
familyTests :: [TestTree]
familyTests =
  [ testCase ("root ADR 0423 " <> (if mode == "generic" then "I2" else "I3") <> ": fonts = " <> show mode <> ", body " <> show gb <> ", the other roles " <> show gr) $
      withFontProject (Just mode) gb gr fakeFontFiles $ \tmp -> do
        r <- build (defaultOptions tmp) {optTargets = Just [TargetHtml, TargetEpub]}
        map diagCode (brDiagnostics r) @?= []
        forM_ ["build/html/style.css", "epub"] $ \which -> do
          css <- if which == "epub" then epubText tmp "OEBPS/style.css" else TIO.readFile (tmp </> which)
          let decls = fontFamilies css
          -- every place of the table is written
          sort [s | (s, _) <- decls, s `elem` map fst (expected gb gr)] @?= sort (map fst (expected gb gr))
          forM_ decls $ \(sel, stack) -> case lookup sel (expected gb gr) of
            _ | stack == ["inherit"] -> pure ()
            Nothing -> assertFailure ("a font-family of no place of the table: " <> T.unpack sel <> " " <> show stack)
            Just g
              | mode == "generic" -> (which, sel, stack) @?= (which, sel, [g])
              | otherwise -> (which, sel, last stack) @?= (which, sel, g)
  | mode <- ["generic", "embed"],
    gb <- values,
    gr <- values
  ]
  where
    values = [Nothing, Just "serif", Just "sans-serif", Just "monospace"]
    expected gb gr =
      [ ("body", fromMaybe "serif" gb),
        ("p.ps-note", fromMaybe "serif" gr),
        ("pre, code", fromMaybe "monospace" gr),
        (".cs-kbd", fromMaybe "monospace" gr),
        (".cs-em2", fromMaybe "serif" (gr <|> gb))
      ]

{- | The font-family declarations of a style sheet, by the selector of their
rule: the families in order, without quotes; @font-face left out.
-}
fontFamilies :: Text -> [(Text, [Text])]
fontFamilies css =
  [ (T.strip sel, map (T.strip . T.filter (/= '"')) (T.splitOn "," value))
  | line <- T.lines css,
    not ("@font-face" `T.isPrefixOf` line),
    let (sel, body) = T.breakOn " {" line,
    (_, rest) <- T.breakOnAll "font-family: " body,
    let value = T.takeWhile (/= ';') (T.drop (T.length "font-family: ") rest)
  ]

-- | The style.toml of the four roles and the styles of each place; the generic-family of body and of the other roles.
fontStyle :: Maybe Text -> Maybe Text -> BS.ByteString
fontStyle gb gr =
  horizontalStyle
    <> TE.encodeUtf8
      ( T.concat
          -- each font with its license document, which HTML and EPUB copy with it when they embed it (root ADR 0433)
          [ "\n[fonts." <> role <> "]\n" <> key <> " = \"fonts/" <> file <> "\"\n" <> key <> "-license = \"fonts/OFL.txt\"\n" <> maybe "" (\g -> "generic-family = \"" <> g <> "\"\n") gen
          | (role, key, file, gen) <- [("body", "ja", "b.otf", gb), ("sans", "ja", "w.otf", gr), ("code", "latin", "h.otf", gr), ("mono", "latin", "h.otf", gr)]
          ]
          <> "\n[paragraph-styles.note]\nfont = \"sans\"\n\n[paragraph-styles.code]\nfont = \"code\"\n\n[character-styles.kbd]\nbased-on = \"code\"\nfont = \"mono\"\n\n[character-styles.em2]\nfont = \"sans\"\n"
      )

-- | [targets.html] and [targets.epub] with fonts, or without it.
targetsWith :: Maybe Text -> Text
targetsWith fonts = T.concat ["[targets." <> t <> "]\n" <> maybe "" (\f -> "fonts = \"" <> f <> "\"\n") fonts <> "\n" | t <- ["html", "epub"]]

-- | The manifest of the one-chapter project with these targets.
manifestOf :: Text -> BS.ByteString
manifestOf targets = TE.encodeUtf8 (manifestToml testManifest {tmTargets = []} <> "\n" <> targets)

-- | A project of the four roles, with fonts in both web targets.
withFontProject :: Maybe Text -> Maybe Text -> Maybe Text -> [(FilePath, BS.ByteString)] -> (FilePath -> IO a) -> IO a
withFontProject fonts = withFontProject' (targetsWith fonts)

withFontProject' :: Text -> Maybe Text -> Maybe Text -> [(FilePath, BS.ByteString)] -> (FilePath -> IO a) -> IO a
withFontProject' targets gb gr = withProjectOf (manifestOf targets) (fontStyle gb gr)

withProjectOf :: BS.ByteString -> BS.ByteString -> [(FilePath, BS.ByteString)] -> (FilePath -> IO a) -> IO a
withProjectOf manifest style files act = withSystemTempDirectory "golem-generic" $ \tmp -> do
  BS.writeFile (tmp </> "manifest.toml") manifest
  BS.writeFile (tmp </> "style.toml") style
  BS.writeFile (tmp </> "a.gm") (TE.encodeUtf8 "本文。\n")
  -- the license document fontStyle names (root ADR 0433)
  writeFiles tmp (("fonts/OFL.txt", "OFL") : files)
  act tmp

-- | No font file in build/html or in the EPUB, and no @font-face in their CSS.
assertNoFonts :: FilePath -> Assertion
assertNoFonts tmp = do
  doesDirectoryExist (tmp </> "build/html/fonts") >>= assertBool "no fonts in HTML" . not
  css <- TIO.readFile (tmp </> "build/html/style.css")
  assertBool "no @font-face in HTML" (not ("@font-face" `T.isInfixOf` css))
  names <- epubEntries tmp
  assertBool (show names) (not (any ("OEBPS/fonts/" `isPrefixOf`) names))
  epubCss <- epubText tmp "OEBPS/style.css"
  assertBool "no @font-face in EPUB" (not ("@font-face" `T.isInfixOf` epubCss))
  opf <- epubText tmp "OEBPS/package.opf"
  assertBool "no font in the manifest of EPUB" (not ("media-type=\"font/" `T.isInfixOf` opf))

-- | The files of the HTML and the bytes of the EPUB of a project.
webOutput :: FilePath -> IO ([(FilePath, BS.ByteString)], BS.ByteString)
webOutput tmp = do
  r <- build (defaultOptions tmp) {optTargets = Just [TargetHtml, TargetEpub]}
  map diagCode (brDiagnostics r) @?= []
  html <- listDirectory (tmp </> "build/html")
  files <- mapM (\f -> (f,) <$> BS.readFile (tmp </> "build/html" </> f)) (sort [f | f <- html, f /= "fonts", f /= "images"])
  (files,) <$> BS.readFile (tmp </> "build/epub/book.epub")

epubBytes :: FilePath -> IO BS.ByteString
epubBytes tmp = do
  r <- build (defaultOptions tmp) {optTargets = Just [TargetEpub]}
  map diagCode (brDiagnostics r) @?= []
  BS.readFile (tmp </> "build/epub/book.epub")

epubEntries :: FilePath -> IO [FilePath]
epubEntries tmp = map eRelativePath . zEntries . toArchive . BL.fromStrict <$> BS.readFile (tmp </> "build/epub/book.epub")

epubText :: FilePath -> FilePath -> IO Text
epubText tmp path = do
  archive <- toArchive . BL.fromStrict <$> BS.readFile (tmp </> "build/epub/book.epub")
  maybe (assertFailure ("no " <> path)) (pure . TE.decodeUtf8 . BL.toStrict . fromEntry) (findEntryByPath path archive)

-- | The PDF without its ID, which hashes the inputs, manifest.toml and style.toml among them.
withoutId :: BS.ByteString -> BS.ByteString
withoutId b = let (before, rest) = BS.breakSubstring "/ID [" b in before <> BS.drop 1 (BS.dropWhile (/= 93) rest)
