module Main (main) where

import CffSpec (cffTests, cidKeyedTests, randomCffTests, seacTests, subroutineTests)
import CmapSpec (cmapTests)
import ConcurrencySpec (concurrencyTests)
import Control.Monad (forM, forM_, void, when)
import Data.Bits (shiftL, (.|.))
import Data.ByteString (ByteString)
import Data.ByteString qualified as BS
import Data.ByteString.Lazy qualified as BL
import Data.Char (toLower)
import Data.List (find)
import Data.Maybe (catMaybes, fromMaybe, isJust)
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Data.Text.IO qualified as TIO
import Golem.Font
import Golem.TestSupport.CffRos (withRos)
import Golem.TestSupport.Env (envFlag)
import Golem.TestSupport.PackageDirectory (enterPackageDirectory)
import Golem.TestSupport.Parallel (raceFactor)
import Golem.TestSupport.Skipped (Skips, countSkipped, defaultMainReportingSkips)
import InstanceSpec (instanceTests)
import MathSpec (mathTests)
import NumGlyphs (numGlyphs)
import RandomFontSpec (metricsChild, randomFontTests)
import ShapeCacheSpec (shapeCacheTests)
import System.Directory (findExecutable)
import System.Environment (getEnvironment, getExecutablePath, lookupEnv)
import System.Exit (ExitCode (..))
import System.Info (arch)
import System.Process (CreateProcess (..), proc, readCreateProcessWithExitCode)
import Test.Tasty
import Test.Tasty.Golden (goldenVsString)
import Test.Tasty.HUnit
import Text.Read (readMaybe)

main :: IO ()
main = do
  enterPackageDirectory
  -- the suite run again to read a glyph in another environment (Golem ADR 0390, I1)
  lookupEnv "GOLEM_FONT_TEST_METRICS" >>= \case
    Just spec -> metricsChild spec
    Nothing -> lookupEnv shapingChildVariable >>= maybe suite (const shapingChild)

suite :: IO ()
suite = do
  han <- load "SourceHanSans-Regular_subset.otf"
  sans <- load "SourceSansPro-Regular.otf"
  serif <- BS.readFile "test/fonts/SourceSerifVariable-Roman.ttf"
  -- the subset of Source Han Sans has no palt; Noto Serif JP of golem-driver's 蟹工船 fixture has
  noto <- BS.readFile notoPath >>= loadFont >>= either (fail . show) pure
  mathFont <- BS.readFile mathPath >>= loadFont >>= either (fail . show) pure
  race <- raceFactor
  -- the font files themselves, for the CFF checks (Golem ADR 0357)
  -- the number of the glyphs as FreeType counts it, from the test suite (root ADR 0495, I3)
  let cff f = (fontBytes f,) <$> numGlyphs f
  cffSans <- cff sans
  cffHan <- cff han
  cffNoto <- cff noto
  defaultMainReportingSkips $ \skips ->
    testGroup
      "golem-font"
      [ tests race han sans serif noto mathFont,
        mathTests sans mathFont,
        cffTests cffSans cffHan cffNoto,
        randomCffTests,
        seacTests cffSans cffHan cffNoto,
        cidKeyedTests cffSans cffHan,
        subroutineTests (fontBytes han),
        randomFontTests,
        instanceTests serif (fontBytes sans),
        shapeCacheTests noto (fontBytes sans) serif,
        shapingLocaleTests skips
      ]

-- | Noto Serif JP of golem-driver's 蟹工船 fixture, which broken-cmap of scripts/wasm/compare.sh breaks too.
notoPath :: FilePath
notoPath = "../../samples/kanikosen/fonts/NotoSerifJP-Regular.otf"

-- | STIX2Math.otf from the math samples for OpenType MATH tests (root ADR 0758).
mathPath :: FilePath
mathPath = "../../samples/math/fonts/STIX2Math.otf"

