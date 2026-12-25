{- | golem build --force-print (root ADR 0798): which errors are passed, by
'splitForced' on the diagnostics of the product, and what a build and a
preflight do with them. G07107 and G07120 are errors of Golem, which only a
bug lets a manuscript raise, so the builds raise G08134, by a font of 1536
units per em.
-}
module ForcePrintSpec (forcePrintTests) where

import Control.Monad (forM_, unless)
import Data.Aeson (Value (..), eitherDecodeStrict')
import Data.Aeson.KeyMap qualified as KeyMap
import Data.ByteString qualified as BS
import Data.Foldable (toList)
import Data.List (isSuffixOf, sort)
import Data.Map.Strict qualified as Map
import Data.Maybe (isJust, isNothing, mapMaybe)
import Data.Set qualified as Set
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Golem.Driver
import Golem.Layout.Look (LinkDest (..), LinkTarget (..))
import Golem.Pdf (LeafId (..), sha256)
import Golem.Syntax
import Golem.TestSupport.Sfnt (setUnitsPerEm)
import Golem.Typeset.Draw (linkDestinationErrors, orphanErrors)
import Golem.Typeset.ForcePrint (splitForced)
import Numeric (showHex)
import Support
import System.Directory (createDirectory, createDirectoryIfMissing, createDirectoryLink, doesFileExist, listDirectory)
import System.FilePath ((</>))
import System.IO.Temp (withSystemTempDirectory)
import Test.Tasty
import Test.Tasty.HUnit

forcePrintTests :: TestTree
forcePrintTests =
  testGroup
    "golem build --force-print (root ADR 0798)"
    [ testCase "root ADR 0798 I2, I3: with every set of the errors, of the codes named and of the declarations, what is passed is named, listed and allowed, and the rest stops the PDF" $
        forM_ [(ds, chosen, declared) | ds <- subsets [orphan, unreached, inexact, missing], chosen <- subsets forceCodes, declared <- [False, True]] $ \(ds, chosen, declared) -> do
          let (stops, passed) = splitForced declared (Set.fromList chosen) ds
              codes = map forceCodeText chosen
              allowed = [d | d <- ds, codeOf d `elem` codes, codeOf d == "G08134" || not declared]
              label = show (map codeOf ds, codes, declared)
          assertEqual label (map codeOf allowed) (map codeOf passed)
          assertEqual label [codeOf d | d <- ds, d `notElem` allowed] (map codeOf stops)
          assertBool label (all isError stops && not (hasErrors passed))
          assertBool label (all ((`elem` ["G07107", "G07120", "G08134"]) . codeOf) passed),
      testCase "root ADR 0798 I2: G08100 and other values cannot be named" $ do
        map forcedCode ["G07107", "G07120", "G08134"] @?= map Just forceCodes
        map forcedCode ["G08100", "g07120", "all", ""] @?= replicate 4 Nothing,
      testCase "root ADR 0798 I1: G07120 alone, not named, stops the PDF as it was reported" $
        splitForced False Set.empty [unreached] @?= ([unreached], []),
      testCase "root ADR 0798 I2, I4: G07120 alone, named, is passed as one warning" $
        case splitForced False (named ["G07120"]) [unreached] of
          ([], [d]) -> do
            diagSeverity d @?= Warning
            diagMessage d @?= "強制出力: " <> diagMessage unreached <> "。ルビの親文字の中に注を書いた本では、注の印が紙面から欠けるので、入稿せずに注をルビの外へ移してください"
            diagSpan d @?= diagSpan unreached
            isForced d @?= True
          other -> assertFailure (show other),
      testCase "root ADR 0798 I2, I3: G07107 and G07120 with G07120 named leave G07107" $
        fst (splitForced False (named ["G07120"]) [orphan, unreached]) @?= [orphan],
      testCase "root ADR 0798 I3: G07120 and G08100 with G07120 named leave G08100" $
        fst (splitForced False (named ["G07120"]) [unreached, missing]) @?= [missing],
      testCase "root ADR 0798 I2: a book that declares PDF/A or PDF/UA keeps G07107 and G07120, and the message names the way out" $
        forM_ [orphan, unreached] $ \d -> case splitForced True (Set.fromList forceCodes) [d] of
          ([stop], []) -> do
            assertBool (show stop) (diagMessage d `T.isPrefixOf` diagMessage stop && "宣言を外せば" `T.isInfixOf` diagMessage stop)
            isError stop @?= True
            fst (splitForced True Set.empty [d]) @?= [d]
          other -> assertFailure (show other),
      testCase "root ADR 0798 I1, A1: G08134 not named stops the PDF, and prod removes the previous one" $
        inexactBook True $ \dir -> do
          writeTree dir previous
          r <- buildIn dir [] Prod
          map diagSeverity (coded "G08134" r) @?= map (const Error) (coded "G08134" r)
          assertBool "an error" (not (null (coded "G08134" r)) && not (any isForced (brDiagnostics r)))
          brWritten r @?= []
          listDirectory (dir </> "build") >>= (@?= []),
      testCase "root ADR 0798 I2, I4, A1: G08134 named writes the PDF with a record of every error passed" $
        inexactBook True $ \dir -> do
          r <- buildIn dir ["G08134"] Prod
          filter isError (brDiagnostics r) @?= []
          let passed = filter isForced (brDiagnostics r)
          assertBool "passed" (not (null passed) && all (("強制出力: フォントの寸法を" `T.isPrefixOf`) . diagMessage) passed)
          (pdf, record) <- forcedOutput dir
          KeyMap.lookup "version" record @?= Just (Number 1)
          KeyMap.lookup "pdfSha256" record @?= Just (String (hex (sha256 pdf)))
          KeyMap.lookup "codes" record @?= Just (Array (pure (String "G08134")))
          items <- itemsOf record
          length items @?= length passed
          [(KeyMap.lookup "code" i, KeyMap.lookup "message" i) | i <- items] @?= [(Just (String "G08134"), Just (String (diagMessage d))) | d <- passed]
          assertBool (show items) (all (\i -> KeyMap.lookup "file" i == Just (String "a.gm") && KeyMap.lookup "line" i == Just (Number 1)) items)
          text <- TE.decodeUtf8 <$> BS.readFile (dir </> "build/pdf-forced/forced-print.json")
          assertBool "no absolute path" (not (T.pack dir `T.isInfixOf` text)),
      testCase "root ADR 0798 I4, I5: without an error, the PDF is that of the build without the option, and the record is empty" $
        plainBook $ \dir -> do
          _ <- buildIn dir [] Prod
          r <- buildIn dir ["G07120"] Prod
          filter isForced (brDiagnostics r) @?= []
          [name] <- filter (".pdf" `isSuffixOf`) <$> listDirectory (dir </> "build/pdf")
          usual <- BS.readFile (dir </> "build/pdf" </> name)
          forced <- BS.readFile (dir </> "build/pdf-forced" </> name)
          assertBool "the same bytes" (usual == forced)
          (_, record) <- forcedOutput dir
          itemsOf record >>= (@?= []),
      testCase "root ADR 0798 I3, I6: another error leaves no PDF, not even that of an earlier forced build, and build/pdf as it was" $
        inexactBook True $ \dir -> do
          writeTree dir previous
          _ <- buildIn dir ["G08134"] Prod
          _ <- forcedOutput dir
          BS.writeFile (dir </> "a.gm") (TE.encodeUtf8 "本文\xE000 AAA の文字。\n")
          r <- buildIn dir ["G08134"] Prod
          map diagSeverity (coded "G08100" r) @?= [Error]
          assertBool "G08134 is reported" (any isForced (brDiagnostics r))
          brWritten r @?= []
          listDirectory (dir </> "build") >>= (@?= ["pdf"])
          readTree dir previous >>= (@?= previous),
      testCase "root ADR 0798 I3, I6: an error before the pages leaves no earlier forced PDF, and build/pdf as it was" $
        inexactBook True $ \dir -> do
          writeTree dir previous
          _ <- buildIn dir ["G08134"] Dev
          _ <- forcedOutput dir
          BS.writeFile (dir </> "a.gm") "@no-such-command\n"
          r <- buildIn dir ["G08134"] Dev
          assertBool "an error" (hasErrors (brDiagnostics r))
          listDirectory (dir </> "build") >>= (@?= ["pdf"])
          readTree dir previous >>= (@?= previous),
      testCase "root ADR 0798 I6: a forced build that writes its PDF leaves build/pdf as it was" $
        inexactBook True $ \dir -> do
          writeTree dir previous
          _ <- buildIn dir ["G08134"] Prod
          _ <- forcedOutput dir
          readTree dir previous >>= (@?= previous)
          listDirectory (dir </> "build") >>= (@?= ["pdf", "pdf-forced"]) . sort,
      testCase "root ADR 0798 I6: build/pdf-forced that is a symbolic link is refused, and what it points to is kept" $
        inexactBook True $ \dir -> do
          createDirectoryIfMissing True (dir </> "build")
          createDirectory (dir </> "elsewhere")
          BS.writeFile (dir </> "elsewhere/kept") "kept"
          createDirectoryLink (dir </> "elsewhere") (dir </> "build/pdf-forced")
          r <- buildIn dir ["G08134"] Dev
          length (coded "G08013" r) @?= 1
          listDirectory (dir </> "elsewhere") >>= (@?= ["kept"]),
      testCase "root ADR 0798 I3: a book whose fonts ktav checks gets no forced PDF, which nothing checks" $
        inexactBook True $ \dir -> do
          manifest <- BS.readFile (dir </> "manifest.toml")
          BS.writeFile (dir </> "manifest.toml") (manifest <> "\n[font-licenses]\ncheck = \"ktav\"\n")
          r <- buildIn dir ["G08134"] Prod
          map diagSeverity (coded "G08126" r) @?= [Error]
          doesFileExist (dir </> "build/pdf-forced/forced-print.json") >>= (@?= False),
      testCase "root ADR 0798 A3: the contents of the pages passed are those of the PDF without the output intent" $ do
        forced <- inexactBook True $ \dir -> buildIn dir ["G08134"] Prod >> fst <$> forcedOutput dir
        plain <- inexactBook False $ \dir -> do
          r <- buildIn dir [] Prod
          filter isError (brDiagnostics r) @?= []
          [path] <- pure (filter (".pdf" `isSuffixOf`) (brWritten r))
          BS.readFile path
        contents <- pageContents forced
        assertBool "contents" (not (null contents))
        pageContents plain >>= (@?= contents),
      testCase "root ADR 0798: golem preflight checks the PDF whose error is passed, and has none otherwise" $
        inexactBook True $ \dir -> do
          let run codes = preflight (defaultPreflightOptions dir) {poForcePrint = named codes}
          stopped <- run []
          assertBool "no PDF" (isNothing (prPdf stopped))
          assertBool "an error" (any (\d -> codeOf d == "G08134" && isError d) (prDiagnostics stopped))
          passed <- run ["G08134"]
          assertBool "a PDF" (isJust (prPdf passed))
          prSkipped passed @?= []
          [diagSeverity d | d <- prDiagnostics passed, codeOf d == "G08134"] @?= [Warning | d <- prDiagnostics stopped, codeOf d == "G08134"]
          doesFileExist (dir </> "build/pdf-forced/forced-print.json") >>= (@?= False)
    ]
  where
    at = mkSpan (FileId 0) 0 0
    orphan = onlyOne (orphanErrors at Map.empty [LeafId [0]])
    unreached = onlyOne (linkDestinationErrors [(LinkTo (DestLabel "gone"), at)] [] (Map.empty :: Map.Map LinkDest ()))
    inexact = diagnostic "G08134" Error at "m"
    missing = diagnostic "G08100" Error at "m"
    onlyOne = \case
      [d] -> d
      ds -> error (show ds)
    codeOf d = let DiagnosticCode c = diagCode d in c
    coded c r = [d | d <- brDiagnostics r, codeOf d == c]
    named codes = Set.fromList (mapMaybe forcedCode codes)
    subsets = foldr (\x xs -> xs <> map (x :) xs) [[]]
    buildIn dir codes profile = build (defaultOptions dir) {optTargets = Just [TargetPdf], optProfile = profile, optForcePrint = named codes}

    -- the folder of an earlier build, with a file that a build without the option removes
    previous = [("build/pdf/book.pdf", "previous"), ("build/pdf/pages.json", "{}"), ("build/pdf/.DS_Store", "finder")]
    writeTree dir files = createDirectoryIfMissing True (dir </> "build/pdf") >> writeFiles dir files
    readTree dir = mapM (\(p, _) -> (p,) <$> BS.readFile (dir </> p))

    -- the Latin font has 1536 units per em, which do not divide 1000 times its widths
    inexactBook intent k = do
      sans <- setUnitsPerEm 1536 <$> BS.readFile "../golem-font/test/fonts/SourceSansPro-Regular.otf"
      book intent sans k
    plainBook k = realLatinFonts >>= \(sans, _) -> book True sans k
    book intent sans k = withSystemTempDirectory "golem-force" $ \dir -> do
      noto <- notoBytes
      profile <- BS.readFile "../../scripts/ci/testdata/conformance/golem-test-cmyk.icc"
      writeFiles
        dir
        [ ("manifest.toml", miniManifest),
          ("style.toml", horizontalStyle <> "\n[fonts.body]\nja = 'fonts/body.otf'\nlatin = 'fonts/latin.otf'\n" <> (if intent then "\n[color]\nintent = \"x.icc\"\n" else "")),
          ("a.gm", TE.encodeUtf8 "本文AAAの文字。\n"),
          ("x.icc", profile),
          ("fonts/body.otf", noto),
          ("fonts/latin.otf", sans)
        ]
      k dir

    -- the one PDF of build/pdf-forced and the record next to it
    forcedOutput dir = do
      names <- listDirectory (dir </> "build/pdf-forced")
      unless ("forced-print.json" `elem` names) (assertFailure (show names))
      case filter (".pdf" `isSuffixOf`) names of
        [name] -> do
          pdf <- BS.readFile (dir </> "build/pdf-forced" </> name)
          record <- BS.readFile (dir </> "build/pdf-forced/forced-print.json")
          case eitherDecodeStrict' record of
            Right (Object o) -> pure (pdf, o)
            other -> assertFailure (show other)
        _ -> assertFailure (show names)
    itemsOf record = case KeyMap.lookup "diagnostics" record of
      Just (Array items) -> mapM (\case Object o -> pure o; v -> assertFailure (show v)) (toList items)
      other -> assertFailure (show other)
    hex = T.concat . map (\b -> T.justifyRight 2 '0' (T.pack (showHex b ""))) . BS.unpack
