-- | The golem command (golem-cli ADR 0001): a thin layer over the modules.
module Main (main) where

import Aleph (AlephAnchorCommand (..), AlephCommand (..), runAleph)
import AozoraImport qualified
import Control.Exception (IOException, SomeException, bracketOnError, evaluate, finally, try)
import Control.Monad (forM_, unless, when)
import Data.Aeson qualified as J
import Data.Aeson.Types (parseMaybe)
import Data.Bifunctor (first)
import Data.ByteString qualified as BS
import Data.ByteString.Char8 qualified as B8
import Data.ByteString.Lazy qualified as BL
import Data.Char (isDigit, isSpace, toLower)
import Data.Containers.ListUtils (nubOrd, nubOrdOn)
import Data.Either (fromRight, partitionEithers, rights)
import Data.IORef (newIORef, readIORef, writeIORef)
import Data.List (dropWhileEnd, intercalate, isPrefixOf, isSuffixOf, sortOn, stripPrefix)
import Data.Map.Strict qualified as Map
import Data.Maybe (fromMaybe, isJust, isNothing)
import Data.Ord (Down (..))
import Data.Set (Set)
import Data.Set qualified as Set
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Data.Text.IO qualified as TIO
import Data.UUID qualified as UUID
import Data.UUID.V4 qualified as UUID
import Golem.Cli.BibtexImport qualified as BibtexImport
import Golem.Cli.BuildCommand (BuildMode (..), buildOptions, jsonResult)
import Golem.Cli.Commit (golemCommit)
import Golem.Cli.Cover (CoverOutput (..), coverCommand)
import Golem.Cli.FontLicense (FontLicenseOptions (..), buildWithKtav, fontCheckConfigured)
import Golem.Cli.ForcePrint (forceBuildRefusal, forcePreflightRefusal, forcePrintOpt, forcedSummary)
import Golem.Cli.Help (aiHelpFooterDoc, runHelp, runNoArgs)
import Golem.Cli.LatexImport (importLimits, wasmLimits)
import Golem.Cli.ListTargets (listTargets)
import Golem.Cli.Migrate (listRules, migrateCommand)
import Golem.Cli.NewFile (writeNew)
import Golem.Cli.PdfReplace (ReplaceOptions, replaceCommand, replaceOptions)
import Golem.Cli.RunnableTime (runnableTimeNs)
import Golem.Cli.Snapshot (Snapshot (..), parseSnapshot, readSnapshotFile, snapshotFiles)
import Golem.Cli.SuiteLock (SuiteLockCmd, runSuiteLock, suiteLockOptions)
import Golem.Cli.Syntax (syntaxOfPaths)
import Golem.Cli.Validate (ValidateFormat (..), ValidateOptions (..), validatePdfX4)
import Golem.Doc.Cbor (encodeDocument)
import Golem.Driver
import Golem.Driver.BookPdf (BookPdfOutcome (..), BookPdfRequest (..), BookRequest (..), PageHashes (..), buildBookPdf)
import Golem.Driver.Galley (GalleyRequest (..))
import Golem.Driver.New
import Golem.Driver.PageValues (documentsTogether, recordedNumbering)
import Golem.Driver.SheetPdf (PagesAre (..), SheetOutcome (..), SheetRequest (..), buildSheetPdf, loadPageValues)
import Golem.Driver.Unconverted (draftSummary)
import Golem.Driver.Version (golemVersion)
import Golem.Emet.Embed (EmbedDiagnostic (..), EmbedExplain (..), EmbedExplainError (..), explainEmetCode)
import Golem.Emet.Wasm (compileEmetToWasm)
import Golem.Eval.File.Context (EvalResult (..))
import Golem.Evaluate.Edition (Edition (..))
import Golem.Evaluate.Explain (Explanation (..), Status (..), catalog, explainHint)
import Golem.Evaluate.Functions (formatFunctionFileIO)
import Golem.Evaluate.Lint (lintProject)
import Golem.Evaluate.Publication (LockUse (..), PublicationFailure (..), PublicationInputs (..), loadPublication, ownInputs)
import Golem.Fixtures.Aozora (AozoraMode (..))
import Golem.Fmt (FormatResult (..), formatTable, preprocess)
import Golem.Fmt qualified as Fmt
import Golem.Font (Axis (..), fontAxes, fontInstanceNames, loadFont)
import Golem.Lsp.BookPdf (BookAnswer (..), BookAsk (..), BookFiles (..), BookSetter (..))
import Golem.Lsp.Features (FontMetadata (..), FontMetadataReader)
import Golem.Lsp.Server (Typesetters (..), runGolemLsp)
import Golem.Lsp.SheetPdf (NumbersAre (..), SheetAnswer (..), SheetAsk (..), SheetSetter (..), SheetTypesetter)
import Golem.Markdown.Convert (Dialect (..), MarkdownDialect (..))
import Golem.Parser (ParserOptions, parseAst, parseAstWith, parseFile, parseFileWith)
import Golem.Parser.CST (pretty)
import Golem.Parser.Lower (concealedSource)
import Golem.Parser.Read (ReadFailure (..), readInfo, readTomlFile)
import Golem.Plugin (describePluginError, loadPlugin, pluginCodeForm)
import Golem.Plugin.Lock (defaultCacheDir, fetchPlugins, httpsFetcher, lockPlugins, parseLock, renderLock)
import Golem.Project (Project (..), ProjectFailure (..), SourceFile (..), loadProjectWith)
import Golem.Project.Files (Files (..), diskFiles)
import Golem.Project.Manifest (Manifest (..), PdfOutputName, PluginDecl (..), PluginSource (..), parseManifest, pdfOutputName, pdfOutputNameText)
import Golem.Project.Paths (findProjectRoot, resolveInRoot)
import Golem.Project.Style.Checks (styleNotices)
import Golem.Project.Style.Fonts (loadStyle)
import Golem.Project.Style.Types (Composition (..), KinsokuChoice (..), KinsokuSet (..), ParaStyleDef (..), Style (..), defaultStyle, paraStyle, resolveKinsokuSet)
import Golem.Syntax
import Golem.Syntax.Sha256 (sha256)
import Golem.Syntax.ShowTree (showTree)
import MarkdownImport qualified
import Options.Applicative
import Options.Applicative.Extra (helperWith)
import Repl qualified
import Specimen qualified
import Stats (printStats)
import System.Directory (canonicalizePath, createDirectoryIfMissing, doesDirectoryExist, doesFileExist, doesPathExist, getCurrentDirectory, listDirectory, makeAbsolute, pathIsSymbolicLink, removeFile, renameFile)
import System.Environment (getArgs)
import System.Exit (ExitCode (..), exitWith)
import System.FilePath (isPathSeparator, joinPath, makeRelative, normalise, splitDirectories, takeDirectory, takeExtension, takeFileName, (</>))
import System.IO (hClose, hFlush, hPutStrLn, hSetEncoding, openBinaryTempFile, stderr, stdin, stdout, utf8)
import Text.Printf (printf)

data Format = Human | Json

data InspectAs = AsCst | AsAst | AsIr | AsCbor

data Command
  = New FilePath Language Bool Bool
  | Build [Target] Profile CropMarks Bool Bool Format Bool (Maybe FilePath) FontLicenseOptions Bool Bool Bool (Maybe FilePath) (Bool, Bool, Maybe FilePath) ([FilePath], [()]) Bool (Set ForceCode)
  | Specimen Bool
  | Check Profile CropMarks Bool Bool Format (Maybe FilePath)
  | Stats Integer Integer
  | Preflight (Maybe FilePath) (Maybe PdfOutputName) CropMarks Format (Maybe FilePath) (Set ForceCode)
  | PluginFetch
  | PluginLock
  | Inspect FilePath InspectAs
  | Lint Profile Bool Bool Format (Maybe FilePath)
  | Fmt Bool [FilePath]
  | Cover FilePath CoverOutput
  | Migrate [T.Text] Bool Bool [FilePath]
  | ImportAozora AozoraImport.Encoding AozoraMode FilePath FilePath
  | ImportManuscript Dialect FilePath FilePath (Maybe FilePath)
  | ImportLatex FilePath FilePath (Maybe FilePath) (Maybe FilePath) Bool Bool Bool
  | ImportBibtex FilePath FilePath
  | EmetCompile FilePath FilePath
  | EmetRepl
  | Lsp
  | Explain [T.Text]
  | Kinsoku (Maybe FilePath) Int Bool
  | Svg FilePath SvgMode Format
  | SuiteLock SuiteLockCmd
  | Aleph AlephCommand
  | Help [T.Text] Bool Bool
  | ValidatePdfX4 ValidateOptions
  | PdfReplace ReplaceOptions

main :: IO ()
main = do
  -- stdout and stderr are UTF-8 whatever the locale (docs/adr/0002-determinism.md)
  mapM_ (`hSetEncoding` utf8) [stdout, stderr]
  args <- getArgs
  if null args
    then runNoArgs localize cli >>= exitWith
    else -- no backtracking: the options of golem (--version) are not options of
    -- its commands, so golem build --version is a usage error (docs/adr/0004)
      case execParserPure (prefs noBacktrack) cli args of
        Success cmd -> run cmd >>= exitWith
        Failure failure -> do
          let (msg, code) = renderFailure failure "golem"
          hPutStrLn (if code == ExitSuccess then stdout else stderr) (localize msg)
          exitWith code
        r@(CompletionInvoked _) -> handleParseResult r >>= run >>= exitWith

{- | Usage errors exit with 2 (golem-cli ADR 0001, ADR 0004); the messages
are in Japanese.
-}
cli :: ParserInfo Command
cli = info (commands <**> helpOption <**> versionOption) (fullDesc <> progDesc "Golem の組版システム" <> footerDoc (Just aiHelpFooterDoc) <> failureCode 2)

helpOption :: Parser (a -> a)
helpOption = helperWith (long "help" <> short 'h' <> help "このヘルプを表示する")

{- | golem --version prints @golem@ and the version (docs/adr/0004).
simpleVersioner is not used because its help is in English.
-}
versionOption :: Parser (a -> a)
versionOption = infoOption ("golem " <> T.unpack golemVersion) (long "version" <> hidden <> help "バージョンを表示する")

-- | Reads one of the given words.
choice :: String -> [(String, a)] -> ReadM a
choice what values = eitherReader (choose what values)

choose :: String -> [(String, a)] -> String -> Either String a
choose what values s = maybe (Left ("未知の" <> what <> "です: " <> s <> "（" <> intercalate "、" (map fst values) <> " のいずれか）")) Right (lookup s values)

profileOpt :: Parser Profile
profileOpt =
  option
    (choice "プロファイル" [("dev", Dev), ("prod", Prod)])
    (long "profile" <> value Dev <> metavar "dev|prod" <> help "ビルドのプロファイル（既定は dev）")

languageOpt :: Parser Language
languageOpt =
  option
    (choice "言語" [("ja", Japanese), ("en", English)])
    (long "language" <> value Japanese <> metavar "ja|en" <> help "雛形の言語（既定は ja）")

formatOpt :: Parser Format
formatOpt =
  option
    (choice "出力形式" [("human", Human), ("json", Json)])
    (long "format" <> value Human <> metavar "human|json" <> help "診断の出力形式（既定は human）")

