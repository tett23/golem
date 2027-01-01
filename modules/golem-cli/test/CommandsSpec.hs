{- | golem new, inspect, fmt, plugin lock and fetch, and preflight, run as
a process in a temporary directory (golem-cli ADR 0001, ADR 0003, ADR
0006, golem-fmt ADR 0001, golem-plugin ADR 0002). Nothing connects to the
network: golem new runs with --no-fonts, and the plugin commands use URLs
that are rejected or artifacts that are already in the cache.
-}
module CommandsSpec
  ( commandsTests,
    -- the book checked by a fake ktav, for FontBomSpec
    ApprovalReply (..),
    approvedExchange,
    checkedFixture,
    filesUnder,
    fontHash,
    fontPath,
    golemAt,
    treeOf,
    writeUtf8,
    appendUtf8,
  )
where

import Control.Concurrent (forkIO)
import Control.Concurrent.MVar (newEmptyMVar, putMVar, takeMVar)
import Control.Exception (evaluate, finally)
import Control.Monad (forM_, unless, when)
import Data.Aeson qualified as J
import Data.Aeson.Types (Parser, parseEither)
import Data.ByteString qualified as BS
import Data.ByteString.Char8 qualified as B8
import Data.ByteString.Lazy qualified as BL
import Data.Char (isDigit)
import Data.List (isInfixOf, isPrefixOf, isSuffixOf, nub, sort, stripPrefix)
import Data.Map.Strict qualified as Map
import Data.Maybe (isJust, isNothing)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Golem.Assemble (Book (..), LabelTarget (..))
import Golem.Cli.BuildCommand (BuildMode (..), buildOptions, jsonResult)
import Golem.Doc.Cbor (encodeDocument)
import Golem.Doc.IR (Block (..), BlockBody (..), Document (..), Figure (..), InlineF (..))
import Golem.Driver (CropMarks (NoMarks), Evaluated (..), Target (TargetHtml), build, evaluateProject)
import Golem.Eval.File.Context (EvalResult (..))
import Golem.Project (Project (..), ProjectFailure (..), SourceFile (..))
import Golem.Svg (readSvg)
import Golem.Svg qualified as Svg
import Golem.Syntax (Diagnostic (..), FileId (..), Profile (..))
import Golem.Syntax.ShowTree (showTree)
import Golem.TestSupport.Heading (headingLimitSource)
import Golem.TestSupport.Manifest (TestManifest (..), manifestToml, testManifest)
import System.Directory (canonicalizePath, createDirectoryIfMissing, doesDirectoryExist, doesFileExist, getPermissions, listDirectory, removeDirectoryRecursive, removeFile, setOwnerExecutable, setPermissions)
import System.Environment (getEnvironment)
import System.Exit (ExitCode (..))
import System.FilePath (takeDirectory, (</>))
import System.IO (hClose, hGetContents, hIsEOF, hSetBinaryMode)
import System.IO.Temp (withSystemTempDirectory)
import System.Info (os)
import System.Process (CreateProcess (..), StdStream (..), createProcess, proc, readCreateProcessWithExitCode, waitForProcess, withCreateProcess)
import Test.Tasty
import Test.Tasty.HUnit

commandsTests :: TestTree
commandsTests =
  testGroup
    "commands on a project"
    [statsTests, aozoraTests, replTests, newTests, templateBuildTests, tablePathTests, headingLimitTests, inspectTests, fmtTests, pluginTests, preflightTests, standaloneSvgTests, projectFigureSvgTests, fontApprovalTests, ktavFontTests, ktavPublicationTests, namedPlanTests, checkedGalleyTests]

data ApprovalReply = Approve | Reject | WrongPlan | Malformed | EndOfInput
  deriving stock (Eq)

fontApprovalTests :: TestTree
fontApprovalTests =
  testGroup
    "font approval"
    [ approvalCase "root ADR 0591 I1, I2, I3, I4, A1, root ADR 0592 I4: PDF, HTML and EPUB wait for external approval" Approve Nothing,
      approvalCase "root ADR 0591 I2, I4, A2: rejection leaves output untouched" Reject Nothing,
      approvalCase "root ADR 0591 I2: approval for another plan leaves output untouched" WrongPlan Nothing,
      approvalCase "root ADR 0591 I2: malformed approval leaves output untouched" Malformed Nothing,
      approvalCase "root ADR 0591 I2: end of input leaves output untouched" EndOfInput Nothing,
      approvalCase "root ADR 0591 I3, I4, A2: replacing a font while waiting stops output" Approve (Just fontFile),
      approvalCase "root ADR 0591 I3, I4: replacing a license while waiting stops output" Approve (Just licenseFile)
    ]
  where
    fontFile = "fonts/SourceSerif4-Regular.otf"
    licenseFile = "fonts/LICENSE-SourceSerif4.md"
    approvalCase name reply replacement = testCase name $
      withSystemTempDirectory "golem-font-approval" $ \root -> do
        let stage = root </> "staging"
        (code, _, errs) <- golemAt root ["new", "book", "--language", "en", "--no-fonts"]
        assertEqual errs ExitSuccess code
        let project = root </> "book"
            projectFont = project </> fontFile
            priorPdf = project </> "build/pdf/previous.pdf"
        input <- BS.readFile "../golem-font/test/fonts/SourceSansPro-Regular.otf"
        createDirectoryIfMissing True (takeDirectory projectFont)
        createDirectoryIfMissing True (takeDirectory priorPdf)
        createDirectoryIfMissing True stage
        BS.writeFile projectFont input
        writeUtf8 (project </> licenseFile) "Fixture license\n"
        writeUtf8 priorPdf "previous"
        writeUtf8 (project </> "manifest.toml") $
          T.unpack (manifestToml testManifest {tmChapters = ["chapters/01.gm"], tmLanguage = "en", tmTargets = []}) <> "\n[targets.pdf]\n\n[targets.html]\nfonts = \"embed\"\n\n[targets.epub]\nfonts = \"embed\"\n"
        -- External approval owns its check even when the manifest opts into ktav.
        appendUtf8 (project </> "manifest.toml") "\n[font-licenses]\ncheck = \"ktav\"\n"
        let command = (proc "golem" ["build", "--font-approval", "--staging-dir", stage, "--format", "json", "--target", "pdf", "--target", "html", "--target", "epub"]) {cwd = Just project, std_in = CreatePipe, std_out = CreatePipe, std_err = CreatePipe}
        withCreateProcess command $ \inputHandle outputHandle errorsHandle process -> case (inputHandle, outputHandle, errorsHandle) of
          (Just stdin, Just stdout, Just stderr) -> do
            empty <- hIsEOF stdout
            when empty $ BS.hGetContents stderr >>= assertFailure . show
            raw <- B8.hGetLine stdout
            (kind, plan, targets, fonts) <- either assertFailure pure $ J.eitherDecodeStrict' raw >>= parseEither parsePlan
            kind @?= ("font-plan" :: T.Text)
            sort targets @?= (["epub", "html", "pdf"] :: [T.Text])
            sort (nub [target | (target, _, _, _, _, _) <- fonts]) @?= (["epub", "html", "pdf"] :: [T.Text])
            forM_ fonts $ \(target, path, face, hash, usage, documents) -> do
              path @?= fontFile
              face @?= (0 :: Int)
              hash @?= ("cd978d919f1c6015f2b61530ece710215762bc39ba54e0b977005582c9b86a1d" :: T.Text)
              if target == "pdf"
                then do
                  usage @?= "pdf-subset"
                  documents @?= []
                else do
                  usage @?= target <> "-bundle"
                  documents @?= [(licenseFile, "f570e537a1e682351461f2f7019f91a321328bebac9648381b514c628785bdd0" :: T.Text)]
            listDirectory stage >>= (@?= [])
            forM_ replacement $ \path -> BS.writeFile (project </> path) "replacement"
            case reply of
              EndOfInput -> pure ()
              Malformed -> BS.hPutStr stdin "{\n"
              _ -> BL.hPutStr stdin (J.encode (J.object ["type" J..= ("font-approval" :: T.Text), "version" J..= (1 :: Int), "planId" J..= if reply == WrongPlan then "different" else plan, "approved" J..= (reply /= Reject)]) <> "\n")
            hClose stdin
            out <- BS.hGetContents stdout
            errors <- BS.hGetContents stderr
            exit <- waitForProcess process
            readFile priorPdf >>= (@?= "previous")
            if reply == Approve && isNothing replacement
              then do
                assertEqual (show errors) ExitSuccess exit
                (complete, confirmedPlan, written) <- either assertFailure pure $ J.eitherDecodeStrict' out >>= parseEither parseComplete
                complete @?= ("build-complete" :: T.Text)
                confirmedPlan @?= plan
                filesUnder stage >>= (@?= sort (map slashes written))
                doesFileExist (stage </> "build/epub/book.epub") >>= (@?= True)
                doesFileExist (stage </> "build/html/index.html") >>= (@?= True)
                pdfs <- filter (isSuffixOf ".pdf") <$> listDirectory (stage </> "build/pdf")
                length pdfs @?= 1
              else do
                assertBool (show (exit, out, errors)) (exit /= ExitSuccess && BS.null out)
                listDirectory stage >>= (@?= [])
          _ -> assertFailure "approval transport pipes were not created"
    parsePlan = J.withObject "font-plan" $ \o ->
      (,,,) <$> o J..: "type" <*> (o J..: "planId" :: Parser T.Text) <*> o J..: "targets" <*> (o J..: "fonts" >>= mapM parseFont)
    parseComplete = J.withObject "build-complete" $ \o ->
      (,,) <$> o J..: "type" <*> o J..: "planId" <*> o J..: "files"
    parseFont = J.withObject "planned font" $ \o ->
      (,,,,,) <$> o J..: "target" <*> o J..: "path" <*> o J..: "face" <*> o J..: "sha256" <*> o J..: "use" <*> (o J..: "documents" >>= mapM parseDocument)
    parseDocument = J.withObject "planned document" $ \o ->
      (,) <$> o J..: "path" <*> o J..: "sha256"

ktavFontTests :: TestTree
ktavFontTests =
  testGroup
    "ktav font approval"
    [ testCase "root ADR 0592 I1, I2, A1: manifest enables checks of PDF and web uses" $
        checkedFixture True $ \project ktav -> do
          (code, _, errs) <- checkedBuild project ktav []
          assertEqual errs ExitSuccess code
          calls <- lines <$> readFile (project </> "calls")
          root <- canonicalizePath project
          -- what ktav is asked about each font, and not the lists of fonts that it writes (root ADR 0895)
          let args = filter ("bom" `notElem`) (words <$> calls)
          sort (nub (concatMap (argumentValue "--format") args)) @?= ["epub", "html", "pdf"]
          forM_ args $ \call -> do
            let use = if argumentValue "--format" call == ["pdf"] then "embedded" else "bundled"
            assertBool (show call) (["--font-path", fontPath, "--face", "0", "--sha256", fontHash] `isInfixOf` call)
            argumentValue "--font-use" call @?= [use]
            argumentValue "--project" call @?= [root]
          doesFileExist (project </> "build/html/index.html") >>= (@?= True)
          doesFileExist (project </> "build/epub/book.epub") >>= (@?= True)
          pdfs <- filter (isSuffixOf ".pdf") <$> listDirectory (project </> "build/pdf")
          length pdfs @?= 1,
      testCase "root ADR 0592 I3: publishing preserves output for an unselected target" $
        checkedFixture True $ \project ktav -> do
          createDirectoryIfMissing True (project </> "build/html")
          writeUtf8 (project </> "build/html/index.html") "previous HTML"
          (code, _, errs) <- golemAt project ["build", "--ktav", ktav, "--target", "pdf"]
          assertEqual errs ExitSuccess code
          readFile (project </> "build/html/index.html") >>= (@?= "previous HTML")
          pdfs <- filter (isSuffixOf ".pdf") <$> listDirectory (project </> "build/pdf")
          length pdfs @?= 1,
      -- Windows refuses the standalone font-license check with G08126, as below
      testCase "root ADR 0800 I1, I2, I5: the PDF published after ktav allowed it is kept, and a build it refuses names that PDF" $
        unless (os == "mingw32") $
          checkedFixture True $ \project ktav -> do
            (code, _, errs) <- golemAt project ["build", "--ktav", ktav, "--target", "pdf"]
            assertEqual errs ExitSuccess code
            published <- filesUnder (project </> "build/pdf")
            kept <- filesUnder (project </> ".golem/kept-pdf/pdf/0001-dev")
            kept @?= sort ("kept.json" : published)
            forM_ published $ \path ->
              BS.readFile (project </> ".golem/kept-pdf/pdf/0001-dev" </> path) >>= \bytes -> BS.readFile (project </> "build/pdf" </> path) >>= (@?= bytes)
            writeUtf8 (project </> "mode") "invalid"
            (refused, _, why) <- golemAt project ["build", "--ktav", ktav, "--target", "pdf"]
            assertBool why (refused /= ExitSuccess && "G08126" `isInfixOf` why && "  .golem/kept-pdf/pdf/0001-dev/" `isInfixOf` why)
            filesUnder (project </> ".golem/kept-pdf/pdf/0001-dev") >>= (@?= kept),
      testCase "root ADR 0592 I1, I3, root ADR 0600 I2: CLI flag rejects an invalid ktav answer with G08126 only" $
        checkedFixture False $ \project ktav -> do
          writeUtf8 (project </> "mode") "invalid"
          assertRejected project ktav ["--check-font-licenses"],
      testCase "root ADR 0592 I1: generic HTML does not consult ktav" $
        checkedFixture True $ \project ktav -> do
          manifest <- readFile (project </> "manifest.toml")
          length manifest `seq` writeUtf8 (project </> "manifest.toml") (unlines (map (\line -> if line == "fonts = \"embed\"" then "fonts = \"generic\"" else line) (lines manifest)))
          let args = ["build", "--target", "html", "--ktav", ktav <> "-missing"]
          (code, _, errs) <- golemAt project args
          assertEqual errs ExitSuccess code
          doesFileExist (project </> "calls") >>= (@?= False),
      testGroup "preserves previous output" (map failureCase ["denied", "changed", "revoked", "bad-document", "process-failed", "wrong-face"]),
      -- Windows refuses the standalone font-license check with G08126, so the
      -- case runs on the other systems.
      testCase "root_adr0773_i6_ktav_checked_build_writes_the_map: the manifest and the flag write the map next to the PDF for print, the bytes of the unchecked build" $ unless (os == "mingw32") $ do
        checkedFixture True $ \project ktav -> do
          (code, _, errs) <- golemAt project ["build", "--ktav", ktav, "--target", "pdf", "--source-map"]
          assertEqual errs ExitSuccess code
          maps <- filter (isSuffixOf "layout-map.json") <$> filesUnder (project </> "build")
          maps @?= ["pdf/layout-map.json"]
          doesFileExist (project </> "calls") >>= assertBool "ktav was consulted"
        checkedFixture False $ \project ktav -> do
          (code, _, errs) <- golemAt project ["build", "--check-font-licenses", "--ktav", ktav, "--target", "pdf", "--target", "html", "--source-map"]
          assertEqual errs ExitSuccess code
          doesFileExist (project </> "calls") >>= assertBool "ktav was consulted"
          maps <- filter (isSuffixOf "layout-map.json") <$> filesUnder (project </> "build")
          maps @?= ["pdf/layout-map.json"]
          checked <- BS.readFile (project </> "build/pdf/layout-map.json")
          (uncheckedCode, _, uncheckedErrs) <- golemAt project ["build", "--target", "pdf", "--target", "html", "--source-map"]
          assertEqual uncheckedErrs ExitSuccess uncheckedCode
          BS.readFile (project </> "build/pdf/layout-map.json") >>= (@?= checked),
      testCase "root_adr0773_i7_ktav_refusal_writes_no_map: a refused face leaves no map in a project without build/" $
        forM_ [("denied", ["--target", "pdf", "--target", "html"]), ("process-failed", ["--target", "pdf"])] $ \(mode, targets) ->
          checkedFixture True $ \project ktav -> do
            writeUtf8 (project </> "mode") mode
            doesDirectoryExist (project </> "build") >>= (@?= False)
            (code, out, errs) <- golemAt project (["build", "--ktav", ktav, "--source-map"] <> targets)
            assertBool (show (mode, code, out, errs)) (code /= ExitSuccess && "G08126" `isInfixOf` errs)
            doesFileExist (project </> "build/pdf/layout-map.json") >>= assertBool mode . not
    ]
  where
    checkedBuild project ktav extra =
      golemAt project (["build", "--ktav", ktav, "--format", "json", "--target", "pdf", "--target", "html", "--target", "epub"] <> extra)
    failureCase mode =
      testCase ("root ADR 0592 I2, I3, A2, root ADR 0600 I2: " <> mode) $ checkedFixture True $ \project ktav -> do
        writeUtf8 (project </> "mode") mode
        assertRejected project ktav []
    assertRejected project ktav extra = do
      let paths = ["build/pdf/previous.pdf", "build/html/index.html", "build/epub/book.epub"]
      forM_ paths $ \path -> do
        createDirectoryIfMissing True (project </> takeDirectory path)
        writeUtf8 (project </> path) "previous"
      (code, out, errs) <- checkedBuild project ktav extra
      assertBool (show (code, out, errs)) (code /= ExitSuccess && "G08126" `isInfixOf` errs)
      assertBool (show (out, errs)) (not ("G08128" `isInfixOf` (out <> errs)))
      filesUnder (project </> "build") >>= (@?= sort (map (drop 6) paths))
      forM_ paths $ \path -> readFile (project </> path) >>= (@?= "previous")

-- | The font of 'checkedFixture' and its SHA-256.
fontPath, fontHash :: String
fontPath = "fonts/SourceSerif4-Regular.otf"
fontHash = "cd978d919f1c6015f2b61530ece710215762bc39ba54e0b977005582c9b86a1d"

