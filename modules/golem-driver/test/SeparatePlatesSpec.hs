{- | The plates of finishing in PDFs of their own (root ADR 0840), as a build
writes them. What each PDF paints point by point is tested in golem-pdf.
-}
module SeparatePlatesSpec (separatePlatesTests, Parted (..), Setting (..), buildAt, codes, hex, manifestOf, parted, pdfsOf) where

import Codec.Picture qualified as Image
import Control.Exception (SomeException, try)
import Control.Monad (forM, forM_)
import Data.Aeson (Value (..), eitherDecodeStrict', object, toJSON, (.=))
import Data.Aeson.KeyMap qualified as KeyMap
import Data.ByteString qualified as BS
import Data.ByteString.Char8 qualified as BC
import Data.ByteString.Lazy qualified as BL
import Data.Char (isHexDigit)
import Data.List (isSuffixOf, sort)
import Data.Map.Strict qualified as Map
import Data.Set qualified as Set
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Golem.Driver
import Golem.Pdf (Paint (..), PaintSpace (..), sha256)
import Golem.Pdf.X4.Ledger (embeddedLedger)
import Golem.Pdf.X4.Validate (Callers (..), Outcome (..), RuleResult (..), Validation (..), validate)
import Golem.Preflight.View (View (..))
import Golem.Syntax
import Numeric (showHex)
import Support
import System.Directory (createDirectoryIfMissing, doesDirectoryExist, listDirectory)
import System.FilePath (takeDirectory, (</>))
import System.IO.Temp (withSystemTempDirectory)
import Test.Tasty
import Test.Tasty.HUnit

-- | A plate with its role.
plate :: (T.Text, T.Text) -> T.Text
plate (name, role) = "\n[[plate]]\nname = \"" <> name <> "\"\nrole = \"" <> role <> "\"\ncmyk = [0, 20000, 50000, 10000]\n" <> (if role == "height" then "maxUm = 100\n" else "")

-- | A swatch of plates with its overprint.
swatch :: T.Text -> T.Text -> Bool -> T.Text
swatch name plates overprint = "\n[color.swatches." <> name <> "]\nplates = { " <> plates <> " }\n" <> "overprint-fill = " <> state <> "\noverprint-stroke = " <> state <> "\n"
  where
    state = if overprint then "true" else "false"

declared :: [(T.Text, T.Text)]
declared = [("Foil 金", "foil"), ("A varnish", "varnish"), ("P red", "spot"), ("White", "white")]

styleOf :: [(T.Text, T.Text)] -> BS.ByteString
styleOf plates =
  (horizontalStyle <>) . TE.encodeUtf8 . T.concat $
    [ s
    | ("Foil 金", _) <- plates,
      s <-
        [ swatch "gold" "\"Foil 金\" = 65535" True,
          swatch "nearly" "\"Foil 金\" = 65534" True,
          swatch "knock" "\"Foil 金\" = 65535" False,
          swatch "knock-none" "\"Foil 金\" = 0" False,
          swatch "none" "\"Foil 金\" = 0" True
        ]
    ]
      <> [swatch "both" "\"Foil 金\" = 65535, \"P red\" = 30000" True | all (`elem` map fst plates) ["Foil 金", "P red"]]
      <> [swatch "uv" "\"A varnish\" = 65535" True | ("A varnish", _) <- plates]
      <> [swatch "red" "\"P red\" = 65535" False | ("P red", _) <- plates]
      <> [swatch "bump" "Bump = 65535" True | ("Bump", _) <- plates]
      <> map plate plates

data Setting = InPdf | Separate | SeparateAny

manifestOf :: Setting -> BS.ByteString
manifestOf = \case
  InPdf -> miniManifest
  Separate -> keys "finishing-plates = \"separate\"\n"
  SeparateAny -> keys "finishing-plates = \"separate\"\nfinishing-plate-tints = \"any\"\n"
  where
    keys added = replaceIn "[targets.pdf]\n" ("[targets.pdf]\n" <> added) miniManifest

data Parted = Parted {bFiles :: Map.Map FilePath BS.ByteString, bDiagnostics :: [Diagnostic]}

-- | The files of build/pdf of a project, over those of an earlier build.
parted :: BS.ByteString -> BS.ByteString -> T.Text -> IO Parted
parted manifest style source = withSystemTempDirectory "golem-separate" $ \tmp -> do
  writeProject tmp manifest style source []
  earlier tmp "pdf"
  buildAt tmp

earlier :: FilePath -> FilePath -> IO ()
earlier tmp folder = do
  createDirectoryIfMissing True (tmp </> "build" </> folder)
  forM_ ["book.pdf", "book.01-foil.pdf", "finishing-plates.json"] $ \name -> BS.writeFile (tmp </> "build" </> folder </> name) "earlier"

buildAt :: FilePath -> IO Parted
buildAt tmp = do
  r <- build (defaultOptions tmp) {optTargets = Just [TargetPdf], optFonts = fakeProvider}
  there <- doesDirectoryExist (tmp </> "build/pdf")
  files <- if there then buildFiles (tmp </> "build/pdf") else pure Map.empty
  -- what the build says it wrote is what is there
  assertEqual (show (filter isError (brDiagnostics r))) (Set.fromList (map (last . T.splitOn "/" . T.pack) (brWritten r))) (Set.fromList (map T.pack (Map.keys files)))
  pure (Parted files (brDiagnostics r))

codes :: Parted -> [T.Text]
codes b = [c | d <- bDiagnostics b, isError d, let DiagnosticCode c = diagCode d]

hex :: BS.ByteString -> T.Text
hex = T.concat . map (\b -> T.justifyRight 2 '0' (T.pack (showHex b ""))) . BS.unpack . sha256

-- | The one PDF for print, and the plates by the names of their files without that of the book.
pdfsOf :: Parted -> IO (BS.ByteString, Map.Map String BS.ByteString)
pdfsOf b = do
  let pdfs = Map.filterWithKey (\k _ -> ".pdf" `isSuffixOf` k) (bFiles b)
      (book, print') = Map.foldrWithKey (\k v (k', v') -> if null k' || length k < length k' then (k, v) else (k', v')) ("", "") pdfs
      stem = take (length book - 4) book
  pure (print', Map.fromList [(drop (length stem) k, v) | (k, v) <- Map.toList pdfs, k /= book])

entries :: Parted -> IO [Value]
entries b = case eitherDecodeStrict' <$> Map.lookup "finishing-plates.json" (bFiles b) of
  Just (Right (Object o)) | Just (Array xs) <- KeyMap.lookup "plates" o -> pure (foldr (:) [] xs)
  other -> assertFailure (show other)

separatePlatesTests :: TestTree
separatePlatesTests =
  testGroup
    "finishing-plates = \"separate\" (root ADR 0840)"
    [ testCase "root ADR 0840 I1: a book without a plate of finishing is written as before" $
        forM_ [[], [("P red", "spot"), ("White", "white")]] $ \plates -> do
          let source = if null plates then "本文\n" else "[color red: 赤]と本文\n"
          apart <- parted (manifestOf Separate) (styleOf plates) source
          whole <- parted (manifestOf InPdf) (styleOf plates) source
          codes apart @?= []
          Map.keys (bFiles apart) @?= Map.keys (bFiles whole)
          sameButInstance (bFiles apart) (bFiles whole)
          assertBool "no record" (Map.notMember "finishing-plates.json" (bFiles apart)),
      -- the digests are of the files Golem wrote before finishing-plates was a key (v0.1.0-rc4), with the glyphs in the runs of root ADR 0868
      testCase "root ADR 0840 I1: in-pdf writes the same files" $ do
        project <- buildFiles "test/fixtures/finishing-in-pdf"
        fonts <- forM [("fonts/latin.otf", "SourceSansPro-Regular.otf"), ("fonts/ja.otf", "SourceHanSans-Regular_subset.otf")] $ \(to, from) -> (to,) <$> BS.readFile ("../golem-font/test/fonts/" <> from)
        let filesOf key = withSystemTempDirectory "golem-separate" $ \tmp -> do
              forM_ (Map.toList (Map.adjust (<> key) "manifest.toml" project) <> fonts) $ \(name, bytes) -> do
                createDirectoryIfMissing True (takeDirectory (tmp </> name))
                BS.writeFile (tmp </> name) bytes
              r <- build (defaultOptions tmp) {optTargets = Just [TargetPdf]}
              filter isError (brDiagnostics r) @?= []
              buildFiles (tmp </> "build/pdf")
        omitted <- filesOf ""
        Map.map hex omitted
          @?= Map.fromList
            [ ("novel.pdf", "936584b0c8b49069e82048f2e9722b75ae34c0181d1e73c203b31678e0915334"),
              ("pages.json", "d10b7ea3e0731319d0e35978b62ac4c1d418e928bc1e8bc8fb7534ceb292fe4f"),
              ("plates.json", "2cd7f6c3910e06e3b9096661da9bc53d98040ad29550db05488c15645b80c060")
            ]
        written <- filesOf "finishing-plates = \"in-pdf\"\n"
        Map.keys written @?= Map.keys omitted
        sameButInstance written omitted,
      testCase "root ADR 0840 I2, I5, I7: the foil of the second page alone is a PDF of one page, with its record" $ do
        b <- parted (manifestOf Separate) (styleOf declared) "本文\n\n@page-break\n\n箔の[color gold: 文字]と[color red: 赤]\n"
        codes b @?= []
        (print', plates) <- pdfsOf b
        Map.keys plates @?= [".01-foil.pdf"]
        foil <- maybe (assertFailure "no foil") pure (Map.lookup ".01-foil.pdf" plates)
        pagesOf foil @?= 1
        pagesOf print' @?= 2
        let names = [T.pack k | k <- Map.keys (bFiles b), ".01-foil.pdf" `isSuffixOf` k]
        found <- entries b
        found
          @?= [ object ["name" .= ("A varnish" :: T.Text), "role" .= ("varnish" :: T.Text), "material" .= Null, "file" .= Null, "sha256" .= Null, "pages" .= ([] :: [Int])],
                object ["name" .= ("Foil 金" :: T.Text), "role" .= ("foil" :: T.Text), "material" .= Null, "file" .= toJSON (T.concat (take 1 names)), "sha256" .= hex foil, "pages" .= [2 :: Int]]
              ]
        record <- maybe (assertFailure "no record") pure (Map.lookup "finishing-plates.json" (bFiles b))
        ("{\"version\":1,\"printPdfSha256\":\"" <> TE.encodeUtf8 (hex print') <> "\",\"plates\":[{\"name\":\"A varnish\",\"role\":\"varnish\",\"material\":null,\"file\":null,\"sha256\":null,\"pages\":[]},{\"name\":") `BS.isPrefixOf` record @? BC.unpack record
        kept <- maybe (assertFailure "no plates.json") pure (Map.lookup "plates.json" (bFiles b))
        TE.encodeUtf8 (hex print') `BS.isInfixOf` kept @? "the digest of the PDF for print"
        [n | n <- ["Foil 金", "A varnish", "P red", "White"], TE.encodeUtf8 n `BS.isInfixOf` kept] @?= ["P red", "White"]
        -- G08162 names the plates nothing paints
        [diagMessage d | d <- diagnosticsOf "G08162" (bDiagnostics b)] @?= ["どのページも塗らない版があります: " <> n | n <- ["A varnish", "White"]],
      testCase "root ADR 0840 I2: the numbers are those of the declarations, and no plates.json is left without a plate" $ do
        let onlyFinishing = [("Foil 金", "foil"), ("A varnish", "varnish")]
        b <- parted (manifestOf Separate) (styleOf onlyFinishing) "ニスの[color uv: 文字]\n"
        (_, plates) <- pdfsOf b
        Map.keys plates @?= [".02-varnish.pdf"]
        Map.member "plates.json" (bFiles b) @?= False
        both <- parted (manifestOf Separate) (styleOf (reverse onlyFinishing)) "ニスの[color uv: 文字]と箔の[color gold: 文字]\n"
        pdfsOf both >>= (@?= [".01-varnish.pdf", ".02-foil.pdf"]) . Map.keys . snd,
      testCase "root ADR 0840 I2, I3, I6: what cannot be parted writes nothing, and takes the earlier build away"
        $ forM_
          [ (Separate, "[color knock: 抜き]", "下の印刷を抜く"),
            (SeparateAny, "[color knock: 抜き]", "下の印刷を抜く"),
            (Separate, "[color knock-none: 抜き]", "下の印刷を抜く"),
            (Separate, "[color nearly: 濃度]", "濃度が 0 でも 65535 でもない"),
            (Separate, "[color bump: 高さ]", "高さの版は")
          ]
        $ \(setting, source, reason) -> do
          b <- parted (manifestOf setting) (styleOf (declared <> [("Bump", "height")])) (source <> "\n")
          codes b @?= ["G08163"]
          assertBool (show (bDiagnostics b)) (all ((reason `T.isInfixOf`) . diagMessage) (diagnosticsOf "G08163" (bDiagnostics b)))
          Map.keys (bFiles b) @?= [],
      testCase "root ADR 0840 I2, I4: what can be parted" $
        forM_ [(SeparateAny, "[color nearly: 濃度]"), (Separate, "[color both: 混ぜ]"), (Separate, "[color gold: 箔][color none: 消す]")] $ \(setting, source) -> do
          b <- parted (manifestOf setting) (styleOf declared) (source <> "\n")
          codes b @?= []
          (print', plates) <- pdfsOf b
          Map.keys plates @?= [".01-foil.pdf"]
          assertBool "no name of the plate" (not ("/Foil#20" `BS.isInfixOf` print')),
      testCase "root ADR 0840 I1: finishing-plate-tints with the plates in the PDF is an error of the settings" $
        forM_ ["finishing-plate-tints = \"any\"\n", "finishing-plates = \"in-pdf\"\nfinishing-plate-tints = \"solid\"\n"] $ \keys -> withSystemTempDirectory "golem-separate" $ \tmp -> do
          writeProject tmp (replaceIn "[targets.pdf]\n" ("[targets.pdf]\n" <> keys) miniManifest) (styleOf declared) "[color gold: 箔]\n" []
          b <- buildAt tmp
          codes b @?= ["G03344"]
          Map.keys (bFiles b) @?= [],
      testCase "root ADR 0840 I7: the set is published whole" $
        forM_ ["pdf", "pdf-forced"] $ \folder -> forM_ [Nothing, Just 0, Just 1, Just 2, Just 3] $ \failing -> withSystemTempDirectory "golem-separate" $ \tmp -> do
          earlier tmp folder
          let dir = tmp </> "build" </> folder
              files = [("book.pdf", "print"), ("book.01-foil.pdf", "foil"), ("book.02-varnish.pdf", "uv"), ("finishing-plates.json", "{}")]
              broken = [(name, if Just n == failing then error "a file that cannot be made" else bytes) | (n, (name, bytes)) <- zip [0 :: Int ..] files]
          r <- tryAll (publishPlateSet dir (pure broken))
          left <- doesDirectoryExist dir
          case failing of
            Nothing -> do
              r @?= Right [dir </> name | (name, _) <- files]
              buildFiles dir >>= (@?= Map.fromList files)
            Just _ -> (either (const True) (const False) r, left) @?= (True, False)
          listDirectory (tmp </> "build") >>= (@?= [folder | left])
          -- a set that cannot be made leaves none either
          earlier tmp folder
          made <- tryAll (publishPlateSet dir (ioError (userError "no set")))
          either (const True) (const False) made @? "fails"
          doesDirectoryExist dir >>= (@?= False),
      testCase "root ADR 0840 I2, I3, I6: the figures of one colour are put again on the plates left and on the black" $ do
        let gray = "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"100\" height=\"50\"><rect width=\"30\" height=\"50\" fill=\"#000000\"/><rect x=\"30\" width=\"30\" height=\"50\" fill=\"#808080\"/><rect x=\"60\" width=\"30\" height=\"50\" fill=\"#ffffff\"/></svg>"
            png = BL.toStrict (Image.encodePng (Image.generateImage (\x _ -> fromIntegral (x * 85) :: Image.Pixel8) 4 1))
            viewOf setting color name bytes = withSystemTempDirectory "golem-separate" $ \tmp -> do
              writeProject tmp (manifestOf setting) (styleOf declared <> "\n[figures]\ncolor = \"" <> color <> "\"\n") ("# 章\n\n@figure images/" <> name <> " alt=\"t\"\n") [("images/" <> T.unpack name, bytes)]
              p <- preflight (defaultPreflightOptions tmp) {poFonts = fakeProvider}
              pure ([diagMessage d | d <- diagnosticsOf "G08163" (prDiagnostics p)], maybe [] vwPaints (prView p))
            tints space at paints' = [paComponents p !! at | p <- paints', paSpace p == space, not (null (paComponents p))]
        forM_ [("gold", PsSeparation "Foil 金", 0), ("both", PsDeviceN ["Foil 金", "P red"], 0)] $ \(color, space, at) -> do
          (_, whole) <- viewOf InPdf color "a.svg" gray
          (faults, apart) <- viewOf SeparateAny color "a.svg" gray
          faults @?= []
          assertBool (show whole) (length (tints space at whole) >= 3)
          -- the last paints of DeviceCMYK are those of the plate
          let black = [paComponents p | p <- apart, paSpace p == PsDeviceCmyk, take 3 (paComponents p) == ["0", "0", "0"]]
          [last cs | cs <- drop (length black - length (tints space at whole)) black] @?= tints space at whole
          assertBool "no plate of finishing" (all ((\sp -> sp `notElem` [PsSeparation "Foil 金", PsDeviceN ["Foil 金", "P red"]]) . paSpace) apart)
          tints (PsSeparation "P red") 0 apart @?= (if color == "both" then tints space 1 whole else [])
        viewOf SeparateAny "gold" "a.png" png >>= (@?= []) . fst
        (faults, _) <- viewOf SeparateAny "both" "a.png" png
        assertBool (show faults) (any ("ほかの色材" `T.isInfixOf`) faults),
      testCase "root ADR 0840, root ADR 0843: the kept copy of a book named die or insert-1 is its body, not a plate" $
        forM_ ["die", "insert-1"] $ \name -> withSystemTempDirectory "golem-separate" $ \tmp -> do
          writeProject tmp (replaceIn "urn:uuid:11111111-2222-4333-8444-555555555555" name (manifestOf Separate)) (styleOf [("Foil 金", "foil")]) "AAA[color gold: BBB]\n" []
          r <- build (defaultOptions tmp) {optTargets = Just [TargetPdf], optFonts = fakeProvider, optKeptPdfs = KeepPdfs}
          filter isError (brDiagnostics r) @?= []
          record <- eitherDecodeStrict' <$> BS.readFile (tmp </> ".golem/kept-pdf/pdf/0001-dev/kept.json")
          case record of
            Right (Object o) | Just (Object pdf) <- KeyMap.lookup "pdf" o -> KeyMap.lookup "file" pdf @?= Just (String (name <> ".pdf"))
            other -> assertFailure (show other),
      testCase "root ADR 0840 A2, I4: every PDF is a PDF/X-4, and preflight takes the plates for no spot color" $ do
        (sans, _) <- realLatinFonts
        noto <- notoBytes
        profile <- BS.readFile "../../scripts/ci/testdata/conformance/golem-test-cmyk.icc"
        withSystemTempDirectory "golem-separate" $ \tmp -> do
          let style = replaceIn "size = \"A5\"\n" "size = \"A5\"\nbleed = \"3mm\"\n" (styleOf [("Foil 金", "foil"), ("A varnish", "varnish"), ("P red", "spot")]) <> "\n[fonts.body]\nja = 'fonts/body.otf'\nlatin = 'fonts/latin.otf'\n\n[color]\nintent = \"x.icc\"\n"
              files = [("x.icc", profile), ("fonts/body.otf", noto), ("fonts/latin.otf", sans)]
              source = "AAA[color gold: BBB]と[color uv: CCC]\n\n@page-break\n\n[color both: DDD]と[color red: EEE]\n"
          createDirectoryIfMissing True (tmp </> "fonts")
          BS.writeFile (tmp </> "manifest.toml") (manifestOf Separate)
          BS.writeFile (tmp </> "style.toml") style
          BS.writeFile (tmp </> "a.gm") (TE.encodeUtf8 source)
          forM_ files $ \(name, bytes) -> BS.writeFile (tmp </> name) bytes
          r <- build (defaultOptions tmp) {optTargets = Just [TargetPdf], optMarks = JapaneseMarks, optKeptPdfs = KeepPdfs}
          filter isError (brDiagnostics r) @?= []
          names <- filter (".pdf" `isSuffixOf`) . sort <$> listDirectory (tmp </> "build/pdf")
          length names @?= 3
          -- the kept PDF is that of the book, with its plates (root ADR 0800)
          let kept = tmp </> ".golem/kept-pdf/pdf/0001-dev"
          listed <- listDirectory kept
          assertBool (show listed) (all (`elem` listed) names)
          record <- eitherDecodeStrict' <$> BS.readFile (kept </> "kept.json")
          case record of
            Right (Object o) | Just (Object pdf) <- KeyMap.lookup "pdf" o -> KeyMap.lookup "file" pdf @?= Just (String (T.pack (snd (minimum [(length n, n) | n <- names]))))
            other -> assertFailure (show other)
          broken <- forM names $ \name -> do
            ledger <- either (assertFailure . T.unpack) pure embeddedLedger
            v <- validate ledger (Callers [] [] []) <$> BS.readFile (tmp </> "build/pdf" </> name)
            pure [(name, x) | x <- validationRules v, resultOutcome x == Violates]
          concat broken @?= []
          BS.writeFile (tmp </> "preflight.toml") "[spot-colors]\nseverity = \"error\"\nallowed = [{ name = \"P red\", role = \"spot\" }]\n"
          p <- preflight (defaultPreflightOptions tmp)
          [diagMessage d | c <- ["G09014", "G09020", "G09021"], d <- diagnosticsOf c (prDiagnostics p)] @?= []
          assertEqual (show (filter isError (prDiagnostics p))) (Just ["P red"]) (fmap vwSpotColorants (prView p))
    ]
  where
    pagesOf pdf = length (filter (BS.isPrefixOf "/Page ") (pieces "/Type " pdf)) + length (filter (BS.isPrefixOf "/Page\n") (pieces "/Type " pdf))
    pieces at bytes = case BS.breakSubstring at bytes of
      (_, rest) | BS.null rest -> []
      (_, rest) -> let next = BS.drop (BS.length at) rest in next : pieces at next
    -- the instance ID of a PDF is of every input, so a key written in the manifest changes its digits
    sameButInstance as bs = forM_ [(a, b) | (name, a) <- Map.toList as, ".pdf" `isSuffixOf` name, Just b <- [Map.lookup name bs]] $ \(a, b) -> do
      BS.length a @?= BS.length b
      let digits = [pair | pair@(x, y) <- BC.zip a b, x /= y]
      assertBool (show digits) (length digits <= 64 && all (\(x, y) -> isHexDigit x && isHexDigit y) digits)
    tryAll action = either (\e -> Left (show (e :: SomeException))) Right <$> try action
