-- | golem aleph (root ADR 0736): regex-matches and anchor subcommands.
module AlephSpec (alephTests) where

import Control.Monad (forM_)
import Data.Aeson qualified as J
import Data.Aeson.Types (Parser, parseEither, (.:))
import Data.ByteString qualified as BS
import Data.ByteString.Lazy qualified as BL
import Data.Scientific (Scientific)
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Golem.Driver (evaluateProject)
import Golem.Driver.RegexMatches (MatchCandidate (..), MatchSpan (..), RegexMatches (..), regexMatchesV1)
import Golem.Project (ProjectFailure (..))
import Golem.Syntax (Profile (..))
import Golem.TestSupport.Manifest (TestManifest (..), manifestToml, testManifest)
import System.Exit (ExitCode (..))
import System.FilePath ((</>))
import System.IO.Temp (withSystemTempDirectory)
import System.Process (CreateProcess (..), proc, readCreateProcessWithExitCode)
import Test.Tasty
import Test.Tasty.HUnit

alephTests :: TestTree
alephTests =
  testGroup
    "golem aleph (root ADR 0736)"
    [ testCase "root_adr0736_i1_i2_regex_matches" $
        withSystemTempDirectory "golem-aleph-regex" $ \tmp -> do
          let emptyDir = tmp </> "empty"
          writeProject emptyDir Nothing "あいう。\n"
          (code0, out0, err0) <- golemAt emptyDir ["aleph", "regex-matches"] ""
          (code0, err0) @?= (ExitSuccess, "")
          expected0 <- evalRegex emptyDir
          case parseRegexOut out0 of
            Left e -> assertFailure (e <> "\n" <> out0)
            Right (ver0, sha0, diags0, cands0) -> do
              ver0 @?= 1
              sha0 @?= rmInputSha256 expected0
              length diags0 @?= length (rmDiagnostics expected0)
              cands0 @?= []

          let projDir = tmp </> "proj"
              styleContent =
                "[character-styles.bang]\nbox = \"tcy\"\n\n[paragraph-styles.body]\nregex-styles = [{ pattern = \"[!?]+\", style = \"bang\" }]\n"
              manuscriptContent = "あ!?い。\n"
          writeProject projDir (Just styleContent) manuscriptContent
          (code1, out1, err1) <- golemAt tmp ["aleph", "regex-matches", projDir] ""
          (code1, err1) @?= (ExitSuccess, "")
          expected1 <- evalRegex projDir
          case parseRegexOut out1 of
            Left e -> assertFailure (e <> "\n" <> out1)
            Right (ver, sha, diags, cands) -> do
              ver @?= 1
              sha @?= rmInputSha256 expected1
              length diags @?= length (rmDiagnostics expected1)
              cands @?= rmCandidates expected1
              assertBool "non-empty candidates" (not (null cands))

          -- --snapshot-stdin reflects unsaved manuscript & style.toml without touching disk
          let snapManuscript = "う!!え??お。\n"
              snapStyle =
                "[character-styles.bang]\nbox = \"tcy\"\n\n[paragraph-styles.body]\nregex-styles = [{ pattern = \"[!]+\", style = \"bang\" }]\n"
              snapJson =
                TE.encodeUtf8 $
                  "{\"revision\":42,\"files\":{\"chapters/01.gm\":"
                    <> jsonStr snapManuscript
                    <> ",\"style.toml\":"
                    <> jsonStr snapStyle
                    <> "}}"
          (code2, out2, err2) <- golemAt projDir ["aleph", "regex-matches", ".", "--snapshot-stdin"] (T.unpack (TE.decodeUtf8 snapJson))
          (code2, err2) @?= (ExitSuccess, "")
          case parseRegexOut out2 of
            Left e -> assertFailure (e <> "\n" <> out2)
            Right (ver, _, _, cands) -> do
              ver @?= 1
              length cands @?= 1
          -- disk files remain unchanged (I2)
          diskManuscript <- BS.readFile (projDir </> "chapters/01.gm")
          diskStyle <- BS.readFile (projDir </> "style.toml")
          diskManuscript @?= TE.encodeUtf8 manuscriptContent
          diskStyle @?= TE.encodeUtf8 (T.pack styleContent)

          -- invalid snapshot JSON -> exit 1, stderr non-empty
          (codeBadSnap, outBadSnap, errBadSnap) <- golemAt projDir ["aleph", "regex-matches", ".", "--snapshot-stdin"] "{bad"
          codeBadSnap @?= ExitFailure 1
          outBadSnap @?= ""
          assertBool "stderr on bad snapshot" (not (null errBadSnap))

          -- missing project -> exit 1, stderr non-empty
          (codeMissing, outMissing, errMissing) <- golemAt tmp ["aleph", "regex-matches", tmp </> "missing"] ""
          codeMissing @?= ExitFailure 1
          outMissing @?= ""
          assertBool "stderr on missing project" (not (null errMissing)),
      testCase "root_adr0736_i3_anchor_cli" $
        withSystemTempDirectory "golem-aleph-anchor" $ \tmp -> do
          let gm = tmp </> "01.gm"
              -- Line 0: "あ𠀋い\n" (UTF-8: あ=3, 𠀋=4, い=3, \n=1 -> 11 bytes; UTF-16: あ=1, 𠀋=2, い=1)
              -- Line 1: "\n"
              -- Line 2: "第二段落\n" (starts at byte 12)
              src = "あ𠀋い\n\n第二段落\n"
          BS.writeFile gm (TE.encodeUtf8 src)

          -- encode on file with start < end
          (c1, out1, err1) <- golemAt tmp ["aleph", "anchor", "encode", "--start", "3", "--end", "7", gm] ""
          (c1, err1) @?= (ExitSuccess, "")
          (sha1, path1, rStart1, rEnd1, sp1, ep1) <- either assertFailure pure (parseEncodeOut out1)
          T.length sha1 @?= 64
          sp1 @?= (0, 1)
          ep1 @?= (0, 3)
          assertBool "relative start <= end" (rStart1 <= rEnd1)

          -- resolve using path from encode
          let pathJson1 = T.unpack (TE.decodeUtf8 (BL.toStrict (J.encode path1)))
          (c2, out2, err2) <- golemAt tmp ["aleph", "anchor", "resolve", "--path", pathJson1, gm] ""
          (c2, err2) @?= (ExitSuccess, "")
          case parseResolveOut out2 of
            Left e -> assertFailure (e <> "\n" <> out2)
            Right Nothing -> assertFailure ("expected found=true, got: " <> out2)
            Right (Just (absStart, absEnd, rsPos, _)) -> do
              assertBool "contains [3, 7)" (absStart <= 3 && 7 <= absEnd)
              rsPos @?= (0, 0)

          -- encode with start == end on file
          (c3, out3, err3) <- golemAt tmp ["aleph", "anchor", "encode", "--start", "12", "--end", "12", gm] ""
          (c3, err3) @?= (ExitSuccess, "")
          (_, _, rStart3, rEnd3, sp3, ep3) <- either assertFailure pure (parseEncodeOut out3)
          rStart3 @?= rEnd3
          sp3 @?= (2, 0)
          ep3 @?= (2, 0)

          -- encode & resolve via stdin (FILE omitted and "-") without newline (Windows text-mode pipe safe)
          (c3s, out3s, err3s) <- golemAt tmp ["aleph", "anchor", "encode", "--start", "0", "--end", "6"] "第二段落"
          (c3s, err3s) @?= (ExitSuccess, "")
          (_, path3s, _, _, sp3s, ep3s) <- either assertFailure pure (parseEncodeOut out3s)
          sp3s @?= (0, 0)
          ep3s @?= (0, 2)

          let pathJson3 = T.unpack (TE.decodeUtf8 (BL.toStrict (J.encode path3s)))
          (c4, out4, err4) <- golemAt tmp ["aleph", "anchor", "resolve", "--path", pathJson3, "-"] "第二段落"
          (c4, err4) @?= (ExitSuccess, "")
          case parseResolveOut out4 of
            Left e -> assertFailure (e <> "\n" <> out4)
            Right Nothing -> assertFailure ("expected found=true, got: " <> out4)
            Right (Just (absStart, absEnd, _, _)) ->
              assertBool "contains [0, 6)" (absStart == 0 && 6 <= absEnd)

          -- resolve non-existent path -> {"found":false}, exit 0
          (c5, out5, err5) <- golemAt tmp ["aleph", "anchor", "resolve", "--path", "[{\"kind\":\"Paragraph\",\"index\":999}]", gm] ""
          (c5, err5) @?= (ExitSuccess, "")
          parseResolveOut out5 @?= Right Nothing

          -- out-of-range --start/--end -> exit 1, stderr non-empty
          (c6, out6, err6) <- golemAt tmp ["aleph", "anchor", "encode", "--start", "-1", "--end", "2", gm] ""
          c6 @?= ExitFailure 1
          out6 @?= ""
          assertBool "stderr on range error" (not (null err6))

          -- invalid UTF-8 -> exit 1, stderr non-empty
          let badUtf8 = tmp </> "bad.gm"
          BS.writeFile badUtf8 (BS.pack [0xff, 0xfe])
          (c7, out7, err7) <- golemAt tmp ["aleph", "anchor", "encode", "--start", "0", "--end", "1", badUtf8] ""
          c7 @?= ExitFailure 1
          out7 @?= ""
          assertBool "stderr on bad utf-8 encode" (not (null err7))
          (c8, out8, err8) <- golemAt tmp ["aleph", "anchor", "resolve", "--path", "[]", badUtf8] ""
          c8 @?= ExitFailure 1
          out8 @?= ""
          assertBool "stderr on bad utf-8 resolve" (not (null err8))

          -- checkText failure (NUL byte) -> exit 1
          let nulFile = tmp </> "nul.gm"
          BS.writeFile nulFile "abc\x00def\n"
          (c9, out9, err9) <- golemAt tmp ["aleph", "anchor", "resolve", "--path", "[]", nulFile] ""
          c9 @?= ExitFailure 1
          out9 @?= ""
          assertBool "stderr on checkText failure" (not (null err9))

          -- invalid --path JSON -> exit 2, stderr non-empty
          (c10, out10, err10) <- golemAt tmp ["aleph", "anchor", "resolve", "--path", "{not-an-array}", gm] ""
          c10 @?= ExitFailure 2
          out10 @?= ""
          assertBool "stderr on invalid --path JSON" (not (null err10)),
      testCase "root_adr0736_a1_a2_help" $
        withSystemTempDirectory "golem-aleph-help" $ \tmp -> do
          checkHelp tmp ["aleph", "--help"] $
            unlines
              [ "使い方: golem aleph COMMAND",
                "",
                "  Aleph 連携用の検査と補助情報を出力する",
                "",
                "オプション:",
                "  -h,--help                このヘルプを表示する",
                "",
                "コマンド:",
                "  regex-matches            正規表現スタイルの照合結果を JSON で出力する",
                "  anchor                   原稿の CST アンカーを計算または解決する"
              ]
          checkHelp tmp ["aleph", "regex-matches", "--help"] $
            unlines
              [ "使い方: golem aleph regex-matches [PROJECT] [--snapshot-stdin]",
                "",
                "  正規表現スタイルの照合結果を JSON で出力する",
                "",
                "オプション:",
                "  --snapshot-stdin         標準入力の未保存スナップショットを使う",
                "  -h,--help                このヘルプを表示する"
              ]
          checkHelp tmp ["aleph", "anchor", "--help"] $
            unlines
              [ "使い方: golem aleph anchor COMMAND",
                "",
                "  原稿の CST アンカーを計算または解決する",
                "",
                "オプション:",
                "  -h,--help                このヘルプを表示する",
                "",
                "コマンド:",
                "  encode                   バイト範囲からアンカーを計算する",
                "  resolve                  アンカー経路からバイト範囲を解決する"
              ]
          checkHelp tmp ["aleph", "anchor", "encode", "--help"] $
            unlines
              [ "使い方: golem aleph anchor encode --start BYTES --end BYTES [FILE]",
                "",
                "  バイト範囲からアンカーを計算する",
                "",
                "オプション:",
                "  --start BYTES            開始 UTF-8 バイト位置（0 始まり）",
                "  --end BYTES              終了 UTF-8 バイト位置（半開区間）",
                "  -h,--help                このヘルプを表示する"
              ]
          checkHelp tmp ["aleph", "anchor", "resolve", "--help"] $
            unlines
              [ "使い方: golem aleph anchor resolve --path JSON [FILE]",
                "",
                "  アンカー経路からバイト範囲を解決する",
                "",
                "オプション:",
                "  --path JSON              AnchorStep 配列の JSON",
                "  -h,--help                このヘルプを表示する"
              ]

          -- usage errors exit 2
          forM_
            [ ["aleph"],
              ["aleph", "--nope"],
              ["aleph", "anchor"],
              ["aleph", "anchor", "encode", "--start", "abc", "--end", "1"],
              ["aleph", "anchor", "resolve"]
            ]
            $ \args -> do
              (code, out, err) <- golemAt tmp args ""
              assertEqual (unwords args) (ExitFailure 2) code
              out @?= ""
              assertBool ("stderr non-empty for " <> unwords args) (not (null err))
    ]
  where
    checkHelp dir args expected = do
      (code, out, err) <- golemAt dir args ""
      (code, err) @?= (ExitSuccess, "")
      out @?= expected

