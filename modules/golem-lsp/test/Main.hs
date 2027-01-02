{-# LANGUAGE GADTs #-}

module Main (main) where

import AliasLspSpec (aliasLspTests)
import BookPdfSpec (bookPdfTests)
import ConflictSpec (conflictTests)
import Control.Concurrent (forkIO)
import Control.Monad (forM_, void)
import Data.Aeson qualified as J
import Data.Bifunctor (first)
import Data.ByteString qualified as BS
import Data.ByteString.Lazy qualified as BL
import Data.List (sortOn)
import Data.Map.Strict qualified as Map
import Data.Maybe (fromMaybe, isJust)
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Data.Text.IO qualified as TIO
import EditingSpec (editingTests)
import FileMoveSpec (fileMoveTests)
import FileRenameSpec (fileRenameTests)
import FunctionsLspSpec (functionsLspTests)
import Golem.Eval.File.Context (builtinInlineCommands)
import Golem.Evaluate (Evaluated (..), evaluateProject)
import Golem.Evaluate.Explain (codeDescriptionUrl)
import Golem.Lsp.Features
import Golem.Lsp.FileMove (MoveVersion (..))
import Golem.Lsp.Server (lspSeverity, rewriteInitializeResponse, runGolemLspWithHandles, toDiagnostic)
import Golem.Lsp.Workspace
import Golem.Parser (parseAst)
import Golem.Parser.CST (Positioned (..), SyntaxKind (..), withPositions)
import Golem.Plugin.Lock (defaultCacheDir, lockPlugins, renderLock)
import Golem.Project (Project (..), ProjectFailure (..), SourceFile (..))
import Golem.Syntax
import Golem.TestSupport.Env (withEnv)
import Golem.TestSupport.Gen (genText)
import Golem.TestSupport.Manifest (TestManifest (..), manifestToml, testManifest)
import Golem.TestSupport.Skipped (defaultMainReportingSkips)
import Golem.TestSupport.Wat (needsWat2wasm, watToWasm)
import Hedgehog hiding (assert)
import Hedgehog qualified as H
import Hedgehog.Gen qualified as Gen
import Hedgehog.Range qualified as Range
import InlayHintSpec (inlayHintTests)
import Language.LSP.Protocol.Message qualified as M
import Language.LSP.Protocol.Types qualified as L
import Language.LSP.Test qualified as LT
import MovedReferencesSpec (movedReferencesTests)
import MultiRootSpec (multiRootTests)
import PositionEnumSpec (positionEnumTests)
import PublicationSpec (publicationTests)
import PublishSpec (publishTests)
import ScheduleSpec (scheduleTests)
import SemanticTokensSpec (semanticTokensTests)
import SetRenameSpec (setRenameTests)
import SheetFirstSpec (sheetFirstTests)
import SheetPdfSpec (sheetPdfTests)
import StaleS1Spec (staleS1Tests)
import StandaloneEmetSpec (standaloneEmetTests)
import Support (codesOf, noTypesetters, renameAt)
import System.Directory (canonicalizePath, copyFile, createDirectoryIfMissing, doesDirectoryExist, listDirectory, makeAbsolute, removeFile)
import System.Environment (lookupEnv)
import System.FilePath (takeDirectory, (</>))
import System.IO (hClose)
import System.IO.Temp (withSystemTempDirectory)
import System.Process (createPipe)
import TableWatchSpec (tableWatchTests)
import Test.Tasty
import Test.Tasty.Golden (goldenVsString)
import Test.Tasty.HUnit
import Test.Tasty.Hedgehog
import TomlSpec (tomlTests)

root :: FilePath
root = "test/fixtures/proj"

{- | A project of a.gm with a style.toml, the workspace opened on it
(root ADR 0438).
-}
withFrameProject :: Text -> Text -> (Workspace -> IO a) -> IO a
withFrameProject style source act = withSystemTempDirectory "golem-lsp-frames" $ \tmp0 -> do
  tmp <- canonicalizePath tmp0
  TIO.writeFile (tmp </> "manifest.toml") (manifestToml testManifest {tmChapters = ["a.gm"]})
  TIO.writeFile (tmp </> "style.toml") style
  TIO.writeFile (tmp </> "a.gm") source
  openWorkspace tmp >>= act

-- | A style with two text frames (root ADR 0438).
frameStyle :: Text
frameStyle = "[color.swatches]\naccent = { cmyk = [0, 80, 100, 0] }\n\n[paragraph-styles.quote]\nspace-between = 1\n\n[frames.quote]\nx = \"10mm\"\ny = \"10mm\"\nwidth = \"60mm\"\nheight = \"20mm\"\n\n[frames.note]\npath = \"M 0 0 L 60 0 L 60 20 Z\"\n"

main :: IO ()
main = do
  cacheHome <- lookupEnv "XDG_CACHE_HOME"
  defaultMainReportingSkips (const (dependentTestGroup "golem-lsp" AllFinish [tests, cacheHomeTests cacheHome]))

{- | The tests that set XDG_CACHE_HOME, one at a time after the others, and
last a check that it is as it was when the suite started (docs/adr ADR
0072). The environment is one for the process, and tasty runs the other
tests at once.
-}
cacheHomeTests :: Maybe String -> TestTree
cacheHomeTests start =
  dependentTestGroup
    "XDG_CACHE_HOME (docs/adr ADR 0072)"
    AllFinish
    [ -- docs/adr ADR 0031
      needsWat2wasm $
        testCase "completion: the commands of the plugins after the built-in ones, with a syntax error too" $
          withIdentityPlugin $ \tmp -> do
            ws0 <- openWorkspace tmp
            ws <- updateFile ws0 "b.gm" "本文。\n\n["
            let names = map cmpLabel (completions ws "b.gm" (BS.length (TE.encodeUtf8 "本文。\n\n[")))
            names @?= builtinInlineCommands <> ["broken"]
            ws' <- updateFile ws0 "b.gm" "本文。\n\n[b"
            assertBool "broken" ("broken" `elem` map cmpLabel (completions ws' "b.gm" (BS.length (TE.encodeUtf8 "本文。\n\n[b")))),
      testCase "XDG_CACHE_HOME is as it was when the suite started" $
        lookupEnv "XDG_CACHE_HOME" >>= (@?= start)
    ]

-- | Byte offset of the k-th byte inside the first occurrence of needle.
offsetIn :: Text -> Text -> Int -> Int
offsetIn src needle k = BS.length (TE.encodeUtf8 (fst (T.breakOn needle src))) + k

{- | The columns of a line that fall between two characters, from 0 to the
width of the line, in UTF-8 bytes or UTF-16 code units.
-}
characterBoundaries :: Encoding -> Text -> [Int]
characterBoundaries enc = scanl (+) 0 . map units . T.unpack
  where
    units ch = case enc of
      Utf8 -> BS.length (TE.encodeUtf8 (T.singleton ch))
      Utf16 -> if fromEnum ch > 0xFFFF then 2 else 1

textOf :: Workspace -> FilePath -> Text
textOf ws p = maybe "" srcText (sourceOf ws p)

at :: Workspace -> FilePath -> Text -> Int -> Int
at ws p = offsetIn (textOf ws p)

slice :: Workspace -> Location -> Text
slice ws (Location p s e) = TE.decodeUtf8 (BS.take (e - s) (BS.drop s (TE.encodeUtf8 (textOf ws p))))

tests :: TestTree
tests =
  testGroup
    "golem-lsp (ADR 0001)"
    [ fileRenameTests,
      fileMoveTests,
      movedReferencesTests,
      multiRootTests,
      publicationTests,
      positionEnumTests,
      testCase "no codeDescription for a code outside docs/diagnostics/ (golem-cli ADR 0005)" $
        codeDescriptionUrl (DiagnosticCode "X001") @?= Nothing,
      testCase "definition: label across files, import path, namespaced variable" $ do
        ws <- openWorkspace root
        map (slice ws) (definition ws "a.gm" (at ws "a.gm" "second]" 1)) @?= ["second"]
        map locPath (definition ws "a.gm" (at ws "a.gm" "second]" 1)) @?= ["b.gm"]
        map locPath (definition ws "a.gm" (at ws "a.gm" "common/values.gm" 3)) @?= ["common/values.gm"]
        map (\l -> (locPath l, slice ws l)) (definition ws "a.gm" (at ws "a.gm" "values.version" 8)) @?= [("common/values.gm", "version")],
      testCase "references of a label cross files" $ do
        ws <- openWorkspace root
        let refs = references ws "b.gm" (at ws "b.gm" "intro]" 0)
        map locPath refs @?= ["a.gm", "b.gm", "b.gm"]
        map (slice ws) refs @?= ["intro", "intro", "intro"],
      testCase "rename rewrites every reference and refuses an existing name" $ do
        ws <- openWorkspace root
        case renameAt ws Nothing Nothing "a.gm" (at ws "a.gm" "intro" 0) "opening" of
          Right edits -> map (\(l, t) -> (locPath l, slice ws l, t)) edits @?= [("a.gm", "intro", "opening"), ("b.gm", "intro", "opening"), ("b.gm", "intro", "opening")]
          Left e -> assertFailure (show e)
        renameAt ws Nothing Nothing "a.gm" (at ws "a.gm" "intro" 0) "second" @?= Left (LabelExists "second")
        renameAt ws Nothing Nothing "a.gm" (at ws "a.gm" "はじめに" 0) "x" @?= Left NotALabel,
      testCase "ADR 0346 I2: rename binds style and source references only" $ do
        let styleText = "[values.length]\nindent = \"1zw\"\n[values.count]\nrows = 2\n[paragraph-styles.quote]\nindent = \"indent\"\n"
            gmText = "@style-def paragraph letter indent=indent\n# indent\n"
        ws0 <- openWorkspace root
        ws1 <- updateFile ws0 "style.toml" styleText
        ws2 <- updateFile ws1 "b.gm" gmText
        ws <- updateFile ws2 "unrelated.gm" gmText
        assertBool (show (wsProjectErrors ws)) (isJust (wsEvaluated ws))
        assertBool "b.gm is in workspace" (isJust (sourceOf ws "b.gm"))
        let sliceAt (Location p s e) = TE.decodeUtf8 (BS.take (e - s) (BS.drop s (TE.encodeUtf8 (if p == "style.toml" then styleText else gmText))))
        case renameAt ws Nothing (Just styleText) "style.toml" (offsetIn styleText "indent =" 1) "margin" of
          Left err -> assertFailure (show err)
          Right edits -> map (\(loc', _) -> (locPath loc', sliceAt loc')) edits @?= [("style.toml", "indent"), ("style.toml", "indent"), ("b.gm", "indent")]
        renameAt ws Nothing (Just styleText) "style.toml" (offsetIn styleText "indent =" 1) "rows" @?= Left (LayoutValueExists "rows")
        renameAt ws Nothing (Just styleText) "style.toml" (offsetIn styleText "indent =" 1) "pt" @?= Left (InvalidLayoutValue "pt"),
      testCase "ADR 0346 I2: ambiguous declarations cannot be renamed" $ do
        let styleText = "[values.length]\nindent = \"1zw\"\n[values.count]\nindent = 2\n"
        ws <- openWorkspace root
        renameAt ws Nothing (Just styleText) "style.toml" (offsetIn styleText "indent =" 1) "margin" @?= Left NotALayoutValue,
      testCase "ADR 0346 I2: rename includes each count operand in loaded source" $ do
        let styleText = "[values.count]\nrows = 2\n[paragraph-styles.quote]\nkeep-with-next = \"rows\"\n"
            gmText = "@style-def paragraph quote keep-with-next=\"rows + rows\"\n"
        ws0 <- openWorkspace root
        ws1 <- updateFile ws0 "style.toml" styleText
        ws <- updateFile ws1 "b.gm" gmText
        let sliceAt (Location p s e) = TE.decodeUtf8 (BS.take (e - s) (BS.drop s (TE.encodeUtf8 (if p == "style.toml" then styleText else gmText))))
        case renameAt ws Nothing (Just styleText) "style.toml" (offsetIn styleText "rows =" 1) "lines" of
          Left err -> assertFailure (show err)
          Right edits -> map (\(loc', _) -> (locPath loc', sliceAt loc')) edits @?= [("style.toml", "rows"), ("style.toml", "rows"), ("b.gm", "rows"), ("b.gm", "rows")],
      testCase "completion: commands, labels, import paths, swatches" $ do
        ws0 <- openWorkspace root
        ws <- updateFile ws0 "b.gm" "@label second\n# 次の章\n\n[ref-title \n[co\n[color \n@import \n"
        let src = textOf ws "b.gm"
            names o = map cmpLabel (completions ws "b.gm" o)
        assertBool "labels" (all (`elem` names (offsetIn src "[ref-title " 11)) ["intro", "second"])
        assertBool "commands" ("color" `elem` names (offsetIn src "[co" 3))
        names (offsetIn src "[color " 7) @?= ["accent"]
        assertBool "paths" ("common/values.gm" `elem` names (offsetIn src "@import " 8)),
      testCase "root ADR 0583 I2, I3, A2: Symbol navigation and rename keep the name and its namespace" $ do
        let styleText = "[character-styles.shared]\nsize = \"1zw\"\n[paragraph-styles.shared]\nindent = \"0zw\"\n[color.swatches]\nshared = { cmyk = [0,0,0,100] }\n\"潮 影\" = { cmyk = [0,0,0,50] }\n[fonts.shared]\nja = \"font.otf\"\n"
            src = "@style :shared\nParagraph [style :shared : character] [color :shared : swatch] [color :\"潮 影\": quoted] [cid 1234 font=:shared collection=\"Adobe-Japan1\": 葛].\n"
            sourceCases = [("@style :shared", 9, "paragraph-styles.shared", 18, "段落スタイル"), ("[style :shared", 9, "character-styles.shared", 18, "文字スタイル"), ("[color :shared", 9, "shared = {", 1, "色見本"), ("font=:shared", 7, "fonts.shared", 7, "フォント役割")]
            bytes p = TE.encodeUtf8 (if p == "style.toml" then styleText else src)
            selected (Location p a b) = TE.decodeUtf8 (BS.take (b - a) (BS.drop a (bytes p)))
        withFrameProject styleText src $ \ws -> do
          forM_ sourceCases $ \(needle, inner, declaration, atDeclaration, kind) -> do
            let off = offsetIn src needle inner
                named = offsetIn styleText declaration atDeclaration
            map (\l -> (locPath l, selected l, locStart l <= named && named < locEnd l)) (definition ws "a.gm" off) @?= [("style.toml", "shared", True)]
            hover ws "a.gm" off @?= Just ("shared :: " <> kind)
          let colourAt = offsetIn src "[color :shared" 9
              quotedAt = offsetIn src "潮 影" 1
              escapedName = "夜 " <> T.pack [toEnum 92, '"', '潮', toEnum 92, '"']
          fmap (map (\(l, name) -> (locPath l, selected l, name))) (renameAt ws Nothing Nothing "a.gm" colourAt "shade")
            @?= Right [("style.toml", "shared", "shade"), ("a.gm", "shared", "shade")]
          fmap (map (\(l, name) -> (locPath l, selected l, name))) (renameAt ws Nothing Nothing "a.gm" colourAt "123")
            @?= Right [("style.toml", "shared", "123"), ("a.gm", "shared", "\"123\"")]
          fmap (map (\(l, name) -> (locPath l, selected l, name))) (renameAt ws Nothing Nothing "a.gm" quotedAt "夜 \"潮\"")
            @?= Right [("style.toml", "潮 影", escapedName), ("a.gm", "潮 影", escapedName)]
          let labels needle n = map cmpLabel (completions ws "a.gm" (offsetIn src needle n))
          assertBool "Symbol completions stay in their namespace" (all (elem "shared") [labels "@style :shared" 8, labels "[style :shared" 8, labels "font=:shared" 6])
          assertBool "quoted Symbol completion uses the existing quotes" ("潮 影" `elem` labels "[color :\"" 9),
      testCase "root ADR 0583 I2, A2: block style Symbols select the table or line declaration" $ do
        let styleText = "[paragraph-styles.shared]\nindent = \"0zw\"\n[table-styles.shared]\n[line-styles.shared]\nweight = \"1pt\"\n"
            src = "@style :shared\n| a |\n|---|\n| b |\n\n@style :shared\n@path d=\"M 0 0 L 1 1\"\n"
            tableAt = offsetIn src ":shared\n|" 2
            lineAt = offsetIn src ":shared\n@path" 2
        withFrameProject styleText src $ \ws -> do
          hover ws "a.gm" tableAt @?= Just "shared :: 表のスタイル"
          hover ws "a.gm" lineAt @?= Just "shared :: 線のスタイル"
          forM_ [(tableAt, "table-styles.shared", 14), (lineAt, "line-styles.shared", 13)] $ \(cursor, key, inner) -> do
            let named = offsetIn styleText key inner
            map (\l -> locPath l == "style.toml" && locStart l <= named && named < locEnd l) (definition ws "a.gm" cursor) @?= [True],
      testCase "root ADR 0583 I2, A2: a local gradient Symbol has file-scoped navigation and rename" $ do
        let styleText = "[color.swatches.red]\ncmyk = [0,100,100,0]\n[color.swatches.blue]\ncmyk = [100,100,0,0]\n"
            src =
              "@style-def gradient :dusk kind=radial center=\"10pt, 10pt\" radius=5pt stops=\"0:red, 1:blue\"\n"
                <> "@set paint = PathFill.Gradient(:dusk)\n"
                <> "@path d=\"M 0 0 L 20 0 L 20 20 Z\" fill=[= paint]\n"
            declaration = offsetIn src "gradient :dusk" 10
            reference = offsetIn src "(:dusk)" 2
            location start = Location "a.gm" start (start + 4)
        withFrameProject styleText src $ \ws -> do
          definition ws "a.gm" reference @?= [location declaration]
          hover ws "a.gm" reference @?= Just "dusk :: グラデーション"
          references ws "a.gm" reference @?= [location declaration, location reference]
          renameAt ws Nothing Nothing "a.gm" reference "dawn" @?= Right [(location declaration, "dawn"), (location reference, "dawn")],
      testCase "root ADR 0787 A4: a name in the caption of a tikz fence is renamed with its quotes" $ do
        let styleText = "[character-styles.strong]\nsize = \"1zw\"\n[color.swatches]\nshared = { cmyk = [0,0,0,100] }\n\"潮 影\" = { cmyk = [0,0,0,50] }\n[fonts.headline]\nja = \"font.otf\"\n"
            src = "@math\n```tikz alt=\"a\" caption=\"[color :\\\"潮 影\\\": あ] [color :shared : い] [cid 1 font=\\\"headline\\\" collection=\\\"Adobe-Japan1\\\": 葛] [cid 1 font=headline collection=\\\"Adobe-Japan1\\\": 葛]\"\n\\draw (0,0);\n```\n"
            sliceOf (Location _ a b) = TE.decodeUtf8 (BS.take (b - a) (BS.drop a (TE.encodeUtf8 src)))
            apply edits = TE.decodeUtf8 (foldr (\(Location _ a b, new) t -> BS.take a t <> TE.encodeUtf8 new <> BS.drop b t) (TE.encodeUtf8 src) (sortOn (locStart . fst) edits))
            renamed ws needle inner new = case renameAt ws Nothing Nothing "a.gm" (offsetIn src needle inner) new of
              Right edits -> do
                let own = [e | e@(l, _) <- edits, locPath l == "a.gm"]
                    (_, _, ds) = parseAst (FileId 0) (apply own)
                map diagCode ds @?= []
                pure [(sliceOf l, t) | (l, t) <- own]
              Left e -> assertFailure (show e)
            closed name = "\\\"" <> name <> "\\\""
        withFrameProject styleText src $ \ws -> do
          renamed ws "潮 影" 1 "夜 \"潮\\" >>= (@?= [("潮 影", "夜 \\\\\\\"潮\\\\\\\\")])
          renamed ws ":shared" 2 "色 見本" >>= (@?= [("shared", closed "色 見本")])
          renamed ws ":shared" 2 "shade" >>= (@?= [("shared", "shade")])
          renamed ws "headline" 2 "title" >>= (@?= [("headline", "title"), ("headline", "title")])
          renamed ws "headline" 2 "見出し" >>= (@?= [("headline", "見出し"), ("headline", closed "見出し")]),
      testCase "root ADR 0582 A3: the CID role is a quoted project reference" $ do
        let styleText = "[fonts.headline]\nja = \"font.otf\"\ndisplay-name = \"見出し書体\"\n"
            src = "本文 [cid 1234 font=\"headline\" collection=\"Adobe-Japan1\": 葛]。\n"
            whereRole = offsetIn src "\"headline\"" 2
        withFrameProject styleText src $ \ws -> do
          map locPath (definition ws "a.gm" whereRole) @?= ["style.toml"]
          hover ws "a.gm" whereRole @?= Just "headline :: フォント役割（見出し書体）"
          hover ws "a.gm" (offsetIn src "collection=" 2) @?= Just "CFF の文字集合を `Registry-Ordering` の形式で指定します。"
          fmap (map (first locPath)) (renameAt ws Nothing Nothing "a.gm" whereRole "display")
            @?= Right [("style.toml", "display"), ("a.gm", "display")]
          let candidates = cmpLabel <$> completions ws "a.gm" (offsetIn src "font=\"" 6)
          assertBool "quoted font candidate" ("headline" `elem` candidates),
      testCase "root ADR 0582 A3: axis and instance candidates come from the resolved face" $ do
        let styleText = "[fonts.body]\nlatin = \"serif.ttf\"\n"
            src = "[font-axes instance=\"Bold\" axes=\"wght=650\": text]\n"
        withFrameProject styleText src $ \ws -> do
          let fontBytes = "the local face"
              readMetadata bytes = do
                bytes @?= fontBytes
                pure (Just (FontMetadata ["Regular", "Bold"] [("wght", 389.34425354003906), ("opsz", 12)]))
          BS.writeFile (wsRoot ws </> "serif.ttf") fontBytes
          instances <- fontMetadataCompletions readMetadata ws "a.gm" (offsetIn src "instance=\"B" 11)
          axes <- fontMetadataCompletions readMetadata ws "a.gm" (offsetIn src "axes=\"wg" 8)
          map cmpLabel instances @?= ["Bold"]
          map cmpLabel axes @?= ["wght=389.34425354003906"],
      testCase "root ADR 0422: completion of label= after a note command, of the labels of notes after a reference, definition and rename" $ do
        ws0 <- openWorkspace root
        let src = "本文[note label=n-one: 注。]と[endnote label=n-two: 後。]。\n\n[note \n\n[sidenote \n\n[ref-number \n\n[ref-page n-one]\n"
        ws <- updateFile ws0 "b.gm" src
        let names o = map cmpLabel (completions ws "b.gm" o)
        assertBool "label= after note" ("label=" `elem` names (offsetIn src "[note \n" 6))
        assertBool "label= after sidenote" ("label=" `elem` names (offsetIn src "[sidenote \n" 10))
        assertBool "the labels of notes" (all (`elem` names (offsetIn src "[ref-number \n" 12)) ["n-one", "n-two", "intro"])
        map (slice ws) (definition ws "b.gm" (offsetIn src "n-one]" 1)) @?= ["n-one"]
        map locPath (definition ws "b.gm" (offsetIn src "n-one]" 1)) @?= ["b.gm"]
        fmap (map snd) (renameAt ws Nothing Nothing "b.gm" (offsetIn src "n-one]" 1) "n-first") @?= Right ["n-first", "n-first"],
      testCase "root ADR 0459: completion and definition in a body between ::: lines, and its folding range" $ do
        ws0 <- openWorkspace root
        let src = "@label sec\n:::\n# 見出し\n\n本文 [ref-title sec]。\n:::\n\n@stage\n:::\n一\n\n@note n\n:::\n二\n\n三\n:::\n\n:::\n\n[ref-page sec]\n"
        ws <- updateFile ws0 "b.gm" src
        assertBool "labels" ("sec" `elem` map cmpLabel (completions ws "b.gm" (offsetIn src "[ref-title " 11)))
        map (slice ws) (definition ws "b.gm" (offsetIn src "sec]。" 1)) @?= ["sec"]
        map (slice ws) (definition ws "b.gm" (offsetIn src "sec]\n" 1)) @?= ["sec"]
        fmap (foldingRanges . srcCst) (sourceOf ws "b.gm") @?= Just [(1, 5), (8, 18), (12, 16)],
      testCase "root ADR 0784: math completes in the text and as a block command, and nothing completes in a formula" $ do
        ws0 <- openWorkspace root
        let names src = do
              ws <- updateFile ws0 "b.gm" src
              pure (map cmpLabel (completions ws "b.gm" (BS.length (TE.encodeUtf8 src))))
        inText <- names "本文。\n\n[ma"
        assertBool "[math" ("math" `elem` inText)
        atLine <- names "本文。\n\n@ma"
        assertBool "@math" ("math" `elem` atLine)
        ws <- updateFile ws0 "b.gm" "本文 [math: a[co] + b] と [co\n"
        let src = textOf ws "b.gm"
        map cmpLabel (completions ws "b.gm" (offsetIn src "a[co" 4)) @?= []
        -- a picture with its alt (root ADR 0786)
        ws' <- updateFile ws0 "b.gm" "本文 [math alt=\"x\": \\tikz[co] \\fill;] と [co\n"
        map cmpLabel (completions ws' "b.gm" (offsetIn (textOf ws' "b.gm") "tikz[co" 7)) @?= []
        assertBool "after the picture" ("color" `elem` map cmpLabel (completions ws' "b.gm" (offsetIn (textOf ws' "b.gm") "と [co" (BS.length (TE.encodeUtf8 "と [co")))))
        assertBool "after the formula" ("color" `elem` map cmpLabel (completions ws "b.gm" (offsetIn src "と [co" (BS.length (TE.encodeUtf8 "と [co"))))),
      testCase "root ADR 0785 I8: the formulas of the project are those of golem check, without the plugin and with it again" $
        withSystemTempDirectory "golem-lsp-dollar" $ \tmp -> do
          let source = "値 \\$5 と $[strong :x] [0,1)$。\n\n$$\n[co\n$$\n"
              manifest plugins = manifestToml testManifest {tmChapters = ["a.gm"]} <> plugins
              declared = manifest "\n[plugins.dollar-math]\npath = \"dollar-math.wasm\"\n"
              writeManifest = BS.writeFile (tmp </> "manifest.toml") . TE.encodeUtf8
              ranges node = [(posKind p, posSpan p) | p <- withPositions (FileId 0) node, posKind p `elem` [NMath, NDisplayMath]]
              formulasOf ws path = maybe [] (map (\(k, sp) -> (k, spanStart sp, spanEnd sp)) . ranges . srcCst) (sourceOf ws path)
              checked =
                evaluateProject Dev tmp >>= \case
                  Left f -> assertFailure (show (pfDiagnostics f))
                  Right e -> pure [(k, spanStart sp, spanEnd sp) | sf <- Map.elems (projectSources (evProject e)), (k, sp) <- ranges (sfCst sf)]
          writeManifest declared
          BS.writeFile (tmp </> "a.gm") (TE.encodeUtf8 source)
          BS.readFile "../../extensions/dollar-math.wasm" >>= BS.writeFile (tmp </> "dollar-math.wasm")
          ws0 <- openWorkspace tmp >>= \ws -> updateFile ws "loose.gm" "$[strong :x]$\n"
          -- typed again, the file is read alone
          ws1 <- updateFile ws0 "a.gm" source >>= \ws -> updateFile ws "a.gm" (source <> "\n字。\n") >>= \ws' -> updateFile ws' "a.gm" source
          length (formulasOf ws1 "a.gm") @?= 2
          formulasOf ws1 "loose.gm" @?= [(NMath, 0, 13)]
          checked >>= (@?= formulasOf ws1 "a.gm")
          formatting ws1 "a.gm" @?= Nothing
          map cmpLabel (completions ws1 "a.gm" (offsetIn source "[co" 3)) @?= []
          -- the plugin is taken out of the manifest, and the files the client has open are read again
          writeManifest (manifest "")
          assertBool "the client watches the wasm and plugins.lock" (all (`Set.member` tablesToWatch ws1) ["dollar-math.wasm", "plugins.lock", "manifest.toml"])
          ws2 <- reloadWorkspace ws1
          (formulasOf ws2 "a.gm", formulasOf ws2 "loose.gm") @?= ([], [])
          checked >>= (@?= [])
          formatting ws2 "loose.gm" @?= Just "$[strong: x]$\n"
          -- the plugin again
          writeManifest declared
          ws3 <- reloadWorkspace ws2
          (formulasOf ws3 "a.gm", formulasOf ws3 "loose.gm") @?= (formulasOf ws1 "a.gm", [(NMath, 0, 13)])
          checked >>= (@?= formulasOf ws3 "a.gm")
          -- a plugin that cannot be read: nothing is formatted
          removeFile (tmp </> "dollar-math.wasm")
          ws4 <- reloadWorkspace ws3
          (formatting ws4 "a.gm", formatting ws4 "loose.gm") @?= (Nothing, Nothing),
      testCase "completion: a project without plugins has the built-in names only" $ do
        ws0 <- openWorkspace root
        ws <- updateFile ws0 "b.gm" "本文。\n\n["
        map cmpLabel (completions ws "b.gm" (BS.length (TE.encodeUtf8 "本文。\n\n["))) @?= builtinInlineCommands
        length builtinInlineCommands @?= 42
        assertBool "root ADR 0631: q is a command completion" ("q" `elem` builtinInlineCommands)
        assertBool "root ADR 0587: font-fallback is a command completion" ("font-fallback" `elem` builtinInlineCommands)
        assertBool "root ADR 0551: kern is a command completion" ("kern" `elem` builtinInlineCommands)
        assertBool "cites" ("cites" `elem` builtinInlineCommands)
        -- [endnote] is built in, and @endnote is a block command (root ADR 0412)
        assertBool "endnote" ("endnote" `elem` builtinInlineCommands)
        map cmpLabel (completions ws "b.gm" (BS.length (TE.encodeUtf8 "本文。\n\n["))) `seq` pure ()
        ws' <- updateFile ws "b.gm" "本文。\n\n@endn"
        assertBool "@endnote" ("endnote" `elem` map cmpLabel (completions ws' "b.gm" (BS.length (TE.encodeUtf8 "本文。\n\n@endn"))))
        -- [shy] is built in (docs/adr ADR 0272)
        assertBool "shy" ("shy" `elem` builtinInlineCommands)
        -- [link] is built in (docs/adr ADR 0182)
        assertBool "link" ("link" `elem` builtinInlineCommands)
        -- [lang] is built in (docs/adr ADR 0187)
        assertBool "lang" ("lang" `elem` builtinInlineCommands),
      testCase "completion: paragraph and character styles (docs/adr ADR 0005)" $ do
        ws0 <- openWorkspace root
        ws <- updateFile ws0 "b.gm" "@label second\n# 次の章\n\n@style \n本文。\n\n[style \n"
        let src = textOf ws "b.gm"
            found = completions ws "b.gm"
        map cmpLabel (found (offsetIn src "@style " 7)) @?= ["body", "caption", "display-math", "quote", "sidenote", "table", "toc-1", "toc-2", "toc-3", "toc-4", "toc-5", "toc-6", "verse"]
        map cmpKind (found (offsetIn src "@style " 7)) @?= replicate 13 CkParaStyle
        map cmpLabel (found (offsetIn src "[style " 7)) @?= ["bold", "code", "italic", "no-break", "note-mark", "strong", "subscript", "superscript", "theorem-name", "toc-page-number", "url"],
      testCase "root ADR 0438 I11: every name of [frames] is completed after @frame" $
        withFrameProject frameStyle "前。\n\n@frame \n" $ \ws -> do
          let src = textOf ws "a.gm"
          map cmpLabel (completions ws "a.gm" (offsetIn src "@frame " 7)) @?= ["note", "quote"],
      testCase "root ADR 0525: the @style before @path completes the names of [line-styles], and that before a paragraph the paragraph styles" $
        withFrameProject (frameStyle <> "\n[line-styles.rule]\nweight = \"1pt\"\n\n[line-styles.thin]\nweight = \"0.1mm\"\n") "前。\n\n@style \n@path d=\"M 0 0 L 10 0\"\n\n@style  \n後。\n" $ \ws -> do
          let src = textOf ws "a.gm"
          map cmpLabel (completions ws "a.gm" (offsetIn src "@style \n" 7)) @?= ["rule", "thin"]
          assertBool "the paragraph styles before a paragraph" ("quote" `elem` map cmpLabel (completions ws "a.gm" (offsetIn src "@style  \n" 7))),
      testCase "root ADR 0530: every name of [masters] is completed after @master" $
        withFrameProject (frameStyle <> "\n[masters.body]\n\n[masters.second]\n") "前。\n\n@master \n" $ \ws -> do
          let src = textOf ws "a.gm"
          map cmpLabel (completions ws "a.gm" (offsetIn src "@master " 8)) @?= ["body", "second"],
      testCase "root ADR 0542 I1: table styles are completed before a table" $
        withFrameProject (frameStyle <> "\n[table-styles.grid]\n[table-styles.default]\n") "@style \n| a |\n|---|\n| 1 |\n" $ \ws -> do
          let src = textOf ws "a.gm"
          map cmpLabel (completions ws "a.gm" (offsetIn src "@style " 7)) @?= ["default", "grid"],
      testCase "root ADR 0542 I1: table style completion follows intervening table attributes" $
        withFrameProject (frameStyle <> "\n[table-styles.grid]\n") "@style \n@caption 表\n@table data.csv\n" $ \ws -> do
          let src = maybe "" srcText (sourceOf ws "a.gm")
          map cmpLabel (completions ws "a.gm" (offsetIn src "@style " 7)) @?= ["default", "grid"],
      testCase "root ADR 0438: a name of @frame [frames] does not have is a diagnostic of the LSP" $
        withFrameProject frameStyle "前。\n\n@frame missing\n  引用。\n" $ \ws ->
          [c | d <- fromMaybe [] (Map.lookup "a.gm" (diagnosticsFor ws)), let { DiagnosticCode c = diagCode d }] @?= ["G03289"],
      testCase "root ADR 0438: a frame of style.toml of neither shape is a diagnostic of the LSP" $
        withFrameProject (frameStyle <> "\n[frames.empty]\ntext = \"x\"\n") "前。\n" $ \ws ->
          assertBool (show (wsProjectErrors ws, diagnosticsFor ws)) ("G03285" `elem` [c | d <- wsProjectErrors ws <> concat (Map.elems (diagnosticsFor ws)), let DiagnosticCode c = diagCode d]),
      testCase "root ADR 0398 A5: separator name completion" $ do
        ws0 <- openWorkspace root
        ws <- updateFile ws0 "b.gm" "@separator \n"
        let src = textOf ws "b.gm"
            found = completions ws "b.gm" (offsetIn src "@separator " 11)
        assertBool "root ADR 0398 A5: default separator name" (not (null [x | x <- found, cmpLabel x == "default"])),
      testCase "completion: the kinds of a page break (docs/adr ADR 0017)" $ do
        ws0 <- openWorkspace root
        ws <- updateFile ws0 "b.gm" "@label second\n# 次の章\n\n@page-break \n"
        let src = textOf ws "b.gm"
            found = completions ws "b.gm" (offsetIn src "@page-break " 12)
        map cmpLabel found @?= ["recto", "verso"]
        map cmpKind found @?= [CkSettingValue, CkSettingValue],
      testCase "completion: the signs of page-lines (docs/adr ADR 0030)" $ do
        ws0 <- openWorkspace root
        ws <- updateFile ws0 "b.gm" "@label second\n# 次の章\n\n@page-lines \n"
        let src = textOf ws "b.gm"
            found = completions ws "b.gm" (offsetIn src "@page-lines " 12)
        map cmpLabel found @?= ["+1", "-1"]
        map cmpKind found @?= [CkSettingValue, CkSettingValue],
      testCase "completion: @style-def (docs/adr ADR 0014)" $ do
        ws0 <- openWorkspace root
        ws <- updateFile ws0 "b.gm" "@style-def paragraph letter\n@style-def paragraph memo\n\n@label second\n# 次の章\n\n@style-def \n\n@style-def paragraph letter \n\n@style-def paragraph letter based-on=\n\n@style \n\n@style-def character term font=\n"
        let src = textOf ws "b.gm"
            found = completions ws "b.gm"
        map cmpLabel (found (offsetIn src "@style-def \n" 11)) @?= ["character", "paragraph", "regex"]
        map cmpKind (found (offsetIn src "@style-def \n" 11)) @?= [CkStyleKind, CkStyleKind, CkStyleKind]
        let keys = found (offsetIn src "@style-def paragraph letter \n" 28)
        assertBool "keys" (all (`elem` map cmpLabel keys) ["based-on=", "indent="])
        assertBool "key kinds" (all ((== CkSettingKey) . cmpKind) keys)
        let bases = map cmpLabel (found (offsetIn src "based-on=\n" 9))
        assertBool (show bases) (all (`elem` bases) ["body", "verse", "quote", "memo"])
        assertBool "@style" ("letter" `elem` map cmpLabel (found (offsetIn src "@style \n" 7)))
        ws' <- updateFile ws "a.gm" (textOf ws "a.gm" <> "\n@style \n")
        let srcA = textOf ws' "a.gm"
        assertBool "not in another file" ("letter" `notElem` map cmpLabel (completions ws' "a.gm" (offsetIn srcA "@style \n" 7))),
      testCase "completion: the keys of docs/adr/0189 and the values of align in @style-def" $ do
        ws0 <- openWorkspace root
        ws <- updateFile ws0 "b.gm" "@style-def paragraph letter \n@style-def paragraph memo align=\n\n@label second\n# 次の章\n"
        let src = textOf ws "b.gm"
            found = completions ws "b.gm"
            keys = map cmpLabel (found (offsetIn src "@style-def paragraph letter \n" 28))
        assertBool (show keys) (all (`elem` keys) ["align=", "space-before=", "space-after=", "end-indent="])
        map cmpLabel (found (offsetIn src "align=\n" 6)) @?= ["left", "center", "right", "left-justified", "center-justified", "right-justified", "fully-justified", "towards-spine", "away-from-spine", "distributed"],
      testCase "completion: @style-def regex (docs/adr ADR 0015)" $ do
        ws0 <- openWorkspace root
        ws <- updateFile ws0 "b.gm" "@style-def paragraph letter\n\n@label second\n# 次の章\n\n@style-def regex \n\n@style-def regex body \n\n@style-def regex body pattern=x style=\n"
        let src = textOf ws "b.gm"
            found = completions ws "b.gm"
            paras = found (offsetIn src "@style-def regex \n" 17)
        assertBool (show paras) (all (`elem` map cmpLabel paras) ["body", "verse", "letter"])
        assertBool "paragraph kinds" (all ((== CkParaStyle) . cmpKind) paras)
        found (offsetIn src "@style-def regex body \n" 22) @?= [Completion "pattern=" CkSettingKey, Completion "style=" CkSettingKey, Completion "box=" CkSettingKey, Completion "box-width=" CkSettingKey]
        let chars = found (offsetIn src "style=\n" 6)
        map cmpLabel chars @?= ["bold", "code", "italic", "no-break", "note-mark", "strong", "subscript", "superscript", "theorem-name", "toc-page-number", "url"]
        assertBool "character kinds" (all ((== CkCharStyle) . cmpKind) chars),
      testCase "definition: the styles @style-def regex names (docs/adr ADR 0015)" $ do
        ws0 <- openWorkspace root
        ws <- updateFile ws0 "b.gm" "@style-def character n synthetic-bold=true\n@style-def paragraph letter\n@style-def regex letter pattern=x style=n\n\n@label second\n# 次の章\n"
        let src = textOf ws "b.gm"
        map (slice ws) (definition ws "b.gm" (offsetIn src "letter pattern" 1)) @?= ["letter"]
        map (slice ws) (definition ws "b.gm" (offsetIn src "style=n\n" 1)) @?= ["n"],
      testCase "completion: @manifest (docs/adr ADR 0014)" $ do
        ws0 <- openWorkspace root
        ws <- updateFile ws0 "b.gm" "@label second\n# 次の章\n\n@manifest \n\n@manifest paragraph-separator=\n"
        let src = textOf ws "b.gm"
            found = completions ws "b.gm"
        found (offsetIn src "@manifest \n" 10) @?= [Completion "paragraph-separator=" CkSettingKey]
        found (offsetIn src "separator=\n" 10) @?= [Completion "blank-line" CkSettingValue, Completion "line" CkSettingValue],
      -- outside the project the default is the line style too (docs/adr/0193)
      testCase "a file outside the project read in the line style has no G05001 (docs/adr ADR 0014, docs/adr/0193)" $ do
        ws0 <- openWorkspace root
        ws <- updateFile ws0 "loose.gm" "@manifest paragraph-separator=line\n\nFull fathom five\nOf his bones\n"
        [c | d <- fromMaybe [] (Map.lookup "loose.gm" (diagnosticsFor ws)), let { DiagnosticCode c = diagCode d }] @?= []
        byDefault <- updateFile ws0 "loose.gm" "Full fathom five\nOf his bones\n"
        [c | d <- fromMaybe [] (Map.lookup "loose.gm" (diagnosticsFor byDefault)), let { DiagnosticCode c = diagCode d }] @?= []
        ws' <- updateFile ws0 "loose.gm" "@manifest paragraph-separator=blank-line\n\nFull fathom five\nOf his bones\n"
        [c | d <- fromMaybe [] (Map.lookup "loose.gm" (diagnosticsFor ws')), let { DiagnosticCode c = diagCode d }] @?= ["G05001"],
      -- golem-parser ADR 0009
      testCase "an empty expression outside the project is one G01020, and hover and completion still work" $ do
        ws0 <- openWorkspace root
        ws <- updateFile ws0 "loose.gm" "[=]\n\n[= 1 + 2]\n\n[co\n"
        let src = textOf ws "loose.gm"
        filter (== "G01020") (codesOf ws "loose.gm") @?= ["G01020"]
        -- the evaluation diagnostics go with a syntax error
        filter (`notElem` ["G01017", "G01020"]) (codesOf ws "loose.gm") @?= []
        assertBool "hover" (isJust (hover ws "loose.gm" (offsetIn src "1 + 2" 0)))
        assertBool "completion" ("color" `elem` map cmpLabel (completions ws "loose.gm" (offsetIn src "[co" 3))),
      testCase "the reserved [! is published as the error G01100 (docs/adr ADR 0115)" $ do
        ws0 <- openWorkspace root
        ws <- updateFile ws0 "b.gm" "@label second\n# 次の章\n\n本文 [!foo bar] です。\n"
        [(c, diagSeverity d) | d <- fromMaybe [] (Map.lookup "b.gm" (diagnosticsFor ws)), let { DiagnosticCode c = diagCode d }, c == "G01100"] @?= [("G01100", Error)],
      testCase "a buffer with a bare CR or a BOM is G01003 or G01002, in and outside the project (root ADR 0685)" $ do
        ws0 <- openWorkspace root
        let cases = [("b.gm", "@label second\r# 次の章\n", "G01003"), ("b.gm", "\xFEFF@label second\n# 次の章\n", "G01002"), ("loose.gm", "本文\r", "G01003"), ("loose.gm", "\xFEFF本文\n", "G01002")]
        mapM_
          ( \(p, t, c) -> do
              ws <- updateFile ws0 p t
              assertBool (show (p, codesOf ws p)) (c `elem` codesOf ws p)
          )
          cases,
      testCase "root_adr0685_a2_diagnostics: an error after CRLF has the LSP range of LF, and its bytes count CRLF" $
        withSystemTempDirectory "golem-lsp-crlf" $ \tmp0 -> do
          tmp <- canonicalizePath tmp0
          let lf = "一。\n\n  二つ空け\n" :: Text
              crlf = T.replace "\n" "\r\n" lf
          TIO.writeFile (tmp </> "manifest.toml") (manifestToml testManifest {tmChapters = ["a.gm"]})
          BS.writeFile (tmp </> "a.gm") (TE.encodeUtf8 crlf)
          disk <- openWorkspace tmp
          let found w =
                [ (toLineCol Utf16 li (spanStart sp), toLineCol Utf16 li (spanEnd sp), spanStart sp, spanEnd sp)
                | d <- fromMaybe [] (Map.lookup "a.gm" (diagnosticsFor w)),
                  diagCode d == DiagnosticCode "G01011",
                  let sp = diagSpan d
                      li = lineIndexOf w "a.gm"
                ]
              json w =
                let ds = [d | d <- fromMaybe [] (Map.lookup "a.gm" (diagnosticsFor w)), diagCode d == DiagnosticCode "G01011"]
                 in renderJson (Map.fromList [(spanFile (diagSpan d), SourceInfo "a.gm" (lineIndexOf w "a.gm")) | d <- ds]) ds
          bufferLf <- updateFile disk "a.gm" lf
          bufferCrlf <- updateFile disk "a.gm" crlf
          map (\(s, e, _, _) -> (s, e)) (found disk) @?= [(LineCol 2 0, LineCol 2 6)]
          map (\(s, e, _, _) -> (s, e)) (found bufferLf) @?= map (\(s, e, _, _) -> (s, e)) (found disk)
          found bufferCrlf @?= found disk
          -- the bytes count the two newlines before the error: LF at 8, CRLF at 10
          map (\(_, _, s, e) -> (s, e)) (found bufferLf) @?= [(8, 22)]
          map (\(_, _, s, e) -> (s, e)) (found disk) @?= [(10, 24)]
          assertBool (T.unpack (json disk)) ("\"start\":10,\"end\":24,\"line\":3,\"column\":1" `T.isInfixOf` json disk)
          filter (== "G01003") (codesOf disk "a.gm") @?= [],
      testCase "definition: a style defined in the file (docs/adr ADR 0014)" $ do
        ws0 <- openWorkspace root
        ws <- updateFile ws0 "b.gm" "@style-def paragraph letter\n@style-def paragraph verse line-breaks=join\n\n@label second\n# 次の章\n\n@style letter\n本文。\n\n@style verse\n詩。\n\n@style quote\n引用。\n"
        let src = textOf ws "b.gm"
        definition ws "b.gm" (offsetIn src "letter\n本文" 1) @?= [Location "b.gm" (offsetIn src "letter\n@style-def" 0) (offsetIn src "letter\n@style-def" 6)]
        map (slice ws) (definition ws "b.gm" (offsetIn src "verse\n詩" 1)) @?= ["verse"]
        map locPath (definition ws "b.gm" (offsetIn src "quote\n引用" 1)) @?= ["style.toml"]
        ws' <- updateFile ws0 "b.gm" "@label second\n# 次の章\n\n@style verse\n詩。\n"
        definition ws' "b.gm" (offsetIn (textOf ws' "b.gm") "verse\n詩" 1) @?= [],
      testCase "editing the file settings evaluates that file alone (docs/adr ADR 0014)" $ do
        ws0 <- openWorkspace root
        let n0 = wsFullEvaluations ws0
            rest = "@label second\n# 次の章\n\n[ref-title intro]と[ref-page intro]を見る。\n"
        ws1 <- updateFile ws0 "b.gm" ("@style-def paragraph letter indent=1zw\n\n" <> rest)
        ws2 <- updateFile ws1 "b.gm" ("@style-def paragraph letter indent=2zw\n\n" <> rest)
        ws3 <- updateFile ws2 "b.gm" ("@style-def paragraph letter indent=2zw\n" <> rest)
        ws4 <- updateFile ws3 "b.gm" ("@style-def paragraph letter indent=3zw\n@manifest title=x\n" <> rest)
        wsFullEvaluations ws4 @?= n0,
      testCase "with a syntax error, completion and definition still work elsewhere" $ do
        ws0 <- openWorkspace root
        ws <- updateFile ws0 "b.gm" "@label second\n# 次の章\n\n[ref-title intro]と[strong: 閉じない\n\n[ref-number \n"
        let src = textOf ws "b.gm"
        assertBool "has errors" (any ((== Error) . diagSeverity) (fromMaybe [] (Map.lookup "b.gm" (diagnosticsFor ws))))
        map locPath (definition ws "b.gm" (offsetIn src "intro]" 1)) @?= ["a.gm"]
        assertBool "labels" ("intro" `elem` map cmpLabel (completions ws "b.gm" (offsetIn src "[ref-number " 12))),
      testCase "a missing font leaves the manuscript diagnostics in place (golem-project ADR 0004)" $ withSystemTempDirectory "golem-lsp" $ \tmp -> do
        mapM_ (\f -> createDirectoryIfMissing True (takeDirectory (tmp </> f)) >> copyFile (root </> f) (tmp </> f)) ["manifest.toml", "style.toml", "a.gm", "b.gm", "common/values.gm"]
        BS.appendFile (tmp </> "style.toml") "\n[fonts.body]\nja = \"fonts/missing.otf\"\n"
        BS.appendFile (tmp </> "b.gm") (TE.encodeUtf8 "\n[strong: 閉じない\n")
        ws <- openWorkspace tmp
        assertBool "evaluated" (isJust (wsEvaluated ws))
        let diags = diagnosticsFor ws
        assertBool "syntax error in b.gm" (any ((== Error) . diagSeverity) (fromMaybe [] (Map.lookup "b.gm" diags)))
        let codes = [c | d <- concat (Map.elems diags), let DiagnosticCode c = diagCode d]
        assertBool (show codes) (all (`notElem` codes) ["G03006", "G03010", "G08002"]),
      testCase "a missing import is reported on the file of the @import (golem-project ADR 0006)" $ withSystemTempDirectory "golem-lsp" $ \tmp -> do
        mapM_ (\f -> copyFile (root </> f) (tmp </> f)) ["manifest.toml", "b.gm"]
        BS.writeFile (tmp </> "a.gm") "@import nope.gm * as x\n"
        ws <- openWorkspace tmp
        let codesIn p = [c | d <- fromMaybe [] (Map.lookup p (diagnosticsFor ws)), let DiagnosticCode c = diagCode d]
        codesIn "a.gm" @?= ["G03002"]
        codesIn "manifest.toml" @?= [],
      testCase "a style.toml error is reported on style.toml (golem-project ADR 0006)" $ withSystemTempDirectory "golem-lsp" $ \tmp -> do
        mapM_ (\f -> createDirectoryIfMissing True (takeDirectory (tmp </> f)) >> copyFile (root </> f) (tmp </> f)) ["manifest.toml", "a.gm", "b.gm", "common/values.gm"]
        -- with size: without it, the missing key is a G03166 (docs/adr ADR 0169, root ADR 0547)
        BS.writeFile (tmp </> "style.toml") "[page]\nsize = \"B6\"\nunknown = 1\n"
        ws <- openWorkspace tmp
        let codesIn p = [c | d <- fromMaybe [] (Map.lookup p (diagnosticsFor ws)), let DiagnosticCode c = diagCode d]
        codesIn "style.toml" @?= ["G03136"]
        codesIn "manifest.toml" @?= [],
      testCase "ADR 0389 I10: inv10_lsp: the LSP reports neither G07127 nor G07128" $ withSystemTempDirectory "golem-lsp" $ \tmp -> do
        BS.writeFile (tmp </> "manifest.toml") (TE.encodeUtf8 (manifestToml testManifest {tmTargets = ["pdf"]}))
        -- a caption of 2zw of 10pt and a sidenote of 6zw, each with indents that take the whole line
        BS.writeFile
          (tmp </> "style.toml")
          "[page]\nsize = \"A5\"\nbinding = \"left\"\nwriting-mode = \"horizontal\"\n\n[page.grid]\nfont-size = \"10pt\"\ncharacters = 12\nlines = 30\nline-pitch = \"15pt\"\ncolumns = 1\nposition = { top = \"18mm\", gutter = \"20mm\" }\n\n[paragraph-styles.caption]\nsize = \"10pt\"\nindent = \"6zw\"\nend-indent = \"6zw\"\n\n[paragraph-styles.sidenote]\nsize = \"10pt\"\nindent = \"3zw\"\nend-indent = \"3zw\"\n\n[sidenotes]\nwidth = \"6zw\"\ngap = \"1zw\"\n"
        TIO.writeFile (tmp </> "a.gm") "本文[sidenote: 注]。\n\n@caption 表\n| a | b |\n|---|---|\n| 1 | 2 |\n"
        ws <- openWorkspace tmp
        let codes = [c | ds <- Map.elems (diagnosticsFor ws), d <- ds, let DiagnosticCode c = diagCode d]
        filter (`elem` ["G07127", "G07128"]) codes @?= [],
      testCase "root ADR 0433: the LSP reports a font without its license key on style.toml as G03282, and no missing license file" $ withSystemTempDirectory "golem-lsp" $ \tmp -> do
        forM_ [("html", True), ("epub", True), ("pdf", False)] $ \(target, reported) -> do
          let fonts = if target == "pdf" then "" else "fonts = \"embed\"\n"
          BS.writeFile (tmp </> "manifest.toml") (TE.encodeUtf8 (manifestToml testManifest {tmTargets = []} <> "\n[targets." <> target <> "]\n" <> fonts))
          BS.writeFile (tmp </> "style.toml") "[fonts.body]\nja = \"fonts/none.otf\"\nlatin = \"fonts/none-latin.otf\"\nlatin-license = \"fonts/none.txt\"\n"
          TIO.writeFile (tmp </> "a.gm") "本文。\n"
          ws <- openWorkspace tmp
          let codesIn p = [c | d <- fromMaybe [] (Map.lookup p (diagnosticsFor ws)), let DiagnosticCode c = diagCode d]
              everywhere = [c | ds <- Map.elems (diagnosticsFor ws), d <- ds, let DiagnosticCode c = diagCode d]
          (target, codesIn "style.toml") @?= (target, ["G03282" | reported])
          (target, filter (`elem` ["G03010", "G03283", "G03284"]) everywhere) @?= (target, []),
      testCase "root ADR 0448 I4: the LSP reports G03282 once for each font without its key, only when the manifest declares a web target that embeds the fonts" $ withSystemTempDirectory "golem-lsp" $ \tmp -> do
        let embedHtml = "[targets.html]\nfonts = \"embed\"\n" :: Text
            oneFont = "[fonts.body]\nja = \"fonts/a.otf\"\n" :: BS.ByteString
        forM_
          [ ("no [fonts]", embedHtml, "", 0),
            ("one font, HTML embeds", embedHtml, oneFont, 1),
            ("two fonts, HTML embeds", embedHtml, "[fonts.body]\nja = \"fonts/a.otf\"\nlatin = \"fonts/b.otf\"\n", 2),
            ("one font, HTML and EPUB embed", "[targets.html]\nfonts = \"embed\"\n\n[targets.epub]\nfonts = \"embed\"\n", oneFont, 1),
            ("HTML generic, EPUB embeds", "[targets.html]\nfonts = \"generic\"\n\n[targets.epub]\nfonts = \"embed\"\n", oneFont, 1),
            ("HTML generic", "[targets.html]\nfonts = \"generic\"\n", oneFont, 0),
            ("HTML embeds, EPUB generic", "[targets.html]\nfonts = \"embed\"\n\n[targets.epub]\n", oneFont, 1)
          ]
          $ \(name, targets, style, expected) -> do
            BS.writeFile (tmp </> "manifest.toml") (TE.encodeUtf8 (manifestToml testManifest {tmTargets = []} <> "\n" <> targets))
            BS.writeFile (tmp </> "style.toml") style
            TIO.writeFile (tmp </> "a.gm") "本文。\n"
            ws <- openWorkspace tmp
            let g03282 = [() | d <- fromMaybe [] (Map.lookup "style.toml" (diagnosticsFor ws)), diagCode d == DiagnosticCode "G03282"]
            (name :: String, length g03282) @?= (name, expected),
      testCase "a bibliography with a character that cannot be written is G03108 on manifest.toml (docs/adr/0159)" $ withSystemTempDirectory "golem-lsp" $ \tmp -> do
        let manifest = TE.encodeUtf8 (manifestToml testManifest {tmTitle = "LSP", tmLanguage = "en"})
        BS.writeFile (tmp </> "a.gm") "A.\n"
        BS.writeFile (tmp </> "refs.json") "[{\"id\": \"a\", \"title\": \"x\\u0001\"}]"
        BS.writeFile (tmp </> "manifest.toml") ("bibliography = [\"refs.json\"]\n" <> manifest)
        ws <- openWorkspace tmp
        let codes = [c | d <- fromMaybe [] (Map.lookup "manifest.toml" (diagnosticsFor ws)), let DiagnosticCode c = diagCode d]
        assertBool (show codes) ("G03108" `elem` codes),
      testCase "a project file publishes its diagnostics in the order of the codes (golem-syntax ADR 0003)" $ withSystemTempDirectory "golem-lsp" $ \tmp -> do
        let manifest = TE.encodeUtf8 (manifestToml testManifest {tmTitle = "LSP", tmLanguage = "en"})
        BS.writeFile (tmp </> "a.gm") "@label unused\n# A\n\nSee [ref-title nope].\n"
        BS.writeFile (tmp </> "manifest.toml") manifest
        ws <- openWorkspace tmp
        assertBool "evaluated" (isJust (wsEvaluated ws))
        -- the G05004 of line 1 after the G04003 of line 4, an error of the assembly that keeps the book for lint
        codesOf ws "a.gm" @?= ["G04003", "G05004"],
      testCase "a @nonumber figure in a preface: no G04004, and G04005 at a ref-number to it (docs/adr/0200)" $ withSystemTempDirectory "golem-lsp" $ \tmp -> do
        let manifest = TE.encodeUtf8 (manifestToml testManifest {tmTitle = "LSP", tmLanguage = "ja"})
            src = "@nonumber\n# はじめに\n\n@label fig-flow\n@nonumber\n@figure images/flow.svg alt=\"流れ\"\n  仕事の流れ。\n\n# 一\n\n本文。\n" :: Text
            ref = "\n図は[ref-number fig-flow]。\n" :: Text
        createDirectoryIfMissing True (tmp </> "images")
        BS.writeFile (tmp </> "images/flow.svg") "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"10\" height=\"10\"/>\n"
        BS.writeFile (tmp </> "manifest.toml") manifest
        BS.writeFile (tmp </> "a.gm") (TE.encodeUtf8 src)
        ws <- openWorkspace tmp
        assertBool "evaluated" (isJust (wsEvaluated ws))
        -- no G04004; only the lint of the label not referred to yet
        codesOf ws "a.gm" @?= ["G05004"]
        ws' <- updateFile ws "a.gm" (src <> ref)
        let offset = BS.length (TE.encodeUtf8 (src <> fst (T.breakOn "[ref-number" ref)))
        [(c, spanStart (diagSpan d)) | d <- fromMaybe [] (Map.lookup "a.gm" (diagnosticsFor ws')), let DiagnosticCode c = diagCode d]
          @?= [("G04005", offset)],
      testCase "root ADR 0609 I16: each related position of a diagnostic is one relatedInformation, in order" $ do
        let here = mkSpan (FileId 1) 3 5
            there = mkSpan (FileId 2) 7 9
            elsewhere = mkSpan (FileId 3) 0 1
            locate sp = L.Location (L.Uri (T.pack (show (spanFile sp)))) (L.Range (L.Position 0 (fromIntegral (spanStart sp))) (L.Position 0 (fromIntegral (spanEnd sp))))
            d = (diagnostic "G02018" Error here "m") {diagRelated = [(there, "一つめ"), (elsewhere, "二つめ")]}
            L.Diagnostic _ _ _ _ _ _ _ related _ = toDiagnostic Utf8 (mkLineIndex "abcdefghij") locate d
        fmap (map (\(L.DiagnosticRelatedInformation l m) -> (l, m))) related @?= Just [(locate there, "一つめ"), (locate elsewhere, "二つめ")]
        let L.Diagnostic _ _ _ _ _ _ _ none _ = toDiagnostic Utf8 (mkLineIndex "abcdefghij") locate (diagnostic "G02018" Error here "m")
        none @?= Nothing,
      testCase "a notice is published as Information (golem-syntax ADR 0002)" $ do
        lspSeverity Notice @?= L.DiagnosticSeverity_Information
        lspSeverity Warning @?= L.DiagnosticSeverity_Warning
        lspSeverity Error @?= L.DiagnosticSeverity_Error,
      testCase "an info is published as Hint (docs/adr 0104)" $
        lspSeverity Info @?= L.DiagnosticSeverity_Hint,
      testCase "the infos of silence-info are not published, the others are (docs/adr 0104)" $ do
        let sp = SrcSpan (FileId 0) 0 1
            i1 = infoDiagnostic "G07047" sp "i1"
            i2 = infoDiagnostic "G07048" sp "i2"
            n = notice "G07047" sp "n"
            n2 = notice "G02063" sp "n2"
            e = diagnostic "G01001" Error sp "e"
        publishable (Set.singleton (DiagnosticCode "G02063")) (Set.singleton (DiagnosticCode "G07047")) [i1, i2, n, n2, e] @?= [i2, n, e],
      testCase "the notices of silence-notices are not published, the others are (golem-syntax ADR 0002)" $ withSystemTempDirectory "golem-lsp" $ \tmp -> do
        let manifest = TE.encodeUtf8 (manifestToml testManifest {tmTitle = "LSP", tmLanguage = "en"})
            codes ws = [(c, diagSeverity d) | d <- concat (Map.elems (diagnosticsFor ws)), let DiagnosticCode c = diagCode d]
        BS.writeFile (tmp </> "a.gm") "[tcy: 10]\n\n@number 1\n# A\n"
        BS.writeFile (tmp </> "manifest.toml") manifest
        ws0 <- openWorkspace tmp
        codes ws0 @?= [("G02063", Notice), ("G04007", Notice), ("G03023", Notice)]
        BS.writeFile (tmp </> "manifest.toml") (manifest <> "\n[diagnostics]\nsilence-notices = [\"G02063\"]\n")
        ws1 <- openWorkspace tmp
        codes ws1 @?= [("G04007", Notice), ("G03023", Notice)],
      testCase "completion: the keys of meta and the roles of the manifest (docs/adr ADR 0033)" $ withSystemTempDirectory "golem-lsp" $ \tmp -> do
        let manifest = TE.encodeUtf8 (manifestToml testManifest {tmTitle = "LSP", tmExtra = "\n[[metadata.creators]]\nname = \"A\"\nrole = \"author\"\n\n[[metadata.contributors]]\nname = \"B\"\nrole = \"cover-designer\"\n\n[[metadata.printings]]\nedition = 1\nprinting = 1\ndate = 2026-10-16\n"})
            src = "[= meta.]\n\n[= join(meta.roles., \"、\")]\n" :: Text
        BS.writeFile (tmp </> "a.gm") (TE.encodeUtf8 src)
        BS.writeFile (tmp </> "manifest.toml") manifest
        ws <- openWorkspace tmp
        let names o = map cmpLabel (completions ws "a.gm" o)
        names (offsetIn src "[= meta." 8) @?= ["creators", "date", "id", "language", "printing", "printings", "roles", "title"]
        names (offsetIn src "meta.roles." 11) @?= ["author", "cover_designer"],
      testCase "completion: the keys of [vars] after vars. and of its tables (docs/adr/0185)" $ withSystemTempDirectory "golem-lsp" $ \tmp -> do
        let manifest = TE.encodeUtf8 (manifestToml testManifest {tmTitle = "LSP"}) <> "\n[vars]\nproduct = \"Golem\"\nversion = \"0.1.0\"\n\n[vars.author]\nshort = \"tett23\"\nfullName = \"T\"\n"
            src = "[= vars.]\n\n[= vars.author.]\n" :: Text
        BS.writeFile (tmp </> "a.gm") (TE.encodeUtf8 src)
        BS.writeFile (tmp </> "manifest.toml") manifest
        ws <- openWorkspace tmp
        let names o = map cmpLabel (completions ws "a.gm" o)
        names (offsetIn src "[= vars." 8) @?= ["author", "product", "version"]
        names (offsetIn src "vars.author." 12) @?= ["fullName", "short"],
      testCase "G05001 is not reported for the newlines of the line style (docs/adr ADR 0013)" $ withSystemTempDirectory "golem-lsp" $ \tmp -> do
        let manifest = TE.encodeUtf8 (manifestToml testManifest {tmTitle = "LSP", tmLanguage = "en"})
            g05001 ws = [c | d <- fromMaybe [] (Map.lookup "a.gm" (diagnosticsFor ws)), let DiagnosticCode c = diagCode d, c == "G05001"]
        BS.writeFile (tmp </> "a.gm") "Full fathom\nfive\n"
        BS.writeFile (tmp </> "manifest.toml") manifest
        ws0 <- openWorkspace tmp
        g05001 ws0 @?= ["G05001"]
        BS.writeFile (tmp </> "manifest.toml") (TE.encodeUtf8 (manifestToml testManifest {tmTitle = "LSP", tmLanguage = "en", tmSource = Just "line"}))
        ws1 <- openWorkspace tmp
        assertBool "evaluated" (isJust (wsEvaluated ws1))
        g05001 ws1 @?= [],
      testCase "only changes to headings, labels or exports re-evaluate the project" $ do
        ws0 <- openWorkspace root
        let n0 = wsFullEvaluations ws0
        ws1 <- updateFile ws0 "b.gm" "@label second\n# 次の章\n\n[ref-title intro]と[ref-page intro]を読む。\n"
        wsFullEvaluations ws1 @?= n0
        ws2 <- updateFile ws1 "b.gm" "@label second\n# 別の題\n\n[ref-title intro]と[ref-page intro]を読む。\n"
        wsFullEvaluations ws2 @?= n0 + 1
        ws3 <- updateFile ws2 "common/values.gm" "@set version = \"2.0\"\n"
        wsFullEvaluations ws3 @?= n0 + 2
        hover ws3 "a.gm" (at ws3 "a.gm" "values.version" 2) @?= Just "2.0",
      testCase "hover: S0 values, S1 values, and page numbers left to S2" $ do
        ws <- openWorkspace root
        hover ws "a.gm" (at ws "a.gm" "1 + 2" 0) @?= Just "3"
        hover ws "a.gm" (at ws "a.gm" "doc.chapters" 0) @?= Just "2"
        fmap (T.isInfixOf "S2") (hover ws "b.gm" (at ws "b.gm" "[ref-page" 2)) @?= Just True,
      testCase "outline and formatting" $ do
        ws0 <- openWorkspace root
        map (\o -> (olTitle o, map olTitle (olChildren o))) (outline ws0 "a.gm") @?= [("はじめに", ["節"])]
        ws <- updateFile ws0 "b.gm" "@label second\n# 次の章\n\n\n\n[ref-title   intro]と[ref-page intro]を見る。\n"
        formatting ws "b.gm" @?= Just "@label second\n# 次の章\n\n[ref-title intro]と[ref-page intro]を見る。\n",
      -- golem-parser ADR 0010
      testCase "outline: an escaped character is the character, without the backslash" $ do
        ws0 <- openWorkspace root
        ws <- updateFile ws0 "b.gm" "# a\\[b\n"
        map olTitle (outline ws "b.gm") @?= ["a[b"],
      testCase "outline: the headings of levels 4 to 6 are children of their parents (docs/adr/0188)" $ do
        ws0 <- openWorkspace root
        ws <- updateFile ws0 "b.gm" "# 一\n\n## 二\n\n### 三\n\n#### 四\n\n##### 五\n\n###### 六\n\n#### 四の二\n"
        let tree o = olTitle o <> foldMap (\c -> "(" <> tree c <> ")") (olChildren o)
        map tree (outline ws "b.gm") @?= ["一(二(三(四(五(六)))(四の二)))"],
      testCase "UTF-8 and UTF-16 positions on a line with Japanese and a 4-byte character" $ do
        ws <- openWorkspace root
        let src = textOf ws "a.gm"
            li = mkLineIndex src
            off = offsetIn src "[ref-number" 0
            LineCol l _ = toLineCol Utf8 li off
            lineStart = off - lcColumn (toLineCol Utf8 li off)
            prefix = TE.decodeUtf8 (BS.take (off - lineStart) (BS.drop lineStart (TE.encodeUtf8 src)))
        lcColumn (toLineCol Utf8 li off) @?= BS.length (TE.encodeUtf8 prefix)
        lcColumn (toLineCol Utf16 li off) @?= T.length prefix + 1 -- the emoji is a surrogate pair
        fromLineCol Utf8 li (LineCol l (lcColumn (toLineCol Utf8 li off))) @?= Just off
        fromLineCol Utf16 li (LineCol l (lcColumn (toLineCol Utf16 li off))) @?= Just off
        fromLineCol Utf16 li (LineCol l (lcColumn (toLineCol Utf16 li off) - 1)) @?= Nothing, -- inside the pair
      testCase "columns past the line end clamp to the line end (ADR 0003)" $ do
        let li = mkLineIndex "漢字\nab"
        fromLineCol Utf8 li (LineCol 0 7) @?= Just 6
        fromLineCol Utf8 li (LineCol 0 1000) @?= Just 6
        fromLineCol Utf16 li (LineCol 0 3) @?= Just 6
        fromLineCol Utf16 li (LineCol 0 1000) @?= Just 6
        fromLineCol Utf16 li (LineCol 0 2) @?= Just 6
        fromLineCol Utf8 li (LineCol 1 5) @?= Just 9
        fromLineCol Utf8 li (LineCol 2 0) @?= Nothing
        fromLineCol Utf16 li (LineCol 2 0) @?= Nothing
        fromLineCol Utf8 li (LineCol 0 1) @?= Nothing
        let emoji = mkLineIndex "😀a"
        fromLineCol Utf16 emoji (LineCol 0 1) @?= Nothing
        fromLineCol Utf16 emoji (LineCol 0 9) @?= Just 5,
      testProperty "a converted position lies within its line; only a position off the lines or inside a character has none (ADR 0003)" $ property $ do
        t <- forAll genText
        enc <- forAll (Gen.element [Utf8, Utf16])
        let li = mkLineIndex t
        l <- forAll (Gen.int (Range.linear (-1) (lineCount li)))
        c <- forAll (Gen.int (Range.linear 0 40))
        case fromLineCol enc li (LineCol l c) of
          Nothing -> do
            -- the columns between characters, counted from the text of the line (docs/adr/0066)
            let cols = characterBoundaries enc (T.splitOn "\n" t !! l)
            annotateShow cols
            H.assert (l < 0 || l >= lineCount li || (c < last cols && c `notElem` cols))
          Just o -> do
            let start = fromLineCol enc li (LineCol l 0)
            H.assert (maybe False (<= o) start)
            H.assert (maybe False (o <=) (lineEndOffset li l)),
      -- the oracle is independent of fromLineCol: the line end past the
      -- width, and within it the column back from the offset (docs/adr/0065)
      testProperty "past the line, fromLineCol is the line end; within it, the column comes back (ADR 0003)" $ property $ do
        t <- forAll genText
        enc <- forAll (Gen.element [Utf8, Utf16])
        let li = mkLineIndex t
        l <- forAll (Gen.int (Range.linear 0 (lineCount li - 1)))
        let end = fromMaybe 0 (lineEndOffset li l)
            width = lcColumn (toLineCol enc li end)
        c <- forAll (Gen.int (Range.linear 0 (width + 5)))
        case fromLineCol enc li (LineCol l c) of
          Just o
            | c > width -> o === end
            | otherwise -> toLineCol enc li o === LineCol l c
          Nothing -> H.assert (c <= width),
      testCase "the workspace keeps a line index per file and follows edits (ADR 0002)" $ do
        ws0 <- openWorkspace root
        lineCount (lineIndexOf ws0 "a.gm") @?= lineCount (mkLineIndex (textOf ws0 "a.gm"))
        ws <- updateFile ws0 "b.gm" "@label second\n# 次の章\n\n\n[ref-title intro]\n"
        lineCount (lineIndexOf ws "b.gm") @?= 6
        offsetToUtf8LineCol (lineIndexOf ws "b.gm") (offsetIn (textOf ws "b.gm") "intro" 0) @?= LineCol 4 11
        lineCount (lineIndexOf ws "nosuch.gm") @?= 1,
      testCase "the server prefers UTF-8 positions and falls back to UTF-16 (ADR 0002)" $ do
        chooseEncoding Nothing @?= Utf16
        chooseEncoding (Just []) @?= Utf16
        chooseEncoding (Just [L.PositionEncodingKind_UTF16]) @?= Utf16
        chooseEncoding (Just [L.PositionEncodingKind_UTF32]) @?= Utf16
        chooseEncoding (Just [L.PositionEncodingKind_UTF8]) @?= Utf8
        chooseEncoding (Just [L.PositionEncodingKind_UTF16, L.PositionEncodingKind_UTF8]) @?= Utf8
        encodingKind Utf8 @?= L.PositionEncodingKind_UTF8
        encodingKind Utf16 @?= L.PositionEncodingKind_UTF16,
      testCase "only the matching initialize response gets its positionEncoding replaced (ADR 0002)" $ do
        let resp = "{\"jsonrpc\":\"2.0\",\"id\":1,\"result\":{\"capabilities\":{\"positionEncoding\":\"utf-16\",\"hoverProvider\":true},\"serverInfo\":{\"name\":\"x\"}}}"
            expected = "{\"jsonrpc\":\"2.0\",\"id\":1,\"result\":{\"capabilities\":{\"positionEncoding\":\"utf-8\",\"experimental\":{\"golem\":{\"planFileMove\":1,\"planMovedReferences\":1,\"multiRoot\":1}},\"hoverProvider\":true},\"serverInfo\":{\"name\":\"x\"}}}"
            decode = J.decode :: BL.ByteString -> Maybe J.Value
        (decode =<< rewriteInitializeResponse MoveV1 noTypesetters (M.IdInt 1) Utf8 resp) @?= decode expected
        rewriteInitializeResponse MoveV1 noTypesetters (M.IdInt 2) Utf8 resp @?= Nothing
        rewriteInitializeResponse MoveV1 noTypesetters (M.IdInt 1) Utf8 "{\"jsonrpc\":\"2.0\",\"method\":\"window/logMessage\",\"params\":{\"type\":3,\"message\":\"m\"}}" @?= Nothing
        rewriteInitializeResponse MoveV1 noTypesetters (M.IdInt 1) Utf8 "{\"jsonrpc\":\"2.0\",\"id\":1,\"error\":{\"code\":-32600,\"message\":\"m\"}}" @?= Nothing,
      withResource (session utf16Session) (const (pure ())) $ \s16 ->
        withResource (session utf8Session) (const (pure ())) $ \s8 ->
          testGroup
            "protocol"
            [ goldenVsString "protocol: hover, definition, symbols, diagnostics" "test/golden/protocol.txt" (render <$> s16),
              goldenVsString "protocol in utf-8 (ADR 0002)" "test/golden/protocol-utf8.txt" (render <$> s8),
              testCase "utf-8 columns of a diagnostic exceed utf-16 by the emoji's 2 units (ADR 0002)" $ do
                r16 <- s16
                r8 <- s8
                map (+ 2) (srMissingLabelColumns r16) @?= srMissingLabelColumns r8
                assertBool "has a G04003" (not (null (srMissingLabelColumns r8))),
              testCase "utf-8 hover inside a character returns null (ADR 0002)" $ do
                r8 <- s8
                srInsideHover r8 @?= Just Nothing,
              testCase "completion past the line end clamps to the line end (ADR 0003)" $ do
                r16 <- s16
                r8 <- s8
                srClampCompletions r16 @?= (["accent"], ["accent"])
                srClampCompletions r8 @?= (["accent"], ["accent"]),
              testCase "hover past the line end equals hover at the line end (ADR 0003)" $ do
                r16 <- s16
                r8 <- s8
                uncurry (@?=) (srClampHover r16)
                uncurry (@?=) (srClampHover r8)
            ],
      editingTests,
      functionsLspTests,
      setRenameTests,
      aliasLspTests,
      tableWatchTests,
      conflictTests,
      sheetPdfTests,
      bookPdfTests,
      scheduleTests,
      sheetFirstTests,
      staleS1Tests,
      standaloneEmetTests,
      publishTests,
      semanticTokensTests,
      inlayHintTests,
      tomlTests
    ]

data SessionSpec = SessionSpec
  { ssEncodings :: [L.PositionEncodingKind],
    ssHover :: L.Position,
    ssDefinition :: L.Position,
    ssInside :: Maybe L.Position
  }

-- | Positions on a.gm line 5, which has Japanese and an emoji before them.
utf16Session, utf8Session :: SessionSpec
utf16Session = SessionSpec [L.PositionEncodingKind_UTF16] (L.Position 5 18) (L.Position 5 75) Nothing
utf8Session = SessionSpec [L.PositionEncodingKind_UTF8, L.PositionEncodingKind_UTF16] (L.Position 5 22) (L.Position 5 97) (Just (L.Position 5 1))

data SessionResult = SessionResult
  { srLines :: [String],
    srMissingLabelColumns :: [L.UInt],
    srInsideHover :: Maybe (Maybe Text),
    -- | completions on b.gm "[color " at the line end and at column 1000
    srClampCompletions :: ([Text], [Text]),
    -- | hover on a.gm line 5 at column 1000 and at the line end
    srClampHover :: (Maybe Text, Maybe Text)
  }

render :: SessionResult -> BL.ByteString
render r = BL.fromStrict (TE.encodeUtf8 (T.pack (unlines (srLines r))))

withEncodings :: [L.PositionEncodingKind] -> L.ClientCapabilities -> L.ClientCapabilities
withEncodings encs (L.ClientCapabilities w t n win gen ex) =
  let L.GeneralClientCapabilities st re md _ = fromMaybe (L.GeneralClientCapabilities Nothing Nothing Nothing Nothing) gen
   in L.ClientCapabilities w t n win (Just (L.GeneralClientCapabilities st re md (Just encs))) ex

-- | A client session against the server over pipes.
session :: SessionSpec -> IO SessionResult
session spec = do
  absRoot <- makeAbsolute root
  aSource <- TE.decodeUtf8 <$> BS.readFile (root </> "a.gm")
  (serverIn, clientOut) <- createPipe
  (clientIn, serverOut) <- createPipe
  void (forkIO (void (runGolemLspWithHandles (const (pure Nothing)) noTypesetters serverIn serverOut)))
  r <- LT.runSessionWithHandles clientOut clientIn LT.defaultConfig (withEncodings (ssEncodings spec) LT.fullLatestClientCaps) absRoot $ do
    initResp <- LT.initializeResponse
    doc <- LT.openDoc "a.gm" "golem"
    h <- LT.getHover doc (ssHover spec)
    inside <- traverse (fmap (fmap hoverText) . LT.getHover doc) (ssInside spec)
    let line5 = T.lines aSource !! 5
        line5End
          | L.PositionEncodingKind_UTF8 `elem` ssEncodings spec = BS.length (TE.encodeUtf8 line5)
          | otherwise = T.length line5 + T.count "😀" line5
    farHover <- fmap hoverText <$> LT.getHover doc (L.Position 5 1000)
    endHover <- fmap hoverText <$> LT.getHover doc (L.Position 5 (fromIntegral line5End))
    defs <- LT.getDefinitions doc (ssDefinition spec)
    syms <- LT.getDocumentSymbols doc
    refs <- LT.getReferences doc (L.Position 2 8) True
    LT.changeDoc doc [L.TextDocumentContentChangeEvent (L.InR (L.TextDocumentContentChangeWholeDocument "# 見出し\n\n😀[strong: 閉じない\n"))]
    diags <- LT.waitForDiagnosticsSource "golem"
    LT.changeDoc doc [L.TextDocumentContentChangeEvent (L.InR (L.TextDocumentContentChangeWholeDocument "😀[ref-title nosuch]\n"))]
    missing <- missingLabel (absRoot </> "a.gm")
    bdoc <- LT.openDoc "b.gm" "golem"
    LT.changeDoc bdoc [L.TextDocumentContentChangeEvent (L.InR (L.TextDocumentContentChangeWholeDocument "[color \n"))]
    _ <- errorsFor (absRoot </> "b.gm")
    atEnd <- completionLabels <$> LT.getCompletions bdoc (L.Position 0 7)
    far <- completionLabels <$> LT.getCompletions bdoc (L.Position 0 1000)
    -- style.toml, on a line after Japanese and with Japanese before the cursor (docs/adr ADR 0169)
    let tomlLine = "page = { size = \"四六判\", binding = "
        tomlColumn
          | L.PositionEncodingKind_UTF8 `elem` ssEncodings spec = BS.length (TE.encodeUtf8 tomlLine)
          | otherwise = T.length tomlLine
    sdoc <- LT.openDoc "style.toml" "toml"
    LT.changeDoc sdoc [L.TextDocumentContentChangeEvent (L.InR (L.TextDocumentContentChangeWholeDocument ("# 日本語のコメント😀\n" <> tomlLine)))]
    tomlItems <- completionLabels <$> LT.getCompletions sdoc (L.Position 1 (fromIntegral tomlColumn))
    pure
      SessionResult
        { srLines =
            [ "diagnostics: " <> show [(d ^. diagRange, d ^. diagCode) | d <- diags],
              "codeDescription: " <> show [fmap (\(L.CodeDescription (L.Uri u)) -> u) (d ^. diagCodeDescription) | d <- diags],
              "hover: " <> show (fmap hoverText h),
              "definition: " <> show (defTargets absRoot defs),
              "symbols: " <> concat [T.unpack n <> "(" <> T.unpack (T.intercalate "," cs) <> ")" | (n, cs) <- symbolNames syms],
              "positionEncoding: " <> show (positionEncoding initResp),
              "references: " <> show [(fmap (drop (length absRoot + 1)) (L.uriToFilePath u), rng) | L.Location u rng <- refs],
              "missing label: " <> show [(d ^. diagRange, d ^. diagCode) | d <- missing],
              "style.toml completion: " <> show tomlItems
            ]
              <> maybe [] (\i -> ["hover inside a character: " <> show i]) inside,
          srMissingLabelColumns = [c | d <- missing, let L.Range (L.Position _ c) _ = d ^. diagRange],
          srInsideHover = inside,
          srClampCompletions = (atEnd, far),
          srClampHover = (farHover, endHover)
        }
  hClose clientOut
  pure r
  where
    (^.) x f = f x
    diagRange (L.Diagnostic rng _ _ _ _ _ _ _ _) = rng
    diagCode (L.Diagnostic _ _ c _ _ _ _ _ _) = c
    diagCodeDescription (L.Diagnostic _ _ _ cd _ _ _ _ _) = cd
    startLine d = let L.Range (L.Position l _) _ = diagRange d in l
    hoverText (L.Hover (L.InL (L.MarkupContent _ t)) _) = t
    hoverText _ = ""
    positionEncoding (M.TResponseMessage _ _ res) = case res of
      Right (L.InitializeResult (L.ServerCapabilities pe _ _ _ _ _ _ _ _ _ _ _ _ _ _ _ _ _ _ _ _ _ _ _ _ _ _ _ _ _ _ _ _ _ _) _) -> pe
      Left _ -> Nothing
    defTargets absRoot = \case
      L.InR (L.InL links) -> [(fmap (drop (length absRoot + 1)) (L.uriToFilePath u), rng) | L.DefinitionLink (L.LocationLink _ u rng _) <- links]
      _ -> []
    symbolNames = \case
      Right ds -> [(n, [c | L.DocumentSymbol c _ _ _ _ _ _ _ <- fromMaybe [] kids]) | L.DocumentSymbol n _ _ _ _ _ _ kids <- ds]
      Left _ -> []
    completionLabels = map (\(L.CompletionItem lbl _ _ _ _ _ _ _ _ _ _ _ _ _ _ _ _ _ _) -> lbl)
    -- the diagnostics of the one-line b.gm: published for it, with
    -- nothing on a later line left over from its previous content
    errorsFor :: FilePath -> LT.Session [L.Diagnostic]
    errorsFor path = do
      msg <- LT.anyMessage
      case msg of
        M.FromServerMess M.SMethod_TextDocumentPublishDiagnostics (M.TNotificationMessage _ _ (L.PublishDiagnosticsParams u _ ds))
          | L.uriToFilePath u == Just path,
            all ((== 0) . startLine) ds ->
              pure ds
        _ -> errorsFor path
    -- the G04003 diagnostics published for the given file
    missingLabel :: FilePath -> LT.Session [L.Diagnostic]
    missingLabel path = do
      msg <- LT.anyMessage
      case msg of
        M.FromServerMess M.SMethod_TextDocumentPublishDiagnostics (M.TNotificationMessage _ _ (L.PublishDiagnosticsParams u _ ds))
          | L.uriToFilePath u == Just path,
            found@(_ : _) <- [d | d <- ds, diagCode d == Just (L.InR "G04003")] ->
              pure found
        _ -> missingLabel path

{- | The LSP fixture with the identity plugin of golem-plugin's tests
declared, locked and cached (docs/adr ADR 0031).
-}
withIdentityPlugin :: (FilePath -> IO a) -> IO a
withIdentityPlugin k = withSystemTempDirectory "golem-lsp-plugin" $ \tmp -> do
  let copyDir from to = do
        createDirectoryIfMissing True to
        entries <- listDirectory from
        mapM_ (\e -> doesDirectoryExist (from </> e) >>= \d -> if d then copyDir (from </> e) (to </> e) else copyFile (from </> e) (to </> e)) entries
  copyDir root tmp
  BS.appendFile (tmp </> "manifest.toml") "\n[plugins.identity]\nurl = \"https://example.com/identity.wasm\"\n"
  src <- TIO.readFile "../golem-plugin/test/plugins/identity.wat"
  wasm <- watToWasm src >>= either (assertFailure . T.unpack) pure
  withEnv "XDG_CACHE_HOME" (tmp </> "cache") $ do
    cache <- defaultCacheDir
    r <- lockPlugins (\u -> pure (if u == "https://example.com/identity.wasm" then Right wasm else Left "404")) cache (Map.fromList [("identity", "https://example.com/identity.wasm")])
    either (assertFailure . show) (TIO.writeFile (tmp </> "plugins.lock") . renderLock) r
    k tmp