-- | Shape in a fresh process so the backend cannot reuse a previously selected locale.
shapingChildVariable :: String
shapingChildVariable = "GOLEM_FONT_TEST_SHAPING"

type GlyphRun = [(Int, Int, (Int, Int, Int, Int))]

data LocaleShaping = LocaleShaping
  { implicitShaping :: [GlyphRun],
    japaneseShaping :: [GlyphRun],
    englishShaping :: [GlyphRun]
  }
  deriving stock (Read, Show)

shapingChild :: IO ()
shapingChild = do
  font <- BS.readFile notoPath >>= loadFont >>= either (fail . show) pure
  let shape language = [shapeUnits font ((shapeRequest "'CURTAIN") {srLanguage = language, srDirection = direction}) | direction <- [Horizontal, Vertical]]
  print (LocaleShaping (shape "") (shape "ja") (shape "en"))

shapingUnder :: String -> IO LocaleShaping
shapingUnder locale = do
  exe <- getExecutablePath
  inherited <- filter ((`notElem` ["LC_ALL", shapingChildVariable]) . fst) <$> getEnvironment
  let variables = ("LC_ALL", locale) : (shapingChildVariable, "1") : inherited
  (code, out, err) <- readCreateProcessWithExitCode (proc exe []) {env = Just variables} ""
  assertEqual (locale <> ": " <> err) ExitSuccess code
  maybe (assertFailure (locale <> ": unexpected shaping output " <> show out)) pure (readMaybe out)

shapingLocales :: IO (String, [String])
shapingLocales = do
  localeCommand <- findExecutable "locale"
  available <- case localeCommand of
    Nothing -> pure []
    Just exe -> do
      (code, out, err) <- readCreateProcessWithExitCode (proc exe ["-a"]) ""
      assertEqual err ExitSuccess code
      pure (lines out)
  let normalize = map toLower . filter (/= '-')
      utf8 = find ((== "c.utf8") . normalize) available
      eucJapanese = find ((`elem` ["ja_jp.eucjp", "ja_jp.ujis"]) . normalize) available
      utf8Japanese = find ((== "ja_jp.utf8") . normalize) available
      japanese = catMaybes [eucJapanese, utf8Japanese]
  required <- envFlag "GOLEM_REQUIRE_LOCALES"
  when required
    $ assertBool ("requires C.UTF-8, ja_JP.eucJP and ja_JP.UTF-8; installed: " <> show available)
    $ isJust utf8 && length japanese == 2
  pure (fromMaybe "C" utf8, japanese)

shapingLocaleTests :: Skips -> TestTree
shapingLocaleTests skips
  | arch == "wasm32" = testGroup "native shaping locales" []
  | otherwise =
      withResource samples (const (pure ())) $ \loadSamples ->
        testGroup
          "native shaping locales"
          [ testCase "root ADR 0585 I1: implicit shaping agrees across locales" $ do
              (reference, localized) <- loadSamples
              let implicit = implicitShaping reference
              map (map (\(_, cluster, _) -> cluster)) implicit @?= replicate 2 [0 .. 7]
              when (null localized) $
                countSkipped skips "tests skipped: no Japanese locale is installed (GOLEM_REQUIRE_LOCALES=1 makes them failures)"
              forM_ localized $ \(locale, actual) -> assertEqual locale implicit (implicitShaping actual),
            testCase "root ADR 0585 I2: explicit Japanese and English shaping keeps its glyphs, clusters and placement" $ do
              expected <- TIO.readFile "test/golden/adr-0585-explicit-languages.txt"
              (reference, localized) <- loadSamples
              forM_ (("reference", reference) : localized) $ \(locale, actual) ->
                assertEqual locale expected (explicitShapes "ja" (japaneseShaping actual) <> explicitShapes "en" (englishShaping actual))
          ]
  where
    explicitShapes tag = T.concat . zipWith (\direction glyphs -> tag <> " " <> direction <> "\n" <> render glyphs) ["Horizontal", "Vertical"]

    samples = do
      (baseline, japanese) <- shapingLocales
      reference <- shapingUnder baseline
      localized <- forM japanese $ \locale -> (locale,) <$> shapingUnder locale
      pure (reference, localized)

