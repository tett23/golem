-- | Manuscripts with CRLF, built to PDF (root ADR 0685).
module CrlfSpec (crlfTests) where

import Data.ByteString qualified as BS
import Data.Char (isDigit)
import Data.List (isSuffixOf)
import Data.Maybe (catMaybes)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Golem.Driver
import Golem.Parser.Anchor (anchorEnd, anchorPath, anchorStart, anchorV1, resolveAnchorV1)
import Golem.Syntax
import Support
import System.FilePath ((</>))
import System.IO.Temp (withSystemTempDirectory)
import Test.Tasty
import Test.Tasty.HUnit

-- | Every LF as CRLF.
crlf :: T.Text -> T.Text
crlf = T.replace "\n" "\r\n"

-- | Every other LF as CRLF, starting with the first.
mixed :: T.Text -> T.Text
mixed t = case T.splitOn "\n" t of
  [] -> t
  (p : ps) -> p <> T.concat (zipWith (<>) (cycle ["\r\n", "\n"]) ps)

{- | Paragraphs over lines of the source, a hard break, a comment over two
lines, a code block, the value of an imported manuscript, and page breaks.
-}
source :: T.Text
source =
  T.concat
    [ "@import values.gm { amount as price }\n\n",
      "一行目の本文。\n二行目の本文。\\\n強制改行の後。\n\n",
      "前 %% 二行の\nコメント %% 後。値は [= price] です。\n\n",
      "@page-break\n",
      "改ページの後の本文。\n\n",
      "```\ncode = 1\n  more\n```\n\n",
      "@page-break\n\n",
      "最後の段落。\n"
    ]

-- | The imported manuscript, in its own newlines.
values :: T.Text
values = "@set amount = 12\n\n本文は取り込まない。\n"

-- | Twelve characters a line, three lines a page.
horizontalPages :: BS.ByteString
horizontalPages = replaceIn "lines = 30" "lines = 3" horizontalStyle

-- | Vertical, four lines a page.
verticalPages :: BS.ByteString
verticalPages = replaceIn "lines = 16" "lines = 4" pdfStyle

data Pages = Pages {bGlyphs :: ![[Drawn]], bPages :: !T.Text}

{- | Builds the chapter and the imported file with a style to PDF, and
checks the project before: the glyphs drawn on each page and pages.json.
-}
buildWith :: BS.ByteString -> (T.Text -> T.Text) -> IO Pages
buildWith style newlines = withSystemTempDirectory "golem-crlf" $ \tmp -> do
  writeProject tmp miniManifest style (newlines source) (fakeFontFiles <> [("values.gm", TE.encodeUtf8 (newlines values))])
  checked <- build (defaultOptions tmp) {optCheckOnly = True, optFonts = fakeProvider}
  assertEqual "no errors in golem check" [] [diagMessage d | d <- brDiagnostics checked, isError d]
  r <- build (defaultOptions tmp) {optTargets = Just [TargetPdf], optFonts = fakeProvider}
  assertEqual "no errors" [] [diagMessage d | d <- brDiagnostics r, isError d]
  pdf <- case filter (".pdf" `isSuffixOf`) (brWritten r) of
    [p] -> BS.readFile p
    ps -> assertFailure ("PDF: " <> show ps)
  glyphs <- map drawnGlyphs <$> pageContents pdf
  json <- TE.decodeUtf8 <$> BS.readFile (tmp </> "build/pdf/pages.json")
  pure (Pages glyphs json)

-- | The line and character of each page of pages.json, in order.
positions :: T.Text -> [Maybe (Int, Int)]
positions json = map one (T.splitOn "},{" json)
  where
    one o = (,) <$> field "\"line\":" o <*> field "\"character\":" o
    field k o = case T.breakOn k o of
      (_, rest) | not (T.null rest) -> Just (read (T.unpack (T.takeWhile isDigit (T.drop (T.length k) rest))))
      _ -> Nothing

