{-# LANGUAGE CPP #-}

module PdfSpec (qpdfInstalled, extractedText, toUnicodeEntries, fontResources, pdfPipelineTests, marksTests, hiddenFolioTests, variationTests, characterFeatureTests, turnedTests, kentenTests, rubyTests, codeTests, inlineCodeBackgroundTests, codeBlockRubyTests, ligatureTests, combiningTests) where

import Control.Monad (forM_, replicateM)
import Data.ByteString qualified as BS
import Data.ByteString.Char8 qualified as BC
import Data.Either (isRight)
import Data.IORef (newIORef, readIORef, writeIORef)
import Data.IntSet qualified as IntSet
import Data.List (group, isPrefixOf, isSuffixOf, nub, sort, sortOn, zip4)
import Data.Map.Strict qualified as Map
import Data.Maybe (isJust, isNothing)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Data.Text.IO qualified as TIO
import Data.Word (Word8)
import Golem.Doc.IR (defaultRubyOptions)
import Golem.Driver
import Golem.Font (GlyphOutline (..), NonOutlineGlyph (..), OutlineSegment (..))
#ifdef GOLEM_PLUGINS
import Golem.Driver.New (Language (..), createProject, templateFilesFor)
#endif
import Golem.Layout.Japanese (BoxKind (..))
import Golem.Layout.KnuthPlass (AdjustOrder (..), BoxContent (..), Hyphen (..), Item (..), Line (..), noLeaf, placeLine)
import Golem.Layout.Look (KentenShape (..), Kerning (..), Look (..), noBoxSource, plainLook, readingLook)
import Golem.Layout.Paginate (PageOutAt (..), Slotted (..))
import Golem.Layout.Ruby (RubyAlign (..), RubyKind (..), RubyPlacement (..), RubyStyle (..), placeRuby)
import Golem.LayoutSpec (PageGeometry (..), Rect (..), baselineRatio, columnsFor, pageGeometry, typeAreaFor)
import Golem.Length (Sp (..))
import Golem.Pdf (spToPt)
import Golem.Pdf qualified as P
import Golem.Pdf.Sha256 (sha256)
import Golem.Project (Manifest (..), Project (..), ProjectFailure (..))
import Golem.Project.Files (diskFiles)
import Golem.Project.Style.Checks (parseStyle)
import Golem.Project.Style.Types (dimToSp, parseDim)
import Golem.Syntax
import Golem.TestSupport.CffRos (withRos)
import Golem.TestSupport.ExternalTool (needsTool)
import Golem.Typeset (ClusterPart (..), CodeInfo (..), GlyphFrame (..), PartLine (..), PdfInput (..), PdfLayout (..), SetLine (..), Shaped (..), Shaping (..), hiddenFolios, layoutPdf, offsetOrigin, shapingOf)
import Golem.Typeset.FontProvider (actualTextOf, cffFontProgram, golemFontProvider, toUnicodeOf)
import Golem.Typeset.Overhang (kentenOverhang, lineOverhang, reachesBackground, rubyOverhang)
import Numeric (readHex, showHex)
import Support
import System.Directory (copyFile, createDirectoryIfMissing, doesDirectoryExist, doesFileExist, findExecutable, listDirectory)
import System.FilePath (takeFileName, (</>))
import System.IO.Temp (withSystemTempDirectory)
import Test.Tasty
import Test.Tasty.HUnit

printPlate :: T.Text -> T.Text -> BS.ByteString
printPlate name role =
  TE.encodeUtf8 ("\n[[plate]]\nname = \"" <> name <> "\"\nrole = \"" <> role <> "\"\ncmyk = [0, 50000, 20000, 0]\n")

hexByte :: Word8 -> BS.ByteString
hexByte b = BC.pack (if b < 16 then '0' : value else value)
  where
    value = showHex b ""

pdfPipelineTests :: TestTree
pdfPipelineTests =
  testGroup
    "PDF pipeline (ADR 0002)"
    [ testCase "root ADR 0660 I1: root_adr0660_i1_book_names and root_adr0660_i1_order" $
        withSystemTempDirectory "golem-driver-plates" $ \tmp -> do
          let declarations = [printPlate "DIC 1" "spot", printPlate "PANTONE 185 C" "spot", printPlate "PANTONE 185 U" "spot", printPlate "PANTONE 185 c" "spot", printPlate "OP varnish" "op-varnish", printPlate "疑似エンボス" "pseudo-emboss"]
              mixed = "[color.swatches.mixture]\nplates = {\"PANTONE 185 C\" = 20000, \"DIC 1\" = 65535}\n"
              finish = "[color.swatches.finish]\nplates = {\"OP varnish\" = 32768, \"疑似エンボス\" = 65535}\noverprint-stroke = false\noverprint-fill = true\noverprint-mode = 1\n"
              artwork = "[color mixture: Spot colors] [color finish: Varnish and emboss]\n"
              style ds = horizontalStyle <> BS.concat ds <> mixed <> TE.encodeUtf8 finish
              opts = (defaultOptions tmp) {optTargets = Just [TargetPdf, TargetPdfScreen], optFonts = fakeProvider}
              run ds = do
                writeProject tmp miniManifest (style ds) artwork []
                result <- build opts
                assertEqual "no errors" [] (filter isError (brDiagnostics result))
                assertEqual "screen shows the alternate colors" 1 (length (diagnosticsOf "G07168" (brDiagnostics result)))
                buildFiles (tmp </> "build")
          a <- run declarations
          b <- run (reverse declarations)
          a @?= b
          let prints = [pdf | (path, pdf) <- Map.toList a, "pdf/" `isPrefixOf` path, ".pdf" `isSuffixOf` path]
              screens = [pdf | (path, pdf) <- Map.toList a, "pdf-screen/" `isPrefixOf` path, ".pdf" `isSuffixOf` path]
              digest pdf = BS.concat (map hexByte (BS.unpack (sha256 pdf)))
              byteNames = ["/DIC#201", "/PANTONE#20185#20C", "/PANTONE#20185#20U", "/PANTONE#20185#20c", "/OP#20varnish", "/#E7#96#91#E4#BC#BC#E3#82#A8#E3#83#B3#E3#83#9C#E3#82#B9"]
          case (prints, screens, Map.lookup ("pdf" </> "plates.json") a) of
            ([printPdf], [screenPdf], Just json) -> do
              mapM_ (\name -> assertBool (BC.unpack name) (name `BS.isInfixOf` printPdf)) byteNames
              mapM_
                (\name -> assertBool (BC.unpack name) (name `BS.isInfixOf` printPdf))
                ["/Separation", "/DeviceN", "/Colorants", "/FunctionType 4", "/OP false /OPM 1 /Type /ExtGState /op true"]
              assertBool "SHA-256" (digest printPdf `BS.isInfixOf` json)
              assertBool "canonical JSON fields" ("{\"version\":1,\"pdfSha256\":" `BS.isPrefixOf` json && BS.last json == 125)
              assertBool "Screen has no colorants" (not ("/Separation" `BS.isInfixOf` screenPdf))
              assertBool "Screen has no sidecar" (Map.notMember ("pdf-screen" </> "plates.json") a)
            _ -> assertFailure ("unexpected files: " <> show (Map.keys a)),
      testCase "root ADR 0660 I2: root_adr0660_i2_missing" $
        withSystemTempDirectory "golem-driver-plates" $ \tmp -> do
          let style = horizontalStyle <> "[color.swatches.foil]\nplates = {\"Unknown foil\" = 65535}\noverprint-stroke = false\noverprint-fill = false\n"
          writeProject tmp miniManifest style "[color foil: no foil declared]\n" []
          result <- build (defaultOptions tmp) {optTargets = Just [TargetPdf], optFonts = fakeProvider}
          assertBool "diagnostic for undeclared plate" (any (T.isInfixOf "Unknown foil" . diagMessage) (filter isError (brDiagnostics result)))
          brWritten result @?= []
          assertBool "no print output" . not =<< doesDirectoryExist (tmp </> "build" </> "pdf"),
      testCase "a missing body font is reported before the fonts are loaded (root ADR 0503 I4)" $ withSystemTempDirectory "golem-driver" $ \tmp -> do
        copyTree fixture tmp
        BS.writeFile (tmp </> "style.toml") pdfStyle
        let opts = (defaultOptions tmp) {optTargets = Just [TargetPdf]}
            bodyError = (DiagnosticCode "G08007", Error, "style.toml に本文のフォントがありません。[fonts.body] を書いてください")
            codeNotice = (DiagnosticCode "G08008", Notice, "コードの書体の役割 code がないので、本文の書体で組みます")
            findings = map (\d -> (diagCode d, diagSeverity d, diagMessage d)) . brDiagnostics
        r <- build opts
        findings r @?= [bodyError, codeNotice]
        -- The body error prevents loading fonts. The code notice is independent
        -- and already known from the sample's written code (root ADR 0546 I1).
        called <- newIORef False
        let marking = FontProvider $ \_ _ _ _ -> writeIORef called True >> pure (Left [])
        r' <- build opts {optFonts = marking}
        findings r' @?= [bodyError, codeNotice]
        readIORef called >>= assertBool "the FontProvider is not called" . not
        writeFiles tmp [("manifest.toml", miniManifest), ("a.gm", "Plain text.\n")]
        plain <- build opts {optFonts = marking}
        findings plain @?= [bodyError]
        readIORef called >>= assertBool "the FontProvider is not called without code either" . not,
      testCase "G08100: the characters the font has not, warnings in dev, and the PDF is written (docs/adr 0081)" $
        withMissingGlyphs subsetJa $ \tmp -> do
          r <- build (defaultOptions tmp) {optTargets = Just [TargetPdf]}
          assertEqual "no errors" [] (map diagCode (filter isError (brDiagnostics r)))
          let g = g08100 r
          -- the bullet • of the two items is not in the subset either (golem-driver ADR 0044)
          map (\(sev, _, _, _) -> sev) g @?= replicate 8 Warning
          sort [cp | (_, cp, _, _) <- g] @?= ["U+2022", "U+2026", "U+4E00", "U+4E09", "U+4E8C", "U+4FA1", "U+9014", "U+91CD"]
          sum [n | (_, _, n, _) <- g] @?= 105
          sort [at | (_, _, _, at) <- g] @?= sort (replicate 4 ("front.gm", 5) <> [("chapters/01.gm", 6), ("chapters/01.gm", 10), ("chapters/01.gm", 15), ("chapters/02.gm", 6)])
          -- the PDF and where its pages start (docs/adr ADR 0195)
          map takeFileName (brWritten r) @?= ["urn-uuid-11111111-2222-4333-8444-555555555555.pdf", "pages.json"],
      testCase "G08100 in prod: errors, no PDF, and HTML is still written (docs/adr 0081)" $
        withMissingGlyphs subsetJa $ \tmp -> do
          -- the PDF of a dev build before does not stay
          _ <- build (defaultOptions tmp) {optTargets = Just [TargetPdf]}
          r <- build (defaultOptions tmp) {optTargets = Just [TargetPdf, TargetHtml], optProfile = Prod}
          map (\(sev, _, _, _) -> sev) (g08100 r) @?= replicate 8 Error
          pdfDir <- doesDirectoryExist (tmp </> "build/pdf")
          assertBool "no build/pdf" (not pdfDir)
          html <- doesFileExist (tmp </> "build/html/index.html")
          assertBool "HTML written" html,
      testCase "G08100: the same diagnostics whether laid out in parallel or not (docs/adr 0081)" $
        withMissingGlyphs subsetJa $ \tmp -> do
          a <- build (defaultOptions tmp) {optTargets = Just [TargetPdf], optParallel = True}
          b <- build (defaultOptions tmp) {optTargets = Just [TargetPdf], optParallel = False}
          brDiagnostics a @?= brDiagnostics b,
      testCase "G08100: not for HTML, EPUB nor plain text (docs/adr 0081)" $
        withMissingGlyphs subsetJa $ \tmp -> do
          r <- build (defaultOptions tmp) {optTargets = Just [TargetHtml, TargetEpub, TargetText]}
          g08100 r @?= [],
      testCase "G08100: none with Noto Serif JP (docs/adr 0081)" $
        withMissingGlyphs "../../samples/kanikosen/fonts/NotoSerifJP-Regular.otf" $ \tmp -> do
          r <- build (defaultOptions tmp) {optTargets = Just [TargetPdf]}
          g08100 r @?= [],
      testCase "root ADR 0549 A1: both PDF targets retain the chosen face and text in prose and code" $ do
        noto <- notoBytes
        (latin, _) <- realLatinFonts
        punctuation <- BS.readFile "test/fixtures/unicode-fonts/NotoSansJP-subset.otf"
        emoji <- BS.readFile "test/fixtures/unicode-fonts/NotoEmoji-subset.ttf"
        let fontStyle =
              "\n[fonts.body]\nja = 'fonts/body.otf'\n"
                <> "unicode-fonts = [{match = ['emoji'], font = 'fonts/emoji.ttf'},"
                <> " {match = ['gc=P'], font = 'fonts/punctuation.otf'},"
                <> " {match = ['gc=Nd', 'char=A'], font = 'fonts/latin.otf'}]\n"
            files = [("fonts/body.otf", noto), ("fonts/punctuation.otf", punctuation), ("fonts/latin.otf", latin), ("fonts/emoji.ttf", emoji)]
            cases =
              [("NotoSerifJP", "海"), ("NotoSansJP", "、"), ("SourceSansPro", "A"), ("SourceSansPro", "1")]
                <> [("NotoEmoji", t) | t <- ["😀", "1️⃣", "❤️", "🇯🇵", "👩\x200d\&👩\x200d\&👧\x200d\&👦", "👍🏽"]]
        forM_ [horizontalStyle, pdfStyle] $ \style ->
          withSystemTempDirectory "golem-font-composition" $ \tmp -> do
            let source = "海、A1😀1️⃣❤️🇯🇵👩\x200d\&👩\x200d\&👧\x200d\&👦\n\n```\n👍🏽\n```\n"
            writeProject tmp (miniManifest <> "\n[targets.pdf-screen]\n") (style <> fontStyle) source files
            r <- build (defaultOptions tmp) {optTargets = Just [TargetPdf, TargetPdfScreen], optProfile = Prod}
            assertEqual "no errors" [] (filter isError (brDiagnostics r))
            let paths = filter (".pdf" `isSuffixOf`) (brWritten r)
            length paths @?= 2
            forM_ paths $ \path -> do
              pdf <- BS.readFile path
              resources <- fontResources pdf
              forM_ cases $ \(name, cluster) ->
                assertBool
                  (show (path, name, cluster))
                  (any (\(_, dict, cmap) -> name `BS.isInfixOf` dict && cluster `elem` Map.elems (toUnicodeEntries [cmap])) resources),
      testCase "root ADR 0550 I2: changing the display name leaves the selected PDF fonts and glyphs identical" $ do
        noto <- notoBytes
        punctuation <- BS.readFile "test/fixtures/unicode-fonts/NotoSansJP-subset.otf"
        let style name =
              horizontalStyle
                <> "\n[fonts.body]\nja = 'fonts/body.otf'\n"
                <> "\n[fonts.inherited]\n"
                <> TE.encodeUtf8 ("display-name = '" <> name <> "'\n")
                <> TE.encodeUtf8 "unicode-fonts = [{match = ['char=？'], font = 'fonts/punctuation.otf'}]\n"
                <> "\n[paragraph-styles.body]\nfont = 'inherited'\n"
            draw name = do
              pdf <- miniPdf golemFontProvider False (style name) "海？\n" [("fonts/body.otf", noto), ("fonts/punctuation.otf", punctuation)]
              fonts <- fontResources pdf
              glyphs <- drawnGlyphs . BS.concat <$> inflateAll pdf
              pure (fonts, map (\g -> (dFont g, dGlyph g)) glyphs)
        before <- draw "本文"
        afterRename <- draw "本文明朝と約物"
        assertBool "draws two glyphs using two fonts" (length (snd before) == 2 && length (fst before) == 2)
        afterRename @?= before,
      testCase "root ADR 0549 I1, I2: a literal fullwidth question mark does not affect its ASCII counterpart" $ do
        noto <- notoBytes
        punctuation <- BS.readFile "test/fixtures/unicode-fonts/NotoSansJP-subset.otf"
        let style =
              horizontalStyle
                <> "\n[fonts.body]\nja = 'fonts/body.otf'\n"
                <> TE.encodeUtf8 "unicode-fonts = [{match = ['char=？'], font = 'fonts/punctuation.otf'}]\n"
        pdf <- miniPdf golemFontProvider False style "海？浜?海？\n" [("fonts/body.otf", noto), ("fonts/punctuation.otf", punctuation)]
        content <- BS.concat <$> inflateAll pdf
        resources <- fontResources pdf
        let byResource = Map.fromList [(name, (dict, toUnicodeEntries [cmap])) | (name, dict, cmap) <- resources]
            fontAndText :: [(BS.ByteString, T.Text)]
            fontAndText =
              [ (if "NotoSansJP" `BS.isInfixOf` dict then "alternate" else "body", cluster)
              | g <- drawnGlyphs content,
                Just (dict, cmap) <- [Map.lookup (dFont g) byResource],
                Just cluster <- [Map.lookup (dGlyph g) cmap]
              ]
        fontAndText @?= [("body", "海"), ("alternate", "？"), ("body", "浜"), ("body", "?"), ("body", "海"), ("alternate", "？")],
      testCase "root ADR 0549 I3, A2: fallback draws covered text and reports one missing emoji cluster" $ do
        noto <- notoBytes
        (latin, _) <- realLatinFonts
        let style =
              horizontalStyle
                <> "\n[fonts.body]\nja = 'fonts/body.otf'\n"
                <> TE.encodeUtf8 "unicode-fonts = [{match = ['char=海', 'emoji'], font = 'fonts/latin.otf'}]\n"
        withSystemTempDirectory "golem-font-fallback" $ \tmp -> do
          writeProject tmp miniManifest style "海👩\x200d\&👩\x200d\&👧\x200d\&👦\n" [("fonts/body.otf", noto), ("fonts/latin.otf", latin)]
          let opts = (defaultOptions tmp) {optTargets = Just [TargetPdf]}
              missing r = [(sev, cp, n) | (sev, cp, n, _) <- g08100 r]
          dev <- build opts
          missing dev @?= [(Warning, "U+1F469", 1)]
          assertBool "dev writes the PDF" (any (".pdf" `isSuffixOf`) (brWritten dev))
          prod <- build opts {optProfile = Prod}
          missing prod @?= [(Error, "U+1F469", 1)]
          brWritten prod @?= []
          checked <- preflight (defaultPreflightOptions tmp)
          [ (lookup "code-point" (diagFacts d), lookup "count" (diagFacts d))
            | d <- prDiagnostics checked,
              diagCode d == DiagnosticCode "G09002"
            ]
            @?= [(Just (FactText "U+1F469"), Just (FactInt 1))],
      testCase "with real fonts: subset OpenType fonts, ToUnicode, deterministic and parallel-safe" $ do
        a <- buildRealPdf True
        b <- buildRealPdf False
        a @?= b
        -- the bare CFF, not the OpenType font: a viewer that takes the
        -- codes of a CID-keyed CFF wrapped in OpenType as glyph IDs
        -- (PDFium) draws no Japanese
        assertBool "bare CFF program" ("/Subtype /CIDFontType0C" `BS.isInfixOf` a)
        assertBool "no OpenType program" (not ("/Subtype /OpenType" `BS.isInfixOf` a))
        assertBool "vertical font" ("/Identity-V" `BS.isInfixOf` a)
        streams <- inflateAll a
        -- 「は」(U+306F) and 「じ」(U+3058) of 「はじめに」 are mapped back to text
        assertBool "ToUnicode" (any (\st -> "<306f>" `BS.isInfixOf` st && "beginbfchar" `BS.isInfixOf` st) streams)
        qpdfCheck a,
      testCase "a CFF font that is not CID-keyed is a bare CFF in CIDFontType0C too (golem-pdf ADR 0011)" $ do
        (sans, _) <- realLatinFonts
        pdf <- miniPdf golemFontProvider False (horizontalStyle <> "\n[fonts.body]\nlatin = \"fonts/sans.otf\"\n") "Text.\n" [("fonts/sans.otf", sans)]
        assertBool "CIDFontType0C" ("/Subtype /CIDFontType0C" `BS.isInfixOf` pdf)
        assertBool "no OpenType program" (not ("/Subtype /OpenType" `BS.isInfixOf` pdf))
        streams <- inflateAll pdf
        -- the CFF header: major version 1, minor 0, header size 4
        assertBool "a bare CFF program" (any (BS.isPrefixOf (BS.pack [1, 0, 4])) streams)
        assertBool "no OpenType font" (not (any (BS.isPrefixOf "OTTO") streams))
        qpdfCheck pdf,
      testCase "G08018: a CFF font program without a CFF table is not embedded as OpenType (golem-pdf ADR 0011)" $ do
        (sans, _) <- realLatinFonts
        let renamed = renameTable "CFF " "CFX " sans
            expected = diagnostic "G08018" Error (mkSpan (FileId 3) 0 0) "フォントから CFF の表を取り出せません: fonts/sans.otf"
        cffFontProgram (FileId 3) "fonts/sans.otf" (IntSet.fromList [0]) renamed @?= Left [expected]
        case cffFontProgram (FileId 3) "fonts/sans.otf" (IntSet.fromList [0]) sans of
          Right (P.CffProgram b) -> BS.take 3 b @?= BS.pack [1, 0, 4]
          other -> assertFailure (either show (const "another program") other),
      testCase "golem-pdf ADR 0020 I5: a glyph used whose seac misses a component is G08115 at the top of the file given" $ do
        (sans, _) <- realLatinFonts
        -- b (glyph 29) as a seac of the code 0, which StandardEncoding has no character for
        let broken = seacUsed (seacProgram 0 193) sans
            expected = diagnostic "G08115" Error (mkSpan (FileId 3) 0 0) "CFF の seac の部品のグリフがフォントにありません: fonts/sans.otf のグリフ 29"
        cffFontProgram (FileId 3) "fonts/sans.otf" (IntSet.fromList [0, 29]) broken @?= Left [expected]
        -- b not used: the program is written
        assertBool "b not used" (isRight (cffFontProgram (FileId 3) "fonts/sans.otf" (IntSet.fromList [0, 2]) broken)),
      testCase "an error the embedding returns stops the build at the top of style.toml, and no PDF is written (golem-pdf ADR 0011, 0013)" $ do
        (sans, _) <- realLatinFonts
        -- the embedding is replaced by one that always fails: no project font
        -- is known to reach G08018 through the real provider (golem-pdf ADR 0013)
        let failing =
              FontProvider $ \files fid style locals ->
                fmap (\lf -> lf {lfEmbed = \_ _ _ -> pure (Left [diagnostic "G08018" Error (mkSpan fid 0 0) "フォントから CFF の表を取り出せません: fonts/sans.otf"])})
                  <$> loadFonts golemFontProvider files fid style locals
        b <- buildMarksFilesWith "Text.\n" (\o -> o {optFonts = failing}) (Just sansStyle) [("fonts/sans.otf", sans)]
        map diagCode (bErrors b) @?= [DiagnosticCode "G08018"]
        map (whereIs b) (bErrors b) @?= [(Just "style.toml", 0)]
        bPdf b @?= Nothing,
      testCase "a font without outline tables cannot be loaded: G08003, not G08018 (golem-pdf ADR 0013)" $ do
        (sans, _) <- realLatinFonts
        -- neither CFF nor glyf: the real provider cannot open the font, and
        -- the build never reaches the embedding
        b <- buildMarksFilesWith "Text.\n" (\o -> o {optFonts = golemFontProvider}) (Just sansStyle) [("fonts/sans.otf", renameTable "CFF " "CFX " sans)]
        map diagCode (bErrors b) @?= [DiagnosticCode "G08003"]
        map diagMessage (bErrors b) @?= ["フォントを読み込めません: fonts/sans.otf"]
        map (whereIs b) (bErrors b) @?= [(Just "style.toml", 0)]
        bPdf b @?= Nothing,
      testCase "a broken record of the CFF table and a collection, with the real provider (golem-pdf ADR 0013)" $ do
        (sans, _) <- realLatinFonts
        let n = BS.length sans
            codes f = do
              b <- buildMarksFilesWith "Text.\n" (\o -> o {optFonts = golemFontProvider}) (Just sansStyle) [("fonts/sans.otf", f)]
              pure (map diagCode (bErrors b), isJust (bPdf b))
            unreadable = ([DiagnosticCode "G08003"], False)
        -- the offset or the length of the record of the CFF table is broken
        codes (setCffRecord 8 (n + 1000) sans) >>= (@?= unreadable)
        codes (setCffRecord 8 0 sans) >>= (@?= unreadable)
        codes (setCffRecord 12 (n * 2) sans) >>= (@?= unreadable)
        codes (setCffRecord 12 0 sans) >>= (@?= unreadable)
        -- a length cut short but within the file opens, and the embedding
        -- rejects the truncated table (Golem ADR 0357)
        codes (setCffRecord 12 4 sans) >>= (@?= ([DiagnosticCode "G08107"], False))
        -- a collection (.ttc) holding the CFF font is opened and subset: no error
        codes (asCollection sans) >>= (@?= ([], True)),
      testCase "ADR 0357 I1: a header without the required indexes is rejected" $ do
        (sans, _) <- realLatinFonts
        b <- buildMarksFilesWith "Text.\n" (\o -> o {optFonts = golemFontProvider}) (Just sansStyle) [("fonts/sans.otf", setCffRecord 12 4 sans)]
        map diagCode (bErrors b) @?= [DiagnosticCode "G08107"]
        bPdf b @?= Nothing,
      testCase "ADR 0357 I1: used local and global subroutine targets must exist" $ do
        (sans, _) <- realLatinFonts
        -- T (gid 21) has a three-byte CharString in this fixture. Keep its
        -- length and replace the operand with 1131, beyond either subr INDEX.
        BS.take 3 (BS.drop 51558 sans) @?= BS.pack [247, 55, 10]
        forM_ [10, 29] $ \call -> do
          let bad = BS.take 51558 sans <> BS.pack [250, 255, call] <> BS.drop 51561 sans
          b <- buildMarksFilesWith "Text.\n" (\o -> o {optFonts = golemFontProvider}) (Just sansStyle) [("fonts/sans.otf", bad)]
          -- FreeType cannot read T either: G08109 as well (Golem ADR 0390)
          map diagCode (bErrors b) @?= [DiagnosticCode "G08107", DiagnosticCode "G08109"]
          bPdf b @?= Nothing,
      testCase "ADR 0394 I1: G08109 of the glyphs 9 and 10 of one font come in the order of their messages, 10 first" $ do
        (sans, _) <- realLatinFonts
        -- H (gid 9) and I (gid 10) have three-byte CharStrings; both call
        -- the local subroutine 1131, past the INDEX and a number FreeType
        -- does not take (G08107 once, G08109 for each)
        map (\o -> BS.unpack (BS.take 3 (BS.drop o sans))) [51415, 51418] @?= [[247, 2, 29], [242, 29, 14]]
        let call = BS.pack [250, 255, 10]
            bad = BS.take 51415 sans <> call <> call <> BS.drop 51421 sans
        b <- buildMarksFilesWith "HI\n" (\o -> o {optFonts = golemFontProvider}) (Just sansStyle) [("fonts/sans.otf", bad)]
        [diagMessage d | d <- bErrors b, diagCode d == DiagnosticCode "G08109"]
          @?= ["フォントのグリフの寸法を読めません: fonts/sans.otf のグリフ 10", "フォントのグリフの寸法を読めません: fonts/sans.otf のグリフ 9"]
        bPdf b @?= Nothing,
      testCase "ADR 0394 I1: G08108 of the glyphs of two fonts come in the order of the font paths, not of their use" $ do
        (sans, _) <- realLatinFonts
        -- b (gid 29): 1 random 0.5 sub div drop 100 0 rmoveto 500 0 rlineto
        -- 0 500 rlineto endchar, divided by an interval holding 0 (G08108),
        -- the rest of its 56 bytes endchar
        BS.take 3 (BS.drop 51650 sans) @?= BS.pack [134, 248, 81]
        let program = [140, 12, 23, 255, 0, 0, 0x80, 0, 12, 11, 12, 12, 12, 18, 239, 139, 21, 28, 1, 0xf4, 139, 5, 139, 28, 1, 0xf4, 5, 14]
            bad = BS.take 51650 sans <> BS.pack program <> BS.replicate (56 - length program) 14 <> BS.drop 51706 sans
            -- the same bytes would be one face, and the same PostScript name
            -- a clash: the second font is named Second Sans Pro, SecondSansPro
            -- in its name table (UTF-16) and its CFF table
            rename from to = BS.intercalate to . splitOn from
            splitOn pat x = case BS.breakSubstring pat x of
              (before, rest) | BS.null rest -> [before]
              (before, rest) -> before : splitOn pat (BS.drop (BS.length pat) rest)
            utf16 = BS.concatMap (\c -> BS.pack [0, c])
            other = foldl (\f (from, to) -> rename from to f) bad [(n, m) | (from, to) <- [("Source Sans Pro", "Second Sans Pro"), ("SourceSansPro", "SecondSansPro")], (n, m) <- [(from, to), (utf16 from, utf16 to)]]
            -- the body uses fonts/z.otf first, the style s fonts/a.otf after it
            style = horizontalStyle <> "\n[fonts.body]\nlatin = \"fonts/z.otf\"\n\n[fonts.other]\nlatin = \"fonts/a.otf\"\n\n[character-styles.s]\nfont = \"other\"\n"
        b <- buildMarksFilesWith "b[style s: b]\n" (\o -> o {optFonts = golemFontProvider}) (Just style) [("fonts/z.otf", bad), ("fonts/a.otf", other)]
        map diagCode (bErrors b) @?= [DiagnosticCode "G08108", DiagnosticCode "G08108"]
        map diagMessage (bErrors b)
          @?= ["CFF の参照を確かめきれません: fonts/a.otf のグリフ 29", "CFF の参照を確かめきれません: fonts/z.otf のグリフ 29"]
        bPdf b @?= Nothing,
      testGroup
        "the seac components of embedded CFF (root ADR 0420)"
        [ testCase "root ADR 0420 I1, I3: a seac whose components are right gives the PDF" $ do
            seacBuild (seacUsed (seacProgram 65 193)) >>= (@?= ([], True))
            -- with the width before the arguments
            seacBuild (seacUsed (seacNum 200 <> seacProgram 65 193)) >>= (@?= ([], True)),
          testCase "root ADR 0420 I1: the CharString of the base component ends exactly at the end of the table, or one byte past it" $ do
            seacBuild (seacCharStringEnd 45452 79245 . seacUsed (seacProgram 65 193)) >>= (@?= ([], True))
            seacBuild (seacCharStringEnd 45452 79246 . seacUsed (seacProgram 65 193)) >>= (@?= ([DiagnosticCode "G08107"], False)),
          testCase "root ADR 0420 I1: the base component calls the last local subroutine, or one past it" $ do
            seacBuild (seacBase (seacCall 503) . seacUsed (seacProgram 65 193)) >>= (@?= ([], True))
            -- FreeType cannot read b either: G08109 as well (Golem ADR 0390)
            seacBuild (seacBase (seacCall 504) . seacUsed (seacProgram 65 193)) >>= (@?= ([DiagnosticCode "G08107", DiagnosticCode "G08109"], False)),
          testCase "root ADR 0420 I1: the accent component calls the last local subroutine, or one past it" $ do
            seacBuild (seacAccent (seacCall 503 <> [14]) . seacUsed (seacProgram 65 193)) >>= (@?= ([], True))
            seacBuild (seacAccent (seacCall 504 <> [14]) . seacUsed (seacProgram 65 193)) >>= (@?= ([DiagnosticCode "G08107", DiagnosticCode "G08109"], False)),
          testCase "root ADR 0420 I1: a subroutine of the accent component divides by an interval holding 0" $
            -- the local subroutine 503: 1 random 0.5 sub div drop return
            seacBuild (seacSubroutine503 [140, 12, 23, 255, 0, 0, 0x80, 0, 12, 11, 12, 12, 12, 18, 11] . seacAccent (seacCall 503 <> [14]) . seacUsed (seacProgram 65 193))
              >>= (@?= ([DiagnosticCode "G08108"], False)),
          testCase "root ADR 0420 I2: bchar 256 is G08114, in the build and in preflight" $ do
            -- FreeType does not read the glyph either: G08109, independent of G08114
            seacBuild (seacUsed (seacProgram 256 193)) >>= (@?= ([DiagnosticCode "G08109", DiagnosticCode "G08114"], False))
            (sans, _) <- realLatinFonts
            withSystemTempDirectory "golem-preflight" $ \tmp -> do
              writeProject tmp miniManifest sansStyle "b\n" [("fonts/sans.otf", seacUsed (seacProgram 256 193) sans)]
              p <- preflight (defaultPreflightOptions tmp) {poFonts = golemFontProvider}
              [(diagCode d, diagMessage d) | d <- prDiagnostics p, diagCode d == DiagnosticCode "G08114"]
                @?= [(DiagnosticCode "G08114", "CFF の seac の引数が誤っています: fonts/sans.otf のグリフ 29")],
          testCase "root ADR 0420 I2: two arguments besides the width are G08114" $
            seacBuild (seacUsed (seacNum 65 <> seacNum 193 <> [14])) >>= (@?= ([DiagnosticCode "G08109", DiagnosticCode "G08114"], False)),
          testCase "root ADR 0420 I2: an achar whose character the charset has not is G08115" $
            -- code 166 is florin (SID 101), which the font has not; G08115 alone (golem-pdf ADR 0020)
            seacBuild (seacUsed (seacProgram 65 166)) >>= (@?= ([DiagnosticCode "G08109", DiagnosticCode "G08115"], False)),
          testCase "root ADR 0420 I2: bchar 0, a code of no character in StandardEncoding, is G08115" $
            -- FreeType reads it, and the PDF would be written without the check; G08115 alone (golem-pdf ADR 0020)
            seacBuild (seacUsed (seacProgram 0 193)) >>= (@?= ([DiagnosticCode "G08115"], False)),
          testCase "golem-pdf ADR 0020 I1, I2: a seac without its base is one G08115 in preflight, and no G08135" $ do
            (sans, _) <- realLatinFonts
            withSystemTempDirectory "golem-preflight" $ \tmp -> do
              writeProject tmp miniManifest sansStyle "b\n" [("fonts/sans.otf", seacUsed (seacProgram 0 193) sans)]
              p <- preflight (defaultPreflightOptions tmp) {poFonts = golemFontProvider}
              [(diagCode d, diagMessage d) | d <- prDiagnostics p, diagCode d `elem` [DiagnosticCode "G08115", DiagnosticCode "G08135"]]
                @?= [(DiagnosticCode "G08115", "CFF の seac の部品のグリフがフォントにありません: fonts/sans.otf のグリフ 29")],
          testCase "root ADR 0420 I2: a component that is a seac itself is G08116" $
            seacBuild (seacAccent (seacProgram 65 66) . seacUsed (seacProgram 65 193)) >>= (@?= ([DiagnosticCode "G08109", DiagnosticCode "G08116"], False)),
          testCase "root ADR 0420 I2: a seac in a CID-keyed font is G08117" $ do
            han <- BS.readFile "../golem-font/test/fonts/SourceHanSans-Regular_subset.otf"
            -- glyph 503 (あ), 151 bytes
            BS.take 3 (BS.drop 153634 han) @?= BS.pack [75, 10, 248]
            let style = horizontalStyle <> "\n[fonts.body]\nja = \"fonts/ja.otf\"\n"
            b <- buildMarksFilesWith "あ\n" (\o -> o {optFonts = golemFontProvider}) (Just style) [("fonts/ja.otf", seacPatch 153634 151 14 (seacProgram 65 66) han)]
            (map diagCode (bErrors b), isJust (bPdf b)) @?= ([DiagnosticCode "G08109", DiagnosticCode "G08117"], False)
            [diagMessage d | d <- bErrors b, diagCode d == DiagnosticCode "G08117"] @?= ["CID-keyed の CFF で seac を使っています: fonts/ja.otf のグリフ 503"],
          testCase "root ADR 0420 I1: a bchar from random whose components are all right is no seac error" $
            -- 0 0 random 64 add 193 endchar: bchar in (64, 65], the codes 64 (at)
            -- and 65 (A), all right; FreeType takes no number made by arithmetic
            -- for bchar, so the glyph is G08109 alone (Golem ADR 0390)
            seacBuild (seacUsed (seacNum 0 <> seacNum 0 <> [12, 23] <> seacNum 64 <> [12, 10] <> seacNum 193 <> [14])) >>= (@?= ([DiagnosticCode "G08109"], False)),
          testCase "root ADR 0420 I3: a font without a seac gives the PDF as before" $
            seacBuild id >>= (@?= ([], True))
        ],
      testGroup
        "a missing seac component reported once as G08115 (golem-pdf ADR 0020)"
        [ testCase "golem-pdf ADR 0020 I1, I2, I3: a font without a seac, and a seac whose components are there, give the PDF without G08115 or G08135" $ do
            seacOnce "b\n" id >>= (@?= ([], True))
            seacOnce "b\n" (seacUsed (seacProgram 65 193)) >>= (@?= ([], True)),
          testCase "golem-pdf ADR 0020 I1, I2, I3: a seac without its base, or without both components, is one G08115, and no PDF" $ do
            seacOnce "b\n" (seacUsed (seacProgram 0 193)) >>= (@?= ([DiagnosticCode "G08115"], False))
            seacOnce "b\n" (seacUsed (seacProgram 0 0)) >>= (@?= ([DiagnosticCode "G08115"], False)),
          testCase "golem-pdf ADR 0020 I1, I2, I3: seacs without a component in two glyphs are two G08115, and no PDF" $
            -- d (glyph 31) as a seac without its accent
            seacOnce "bd\n" (seacGlyph31 (seacProgram 65 0) . seacUsed (seacProgram 0 193)) >>= (@?= ([DiagnosticCode "G08115", DiagnosticCode "G08115"], False)),
          testCase "golem-pdf ADR 0020 I2, I3: the same glyph used twice is one G08115, and no PDF" $
            seacOnce "bb\n" (seacUsed (seacProgram 0 193)) >>= (@?= ([DiagnosticCode "G08115"], False)),
          testCase "golem-pdf ADR 0020 I2, I3: a .notdef whose seac misses a component is one G08115 while the text uses other glyphs, and no PDF" $
            seacOnce "b\n" (seacNotdef (seacProgram 0 193)) >>= (@?= ([DiagnosticCode "G08115"], False)),
          testCase "golem-pdf ADR 0020 I1, I2: bchar without a character and achar 256 is G08114, and no G08115" $ do
            (codes, _) <- seacBuild (seacUsed (seacProgram 0 256))
            (DiagnosticCode "G08114" `elem` codes, filter (`elem` [DiagnosticCode "G08115", DiagnosticCode "G08135"]) codes) @?= (True, []),
          testCase "golem-pdf ADR 0020 I1, I2: a component whose own component is missing is G08116, and no G08115" $ do
            (codes, _) <- seacBuild (seacAccent (seacProgram 0 66) . seacUsed (seacProgram 65 193))
            (DiagnosticCode "G08116" `elem` codes, filter (`elem` [DiagnosticCode "G08115", DiagnosticCode "G08135"]) codes) @?= (True, [])
        ],
      testCase "ADR 0357 I1: used local subroutine endpoint exceeds the table" $ do
        (sans, _) <- realLatinFonts
        -- T calls local subroutine 270. Its end offset occupies two bytes.
        let bad = BS.take 120473 sans <> BS.replicate 2 255 <> BS.drop 120475 sans
        b <- buildMarksFilesWith "T" (\o -> o {optFonts = golemFontProvider}) (Just sansStyle) [("fonts/sans.otf", bad)]
        map diagCode (bErrors b) @?= [DiagnosticCode "G08107"]
        bPdf b @?= Nothing,
      testCase "ADR 0357 I1: G08107 is specific to out-of-bounds CFF references" $ do
        (sans, _) <- realLatinFonts
        -- An add with an empty operand stack is malformed but reads no offset.
        let bad = BS.take 51558 sans <> BS.pack [12, 10, 14] <> BS.drop 51561 sans
        b <- buildMarksFilesWith "Text.\n" (\o -> o {optFonts = golemFontProvider}) (Just sansStyle) [("fonts/sans.otf", bad)]
        assertBool "stack underflow must not be diagnosed as a table bounds error" (DiagnosticCode "G08107" `notElem` map diagCode (bErrors b)),
      testCase "ADR 0357 I1: private dictionary extends past the declared table" $ do
        (sans, _) <- realLatinFonts
        -- The Top DICT locates the 66-byte Private DICT at offset 103526.
        b <- buildMarksFilesWith "Text.\n" (\o -> o {optFonts = golemFontProvider}) (Just sansStyle) [("fonts/sans.otf", setCffRecord 12 103591 sans)]
        map diagCode (bErrors b) @?= [DiagnosticCode "G08107"]
        bPdf b @?= Nothing,
      testCase "ADR 0357 I1: used CharString endpoint exceeds the table" $ do
        (sans, _) <- realLatinFonts
        -- Offset 22 is the end of the CharString for T (gid 21).
        let bad = BS.take 45509 sans <> BS.replicate 3 255 <> BS.drop 45512 sans
        b <- buildMarksFilesWith "Text.\n" (\o -> o {optFonts = golemFontProvider}) (Just sansStyle) [("fonts/sans.otf", bad)]
        map diagCode (bErrors b) @?= [DiagnosticCode "G08107"]
        bPdf b @?= Nothing,
      testCase "ADR 0357 I1: a broken reference of a glyph the text does not use is not checked" $ do
        (sans, _) <- realLatinFonts
        -- the local subroutine 270 broken as above is called by T only
        let bad = BS.take 120473 sans <> BS.replicate 2 255 <> BS.drop 120475 sans
        b <- buildMarksFilesWith "ext.\n" (\o -> o {optFonts = golemFontProvider}) (Just sansStyle) [("fonts/sans.otf", bad)]
        map diagCode (bErrors b) @?= []
        assertBool "PDF is written" (isJust (bPdf b)),
      testCase "ADR 0357 I1: the CFF table of a collection is checked" $ do
        (sans, _) <- realLatinFonts
        b <- buildMarksFilesWith "Text.\n" (\o -> o {optFonts = golemFontProvider}) (Just sansStyle) [("fonts/sans.otf", asCollection (setCffRecord 12 114179 sans))]
        map diagCode (bErrors b) @?= [DiagnosticCode "G08107"]
        bPdf b @?= Nothing,
      -- In this fixture the last offset of the Local Subrs INDEX is exactly
      -- the end of the CFF table (114180 bytes).
      testCase "ADR 0357 I1: inv1_validate_embedded_cff_case_1" $ do
        (sans, _) <- realLatinFonts
        b <- buildMarksFilesWith "Text.\n" (\o -> o {optFonts = golemFontProvider}) (Just sansStyle) [("fonts/sans.otf", setCffRecord 12 114180 sans)]
        map diagCode (bErrors b) @?= []
        assertBool "PDF is written" (isJust (bPdf b)),
      testCase "ADR 0357 I1: inv1_validate_embedded_cff_case_2" $ do
        (sans, _) <- realLatinFonts
        b <- buildMarksFilesWith "Text.\n" (\o -> o {optFonts = golemFontProvider}) (Just sansStyle) [("fonts/sans.otf", setCffRecord 12 114179 sans)]
        map diagCode (bErrors b) @?= [DiagnosticCode "G08107"]
        bPdf b @?= Nothing,
      testCase "ruby readings, emphasis dots and line-end hyphens are drawn" $ do
        pdf <- withSystemTempDirectory "golem-driver" $ \tmp -> do
          copyTree fixture tmp
          writeStyleWithFont tmp horizontalStyle
          BS.appendFile (tmp </> "chapters/02.gm") $ TE.encodeUtf8 "\n[kenten: 強調]する。\n\nThe typesetting of hyphenation demonstrates the extraordinary flexibility of characteristically unbreakable paragraphs.\n"
          r <- build (defaultOptions tmp) {optTargets = Just [TargetPdf], optFonts = FontProvider (\_ _ _ _ -> pure (Right fakeFonts))}
          assertEqual "no errors" [] (map diagCode (filter isError (brDiagnostics r)))
          case brWritten r of
            [path, _] -> BS.readFile path
            other -> assertFailure (show other)
        streams <- inflateAll pdf
        let content = BS.concat streams
            sizes = nub (tfSizes content)
        -- the folio and the text share a size; ruby and the dots are half of it
        assertBool ("sizes: " <> show sizes) (length sizes >= 2)
        assertBool "sesame dot" ("<FE45>" `BS.isInfixOf` content)
        assertBool "hyphen" ("<002D>" `BS.isInfixOf` content),
      testCase "a line broken at an explicit hyphen gets no added hyphen (golem-layout ADR 0008)" $ do
        let source = T.unwords (replicate 24 "well-known") <> "\n"
        pdf <- miniPdf fakeProvider False horizontalStyle source []
        contents <- pageContents pdf
        sum (map (length . occurrences "<002D>") contents) @?= T.count "-" source,
      testCase "fonts and layout are not touched unless PDF is a target" $ withSystemTempDirectory "golem-driver" $ \tmp -> do
        copyTree fixture tmp
        writeStyleWithFont tmp pdfStyle
        calls <- newIORef (0 :: Int)
        _ <- build (defaultOptions tmp) {optTargets = Just [TargetHtml], optFonts = countingFonts calls}
        readIORef calls >>= (@?= 0)
        _ <- build (defaultOptions tmp) {optTargets = Just [TargetPdf], optFonts = countingFonts calls}
        readIORef calls >>= (@?= 1),
      testCase "a PDF is written, structurally sound, the same in parallel and in sequence" $ do
        a <- buildPdf True
        b <- buildPdf False
        BS.take 9 a @?= "%PDF-1.6\n"
        assertBool "pages" ("/Type /Page " `BS.isInfixOf` a)
        assertBool "glyphs" (" Tj" `BS.isInfixOf` a || BS.length a > 2000)
        a @?= b
        qpdfCheck a
    ]
  where
    sansStyle = horizontalStyle <> "\n[fonts.body]\nlatin = \"fonts/sans.otf\"\n"

-- | Source Han Sans (subset) and Source Sans Pro of golem-font's tests; the role palt has the feature palt.
featureFonts :: IO LoadedFonts
featureFonts = do
  let src =
        T.unlines
          [ "[fonts.body]",
            "ja = \"fonts/SourceHanSans-Regular_subset.otf\"",
            "latin = \"fonts/SourceSansPro-Regular.otf\"",
            "",
            "[fonts.palt]",
            "ja = \"fonts/SourceHanSans-Regular_subset.otf\"",
            "features = [\"palt\"]"
          ]
  style <- either (assertFailure . show) pure (parseStyle (FileId 0) src)
  loadFonts golemFontProvider (diskFiles "../golem-font/test") (FileId 0) style [] >>= either (assertFailure . show) pure

-- | Noto Serif JP of the 蟹工船 fixture as the body role, and as the role palt with the feature palt (a style uses it, so that it is loaded).
notoPaltFonts :: IO LoadedFonts
notoPaltFonts = do
  let src = "[fonts.body]\nja = \"fonts/NotoSerifJP-Regular.otf\"\n\n[fonts.palt]\nja = \"fonts/NotoSerifJP-Regular.otf\"\nfeatures = [\"palt\"]\n\n[character-styles.p]\nfont = \"palt\"\n"
  style <- either (assertFailure . show) pure (parseStyle (FileId 0) src)
  loadFonts golemFontProvider (diskFiles "../../samples/kanikosen") (FileId 0) style [] >>= either (assertFailure . show) pure

-- | Kerning, proportional metrics and baseline shift (docs/adr/0020).
characterFeatureTests :: [TestTree]
characterFeatureTests =
  [ testCase "a Latin word is kerned unless -kern is added" $ do
      fonts <- featureFonts
      let s e = Shaping "body" False e False
          apart extra = lfAdvance fonts (s extra) 'A' + lfAdvance fonts (s extra) 'V'
      lfWordAdvance fonts (s ["-kern"]) "AV" @?= apart ["-kern"]
      assertBool "kerned" (lfWordAdvance fonts (s []) "AV" < apart []),
    -- the subset of Source Han Sans has no palt; Noto Serif JP of the 蟹工船 fixture has
    testCase "palt narrows a bracket; -palt after the role's palt undoes it" $ do
      fonts <- notoPaltFonts
      assertBool "palt" (lfAdvance fonts (Shaping "body" False ["palt"] False) '「' < 1)
      lfAdvance fonts (Shaping "body" False ["-palt"] False) '「' @?= 1
      assertBool "the role's palt" (lfAdvance fonts (Shaping "palt" False [] False) '「' < 1)
      lfAdvance fonts (Shaping "palt" False ["-palt"] False) '「' @?= 1,
    testCase "vpal narrows a bracket in vertical shaping" $ do
      fonts <- featureFonts
      lfAdvance fonts (Shaping "body" True [] False) '「' @?= 1
      assertBool "vpal" (lfAdvance fonts (Shaping "body" True ["vpal"] False) '「' < 1),
    testCase "the kerning of a pair is the pair shaped together less the two shaped apart" $ do
      fonts <- featureFonts
      let s = Shaping "body" False [] False
          together = lfWordAdvance fonts s "AV"
      lfPairKern fonts s 'A' 'V' @?= together - lfAdvance fonts s 'A' - lfAdvance fonts s 'V'
      assertBool "negative" (lfPairKern fonts s 'A' 'V' < 0)
      lfPairKern fonts (Shaping "body" False ["-kern"] False) 'A' 'V' @?= 0,
    testCase "each kerning method and proportional metrics turn on their OpenType features" $ do
      let lk k p = (plainLook "body" 655360) {lkKerning = k, lkProportional = p}
      shapingOf (const []) False (lk KernMetrics False) 'あ' @?= Shaping "body" False [] False
      shapingOf (const []) False (lk KernMetrics True) 'あ' @?= Shaping "body" False ["palt"] False
      shapingOf (const []) True (lk KernMetrics True) 'あ' @?= Shaping "body" True ["vpal"] False
      shapingOf (const []) False (lk KernNone False) 'あ' @?= Shaping "body" False ["-kern", "-vkrn"] False
      shapingOf (const []) True (lk KernNone True) 'あ' @?= Shaping "body" True ["-kern", "-vkrn", "vpal"] False
      shapingOf (const []) False (lk KernJapaneseEqualWidth True) 'あ' @?= Shaping "body" False ["-kern", "-vkrn", "-palt", "-vpal"] False
      shapingOf (const []) False (lk KernNone True) 'a' @?= Shaping "body" False ["-kern"] False
      shapingOf (const []) False (lk KernJapaneseEqualWidth True) 'a' @?= Shaping "body" False [] False
      -- Latin in vertical text is turned and measured horizontally
      shapingOf (const []) True (lk KernMetrics False) 'a' @?= Shaping "body" False [] False,
    testCase "punctuation JLReq spaces gets -palt and -vpal by every kerning method (docs/adr ADR 0053)" $ do
      let lk k p = (plainLook "body" 655360) {lkKerning = k, lkProportional = p}
      -- and fwid, the full-width glyph (docs/adr/0302)
      shapingOf (const []) False (lk KernMetrics True) '「' @?= Shaping "body" False ["-palt", "-vpal", "fwid"] False
      shapingOf (const []) True (lk KernMetrics True) '「' @?= Shaping "body" True ["-palt", "-vpal", "fwid"] False
      -- the role's palt is undone even without proportional-metrics
      shapingOf (const []) False (lk KernMetrics False) '「' @?= Shaping "body" False ["-palt", "-vpal", "fwid"] False
      mapM_ (\c -> shapingOf (const []) False (lk KernMetrics True) c @?= Shaping "body" False ["-palt", "-vpal", "fwid"] False) ['」', '。', '、', '・', '：', '；']
      shapingOf (const []) False (lk KernNone True) '「' @?= Shaping "body" False ["-kern", "-vkrn", "-palt", "-vpal", "fwid"] False
      shapingOf (const []) False (lk KernJapaneseEqualWidth True) '「' @?= Shaping "body" False ["-kern", "-vkrn", "-palt", "-vpal", "fwid"] False
      -- what JLReq does not space keeps palt
      shapingOf (const []) False (lk KernMetrics True) '？' @?= Shaping "body" False ["palt"] False
      shapingOf (const []) False (lk KernMetrics True) '…' @?= Shaping "body" False ["palt"] False,
    testCase "the role's palt leaves a bracket its full width, a kana its palt width (docs/adr ADR 0053)" $ do
      fonts <- notoPaltFonts
      let lk = plainLook "palt" 655360
          advance c = lfAdvance fonts (shapingOf (lfRoleFeatures fonts) False lk c) c
      advance '「' @?= 1
      advance 'あ' @?= lfAdvance fonts (Shaping "palt" False [] False) 'あ',
    testCase "brackets are as wide with the role's palt or proportional-metrics as without (docs/adr ADR 0053)" $ do
      noto <- notoBytes
      let fonts = "\n[fonts.body]\nja = \"fonts/noto.otf\"\n\n[fonts.palt]\nja = \"fonts/noto.otf\"\nfeatures = [\"palt\"]\n\n[character-styles.p]\nfont = \"palt\"\n\n[character-styles.q]\nproportional-metrics = true\n"
          widths source = do
            (_, pl) <- layoutMiniFonts golemFontProvider miniManifest (horizontal30 fonts) source [("fonts/noto.otf", noto)] >>= either (assertFailure . show) pure
            pure [(bcText c, w) | sl <- Map.elems (plLines pl), Box w c <- lineItems (slLine sl), bcText c `elem` ["「", "」"]]
      plain <- widths "漢「字」漢\n"
      assertEqual "two brackets" 2 (length plain)
      widths "[style q: 漢「字」漢]\n" >>= (@?= plain)
      widths "[style p: 漢「字」漢]\n" >>= (@?= plain),
    testCase "PDF: a baseline shift moves the glyph up in horizontal text, right in vertical text" $ do
      let up = "\n[character-styles.up]\nbaseline-shift = \"2pt\"\n"
          at axis style = do
            content <- miniPdf fakeProvider True (style <> up) "あ[style up: い]う\n" [] >>= fmap BS.concat . inflateAll
            let pos c = [ptToRational (axis d) | d <- drawnGlyphs content, dGlyph d == fromEnum c]
            case (pos 'あ', pos 'い') of
              (a : _, i : _) -> pure (i - a)
              other -> assertFailure (show other)
      at dY horizontalStyle >>= (@?= 2)
      at dX pdfStyle >>= (@?= 2),
    testCase "PDF: 「 follows （ by the half-em box of （, with no aki between them (golem-layout ADR 0039 B6)" $ do
      content <- miniPdf fakeProvider True horizontalStyle "漢（「あ」）漢\n" [] >>= fmap BS.concat . inflateAll
      let pos c = [ptToRational (dX d) | d <- drawnGlyphs content, dGlyph d == fromEnum c]
      case (pos '（', pos '「') of
        -- 10pt: the box of （ is 5pt
        ([a], [b]) -> b - a @?= 5
        other -> assertFailure (show other),
    testCase "PDF: 」 follows ・ by the half-em box of ・ and a quarter em (golem-layout ADR 0040 A4)" $ do
      content <- miniPdf fakeProvider True horizontalStyle "漢・」漢\n" [] >>= fmap BS.concat . inflateAll
      let pos c = [ptToRational (dX d) | d <- drawnGlyphs content, dGlyph d == fromEnum c]
      case (pos '・', pos '」') of
        -- 10pt: the box of ・ is 5pt and the aki after it 2.5pt; the glyph
        -- of ・ is drawn a quarter em before its box, that of 」 at its box
        -- (no aki: 7.5)
        ([a], [b]) -> b - a @?= 10
        other -> assertFailure (show other),
    testCase "PDF: no aki between 」 and an ideographic space, nor between it and 「 (golem-layout ADR 0041 S1)" $ do
      content <- miniPdf fakeProvider True horizontalStyle "漢」　「漢\n" [] >>= fmap BS.concat . inflateAll
      let pos c = [ptToRational (dX d) | d <- drawnGlyphs content, dGlyph d == fromEnum c]
      case (pos '」', pos '\x3000', pos '「') of
        -- 10pt: the box of 」 is 5pt, that of the ideographic space 10pt;
        -- the glyph of 「 is drawn half an em before its box (with the aki: 10 and 10)
        ([a], [b], [c]) -> (b - a, c - b) @?= (5, 5)
        other -> assertFailure (show other),
    testCase "PDF: the ideographic space after a heading number that ends in a digit starts where the digit ends (golem-layout ADR 0041 S1)" $ do
      let style = horizontalStyle <> "\n[headings.2]\nnumber = \"{1}.{n}\"\n"
      content <- miniPdf fakeProvider True style "# 章\n\n## 節\n\n本文。\n" [] >>= fmap BS.concat . inflateAll
      let drawn = drawnGlyphs content
          runs = zip4 drawn (drop 1 drawn) (drop 2 drawn) (drop 3 drawn)
          isNumber (a, b, c, d) = map dGlyph [a, b, c, d] == map fromEnum ("1.1\x3000" :: String)
          x = ptToRational . dX
      case filter isNumber runs of
        -- the number of the second heading is 1.1: the advance of 1 is the
        -- distance from the first 1 to the full stop
        [(one, dot, one', space)] -> x space - x one' @?= x dot - x one
        other -> assertFailure (show other),
    testCase "shaping without palt or vpal gives no offsets, horizontal or vertical (golem-driver ADR 0020)" $ do
      noto <- notoFonts
      han <- featureFonts
      let txt = "漢「字」、。ー\x2014 AVa"
      sequence_
        [ assertEqual (show (fonts', v)) [] [g | g <- lfShape fonts (Shaping "body" v [] False) txt, shOffset g /= (0, 0)]
        | (fonts, fonts') <- [(noto, "noto" :: String), (han, "han")],
          v <- [False, True]
        ],
    testCase "palt and vpal move a bracket within its box (golem-driver ADR 0020)" $ do
      noto <- notoPaltFonts
      han <- featureFonts
      case lfShape noto (Shaping "body" False ["palt"] False) "「" of
        [g] -> assertBool (show g) (fst (shOffset g) /= 0)
        other -> assertFailure (show other)
      case lfShape han (Shaping "body" True ["vpal"] False) "「" of
        [g] -> assertBool (show g) (snd (shOffset g) /= 0)
        other -> assertFailure (show other),
    testCase "PDF: a glyph is drawn at its box moved by its offset; other glyphs stay (golem-driver ADR 0020)" $ do
      -- a kana gets palt or vpal from a role's features (punctuation JLReq spaces does not, docs/adr ADR 0053)
      let style feature = fakeBody <> "\n[fonts.palt]\nja = \"fonts/h.otf\"\nfeatures = [\"" <> feature <> "\"]\n\n[character-styles.p]\nfont = \"palt\"\n"
          -- the kana of the role palt moved as palt (horizontal) or vpal (vertical) would; the advances stay
          moved =
            fakeFonts
              { lfShape = \s t ->
                  [ if shText g == "あ" && shRole s == "palt" then g {shOffset = if shVertical s then (0, 1 / 4) else (-(1 / 4), 0)} else g
                  | g <- lfShape fakeFonts s t
                  ]
              }
          drawn fonts base feature = miniPdf (FontProvider (\_ _ _ _ -> pure (Right fonts))) True (base <> style feature) "[style p: 漢あ字]\n" fakeFontFiles >>= fmap (drawnGlyphs . BS.concat) . inflateAll
          diff base feature = do
            plain <- drawn fakeFonts base feature
            off <- drawn moved base feature
            assertEqual "the same glyphs" (map dGlyph plain) (map dGlyph off)
            pure [(dGlyph a, ptToRational (dX b) - ptToRational (dX a), ptToRational (dY b) - ptToRational (dY a)) | (a, b) <- zip plain off, dX a /= dX b || dY a /= dY b]
          near expected got = assertBool (show (expected, got)) (abs (expected - got) < 1 / 100)
      horizontal <- diff horizontalStyle "palt"
      case horizontal of
        [(g, dx', dy')] -> do
          g @?= fromEnum 'あ'
          near (-(10 / 4)) dx'
          dy' @?= 0
        other -> assertFailure (show other)
      vertical <- diff pdfStyle "vpal"
      case vertical of
        -- 13Q is 3.25mm: a quarter of it upward
        [(g, dx', dy')] -> do
          g @?= fromEnum 'あ'
          dx' @?= 0
          near (13 / 4 / 4 * 72 / 25.4) dy'
        other -> assertFailure (show other),
    testCase "the offset of a glyph by how it is drawn; a scaled run scales the x offset (golem-driver ADR 0020)" $ do
      let size = 655360
      offsetOrigin size (FrameHorizontal 0) (1 / 10, 1 / 5) (1000, 2000) @?= (1000 + 65536, 2000 + 131072)
      offsetOrigin size (FrameHorizontal 50) (1 / 10, 1 / 5) (1000, 2000) @?= (1000 + Sp (round (65536 * 1050 / 1000 :: Rational)), 2000 + 131072)
      offsetOrigin size (FrameHorizontal (-30)) (1 / 10, 0) (0, 0) @?= (Sp (round (65536 * 970 / 1000 :: Rational)), 0)
      offsetOrigin size FrameUpright (1 / 10, 1 / 5) (1000, 2000) @?= (1000 + 65536, 2000 + 131072)
      -- turned 90° clockwise: the glyph's x runs down the page, its y to the right
      offsetOrigin size FrameTurned (1 / 10, 1 / 5) (1000, 2000) @?= (1000 + 131072, 2000 - 65536)
      offsetOrigin size (FrameHorizontal 50) (0, 0) (1000, 2000) @?= (1000, 2000),
    testCase "HTML: the CSS of the keys; a key with the value of body's default is not written" $ do
      let styles =
            BS.concat
              [ "[character-styles.tight]\nkerning = \"none\"\ntracking = -50\nproportional-metrics = true\nbaseline-shift = \"1pt\"\n\n",
                "[character-styles.plain]\nkerning = \"metrics\"\ntracking = 0\nproportional-metrics = false\nbaseline-shift = \"0pt\"\n\n",
                "[character-styles.grid]\nkerning = \"japanese-equal-width\"\nbaseline-shift = \"-0.25zw\"\n\n",
                "[paragraph-styles.verse]\ntracking = 100\n"
              ]
          cssWith style = withVerseProject style verseSource $ \tmp -> do
            r <- build (defaultOptions tmp) {optTargets = Just [TargetHtml]}
            assertEqual "no errors" [] (map diagCode (filter isError (brDiagnostics r)))
            TIO.readFile (tmp </> "build/html/style.css")
      css <- cssWith styles
      rulesOf ".cs-tight" css @?= [".cs-tight { font-kerning: none; letter-spacing: -0.05em; font-feature-settings: \"palt\" 1; vertical-align: 1pt; }"]
      rulesOf ".cs-plain" css @?= []
      rulesOf ".cs-grid" css @?= [".cs-grid { font-kerning: normal; vertical-align: -0.25em; }"]
      assertBool "verse" (any ("letter-spacing: 0.1em;" `T.isInfixOf`) (rulesOf "p.ps-verse" css))
      assertBool "body" (not (any ("letter-spacing" `T.isInfixOf`) (rulesOf "p" css)))
      vertical <- cssWith (pdfStyle <> "\n" <> styles)
      rulesOf ".cs-tight" vertical @?= [".cs-tight { font-kerning: none; letter-spacing: -0.05em; font-feature-settings: \"vpal\" 1; vertical-align: 1pt; }"]
  ]

variationTests :: [TestTree]
variationTests =
  [ testCase "a base character and its variation selector are shaped together" $ do
      fonts <- notoFonts
      [(shGlyph g, shText g) | g <- lfShape fonts (Shaping "body" False [] False) "葛\xE0100"] @?= [(16314, "葛")],
    testCase "the variant glyph is drawn and maps back to its base character" $ do
      noto <- BS.readFile "../../samples/kanikosen/fonts/NotoSerifJP-Regular.otf"
      let body = "\n[fonts.body]\nja = \"fonts/noto.otf\"\n"
      forM_ [pdfStyle <> body, horizontalStyle <> body] $ \style -> do
        pdf <- miniPdf realProvider True style "葛\xE0100と葛\n" [("fonts/noto.otf", noto)]
        streams <- inflateAll pdf
        let content = BS.concat [st | st <- streams, " Tf" `BS.isInfixOf` st]
            cmaps = [st | st <- streams, "beginbfchar" `BS.isInfixOf` st]
        -- CID 61923 is glyph 16314
        assertBool "variant drawn" ("<F1E3> Tj" `BS.isInfixOf` content)
        assertBool "maps to 葛" (any ("<F1E3> <845b>" `BS.isInfixOf`) cmaps)
        -- no glyph for the selector alone: no .notdef, no mapping to it
        assertBool "no .notdef" (not ("<0000> Tj" `BS.isInfixOf` content))
        assertBool "no selector in ToUnicode" (not (any (\c -> "db40dd00" `BS.isInfixOf` c) cmaps))
        qpdfCheck pdf,
    testCase "the CIDFont of 蟹工船 stays Adobe-Identity-0" $ do
      (_, pdf, _) <- buildBook "kanikosen"
      assertBool "Identity" ("/CIDSystemInfo << /Ordering (Identity) /Registry (Adobe) /Supplement 0 >>" `BS.isInfixOf` pdf),
    testCase "I10: a paragraph of 蟹工船 in a font of Adobe-Japan1-7 gives its CIDFont that ROS (docs/adr ADR 0232)" $ do
      han <- BS.readFile "../golem-font/test/fonts/SourceHanSans-Regular_subset.otf"
      font <- maybe (assertFailure "the ROS could not be rewritten") pure (withRos "Adobe" "Japan1" 7 han)
      book <- TIO.readFile "../../samples/kanikosen/kanikosen.gm"
      -- the paragraph after the opening line, with its ruby
      let paragraph = T.takeWhile (/= '\n') (T.drop 1 (T.dropWhile (/= '\n') (snd (T.breakOn "「おい地獄さ" book))))
      assertBool (T.unpack paragraph) (T.length paragraph > 100)
      (_, pdf) <- buildMini realProvider True (pdfStyle <> "\n[fonts.body]\nja = \"fonts/ja.otf\"\n") (paragraph <> "\n") [("fonts/ja.otf", font)]
      pdf' <- maybe (assertFailure "no PDF") pure pdf
      assertBool "Japan1" ("/CIDSystemInfo << /Ordering (Japan1) /Registry (Adobe) /Supplement 7 >>" `BS.isInfixOf` pdf')
      assertBool "no Identity" (not ("/Ordering (Identity)" `BS.isInfixOf` pdf'))
      qpdfCheck pdf'
  ]

{- | Lays out a project (manifest, style, sources) with the fake fonts and
crop marks or none, and returns the geometry, the layout and the hidden
folios of each page (ADR 0021).
-}
layoutHidden :: Maybe P.MarkStyle -> BS.ByteString -> BS.ByteString -> [(FilePath, T.Text)] -> IO (PageGeometry, PdfLayout, Map.Map Int [(Char, (Sp, Sp))])
layoutHidden marks manifest style sources = withSystemTempDirectory "golem-hidden" $ \tmp -> do
  BS.writeFile (tmp </> "manifest.toml") manifest
  BS.writeFile (tmp </> "style.toml") style
  writeTexts tmp sources
  ev <- evaluateProject Dev tmp
  case ev of
    Left f -> assertFailure (show (pfDiagnostics f))
    Right e -> case (evBook e, pageGeometry (FileId 0) (isJust marks) (evStyle e)) of
      _ | errs@(_ : _) <- filter isError (evDiagnostics e) -> assertFailure (show errs)
      (Just book, Right geom) -> do
        let inp = PdfInput (diskFiles tmp) (evProject e) (evStyle e) book False [] Map.empty marks (localStylesOf e) (chapterMasters (evProject e)) (evStyleFile e) Map.empty (projectVarTexts (manifestVars (projectManifest (evProject e)))) (evStyleText e) (manuscriptPaths e) Nothing
        r <- layoutPdf inp geom fakeFonts
        case r of
          Left ds -> assertFailure (show ds)
          Right layout -> pure (geom, layout, hiddenFolios inp geom layout)
      (_, Left ds) -> assertFailure (show ds)
      (Nothing, _) -> assertFailure "no book"

-- | The hidden folio tests (ADR 0021).
hiddenFolioTests :: [TestTree]
hiddenFolioTests =
  [ testCase "root ADR 0365 I1: explicit size" $ do
      pdf <- marksPdf (\o -> o {optMarks = WesternMarks}) (horizontalStyle <> "\n[hidden-folio]\npages = \"all\"\nsize = \"8pt\"\ngutter = \"5pt\"\n")
      content <- BS.concat <$> inflateAll pdf
      assertBool "8pt hidden folio" (any (\d -> dGlyph d == fromEnum '1' && dSize d == "8") (drawnGlyphs content)),
    testCase "root ADR 0365 I1: style color with size override" $ do
      let style = horizontalStyle <> "\n[fonts.wide]\nja = \"fonts/b.otf\"\nlatin = \"fonts/b.otf\"\n[color.swatches]\nhidden-red = { cmyk = [0, 100, 100, 0] }\n[character-styles.hidden]\nfont = \"wide\"\nsize = \"12pt\"\ncolor = \"hidden-red\"\n[hidden-folio]\npages = \"all\"\ncharacter-style = \"hidden\"\nsize = \"8pt\"\ngutter = \"5pt\"\n"
      built <- buildMarksFilesWith "本文。\n" (\o -> o {optMarks = WesternMarks}) (Just (style <> fakeBody)) fakeFontFiles
      assertEqual "no errors" [] (map diagCode (bErrors built))
      pdf <- maybe (assertFailure "no PDF") pure (bPdf built)
      content <- BS.concat <$> inflateAll pdf
      let drawn = drawnGlyphs content
      case ([dFont d | d <- drawn, dGlyph d == fromEnum '1'], [dFont d | d <- drawn, dGlyph d == fromEnum '本']) of
        ([hiddenFont], [bodyFont]) -> assertBool "hidden folio uses its own font role" (hiddenFont /= bodyFont)
        other -> assertFailure (show other)
      assertBool "red hidden folio" ("0 1 1 0 k" `BS.isInfixOf` content)
      assertBool "8pt overrides 12pt" (any (\d -> dGlyph d == fromEnum '1' && dSize d == "8") (drawnGlyphs content)),
    testCase "with crop marks, only the blank page has one" $ do
      (_, _, hf) <- layoutHidden (Just P.Western) miniManifest headsStyle [("a.gm", twoChapters)]
      Map.keys hf @?= [4],
    testCase "without crop marks, none" $ do
      (_, _, hf) <- layoutHidden Nothing miniManifest headsStyle [("a.gm", twoChapters)]
      hf @?= Map.empty,
    testCase "enabled = false, none even with crop marks" $ do
      (_, _, hf) <- layoutHidden (Just P.Western) miniManifest (headsStyle <> "\n[hidden-folio]\nenabled = false\n") [("a.gm", twoChapters)]
      hf @?= Map.empty,
    testCase "pages = \"all\": every page" $ do
      (_, _, hf) <- layoutHidden (Just P.Western) miniManifest (headsStyle <> allPages) [("a.gm", twoChapters)]
      Map.keys hf @?= [1 .. 6],
    testCase "without master pages, every page; and a page whose master page has no folio" $ do
      (_, layout, hf) <- layoutHidden (Just P.Western) miniManifest shortGrid [("a.gm", twoChapters)]
      Map.keys hf @?= nub (map poNumber (gridPages layout))
      let manifest = BS.concat ["chapters = [{ file = \"front.gm\", master = \"front\" }, \"a.gm\"]\n", BS.drop (BS.length "chapters = [\"a.gm\"]\n") miniManifest]
          style =
            BS.concat
              [ shortGrid,
                "[masters.front]\nrunning-head = { position = \"top-outside\", content = \"title\" }\n\n",
                "[masters.body]\nfolio = { position = \"bottom-outside\", format = \"{n}\" }\n"
              ]
      (_, _, hf') <- layoutHidden (Just P.Western) manifest style [("front.gm", lines' 5 <> "\n"), ("a.gm", lines' 5 <> "\n")]
      Map.keys hf' @?= [1],
    testCase "the column is on the gutter side: left binding, then right binding" $ do
      (geom, _, hf) <- layoutHidden (Just P.Western) miniManifest (shortGrid <> allPages) [("a.gm", twoChapters)]
      let (pw, _) = pgPageSize geom
          xs m n = nub [x | (_, (x, _)) <- Map.findWithDefault [] n m]
      xs hf 1 @?= [mm15]
      xs hf 2 @?= [pw - mm15]
      (_, _, hr) <- layoutHidden (Just P.Western) miniManifest (replaceIn "binding = \"left\"" "binding = \"right\"" shortGrid <> allPages) [("a.gm", twoChapters)]
      xs hr 1 @?= [pw - mm15]
      xs hr 2 @?= [mm15],
    testCase "page 123: three digits from top to bottom, centred on the height of the page" $ do
      let oneLine = replaceIn "lines = 30\n" "lines = 1\n" horizontalStyle <> allPages
      (geom, _, hf) <- layoutHidden (Just P.Western) miniManifest oneLine [("a.gm", lines' 130 <> "\n")]
      let (_, ph) = pgPageSize geom
          size = 6 * pt
          h2 = Sp (unSp ph `div` 2)
      Map.lookup 123 hf @?= Just [('1', (mm15, h2 + size)), ('2', (mm15, h2)), ('3', (mm15, h2 - size))],
    testCase "the folios do not move page breaks" $ do
      (_, a, _) <- layoutHidden Nothing miniManifest (headsStyle <> allPages) [("a.gm", twoChapters)]
      (_, b, hf) <- layoutHidden (Just P.Western) miniManifest (headsStyle <> allPages) [("a.gm", twoChapters)]
      Map.keys hf @?= [1 .. 6]
      gridPages a @?= gridPages b,
    testCase "bleed and marks: placed against the trimmed page, moved with it in the content" $ do
      pdf <- marksPdf (\o -> o {optMarks = JapaneseMarks}) (bleedStyle <> allPages)
      (w, h) <- a5Size
      let m = TE.encodeUtf8 (spToPt (P.shOrigin (P.sheet (Just P.Japanese) 557314 (w, h))))
      streams <- inflateAll pdf
      let pageStreams = [st | st <- streams, "Tj" `BS.isInfixOf` st]
      length pageStreams @?= 1
      assertBool "moved" (all (("q 1 0 0 1 " <> m <> " " <> m <> " cm") `BS.isPrefixOf`) pageStreams)
      -- '1' in 6pt, half an em wide in the fake font, centred on the line 1.5mm from the gutter
      [(dX d, dY d) | d <- drawnGlyphs (BS.concat pageStreams), dGlyph d == fromEnum '1', dSize d == "6"]
        @?= [(TE.encodeUtf8 (spToPt (mm15 - Sp (unSp (3 * pt) `div` 2))), TE.encodeUtf8 (spToPt (Sp (unSp h `div` 2) + 3 * pt - Sp (round (toRational (unSp (6 * pt)) * baselineRatio)))))],
    testCase "drawn after the figures of the page" $ do
      img <- tinyImage
      b <- buildMarksFilesWith "@figure images/tiny.jpg alt=\"t\"\n  キャプション。\n" (\o -> o {optMarks = WesternMarks}) (Just (withBodyFont (figStyle horizontalStyle <> allPages))) (bodyFontFiles horizontalStyle <> img)
      assertEqual "no errors" [] (map diagCode (bErrors b))
      pdf <- maybe (assertFailure "no PDF") pure (bPdf b)
      content <- BS.concat <$> inflateAll pdf
      let afterFigure = snd (BS.breakSubstring " Do" content)
      assertBool "a figure" (not (BS.null afterFigure))
      assertBool "the folio after it" ("<0031> Tj" `BS.isInfixOf` afterFigure),
    testCase "golem check reports G07050 only with crop marks" $ do
      let narrow = replaceIn "gutter = \"20mm\"" "gutter = \"1mm\"" horizontalStyle
      b <- buildMarks (\o -> o {optMarks = WesternMarks, optTargets = Nothing, optCheckOnly = True}) (Just narrow)
      map diagCode (bErrors b) @?= [DiagnosticCode "G07050"]
      n <- buildMarks (\o -> o {optTargets = Nothing, optCheckOnly = True}) (Just narrow)
      map diagCode (bErrors n) @?= [],
    testCase "with marks, parallel and sequential builds agree" $ do
      a <- marksPdf (\o -> o {optMarks = JapaneseMarks}) (bleedStyle <> allPages)
      b <- marksPdf (\o -> o {optMarks = JapaneseMarks, optParallel = False}) (bleedStyle <> allPages)
      a @?= b
  ]
  where
    allPages = "\n[hidden-folio]\npages = \"all\"\n"
    -- 1.5mm
    mm15 = 278657
    lines' n = T.replicate (12 * n) "あ"
    -- pages 1 to 3, a blank page 4, pages 5 and 6
    twoChapters = T.intercalate "\n\n" ["# 海", lines' 5, lines' 6, lines' 6, "# 山", lines' 5, lines' 6] <> "\n"
    shortGrid = replaceIn "lines = 30\n" "lines = 6\n" horizontalStyle <> "\n"
    headsStyle =
      BS.concat
        [ shortGrid,
          "[headings.1]\npage-break = \"recto\"\nsize = \"1zw\"\nlines = 1\n\n",
          "[composition]\nbalance-spreads = false\n\n",
          "[masters.body]\nfolio = { position = \"bottom-outside\", format = \"{n}\" }\n"
        ]

{- | Builds the one-chapter project with a style.toml (if given) and changed
options; PDF only and the fake fonts unless the options say otherwise.
-}
buildMarks :: (BuildOptions -> BuildOptions) -> Maybe BS.ByteString -> IO Built
buildMarks = buildMarksWith "本文。\n"

-- | 'buildMarks' with another source of the chapter.
buildMarksWith :: T.Text -> (BuildOptions -> BuildOptions) -> Maybe BS.ByteString -> IO Built
buildMarksWith source f style = buildMarksFilesWith source f (withBodyFont <$> style) (foldMap bodyFontFiles style)

-- | A built PDF; no errors allowed.
marksPdf :: (BuildOptions -> BuildOptions) -> BS.ByteString -> IO BS.ByteString
marksPdf f style = do
  b <- buildMarks f (Just style)
  assertEqual "no errors" [] (map diagCode (bErrors b))
  maybe (assertFailure "no PDF") pure (bPdf b)

-- | The A5 page of horizontalStyle with 3mm of bleed.
bleedStyle :: BS.ByteString
bleedStyle = replaceIn "size = \"A5\"\n" "size = \"A5\"\nbleed = \"3mm\"\n" horizontalStyle

-- | The value of a page box, as written.
boxOf :: BS.ByteString -> BS.ByteString -> BS.ByteString
boxOf name pdf = BC.takeWhile (/= ']') (BS.drop (BS.length name + 3) (snd (BS.breakSubstring ("/" <> name <> " [") pdf)))

-- | A rectangle as a page box is written.
boxText :: Rect -> BS.ByteString
boxText (Rect x y w h) = BC.unwords [TE.encodeUtf8 (spToPt v) | v <- [x, y, x + w, y + h]]

-- | The trimmed size of the A5 page of horizontalStyle.
a5Size :: IO (Sp, Sp)
a5Size = case parseStyle (FileId 0) (TE.decodeUtf8 horizontalStyle) of
  Right s -> either (assertFailure . show) (pure . pgPageSize) (pageGeometry (FileId 0) False s)
  Left ds -> assertFailure (show ds)

-- | How many times a needle occurs.
countIn :: BS.ByteString -> BS.ByteString -> Int
countIn needle hay = case BS.breakSubstring needle hay of
  (_, rest) | BS.null rest -> 0
  (_, rest) -> 1 + countIn needle (BS.drop (BS.length needle) rest)

marksTests :: [TestTree]
marksTests =
  [ testCase "no bleed and no marks: the three boxes are the same and nothing is moved" $ do
      pdf <- marksPdf id horizontalStyle
      boxOf "MediaBox" pdf @?= boxOf "TrimBox" pdf
      boxOf "MediaBox" pdf @?= boxOf "BleedBox" pdf
      streams <- inflateAll pdf
      assertBool "no cm" (not (any ("q 1 0 0 1 " `BS.isPrefixOf`) streams)),
    testCase "3mm of bleed and Japanese marks: the boxes of the sheet, moved content and registration marks" $ do
      pdf <- marksPdf (\o -> o {optMarks = JapaneseMarks}) bleedStyle
      (w, h) <- a5Size
      let s = P.sheet (Just P.Japanese) 557314 (w, h)
      boxOf "MediaBox" pdf @?= boxText (P.shMedia s)
      boxOf "TrimBox" pdf @?= boxText (P.shTrim s)
      boxOf "BleedBox" pdf @?= boxText (P.shBleed s)
      streams <- inflateAll pdf
      assertBool "moved" (any (\st -> "q 1 0 0 1 " `BS.isPrefixOf` st && "/Reg cs 1 scn" `BS.isInfixOf` st) streams)
      assertBool "no CMYK 100%" (not (any ("1 1 1 1 k" `BS.isInfixOf`) streams))
      qpdfCheck pdf,
    testCase "Japanese marks: one Separation, of the colorant All, in the resources (ADR 0007)" $ do
      pdf <- marksPdf (\o -> o {optMarks = JapaneseMarks}) bleedStyle
      streams <- inflateAll pdf
      countIn "/Separation" (BS.concat (pdf : streams)) @?= 1
      assertBool "All" ("/ColorSpace << /Reg [/Separation /All /DeviceCMYK " `BS.isInfixOf` pdf),
    testCase "no marks: no Separation (ADR 0007)" $ do
      pdf <- marksPdf (\o -> o {optMarks = NoMarks}) bleedStyle
      streams <- inflateAll pdf
      assertBool "Separation" (not (any ("/Separation" `BS.isInfixOf`) (pdf : streams))),
    testCase "with marks, text in a swatch stays DeviceCMYK (ADR 0007)" $ do
      let style = bleedStyle <> "\n[color.swatches]\naccent = { cmyk = [0, 80, 100, 0] }\n"
      b <- buildMarksWith "前[color accent: 赤い語]後\n" (\o -> o {optMarks = JapaneseMarks}) (Just style)
      assertEqual "no errors" [] (map diagCode (bErrors b))
      pdf <- maybe (assertFailure "no PDF") pure (bPdf b)
      streams <- inflateAll pdf
      assertBool "text in k" (any ("0 0.8 1 0 k" `BS.isInfixOf`) streams)
      assertBool "marks" (any ("/Reg cs 1 scn" `BS.isInfixOf`) streams),
    testCase "3mm of bleed without marks: the MediaBox is the BleedBox, the TrimBox inside" $ do
      pdf <- marksPdf id bleedStyle
      (w, h) <- a5Size
      boxOf "MediaBox" pdf @?= boxOf "BleedBox" pdf
      boxOf "TrimBox" pdf @?= boxText (Rect 557314 557314 w h)
  ]
    <> englishTemplateTests
    <> [ testCase "Golem ADR 0332 M1: Japanese marks without bleed report the positive length" $ do
           b <- buildMarks (\o -> o {optMarks = JapaneseMarks}) (Just horizontalStyle)
           map diagCode (bErrors b) @?= [DiagnosticCode "G07002"]
           map diagMessage (bErrors b) @?= ["日本式のトンボには塗り足しが要ります。style.toml の [page] の bleed に 0 より大きい長さを書いてください"]
           [(fmap siPath (Map.lookup (spanFile (diagSpan d)) (bSources b)), spanStart (diagSpan d)) | d <- bErrors b] @?= [(Just "style.toml", 0)]
           bPdf b @?= Nothing
           w <- buildMarks (\o -> o {optMarks = WesternMarks}) (Just horizontalStyle)
           map diagCode (bErrors w) @?= []
           assertBool "Western PDF" (isJust (bPdf w)),
         testCase "without style.toml, G07002 is at the top of manifest.toml" $ do
           b <- buildMarks (\o -> o {optMarks = JapaneseMarks}) Nothing
           [(fmap siPath (Map.lookup (spanFile (diagSpan d)) (bSources b)), spanStart (diagSpan d)) | d <- ofCode "G07002" b] @?= [(Just "manifest.toml", 0)],
         testCase "Japanese marks without bleed are not G07002 when PDF is not a target" $ do
           b <- buildMarks (\o -> o {optMarks = JapaneseMarks, optTargets = Just [TargetHtml]}) (Just horizontalStyle)
           map diagCode (bErrors b) @?= []
           assertBool "HTML" (any (".html" `isSuffixOf`) (bWritten b)),
         testCase "golem check with Japanese marks and no bleed is G07002 and writes nothing" $ do
           b <- buildMarks (\o -> o {optMarks = JapaneseMarks, optTargets = Nothing, optCheckOnly = True}) (Just horizontalStyle)
           map diagCode (bErrors b) @?= [DiagnosticCode "G07002"]
           bBuildDir b @?= False,
         testCase "bleed in style.toml changes the instance ID" $ do
           a <- marksPdf id horizontalStyle
           b <- marksPdf id bleedStyle
           assertBool "instance" (snd (pdfIds a) /= snd (pdfIds b)),
         testCase "--marks and --profile change the instance ID, not the document ID" $ do
           none <- marksPdf id bleedStyle
           japanese <- marksPdf (\o -> o {optMarks = JapaneseMarks}) bleedStyle
           prod <- marksPdf (\o -> o {optProfile = Prod}) bleedStyle
           fst (pdfIds none) @?= fst (pdfIds japanese)
           assertBool "marks" (snd (pdfIds none) /= snd (pdfIds japanese))
           assertBool "profile" (snd (pdfIds none) /= snd (pdfIds prod)),
         testCase "a page size by dimensions is the TrimBox (golem-project ADR 0005)" $ do
           pdf <- marksPdf id (replaceIn "size = \"A5\"\n" "size = { width = \"396pt\", height = \"612pt\" }\n" horizontalStyle)
           boxOf "TrimBox" pdf @?= "0 0 396 612",
         testCase "golem check rejects a page size outside the table (golem-project ADR 0005)" $ do
           b <- buildMarks (\o -> o {optTargets = Nothing, optCheckOnly = True}) (Just (replaceIn "size = \"A5\"\n" "size = \"148mm x 210mm\"\n" horizontalStyle))
           map diagCode (bErrors b) @?= [DiagnosticCode "G03017"],
         testCase "with marks and bleed, two builds give the same bytes" $ do
           a <- marksPdf (\o -> o {optMarks = JapaneseMarks}) bleedStyle
           b <- marksPdf (\o -> o {optMarks = JapaneseMarks, optParallel = False}) bleedStyle
           a @?= b
       ]

-- | The x of each glyph of a size, as numbers.
glyphXs :: BS.ByteString -> BS.ByteString -> [Double]
glyphXs size content = [read (BC.unpack (dX d)) | d <- drawnGlyphs content, dSize d == size]

-- | The style of the tests of the reading style of ruby, with character styles for it and a [composition.ruby] setting (docs/adr/0369).
readingStyleToml :: BS.ByteString -> BS.ByteString
readingStyleToml name =
  horizontalStyle
    <> fakeBody
    <> "\n[fonts.gothic]\nja = \"fonts/w.otf\"\n\n[color.swatches]\nred = { cmyk = [0, 100, 100, 0] }\n"
    <> "\n[character-styles.accent]\ncolor = \"red\"\n\n[character-styles.large]\nsize = \"8pt\"\n\n[character-styles.wide]\nsize = \"0.8zw\"\n"
    <> "\n[character-styles.heavy]\nsynthetic-bold = true\n\n[character-styles.gothic]\nfont = \"gothic\"\n\n[character-styles.loud]\ncolor = \"red\"\nsize = \"1.2zw\"\nfont = \"gothic\"\n"
    <> (if BS.null name then "" else "\n[composition.ruby]\nreading-style = \"" <> name <> "\"\n")

-- | The boxes of the lines of a source in 'readingStyleToml': the text, the look and the looks of the base characters.
readingBoxes :: BS.ByteString -> T.Text -> IO [(T.Text, Look, [Look])]
readingBoxes name source = do
  (_, pl) <- layoutOk (readingStyleToml name) source fakeFontFiles
  pure [(bcText c, bcLook c, bcBaseLooks c) | sl <- Map.elems (plLines pl), Box _ c <- lineItems (slLine sl), not (T.null (bcText c))]

-- | The ruby boxes of 'readingBoxes': their width and their look.
rubyBoxes :: BS.ByteString -> T.Text -> IO [(Sp, Look)]
rubyBoxes name source = do
  (_, pl) <- layoutOk (readingStyleToml name) source fakeFontFiles
  pure [(w, bcLook c) | sl <- Map.elems (plLines pl), Box w c <- lineItems (slLine sl), "|" `T.isInfixOf` bcText c]

-- | The glyphs drawn for a source in 'readingStyleToml', and the content streams.
readingDrawn :: BS.ByteString -> T.Text -> IO ([Drawn], BS.ByteString)
readingDrawn name source = do
  content <- BS.concat <$> (miniPdf fakeProvider True (readingStyleToml name) source fakeFontFiles >>= inflateAll)
  pure (drawnGlyphs content, content)

-- | The sizes the glyph of a character is drawn in.
drawnSizes :: Char -> [Drawn] -> [BS.ByteString]
drawnSizes ch ds = [dSize d | d <- ds, dGlyph d == fromEnum ch]

rubyTests :: [TestTree]
rubyTests =
  [ testCase "root ADR 0379 I1, root ADR 0369 I1: reading styles preserve base characters across regrouping" $
      {- every reading style (colour, size absolute and in zw, synthetic bold,
      font, all of them) on mono and group ruby, ruby with a character style
      in the base or around it, and ruby in a paragraph long enough to break -}
      forM_ ["accent", "large", "wide", "heavy", "gothic", "loud"] $ \name ->
        forM_
          [ "[ruby かん: 漢]字\n",
            "[ruby さみだれ: 五月雨]が降る。\n",
            "[ruby かん: 漢][ruby じ: 字]を読む。\n",
            "前[ruby かんじ: [strong: 漢]字]後\n",
            "[strong: [ruby かん: 漢]]字\n",
            T.replicate 12 "[ruby かん: 漢]字" <> "\n"
          ]
          $ \source -> do
            let clearRuby lk = lk {lkRubyReading = Nothing, lkRubyOptions = defaultRubyOptions, lkRubyOtherReading = Nothing}
                bases = concatMap (\(text, lk, looks) -> [(ch, clearRuby look) | (ch, look) <- zip (T.unpack (T.takeWhile (/= '|') text)) (if null looks then repeat lk else looks)])
            plain <- readingBoxes "" source
            styled <- readingBoxes name source
            assertBool (show (name, source)) (any (\(t, _, _) -> "|" `T.isInfixOf` t) plain)
            assertEqual (show (name, source)) (bases plain) (bases styled)
            (plainDrawn, _) <- readingDrawn "" source
            (styledDrawn, _) <- readingDrawn name source
            let baseGlyphs ds = [(dGlyph d, dFont d, dSize d) | d <- ds, dGlyph d `notElem` map fromEnum ("かんじさみだれ" :: String)]
            assertEqual (show (name, source)) (sort (baseGlyphs plainDrawn)) (sort (baseGlyphs styledDrawn)),
    testCase "root ADR 0379 I1: PDF line edges keep the reading inside and align the base" $ do
      (plain, _) <- readingDrawn "" "漢字\n"
      (start, _) <- readingDrawn "" "[ruby かなかな: 漢]字\n"
      (final, _) <- readingDrawn "" "漢[ruby かなかな: 字]\n"
      let xs ch ds = [ptToRational (dX d) | d <- ds, dGlyph d == fromEnum ch]
      xs '漢' start @?= xs '漢' plain
      assertBool "no reading outside the start" (minimum (xs 'か' start <> xs 'な' start) >= minimum (xs '漢' start))
      maximum (xs '字' final) + 10 @?= maximum (xs 'な' final) + 5,
    testCase "root ADR 0379 I1: inline size overrides reading-style and uses the nominal size in scripts" $ do
      (styled, _) <- readingDrawn "large" "[ruby か size=0.75zw: 漢]字\n"
      drawnSizes 'か' styled @?= ["7.5"]
      (script, _) <- readingDrawn "" "[style superscript: [ruby か size=0.75zw: 漢]]字\n"
      drawnSizes 'か' script @?= ["7.5"],
    testCase "root ADR 0379 I1: both readings use the inline size on opposite sides" $ do
      (ds, _) <- readingDrawn "" "[ruby か other=な size=0.75zw: 漢]字\n"
      drawnSizes 'か' ds @?= ["7.5"]
      drawnSizes 'な' ds @?= ["7.5"]
      let ys ch = [ptToRational (dY d) | d <- ds, dGlyph d == fromEnum ch]
      case (ys 'か', ys '漢', ys 'な') of
        ([beforeY], [baseY], [afterY]) -> assertBool "opposite sides of base" ((beforeY - baseY) * (afterY - baseY) < 0)
        other -> assertFailure (show other),
    testCase "ADR 0369 I1: inv1_ruby_reading_style_case_1" $ do
      -- no reading style: half the base, in the font and the colour around
      boxes <- rubyBoxes "" "[ruby か: 漢]字\n"
      [(lkSize r, lkColor r, lkFace r) | r <- map (readingLook . snd) boxes] @?= [(5 * pt, Nothing, "body")]
      (ds, _) <- readingDrawn "" "[ruby か: 漢]字\n"
      drawnSizes 'か' ds @?= ["5"],
    testCase "ADR 0369 I1: inv1_ruby_reading_style_case_2" $ do
      -- a colour alone: half the base, in the colour of the style and the font around
      boxes <- rubyBoxes "accent" "[ruby か: 漢]字\n"
      [(lkSize r, lkColor r, lkFace r) | r <- map (readingLook . snd) boxes] @?= [(5 * pt, Just "red", "body")]
      (ds, content) <- readingDrawn "accent" "[ruby か: 漢]字\n"
      drawnSizes 'か' ds @?= ["5"]
      assertBool "red" ("0 1 1 0 k" `BS.isInfixOf` content)
      (_, plainContent) <- readingDrawn "" "[ruby か: 漢]字\n"
      assertBool "not red" (not ("0 1 1 0 k" `BS.isInfixOf` plainContent)),
    testCase "ADR 0369 I1: inv1_ruby_reading_style_case_3" $ do
      -- a size: that size; zw is counted in the size of the base
      forM_ ["large", "wide"] $ \name -> do
        boxes <- rubyBoxes name "[ruby か: 漢]字\n"
        [lkSize (readingLook lk) | (_, lk) <- boxes] @?= [8 * pt]
        (ds, _) <- readingDrawn name "[ruby か: 漢]字\n"
        drawnSizes 'か' ds @?= ["8"]
        drawnSizes '漢' ds @?= ["10"],
    testCase "ADR 0369: the reading is placed by its advances in its own size" $ do
      -- two 5pt kana fit the base of 10pt; two of 8pt make the box 16pt between kanji
      plain <- rubyBoxes "" "漢[ruby かな: 字]漢\n"
      large <- rubyBoxes "large" "漢[ruby かな: 字]漢\n"
      map fst plain @?= [10 * pt]
      map fst large @?= [16 * pt]
      (ds, _) <- readingDrawn "large" "漢[ruby かな: 字]漢\n"
      drawnSizes 'か' ds @?= ["8"]
      drawnSizes 'な' ds @?= ["8"],
    testCase "ADR 0369: a file that defines the reading style with @style-def sets its readings in that definition" $ do
      boxes <- rubyBoxes "large" "@style-def character large size=\"6pt\"\n\n[ruby か: 漢]字\n"
      [lkSize (readingLook lk) | (_, lk) <- boxes] @?= [6 * pt],
    testCase "ADR 0370 I1: the tracking after a ruby box moves neither its base nor its reading, and the next character by the tracking once" $ do
      {- mono and group ruby, with a reading longer than the base, one that
      overhangs the kana around it, and one that fits; in a character style
      of tracking 200 (2pt at 10pt) -}
      let toml = readingStyleToml "" <> "\n[character-styles.spaced]\ntracking = 200\n"
          drawn source = drawnGlyphs . BS.concat <$> (miniPdf fakeProvider True toml source fakeFontFiles >>= inflateAll)
          xOf ds ch = [read (BC.unpack (dX d)) :: Double | d <- ds, dGlyph d == fromEnum ch]
          relative ds first chars = [x - x0 | x0 <- take 1 (xOf ds first), ch <- chars, x <- xOf ds ch]
      forM_ [("漢", "かんじ", "字"), ("漢", "かんじ", "あ"), ("漢", "か", "字"), ("五月雨", "さみだれ", "が")] $ \(base, reading, next) -> do
        let ruby = "[ruby " <> reading <> ": " <> base <> "]"
        plain <- drawn ("い" <> ruby <> next <> "\n")
        spaced <- drawn ("い[style spaced: " <> ruby <> "]" <> next <> "\n")
        let inside ds = relative ds (T.head base) (T.unpack (T.tail base) <> T.unpack reading)
        assertBool (T.unpack base) (not (null (inside plain)))
        assertEqual (T.unpack base) (inside plain) (inside spaced)
        assertEqual (T.unpack base) (map (+ 2) (relative plain (T.head base) (T.unpack next))) (relative spaced (T.head base) (T.unpack next)),
    testCase "ADR 0369: a font of the reading style is the font of the reading alone" $ do
      boxes <- rubyBoxes "gothic" "[ruby か: 漢]字\n"
      [(lkFace lk, lkFace (readingLook lk)) | (_, lk) <- boxes] @?= [("body", "gothic")],
    testCase "the reading of a group ruby is drawn where placeRuby puts it" $ do
      let source = "[ruby さみだれ: 五月雨]が降る。\n"
          drawnAt align = do
            content <- miniPdf fakeProvider True (horizontalStyle <> "\n[composition.ruby]\ngroup-align = \"" <> align <> "\"\n") source [] >>= fmap BS.concat . inflateAll
            pure [dX d | d <- drawnGlyphs content, dSize d == "5"]
          expected a =
            let style = RubyStyle a a a 0 True 0
             in [rpReading (placeRuby style GroupRuby (replicate 3 (10 * pt)) (replicate 4 (5 * pt)) (0, 0))]
      geom <- either (assertFailure . show) pure (parseStyle (FileId 0) (TE.decodeUtf8 horizontalStyle) >>= pageGeometry (FileId 0) False)
      let ta = typeAreaFor geom 1
          xsOf ps = [TE.encodeUtf8 (spToPt (rectX ta + p)) | p <- ps]
      spaced <- drawnAt "1:2:1"
      centred <- drawnAt "center"
      [spaced] @?= map xsOf (expected Align121)
      [centred] @?= map xsOf (expected AlignCenter)
      assertBool "different" (spaced /= centred),
    testCase "bold on the second base character: that glyph alone is synthetic bold (golem-layout ADR 0011)" $ do
      runs <- miniPdf fakeProvider True horizontalStyle "[ruby かんじ: 漢[bold: 字]]\n" [] >>= fmap (strokeRuns . BS.concat) . inflateAll
      widthsOf '字' runs @?= [Just "0.125"]
      widthsOf '漢' runs @?= [Nothing]
      widthsOf 'か' runs @?= [Nothing],
    testCase "a colour on the first base character: set before that glyph, the reading in the default colour (golem-layout ADR 0011)" $ do
      content <- miniPdf fakeProvider True (horizontalStyle <> "\n[color.swatches]\naccent = { cmyk = [0, 80, 100, 0] }\n") "[ruby かんじ: [color accent: 漢]字]\n" [] >>= fmap BS.concat . inflateAll
      let (before, coloured) = BS.breakSubstring "0 0.8 1 0 k" content
          inside = fst (BS.breakSubstring "\nQ\n" coloured)
      assertBool "coloured" (not (BS.null coloured))
      assertBool (show inside) ("<6F22>" `BS.isInfixOf` inside)
      assertBool (show inside) (not ("<5B57>" `BS.isInfixOf` inside) && not ("<304B>" `BS.isInfixOf` inside))
      assertBool "the reading is drawn outside" ("<304B>" `BS.isInfixOf` (before <> BS.drop (BS.length inside) coloured)),
    testCase "a base character 1.5 times the size: the reading's baseline is 1.5 s above the base (golem-layout ADR 0011)" $ do
      content <- miniPdf fakeProvider True (horizontalStyle <> "\n[character-styles.big]\nsize = \"1.5zw\"\n") "[ruby かんじ: [style big: 漢]字]\n" [] >>= fmap BS.concat . inflateAll
      let ds = drawnGlyphs content
          ysOf c = nub [read (BC.unpack (dY d)) :: Double | d <- ds, dGlyph d == fromEnum c]
      ysOf '漢' @?= ysOf '字'
      case (ysOf '漢', ysOf 'か') of
        ([base], [reading]) -> assertBool (show (base, reading)) (abs (reading - base - 15) < 0.001)
        other -> assertFailure (show other)
      [dSize d | d <- ds, dGlyph d == fromEnum '漢'] @?= ["15"],
    testCase "a regex style matching part of a ruby base sets the match in its role (golem-layout ADR 0011)" $ do
      let style = pdfStyle <> fakeBody <> "\n[fonts.heading]\nja = \"fonts/h.otf\"\nlatin = \"fonts/h.otf\"\n\n[character-styles.n]\nfont = \"heading\"\n\n[paragraph-styles.body]\nregex-styles = [{ pattern = '[0-9]+', style = \"n\" }]\n"
          fontsOf content c = nub [dFont d | d <- drawnGlyphs content, dGlyph d == fromEnum c]
      styled <- miniPdf fakeProvider True style "[ruby とうきょう: 東京12]へ\n" fakeFontFiles >>= fmap BS.concat . inflateAll
      plain <- miniPdf fakeProvider True (pdfStyle <> fakeBody <> "\n[fonts.heading]\nja = \"fonts/h.otf\"\nlatin = \"fonts/h.otf\"\n") "[ruby とうきょう: 東京12]へ\n" fakeFontFiles >>= fmap BS.concat . inflateAll
      -- 2, not 1: the folio draws a 1 in the body role
      (fontsOf styled '2', fontsOf plain '2') @?= (["/F2"], ["/F1"])
      fontsOf styled '東' @?= fontsOf plain '東',
    testCase "a ruby at the line start does not stick out of the type area" $ do
      let source = T.replicate 12 "あ" <> "[ruby あいう: 字]の" <> T.replicate 6 "あ" <> "\n"
      content <- miniPdf fakeProvider True horizontalStyle source [] >>= fmap BS.concat . inflateAll
      geom <- either (assertFailure . show) pure (parseStyle (FileId 0) (TE.decodeUtf8 horizontalStyle) >>= pageGeometry (FileId 0) False)
      let left = read (T.unpack (spToPt (rectX (typeAreaFor geom 1)))) :: Double
          xs = glyphXs "5" content
      length xs @?= 3
      assertBool (show (left, xs)) (all (>= left - 0.001) xs)
      assertBool (show (left, xs)) (any (\x -> abs (x - left) < 0.001) xs),
    testCase "HTML: mono ruby has class mono; the style sheet sets ruby-align" $ do
      (page, css') <- htmlMini horizontalStyle "[ruby くみ: 組][ruby はん: 版]と[ruby さみだれ: 五月雨]と[ruby じ: 字]\n"
      assertBool (T.unpack page) ("<ruby class=\"mono\">組<rp>" `T.isInfixOf` page)
      assertBool (T.unpack page) ("<ruby>五月雨<rp>" `T.isInfixOf` page)
      assertBool (T.unpack page) ("<ruby class=\"mono\">字<rp>" `T.isInfixOf` page)
      assertBool (T.unpack css') ("ruby { ruby-align: space-around; }" `T.isInfixOf` css')
      assertBool (T.unpack css') ("rt { ruby-align: space-around; }" `T.isInfixOf` css')
      assertBool (T.unpack css') ("ruby.mono rt { ruby-align: center; }" `T.isInfixOf` css')
      (_, css2) <- htmlMini (horizontalStyle <> "\n[composition.ruby]\ngroup-align = \"0:1:0\"\n") "[ruby さみだれ: 五月雨]\n"
      assertBool (T.unpack css2) ("rt { ruby-align: space-between; }" `T.isInfixOf` css2)
  ]

-- | Reports whether the qpdf checks of 'qpdfCheck' run: SKIP without qpdf.
qpdfInstalled :: TestTree
qpdfInstalled =
  needsTool "qpdf" (findExecutable "qpdf") $ \qpdf ->
    testCase "qpdf is installed for the structure checks of the PDFs" $
      qpdf >>= \exe -> assertBool exe (not (null exe))

-- | The Japanese subset of golem-font's tests, which lacks some characters of the sample.
subsetJa :: FilePath
subsetJa = "../golem-font/test/fonts/SourceHanSans-Regular_subset.otf"

{- | The sample with the fonts and the page of scripts/determinism.sh: the
given Japanese font and Source Sans Pro (docs/adr 0081).
-}
withMissingGlyphs :: FilePath -> (FilePath -> IO a) -> IO a
withMissingGlyphs ja act = withSystemTempDirectory "golem-driver" $ \tmp -> do
  copyTree fixture tmp
  createDirectoryIfMissing True (tmp </> "fonts")
  copyFile ja (tmp </> "fonts/ja.otf")
  copyFile "../golem-font/test/fonts/SourceSansPro-Regular.otf" (tmp </> "fonts/latin.otf")
  copyFile "../../scripts/determinism/pdf-style.toml" (tmp </> "style.toml")
  act tmp

{- | The G08100 of a build: the severity, the code point, the count and the
file and line (from 1) of each.
-}
g08100 :: BuildResult -> [(Severity, T.Text, Integer, (FilePath, Int))]
g08100 r =
  [ (diagSeverity d, cp, n, (maybe "?" siPath si, maybe 0 (\i -> lcLine (offsetToLineCol (siLines i) (spanStart (diagSpan d))) + 1) si))
  | d <- brDiagnostics r,
    diagCode d == DiagnosticCode "G08100",
    let si = Map.lookup (spanFile (diagSpan d)) (brSources r)
        cp = case lookup "code-point" (diagFacts d) of
          Just (FactText t) -> t
          _ -> ""
        n = case lookup "count" (diagFacts d) of
          Just (FactInt i) -> i
          _ -> 0
  ]

-- | The fixture with the test fonts of golem-font as the body font.
buildRealPdf :: Bool -> IO BS.ByteString
buildRealPdf parallel = withSystemTempDirectory "golem-driver" $ \tmp -> do
  copyTree fixture tmp
  createDirectoryIfMissing True (tmp </> "fonts")
  copyFile "../golem-font/test/fonts/SourceHanSans-Regular_subset.otf" (tmp </> "fonts/ja.otf")
  copyFile "../golem-font/test/fonts/SourceSansPro-Regular.otf" (tmp </> "fonts/latin.otf")
  BS.writeFile (tmp </> "style.toml") (pdfStyle <> "\n[fonts.body]\nja = \"fonts/ja.otf\"\nlatin = \"fonts/latin.otf\"\n")
  r <- build (defaultOptions tmp) {optTargets = Just [TargetPdf], optParallel = parallel}
  assertEqual "no errors" [] (map diagCode (filter isError (brDiagnostics r)))
  -- the PDF, then pages.json (docs/adr ADR 0195)
  case brWritten r of
    [path, _] -> BS.readFile path
    other -> assertFailure (show other)

buildPdf :: Bool -> IO BS.ByteString
buildPdf parallel = withSystemTempDirectory "golem-driver" $ \tmp -> do
  copyTree fixture tmp
  writeStyleWithFont tmp pdfStyle
  r <- build (defaultOptions tmp) {optTargets = Just [TargetPdf], optFonts = FontProvider (\_ _ _ _ -> pure (Right fakeFonts)), optParallel = parallel}
  assertEqual "no errors" [] (map diagCode (filter isError (brDiagnostics r)))
  -- the PDF, then pages.json (docs/adr ADR 0195)
  case brWritten r of
    [path, _] -> BS.readFile path
    other -> assertFailure (show other)

{- | The font resources of a PDF: each name (such as @/F1@) with its Type0
font dictionary and the inflated ToUnicode stream.
-}
fontResources :: BS.ByteString -> IO [(BS.ByteString, BS.ByteString, BS.ByteString)]
fontResources pdf = do
  let objectBody n = fst (BS.breakSubstring "\nendobj" (snd (BS.breakSubstring ("\n" <> BC.pack (show n) <> " 0 obj\n") pdf)))
      refAfter key body = case BC.words (snd (BS.breakSubstring key body)) of
        (_ : n : "0" : "R" : _) -> Just (read (BC.unpack n) :: Int)
        _ -> Nothing
      fontDict = fst (BS.breakSubstring ">>" (BS.drop (BS.length "/Font <<") (snd (BS.breakSubstring "/Font <<" pdf))))
      names = [(name, read (BC.unpack n) :: Int) | (name, n, "0", "R") <- quads (BC.words fontDict), "/F" `BS.isPrefixOf` name]
      quads (a : b : c : d : rest) = (a, b, c, d) : quads rest
      quads _ = []
  mapM
    ( \(name, n) -> do
        let dict = objectBody n
        cmap <- case refAfter "/ToUnicode" dict of
          Just m -> BS.concat <$> inflateAll (objectBody m <> "\nendobj")
          Nothing -> pure ""
        pure (name, dict, cmap)
    )
    names

-- | The glyph of a character in Noto Serif JP, shaped horizontally or vertically: its id and its code in the PDF.
notoGlyph :: LoadedFonts -> Bool -> Char -> IO (Int, Int)
notoGlyph fonts v c = case lfShape fonts (Shaping "body" v [] False) (T.singleton c) of
  [g] -> pure (shGlyph g, lfCode fonts (shFace g) (shGlyph g))
  other -> assertFailure (show other)

-- | A PDF of a source with Noto Serif JP as the body font, and its glyphs drawn.
kentenDrawn :: BS.ByteString -> T.Text -> IO [Drawn]
kentenDrawn style source = do
  noto <- notoBytes
  pdf <- miniPdf golemFontProvider True (style <> "\n[fonts.body]\nja = \"fonts/noto.otf\"\n") source [("fonts/noto.otf", noto)]
  drawnGlyphs . BS.concat <$> inflateAll pdf

{- | The centre of the ink box of a drawn glyph of a glyph id: horizontal,
or in a vertical font (origin at (500, 880) of the glyph).
-}
inkCentre :: LoadedFonts -> Bool -> Int -> Drawn -> IO (Rational, Rational)
inkCentre fonts v gid d = case lfInkBox fonts 0 gid of
  Just (x0, y0, x1, y1) ->
    let size = ptToRational (dSize d)
        (ox, oy) = if v then (1 / 2, 88 / 100) else (0, 0)
     in pure (ptToRational (dX d) + size * ((x0 + x1) / 2 - ox), ptToRational (dY d) + size * ((y0 + y1) / 2 - oy))
  Nothing -> assertFailure ("no ink box of glyph " <> show gid)

kentenTests :: [TestTree]
kentenTests =
  [ testCase "the ink box of a glyph in em" $ do
      fonts <- notoFonts
      (kan, _) <- notoGlyph fonts False '漢'
      lfInkBox fonts 0 kan @?= Just (36 / 1000, -(78 / 1000), 974 / 1000, 836 / 1000),
    testCase "horizontal: the sesame dot, half the size, centred above the em box" $ do
      fonts <- notoFonts
      (_, kan) <- notoGlyph fonts False '漢'
      (dotId, dot) <- notoGlyph fonts False '\xFE45'
      drawn <- kentenDrawn horizontalStyle "[kenten: 漢]\n"
      case ([d | d <- drawn, dGlyph d == kan], [d | d <- drawn, dGlyph d == dot]) of
        ([base], [mark]) -> do
          let s = ptToRational (dSize base)
              c = lfEmBoxCentral fonts 0
          ptToRational (dSize mark) @?= s / 2
          (cx, cy) <- inkCentre fonts False dotId mark
          let ex = ptToRational (dX base) + s / 2
              ey = ptToRational (dY base) + (c + 1 / 2) * s + s / 4
          assertBool (show (fromRational cx :: Double, fromRational ex :: Double)) (abs (cx - ex) < 1 / 100)
          assertBool (show (fromRational cy :: Double, fromRational ey :: Double)) (abs (cy - ey) < 1 / 100)
        other -> assertFailure (show other),
    testCase "vertical: the mark right of the centre line by 3s/4, s/2 down from the start of the box" $ do
      fonts <- notoFonts
      (_, kan) <- notoGlyph fonts True '漢'
      (dotId, dot) <- notoGlyph fonts True '\xFE45'
      drawn <- kentenDrawn pdfStyle "[kenten: 漢]\n"
      case ([d | d <- drawn, dGlyph d == kan], [d | d <- drawn, dGlyph d == dot]) of
        ([base], [mark]) -> do
          let s = ptToRational (dSize base)
          ptToRational (dSize mark) @?= s / 2
          (cx, cy) <- inkCentre fonts True dotId mark
          let ex = ptToRational (dX base) + 3 * s / 4
              ey = ptToRational (dY base) - s / 2
          assertBool (show (fromRational cx :: Double, fromRational ex :: Double)) (abs (cx - ex) < 1 / 100)
          assertBool (show (fromRational cy :: Double, fromRational ey :: Double)) (abs (cy - ey) < 1 / 100)
        other -> assertFailure (show other),
    testCase "shape=triangle draws U+25B2" $ do
      fonts <- notoFonts
      (_, tri) <- notoGlyph fonts False '\x25B2'
      drawn <- kentenDrawn horizontalStyle "[kenten shape=triangle: 漢]\n"
      length [d | d <- drawn, dGlyph d == tri] @?= 1,
    testCase "the default shape of style.toml: open-circle draws U+25CB" $ do
      fonts <- notoFonts
      (_, circle) <- notoGlyph fonts False '\x25CB'
      (_, sesame) <- notoGlyph fonts False '\xFE45'
      drawn <- kentenDrawn (horizontalStyle <> "\n[composition]\nkenten = \"open-circle\"\n") "[kenten: 漢字]\n"
      length [d | d <- drawn, dGlyph d == circle] @?= 2
      length [d | d <- drawn, dGlyph d == sesame] @?= 0,
    testCase "an opening bracket in kenten is where it is without kenten, with no mark" $ do
      fonts <- notoFonts
      (_, bracket) <- notoGlyph fonts False '「'
      (_, sesame) <- notoGlyph fonts False '\xFE45'
      with <- kentenDrawn horizontalStyle "[kenten: 「字」]\n"
      without <- kentenDrawn horizontalStyle "「字」\n"
      [(dX d, dY d) | d <- with, dGlyph d == bracket] @?= [(dX d, dY d) | d <- without, dGlyph d == bracket]
      length [d | d <- with, dGlyph d == sesame] @?= 1,
    testCase "G08009: the Japanese font has no kenten character; once per role and shape, no PDF" $ do
      (sans, _) <- realLatinFonts
      (errs, pdf) <- buildMini golemFontProvider True (horizontalStyle <> "\n[fonts.body]\nja = \"fonts/sans.otf\"\n") "[kenten: 漢]と[kenten: 字]\n" [("fonts/sans.otf", sans)]
      errs @?= [DiagnosticCode "G08009"]
      pdf @?= Nothing,
    testCase "G08009: the message names the role, the shape and the character" $ do
      (sans, _) <- realLatinFonts
      n <- buildNotified [("manifest.toml", miniManifest), ("style.toml", horizontalStyle <> "\n[fonts.body]\nja = \"fonts/sans.otf\"\n"), ("a.gm", TE.encodeUtf8 "[kenten shape=open-sesame: 漢]\n"), ("fonts/sans.otf", sans)] (\o -> o {optFonts = golemFontProvider})
      [(c, diagMessage d) | d <- nDiagnostics n, let DiagnosticCode c = diagCode d, c == "G08009"]
        @?= [("G08009", "役割 body の和文の書体に圏点の形 open-sesame の字（U+FE46）がありません")],
    testCase "root ADR 0482 I5: note-free code captions retain their existing notice scope" $
      forM_ ["[ruby じ: [kenten: 字]]", "ab[shy]。"] $ \caption -> do
        let src = "# 章\n\n@caption " <> caption <> "\n```text\ncode\n```\n"
        n <- buildNotified ([("manifest.toml", miniManifest), ("style.toml", withBodyFont horizontalStyle <> "\n[fonts.code]\nlatin = \"fonts/w.otf\"\n"), ("a.gm", TE.encodeUtf8 src)] <> fakeFontFiles) id
        nDiagnostics n @?= []
        assertBool "the PDF" (any ((".pdf" `isSuffixOf`) . fst) (nOutputs n)),
    testCase "G07045: kenten in a ruby base is a notice; the PDF is written" $
      forM_ [("[ruby かん: [kenten: 漢]]\n", 14)] $ \(src, at) -> do
        n <- buildNotified ([("manifest.toml", miniManifest), ("style.toml", withBodyFont horizontalStyle), ("a.gm", TE.encodeUtf8 src)] <> fakeFontFiles) id
        [(c, diagSeverity d, spanStart (diagSpan d)) | d <- nDiagnostics n, let { DiagnosticCode c = diagCode d }, c == "G07045"] @?= [("G07045", Notice, at)]
        assertBool "the PDF" (any ((".pdf" `isSuffixOf`) . fst) (nOutputs n)),
    testCase "root ADR 0379 I1: outside kenten follows both readings without G07045" $ do
      n <- buildNotified ([("manifest.toml", miniManifest), ("style.toml", withBodyFont horizontalStyle), ("a.gm", TE.encodeUtf8 "[kenten shape=dot: [ruby か other=な: 漢]]\n")] <> fakeFontFiles) id
      [c | d <- nDiagnostics n, let { DiagnosticCode c = diagCode d }, c == "G07045"] @?= []
      assertBool "the PDF" (any ((".pdf" `isSuffixOf`) . fst) (nOutputs n)),
    testCase "HTML: the class of the shape; no shape is sesame" $ do
      n <- buildNotified ([("manifest.toml", miniManifest <> "\n[targets.html]\n"), ("style.toml", withBodyFont horizontalStyle), ("a.gm", TE.encodeUtf8 "[kenten: 漢][kenten shape=open-triangle: 字]\n")] <> fakeFontFiles) id
      case [b | (p, b) <- nOutputs n, ".html" `isSuffixOf` p, "kenten" `BS.isInfixOf` b] of
        [page] -> do
          assertBool "sesame" ("<span class=\"kenten kenten-sesame\">" `BS.isInfixOf` page)
          assertBool "open-triangle" ("<span class=\"kenten kenten-open-triangle\">" `BS.isInfixOf` page)
          assertBool "no default" (not ("kenten-default" `BS.isInfixOf` page))
        other -> assertFailure (show (length other, map fst (nOutputs n), nDiagnostics n))
      case [b | (p, b) <- nOutputs n, "style.css" `isSuffixOf` p, "html" `isPrefixOf'` p] of
        (css : _) ->
          mapM_
            (\rule -> assertBool (BC.unpack rule) (rule `BS.isInfixOf` css))
            [ ".kenten-sesame { text-emphasis-style: sesame; -epub-text-emphasis-style: sesame; }",
              ".kenten-double-circle { text-emphasis-style: double-circle; }",
              ".kenten-open-double-circle { text-emphasis-style: open double-circle; }",
              ".kenten-triangle { text-emphasis-style: triangle; }",
              ".kenten-open-triangle { text-emphasis-style: open triangle; }"
            ]
        [] -> assertFailure "no style.css"
  ]
  where
    isPrefixOf' a b = take (length a) b == a

turnedTests :: [TestTree]
turnedTests =
  [ testCase "vertical shaping turns an em dash that has no vertical form" $ do
      fonts <- notoFonts
      case lfShape fonts (Shaping "body" True [] False) "\x2014" of
        [g] -> (shGlyph g, shAdvance g, shTurned g) @?= (466, 890 / 1000, True)
        other -> assertFailure (show other),
    testCase "characters with vertical forms stay upright" $ do
      fonts <- notoFonts
      let one c = case lfShape fonts (Shaping "body" True [] False) (T.singleton c) of
            [g] -> pure g
            other -> assertFailure (show other)
      gs <- mapM one "\x2015\x2026\x301C"
      map shGlyph gs @?= [15282, 15280, 17592]
      comma <- one '、'
      horizontalComma <- case lfShape fonts (Shaping "body" False [] False) "、" of
        [g] -> pure g
        other -> assertFailure (show other)
      assertBool "vertical form of 、" (shGlyph comma /= shGlyph horizontalComma)
      map shTurned (comma : gs) @?= replicate 4 False,
    testCase "a variation selector stays in the cluster of a turned character (golem-pdf ADR 0006)" $ do
      fonts <- notoFonts
      -- an en dash: Noto's locl for Japanese maps U+2014 to the glyph of
      -- U+2015, which vert turns into its vertical form, so U+2014 beside
      -- ideographs is no longer turned (golem-driver ADR 0015)
      let gs = lfShape fonts (Shaping "body" True [] False) "\x2013\xFE00漢"
          dash = [g | g <- gs, shText g == "\x2013"]
      -- the selector is in the dash's cluster (the shaper may give it a glyph of its own) and turns with it
      map shGlyph (take 1 dash) @?= map shGlyph (lfShape fonts (Shaping "body" False [] False) "\x2013")
      assertBool (show gs) (not (null dash) && all shTurned dash && all (\g -> shText g `elem` ["\x2013", "漢"]) gs)
      [shTurned g | g <- gs, shText g == "漢"] @?= [False],
    testCase "ideographs are upright; horizontal shaping never turns" $ do
      fonts <- notoFonts
      map shTurned (lfShape fonts (Shaping "body" True [] False) "漢") @?= [False]
      assertBool "horizontal" (not (any shTurned (lfShape fonts (Shaping "body" False [] False) "——漁夫は―…〜、漢「」ー")))
      assertBool "horizontal Latin" (not (any shTurned (lfShape fonts (Shaping "body" False [] False) "Golem --"))),
    testCase "turned dashes are drawn with the horizontal font, centred on the line" $ do
      noto <- notoBytes
      fonts <- notoFonts
      pdf <- miniPdf golemFontProvider False (pdfStyle <> "\n[fonts.body]\nja = \"fonts/noto.otf\"\n") "——漁夫は\n" [("fonts/noto.otf", noto)]
      content <- BS.concat <$> inflateAll pdf
      resources <- fontResources pdf
      let encodingOf name = [enc | (n, dict, _) <- resources, n == name, enc <- ["Identity-V", "Identity-H"], ("/" <> enc) `BS.isInfixOf` dict]
          drawn = drawnGlyphs content
          dashes = [d | d <- drawn, dGlyph d == 722]
          -- turned, and scaled along the line as a double dash (docs/adr ADR 0172)
          turned = [d | d <- dashes, isTurned (dMatrix d)]
          isTurned = \case
            [a, b, c, d] -> (a, c, d) == ("0", "1", "0") && "-" `BS.isPrefixOf` b
            _ -> False
      length turned @?= 2
      length dashes @?= 2
      assertBool "the horizontal font" (all (\d -> encodingOf (dFont d) == ["Identity-H"]) turned)
      assertBool "no dash in the vertical font" (null [d | d <- drawn, dGlyph d == 722, encodingOf (dFont d) == ["Identity-V"]])
      assertBool "ToUnicode" (or [encodingOf n == ["Identity-H"] && "<02D2> <2014>" `BS.isInfixOf` cmap | (n, _, cmap) <- resources])
      -- the upright 漁 sits on the centre line; the dashes lie left of it by the centre of the em box
      case ([d | d <- drawn, encodingOf (dFont d) == ["Identity-V"], dMatrix d == ["1", "0", "0", "1"]], turned) of
        (upright : _, dash : _) -> do
          let size = ptToRational (dSize dash)
              shift = ptToRational (dX upright) - ptToRational (dX dash)
              expected = lfEmBoxCentral fonts 0 * size
          assertBool (show (fromRational shift :: Double, fromRational expected :: Double)) (expected > 0 && abs (shift - expected) < 1 / 100)
        other -> assertFailure (show other)
  ]

-- ------------------------------------------------------------------ code (golem-driver ADR 0017)

-- | The rows of the code blocks of a layout: each box with its text, from the line start of the column.
codeRows :: PdfLayout -> [[(Sp, T.Text)]]
codeRows pl =
  [ [(slIndent sl + off, bcText c) | (Box _ c, off) <- placeLine (slLine sl), not (T.null (bcText c))]
  | p <- gridPages pl,
    (_, SCode lid k _) <- poSlots p,
    j <- [0 .. k - 1],
    Just sl <- [Map.lookup (lid + j) (plLines pl)]
  ]

-- | The code slots of each page and column.
codeSlots :: PdfLayout -> [[(Int, Slotted)]]
codeSlots pl = [[x | x@(_, SCode {}) <- poSlots p] | p <- gridPages pl]

-- | The rectangles filled in a content stream: x, y, width and height in pt.
filledRects :: BS.ByteString -> [[Double]]
filledRects content = [map (read . BC.unpack) (take 4 ws) | l <- BC.lines content, let ws = BC.words l, drop 4 ws == ["re", "f"]]

-- | Every diagnostic of a build of the one-chapter project, with the fake fonts.
buildAllWith :: (BuildOptions -> BuildOptions) -> BS.ByteString -> T.Text -> [(FilePath, BS.ByteString)] -> IO BuildResult
buildAllWith f style source files = withSystemTempDirectory "golem-code" $ \tmp -> do
  writeProject tmp miniManifest style source files
  build (f (defaultOptions tmp) {optTargets = Just [TargetPdf], optFonts = fakeProvider})

buildAll :: BS.ByteString -> T.Text -> [(FilePath, BS.ByteString)] -> IO BuildResult
buildAll = buildAllWith id

codeTests :: [TestTree]
codeTests =
  [ testCase "leading spaces: the first glyph after four spaces is at the padding and four spaces" $ do
      (_, pl) <- layoutOk horizontalStyle "```\n    x\n```\n" []
      codeRows pl @?= [[(pad + 4 * sp, "x")]],
    testCase "a code block of the source keeps the spaces in a line as many as written" $ do
      (_, pl) <- layoutOk horizontalStyle "```\na   b\n```\n" []
      codeRows pl @?= [[(pad, "a"), (pad + 4 * sp, "b")]],
    testCase "tabs go to the stops every two spaces; after a Japanese character too" $ do
      (_, pl) <- layoutOk horizontalStyle "```\n\tx\nab\tx\nabcd\tx\n漢\tx\n```\n" []
      codeRows pl @?= [[(pad + 2 * sp, "x")], [(pad, "ab"), (pad + 4 * sp, "x")], [(pad, "abcd"), (pad + 6 * sp, "x")], [(pad, "漢"), (pad + 4 * sp, "x")]],
    -- the padding of 0.25zw before the first box and after the last (golem-driver ADR 0029)
    testCase "a tab in [code: ...] of a paragraph is set as before, not at a stop" $ do
      (_, pl) <- layoutOk horizontalStyle "[code: a\tb]\n" []
      [(off, bcText c) | sl <- Map.elems (plLines pl), (Box _ c, off) <- placeLine (slLine sl), not (T.null (bcText c))] @?= [(0, "a"), (sp + Sp (unSp pad `div` 2), "\t"), (2 * sp + Sp (unSp pad `div` 2), "b")],
    testCase "no justification: two short words keep one space between them" $ do
      (_, pl) <- layoutOk horizontalStyle "```\nab cd\n```\n" []
      codeRows pl @?= [[(pad, "ab"), (pad + 3 * sp, "cd")]],
    testCase "no hyphenation: a long word wraps at a cluster, with no hyphen" $ do
      (_, pl) <- layoutOk horizontalStyle "```\nabcdefghijklmnopqrstuvwxyzabcd\n```\n" []
      codeRows pl @?= [[(pad, "abcdefghijklmnopqrstuv")], [(pad + 2 * sp, "wxyzabcd")]],
    testCase "no aki between Japanese and Latin: a漢b as their advances" $ do
      (_, pl) <- layoutOk horizontalStyle "```\na漢b\n```\n" []
      codeRows pl @?= [[(pad, "a"), (pad + sp, "漢"), (pad + sp + 10 * pt, "b")]],
    testCase "a wrapped line continues two spaces after its indent, or at two spaces" $ do
      (_, pl) <- layoutOk horizontalStyle "```\n  abcdefghijklmnopqrstuvwxyz\n              abcdefghijklm\n```\n" []
      codeRows pl
        @?= [ [(pad + 2 * sp, "abcdefghijklmnopqrst")],
              [(pad + 4 * sp, "uvwxyz")],
              [(pad + 14 * sp, "abcdefgh")],
              [(pad + 2 * sp, "ijklm")]
            ],
    testCase "G07030: one notice for a block with wrapped lines, with the number of lines" $ do
      r <- buildAll horizontalStyle "```\nabcdefghijklmnopqrstuvwxyzabcd\nx\nabcdefghijklmnopqrstuvwxyzabcd\n```\n" []
      [(diagMessage d, diagSeverity d) | d <- diagnosticsOf "G07030" (brDiagnostics r)] @?= [("コードの行を折り返しました（2 行）", Notice)]
      assertBool "the PDF" (any (".pdf" `isSuffixOf`) (brWritten r))
      r' <- buildAll horizontalStyle "```\nabc\n```\n" []
      diagnosticsOf "G07030" (brDiagnostics r') @?= [],
    testCase "the grid: three rows of 11Q code on 13Q and 22H take three lines; the text after is on the grid" $ do
      (_, pl) <- layoutOk (grid13 <> "\n[paragraph-styles.code]\nsize = \"11Q\"\n") "```\na\nb\nc\n```\n\n本文。\n" []
      case gridPages pl of
        (p : _) -> case poSlots p of
          (s0 : s1 : _) -> do
            s0 @?= (0, SCode 0 3 3)
            fst s1 @?= 3
          other -> assertFailure (show other)
        [] -> assertFailure "no page",
    testCase "the keys of code written in @style-def paragraph code set the code blocks as in style.toml (golem-driver ADR 0017, ADR 0023)" $ do
      let swatches = "\n[color.swatches]\ncode-bg = { cmyk = [0, 0, 0, 8] }\nline = { cmyk = [0, 0, 0, 100] }\n"
          base = grid13 <> swatches
          source = "```\na\nb\nc\n```\n\n本文。\n"
          keys = [("size", "\"11Q\"", "11Q"), ("background", "\"code-bg\"", "code-bg"), ("padding", "\"2pt\"", "2pt"), ("border", "\"line\"", "line"), ("border-width", "\"1pt\"", "1pt")]
          set style src = do
            (_, pl) <- layoutOk style src []
            drawn <- miniPdf fakeProvider True style src [] >>= pageContents
            pure (map poSlots (gridPages pl), drawn)
      toml <- set (base <> "\n[paragraph-styles.code]\n" <> TE.encodeUtf8 (T.concat [k <> " = " <> v <> "\n" | (k, v, _) <- keys])) source
      local <- set base ("@style-def paragraph code" <> T.concat [" " <> k <> "=" <> v | (k, _, v) <- keys] <> "\n\n" <> source)
      plain <- set base source
      assertBool "the keys change the code block" (snd toml /= snd plain)
      local @?= toml,
    testCase "the background: a CMYK rectangle of the lines taken, drawn before the text" $ do
      pdf <- miniPdf fakeProvider True (horizontalStyle <> codeBg) "```\na\nb\n```\n" []
      (geom, _) <- layoutOk (horizontalStyle <> codeBg) "```\na\nb\n```\n" []
      contents <- pageContents pdf
      let ta = firstColumn geom
          -- (2 - 1) * 15 + 10 + 2 * 5 = 35pt: three lines of 15pt
          top = rectY ta + rectH ta + Sp (unSp ((15 - 10) * pt) `div` 2)
      case contents of
        (c : _) -> do
          case filledRects c of
            [[x, y, w, h]] -> do
              assertBool (show (x, toPt (rectX ta))) (abs (x - toPt (rectX ta)) < 0.001)
              assertBool (show (y, h, toPt top)) (abs (y + h - toPt top) < 0.001)
              assertBool (show w) (abs (w - 120) < 0.001)
              assertBool (show h) (abs (h - 45) < 0.001)
            other -> assertFailure (show other)
          assertBool "the colour" ("0 0 0 0.08 k" `BS.isInfixOf` c)
          let (before, _) = BS.breakSubstring "BT" c
          assertBool "before the text" (" re f" `BS.isInfixOf` before)
        [] -> assertFailure "no page"
      plain <- miniPdf fakeProvider True horizontalStyle "```\na\n```\n" [] >>= pageContents
      map filledRects plain @?= [[]],
    testCase "a page break between rows: the rows that fit, the rest on the next page, a background each" $ do
      (_, pl) <- layoutOk fiveLines "一。\n\n二。\n\n```\na\nb\nc\nd\ne\nf\n```\n" []
      -- n rows and their padding take n + 1 lines: two rows in the three lines left, four in the next five
      codeSlots pl @?= [[(2, SCode 2 2 3)], [(0, SCode 4 4 5)]]
      pdf <- miniPdf fakeProvider True (fiveLines <> codeBg) "一。\n\n二。\n\n```\na\nb\nc\nd\ne\nf\n```\n" []
      contents <- pageContents pdf
      map (length . filledRects) contents @?= [1, 1],
    testCase "a code block of the source whose first row and padding do not fit starts on the next page" $ do
      (_, pl) <- layoutOk fiveLines "一。\n\n二。\n\n三。\n\n四。\n\n```\na\n```\n" []
      codeSlots pl @?= [[], [(0, SCode 4 1 2)]],
    testCase "columns: the rows break at the end of a column as at a page" $ do
      (_, pl) <- layoutOk (replaceIn "lines = 30" "lines = 5" horizontal2) "一。\n\n二。\n\n```\na\nb\nc\nd\n```\n" []
      [(poColumn p, [x | x@(_, SCode {}) <- poSlots p]) | p <- gridPages pl] @?= [(0, [(2, SCode 2 2 3)]), (1, [(0, SCode 4 2 3)])],
    testCase "in a list: the background and the text start at the text of the item" $ do
      (geom, pl) <- layoutOk (horizontalStyle <> codeBg) "- 項目\n\n  ```\n  x\n  ```\n" []
      -- the bullet • and its gap take two characters (golem-driver ADR 0044)
      codeRows pl @?= [[(20 * pt + pad, "x")]]
      contents <- miniPdf fakeProvider True (horizontalStyle <> codeBg) "- 項目\n\n  ```\n  x\n  ```\n" [] >>= pageContents
      case concatMap filledRects contents of
        [[x, _, w, _]] -> do
          assertBool (show x) (abs (x - toPt (rectX (firstColumn geom) + 20 * pt)) < 0.001)
          assertBool (show w) (abs (w - 100) < 0.001)
        other -> assertFailure (show other),
    testCase "G07043: too little measure in a deep list, at the block" $ do
      -- the bullet • and its gap take two characters a level (golem-driver ADR 0044):
      -- of 14 characters, two levels and the padding leave 8, three leave 6
      let style = replaceIn "characters = 12" "characters = 14" horizontalStyle <> "\n[paragraph-styles.code]\npadding = \"1zw\"\n"
      r <- buildAll style "- a\n  - b\n    - c\n\n      ```\n      x\n      ```\n" []
      [(diagMessage d, spanStart (diagSpan d)) | d <- diagnosticsOf "G07043" (brDiagnostics r)] @?= [("コードブロックの行長が足りません", 19)]
      ok <- buildAll style "- a\n  - b\n\n    ```\n    x\n    ```\n" []
      diagnosticsOf "G07043" (brDiagnostics ok) @?= [],
    testCase "G07043: too little measure at the top, reported by golem check too" $ do
      let style = horizontalStyle <> "\n[paragraph-styles.code]\npadding = \"3zw\"\n"
      r <- buildAllWith (\o -> o {optCheckOnly = True}) style "```\nx\n```\n" []
      map diagMessage (diagnosticsOf "G07043" (brDiagnostics r)) @?= ["コードブロックの行長が足りません"],
    testCase "G07162 at the boundary: one row and its padding as tall as a page (root ADR 0547)" $ do
      rs <- mapM (\n -> (n,) . map diagMessage . diagnosticsOf "G07162" . brDiagnostics <$> buildAll (replaceIn "lines = 30" ("lines = " <> T.pack (show n)) horizontalStyle) "```\nx\n```\n" []) [1 .. 4 :: Int]
      -- the row and its padding take two lines
      rs @?= [(1, ["コードブロックの一行が一ページに収まりません"]), (2, []), (3, []), (4, [])],
    testCase "G07043: padding that leaves exactly 8 characters is not G07043; more padding is" $ do
      -- 12 characters of 10pt, padding on both sides
      let style padding = horizontalStyle <> "\n[paragraph-styles.code]\npadding = \"" <> padding <> "\"\n"
      ok <- buildAllWith (\o -> o {optCheckOnly = True}) (style "2zw") "```\nx\n```\n" []
      [diagCode d | d <- brDiagnostics ok, isError d] @?= []
      over <- buildAllWith (\o -> o {optCheckOnly = True}) (style "2.5zw") "```\nx\n```\n" []
      map diagMessage (diagnosticsOf "G07043" (brDiagnostics over)) @?= ["コードブロックの行長が足りません"],
    testCase "root ADR 0547 I2, I3: one row and its padding taller than a page is an error G07162, not G07043" $ do
      r <- buildAll (replaceIn "lines = 30" "lines = 1" horizontalStyle) "```\nx\n```\n" []
      [(diagSeverity d, diagMessage d) | d <- diagnosticsOf "G07162" (brDiagnostics r)] @?= [(Error, "コードブロックの一行が一ページに収まりません")]
      diagnosticsOf "G07043" (brDiagnostics r) @?= [],
    testCase "root ADR 0547 I2: too little measure in a deep list and a row taller than a page are G07043 and G07162 once each" $ do
      -- on a page of one line, a code block in a deep list (as in the test of G07043 above),
      -- then one at the top; a code block reports the first of the two, too little measure
      let style = replaceIn "lines = 30" "lines = 1" (replaceIn "characters = 12" "characters = 14" horizontalStyle) <> "\n[paragraph-styles.code]\npadding = \"1zw\"\n"
      r <- buildAll style "- a\n  - b\n    - c\n\n      ```\n      x\n      ```\n\n```\ny\n```\n" []
      [(diagCode d, spanStart (diagSpan d)) | d <- brDiagnostics r, diagCode d `elem` [DiagnosticCode "G07043", DiagnosticCode "G07162"]] @?= [(DiagnosticCode "G07043", 19), (DiagnosticCode "G07162", 48)],
    testCase "empty lines are rows, at the start, in the middle and at the end" $ do
      (_, pl) <- layoutOk horizontalStyle "```\n\nx\n\ny\n\n```\n" []
      map (map snd) (codeRows pl) @?= [[], ["x"], [], ["y"], []],
    testCase "vertical: the spaces and the tab stops are along the line, from the top" $ do
      (_, pl) <- layoutOk pdfStyle "```\n  \tx\n```\n" []
      let s13 = maybe 0 (dimToSp 0) (parseDim "13Q")
          half = Sp (round (toRational (unSp s13) / 2))
      codeRows pl @?= [[(half + 4 * half, "x")]],
    testCase "@listing is set as a code block" $ do
      (_, a) <- layoutOk horizontalStyle "@listing src/a.txt\n" [("src/a.txt", "  a\tb\nlong line that wraps at the end\n")]
      (_, b) <- layoutOk horizontalStyle "```\n  a\tb\nlong line that wraps at the end\n```\n" []
      codeRows a @?= codeRows b,
    testCase "[fonts.code]: code is set in it" $ do
      let style = horizontalStyle <> "\n[fonts.code]\nlatin = \"fonts/w.otf\"\n" <> fakeBody
      (_, pl) <- layoutOk style "```\nab\n```\n" fakeFontFiles
      [lkLatinFace (bcLook c) | sl <- Map.elems (plLines pl), Box _ c <- lineItems (slLine sl), bcText c == "ab"] @?= ["code"],
    testCase "[fonts.code] is embedded only when the book has code" $ do
      noto <- BS.readFile "../../samples/kanikosen/fonts/NotoSerifJP-Regular.otf"
      sans <- BS.readFile "../golem-font/test/fonts/SourceSansPro-Regular.otf"
      let style = horizontalStyle <> "\n[fonts.body]\nja = \"fonts/noto.otf\"\n\n[fonts.code]\nlatin = \"fonts/sans.otf\"\n"
          files = [("fonts/noto.otf", noto), ("fonts/sans.otf", sans)]
      withCode' <- miniPdf realProvider False style "本文。\n\n```\nabc\n```\n" files
      assertBool "embedded" ("SourceSansPro" `BS.isInfixOf` withCode')
      without <- miniPdf realProvider False style "本文。\n" files
      assertBool "not embedded" (not ("SourceSansPro" `BS.isInfixOf` without)),
    testCase "G08008: without [fonts.code], code is set in the body role, with one notice" $ do
      r <- buildAll horizontalStyle "```\nabc\n```\n\n[code: x] and [code: y]\n" []
      [(diagMessage d, diagSeverity d) | d <- diagnosticsOf "G08008" (brDiagnostics r)] @?= [("コードの書体の役割 code がないので、本文の書体で組みます", Notice)]
      assertBool "the PDF" (any (".pdf" `isSuffixOf`) (brWritten r))
      r' <- buildAll horizontalStyle "本文。\n" []
      diagnosticsOf "G08008" (brDiagnostics r') @?= [],
    testCase "[code: manifest.toml] at the line end is not hyphenated: the whole goes to the next line" $ do
      ts <- listPages horizontalStyle "あいうえおかきくけ[code: manifest.toml]です。\n"
      assertBool (show ts) (any ("manifest.toml" `T.isPrefixOf`) ts),
    testCase "code that does not fit after the text goes to the next line; the line before it is not left with a few characters" $ do
      -- 30 characters a line, the first indented: the text and the code need 33
      let style = horizontal30 "\n[paragraph-styles.body]\nfirst-line-indent = \"1zw\"\n"
          text = T.replicate 20 "あ"
      ts <- listPages style (text <> " [code: \"severity\":\"notice123\"] と書く。\n")
      ts @?= [text, "\"severity\":\"notice123\"と書く。"],
    testCase "C8 (golem-layout ADR 0034): [code: ...] of Japanese text longer than a line breaks between its characters, the lines ending with the wrap mark" $ do
      let msg = T.replicate 4 "罫線を持つ段落が版面に入らないため、"
      (_, pl) <- layoutOk (horizontal30 "") ("[code: " <> msg <> "]\n") []
      let ls = [slLine sl | sl <- Map.elems (plLines pl)]
          marks l = [m | Penalty _ _ (WrapMark m) <- take 1 (reverse (lineItems l))]
      assertBool (show (lineTexts pl)) (length ls > 1)
      T.concat (lineTexts pl) @?= msg
      map marks ls @?= map (const ["\x23CE"]) (drop 1 ls) <> [[]]
      r <- buildAll (horizontal30 "") ("[code: " <> msg <> "]\n") []
      diagnosticsOf "G07105" (brDiagnostics r) @?= [],
    testCase "C8 (golem-layout ADR 0034): wrap-mark = \"\" draws no mark" $ do
      let msg = T.replicate 4 "罫線を持つ段落が版面に入らないため、"
      (_, pl) <- layoutOk (horizontal30 "\n[character-styles.code]\nwrap-mark = \"\"\n") ("[code: " <> msg <> "]\n") []
      assertBool (show (lineTexts pl)) (length (lineTexts pl) > 1)
      [() | sl <- Map.elems (plLines pl), Penalty _ _ (WrapMark _) <- lineItems (slLine sl)] @?= [],
    testCase "W1, W5, W7, W8 (golem-layout ADR 0042): the default mark is four filled parts in black 50%, in the square of 3/5 of the size, centred on the em box of the code, an artifact" $ do
      contents <- miniPdf fakeProvider False (horizontal30 "") ("[code: " <> wrapMsg <> "]\n") [] >>= pageContents
      let content = BS.concat contents
          parts = markPaths content
          glyphs = drawnGlyphs content
          w = 6 :: Double
      assertBool "parts" (not (null parts) && length parts `mod` 4 == 0)
      -- no glyph of the mark is drawn
      [() | d <- glyphs, dGlyph d == 0x23CE] @?= []
      forM_ parts $ \(_, colour, artifact) -> do
        colour @?= Just [0, 0, 0, 0.5]
        artifact @?= True
      forM_ (groupsOf4 [ps | (ps, _, _) <- parts]) $ \g -> do
        let xs = map fst (concat g)
            ys = map snd (concat g)
            base = maximum [ptD (dY d) | d <- glyphs, ptD (dY d) <= minimum ys]
        assertBool (show g) (maximum xs - minimum xs <= w + 0.001 && maximum ys - minimum ys <= w + 0.001)
        case g of
          [stem, along, _, _] -> do
            -- the line along is 0.30 of the square up, the stem 1/20 of the size thick
            let ays = map snd along
                sxs = map fst stem
            assertBool (show (base, ays)) (abs ((minimum ays + maximum ays) / 2 - (base + 3.8 - 0.2 * w)) < 0.001)
            assertBool (show sxs) (abs (maximum sxs - minimum sxs - 0.5) < 0.001)
          _ -> assertFailure (show g),
    testCase "W7 (golem-layout ADR 0042): the mark of code in a swatch of odd values is half of each, rounded down" $ do
      let style = horizontal30 "\n[color.swatches]\nx = { cmyk = [45, 25, 0, 15] }\n\n[character-styles.code]\ncolor = \"x\"\n"
      contents <- miniPdf fakeProvider False style ("[code: " <> wrapMsg <> "]\n") [] >>= pageContents
      let parts = markPaths (BS.concat contents)
      assertBool "parts" (not (null parts))
      nub [c | (_, c, _) <- parts] @?= [Just [0.22, 0.12, 0, 0.07]],
    testCase "W1, W5, W6 (golem-layout ADR 0042): vertical, the mark is turned, its square on the centre line of the code" $ do
      contents <- miniPdf fakeProvider False pdfStyle ("[code: " <> T.replicate 3 wrapMsg <> "]\n") [] >>= pageContents
      let content = BS.concat contents
          parts = markPaths content
          glyphs = [d | d <- drawnGlyphs content, dGlyph d == fromEnum '罫']
      assertBool "parts" (not (null parts))
      forM_ (groupsOf4 [ps | (ps, _, _) <- parts]) $ \case
        [stem, along, _, _] -> do
          let s = case glyphs of
                (d : _) -> ptD (dSize d)
                [] -> 0
              w = s * 3 / 5
              axs = map fst along
              mid = (minimum axs + maximum axs) / 2
              -- the centre line of the column nearest to the mark
              col = snd (minimum [(abs (ptD (dX d) - mid), ptD (dX d)) | d <- glyphs])
              sys = map snd stem
          -- turned: the line along is upright, 0.2 of the square left of the centre line; the stem lies across
          assertBool (show (col, axs)) (abs (mid - (col - 0.2 * w)) < 0.01)
          assertBool (show sys) (abs (maximum sys - minimum sys - s / 20) < 0.01)
        g -> assertFailure (show g),
    testCase "W2, W5 (golem-layout ADR 0042): a mark of another character is its glyph at 3/5 of the size, centred on the em box, in black 50%" $ do
      let style = horizontal30 (TE.encodeUtf8 "\n[character-styles.code]\nwrap-mark = \"→\"\n")
      contents <- miniPdf fakeProvider False style ("[code: " <> wrapMsg <> "]\n") [] >>= pageContents
      let content = BS.concat contents
          glyphs = drawnGlyphs content
          marks = [d | d <- glyphs, dGlyph d == 0x2192]
      assertBool "marks" (not (null marks))
      markPaths content @?= []
      forM_ marks $ \d -> do
        ptD (dSize d) @?= 6
        let base = maximum [ptD (dY g) | g <- glyphs, dGlyph g /= 0x2192, ptD (dY g) <= ptD (dY d)]
        -- the baseline raised by (1 - 3/5) (0.88 - 1/2) of the size
        assertBool (show (base, dY d)) (abs (ptD (dY d) - (base + 1.52)) < 0.001)
      nub (glyphColours 0x2192 content) @?= [Just [0, 0, 0, 0.5]],
    testCase "W2, W5 (golem-layout ADR 0042): vertical, a mark of Latin text is turned at 3/5 of the size, beside the centre line as turned code of that size" $ do
      let style = pdfStyle <> "\n[character-styles.code]\nwrap-mark = \"\\\\\"\n"
      contents <- miniPdf fakeProvider False style ("[code: " <> T.replicate 3 wrapMsg <> "]\n") [] >>= pageContents
      let glyphs = drawnGlyphs (BS.concat contents)
          code = [d | d <- glyphs, dGlyph d == fromEnum '罫']
          marks = [d | d <- glyphs, dGlyph d == fromEnum '\\']
      assertBool "marks" (not (null marks))
      forM_ marks $ \d -> do
        let s = case code of
              (c : _) -> ptD (dSize c)
              [] -> 0
            col = snd (minimum [(abs (ptD (dX c) - ptD (dX d)), ptD (dX c)) | c <- code])
        assertBool (show (dSize d, s)) (abs (ptD (dSize d) - s * 3 / 5) < 0.001)
        -- turned: the matrix of a turned glyph, its baseline 3/10 of its size left of the centre line
        dMatrix d @?= ["0", "-1", "1", "0"]
        assertBool (show (col, dX d)) (abs (ptD (dX d) - (col - 0.3 * s * 3 / 5)) < 0.01),
    testCase "W3 (golem-layout ADR 0042): a mark of two characters is drawn as its glyphs at 3/5 of the size" $ do
      let style = horizontal30 "\n[character-styles.code]\nwrap-mark = \"->\"\n"
      contents <- miniPdf fakeProvider False style ("[code: " <> wrapMsg <> "]\n") [] >>= pageContents
      let glyphs = drawnGlyphs (BS.concat contents)
      assertBool "marks" (any ((== fromEnum '>') . dGlyph) glyphs)
      nub [ptD (dSize d) | d <- glyphs, dGlyph d `elem` map fromEnum "->"] @?= [6],
    testCase "W8 (golem-layout ADR 0042), root ADR 0495 I3: the shape of the mark adds nothing to ToUnicode, to the text of the leaves and to the glyphs drawn in the order of the boxes" $ do
      pdf <- miniPdf fakeProvider False (horizontal30 "") ("[code: " <> wrapMsg <> "]\n") []
      streams <- inflateAll pdf
      let tu = toUnicodeEntries streams
      assertBool "ToUnicode" (T.pack "罫" `elem` Map.elems tu)
      assertBool (show tu) (T.pack "\x23CE" `notElem` Map.elems tu)
      -- the texts of the leaves read from the bytes of the PDF (root ADR 0495): the code, and nothing of the mark
      pdfLeafRuns pdf @?= [wrapMsg]
      -- the glyphs the content streams draw, in the order of the boxes, read without ToUnicode: the fake fonts draw a
      -- character as the glyph of its code point, so they spell the code, and the mark adds none
      contents <- pageContents pdf
      T.pack [toEnum (dGlyph d) | d <- drawnGlyphs (BS.concat contents)] @?= wrapMsg,
    testCase "W11 (golem-layout ADR 0042): the wrap mark of a code block is its glyph at the size of the code, in line-number-color" $ do
      let style = horizontalStyle <> TE.encodeUtf8 "\n[color.swatches]\nln = { cmyk = [45, 25, 0, 15] }\n\n[code]\nwrap-mark = \"→\"\nline-number-color = \"ln\"\n"
      contents <- miniPdf fakeProvider False style "```\nabcdefghijklmnopqrstuvwxyzabcd\n```\n" [] >>= pageContents
      let content = BS.concat contents
          marks = [d | d <- drawnGlyphs content, dGlyph d == 0x2192]
      map (ptD . dSize) marks @?= [10]
      nub (glyphColours 0x2192 content) @?= [Just [0.45, 0.25, 0, 0.15]]
      markPaths content @?= [],
    testCase "a path in [code: ...] breaks after a slash, with no hyphen" $ do
      (_, pl) <- layoutOk horizontalStyle "あいうえお[code: modules/golem-driver/src/Golem/Driver/Pdf.hs]\n" []
      assertSlashBreaks pl,
    testCase "a character style based on code is set as code" $ do
      (_, pl) <- layoutOk (horizontalStyle <> "\n[character-styles.path]\nbased-on = \"code\"\n") "あいうえお[style path: modules/golem-driver/src/Golem/Driver/Pdf.hs]\n" []
      assertSlashBreaks pl,
    testCase "[character-styles.code] color: the role code and the colour" $ do
      let style = horizontalStyle <> "\n[fonts.code]\nlatin = \"fonts/w.otf\"\n" <> fakeBody <> "\n[color.swatches]\nx = { cmyk = [90, 50, 0, 20] }\n\n[character-styles.code]\ncolor = \"x\"\n"
      (_, pl) <- layoutOk style "[code: abc]\n" fakeFontFiles
      [(lkLatinFace (bcLook c), lkColor (bcLook c)) | sl <- Map.elems (plLines pl), Box _ c <- lineItems (slLine sl), bcText c == "abc"] @?= [("code", Just "x")],
    testCase "HTML: pre and code in the code role and monospace; pre wraps with tabs of 2" $
      withCode (horizontalStyle <> "\n[fonts.code]\nlatin = \"fonts/SourceSansPro-Regular.otf\"\nlatin-license = \"fonts/OFL.txt\"\n") "```\nx\n```\n\n[code: y]\n" $ \css page -> do
        rulesOf "pre, code" css @?= ["pre, code { font-family: \"golem-code-latin\", monospace; }"]
        case rulesOf "pre" css of
          [r] -> do
            forM_ ["white-space: pre-wrap", "overflow-wrap: anywhere", "tab-size: 2", "hyphens: none", "font-kerning: none"] $ \d -> assertBool (T.unpack r) (d `T.isInfixOf` r)
            assertBool "no background" (not ("background-color" `T.isInfixOf` r))
            assertBool "no padding" (not ("padding" `T.isInfixOf` r))
          other -> assertFailure (show other)
        assertBool "no tab-size for code" (not (any ("tab-size" `T.isInfixOf`) (rulesOf "code" css)))
        assertBool (T.unpack page) ("<code>y</code>" `T.isInfixOf` page),
    testCase "HTML: the background and the padding of pre" $
      withCode (horizontalStyle <> codeBg) "```\nx\n```\n" $ \css _ ->
        case rulesOf "pre" css of
          [r] -> do
            assertBool (T.unpack r) ("background-color: rgb(" `T.isInfixOf` r)
            assertBool (T.unpack r) ("padding: 0.5em" `T.isInfixOf` r)
          other -> assertFailure (show other),
    testCase "HTML: without [fonts.code], monospace only" $
      withCode horizontalStyle "```\nx\n```\n" $ \css _ ->
        rulesOf "pre, code" css @?= ["pre, code { font-family: monospace; }"],
    -- golem-driver ADR 0023
    testCase "line numbers: a column of two digits, the numbers end together, none on a wrapped row" $ do
      (_, pl) <- layoutOk horizontalStyle "``` numbers=9\na\nabcdefghijklmnopqrstuvwxyz\nc\n```\n" []
      codeRows pl
        @?= [ [(pad + 5 * pt, "9"), (pad + 20 * pt, "a")],
              [(pad, "10"), (pad + 20 * pt, "abcdefghijklmnopqr")],
              [(pad + 30 * pt, "stuvwxyz")],
              [(pad, "11"), (pad + 20 * pt, "c")]
            ],
    testCase "[code] line-numbers = true numbers every block; numbers=false turns it off" $ do
      let style = horizontalStyle <> "\n[code]\nline-numbers = true\n"
      (_, pl) <- layoutOk style "```\na\n```\n\n``` numbers=false\nb\n```\n" []
      codeRows pl @?= [[(pad, "1"), (pad + 15 * pt, "a")], [(pad, "b")]],
    testCase "G07043: line numbers and diff marks leave too little measure in a list" $ do
      -- of 14 characters, two levels of the bullet • (golem-driver ADR 0044) and the padding leave 8
      let style = replaceIn "characters = 12" "characters = 14" horizontalStyle <> "\n[paragraph-styles.code]\npadding = \"1zw\"\n"
      r <- buildAll style "- a\n  - b\n\n    ``` numbers=100 diff=true\n    +x\n    ```\n" []
      map diagMessage (diagnosticsOf "G07043" (brDiagnostics r)) @?= ["コードブロックの行長が足りません"]
      ok <- buildAll style "- a\n  - b\n\n    ```\n    +x\n    ```\n" []
      diagnosticsOf "G07043" (brDiagnostics ok) @?= [],
    testCase "file: one more row with the file name first, not repeated after a page break" $ do
      (_, plain) <- layoutOk horizontalStyle "```\na\nb\n```\n" []
      (_, named) <- layoutOk horizontalStyle "``` file=a.hs\na\nb\n```\n" []
      codeSlots plain @?= [[(0, SCode 0 2 3)]]
      codeSlots named @?= [[(0, SCode 0 3 4)]]
      take 1 (codeRows named) @?= [[(pad, "a.hs")]]
      (_, split) <- layoutOk fiveLines "一。\n\n``` file=a.hs\na\nb\nc\nd\ne\n```\n" []
      -- the four lines left hold the name, two rows and the padding; the three rows after take four
      codeSlots split @?= [[(1, SCode 1 3 4)], [(0, SCode 4 3 4)]]
      map (map snd) (codeRows split) @?= [["a.hs"], ["a"], ["b"], ["c"], ["d"], ["e"]],
    testCase "caption: above the block, in the caption size, outside the background" $ do
      let style = horizontalStyle <> codeBg <> "\n[code]\nnumber = \"L{n}\"\n\n[paragraph-styles.caption]\nsize = \"8pt\"\n"
      (geom, pl) <- layoutOk style "@caption 設定\n```\na\n```\n" []
      codeSlots pl @?= [[(0, SCode 0 1 3)]]
      case Map.elems (plCodes pl) of
        (ci : _) -> do
          ciCaptionSize ci @?= 8 * pt
          ciCaptionSpan ci @?= 1
          [T.concat [bcText c | Box _ c <- lineItems (ptLine l)] | l <- ciCaption ci] @?= ["L1　設定"]
        [] -> assertFailure "no code"
      contents <- miniPdf fakeProvider True style "@caption 設定\n```\na\n```\n" [] >>= pageContents
      let ta = firstColumn geom
          top = rectY ta + rectH ta + Sp (unSp ((15 - 10) * pt) `div` 2) - 15 * pt
      case concatMap filledRects contents of
        [[_, y, _, h]] -> do
          assertBool (show (y, h, toPt top)) (abs (y + h - toPt top) < 0.001)
          assertBool (show h) (abs (h - 30) < 0.001)
        other -> assertFailure (show other),
    testCase "caption: with the first row on the next page when they do not fit" $ do
      (_, pl) <- layoutOk (fiveLines <> "\n[code]\nnumber = \"L{n}\"\n") "一。\n\n二。\n\n三。\n\n@caption 設定\n```\na\n```\n" []
      codeSlots pl @?= [[], [(0, SCode 3 1 3)]],
    testCase "highlight: a K 15% band of the row, after the background and before the text" $ do
      contents <- miniPdf fakeProvider True (horizontalStyle <> codeBg) "``` highlight=2\na\nb\n```\n" [] >>= pageContents
      case contents of
        (c : _) -> do
          case filledRects c of
            [_, [_, _, w, h]] -> do
              assertBool (show w) (abs (w - 120) < 0.001)
              assertBool (show h) (abs (h - 15) < 0.001)
            other -> assertFailure (show other)
          let (before, _) = BS.breakSubstring "BT" c
              (bg, band) = BS.breakSubstring "0 0 0 0.15 k" before
          assertBool "the background first" ("0 0 0 0.08 k" `BS.isInfixOf` bg)
          assertBool "the band before the text" (" re f" `BS.isInfixOf` band)
        [] -> assertFailure "no page"
      named <- miniPdf fakeProvider True (horizontalStyle <> "\n[color.swatches]\nhl = { cmyk = [0, 0, 30, 0] }\n\n[code]\nhighlight = \"hl\"\n") "``` highlight=2\na\nb\n```\n" [] >>= pageContents
      assertBool "the swatch" (any ("0 0 0.3 0 k" `BS.isInfixOf`) named)
      wrappedCode <- miniPdf fakeProvider True horizontalStyle "``` highlight=2\na\nabcdefghijklmnopqrstuvwxyzabcd\n```\n" [] >>= pageContents
      case concatMap filledRects wrappedCode of
        [[_, _, _, h]] -> assertBool (show h) (abs (h - 30) < 0.001)
        other -> assertFailure (show other),
    testCase "diff: the marks in their column; bands only with added and removed" $ do
      (_, pl) <- layoutOk horizontalStyle "``` diff=true\n+a\n-b\n c\n```\n" []
      codeRows pl @?= [[(pad, "+"), (pad + 10 * pt, "a")], [(pad, "-"), (pad + 10 * pt, "b")], [(pad + 10 * pt, "c")]]
      plain <- miniPdf fakeProvider True horizontalStyle "``` diff=true\n+a\n-b\n c\n```\n" [] >>= pageContents
      map filledRects plain @?= [[]]
      coloured <- miniPdf fakeProvider True (horizontalStyle <> "\n[color.swatches]\nadd = { cmyk = [20, 0, 20, 0] }\ndel = { cmyk = [0, 20, 20, 0] }\n\n[code]\nadded = \"add\"\nremoved = \"del\"\n") "``` diff=true\n+a\n-b\n c\n```\n" [] >>= pageContents
      map (length . filledRects) coloured @?= [2],
    testCase "colours: a keyword of Haskell in its swatch, the rest in the colour of the text" $ do
      let style = horizontalStyle <> "\n[color.swatches]\nkw = { cmyk = [100, 50, 0, 0] }\n\n[code.colors]\nkeyword = \"kw\"\n"
      (_, pl) <- layoutOk style "```haskell\nf x = y where y = x\n```\n" []
      let looks = [(bcText c, lkColor (bcLook c)) | sl <- Map.elems (plLines pl), Box _ c <- lineItems (slLine sl), not (T.null (bcText c))]
      [t | (t, Just "kw") <- looks] @?= ["where"]
      assertBool (show looks) (all (\(t, col) -> t == "where" || isNothing col) looks)
      plain <- miniPdf fakeProvider True horizontalStyle "```haskell\nf x = y where y = x\n```\n" [] >>= pageContents
      assertBool "no colour" (not (any (" K\n" `BS.isInfixOf`) plain)),
    testCase "root ADR 0873 I5: the code of an added language in its swatch, in PDF and HTML, and its grammar is an input of the file" $ do
      let style = horizontalStyle <> "\n[color.swatches]\nkw = { cmyk = [100, 50, 0, 0] }\n\n[code.colors]\nkeyword = \"kw\"\n\n[code.grammars]\nnim = \"g/nim.hpeg\"\n"
          grammar = "%module Nim\n%import Kinds.hpeg\nToks <- (Kw<'proc'> / Pl<.>)*\n"
          source = "```Nim\nproc x\n```\n"
          pdfOf g = miniPdf fakeProvider True style source [("g/nim.hpeg", g)]
      (_, pl) <- layoutOk style source [("g/nim.hpeg", grammar)]
      [bcText c | sl <- Map.elems (plLines pl), Box _ c <- lineItems (slLine sl), lkColor (bcLook c) == Just "kw"] @?= ["proc"]
      a <- pdfOf grammar
      b <- pdfOf grammar
      a @?= b
      -- a change of the file alone is another instance (golem-pdf ADR 0004)
      c <- pdfOf (grammar <> "# a comment\n")
      assertBool "another instance ID" (a /= c)
      withSystemTempDirectory "golem-0873" $ \tmp -> do
        writeProject tmp (miniManifest <> "\n[targets.html]\n") style source [("g/nim.hpeg", grammar)]
        r <- build (defaultOptions tmp) {optTargets = Just [TargetHtml]}
        pages <- mapM BS.readFile (filter (".html" `isSuffixOf`) (brWritten r))
        assertBool "a keyword" (any ("<span class=\"kw\">proc</span>" `BS.isInfixOf`) pages),
    testCase "root ADR 0856 I4: a warning at the language of each block without colours, with the name it may be a slip of" $ do
      uncoloured "```nosuchlanguage\nwhere\n```\n"
        @?=> [(Warning, 3, 17, "言語 nosuchlanguage の色分けはありません。コードを色なしで組みます。文法のファイルを style.toml の [code.grammars] に書くと、色が付きます")]
      -- a letter put for another, put in, left out, and two that changed places
      forM_ ["rsut", "rist", "rrust", "rut", "RSUT"] $ \name ->
        (map (\(_, _, _, m) -> m) <$> uncoloured ("```" <> name <> "\nx\n```\n"))
          @?=> ["言語 " <> name <> " の色分けはありません。コードを色なしで組みます。rust の書き誤りではありませんか"]
      -- a name of two characters is near too many
      forM_ ["zz", "rt", "xyzzy"] $ \name ->
        (map (\(_, _, _, m) -> m) <$> uncoloured ("```" <> name <> "\nx\n```\n"))
          @?=> ["言語 " <> name <> " の色分けはありません。コードを色なしで組みます。文法のファイルを style.toml の [code.grammars] に書くと、色が付きます"]
      -- one for each block, those in a list and in a quotation too
      (map (\(_, s, _, _) -> s) <$> uncoloured "```nope\na\n```\n\n```nope\nb\n```\n\n- x\n\n  ```nope\n  c\n  ```\n")
        @?=> [3, 18, 40],
    testCase "root ADR 0856 I4: once for a book made as PDF and as HTML, and as a warning" $ do
      r <- buildAll colouredStyle "```nope\nx\n```\n" []
      [diagSeverity d | d <- brDiagnostics r, diagCode d == DiagnosticCode "G04109"] @?= [Warning],
    testCase "root ADR 0856 I5: no warning for a language with colours, text, plain, a block without a language, plain-languages and a book without colours" $ do
      forM_ ["rust", "Rust", "RUST", "text", "plain", "Plain", "", "c++"] $ \name ->
        uncoloured ("```" <> name <> "\nx\n```\n") @?=> []
      -- the languages inside Markdown
      uncoloured "````markdown\n```nope\nx\n```\n````\n" @?=> []
      forM_ ["nope", "NOPE"] $ \name -> do
        found <- g04108 (colouredStyle <> "\n[code]\nplain-languages = [\"Nope\", \"text\", \"plain\"]\n") ("```" <> name <> "\nx\n```\n")
        found @?= []
      forM_ [horizontalStyle, horizontalStyle <> "\n[code]\nline-numbers = true\n"] $ \style -> do
        found <- g04108 style "```nope\nx\n```\n"
        found @?= [],
    testCase "callouts: aligned at two spaces after the longest line" $ do
      (_, pl) <- layoutOk horizontalStyle "``` callouts=true\nab <1>\nabcd <2>\n```\n" []
      codeRows pl @?= [[(pad, "ab"), (pad + 30 * pt, "①")], [(pad, "abcd"), (pad + 30 * pt, "②")]],
    testCase "callouts: each line on its own when aligning does not fit; before the mark when the line does not" $ do
      (_, pl) <- layoutOk horizontalStyle "``` callouts=true\na <1>\nabcdefghijklmnopqrs <2>\n```\n" []
      codeRows pl @?= [[(pad, "a"), (pad + 15 * pt, "①")], [(pad, "abcdefghijklmnopqrs")], [(pad + 10 * pt, "②")]],
    testCase "wrap-mark: at the end of the column on the rows that continue" $ do
      let style = horizontalStyle <> TE.encodeUtf8 "\n[code]\nwrap-mark = \"↩\"\n"
      (_, pl) <- layoutOk style "```\nabcdefghijklmnopqrstuvwxyzabcd\n```\n" []
      codeRows pl @?= [[(pad, "abcdefghijklmnopqrst"), (pad + 100 * pt, "↩")], [(pad + 10 * pt, "uvwxyzabcd")]],
    testCase "continued: the text at the end of the parts before the last, one row less in them" $ do
      let style = fiveLines <> TE.encodeUtf8 "\n[code]\ncontinued = \"（続く）\"\n"
          src = "一。\n\n```\na\nb\nc\nd\ne\n```\n"
      (_, plain) <- layoutOk fiveLines src []
      -- the four lines left hold three rows and the padding, or two rows, the text and the padding
      codeSlots plain @?= [[(1, SCode 1 3 4)], [(0, SCode 4 2 3)]]
      (_, cont) <- layoutOk style src []
      codeSlots cont @?= [[(1, SCode 1 2 4)], [(0, SCode 3 3 4)]]
      case Map.elems (plCodes cont) of
        (ci : _) -> fmap (\l -> T.concat [bcText c | Box _ c <- lineItems l]) (ciContinued ci) @?= Just "（続く）"
        [] -> assertFailure "no code",
    testCase "border: a rectangle of lines of border-width around each part" $ do
      let style = fiveLines <> "\n[color.swatches]\nline = { cmyk = [0, 0, 0, 100] }\n\n[paragraph-styles.code]\nborder = \"line\"\nborder-width = \"1pt\"\n"
      contents <- miniPdf fakeProvider True style "一。\n\n二。\n\n```\na\nb\nc\nd\ne\n```\n" [] >>= pageContents
      map (length . filledRects) contents @?= [4, 4]
      case contents of
        (c : _) -> assertBool "thin" (any (any (\x -> abs (x - 1) < 0.001) . drop 2) (filledRects c))
        [] -> assertFailure "no page",
    testCase "vertical: the line numbers before the code along the line" $ do
      (_, pl) <- layoutOk pdfStyle "``` numbers=true\nx\n```\n" []
      case codeRows pl of
        [[(a, "1"), (b, "x")]] -> assertBool (show (a, b)) (a < b)
        other -> assertFailure (show other),
    testCase "@listing with the same arguments is set as the code block" $ do
      let file = [("src/a.txt", "a\nb\nc\n")]
      (_, a) <- layoutOk horizontalStyle "@listing src/a.txt numbers=true highlight=2 file=a.txt\n" file
      (_, b) <- layoutOk horizontalStyle "``` numbers=true highlight=2 file=a.txt\na\nb\nc\n```\n" []
      codeRows a @?= codeRows b,
    testCase "the features in parallel and in sequence give the same bytes" $ do
      let style = horizontalStyle <> codeBg <> "\n[code]\nnumber = \"L{n}\"\n"
          src = "@caption c\n``` numbers=true highlight=1 diff=true callouts=true file=a\n+a <1>\n-b\n c\n```\n"
      a <- miniPdf fakeProvider True style src []
      b <- miniPdf fakeProvider False style src []
      a @?= b,
    testCase "HTML: a caption and a file wrap the block in a figure" $
      withCode (horizontalStyle <> "\n[code]\nnumber = \"L{n}\"\n") "@caption 設定\n```haskell file=a.hs\nx\n```\n\n```\ny\n```\n" $ \_ page -> do
        assertBool (T.unpack page) ("<figure class=\"listing\"><figcaption><span class=\"para\">L1　設定</span></figcaption><div class=\"code-file\">a.hs</div><pre>" `T.isInfixOf` page)
        assertBool (T.unpack page) ("<pre><code>y</code></pre>" `T.isInfixOf` page),
    testCase "HTML: the lines, the line numbers, the highlight, the diff and the callouts" $
      withCode horizontalStyle "``` numbers=true highlight=1 diff=true callouts=true\n+a <1>\n-b\n c\n```\n" $ \css page -> do
        assertBool (T.unpack page) ("<span class=\"line hl add\"><span class=\"ln\" aria-hidden=\"true\">1</span><span class=\"dm\" aria-hidden=\"true\">+</span>a <span class=\"callout\">①</span></span>\n" `T.isInfixOf` page)
        assertBool (T.unpack page) ("<span class=\"line del\"><span class=\"ln\" aria-hidden=\"true\"></span><span class=\"dm\" aria-hidden=\"true\">-</span>b</span>\n" `T.isInfixOf` page)
        assertBool (T.unpack page) ("<span class=\"line\"><span class=\"ln\" aria-hidden=\"true\">2</span><span class=\"dm\" aria-hidden=\"true\"> </span>c</span>" `T.isInfixOf` page)
        assertBool (T.unpack css) (any ("user-select: none" `T.isInfixOf`) (rulesOf ".ln, .dm" css))
        assertBool (T.unpack css) (any ("background-color" `T.isInfixOf`) (rulesOf "pre .hl" css)),
    testCase "HTML: the colours of [code.colors] only when it is written" $ do
      withCode (horizontalStyle <> "\n[color.swatches]\nkw = { cmyk = [100, 50, 0, 0] }\n\n[code.colors]\nkeyword = \"kw\"\n") "```haskell\nx where\n```\n" $ \css _ ->
        assertBool (T.unpack css) (any ("color: rgb(" `T.isInfixOf`) (rulesOf "code span.kw" css))
      withCode horizontalStyle "```haskell\nx where\n```\n" $ \css _ ->
        rulesOf "code span.kw" css @?= [],
    testCase "HTML: the border of pre" $
      withCode (horizontalStyle <> "\n[color.swatches]\nline = { cmyk = [0, 0, 0, 100] }\n\n[paragraph-styles.code]\nborder = \"line\"\n") "```\nx\n```\n" $ \css _ ->
        case rulesOf "pre" css of
          [r] -> assertBool (T.unpack r) ("border: 0.25pt solid rgb(" `T.isInfixOf` r)
          other -> assertFailure (show other)
  ]
  where
    colouredStyle = horizontalStyle <> "\n[color.swatches]\nkw = { cmyk = [100, 50, 0, 0] }\n\n[code.colors]\nkeyword = \"kw\"\n"
    g04108 style src = do
      r <- buildAll style src []
      pure [(diagSeverity d, spanStart (diagSpan d), spanEnd (diagSpan d), diagMessage d) | d <- brDiagnostics r, diagCode d == DiagnosticCode "G04109"]
    uncoloured = g04108 colouredStyle
    action @?=> expected = action >>= (@?= expected)
    -- the fake fonts: a space is half an em of 10pt; the padding is 0.5zw
    sp = 5 * pt
    pad = 5 * pt
    toPt (Sp x) = fromIntegral x / 65536 :: Double
    firstColumn geom = case columnsFor geom 1 of
      (r : _) -> r
      [] -> typeAreaFor geom 1
    codeBg = "\n[color.swatches]\ncode-bg = { cmyk = [0, 0, 0, 8] }\n\n[paragraph-styles.code]\nbackground = \"code-bg\"\n"
    grid13 = replaceIn "font-size = \"10pt\"" "font-size = \"13Q\"" (replaceIn "line-pitch = \"15pt\"" "line-pitch = \"22H\"" horizontalStyle)
    -- every line but the last ends after a slash or a Japanese character
    assertSlashBreaks pl = do
      let ls = map (lineItems . slLine) (Map.elems (plLines pl))
          texts = [T.concat [bcText c | Box _ c <- l] | l <- ls]
      assertBool (show texts) (length texts > 1 && all (\t -> "/" `T.isSuffixOf` t || maybe False ((> '\x7f') . snd) (T.unsnoc t)) (take (length texts - 1) texts))
      assertBool (show texts) (T.concat texts == "あいうえおmodules/golem-driver/src/Golem/Driver/Pdf.hs")
      assertBool "no hyphen" (null [() | l <- ls, Penalty w _ (PatternHyphen _) <- take 1 (reverse l), w > 0])
    withCode style src k = withSystemTempDirectory "golem-code-html" $ \tmp -> do
      -- The stylesheet uses embedded font families in these tests (root ADR 0423).
      let body = "\n[fonts.body]\nja = \"fonts/NotoSerifJP-Regular.otf\"\nja-license = \"fonts/LICENSE-NotoSerifJP.txt\"\n"
          fonts = tmp </> "fonts"
          copyFont sourceDir name = copyFile (sourceDir </> name) (fonts </> name)
      BS.writeFile (tmp </> "manifest.toml") (miniManifest <> "\n[targets.html]\nfonts = \"embed\"\n")
      BS.writeFile (tmp </> "style.toml") (style <> body)
      createDirectoryIfMissing True fonts
      mapM_ (copyFont "../../samples/kanikosen/fonts") ["NotoSerifJP-Regular.otf", "LICENSE-NotoSerifJP.txt"]
      mapM_ (copyFont "../golem-font/test/fonts") ["SourceSansPro-Regular.otf", "OFL.txt"]
      BS.writeFile (tmp </> "a.gm") (TE.encodeUtf8 src)
      r <- build (defaultOptions tmp) {optTargets = Just [TargetHtml]}
      assertEqual "no errors" [] (map diagCode (filter isError (brDiagnostics r)))
      css <- TIO.readFile (tmp </> "build/html/style.css")
      page <- TIO.readFile (tmp </> "build/html/a.html")
      k css page

-- ------------------------------------------------------------------ the background of inline code (golem-driver ADR 0029)

{- | The runs of boxes with a background on each line of a layout, in the
order of the lines: the start of the first box and the end of the last,
from the line start.
-}
backgroundRuns :: PdfLayout -> [(Sp, Sp)]
backgroundRuns pl =
  [ (slIndent sl + s0, slIndent sl + e0)
  | sl <- Map.elems (plLines pl),
    let bs = [(off, off + w) | (Box w c, off) <- placeLine (slLine sl), isJust (lkBackground (bcLook c))],
    not (null bs),
    let s0 = minimum (map fst bs)
        e0 = maximum (map snd bs)
  ]

-- | The em box of a horizontal glyph of a size drawn at a baseline point: x0, y0, x1, y1 in pt.
emBox :: Drawn -> (Double, Double, Double, Double)
emBox d =
  let x = read (BC.unpack (dX d))
      y = read (BC.unpack (dY d))
      s = read (BC.unpack (dSize d))
   in (x, y - 0.12 * s, x + s, y + 0.88 * s)

-- | Whether the em box of a glyph and a filled rectangle overlap.
overlaps :: (Double, Double, Double, Double) -> [Double] -> Bool
overlaps (a0, b0, a1, b1) r = case r of
  [x, y, w, h] -> a0 < x + w - 0.001 && x < a1 - 0.001 && b0 < y + h - 0.001 && y < b1 - 0.001
  _ -> False

inlineCodeBackgroundTests :: [TestTree]
inlineCodeBackgroundTests =
  [ testCase "background and padding of @style-def character code are drawn as those of style.toml (golem-driver ADR 0029)" $ do
      let swatch = "\n[color.swatches]\ncode-bg = { cmyk = [0, 0, 0, 8] }\n"
          src = "あ[code: manifest.toml]い\n"
          set style source = do
            (_, pl) <- layoutOk style source []
            drawn <- miniPdf fakeProvider True style source [] >>= pageContents
            pure (backgroundRuns pl, drawn)
      toml <- set (horizontalStyle <> swatch <> "\n[character-styles.code]\nbackground = \"code-bg\"\npadding = \"0.5zw\"\n") src
      local <- set (horizontalStyle <> swatch) ("@style-def character code background=code-bg padding=0.5zw\n\n" <> src)
      plain <- set (horizontalStyle <> swatch) src
      assertBool "a background" (length (fst toml) == 1)
      assertBool "the keys change the page" (toml /= plain)
      local @?= toml,
    testCase "horizontal: one rectangle of the swatch from the first box to the end of the last, the face of the line, before the text" $ do
      let src = "あ[code: manifest.toml]い\n"
      (geom, pl) <- layoutOk (horizontalStyle <> cbg) src []
      contents <- miniPdf fakeProvider True (horizontalStyle <> cbg) src [] >>= pageContents
      case (contents, backgroundRuns pl) of
        (c : _, [(s0, e0)]) -> do
          case filledRects c of
            [[x, y, w, h]] -> do
              approx x (toPt (rectX (firstColumn geom) + s0))
              approx w (toPt (e0 - s0))
              -- 13 characters of 5pt and the padding of 0.25zw on both sides
              approx w 70
              approx h 10
              case [d | d <- drawnGlyphs c, dGlyph d == fromEnum 'm'] of
                (d : _) -> approx y (read (BC.unpack (dY d)) - 1.2)
                [] -> assertFailure "no m"
            other -> assertFailure (show other)
          assertBool "the colour" ("0 0 0 0.08 k" `BS.isInfixOf` c)
          let (before, _) = BS.breakSubstring "<3042>" c
          assertBool "before the text" (" re f" `BS.isInfixOf` before)
        (cs, runs) -> assertFailure (show (length cs, runs)),
    testCase "code with padding after it ends its rectangle before code of the same swatch without padding" $ do
      -- ab: two characters of 5pt and 2.5pt on both sides; cd of the style kw, based on code, without padding
      let kw = "\n[character-styles.kw]\nbased-on = \"code\"\npadding = \"0zw\"\n"
      contents <- miniPdf fakeProvider True (horizontalStyle <> cbg <> kw) "[code: ab][style kw: cd]\n" [] >>= pageContents
      case concatMap filledRects contents of
        [[x1, _, w1, _], [x2, _, w2, _]] -> do
          approx w1 15
          approx w2 10
          approx x2 (x1 + w1)
        other -> assertFailure (show other),
    testCase "the space inside the code is painted" $ do
      contents <- miniPdf fakeProvider True (horizontalStyle <> cbg) "[code: a b]\n" [] >>= pageContents
      case concatMap filledRects contents of
        [[_, _, w, _]] -> approx w 20
        other -> assertFailure (show other),
    testCase "code broken after a slash: a rectangle on each line, cut at the boxes without padding" $ do
      let src = T.replicate 6 "あ" <> "[code: modules/golem-driver/src]\n"
      (_, pl) <- layoutOk (horizontalStyle <> cbg) src []
      contents <- miniPdf fakeProvider True (horizontalStyle <> cbg) src [] >>= pageContents
      let runs = backgroundRuns pl
          rects = concatMap filledRects contents
          bgBoxes = [[c | Box _ c <- lineItems (slLine sl), isJust (lkBackground (bcLook c))] | sl <- Map.elems (plLines pl)]
      length runs @?= 2
      length rects @?= 2
      [round (w * 1000) :: Integer | [_, _, w, _] <- rects] @?= [round (toPt (e - s) * 1000) | (s, e) <- runs]
      case filter (not . null) bgBoxes of
        [l1@(f : _), l2] -> do
          map bcPadEnd l1 @?= map (const 0) l1
          map bcPadStart l2 @?= map (const 0) l2
          bcPadStart f @?= 2 * pt + Sp (unSp pt `div` 2)
          map bcPadEnd (take 1 (reverse l2)) @?= [2 * pt + Sp (unSp pt `div` 2)]
        other -> assertFailure (show (length other)),
    testCase "vertical: centred on the line, as wide as its size, from the top along the line" $ do
      let src = "あ[code: abc]い\n"
      (_, pl) <- layoutOk (pdfStyle <> cbg) src []
      contents <- miniPdf fakeProvider True (pdfStyle <> cbg) src [] >>= pageContents
      let s13 = toPt (maybe 0 (dimToSp 0) (parseDim "13Q"))
      case (concatMap filledRects contents, backgroundRuns pl, concatMap drawnGlyphs contents) of
        ([[x, _, w, h]], [(s0, e0)], ds) -> do
          approx w s13
          approx h (toPt (e0 - s0))
          case [d | d <- ds, dGlyph d == fromEnum 'あ'] of
            (d : _) -> approx (x + w / 2) (read (BC.unpack (dX d)))
            [] -> assertFailure "no あ"
        other -> assertFailure (show other),
    testCase "ruby on the code: the reading outside the rectangle and drawn after it" $ do
      content <- miniPdf fakeProvider True (horizontalStyle <> cbg) "あ[code: [ruby あたい: 値]x]\n" [] >>= fmap BS.concat . inflateAll
      let rects = filledRects content
          readings = [d | d <- drawnGlyphs content, dSize d == "5"]
      length rects @?= 1
      assertBool "readings" (length readings == 3)
      assertBool (show (rects, map emBox readings)) (not (any (\d -> any (overlaps (emBox d)) rects) readings))
      let (before, _) = BS.breakSubstring "<3042>" content
      assertBool "the rectangle first" (" re f" `BS.isInfixOf` before),
    testCase "ruby before and after the code: the readings do not touch the rectangle" $ do
      content <- miniPdf fakeProvider True (horizontalStyle <> cbg) "[ruby かんじかん: 漢][code: ab][ruby じじじじ: 字]\n" [] >>= fmap BS.concat . inflateAll
      let rects = filledRects content
          readings = [d | d <- drawnGlyphs content, dSize d == "5"]
      length rects @?= 1
      assertBool "readings" (length readings == 9)
      assertBool (show (rects, map emBox readings)) (not (any (\d -> any (overlaps (emBox d)) rects) readings)),
    testCase "kenten on the code and beside it: the marks do not touch the rectangle" $ do
      content <- miniPdf fakeProvider True (horizontalStyle <> cbg) "[kenten: あ[code: abc]い]\n" [] >>= fmap BS.concat . inflateAll
      let rects = filledRects content
          marks = [d | d <- drawnGlyphs content, dSize d == "5"]
      length rects @?= 1
      assertBool "marks" (length marks >= 2)
      assertBool (show (rects, map emBox marks)) (not (any (\d -> any (overlaps (emBox d)) rects) marks)),
    testCase "ruby on the next line does not touch the rectangle" $ do
      let style = replaceIn "lines = 30" "lines = 20" (replaceIn "line-pitch = \"15pt\"" "line-pitch = \"20pt\"" horizontalStyle) <> cbg
      content <- miniPdf fakeProvider True style ("[code: abcdefghijklmnopqrstuvw]\n\n[ruby かん: 漢]" <> T.replicate 10 "字" <> "\n") [] >>= fmap BS.concat . inflateAll
      let rects = filledRects content
          readings = [d | d <- drawnGlyphs content, dSize d == "5"]
      length rects @?= 1
      assertBool "readings" (length readings == 2)
      assertBool (show (rects, map emBox readings)) (not (any (\d -> any (overlaps (emBox d)) rects) readings)),
    testCase "code in a footnote and in a table cell has a rectangle" $ do
      contents <- miniPdf fakeProvider True (horizontalStyle <> cbg) "本文[note: 注の[code: x]。]。\n\n| a | b |\n|---|---|\n| [code: c] | d |\n" [] >>= pageContents
      -- the rules of the table are filled rectangles too
      plain <- miniPdf fakeProvider True (horizontalStyle <> cbg) "本文[note: 注のx。]。\n\n| a | b |\n|---|---|\n| c | d |\n" [] >>= pageContents
      length (concatMap filledRects contents) - length (concatMap filledRects plain) @?= 2,
    testCase "a book without inline code draws no rectangle" $ do
      contents <- miniPdf fakeProvider True (horizontalStyle <> cbg) "本文。\n" [] >>= pageContents
      concatMap filledRects contents @?= [],
    -- the parser takes the spaces at the ends of an argument away; an escaped space stays
    testCase "golem-layout ADR 0048 D6: the rectangle ends with the padding after the character before a space of code; the space is after it" $
      forM_ [("horizontal", horizontalStyle), ("vertical", pdfStyle)] $ \(name, style) -> do
        (_, pl) <- layoutOk (style <> cbg) "あ[code: 漢\\ ]い\n" []
        let placed = [(it, slIndent sl + off) | sl <- Map.elems (plLines pl), (it, off) <- placeLine (slLine sl)]
            kan = [(off, w, c) | (Box w c, off) <- placed, bcText c == "漢"]
            glueAfter = [(off, w) | ((Box _ c, _), (Glue w _ _ _ _, off)) <- zip placed (drop 1 placed), bcText c == "漢"]
        case (kan, glueAfter, backgroundRuns pl) of
          ([(off, w, c)], [(g, gw)], [(s0, e0)]) -> do
            let pad = lkPadding (bcLook c)
            assertBool name (pad > 0 && gw > 0)
            assertEqual name (pad, pad) (bcPadStart c, bcPadEnd c)
            assertEqual name (off, off + w) (s0, e0)
            assertBool name (g >= e0)
          other -> assertFailure (name <> ": " <> show other),
    testCase "golem-layout ADR 0048 D6: in the PDF, the rectangle of 漢 with a space after it is 10pt and the padding on both sides wide" $ do
      contents <- miniPdf fakeProvider True (horizontalStyle <> cbg) "あ[code: 漢\\ ]い\n" [] >>= pageContents
      case concatMap filledRects contents of
        [[_, _, w, _]] -> approx w 15
        other -> assertFailure (show other),
    testCase "golem-layout ADR 0048 D7: the HTML and the EPUB of code with spaces at its ends are as before, the HTML in the syntax of root ADR 0432" $
      withSystemTempDirectory "golem-code-padding" $ \tmp -> do
        BS.writeFile (tmp </> "manifest.toml") (miniManifest <> "\n[targets.html]\n")
        BS.writeFile (tmp </> "style.toml") (withBodyFont (horizontalStyle <> cbg))
        BS.writeFile (tmp </> "a.gm") (TE.encodeUtf8 "あ[code: \\ 漢]い\n\nあ[code: 漢\\ ]い\n\nあ[code: 漢\\ ]\n\nあ[code: \\ ]い\n")
        r <- build (defaultOptions tmp) {optTargets = Just [TargetHtml, TargetEpub]}
        assertEqual "no errors" [] (map diagCode (filter isError (brDiagnostics r)))
        files <- (<>) <$> filesUnder (tmp </> "build/html") <*> filesUnder (tmp </> "build/epub")
        bytes <- mapM BS.readFile files
        let digest = hex (sha256 (BS.concat [BC.pack (drop (length tmp) f) <> "\0" <> b <> "\0" | (f, b) <- zip files bytes]))
        -- the digest from the build before golem-layout ADR 0048, with the HTML of root ADR 0432
        digest @?= "d64033227477762746e47ac1bee12a79fbf73de23395df5a735049c79bfb3157",
    testCase "HTML: the background and the padding of code" $
      withCodeHtml (horizontalStyle <> cbg) "[code: y]\n" $ \css ->
        rulesOf "code" css @?= ["code { background-color: rgb(235, 235, 235); padding-inline: 0.25em; }"]
  ]
  where
    cbg = "\n[color.swatches]\ncode-bg = { cmyk = [0, 0, 0, 8] }\n\n[character-styles.code]\nbackground = \"code-bg\"\n"
    toPt (Sp x) = fromIntegral x / 65536 :: Double
    approx a b = assertBool (show (a, b)) (abs (a - b) < 0.001)
    firstColumn geom = case columnsFor geom 1 of
      (r : _) -> r
      [] -> typeAreaFor geom 1
    -- the files under a directory, in order
    filesUnder dir = do
      names <- sort <$> listDirectory dir
      concat
        <$> mapM
          ( \n -> do
              let f = dir </> n
              isDir <- doesDirectoryExist f
              if isDir then filesUnder f else pure [f]
          )
          names
    hex = hexOf
    withCodeHtml style src k = withSystemTempDirectory "golem-code-html" $ \tmp -> do
      BS.writeFile (tmp </> "manifest.toml") (miniManifest <> "\n[targets.html]\n")
      BS.writeFile (tmp </> "style.toml") (withBodyFont style)
      BS.writeFile (tmp </> "a.gm") (TE.encodeUtf8 src)
      r <- build (defaultOptions tmp) {optTargets = Just [TargetHtml]}
      assertEqual "no errors" [] (map diagCode (filter isError (brDiagnostics r)))
      TIO.readFile (tmp </> "build/html/style.css") >>= k

-- ------------------------------------------------------------------ ruby and kenten after a code block (golem-driver ADR 0033)

codeBlockRubyTests :: [TestTree]
codeBlockRubyTests =
  [ testCase "the overhang of a reading of 10pt type: 5.6pt above the face" $
      rubyOverhang False (10 * pt) (10 * pt) (5 * pt) 0 @?= Sp (round (5.6 * 65536 :: Rational)),
    testCase "10pt on 17pt: no ruby does not reach, a reading of 10pt type does; on 25pt it does not" $ do
      let reading = rubyOverhang False (10 * pt) (10 * pt) (5 * pt) 0
      reachesBackground (17 * pt) (10 * pt) 0 (lineOverhang False (10 * pt) (const 0) plainLine) @?= False
      reachesBackground (17 * pt) (10 * pt) 0 reading @?= True
      reachesBackground (25 * pt) (10 * pt) 0 reading @?= False,
    testCase "a border of 1pt: 3.1pt reaches, 2.9pt does not" $ do
      reachesBackground (17 * pt) (10 * pt) pt (Sp (round (3.1 * 65536 :: Rational))) @?= True
      reachesBackground (17 * pt) (10 * pt) pt (Sp (round (2.9 * 65536 :: Rational))) @?= False,
    testCase "kenten reaches half the size of its character out of the face" $ do
      let central = baselineRatio - 1 / 2
      kentenOverhang False (10 * pt) (10 * pt) central 0 @?= 5 * pt
      reachesBackground (17 * pt) (10 * pt) 0 (kentenOverhang False (10 * pt) (10 * pt) central 0) @?= True,
    testCase "a border of 1pt: exactly 3pt, half the leading less half the border, does not reach" $
      reachesBackground (17 * pt) (10 * pt) pt (3 * pt) @?= False,
    testCase "vertical: the reading of 10pt type reaches 5pt right of the face" $
      -- the centre of the reading 5pt + 2.5pt right of the centre line, its right edge 2.5pt further, less half the face
      rubyOverhang True (10 * pt) (10 * pt) (5 * pt) 0 @?= 5 * pt,
    testCase "vertical: kenten reaches half the size of its character right of the face" $
      kentenOverhang True (10 * pt) (10 * pt) 0 0 @?= 5 * pt,
    testCase "a line with a ruby box: the overhang of its reading, 5.6pt" $
      lineOverhang False (10 * pt) (const 0) (lineOf [rubyBox KindRuby "漢|かん" []]) @?= Sp (round (5.6 * 65536 :: Rational)),
    testCase "a group ruby box overhangs as a mono ruby box does" $
      lineOverhang False (10 * pt) (const 0) (lineOf [rubyBox KindGroupRuby "漢字|かんじ" []]) @?= Sp (round (5.6 * 65536 :: Rational)),
    testCase "the largest base character sets the baseline of the reading" $
      -- 20pt above the base, the reading's top 0.88 × 5pt above that, less the face 8.8pt: 15.6pt
      lineOverhang False (10 * pt) (const 0) (lineOf [rubyBox KindRuby "漢字|かんじ" [plainLook "body" (10 * pt), plainLook "body" (20 * pt)]])
        @?= Sp (round (15.6 * 65536 :: Rational)),
    testCase "a ruby box without a reading does not overhang" $
      lineOverhang False (10 * pt) (const 0) (lineOf [rubyBox KindRuby "漢|" []]) @?= 0,
    testCase "a kenten box overhangs only when its look has a mark" $ do
      let central = const (baselineRatio - 1 / 2)
          kenten shape = Box (10 * pt) (BoxContent "漢" False 0 0 (fromEnum KindKenten) (plainLook "body" (10 * pt)) {lkKenten = shape} 0 0 [] 0 0 noBoxSource Nothing noLeaf 0 Nothing Nothing Nothing)
      lineOverhang False (10 * pt) central (lineOf [kenten (Just KentenSesame)]) @?= 5 * pt
      lineOverhang False (10 * pt) central (lineOf [kenten Nothing]) @?= 0,
    testCase "the overhang of a line is that of its highest box" $
      lineOverhang False (10 * pt) (const 0) (lineOf [rubyBox KindRuby "漢|かん" [], rubyBox KindRuby "字|じ" [plainLook "body" (20 * pt)]])
        @?= Sp (round (15.6 * 65536 :: Rational)),
    testCase "a paragraph with ruby after a code block with a background: one grid line between, the reading off the background" $ do
      let src = "```\na\n```\n\n[ruby かん: 漢]字。\n"
      (_, pl) <- layoutOk (horizontalStyle <> codeBg) src []
      firstLineSlot pl @?= Just (codeEnd pl + 1)
      content <- miniPdf fakeProvider True (horizontalStyle <> codeBg) src [] >>= fmap BS.concat . inflateAll
      let readings = [d | d <- drawnGlyphs content, dSize d == "5"]
      assertBool "readings" (length readings == 2)
      assertBool (show (filledRects content, map emBox readings)) (not (any (\d -> any (overlaps (emBox d)) (filledRects content)) readings)),
    testCase "without ruby the paragraph follows the code block on the next grid line" $ do
      (_, pl) <- layoutOk (horizontalStyle <> codeBg) "```\na\n```\n\n漢字。\n" []
      firstLineSlot pl @?= Just (codeEnd pl),
    testCase "a code block without background, band or border takes no space line" $ do
      (_, pl) <- layoutOk horizontalStyle "```\na\n```\n\n[ruby かん: 漢]字。\n" []
      firstLineSlot pl @?= Just (codeEnd pl),
    testCase "kenten after a code block with a background takes a space line too" $ do
      (_, pl) <- layoutOk (horizontalStyle <> codeBg) "```\na\n```\n\n[kenten: 漢]字。\n" []
      firstLineSlot pl @?= Just (codeEnd pl + 1),
    testCase "vertical: the reading after a code block is off the background" $ do
      let src = "```\na\n```\n\n[ruby かん: 漢]字。\n"
      content <- miniPdf fakeProvider True (pdfStyle <> codeBg) src [] >>= fmap BS.concat . inflateAll
      let ds = drawnGlyphs content
          sizeOf d = read (BC.unpack (dSize d)) :: Double
          big = maximum (map sizeOf ds)
          readings = [d | d <- ds, sizeOf d < big * 0.6]
          vbox d =
            let x = read (BC.unpack (dX d))
                y = read (BC.unpack (dY d))
                s = sizeOf d
             in (x - s / 2, y - s, x + s / 2, y)
      length readings @?= 2
      assertBool (show (filledRects content, map vbox readings)) (not (any (\d -> any (overlaps (vbox d)) (filledRects content)) readings)),
    testCase "a code block that ends a column: the paragraph with ruby starts the next one, with no space line" $ do
      (_, pl) <- layoutOk (fiveLines <> codeBg) "一。\n\n二。\n\n三。\n\n```\na\n```\n\n[ruby かん: 漢]字。\n" []
      case gridPages pl of
        [_, p2] -> take 1 [s | (s, SLine _) <- poSlots p2] @?= [0]
        ps -> assertFailure (show (map poSlots ps)),
    testCase "a blank line after a code block with a background takes the place of the space line (docs/adr ADR 0046)" $ do
      (_, pl) <- layoutOk (horizontalStyle <> codeBg) "```\na\n```\n\n@blank-line\n\n[ruby かん: 漢]字。\n" []
      firstLineSlot pl @?= Just (codeEnd pl + 1),
    testCase "two builds with ruby after a code block give the same bytes" $ do
      let src = "```\na\n```\n\n[ruby かん: 漢]字。\n"
      a <- miniPdf fakeProvider True (horizontalStyle <> codeBg) src []
      b <- miniPdf fakeProvider False (horizontalStyle <> codeBg) src []
      assertBool "the same bytes" (a == b)
  ]
  where
    codeBg = "\n[color.swatches]\ncode-bg = { cmyk = [0, 0, 0, 8] }\n\n[paragraph-styles.code]\nbackground = \"code-bg\"\n"
    plainLine = Line [] 0 0 0 (0, 0) 0 (0, 0) Nothing AdjustUniform
    lineOf items = Line items 0 0 0 (0, 0) 0 (0, 0) Nothing AdjustUniform
    -- a ruby box of the kind set at 10pt, its reading at half that; its base characters at 10pt unless given
    rubyBox kind text bases = Box (10 * pt) (BoxContent text False 0 0 (fromEnum kind) (plainLook "body" (10 * pt)) 0 0 bases 0 0 noBoxSource Nothing noLeaf 0 Nothing Nothing Nothing)
    firstPage pl = take 1 (gridPages pl)
    -- the grid line after the code block of the first page
    codeEnd pl = sum (take 1 [s + n | p <- firstPage pl, (s, SCode _ _ n) <- poSlots p])
    firstLineSlot pl = case [s | p <- firstPage pl, (s, SLine _) <- poSlots p] of
      (s : _) -> Just s
      [] -> Nothing

-- ------------------------------------------------------------------ the text layer of ligatures (golem-driver ADR 0030)

-- | The bfchar entries of every ToUnicode CMap of a PDF: code to text.
toUnicodeEntries :: [BS.ByteString] -> Map.Map Int T.Text
toUnicodeEntries streams =
  Map.fromList
    [ (hexInt (strip c), TE.decodeUtf16BE (unhex (strip t)))
    | s <- streams,
      "beginbfchar" `BS.isInfixOf` s,
      l <- BC.lines s,
      [c, t] <- [BC.words l],
      "<" `BS.isPrefixOf` c,
      "<" `BS.isPrefixOf` t
    ]
  where
    strip = BC.filter (`notElem` ("<>" :: String))
    unhex b = BS.pack [fromIntegral (hexInt (BS.take 2 (BS.drop i b))) | i <- [0, 2 .. BS.length b - 2]]

-- | A hexadecimal number; 0 when it is not one.
hexInt :: BS.ByteString -> Int
hexInt b = case readHex (BC.unpack b) of
  [(n, "")] -> n
  _ -> 0

{- | The Japanese fonts of the tests of root ADR 0673, by their file names in
the project: Noto Serif JP composes or positions a kana and U+3099, the
subset of Source Han Sans draws the substitute of the voiced sound mark
after ャ.
-}
dakutenFonts :: [(String, FilePath)]
dakutenFonts =
  [ ("NotoSerifJP-Regular.otf", "../../samples/kanikosen/fonts/NotoSerifJP-Regular.otf"),
    ("SourceHanSans-Regular_subset.otf", "../golem-font/test/fonts/SourceHanSans-Regular_subset.otf")
  ]

{- | The text of a content stream as a reader that honours ActualText gets
it: each glyph by the ToUnicode entries, a marked span by its replacement
(ASCII literals only).
-}

-- | The colour fonts of the fixtures, the match of unicode-fonts that selects one, and a glyph of it (root ADR 0598).
colourSamples :: [(FilePath, T.Text, T.Text)]
colourSamples =
  [ ("test_glyphs-glyf_colr_1.ttf", "U+F0000..U+F1FFF", "\xF0E00"),
    ("NotoColorEmojiCOLRv1-subset.ttf", "emoji", "\x1F600"),
    ("NotoColorEmoji-subset.ttf", "emoji", "\x1F600")
  ]

-- | A PDF with the COLR test glyphs for the private use characters from U+F0000 (root ADR 0596).
testGlyphsPdf :: BS.ByteString -> T.Text -> IO (BuildResult, ColourPdf)
testGlyphsPdf style source = do
  noto <- notoBytes
  colour <- BS.readFile "test/fixtures/colour-fonts/test_glyphs-glyf_colr_1.ttf"
  colourPdf (style <> colourStyle "U+F0000..U+F1FFF") [("fonts/body.otf", noto), ("fonts/colour.ttf", colour)] source

-- | A PDF of Noto Serif JP with the bitmap emoji of Noto Color Emoji (root ADR 0594).
notoEmojiPdf :: Target -> BS.ByteString -> T.Text -> IO (BuildResult, ColourPdf)
notoEmojiPdf target style source = do
  noto <- notoBytes
  emoji <- BS.readFile "test/fixtures/colour-fonts/NotoColorEmoji-subset.ttf"
  colourPdfFor target (style <> colourStyle "emoji") [("fonts/body.otf", noto), ("fonts/colour.ttf", emoji)] source

-- | The manifest of 'colourPdf' with a value of color-glyphs in [targets.pdf] (root ADR 0644).
colorGlyphsManifest :: T.Text -> BS.ByteString
colorGlyphsManifest value = replaceIn "[targets.pdf]\n" ("[targets.pdf]\ncolor-glyphs = \"" <> value <> "\"\n") miniManifest <> "\n[targets.pdf-screen]\n"

{- | A PDF for print with color-glyphs = "flatten" (root ADR 0644), of
Noto Serif JP and an emoji font of the fixtures, in a style with the
paths of the master page.
-}
flattenedPdf :: FilePath -> BS.ByteString -> T.Text -> IO (BuildResult, ColourPdf)
flattenedPdf font extra source = do
  noto <- notoBytes
  emoji <- BS.readFile ("test/fixtures/colour-fonts/" <> font)
  colourPdfWith (colorGlyphsManifest "flatten") TargetPdf (horizontalStyle <> colourStyle "emoji" <> extra) [("fonts/body.otf", noto), ("fonts/colour.ttf", emoji)] source

{- | The swatches pale (10% cyan) and ink, for the grounds of flattened
emoji.
-}
groundSwatches :: BS.ByteString
groundSwatches = "\n[color.swatches.pale]\ncmyk = [10, 0, 0, 0]\n[color.swatches.ink]\ncmyk = [0, 0, 0, 100]\n"

{- | A path of the master page stroked with a line of 1pt in pale, in pt
from the top left corner of the trimmed page: 海😀海 puts the emoji from
66.69pt to 76.69pt across and from 51.0pt to 61.0pt down.
-}
masterLine :: BS.ByteString -> BS.ByteString
masterLine path =
  groundSwatches
    <> "[line-styles.across]\nweight = \"1pt\"\ncolor = \"pale\"\n[paths.ground]\nunit = \"pt\"\npath = \""
    <> path
    <> "\"\nline-style = \"across\"\n[masters.body]\npaths = [\"ground\"]\n"

{- | A path of the master page filled with a gradient, in pt as for
'masterLine'.
-}
masterFill :: BS.ByteString -> BS.ByteString -> BS.ByteString
masterFill path fill =
  groundSwatches
    <> "[gradients.wash]\nkind = \"linear\"\nfrom = [\"0pt\", \"0pt\"]\nto = [\"200pt\", \"0pt\"]\nstops = [{ at = 0, color = \"pale\" }, { at = 1, color = \"ink\" }]\n"
    <> "[paths.ground]\nunit = \"pt\"\npath = \""
    <> path
    <> "\"\nfill = \""
    <> fill
    <> "\"\n[masters.body]\npaths = [\"ground\"]\n"

{- | The CMYK samples of the one image of a PDF drawn at 600 pixels an inch,
found among its streams by their length.
-}
cmykSamplesOf :: ColourPdf -> Maybe BS.ByteString
cmykSamplesOf pdf = case imageSizes (pageContent pdf) of
  [(w, h)] ->
    let cols = round (w * 600 / 72) :: Int
        rows = round (h * 600 / 72) :: Int
     in case [st | st <- cpStreams pdf, BS.length st == cols * rows * 4] of
          [st] -> Just st
          _ -> Nothing
  _ -> Nothing

{- | 海, an emoji colour glyph, 海 in horizontal text, with no space
between them: the glyph advances one em, and its one image is in
the box of that advance and the virtual body, its larger side one em, its
centre at the centre of the box (root ADR 0644). The size is 10pt; the
virtual body runs from 1.2pt below the baseline to 8.8pt above it.
-}
withinEmBox :: ColourPdf -> Assertion
withinEmBox pdf = case (imageMatrices (pageContent pdf), textGlyphs (pageContent pdf)) of
  ([m@(a, b, c, d, e, f)], [g1, g2]) -> do
    let num t = read (BC.unpack t) :: Double
        x0 = num (dX g1) + 10
        base = num (dY g1)
        near x y = abs (x - y) <= 0.01
    assertBool (show (dX g1, dX g2)) (near (num (dX g2)) (x0 + 10))
    assertBool (show m) (b == 0 && c == 0 && near (max a d) 10)
    assertBool (show (m, x0)) (near (e + a / 2) (x0 + 5) && near (f + d / 2) (base + 3.8))
    assertBool (show (m, x0)) (e >= x0 - 0.01 && e + a <= x0 + 10.01 && f >= base - 1.21 && f + d <= base + 8.81)
  other -> assertFailure (show other)

-- | Bytes in lower-case hexadecimal.
hexOf :: BS.ByteString -> String
hexOf = concatMap (\w -> [digits !! fromIntegral (w `div` 16), digits !! fromIntegral (w `mod` 16)]) . BS.unpack
  where
    digits = "0123456789abcdef"

-- | The style of the colour tests in vertical text (root ADR 0629).
colourVerticalStyle :: BS.ByteString
colourVerticalStyle = replaceIn "lines = 30" "lines = 20" (replaceIn "horizontal" "vertical" horizontalStyle)

{- | 海1海 or 海❤海, the digit or the heart without VS16 from Noto Color
Emoji, as the study of root ADR 0629 set them.
-}
notoSubsetPdf :: BS.ByteString -> Char -> IO (BuildResult, ColourPdf)
notoSubsetPdf style ch = do
  noto <- notoBytes
  emoji <- BS.readFile "test/fixtures/colour-fonts/NotoColorEmoji-subset.ttf"
  let match = if ch == '1' then "U+0031" else "U+2764"
  colourPdf (style <> colourStyle match) [("fonts/body.otf", noto), ("fonts/colour.ttf", emoji)] (T.pack ['\x6D77', ch, '\x6D77', '\n'])

{- | The matrices that map the unit square of each image a content stream
draws onto the page: the cm of the image after the cm of the q it is in.
-}
imageMatrices :: BS.ByteString -> [(Double, Double, Double, Double, Double, Double)]
imageMatrices content = go [identity] [] (BC.words content)
  where
    identity = (1, 0, 0, 1, 0, 0)
    go _ _ [] = []
    go stack@(m : rest) operands (w : ws) = case w of
      "q" -> go (m : stack) [] ws
      "Q" -> go (if null rest then stack else rest) [] ws
      "cm" | [f, e, d, c, b, a] <- take 6 operands -> go (times (a, b, c, d, e, f) m : rest) [] ws
      "Do" -> m : go stack [] ws
      _ | Just v <- number w -> go stack (v : operands) ws
      _ -> go stack [] ws
    go [] _ _ = []
    times (a, b, c, d, e, f) (a', b', c', d', e', f') =
      (a * a' + b * c', a * b' + b * d', c * a' + d * c', c * b' + d * d', e * a' + f * c' + e', e * b' + f * d' + f')
    number v = case reads (BC.unpack (if "." `BS.isPrefixOf` v then "0" <> v else if "-." `BS.isPrefixOf` v then "-0" <> BS.drop 1 v else v)) of
      [(x, "")] -> Just (x :: Double)
      _ -> Nothing

-- | The lengths of the two sides of an image, along its width and its height.
imageSides :: (Double, Double, Double, Double, Double, Double) -> [Double]
imageSides (a, b, c, d, _, _) = [sqrt (a * a + b * b), sqrt (c * c + d * d)]

-- | The placements of the images a content stream draws: @w 0 0 h x y cm /ImN Do Q@.
imagePlacements :: BS.ByteString -> [(Double, Double, Double, Double)]
imagePlacements content =
  [ (num w, num h, num x, num y)
  | l <- BC.lines content,
    " Do Q" `BS.isSuffixOf` l,
    "q" : w : _ : _ : h : x : y : "cm" : _ <- [BC.words l]
  ]
  where
    num v = read (BC.unpack (if "." `BS.isPrefixOf` v then "0" <> v else if "-." `BS.isPrefixOf` v then "-0" <> BS.drop 1 v else v)) :: Double

imageOrigins :: BS.ByteString -> [(Double, Double)]
imageOrigins content = [(x, y) | (_, _, x, y) <- imagePlacements content]

imageSizes :: BS.ByteString -> [(Double, Double)]
imageSizes content = [(w, h) | (w, h, _, _) <- imagePlacements content]

-- | The colours of the sRGB fills of a content stream, in order, from 0 to 255.
fillColours :: BS.ByteString -> [(Int, Int, Int)]
fillColours content =
  [ (byte r, byte g, byte b)
  | l <- BC.lines content,
    "/GolemSRGB cs " `BS.isPrefixOf` l,
    r : g : b : _ <- [drop 2 (BC.words l)]
  ]
  where
    byte w = round (read (BC.unpack (if "." `BS.isPrefixOf` w then "0" <> w else w)) * 255 :: Double) :: Int

-- | The widths of the image XObjects of a PDF that are not soft masks.
imageWidths :: BS.ByteString -> [Int]
imageWidths pdf =
  [ w
  | object <- splitOn "endobj" pdf,
    let header = fst (BS.breakSubstring "stream" object),
    "/Subtype /Image" `BS.isInfixOf` header,
    not ("/DeviceGray" `BS.isInfixOf` header),
    Just w <- [widthOf header]
  ]
  where
    widthOf d = case BS.breakSubstring "/Width " d of
      (_, rest) | not (BS.null rest) -> fst <$> BC.readInt (BS.drop 7 rest)
      _ -> Nothing
    splitOn pat b = case BS.breakSubstring pat b of
      (x, rest) | BS.null rest -> [x]
      (x, rest) -> x : splitOn pat (BS.drop (BS.length pat) rest)

imageCount :: ColourPdf -> Int
imageCount = length . imageWidths . cpRaw

-- | The number of images a content stream draws.
imagesDrawn :: BS.ByteString -> Int
imagesDrawn content = length (filter (" Do Q" `BS.isSuffixOf`) (BC.lines content))

-- | A body font of Noto Serif JP and a colour font for the characters of a match.
colourStyle :: T.Text -> BS.ByteString
colourStyle match = "\n[fonts.body]\nja = 'fonts/body.otf'\nunicode-fonts = [{match = ['" <> TE.encodeUtf8 match <> "'], font = 'fonts/colour.ttf'}]\n"

-- | A body font of Noto Serif JP and unicode-fonts of matches and font paths, in order (root ADR 0638).
unicodeFontsStyle :: [(T.Text, FilePath)] -> BS.ByteString
unicodeFontsStyle rules =
  "\n[fonts.body]\nja = 'fonts/body.otf'\nunicode-fonts = ["
    <> BS.intercalate ", " ["{match = ['" <> TE.encodeUtf8 m <> "'], font = '" <> BC.pack f <> "'}" | (m, f) <- rules]
    <> "]\n"

{- | A PDF for print of a source in Noto Serif JP, each match of unicode-fonts
to its font as fonts/colour-1.ttf, fonts/colour-2.ttf and so on (root ADR 0638).
-}
textPresentationPdf :: [(T.Text, BS.ByteString)] -> T.Text -> IO (BuildResult, ColourPdf)
textPresentationPdf = textPresentationPdfFor TargetPdf

textPresentationPdfFor :: Target -> [(T.Text, BS.ByteString)] -> T.Text -> IO (BuildResult, ColourPdf)
textPresentationPdfFor target rules source = do
  noto <- notoBytes
  let paths = ["fonts/colour-" <> show i <> ".ttf" | i <- [1 :: Int .. length rules]]
  colourPdfFor target (horizontalStyle <> unicodeFontsStyle (zip (map fst rules) paths)) (("fonts/body.otf", noto) : zip paths (map snd rules)) source

-- | Whether a content stream draws in colour: an sRGB fill, a shading or an image (root ADR 0638).
colourDrawn :: BS.ByteString -> Bool
colourDrawn content = not (null (fillColours content)) || " sh\n" `BS.isInfixOf` content || imagesDrawn content > 0

-- | A PDF written by a build: its bytes and its inflated streams.
data ColourPdf = ColourPdf {cpRaw :: BS.ByteString, cpStreams :: [BS.ByteString]}
  deriving stock (Eq, Show)

-- | A PDF of a source with fonts, and its build result; no PDF is empty.
colourPdf :: BS.ByteString -> [(FilePath, BS.ByteString)] -> T.Text -> IO (BuildResult, ColourPdf)
colourPdf = colourPdfFor TargetPdf

colourPdfFor :: Target -> BS.ByteString -> [(FilePath, BS.ByteString)] -> T.Text -> IO (BuildResult, ColourPdf)
colourPdfFor = colourPdfWith (miniManifest <> "\n[targets.pdf-screen]\n")

-- | 'colourPdfFor' with a manifest.
colourPdfWith :: BS.ByteString -> Target -> BS.ByteString -> [(FilePath, BS.ByteString)] -> T.Text -> IO (BuildResult, ColourPdf)
colourPdfWith manifest target style files source = withSystemTempDirectory "golem-colour" $ \tmp -> do
  writeProject tmp manifest style source files
  r <- build (defaultOptions tmp) {optTargets = Just [target]}
  case filter (".pdf" `isSuffixOf`) (brWritten r) of
    [path] -> do
      raw <- BS.readFile path
      (r,) . ColourPdf raw <$> inflateAll raw
    _ -> pure (r, ColourPdf BS.empty [])

-- | The glyphs drawn as text of the fonts, not of the text layer of an outline or a colour glyph.
textGlyphs :: BS.ByteString -> [Drawn]
textGlyphs = filter (("/F" `BS.isPrefixOf`) . dFont) . drawnGlyphs . BC.unlines . dropCarrier . BC.lines
  where
    -- the text objects of the carrier font of the text layer (root ADR 0588)
    dropCarrier ls = case break ("BT /Outline" `BS.isPrefixOf`) ls of
      (before, []) -> before
      (before, _ : rest) -> before <> dropCarrier (drop 1 (dropWhile (/= "ET") rest))

-- | The content streams of the pages: those that show text.
pageContent :: ColourPdf -> BS.ByteString
pageContent pdf = BS.concat [s | s <- cpStreams pdf, " Tf" `BS.isInfixOf` s]

-- | The ToUnicode entries of a PDF.
unicodeOf :: ColourPdf -> Map.Map Int T.Text
unicodeOf = toUnicodeEntries . cpStreams

onlyCode :: T.Text -> BuildResult -> [Diagnostic]
onlyCode code = filter ((== DiagnosticCode code) . diagCode) . brDiagnostics

-- | A copy of a font with the OS/2 fsType set.
withFsType :: Int -> BS.ByteString -> BS.ByteString
withFsType v font =
  let word16 i = fromIntegral (BS.index font i) * 256 + fromIntegral (BS.index font (i + 1)) :: Int
      word32 i = word16 i * 65536 + word16 (i + 2)
      records = [(BS.take 4 (BS.drop r font), word32 (r + 8)) | k <- [0 .. word16 4 - 1], let r = 12 + 16 * k]
   in case lookup "OS/2" records of
        Just off -> BS.take (off + 8) font <> BS.pack [fromIntegral (v `div` 256), fromIntegral v] <> BS.drop (off + 10) font
        Nothing -> font

extractedText :: Map.Map Int T.Text -> BS.ByteString -> T.Text
extractedText tu content = go (BC.lines content)
  where
    go = \case
      [] -> ""
      l : rest
        | "/Span << /ActualText (" `BS.isPrefixOf` l ->
            let t = BC.takeWhile (/= ')') (BS.drop (BS.length "/Span << /ActualText (") l)
             in TE.decodeUtf8 t <> go (drop 1 (dropWhile (/= "EMC") rest))
        -- a replacement of other than ASCII: UTF-16BE in hexadecimal, after a byte order mark
        | "/Span << /ActualText <" `BS.isPrefixOf` l ->
            let h = BC.takeWhile (/= '>') (BS.drop (BS.length "/Span << /ActualText <" + 4) l)
             in TE.decodeUtf16BE (BS.pack [fromIntegral (hexInt (BS.take 2 (BS.drop i h))) | i <- [0, 2 .. BS.length h - 2]]) <> go (drop 1 (dropWhile (/= "EMC") rest))
        | Just g <- glyphOf l -> Map.findWithDefault "" g tu <> go rest
        | otherwise -> go rest
    glyphOf l = case [w | w <- BC.words l, "<" `BS.isPrefixOf` w, ">" `BS.isSuffixOf` w] of
      [w] | "Tj" `BS.isSuffixOf` l -> Just (hexInt (BC.filter (`notElem` ("<>" :: String)) w))
      _ -> Nothing

{- | Every list of up to three glyphs drawn from glyph IDs 0 to 2 (0 is
.notdef), the texts "", "a" and "ffi", and the three parts: 27^3 + 27^2 +
27 + 1 = 20440 lists, checked exhaustively.
-}
allDrawn :: [[(Int, T.Text, ClusterPart)]]
allDrawn = concatMap (`replicateM` one) [0 .. 3]
  where
    one = [(g, t, p) | g <- [0 .. 2], t <- ["", "a", "ffi"], p <- [ClusterWhole, ClusterLead, ClusterRest]]

ligatureTests :: [TestTree]
ligatureTests =
  [ testCase "toUnicodeOf, for every short drawing: each glyph once, in order, with the text of its first candidate of the best part" $ do
      let expected drawn =
            -- the candidates of a glyph: not glyph 0, not an empty text, not the rest of a cluster;
            -- of the best part (ClusterWhole before ClusterLead), the first drawn: sortOn is stable
            let candidates g = [(part, t) | (g', t, part) <- drawn, g' == g, g /= 0, not (T.null t), part /= ClusterRest]
             in [(g, t) | g <- [0 .. 2], (_, t) : _ <- [sortOn fst (candidates g)]]
      take 1 [(drawn, toUnicodeOf drawn) | drawn <- allDrawn, toUnicodeOf drawn /= expected drawn] @?= [],
    testCase "actualTextOf, for every short drawing: the occurrences cut the glyphs in order, a first glyph with all the rest that follow it" $ do
      let entries = Map.fromList [(1, "a"), (2, "ffi")]
          -- the parts drawn, cut as the occurrences cut the glyphs
          cut = \case
            [] -> const []
            n : ns -> \xs -> take n xs : cut ns (drop n xs)
          wellFormed = \case
            [_] -> True
            ClusterLead : rest -> all (== ClusterRest) rest
            _ -> False
          bad drawn =
            let occurrencesIn = actualTextOf entries drawn
                groups = cut (map (length . fst) occurrencesIn) [p | (_, _, p) <- drawn]
             in concatMap fst occurrencesIn /= [g | (g, _, _) <- drawn]
                  || not (all wellFormed groups)
                  -- the rest of a cluster is never cut from the glyph that leads it
                  || or [True | (ClusterLead : _, ClusterRest : _) <- zip groups (drop 1 groups)]
      take 1 [(drawn, actualTextOf entries drawn) | drawn <- allDrawn, bad drawn] @?= [],
    testCase "toUnicodeOf: a ligature maps to its whole cluster" $
      toUnicodeOf [(7, "ffi", ClusterWhole)] @?= [(7, "ffi")],
    testCase "toUnicodeOf: the cluster of two glyphs goes to the first only" $
      toUnicodeOf [(3, "é", ClusterLead), (4, "é", ClusterRest)] @?= [(3, "é")],
    testCase "toUnicodeOf: a glyph of one-glyph clusters wins over a leading glyph seen before" $
      toUnicodeOf [(3, "é", ClusterLead), (3, "e", ClusterWhole)] @?= [(3, "e")],
    testCase "toUnicodeOf: of two candidates of the same part, the first" $
      toUnicodeOf [(5, "a", ClusterWhole), (5, "b", ClusterWhole)] @?= [(5, "a")],
    testCase "toUnicodeOf: no glyph 0, no empty text" $
      toUnicodeOf [(0, "x", ClusterWhole), (6, "", ClusterWhole)] @?= [],
    testCase "actualTextOf: a cluster the ToUnicode entries do not give back gets its text" $ do
      actualTextOf (Map.fromList [(3, "e")]) [(3, "é", ClusterLead), (4, "é", ClusterRest)] @?= [([3, 4], Just "é")]
      actualTextOf (Map.fromList [(3, "é")]) [(3, "é", ClusterLead), (4, "é", ClusterRest)] @?= [([3, 4], Nothing)]
      actualTextOf (Map.fromList [(7, "ffi")]) [(7, "ffi", ClusterWhole)] @?= [([7], Nothing)]
      actualTextOf (Map.fromList [(5, "a")]) [(5, "b", ClusterWhole)] @?= [([5], Just "b")],
    testCase "actualTextOf: the occurrences of one-glyph and two-glyph clusters" $
      actualTextOf (Map.fromList [(1, "a"), (3, "e")]) [(1, "a", ClusterWhole), (3, "é", ClusterLead), (4, "é", ClusterRest), (1, "a", ClusterWhole)]
        @?= [([1], Nothing), ([3, 4], Just "é"), ([1], Nothing)],
    testCase "root ADR 0582 I1, I2, I4, A1, root ADR 0587 I5: PDF explicit glyphs keep the original text" $ do
      noto <- BS.readFile "../../samples/kanikosen/fonts/NotoSerifJP-Regular.otf"
      let font = "\n[fonts.body]\nja = \"fonts/noto.otf\"\n"
          cidText = "[cid 1403 font=\"body\" collection=\"Adobe-Identity\": 日][cid 1403 font=\"body\" collection=\"Adobe-Identity\": 月]"
          ivsText = "[ivs \"U+E0100\" fallback=\"代替\": 㐂][ivs \"U+E0101\": 㐂]"
          layouts = [horizontalStyle, replaceIn "lines = 30" "lines = 20" (replaceIn "horizontal" "vertical" horizontalStyle)]
      mapM_
        ( \layout -> do
            pdf <- miniPdf realProvider False (layout <> font) (cidText <> ivsText <> "\n") [("fonts/noto.otf", noto)]
            streams <- inflateAll pdf
            let content = BS.concat [s | s <- streams, " Tf" `BS.isInfixOf` s]
            case map dGlyph (drawnGlyphs content) of
              [cidA, cidB, nominal, variant] -> do
                (cidA, cidB) @?= (1403, 1403)
                assertBool "the two variation sequences select different glyphs" (nominal /= variant)
              other -> assertFailure ("expected four drawn glyphs, got " <> show other)
            assertBool "the repeated CID records its second original text" ("/ActualText" `BS.isInfixOf` content)
            extractedText (toUnicodeEntries streams) content @?= "日月㐂㐂"
        )
        layouts,
    testCase "root ADR 0598 I1, I2, root ADR 0600 I1, I2: non-outline glyphs warn with G08128 and remain glyphs" $ do
      let fontStyle = horizontalStyle <> "\n[fonts.body]\nja = \"fonts/check.ttf\"\n"
          fake outline = FontProvider (\_ _ _ _ -> pure (Right fakeFonts {lfGlyphOutline = \_ _ -> outline}))
          only code = filter ((== DiagnosticCode code) . diagCode) . brDiagnostics
      withSystemTempDirectory "golem-outline-fallback" $ \tmp -> do
        let source = "通常 [outline: 外]\n"
            options outcome = (defaultOptions tmp) {optTargets = Just [TargetPdf], optFonts = fake outcome}
        writeProject tmp miniManifest fontStyle source [("fonts/check.ttf", "")]
        result <- build (options (OutlineUnconvertible ColorGlyph))
        map diagSeverity (only "G08128" result) @?= [Warning]
        only "G08126" result @?= []
        let written = filter (".pdf" `isSuffixOf`) (brWritten result)
        case written of
          [path] -> do
            pdf <- BS.readFile path
            streams <- inflateAll pdf
            let content = BS.concat [s | s <- streams, " Tf" `BS.isInfixOf` s]
            assertBool "the selected glyph follows normal drawing" (not (null (drawnGlyphs content)) && not ("/Outline1 " `BS.isInfixOf` content))
            failed <- build (options OutlineReadFailure)
            map diagSeverity (only "G08127" failed) @?= [Error]
            BS.readFile path >>= (@?= pdf)
            plain <- build (options (OutlinePath [OutlineMove (0, 0), OutlineLine (1 / 2, 1 / 2), OutlineClose]))
            (only "G08128" plain, only "G08126" plain) @?= ([], [])
          _ -> assertFailure (show (written, brDiagnostics result)),
    testCase "root ADR 0598 I1, I2, A1, root ADR 0600 I1, I2: a colour glyph in an outline is drawn as without it, the other glyphs as paths" $ do
      noto <- notoBytes
      forM_ colourSamples $ \(file, match, glyph) -> do
        colour <- BS.readFile ("test/fixtures/colour-fonts/" <> file)
        -- the PDF for the screen draws the same as without the command, too (A1)
        let files = [("fonts/body.otf", noto), ("fonts/colour.ttf", colour)]
        (_, screenPlain) <- colourPdfFor TargetPdfScreen (horizontalStyle <> colourStyle match) files ("外" <> glyph <> "\n")
        (screenR, screenOutlined) <- colourPdfFor TargetPdfScreen (horizontalStyle <> colourStyle match) files ("[outline: 外" <> glyph <> "]\n")
        extractedText (unicodeOf screenOutlined) (pageContent screenOutlined) @?= extractedText (unicodeOf screenPlain) (pageContent screenPlain)
        -- the warning is at the outline command
        map (spanStart . diagSpan) (onlyCode "G08128" screenR) @?= [0]
        let style = horizontalStyle <> colourStyle match
            others = textGlyphs
        (plainR, plain) <- colourPdf style files (glyph <> "\n")
        (outlinedR, outlined) <- colourPdf style files ("[outline: " <> glyph <> "]\n")
        pageContent outlined @?= pageContent plain
        (map diagSeverity (onlyCode "G08128" outlinedR), onlyCode "G08128" plainR, onlyCode "G08126" outlinedR) @?= ([Warning], [], [])
        (mixedPlainR, mixedPlain) <- colourPdf style files ("外" <> glyph <> "\n")
        (mixedR, mixed) <- colourPdf style files ("[outline: 外" <> glyph <> "]\n")
        (map diagSeverity (onlyCode "G08128" mixedR), onlyCode "G08128" mixedPlainR) @?= ([Warning], [])
        extractedText (unicodeOf mixed) (pageContent mixed) @?= "外" <> glyph
        extractedText (unicodeOf mixedPlain) (pageContent mixedPlain) @?= "外" <> glyph
        -- 外 is a path beside the colour glyph, which keeps its drawing
        length (others (pageContent mixed)) @?= length (others (pageContent mixedPlain)) - 1
        assertBool "外 is painted with a curve" (" c\n" `BS.isInfixOf` pageContent mixed),
    testCase "root ADR 0598 I3: a colour glyph kept in an outline has the licence check of a glyph without it" $ do
      noto <- notoBytes
      colour <- BS.readFile "test/fixtures/colour-fonts/test_glyphs-glyf_colr_1.ttf"
      let style = horizontalStyle <> colourStyle "U+F0000..U+F1FFF"
          files = [("fonts/body.otf", noto), ("fonts/colour.ttf", withFsType 0x0002 colour)]
          errorsOf source = do
            (r, pdf) <- colourPdf style files source
            pure (map diagCode (filter isError (brDiagnostics r)), cpRaw pdf)
      plain <- errorsOf "\xF0E00\n"
      outlined <- errorsOf "[outline: \xF0E00]\n"
      assertBool (show (fst plain)) (not (null (fst plain)) && BS.null (snd plain))
      outlined @?= plain,
    testCase "root ADR 0596 I1, I2, I3: a COLR v0 glyph is drawn in its layers' order and colours, its text once" $ do
      (r, pdf) <- testGlyphsPdf horizontalStyle "\xF0E00\n"
      filter isError (brDiagnostics r) @?= []
      fillColours (pageContent pdf) @?= [(255, 0, 0), (255, 165, 0), (255, 255, 0), (0, 128, 0), (0, 0, 255), (75, 0, 130), (238, 130, 238), (0, 0, 0)]
      imageCount pdf @?= 0
      extractedText (unicodeOf pdf) (pageContent pdf) @?= "\xF0E00"
      -- the colour font draws no text, so it is not embedded
      textGlyphs (pageContent pdf) @?= []
      assertBool "the colour font is not embedded" (not ("COLRv1StaticTestGlyphs" `BS.isInfixOf` cpRaw pdf)),
    testCase "root ADR 0596 I1, I2: a linear gradient with padded ends stays a vector shading" $
      forM_ ["\xF0500"] $ \glyph -> do
        (_, pdf) <- testGlyphsPdf horizontalStyle (glyph <> "\n")
        assertBool "a shading paints the gradient" (" sh\n" `BS.isInfixOf` pageContent pdf)
        imageCount pdf @?= 0,
    testCase "root ADR 0596 A3: a PDF with colour glyphs in vectors and images passes the checks of PDF/X-4" $ do
      noto <- notoBytes
      colour <- BS.readFile "test/fixtures/colour-fonts/test_glyphs-glyf_colr_1.ttf"
      -- a real CMYK profile: a fake one is a violation of its own (output-profile-icc)
      profile <- BS.readFile "../../scripts/ci/testdata/conformance/golem-test-cmyk.icc"
      withSystemTempDirectory "golem-colour-x4" $ \tmp -> do
        let style = horizontalStyle <> colourStyle "U+F0000..U+F1FFF" <> "\n[color]\nintent = \"x.icc\"\n"
        writeProject tmp miniManifest style "\xF0E00\xF0500\xF0200\xF0A0E\n" [("fonts/body.otf", noto), ("fonts/colour.ttf", colour), ("x.icc", profile)]
        checked <- preflight (defaultPreflightOptions tmp)
        [d | d <- prDiagnostics checked, diagCode d == DiagnosticCode "G09014"] @?= [],
    testCase "golem-pdf ADR 0018 I6, A1: a book with a registered or an unregistered output intent passes the checks of PDF/X-4" $ do
      noto <- notoBytes
      profile <- BS.readFile "../../scripts/ci/testdata/conformance/golem-test-cmyk.icc"
      -- Japan Color 2001 Coated (registered), an ASCII name and a Japanese name (unregistered)
      forM_ ["JapanColor2001Coated.icc", "golem-test-cmyk.icc", "日本の印刷条件.icc"] $ \file ->
        withSystemTempDirectory "golem-x4-intent" $ \tmp -> do
          let style = horizontalStyle <> "\n[fonts.body]\nja = 'fonts/body.otf'\n\n[color]\nintent = \"" <> TE.encodeUtf8 (T.pack file) <> "\"\n"
          writeProject tmp miniManifest style "本文の文字。\n" [("fonts/body.otf", noto), (file, profile)]
          checked <- preflight (defaultPreflightOptions tmp)
          [d | d <- prDiagnostics checked, diagCode d == DiagnosticCode "G09014"] @?= [],
    testCase "root ADR 0596 I2, I4: a sweep gradient and a composite mode are drawn as images, each written once" $ do
      let source = "\xF0200\xF0A0E\xF0200"
      (r, pdf) <- testGlyphsPdf horizontalStyle (source <> "\n")
      filter isError (brDiagnostics r) @?= []
      imageCount pdf @?= 2
      imagesDrawn (pageContent pdf) @?= 3
      assertBool "the images have soft masks" ("/SMask" `BS.isInfixOf` cpRaw pdf)
      extractedText (unicodeOf pdf) (pageContent pdf) @?= source
      (_, again) <- testGlyphsPdf horizontalStyle (source <> "\n")
      cpRaw again @?= cpRaw pdf,
    testCase "root ADR 0596 I2: an image of a colour glyph is drawn at 600 dpi for print and 300 dpi for the screen" $ do
      noto <- notoBytes
      colour <- BS.readFile "test/fixtures/colour-fonts/test_glyphs-glyf_colr_1.ttf"
      let files = [("fonts/body.otf", noto), ("fonts/colour.ttf", colour)]
          style = horizontalStyle <> colourStyle "U+F0000..U+F1FFF"
      (_, printed) <- colourPdfFor TargetPdf style files "\xF0200\n"
      (_, screen) <- colourPdfFor TargetPdfScreen style files "\xF0200\n"
      case (imageWidths (cpRaw printed), imageWidths (cpRaw screen)) of
        ([p], [q]) -> assertBool (show (p, q)) (abs (p - 2 * q) <= 2)
        other -> assertFailure (show other),
    testCase "root ADR 0596 I1, I2: a variable colour glyph is painted at the coordinates of its face" $ do
      variable <- BS.readFile "test/fixtures/colour-fonts/test_glyphs-glyf_colr_1_variable.ttf"
      let styleWith axes = horizontalStyle <> "\n[fonts.body]\nja = 'fonts/colour.ttf'\nlatin = 'fonts/colour.ttf'\n" <> axes
          pdfWith axes = snd <$> colourPdf (styleWith axes) [("fonts/colour.ttf", variable)] "\xF0200\n"
      plain <- pdfWith ""
      moved <- pdfWith "axes = { SWPS = 45 }\n"
      (imageCount plain, imageCount moved) @?= (1, 1)
      assertBool "the axis changes the image" (cpStreams plain /= cpStreams moved)
      pdfWith "" >>= (@?= cpStreams plain) . cpStreams,
    testCase "root ADR 0596 I1, I3: a ZWJ sequence of COLRv1 emoji and the character beside it are extracted once each" $ do
      noto <- notoBytes
      emoji <- BS.readFile "test/fixtures/colour-fonts/NotoColorEmojiCOLRv1-subset.ttf"
      let source = "\x1F468\x200D\x1F469\x200D\x1F467\x200D\x1F466海\x1F600"
      (r, pdf) <- colourPdf (horizontalStyle <> colourStyle "emoji") [("fonts/body.otf", noto), ("fonts/colour.ttf", emoji)] (source <> "\n")
      onlyCode "G08100" r @?= []
      extractedText (unicodeOf pdf) (pageContent pdf) @?= source,
    testCase "root ADR 0596 I3, I5: a page rectangle over a colour glyph removes its drawing, its image and its text" $ do
      (shown, visible) <- testGlyphsPdf horizontalStyle "\xF0200\n"
      filter isError (brDiagnostics shown) @?= []
      imageCount visible @?= 1
      (hidden, concealed) <- testGlyphsPdf horizontalStyle "\xF0200\n\n@hide page=1 x=0mm y=0mm width=148mm height=210mm\n"
      filter isError (brDiagnostics hidden) @?= []
      imageCount concealed @?= 0
      extractedText (unicodeOf concealed) (pageContent concealed) @?= "",
    testCase "root ADR 0596 I5: a paint that cannot be read is drawn as text with G08129" $ do
      (r, pdf) <- testGlyphsPdf horizontalStyle "\xF1100\n"
      map diagSeverity (onlyCode "G08129" r) @?= [Warning]
      assertBool "the glyph is drawn as text" (not (null (textGlyphs (pageContent pdf))))
      extractedText (unicodeOf pdf) (pageContent pdf) @?= "\xF1100",
    testCase "root ADR 0596 I2: an image of a colour glyph larger than a PNG may be stops the PDF with G08133" $ do
      let page = replaceIn "size = \"A5\"" "size = { width = \"2000mm\", height = \"2000mm\" }" (replaceIn "characters = 12" "characters = 400" (replaceIn "lines = 30" "lines = 300" horizontalStyle))
          huge = page <> "\n[character-styles.huge]\nsize = \"3000pt\"\n"
      (r, pdf) <- testGlyphsPdf huge "[style huge: \xF0200]\n"
      assertEqual (show (brDiagnostics r)) [Error] (map diagSeverity (onlyCode "G08133" r))
      cpRaw pdf @?= BS.empty,
    testCase "root ADR 0594 I1, I2, I3, A1: bitmap emoji are drawn in colour, a sequence as one image, the text as the source" $ do
      let source = "\x1F600\x1F469\x1F3FD\x200D\x1F4BB\x1F468\x200D\x1F469\x200D\x1F467\x200D\x1F466\x1F1EF\x1F1F5\&1\xFE0F\x20E3"
      forM_ [TargetPdf, TargetPdfScreen] $ \target -> do
        (r, pdf) <- notoEmojiPdf target horizontalStyle (source <> "\n")
        (onlyCode "G08100" r, filter isError (brDiagnostics r)) @?= ([], [])
        (imagesDrawn (pageContent pdf), imageCount pdf) @?= (5, 5)
        assertBool "the images keep their alpha" ("/SMask" `BS.isInfixOf` cpRaw pdf)
        extractedText (unicodeOf pdf) (pageContent pdf) @?= source,
    testCase "root ADR 0594 I1, I2: VS16 asks for the emoji, VS15 for the text presentation" $ do
      (_, pdf) <- notoEmojiPdf TargetPdf horizontalStyle "\x2764\xFE0F\x2764\xFE0E\n"
      imagesDrawn (pageContent pdf) @?= 1
      -- the emoji keeps its selector in the text layer
      assertBool "the emoji presentation is extracted" ("\x2764\xFE0F\x2764" `T.isPrefixOf` extractedText (unicodeOf pdf) (pageContent pdf)),
    -- the advance of the emoji is one em, no longer its 1.245 em (root ADR 0644)
    testCase "root ADR 0644 I1: an emoji that fits at the end of a line stays there, one that does not goes to the next line" $
      forM_ [(11, False), (12, True)] $ \(n, moved) -> do
        (_, pdf) <- notoEmojiPdf TargetPdf horizontalStyle (T.replicate n "海" <> "\x1F600\n")
        case (imageOrigins (pageContent pdf), textGlyphs (pageContent pdf)) of
          ([(_, y)], g : _) -> do
            let drop' = read (BC.unpack (dY g)) - y :: Double
            assertBool (show (n, drop')) (if moved then drop' > 7.5 else drop' < 7.5)
          other -> assertFailure (show other),
    testCase "root ADR 0594 I2: in vertical text a bitmap emoji is one upright box within the em" $ do
      let vertical = replaceIn "lines = 30" "lines = 20" (replaceIn "horizontal" "vertical" horizontalStyle)
      (_, pdf) <- notoEmojiPdf TargetPdf vertical "海\x1F600海\n"
      case imageSizes (pageContent pdf) of
        [(w, h)] -> assertBool (show (w, h)) (w <= 10.01 && h <= 10.01 && w > 5)
        other -> assertFailure (show other),
    testCase "root ADR 0594 I1, I4: sbix takes the largest strike and follows dupe, the same each time" $ do
      noto <- notoBytes
      sbix <- BS.readFile "test/fixtures/colour-fonts/sbix-strikes.ttf"
      let style = horizontalStyle <> colourStyle "U+1F3FB..U+1F3FF"
          files = [("fonts/body.otf", noto), ("fonts/colour.ttf", sbix)]
          source = "\x1F3FF海\x1F3FB海\x1F3FC\n"
      (r, pdf) <- colourPdf style files source
      filter isError (brDiagnostics r) @?= []
      imagesDrawn (pageContent pdf) @?= 3
      -- the dark skin tone and its dupe share one image; the JPEG is the other
      imageCount pdf @?= 2
      assertBool "not the image of the small strike" (64 `notElem` imageWidths (cpRaw pdf))
      assertBool "the JPEG is kept as DCT" ("/DCTDecode" `BS.isInfixOf` cpRaw pdf)
      (_, again) <- colourPdf style files source
      cpRaw again @?= cpRaw pdf,
    testCase "root ADR 0594 A2: sbix fixture places images in both horizontal and vertical writing and preserves alpha" $ do
      noto <- notoBytes
      sbix <- BS.readFile "test/fixtures/colour-fonts/sbix-strikes.ttf"
      let vertical = replaceIn "lines = 30" "lines = 20" (replaceIn "horizontal" "vertical" horizontalStyle)
          files = [("fonts/body.otf", noto), ("fonts/colour.ttf", sbix)]
          source = "海\x1F3FF海\x1F3FC海\n"
      forM_ [horizontalStyle, vertical] $ \base -> do
        (r, pdf) <- colourPdf (base <> colourStyle "U+1F3FB..U+1F3FF") files source
        filter isError (brDiagnostics r) @?= []
        imagesDrawn (pageContent pdf) @?= 2
        assertBool "the PNG sbix glyph preserves alpha" ("/SMask" `BS.isInfixOf` cpRaw pdf)
        assertBool ("images have positive size in vertical: " <> show (imageSizes (pageContent pdf))) (all (\(w, h) -> w > 0 && h > 0) (imageSizes (pageContent pdf))),
    testCase "root ADR 0594 A3: bitmap emoji in PDF/X-4 passes preflight" $ do
      noto <- notoBytes
      cbdt <- BS.readFile "test/fixtures/colour-fonts/NotoColorEmoji-subset.ttf"
      profile <- BS.readFile "../../scripts/ci/testdata/conformance/golem-test-cmyk.icc"
      withSystemTempDirectory "golem-emoji-x4" $ \tmp -> do
        let style = horizontalStyle <> colourStyle "emoji" <> "\n[color]\nintent = \"x.icc\"\n"
        writeProject tmp miniManifest style "\x1F600海\n" [("fonts/body.otf", noto), ("fonts/colour.ttf", cbdt), ("x.icc", profile)]
        checked <- preflight (defaultPreflightOptions tmp)
        [d | d <- prDiagnostics checked, diagCode d == DiagnosticCode "G09014"] @?= [],
    testCase "root ADR 0594 I5: a bitmap that cannot be read is drawn as text with G08131" $ do
      noto <- notoBytes
      sbix <- BS.readFile "test/fixtures/colour-fonts/sbix-strikes.ttf"
      -- U+270D alone is not an emoji, so the rule of its code point keeps the face
      (r, pdf) <- colourPdf (horizontalStyle <> colourStyle "U+270D") [("fonts/body.otf", noto), ("fonts/colour.ttf", sbix)] "\x270D\n"
      map diagSeverity (onlyCode "G08131" r) @?= [Warning]
      imagesDrawn (pageContent pdf) @?= 0
      extractedText (unicodeOf pdf) (pageContent pdf) @?= "\x270D",
    testCase "root ADR 0594 I1, I2: a sequence the emoji font lacks is tried in the font of the role, and only it is missing" $ do
      (r, pdf) <- notoEmojiPdf TargetPdf horizontalStyle "\x1F600\x1F970\n"
      length (onlyCode "G08100" r) @?= 1
      imagesDrawn (pageContent pdf) @?= 1,
    testCase "root ADR 0594 I3, I5: an outline keeps a bitmap emoji in colour with G08128, and a page rectangle removes one with its text" $ do
      (r, pdf) <- notoEmojiPdf TargetPdf horizontalStyle "[outline: \x1F600]\n"
      map diagSeverity (onlyCode "G08128" r) @?= [Warning]
      imagesDrawn (pageContent pdf) @?= 1
      (hidden, concealed) <- notoEmojiPdf TargetPdf horizontalStyle "\x1F600\n\n@hide page=1 x=0mm y=0mm width=148mm height=210mm\n"
      filter isError (brDiagnostics hidden) @?= []
      imageCount concealed @?= 0
      extractedText (unicodeOf concealed) (pageContent concealed) @?= "",
    testCase "root ADR 0644 I3: a colour digit of unicode-fonts is not an emoji box, and is placed and turned as root ADR 0629 places it" $ do
      (_, flat) <- notoSubsetPdf horizontalStyle '1'
      (_, turned) <- notoSubsetPdf colourVerticalStyle '1'
      case (imageMatrices (pageContent flat), imageMatrices (pageContent turned)) of
        ([h@(a', b', c', d', e', f')], [v@(a, b, c, d, _, _)]) -> do
          -- the image of horizontal text before root ADR 0644
          assertBool (show h) (all (< 0.0001) (zipWith (\x y -> abs (x - y)) [a', b', c', d', e', f'] [12.4771, 0, 0, 11.7431, 69.1929, 532.9749]))
          -- turned 90 degrees clockwise, as the glyph run of the digit is
          assertBool (show v) (abs a < 0.01 && abs d < 0.01 && b < 0 && c > 0)
          assertBool (show (h, v)) (all (< 0.01) (zipWith (\x y -> abs (x - y)) (imageSides h) (imageSides v)))
          -- larger than the em, and not shrunk
          assertBool (show v) (all (> 10) (imageSides v))
        other -> assertFailure (show other),
    testCase "root ADR 0629 I2, I3: an upright bitmap glyph of vertical text is within the em, its centre on the centre line" $ do
      (_, pdf) <- notoSubsetPdf colourVerticalStyle '\x2764'
      case (imageMatrices (pageContent pdf), textGlyphs (pageContent pdf)) of
        ([m@(a, b, c, d, e, _)], g : _) -> do
          let centre = read (BC.unpack (dX g)) :: Double
          assertBool (show (m, centre)) (abs (e + (a + c) / 2 - centre) <= 0.01)
          assertBool (show m) (all (<= 10.0001) (imageSides m) && b == 0 && c == 0 && d > 0)
        other -> assertFailure (show other),
    testCase "root ADR 0644 I1, I2: the images of horizontal text larger than the em are shrunk into the advance of one em and the virtual body" $ do
      -- U+2764 alone is not an emoji cluster without U+FE0F, and keeps its advance, as the digit does
      (_, grin) <- notoEmojiPdf TargetPdf horizontalStyle "海\x1F600海\n"
      withinEmBox grin,
    testCase "root ADR 0644 I1, I2, I4: a heart with U+FE0E that unicode-fonts draws in colour (G08139) is an emoji colour glyph, fitted to the em and flattened" $ do
      cbdt <- BS.readFile "test/fixtures/colour-fonts/NotoColorEmoji-space-subset.ttf"
      noto <- notoBytes
      let style = horizontalStyle <> unicodeFontsStyle [("U+2764", "fonts/colour.ttf")]
          files = [("fonts/body.otf", noto), ("fonts/colour.ttf", cbdt)]
      (r, kept) <- colourPdf style files "海\x2764\xFE0E海\n"
      map diagCode (onlyCode "G08139" r) @?= [DiagnosticCode "G08139"]
      withinEmBox kept
      (flatR, flat) <- colourPdfWith (colorGlyphsManifest "flatten") TargetPdf style files "海\x2764\xFE0E海\n"
      filter isError (brDiagnostics flatR) @?= []
      assertBool "no soft mask" (not ("/SMask" `BS.isInfixOf` cpRaw flat))
      assertBool "a DeviceCMYK image" ("/ColorSpace /DeviceCMYK" `BS.isInfixOf` cpRaw flat),
    testCase "root ADR 0644 I1: the vector emoji of COLR v1 advance one em each" $ do
      noto <- notoBytes
      colr <- BS.readFile "test/fixtures/colour-fonts/NotoColorEmojiCOLRv1-subset.ttf"
      (_, pdf) <- colourPdf (horizontalStyle <> colourStyle "emoji") [("fonts/body.otf", noto), ("fonts/colour.ttf", colr)] "海\x1F600海\x2764\xFE0F海\n"
      [dX g | g <- textGlyphs (pageContent pdf)] @?= ["56.6929", "76.6929", "96.6929"],
    testCase "root ADR 0644 I4, I5: flatten draws a bitmap emoji as a DeviceCMYK image without a soft mask, on the white of the paper" $ do
      (r, pdf) <- flattenedPdf "NotoColorEmoji-subset.ttf" "" "海\x1F600海\n"
      filter isError (brDiagnostics r) @?= []
      imagesDrawn (pageContent pdf) @?= 1
      assertBool "no soft mask" (not ("/SMask" `BS.isInfixOf` cpRaw pdf))
      assertBool "a DeviceCMYK image" ("/ColorSpace /DeviceCMYK" `BS.isInfixOf` cpRaw pdf)
      -- the top left corner of the emoji is transparent: the white of the paper
      fmap (BS.unpack . BS.take 4) (cmykSamplesOf pdf) @?= Just [0, 0, 0, 0],
    testCase "root ADR 0644 I5: the transparent pixels of a flattened emoji are the process colour of the paragraph background under the whole box" $ do
      (r, pdf) <- flattenedPdf "NotoColorEmoji-subset.ttf" (groundSwatches <> "[paragraph-styles.body]\nbackground = \"pale\"\npadding = \"1zw\"\n") "海\x1F600海\n"
      filter isError (brDiagnostics r) @?= []
      -- 10% cyan
      fmap (BS.unpack . BS.take 4) (cmykSamplesOf pdf) @?= Just [26, 0, 0, 0],
    testCase "root ADR 0644 I4: flatten paints a COLR v1 vector emoji in DeviceCMYK, not sRGB" $ do
      noto <- notoBytes
      colr <- BS.readFile "test/fixtures/colour-fonts/NotoColorEmojiCOLRv1-subset.ttf"
      (kept, keep) <- colourPdfWith (colorGlyphsManifest "keep") TargetPdf (horizontalStyle <> colourStyle "emoji") [("fonts/body.otf", noto), ("fonts/colour.ttf", colr)] "海\x1F600海\n"
      (r, flat) <- flattenedPdf "NotoColorEmojiCOLRv1-subset.ttf" "" "海\x1F600海\n"
      filter isError (brDiagnostics kept) @?= []
      filter isError (brDiagnostics r) @?= []
      assertBool "keep paints in sRGB" ("/GolemSRGB cs" `BS.isInfixOf` pageContent keep)
      assertBool "flatten does not" (not ("/GolemSRGB cs" `BS.isInfixOf` pageContent flat))
      imagesDrawn (pageContent flat) @?= 0,
    testCase "root ADR 0644 I6: an emoji with a line of process colour across part of its box is one G08140, and no PDF" $ do
      (r, pdf) <- flattenedPdf "NotoColorEmoji-subset.ttf" (masterLine "M 60 56 L 71 56") "海\x1F600海\x1F600\n"
      map diagCode (filter isError (brDiagnostics r)) @?= [DiagnosticCode "G08140"]
      cpRaw pdf @?= BS.empty,
    testCase "root ADR 0644 I6: an emoji over a gradient is G08141, one for each emoji" $ do
      (r, pdf) <- flattenedPdf "NotoColorEmoji-subset.ttf" (masterFill "M 0 0 L 1000 0 L 1000 1000 L 0 1000 Z" "gradient:wash") "海\x1F600海\x1F600\n"
      map diagCode (filter isError (brDiagnostics r)) @?= [DiagnosticCode "G08141", DiagnosticCode "G08141"]
      cpRaw pdf @?= BS.empty,
    testCase "root ADR 0644 I8: color-glyphs = \"keep\" writes the PDF of no color-glyphs, and the PDF for the screen does not flatten" $ do
      noto <- notoBytes
      emoji <- BS.readFile "test/fixtures/colour-fonts/NotoColorEmoji-subset.ttf"
      let files = [("fonts/body.otf", noto), ("fonts/colour.ttf", emoji)]
          style = horizontalStyle <> colourStyle "emoji"
      (_, none') <- colourPdfFor TargetPdf style files "海\x1F600海\n"
      (_, keep) <- colourPdfWith (colorGlyphsManifest "keep") TargetPdf style files "海\x1F600海\n"
      cpStreams keep @?= cpStreams none'
      (_, screen) <- colourPdfFor TargetPdfScreen style files "海\x1F600海\n"
      (_, screenFlatten) <- colourPdfWith (colorGlyphsManifest "flatten") TargetPdfScreen style files "海\x1F600海\n"
      cpStreams screenFlatten @?= cpStreams screen,
    testCase "root ADR 0644 I3, I8: colour glyphs within the em and text without colour glyphs are drawn as before" $ do
      (_, v0) <- testGlyphsPdf horizontalStyle "海\xF0E00海\xF0200海\n"
      (_, up) <- notoEmojiPdf TargetPdf colourVerticalStyle "海\x1F600海\n"
      -- the sha256 of the content streams before root ADR 0644
      map (hexOf . sha256 . pageContent) [v0, up]
        @?= [ "f04a33ea03b1d4ff582b17c4694e77c926387af80faaac345d50b7958e8884eb",
              "b2d7e05dfb1d3373ec9ea7a84153705e36ed06992d9d37592494ec90cae1e197"
            ],
    testCase "root ADR 0762 I3, I4: flatten off and on parity" $ do
      noto <- notoBytes
      emoji <- BS.readFile "test/fixtures/colour-fonts/NotoColorEmoji-subset.ttf"
      let files = [("fonts/body.otf", noto), ("fonts/colour.ttf", emoji)]
          style = horizontalStyle <> colourStyle "emoji"
      (_, plain) <- colourPdfWith (colorGlyphsManifest "keep") TargetPdf style files "海\x1F600海\n"
      (flatR, flat) <- flattenedPdf "NotoColorEmoji-subset.ttf" "" "海\x1F600海\n"
      filter isError (brDiagnostics flatR) @?= []
      extractedText (unicodeOf plain) (pageContent plain) @?= "海\x1F600海"
      extractedText (unicodeOf flat) (pageContent flat) @?= "海\x1F600海"
      imagesDrawn (pageContent flat) @?= 1
      assertBool "flatten emits DeviceCMYK without SMask" ("/ColorSpace /DeviceCMYK" `BS.isInfixOf` cpRaw flat && not ("/SMask" `BS.isInfixOf` cpRaw flat))
      (_, v0) <- testGlyphsPdf horizontalStyle "海\xF0E00海\xF0200海\n"
      hexOf (sha256 (pageContent v0)) @?= "f04a33ea03b1d4ff582b17c4694e77c926387af80faaac345d50b7958e8884eb",
    testCase "root ADR 0638 I1, I3, I6: a monochrome emoji font draws the heart with and without VS15 by its outline, without G08139" $ do
      mono <- BS.readFile "test/fixtures/unicode-fonts/NotoEmoji-subset.ttf"
      let source = "\x2764海\x2764\xFE0E"
      (r, pdf) <- textPresentationPdf [("U+2764", mono)] (source <> "\n")
      (onlyCode "G08139" r, filter isError (brDiagnostics r)) @?= ([], [])
      assertBool "no colour is drawn" (not (colourDrawn (pageContent pdf)))
      assertBool "the hearts are drawn as text" (length (textGlyphs (pageContent pdf)) >= 3)
      -- drawn as text: the source with U+FE0E once, by ActualText, as ToUnicode leaves the selector out (golem-pdf ADR 0006)
      extractedText (unicodeOf pdf) (pageContent pdf) @?= source,
    testCase "root ADR 0638 I1, I2, I4, I6: a COLR v0 glyph with VS15 is drawn in colour as without it, with one G08139" $ do
      (plain, withoutVs) <- testGlyphsPdf horizontalStyle "\xF0E00\n"
      (selected, withVs) <- testGlyphsPdf horizontalStyle "\xF0E00\xFE0E\n"
      onlyCode "G08139" plain @?= []
      map diagSeverity (onlyCode "G08139" selected) @?= [Notice]
      assertBool "the colours are drawn" (not (null (fillColours (pageContent withoutVs))))
      fillColours (pageContent withVs) @?= fillColours (pageContent withoutVs)
      extractedText (unicodeOf withVs) (pageContent withVs) @?= "\xF0E00\xFE0E",
    testCase "root ADR 0638 I1: a ZWJ sequence, a flag, a heart with VS16 and a heart alone stay in colour without G08139" $ do
      cbdt <- BS.readFile "test/fixtures/colour-fonts/NotoColorEmoji-space-subset.ttf"
      let source = "\x1F468\x200D\x1F469\x200D\x1F467\x200D\x1F466\x1F1EF\x1F1F5\x2764\xFE0F\x2764"
      (r, pdf) <- textPresentationPdf [("emoji", cbdt), ("U+2764", cbdt)] (source <> "\n")
      (onlyCode "G08139" r, onlyCode "G08129" r, filter isError (brDiagnostics r)) @?= ([], [], [])
      imagesDrawn (pageContent pdf) @?= 4
      extractedText (unicodeOf pdf) (pageContent pdf) @?= source,
    testCase "root ADR 0638 I3, I6: the glyph format 14 gives the heart with VS15 is drawn as text, without G08139" $ do
      textFont <- BS.readFile "test/fixtures/colour-fonts/NotoColorEmojiCOLRv1-text-subset.ttf"
      let source = "\x2764\xFE0E海"
      (r, pdf) <- textPresentationPdf [("U+2764", textFont)] (source <> "\n")
      (onlyCode "G08139" r, filter isError (brDiagnostics r)) @?= ([], [])
      assertBool "no colour is drawn" (not (colourDrawn (pageContent pdf)))
      length (textGlyphs (pageContent pdf)) @?= 2
      -- drawn as text: the source with U+FE0E once, by ActualText, as ToUnicode leaves the selector out (golem-pdf ADR 0006)
      extractedText (unicodeOf pdf) (pageContent pdf) @?= source
      -- the heart alone keeps its colour
      (alone, coloured) <- textPresentationPdf [("U+2764", textFont)] "\x2764\n"
      onlyCode "G08139" alone @?= []
      assertBool "the heart alone is in colour" (colourDrawn (pageContent coloured)),
    testCase "root ADR 0638 I2, I4, I6: a COLR v1 font with the colour heart only draws the heart with VS15 in colour, with one G08139" $ do
      colr <- BS.readFile "test/fixtures/colour-fonts/NotoColorEmojiCOLRv1-subset.ttf"
      let source = "\x2764\xFE0E"
      (r, pdf) <- textPresentationPdf [("U+2764", colr)] (source <> "\n")
      map diagSeverity (onlyCode "G08139" r) @?= [Notice]
      filter isError (brDiagnostics r) @?= []
      assertBool "the heart is in colour" (colourDrawn (pageContent pdf))
      extractedText (unicodeOf pdf) (pageContent pdf) @?= source,
    testCase "root ADR 0638 I2, I4, I5, I6: a CBDT font with a space draws the heart with VS15 in colour, with one G08139 and no G08129" $
      forM_ [TargetPdf, TargetPdfScreen] $ \target -> do
        cbdt <- BS.readFile "test/fixtures/colour-fonts/NotoColorEmoji-space-subset.ttf"
        let source = "\x2764\xFE0E"
        (r, pdf) <- textPresentationPdfFor target [("U+2764", cbdt)] (source <> "\n")
        (map diagSeverity (onlyCode "G08139" r), onlyCode "G08129" r) @?= ([Notice], [])
        imagesDrawn (pageContent pdf) @?= 1
        extractedText (unicodeOf pdf) (pageContent pdf) @?= source,
    testCase "root ADR 0638 I4: G08139 is one for each cluster drawn in colour, the same character and font too" $ do
      cbdt <- BS.readFile "test/fixtures/colour-fonts/NotoColorEmoji-space-subset.ttf"
      (r, pdf) <- textPresentationPdf [("U+2764", cbdt), ("U+1F600", cbdt)] "\x2764\xFE0E海\x2764\xFE0E\n\n\x1F600\xFE0E\n"
      let notices = onlyCode "G08139" r
      map diagSeverity notices @?= [Notice, Notice, Notice]
      length (nub (map diagSpan notices)) @?= 3
      imagesDrawn (pageContent pdf) @?= 3
      case notices of
        d : _ -> diagMessage d @?= "U+FE0E で文字の表示を選んだ字を、フォントに文字の字形が無いため、カラーで描きます: U+2764「\x2764」（fonts/colour-1.ttf）"
        [] -> assertFailure "no G08139",
    testCase "root ADR 0638 I3: the copyright sign with VS15 is drawn by the body font when unicode-fonts has emoji only" $ do
      cbdt <- BS.readFile "test/fixtures/colour-fonts/NotoColorEmoji-space-subset.ttf"
      let source = "海\xA9\xFE0E海"
      (r, pdf) <- textPresentationPdf [("emoji", cbdt)] (source <> "\n")
      (onlyCode "G08139" r, onlyCode "G08100" r) @?= ([], [])
      assertBool "no colour is drawn" (not (colourDrawn (pageContent pdf)))
      assertBool "the copyright sign is drawn as text" (length (textGlyphs (pageContent pdf)) >= 3)
      -- drawn as text: the source with U+FE0E once, by ActualText, as ToUnicode leaves the selector out (golem-pdf ADR 0006)
      extractedText (unicodeOf pdf) (pageContent pdf) @?= source,
    testCase "root ADR 0638 I3, I7: an OpenType SVG glyph is drawn as text with and without VS15, without G08139" $ do
      svg <- BS.readFile "test/fixtures/colour-fonts/samples-picosvg.ttf"
      let style = horizontalStyle <> "\n[fonts.body]\nja = 'fonts/svg.ttf'\nlatin = 'fonts/svg.ttf'\n"
          files = [("fonts/svg.ttf", svg)]
      (plain, withoutVs) <- colourPdf style files "simple_linear\n"
      (selected, withVs) <- colourPdf style files "simple_linear\xFE0E\n"
      (onlyCode "G08139" plain, onlyCode "G08139" selected) @?= ([], [])
      map diagCode (brDiagnostics selected) @?= map diagCode (brDiagnostics plain)
      assertBool "no colour is drawn" (not (colourDrawn (pageContent withoutVs) || colourDrawn (pageContent withVs)))
      map dGlyph (take 1 (textGlyphs (pageContent withVs))) @?= map dGlyph (take 1 (textGlyphs (pageContent withoutVs))),
    testCase "root ADR 0638 A3: a PDF with the hearts and faces of VS15 passes the checks of PDF/X-4" $ do
      noto <- notoBytes
      cbdt <- BS.readFile "test/fixtures/colour-fonts/NotoColorEmoji-space-subset.ttf"
      textFont <- BS.readFile "test/fixtures/colour-fonts/NotoColorEmojiCOLRv1-text-subset.ttf"
      profile <- BS.readFile "../../scripts/ci/testdata/conformance/golem-test-cmyk.icc"
      withSystemTempDirectory "golem-vs15-x4" $ \tmp -> do
        let style = horizontalStyle <> unicodeFontsStyle [("U+1F600", "fonts/colour-1.ttf"), ("U+2764", "fonts/colour-2.ttf")] <> "\n[color]\nintent = \"x.icc\"\n"
        writeProject tmp miniManifest style "\x1F600\xFE0E\x2764\xFE0E\x2764\xFE0F海\n" [("fonts/body.otf", noto), ("fonts/colour-1.ttf", cbdt), ("fonts/colour-2.ttf", textFont), ("x.icc", profile)]
        checked <- preflight (defaultPreflightOptions tmp)
        [d | d <- prDiagnostics checked, diagCode d == DiagnosticCode "G09014"] @?= [],
    testCase "root ADR 0588 I1, I2, I3, I4: an outline across part of a ligature keeps the shaped cluster" $ do
      (_, serif) <- realLatinFonts
      let style = replaceIn "characters = 12" "characters = 24" horizontalStyle <> "\n[fonts.body]\nja = \"fonts/serif.ttf\"\nlatin = \"fonts/serif.ttf\"\n"
          fonts = [("fonts/serif.ttf", serif)]
          content streams = BS.concat [s | s <- streams, " Tf" `BS.isInfixOf` s]
      plain <- miniPdf realProvider False style "office\n" fonts >>= inflateAll
      outlined <- miniPdf realProvider False style "of[outline: f]ice\n" fonts >>= inflateAll
      assertBool "the plain word draws f and i as one ligature" ("00660069" `BS.isInfixOf` BS.concat plain)
      assertBool "outlined ligature is painted with a curve" (" c\n" `BS.isInfixOf` content outlined)
      assertBool "the outline has an independent text resource" ("/Outline1 " `BS.isInfixOf` content outlined)
      extractedText (toUnicodeEntries outlined) (content outlined) @?= "office",
    testCase "root ADR 0588 I4 and A2: outlined logical text keeps written spaces and drops kern spacing" $ do
      (_, serif) <- realLatinFonts
      let style = replaceIn "characters = 12" "characters = 24" horizontalStyle <> "\n[fonts.body]\nja = \"fonts/serif.ttf\"\nlatin = \"fonts/serif.ttf\"\n"
      pdf <- miniPdf realProvider False style "[outline: A[kern +0.5zw]B  C]\n" [("fonts/serif.ttf", serif)]
      streams <- inflateAll pdf
      let content = BS.concat [s | s <- streams, " Tf" `BS.isInfixOf` s]
      assertBool "only the carrier produces text marks" (not ("/F1 " `BS.isInfixOf` content))
      extractedText (toUnicodeEntries streams) content @?= "AB  C",
    testCase "root ADR 0588 I1, A1: vertical and horizontal PDFs with and without outline keep line breaks and draw paths" $ do
      noto <- notoBytes
      (_, serif) <- realLatinFonts
      let layouts = [horizontalStyle, replaceIn "lines = 30" "lines = 20" (replaceIn "horizontal" "vertical" horizontalStyle)]
          fonts = [("fonts/body.otf", noto), ("fonts/latin.ttf", serif)]
          plainSrc = "和文と欧文Officeを続けます。\n\n左右[kern +0.5zw]試験\n"
          outlineSrc = "[outline: 和文と欧文Officeを続けます。]\n\n[outline: 左右[kern +0.5zw]試験]\n"
          content streams = BS.concat [s | s <- streams, " Tf" `BS.isInfixOf` s]
      forM_ layouts $ \layout -> do
        let style = replaceIn "characters = 12" "characters = 16" layout <> "\n[fonts.body]\nja = \"fonts/body.otf\"\nlatin = \"fonts/latin.ttf\"\n"
        plain <- miniPdf realProvider False style plainSrc fonts >>= inflateAll
        outlined <- miniPdf realProvider False style outlineSrc fonts >>= inflateAll
        let plainContent = content plain
            outlinedContent = content outlined
        assertBool "plain uses body font" ("/F1 " `BS.isInfixOf` plainContent)
        assertBool "outlined uses carrier font instead of body font" (not ("/F1 " `BS.isInfixOf` outlinedContent) && "/Outline1 " `BS.isInfixOf` outlinedContent)
        assertBool "outlined draws paths" (" c\n" `BS.isInfixOf` outlinedContent || " l\n" `BS.isInfixOf` outlinedContent)
        length (T.lines (extractedText (toUnicodeEntries plain) plainContent)) @?= length (T.lines (extractedText (toUnicodeEntries outlined) outlinedContent)),
    testCase "root ADR 0588 I4, A2: outlined mixed Japanese, Latin, kern, and spaces extract cleanly across line breaks" $ do
      noto <- notoBytes
      (_, serif) <- realLatinFonts
      let layouts = [horizontalStyle, replaceIn "lines = 30" "lines = 20" (replaceIn "horizontal" "vertical" horizontalStyle)]
          fonts = [("fonts/body.otf", noto), ("fonts/latin.ttf", serif)]
          cases =
            [ ("[outline: 和文と欧文Officeを続けます。]\n", "和文と欧文Officeを続けます。"),
              ("[outline: 左右[kern +0.5zw]試験]\n", "左右試験"),
              ("[outline: 和文 欧文]\n", "和文 欧文"),
              ("[outline: これは長い日本語とEnglishを含む行をまたぐテストです。]\n", "これは長い日本語とEnglishを含む行をまたぐテストです。")
            ]
      forM_ layouts $ \layout -> do
        let style = replaceIn "characters = 12" "characters = 10" layout <> "\n[fonts.body]\nja = \"fonts/body.otf\"\nlatin = \"fonts/latin.ttf\"\n"
        forM_ cases $ \(src, expected) -> do
          pdf <- miniPdf realProvider False style src fonts
          streams <- inflateAll pdf
          let content = BS.concat [s | s <- streams, " Tf" `BS.isInfixOf` s]
          assertBool "only the carrier produces text marks" (not ("/F1 " `BS.isInfixOf` content))
          extractedText (toUnicodeEntries streams) content @?= expected,
    testCase "root_adr0673_a1_extract: vertical and horizontal PDFs give back the kana and U+3099" $ do
      let source = "[dakuten: あ][dakuten: ン][dakuten: ャ]か\x3099[dakuten: ゝ]あ\n"
          layouts = [horizontalStyle, replaceIn "lines = 30" "lines = 20" (replaceIn "horizontal" "vertical" horizontalStyle)]
      forM_ dakutenFonts $ \(name, path) -> do
        bytes <- BS.readFile path
        forM_ layouts $ \layout -> do
          pdf <- miniPdf realProvider False (layout <> "\n[fonts.body]\nja = \"fonts/" <> BC.pack name <> "\"\n") source [("fonts/" <> name, bytes)]
          streams <- inflateAll pdf
          let content = BS.concat [s | s <- streams, " Tf" `BS.isInfixOf` s]
          (name, extractedText (toUnicodeEntries streams) content) @?= (name, "あ\x3099ン\x3099ャ\x3099か\x3099ゝ\x3099あ"),
    testCase "root_adr0673_i1_drawn: every glyph of a kana with U+3099 is embedded with its width" $ do
      let layouts = [horizontalStyle, replaceIn "lines = 30" "lines = 20" (replaceIn "horizontal" "vertical" horizontalStyle)]
          -- the CIDs of the W arrays of the fonts: /W [c [w] c [w] ...]
          widthCids pdf =
            [ cid
            | chunk <- drop 1 (BS.breakSubstring "/W [" pdf `splitAll` "/W ["),
              piece <- BC.split ']' (fst (BS.breakSubstring "]]" chunk)),
              Just (cid, _) <- [BC.readInt (BC.dropWhile (`elem` (" [" :: String)) piece)]
            ]
          splitAll (before, rest) sep
            | BS.null rest = [before]
            | otherwise = before : splitAll (BS.breakSubstring sep (BS.drop (BS.length sep) rest)) sep
      forM_ dakutenFonts $ \(name, path) -> do
        bytes <- BS.readFile path
        forM_ layouts $ \layout -> do
          pdf <- miniPdf realProvider False (layout <> "\n[fonts.body]\nja = \"fonts/" <> BC.pack name <> "\"\n") "[dakuten: ャ][dakuten: ン]\n" [("fonts/" <> name, bytes)]
          streams <- inflateAll pdf
          let content = BS.concat [s | s <- streams, " Tf" `BS.isInfixOf` s]
              embedded = concatMap widthCids (pdf : streams)
          (name, [dGlyph g | g <- drawnGlyphs content, dGlyph g `notElem` embedded]) @?= (name, []),
    testCase "Source Serif: the text drawn comes back without spaces, a ligature as two or more characters, no ActualText" $ do
      (_, serif) <- realLatinFonts
      noto <- BS.readFile "../../samples/kanikosen/fonts/NotoSerifJP-Regular.otf"
      let style = replaceIn "characters = 12" "characters = 24" horizontalStyle <> "\n[fonts.body]\nja = \"fonts/noto.otf\"\nlatin = \"fonts/serif.ttf\"\n"
      pdf <- miniPdf realProvider False style "office fluffy affix final left-hand\n" [("fonts/noto.otf", noto), ("fonts/serif.ttf", serif)]
      streams <- inflateAll pdf
      let tu = toUnicodeEntries streams
          content = BS.concat [s | s <- streams, " Tf" `BS.isInfixOf` s]
      extractedText tu content @?= "officefluffyaffixfinalleft-hand"
      assertBool (show tu) (any ((>= 2) . T.length) (Map.elems tu))
      -- the marked content of the structure tree, but none with ActualText (docs/adr ADR 0183)
      assertBool "no ActualText" (not ("ActualText" `BS.isInfixOf` content)),
    testCase "a glyph standing for two texts: the later one is in ActualText" $ do
      let shapeXY s t = [(sh {shGlyph = if c == 'y' then fromEnum 'x' else shGlyph sh}) | (sh, c) <- zip (lfShape fakeFonts s t) (T.unpack t)]
          provider = FontProvider (\_ _ _ _ -> pure (Right fakeFonts {lfShape = shapeXY}))
      pdf <- miniPdf provider True horizontalStyle "xy\n" []
      streams <- inflateAll pdf
      let content = BS.concat [s | s <- streams, " Tf" `BS.isInfixOf` s]
      length (occurrences "/ActualText" content) @?= 1
      assertBool (show content) ("/Span << /ActualText (y) >> BDC" `BS.isInfixOf` content)
      extractedText (toUnicodeEntries streams) content @?= "xy"
  ]

-- | Andika, Source Sans Pro and Source Han Sans as fonts/andika.ttf, fonts/sans.otf and fonts/hans.otf (root ADR 0601).
ipaFaces :: IO [(FilePath, BS.ByteString)]
ipaFaces = do
  andika <- BS.readFile "../golem-font/test/fonts/Andika-Regular.ttf"
  sans <- BS.readFile "../golem-font/test/fonts/SourceSansPro-Regular.otf"
  hans <- BS.readFile "../golem-font/test/fonts/SourceHanSans-Regular_subset.otf"
  pure [("fonts/andika.ttf", andika), ("fonts/sans.otf", sans), ("fonts/hans.otf", hans)]

{- | The families of the fonts a one-paragraph PDF draws glyphs in, sorted,
and the runs of its glyphs in the order drawn, each its family and its
number of glyphs (root ADR 0601).
-}
ipaFontsDrawn :: BS.ByteString -> T.Text -> [(FilePath, BS.ByteString)] -> IO ([String], [(String, Int)])
ipaFontsDrawn style source files = do
  pdf <- miniPdf realProvider False style source files
  resources <- fontResources pdf
  content <- BS.concat <$> inflateAll pdf
  let family f = case [n | (r, dict, _) <- resources, r == f, n <- ["Andika", "SourceSansPro", "SourceHanSans"], BC.pack n `BS.isInfixOf` dict] of
        n : _ -> n
        [] -> BC.unpack f
      drawn = map (family . dFont) (drawnGlyphs content)
  pure (sort (nub drawn), [(n, length g) | g@(n : _) <- group drawn])

{- | Combining characters (golem-driver ADR 0036): Source Serif of The
Tempest fixture as the Latin face of the body, Noto Serif JP of the 蟹工船
fixture as the Japanese face.
-}
combiningTests :: [TestTree]
combiningTests =
  [ testCase "root ADR 0597 I1, I3, A1: the drawn IPA accents are present in the font subset" $ do
      andika <- BS.readFile "../golem-font/test/fonts/Andika-Regular.ttf"
      let style = replaceIn "characters = 12" "characters = 24" horizontalStyle <> "\n[fonts.body]\nlatin = \"fonts/andika.ttf\"\n"
          source = "t̪ n̩ ã̰ ḁ̈ t͡ʃ t͜s kʰ\n"
          accents = [2712, 2663, 2553, 2623, 2495, 2524]
      pdf <- miniPdf realProvider False style source [("fonts/andika.ttf", andika)]
      streams <- inflateAll pdf
      let content = BS.concat [s | s <- streams, " Tf" `BS.isInfixOf` s]
          drawn = map dGlyph (drawnGlyphs content)
          subsets = [f | f <- streams, BS.take 4 f == "\0\1\0\0"]
      assertBool "the accents are painted as text" (all (`elem` drawn) accents)
      case subsets of
        [embedded] -> mapM_ (\g -> assertBool ("embedded glyph " <> show g) (trueTypeGlyphPresent embedded g)) accents
        _ -> assertFailure ("expected one TrueType subset, found " <> show (length subsets))
      extractedText (toUnicodeEntries streams) content @?= T.filter (not . (`elem` (" \n" :: String))) source,
    testCase "root ADR 0597 I2, A2: an upper or lower tie fits or breaks as a unit" $ do
      andika <- BS.readFile "../golem-font/test/fonts/Andika-Regular.ttf"
      let style columns = replaceIn "characters = 12" ("characters = " <> T.pack (show columns)) horizontalStyle <> "\n[fonts.body]\nlatin = \"fonts/andika.ttf\"\n"
          check tie columns expectNext = do
            r <- layoutMiniFonts realProvider miniManifest (style columns) ("mmm " <> tie <> "\n") [("fonts/andika.ttf", andika)]
            (_, pl) <- either (assertFailure . show) pure r
            let linesWithText = [[bcText c | Box _ c <- lineItems (slLine sl), not (T.null (bcText c))] | sl <- Map.elems (plLines pl)]
            if expectNext then linesWithText @?= [["mmm"], [tie]] else linesWithText @?= [["mmm", tie]]
      mapM_ (\tie -> check tie (3 :: Int) True >> check tie (8 :: Int) False) ["t͡ʃ", "t͜s"],
    testCase "root ADR 0597 I4, A1: Emet text and direct IPA use the same text positions" $ do
      andika <- BS.readFile "../golem-font/test/fonts/Andika-Regular.ttf"
      let style = replaceIn "characters = 12" "characters = 24" horizontalStyle <> "\n[fonts.body]\nlatin = \"fonts/andika.ttf\"\n"
          phonetics = "t̪ n̩ ã̰ t͡ʃ kʰ"
          converter = TE.encodeUtf8 ("@inline\npub ipa :: String -> Inlines\nipa _ = [Text \"" <> phonetics <> "\"]\n")
          files = [("fonts/andika.ttf", andika), ("fn/ipa.emet", converter)]
          inspect pdf = do
            streams <- inflateAll pdf
            let content = BS.concat [s | s <- streams, " Tf" `BS.isInfixOf` s]
            pure (drawnGlyphs content, extractedText (toUnicodeEntries streams) content)
      direct <- miniPdf realProvider False style (phonetics <> "\n") files >>= inspect
      fromEmet <- miniPdf realProvider False style "@import fn/ipa.emet * as x\n\n[x.ipa t_d]\n" files >>= inspect
      fromEmet @?= direct,
    testCase "root ADR 0601 I3: every glyph of an IPA word is drawn in the ipa face, a Latin word beside it in the latin face" $ do
      faces <- ipaFaces
      let style = replaceIn "characters = 12" "characters = 24" horizontalStyle <> "\n[fonts.body]\nja = \"fonts/hans.otf\"\nlatin = \"fonts/sans.otf\"\nipa = \"fonts/andika.ttf\"\n"
      (alone, _) <- ipaFontsDrawn style "ˈfoʊnətɪk\n" faces
      alone @?= ["Andika"]
      (both, perWord) <- ipaFontsDrawn style "word ˈfoʊnətɪk\n" faces
      (both, perWord) @?= (["Andika", "SourceSansPro"], [("SourceSansPro", 4), ("Andika", 9)]),
    testCase "root ADR 0601 I3: without ipa, an IPA word is drawn in the latin face" $ do
      faces <- ipaFaces
      let style = replaceIn "characters = 12" "characters = 24" horizontalStyle <> "\n[fonts.body]\nja = \"fonts/hans.otf\"\nlatin = \"fonts/andika.ttf\"\n"
      (drawn, _) <- ipaFontsDrawn style "ʃ\n" faces
      drawn @?= ["Andika"],
    testCase "root ADR 0601 I3: without ipa and latin, an IPA word is drawn in the ja face" $ do
      faces <- ipaFaces
      let style = replaceIn "characters = 12" "characters = 24" horizontalStyle <> "\n[fonts.body]\nja = \"fonts/andika.ttf\"\n"
      (drawn, _) <- ipaFontsDrawn style "ʃ\n" faces
      drawn @?= ["Andika"],
    testCase "PDF: cafe◌́ is drawn in the Latin face only" $ do
      pdf <- combiningPdf "cafe\x301\n"
      resources <- fontResources pdf
      content <- BS.concat <$> inflateAll pdf
      let latin = [name | (name, dict, _) <- resources, "SourceSerif" `BS.isInfixOf` dict]
          fonts = nub [dFont d | d <- drawnGlyphs content]
      (latin, fonts) @?= (["/F1"], ["/F1"]),
    testCase "PDF: the word cafe◌́ is as wide as café" $ do
      files <- combiningFiles
      r <- layoutMiniFonts realProvider miniManifest combiningStyle "cafe\x301 x\n\ncafé x\n" files
      (_, pl) <- either (assertFailure . show) pure r
      let widths = Map.fromList [(bcText c, w) | sl <- Map.elems (plLines pl), Box w c <- lineItems (slLine sl)]
      (Map.lookup "cafe\x301" widths, Map.member "café" widths) @?= (Map.lookup "café" widths, True),
    testCase "PDF: the text taken out with ActualText is the source, cafe◌́ and café" $ do
      pdf <- combiningPdf "cafe\x301\n\ncafé\n"
      streams <- inflateAll pdf
      let content = BS.concat [s | s <- streams, " Tf" `BS.isInfixOf` s]
      extractedText (toUnicodeEntries streams) content @?= "cafe\x301\&café",
    testCase "shapeText: cafe◌́ in a role of two faces is all in the Latin face" $
      withSystemTempDirectory "golem-combining" $ \tmp -> do
        files <- combiningFiles
        writeFiles tmp files
        style <- either (assertFailure . show) pure (parseStyle (FileId 0) "[fonts.body]\nja = \"fonts/noto.otf\"\nlatin = \"fonts/serif.ttf\"\n")
        fonts <- loadFonts golemFontProvider (diskFiles tmp) (FileId 0) style [] >>= either (assertFailure . show) pure
        let faceOf t = nub (map shFace (lfShape fonts (Shaping "body" False [] False) t))
        faceOf "cafe\x301" @?= faceOf "cafe"
  ]
  where
    combiningStyle = replaceIn "characters = 12" "characters = 24" horizontalStyle <> "\n[fonts.body]\nja = \"fonts/noto.otf\"\nlatin = \"fonts/serif.ttf\"\n"
    combiningFiles = do
      noto <- notoBytes
      serif <- BS.readFile "../../samples/tempest/fonts/SourceSerifVariable-Roman.ttf"
      pure [("fonts/noto.otf", noto), ("fonts/serif.ttf", serif)]
    combiningPdf src = combiningFiles >>= miniPdf realProvider False combiningStyle src

-- | A copy of an sfnt font with the tag of one table record changed.
renameTable :: BS.ByteString -> BS.ByteString -> BS.ByteString -> BS.ByteString
renameTable from to font =
  let numTables = fromIntegral (BS.index font 4) * 256 + fromIntegral (BS.index font 5) :: Int
   in case [r | k <- [0 .. numTables - 1], let r = 12 + 16 * k, BS.take 4 (BS.drop r font) == from] of
        r : _ -> BS.take r font <> to <> BS.drop (r + 4) font
        [] -> font

-- | A copy of an sfnt font with one 32-bit field (8: offset, 12: length) of the record of the CFF table set.
setCffRecord :: Int -> Int -> BS.ByteString -> BS.ByteString
setCffRecord field value font =
  let numTables = fromIntegral (BS.index font 4) * 256 + fromIntegral (BS.index font 5) :: Int
   in case [r | k <- [0 .. numTables - 1], let r = 12 + 16 * k, BS.take 4 (BS.drop r font) == "CFF "] of
        r : _ -> BS.take (r + field) font <> be32 value <> BS.drop (r + field + 4) font
        [] -> font

-- | A font collection (a version 1.0 TTC header) holding one sfnt font; the table offsets move by the 16 bytes of the header.
asCollection :: BS.ByteString -> BS.ByteString
asCollection font =
  let numTables = fromIntegral (BS.index font 4) * 256 + fromIntegral (BS.index font 5) :: Int
      u32 o = foldl (\a i -> a * 256 + fromIntegral (BS.index font (o + i))) 0 [0 .. 3] :: Int
      record k = let r = 12 + 16 * k in BS.take 8 (BS.drop r font) <> be32 (u32 (r + 8) + 16) <> BS.take 4 (BS.drop (r + 12) font)
   in "ttcf" <> be32 0x00010000 <> be32 1 <> be32 16 <> BS.take 12 font <> BS.concat (map record [0 .. numTables - 1]) <> BS.drop (12 + 16 * numTables) font

be32 :: Int -> BS.ByteString
be32 v = BS.pack [fromIntegral (v `div` 16777216 `mod` 256), fromIntegral (v `div` 65536 `mod` 256), fromIntegral (v `div` 256 `mod` 256), fromIntegral (v `mod` 256)]

-- ------------------------------------------------------------------ the wrap mark of inline code (golem-layout ADR 0042)

-- | A message of Japanese text in code, longer than a line of 30.
wrapMsg :: T.Text
wrapMsg = T.replicate 4 "罫線を持つ段落が版面に入らないため、"

-- | A number of a content stream in points.
ptD :: BS.ByteString -> Double
ptD = fromRational . ptToRational

-- | Groups of four.
groupsOf4 :: [a] -> [[a]]
groupsOf4 = \case
  [] -> []
  xs -> take 4 xs : groupsOf4 (drop 4 xs)

{- | The filled paths of straight edges of a content stream (m, c and h f),
each with its points, the fill colour it is drawn in (CMYK, none if not
set) and whether it is inside an artifact.
-}
markPaths :: BS.ByteString -> [([(Double, Double)], Maybe [Double], Bool)]
markPaths content = go [] Nothing [] Nothing (BC.lines content)
  where
    go _ _ _ _ [] = []
    go saved colour bdc path (l : rest) = case BC.words l of
      ["q"] -> go (colour : saved) colour bdc path rest
      ["Q"] -> case saved of
        c : more -> go more c bdc path rest
        [] -> go [] colour bdc path rest
      ws
        | length ws == 10, ws !! 4 == "k", ws !! 9 == "K" -> go saved (Just (map ptD (take 4 ws))) bdc path rest
        | "BDC" `elem` ws -> go saved colour (("/Artifact" `elem` ws) : bdc) path rest
        | ws == ["EMC"] -> go saved colour (drop 1 bdc) path rest
        | [x, y, "m"] <- ws -> go saved colour bdc (Just [(ptD x, ptD y)]) rest
        | [_, _, _, _, x, y, "c"] <- ws -> go saved colour bdc (fmap (<> [(ptD x, ptD y)]) path) rest
        | ws == ["h", "f"], Just ps <- path -> (dropClosing ps, colour, or bdc) : go saved colour bdc Nothing rest
        | otherwise -> go saved colour bdc path rest
    dropClosing ps = case (ps, reverse ps) of
      (p0 : _, pl : more) | p0 == pl -> reverse more
      _ -> ps

-- | The fill colours the glyph given is drawn in.
glyphColours :: Int -> BS.ByteString -> [Maybe [Double]]
glyphColours g content = go [] Nothing (BC.lines content)
  where
    go _ _ [] = []
    go saved colour (l : rest) = case BC.words l of
      ["q"] -> go (colour : saved) colour rest
      ["Q"] -> case saved of
        c : more -> go more c rest
        [] -> go [] colour rest
      ws
        | length ws == 10, ws !! 4 == "k", ws !! 9 == "K" -> go saved (Just (map ptD (take 4 ws))) rest
        | [d] <- drawnGlyphs l, dGlyph d == g -> colour : go saved colour rest
        | otherwise -> go saved colour rest

-- | The template of golem new, only with the plugins, as the library (docs/adr ADR 0300).
englishTemplateTests :: [TestTree]
#ifdef GOLEM_PLUGINS
englishTemplateTests =
  [ testCase "the English template: 0.125in of bleed, and Japanese marks without G07002 (golem-pdf ADR 0010, golem-project ADR 0010, root ADR 0495 I3)" $ withSystemTempDirectory "golem-new" $ \tmp -> do
      let dir = tmp </> "book"
      createProject dir (templateFilesFor False English uuid0) Nothing >>= assertBool "written" . isRight
      createDirectoryIfMissing True (dir </> "fonts")
      copyFile "../golem-font/test/fonts/SourceSansPro-Regular.otf" (dir </> "fonts/SourceSerif4-Regular.otf")
      r <- build (defaultOptions dir) {optTargets = Just [TargetPdf], optMarks = JapaneseMarks}
      [diagCode d | d <- brDiagnostics r, isError d] @?= []
      pdf <- case filter (".pdf" `isSuffixOf`) (brWritten r) of
        [p] -> BS.readFile p
        other -> assertFailure (show other)
      -- mass-market is 4.25 x 6.875 in, 306 x 495 pt
      let s = P.sheet (Just P.Japanese) (9 * 65536) (20054016, 32440320)
      boxOf "TrimBox" pdf @?= boxText (P.shTrim s)
      boxOf "BleedBox" pdf @?= boxText (P.shBleed s)
  ]
#else
englishTemplateTests = []
#endif

{- | Builds b with Source Sans Pro rewritten (root ADR 0420): the errors and
whether the PDF was written.
-}
seacBuild :: (BS.ByteString -> BS.ByteString) -> IO ([DiagnosticCode], Bool)
seacBuild rewrite = do
  (sans, _) <- realLatinFonts
  b <- buildMarksFilesWith "b\n" (\o -> o {optFonts = golemFontProvider}) (Just sansStyle') [("fonts/sans.otf", rewrite sans)]
  pure (map diagCode (bErrors b), isJust (bPdf b))
  where
    sansStyle' = horizontalStyle <> "\n[fonts.body]\nlatin = \"fonts/sans.otf\"\n"

{- | Builds a text with Source Sans Pro rewritten (golem-pdf ADR 0020): the
G08115 and G08135 among the errors, and whether the PDF was written.
-}
seacOnce :: T.Text -> (BS.ByteString -> BS.ByteString) -> IO ([DiagnosticCode], Bool)
seacOnce source rewrite = do
  (sans, _) <- realLatinFonts
  b <- buildMarksFilesWith source (\o -> o {optFonts = golemFontProvider}) (Just sansStyle') [("fonts/sans.otf", rewrite sans)]
  pure (filter (`elem` [DiagnosticCode "G08115", DiagnosticCode "G08135"]) (map diagCode (bErrors b)), isJust (bPdf b))
  where
    sansStyle' = horizontalStyle <> "\n[fonts.body]\nlatin = \"fonts/sans.otf\"\n"

{- | The CharStrings of Source Sans Pro rewritten in place (root ADR 0420):
the glyph b (29, 56 bytes), its seacBase A (code 65, glyph 2), its seacAccent grave
(code 193, glyph 1804) and the local subroutine 503, the last of the 611.
-}
seacUsed, seacBase, seacAccent, seacSubroutine503, seacGlyph31, seacNotdef :: [Word8] -> BS.ByteString -> BS.ByteString
seacUsed program f = seacExpect 51650 [134, 248, 81] f (seacPatch 51650 56 14 program f)
seacBase program f = seacExpect 51363 [97, 29, 14] f (seacPatch 51363 3 14 program f)
seacAccent program f = seacExpect 116734 [123, 248, 49] f (seacPatch 116734 15 14 program f)
seacSubroutine503 program f = seacExpect 130482 [57, 251, 118] f (seacPatch 130482 34 11 program f)
-- d (glyph 31, 35 bytes) and .notdef (glyph 0, 88 bytes) (golem-pdf ADR 0020)
seacGlyph31 program f = seacExpect 51709 [136, 248, 81] f (seacPatch 51709 35 14 program f)
seacNotdef program f = seacExpect 51272 [234, 139, 197] f (seacPatch 51272 88 14 program f)

-- | The rewritten bytes, if the bytes at an offset are those expected.
seacExpect :: Int -> [Word8] -> BS.ByteString -> BS.ByteString -> BS.ByteString
seacExpect at bytes f patched = if BS.unpack (BS.take (length bytes) (BS.drop at f)) == bytes then patched else error ("not the bytes at " <> show at)

-- | The three-byte end offset of a CharString in the CharStrings INDEX of Source Sans Pro.
seacCharStringEnd :: Int -> Int -> BS.ByteString -> BS.ByteString
seacCharStringEnd at v f = BS.take at f <> BS.pack [fromIntegral (v `div` 65536), fromIntegral (v `div` 256), fromIntegral v] <> BS.drop (at + 3) f

-- | The bytes of a font file from an offset replaced by a program, the rest of the length filled.
seacPatch :: Int -> Int -> Word8 -> [Word8] -> BS.ByteString -> BS.ByteString
seacPatch at len fill program f
  | length program > len = error ("a program longer than " <> show len)
  | otherwise = BS.take at f <> BS.pack program <> BS.replicate (len - length program) fill <> BS.drop (at + len) f

-- | adx ady bchar achar endchar, the offsets 0.
seacProgram :: Int -> Int -> [Word8]
seacProgram b a = seacNum 0 <> seacNum 0 <> seacNum b <> seacNum a <> [14]

-- | callsubr of a number.
seacCall :: Int -> [Word8]
seacCall k = seacNum k <> [10]

-- | A number of a Type 2 CharString.
seacNum :: Int -> [Word8]
seacNum v
  | v >= -107 && v <= 107 = [fromIntegral (v + 139)]
  | v >= 108 && v <= 1131 = let w = v - 108 in [fromIntegral (247 + w `div` 256), fromIntegral (w `mod` 256)]
  | v <= -108 && v >= -1131 = let w = negate v - 108 in [fromIntegral (251 + w `div` 256), fromIntegral (w `mod` 256)]
  | otherwise = [28, fromIntegral (v `div` 256), fromIntegral v]