load :: FilePath -> IO Font
load name = do
  b <- BS.readFile ("test/fonts/" <> name)
  loadFont b >>= either (fail . show) pure

-- | A copy of the font with the OS/2 fsType set.
withFsType :: Int -> ByteString -> ByteString
withFsType v font =
  let numTables = be16 4
      be16 i = fromIntegral (BS.index font i) `shiftL` 8 .|. fromIntegral (BS.index font (i + 1)) :: Int
      be32 i = be16 i `shiftL` 16 .|. be16 (i + 2)
      records = [(BS.take 4 (BS.drop r font), be32 (r + 8)) | k <- [0 .. numTables - 1], let r = 12 + 16 * k]
   in case lookup "OS/2" records of
        Just off -> BS.take (off + 8) font <> BS.pack [fromIntegral (v `div` 256), fromIntegral v] <> BS.drop (off + 10) font
        Nothing -> font

-- | The font with its ROS rewritten to Adobe-Japan1-7 in memory (docs/adr ADR 0232).
japan1 :: Font -> IO Font
japan1 f = case withRos "Adobe" "Japan1" 7 (fontBytes f) of
  Nothing -> assertFailure "the ROS could not be rewritten"
  Just b -> loadFont b >>= either (assertFailure . show) pure

render :: GlyphRun -> Text
render gs = T.unlines [T.pack (show g <> " @" <> show c <> " " <> show p) | (g, c, p) <- gs]

goldenShape :: String -> Font -> ShapeRequest -> TestTree
goldenShape name f req = goldenVsString name ("test/golden/" <> name <> ".txt") (pure (BL.fromStrict (TE.encodeUtf8 (render (shapeUnits f req)))))