-- | A book that embeds its font in the PDF, the HTML and the EPUB, with the check in its manifest or not, and a ktav that answers by the file mode and writes its arguments to calls.
checkedFixture :: Bool -> (FilePath -> FilePath -> IO a) -> IO a
checkedFixture enable action =
  withSystemTempDirectory "golem-ktav-font-approval" $ \root -> do
    (code, _, errs) <- golemAt root ["new", "book", "--language", "en", "--no-fonts"]
    assertEqual errs ExitSuccess code
    let project = root </> "book"
        ktav = root </> "ktav"
    createDirectoryIfMissing True (project </> "fonts")
    BS.readFile "../golem-font/test/fonts/SourceSansPro-Regular.otf" >>= BS.writeFile (project </> fontPath)
    writeUtf8 (project </> "fonts/LICENSE-SourceSerif4.md") "Fixture license\n"
    writeUtf8 (project </> "manifest.toml") $
      T.unpack (manifestToml testManifest {tmChapters = ["chapters/01.gm"], tmLanguage = "en", tmTargets = []})
        <> "\n[targets.pdf]\n\n[targets.html]\nfonts = \"embed\"\n\n[targets.epub]\nfonts = \"embed\"\n"
        <> (if enable then "\n[font-licenses]\ncheck = \"ktav\"\n" else "")
    writeUtf8 (project </> "mode") "allow"
    writeUtf8 ktav fakeKtav
    getPermissions ktav >>= setPermissions ktav . setOwnerExecutable True
    action project ktav

-- | A ktav that allows every font, or refuses or fails as the file mode says.
fakeKtav :: String
fakeKtav =
  unlines
    [ "#!/bin/sh",
      "printf '%s\\n' \"$*\" >> calls",
      "mode=$(cat mode)",
      -- license bom keeps what it reads and what it writes in boms/ (root ADR 0895)
      "case \" $* \" in",
      "  *' license bom '*)",
      "    mkdir -p boms; n=$(ls boms | grep -c in); cat > boms/$n.in",
      "    case $mode in",
      "      bom-refused) echo '{\"error\":{\"code\":\"font_not_approved\"}}' >&2; exit 1;;",
      "      bom-killed) printf '{\"bomFormat\":'; kill -9 $$;;",
      "      bom-unknown) echo \"error: unrecognized subcommand 'bom'\" >&2; exit 2;;",
      "      bom-empty) exit 0;;",
      "    esac",
      "    printf '{ \"bomFormat\" : \"CycloneDX\", \"of\":\"%s\" }\\r\\n\\n' \"$(cksum < boms/$n.in)\" > boms/$n.out",
      "    cat boms/$n.out; exit 0;;",
      "  *' --version '*) if [ \"$mode\" = bom-unknown ]; then echo 'ktav 1.0.0-rc9'; else echo 'ktav 1.0.0'; fi; exit 0;;",
      "esac",
      "format= use= digest= face= path=",
      "while [ \"$#\" -gt 0 ]; do",
      "  case \"$1\" in",
      "    --format) format=$2; shift;;",
      "    --font-use) use=$2; shift;;",
      "    --face) face=$2; shift;;",
      "    --sha256) digest=$2; shift;;",
      "    --font-path) path=$2; shift;;",
      "  esac",
      "  shift",
      "done",
      "selection=enabled reason=none docs='[]'",
      "case $mode in",
      "  invalid) echo invalid; exit 0;;",
      "  process-failed) exit 1;;",
      "  denied) [ \"$format\" != html ] || { selection=disabled; reason=embedded_license_unverified; };;",
      "  revoked) for stage in .golem-font-check-*/build; do if [ -d \"$stage\" ]; then selection=disabled; reason=permission_revoked; fi; done;;",
      "  changed) printf replaced > " <> fontPath <> ";;",
      "  bad-document) docs='[{\"path\":\"missing-license.txt\",\"sha256\":\"f570e537a1e682351461f2f7019f91a321328bebac9648381b514c628785bdd0\",\"required\":true}]';;",
      "  wrong-face) face=5;;",
      "  deny-second) [ \"$(wc -l < calls)\" -lt 2 ] || { selection=disabled; reason=embedded_license_unverified; };;",
      "  deny:*) [ \"$path\" != \"${mode#deny:}\" ] || { selection=disabled; reason=embedded_license_unverified; };;",
      "esac",
      "printf '{\"format\":\"%s\",\"usage\":\"%s\",\"status\":\"none\",\"documents\":%s,\"fonts\":[{\"sha256\":\"%s\",\"face\":%s,\"status\":\"none\",\"documents\":%s,\"manual_permission_id\":\"permit\",\"body_credit_required\":false,\"selection\":{\"status\":\"%s\",\"reason\":\"%s\"}}]}\\n' \"$format\" \"$use\" \"$docs\" \"$digest\" \"$face\" \"$docs\" \"$selection\" \"$reason\""
    ]

-- | The value of an option in each line of the arguments recorded by 'fakeKtav'.
argumentValue :: String -> [String] -> [String]
argumentValue name call = [v | (k, v) <- zip call (drop 1 call), k == name]

-- | The faces that ktav was asked about, one for each call: the path, the face and the SHA-256. No file of calls is no call.
ktavFaces :: FilePath -> IO [(String, String, String)]
ktavFaces project = do
  asked <- doesFileExist (project </> "calls")
  calls <- if asked then lines . T.unpack . TE.decodeUtf8 <$> BS.readFile (project </> "calls") else pure []
  pure [(path, face, hash) | call <- map words calls, path <- argumentValue "--font-path" call, face <- argumentValue "--face" call, hash <- argumentValue "--sha256" call]

data PlanItem = PlanItem {itemTarget :: String, itemPath :: String, itemFace :: Int, itemHash :: String, itemUse :: String}
  deriving stock (Eq, Show)

itemKey :: PlanItem -> (String, String, String)
itemKey item = (itemPath item, show (itemFace item), itemHash item)

{- | golem build --font-approval with the reply: the exit code, the targets
and the fonts of the plan when one came, stderr and the files of the stage.
The build waits for the reply after its plan, so the stage is read then too.
-}
approvedBuild :: FilePath -> ApprovalReply -> [String] -> IO (ExitCode, Maybe ([String], [PlanItem]), String, [(FilePath, BS.ByteString)])
approvedBuild project reply args = (\(code, plan, _, errs, staged) -> (code, plan, errs, staged)) <$> approvedExchange project reply args