golemAt :: FilePath -> [String] -> String -> IO (ExitCode, String, String)
golemAt dir args = readCreateProcessWithExitCode (proc "golem" args) {cwd = Just dir}

writeProject :: FilePath -> Maybe String -> Text -> IO ()
writeProject root mStyle manuscript = do
  let m = testManifest {tmChapters = ["chapters/01.gm"]}
  createDir (root </> "chapters")
  BS.writeFile (root </> "manifest.toml") (TE.encodeUtf8 (manifestToml m))
  case mStyle of
    Just s -> BS.writeFile (root </> "style.toml") (TE.encodeUtf8 (T.pack s))
    Nothing -> pure ()
  BS.writeFile (root </> "chapters/01.gm") (TE.encodeUtf8 manuscript)
  where
    createDir d = do
      (_, _, _) <- readCreateProcessWithExitCode (proc "mkdir" ["-p", d]) ""
      pure ()

evalRegex :: FilePath -> IO RegexMatches
evalRegex root = do
  e <- evaluateProject Dev root >>= either (assertFailure . show . pfDiagnostics) pure
  mBytes <- BS.readFile (root </> "chapters/01.gm")
  manBytes <- BS.readFile (root </> "manifest.toml")
  sBytes <- do
    (c, _, _) <- readCreateProcessWithExitCode (proc "test" ["-f", root </> "style.toml"]) ""
    if c == ExitSuccess then Just <$> BS.readFile (root </> "style.toml") else pure Nothing
  let inputs =
        [("manuscript:chapters/01.gm", mBytes), ("settings:manifest.toml", manBytes)]
          <> [("settings:style.toml", b) | Just b <- [sBytes]]
  pure (regexMatchesV1 inputs e)