ktavBuildOptions :: Parser FontLicenseOptions
ktavBuildOptions =
  FontLicenseOptions
    <$> switch (long "check-font-licenses" <> help "出力するフォントの許諾を ktav で確認する")
    <*> strOption (long "ktav" <> metavar "PATH" <> value "ktav" <> help "許諾確認に使う ktav の実行ファイル")
    <*> optional (strOption (long "ktav-state-dir" <> metavar "DIR" <> help "ktav のカタログと取り込み済みフォントの状態ディレクトリ"))

-- | --no-notices: no notice for this run (golem-syntax ADR 0002).
noNoticesOpt :: Parser Bool
noNoticesOpt = switch (long "no-notices" <> help "お知らせを表示しない")

{- | --verbose (-v): the infos too (docs/adr 0104). -v is not --version,
which has no short form.
-}
verboseOpt :: Parser Bool
verboseOpt = switch (long "verbose" <> short 'v' <> help "情報（info）の diagnostic も表示する")

targetOpt :: Parser Target
targetOpt =
  option
    (eitherReader buildTarget)
    (long "target" <> metavar "TARGET" <> help "出力の種類または pdf:<名前> を選ぶ（複数指定可）。省くと pdf-screen を除く従来のターゲットを作る。markdown はマニフェストに [targets.markdown] があるときだけ。")
  where
    buildTarget arg
      | "pdf:" `isPrefixOf` arg = TargetNamedPdf <$> namedPdfTarget arg
      | otherwise = choose "ターゲット" [(T.unpack (targetName t), t) | (t, _) <- targetCatalog] arg

preflightTargetOpt :: Parser PdfOutputName
preflightTargetOpt =
  option (eitherReader namedPdfTarget) (long "target" <> metavar "pdf:<名前>" <> help "名前付き PDF の設定でプリフライトする")

namedPdfTarget :: String -> Either String PdfOutputName
namedPdfTarget arg
  | Just name <- stripPrefix "pdf:" arg =
      maybe (Left ("名前付き PDF の名前が不正です: " <> arg)) Right (pdfOutputName (T.pack name))
  | otherwise = Left ("名前付き PDF は pdf:<名前> で指定します: " <> arg)

-- | The crop marks of the PDF (golem-pdf ADR 0004).
marksOpt :: Parser CropMarks
marksOpt =
  option
    (choice "トンボの形" [("japanese", JapaneseMarks), ("western", WesternMarks), ("none", NoMarks)])
    (long "marks" <> value NoMarks <> metavar "japanese|western|none" <> help "PDF に付けるトンボ（既定は none）。style.toml の [page] に panels か folds があれば、折りトンボも描く")

-- | golem migrate (root ADR 0657): the rules by name, --check, --list and the files.
migrateOptions :: Parser Command
migrateOptions =
  Migrate
    <$> many (strOption (long "rule" <> metavar "NAME" <> help "当てる規則（何度でも書ける。省くと既定で当てる規則をすべて当てる）"))
    <*> switch (long "check" <> help "書き換えずに、変わるファイルを示すだけにする")
    <*> switch (long "list" <> help "規則の一覧を表示する")
    <*> many (strArgument (metavar "FILE"))

statsDimension :: String -> String -> Parser Integer
statsDimension optionName description =
  option (eitherReader positive) (long optionName <> metavar "N" <> value 20 <> showDefault <> help description)
  where
    positive raw | not (null raw) && all isDigit raw, n > 0 = Right n
      where
        n = read raw
    positive _ = Left "正の整数を指定してください"

inspectAsOpt :: Parser InspectAs
inspectAsOpt =
  option
    (choice "表示の種類" [("cst", AsCst), ("ast", AsAst), ("ir", AsIr), ("cbor", AsCbor)])
    (long "as" <> value AsCst <> metavar "cst|ast|ir|cbor" <> help "表示するもの（既定は cst）")

{- | A diagnostic code documented in docs/diagnostics/, in any case, put
into upper case (golem-cli ADR 0005); anything else is the message of the
error. golem explain checks every code it is given, after the parsing of the
arguments, so that it reports every bad one (golem-cli ADR 0009).
-}
checkCode :: T.Text -> Either T.Text T.Text
checkCode s
  | not (isCodeShape code) =
      Left ("診断のコードは " <> codeShapeWording <> "を続けたものです: " <> s)
  | Map.member code catalog = Right code
  | otherwise = Left ("未知の診断のコードです: " <> s <> "。プラグインが出す診断は、プラグインの文書を参照してください")
  where
    code = T.toUpper s

{- | An argument of golem explain with a /, a code of a plugin's diagnostic
(docs/adr/0108): @Just (Right line)@, one line that golem has no section
for it, when the part after the / is of the form of docs/adr/0139
('pluginCodeForm'), and @Just (Left message)@ otherwise (docs/adr/0151).
The message names the first place that is wrong, in the order the number of
/, the part before it, the part after it (docs/adr/0164).
An argument without a / is a code of Golem: 'Nothing'.
-}
pluginCode :: T.Text -> Maybe (Either T.Text T.Text)
pluginCode s
  | not (T.any (== '/') s) = Nothing
  | [name, c] <- T.splitOn "/" s = Just (check name c)
  | otherwise = Just (Left (bad "/ は一つだけです"))
  where
    check name c
      | T.null name || T.any isSpace name = Left (bad "/ の前はプラグインの宣言の名前で、空でなく、空白を含みません")
      | not (pluginCodeForm c) = Left (bad "/ の後は英小文字で始まり、英小文字、数字、- だけからなります")
      | otherwise = Right (s <> ": プラグインの診断のコードです。説明は golem にはないので、プラグインの文書を参照してください")
    bad why = "プラグインの診断のコードの形が不正です: " <> s <> "。" <> why

{- | An argument of @golem explain@ for @tett23/emet@: starts with @emet/@
(case-insensitive) and contains exactly one @/@ (root ADR 0752).
Returns the part after @emet/@.
-}
emetCode :: T.Text -> Maybe T.Text
emetCode s = case T.splitOn "/" s of
  [prefix, rest] | T.toLower prefix == "emet" -> Just rest
  _ -> Nothing

{- | The key by which golem explain drops a repeated argument: a code of
Golem, or an @emet/@ code with a single @/@ (root ADR 0752), in upper case,
and a code of a plugin as it is spelled, as its check tells the cases apart
(docs/adr/0164). Two arguments of one key are checked alike.
-}
dedupKey :: T.Text -> T.Text
dedupKey s
  | isJust (emetCode s) = T.toUpper s
  | T.any (== '/') s = s
  | otherwise = T.toUpper s

