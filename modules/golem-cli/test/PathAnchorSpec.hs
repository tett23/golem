module PathAnchorSpec (pathAnchorTests) where

import Control.Monad (zipWithM_)
import Data.ByteString (ByteString)
import Data.ByteString qualified as BS
import Data.ByteString.Char8 qualified as BC
import Data.List (isSuffixOf, sort)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Golem.Pdf.Import (ImportedPage (ipContent), contentOperations, importPage)
import Golem.TestSupport.Manifest (TestManifest (..), manifestToml, testManifest)
import System.Directory (copyFile, createDirectory, listDirectory)
import System.Exit (ExitCode (ExitSuccess))
import System.FilePath ((</>))
import System.IO.Temp (withSystemTempDirectory)
import System.Process (CreateProcess (cwd), proc, readCreateProcessWithExitCode)
import Test.Tasty (TestTree, testGroup)
import Test.Tasty.HUnit (assertBool, assertEqual, assertFailure, testCase, (@?=))
import Text.Read (readMaybe)

pathAnchorTests :: TestTree
pathAnchorTests =
  testGroup
    "PDF path anchors"
    [ testCase "root ADR 0571 A1: a frame follows a moved path vertex in both axes" $
        withProject "First.\n" $ \root -> do
          before <- buildPage root (guideAt "80 30" "" <> frame <> "\n[masters.body]\nframes = [\"note\"]\n") 1
          after <- buildPage root (guideAt "90 37" "" <> frame <> "\n[masters.body]\nframes = [\"note\"]\n") 1
          assertPoints (rectangle 82 33) before
          assertPoints (rectangle 92 40) after,
      testCase "root ADR 0571 A2: the frame and its guide mirror together on facing pages" $
        withProject "First.\n\n@page-break\n\nSecond.\n" $ \root -> do
          pdf <- buildPdf root (guideAt "80 30" "x-from = \"inside\"\n" <> frame <> "\n[masters.body]\nframes = [\"note\"]\npaths = [\"guide\"]\n")
          oddPage <- pageOperations 1 pdf
          evenPage <- pageOperations 2 pdf
          assertPoints ([(20, 25), (80, 30)] <> rectangle 82 33) oddPage
          assertPoints ([(190, 25), (130, 30)] <> rectangle 103 33) evenPage,
      testCase "root ADR 0571 A3: handle curves draw the same PDF geometry as C commands" $
        withProject "First.\n" $ \root -> do
          fromHandles <-
            buildPage
              root
              ( arch "M 20 50 L 60 30 L 100 50"
                  <> unlines
                    [ "[paths.arch.anchors]",
                      "start = { at = [1, 1], outgoing = [15, 0] }",
                      "crest = { at = [1, 2], incoming = [-15, 0], outgoing = [15, 0] }",
                      "end = { at = [1, 3], incoming = [-15, 0] }"
                    ]
              )
              1
          direct <- buildPage root (arch "M 20 50 C 35 50 45 30 60 30 C 75 30 85 50 100 50") 1
          length (filter ((== "c") . fst) fromHandles) @?= 2
          fromHandles @?= direct
    ]

withProject :: String -> (FilePath -> IO ()) -> IO ()
withProject manuscript test = withSystemTempDirectory "golem-path-anchors" $ \root -> do
  BS.writeFile (root </> "manifest.toml") (TE.encodeUtf8 (manifestToml testManifest {tmLanguage = "en", tmTargets = ["pdf"]}))
  BS.writeFile (root </> "a.gm") (TE.encodeUtf8 (T.pack manuscript))
  createDirectory (root </> "fonts")
  copyFile "../golem-font/test/fonts/SourceSansPro-Regular.otf" (root </> "fonts/body.otf")
  test root

baseStyle :: String
baseStyle =
  unlines
    [ "[page]",
      "size = \"A4\"",
      "binding = \"left\"",
      "writing-mode = \"horizontal\"",
      "[page.grid]",
      "font-size = \"10pt\"",
      "characters = 25",
      "lines = 30",
      "line-pitch = \"15pt\"",
      "columns = 1",
      "position = { top = \"18mm\", gutter = \"20mm\" }",
      "[fonts.body]",
      "latin = \"fonts/body.otf\"",
      "[line-styles.guide]",
      "weight = \"0.3pt\""
    ]

guideAt :: String -> String -> String
guideAt vertex basis =
  unlines
    [ "[paths.guide]",
      "path = \"M 20 25 L " <> vertex <> "\"",
      "line-style = \"guide\"",
      "anchors = { corner = [1, 2] }"
    ]
    <> basis

frame :: String
frame =
  unlines
    [ "[frames.note]",
      "position-anchor = { path = \"guide\", point = \"corner\" }",
      "x = \"2mm\"",
      "y = \"3mm\"",
      "width = \"25mm\"",
      "height = \"10mm\"",
      "line-style = \"guide\""
    ]

arch :: String -> String
arch path =
  "\n[masters.body]\npaths = [\"arch\"]\n[paths.arch]\nline-style = \"guide\"\npath = \"" <> path <> "\"\n"

type Operation = (ByteString, [ByteString])

buildPdf :: FilePath -> String -> IO ByteString
buildPdf root style = do
  BS.writeFile (root </> "style.toml") (TE.encodeUtf8 (T.pack (baseStyle <> style)))
  (code, _, diagnostics) <- readCreateProcessWithExitCode (proc "golem" ["build", "--target", "pdf", "--format", "json"]) {cwd = Just root} ""
  assertEqual diagnostics ExitSuccess code
  let output = root </> "build/pdf"
  pdfs <- filter (".pdf" `isSuffixOf`) <$> listDirectory output
  case pdfs of
    [pdf] -> BS.readFile (output </> pdf)
    _ -> assertFailure ("expected one PDF, got " <> show pdfs)

buildPage :: FilePath -> String -> Int -> IO [Operation]
buildPage root style page = buildPdf root style >>= pageOperations page

pageOperations :: Int -> ByteString -> IO [Operation]
pageOperations page pdf = do
  content <- either (assertFailure . show) (pure . ipContent) (importPage page pdf)
  operations <- maybe (assertFailure "unreadable PDF content operations") pure (contentOperations content)
  pure (filter (\(op, _) -> op `elem` ["m", "l", "c", "h", "S"]) operations)

rectangle :: Double -> Double -> [(Double, Double)]
rectangle x y = [(x, y), (x + 25, y), (x, y + 10), (x + 25, y + 10)]

assertPoints :: [(Double, Double)] -> [Operation] -> IO ()
assertPoints expected operations = do
  actual <- traverse parse [(x, y) | (op, [x, y]) <- operations, op `elem` ["m", "l"]]
  length actual @?= length expected
  zipWithM_ close (sort (map (\(x, y) -> (toPt x, toPt (297 - y))) expected)) (sort actual)
  where
    parse (x, y) = case (readMaybe (BC.unpack x), readMaybe (BC.unpack y)) of
      (Just px, Just py) -> pure (px, py)
      _ -> assertFailure ("invalid PDF coordinates: " <> show (x, y))
    toPt mm = mm * 72 / 25.4
    close want@(x, y) got@(px, py) =
      assertBool ("expected PDF coordinates " <> show want <> ", got " <> show got) $
        abs (px - x) < 0.001 && abs (py - y) < 0.001