crlfTests :: TestTree
crlfTests =
  testGroup
    "CRLF manuscripts (root ADR 0685)"
    [ testCase "root_adr0685_i1_newlines: LF, CRLF and mixed give the same pages, horizontal and vertical" $
        mapM_
          ( \style -> do
              lf <- buildWith style id
              assertBool "more than one page" (length (bGlyphs lf) > 1)
              mapM_
                ( \newlines -> do
                    other <- buildWith style newlines
                    bGlyphs other @?= bGlyphs lf
                    bPages other @?= bPages lf
                )
                [crlf, mixed]
          )
          [horizontalPages, verticalPages],
      testCase "root_adr0685_a1_project: the start of each page and its anchor are the original bytes after CRLF" $ do
        built <- buildWith horizontalPages mixed
        let src = mixed source
            bytes = TE.encodeUtf8 src
            li = mkLineIndex src
            starts = catMaybes (positions (bPages built))
        assertBool "pages after CRLF" (length starts > 1)
        mapM_
          ( \(l, c) -> case utf16LineColToOffset li (LineCol l c) of
              Nothing -> assertFailure ("no offset for " <> show (l, c))
              Just off -> do
                let rest = TE.decodeUtf8 (BS.drop off bytes)
                    ch = T.take 1 rest
                    end = off + BS.length (TE.encodeUtf8 ch)
                assertBool ("a character of the text at " <> show off) (ch `notElem` ["", "\r", "\n"])
                case anchorV1 bytes (off, end) of
                  Nothing -> assertFailure ("no anchor at " <> show off)
                  Just a -> case resolveAnchorV1 bytes (anchorPath a) of
                    Nothing -> assertFailure "the path does not resolve"
                    Just (s, _) -> TE.decodeUtf8 (BS.take (anchorEnd a - anchorStart a) (BS.drop (s + anchorStart a) bytes)) @?= ch
          )
          starts
        -- the page after @page-break starts at the text after its CRLF
        assertBool (show starts) (any (\(l, c) -> (T.lines (T.replace "\r\n" "\n" src) !! l, c) == ("改ページの後の本文。", 0)) starts),
      testCase "root ADR 0685 A1, root ADR 0823 I1 and I3: --source-map preserves PDF, pages and diagnostics across CRLF" $
        withSystemTempDirectory "golem-crlf-map" $ \tmp -> do
          let src = mixed source
              bytes = TE.encodeUtf8 src
              run sourceMap = do
                r <- build (defaultOptions tmp) {optTargets = Just [TargetPdf], optFonts = fakeProvider, optSourceMap = sourceMap}
                assertEqual "no errors" [] [diagMessage d | d <- brDiagnostics r, isError d]
                files <- traverse BS.readFile (filter (".pdf" `isSuffixOf`) (brWritten r) <> [tmp </> "build/pdf/pages.json"])
                pure (files, brDiagnostics r)
          writeProject tmp miniManifest horizontalPages src (fakeFontFiles <> [("values.gm", TE.encodeUtf8 (mixed values))])
          withMap <- run True
          json <- TE.decodeUtf8 <$> BS.readFile (tmp </> "build/pdf/layout-map.json")
          withoutMap <- run False
          withMap @?= withoutMap
          let starts = pageStarts json
              li = mkLineIndex src
          assertBool ("pages after CRLF: " <> show starts) (length starts > 1)
          mapM_
            ( \(b, l, c) -> do
                let ch = T.take 1 (TE.decodeUtf8 (BS.drop b bytes))
                    end = b + BS.length (TE.encodeUtf8 ch)
                assertBool ("a character of the text at " <> show b) (ch `notElem` ["", "\r", "\n"])
                utf16LineColToOffset li (LineCol l c) @?= Just b
                case anchorV1 bytes (b, end) of
                  Nothing -> assertFailure ("no anchor at " <> show b)
                  Just a -> case resolveAnchorV1 bytes (anchorPath a) of
                    Nothing -> assertFailure "the path does not resolve"
                    Just (s, _) -> TE.decodeUtf8 (BS.take (anchorEnd a - anchorStart a) (BS.drop (s + anchorStart a) bytes)) @?= ch
            )
            starts
          assertBool (show starts) (any (\(b, _, c) -> c == 0 && T.isPrefixOf "改ページの後の本文。" (TE.decodeUtf8 (BS.drop b bytes))) starts)
    ]

-- | The byte, line and UTF-16 column of the pageStart of each page of layout-map.json that has one.
pageStarts :: T.Text -> [(Int, Int, Int)]
pageStarts json = catMaybes [one o | o <- drop 1 (T.splitOn "\"pageStart\":{" json)]
  where
    one o = (,,) <$> field "\"byte\":" o <*> field "\"line\":" o <*> field "\"column\":" o
    field k o = case T.breakOn k (T.takeWhile (/= '}') (snd (T.breakOn "\"position\":" o))) of
      (_, rest) | not (T.null rest) -> Just (read (T.unpack (T.takeWhile isDigit (T.drop (T.length k) rest))))
      _ -> Nothing