-- | 'approvedBuild' with what the build writes after the reply, before stderr.
approvedExchange :: FilePath -> ApprovalReply -> [String] -> IO (ExitCode, Maybe ([String], [PlanItem]), BS.ByteString, String, [(FilePath, BS.ByteString)])
approvedExchange project reply args =
  withSystemTempDirectory "golem-stage" $ \stage -> do
    let command = (proc "golem" (["build", "--font-approval", "--staging-dir", stage, "--format", "json"] <> args)) {cwd = Just project, std_in = CreatePipe, std_out = CreatePipe, std_err = CreatePipe}
    withCreateProcess command $ \inputHandle outputHandle errorsHandle process -> case (inputHandle, outputHandle, errorsHandle) of
      (Just stdin, Just stdout, Just stderr) -> do
        ended <- hIsEOF stdout
        plan <-
          if ended
            then pure Nothing
            else do
              raw <- B8.hGetLine stdout
              (ident, targets, fonts) <- either assertFailure pure (J.eitherDecodeStrict' raw >>= parseEither parsePlan)
              listDirectory stage >>= (@?= [])
              case reply of
                EndOfInput -> pure ()
                Malformed -> BS.hPutStr stdin "{\n"
                _ -> BL.hPutStr stdin (J.encode (J.object ["type" J..= ("font-approval" :: T.Text), "version" J..= (1 :: Int), "planId" J..= if reply == WrongPlan then "different" else ident, "approved" J..= (reply /= Reject)]) <> "\n")
              pure (Just (targets, fonts))
        hClose stdin
        rest <- BS.hGetContents stdout
        errors <- T.unpack . TE.decodeUtf8 <$> BS.hGetContents stderr
        exit <- waitForProcess process
        staged <- treeOf stage
        pure (exit, plan, rest, errors, staged)
      _ -> assertFailure "approval transport pipes were not created"
  where
    parsePlan = J.withObject "font-plan" $ \o -> do
      version <- o J..: "version"
      unless (version == (1 :: Int)) (fail ("version " <> show version))
      (,,) <$> (o J..: "planId" :: Parser T.Text) <*> o J..: "targets" <*> (o J..: "fonts" >>= mapM parseFont)
    parseFont = J.withObject "planned font" $ \o ->
      PlanItem <$> o J..: "target" <*> o J..: "path" <*> o J..: "face" <*> o J..: "sha256" <*> o J..: "use"

-- | An emoji in the manuscript of 'checkedFixture', drawn with a font of bitmaps.
writeBitmapEmoji :: FilePath -> IO ()
writeBitmapEmoji project = do
  BS.readFile "../golem-driver/test/fixtures/colour-fonts/NotoColorEmoji-subset.ttf" >>= BS.writeFile (project </> "fonts/colour.ttf")
  style <- readUtf8 (project </> "style.toml")
  writeUtf8 (project </> "style.toml") (concatMap (\l -> l <> "\n" <> (if "latin-license" `isPrefixOf` l then "unicode-fonts = [{ match = [\"emoji\"], font = \"fonts/colour.ttf\" }]\n" else "")) (lines style))
  writeUtf8 (project </> "chapters/01.gm") "Smile \x1F600 now.\n"

-- | The files but the lists of fonts, which an unchecked build does not write (root ADR 0895).
withoutBoms :: [(FilePath, BS.ByteString)] -> [(FilePath, BS.ByteString)]
withoutBoms = filter (not . isSuffixOf "fonts.cdx.json" . fst)

-- | Every file under a directory with its bytes; none when the directory is missing.
treeOf :: FilePath -> IO [(FilePath, BS.ByteString)]
treeOf root = do
  exists <- doesDirectoryExist root
  if exists then filesUnder root >>= mapM (\path -> (path,) <$> BS.readFile (root </> path)) else pure []

{- | The builds checked by ktav read the publication file as the builds
without a check do. A build with --check-font-licenses and one without it
have the same manifest.toml, which the PDF depends on.
-}
ktavPublicationTests :: TestTree
ktavPublicationTests =
  testGroup
    "ktav font approval with --publication (root ADR 0778)"
    [ posixCase "root_adr0778_a1_missing_publication: the manifest check and a missing file stop with G03420 before build/ is made" $
        checkedFixture True $ \project ktav -> do
          (code, out, errs) <- golemAt project ["build", "--ktav", ktav, "--target", "pdf", "--publication", "nope.json"]
          code @?= ExitFailure 1
          assertBool (out <> errs) ("G03420" `isInfixOf` errs)
          doesDirectoryExist (project </> "build") >>= (@?= False)
          ktavFaces project >>= (@?= []),
      posixCase "root_adr0778_i1_unresolved: a file that does not resolve stops as the unchecked build does, and ktav is not asked"
        $ forM_
          [ ("missing.toml", Nothing, "G03420"),
            ("publication.toml", Just "", "G03420"),
            ("publication.toml", Just (publicationWith "fonts/missing.otf"), "G03422")
          ]
        $ \(name, content, expected) -> checkedFixture False $ \project ktav -> do
          writePrevious project
          forM_ content (writeUtf8 (project </> name))
          assertStopsAsUnchecked project ktav name expected,
      posixCase "root_adr0778_i1_changed_input: a font one byte longer than the fixed one stops with G03423, and ktav is not asked" $
        checkedFixture False $ \project ktav -> do
          writePublication project
          (code, _, errs) <- golemAt project (unchecked "publication.toml")
          assertEqual errs ExitSuccess code
          BS.appendFile (project </> alternative) "\0"
          assertStopsAsUnchecked project ktav "publication.toml" "G03423",
      posixCase "root_adr0778_i2_i3_no_layer: a file that chooses no layer sets the style of the project and fixes the inputs" $
        checkedFixture False $ \project ktav -> do
          writeUtf8 (project </> "publication.toml") "version = 1\n"
          _ <- assertBuildsAsUnchecked project ktav
          faces <- ktavFaces project
          nub [path | (path, _, _) <- faces] @?= [fontPath],
      posixCase "root_adr0778_i2_i3_changed_style: the trim and the font of the file are set and asked about, and a second build keeps the lock" $
        checkedFixture False $ \project ktav -> do
          writePublication project
          tree <- assertBuildsAsUnchecked project ktav
          faces <- ktavFaces project
          nub [path | (path, _, _) <- faces] @?= [alternative]
          -- 148 mm by 200 mm inside the bleed of 0.125 in
          assertBool "the trim of the publication file" (or [B8.isInfixOf "/TrimBox [9 9 428.5276 575.9291]" bytes | (path, bytes) <- tree, ".pdf" `isSuffixOf` path])
          lock <- BS.readFile (project </> lockFile)
          (code, _, errs) <- golemAt project (checked ktav)
          assertEqual errs ExitSuccess code
          BS.readFile (project </> lockFile) >>= (@?= lock)
          treeOf (project </> "build") >>= (@?= tree) . withoutBoms,
      posixCase "root_adr0778_i2_i3_unused_font: a refusal of the font that the file replaces does not stop the build" $
        checkedFixture False $ \project ktav -> do
          writePublication project
          writeUtf8 (project </> "mode") ("deny:" <> fontPath)
          _ <- assertBuildsAsUnchecked project ktav
          pure (),
      posixCase "root_adr0778_i4_refused: a refusal of the font of the file keeps the previous build and the lock of the unchecked build" $
        checkedFixture False $ \project ktav -> do
          writePublication project
          (uncheckedCode, _, uncheckedErrs) <- golemAt project (unchecked "publication.toml")
          assertEqual uncheckedErrs ExitSuccess uncheckedCode
          lock <- BS.readFile (project </> lockFile)
          removeFile (project </> lockFile)
          writePrevious project
          before <- treeOf (project </> "build")
          writeUtf8 (project </> "mode") ("deny:" <> alternative)
          (code, _, errs) <- golemAt project (checked ktav)
          code @?= ExitFailure 1
          assertBool errs ("G08126" `isInfixOf` errs)
          treeOf (project </> "build") >>= (@?= before)
          BS.readFile (project </> lockFile) >>= (@?= lock),
      posixCase "root_adr0778_i5_no_publication: without the option the font of the project is asked about and no lock is written" $
        checkedFixture False $ \project ktav -> do
          (code, out, errs) <- golemAt project (["build", "--check-font-licenses", "--ktav", ktav] <> targets)
          assertEqual errs ExitSuccess code
          tree <- withoutBoms <$> treeOf (project </> "build")
          -- a call for each of the PDF, the HTML and the EPUB, and again before publication, as each has a permission of its own
          ktavFaces project >>= (@?= replicate 6 (fontPath, "0", fontHash))
          golemAt project ("build" : targets) >>= (@?= (code, out, errs))
          treeOf (project </> "build") >>= (@?= tree)
          doesFileExist (project </> lockFile) >>= (@?= False)
    ]
  where
    -- Windows refuses every build checked by ktav with G08126.
    posixCase name = testCase name . unless (os == "mingw32")
    alternative = "fonts/Alt.otf"
    lockFile = "publication.lock.json"
    targets = ["--target", "pdf", "--target", "html", "--target", "epub"]
    unchecked file = ["build", "--publication", file] <> targets
    checked ktav = unchecked "publication.toml" <> ["--check-font-licenses", "--ktav", ktav]
    publicationWith font =
      unlines
        [ "version = 1",
          "[selection]",
          "book = \"volume\"",
          "[profiles.volume]",
          "kind = \"book\"",
          "trim = { width = \"148mm\", height = \"200mm\" }",
          "fonts = { body = { latin = \"" <> font <> "\", latin-license = \"fonts/LICENSE-SourceSerif4.md\" } }"
        ]
    writePublication project = do
      BS.readFile (project </> fontPath) >>= BS.writeFile (project </> alternative)
      writeUtf8 (project </> "publication.toml") (publicationWith alternative)
    writePrevious project = forM_ ["build/pdf/previous.pdf", "build/html/index.html"] $ \path -> do
      createDirectoryIfMissing True (project </> takeDirectory path)
      writeUtf8 (project </> path) "previous"
    lockOf project = do
      exists <- doesFileExist (project </> lockFile)
      if exists then Just <$> BS.readFile (project </> lockFile) else pure Nothing
    -- I1: the diagnostics and the exit code of the unchecked build, no call, and no file changed
    assertStopsAsUnchecked project ktav file expected = do
      before <- (,) <$> treeOf (project </> "build") <*> lockOf project
      reference@(code, _, errs) <- golemAt project (unchecked file)
      code @?= ExitFailure 1
      assertBool errs (expected `isInfixOf` errs)
      golemAt project (unchecked file <> ["--check-font-licenses", "--ktav", ktav]) >>= (@?= reference)
      ktavFaces project >>= (@?= [])
      ((,) <$> treeOf (project </> "build") <*> lockOf project) >>= (@?= before)
    -- I2 and I3: the faces of the plan of the same arguments, and the files of the unchecked build
    assertBuildsAsUnchecked project ktav = do
      (code, _, errs) <- golemAt project (checked ktav)
      assertEqual errs ExitSuccess code
      tree <- withoutBoms <$> treeOf (project </> "build")
      lock <- lockOf project
      assertBool "the lock is written" (isJust lock)
      faces <- ktavFaces project
      removeDirectoryRecursive (project </> "build")
      removeFile (project </> lockFile)
      (_, plan, planErrs, _) <- approvedBuild project Reject (drop 1 (unchecked "publication.toml"))
      items <- maybe (assertFailure planErrs) (pure . snd) plan
      sort (nub faces) @?= sort (nub (map itemKey items))
      removeFile (project </> lockFile)
      (uncheckedCode, _, uncheckedErrs) <- golemAt project (unchecked "publication.toml")
      assertEqual uncheckedErrs ExitSuccess uncheckedCode
      treeOf (project </> "build") >>= (@?= tree)
      lockOf project >>= (@?= lock)
      pure tree

{- | The named PDFs in the plan of the builds that check their fonts (root
ADR 0775). The book has bunko, from the PDF for print, and shinsho, from
the PDF for the screen; broken declares PDF/A without the intent it needs.
-}
namedPlanTests :: TestTree
namedPlanTests =
  testGroup
    "named PDFs in the font plan (root ADR 0775)"
    [ testGroup
        "root_adr0775_i1_i2_i4_named_plan: the plan lists every PDF with the faces it embeds, and the stage has the files of the unchecked build"
        [ testCase (unwords chosen) $ namedFixture $ \project _ -> do
            (code, plan, errs, staged) <- approvedBuild project Approve (targetArgs chosen)
            assertEqual errs ExitSuccess code
            (targets, items) <- maybe (assertFailure "no plan") pure plan
            sort targets @?= expected
            items @?= [PlanItem target fontPath 0 fontHash "pdf-subset" | target <- expected]
            assertUnchecked project chosen staged
            forM_ expected $ \target -> do
              let folder = "build/" <> folderOf target <> "/"
                  fonts = nub (concat [embeddedFonts bytes | (path, bytes) <- staged, folder `isPrefixOf` path, ".pdf" `isSuffixOf` path])
              -- the font of the fixture is Source Sans Pro under the path of the plan
              fonts @?= ["SourceSansPro-Regular"]
        | (chosen, expected) <-
            [ (["pdf:bunko"], ["pdf:bunko"]),
              (["pdf:bunko", "pdf:bunko"], ["pdf:bunko"]),
              (["pdf", "pdf:bunko", "pdf:shinsho"], ["pdf", "pdf:bunko", "pdf:shinsho"])
            ]
        ],
      testCase "root_adr0775_i4_source_map: the map next to a named PDF is that of the unchecked build" $
        namedFixture $ \project _ -> do
          (code, _, errs, staged) <- approvedBuild project Approve ("--source-map" : targetArgs ["pdf:bunko"])
          assertEqual errs ExitSuccess code
          assertBool "a map is written" ("build/pdf-outputs/bunko/layout-map.json" `elem` map fst staged)
          assertUncheckedWith ["--source-map"] project ["pdf:bunko"] staged,
      testCase "root_adr0775_i1_i2_outlined: a named PDF of paths alone is a target without fonts" $
        namedFixture $ \project _ -> do
          style <- readUtf8 (project </> "style.toml")
          -- no folio: every letter of the page is in the paragraph
          writeUtf8 (project </> "style.toml") (unlines (filter (not . isPrefixOf "folio = ") (lines style)))
          writeUtf8 (project </> "chapters/01.gm") "[outline: Every letter is a path.]\n"
          (code, plan, errs, staged) <- approvedBuild project Approve (targetArgs ["pdf:bunko"])
          assertEqual errs ExitSuccess code
          plan @?= Just (["pdf:bunko"], [])
          assertUnchecked project ["pdf:bunko"] staged,
      testGroup
        "root_adr0775_i3_refused: without the approval the stage stays empty"
        [ testCase name $ namedFixture $ \project _ -> do
            (code, plan, errs, staged) <- approvedBuild project reply (targetArgs ["html", "pdf:bunko"])
            assertBool errs (code /= ExitSuccess && "G08126" `isInfixOf` errs)
            fmap (sort . fst) plan @?= Just ["html", "pdf:bunko"]
            staged @?= []
        | (name, reply) <- [("rejected", Reject), ("another plan", WrongPlan), ("end of input", EndOfInput)]
        ],
      testCase "root_adr0775_i3_colour_images: a bitmap emoji in a named PDF stops with G08132 before the plan" $
        namedFixture $ \project _ -> do
          writeBitmapEmoji project
          forM_ [["pdf:bunko"], ["html", "pdf", "pdf:bunko"]] $ \chosen ->
            assertNoPlan project chosen "G08132",
      testCase "root_adr0775_i3_broken_setting: a named PDF that cannot be made stops the others before the plan" $
        namedFixture $ \project _ -> do
          -- PDF/A needs the output intent, which the template for print has (root ADR 0829)
          style <- readUtf8 (project </> "style.toml")
          writeUtf8 (project </> "style.toml") (unlines (filter (not . ("intent =" `isPrefixOf`)) (lines style)))
          forM_ [["pdf:bunko", "pdf:broken"], ["pdf", "pdf:broken"]] $ \chosen ->
            assertNoPlan project chosen "G03113",
      posixCase "root_adr0775_i5_every_item: ktav is asked about every item of the plan" $
        namedFixture $ \project ktav -> do
          let chosen = ["pdf", "pdf:bunko", "pdf:shinsho"]
          (code, _, errs) <- checkedNamed project ktav chosen
          assertEqual errs ExitSuccess code
          faces <- ktavFaces project
          (_, plan, planErrs, _) <- approvedBuild project Reject (targetArgs chosen)
          items <- maybe (assertFailure planErrs) (pure . snd) plan
          map itemTarget items @?= chosen
          -- and again before publication, as each has a permission of its own
          faces @?= concat (replicate 2 (map itemKey items))
          built <- treeOf (project </> "build")
          assertUnchecked project chosen [("build/" <> path, bytes) | (path, bytes) <- withoutBoms built],
      posixCase "root_adr0775_i5_one_refused: a refusal of the face of the named PDF alone keeps build/ as it was" $
        namedFixture $ \project ktav -> do
          writePrevious project
          before <- treeOf (project </> "build")
          writeUtf8 (project </> "mode") "deny-second"
          (code, _, errs) <- checkedNamed project ktav ["pdf", "pdf:bunko"]
          code @?= ExitFailure 1
          assertBool errs ("G08126" `isInfixOf` errs && "pdf:bunko fonts/" `isInfixOf` errs)
          treeOf (project </> "build") >>= (@?= before),
      posixCase "root_adr0775_i5_not_a_folder: a file in the place of an output folder stops with G08126 and stays" $
        forM_ ["build/pdf-outputs", "build/pdf-outputs/bunko"] $ \place -> namedFixture $ \project ktav -> do
          createDirectoryIfMissing True (takeDirectory (project </> place))
          writeUtf8 (project </> place) "a file"
          before <- treeOf (project </> "build")
          (code, _, errs) <- checkedNamed project ktav ["pdf:bunko"]
          code @?= ExitFailure 1
          assertBool errs ("G08126" `isInfixOf` errs && place `isInfixOf` errs)
          treeOf (project </> "build") >>= (@?= before),
      posixCase "root_adr0775_i6_other_outputs: the folder of the chosen PDF alone is replaced" $
        forM_ [("pdf:bunko", "pdf-outputs/bunko/"), ("pdf:shinsho", "pdf-outputs/shinsho/")] $ \(chosen, folder) ->
          namedFixture $ \project ktav -> do
            writePrevious project
            before <- treeOf (project </> "build")
            (code, _, errs) <- checkedNamed project ktav [chosen]
            assertEqual errs ExitSuccess code
            built <- treeOf (project </> "build")
            let outside = filter (not . isPrefixOf folder . fst)
            outside built @?= outside before
            assertUnchecked project [chosen] [("build/" <> path, bytes) | (path, bytes) <- withoutBoms built, folder `isPrefixOf` path],
      testCase "root_adr0775_i7_unnamed: the plan and the files of a build without named PDFs" $
        namedFixture $ \project _ -> do
          (code, plan, errs, staged) <- approvedBuild project Approve (targetArgs ["pdf", "html", "epub"])
          assertEqual errs ExitSuccess code
          plan @?= Just (["pdf", "html", "epub"], [PlanItem target fontPath 0 fontHash use | (target, use) <- [("epub", "epub-bundle"), ("html", "html-bundle"), ("pdf", "pdf-subset")]])
          assertUnchecked project ["pdf", "html", "epub"] staged,
      posixCase "root_adr0775_a1_failing_ktav: a ktav that fails stops the named PDF before its folder is made" $
        namedFixture $ \project ktav -> do
          writeUtf8 (project </> "mode") "process-failed"
          (code, _, errs) <- checkedNamed project ktav ["pdf:bunko"]
          code @?= ExitFailure 1
          assertBool errs ("G08126" `isInfixOf` errs)
          doesDirectoryExist (project </> "build/pdf-outputs") >>= (@?= False)
    ]
  where
    -- Windows refuses every build checked by ktav with G08126.
    posixCase name = testCase name . unless (os == "mingw32")
    namedFixture action = checkedFixture False $ \project ktav -> do
      appendUtf8 (project </> "manifest.toml") "\n[pdf-outputs.bunko]\nfrom = \"pdf\"\n\n[pdf-outputs.shinsho]\nfrom = \"pdf-screen\"\n\n[pdf-outputs.broken]\nfrom = \"pdf\"\npdfa = \"2a\"\n"
      action project ktav
    targetArgs = concatMap (\target -> ["--target", target])
    folderOf target = maybe target ("pdf-outputs/" <>) (stripPrefix "pdf:" target)
    checkedNamed project ktav chosen = golemAt project (["build", "--check-font-licenses", "--ktav", ktav] <> targetArgs chosen)
    writePrevious project = forM_ ["build/pdf/previous.pdf", "build/html/index.html", "build/pdf-outputs/bunko/previous.pdf", "build/pdf-outputs/reader/previous.pdf"] $ \path -> do
      createDirectoryIfMissing True (project </> takeDirectory path)
      writeUtf8 (project </> path) "previous"
    -- I3: no plan, no file, and the error of the target that cannot be made
    assertNoPlan project chosen expected = do
      (code, plan, errs, staged) <- approvedBuild project Approve (targetArgs chosen)
      assertBool errs (code /= ExitSuccess && expected `isInfixOf` errs)
      plan @?= Nothing
      staged @?= []
    -- I4: the files, by their paths from the root, of the unchecked build of the same targets
    assertUnchecked = assertUncheckedWith []
    assertUncheckedWith options project chosen files = do
      whenM (doesDirectoryExist (project </> "build")) (removeDirectoryRecursive (project </> "build"))
      (code, _, errs) <- golemAt project ("build" : options <> targetArgs chosen)
      assertEqual errs ExitSuccess code
      unchecked <- treeOf (project </> "build")
      assertBool "the unchecked build writes files" (not (null unchecked))
      files @?= [("build/" <> path, bytes) | (path, bytes) <- unchecked]
    whenM condition action = condition >>= \holds -> when holds action
    -- the names of the fonts embedded in a PDF, without their subset tags
    embeddedFonts bytes = nub [B8.unpack (B8.drop 7 (B8.takeWhile (/= ' ') rest)) | rest <- drop 1 (splitOn "/FontName /" bytes)]
    splitOn mark bytes = case BS.breakSubstring mark bytes of
      (piece, rest)
        | BS.null rest -> [piece]
        | otherwise -> piece : splitOn mark (BS.drop (BS.length mark) rest)

{- | The galley checked by ktav (root ADR 0777): the faces of its plan are
asked about before build/galley is replaced, and nothing else of build/
changes.
-}
checkedGalleyTests :: TestTree
checkedGalleyTests =
  testGroup
    "galley checked by ktav (root ADR 0777)"
    [ posixCase "root_adr0777_i1_i3_checked_galley: ktav is asked about every item of the plan, for a book of one face and of two" $
        forM_ [(const (pure ()), [fontPath]), (writeSecondFace, [fontPath, secondFace])] $ \(prepare, expected) ->
          checkedFixture False $ \project ktav -> do
            prepare project
            _ <- assertGalleyAsUnchecked project ktav []
            faces <- ktavFaces project
            (_, plan, planErrs, _) <- approvedBuild project Reject ["--galley"]
            (targets, items) <- maybe (assertFailure planErrs) pure plan
            targets @?= ["pdf"]
            map itemPath items @?= expected
            map itemTarget items @?= map (const "pdf") expected
            -- and again before publication, as each has a permission of its own
            faces @?= concat (replicate 2 (map itemKey items)),
      posixCase "root_adr0777_i1_i2_refused: a refused face, a ktav that fails and one that is missing keep build/ as it was" $
        forM_ [("deny:" <> secondFace, ""), ("process-failed", ""), ("allow", "-missing")] $ \(mode, suffix) ->
          checkedFixture True $ \project ktav -> do
            writeSecondFace project
            writePrevious project
            before <- treeOf (project </> "build")
            writeUtf8 (project </> "mode") mode
            (code, _, errs) <- golemAt project ["build", "--ktav", ktav <> suffix, "--galley"]
            code @?= ExitFailure 1
            assertBool errs ("G08126" `isInfixOf` errs)
            treeOf (project </> "build") >>= (@?= before),
      posixCase "root_adr0777_i2_colour_images: a bitmap emoji stops with G08132, and ktav is not asked" $
        checkedFixture True $ \project ktav -> do
          writeBitmapEmoji project
          writePrevious project
          before <- treeOf (project </> "build")
          (code, _, errs) <- golemAt project ["build", "--ktav", ktav, "--galley"]
          code @?= ExitFailure 1
          assertBool errs ("G08132" `isInfixOf` errs)
          ktavFaces project >>= (@?= [])
          treeOf (project </> "build") >>= (@?= before),
      posixCase "root_adr0777_i3_i4_first_build: without build/ the galley alone is made" $
        checkedFixture False $ \project ktav -> do
          tree <- assertGalleyAsUnchecked project ktav []
          assertBool (show (map fst tree)) (all (isPrefixOf "galley/" . fst) tree),
      posixCase "root_adr0777_i3_i4_other_outputs: the previous galley alone is replaced" $
        checkedFixture False $ \project ktav -> do
          writePrevious project
          before <- treeOf (project </> "build")
          tree <- assertGalleyAsUnchecked project ktav []
          filter (not . isPrefixOf "galley/" . fst) tree @?= filter (not . isPrefixOf "galley/" . fst) before
          assertBool "the previous galley is gone" ("galley/previous.pdf" `notElem` map fst tree),
      posixCase "root_adr0777_i2_not_a_folder: a file in the place of build/galley stops with G08126 and stays" $
        checkedFixture True $ \project ktav -> do
          createDirectoryIfMissing True (project </> "build")
          writeUtf8 (project </> "build/galley") "a file"
          (code, _, errs) <- golemAt project ["build", "--ktav", ktav, "--galley"]
          code @?= ExitFailure 1
          assertBool errs ("G08126" `isInfixOf` errs && "build/galley" `isInfixOf` errs)
          treeOf (project </> "build") >>= (@?= [("galley", "a file")]),
      posixCase "root_adr0777_i3_redlines: the galley with the open redlines is that of the unchecked build" $
        checkedFixture False $ \project ktav -> do
          writeRedlines project
          plain <- assertGalleyAsUnchecked project ktav []
          redlined <- assertGalleyAsUnchecked project ktav ["--show-redlines"]
          assertBool "the redlines are drawn" (plain /= redlined),
      posixCase "root_adr0777_i3_publication: the galley with a publication file is that of the unchecked build" $
        checkedFixture False $ \project ktav -> do
          BS.readFile (project </> fontPath) >>= BS.writeFile (project </> "fonts/Alt.otf")
          writeUtf8 (project </> "publication.toml") "version = 1\n[selection]\nbook = \"volume\"\n[profiles.volume]\nkind = \"book\"\nfonts = { body = { latin = \"fonts/Alt.otf\", latin-license = \"fonts/LICENSE-SourceSerif4.md\" } }\n"
          _ <- assertGalleyAsUnchecked project ktav ["--publication", "publication.toml"]
          faces <- ktavFaces project
          nub [path | (path, _, _) <- faces] @?= ["fonts/Alt.otf"],
      posixCase "root_adr0777_a1_failing_ktav: the manifest check and a ktav that fails stop the galley before its folder is made" $
        checkedFixture True $ \project ktav -> do
          writeUtf8 (project </> "mode") "process-failed"
          (code, _, errs) <- golemAt project ["build", "--ktav", ktav, "--galley"]
          code @?= ExitFailure 1
          assertBool errs ("G08126" `isInfixOf` errs)
          doesDirectoryExist (project </> "build/galley") >>= (@?= False)
    ]
  where
    -- Windows refuses every build checked by ktav with G08126.
    posixCase name = testCase name . unless (os == "mingw32")
    secondFace = "fonts/Andika-Regular.ttf"
    -- the body and the code of the paragraph in two faces
    writeSecondFace project = do
      BS.readFile "../golem-font/test/fonts/Andika-Regular.ttf" >>= BS.writeFile (project </> secondFace)
      appendUtf8 (project </> "style.toml") ("\n[fonts.code]\nlatin = \"" <> secondFace <> "\"\n")
      writeUtf8 (project </> "chapters/01.gm") "Body and [code: code].\n"
    -- the manuscript of the fixtures of golem-preflight with its three open tickets
    writeRedlines project = do
      let fixture = "../golem-preflight/test/fixtures/redlines/open-kinds"
      BS.readFile "../golem-font/test/fonts/SourceHanSans-Regular_subset.otf" >>= BS.writeFile (project </> "fonts/ja.otf")
      style <- readUtf8 (project </> "style.toml")
      writeUtf8 (project </> "style.toml") (concatMap (\l -> (if "latin = " `isPrefixOf` l then "ja = \"fonts/ja.otf\"\n" else "") <> l <> "\n") (lines style))
      manifest <- readUtf8 (project </> "manifest.toml")
      writeUtf8 (project </> "manifest.toml") (T.unpack (T.replace "chapters/01.gm" "chapters/02.gm" (T.pack manifest)))
      createDirectoryIfMissing True (project </> ".golem/redlines")
      tickets <- listDirectory (fixture </> ".golem/redlines")
      forM_ ("chapters/02.gm" : map (".golem/redlines/" <>) tickets) $ \path -> BS.readFile (fixture </> path) >>= BS.writeFile (project </> path)
    writePrevious project = forM_ ["build/pdf/previous.pdf", "build/html/index.html", "build/galley/previous.pdf"] $ \path -> do
      createDirectoryIfMissing True (project </> takeDirectory path)
      writeUtf8 (project </> path) "previous"
    -- I3: build/ after the checked galley, whose folder has the files of the unchecked one
    assertGalleyAsUnchecked project ktav options = do
      (code, _, errs) <- golemAt project (["build", "--check-font-licenses", "--ktav", ktav, "--galley"] <> options)
      assertEqual errs ExitSuccess code
      asked <- ktavFaces project
      assertBool "ktav was asked" (not (null asked))
      tree <- treeOf (project </> "build")
      (uncheckedCode, _, uncheckedErrs) <- golemAt project (["build", "--galley"] <> options)
      assertEqual uncheckedErrs ExitSuccess uncheckedCode
      treeOf (project </> "build") >>= (@?= tree)
      pure tree

standaloneSvgTests :: TestTree
standaloneSvgTests =
  testGroup
    "standalone SVG"
    [ testCase "root ADR 0584 I1, I2, A1: path order and dimensions are independent of a manifest" $
        withSystemTempDirectory "golem-standalone-svg" $ \root -> do
          writeUtf8 (root </> "art.gm") "@path d=\"M 1 2 L 3 4\" unit=pt\n\n@path d=\"M 10 11 C 12 13 14 15 16 17\" unit=pt\n"
          let args = ["svg", "art.gm", "--width", "100pt", "--height", "60pt"]
          (before, svg, errors) <- golemAt root args
          assertEqual errors ExitSuccess before
          assertBool svg ("width=\"100pt\"" `isInfixOf` svg && "viewBox=\"0 0 100 60\"" `isInfixOf` svg)
          assertBool svg ("M 1 2" `isInfixOf` svg && "C 12 13 14 15 16 17" `isInfixOf` svg)
          case readSvg (TE.encodeUtf8 (T.pack svg)) of
            Left problem -> assertFailure (show problem)
            Right _ -> pure ()
          writeUtf8 (root </> "manifest.toml") "this file cannot be read as TOML"
          golemAt root args >>= (@?= (ExitSuccess, svg, "")),
      testCase "root ADR 0584 I2, I3, A1, A3: Emet dimensions, alternate text, and a positive hairline survive export" $
        withSystemTempDirectory "golem-standalone-svg" $ \root -> do
          writeUtf8 (root </> "art.emet") "import golem_host\n@block\npub art :: Drawing\nart = Drawing 100 60 \"Shapes < & >\" [Path Nothing (Just (layout::stroke :black 0.00002)) [layout::moveTo 1 2, layout::lineTo 10 20]]\n"
          writeUtf8 (root </> "paint.toml") "[color.swatches]\nblack = { cmyk = [0, 0, 0, 100] }\n"
          let args = ["svg", "art.emet", "--entry", "art", "--style", "paint.toml"]
          (code, svg, errors) <- golemAt root args
          assertEqual errors ExitSuccess code
          assertBool svg ("Shapes &lt; &amp; &gt;" `isInfixOf` svg)
          assertBool svg ("stroke-width=\"0.00002\"" `isInfixOf` svg)
          golemAt root (args <> ["-o", "out.svg"]) >>= (@?= (ExitSuccess, "", ""))
          readFile (root </> "out.svg") >>= (@?= svg)
          writeUtf8 (root </> "manifest.toml") "broken = ["
          writeUtf8 (root </> "style.toml") "ignored = ["
          golemAt root args >>= (@?= (ExitSuccess, svg, ""))
          golemAt root (args <> ["-o", "out.svg"]) >>= (@?= (ExitSuccess, "", ""))
          readFile (root </> "out.svg") >>= (@?= svg),
      testCase "root ADR 0584 I2, I3, A2: a radial gradient and its local transform round trip" $
        withSystemTempDirectory "golem-svg-gradient" $ \root -> do
          writeUtf8 (root </> "art.emet") "import golem_host\n@block\npub art :: Drawing\nart = Drawing 100 90 \"Gradient\" [Group (Translate 4 8) [Path (Just (GradientFill :focal)) Nothing [layout::moveTo 3 4, layout::curveTo 2 8 16 20 24 12, layout::closePath]]]\n"
          writeUtf8 (root </> "paint.toml") (unlines ["[color.swatches]", "black = { cmyk = [0, 0, 0, 100] }", "white = { cmyk = [0, 0, 0, 0] }", "[gradients.focal]", "kind = \"radial\"", "center = [\"10pt\", \"11pt\"]", "radius = \"12pt\"", "stops = [{ at = 0, color = \"black\" }, { at = 1, color = \"white\" }]"])
          (code, svg, errors) <- golemAt root ["svg", "art.emet", "--entry", "art", "--style", "paint.toml"]
          assertEqual errors ExitSuccess code
          forM_ ["matrix(1 0 0 1 4 8)", "<radialGradient", "gradientUnits=\"userSpaceOnUse\"", "cx=\"10\" cy=\"11\" r=\"12\"", "fill=\"url(#g-0-0-0)\""] $ \part ->
            assertBool svg (part `isInfixOf` svg)
          case readSvg (TE.encodeUtf8 (T.pack svg)) of
            Left problem -> assertFailure (show problem)
            Right _ -> pure (),
      testCase "root ADR 0584 I2, I3, A2: the SVG reader preserves both curved fills in their translated group" $
        withSystemTempDirectory "golem-svg-gradients" $ \root -> do
          writeUtf8 (root </> "art.emet") $
            unlines
              [ "import golem_host",
                "@block",
                "pub art :: Drawing",
                "art = Drawing 100 90 \"Curved gradients\" [",
                "  Group (Translate 4 8) [",
                "    Path (Just (GradientFill :axial)) Nothing [layout::moveTo 3 4, layout::curveTo 2 8 16 20 24 12, layout::closePath],",
                "    Path (Just (GradientFill :focal)) Nothing [layout::moveTo 45 4, layout::curveTo 42 8 56 20 64 12, layout::closePath]",
                "  ]",
                "]"
              ]
          writeUtf8 (root </> "paint.toml") $
            unlines
              [ "[color.swatches]",
                "black = { cmyk = [0, 0, 0, 100] }",
                "white = { cmyk = [0, 0, 0, 0] }",
                "[gradients.axial]",
                "kind = \"linear\"",
                "from = [\"0pt\", \"0pt\"]",
                "to = [\"24pt\", \"12pt\"]",
                "stops = [{ at = 0, color = \"black\" }, { at = 1, color = \"white\" }]",
                "[gradients.focal]",
                "kind = \"radial\"",
                "center = [\"55pt\", \"11pt\"]",
                "radius = \"12pt\"",
                "stops = [{ at = 0, color = \"white\" }, { at = 1, color = \"black\" }]"
              ]
          (code, svg, errors) <- golemAt root ["svg", "art.emet", "--entry", "art", "--style", "paint.toml"]
          assertEqual errors ExitSuccess code
          case readSvg (TE.encodeUtf8 (T.pack svg)) of
            Left problem -> assertFailure (show problem)
            Right drawing -> do
              let viewport = Svg.Matrix (4 / 3) 0 0 (4 / 3) 0 0
              Svg.svgSize drawing @?= (400 / 3, 120)
              case Svg.svgDrawing drawing of
                [Svg.DGroup outer Nothing [Svg.DGroup local Nothing [Svg.DPath linear first, Svg.DPath radial second]]] -> do
                  outer @?= viewport
                  local @?= Svg.Matrix 1 0 0 1 4 8
                  first @?= [Svg.MoveTo (3, 4), Svg.CurveTo (2, 8) (16, 20) (24, 12), Svg.ClosePath]
                  second @?= [Svg.MoveTo (45, 4), Svg.CurveTo (42, 8) (56, 20) (64, 12), Svg.ClosePath]
                  -- The reader resolves url(#...) into the referenced paint.
                  case (Svg.paGradient linear, Svg.paGradient radial) of
                    (Just (Svg.LinearGradient from to [(la, dark), (lb, light)]), Just (Svg.RadialGradient center radius [(ra, light'), (rb, dark')])) -> do
                      (from, to, center, radius) @?= ((0, 0), (24, 12), (55, 11), 12)
                      (la, lb, ra, rb) @?= (0, 1, 0, 1)
                      assertBool "the two stop colours differ" (dark /= light)
                      (dark, light) @?= (dark', light')
                    gradients -> assertFailure (show gradients)
                operations -> assertFailure (show operations),
      testCase "root ADR 0584 I1, I2, A1: a manuscript imports and places a local Emet drawing" $
        withSystemTempDirectory "golem-svg-source-import" $ \root -> do
          writeUtf8 (root </> "art.gm") "@import art.emet * as art\n\n@path d=\"M 1 2 L 3 4\" unit=pt\n\n@art.draw\n"
          writeUtf8 (root </> "art.emet") "import golem_host\n@block\npub draw :: Drawing\ndraw = Drawing 9 8 \"Imported figure\" [Path Nothing (Just (layout::stroke :black 1)) [layout::moveTo 5 6, layout::lineTo 8 9]]\n"
          writeUtf8 (root </> "paint.toml") "[color.swatches]\nblack = { cmyk = [0, 0, 0, 100] }\n"
          (code, svg, errors) <- golemAt root ["svg", "art.gm", "--width", "100pt", "--height", "60pt", "--style", "paint.toml"]
          assertEqual errors ExitSuccess code
          assertBool svg ("viewBox=\"0 0 100 60\"" `isInfixOf` svg)
          let (_, afterFirstPath) = T.breakOn "M 1 2" (T.pack svg)
          assertBool svg ("<desc>Imported figure</desc>" `T.isInfixOf` afterFirstPath && "M 5 6 L 8 9" `T.isInfixOf` afterFirstPath),
      testCase "root ADR 0584 I4: invalid export preserves the destination" $
        withSystemTempDirectory "golem-standalone-svg" $ \root -> do
          writeUtf8 (root </> "art.gm") "Body text.\n"
          writeUtf8 (root </> "art.emet") "import golem_host\n@block\npub text :: Blocks\ntext = []\n"
          writeUtf8 (root </> "out.svg") "previous"
          forM_
            [ ("art.gm", ["--width", "0pt", "--height", "60pt"]),
              ("art.gm", ["--width", "100pt", "--height", "60pt"]),
              ("art.emet", ["--entry", "text"]),
              ("art.emet", ["--entry", "missing"])
            ]
            $ \(source, flags) -> do
              (code, output, errors) <- golemAt root (["svg", source] <> flags <> ["-o", "out.svg", "--format", "json"])
              code @?= ExitFailure 1
              output @?= ""
              assertBool errors (source `isInfixOf` errors)
              readFile (root </> "out.svg") >>= (@?= "previous")
    ]

projectFigureSvgTests :: TestTree
projectFigureSvgTests =
  testGroup
    "project figure SVG"
    [ testCase "root ADR 0586 I1, I2, I3, A1, A2: figure references, intrinsic SVG and project order" $
        withSystemTempDirectory "golem-figure-svg" $ \root -> do
          writeFigureProject root
          writeUtf8 (root </> "a.gm") (drawingImport <> "@set first = 7\n\n" <> drawingFigure (Just "first") "" "@gallery.draw [= first]" <> "See [ref-number first].\n")
          writeUtf8 (root </> "b.gm") (drawingImport <> drawingFigure Nothing "" "@gallery.draw 11" <> drawingFigure (Just "last") "alt=\"Override < & >\"" "@gallery.glow 19" <> "See [ref-number last].\n")
          evaluated <- evaluateProject Dev root
          case evaluated of
            Left failure -> assertFailure (show (pfDiagnostics failure))
            Right result -> case evBook result of
              Nothing -> assertFailure (show (evDiagnostics result))
              Just book -> do
                let blocks = concatMap docBlocks (bookDocs book)
                    figures = [(label, fig) | Block _ label _ (FigureBlock fig) <- blocks]
                    references = [ref | Block _ _ _ (Paragraph _ inlines) <- blocks, Resolved _ _ ref _ <- inlines]
                map fst figures @?= [Just "first", Nothing, Just "last"]
                map (length . figCaption . snd) figures @?= [1, 1, 1]
                references @?= ["first", "last"]
                forM_ references $ \ref ->
                  assertBool (T.unpack ref) (isJust (Map.lookup ref (bookLabels book) >>= ltNumber))
          (code, svg, errors) <- golemAt root ["svg", "manifest.toml", "--figure", "last"]
          assertEqual errors ExitSuccess code
          forM_ ["viewBox=\"0 0 100 60\"", "<linearGradient", "x1=\"10\" y1=\"12\"", "<desc>Override &lt; &amp; &gt;</desc>", "M 19 2 C 2 8 16 20 24 12 Z"] $ \part ->
            assertBool svg (part `isInfixOf` svg)
          let (_, afterFirstPath) = T.breakOn "M 19 2" (T.pack svg)
          assertBool svg ("M 1 2 L 10 20" `T.isInfixOf` afterFirstPath)
          assertBool svg (not ("Caption" `isInfixOf` svg))
          case readSvg (TE.encodeUtf8 (T.pack svg)) of
            Left problem -> assertFailure (show problem)
            Right _ -> pure ()
          golemAt root ["svg", "manifest.toml", "--figures", "--out-dir", "svg"] >>= (@?= (ExitSuccess, "", ""))
          files <- listDirectory (root </> "svg")
          sort files @?= ["figure-0002.svg", "first.svg", "last.svg"]
          readFile (root </> "svg" </> "last.svg") >>= (@?= svg)
          golemAt root ["svg", "manifest.toml", "-o", "one.svg", "--figure", "last"] >>= (@?= (ExitSuccess, "", ""))
          readFile (root </> "one.svg") >>= (@?= svg)
          first <- readFile (root </> "svg" </> "first.svg")
          assertBool first ("<desc>Native alt</desc>" `isInfixOf` first && "M 7 2" `isInfixOf` first),
      testCase "root ADR 0586 I1, I4: malformed bodies and file arguments report their origins" $
        withSystemTempDirectory "golem-figure-svg" $ \root -> do
          writeFigureProject root
          let misplaced =
                [ ("@figure\n", "a.gm:3:"),
                  ("@figure\n:::\n@gallery.empty\n\n:::\n", "a.gm:5:"),
                  ("@figure\n:::\n@gallery.draw 7\n\n@gallery.draw 8\n\n:::\n", "a.gm:7:"),
                  (drawingFigure Nothing "page=1" "@gallery.draw 7", "a.gm:3:"),
                  (drawingFigure Nothing "web=\"fallback.svg\"" "@gallery.draw 7", "a.gm:3:")
                ]
          forM_ misplaced $ \(body, location) -> do
            writeUtf8 (root </> "a.gm") (drawingImport <> body)
            (code, _, errors) <- golemAt root ["svg", "manifest.toml", "--figures", "--out-dir", "svg"]
            assertEqual errors (ExitFailure 1) code
            assertBool errors (location `isInfixOf` errors)
            doesDirectoryExist (root </> "svg") >>= (@?= False),
      testCase "root ADR 0586 I2, I3, I4: unknown labels, both collision sites and unresolved colors preserve files" $
        withSystemTempDirectory "golem-figure-svg" $ \root -> do
          writeFigureProject root
          writeUtf8 (root </> "a.gm") (drawingImport <> drawingFigure (Just "figure-0002") "" "@gallery.draw 7")
          writeUtf8 (root </> "b.gm") (drawingImport <> drawingFigure Nothing "" "@gallery.draw 8")
          createDirectoryIfMissing True (root </> "svg")
          writeUtf8 (root </> "svg" </> "figure-0002.svg") "previous"
          let bulk = ["svg", "manifest.toml", "--figures", "--out-dir", "svg"]
              failed args sites = do
                (code, out, errors) <- golemAt root args
                assertEqual errors (ExitFailure 1) code
                out @?= ""
                forM_ sites $ \site -> assertBool errors (site `isInfixOf` errors)
                readFile (root </> "svg" </> "figure-0002.svg") >>= (@?= "previous")
          failed ["svg", "manifest.toml", "--figure", "unknown", "-o", "svg/figure-0002.svg"] ["manifest.toml", "unknown"]
          failed bulk ["a.gm:4:", "b.gm:3:", "figure-0002.svg"]
          writeUtf8 (root </> "style.toml") "[color.swatches]\nblack = { cmyk = [0, 0, 0, 100] }\n"
          failed bulk ["a.gm:6:"],
      testCase "root ADR 0586 I4: a failed atomic write preserves the destination" $
        withSystemTempDirectory "golem-figure-svg" $ \root -> do
          writeFigureProject root
          writeUtf8 (root </> "a.gm") (drawingImport <> drawingFigure (Just "figure") "" "@gallery.draw 7")
          let destination = root </> "svg" </> "figure.svg"
          createDirectoryIfMissing True destination
          writeUtf8 (destination </> "previous.txt") "previous"
          (code, out, errors) <- golemAt root ["svg", "manifest.toml", "--figures", "--out-dir", "svg"]
          assertEqual errors (ExitFailure 1) code
          out @?= ""
          assertBool errors ("svg/figure.svg" `isInfixOf` errors)
          readFile (destination </> "previous.txt") >>= (@?= "previous")
          listDirectory (root </> "svg") >>= (@?= ["figure.svg"])
    ]

writeFigureProject :: FilePath -> IO ()
writeFigureProject root = do
  writeUtf8 (root </> "manifest.toml") (manifestWith ["a.gm", "b.gm"])
  writeUtf8 (root </> "a.gm") "One.\n"
  writeUtf8 (root </> "b.gm") "Two.\n"
  writeUtf8 (root </> "gallery.emet") $
    unlines
      [ "import golem_host",
        "@block",
        "pub draw :: Rat -> Drawing",
        "draw x = drawAt x (:ink)",
        "@block",
        "pub glow :: Rat -> Drawing",
        "glow x = drawAt x (:glow)",
        "drawAt :: Rat -> Symbol -> Drawing",
        "drawAt x gradient = Drawing 100 60 \"Native alt\" [Path (Just (GradientFill gradient)) Nothing [layout::moveTo x 2, layout::curveTo 2 8 16 20 24 12, layout::closePath], Path Nothing (Just (layout::stroke (:black) 0.125)) [layout::moveTo 1 2, layout::lineTo 10 20]]",
        "@block",
        "pub empty :: Blocks",
        "empty = []"
      ]
  writeUtf8 (root </> "style.toml") $
    unlines
      [ "[figures]",
        "number = \"Figure {n}\"",
        "[color.swatches]",
        "black = { cmyk = [0, 0, 0, 100] }",
        "white = { cmyk = [0, 0, 0, 0] }",
        "[gradients.ink]",
        "kind = \"linear\"",
        "from = [\"0pt\", \"0pt\"]",
        "to = [\"100pt\", \"60pt\"]",
        "stops = [{ at = 0, color = \"black\" }, { at = 1, color = \"white\" }]",
        "[gradients.glow]",
        "kind = \"linear\"",
        "from = [\"10pt\", \"12pt\"]",
        "to = [\"90pt\", \"30pt\"]",
        "stops = [{ at = 0, color = \"white\" }, { at = 1, color = \"black\" }]"
      ]

drawingImport :: String
drawingImport = "@import gallery.emet * as gallery\n\n"

drawingFigure :: Maybe String -> String -> String -> String
drawingFigure label args input =
  maybe "" (\name -> "@label " <> name <> "\n") label
    <> "@figure width=80mm "
    <> args
    <> "\n:::\n"
    <> input
    <> "\n\nCaption.\n:::\n\n"

aozoraTests :: TestTree
aozoraTests =
  testGroup
    "import aozora"
    [ testCase "root ADR 0541 I1, I3: import preserves both ruby forms and literal Golem punctuation" $
        withSystemTempDirectory "golem-aozora" $ \root -> do
          BS.writeFile (root </> "aozora.txt") (TE.encodeUtf8 "｜東京《とうきょう》と大阪《おおさか》[字]。\n次の行\n")
          (code, _, errors) <- golemAt root ["import", "aozora", "aozora.txt", "--output", "book.gm"]
          assertEqual errors ExitSuccess code
          got <- TE.decodeUtf8 <$> BS.readFile (root </> "book.gm")
          assertBool (T.unpack got) ("[ruby とうきょう: 東京]と[ruby おおさか: 大阪]\\[字\\]。" `T.isInfixOf` got)
          assertBool (T.unpack got) ("\\\n" `T.isInfixOf` got)
          (parsed, tree, diagnostics) <- golemAt root ["inspect", "book.gm", "--as", "ast"]
          assertEqual diagnostics ExitSuccess parsed
          forM_ ["ruby", "とうきょう", "東京", "おおさか", "大阪", "Escaped '['", "Text \"字\"", "Escaped ']'"] $ \part ->
            assertBool tree (part `isInfixOf` tree),
      testCase "root ADR 0541 I2: malformed input and an occupied output leave that path intact" $
        withSystemTempDirectory "golem-aozora" $ \root -> do
          BS.writeFile (root </> "aozora.txt") (TE.encodeUtf8 "一\n字［＃未対応］\n")
          (bad, _, message) <- golemAt root ["import", "aozora", "aozora.txt", "--output", "book.gm"]
          bad @?= ExitFailure 1
          assertBool message ("aozora.txt:2:2" `isInfixOf` message)
          doesFileExist (root </> "book.gm") >>= (@?= False)
          BS.writeFile (root </> "aozora.txt") (TE.encodeUtf8 "字。\n")
          BS.writeFile (root </> "book.gm") "existing"
          (occupied, _, _) <- golemAt root ["import", "aozora", "aozora.txt", "--output", "book.gm"]
          occupied @?= ExitFailure 1
          BS.readFile (root </> "book.gm") >>= (@?= "existing"),
      testCase "root ADR 0541 I1, I2: explicitly decode Shift_JIS and diagnose an invalid byte" $
        withSystemTempDirectory "golem-aozora" $ \root -> do
          BS.writeFile (root </> "aozora.txt") (BS.pack [0x82, 0xa0, 10])
          let args = ["import", "aozora", "aozora.txt", "--encoding", "shift-jis", "--output", "book.gm", "--mode", "prose"]
          (code, _, errors) <- golemAt root args
          assertEqual errors ExitSuccess code
          BS.readFile (root </> "book.gm") >>= (@?= TE.encodeUtf8 "あ\n")
          BS.writeFile (root </> "aozora.txt") (BS.pack [97, 0x82, 10])
          (bad, _, message) <- golemAt root args
          bad @?= ExitFailure 1
          assertBool message ("aozora.txt:1:2" `isInfixOf` message)
    ]

statsTests :: TestTree
statsTests =
  testGroup
    "Golem ADR 0355"
    [ testCase "ADR 0355 I1: inv1_grapheme_count: style boundaries, ruby base and emoji" $ project $ \run -> do
        plain <- run "e\x301\n" []
        styled <- run "e[lang en: \x301]\n" []
        styled @?= plain
        take 2 plain @?= ["本文文字数: 1", "ワード数: 1"]
        ruby <- run "[ruby reading: air]\n" []
        take 2 ruby @?= ["本文文字数: 3", "ワード数: 1"]
        family <- run "👨\x200d👩\x200d👧\x200d👦\n" (grid 1 1)
        take 2 family @?= ["本文文字数: 1", "ワード数: 0"]
        last family @?= pages 1 1 1,
      testCase "ADR 0355 I2: inv2_grid_lines: empty line, exact width, overflow and distinct paragraphs" $ project $ \run -> do
        forM_ [("a\n@blank-line\nb", 3), ("ab", 1), ("abc", 2), ("a\n\nb", 2)] $ \(source, count) -> do
          result <- run (source <> "\n") (grid 2 1)
          last result @?= pages count 2 1,
      testCase "ADR 0355 I3: inv3_grid_pages: default grid, empty, exact and overflow" $ project $ \run -> do
        let source = unlines (replicate 32 (replicate 40 'a' <> "\n"))
        empty <- run "" []
        empty @?= ["本文文字数: 0", "ワード数: 0", "組版後の行数: 0", pages 0 20 20]
        emptyGrid <- run "" (grid 40 32)
        last emptyGrid @?= pages 0 40 32
        oneOver <- run (replicate 41 'a' <> "\n") (grid 40 1)
        last oneOver @?= pages 2 40 1
        defaults <- run source []
        last defaults @?= pages 4 20 20
        exact <- run source (grid 40 32)
        last exact @?= pages 1 40 32
        overflow <- run (replicate 40 'a' <> "\n@blank-line\n" <> unlines (replicate 31 (replicate 40 'a' <> "\n"))) (grid 40 32)
        last overflow @?= pages 2 40 32,
      testCase "ADR 0355 I3: inv3_grid_pages: reject non-positive and non-integer dimensions" $
        withSystemTempDirectory "golem-stats" $ \root ->
          forM_ ["0", "-1", "0.5"] $ \value -> forM_ ["--chars-per-line", "--lines-per-page"] $ \flag -> do
            (invalid, _, _) <- golemAt root ["stats", flag, value]
            invalid @?= ExitFailure 2,
      testCase "ADR 0355 I4: inv4_independent_counts: dimensions affect only the estimate" $ project $ \run -> do
        first <- run "don't stop 42!\n" (grid 1 1)
        second <- run "don't stop 42!\n" (grid 40 32)
        take 3 first @?= take 3 second
        first !! 1 @?= "ワード数: 3"
        assertBool "grid pages differ" (last first /= last second),
      testCase "ADR 0355 I5: inv5_master_frame: sidenote is independent of the main text" $ project $ \run -> do
        plain <- run "ab\n" []
        beside <- run "ab[sidenote: xy]\n" []
        first <- run "abxy\n" []
        take 1 beside @?= take 1 plain
        take 1 plain @?= ["本文文字数: 2"]
        take 1 first @?= ["本文文字数: 4"]
        alone <- run "[sidenote: xy]\n" (grid 40 32)
        take 1 alone @?= ["本文文字数: 0"]
        last alone @?= pages 0 40 32
    ]
  where
    grid :: Int -> Int -> [String]
    grid c l = ["--chars-per-line", show c, "--lines-per-page", show l]
    pages :: Int -> Int -> Int -> String
    pages n c l = "換算ページ数: " <> show n <> " (" <> show c <> "字 × " <> show l <> "行)"
    project test = withSystemTempDirectory "golem-stats" $ \tmp -> do
      let root = tmp </> "book"
      (created, _, _) <- golemAt tmp ["new", "book", "--language", "en", "--no-fonts"]
      created @?= ExitSuccess
      font <- BL.readFile "../golem-font/test/fonts/SourceSansPro-Regular.otf"
      createDirectoryIfMissing True (root </> "fonts")
      BL.writeFile (root </> "fonts/SourceSerif4-Regular.otf") font
      appendUtf8 (root </> "style.toml") "\n[sidenotes]\nwidth = \"2zw\"\ngap = \"0.25zw\"\nmarker = \"none\"\n"
      test $ \source args -> do
        writeFiles root [("chapters/01.gm", source)]
        (status, out, err) <- golemAt root ("stats" : args)
        assertEqual err ExitSuccess status
        outputs <- filesUnder root
        assertBool "stats must not write a PDF" (not (any (".pdf" `isSuffixOf`) outputs))
        pure (lines out)

replTests :: TestTree
replTests =
  testGroup
    "Emet REPL (Golem ADR 0348)"
    [ testCase "root ADR 0348 I1, I3, I4: a pipe prints each complete value, including the final unterminated line" $
        runRepl "1 +\n2\n9" >>= (@?= (ExitSuccess, "3\n9\n", "")),
      testCase "root ADR 0348 I1: both input and displayed string can exceed 4096 bytes" $ do
        let literal = "\"" <> replicate 4097 'a' <> "\""
        runRepl literal >>= (@?= (ExitSuccess, literal <> "\n", "")),
      testCase "root ADR 0348 I5: 100000000 steps and 10000 frames succeed; one more fails and the next input gets a fresh budget" $ do
        (code, out, err) <-
          runRepl $
            unlines
              [ "discard :: List Int -> Nat",
                "discard xs = 7",
                "work :: Int -> Nat",
                "work n = discard (List.range 1 n)",
                "depth :: Int -> Int",
                "depth 0 = 0",
                "depth n = 1 + depth (n - 1)",
                "",
                "work 99999995",
                "work 99999996",
                "depth 9999",
                "depth 10000",
                "42"
              ]
        (code, lines out) @?= (ExitFailure 1, ["9999", "42"])
        assertBool err ("emet/" `isInfixOf` err),
      testCase "root ADR 0348 I6: a rejected import preserves public functions and does not expose private names" $
        withSystemTempDirectory "golem-repl" $ \dir -> do
          writeFiles dir [("double.emet", "pub twice :: Nat -> Nat\ntwice n = hidden n\nhidden :: Nat -> Nat\nhidden n = n + n\n")]
          (code, out, err) <- runReplAt dir "import \"double.emet\"\ntwice 3\nimport \"../outside.emet\"\nhidden 2\ntwice 4\n"
          (code, lines out) @?= (ExitFailure 1, ["6", "8"])
          assertBool err ("E03006" `isInfixOf` err || "G03003" `isInfixOf` err),
      testCase "root ADR 0348 I6: failed replacement leaves the checked definition callable" $ do
        (code, out, _) <- runRepl "twice :: Nat -> Nat\ntwice n = n + n\n\ntwice 3\ntwice :: Nat -> Nat\ntwice n = False\n\ntwice 4\n"
        (code, out) @?= (ExitFailure 1, "6\n8\n"),
      testCase "root ADR 0616 I6: the REPL sees the Golem library without an import line" $ do
        (code, out, err) <- runRepl "List.length (inline::text \"a\") + List.length (block::paragraph [])\n"
        (code, out, err) @?= (ExitSuccess, "2\n", ""),
      testCase "root ADR 0616 I6: a declaration of the REPL uses the aliases without an import line" $ do
        (code, out, err) <- runRepl "f :: Inlines\nf = inline::text \"a\"\n\nList.length f\n"
        (code, out, err) @?= (ExitSuccess, "1\n", ""),
      testCase "root ADR 0616 I6: import golem::inline written in the REPL is no error" $ do
        (code, out, err) <- runRepl "import golem::inline\nList.length (inline::text \"a\")\n"
        (code, out, err) @?= (ExitSuccess, "1\n", ""),
      testCase "root ADR 0733 I3: inline::text evaluates directly without being treated as a signature" $
        runRepl "inline::text \"hi\"\n" >>= (@?= (ExitSuccess, "<inlines>\n", "")),
      testCase "root ADR 0659 I1, ADR 0733 I3: import golem::inline with inline::text evaluates cleanly" $
        runRepl "import golem::inline\ninline::text \"hi\"\n" >>= (@?= (ExitSuccess, "<inlines>\n", "")),
      testCase "root ADR 0659 I1, ADR 0733 I3: import golem::inline and import golem::block tuple evaluates cleanly" $
        runRepl "import golem::inline\nimport golem::block\n(inline::text \"hi\", block::paragraph [])\n" >>= (@?= (ExitSuccess, "(<inlines>, <blocks>)\n", "")),
      testCase "root ADR 0659 I1, ADR 0733 I3: import golem::inline does not leak unqualified types into user expressions" $ do
        (code, out, err) <- runRepl "import golem::inline\nText \"hi\"\n"
        (code, out) @?= (ExitFailure 1, "")
        assertBool err ("emet/E02102" `isInfixOf` err),
      testCase "root ADR 0733 I3: typed declaration followed by call evaluates cleanly" $
        runRepl "f :: Nat -> Nat\nf x = x + 1\n\nf 41\n" >>= (@?= (ExitSuccess, "42\n", "")),
      testCase "root ADR 0616 I6: file::read in the REPL reports an error" $ do
        (code, out, err) <- runRepl "file::read \"x\"\n"
        (code, out) @?= (ExitFailure 1, "")
        assertBool err ("emet/" `isInfixOf` err || "E05101" `isInfixOf` err),
      testCase "root ADR 0616 I6: a file the REPL imports can use prelude types" $
        withSystemTempDirectory "golem-repl" $ \dir -> do
          writeFiles dir [("lib.emet", "pub hello :: Inlines\nhello = inline::text \"a\"\n")]
          (code, out, err) <- runReplAt dir "import \"lib.emet\"\nList.length hello\n"
          (code, out, err) @?= (ExitSuccess, "1\n", ""),
      testCase "root ADR 0348 I2: recover after a syntax error without consuming the next expression" $ do
        (code, out, err) <- runRepl "1 + )\n42\n"
        (code, out) @?= (ExitFailure 1, "42\n")
        assertBool err ("emet/" `isInfixOf` err),
      testCase "root ADR 0547 I2: an invalid expression reports an error and the REPL goes on" $ do
        (code, out, err) <- runRepl "unknownVar\n2\n"
        (code, out) @?= (ExitFailure 1, "2\n")
        assertBool err ("emet/" `isInfixOf` err),
      testCase "root ADR 0348 I1: a number is written exactly" $
        runRepl "1 / 3\n6 / 3\n1.5\n(1 / 2, [2 / 3])\n" >>= (@?= (ExitSuccess, "1/3\n2\n1.5\n(0.5, [2/3])\n", "")),
      testCase "root ADR 0348 I1: a function is written as <function>, also inside other values" $ do
        (code, out, err) <-
          runRepl $
            unlines
              [ "\\x -> x + 1",
                "List.reverse",
                "List.map",
                "compare",
                "Just",
                "f :: Nat -> Nat",
                "f x = x + 1",
                "",
                "f",
                "[f]",
                "(1, f)",
                "Just f"
              ]
        (code, lines out, err) @?= (ExitSuccess, replicate 6 "<function>" <> ["[<function>]", "(1, <function>)", "(Just <function>)"], ""),
      testCase "root ADR 0348 I1, I6: values of the data types of the session and of an imported file" $
        withSystemTempDirectory "golem-repl" $ \dir -> do
          writeFiles dir [("fn/a.emet", "pub data Kind = Big | Small Nat\npub data P = P { x :: Nat }\n")]
          (code, out, err) <- runReplAt dir "import \"fn/a.emet\"\nSmall 3\n[Big, Small 1]\nP 3\nSmall\ndata K = A | B Nat Kind\n\nB 3 Big\n(1, [A])\nJust A\n"
          (code, lines out, err) @?= (ExitSuccess, ["(Small 3)", "[Big, (Small 1)]", "(P 3)", "<function>", "(B 3 Big)", "(1, [A])", "(Just A)"], ""),
      testCase "root ADR 0348 I3: a case of several lines is one expression" $
        runRepl "case True of {\n  True -> 1;\n  False -> 2\n}\n(1 +\n 2\n)\n5\n" >>= (@?= (ExitSuccess, "1\n3\n5\n", "")),
      testCase "root ADR 0348 I2: the place of an error is counted from the head of the input" $ do
        let place input = do
              (code, out, err) <- runRepl (input <> "42\n")
              assertEqual input (ExitFailure 1, "42\n") (code, out)
              pure (map (takeWhile (/= ':')) (lines err))
        place "zzz\n" >>= (@?= ["emet/E02102 [0,0)"])
        place "  zzz\n" >>= (@?= ["emet/E02102 [2,2)"])
        place "\"\29483\" ++ zzz\n" >>= (@?= ["emet/E02102 [9,9)"])
        place "1 +\n zzz\n" >>= (@?= ["emet/E02102 [5,5)"])
        -- emet gives no place in the input: the whole input
        place "1 / 0\n" >>= (@?= ["emet/E04103 [0,5)"])
        place "f :: Nat -> Nat\nf x = x\n\ng :: Nat\ng = zzz\n\n" >>= (@?= ["emet/E02102 [13,13)"]),
      testCase "root ADR 0755 I1, I4: CRLF lines, declarations, and blank lines match LF output" $
        withSystemTempDirectory "golem-repl" $ \dir -> do
          BS.writeFile (dir </> "lib.emet") "pub hello :: Inlines\nhello = inline::text \"a\"\n"
          forM_
            [ ("expr", "1 + 2\n", "1 + 2\r\n", (ExitSuccess, "3\n", "")),
              ("blank", "\n", "\r\n", (ExitSuccess, "", "")),
              ("decl", "f :: Nat -> Nat\nf x = x + 1\n\nf 41\n", "f :: Nat -> Nat\r\nf x = x + 1\r\n\r\nf 41\r\n", (ExitSuccess, "42\n", "")),
              ("import", "import \"lib.emet\"\n", "import \"lib.emet\"\r\n", (ExitSuccess, "", "")),
              ("import-call", "import \"lib.emet\"\nList.length hello\n", "import \"lib.emet\"\r\nList.length hello\r\n", (ExitSuccess, "1\n", "")),
              ("no-eol", "9", "9", (ExitSuccess, "9\n", ""))
            ]
            $ \(label, lfInput, crlfInput, expected) -> do
              lfRes <- runReplBytesAt dir lfInput
              crlfRes <- runReplBytesAt dir crlfInput
              assertEqual (label <> " LF") expected lfRes
              assertEqual (label <> " CRLF == LF") lfRes crlfRes
          let longExpr = "\"" <> BS.replicate 4093 97 <> "\""
          longLf <- runReplBytesAt dir (longExpr <> "\n")
          longCrlf <- runReplBytesAt dir (longExpr <> "\r\n")
          assertEqual "chunk boundary CRLF == LF" longLf longCrlf
          assertEqual "chunk boundary LF" (ExitSuccess, B8.unpack longExpr <> "\n", "") longLf,
      testCase "root ADR 0755 I2, I3: non-CRLF CR bytes fail with emet/E01001"
        $ forM_
          [ ("double-cr-before-lf", "1 + 2\r\r\n"),
            ("cr-in-string", "\"a\rb\"\n"),
            ("cr-in-expr", "1 +\r2\n"),
            ("bare-cr-at-eof", "9\r")
          ]
        $ \(label, input) -> do
          (code, out, err) <- runReplBytes input
          assertEqual (label <> " exit/stdout") (ExitFailure 1, "") (code, out)
          assertBool (label <> " stderr: " <> err) ("emet/E01001" `isInfixOf` err),
      testCase "root ADR 0755 I5: importing a CRLF emet file fails with emet/E01001" $
        withSystemTempDirectory "golem-repl" $ \dir -> do
          BS.writeFile (dir </> "crlf.emet") "pub answer :: Nat\r\nanswer = 42\r\n"
          (code, out, err) <- runReplBytesAt dir "import \"crlf.emet\"\n"
          (code, out) @?= (ExitFailure 1, "")
          assertBool err ("emet/E01001" `isInfixOf` err)
    ]
  where
    runRepl input = runReplBytes (TE.encodeUtf8 (T.pack input))
    runReplAt dir input = runReplBytesAt dir (TE.encodeUtf8 (T.pack input))
    runReplBytes input = withSystemTempDirectory "golem-repl" $ \dir -> runReplBytesAt dir input
    runReplBytesAt dir input =
      let cp = (proc "golem" ["repl", "emet"]) {cwd = Just dir, std_in = CreatePipe, std_out = CreatePipe, std_err = CreatePipe}
       in withCreateProcess cp $ \mIn mOut mErr ph -> case (mIn, mOut, mErr) of
            (Just hIn, Just hOut, Just hErr) -> do
              -- Send raw bytes so Windows text-mode stdin does not rewrite LF/CRLF (root ADR 0755).
              hSetBinaryMode hIn True
              outVar <- newEmptyMVar
              errVar <- newEmptyMVar
              _ <- forkIO (hGetContents hOut >>= \s -> evaluate (length s) >> putMVar outVar s)
              _ <- forkIO (hGetContents hErr >>= \s -> evaluate (length s) >> putMVar errVar s)
              BS.hPut hIn input `finally` hClose hIn
              out <- takeMVar outVar
              err <- takeMVar errVar
              code <- waitForProcess ph
              pure (code, out, err)
            _ -> assertFailure "expected pipes for golem repl emet"

-- ------------------------------------------------------------------ helpers

-- | Writes UTF-8 files, making their directories.
writeFiles :: FilePath -> [(FilePath, String)] -> IO ()
writeFiles dir = mapM_ $ \(p, c) -> do
  createDirectoryIfMissing True (takeDirectory (dir </> p))
  writeUtf8 (dir </> p) c

writeUtf8 :: FilePath -> String -> IO ()
writeUtf8 p c = BS.writeFile p (TE.encodeUtf8 (T.pack c))

appendUtf8 :: FilePath -> String -> IO ()
appendUtf8 p c = BS.appendFile p (TE.encodeUtf8 (T.pack c))

slashes :: String -> String
slashes = map (\c -> if c == '\\' then '/' else c)

readUtf8 :: FilePath -> IO String
readUtf8 p = T.unpack . TE.decodeUtf8 <$> BS.readFile p

-- | The line of putHuman that points to golem explain.
explainLine :: String -> String
explainLine code = "コードの説明は golem explain <コード> で表示できます（例: golem explain " <> code <> "）\n"

-- | Runs golem in a directory; exit code, stdout and stderr.
golemAt :: FilePath -> [String] -> IO (ExitCode, String, String)
golemAt dir args = readCreateProcessWithExitCode (proc "golem" args) {cwd = Just dir} ""

-- | Runs golem with the plugin cache (XDG_CACHE_HOME) in the given directory.
golemWithCache :: FilePath -> FilePath -> [String] -> IO (ExitCode, String, String)
golemWithCache cache dir args = do
  env <- getEnvironment
  let env' = ("XDG_CACHE_HOME", cache) : filter ((/= "XDG_CACHE_HOME") . fst) env
  readCreateProcessWithExitCode (proc "golem" args) {cwd = Just dir, env = Just env'} ""

-- | Every file under a directory, relative to it, sorted.
filesUnder :: FilePath -> IO [FilePath]
filesUnder root = sort <$> go ""
  where
    go rel = do
      names <- listDirectory (root </> rel)
      concat
        <$> mapM
          ( \n -> do
              let p = if null rel then n else rel <> "/" <> n
              isDir <- doesDirectoryExist (root </> p)
              if isDir then go p else pure [p]
          )
          names

-- | Runs golem in a directory; exit code and the bytes of stdout.
golemBytesAt :: FilePath -> [String] -> IO (ExitCode, BS.ByteString)
golemBytesAt dir args = do
  (_, Just hout, _, ph) <- createProcess (proc "golem" args) {cwd = Just dir, std_out = CreatePipe}
  out <- BS.hGetContents hout
  code <- waitForProcess ph
  pure (code, out)

{- | The leaves of the 'show' of a value: every run of digits, and the
pieces of every string literal between characters that are escaped.
-}
leaves :: String -> [T.Text]
leaves = \case
  [] -> []
  s@(c : _) | isDigit c -> let (d, r) = span isDigit s in T.pack d : leaves r
  s@('"' : _) | [(str, r)] <- (reads s :: [(String, String)]) -> map T.pack (filter (not . null) (splitEscaped str)) <> leaves r
  _ : r -> leaves r
  where
    splitEscaped str = case break (\x -> x `elem` ("\"\\" :: String) || x < ' ') str of
      (a, []) -> [a]
      (a, _ : r) -> a : splitEscaped r

-- | A project of two chapters, a.gm and b.gm (golem-cli ADR 0007).
twoChapters :: [(FilePath, String)]
twoChapters = [("manifest.toml", manifestWith ["a.gm", "b.gm"]), ("style.toml", ""), ("a.gm", "一章。\n"), ("b.gm", "二章。\n")]

manifestWith :: [T.Text] -> String
manifestWith chapters = T.unpack (manifestToml testManifest {tmChapters = chapters})

{- | Compare each command with literal source spans. In particular, do
not deduplicate or sort its diagnostics before checking them.
-}
headingLimitTests :: TestTree
headingLimitTests =
  testGroup
    "heading-limit"
    [ testCase ("H1/H2/C1: " <> scenario <> " " <> name) $
        withSystemTempDirectory "golem-heading" $ \dir -> do
          let manifest = T.replace "chapters = [\"a.gm\"]" ("chapters = " <> chapters) (manifestToml testManifest)
          writeFiles dir (("manifest.toml", T.unpack manifest) : [(file, T.unpack text) | (file, text) <- files])
          (exit, err) <- jsonResult <$> build (buildOptions dir mode Dev NoMarks False False)
          assertEqual (T.unpack err) (ExitFailure 1) exit
          let decoded = J.eitherDecodeStrict (TE.encodeUtf8 err) :: Either String [J.Value]
              spans = decoded >>= parseEither (mapM headingSpan)
          fmap concat spans @?= Right wanted
    | (scenario, chapters, files, wanted) <- scenarios,
      (name, mode) <- [("check", CheckOnly), ("build --target html", WriteTargets [TargetHtml] False)]
    ]
  where
    two file = [expected file 23 29 5, expected file 46 49 9]
    one file = [expected file 23 29 5]
    firstHeading = T.unlines (take 5 (T.lines headingLimitSource))
    importing = "@import shared.gm * as common\n"
    scenarios =
      [ ("identical files", "[\"a.gm\", \"b.gm\"]", [("a.gm", firstHeading), ("b.gm", firstHeading)], one "a.gm" <> one "b.gm"),
        ("single", "[\"a.gm\"]", [("a.gm", headingLimitSource)], two "a.gm"),
        ("nested", "[[\"a.gm\"]]", [("a.gm", headingLimitSource)], two "a.gm"),
        ("repeat", "[\"a.gm\", \"a.gm\"]", [("a.gm", headingLimitSource)], two "a.gm"),
        ("two", "[\"a.gm\", \"b.gm\"]", [("a.gm", headingLimitSource), ("b.gm", firstHeading)], two "a.gm" <> one "b.gm"),
        ("shared", "[\"a.gm\", \"b.gm\"]", [("a.gm", importing), ("b.gm", importing), ("shared.gm", firstHeading)], one "shared.gm"),
        ("chapter-import", "[\"a.gm\", \"shared.gm\"]", [("a.gm", importing), ("shared.gm", firstHeading)], one "shared.gm")
      ]
    headingSpan :: J.Value -> Parser [J.Value]
    headingSpan = J.withObject "diagnostic" $ \d -> do
      code <- d J..: "code"
      if code == ("G01012" :: T.Text) then pure <$> d J..: "span" else pure []
    expected :: T.Text -> Int -> Int -> Int -> J.Value
    expected file start end line = J.object ["file" J..= file, "start" J..= start, "end" J..= end, "line" J..= line, "column" J..= (7 :: Int)]

-- ------------------------------------------------------------------ golem new (golem-cli ADR 0003, ADR 0006)

newTests :: TestTree
newTests =
  testGroup
    "golem new (golem-cli ADR 0003)"
    [ testCase "root ADR 0829 I1, I4: --no-fonts writes the files of the template, with the output profile and its license document, and exits with 0" $ withSystemTempDirectory "golem-new" $ \tmp -> do
        (code, _, err) <- golemAt tmp ["new", "book", "--no-fonts"]
        assertEqual err ExitSuccess code
        files <- filesUnder (tmp </> "book")
        files @?= [".gitignore", "chapters/01.gm", "icc/JapanColor2011Coated.icc", "icc/LICENSE-JapanColor2011Coated.txt", "manifest.toml", "preflight.toml", "style.toml"],
      testCase "root ADR 0829: the help of golem new says that the default is for print" $ withSystemTempDirectory "golem-new" $ \tmp -> do
        (code, out, _) <- golemAt tmp ["new", "--help"]
        code @?= ExitSuccess
        assertBool out ("画面で読む本の雛形を作る（既定は印刷用で、塗り足しと出力インテントを設定する）" `isInfixOf` concatMap (dropWhile (== ' ')) (lines out)),
      testCase "Golem ADR 0327 S2: new --screen writes screen rules and no bleed" $ withSystemTempDirectory "golem-new" $ \tmp -> do
        (code, _, err) <- golemAt tmp ["new", "book", "--no-fonts", "--screen"]
        assertEqual err ExitSuccess code
        rules <- readUtf8 (tmp </> "book/preflight.toml")
        style <- readUtf8 (tmp </> "book/style.toml")
        rules @?= "based-on = \"screen\"\n"
        assertBool style (not ("bleed =" `isInfixOf` style))
        files <- filesUnder (tmp </> "book")
        files @?= [".gitignore", "chapters/01.gm", "manifest.toml", "preflight.toml", "style.toml"],
      testCase "--no-fonts names the Japanese font and its licence to place, with their URLs" $ withSystemTempDirectory "golem-new" $ \tmp -> do
        (_, _, err) <- golemAt tmp ["new", "book", "--no-fonts"]
        lines (slashes err)
          @?= [ "フォントを取得しませんでした。次のファイルを置いてください。",
                "  book/fonts/NotoSerifJP-Regular.otf (https://raw.githubusercontent.com/notofonts/noto-cjk/Serif2.003/Serif/SubsetOTF/JP/NotoSerifJP-Regular.otf)",
                "  book/fonts/LICENSE-NotoSerifJP.txt (https://raw.githubusercontent.com/notofonts/noto-cjk/Serif2.003/Serif/LICENSE)"
              ],
      testCase "--language en --no-fonts names the Latin font and its licence" $ withSystemTempDirectory "golem-new" $ \tmp -> do
        (_, _, err) <- golemAt tmp ["new", "book", "--language", "en", "--no-fonts"]
        lines (slashes err)
          @?= [ "フォントを取得しませんでした。次のファイルを置いてください。",
                "  book/fonts/SourceSerif4-Regular.otf (https://raw.githubusercontent.com/adobe-fonts/source-serif/4.005R/OTF/SourceSerif4-Regular.otf)",
                "  book/fonts/LICENSE-SourceSerif4.md (https://raw.githubusercontent.com/adobe-fonts/source-serif/4.005R/LICENSE.md)"
              ],
      testCase "the manifest is in the language of the template" $ withSystemTempDirectory "golem-new" $ \tmp -> do
        _ <- golemAt tmp ["new", "ja", "--no-fonts"]
        _ <- golemAt tmp ["new", "en", "--language", "en", "--no-fonts"]
        ja <- readUtf8 (tmp </> "ja/manifest.toml")
        en <- readUtf8 (tmp </> "en/manifest.toml")
        (filter ("language = " `isPrefixOf`) (lines ja), filter ("language = " `isPrefixOf`) (lines en))
          @?= (["language = \"ja\""], ["language = \"en\""]),
      testCase "the manifest writes paragraph-separator = \"line\" in [source] for ja and en (docs/adr/0193)" $ withSystemTempDirectory "golem-new" $ \tmp -> do
        _ <- golemAt tmp ["new", "ja", "--no-fonts"]
        _ <- golemAt tmp ["new", "en", "--language", "en", "--no-fonts"]
        let source = takeWhile (not . ("[" `isPrefixOf`)) . drop 1 . dropWhile (/= "[source]") . lines
        ja <- source <$> readUtf8 (tmp </> "ja/manifest.toml")
        en <- source <$> readUtf8 (tmp </> "en/manifest.toml")
        (filter (not . null) ja, filter (not . null) en) @?= (["paragraph-separator = \"line\""], ["paragraph-separator = \"line\""]),
      testCase "two projects get different ids" $ withSystemTempDirectory "golem-new" $ \tmp -> do
        _ <- golemAt tmp ["new", "a", "--no-fonts"]
        _ <- golemAt tmp ["new", "b", "--no-fonts"]
        a <- filter ("id = \"urn:uuid:" `isPrefixOf`) . lines <$> readUtf8 (tmp </> "a/manifest.toml")
        b <- filter ("id = \"urn:uuid:" `isPrefixOf`) . lines <$> readUtf8 (tmp </> "b/manifest.toml")
        map length a @?= [length ("id = \"urn:uuid:" :: String) + 36 + 1]
        assertBool (show (a, b)) (a /= b),
      testCase "preflight.toml is based on print, with a Japanese header for ja (golem-cli ADR 0006)" $ withSystemTempDirectory "golem-new" $ \tmp -> do
        _ <- golemAt tmp ["new", "book", "--no-fonts"]
        rules <- lines <$> readUtf8 (tmp </> "book/preflight.toml")
        take 4 rules
          @?= [ "# golem preflight の設定です（入稿の前の検査）。",
                "# 書かなかった値は based-on の設定から引き継ぎます。",
                "# 印刷所から設定のファイルを受け取ったら、このファイルをそれに置き換えます。",
                "based-on = \"print\""
              ],
      testCase "preflight.toml has an English header for en (golem-cli ADR 0006)" $ withSystemTempDirectory "golem-new" $ \tmp -> do
        _ <- golemAt tmp ["new", "book", "--language", "en", "--no-fonts"]
        rules <- lines <$> readUtf8 (tmp </> "book/preflight.toml")
        take 4 rules
          @?= [ "# The rules of golem preflight (the checks before handing off to the printer).",
                "# A value not written here comes from the rules of based-on.",
                "# When your printer gives you a file of rules, replace this file with it.",
                "based-on = \"print\""
              ],
      testCase "with the named font in place, golem check passes on the ja template" $ withSystemTempDirectory "golem-new" $ \tmp -> do
        _ <- golemAt tmp ["new", "book", "--no-fonts"]
        -- golem check looks for the font file and does not read it
        writeFiles (tmp </> "book") [("fonts/NotoSerifJP-Regular.otf", "font")]
        (code, _, err) <- golemAt (tmp </> "book") ["check"]
        (code, err) @?= (ExitSuccess, ""),
      testCase "with the named font in place, golem check passes on the en template" $ withSystemTempDirectory "golem-new" $ \tmp -> do
        _ <- golemAt tmp ["new", "book", "--language", "en", "--no-fonts"]
        writeFiles (tmp </> "book") [("fonts/SourceSerif4-Regular.otf", "font")]
        (code, _, err) <- golemAt (tmp </> "book") ["check"]
        (code, err) @?= (ExitSuccess, ""),
      testCase "the style.toml of the template has a bleed: 3mm for ja, 0.125in for en (golem-pdf ADR 0010)" $ withSystemTempDirectory "golem-new" $ \tmp -> do
        _ <- golemAt tmp ["new", "ja", "--no-fonts"]
        _ <- golemAt tmp ["new", "en", "--language", "en", "--no-fonts"]
        let bleedOf p = filter ("bleed = " `isPrefixOf`) . takeWhile (/= "") . drop 1 . dropWhile (/= "[page]") . lines <$> readUtf8 p
        ja <- bleedOf (tmp </> "ja/style.toml")
        en <- bleedOf (tmp </> "en/style.toml")
        (ja, en) @?= (["bleed = \"3mm\""], ["bleed = \"0.125in\""]),
      testCase "the en template builds a PDF with Japanese marks, without G07002 (golem-pdf ADR 0010)" $ withSystemTempDirectory "golem-new" $ \tmp -> do
        _ <- golemAt tmp ["new", "book", "--language", "en", "--no-fonts"]
        font <- BL.readFile "../golem-font/test/fonts/SourceSansPro-Regular.otf"
        createDirectoryIfMissing True (tmp </> "book/fonts")
        BL.writeFile (tmp </> "book/fonts/SourceSerif4-Regular.otf") font
        (code, _, err) <- golemAt (tmp </> "book") ["build", "--target", "pdf", "--marks", "japanese"]
        assertBool err (not ("G07002" `isInfixOf` err))
        assertEqual err ExitSuccess code
        pdfs <- filter (".pdf" `isSuffixOf`) <$> listDirectory (tmp </> "book/build/pdf")
        length pdfs @?= 1,
      -- docs/adr/0273
      testCase "I1, I7: a directory of other files gets the template: 0, and its files are left alone" $ withSystemTempDirectory "golem-new" $ \tmp -> do
        writeFiles tmp [("book/notes.txt", "mine")]
        (code, _, _) <- golemAt tmp ["new", "book", "--no-fonts"]
        code @?= ExitSuccess
        files <- filesUnder (tmp </> "book")
        files @?= [".gitignore", "chapters/01.gm", "icc/JapanColor2011Coated.icc", "icc/LICENSE-JapanColor2011Coated.txt", "manifest.toml", "notes.txt", "preflight.toml", "style.toml"]
        readUtf8 (tmp </> "book/notes.txt") >>= (@?= "mine"),
      testCase "I5: G03131 for each project file, nothing else" $ withSystemTempDirectory "golem-new" $ \tmp -> do
        writeFiles tmp [("book/manifest.toml", "x"), ("book/style.toml", "x"), ("book/preflight.toml", "x")]
        (code, _, err) <- golemAt tmp ["new", "book", "--no-fonts"]
        (code, slashes err)
          @?= ( ExitFailure 1,
                "book/manifest.toml:1:1: error[G03131]: プロジェクトのファイルがすでにあります: book/manifest.toml\n  | \n"
                  <> "book/style.toml:1:1: error[G03131]: プロジェクトのファイルがすでにあります: book/style.toml\n  | \n"
                  <> explainLine "G03131"
              ),
      testCase "I5: golem new . names the path without ./" $ withSystemTempDirectory "golem-new" $ \tmp -> do
        writeFiles tmp [("manifest.toml", "x")]
        (code, _, err) <- golemAt tmp ["new", ".", "--no-fonts"]
        (code, err) @?= (ExitFailure 1, "manifest.toml:1:1: error[G03131]: プロジェクトのファイルがすでにあります: manifest.toml\n  | \n" <> explainLine "G03131"),
      testCase "I5: G03132 for each taken path, in order" $ withSystemTempDirectory "golem-new" $ \tmp -> do
        writeFiles tmp [("book/preflight.toml", "x"), ("book/chapters/01.gm", "x")]
        (code, _, err) <- golemAt tmp ["new", "book", "--no-fonts"]
        (code, slashes err)
          @?= ( ExitFailure 1,
                "book/chapters/01.gm:1:1: error[G03132]: 雛形のファイルを書くパスに、すでにエントリがあります: book/chapters/01.gm\n  | \n"
                  <> "book/preflight.toml:1:1: error[G03132]: 雛形のファイルを書くパスに、すでにエントリがあります: book/preflight.toml\n  | \n"
                  <> explainLine "G03132"
              )
        filesUnder (tmp </> "book") >>= (@?= ["chapters/01.gm", "preflight.toml"]),
      testCase "I5: G03133 for an argument that is a file, without an exception" $ withSystemTempDirectory "golem-new" $ \tmp -> do
        writeFiles tmp [("afile", "x")]
        (code, _, err) <- golemAt tmp ["new", "afile", "--no-fonts"]
        (code, slashes err) @?= (ExitFailure 1, "afile:1:1: error[G03133]: ディレクトリではありません: afile\n  | \n" <> explainLine "G03133")
        (code', _, err') <- golemAt tmp ["new", "afile/book", "--no-fonts"]
        (code', slashes err') @?= (ExitFailure 1, "afile/book:1:1: error[G03133]: ディレクトリではありません: afile/book\n  | \n" <> explainLine "G03133"),
      testCase "I5: G03134 for an existing .gitignore, which is left alone: 0" $ withSystemTempDirectory "golem-new" $ \tmp -> do
        writeFiles tmp [("book/.gitignore", "node_modules/\n")]
        (code, _, err) <- golemAt tmp ["new", "book", "--no-fonts"]
        code @?= ExitSuccess
        take 3 (lines (slashes err))
          @?= [ "book/.gitignore:1:1: notice[G03134]: .gitignore がすでにあるので書きませんでした。build/ を除外してください: book/.gitignore",
                "  | ",
                init (explainLine "G03134")
              ]
        readUtf8 (tmp </> "book/.gitignore") >>= (@?= "node_modules/\n")
    ]

{- | The template of golem new, with a font in place of the one it names,
builds every target without a diagnostic, notices included: the first
output that a user sees is not a warning. The smoke check of a release
checks the same with the fonts that golem new fetches
(docs/adr/0080-release-smoke-checks-diagnostics.md).

The ja template gets the very font that golem new fetches: the Noto Serif
JP of the kanikosen fixture has the SHA-256 of templateFonts. The Source
Serif 4 of the en template is not in the repository; the Source Sans Pro of
the tests has every glyph of its text, which G08100 checks.
-}
templateBuildTests :: TestTree
templateBuildTests =
  testGroup
    "the template builds without diagnostics (docs/adr/0080)"
    [ testCase tag $ withSystemTempDirectory "golem-new" $ \tmp -> do
        _ <- golemAt tmp (["new", "book", "--no-fonts"] <> language)
        font <- BL.readFile testFont
        createDirectoryIfMissing True (tmp </> "book/fonts")
        BL.writeFile (tmp </> "book/fonts" </> templateFont) font
        (code, _, err) <- golemAt (tmp </> "book") ["build", "--format", "json"]
        (code, err) @?= (ExitSuccess, "[]\n")
        forM_ ["html", "epub", "text", "pdf"] $ \t ->
          listDirectory (tmp </> "book/build" </> t) >>= assertBool ("no " <> t <> " output") . not . null
    | (tag, language, templateFont, testFont) <-
        [ ("ja", [], "NotoSerifJP-Regular.otf", "../../samples/kanikosen/fonts/NotoSerifJP-Regular.otf"),
          ("en", ["--language", "en"], "SourceSerif4-Regular.otf", "../golem-font/test/fonts/SourceSansPro-Regular.otf")
        ]
    ]

-- | The path of @table is positional; src= is G02252 (ADR 0343).
tablePathTests :: TestTree
tablePathTests =
  testGroup
    "the path of @table as the first argument (docs/adr/0184, ADR 0343)"
    [ testCase "golem build accepts @table data/t.csv and rejects @table src=data/t.csv with G02252" $ withSystemTempDirectory "golem-table" $ \tmp -> do
        -- one project for both, as golem new gives each project its own identifier
        _ <- golemAt tmp ["new", "book", "--language", "en", "--no-fonts"]
        font <- BL.readFile "../golem-font/test/fonts/SourceSansPro-Regular.otf"
        createDirectoryIfMissing True (tmp </> "book/fonts")
        BL.writeFile (tmp </> "book/fonts/SourceSerif4-Regular.otf") font
        chapter <- readUtf8 (tmp </> "book/chapters/01.gm")
        let buildWith line = do
              writeFiles (tmp </> "book") [("chapters/01.gm", chapter <> "\n" <> line <> "\n"), ("data/t.csv", "Name,Size\nA,1\nB,2\n")]
              (code, _, err) <- golemAt (tmp </> "book") ["build", "--format", "json"]
              pure (code, err)
        (pcode, perr) <- buildWith "@table data/t.csv"
        pcode @?= ExitSuccess
        perr @?= "[]\n"
        files <- filesUnder (tmp </> "book/build")
        forM_ ["html", "epub", "text", "pdf"] $ \t ->
          assertBool ("no " <> t <> " output") (any ((t <> "/") `isPrefixOf`) files)
        (kcode, kerr) <- buildWith "@table src=data/t.csv"
        kcode @?= ExitFailure 1
        assertBool kerr ("G02252" `isInfixOf` kerr)
    ]

-- ------------------------------------------------------------------ golem inspect (golem-cli ADR 0001)

inspectTests :: TestTree
inspectTests =
  testGroup
    "golem inspect (golem-cli ADR 0001)"
    [ testCase "the CST is the default, on stdout" $ withSystemTempDirectory "golem-inspect" $ \tmp -> do
        writeFiles tmp [("a.gm", "本文。\n")]
        (code, out, err) <- golemAt tmp ["inspect", "a.gm"]
        (code, err) @?= (ExitSuccess, "")
        lines out
          @?= [ "NFile@0..10",
                "  NParagraph@0..10",
                "    KWhitespace@0..0 \"\"",
                "    KText@0..9 \"本文。\"",
                "    KNewline@9..10 \"\\n\"",
                "    KWhitespace@10..10 \"\""
              ],
      testCase "root ADR 0784 I10: the manifest does not change how golem fmt and golem inspect --as ast read a file" $ do
        let source = "式 [math:K[X] ] と $5。\n\n@math\n```tex\nx\n```\n\n```math\ny\n```\n\n[math: [0,1)]\n"
            good = "式 [math:K[X] ] と $5。\n\n@math\n```tex\nx\n```\n"
            manifest extra = "chapters = [\"a.gm\"]\n\n[metadata]\nid = \"urn:uuid:01234567-89ab-4def-8123-456789abcdef\"\ntitle = \"書名\"\nlanguage = \"ja\"\ndate = 2026-01-01\n" <> extra
            outputs files = withSystemTempDirectory "golem-math-manifest" $ \tmp -> do
              writeFiles tmp ([("a.gm", source), ("b.gm", good)] <> files)
              trees <- mapM (\f -> golemAt tmp ["inspect", f, "--as", "ast"]) ["a.gm", "b.gm"]
              (code, _, err) <- golemAt tmp ["fmt", "b.gm"]
              formattedText <- BS.readFile (tmp </> "b.gm")
              pure (trees, code, err, formattedText)
        without <- outputs []
        forM_ [manifest "", manifest "\n[syntax]\nmath = true\n", manifest "\n[syntax]\nmath = false\n"] $ \m -> do
          with <- outputs [("manifest.toml", m)]
          with @?= without
        let (_, _, _, formattedText) = without
        assertBool (show formattedText) (TE.encodeUtf8 "[math: K[X]] と $5" `BS.isInfixOf` formattedText),
      testCase "--as cst is the default" $ withSystemTempDirectory "golem-inspect" $ \tmp -> do
        writeFiles tmp [("a.gm", "# 見出し\n\n本文。\n")]
        (_, byDefault, _) <- golemAt tmp ["inspect", "a.gm"]
        (code, cst, _) <- golemAt tmp ["inspect", "a.gm", "--as", "cst"]
        code @?= ExitSuccess
        cst @?= byDefault,
      -- docs/adr ADR 0031
      testCase "--cst, --ast and --ir are no options: a usage error, 2" $ withSystemTempDirectory "golem-inspect" $ \tmp -> do
        writeFiles tmp [("a.gm", "本文。\n")]
        forM_ ["--cst", "--ast", "--ir"] $ \flag -> do
          (code, _, _) <- golemAt tmp ["inspect", "a.gm", flag]
          code @?= ExitFailure 2,
      testCase "--as ast shows the AST of the file as a tree" $ withSystemTempDirectory "golem-inspect" $ \tmp -> do
        writeFiles tmp [("a.gm", "本文。\n")]
        (code, out, _) <- golemAt tmp ["inspect", "a.gm", "--as", "ast"]
        code @?= ExitSuccess
        assertBool out ("File" `isPrefixOf` out && "Paragraph" `isInfixOf` out && "本文。" `isInfixOf` out && not ("SrcSpan" `isInfixOf` out)),
      testCase "syntax errors are written as the other commands write them, with 1 (golem-cli ADR 0007)" $ withSystemTempDirectory "golem-inspect" $ \tmp -> do
        writeFiles tmp [("a.gm", "[strong: x\n")]
        (code, out, err) <- golemAt tmp ["inspect", "a.gm"]
        code @?= ExitFailure 1
        assertBool out ("NFile@" `isPrefixOf` out)
        assertBool err ("a.gm:2:1: error[G01017]: " `isPrefixOf` err && "golem explain" `isInfixOf` err && not ("Diagnostic {" `isInfixOf` err))
        (code', out', _) <- golemAt tmp ["inspect", "a.gm", "--as", "ast"]
        code' @?= ExitFailure 1
        assertBool out' ("File" `isPrefixOf` out'),
      testCase "a file that is not there is G03002 (golem-cli ADR 0007)" $ withSystemTempDirectory "golem-inspect" $ \tmp -> do
        (code, out, err) <- golemAt tmp ["inspect", "nope.gm"]
        (code, out) @?= (ExitFailure 1, "")
        take 1 (lines err) @?= ["nope.gm:1:1: error[G03002]: ファイルがありません: nope.gm"]
        assertBool err (not ("withBinaryFile" `isInfixOf` err) && not ("backtrace" `isInfixOf` err)),
      testCase "a directory is G03002 (golem-cli ADR 0007)" $ withSystemTempDirectory "golem-inspect" $ \tmp -> do
        createDirectoryIfMissing True (tmp </> "d.gm")
        (code, _, err) <- golemAt tmp ["inspect", "d.gm"]
        code @?= ExitFailure 1
        assertBool err ("error[G03002]" `isInfixOf` err),
      testCase "a file that is not UTF-8 is G01001 in the human format (golem-cli ADR 0007)" $ withSystemTempDirectory "golem-inspect" $ \tmp -> do
        BS.writeFile (tmp </> "b.gm") (BS.pack [0x61, 0xff, 0x0a])
        (code, _, err) <- golemAt tmp ["inspect", "b.gm"]
        code @?= ExitFailure 1
        assertBool err ("b.gm:1:2: error[G01001]: " `isPrefixOf` err),
      testCase "--as ir shows the document of the file, without the CBOR line (golem-cli ADR 0007)" $ withSystemTempDirectory "golem-inspect" $ \tmp -> do
        writeFiles tmp twoChapters
        (code, out, err) <- golemAt tmp ["inspect", "b.gm", "--as", "ir"]
        (code, err) @?= (ExitSuccess, "")
        assertBool out ("Document" `isPrefixOf` out && "二章" `isInfixOf` out && not ("一章" `isInfixOf` out) && not ("CBOR:" `isInfixOf` out))
        (_, dotted, _) <- golemAt tmp ["inspect", "./b.gm", "--as", "ir"]
        dotted @?= out,
      testCase "--as ir of a file that is not a chapter evaluates it in the project (golem-cli ADR 0007)" $ withSystemTempDirectory "golem-inspect" $ \tmp -> do
        writeFiles tmp (twoChapters <> [("c.gm", "三章の[style note: 注]。\n"), ("style.toml", "[character-styles.note]\n")])
        (code, out, err) <- golemAt tmp ["inspect", "c.gm", "--as", "ir"]
        (code, err) @?= (ExitSuccess, "")
        assertBool out ("三章" `isInfixOf` out && "CharStyle" `isInfixOf` out && "\"note\"" `isInfixOf` out)
        e <- evaluateProject Dev tmp >>= either (const (assertFailure "project")) pure
        let used = [n | FileId n <- Map.keys (projectSources (evProject e))]
            docFile = [read (takeWhile isDigit rest) :: Int | l <- lines out, Just rest <- [stripPrefix "docFile = FileId " (dropWhile (== ' ') l)]]
        assertBool (show (docFile, used)) (length docFile == 1 && all (> maximum used) docFile),
      testCase "the errors of the other chapters are not written for a file that is not a chapter (golem-cli ADR 0007)" $ withSystemTempDirectory "golem-inspect" $ \tmp -> do
        writeFiles tmp (twoChapters <> [("a.gm", "一章の[nosuch: x]。\n"), ("c.gm", "三章。\n")])
        (code, _, err) <- golemAt tmp ["inspect", "c.gm", "--as", "ir"]
        (code, err) @?= (ExitSuccess, ""),
      testCase "the errors of a file that is not a chapter (golem-cli ADR 0007)" $ withSystemTempDirectory "golem-inspect" $ \tmp -> do
        writeFiles tmp (twoChapters <> [("c.gm", "三章の[nosuch: x]。\n")])
        (code, out, err) <- golemAt tmp ["inspect", "c.gm", "--as", "ir"]
        code @?= ExitFailure 1
        assertBool err ("c.gm:1:" `isPrefixOf` err && "error[G02022]" `isInfixOf` err)
        assertBool out ("Document" `isPrefixOf` out),
      testCase "--as ir without manifest.toml evaluates the file alone (golem-cli ADR 0007)" $ withSystemTempDirectory "golem-inspect" $ \tmp -> do
        writeFiles tmp [("x.gm", "単独。\n")]
        (code, out, err) <- golemAt tmp ["inspect", "x.gm", "--as", "ir"]
        (code, err) @?= (ExitSuccess, "")
        assertBool out ("Document" `isPrefixOf` out && "単独。" `isInfixOf` out),
      testCase "--as ir of a project that cannot be loaded writes its errors and nothing else (golem-cli ADR 0007)" $ withSystemTempDirectory "golem-inspect" $ \tmp -> do
        writeFiles tmp (twoChapters <> [("style.toml", "[page\n")])
        (code, out, err) <- golemAt tmp ["inspect", "b.gm", "--as", "ir"]
        (code, out) @?= (ExitFailure 1, "")
        assertBool err ("style.toml:" `isInfixOf` err && "error[" `isInfixOf` err),
      testCase "--as ir of a chapter writes the errors of the project (golem-cli ADR 0007)" $ withSystemTempDirectory "golem-inspect" $ \tmp -> do
        writeFiles tmp (twoChapters <> [("a.gm", "一章の[ref-title nolabel]。\n")])
        (code, out, err) <- golemAt tmp ["inspect", "b.gm", "--as", "ir"]
        code @?= ExitFailure 1
        assertBool err ("error[G04003]" `isInfixOf` err)
        assertBool out ("二章" `isInfixOf` out),
      testCase "--as cbor writes the CBOR of the document (golem-cli ADR 0007)" $ withSystemTempDirectory "golem-inspect" $ \tmp -> do
        writeFiles tmp twoChapters
        (code, out) <- golemBytesAt tmp ["inspect", "b.gm", "--as", "cbor"]
        code @?= ExitSuccess
        e <- evaluateProject Dev tmp >>= either (const (assertFailure "project")) pure
        let docs = [encodeDocument (erDocument r) | (fid, sf) <- Map.toList (projectSources (evProject e)), sfPath sf == "b.gm", Just r <- [Map.lookup fid (evResults e)]]
        docs @?= [out],
      testCase "the AST and the IR of a fixture are read as trees, with every leaf in them (golem-cli ADR 0007)" $ do
        e <- evaluateProject Dev "../../examples/driver/sample" >>= either (assertFailure . show . map diagMessage . pfDiagnostics) pure
        let shown =
              [show (sfAst sf) | sf <- Map.elems (projectSources (evProject e))]
                <> [show (erDocument r) | r <- Map.elems (evResults e)]
        assertBool (show (length shown)) (length shown >= 4)
        mapM_
          ( \s -> do
              let t = showTree (FileId 1) s
              assertBool (take 200 s) (length s <= 100 || T.unpack t /= s)
              mapM_ (\leaf -> assertBool (T.unpack leaf) (leaf `T.isInfixOf` t)) (leaves s)
          )
          shown,
      testCase "--as with an unknown value is a usage error" $ withSystemTempDirectory "golem-inspect" $ \tmp -> do
        writeFiles tmp [("a.gm", "本文。\n")]
        (code, _, _) <- golemAt tmp ["inspect", "a.gm", "--as", "nope"]
        code @?= ExitFailure 2
    ]

-- ------------------------------------------------------------------ golem fmt over the project (golem-fmt ADR 0001)

-- | A project of two chapters; the second has two blank lines too many and trailing spaces.
fmtProject :: [(FilePath, String)]
fmtProject =
  [ ("manifest.toml", manifestWith ["chapters/01.gm", "chapters/02.gm"]),
    ("chapters/01.gm", "# はじめに\n\n本文。\n"),
    ("chapters/02.gm", "# 次に\n\n\n\n本文。  \n")
  ]

fmtTests :: TestTree
fmtTests =
  testGroup
    "golem fmt over the project (golem-fmt ADR 0001)"
    [ testCase "Golem ADR 0339 I3: lint shows boundary info without verbose and obeys silence-info" $ withSystemTempDirectory "golem-lint-comment" $ \tmp -> do
        let chapter = "[strong%%注%%: 本文]\n"
            manifest = manifestWith ["chapter.gm"]
        writeFiles tmp [("manifest.toml", manifest), ("chapter.gm", chapter)]
        (_, _, shown) <- golemAt tmp ["lint"]
        assertBool shown ("G05100" `isInfixOf` shown)
        writeFiles tmp [("manifest.toml", manifest <> "\n[diagnostics]\nsilence-info = [\"G05100\"]\n")]
        (_, _, hidden) <- golemAt tmp ["lint"]
        assertBool hidden (not ("G05100" `isInfixOf` hidden)),
      testCase "Golem ADR 0339 I5: no-argument fmt recovers paths but does not rewrite quote errors" $ withSystemTempDirectory "golem-fmt" $ \tmp -> do
        let bad = "[f key=x%%注%% other=%%=注記%%]\n"
        writeFiles tmp [("manifest.toml", manifestWith ["chapters/01.gm", "chapters/02.gm"]), ("chapters/01.gm", bad), ("chapters/02.gm", "本文。  \n")]
        (code, _, err) <- golemAt tmp ["fmt"]
        code @?= ExitFailure 1
        assertBool err ("G01102" `isInfixOf` err)
        readUtf8 (tmp </> "chapters/01.gm") >>= (@?= bad)
        readUtf8 (tmp </> "chapters/02.gm") >>= (@?= "本文。\n"),
      testCase "--check names only the unformatted chapter on stdout and exits with 1" $ withSystemTempDirectory "golem-fmt" $ \tmp -> do
        writeFiles tmp fmtProject
        (code, out, _) <- golemAt tmp ["fmt", "--check"]
        (code, out) @?= (ExitFailure 1, "chapters/02.gm\n"),
      testCase "--check leaves the file as it was" $ withSystemTempDirectory "golem-fmt" $ \tmp -> do
        writeFiles tmp fmtProject
        _ <- golemAt tmp ["fmt", "--check"]
        readUtf8 (tmp </> "chapters/02.gm") >>= (@?= "# 次に\n\n\n\n本文。  \n"),
      testCase "without --check, every chapter of the manifest is formatted in place and the exit code is 0" $ withSystemTempDirectory "golem-fmt" $ \tmp -> do
        writeFiles tmp fmtProject
        (code, out, err) <- golemAt tmp ["fmt"]
        (code, out, err) @?= (ExitSuccess, "", "")
        readUtf8 (tmp </> "chapters/02.gm") >>= (@?= "# 次に\n\n本文。\n"),
      testCase "a chapter already formatted is not rewritten" $ withSystemTempDirectory "golem-fmt" $ \tmp -> do
        writeFiles tmp fmtProject
        _ <- golemAt tmp ["fmt"]
        readUtf8 (tmp </> "chapters/01.gm") >>= (@?= "# はじめに\n\n本文。\n"),
      testCase "after golem fmt, --check passes with nothing on stdout" $ withSystemTempDirectory "golem-fmt" $ \tmp -> do
        writeFiles tmp fmtProject
        _ <- golemAt tmp ["fmt"]
        (code, out, _) <- golemAt tmp ["fmt", "--check"]
        (code, out) @?= (ExitSuccess, ""),
      testCase "after golem fmt, a chapter with a lone CR passes golem check without G01003 (golem-fmt ADR 0003)" $ withSystemTempDirectory "golem-fmt" $ \tmp -> do
        writeFiles tmp (fmtProject <> [("chapters/01.gm", "# はじめに\r\r本文。\r")])
        (code0, _, err0) <- golemAt tmp ["check"]
        assertBool err0 (code0 /= ExitSuccess && "G01003" `isInfixOf` err0)
        -- the file is named: without arguments, loading the project stops at G01003
        _ <- golemAt tmp ["fmt", "chapters/01.gm"]
        readUtf8 (tmp </> "chapters/01.gm") >>= (@?= "# はじめに\n\n本文。\n")
        -- the project has no style.toml, so check still fails, on other codes
        (_, out, err) <- golemAt tmp ["check"]
        assertBool (out <> err) (not ("G01003" `isInfixOf` (out <> err))),
      testCase "without a manifest: G03016 and 1" $ withSystemTempDirectory "golem-fmt" $ \tmp -> do
        (code, _, err) <- golemAt tmp ["fmt"]
        code @?= ExitFailure 1
        assertBool err ("error[G03016]: manifest.toml がありません" `isInfixOf` err),
      testCase "a file that is not UTF-8 is left alone with 1" $ withSystemTempDirectory "golem-fmt" $ \tmp -> do
        BS.writeFile (tmp </> "b.gm") (BS.pack [0xff, 0xfe])
        (code, _, err) <- golemAt tmp ["fmt", "b.gm"]
        (code, err) @?= (ExitFailure 1, "b.gm: UTF-8 として読めないため整形しません\n")
        BS.readFile (tmp </> "b.gm") >>= (@?= BS.pack [0xff, 0xfe]),
      testCase "a file that is not there is G03002 (golem-cli ADR 0007)" $ withSystemTempDirectory "golem-fmt" $ \tmp -> do
        (code, _, err) <- golemAt tmp ["fmt", "nope.gm"]
        code @?= ExitFailure 1
        take 1 (lines err) @?= ["nope.gm:1:1: error[G03002]: ファイルがありません: nope.gm"]
        assertBool err (not ("withBinaryFile" `isInfixOf` err) && not ("backtrace" `isInfixOf` err)),
      testCase "the other files are formatted after a file that is not there (golem-cli ADR 0007)" $ withSystemTempDirectory "golem-fmt" $ \tmp -> do
        writeFiles tmp [("ok.gm", "本文。  \n")]
        (code, _, err) <- golemAt tmp ["fmt", "nope.gm", "ok.gm"]
        code @?= ExitFailure 1
        assertBool err ("error[G03002]" `isInfixOf` err)
        readUtf8 (tmp </> "ok.gm") >>= (@?= "本文。\n"),
      testCase "a directory is G03002 (golem-cli ADR 0007)" $ withSystemTempDirectory "golem-fmt" $ \tmp -> do
        createDirectoryIfMissing True (tmp </> "d.gm")
        (code, _, err) <- golemAt tmp ["fmt", "--check", "d.gm"]
        code @?= ExitFailure 1
        assertBool err ("error[G03002]" `isInfixOf` err),
      testCase "a file with the reserved [! is left alone with G01100 and 1 (docs/adr ADR 0115)" $ withSystemTempDirectory "golem-fmt" $ \tmp -> do
        writeFiles tmp [("r.gm", "本文   [!foo]   です。\n")]
        (code, _, err) <- golemAt tmp ["fmt", "r.gm"]
        code @?= ExitFailure 1
        assertBool err ("error[G01100]" `isInfixOf` err)
        readUtf8 (tmp </> "r.gm") >>= (@?= "本文   [!foo]   です。\n")
    ]

-- ------------------------------------------------------------------ golem plugin lock / fetch (golem-plugin ADR 0002)

-- | The SHA-256 of "AAA".
hashOfAAA :: String
hashOfAAA = "cb1ad2119d8fafb69566510ee712661f9f14b83385006ef92aec47f523a38358"

-- | A lock that names one plugin by a URL that cannot be reached.
lockOfAAA :: String
lockOfAAA = "[plugins.a]\nurl = \"https://example.invalid/a.wasm\"\nsha256 = \"" <> hashOfAAA <> "\"\n"

-- | Runs golem in a project with a plugin cache of its own.
inPluginProject :: [(FilePath, String)] -> [(FilePath, BS.ByteString)] -> [String] -> (FilePath -> (ExitCode, String, String) -> IO ()) -> IO ()
inPluginProject files cached args check = withSystemTempDirectory "golem-plugin" $ \tmp -> do
  let cache = tmp </> "cache"
  createDirectoryIfMissing True (cache </> "golem/plugins")
  mapM_ (\(p, b) -> BS.writeFile (cache </> "golem/plugins" </> p) b) cached
  createDirectoryIfMissing True (tmp </> "project")
  writeFiles (tmp </> "project") files
  r <- golemWithCache cache (tmp </> "project") args
  check (tmp </> "project") r

pluginTests :: TestTree
pluginTests =
  testGroup
    "golem plugin lock and fetch (golem-plugin ADR 0002)"
    [ testCase "lock with no plugin declared writes an empty plugins.lock and exits with 0" $
        inPluginProject [("manifest.toml", manifestWith [])] [] ["plugin", "lock"] $ \dir (code, _, err) -> do
          (code, err) @?= (ExitSuccess, "")
          BS.readFile (dir </> "plugins.lock") >>= (@?= ""),
      testCase "lock with an HTTP URL: 1, and plugins.lock is left as it was"
        $ inPluginProject
          [ ("manifest.toml", manifestWith [] <> "\n[plugins.ruby]\nurl = \"http://example.invalid/a.wasm\"\n"),
            ("plugins.lock", lockOfAAA)
          ]
          []
          ["plugin", "lock"]
        $ \dir (code, _, err) -> do
          (code, err) @?= (ExitFailure 1, "ruby: HTTPS の URL だけを使えます: http://example.invalid/a.wasm\n")
          readUtf8 (dir </> "plugins.lock") >>= (@?= lockOfAAA),
      testCase "lock skips a plugin of the project's path: nothing to fetch, nothing in plugins.lock (docs/adr/0109)" $
        inPluginProject [("manifest.toml", manifestWith [] <> "\n[plugins.local]\npath = \"plugins/local.wasm\"\n")] [] ["plugin", "lock"] $ \dir (code, _, err) -> do
          (code, err) @?= (ExitSuccess, "")
          BS.readFile (dir </> "plugins.lock") >>= (@?= ""),
      testCase "fetch without plugins.lock has nothing to do and exits with 0" $
        inPluginProject [("manifest.toml", manifestWith [])] [] ["plugin", "fetch"] $ \_ (code, _, err) ->
          (code, err) @?= (ExitSuccess, ""),
      testCase "fetch with a plugins.lock that is not TOML: G06011 at its place in plugins.lock" $
        inPluginProject [("manifest.toml", manifestWith []), ("plugins.lock", "[plugins.a\n")] [] ["plugin", "fetch"] $ \_ (code, _, err) -> do
          code @?= ExitFailure 1
          take 1 (lines err) @?= ["plugins.lock:1:11: error[G06011]: TOML の誤りです: ここに行末は書けません"],
      testCase "fetch of an artifact already in the cache needs no network" $
        inPluginProject [("manifest.toml", manifestWith []), ("plugins.lock", lockOfAAA)] [(hashOfAAA <> ".wasm", "AAA")] ["plugin", "fetch"] $ \_ (code, _, err) ->
          (code, err) @?= (ExitSuccess, ""),
      testCase "fetch of an artifact missing from the cache downloads it, and an HTTP URL is refused" $
        inPluginProject [("manifest.toml", manifestWith []), ("plugins.lock", "[plugins.a]\nurl = \"http://example.invalid/a.wasm\"\nsha256 = \"" <> hashOfAAA <> "\"\n")] [] ["plugin", "fetch"] $ \_ (code, _, err) ->
          (code, err) @?= (ExitFailure 1, "a: HTTPS の URL だけを使えます: http://example.invalid/a.wasm\n"),
      testCase "fetch does not take a cached artifact whose hash differs from plugins.lock"
        $ inPluginProject
          [("manifest.toml", manifestWith []), ("plugins.lock", "[plugins.a]\nurl = \"http://example.invalid/a.wasm\"\nsha256 = \"" <> hashOfAAA <> "\"\n")]
          [(hashOfAAA <> ".wasm", "BBB")]
          ["plugin", "fetch"]
        $ \_ (code, _, err) ->
          -- the cached bytes are refused, so fetch goes to the URL, which is refused in turn
          (code, err) @?= (ExitFailure 1, "a: HTTPS の URL だけを使えます: http://example.invalid/a.wasm\n")
    ]

-- ------------------------------------------------------------------ golem preflight (golem-cli ADR 0006)

preflightTests :: TestTree
preflightTests =
  testGroup
    "golem preflight (golem-cli ADR 0006)"
    [ testCase "no PDF made: 1, and no summary line" $ withSystemTempDirectory "golem-preflight" $ \tmp -> do
        _ <- golemAt tmp ["new", "book", "--language", "en", "--no-fonts"]
        (code, _, err) <- golemAt (tmp </> "book") ["preflight"]
        code @?= ExitFailure 1
        assertBool err ("error[G08002]" `isInfixOf` err)
        assertBool err (not ("プリフライト（" `isInfixOf` err)),
      testCase "root ADR 0829 A2: a new project passes, and the summary names its preflight.toml, based on print" $ withSystemTempDirectory "golem-preflight" $ \tmp -> do
        _ <- golemAt tmp ["new", "book", "--language", "en", "--no-fonts"]
        font <- BL.readFile "../golem-font/test/fonts/SourceSansPro-Regular.otf"
        createDirectoryIfMissing True (tmp </> "book/fonts")
        BL.writeFile (tmp </> "book/fonts/SourceSerif4-Regular.otf") font
        (code, _, err) <- golemAt (tmp </> "book") ["preflight"]
        -- the template has a bleed (golem-pdf ADR 0010) and an output intent (root ADR 0829)
        assertEqual err ExitSuccess code
        assertBool err (not ("G09014" `isInfixOf` err))
        assertBool err (not ("G09010" `isInfixOf` err))
        let summary = last (lines err)
        assertBool summary ("プリフライト（設定: preflight.toml、基にした設定: print）: エラー 0、警告 0。" `isPrefixOf` summary)
    ]