commands :: Parser Command
commands =
  subparser
    ( commandGroup "コマンド:"
        <> metavar "COMMAND"
        <> cmd "new" (New <$> strArgument (metavar "DIR") <*> languageOpt <*> switch (long "no-fonts" <> help "フォントを取得しない") <*> switch (long "screen" <> help "画面で読む本の雛形を作る（既定は印刷用で、塗り足しと出力インテントを設定する）")) "プロジェクトを作る"
        <> cmd "build" (Build <$> many targetOpt <*> profileOpt <*> marksOpt <*> noNoticesOpt <*> verboseOpt <*> formatOpt <*> switch (long "font-approval" <> help "フォント計画への外部からの許可を待つ") <*> optional (strOption (long "staging-dir" <> metavar "DIR" <> help "フォントの許可を受けた成果物の作業先")) <*> ktavBuildOptions <*> switch (long "source-map" <> help "PDF の隣に layout-map.json を出力する") <*> switch (long "snapshot-stdin" <> help "標準入力の revision と files を使って dev で試し組みする") <*> switch (long "no-output" <> help "成果物を書かずに diagnostics だけを出す（--snapshot-stdin と使う）") <*> publicationOpt <*> galleyOpts <*> ((,) <$> many (strOption (long "timings" <> metavar "FILE" <> help "ビルドの処理時間と取得できた GC 統計をプロジェクト外の新規 JSON ファイルに書く")) <*> many (flag' () (long "timings-detail" <> help "評価と組版の段ごとの時間と CPU 時間も --timings の JSON に書く（ビルドは遅くなる）"))) <*> switch (long "list-targets" <> help "ビルドせずに、--target に書ける固定の名前の一覧を表示する（--format のほかのオプションは使わない）") <*> forcePrintOpt "紙面に影響しないエラーを通し、build/pdf-forced に PDF を書く（G07107、G07120、G08134。複数指定可）") "出力を build/ に書く"
        <> cmd "specimen" (Specimen <$> switch (long "capabilities" <> help "見本の対応と契約版を表示する")) "隔離した経路でフォント見本を組む"
        <> cmd "check" (Check <$> profileOpt <*> marksOpt <*> noNoticesOpt <*> verboseOpt <*> formatOpt <*> checkPublicationOpt) "出力を書かずに検査する"
        <> cmd "preflight" (Preflight <$> optional (strOption (long "rules" <> metavar "FILE" <> help "プリフライトの設定のファイル（既定は preflight.toml）")) <*> optional preflightTargetOpt <*> marksOpt <*> formatOpt <*> publicationOpt <*> forcePrintOpt "build の --force-print と同じエラーを通して検査する") "入稿の前に PDF を検査する"
        <> cmd
          "plugin"
          ( subparser
              ( commandGroup "コマンド:"
                  <> metavar "COMMAND"
                  <> cmd "fetch" (pure PluginFetch) "plugins.lock のとおりにプラグインを取得する"
                  <> cmd "lock" (pure PluginLock) "プラグインを取得し、ハッシュを plugins.lock に書く"
              )
          )
          "プラグインを管理する"
        <> cmd "lint" (Lint <$> profileOpt <*> noNoticesOpt <*> verboseOpt <*> formatOpt <*> checkPublicationOpt) "lint の規則を適用する"
        <> cmd "fmt" (Fmt <$> switch (long "check" <> help "整形が必要なファイルを示すだけにする") <*> many (strArgument (metavar "FILE"))) "原稿を整形する"
        <> cmd "migrate" migrateOptions "原稿の旧記法を今の記法に書き換える"
        <> cmd
          "import"
          ( subparser
              ( commandGroup "コマンド:"
                  <> cmd "aozora" aozoraOptions "青空文庫のテキストを Golem 原稿に変換する"
                  <> cmd "markdown" markdownOptions "Markdown を Golem 原稿に変換する"
                  <> cmd "latex" latexOptions "LaTeX を Golem 原稿に変換する"
                  <> cmd "tikz" tikzOptions "TikZ を Golem 原稿に変換する"
                  <> cmd "bibtex" bibtexOptions "BibTeX の書誌を CSL-JSON に変換する"
              )
          )
          "外部の原稿と書誌を取り込む"
        <> cmd "cover" coverOptions "本体表紙またはカバーを作る"
        <> cmd
          "pdf"
          ( subparser
              ( commandGroup "コマンド:"
                  <> metavar "COMMAND"
                  <> cmd "replace" (PdfReplace <$> replaceOptions) "完成した PDF のページを、組版せずに差し替える"
              )
          )
          "完成した PDF を扱う"
        <> cmd
          "emet"
          ( subparser
              ( commandGroup "コマンド:"
                  <> metavar "COMMAND"
                  <> cmd "compile" emetCompileOptions "Emet のインラインコマンドを Wasm プラグインにコンパイルする"
              )
          )
          "Emet ファイルを扱う"
        <> cmd "repl" (subparser (commandGroup "コマンド:" <> metavar "LANGUAGE" <> cmd "emet" (pure EmetRepl) "Emet の式を対話的に評価する")) "対話的に式を評価する"
        <> cmd "lsp" (pure Lsp) "標準入出力で LSP サーバーを動かす"
        <> cmd "stats" (Stats <$> statsDimension "chars-per-line" "換算する1行の文字数" <*> statsDimension "lines-per-page" "換算する1ページの行数") "本文の文字数、ワード数、組版行数と換算ページ数を表示する"
        <> cmd "inspect" (Inspect <$> strArgument (metavar "FILE") <*> inspectAsOpt) "ファイルの CST、AST、IR を表示する"
        <> cmd "explain" (Explain <$> many (strArgument (metavar "CODE..."))) "診断のコードの説明を表示する"
        <> cmd "svg" svgOptions "原稿の図形を単体の SVG に書き出す"
        <> cmd "kinsoku" kinsokuOptions "プロジェクトの禁則とぶら下げの設定を JSON で表示する"
        <> cmd "suite-lock" (SuiteLock <$> suiteLockOptions) "suite.lock.toml の計算・確定・検査を行う"
        <> cmd "aleph" alephOptions "Aleph 連携用の検査と補助情報を出力する"
        <> cmd "validate" validateOptions "完成したファイルを規格に照らして判定する"
        <> cmd
          "help"
          ( Help
              <$> many (strArgument (metavar "SUBCOMMAND..."))
              <*> switch (long "human" <> help "人間向けのヘルプを表示する（既定）")
              <*> switch (long "ai" <> help "AI エージェント向けの構造化 JSON ヘルプを表示する")
          )
          "人間向けまたは AI 向けの構造化ヘルプを表示する"
    )
  where
    cmd name p desc = command name (info (p <**> helpOption) (progDesc desc))
    validateOptions =
      subparser
        ( commandGroup "コマンド:"
            <> metavar "TARGET"
            <> cmd
              "pdf-x4"
              ( ValidatePdfX4
                  <$> ( ValidateOptions
                          <$> strArgument (metavar "FILE")
                          <*> many (strOption (long "external-profile" <> metavar "PATH" <> help "PDF/X-4p の外部 ICC プロファイルのパス"))
                          <*> many (strOption (long "spot-names" <> metavar "PATH" <> help "業界で認められた特色名として足す一覧のファイル"))
                          <*> many (strOption (long "spot-words" <> metavar "PATH" <> help "特色名に使わないのがよい語として足す一覧のファイル"))
                          <*> ((\case Human -> ValidateHuman; Json -> ValidateJson) <$> formatOpt)
                      )
              )
              "完成した PDF の PDF/X-4 のファイルの要件への適合を判定する"
        )
    alephOptions =
      Aleph
        <$> subparser
          ( commandGroup "コマンド:"
              <> metavar "COMMAND"
              <> cmd "regex-matches" (AlephRegexMatches <$> optional (strArgument (metavar "PROJECT")) <*> switch (long "snapshot-stdin" <> help "標準入力の未保存スナップショットを使う")) "正規表現スタイルの照合結果を JSON で出力する"
              <> cmd
                "anchor"
                ( AlephAnchor
                    <$> subparser
                      ( commandGroup "コマンド:"
                          <> metavar "COMMAND"
                          <> cmd "encode" (AlephAnchorEncode <$> option auto (long "start" <> metavar "BYTES" <> help "開始 UTF-8 バイト位置（0 始まり）") <*> option auto (long "end" <> metavar "BYTES" <> help "終了 UTF-8 バイト位置（半開区間）") <*> optional (strArgument (metavar "FILE"))) "バイト範囲からアンカーを計算する"
                          <> cmd "resolve" (AlephAnchorResolve <$> strOption (long "path" <> metavar "JSON" <> help "AnchorStep 配列の JSON") <*> optional (strArgument (metavar "FILE"))) "アンカー経路からバイト範囲を解決する"
                      )
                )
                "原稿の CST アンカーを計算または解決する"
          )

data SvgMode
  = SvgStandalone (Maybe T.Text) (Maybe T.Text) (Maybe T.Text) (Maybe FilePath) (Maybe FilePath)
  | SvgFigure T.Text (Maybe FilePath)
  | SvgFigures FilePath
  | SvgInvalid T.Text

svgOptions :: Parser Command
svgOptions =
  Svg <$> strArgument (metavar "FILE") <*> modes <*> formatOpt
  where
    modes =
      select
        <$> optional (strOption (long "figure" <> metavar "LABEL" <> help "指定したラベルの図版を書き出す"))
        <*> switch (long "figures" <> help "プロジェクトのレイアウト図版をまとめて書き出す")
        <*> optional (strOption (long "out-dir" <> metavar "DIR" <> help "図版の SVG の出力先ディレクトリ"))
        <*> optional (strOption (long "width" <> metavar "LENGTH" <> help ".gm のキャンバスの幅"))
        <*> optional (strOption (long "height" <> metavar "LENGTH" <> help ".gm のキャンバスの高さ"))
        <*> optional (strOption (long "entry" <> metavar "NAME" <> help ".emet の公開ブロック関数"))
        <*> optional (strOption (long "style" <> metavar "FILE" <> help "図形の体裁を指定する TOML"))
        <*> optional (strOption (long "output" <> short 'o' <> metavar "FILE" <> help "SVG の出力先"))
    select label bulk directory width height entry styleFile output =
      let standalone = isNothing width && isNothing height && isNothing entry && isNothing styleFile
       in case (label, bulk, directory) of
            (Nothing, False, Nothing) -> SvgStandalone width height entry styleFile output
            (Just name, False, Nothing) | standalone -> SvgFigure name output
            (Nothing, True, Just dir) | standalone && isNothing output -> SvgFigures dir
            _ -> SvgInvalid "--figure LABEL [-o FILE] または --figures --out-dir DIR を指定します。単体の図形を出力する引数とは組み合わせられません"

-- | golem kinsoku [PATH] [--schema 1|2] [--snapshot-stdin] (root ADR 0417, root ADR 0675).
kinsokuOptions :: Parser Command
kinsokuOptions =
  Kinsoku
    <$> optional (strArgument (metavar "PATH" <> help "プロジェクトを探す起点（既定は現在のディレクトリ）"))
    <*> option (choice "版" [("1", 1), ("2", 2)]) (long "schema" <> value 1 <> metavar "1|2" <> help "出力する JSON の版（既定は 1）")
    <*> switch (long "snapshot-stdin" <> help "標準入力の変更を重ねる（版 2 のみ）")

bibtexOptions :: Parser Command
bibtexOptions =
  ImportBibtex
    <$> strArgument (metavar "INPUT" <> help "UTF-8 の BibTeX ファイル")
    <*> strOption (long "output" <> metavar "OUTPUT" <> help "新規の CSL-JSON ファイル")

coverOptions :: Parser Command
coverOptions =
  Cover
    <$> strArgument (metavar "CONFIG")
    <*> ( flag' CoverPlanOnly (long "plan" <> help "寸法と加工指定を標準出力に表示する")
            <|> (CoverFiles <$> strOption (long "output" <> metavar "DIR" <> help "PDF と加工情報を新しいディレクトリに書く"))
        )

emetCompileOptions :: Parser Command
emetCompileOptions =
  EmetCompile
    <$> strArgument (metavar "FILE" <> help "インラインコマンドを一つ公開する Emet の入口")
    <*> strOption (long "output" <> metavar "FILE.wasm" <> help "出力する Wasm プラグイン")

aozoraOptions :: Parser Command
aozoraOptions =
  ImportAozora
    <$> option (choice "文字コード" [("utf-8", AozoraImport.Utf8), ("shift-jis", AozoraImport.ShiftJis), ("Shift_JIS", AozoraImport.ShiftJis)]) (long "encoding" <> value AozoraImport.Utf8 <> metavar "utf-8|shift-jis" <> help "入力の文字コード（既定は UTF-8）")
    <*> option (choice "原稿の種類" [("verse", Verse), ("prose", Prose)]) (long "mode" <> value Verse <> metavar "verse|prose" <> help "行を保つ韻文か、空行で分ける散文か（既定は verse）")
    <*> strArgument (metavar "INPUT")
    <*> strOption (long "output" <> metavar "OUTPUT" <> help "新しく書く UTF-8 の原稿")

markdownOptions :: Parser Command
markdownOptions =
  ImportManuscript . Markdown
    <$> option (choice "方言" [("gfm", Gfm), ("zenn", Zenn)]) (long "dialect" <> value Gfm <> metavar "gfm|zenn" <> help "Markdown の方言（既定は gfm）")
    <*> strArgument (metavar "INPUT" <> help "UTF-8 の原稿（- は標準入力）")
    <*> strOption (long "output" <> metavar "OUTPUT" <> help "新しい .gm ファイル（- は標準出力）")
    <*> optional (strOption (long "figure-alt" <> metavar "FILE" <> help "図の代替文を入力順に並べた JSON 文字列配列"))

latexOptions :: Parser Command
latexOptions =
  ImportLatex
    <$> strArgument (metavar "INPUT" <> help "UTF-8 の原稿（- は標準入力）")
    <*> strOption (long "output" <> metavar "OUTPUT" <> help "新しい .gm ファイル（- は標準出力）")
    <*> optional (strOption (long "figure-alt" <> metavar "FILE" <> help "図の代替文を入力順に並べた JSON 文字列配列"))
    <*> optional (strOption (long "project" <> metavar "DIR" <> help "本のフォルダ（--snapshot-stdin と使う）"))
    <*> switch (long "snapshot-stdin" <> help "標準入力の未保存のファイルを重ね、ファイルを書かずに答える")
    <*> option (choice "出力形式" [("human", False), ("json", True)]) (long "format" <> value False <> metavar "human|json" <> help "json は結果を一行の JSON で標準出力に書く（--snapshot-stdin と使う）")
    <*> switch (long "no-resource-limits" <> help "変換に使う計算の量とメモリー（1 GiB）の上限を外す")

tikzOptions :: Parser Command
tikzOptions =
  ImportManuscript Tikz
    <$> strArgument (metavar "INPUT" <> help "UTF-8 の原稿（- は標準入力）")
    <*> strOption (long "output" <> metavar "OUTPUT" <> help "新しい .gm ファイル（- は標準出力）")
    <*> optional (strOption (long "figure-alt" <> metavar "FILE" <> help "図の代替文を入力順に並べた JSON 文字列配列"))

{- | Puts into Japanese the phrases that optparse-applicative 0.19.0.0
writes itself (golem-cli ADR 0004). The golden tests of golem-cli catch a
phrase that a new version changes.
-}
localize :: String -> String
localize = intercalate "\n" . go . lines
  where
    go = \case
      [] -> []
      l : ls
        | Just rest <- stripPrefix "Usage: " l ->
            -- 使い方 is one column wider than Usage, so continued lines move by one
            let (cont, after) = span (" " `isPrefixOf`) ls
             in dropWhileEnd (== ' ') ("使い方: " <> rest) : map (dropWhileEnd (== ' ') . (' ' :)) cont <> go after
        | otherwise -> line l : go ls
    line l
      | l == "Available options:" = "オプション:"
      | l `elem` ["Did you mean this?", "Did you mean one of these?"] = "次のことですか？"
      | Just x <- between "Invalid option `" "'" l = "未知のオプションです: " <> x
      | Just x <- between "Invalid argument `" "'" l = "未知の引数です: " <> x
      | Just x <- between "The option `" "` expects an argument." l = "オプション " <> x <> " には値が必要です"
      | Just x <- stripPrefix "Missing: " l = "足りない引数があります: " <> x
      | Just x <- stripPrefix "option " l = "オプション " <> x
      | otherwise = l
    between pre post l = stripPrefix pre l >>= \r -> reverse <$> stripPrefix (reverse post) (reverse r)

run :: Command -> IO ExitCode
run = \case
  EmetCompile entryFile outputFile -> emetCompileRun entryFile outputFile
  EmetRepl -> Repl.run
  New dir lang noFonts screen -> newProject dir lang noFonts screen
  Build tgs profile marks quiet verbose fmt approved stage ktav sourceMap snapshot noOutput publication galley timingsArgs listing forced
    | listing -> listTargets (case fmt of Json -> True; Human -> False)
    | Just why <- galleyRefusal tgs sourceMap snapshot galley -> TIO.hPutStrLn stderr ("golem build: " <> why) >> pure (ExitFailure 2)
    | (isGalley, _, _) <- galley,
      Just why <- forceBuildRefusal forced tgs [("--galley", isGalley), ("--font-approval", approved), ("--check-font-licenses", checkFonts ktav), ("--snapshot-stdin", snapshot)] ->
        refuseOptions ("golem build: " <> why)
    | Just why <- snapshotRefusal snapshot noOutput sourceMap approved stage ktav -> refuseOptions ("golem build: " <> why)
    | otherwise ->
        validateTimings timingsArgs >>= \case
          Left why -> TIO.hPutStrLn stderr ("golem build: " <> why) >> pure (ExitFailure 2)
          Right timings
            | snapshot -> buildSnapshot profile timings tgs marks quiet verbose fmt sourceMap noOutput publication
            | approved /= isJust stage -> hPutStrLn stderr "--font-approval と --staging-dir は一緒に指定してください" >> pure (ExitFailure 2)
            | otherwise -> withTimings profile timings $ \obs -> do
                let (isGalley, shown, file) = galley
                    base =
                      (buildOptions "." (WriteTargets tgs sourceMap) profile marks quiet verbose)
                        { optGalley = if isGalley then Just (GalleyRequest shown file) else Nothing,
                          optTimings = obs,
                          optForcePrint = forced,
                          optGolemCommit = golemCommit
                        }
                    discardForced = unless (Set.null forced) . discardForcedPrint "."
                    -- the outputs of a book that is not known are left as they are (root ADR 0848)
                    unresolved failed r = case failureEdition failed of
                      Nothing -> pure r
                      Just edition -> discardForced edition >> tellOfKeptPdfs base {optEdition = edition} r
                withPublication fmt (FixInputs golemVersion) (optFiles base) publication unresolved $ \inputs -> do
                  let options = ofPublication inputs base
                  discardForced (optEdition options)
                  -- ktav checks the fonts of every build that no caller approves, the galley too (root ADR 0777)
                  -- and golem-driver refuses --force-print in a book that asks for that check (root ADR 0798)
                  checked <- if approved || not (Set.null forced) then pure False else if checkFonts ktav then pure True else fontCheckConfigured (optFiles options) "manifest.toml"
                  case stage of
                    Just dir -> runApprovedBuild dir fmt inputs options {optKeptPdfs = TellKeptPdfs}
                    Nothing -> do
                      r <- atChosen inputs <$> if checked then buildWithKtav ktav options else build options
                      code <- report fmt r
                      case fmt of
                        Human | not (Set.null forced) -> TIO.hPutStr stderr (forcedSummary r)
                        _ -> pure ()
                      pure code
  Specimen capabilities -> Specimen.run capabilities
  Check profile marks quiet verbose fmt publication -> do
    let base = buildOptions "." CheckOnly profile marks quiet verbose
    withPublication fmt WithoutLock (optFiles base) publication (const pure) $ \inputs ->
      report fmt . atChosen inputs =<< build (ofPublication inputs base)
  Preflight rules target marks fmt publication forced
    | Just why <- forcePreflightRefusal forced target -> refuseOptions ("golem preflight: " <> why)
    | Just _ <- rules, Just _ <- publication -> refuseOptions "golem preflight: --rules は --publication と使えません"
    | otherwise -> withPublication fmt (FixInputs golemVersion) (diskFiles ".") publication (const pure) $ \inputs -> preflightRun (publicationPreflight inputs <|> rules) inputs target marks fmt forced
  PluginFetch -> pluginFetch
  PluginLock -> pluginLock
  Stats charsPerLine rows -> do
    root <- getCurrentDirectory
    result <- manuscriptLines (defaultOptions root)
    case result of
      Left (sources, ds) -> putHuman sources ds >> pure (ExitFailure 1)
      Right body -> printStats charsPerLine rows body >> pure ExitSuccess
  Inspect path mode -> inspect path mode
  Lint profile quiet verbose fmt publication ->
    withPublication fmt WithoutLock (diskFiles ".") publication (const pure) $ \inputs -> do
      (infos, ds) <- lintProject (publicationFiles inputs (diskFiles ".")) profile quiet verbose "."
      report fmt (atChosen inputs (BuildResult ds infos []))
  Fmt check files -> formatFiles check files
  Migrate _ _ True _ -> listRules
  Migrate rules check False files -> migrateCommand putHuman rules check files
  Cover config output -> coverCommand config output
  ImportAozora encoding mode input output -> AozoraImport.run encoding mode input output
  ImportManuscript dialect input output mFigureAlt -> MarkdownImport.run putHuman importLimits dialect input output mFigureAlt
  ImportLatex input output mFigureAlt project snapshot json unlimited
    | not snapshot, isJust project || json -> refuseOptions "golem import latex: --project と --format json は --snapshot-stdin と使います"
    | not snapshot -> MarkdownImport.run putHuman (if unlimited then wasmLimits else importLimits) Latex input output mFigureAlt
    | output /= "-" || not json -> refuseOptions "golem import latex: --snapshot-stdin には --output - と --format json が要ります"
    | input == "-" -> refuseOptions "golem import latex: --snapshot-stdin では INPUT に - を使えません"
    | otherwise -> MarkdownImport.runForEditor putHuman (if unlimited then wasmLimits else importLimits) (MarkdownImport.Editor input project mFigureAlt)
  ImportBibtex input output -> BibtexImport.run input output
  Lsp -> (\c -> if c == 0 then ExitSuccess else ExitFailure c) <$> runGolemLsp readFontMetadata Typesetters {tsSheet = Just setSheet, tsBook = Just bookSetter}
  Explain code -> explain code
  Kinsoku path schema snapshot -> kinsoku (fromMaybe "." path) schema snapshot
  Svg file mode format -> svgRun file mode format
  SuiteLock sc -> runSuiteLock sc
  Aleph sub -> runAleph putHuman sub
  Help subcommands humanFlag aiFlag -> runHelp localize cli subcommands humanFlag aiFlag
  ValidatePdfX4 opts -> validatePdfX4 opts
  PdfReplace opts -> replaceCommand opts

-- | One versioned exchange before any output is written (root ADR 0591).
runApprovedBuild :: FilePath -> Format -> PublicationInputs -> BuildOptions -> IO ExitCode
runApprovedBuild stage format inputs options = do
  planId <- UUID.toText <$> UUID.nextRandom
  acknowledged <- newIORef False
  let send message = BL.hPutStr stdout (J.encode (J.object message) <> "\n") >> hFlush stdout
      identifiers event = ["type" J..= (event :: T.Text), "version" J..= (1 :: Int), "planId" J..= planId]
      verify selected fonts = do
        send (identifiers "font-plan" <> ["targets" J..= map targetName selected, "fonts" J..= map encodePlannedFont fonts])
        incoming <- try (B8.hGetLine stdin) :: IO (Either IOException BS.ByteString)
        let accepted = case incoming of
              Left _ -> False
              Right bytes -> fromMaybe False (J.decodeStrict' bytes >>= parseMaybe (readReply planId))
        writeIORef acknowledged accepted
        pure accepted
  (r, boms) <- first (atChosen inputs) <$> buildWithFontApproval stage verify options
  accepted <- readIORef acknowledged
  code <- report format r
  case (accepted, code) of
    (True, ExitSuccess) -> send (identifiers "build-complete" <> ["files" J..= brWritten r, "fontBoms" J..= map encodeFontBom boms]) >> pure ExitSuccess
    (False, ExitSuccess) -> pure (ExitFailure 1)
    _ -> pure code
  where
    readReply plan =
      J.withObject "font-approval" $ \fields -> do
        kind <- fields J..: "type"
        version <- fields J..: "version"
        ident <- fields J..: "planId"
        accepted <- fields J..: "approved"
        pure (kind == ("font-approval" :: T.Text) && version == (1 :: Int) && ident == plan && accepted)
    -- what the caller needs to have ktav write the list of fonts of an output (root ADR 0895)
    encodeFontBom bom = J.object ["path" J..= fbPath bom, "input" J..= encodeFontBomInput bom]

-- | The PDF of a sheet for golem/sheetPdf of the language server (root ADR 0830).
setSheet :: SheetTypesetter
setSheet recorded = do
  values <- maybe (pure Nothing) loadPageValues recorded
  pure
    SheetSetter
      { ssTogether = documentsTogether values,
        ssNumbering = (values >>=) . recordedNumbering,
        ssSet = \ask -> fmap (result ask) <$> buildSheetPdf (request values ask) (saEvaluated ask)
      }
  where
    -- a client tells by it an answer of the edition chosen before (root ADR 0848)
    publication ask = "publication" J..= saPublication ask
    request values ask =
      SheetRequest
        { srRoot = saRoot ask,
          srFiles = saFiles ask,
          srTexts = saTexts ask,
          srSheet = saSheet ask,
          srOutputDir = saOutputDir ask,
          srPageValues = values,
          srApproved = Set.fromList (saApprovedFonts ask)
        }
    result ask = \case
      SheetNeedsFonts fonts -> SheetAnswer False $ J.object ["kind" J..= ("font-approval" :: T.Text), publication ask, "fonts" J..= map encodePlannedFont fonts]
      SheetBuilt pdf layoutMap (physical, shown) pages placeKnown ->
        SheetAnswer True $
          J.object
            [ "kind" J..= ("built" :: T.Text),
              publication ask,
              "pdf" J..= pdf,
              "layoutMap" J..= layoutMap,
              "firstPage" J..= J.object ["physical" J..= physical, "shown" J..= shown],
              "pageNumbers" J..= case pages of
                PagesCurrent -> "current" :: T.Text
                PagesProvisional -> "provisional"
                PagesNone -> "none",
              "position" J..= (if placeKnown then "current" else "provisional" :: T.Text),
              "numbers" J..= case saNumbers ask of
                NumbersCurrent -> "current" :: T.Text
                NumbersProvisional -> "provisional"
                NumbersNone -> "none"
            ]

-- | The PDF of the book for golem/bookPdf of the language server (root ADR 0897), with states up to 2 GiB of values that live (root ADR 0896).
bookSetter :: BookSetter
bookSetter =
  BookSetter
    { bkLiveLimit = 2 * 1024 * 1024 * 1024,
      bkSet = \reuse ask -> fmap (first answer) <$> buildBookPdf reuse (request ask) (baEvaluated ask)
    }
  where
    request ask =
      BookPdfRequest
        { bqBook = BookRequest {brRoot = baRoot ask, brFiles = baFiles ask, brPublication = baPublication ask, brTimings = Nothing},
          bqTexts = baTexts ask,
          bqOutputDir = baOutputDir ask,
          bqApproved = Set.fromList (baApprovedFonts ask)
        }
    answer = \case
      BookPdfNeedsFonts fonts -> BookFontApproval (map encodePlannedFont fonts)
      BookPdfBuilt pdf layoutMap pages pageValues (PageHashes whole hashes) diagnostics ->
        BookBuilt (BookFiles pdf layoutMap pages pageValues) whole hashes (fromMaybe [] (J.decodeStrict (TE.encodeUtf8 diagnostics)))

svgRun :: FilePath -> SvgMode -> Format -> IO ExitCode
svgRun input mode fmt = case mode of
  SvgStandalone width height entry stylePath output ->
    loadThenWrite (standaloneSvg input width height entry stylePath) (writeOne output)
  SvgFigure label output -> loadThenWrite (projectFigureSvg input label) (writeOne output)
  SvgFigures directory -> loadThenWrite (projectFigureSvgs input) (writeAll directory)
  SvgInvalid message -> failure input message
  where
    loadThenWrite load emit =
      try @IOException load >>= \case
        Left problem -> fileFailure input problem
        Right (Left f) -> report fmt (BuildResult (pfDiagnostics f) (pfSources f) [])
        Right (Right output) -> emit output
    success = report fmt (BuildResult [] Map.empty [])
    writeAt path writeAction =
      try @IOException writeAction >>= \case
        Left problem -> fileFailure path problem
        Right () -> success
    writeOne output svg =
      writeAt (fromMaybe input output) $
        maybe (BS.hPut stdout) writeSvg output (TE.encodeUtf8 svg)
    writeAll directory outputs = do
      forM_ outputs $ \(_, svg) -> evaluate (T.length svg)
      try @IOException (createDirectoryIfMissing True directory) >>= \case
        Left problem -> fileFailure directory problem
        Right () -> files outputs
      where
        files [] = success
        files ((name, svg) : rest) =
          let path = directory </> name
           in try @IOException (writeSvg path (TE.encodeUtf8 svg)) >>= \case
                Left problem -> fileFailure path problem
                Right () -> files rest
    fileFailure path = failure path . T.pack . show
    failure path message =
      let fid = FileId 0
          infos = Map.singleton fid (SourceInfo path (mkLineIndex ""))
       in report fmt (BuildResult [diagnostic "G08122" Error (mkSpan fid 0 0) message] infos [])

writeSvg :: FilePath -> BS.ByteString -> IO ()
writeSvg output bytes =
  bracketOnError
    (openBinaryTempFile (takeDirectory output) ".golem-svg")
    (\(temp, handle) -> hClose handle `finally` removeFile temp)
    (\(temp, handle) -> BS.hPut handle bytes >> hClose handle >> renameFile temp output)

emetCompileRun :: FilePath -> FilePath -> IO ExitCode
emetCompileRun entryFile outputFile = do
  srcResult <- readUtf8File entryFile
  case srcResult of
    Left problem -> do
      TIO.hPutStrLn stderr (T.pack entryFile <> ": " <> problem)
      pure (ExitFailure 1)
    Right entrySrc -> do
      let entryDir = takeDirectory entryFile
          entryRel = takeFileName entryFile
      dirFiles <- collectEmetFiles entryDir entryDir
      let closureSources = Map.insert entryRel entrySrc dirFiles
      compileEmetToWasm entryRel closureSources >>= \case
        Left diags -> do
          forM_ diags $ \d ->
            TIO.hPutStrLn stderr $
              edFile d
                <> ":"
                <> T.pack (show (edLine d))
                <> ":"
                <> T.pack (show (edColumn d))
                <> ": "
                <> edCode d
                <> ": "
                <> edMessage d
          pure (ExitFailure 1)
        Right (_, wasmBytes) ->
          loadPlugin wasmBytes >>= \case
            Left pluginErr -> do
              TIO.hPutStrLn stderr ("golem emet compile: Wasm プラグインの検証に失敗しました: " <> describePluginError pluginErr)
              pure (ExitFailure 1)
            Right _ -> do
              writeResult <- try @IOException $ do
                let outDir = takeDirectory outputFile
                createDirectoryIfMissing True outDir
                bracketOnError
                  (openBinaryTempFile outDir ".golem-emet-wasm")
                  (\(temp, handle) -> hClose handle `finally` removeFile temp)
                  (\(temp, handle) -> BS.hPut handle wasmBytes >> hClose handle >> renameFile temp outputFile)
              case writeResult of
                Left problem -> do
                  TIO.hPutStrLn stderr (T.pack outputFile <> ": " <> T.pack (show problem))
                  pure (ExitFailure 1)
                Right () -> pure ExitSuccess
  where
    collectEmetFiles :: FilePath -> FilePath -> IO (Map.Map FilePath T.Text)
    collectEmetFiles baseDir dir = do
      exists <- doesDirectoryExist dir
      if not exists
        then pure Map.empty
        else do
          entries <- listDirectory dir
          foldl' (step baseDir dir) (pure Map.empty) entries

    step :: FilePath -> FilePath -> IO (Map.Map FilePath T.Text) -> FilePath -> IO (Map.Map FilePath T.Text)
    step baseDir dir accIO name = do
      acc <- accIO
      let p = dir </> name
      isDir <- doesDirectoryExist p
      if isDir
        then
          if name == ".git" || name == "dist-newstyle" || name == "build"
            then pure acc
            else Map.union acc <$> collectEmetFiles baseDir p
        else
          if takeExtension name == ".emet"
            then do
              res <- readUtf8File p
              case res of
                Left _ -> pure acc
                Right txt ->
                  let relPosix = map (\c -> if c == '\\' then '/' else c) (makeRelative baseDir p)
                   in pure (Map.insert relPosix txt acc)
            else pure acc

    readUtf8File :: FilePath -> IO (Either T.Text T.Text)
    readUtf8File path =
      try @IOException (BS.readFile path) >>= \case
        Left problem -> pure (Left (T.pack (show problem)))
        Right bytes ->
          pure $ case TE.decodeUtf8' bytes of
            Left utfErr -> Left (T.pack (show utfErr))
            Right txt -> Right txt

-- | Pass the LSP only the face metadata it needs for completion.
readFontMetadata :: FontMetadataReader
readFontMetadata bytes = do
  loaded <- loadFont bytes
  pure $ case loaded of
    Left _ -> Nothing
    Right font ->
      Just (FontMetadata (fontInstanceNames font) [(axisTag axis, axisDefault axis) | axis <- fontAxes font])

{- | golem explain (golem-cli ADR 0005, 0009): the sections of the codes in
the order given, each once (by 'dedupKey', docs/adr/0164), a blank
line between them, and then one line on stderr for each bad code, which
makes the exit code 2; or every code with its title.
-}
explain :: [T.Text] -> IO ExitCode
explain = \case
  [] -> do
    forM_ (Map.elems catalog) $ \e ->
      TIO.putStrLn (exCode e <> "  " <> exTitle e <> (if exStatus e == Retired then "（廃止）" else ""))
    pure ExitSuccess
  args -> do
    -- emet/<code> is forwarded to tett23/emet (root ADR 0752); other /-codes
    -- follow pluginCode (docs/adr/0108, 0151, 0164).
    results <- traverse resolveArg (nubOrdOn dedupKey args)
    let (bad, bodies) = partitionEithers results
    unless (null bodies) (TIO.putStrLn (T.intercalate "\n\n" bodies))
    hFlush stdout
    mapM_ (TIO.hPutStrLn stderr) bad
    pure (if null bad then ExitSuccess else ExitFailure 2)
  where
    resolveArg a = case emetCode a of
      Just code
        | T.null code -> pure (Left ("Emet の診断のコードの形が不正です: " <> a))
        | otherwise ->
            explainEmetCode code >>= \case
              Right ee -> pure (Right ("## emet/" <> eeCode ee <> "\n\n" <> T.dropWhileEnd (== '\n') (eeText ee)))
              Left (ExplainUnknownCode _) -> pure (Left ("未知の Emet 診断のコードです: " <> a))
              Left (ExplainInvalidCode _) -> pure (Left ("Emet の診断のコードの形が不正です: " <> a))
              Left (ExplainFailed msg) -> pure (Left msg)
      Nothing -> pure (fromMaybe (maybe "" exBody . (`Map.lookup` catalog) <$> checkCode a) (pluginCode a))

{- | The diagnostics in the human format, followed by one line on golem
explain when a code of them is documented (golem-cli ADR 0005).
-}
putHuman :: Map.Map FileId SourceInfo -> [Diagnostic] -> IO ()
putHuman sources ds = do
  TIO.hPutStr stderr (renderHuman sources ds)
  let hint = explainHint ds
  unless (T.null hint) (TIO.hPutStrLn stderr hint)

report :: Format -> BuildResult -> IO ExitCode
report fmt r = do
  let ds = brDiagnostics r
  case fmt of
    Human -> do
      putHuman (brSources r) ds
      mapM_ (TIO.hPutStrLn stderr) (draftSummary (brWritten r) ds)
      pure (if hasErrors ds then ExitFailure 1 else ExitSuccess)
    Json -> let (code, text) = jsonResult r in TIO.hPutStr stderr text >> pure code

-- | --publication FILE of golem build and golem preflight (root ADR 0664).
publicationOpt :: Parser (Maybe FilePath)
publicationOpt = optional (strOption (long "publication" <> metavar "FILE" <> help "出版プロファイルを指定し、固定した入力を照合する"))

-- | --publication FILE of golem check and golem lint, which do not read the fixed inputs (root ADR 0848).
checkPublicationOpt :: Parser (Maybe FilePath)
checkPublicationOpt = optional (strOption (long "publication" <> metavar "FILE" <> help "出版プロファイルを指定し、選んだマニフェストと体裁で検査する"))

{- | The inputs of a publication file, or the project's own without one
(root ADR 0664), its files read through @files@. A publication that does
not resolve, or whose inputs differ from the fixed ones, is reported and
nothing is built; @refused@ adds to that report.
-}
withPublication :: Format -> LockUse -> Files -> Maybe FilePath -> (PublicationFailure -> BuildResult -> IO BuildResult) -> (PublicationInputs -> IO ExitCode) -> IO ExitCode
withPublication fmt lockUse files publication refused k = case publication of
  Nothing -> k ownInputs
  Just file ->
    loadPublication lockUse files "." file >>= \case
      Left failed -> report fmt =<< refused failed (BuildResult (failureDiagnostics failed) (failureSources failed) [])
      Right inputs -> k inputs

-- | The options of a build of a publication.
ofPublication :: PublicationInputs -> BuildOptions -> BuildOptions
ofPublication inputs options = options {optFiles = publicationFiles inputs (optFiles options), optEdition = publicationEdition inputs, optPublication = publicationSource inputs}

-- | A result with its places in the files that the publication chose (root ADR 0848).
atChosen :: PublicationInputs -> BuildResult -> BuildResult
atChosen inputs r =
  let (sources, ds) = publicationSites inputs (brSources r, brDiagnostics r)
   in r {brSources = sources, brDiagnostics = ds}

refuseOptions :: T.Text -> IO ExitCode
refuseOptions why = TIO.hPutStrLn stderr why >> pure (ExitFailure 2)

{- | golem preflight (golem-cli ADR 0006): the diagnostics, and in the human
format a summary as the last line when the PDF was made.
-}
preflightRun :: Maybe FilePath -> PublicationInputs -> Maybe PdfOutputName -> CropMarks -> Format -> Set ForceCode -> IO ExitCode
preflightRun rules inputs target marks fmt forced = do
  checked <- preflight (defaultPreflightOptions ".") {poRules = rules, poTarget = target, poMarks = marks, poFiles = publicationFiles inputs, poForcePrint = forced, poEdition = publicationEdition inputs}
  let (sources, found) = publicationSites inputs (prSources checked, prDiagnostics checked)
      r = checked {prSources = sources, prDiagnostics = found}
  let targetLabel = ("対象: pdf:" <>) . pdfOutputNameText <$> target
      formatSummary = case target of
        Nothing -> "PDF/X-4 の適合の判定ではないので、入稿の前に商用のプリフライトでも確かめます。"
        Just _ -> maybe "" (\output -> "出力形式: " <> output <> "。") (prOutputFormat r)
      ds = prDiagnostics r
      count sev = length (filter ((== sev) . diagSeverity) ds)
      skips = prSkipped r
      summaryFacts =
        [("error-count", FactInt (toInteger (count Error)))]
          <> [("skipped-checks", FactTexts (map fst skips)), ("skipped-reasons", FactTexts (map snd skips))]
  case fmt of
    Json -> do
      let withSummary = case (prPdf r, ds) of
            (Nothing, firstDiag : rest) -> firstDiag {diagFacts = diagFacts firstDiag <> summaryFacts} : rest
            _ -> ds
      TIO.hPutStr stderr (renderJson (prSources r) withSummary)
    Human -> do
      putHuman (prSources r) ds
      when (isNothing (prPdf r)) $ do
        TIO.hPutStrLn stderr ("プリフライト" <> maybe "" (\label -> "（" <> label <> "）") targetLabel <> ": エラー " <> T.pack (show (count Error)))
        forM_ skips $ \(name, reason) -> TIO.hPutStrLn stderr ("未検査: " <> name <> "（" <> reason <> "）")
      forM_ (prPdf r) $ \pdf ->
        TIO.hPutStrLn stderr $
          "プリフライト（"
            <> maybe "" (<> "、") targetLabel
            <> "設定: "
            <> prRulesLabel r
            <> "、基にした設定: "
            <> prBasedOn r
            <> "）: エラー "
            <> T.pack (show (count Error))
            <> "、警告 "
            <> T.pack (show (count Warning))
            <> "。"
            <> formatSummary
            <> "検査した PDF の SHA-256: "
            <> T.pack (concatMap (printf "%02x") (BS.unpack (sha256 pdf)))
  pure (if hasErrors ds then ExitFailure 1 else ExitSuccess)

{- | golem inspect (golem-cli ADR 0001, ADR 0007): the CST, the AST or
the semantic IR of one file on stdout, and the diagnostics in the human
format on stderr; 1 when there is an error among them.
-}
inspect :: FilePath -> InspectAs -> IO ExitCode
inspect path mode =
  readArgument path >>= \case
    Nothing -> missingArgument path
    Just bytes -> case mode of
      AsCst -> syntaxTree bytes
      AsAst -> syntaxTree bytes
      AsIr -> semantic bytes
      AsCbor -> semantic bytes
  where
    fileInfo bytes = Map.singleton (FileId 0) (readInfo path bytes)
    manuscriptInfo fid cst bytes = SourceInfo path (mkLineIndex (concealedSource fid cst (TE.decodeUtf8Lenient bytes)))
    syntaxTree bytes = case parseFile (FileId 0) bytes of
      Left ds -> putHuman (fileInfo bytes) ds >> pure (ExitFailure 1)
      Right (cst, ds) -> do
        case mode of
          AsCst -> TIO.putStr (pretty cst)
          _ -> let (ast, _, _) = parseAst (FileId 0) (TE.decodeUtf8Lenient bytes) in TIO.putStrLn (showTree (FileId 0) (show ast))
        finishWith (Map.singleton (FileId 0) (manuscriptInfo (FileId 0) cst bytes)) ds
    semantic bytes = do
      hasManifest <- doesFileExist "manifest.toml"
      if hasManifest then inProject bytes else outsideProject bytes
    -- the file alone, with the built-in styles (no manifest.toml)
    outsideProject bytes = case parseFile (FileId 0) bytes of
      Left ds -> putHuman (fileInfo bytes) ds >> pure (ExitFailure 1)
      Right (cst, ds) -> do
        let infos = Map.singleton (FileId 0) (manuscriptInfo (FileId 0) cst bytes)
        if hasErrors ds
          then finishWith infos ds
          else do
            let res = evaluateLoose path (TE.decodeUtf8Lenient bytes)
            showDocument (FileId 0) (erDocument res)
            finishWith infos (erDiagnostics res)
    inProject bytes =
      evaluateProject Dev "." >>= \case
        Left f -> putHuman (pfSources f) (pfDiagnostics f) >> pure (ExitFailure 1)
        Right e -> do
          rel <- relativePath path
          let project = evProject e
              sources = Map.insert (evStyleFile e) (SourceInfo "style.toml" (mkLineIndex (evStyleText e))) (withEvaluatedSources e (sourceInfos project))
              manifest = projectManifest project
              -- the same finishing as golem build, check and lint, without --verbose (docs/adr 0104)
              finish = finishDiagnostics Dev (Just (manifestSilencedNotices manifest)) (manifestSilencedInfo manifest) False
          case [(fid, sf) | (fid, sf) <- Map.toList (projectSources project), sfPath sf == rel] of
            -- a file of the project: its document of the evaluation, and every diagnostic of it
            (fid, _) : _ -> do
              mapM_ (showDocument fid . erDocument) (Map.lookup fid (evResults e))
              finishWith sources (finish (evDiagnostics e))
            -- another file: S0 in the context of the project, with a FileId of its own
            [] -> do
              let FileId top = maximum (nextFile (evStyleFile e) : Map.keys sources)
                  fid = FileId (top + 1)
                  projectStage = [d | d <- evDiagnostics e, spanFile (diagSpan d) `elem` [projectManifestFile project, evStyleFile e, nextFile (evStyleFile e)]]
                  sources' = Map.insert fid (readInfo path bytes) sources
              -- read as the sources of the project are (root ADR 0785)
              case parseFileWith (projectSyntax project) fid bytes of
                Left ds -> finishWith sources' (finish (projectStage <> ds))
                Right (cst, synDiags)
                  | let safeSources = Map.insert fid (manuscriptInfo fid cst bytes) sources,
                    hasErrors synDiags ->
                      finishWith safeSources (finish (projectStage <> synDiags))
                  | otherwise -> do
                      let text = TE.decodeUtf8Lenient bytes
                          (ast, _, _) = parseAstWith (projectSyntax project) fid text
                          res = evReevaluate e fid (SourceFile rel text cst ast [] synDiags)
                      showDocument fid (erDocument res)
                      finishWith (Map.insert fid (manuscriptInfo fid cst bytes) sources) (finish (projectStage <> synDiags <> erDiagnostics res))
    nextFile (FileId n) = FileId (n + 1)
    showDocument fid doc = case mode of
      AsCbor -> BS.putStr (encodeDocument doc)
      _ -> TIO.putStrLn (showTree fid (show doc))
    -- golem inspect has no --verbose: it never shows an info (docs/adr 0104)
    finishWith sources ds = do
      putHuman sources (dropInfo ds)
      pure (if hasErrors ds then ExitFailure 1 else ExitSuccess)

{- | golem build --galley, --show-redlines and --galley-redlines FILE (root
ADR 0662): each only with the one before it, and the galley alone.
-}
galleyOpts :: Parser (Bool, Bool, Maybe FilePath)
galleyOpts =
  (,,)
    <$> switch (long "galley" <> help "[galley] を反映したゲラの PDF と対応表を build/galley に書く")
    <*> switch (long "show-redlines" <> help "ゲラの欄外に未解決の赤字を載せる")
    <*> optional (strOption (long "galley-redlines" <> metavar "FILE" <> help "指定した JSON の赤字だけをゲラに載せる"))

-- | Why the options of the galley are refused (root ADR 0662), exit code 2.
galleyRefusal :: [Target] -> Bool -> Bool -> (Bool, Bool, Maybe FilePath) -> Maybe T.Text
galleyRefusal tgs sourceMap snapshot (galley, shown, file)
  | shown && not galley = Just "--show-redlines は --galley と使います"
  | isJust file && not (galley && shown) = Just "--galley-redlines は --galley と --show-redlines と使います"
  | galley && not (null tgs) = Just "--galley は --target と使えません"
  | galley && sourceMap = Just "--galley は対応表を必ず書くので --source-map と使えません"
  | galley && snapshot = Just "--galley は --snapshot-stdin と使えません"
  | otherwise = Nothing

{- | golem build --snapshot-stdin (root ADR 0674): a trial build of the PDF
in dev that reads the unsaved files of standard input before the disk
(root ADR 0675), each diagnostic with the revision of the input as its
fact revision. With prod, or with targets other than --target pdf alone,
it is refused: 2; a snapshot that cannot be read is 1.
-}

-- | The path of @--timings FILE@ and whether @--timings-detail@ goes with it, checked before the build starts (root ADR 0801).
validateTimings :: ([FilePath], [()]) -> IO (Either T.Text (Maybe (FilePath, TimingsDetail)))
validateTimings (paths, details) = case (paths, details) of
  (_, _ : _ : _) -> pure (Left "--timings-detail は一度だけ指定できます")
  ([], [_]) -> pure (Left "--timings-detail は --timings FILE と使います")
  (_, detail) -> fmap (fmap (,if null detail then PhasesOnly else WithStages)) <$> validateTimingsPath paths

-- | Validate the path of @--timings FILE@ before the build starts (root ADR 0683).
validateTimingsPath :: [FilePath] -> IO (Either T.Text (Maybe FilePath))
validateTimingsPath = \case
  [] -> pure (Right Nothing)
  _ : _ : _ -> pure (Left "--timings は一度だけ指定できます")
  [""] -> pure (Left "--timings には空でないファイルパスを指定してください")
  ["-"] -> pure (Left "--timings には - を指定できません")
  [raw] -> do
    absPath <- makeAbsolute raw
    let parentDir = takeDirectory absPath
    parentExists <- doesDirectoryExist parentDir
    if not parentExists
      then pure (Left "計測ファイルの親ディレクトリが存在しません")
      else do
        projRoot <- canonicalizePath "."
        realParent <- canonicalizePath parentDir
        if splitDirectories projRoot `isPrefixOf` splitDirectories realParent
          then pure (Left "計測ファイルはプロジェクトの外に指定してください")
          else do
            exists <- doesPathExist absPath
            isLink <- fromRight False <$> (try (pathIsSymbolicLink absPath) :: IO (Either SomeException Bool))
            if exists || isLink
              then pure (Left "計測ファイルの出力先に既存のファイルまたはリンクがあります")
              else pure (Right (Just absPath))

-- | Run a build action with optional timings profiling and publish the report exclusively (root ADR 0683).
withTimings :: Profile -> Maybe (FilePath, TimingsDetail) -> (Maybe TimingsObserver -> IO ExitCode) -> IO ExitCode
withTimings _ Nothing k = k Nothing
withTimings profile (Just (outPath, detail)) k = do
  session <- startTimingsSession detail (realTimingsClock runnableTimeNs)
  exitCode <- k (Just (observerOfSession session))
  let resultTag = if exitCode == ExitSuccess then ResultOk else ResultError
      profileName = case profile of Dev -> "dev"; Prod -> "prod"
  reportResult <- finishTimingsSession session golemVersion profileName resultTag
  case reportResult of
    Left why -> do
      TIO.hPutStrLn stderr ("golem build: " <> why)
      pure (if exitCode == ExitSuccess then ExitFailure 1 else exitCode)
    Right rep -> do
      written <- try (writeNew outPath (BL.toStrict (encodeTimingsReport rep))) :: IO (Either SomeException ())
      case written of
        Right () -> pure exitCode
        Left err -> do
          TIO.hPutStrLn stderr ("golem build: 計測ファイルを書けません: " <> T.pack (takeWhile (/= '\n') (show err)))
          pure (if exitCode == ExitSuccess then ExitFailure 1 else exitCode)

{- | golem build --snapshot-stdin (root ADR 0674): the PDF in dev from the
unsaved files; with --no-output its diagnostics alone (root ADR 0776). A
book that asks for the check by ktav gets no PDF of a trial, which nothing
checks.
-}
buildSnapshot :: Profile -> Maybe (FilePath, TimingsDetail) -> [Target] -> CropMarks -> Bool -> Bool -> Format -> Bool -> Bool -> Maybe FilePath -> IO ExitCode
buildSnapshot profile timings tgs marks quiet verbose fmt sourceMap noOutput publication
  | profile /= Dev = refuse 2 "--snapshot-stdin は --profile prod と使えません"
  | tgs /= [TargetPdf] = refuse 2 "--snapshot-stdin は --target pdf と使います"
  | otherwise =
      BS.getContents >>= \bytes -> case parseSnapshot bytes of
        Left why -> refuse 1 why
        Right snap -> withTimings profile timings $ \obs -> do
          let revision d = d {diagFacts = diagFacts d <> [("revision", FactInt (toInteger (snapRevision snap)))]}
              revised r = r {brDiagnostics = map revision (brDiagnostics r)}
              disk = buildOptions "." (WriteTargets tgs sourceMap) profile marks quiet verbose
              -- what it writes is not of the saved manuscripts, so it is not kept (root ADR 0800)
              base = disk {optFiles = snapshotFiles snap (optFiles disk), optTimings = obs, optKeptPdfs = TellKeptPdfs, optGolemCommit = golemCommit}
              unresolved failed r = case failureEdition failed of
                Just edition | not noOutput -> revised <$> tellOfKeptPdfs base {optEdition = edition} r
                _ -> pure (revised r)
          withPublication fmt WithoutLock (optFiles base) publication unresolved $ \inputs -> do
            let options = ofPublication inputs base
            -- the manifest of the disk or the unsaved one
            checked <- if noOutput then pure False else (||) <$> fontCheckConfigured (optFiles disk) (fromMaybe "manifest.toml" (edManifest =<< publicationEdition inputs)) <*> fontCheckConfigured (optFiles options) "manifest.toml"
            r <-
              if checked
                then uncheckedTrial (optFiles options) >>= tellOfKeptPdfs options
                else (if noOutput then buildWithoutOutput else build) options
            report fmt (revised (atChosen inputs r))
  where
    refuse code why = TIO.hPutStrLn stderr ("golem build: " <> why) >> pure (ExitFailure code)
    uncheckedTrial files = do
      let why = "フォントの使用を ktav で確かめる本では、試し組みの PDF を書けません。diagnostics だけを出すには --no-output を付けます"
      text <- either (\(_ :: IOException) -> "") TE.decodeUtf8Lenient <$> try (filesRead files "manifest.toml")
      pure (BuildResult [diagnostic "G08126" Error (mkSpan (FileId 0) 0 0) why] (Map.singleton (FileId 0) (SourceInfo "manifest.toml" (mkLineIndex text))) [])

{- | Why the options of a trial build are refused before standard input is
read (root ADR 0776), exit code 2. A trial checks no font, so it takes none
of the options that ask for a check.
-}
snapshotRefusal :: Bool -> Bool -> Bool -> Bool -> Maybe FilePath -> FontLicenseOptions -> Maybe T.Text
snapshotRefusal snapshot noOutput sourceMap approved stage ktav
  | noOutput && not snapshot = Just "--no-output は --snapshot-stdin と使います。保存した原稿を書き出さずに検査するには golem check を使います"
  | noOutput && sourceMap = Just "--no-output は対応表を書かないので --source-map と使えません"
  | snapshot && approved = withSnapshot "--font-approval"
  | snapshot && isJust stage = withSnapshot "--staging-dir"
  | snapshot && checkFonts ktav = withSnapshot "--check-font-licenses"
  | otherwise = Nothing
  where
    withSnapshot name = Just ("--snapshot-stdin は " <> name <> " と使えません")

{- | golem kinsoku (root ADR 0417): the kinsoku and the hanging punctuation
of the nearest project upwards from the path, resolved from its style.toml
alone, as one line of JSON on stdout. Without a project, the defaults and a
null project. An error of style.toml writes its diagnostics, at the absolute
path of style.toml, and nothing on stdout: 1. Schema 2 (root ADR 0675) adds
the named kinsoku sets, the choice of the book and of each paragraph style
and the additions and removals they resolve to; with --snapshot-stdin, the
unsaved files of standard input are read before the disk and the revision
is given back.
-}
kinsoku :: FilePath -> Int -> Bool -> IO ExitCode
kinsoku path schema useSnapshot
  | useSnapshot && schema /= 2 = refuse 2 "--snapshot-stdin は --schema 2 と使います"
  | otherwise = do
      snapshot <- if useSnapshot then Just . parseSnapshot <$> BS.getContents else pure Nothing
      case sequence snapshot of
        Left why -> refuse 1 why
        Right snap ->
          startDirectory path >>= findProjectRoot >>= \case
            Nothing -> json snap Nothing defaultStyle
            Just root -> do
              let file = root </> "style.toml"
                  fid = FileId 0
              bytes <- readSnapshotFile snap root file
              let sources = Map.singleton fid (maybe (SourceInfo file (mkLineIndex "")) (readInfo file) bytes)
                  -- style.toml passes the reading stage first, as in evaluateProject
                  text = first rfDiagnostics (traverse (readTomlFile fid file) bytes)
              case text >>= \t -> (t,) <$> loadStyle fid t of
                Left ds -> putHuman sources ds >> pure (ExitFailure 1)
                Right (t, resolved) -> do
                  putHuman sources (maybe [] (styleNotices fid) t)
                  json snap (Just root) resolved
  where
    -- a usage error is 2, a snapshot that cannot be read 1
    refuse code why = TIO.hPutStrLn stderr ("golem kinsoku: " <> why) >> pure (ExitFailure code)
    json snap root st = do
      let c = stComposition st
          field k v = jsonString k <> ":" <> v
          object fs = "{" <> T.intercalate "," [field k v | (k, v) <- fs] <> "}"
          list xs = "[" <> T.intercalate "," (map jsonString xs) <> "]"
          delta d = object [("start-add", list (ksStartAdd d)), ("start-remove", list (ksStartRemove d)), ("end-add", list (ksEndAdd d)), ("end-remove", list (ksEndRemove d))]
          choiceOf = \case
            InheritKinsoku -> object [("kind", "\"inherit\"")]
            ResetKinsoku -> object [("kind", "\"none\"")]
            NamedKinsoku n -> object [("kind", "\"named\""), ("name", jsonString n)]
          composition1 = [("kinsoku", if compKinsokuStrict c then "\"strict\"" else "\"loose\""), ("hangingPunctuation", if compHanging c then "true" else "false")]
          paragraph name = case paraStyle st (Just name) of
            Just p -> object [("choice", choiceOf (psKinsokuSet p)), ("effective", delta (resolveKinsokuSet st (psKinsokuSet p)))]
            Nothing -> object [("choice", choiceOf InheritKinsoku), ("effective", delta (resolveKinsokuSet st InheritKinsoku))]
          projectField = ("project", maybe "null" (jsonString . T.pack) root)
      TIO.putStr $
        ( if schema == 2
            then
              object
                [ ("schema", "2"),
                  ("revision", maybe "null" (T.pack . show . snapRevision) snap),
                  projectField,
                  ("composition", object (composition1 <> [("kinsokuSet", choiceOf (compKinsokuSet c)), ("effective", delta (resolveKinsokuSet st InheritKinsoku))])),
                  ("sets", object [(n, delta d) | (n, d) <- Map.toAscList (stKinsokuSets st)]),
                  ("paragraphs", object [(n, paragraph n) | n <- Map.keys (stParaStyles st)])
                ]
            else object [("schema", "1"), projectField, ("composition", object composition1)]
        )
          <> "\n"
      pure ExitSuccess

{- | Where golem kinsoku starts to look for the project (root ADR 0417): the
path made absolute, with @.@, @..@ and a trailing separator taken away
lexically, if it is a directory, or else the nearest directory that exists
above it. A path that is not there yet, such as a file not saved, is in its
project.
-}
startDirectory :: FilePath -> IO FilePath
startDirectory p = makeAbsolute p >>= climb . lexical
  where
    lexical a = joinPath (reverse (foldl step [] (splitDirectories a)))
    step acc = \case
      "." -> acc
      ".." -> case acc of
        [r] | all isPathSeparator r -> acc
        _ -> drop 1 acc
      s -> s : acc
    climb d = do
      isDir <- doesDirectoryExist d
      if isDir || takeDirectory d == d then pure d else climb (takeDirectory d)

{- | The bytes of a file named on the command line; Nothing when it is not
there or is not a regular file (golem-cli ADR 0007).
-}
readArgument :: FilePath -> IO (Maybe BS.ByteString)
readArgument path = do
  exists <- doesFileExist path
  if exists then Just <$> BS.readFile path else pure Nothing

-- | G03002 for a file named on the command line that is not there (golem-cli ADR 0007).
missingArgument :: FilePath -> IO ExitCode
missingArgument path = do
  putHuman (Map.singleton (FileId 0) (SourceInfo path (mkLineIndex ""))) [diagnostic "G03002" Error (mkSpan (FileId 0) 0 0) ("ファイルがありません: " <> T.pack path)]
  pure (ExitFailure 1)

-- | A path relative to the working directory, without @.@ and with @..@ resolved.
relativePath :: FilePath -> IO FilePath
relativePath p = do
  cwd <- getCurrentDirectory
  let resolve acc = \case
        "." -> acc
        ".." -> drop 1 acc
        s -> s : acc
      parts = reverse (foldl resolve [] (splitDirectories (cwd </> p)))
  pure (makeRelative cwd (joinPath parts))

-- | golem new (golem-cli ADR 0003).
newProject :: FilePath -> Language -> Bool -> Bool -> IO ExitCode
newProject dir lang noFonts screen = do
  uuid <- UUID.nextRandom
  fetch <- httpsFetcher
  let fonts = templateFonts lang
  r <- createProject dir (templateFilesFor screen lang (UUID.toText uuid)) (if noFonts then Nothing else Just (fetch, fonts))
  case r of
    Left (FetchFailed es) -> mapM_ (TIO.hPutStrLn stderr) es >> pure (ExitFailure 1)
    Left (Conflicts cs) -> putNewDiagnostics (map conflictDiagnostic cs) >> pure (ExitFailure 1)
    Right plan -> do
      -- after the project is written (docs/adr/0273)
      when (planKeepsGitignore plan) $
        putNewDiagnostics [(shown ".gitignore", "G03134", Notice, ".gitignore がすでにあるので書きませんでした。build/ を除外してください: ")]
      when noFonts $ do
        TIO.hPutStrLn stderr "フォントを取得しませんでした。次のファイルを置いてください。"
        forM_ fonts $ \f -> TIO.hPutStrLn stderr ("  " <> T.pack (dir </> fsPath f) <> " (" <> fsUrl f <> ")")
      pure ExitSuccess
  where
    -- the argument and the path of the template, as written on the command line
    shown p = normalise (dir </> p)
    conflictDiagnostic = \case
      NotADirectory -> (normalise dir, "G03133", Error, "ディレクトリではありません: ")
      ProjectExists p -> (shown p, "G03131", Error, "プロジェクトのファイルがすでにあります: ")
      PathTaken p -> (shown p, "G03132", Error, "雛形のファイルを書くパスに、すでにエントリがあります: ")

{- | The diagnostics of golem new (docs/adr/0273), each at the start of its
path, followed by the path in the message.
-}
putNewDiagnostics :: [(FilePath, T.Text, Severity, T.Text)] -> IO ()
putNewDiagnostics ds =
  putHuman
    (Map.fromList [(FileId i, SourceInfo p (mkLineIndex "")) | (i, (p, _, _, _)) <- numbered])
    [diagnostic code sev (mkSpan (FileId i) 0 0) (msg <> T.pack p) | (i, (p, code, sev, msg)) <- numbered]
  where
    numbered = zip [0 ..] ds

-- | How golem fmt formats a file: as a source, or as a table file (docs/adr/0186).
data FmtKind = FmtSource | FmtTable

{- | golem fmt (golem-fmt ADR 0001). When the plugins that declare the syntax
of the sources cannot be read, no file is changed (root ADR 0785).
-}
formatFiles :: Bool -> [FilePath] -> IO ExitCode
formatFiles check files =
  syntaxOfPaths files >>= \case
    Left f -> putHuman (pfSources f) (pfDiagnostics f) >> pure (ExitFailure 1)
    Right syntaxOf -> formatFilesWith syntaxOf check files

formatFilesWith :: (FilePath -> ParserOptions) -> Bool -> [FilePath] -> IO ExitCode
formatFilesWith syntaxOf check files0 = do
  files <-
    if null files0
      then
        projectSourcePaths (syntaxOf ".") >>= \case
          Left f -> putHuman (pfSources f) (pfDiagnostics f) >> pure Nothing
          Right (project, ps) -> do
            -- and the .emet the project uses (docs/adr/0162)
            emets <- loadProjectWith (syntaxOf ".") (diskFiles ".") Map.empty "." >>= either (const (pure [])) (functionPaths ".")
            -- and the table files the sources read by @table (docs/adr/0186)
            tables <- tablePaths project
            let others = ps <> emets
            pure (Just (map (,FmtSource) others <> [(t, FmtTable) | t <- tables, t `notElem` others]))
      else pure (Just [(f, kindOf f) | f <- files0])
  case files of
    Nothing -> pure (ExitFailure 1)
    Just fs -> do
      unless check $ cleanFinderInfo "." ("." : map (takeDirectory . fst) fs)
      results <- mapM (uncurry one) fs
      pure (if and results then ExitSuccess else ExitFailure 1)
  where
    -- a file given is a table file by its extension (docs/adr/0186)
    kindOf path
      | map toLower (takeExtension path) `elem` [".csv", ".tsv"] = FmtTable
      | otherwise = FmtSource
    -- a file that is not there is G03002, and the others are formatted (golem-cli ADR 0007)
    one path kind =
      readArgument path >>= \case
        Nothing -> missingArgument path >> pure False
        Just bytes -> case TE.decodeUtf8' bytes of
          Left _ -> TIO.hPutStrLn stderr (T.pack path <> ": UTF-8 として読めないため整形しません") >> pure False
          Right src -> case kind of
            FmtTable -> written path bytes (formatTable src)
            FmtSource -> formatOne path bytes src
    formatOne path bytes src
      -- a .emet, through golem-driver (docs/adr/0162)
      | ".emet" `isSuffixOf` path =
          formatFunctionFileIO path src >>= \case
            Left ds -> do
              putHuman (Map.singleton (FileId 0) (SourceInfo path (mkLineIndex src))) ds
              pure False
            Right out -> written path bytes out
      | otherwise = case Fmt.format (syntaxOf path) src of
          Unformattable ds -> do
            let fid = FileId 0
                (_, cst, _) = parseAstWith (syntaxOf path) fid src
            putHuman (Map.singleton fid (SourceInfo path (mkLineIndex (concealedSource fid cst src)))) ds
            pure False
          Formatted out -> written path bytes out
    written path bytes out
      | TE.encodeUtf8 out == bytes = pure True
      | check = putStrLn path >> pure False
      | otherwise = BS.writeFile path (TE.encodeUtf8 out) >> pure True

{- | The table files the sources read by @table, as the build collects them
('assetRefs'), without reading them (docs/adr/0186): those whose path is
written as an expression are not known, and a missing one and one outside
the root are left to the build, which reports them.
-}
tablePaths :: Project -> IO [FilePath]
tablePaths project = do
  let paths = nubOrd [p | sf <- Map.elems (projectSources project), (p, UseTable) <- assetRefs (sfAst sf)]
  resolved <- mapM (resolveInRoot ".") paths
  pure (nubOrd (rights resolved))

{- | The sources of the project for golem fmt without arguments. Recoverable
CR and missing quotes are fixed only in the loading overlay. The original
source is still passed to the formatter and is never written after an error.
-}
projectSourcePaths :: ParserOptions -> IO (Either ProjectFailure (Project, [FilePath]))
projectSourcePaths opts = go Map.empty
  where
    go overlay =
      loadProjectWith opts (diskFiles ".") overlay "." >>= \case
        Right p -> pure (Right (p, map sfPath (Map.elems (projectSources p))))
        Left f -> case recoverSources f of
          Just grouped -> do
            fixed <-
              traverse
                ( \(path, ds) -> do
                    original <- maybe (TE.decodeUtf8Lenient <$> BS.readFile path) pure (Map.lookup path overlay)
                    let next = if any ((== DiagnosticCode "G01003") . diagCode) ds then preprocess original else quoteOverlay original ds
                    pure (path, next)
                )
                grouped
            let overlay' = Map.union (Map.fromList fixed) overlay
            if overlay' /= overlay then go overlay' else pure (Left f)
          _ -> pure (Left f)
    -- Only these syntax errors permit discovering the remaining source paths.
    recoverSources f =
      let errs = filter ((== Error) . diagSeverity) (pfDiagnostics f)
          pathOf d = siPath <$> Map.lookup (spanFile (diagSpan d)) (pfSources f)
       in if not (null errs) && all ((`elem` [DiagnosticCode "G01003", DiagnosticCode "G01102"]) . diagCode) errs
            then traverse (\d -> (,d) <$> pathOf d) errs >>= \pairs -> if any ((== "manifest.toml") . fst) pairs then Nothing else Just (Map.toList (Map.fromListWith (<>) [(p, [d]) | (p, d) <- pairs]))
            else Nothing
    quoteOverlay original ds =
      let edits = sortOn (Down . spanStart . fst) (concatMap (concatMap fixEdits . diagFixes) ds)
          replace bytes (sp, replacement) = BS.take (spanStart sp) bytes <> TE.encodeUtf8 replacement <> BS.drop (spanEnd sp) bytes
       in TE.decodeUtf8Lenient (foldl' replace (TE.encodeUtf8 original) edits)

-- | golem plugin lock (golem-plugin ADR 0002).
pluginLock :: IO ExitCode
pluginLock = do
  bytes <- BS.readFile "manifest.toml"
  case parseManifest (FileId 0) (TE.decodeUtf8Lenient bytes) of
    Left ds -> putHuman Map.empty ds >> pure (ExitFailure 1)
    Right m -> do
      fetcher <- httpsFetcher
      cache <- defaultCacheDir
      -- a plugin of the project's path is not fetched nor locked (docs/adr/0109)
      r <- lockPlugins fetcher cache (Map.mapMaybe (\d -> case pdSource d of PluginUrl u -> Just u; PluginPath _ -> Nothing) (manifestPlugins m))
      case r of
        Left es -> mapM_ (TIO.hPutStrLn stderr) es >> pure (ExitFailure 1)
        Right lock -> BS.writeFile "plugins.lock" (TE.encodeUtf8 (renderLock lock)) >> pure ExitSuccess

-- | golem plugin fetch (golem-plugin ADR 0002).
pluginFetch :: IO ExitCode
pluginFetch = do
  exists <- doesFileExist "plugins.lock"
  text <- if exists then TE.decodeUtf8Lenient <$> BS.readFile "plugins.lock" else pure ""
  -- G06011 points into plugins.lock (golem-plugin ADR 0003)
  case parseLock (FileId 0) text of
    Left ds -> putHuman (Map.singleton (FileId 0) (SourceInfo "plugins.lock" (mkLineIndex text))) ds >> pure (ExitFailure 1)
    Right lock -> do
      fetcher <- httpsFetcher
      cache <- defaultCacheDir
      r <- fetchPlugins fetcher cache lock
      case r of
        Left es -> mapM_ (TIO.hPutStrLn stderr) es >> pure (ExitFailure 1)
        Right () -> pure ExitSuccess
