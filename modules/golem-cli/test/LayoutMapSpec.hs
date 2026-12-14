{- | golem build --source-map (root ADR 0663): layout-map.json next to the
PDF for print, with the inputs, the pages with their boxes, writing mode
and columns, and the runs. Each test builds a project in a temporary
directory with golem as a process.
-}
module LayoutMapSpec (layoutMapTests) where

import Control.Monad (forM_)
import Data.Aeson qualified as J
import Data.Aeson.Key qualified as Key
import Data.Aeson.KeyMap qualified as KeyMap
import Data.ByteString qualified as BS
import Data.Foldable (toList)
import Data.List (isInfixOf, sort)
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Golem.TestSupport.Manifest (TestManifest (..), manifestToml, testManifest)
import System.Directory (createDirectoryIfMissing, doesFileExist, listDirectory)
import System.Environment (getEnvironment)
import System.Exit (ExitCode (..))
import System.FilePath (takeDirectory, takeExtension, (</>))
import System.IO.Temp (withSystemTempDirectory)
import System.Process (CreateProcess (..), proc, readCreateProcessWithExitCode)
import Test.Tasty
import Test.Tasty.HUnit

layoutMapTests :: TestTree
layoutMapTests =
  testGroup
    "golem build --source-map (root ADR 0663)"
    [ testCase "root_adr0663_a1_help: the option is in the help, and a missing value and an unknown option are refused" $ do
        (code, out, _) <- golem "." Nothing ["build", "--help"]
        code @?= ExitSuccess
        forM_ ["--source-map", "PDF の隣に layout-map.json を出力する", "-h,--help"] $ \l -> assertBool l (l `isInfixOf` out)
        forM_ [["build", "--source-map", "--unknown"], ["build", "--source-map", "--target"]] $ \args -> do
          (c, _, err) <- golem "." Nothing args
          assertBool (show args <> err) (c /= ExitSuccess && err /= "")
        withProject "horizontal" 1 $ \root -> do
          (c, _, err) <- golem root Nothing ["build", "--target", "pdf", "--source-map"]
          assertEqual err ExitSuccess c
          doesFileExist (root </> "build/pdf/layout-map.json") >>= assertBool "layout-map.json"
          (_, _, _) <- golem root Nothing ["build", "--target", "pdf"]
          doesFileExist (root </> "build/pdf/layout-map.json") >>= assertBool "no layout-map.json without the option" . not,
      testCase "root_adr0663_i1_bytes: the map is the same bytes in another directory and on one capability, and the PDF and pages.json do not change" $
        withProject "horizontal" 2 $ \a -> withProject "horizontal" 2 $ \b -> do
          _ <- golem a Nothing ["build", "--target", "pdf", "--source-map"]
          _ <- golem b (Just "-N1") ["build", "--target", "pdf", "--source-map"]
          mapA <- BS.readFile (a </> "build/pdf/layout-map.json")
          mapB <- BS.readFile (b </> "build/pdf/layout-map.json")
          mapA @?= mapB
          BS.takeEnd 1 mapA @?= "}"
          assertBool "no space" (not (BS.elem 0x20 mapA || BS.elem 0x0a mapA))
          withPdf <- outputs a
          _ <- golem a Nothing ["build", "--target", "pdf"]
          withoutPdf <- outputs a
          withPdf @?= withoutPdf
          let m = decode mapA
          fmap keysOf m @?= Just ["inputs", "mode", "pages", "pdfSha256", "runs", "version"]
          (m >>= at ["version"]) @?= Just (J.Number 1)
          (m >>= at ["mode"]) @?= Just (J.String "final")
          let names = [n | Just (J.Array is) <- [m >>= at ["inputs"]], J.Object i <- toList is, Just (J.String n) <- [KeyMap.lookup "name" i]]
          names @?= sort names
          forM_ ["manuscript:a.gm", "settings:manifest.toml", "settings:style.toml", "font:fonts/latin.otf", "typesetter:golem"] $ \n -> assertBool (T.unpack n) (n `elem` names),
      testCase "root_adr0663_i3_column_geometry: each page has its columns in reading order, inside its trim, as long as the other two arrays" $
        forM_ [("horizontal", 1), ("horizontal", 2), ("horizontal", 3), ("vertical", 2), ("vertical", 3)] $ \(mode, columns) ->
          withProject mode columns $ \root -> do
            (c, _, err) <- golem root Nothing ["build", "--target", "pdf", "--source-map"]
            assertEqual err ExitSuccess c
            m <- decode <$> BS.readFile (root </> "build/pdf/layout-map.json")
            let pages = [p | Just (J.Array ps) <- [m >>= at ["pages"]], J.Object p <- toList ps]
            assertBool "pages" (length pages >= 2)
            forM_ pages $ \p -> do
              let rects k = [quad (map int (toList r)) | Just (J.Array rs) <- [KeyMap.lookup k p], J.Array r <- toList rs]
                  len k = maybe (-1) (\case J.Array v -> length v; _ -> -1) (KeyMap.lookup k p)
                  box k = case KeyMap.lookup k p of Just (J.Array r) -> quad (map int (toList r)); _ -> (0, 0, -1, -1)
                  cols = rects "columnRects"
                  (tl, tb, tr, tt) = box "trimBox"
                  (ml, mb, mr, mt) = box "mediaBox"
              (mode, columns, length cols, len "firstRunByColumn", len "starts") @?= (mode, columns, columns, columns, columns)
              KeyMap.lookup "writingMode" p @?= Just (J.String (T.pack mode))
              assertBool "trim inside media" (ml <= tl && mb <= tb && tr <= mr && tt <= mt)
              forM_ cols $ \(l, b, r, t) -> assertBool (show cols) (tl <= l && tb <= b && r <= tr && t <= tt && l < r && b < t)
              let ordered = zip cols (drop 1 cols)
              assertBool (show cols) $
                if mode == "vertical"
                  then and [b1 >= t2 | ((_, b1, _, _), (_, _, _, t2)) <- ordered]
                  else and [r1 <= l2 | ((_, _, r1, _), (l2, _, _, _)) <- ordered]
    ]
  where
    int v = case J.fromJSON v of
      J.Success n -> n :: Int
      J.Error _ -> 0
    quad = \case
      [a, b, c, d] -> (a, b, c, d)
      _ -> (0, 0, -1, -1)
    keysOf = \case
      J.Object o -> sort (map Key.toText (KeyMap.keys o))
      _ -> []

