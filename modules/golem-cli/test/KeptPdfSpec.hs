{- | The PDFs kept outside build/ as golem build shows them (root ADR 0800):
the paths on the screen, the facts of --format json, the exit codes. What is
kept and for how long is tested in golem-driver.
-}
module KeptPdfSpec (keptPdfTests) where

import Data.Aeson (Value (..), eitherDecodeStrict')
import Data.Aeson.KeyMap qualified as KeyMap
import Data.ByteString qualified as BS
import Data.Foldable (toList)
import Data.List (isInfixOf, isPrefixOf, isSuffixOf)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Golem.TestSupport.Manifest (TestManifest (..), manifestToml, testManifest)
import System.Directory (createDirectoryIfMissing, doesDirectoryExist, listDirectory)
import System.Exit (ExitCode (..))
import System.FilePath ((</>))
import System.IO.Temp (withSystemTempDirectory)
import System.Process (CreateProcess (..), proc, readCreateProcessWithExitCode)
import Test.Tasty
import Test.Tasty.HUnit

keptPdfTests :: TestTree
keptPdfTests =
  testGroup
    "the PDFs kept outside build/ (root ADR 0800)"
    [ testCase "root ADR 0800 A1, I5: after a dev build, a prod build with an error leaves no build/pdf and prints the path of the PDF of the dev build last" $
        inBook $ \dir -> do
          (dev, _, devErr) <- golem dir ["build", "--target", "pdf"]
          (dev, devErr) @?= (ExitSuccess, "")
          [name] <- filter (".pdf" `isSuffixOf`) <$> listDirectory (dir </> "build/pdf")
          written <- BS.readFile (dir </> "build/pdf" </> name)
          breakBook dir
          (prod, _, err) <- golem dir ["build", "--target", "pdf", "--profile", "prod", "--no-notices"]
          prod @?= ExitFailure 1
          doesDirectoryExist (dir </> "build/pdf") >>= (@?= False)
          let told = dropWhile (not . ("G08157" `isInfixOf`)) (lines err)
          assertBool err (length [() | l <- told, "[G" `isInfixOf` l] == 1)
          path <- case [drop 2 l | l <- told, "  .golem/kept-pdf/" `isPrefixOf` l] of
            [p] -> pure p
            _ -> assertFailure err
          path @?= ".golem/kept-pdf/pdf/0001-dev/" <> name
          BS.readFile (dir </> path) >>= assertBool "the PDF of the dev build" . (== written)
          assertBool err ("  その後に変わった入力: a.gm" `elem` told && "  dev、トンボ none、golem " `isInfixOf` unlines told),
      testCase "root ADR 0800 I5: --format json has the path and the changed inputs in the facts" $
        inBook $ \dir -> do
          _ <- golem dir ["build", "--target", "pdf", "--profile", "prod"]
          breakBook dir
          (code, _, err) <- golem dir ["build", "--target", "pdf", "--profile", "prod", "--format", "json"]
          code @?= ExitFailure 1
          case eitherDecodeStrict' (TE.encodeUtf8 (T.pack err)) of
            Right (Array ds)
              | Object d <- last (toList ds),
                Just (Object facts) <- KeyMap.lookup "facts" d -> do
                  KeyMap.lookup "code" d @?= Just (String "G08157")
                  KeyMap.lookup "target" facts @?= Just (String "pdf")
                  KeyMap.lookup "prod-changed-inputs" facts @?= Just (Array (pure (String "a.gm")))
                  case KeyMap.lookup "prod-path" facts of
                    Just (String path) -> BS.readFile (dir </> T.unpack path) >>= assertBool "a PDF" . BS.isPrefixOf "%PDF-"
                    other -> assertFailure (show other)
            other -> assertFailure (show other),
      testCase "root ADR 0800 I5: a publication that does not resolve, and a trial that fails, print the path too; --no-output, golem check and golem preflight do not" $
        inBook $ \dir -> do
          _ <- golem dir ["build", "--target", "pdf", "--profile", "prod"]
          kept <- listDirectory (dir </> ".golem/kept-pdf/pdf")
          let told args input = (\(_, _, err) -> "  .golem/kept-pdf/pdf/0001-prod/" `isInfixOf` err) <$> golemWith dir args input
              trial = "{\"revision\":1,\"files\":{\"a.gm\":\"@no-such-command\\n\"}}"
          told ["build", "--target", "pdf", "--publication", "gone.toml"] "" >>= (@?= True)
          told ["build", "--target", "pdf", "--snapshot-stdin"] trial >>= (@?= True)
          told ["build", "--target", "pdf", "--snapshot-stdin", "--no-output"] trial >>= (@?= False)
          breakBook dir
          told ["check"] "" >>= (@?= False)
          told ["preflight"] "" >>= (@?= False)
          listDirectory (dir </> ".golem/kept-pdf/pdf") >>= (@?= kept)
    ]
  where
    golem dir args = golemWith dir args ""
    golemWith dir args = readCreateProcessWithExitCode (proc "golem" args) {cwd = Just dir}
    breakBook dir = BS.writeFile (dir </> "a.gm") "@no-such-command\n"
    inBook k = withSystemTempDirectory "golem-kept" $ \dir -> do
      createDirectoryIfMissing True (dir </> "fonts")
      BS.readFile "../../samples/kanikosen/fonts/NotoSerifJP-Regular.otf" >>= BS.writeFile (dir </> "fonts/body.otf")
      BS.writeFile (dir </> "manifest.toml") (TE.encodeUtf8 (manifestToml testManifest {tmTargets = ["pdf"]}))
      BS.writeFile (dir </> "style.toml") "[page]\nsize = \"A5\"\nbinding = \"left\"\nwriting-mode = \"horizontal\"\n\n[page.grid]\nfont-size = \"10pt\"\ncharacters = 12\nlines = 30\nline-pitch = \"15pt\"\ncolumns = 1\nposition = { top = \"18mm\", gutter = \"20mm\" }\n\n[fonts.body]\nja = 'fonts/body.otf'\n"
      BS.writeFile (dir </> "a.gm") (TE.encodeUtf8 "本文の文字。\n")
      k dir