jsonStr :: Text -> Text
jsonStr t = TE.decodeUtf8 (BL.toStrict (J.encode t))

parseRegexOut :: String -> Either String (Int, Text, [J.Value], [MatchCandidate])
parseRegexOut raw = do
  v <- J.eitherDecode (BL.fromStrict (TE.encodeUtf8 (T.pack raw)))
  parseEither
    ( J.withObject "RegexMatches" $ \o -> do
        ver <- o .: "version"
        sha <- o .: "input_sha256"
        diags <- o .: "diagnostics"
        cands <- o .: "candidates" >>= mapM parseCand
        pure (ver, sha, diags, cands)
    )
    v
  where
    parseCand :: J.Value -> Parser MatchCandidate
    parseCand = J.withObject "Candidate" $ \o -> do
      rule <- o .: "rule"
      para <- o .: "paragraph"
      spans <- o .: "spans" >>= mapM parseSpan
      styled <- o .: "styled"
      boxed <- o .: "boxed"
      mWidth <- o .: "width_em" :: Parser (Maybe Scientific)
      reason <- o .: "reason"
      conflict <- o .: "conflict"
      pure (MatchCandidate rule para spans styled boxed (fmap toRational mWidth) reason conflict)
    parseSpan = J.withObject "Span" $ \o ->
      MatchSpan <$> o .: "file" <*> o .: "start" <*> o .: "end"