-- | The value at a path of keys.
at :: [Text] -> J.Value -> Maybe J.Value
at [] v = Just v
at (k : ks) (J.Object o) = KeyMap.lookup (Key.fromText k) o >>= at ks
at _ _ = Nothing

decode :: BS.ByteString -> Maybe J.Value
decode = J.decodeStrict

-- | The PDF and pages.json of the build, by name.
outputs :: FilePath -> IO [(FilePath, BS.ByteString)]
outputs root = do
  names <- listDirectory (root </> "build/pdf")
  traverse (\n -> (n,) <$> BS.readFile (root </> "build/pdf" </> n)) (sort [n | n <- names, takeExtension n == ".pdf" || n == "pages.json"])

-- | golem in a directory, with GHCRTS when given.
golem :: FilePath -> Maybe String -> [String] -> IO (ExitCode, String, String)
golem dir rts args = do
  env <- getEnvironment
  let env' = maybe env (\r -> ("GHCRTS", r) : filter ((/= "GHCRTS") . fst) env) rts
  readCreateProcessWithExitCode (proc "golem" args) {cwd = Just dir, env = Just env'} ""

{- | A project of two pages of text in a writing mode and a number of
columns, with the Latin and Japanese test fonts.
-}
withProject :: String -> Int -> (FilePath -> IO a) -> IO a
withProject mode columns act = withSystemTempDirectory "golem-layout-map" $ \root -> do
  latin <- BS.readFile "../golem-font/test/fonts/SourceSansPro-Regular.otf"
  ja <- BS.readFile "../golem-font/test/fonts/SourceHanSans-Regular_subset.otf"
  let write p c = createDirectoryIfMissing True (takeDirectory (root </> p)) >> BS.writeFile (root </> p) c
      style =
        "[page]\nsize = \"A4\"\nbinding = \"left\"\nwriting-mode = \""
          <> mode
          <> "\"\n\n[page.grid]\nfont-size = \"9pt\"\ncharacters = 16\nlines = 10\nline-pitch = \"14pt\"\ncolumns = "
          <> show columns
          <> "\ncolumn-gap = \"2zw\"\nposition = { top = \"18mm\", gutter = \"20mm\" }\n\n[fonts.body]\nlatin = \"fonts/latin.otf\"\nja = \"fonts/ja.otf\"\n"
  write "fonts/latin.otf" latin
  write "fonts/ja.otf" ja
  write "manifest.toml" (TE.encodeUtf8 (manifestToml testManifest {tmTargets = ["pdf"], tmChapters = ["a.gm"]}))
  write "style.toml" (TE.encodeUtf8 (T.pack style))
  write "a.gm" (TE.encodeUtf8 (T.replicate 200 "本文の文字 Golem。" <> "\n"))
  act root