tests :: Int -> Font -> Font -> ByteString -> Font -> Font -> TestTree
tests race han sans serif noto mathFont =
  testGroup
    "golem-font (ADR 0001, 0002)"
    [ testGroup
        "shaping"
        [ goldenShape "latin-ligature-kerning" sans (shapeRequest "office AVA Typography"),
          goldenShape "japanese-horizontal" han (shapeRequest "「日本語の組版」、ー。"),
          goldenShape "japanese-vertical" han ((shapeRequest "「日本語の組版」、ー。") {srDirection = Vertical}),
          testCase "vertical forms differ from horizontal ones for brackets and marks" $ do
            let h = [g | (g, _, _) <- shapeUnits han (shapeRequest "「、ー")]
                v = [g | (g, _, _) <- shapeUnits han ((shapeRequest "「、ー") {srDirection = Vertical})]
            assertBool (show (h, v)) (and (zipWith (/=) h v)),
          testCase "palt moves a bracket within its narrowed box; without palt it has no offset (golem-driver ADR 0020)" $ do
            let offsets feats = [(xo, yo) | (_, _, (_, _, xo, yo)) <- shapeUnits noto ((shapeRequest "「") {srFeatures = feats})]
            case offsets ["palt"] of
              [(xo, _)] -> assertBool "x offset with palt" (xo /= 0)
              other -> assertFailure (show other)
            offsets ["-palt"] @?= [(0, 0)],
          testCase "vertical shaping gives offsets less the vertical origin (golem-driver ADR 0020)" $ do
            let vertical feats t = [(xo + ox, yo + oy) | (g, _, (_, _, xo, yo)) <- shapeUnits han ((shapeRequest t) {srDirection = Vertical, srFeatures = feats}), let (ox, oy) = glyphVerticalOrigin han g]
            vertical [] "漢" @?= [(0, 0)]
            case vertical ["vpal"] "「" of
              [(_, yo)] -> assertBool "y offset with vpal" (yo /= 0)
              other -> assertFailure (show other),
          testCase "the feature list of a font: Source Sans Pro has smcp and sups, the subset of Source Han Sans no smcp (docs/adr/0268)" $ do
            fontHasFeature sans "smcp" @?= True
            fontHasFeature sans "sups" @?= True
            fontHasFeature han "smcp" @?= False
            fontHasFeature han "vert" @?= True,
          testCase "every feature given is applied, the 33rd too (docs/adr/0268)" $ do
            let glyphs feats = [g | (g, _, _) <- shapeUnits sans ((shapeRequest "abc") {srFeatures = feats})]
                padding = ["-ss" <> T.justifyRight 2 '0' (T.pack (show n)) | n <- [1 .. 20 :: Int]] <> ["-cv" <> T.justifyRight 2 '0' (T.pack (show n)) | n <- [1 .. 12 :: Int]]
            length padding @?= 32
            assertBool "smcp changes the glyphs" (glyphs ["smcp"] /= glyphs [])
            glyphs (padding <> ["smcp"]) @?= glyphs ["smcp"],
          testCase "the ff ligature is one glyph whose cluster covers two letters" $ do
            let gs = shapeUnits sans (shapeRequest "office")
            length gs @?= 5
            [c | (_, c, _) <- gs] @?= [0, 1, 3, 4, 5]
        ],
      testGroup
        "licence and units"
        [ testCase "a font whose fsType forbids embedding is an error" $ do
            loadFont serif >>= (@?= Right ()) . void
            loadFont (withFsType 0x0002 serif) >>= (@?= Left (EmbeddingRestricted 0x0002)) . void
            loadFont (withFsType 0x0200 serif) >>= (@?= Left (EmbeddingRestricted 0x0200)) . void
            loadFont (withFsType 0x0008 serif) >>= (@?= Right ()) . void,
          testCase "CFF2 outlines are told from CFF and glyf ones (golem-font ADR 0003)" $ do
            cff2 <- load "SourceSerif4Variable-Roman.otf"
            glyfVariable <- loadFont serif >>= either (assertFailure . show) pure
            map fontIsCff2 [cff2, sans, glyfVariable] @?= [True, False, False]
            map fontIsCff [cff2, sans, glyfVariable] @?= [False, True, False],
          testCase "root ADR 0588 I2: quadratic, cubic, and variable outlines use the selected face" $ do
            cff2 <- load "SourceSerif4Variable-Roman.otf"
            regular <- loadFontAt (FontInstance Nothing [("wght", 400)]) serif >>= either (assertFailure . show) pure
            bold <- loadFontAt (FontInstance Nothing [("wght", 900)]) serif >>= either (assertFailure . show) pure
            let outline f text = case shapeUnits f (shapeRequest text) of
                  [(gid, _, _)] -> glyphOutline f gid
                  _ -> OutlineReadFailure
                has segment = \case OutlinePath ss -> any segment ss; _ -> False
                quad = \case OutlineQuad {} -> True; _ -> False
                cubic = \case OutlineCubic {} -> True; _ -> False
            assertBool "glyf emits a quadratic" (has quad (outline regular "O"))
            assertBool "CFF emits a cubic" (has cubic (outline sans "O"))
            assertBool "CFF2 emits a cubic" (has cubic (outline cff2 "O"))
            assertBool "weight changes the outline" (outline regular "O" /= outline bold "O")
            outline regular " " @?= OutlinePath [],
          testCase "root ADR 0598 I1: an OpenType SVG glyph is a colour glyph whose outline is not converted" $ do
            svg <- BS.readFile "../golem-driver/test/fixtures/colour-fonts/samples-picosvg.ttf" >>= loadFont >>= either (assertFailure . show) pure
            -- glyph 26 is the SVG ligature of simple_linear; glyph 2 is a plain a
            glyphOutline svg 26 @?= OutlineUnconvertible ColorGlyph
            glyphLayerOutline svg 26 @?= OutlinePath []
            glyphOutline svg 2 @?= OutlinePath [],
          testCase "root ADR 0596 I1, I2: the paint of a COLR glyph is its layers in order, at the coordinates of the face" $ do
            colr <- BS.readFile "../golem-driver/test/fixtures/colour-fonts/test_glyphs-glyf_colr_1.ttf" >>= loadFont >>= either (assertFailure . show) pure
            fontHasColour colr >>= (@?= True)
            fontHasColour sans >>= (@?= False)
            let glyphOf t = case shapeUnits colr (shapeRequest t) of
                  [(g, _, _)] -> g
                  _ -> 0
                fills = \case
                  GlyphPaint ColrV0 cs -> [(r, g, b) | c <- cs, PaletteColour r g b _ <- [colourOf c]]
                  other -> error (show other)
                colourOf = \case
                  FillSolid c -> c
                  FillGlyph _ c -> c
                  _ -> ForegroundColour 0
            take 3 (fills (glyphPaint colr (glyphOf "\xF0E00"))) @?= [(255, 0, 0), (255, 165, 0), (255, 255, 0)]
            case glyphPaint colr (glyphOf "\xF0200") of
              GlyphPaint ColrV1 cs -> assertBool (show cs) (not (null [() | FillSweep {} <- cs]))
              other -> assertFailure (show other)
            glyphPaint colr (glyphOf "\xFE003") @?= NoGlyphPaint,
          testCase "root ADR 0594 I1, I4: the image of a bitmap glyph is that of the largest strike, its dupe followed" $ do
            sbix <- BS.readFile "../golem-driver/test/fixtures/colour-fonts/sbix-strikes.ttf" >>= loadFont >>= either (assertFailure . show) pure
            cbdt <- BS.readFile "../golem-driver/test/fixtures/colour-fonts/NotoColorEmoji-subset.ttf" >>= loadFont >>= either (assertFailure . show) pure
            let glyphOf f t = case shapeUnits f (shapeRequest t) of
                  [(g, _, _)] -> g
                  _ -> 0
                bitmap f t = glyphBitmap f (glyphOf f t)
            fontHasColour sbix >>= (@?= True)
            case bitmap sbix "\x1F3FF" of
              Just b -> do
                (gbFormat b, gbPpemY b) @?= (BitmapPng, 109)
                assertBool "not the red square of 64 ppem" (gbWidth b /= 64)
                assertBool "a PNG" (BS.take 4 (gbData b) == "\x89PNG")
                -- the light skin tone is a dupe of the dark one
                fmap gbData (bitmap sbix "\x1F3FB") @?= Just (gbData b)
              Nothing -> assertFailure "no bitmap of U+1F3FF"
            fmap gbFormat (bitmap sbix "\x1F3FC") @?= Just BitmapJpeg
            fmap (BS.take 2 . gbData) (bitmap sbix "\x1F3FC") @?= Just "\xFF\xD8"
            -- the broken PNG of the largest strike is given, for the reader to refuse
            fmap (\b -> (gbFormat b, gbPpemY b)) (bitmap sbix "\x270D") @?= Just (BitmapPng, 109)
            case bitmap cbdt "\x1F600" of
              Just b -> (gbFormat b, gbWidth b, gbHeight b, BS.take 4 (gbData b)) @?= (BitmapPng, 136, 128, "\x89PNG")
              Nothing -> assertFailure "no bitmap of U+1F600"
            bitmap sbix "a" @?= Nothing,
          testCase "root ADR 0638 I5: in a font without glyf, CFF or CFF2 a glyph without a bitmap has an empty outline" $ do
            cbdt <- BS.readFile "../golem-driver/test/fixtures/colour-fonts/NotoColorEmoji-space-subset.ttf" >>= loadFont >>= either (assertFailure . show) pure
            let glyphOf t = case shapeUnits cbdt (shapeRequest t) of
                  [(g, _, _)] -> g
                  _ -> 0
            assertBool "the subset keeps space" (glyphOf " " /= 0)
            glyphOutline cbdt (glyphOf " ") @?= OutlinePath []
            glyphLayerOutline cbdt (glyphOf " ") @?= OutlinePath []
            glyphOutline cbdt (glyphOf "\x2764") @?= OutlineUnconvertible BitmapGlyph,
          testCase "fsType as the OpenType specification reads it: the least restrictive usage, no subsetting (golem-driver ADR 0016)" $ do
            sequence_ [loadFont (withFsType v serif) >>= (@?= Left (EmbeddingRestricted v)) . void | v <- [0x0102, 0x0100, 0x0302]]
            sequence_ [loadFont (withFsType v serif) >>= (@?= Right ()) . void | v <- [0x0000, 0x0004, 0x0008, 0x0006, 0x000A]],
          testCase "the centre of the ideographic em box lies within the extents (golem-driver ADR 0015)" $ do
            let (asc, desc, _) = fontExtents han
                c = fontEmBoxCentral han
            assertBool (show (desc, c, asc)) (desc < c && c < asc)
            -- the subset has no BASE table: HarfBuzz takes the middle of the hhea ascender (1160) and descender (-320)
            c @?= 420,
          testCase "metrics come from FreeType in font units" $ do
            fontUnitsPerEm han @?= 1000
            case glyphMetrics han (head' [g | (g, _, _) <- shapeUnits han (shapeRequest "日")]) of
              Just m -> gmAdvance m @?= 1000
              Nothing -> assertFailure "no metrics",
          testCase "root ADR 0549 A1: a drawable outline is distinguished from a glyph for a space" $ do
            glyf <- loadFont serif >>= either (assertFailure . show) pure
            let outlines f t = [gmHasOutline <$> glyphMetrics f g | (g, _, _) <- shapeUnits f (shapeRequest t)]
            map (`outlines` "A ") [sans, glyf] @?= replicate 2 [Just True, Just False]
        ],
      testGroup
        "subsetting (ADR 0002)"
        [ testCase "the same glyph set gives the same bytes" $ do
            let gids = [g | (g, _, _) <- shapeUnits han (shapeRequest "日本語の組版")]
            a <- subsetFont han gids
            b <- subsetFont han (reverse gids)
            a @?= b
            assertBool "non-empty" (maybe False ((> 100) . BS.length) a),
          testCase "used glyphs stay with their ids; unused ones are emptied" $ do
            let used = [g | (g, _, _) <- shapeUnits han (shapeRequest "日本")]
                unused = head' [g | (g, _, _) <- shapeUnits han (shapeRequest "語")]
            sub <- subsetFont han used >>= maybe (assertFailure "subset failed") pure
            f <- loadFont sub >>= either (assertFailure . show) pure
            [g | (g, _, _) <- shapeUnits han (shapeRequest "日本")] @?= used
            mapM_ (assertBool "outline kept" . maybe False ((/= (0, 0, 0, 0)) . gmBBox) . glyphMetrics f) used
            assertBool "outline dropped" (maybe True ((== (0, 0, 0, 0)) . gmBBox) (glyphMetrics f unused)),
          testCase "the subset tag comes from the glyph set" $ do
            subsetTag [3, 1, 2] @?= subsetTag [1, 2, 3, 3]
            assertBool "differs" (subsetTag [1, 2, 3] /= subsetTag [1, 2, 4])
            T.length (subsetTag [1]) @?= 6
            assertBool "upper case" (T.all (`elem` ['A' .. 'Z']) (subsetTag [1, 2]))
            -- FNV-1a over the sorted set, six base-26 digits from the low end; the tag is in the bytes of every PDF
            map subsetTag [[], [0], [1], [1, 2, 3], [65535]] @?= ["BYZWAK", "FHVIXO", "WVLLDI", "PYHSSW", "SSGMLZ"],
          testCase "root ADR 0745 I1, I4: CFF2 subsets downgrade to CFF without variation tables and preserve outlines (including 'b')" $ do
            cff2Bytes <- BS.readFile "test/fonts/SourceSerif4Variable-Roman.otf"
            let sampleText = T.pack ([' ' .. '~'] <> "éöüß—\x201C\x201D\x2026")
                hasTable tag font =
                  let n = fromIntegral (BS.index font 4) * 256 + fromIntegral (BS.index font 5) :: Int
                   in tag `elem` [BS.take 4 (BS.drop (12 + 16 * i) font) | i <- [0 .. n - 1]]
                closePt tol (x1, y1) (x2, y2) = abs (x1 - x2) <= tol && abs (y1 - y2) <= tol
                sameSeg tol (OutlineMove p1) (OutlineMove p2) = closePt tol p1 p2
                sameSeg tol (OutlineLine p1) (OutlineLine p2) = closePt tol p1 p2
                sameSeg tol (OutlineQuad c1 p1) (OutlineQuad c2 p2) = closePt tol c1 c2 && closePt tol p1 p2
                sameSeg tol (OutlineCubic a1 b1 p1) (OutlineCubic a2 b2 p2) =
                  closePt tol a1 a2 && closePt tol b1 b2 && closePt tol p1 p2
                sameSeg _ OutlineClose OutlineClose = True
                sameSeg _ _ _ = False
                -- Check that every glyph matches its outline before and after downgrade (tolerance: 1 font unit for interpolated rounding).
                checkInstance label inst maxTol = do
                  orig <- loadFontAt inst cff2Bytes >>= either (assertFailure . show) pure
                  let tol = fromIntegral maxTol / fromIntegral (fontUnitsPerEm orig)
                      pairs = [(ch, g) | ch <- T.unpack sampleText, (g, _, _) <- shapeUnits orig (shapeRequest (T.singleton ch)), g /= 0]
                      gids = 0 : map snd pairs
                  sub <- subsetFont orig gids >>= maybe (assertFailure (label <> ": subset failed")) pure
                  assertBool (label <> ": has CFF ") (hasTable "CFF " sub)
                  forM_ ["CFF2", "fvar", "gvar", "HVAR", "MVAR", "avar"] $ \tag ->
                    assertBool (label <> ": lacks " <> show tag) (not (hasTable tag sub))
                  downgraded <- loadFont sub >>= either (assertFailure . show) pure
                  fontIsCff downgraded @?= True
                  fontIsCff2 downgraded @?= False
                  forM_ pairs $ \(ch, gid) -> case (glyphOutline orig gid, glyphOutline downgraded gid) of
                    (OutlinePath s1, OutlinePath s2) -> do
                      assertEqual (label <> ": segment count for " <> show ch) (length s1) (length s2)
                      let ok =
                            if maxTol == 0
                              then s1 == s2
                              else and (zipWith (sameSeg tol) s1 s2)
                      assertBool (label <> ": outline mismatch for " <> show ch <> " (gid " <> show gid <> ")") ok
                    other -> assertFailure (label <> ": non-path outline for " <> show ch <> ": " <> show other)
            checkInstance "default" defaultInstance (0 :: Int)
            checkInstance "wght=650" (FontInstance Nothing [("wght", 650)]) (1 :: Int)
        ],
      testGroup
        "CIDSystemInfo (golem-pdf ADR 0006)"
        [ testCase "a CID-keyed CFF font has its ROS" $
            fontCidSystemInfo han @?= Just (CidSystemInfo "Adobe" "Identity" 0),
          testCase "a name-keyed CFF font and a TrueType font have none" $ do
            fontCidSystemInfo sans @?= Nothing
            f <- loadFont serif >>= either (assertFailure . show) pure
            fontCidSystemInfo f @?= Nothing,
          testCase "a subset keeps the ROS and the CIDs of the glyphs used" $ do
            let used = [g | (g, _, _) <- shapeUnits han (shapeRequest "「日本語の組版」、ー。")]
            sub <- subsetFont han used >>= maybe (assertFailure "subset failed") pure
            f <- loadFont sub >>= either (assertFailure . show) pure
            fontCidSystemInfo f @?= fontCidSystemInfo han
            map (glyphCid f) used @?= map (glyphCid han) used,
          testCase "I10: the ROS rewritten to Adobe-Japan1-7 is the ROS of the font (docs/adr ADR 0232, root ADR 0495 I3)" $ do
            f <- japan1 han
            fontCidSystemInfo f @?= Just (CidSystemInfo "Adobe" "Japan1" 7)
            n <- numGlyphs f
            (n @?=) =<< numGlyphs han,
          testCase "I10: a subset of the font of Adobe-Japan1-7 keeps its ROS (docs/adr ADR 0232)" $ do
            f <- japan1 han
            let used = [g | (g, _, _) <- shapeUnits f (shapeRequest "「日本語の組版」、ー。")]
            used @?= [g | (g, _, _) <- shapeUnits han (shapeRequest "「日本語の組版」、ー。")]
            sub <- subsetFont f used >>= maybe (assertFailure "subset failed") pure
            s <- loadFont sub >>= either (assertFailure . show) pure
            fontCidSystemInfo s @?= Just (CidSystemInfo "Adobe" "Japan1" 7)
            map (glyphCid s) used @?= map (glyphCid han) used,
          testCase "a glyph id outside a CID-keyed font is its own CID (docs/adr ADR 0034, root ADR 0495 I3)" $ do
            n <- numGlyphs han
            map (glyphCid han) [n, n + 1, n + 1000] @?= [n, n + 1, n + 1000]
            glyphCid han 0 @?= 0,
          testCase "a font that is not CID-keyed gives the glyph id as the CID (root ADR 0495 I3)" $ do
            n <- numGlyphs sans
            map (glyphCid sans) [0, 1, 2, n + 3] @?= [0, 1, 2, n + 3]
        ],
      testGroup
        "explicit glyphs (root ADR 0582)"
        [ testCase "default and alternate format 14 sequences use their mapped glyphs" $ do
            let glyphs t = [g | (g, _, _) <- shapeUnits noto (shapeRequest t)]
            variationGlyph noto '\x3402' '\xE0100' @?= Just (head' (glyphs "\x3402"))
            variationGlyph noto '\x3402' '\xE0101' @?= Just (head' (glyphs "\x3402\xE0101"))
            assertBool "the nondefault sequence selects a distinct glyph" (glyphs "\x3402" /= glyphs "\x3402\xE0101"),
          testCase "absent format 14 sequences do not fall back to nominal mappings" $ do
            variationGlyph noto 'A' '\xE0100' @?= Nothing
            variationGlyph han '日' '\xE0100' @?= Nothing,
          testCase "only mapped CIDs of a CID-keyed font resolve" $ do
            let gid = head' [g | (g, _, _) <- shapeUnits han (shapeRequest "日")]
            glyphForCid han (glyphCid han gid) @?= Just gid
            glyphForCid han 65535 @?= Nothing
            glyphForCid sans 2 @?= Nothing
        ],
      testGroup
        "cached CFF metrics (root ADR 0725)"
        [ testCase "root ADR 0725 I1, I3: out-of-range glyph ids return Nothing and valid CFF/TrueType glyphs match repeated reads" $ do
            nHan <- numGlyphs han
            nSans <- numGlyphs sans
            glyphMetrics han (-1) @?= Nothing
            glyphMetrics han nHan @?= Nothing
            glyphMetrics sans nSans @?= Nothing
            let gids = [g | (g, _, _) <- shapeUnits han (shapeRequest "日本語の組版")]
            map (glyphMetrics han) gids @?= map (glyphMetrics han) gids
        ],
      concurrencyTests race han noto mathFont,
      cmapTests notoPath
    ]
  where
    head' (x : _) = x
    head' [] = -1