parseEncodeOut :: String -> Either String (Text, [J.Value], Int, Int, (Int, Int), (Int, Int))
parseEncodeOut raw = do
  v <- J.eitherDecode (BL.fromStrict (TE.encodeUtf8 (T.pack raw)))
  parseEither
    ( J.withObject "AnchorEncode" $ \o ->
        (,,,,,)
          <$> o .: "sha256"
          <*> o .: "path"
          <*> o .: "start"
          <*> o .: "end"
          <*> (o .: "start_pos" >>= parsePos)
          <*> (o .: "end_pos" >>= parsePos)
    )
    v

parseResolveOut :: String -> Either String (Maybe (Int, Int, (Int, Int), (Int, Int)))
parseResolveOut raw = do
  v <- J.eitherDecode (BL.fromStrict (TE.encodeUtf8 (T.pack raw)))
  parseEither
    ( J.withObject "AnchorResolve" $ \o -> do
        found <- o .: "found"
        if not found
          then pure Nothing
          else
            Just
              <$> ( (,,,)
                      <$> o .: "start"
                      <*> o .: "end"
                      <*> (o .: "start_pos" >>= parsePos)
                      <*> (o .: "end_pos" >>= parsePos)
                  )
    )
    v

parsePos :: J.Value -> Parser (Int, Int)
parsePos = J.withObject "Pos" $ \o -> (,) <$> o .: "line" <*> o .: "utf16_col"
