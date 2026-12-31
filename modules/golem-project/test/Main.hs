module Main (main) where

import Bibliography0475RoundtripSpec qualified
import BibliographyRequirementsSpec qualified
import BibliographyStyleSpec qualified
import BookFiltersSpec qualified
import ColophonSpec qualified
import ColumnSetsSpec qualified
import Control.Exception (evaluate)
import Control.Monad (forM_, void)
import Data.Bifunctor (bimap, first)
import Data.ByteString qualified as BS
import Data.Either (fromLeft)
import Data.List (sort)
import Data.List.NonEmpty (NonEmpty (..))
import Data.List.NonEmpty qualified as NE
import Data.Map.Strict qualified as Map
import Data.Maybe (fromMaybe, isJust)
import Data.Ratio ((%))
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Data.Text.IO qualified as TIO
import DiagnosticSplitSpec qualified
import DieSpec qualified
import FeaturesSpec qualified
import FilesSpec qualified
import FitCharactersSpec qualified
import FoldsSpec qualified
import FontLicensesSpec qualified
import FrameImagesSpec qualified
import FrameLinksSpec qualified
import FramesSpec qualified
import FunctionsSpec qualified
import GalleySettingsSpec qualified
import GenericFontsSpec qualified
import Golem.Length (Sp (..))
import Golem.Length qualified as L
import Golem.Numerals.Format (MarkFormat (..))
import Golem.Numerals.ListMarkers (ListNumberStyle (..), NumberFormat (..))
import Golem.Numerals.Notation (arabic, asterisksNotation, circledNotation, kanjiNotation, lowerAlphaNotation, notationName, noteSymbolsNotation)
import Golem.Numerals.Numbering (NoteNumbering (..))
import Golem.Parser (noDelimiters, parseAst)
import Golem.Parser.SourceSettings
import Golem.Project hiding (loadProject)
import Golem.Project qualified as P
import Golem.Project.Files (diskFiles)
import Golem.Project.Paths
import Golem.Project.Style.Checks (parseStyle, styleNotices)
import Golem.Project.Style.Fonts (fontFiles, fontHashDiagnostics, loadStyle)
import Golem.Project.Style.Local (LocalStyles (..), LocalValue (..), StyleKind (..), charStyleKeys, checkLocalRegexStyles, checkLocalStyles, localRegexStyleDef, localStyleDef, localStyleDefWithValues, noLocalStyles, paraStyleKeys, regexStyleKeys, withLocalStyles)
import Golem.Project.Style.Read (alignValues, kentenShapeNames)
import Golem.Project.Style.Resolve (charStyleBackground, layoutValueSites, paraRules)
import Golem.Project.Style.Types (AkiRuleDef (..), AkiSetDef (..), BoxSide (..), CaptionPosition (..), CharBox (..), CharStyleDef (..), CodeStyle (..), Composition (..), Dim (..), FontRole (..), Halftone (..), HalftonePlate (..), HeadForm (..), HeadPick (..), HeadingBlockAlign (..), HeadingStyle (..), HiddenFolio (..), HiddenFolioPages (..), IndexStyle (..), Kerning (..), LineAdjustment (..), LineBreaks (..), ListStyle (..), MasterDef (..), MasterPlace (..), NotesPlacement (..), OpeningIndent (..), Page (..), PageBreakingMode (..), PageSize (..), ParaAlign (..), ParaStart (..), ParaStyleDef (..), ParagraphPitch (..), ProcessInk (..), PunctuationWidth (..), RegexStyleDef (..), RubyStyleDef (..), RuleSpec (..), RuleStyle (..), RunningContent (..), RunningHeadDef (..), RunningPart (..), RunningRef (..), SeparatorDef (..), SidenoteStyle (..), Style (..), Swatch (..), UnicodeFontRule (..), borderStyleName, captionZeroIndentKeys, charStyle, defaultCodeStyle, defaultStyle, endnoteStyle, hasBox, headingBoxDef, headingParaName, headingParaStyle, indexSectionHeadings, isCodeCharStyle, isUrlCharStyle, lineAdjustmentValues, noCharDef, noParaDef, noteStyleFor, openingIndentValues, pageSize, pageTrimSize, paraStartValues, paraStyle, parseAki, parseDim, parseRunningFormat, parseSignedDim)
import Golem.Syntax
import Golem.TestSupport.PackageDirectory (enterPackageDirectory)
import HyphenationExceptionsSpec qualified
import KeepPartsSpec qualified
import KinsokuSetsSpec qualified
import LinePitchWarningSpec qualified
import MasterPagesSpec qualified
import NamedPdfSpec qualified
import NaturalKeySpec qualified
import OutlinesSpec qualified
import OutputCharsSpec qualified
import ParagraphPitchSpec qualified
import PathDataSpec qualified
import PathsSpec qualified
import PositionSpec qualified
import ProductionSpec qualified
import PublicationSpec qualified
import QuotesSpec qualified
import SharedValuesSpec qualified
import SignedDimSpaceSpec qualified
import SinglePageSpec qualified
import StyleCauseCodesSpec qualified
import StylePositionSpec qualified
import StyleSchemaSpec qualified
import SuiteLockSpec qualified
import System.Directory (createDirectoryIfMissing, createFileLink)
import System.FilePath (takeDirectory, (</>))
import System.IO.Temp (withSystemTempDirectory)
import System.Timeout (timeout)
import TableStylesSpec qualified
import Test.Tasty
import Test.Tasty.HUnit
import TitleFormatSpec qualified
import TomlMessageSpec qualified
import UnderlineSpec qualified
import VarsSpec qualified

main :: IO ()
main = enterPackageDirectory >> defaultMain tests

-- | The diagnostics of a failed load, without the sources (golem-project ADR 0006).
loadProject :: FilePath -> IO (Either [Diagnostic] Project)
loadProject = fmap (first pfDiagnostics) . P.loadProject

{- | A TOML document that is one rule spec, read by the product's 'FromValue'
instance of 'RuleSpec'; errors are G03006 (root ADR 0495 I3).
-}
parseRuleSpec :: FileId -> Text -> Either [Diagnostic] RuleSpec
parseRuleSpec = decodeStrictBy "G03006" (const "G03006")

manifest :: [Text] -> Text
manifest chapters =
  T.unlines
    [ "chapters = [" <> T.intercalate ", " chapters <> "]",
      "",
      "[metadata]",
      "id = \"urn:uuid:00000000-0000-4000-8000-000000000000\"",
      "title = \"テスト\"",
      "language = \"ja\"",
      "date = 2026-10-11",
      "",
      "[targets.html]"
    ]

withProject :: [(FilePath, Text)] -> (FilePath -> IO a) -> IO a
withProject files act = withSystemTempDirectory "golem" $ \root -> do
  mapM_ (\(p, c) -> createDirectoryIfMissing True (takeDirectory (root </> p)) >> TIO.writeFile (root </> p) c) files
  act root

-- | The manifest with a [source] table (and other text) after it.
manifestWith :: [Text] -> Text -> Text
manifestWith chapters extra = manifest chapters <> "\n" <> extra

-- | The separator of each file of the project, by path.
separators :: Project -> [(FilePath, ParagraphSeparator)]
separators p =
  [ (path, ssParagraphSeparator s)
  | (fid, s) <- Map.toList (projectSourceSettings p),
    Just path <- [lookupPath fid (projectFiles p)]
  ]

languageTests :: TestTree
languageTests =
  testGroup
    "manifest language (Golem ADR 0324)"
    [ testCase "L1: reject each malformed tag once" $
        forM_ ["", "x", "ja_JP", "ja-"] $ \tag ->
          codes (parse tag "") @?= ["G03119"],
      testCase "L1: schema errors precede language validation" $
        codes (parse "ja_JP" "bogus = 1\n") @?= ["G03136"],
      testCase "L3: preserve the spelling of every accepted tag" $
        forM_ ["ja", "ja-JP", "JA-jp", "i-klingon", "en-US", "JP", "US", "DE", "de", "jbo", "sl-rozaj", "ja-x-my-dialect", "x-local"] $ \tag ->
          fmap (mdLanguage . manifestMetadata) (parse tag "") @?= Right tag
    ]
  where
    parse tag extra =
      parseManifest (FileId 0) $
        T.replace "language = \"ja\"" (extra <> "language = \"" <> tag <> "\"") (manifest ["\"a.gm\""])

sourceTests :: TestTree
sourceTests =
  testGroup
    "[source] (docs/adr ADR 0013)"
    [ testCase "without [source] the settings are the default" $
        withProject [("manifest.toml", manifest ["\"a.gm\""]), ("a.gm", "")] $ \root -> do
          r <- loadProject root
          case r of
            Left ds -> assertFailure (show ds)
            Right p -> do
              manifestSource (projectManifest p) @?= defaultSourceSettings
              separators p @?= [("a.gm", LineSeparated)]
              ssParagraphSeparator (manifestSource (projectManifest p)) @?= LineSeparated
              manifestParagraphSeparatorWritten (projectManifest p) @?= False,
      testCase "paragraph-separator = \"line\" is read" $
        withProject [("manifest.toml", manifestWith ["\"a.gm\""] "[source]\nparagraph-separator = \"line\"\n"), ("a.gm", "")] $ \root -> do
          r <- loadProject root
          case r of
            Left ds -> assertFailure (show ds)
            Right p -> do
              ssParagraphSeparator (manifestSource (projectManifest p)) @?= LineSeparated
              manifestParagraphSeparatorWritten (projectManifest p) @?= True,
      testCase "paragraph-separator = \"blank-line\" is read (docs/adr/0193)" $
        withProject [("manifest.toml", manifestWith ["\"a.gm\""] "[source]\nparagraph-separator = \"blank-line\"\n"), ("a.gm", "")] $ \root -> do
          r <- loadProject root
          case r of
            Left ds -> assertFailure (show ds)
            Right p -> do
              ssParagraphSeparator (manifestSource (projectManifest p)) @?= BlankLineSeparated
              separators p @?= [("a.gm", BlankLineSeparated)]
              manifestParagraphSeparatorWritten (projectManifest p) @?= True,
      testCase "a chapter entry alone does not write [source] (docs/adr/0193)" $
        withProject [("manifest.toml", manifest ["{ file = \"a.gm\", paragraph-separator = \"blank-line\" }"]), ("a.gm", "")] $ \root -> do
          r <- loadProject root
          case r of
            Left ds -> assertFailure (show ds)
            Right p -> do
              separators p @?= [("a.gm", BlankLineSeparated)]
              manifestParagraphSeparatorWritten (projectManifest p) @?= False,
      testCase "an invalid value is G03001 and an unknown key G03136 (root ADR 0547)" $ do
        withProject [("manifest.toml", manifestWith ["\"a.gm\""] "[source]\nparagraph-separator = \"lines\"\n"), ("a.gm", "")] $ \root ->
          loadProject root >>= (@?= ["G03001"]) . codes
        withProject [("manifest.toml", manifestWith ["\"a.gm\""] "[source]\nparagraph-separators = \"line\"\n"), ("a.gm", "")] $ \root ->
          loadProject root >>= (@?= ["G03136"]) . codes
        withProject [("manifest.toml", manifest ["{ file = \"a.gm\", paragraph-separator = \"lines\" }"]), ("a.gm", "")] $ \root ->
          loadProject root >>= (@?= ["G03001"]) . codes
        withProject [("manifest.toml", manifest ["{ file = \"a.gm\", unknown = \"x\" }"]), ("a.gm", "")] $ \root ->
          loadProject root >>= (@?= ["G03136"]) . codes,
      testCase "a chapter entry overrides [source]; imported files take [source]"
        $ withProject
          [ ("manifest.toml", manifestWith ["\"a.gm\"", "{ file = \"b.gm\", paragraph-separator = \"blank-line\" }"] "[source]\nparagraph-separator = \"line\"\n"),
            ("a.gm", "@import c.gm * as c\n"),
            ("b.gm", "@import c.gm * as c\n"),
            ("c.gm", "@set x = 1\n")
          ]
        $ \root -> do
          r <- loadProject root
          case r of
            Left ds -> assertFailure (show ds)
            Right p -> do
              separators p @?= [("a.gm", LineSeparated), ("b.gm", BlankLineSeparated), ("c.gm", LineSeparated)]
              map (\(_, m, es) -> (m, length es)) (chapterFiles (manifestChapters (projectManifest p))) @?= [(Nothing, 0), (Nothing, 1)],
      testCase "root ADR 0547 I2: the same file twice with different settings is G03139" $ do
        withProject [("manifest.toml", manifest ["\"a.gm\"", "{ file = \"a.gm\", paragraph-separator = \"blank-line\" }"]), ("a.gm", "")] $ \root ->
          loadProject root >>= (@?= ["G03139"]) . codes
        withProject [("manifest.toml", manifest ["\"a.gm\"", "{ file = \"a.gm\", paragraph-separator = \"line\" }"]), ("a.gm", "")] $ \root ->
          loadProject root >>= (@?= []) . codes
    ]

-- | [diagnostics] silence-notices of the manifest (golem-syntax ADR 0002).
silenceTests :: TestTree
silenceTests =
  testGroup
    "[diagnostics] silence-notices (golem-syntax ADR 0002)"
    [ testCase "the codes of notices are read" $
        fmap manifestSilencedNotices (parse "[diagnostics]\nsilence-notices = [\"G02062\"]\n") @?= Right (Set.fromList [DiagnosticCode "G02062"]),
      testCase "root ADR 0401: the retention notice G07133 can be silenced" $
        fmap manifestSilencedNotices (parse "[diagnostics]\nsilence-notices = [\"G07133\"]\n") @?= Right (Set.fromList [DiagnosticCode "G07133"]),
      testCase "the notice of .emet E02109 is read (docs/adr/0160)" $
        fmap manifestSilencedNotices (parse "[diagnostics]\nsilence-notices = [\"E02109\"]\n") @?= Right (Set.fromList [DiagnosticCode "E02109"]),
      testCase "ADR 0344 I4: retired notice codes are not accepted in silence-notices" $
        mapM_
          (\code -> codes (parse ("[diagnostics]\nsilence-notices = [\"" <> code <> "\"]\n")) @?= ["G03024"])
          ["G03114", "G03115", "G03116", "G03117"],
      testCase "without [diagnostics] and with an empty array nothing is silenced" $ do
        fmap manifestSilencedNotices (parse "") @?= Right Set.empty
        fmap manifestSilencedNotices (parse "[diagnostics]\nsilence-notices = []\n") @?= Right Set.empty,
      testCase "root ADR 0547 I2: a code that is no notice is G03024, and no code G03158, at the element" $
        mapM_
          ( \(c, code) -> do
              let extra = "[diagnostics]\nsilence-notices = [\"G02062\", \"" <> c <> "\"]\n"
                  src = manifestWith ["\"a.gm\""] extra
                  at = BS.length (TE.encodeUtf8 (fst (T.breakOn ("\"" <> c <> "\"") src)))
              case parseManifest (FileId 0) src of
                Left [d] -> (diagCode d, spanStart (diagSpan d)) @?= (DiagnosticCode code, at)
                other -> assertFailure (T.unpack c <> ": " <> show (codes other))
          )
          [("G01001", "G03024"), ("G02005", "G03024"), ("G02048", "G03024"), ("G99999", "G03024"), ("G0262", "G03158"), ("all", "G03158"), ("g02062", "G03158")],
      testCase "root ADR 0547 I2: a code of four digits is G03158 with the form of a code (docs/adr 0061)" $
        case parse "[diagnostics]\nsilence-notices = [\"G0262\"]\n" of
          Left [d] -> do
            diagCode d @?= DiagnosticCode "G03158"
            assertBool (T.unpack (diagMessage d)) ("診断のコードは大文字の G か E の後に 5 桁の数字を続けて書きます: G0262" `T.isInfixOf` diagMessage d)
          other -> assertFailure (show (codes other)),
      testCase "root ADR 0547 I2: E and four digits, or a lower-case code, is G03158 naming G and E in upper case (docs/adr/0176)" $
        mapM_
          ( \(key, c) -> case parse ("[diagnostics]\n" <> key <> " = [\"" <> c <> "\"]\n") of
              Left [d] -> do
                diagCode d @?= DiagnosticCode "G03158"
                assertBool (T.unpack (diagMessage d)) (("診断のコードは大文字の G か E の後に 5 桁の数字を続けて書きます: " <> c) `T.isInfixOf` diagMessage d)
              other -> assertFailure (T.unpack c <> ": " <> show (codes other))
          )
          [("silence-notices", "E0210"), ("silence-notices", "e02109"), ("silence-info", "e05108")],
      testCase "E02109 in silence-notices and E05108 in silence-info are no errors (docs/adr/0176)" $ do
        fmap manifestSilencedNotices (parse "[diagnostics]\nsilence-notices = [\"E02109\"]\n") @?= Right (Set.fromList [DiagnosticCode "E02109"])
        fmap manifestSilencedInfo (parse "[diagnostics]\nsilence-info = [\"E05108\"]\n") @?= Right (Set.fromList [DiagnosticCode "E05108"]),
      testCase "root ADR 0547 I2: a string instead of an array is G03137" $
        codes (parse "[diagnostics]\nsilence-notices = \"all\"\n") @?= ["G03137"],
      testCase "root ADR 0547 I2: an unknown key of [diagnostics] is G03136" $
        codes (parse "[diagnostics]\nsilence-warnings = [\"G02005\"]\n") @?= ["G03136"],
      testCase "the code of an info in silence-notices is G03159 naming silence-info (docs/adr 0104, root ADR 0547)" $
        case parse "[diagnostics]\nsilence-notices = [\"G07047\"]\n" of
          Left [d] -> do
            (diagCode d, spanStart (diagSpan d)) @?= (DiagnosticCode "G03159", elementAt "[diagnostics]\nsilence-notices = [\"G07047\"]\n" "\"G07047\"")
            assertBool (T.unpack (diagMessage d)) ("抑制できるのはお知らせのコードだけです: G07047（情報のコードは silence-info に書きます）" `T.isInfixOf` diagMessage d)
          other -> assertFailure (show (codes other))
    ]
  where
    parse extra = parseManifest (FileId 0) (manifestWith ["\"a.gm\""] extra)
    elementAt extra c = len (fst (T.breakOn extra (manifestWith ["\"a.gm\""] extra))) + len (fst (T.breakOn c extra))
    len = BS.length . TE.encodeUtf8

-- | The data of a plugin in the manifest (docs/adr/0105).
pluginDataTests :: TestTree
pluginDataTests =
  testGroup
    "[plugins.<name>.data] (docs/adr/0105)"
    [ testCase "the names and paths of the data are read" $
        fmap (fmap pdData . Map.lookup "lk" . manifestPlugins) (parse "[plugins.lk]\nurl = \"https://example.com/lk.wasm\"\ndata = { table = \"data/words.tsv\", dict = \"d.bin\" }\n")
          @?= Right (Just (Map.fromList [("dict", "d.bin"), ("table", "data/words.tsv")])),
      testCase "without data a plugin has none" $
        fmap (fmap pdData . Map.lookup "lk" . manifestPlugins) (parse "[plugins.lk]\nurl = \"https://example.com/lk.wasm\"\n") @?= Right (Just Map.empty),
      testCase "root ADR 0547 I2: a path that is not a string is G03137" $
        codes (parse "[plugins.lk]\nurl = \"https://example.com/lk.wasm\"\ndata = { table = 1 }\n") @?= ["G03137"],
      testCase "root ADR 0784 I10: [syntax] is an unknown table, G03136" $
        codes (parse "[syntax]\nmath = true\n") @?= ["G03136"]
    ]
  where
    parse extra = parseManifest (FileId 0) (manifestWith ["\"a.gm\""] extra)

-- | page-numbering of the chapter entries (docs/adr/0260).
pageNumberingTests :: TestTree
pageNumberingTests =
  testGroup
    "page-numbering of the chapter entries (docs/adr/0260)"
    [ testCase "style and start are read, arabic as no notation, the spans at the values" $ do
        let src = manifest ["{ file = \"a.gm\", page-numbering = { style = \"lower-roman\" } }", "{ file = \"b.gm\", page-numbering = { style = \"arabic\", start = 1 } }", "\"c.gm\"", "[{ file = \"d.gm\", page-numbering = {} }]"]
            at t = BS.length (TE.encodeUtf8 (fst (T.breakOn t src)))
        case parseManifest (FileId 0) src of
          Left ds -> assertFailure (show ds)
          Right m -> do
            let ns = chapterNumberings (manifestChapters m)
            [(fmap notationName (pnNotation n), pnStart n) | Just n <- ns] @?= [(Just "lower-roman", Nothing), (Nothing, Just 1), (Nothing, Nothing)]
            map (fmap (spanStart . pnSpan)) ns @?= [Just (at "{ style = \"lower"), Just (at "{ style = \"arabic"), Nothing, Just (at "{} }")]
            map (fmap (spanStart . pnStyleSpan)) ns @?= [Just (at "\"lower-roman"), Just (at "\"arabic"), Nothing, Just (at "{} }")],
      testCase "a style that is no notation is G03121 at the style, naming the notations" $ do
        let src = manifest ["{ file = \"a.gm\", page-numbering = { style = \"roman\" } }"]
        case parseManifest (FileId 0) src of
          Left [d] -> do
            (diagCode d, spanStart (diagSpan d)) @?= (DiagnosticCode "G03121", BS.length (TE.encodeUtf8 (fst (T.breakOn "\"roman\"" src))))
            assertBool (T.unpack (diagMessage d)) ("page-numbering の style roman は数の表記の名前ではありません" `T.isPrefixOf` diagMessage d && "lower-roman" `T.isInfixOf` diagMessage d)
          other -> assertFailure (show (codes other)),
      testCase "a start of 0 is G03122 at the start, a negative start G02103" $ do
        let src = manifest ["{ file = \"a.gm\", page-numbering = { start = 0 } }"]
        case parseManifest (FileId 0) src of
          Left [d] -> (diagCode d, spanStart (diagSpan d)) @?= (DiagnosticCode "G03122", BS.length (TE.encodeUtf8 (fst (T.breakOn "0 }" src))))
          other -> assertFailure (show (codes other))
        codes (parseManifest (FileId 0) (manifest ["{ file = \"a.gm\", page-numbering = { start = -1 } }"])) @?= ["G02103"],
      testCase "root ADR 0547 I2: a start that is no integer, a style that is no string and a value that is no table are G03137, an unknown key G03136" $
        mapM_
          (\(v, c) -> (v, codes (parseManifest (FileId 0) (manifest ["{ file = \"a.gm\", page-numbering = " <> v <> " }"]))) @?= (v, [c]))
          [("{ start = \"1\" }", "G03137"), ("{ start = 1.5 }", "G03137"), ("{ prefix = \"A-\" }", "G03136"), ("{ style = 1 }", "G03137"), ("\"lower-roman\"", "G03137")],
      testCase "the same file twice with different page-numbering is G03123 at the second, the first related" $ do
        let src = manifest ["{ file = \"a.gm\", page-numbering = { style = \"lower-roman\" } }", "{ file = \"a.gm\", page-numbering = { start = 1 } }"]
            at t = BS.length (TE.encodeUtf8 (fst (T.breakOn t src)))
        withProject [("manifest.toml", src), ("a.gm", "")] $ \root ->
          loadProject root >>= \case
            Left ds -> [(diagCode d, spanStart (diagSpan d), map (spanStart . fst) (diagRelated d)) | d <- ds] @?= [(DiagnosticCode "G03123", at "{ start = 1", [at "{ style"])]
            Right _ -> assertFailure "loaded"
        withProject [("manifest.toml", manifest ["\"a.gm\"", "{ file = \"a.gm\", page-numbering = {} }"]), ("a.gm", "")] $ \root ->
          loadProject root >>= (@?= ["G03123"]) . codes
        -- the same page-numbering, and arabic as none, are one
        withProject [("manifest.toml", manifest ["{ file = \"a.gm\", page-numbering = { style = \"arabic\" } }", "{ file = \"a.gm\", page-numbering = {} }"]), ("a.gm", "")] $ \root ->
          loadProject root >>= (@?= []) . codes
    ]

-- | The keep options of paragraph styles (docs/adr/0261).
keepOptionTests :: [TestTree]
keepOptionTests =
  [ testCase "the five keys are read, inherited through based-on, and body has the rule before" $ do
      let src = "[paragraph-styles.a]\nkeep-with-next = 3\nkeep-all-lines = true\nkeep-first-lines = 3\nkeep-last-lines = 1\npage-break = \"recto\"\n\n[paragraph-styles.b]\nbased-on = \"a\"\nkeep-first-lines = 1\n"
      s <- either (assertFailure . show) pure (parseStyle (FileId 0) src)
      let keys st = (psKeepWithNext st, psKeepAllLines st, psKeepFirstLines st, psKeepLastLines st, psPageBreak st)
      fmap keys (paraStyle s (Just "a")) @?= Just (Just 3, Just True, Just 3, Just 1, Just StartRecto)
      fmap keys (paraStyle s (Just "b")) @?= Just (Just 3, Just True, Just 1, Just 1, Just StartRecto)
      fmap keys (paraStyle s Nothing) @?= Just (Just 0, Just False, Just 2, Just 2, Just StartAnywhere)
      [fmap psPageBreak (paraStyle s' (Just "c")) | v <- paraStartValues, Right s' <- [parseStyle (FileId 0) ("[paragraph-styles.c]\npage-break = \"" <> v <> "\"\n")]] @?= map (Just . Just) [minBound .. maxBound],
    testCase "values out of their ranges are G03143, a value of a wrong type G03142, a negative number G02103 (root ADR 0547)" $ do
      mapM_
        (\(kv, c) -> (kv, codes (parseStyle (FileId 0) ("[paragraph-styles.a]\n" <> kv <> "\n"))) @?= (kv, [c]))
        [ ("keep-with-next = 6", "G03143"),
          ("keep-with-next = -1", "G02103"),
          ("keep-all-lines = \"yes\"", "G03142"),
          ("keep-first-lines = 0", "G03143"),
          ("keep-last-lines = -2", "G02103"),
          ("page-break = \"frame\"", "G03006")
        ],
    testCase "root ADR 0547 I2, I3: the keys cannot be written in the paragraph style code (G03144)" $
      mapM_
        (\kv -> (kv, codes (parseStyle (FileId 0) ("[paragraph-styles.code]\n" <> kv <> "\n"))) @?= (kv, ["G03144"]))
        ["keep-with-next = 1", "keep-all-lines = true", "keep-first-lines = 3", "keep-last-lines = 3", "page-break = \"page\""],
    testCase "@style-def reads the keys with the same checks" $ do
      fmap (either (const Nothing) (\d -> Just (psKeepWithNext d, psKeepAllLines d, psPageBreak d))) (localStyleDef ParagraphKind [("keep-with-next", LocalWord "2"), ("keep-all-lines", LocalWord "true"), ("page-break", LocalWord "column")])
        @?= Right (Just (Just 2, Just True, Just StartColumn))
      either (map fst) (const []) (localStyleDef ParagraphKind [("keep-first-lines", LocalWord "0")]) @?= ["G03143"]
      either (map fst) (const []) (localStyleDef ParagraphKind [("keep-last-lines", LocalWord "-1")]) @?= ["G02103"]
  ]

-- | The values of opening-indent and its default (root ADR 0788).
openingIndentTests :: [TestTree]
openingIndentTests =
  [ testCase "root ADR 0788 I8: a body without opening-indent is tight, inherited through based-on" $ do
      let openings src = do
            s <- either (assertFailure . show) pure (parseStyle (FileId 0) src)
            pure [paraStyle s st >>= psOpeningIndent | st <- [Nothing, Just "body", Just "verse", Just "a"]]
          a = "[paragraph-styles.a]\nfirst-line-indent = \"1zw\"\n"
      openings a >>= (@?= replicate 4 (Just OpeningTight))
      openings (a <> "\n[paragraph-styles.body]\nopening-indent = \"normal\"\n") >>= (@?= replicate 4 (Just OpeningNormal)),
    testCase "root ADR 0788 I8: style.toml and @style-def read each value of opening-indent" $ do
      let read' v = either (const Nothing) (\s -> paraStyle s (Just "a") >>= psOpeningIndent) (parseStyle (FileId 0) ("[paragraph-styles.a]\nopening-indent = \"" <> v <> "\"\n"))
          local v = either (const Nothing) (either (const Nothing) psOpeningIndent) (localStyleDef ParagraphKind [("opening-indent", LocalWord v)])
          values = [("normal", OpeningNormal), ("half", OpeningHalf), ("tight", OpeningTight)]
      openingIndentValues @?= map fst values
      map (read' . fst) values @?= map (Just . snd) values
      map (local . fst) values @?= map (Just . snd) values
  ]

-- | The line adjustment and the stretch limit of paragraph styles (docs/adr/0274).
lineAdjustmentTests :: [TestTree]
lineAdjustmentTests =
  [ testCase "the two keys are read and inherited through based-on; body pulls in first with no limit" $ do
      let src = "[paragraph-styles.a]\nline-adjustment = \"balanced\"\nstretch-limit = 2500\n\n[paragraph-styles.b]\nbased-on = \"a\"\nstretch-limit = 0\n"
      s <- either (assertFailure . show) pure (parseStyle (FileId 0) src)
      let keys st = (psLineAdjustment st, psStretchLimit st)
      fmap keys (paraStyle s (Just "a")) @?= Just (Just Balanced, Just 2500)
      fmap keys (paraStyle s (Just "b")) @?= Just (Just Balanced, Just 0)
      fmap keys (paraStyle s Nothing) @?= Just (Just PullInFirst, Nothing)
      [fmap psLineAdjustment (paraStyle s' (Just "c")) | v <- lineAdjustmentValues, Right s' <- [parseStyle (FileId 0) ("[paragraph-styles.c]\nline-adjustment = \"" <> v <> "\"\n")]] @?= map (Just . Just) [minBound .. maxBound],
    testCase "R8, root ADR 0547 I2, I3: a wrong value of each key is one G03006, one out of its range G03143, of a wrong type G03142, a right one none" $ do
      mapM_
        (\(kv, c) -> (kv, codes (parseStyle (FileId 0) ("[paragraph-styles.a]\n" <> kv <> "\n"))) @?= (kv, c))
        [ ("line-adjustment = \"fast\"", ["G03006"]),
          ("stretch-limit = -1", ["G03143"]),
          ("stretch-limit = 2.5", ["G03142"]),
          ("stretch-limit = \"1000\"", ["G03142"]),
          ("line-adjustment = \"pull-in-first\"", []),
          ("line-adjustment = \"balanced\"", []),
          ("stretch-limit = 0", []),
          ("stretch-limit = 1000", [])
        ],
    testCase "R8, root ADR 0547 I2, I3: the keys in the paragraph style code are one G03144 each" $
      mapM_
        (\kv -> (kv, codes (parseStyle (FileId 0) ("[paragraph-styles.code]\n" <> kv <> "\n"))) @?= (kv, ["G03144"]))
        ["stretch-limit = 1000", "line-adjustment = \"balanced\""],
    testCase "R8: @style-def reads the keys with the same checks" $ do
      fmap (either (const Nothing) (\d -> Just (psLineAdjustment d, psStretchLimit d))) (localStyleDef ParagraphKind [("line-adjustment", LocalWord "balanced"), ("stretch-limit", LocalWord "2500")])
        @?= Right (Just (Just Balanced, Just 2500))
      either (map fst) (const []) (localStyleDef ParagraphKind [("line-adjustment", LocalWord "fast")]) @?= ["G03006"]
      either (map fst) (const []) (localStyleDef ParagraphKind [("stretch-limit", LocalWord "-1")]) @?= ["G03143"]
      either (map fst) (const []) (localStyleDef ParagraphKind [("stretch-limit", LocalWord "2.5")]) @?= ["G03142"]
  ]

-- | The order of the places of line adjustment of paragraph styles (docs/adr/0278).
adjustOrderTests :: [TestTree]
adjustOrderTests =
  [ testCase "the two keys are read with stages of one name and of several, and inherited through based-on; body has the order of JIS X 4051" $ do
      let src = "[paragraph-styles.a]\nshrink-order = [\"word-space\", [\"brackets\", \"comma\"]]\nstretch-order = []\n\n[paragraph-styles.b]\nbased-on = \"a\"\nstretch-order = [\"between-characters\"]\n"
      s <- either (assertFailure . show) pure (parseStyle (FileId 0) src)
      let keys st = (psShrinkOrder st, psStretchOrder st)
      fmap keys (paraStyle s (Just "a")) @?= Just (Just [["word-space"], ["brackets", "comma"]], Just [])
      fmap keys (paraStyle s (Just "b")) @?= Just (Just [["word-space"], ["brackets", "comma"]], Just [["between-characters"]])
      fmap keys (paraStyle s Nothing) @?= Just (Just [["word-space"], ["middle-dot"], ["brackets", "comma"], ["japanese-western"]], Just [["word-space"], ["japanese-western"], ["between-characters"]]),
    testCase "A10, root ADR 0547 I2, I3: each wrong value is one G03006, one of a wrong type G03142, a right one none" $
      mapM_
        (\(kv, c) -> (kv, codes (parseStyle (FileId 0) ("[paragraph-styles.a]\n" <> kv <> "\n"))) @?= (kv, c))
        [ ("shrink-order = \"word-space\"", ["G03142"]),
          ("shrink-order = [\"word-space\", 1]", ["G03142"]),
          ("shrink-order = [[]]", ["G03006"]),
          ("shrink-order = [[\"brackets\", [\"comma\"]]]", ["G03142"]),
          ("shrink-order = [\"tab\"]", ["G03006"]),
          ("shrink-order = [\"comma\", \"comma\"]", ["G03006"]),
          ("stretch-order = [\"comma\", [\"brackets\", \"comma\"]]", ["G03006"]),
          ("stretch-order = [\"tab\"]", ["G03006"]),
          ("shrink-order = []", []),
          ("shrink-order = [\"word-space\", \"middle-dot\", \"brackets\", \"comma\", \"japanese-western\"]", []),
          ("stretch-order = [[\"word-space\", \"japanese-western\", \"between-characters\", \"full-stop\", \"paragraph-start\"]]", [])
        ],
    testCase "A10: a name written twice is G03006 at the second" $ do
      let src = "[paragraph-styles.a]\nshrink-order = [\"comma\", [\"brackets\", \"comma\"]]\n"
          at t = BS.length (TE.encodeUtf8 (fst (T.breakOnEnd t src)))
      case parseStyle (FileId 0) src of
        Left ds -> map (\d -> (diagCode d, spanStart (diagSpan d))) ds @?= [(DiagnosticCode "G03006", at "\"brackets\", ")]
        Right _ -> assertFailure "no error",
    testCase "A10, root ADR 0547 I2, I3: the keys in the paragraph style code are one G03144 each" $
      mapM_
        (\kv -> (kv, codes (parseStyle (FileId 0) ("[paragraph-styles.code]\n" <> kv <> "\n"))) @?= (kv, ["G03144"]))
        ["stretch-order = []", "shrink-order = [\"word-space\"]"],
    testCase "A10: @style-def reads the keys as names separated by commas, a stage each, with the same checks" $ do
      fmap (either (const Nothing) (\d -> Just (psShrinkOrder d, psStretchOrder d))) (localStyleDef ParagraphKind [("shrink-order", LocalWord "brackets,comma"), ("stretch-order", LocalString "word-space")])
        @?= Right (Just (Just [["brackets"], ["comma"]], Just [["word-space"]]))
      mapM_
        (\v -> (v, either (map fst) (const []) (localStyleDef ParagraphKind [("shrink-order", LocalWord v)])) @?= (v, ["G03006"]))
        ["tab", "comma,comma", "word-space,1", ""]
  ]

-- | [targets.pdf] pdfa and pdfua (docs/adr ADR 0183).
pdfConformanceTests :: TestTree
pdfConformanceTests =
  testGroup
    "[targets.pdf] pdfa and pdfua (docs/adr ADR 0183)"
    [ testCase "pdfa = \"2a\" and pdfua = \"1\" are read" $ do
        fmap (conformance . manifestTargets) (parse "pdfa = \"2a\"\npdfua = \"1\"\n") @?= Right (Just PdfA2a, Just PdfUa1)
        fmap (conformance . manifestTargets) (parse "pdfua = \"1\"\n") @?= Right (Nothing, Just PdfUa1)
        fmap (conformance . manifestTargets) (parse "") @?= Right (Nothing, Nothing),
      testCase "root ADR 0547 I2: other values of pdfa and values that are not strings are G03137, other values of pdfua G03001" $
        mapM_
          (\(v, c) -> (v, codes (parse v)) @?= (v, [c]))
          [("pdfa = \"2u\"\n", "G03137"), ("pdfa = \"2b\"\n", "G03137"), ("pdfa = \"4\"\n", "G03137"), ("pdfa = true\n", "G03137"), ("pdfua = \"2\"\n", "G03001"), ("pdfua = 1\n", "G03137")],
      testCase "root ADR 0547 I2: pdfa is not a key of [targets.epub], G03136" $
        codes (parseManifest (FileId 0) (manifestWith ["\"a.gm\""] "[targets.epub]\npdfa = \"2a\"\n")) @?= ["G03136"],
      testCase "the span of a value of the manifest is at the value" $ do
        let src = manifestWith ["\"a.gm\""] "[targets.pdf]\npdfa = \"2a\"\n"
            at t = BS.length (TE.encodeUtf8 (fst (T.breakOn t src)))
        fmap spanStart (manifestValueSpan (FileId 0) src ["targets", "pdf", "pdfa"]) @?= Just (at "\"2a\"")
        fmap spanStart (manifestValueSpan (FileId 0) src ["metadata", "language"]) @?= Just (at "\"ja\"")
        manifestValueSpan (FileId 0) src ["targets", "pdf", "pdfua"] @?= Nothing
    ]
  where
    parse extra = parseManifest (FileId 0) (manifestWith ["\"a.gm\""] ("[targets.pdf]\n" <> extra))
    conformance t = (tgPdfA t, tgPdfUa t)

pdfVersionTests :: TestTree
pdfVersionTests =
  testGroup
    "PDF version (root ADR 0686)"
    [ testCase "root ADR 0686 I2: the two PDF tables accept 2.0 independently" $
        forM_ ["pdf", "pdf-screen"] $ \target -> do
          let src = fixture target "\"2.0\""
          case parseManifest (FileId 0) src of
            Left ds -> assertFailure (show ds)
            Right m ->
              map (pdfVersionFor (manifestTargets m)) [False, True]
                @?= (if target == "pdf" then [Pdf20, Pdf17] else [Pdf16, Pdf20])
          manifestChoiceValues ["targets", target, "pdf-version"] False @?= ["2.0"],
      testCase "root ADR 0686 I3: unsupported version values report their full token range" $
        forM_ ["pdf", "pdf-screen"] $ \target ->
          forM_ [("\"1.6\"", "G03001"), ("'1.7'", "G03001"), ("true", "G03137"), ("2.0", "G03137"), ("[ [\"2.0\"], { item = \"2.0\" } ]", "G03137")] $ \(value, code) -> do
            let src = fixture target value
                key = "pdf-version = "
                start = BS.length (TE.encodeUtf8 (fst (T.breakOn key src) <> key))
                end = start + BS.length (TE.encodeUtf8 value)
            case parseManifest (FileId 0) src of
              Left ds -> map (\d -> (diagCode d, diagSpan d)) ds @?= [(DiagnosticCode code, mkSpan (FileId 0) start end)]
              Right _ -> assertFailure "accepted an unsupported PDF version"
    ]
  where
    fixture target value = manifestWith ["\"a.gm\""] ("[targets." <> target <> "]\npdf-version = " <> value <> " # comment\n")

-- | [targets.pdf-screen] (root ADR 0431).
pdfScreenTableTests :: TestTree
pdfScreenTableTests =
  testGroup
    "[targets.pdf-screen] (root ADR 0431)"
    [ testCase "root ADR 0431 I8: a manifest with [targets.pdf-screen] alone is not G03001" $
        fmap (tgPdfScreen . manifestTargets) (alone "") @?= Right (Just Nothing),
      testCase "root ADR 0431 I8: pdfua = \"1\" is read" $
        fmap (tgPdfScreen . manifestTargets) (alone "pdfua = \"1\"\n") @?= Right (Just (Just PdfUa1)),
      testCase "root ADR 0431 I8, root ADR 0547 I2: a key other than pdfua is G03136, a pdfua other than \"1\" G03001, one that is no string G03137" $
        mapM_
          (\(v, c) -> (v, codes (alone v)) @?= (v, [c]))
          [("pdfa = \"2a\"\n", "G03136"), ("pdfua = \"2\"\n", "G03001"), ("pdfua = 1\n", "G03137"), ("isbn = \"978-4-00-000000-0\"\n", "G03136"), ("intent = \"x.icc\"\n", "G03136")],
      testCase "root ADR 0431 I8: without [targets.pdf-screen] the PDF for the screen is not configured" $
        fmap (tgPdfScreen . manifestTargets) (parseManifest (FileId 0) (manifest ["\"a.gm\""])) @?= Right Nothing,
      testCase "root ADR 0431 I8: pdfua of [targets.pdf-screen] is completed with \"1\"" $
        manifestChoiceValues ["targets", "pdf-screen", "pdfua"] False @?= ["1"],
      testCase "root ADR 0644: color-glyphs of [targets.pdf-screen] is an unknown key, G03136" $
        codes (alone "color-glyphs = \"flatten\"\n") @?= ["G03136"],
      testCase "root ADR 0644: color-glyphs of [targets.pdf] is keep when not written, keep or flatten, any other string G03137, and is completed" $ do
        let pdf extra = parseManifest (FileId 0) (T.replace "[targets.html]" ("[targets.pdf]\n" <> extra) (manifest ["\"a.gm\""]))
        fmap (tgPdfColorGlyphs . manifestTargets) (pdf "") @?= Right ColorGlyphsKeep
        fmap (tgPdfColorGlyphs . manifestTargets) (pdf "color-glyphs = \"keep\"\n") @?= Right ColorGlyphsKeep
        fmap (tgPdfColorGlyphs . manifestTargets) (pdf "color-glyphs = \"flatten\"\n") @?= Right ColorGlyphsFlatten
        codes (pdf "color-glyphs = \"cmyk\"\n") @?= ["G03137"]
        manifestChoiceValues ["targets", "pdf", "color-glyphs"] False @?= ["keep", "flatten"],
      testCase "root ADR 0840 I1: finishing-plates is in-pdf when not written, and finishing-plate-tints is only for separate" $ do
        let pdf extra = parseManifest (FileId 0) (T.replace "[targets.html]" ("[targets.pdf]\n" <> extra) (manifest ["\"a.gm\""]))
            finishing = fmap (tgPdfFinishing . manifestTargets) . pdf
        finishing "" @?= Right FinishingInPdf
        finishing "finishing-plates = \"in-pdf\"\n" @?= Right FinishingInPdf
        finishing "finishing-plates = \"separate\"\n" @?= Right (FinishingSeparate TintsSolid)
        finishing "finishing-plates = \"separate\"\nfinishing-plate-tints = \"solid\"\n" @?= Right (FinishingSeparate TintsSolid)
        finishing "finishing-plate-tints = \"any\"\nfinishing-plates = \"separate\"\n" @?= Right (FinishingSeparate TintsAny)
        map (codes . pdf) ["finishing-plate-tints = \"any\"\n", "finishing-plates = \"in-pdf\"\nfinishing-plate-tints = \"solid\"\n"] @?= [["G03344"], ["G03344"]]
        map (codes . pdf) ["finishing-plates = \"layers\"\n", "finishing-plates = true\n", "finishing-plates = \"separate\"\nfinishing-plate-tints = \"half\"\n"] @?= replicate 3 ["G03137"]
        manifestChoiceValues ["targets", "pdf", "finishing-plates"] False @?= ["in-pdf", "separate"]
        manifestChoiceValues ["targets", "pdf", "finishing-plate-tints"] False @?= ["solid", "any"],
      testCase "root ADR 0888 I5: ruby-speech of [targets.pdf] and [targets.pdf-screen] is base or both, any other value G03137, and is completed" $
        forM_ [("pdf", False), ("pdf-screen", True)] $ \(table, screen) -> do
          let target extra = parseManifest (FileId 0) (T.replace "[targets.html]" ("[targets." <> table <> "]\n" <> extra) (manifest ["\"a.gm\""]))
              spoken = fmap ((`rubySpeechFor` screen) . manifestTargets) . target
          map spoken ["", "ruby-speech = \"base\"\n", "ruby-speech = \"both\"\n"] @?= map Right [SpeakRubyBase, SpeakRubyBase, SpeakRubyBoth]
          map spoken ["pdfua = \"1\"\n", "pdfua = \"1\"\nruby-speech = \"both\"\n"] @?= map Right [SpeakRubyBoth, SpeakRubyBoth]
          map (codes . target) ["ruby-speech = \"reading\"\n", "ruby-speech = true\n", "ruby-speech = [\"base\"]\n"] @?= replicate 3 ["G03137"]
          manifestChoiceValues ["targets", table, "ruby-speech"] False @?= ["base", "both"],
      testCase "root ADR 0888 I5: a PDF with pdfa has both without ruby-speech" $
        fmap ((`rubySpeechFor` False) . manifestTargets) (parseManifest (FileId 0) (T.replace "[targets.html]" "[targets.pdf]\npdfa = \"2a\"\n" (manifest ["\"a.gm\""]))) @?= Right SpeakRubyBoth
    ]
  where
    alone extra = parseManifest (FileId 0) (T.replace "[targets.html]" ("[targets.pdf-screen]\n" <> extra) (manifest ["\"a.gm\""]))

-- | [targets.markdown] (root ADR 0606).
markdownTableTests :: TestTree
markdownTableTests =
  testGroup
    "[targets.markdown] (root ADR 0606)"
    [ testCase "root ADR 0606 I5: [targets.markdown] declares the Markdown target, and its absence does not" $ do
        fmap (tgMarkdown . manifestTargets) (alone "") @?= Right True
        fmap (tgMarkdown . manifestTargets) (parseManifest (FileId 0) (manifest ["\"a.gm\""])) @?= Right False,
      testCase "root ADR 0606: [targets.markdown] has no keys" $
        codes (alone "variants = [\"horizontal\"]\n") @?= ["G03136"]
    ]
  where
    alone extra = parseManifest (FileId 0) (T.replace "[targets.html]" ("[targets.markdown]\n" <> extra) (manifest ["\"a.gm\""]))

-- | A plugin in the project, declared with path (docs/adr/0109).
pluginPathTests :: TestTree
pluginPathTests =
  testGroup
    "[plugins.<name>] path (docs/adr/0109)"
    [ testCase "url is a plugin to fetch" $
        source "url = \"https://example.com/lk.wasm\"\n" @?= Right (Just (PluginUrl "https://example.com/lk.wasm")),
      testCase "path is a plugin of the project" $
        source "path = \"plugins/lk.wasm\"\n" @?= Right (Just (PluginPath "plugins/lk.wasm")),
      testCase "both url and path are G03001" $
        codes (parse "[plugins.lk]\nurl = \"https://example.com/lk.wasm\"\npath = \"plugins/lk.wasm\"\n") @?= ["G03001"],
      testCase "neither url nor path is G03001" $
        codes (parse "[plugins.lk]\noverrides = []\n") @?= ["G03001"],
      testCase "root_adr0752_i5_reserve_plugin_name_emet" $
        forM_ ["emet", "EMET", "Emet"] $ \name -> do
          let res = parse ("[plugins." <> name <> "]\npath = \"plugins/x.wasm\"\n")
          case res of
            Left ds -> do
              assertEqual (T.unpack name) ["G03001"] (codes (Left ds))
              assertBool (show ds) (any (T.isInfixOf name . diagMessage) ds)
            Right _ -> assertFailure ("expected reserved plugin name rejection for " <> T.unpack name)
    ]
  where
    parse extra = parseManifest (FileId 0) (manifestWith ["\"a.gm\""] extra)
    source decl = fmap (fmap pdSource . Map.lookup "lk" . manifestPlugins) (parse ("[plugins.lk]\n" <> decl))

-- | [diagnostics] silence-info of the manifest (docs/adr 0104).
silenceInfoTests :: TestTree
silenceInfoTests =
  testGroup
    "[diagnostics] silence-info (docs/adr 0104)"
    [ testCase "the codes of infos are read" $ do
        fmap manifestSilencedInfo (parse "[diagnostics]\nsilence-info = [\"G07047\"]\n") @?= Right (Set.fromList [DiagnosticCode "G07047"])
        fmap manifestSilencedNotices (parse "[diagnostics]\nsilence-info = [\"G07047\"]\n") @?= Right Set.empty,
      testCase "without silence-info nothing is silenced" $ do
        fmap manifestSilencedInfo (parse "") @?= Right Set.empty
        fmap manifestSilencedInfo (parse "[diagnostics]\nsilence-notices = [\"G02062\"]\n") @?= Right Set.empty
        fmap manifestSilencedInfo (parse "[diagnostics]\nsilence-info = []\n") @?= Right Set.empty,
      testCase "both keys together" $ do
        let p = parse "[diagnostics]\nsilence-notices = [\"G02062\"]\nsilence-info = [\"G07047\"]\n"
        fmap manifestSilencedNotices p @?= Right (Set.fromList [DiagnosticCode "G02062"])
        fmap manifestSilencedInfo p @?= Right (Set.fromList [DiagnosticCode "G07047"]),
      testCase "the code of a notice is G03159 naming silence-notices (root ADR 0547)" $
        case parse "[diagnostics]\nsilence-info = [\"G02062\"]\n" of
          Left [d] -> do
            (diagCode d, spanStart (diagSpan d)) @?= (DiagnosticCode "G03159", elementAt "[diagnostics]\nsilence-info = [\"G02062\"]\n" "\"G02062\"")
            assertBool (T.unpack (diagMessage d)) ("silence-info に書けるのは情報のコードだけです: G02062（お知らせのコードは silence-notices に書きます）" `T.isInfixOf` diagMessage d)
          other -> assertFailure (show (codes other)),
      testCase "root ADR 0547 I2: an error is G03024, no code or no string G03158, at the element" $
        mapM_
          ( \(c, lit, code) -> do
              let extra = "[diagnostics]\nsilence-info = [\"G07047\", " <> lit <> "]\n"
              case parse extra of
                Left [d] -> (diagCode d, spanStart (diagSpan d)) @?= (DiagnosticCode code, elementAt extra lit)
                other -> assertFailure (T.unpack c <> ": " <> show (codes other))
          )
          [("G01001", "\"G01001\"", "G03024"), ("G0747", "\"G0747\"", "G03158"), ("1", "1", "G03158"), ("G99999", "\"G99999\"", "G03024")],
      testCase "an error is not named with the other list" $
        case parse "[diagnostics]\nsilence-info = [\"G01001\"]\n" of
          Left [d] -> do
            assertBool (T.unpack (diagMessage d)) ("silence-info に書けるのは情報のコードだけです: G01001" `T.isInfixOf` diagMessage d)
            assertBool (T.unpack (diagMessage d)) (not ("silence-notices" `T.isInfixOf` diagMessage d))
          other -> assertFailure (show (codes other)),
      testCase "two wrong elements are both reported, G03024 and G03159 (root ADR 0547 I2)" $
        either (map (\d -> (diagCode d, spanStart (diagSpan d)))) (const []) (parse "[diagnostics]\nsilence-info = [\"G01001\", \"G02062\"]\n")
          @?= [ (DiagnosticCode "G03024", elementAt "[diagnostics]\nsilence-info = [\"G01001\", \"G02062\"]\n" "\"G01001\""),
                (DiagnosticCode "G03159", elementAt "[diagnostics]\nsilence-info = [\"G01001\", \"G02062\"]\n" "\"G02062\"")
              ],
      testCase "root ADR 0547 I2: a string instead of an array is G03137" $
        codes (parse "[diagnostics]\nsilence-info = \"G07047\"\n") @?= ["G03137"]
    ]
  where
    parse extra = parseManifest (FileId 0) (manifestWith ["\"a.gm\""] extra)
    elementAt extra c = len (fst (T.breakOn extra (manifestWith ["\"a.gm\""] extra))) + len (fst (T.breakOn c extra))
    len = BS.length . TE.encodeUtf8

-- | The running head of a master page (golem-driver ADR 0014).
runningHeadTests :: TestTree
runningHeadTests =
  testGroup
    "running heads (golem-driver ADR 0014)"
    [ testCase "content is both pages" $
        runningHead "content = \"heading.1.short\""
          @?= Right (Just (RunningHeadDef (PlaceAt "top-outside") (one [ref (RefHeading 1 HeadShort PickFirst)]) (one [ref (RefHeading 1 HeadShort PickFirst)]) Nothing)),
      testCase "even and odd" $ do
        runningHead "even = \"title\", odd = \"heading.2.numbered.last\""
          @?= Right (Just (RunningHeadDef (PlaceAt "top-outside") (one [ref (RefHeading 2 HeadNumbered PickLast)]) (one [ref (RefMeta "title")]) Nothing))
        fmap (fmap rhOdd) (runningHead "content = \"none\"") @?= Right (Just RunningNone)
        fmap (fmap rhEven) (runningHead "content = \"heading.3.short.last\"") @?= Right (Just (one [ref (RefHeading 3 HeadShort PickLast)])),
      testCase "wrong values are G03014" $ do
        codes (runningHead "content = \"heading.0.short\"") @?= ["G03014"]
        codes (runningHead "content = \"heading.1.long\"") @?= ["G03014"]
        codes (runningHead "content = \"chapter\"") @?= ["G03014"]
        codes (runningHead "even = \"title\", odd = \"heading.x.short\"") @?= ["G03014"],
      testCase "heading.6 is taken, heading.7 is G03014 (docs/adr/0188)" $ do
        fmap (fmap rhOdd) (runningHead "content = \"heading.6.short\"") @?= Right (Just (one [ref (RefHeading 6 HeadShort PickFirst)]))
        codes (runningHead "content = \"heading.7.short\"") @?= ["G03014"]
        codes (runningHead "content = \"heading.9.short\"") @?= ["G03014"]
        codes (runningHead "content = [\"{heading.6.short}\"]") @?= []
        codes (runningHead "content = [\"{heading.7.short}\"]") @?= ["G03014"],
      testCase "root ADR 0547 I2: content with even or odd, one of even and odd, or none is G03149" $ do
        codes (runningHead "content = \"title\", odd = \"title\"") @?= ["G03149"]
        codes (runningHead "even = \"title\"") @?= ["G03149"]
        codes (runningHead "odd = \"title\"") @?= ["G03149"]
        codes (runningHead "") @?= ["G03149"],
      testCase "the message names the value and the vocabulary" $ do
        let ms = messages (runningHead "content = \"chapter\"")
        assertBool (show ms) (any ("heading.<階層>.short" `T.isInfixOf`) ms && any ("chapter" `T.isInfixOf`) ms),
      -- golem-driver ADR 0022: formats
      testCase "a format of one line (ADR 0022)" $
        fmap (fmap rhOdd) (runningHead "content = [\"{meta.title}　{heading.1.numbered}\"]")
          @?= Right (Just (one [ref (RefMeta "title"), PartText "　", ref (RefHeading 1 HeadNumbered PickFirst)])),
      testCase "a format of two lines (ADR 0022)" $
        fmap (fmap rhOdd) (runningHead "content = [\"{meta.title}\", \"{heading.1.short}\"]")
          @?= Right (Just (RunningLines ([ref (RefMeta "title")] :| [[ref (RefHeading 1 HeadShort PickFirst)]]))),
      testCase "?, .last and number (ADR 0022)" $ do
        parseRunningFormat "{heading.2.short.last?}" @?= Right [PartRef (RefHeading 2 HeadShort PickLast) True]
        parseRunningFormat "{heading.1.number}" @?= Right [ref (RefHeading 1 HeadNumber PickFirst)]
        parseRunningFormat "{heading.1.number.last}" @?= Right [ref (RefHeading 1 HeadNumber PickLast)],
      testCase "variables (ADR 0022)" $ do
        parseRunningFormat "{set.revision}" @?= Right [ref (RefVar ["revision"])]
        parseRunningFormat "{set.values.price}" @?= Right [ref (RefVar ["values", "price"])],
      testCase "ADR 0344 I2: old running-head braces are G03252" $ do
        codes (parseStyle (FileId 0) "[masters.a.running-head]\nposition = \"top-outside\"\ncontent = [\"{{書名}}\"]\n") @?= ["G03252"]
        fmap (fmap rhOdd) (runningHead "content = ['\\{書名\\}']") @?= Right (Just (one [PartText "{書名}"]))
        let notices v = map diagCode (styleNotices (FileId 0) ("[masters.a.running-head]\nposition = \"top-outside\"\ncontent = [" <> v <> "]\n"))
        notices "\"{{x}}\"" @?= []
        notices "'\\{x\\}'" @?= [],
      testCase "the vocabulary is read as formats (ADR 0022)" $ do
        fmap (fmap rhOdd) (runningHead "content = \"heading.1.short\"") @?= Right (Just (RunningLines ([PartRef (RefHeading 1 HeadShort PickFirst) False] :| [])))
        fmap (fmap rhOdd) (runningHead "content = \"title\"") @?= Right (Just (one [ref (RefMeta "title")]))
        fmap (fmap rhOdd) (runningHead "content = \"none\"") @?= Right (Just RunningNone),
      testCase "a string and an array together (ADR 0022)" $
        runningHead "even = \"title\", odd = [\"{heading.1.short}\"]"
          @?= Right (Just (RunningHeadDef (PlaceAt "top-outside") (one [ref (RefHeading 1 HeadShort PickFirst)]) (one [ref (RefMeta "title")]) Nothing)),
      testCase "wrong formats are G03014 at the value (ADR 0022)" $
        forM_
          [ "[\"{heading.1.short\"]",
            "[\"a}b\"]",
            "[\"{}\"]",
            "[\"{heading.0.short}\"]",
            "[\"{heading.1.long}\"]",
            "[\"{meta.author}\"]",
            "[\"{meta.creators}\"]",
            "[\"{chapter}\"]",
            "[]",
            "[\"\"]",
            "[\"a\\nb\"]",
            "[1]",
            "\"{meta.title}　{heading.1.short}\""
          ]
          ( \v -> do
              let src = "[masters.body]\nrunning-head = { position = \"top-outside\", content = " <> v <> " }\n"
                  at = T.length "[masters.body]\nrunning-head = { position = \"top-outside\", content = "
              case parseStyle (FileId 0) src of
                Left [d] -> (diagCode d, spanStart (diagSpan d)) @?= (DiagnosticCode "G03014", at)
                other -> assertFailure (T.unpack v <> ": " <> show (codes other))
          ),
      testCase "a format in a string points to arrays (ADR 0022)" $ do
        let ms = messages (runningHead "content = \"{meta.title}　{heading.1.short}\"")
        assertBool (show ms) (any ("配列" `T.isInfixOf`) ms),
      testCase "an unknown position of a running head or a folio is G03018 (golem-driver ADR 0016)" $ do
        let st = parseStyle (FileId 0) "[masters.body]\nrunning-head = { position = \"middle\", content = \"title\" }\n"
        codes st @?= ["G03018"]
        map (T.isPrefixOf "未知の位置です: middle") (messages st) @?= [True]
        let fo = parseStyle (FileId 0) "[masters.body]\nfolio = { position = \"middle\", format = \"{n}\" }\n"
        codes fo @?= ["G03018"]
        map (T.isPrefixOf "未知の位置です: middle") (messages fo) @?= [True]
        case fo of
          Left [d] -> spanStart (diagSpan d) @?= T.length "[masters.body]\nfolio = { position = "
          other -> assertFailure (show other)
        codes (parseStyle (FileId 0) "[masters.body]\nfolio = { position = \"bottom-center\", format = \"{n}\" }\n") @?= [],
      testCase "the running-head of a heading is retired (G03019)" $ do
        let r = parseStyle (FileId 0) "[headings.1]\nrunning-head = true\n"
        codes r @?= ["G03019"]
        assertBool (show (messages r)) (any ("[masters." `T.isInfixOf`) (messages r))
    ]
  where
    runningHead kv =
      (\s -> Map.lookup "body" (stMasters s) >>= mdRunningHead)
        <$> parseStyle (FileId 0) ("[masters.body]\nrunning-head = { position = \"top-outside\"" <> (if T.null kv then "" else ", " <> kv) <> " }\n")
    messages = either (map diagMessage) (const [])
    one ps = RunningLines (ps :| [])
    ref r = PartRef r False

msgs :: Either [Diagnostic] a -> [Text]
msgs = either (map diagMessage) (const [])

-- | The 1-based line of the start of a diagnostic in a source.
lineOf :: Text -> Diagnostic -> Int
lineOf src d = T.count "\n" (T.take (spanStart (diagSpan d)) src) + 1

-- | The messages of the TOML files in Japanese (golem-project ADR 0007).
tomlMessageTests :: TestTree
tomlMessageTests =
  testGroup
    "TOML messages in Japanese (golem-project ADR 0007)"
    [ testCase "an unknown key of style.toml names the full path at its line" $ do
        let src = "[page]\nsize = \"A6\"\nbindng = \"left\"\n"
        case parseStyle (FileId 0) src of
          Left [d] -> do
            diagCode d @?= DiagnosticCode "G03136"
            diagMessage d @?= "知らないキーです: page.bindng"
            lineOf src d @?= 3
          r -> assertFailure (show r),
      testCase "a missing table of manifest.toml" $
        withProject [("manifest.toml", "chapters = [\"a.gm\"]\n\n[targets.html]\n"), ("a.gm", "")] $ \root -> do
          r <- loadProject root
          codes r @?= ["G03135"]
          msgs r @?= ["必須のキーがありません: metadata"],
      testCase "root_adr0713_i1_toml_has_no_fix: CR in manifest.toml has no golem fmt fix" $
        withProject [("manifest.toml", T.replace "\n" "\r\n" (manifest ["\"a.gm\""])), ("a.gm", "")] $ \root -> do
          r <- loadProject root
          case r of
            Left ds -> do
              map diagCode ds @?= [DiagnosticCode "G01003"]
              concatMap diagFixes ds @?= []
            Right _ -> assertFailure "expected G01003",
      testCase "a missing key of [metadata]" $
        withProject [("manifest.toml", T.replace "title = \"テスト\"\n" "" (manifest ["\"a.gm\""])), ("a.gm", "")] $ \root -> do
          r <- loadProject root
          codes r @?= ["G03135"]
          msgs r @?= ["必須のキーがありません: metadata.title"],
      -- the ADR's example is bleed = 3, but a dimension says 長さは文字列で書きます
      -- by Golem's own fail (ADR 0006); binding is read by toml-parser's FromValue
      testCase "root ADR 0574 I1, I5: signed origins and even millidegree rounding are read from style.toml" $ do
        style <-
          either (assertFailure . show) pure
            $ parseStyle (FileId 0)
            $ T.unlines
              [ "[halftones.press]",
                "dpi = 300",
                "c = { lpi = 20, angle = 0.0005 }",
                "m = { lpi = 20, angle = 90.0015, origin = [\"+1pt\", \"-2mm\"] }",
                "k = { lpi = 20, angle = -0.0015 }"
              ]
        let plateConfig ink = Map.lookup "press" (stHalftones style) >>= Map.lookup ink . htPlates
        plateConfig Cyan @?= Just (HalftonePlate 20 0 (0, 0))
        plateConfig Magenta @?= Just (HalftonePlate 20 2 (L.toSp L.Pt 1, L.toSp L.Mm (-2)))
        plateConfig Black @?= Just (HalftonePlate 20 89998 (0, 0)),
      testCase "root ADR 0574 I2: invalid DPI, distances and angles are rejected at configuration" $ do
        let rejected dpi extra =
              assertBool "invalid halftone configuration" . not . null . codes $
                parseStyle (FileId 0) ("[halftones.press]\ndpi = " <> dpi <> "\nk = { lpi = 20, angle = " <> extra <> " }\n")
        rejected "299" "0"
        rejected "2401" "0"
        rejected "300" "inf"
        rejected "300" "0, origin = [\"1zw\", \"0pt\"]"
        rejected "300" "0, origin = [\"0pt\"]",
      testCase "a value of the wrong type" $
        msgs (parseStyle (FileId 0) "[page]\nsize = \"A6\"\nbinding = 3\n") @?= ["page.binding には文字列を書きます（整数が書かれています）"],
      testCase "a page size that is neither a name nor a table" $ do
        let r = parseStyle (FileId 0) "[page]\nsize = 3\n"
        assertBool (show (msgs r)) (not (null (msgs r)) && all ("判型の名前か、{ width = ..., height = ... } か、{ panels = [...], height = ... } を書きます" `T.isPrefixOf`) (msgs r)),
      testCase "a chapter that is not a path names chapters[0]" $
        withProject [("manifest.toml", T.replace "chapters = [\"a.gm\"]" "chapters = [3]" (manifest ["\"a.gm\""])), ("a.gm", "")] $ \root -> do
          r <- loadProject root
          assertBool (show (msgs r)) (not (null (msgs r)) && all ("chapters[0]" `T.isInfixOf`) (msgs r)),
      testCase "a table written twice is at the second table" $ do
        let src = "[page]\nsize = \"A6\"\n\n[page]\nbleed = \"3mm\"\n"
        case parseStyle (FileId 0) src of
          Left [d] -> do
            diagCode d @?= DiagnosticCode "G03006"
            diagMessage d @?= "TOML の誤りです: 閉じた表にキーを足しています: page"
            lineOf src d @?= 4
          r -> assertFailure (show r),
      -- toml-parser reports a string that runs into a newline as the end of the
      -- line; a string that runs into the end of the file is unterminated
      testCase "an unterminated string is at its line" $ do
        let src = "[page]\nsize = \"A6\"\n\n[x]\ntitle = \"abc"
        case parseStyle (FileId 0) src of
          Left [d] -> do
            diagMessage d @?= "TOML の誤りです: 文字列が閉じていません"
            lineOf src d @?= 5
          r -> assertFailure (show r),
      testCase "a line that ends after =" $ do
        let ms = msgs (parseStyle (FileId 0) "[x]\ntitle = \n")
        assertBool (show ms) (not (null ms) && all (\m -> "TOML の誤りです: " `T.isPrefixOf` m && "行末" `T.isInfixOf` m) ms),
      testCase "a leading zero" $ do
        let ms = msgs (parseStyle (FileId 0) "n = 012\n")
        assertBool (show ms) (not (null ms) && all ("整数の先頭に 0 は書けません" `T.isInfixOf`) ms)
    ]

-- | The diagnostics of the project stage (ADR 0006).
diagnosticCodeTests :: TestTree
diagnosticCodeTests =
  testGroup
    "project diagnostic codes (ADR 0006)"
    [ testCase "no manifest.toml is G03016" $
        withProject [("a.gm", "")] $ \root -> do
          r <- loadProject root
          codes r @?= ["G03016"]
          msgs r @?= ["manifest.toml がありません"],
      testCase "a missing import is G03002 at the @import" $
        withProject [("manifest.toml", manifest ["\"a.gm\""]), ("a.gm", "@import c.gm * as c\n@import nope.gm * as x\n"), ("c.gm", "")] $ \root -> do
          r <- loadProject root
          codes r @?= ["G03002"]
          msgs r @?= ["ファイルがありません: nope.gm"]
          either (map (\d -> (spanFile (diagSpan d), spanStart (diagSpan d)))) (const []) r @?= [(FileId 1, 20)],
      testCase "absolute paths and links out of the root are G03003" $ do
        withProject [("manifest.toml", manifest ["\"a.gm\""]), ("a.gm", "@import /abs.gm * as x\n")] $ \root -> do
          r <- loadProject root
          codes r @?= ["G03003"]
          msgs r @?= ["絶対パスは使えません: /abs.gm"]
        withSystemTempDirectory "golem-outside" $ \outside -> do
          TIO.writeFile (outside </> "x.gm") ""
          withProject [("manifest.toml", manifest ["\"a.gm\""]), ("a.gm", "@import x.gm * as x\n")] $ \root -> do
            createFileLink (outside </> "x.gm") (root </> "x.gm")
            r <- loadProject root
            codes r @?= ["G03003"]
            msgs r @?= ["プロジェクトルートの外を指しています: x.gm"],
      testCase "a cycle of three files" $
        withProject [("manifest.toml", manifest ["\"a.gm\""]), ("a.gm", "@import b.gm * as b\n"), ("b.gm", "@import c.gm * as c\n"), ("c.gm", "@import a.gm * as a\n")] $ \root -> do
          r <- loadProject root
          codes r @?= ["G03005"]
          msgs r @?= ["import が循環しています: a.gm → b.gm → c.gm → a.gm"]
          either (map (length . diagRelated)) (const []) r @?= [3],
      testCase "root ADR 0547 I2: an empty [targets] is G03138" $
        withProject [("manifest.toml", T.replace "[targets.html]" "[targets]" (manifest ["\"a.gm\""])), ("a.gm", "")] $ \root -> do
          r <- loadProject root
          codes r @?= ["G03138"]
          msgs r @?= ["出力ターゲットが一つもありません"],
      testCase "a TOML syntax error in manifest.toml is G03001" $
        withProject [("manifest.toml", "chapters = [\n"), ("a.gm", "")] $ \root -> do
          r <- loadProject root
          codes r @?= ["G03001"]
          assertBool (show (msgs r)) (all ("TOML の誤りです: " `T.isPrefixOf`) (msgs r)),
      testCase "an empty path is not shown" $
        withProject [("manifest.toml", "chapters = [\"a.gm\"]\n\n[targets.html]\n"), ("a.gm", "")] $ \root -> do
          r <- loadProject root
          codes r @?= ["G03135"]
          assertBool (show (msgs r)) (any ("必須のキーがありません: metadata" `T.isSuffixOf`) (msgs r))
          assertBool (show (msgs r)) (not (any ("()" `T.isInfixOf`) (msgs r))),
      testCase "a chapter that is not a path, table or array" $
        withProject [("manifest.toml", T.replace "chapters = [\"a.gm\"]" "chapters = [1]" (manifest ["\"a.gm\""])), ("a.gm", "")] $ \root -> do
          r <- loadProject root
          codes r @?= ["G03001"]
          msgs r @?= ["章は、ファイルのパス、表、配列のどれかで書きます (chapters[0])"],
      testCase "root ADR 0451 I6: a malformed @import is G03009" $
        mapM_
          ( \src -> withProject [("manifest.toml", manifest ["\"a.gm\""]), ("a.gm", src), ("x.gm", "")] $ \root -> do
              r <- loadProject root
              assertEqual (T.unpack src) ["G03009"] (codes r)
              assertEqual (T.unpack src) ["@import は「@import パス * as 名前空間」か「@import パス { 名前, 名前 as 別名, … }」の形で書きます"] (msgs r)
          )
          [ "@import x.gm\n",
            "@import x.gm as\n",
            "@import [= 1] * as x\n",
            "@import x.gm as x extra\n",
            "@import x.gm * as x extra\n",
            "@import x.gm\n@label a\n# 見出し\n",
            "@import x.gm { }\n",
            "@import x.gm {}\n",
            "@import x.gm { a, }\n",
            "@import x.gm { , a }\n",
            "@import x.gm { a,, b }\n",
            "@import x.gm * { a }\n",
            "@import x.gm { a } as ns\n",
            "@import x.gm *\n",
            "@import x.gm { a b }\n",
            "@import x.gm { a\n",
            "@import x.gm a }\n",
            "@import x.gm { a } }\n",
            "@import x.gm { \"a\" }\n"
          ],
      testCase "root ADR 0451 I5: the form without * is G03295, with the form to write" $
        mapM_
          ( \(src, shown) -> withProject [("manifest.toml", manifest ["\"a.gm\""]), ("a.gm", src), ("x.gm", "")] $ \root -> do
              r <- loadProject root
              assertEqual (T.unpack src) ["G03295"] (codes r)
              assertEqual (T.unpack src) ["「@import パス as 名前空間」の形は使えません。「@import " <> shown <> " * as x」と書きます"] (msgs r)
          )
          [("@import x.gm as x\n", "x.gm"), ("@import \"x.gm\" as x\n", "\"x.gm\"")],
      testCase "root ADR 0451 I6: the two forms are read, with the places of the names" $ do
        let sitesOf src = let (f, _, _) = parseAst (FileId 1) src in [fmap (\s -> (isPath s, isForm s)) e | e <- importsOf f]
            at = mkSpan (FileId 1)
        sitesOf "@import x.gm * as v\n" @?= [Right ("x.gm", ImportAll "v" (at 18 19))]
        sitesOf "@import x.gm { a }\n" @?= [Right ("x.gm", ImportNames [listedName "a" (at 15 16)])]
        sitesOf "@import x.gm { a, bc }\n" @?= [Right ("x.gm", ImportNames [listedName "a" (at 15 16), listedName "bc" (at 18 20)])]
        sitesOf "@import x.gm {a,bc}\n" @?= [Right ("x.gm", ImportNames [listedName "a" (at 14 15), listedName "bc" (at 16 18)])]
        sitesOf "@import x.gm {a ,bc }\n" @?= [Right ("x.gm", ImportNames [listedName "a" (at 14 15), listedName "bc" (at 17 19)])]
        sitesOf "@import \"x.gm\" { 値 }\n" @?= [Right ("x.gm", ImportNames [listedName "値" (at 17 20)])],
      testCase "root ADR 0458 I4: an item is an original name and an alias, read by place" $ do
        let itemsOf src = let (f, _, _) = parseAst (FileId 1) src in [fmap (map (\l -> (lnName l, lnAlias l)) . namesOf) e | e <- importsOf f]
            namesOf s = case isForm s of
              ImportNames ns -> ns
              ImportAll _ _ -> []
            at = mkSpan (FileId 1)
        itemsOf "@import x.gm { as }\n" @?= [Right [("as", "as")]]
        itemsOf "@import x.gm { as as b }\n" @?= [Right [("as", "b")]]
        itemsOf "@import x.gm { a as as }\n" @?= [Right [("a", "as")]]
        itemsOf "@import x.gm { a, as }\n" @?= [Right [("a", "a"), ("as", "as")]]
        itemsOf "@import x.gm { a as b, c }\n" @?= [Right [("a", "b"), ("c", "c")]]
        itemsOf "@import x.gm {a as b,c as d}\n" @?= [Right [("a", "b"), ("c", "d")]]
        itemsOf "@import x.gm { fooasbar }\n" @?= [Right [("fooasbar", "fooasbar")]]
        itemsOf "@import x.gm { total as total }\n" @?= [Right [("total", "total")]]
        let (f, _, _) = parseAst (FileId 1) "@import x.gm { ab as cd, e }\n"
        [isForm s | Right s <- importsOf f] @?= [ImportNames [ListedName "ab" (at 15 17) "cd" (at 21 23), listedName "e" (at 25 26)]],
      testCase "root ADR 0458 I4: a list that breaks the reading by place is G03009" $
        mapM_
          ( \src -> withProject [("manifest.toml", manifest ["\"a.gm\""]), ("a.gm", src), ("x.gm", "")] $ \root -> do
              r <- loadProject root
              assertEqual (T.unpack src) ["G03009"] (codes r)
          )
          ["@import x.gm { a as }\n", "@import x.gm { a as b as c }\n", "@import x.gm { a b }\n", "@import x.gm { as as }\n", "@import x.gm { a as b c }\n", "@import x.gm { as b }\n", "@import x.gm { a as, b }\n"],
      testCase "root ADR 0451 I6: both forms load in a project" $
        withProject [("manifest.toml", manifest ["\"a.gm\""]), ("a.gm", "@import x.gm * as x\n@import x.gm { y }\n"), ("x.gm", "@set y = 1\n")] $ \root ->
          loadProject root >>= (@?= []) . codes,
      testCase "root ADR 0570 I1: a rejected declaration is reported before its source is resolved" $
        withProject [("manifest.toml", manifest ["\"a.gm\""]), ("a.gm", "@import missing.gm { total as number }\n")] $ \root -> do
          let reject site = Left (diagnostic "E05109" Error (isSpan site) "importDeclaration")
          result <- loadProjectWithImportDeclaration (\_ _ _ -> pure (noDelimiters, ())) reject (diskFiles root) Map.empty root
          case result of
            Left failure -> map (\d -> (diagCode d, diagSeverity d, diagSpan d)) (pfDiagnostics failure) @?= [(DiagnosticCode "E05109", Error, mkSpan (FileId 1) 0 39)]
            Right _ -> assertFailure "the rejected declaration reached the import graph",
      testCase "root ADR 0570 A1: accepting a declaration keeps its positioned alias on the graph edge" $
        withProject [("manifest.toml", manifest ["\"a.gm\""]), ("a.gm", "@import x.gm { y as z }\n"), ("x.gm", "@set y = 1\n")] $ \root -> do
          let expected = ImportSite "x.gm" (ImportNames [ListedName "y" (mkSpan (FileId 1) 15 16) "z" (mkSpan (FileId 1) 20 21)]) (mkSpan (FileId 1) 0 24)
              accept site
                | site == expected = Right site
                | otherwise = Left (diagnostic "E05109" Error (isSpan site) "incorrect import site")
          result <- loadProjectWithImportDeclaration (\_ _ _ -> pure (noDelimiters, ())) accept (diskFiles root) Map.empty root
          case result of
            Left failure -> assertFailure (show (pfDiagnostics failure))
            Right (project, ()) -> do
              let ImportGraph graph = projectImports project
              Map.lookup (FileId 1) graph @?= Just [(FileId 2, expected)]
              fmap sfImports (Map.lookup (FileId 1) (projectSources project)) @?= Just [expected],
      testCase "a TOML syntax error in style.toml is G03006" $ do
        let r = parseStyle (FileId 0) "[page\n"
        codes r @?= ["G03006"]
        assertBool (show (msgs r)) (all ("TOML の誤りです: " `T.isPrefixOf`) (msgs r)),
      testCase "the messages Golem writes are Japanese" $ do
        let has src m = let ms = msgs (parseStyle (FileId 0) src) in assertBool (show ms) (any (m `T.isInfixOf`) ms)
            grid extra = "[page]\nsize = \"B6\"\n\n[page.grid]\nfont-size = \"13Q\"\ncharacters = 30\nlines = 20\nline-pitch = \"22H\"\nposition = { top = \"18mm\", gutter = \"20mm\" }\n" <> extra
        has "[toc]\nleader = \"dash\"\n" "leader に使えない値です: dash（dots, none のどれか）"
        has (grid "columns = 2\n") "columns が 2 以上のときは column-gap が要ります"
        has "[paragraph-styles.x]\nspace-between = -1\n" "space-between は 0 以上です"
        has "[paragraph-styles.x]\nfirst-line-indent = \"abc\"\n" "値の名前がありません: abc"
        has "[page]\nsize = \"A6\"\nbleed = \"abc\"\n" "値の名前がありません: abc"
        has "[page]\nsize = \"A6\"\nbleed = 3\n" "長さは文字列で書きます"
        has "[color.swatches]\na = { cmyk = [0, 0, 0, 101] }\n" "cmyk は 0 から 100 までの整数四つです"
        has "[headings.7]\n" "見出しの段は 1 から 6 のどれかです: 7",
      testCase "the checks after reading" $ do
        msgs (parseStyle (FileId 0) "[figures]\nnumber = \"{x}\"\n") @?= ["番号の書式が不正です: {x}"]
        msgs (parseStyle (FileId 0) "[character-styles.Bad]\nsynthetic-bold = true\n") @?= ["スタイルの名前は英小文字で始まり、英小文字、数字、- だけからなります: Bad"]
        msgs (parseStyle (FileId 0) "[composition]\nexplicit-hyphen-penalty = 10001\n") @?= ["explicit-hyphen-penalty は -9999 から 10000 までです: 10001"]
        -- a negative overhang is out of the range of a length when it is read (G03143, root ADR 0547)
        msgs (parseStyle (FileId 0) "[composition.ruby]\noverhang = \"-1zw\"\n") @?= ["長さには 0 以上の寸法を書きます: -1zw (composition.ruby.overhang)"]
        -- an unknown page size is G03017 at the value since golem-project ADR 0005
        let r = parseStyle (FileId 0) "[page]\nsize = \"Z9\"\n"
        codes r @?= ["G03017"]
        assertBool (show (msgs r)) (all ("未知の判型です: Z9" `T.isPrefixOf`) (msgs r))
    ]

codes :: Either [Diagnostic] a -> [Text]
codes = either (map ((\(DiagnosticCode c) -> c) . diagCode)) (const [])

tests :: TestTree
tests =
  testGroup
    "golem-project"
    [ ParagraphPitchSpec.tests,
      LinePitchWarningSpec.tests,
      -- golem-parser ADR 0011
      testCase "[numbers] vertical takes auto and auto-digits" $ do
        let vertical src = stNumbersVertical <$> parseStyle (FileId 0) src
        vertical "[numbers]\nvertical = \"auto\"\n" @?= Right "auto"
        vertical "[numbers]\nvertical = \"auto-digits\"\n" @?= Right "auto-digits"
        case vertical "[numbers]\nvertical = \"automatic\"\n" of
          Left _ -> pure ()
          Right v -> assertFailure (show v),
      testCase "[numbers] ref-page takes the values of vertical and sideways (docs/adr/0118)" $ do
        let refPage src = stNumbersRefPage <$> parseStyle (FileId 0) src
        refPage "" @?= Right Nothing
        refPage "[numbers]\nref-page = \"sideways\"\n" @?= Right (Just "sideways")
        refPage "[numbers]\nref-page = \"auto-digits\"\n" @?= Right (Just "auto-digits")
        case parseStyle (FileId 0) "[numbers]\nref-page = \"arabic\"\n" of
          Left [d] -> (diagCode d, diagMessage d) @?= (DiagnosticCode "G03006", "ref-page に使えない値です: arabic（kanji, kanji-digits, tcy, auto, auto-digits, sideways のどれか） (numbers.ref-page)")
          other -> assertFailure (show (fmap stNumbersRefPage other)),
      testCase "normalisation" $ do
        normalizeRelative "./a/../b/c.gm" @?= Right "b/c.gm"
        normalizeRelative "../x.gm" @?= Left EscapesRoot
        normalizeRelative "/etc/passwd" @?= Left Absolute
        normalizeRelative "https://example.com/a.gm" @?= Left Url,
      testCase "root ADR 0439 I7: a path of the scheme data: is a URL, in any case" $ do
        normalizeRelative "data:image/svg+xml,<svg></svg>" @?= Left Url
        normalizeRelative "DATA:image/png,x" @?= Left Url
        normalizeRelative "data" @?= Right "data"
        normalizeRelative "data/a.svg" @?= Right "data/a.svg"
        normalizeRelative "images/data:a.svg" @?= Right "images/data:a.svg",
      testCase "F4: normalizeRelative makes the empty path the empty path (docs/adr/0225)" $ do
        normalizeRelative "" @?= Right ""
        normalizeRelative "." @?= Right ""
        normalizeRelative "a/.." @?= Right "",
      testCase "loads chapters and imports in a deterministic order"
        $ withProject
          [ ("manifest.toml", manifest ["\"ch/01.gm\"", "[\"ch/02.gm\", { file = \"ch/03.gm\", master = \"body\" }]"]),
            ("ch/01.gm", "@import common/v.gm * as v\n\n本文。\n"),
            ("ch/02.gm", "@import common/v.gm * as v\n@import common/w.gm * as w\n"),
            ("ch/03.gm", "三。\n"),
            ("common/v.gm", "@import common/w.gm * as w\n@set x = 1\n"),
            ("common/w.gm", "@set y = 2\n")
          ]
        $ \root -> do
          r <- loadProject root
          case r of
            Left ds -> assertFailure (show ds)
            Right p -> do
              map snd (fileTableEntries (projectFiles p)) @?= ["manifest.toml", "ch/01.gm", "ch/02.gm", "ch/03.gm", "common/v.gm", "common/w.gm"]
              map snd (projectChapters p) @?= [Nothing, Nothing, Just "body"]
              -- w before v (dependency), v before the chapters importing it
              let order = projectOrder p
                  pos f = length (takeWhile (/= f) order)
              assertBool "w before v" (pos (FileId 5) < pos (FileId 4))
              assertBool "v before ch/01" (pos (FileId 4) < pos (FileId 1)),
      testCase "import cycles are reported with their path"
        $ withProject
          [ ("manifest.toml", manifest ["\"a.gm\""]),
            ("a.gm", "@import b.gm * as b\n"),
            ("b.gm", "@import a.gm * as a\n")
          ]
        $ \root -> do
          r <- loadProject root
          codes r @?= ["G03005"]
          case r of
            Left [d] -> length (diagRelated d) @?= 2
            _ -> pure (),
      testCase "self import is a cycle" $
        withProject [("manifest.toml", manifest ["\"a.gm\""]), ("a.gm", "@import a.gm * as a\n")] $ \root ->
          loadProject root >>= (@?= ["G03005"]) . codes,
      testCase "missing files, escaping paths, URLs" $ do
        withProject [("manifest.toml", manifest ["\"nope.gm\""])] $ \root -> loadProject root >>= (@?= ["G03002"]) . codes
        withProject [("manifest.toml", manifest ["\"a.gm\""]), ("a.gm", "@import ../x.gm * as x\n")] $ \root -> loadProject root >>= (@?= ["G03003"]) . codes
        withProject [("manifest.toml", manifest ["\"a.gm\""]), ("a.gm", "@import \"https://e.com/x.gm\" * as x\n")] $ \root -> loadProject root >>= (@?= ["G03003"]) . codes,
      testCase "case-only differences are errors"
        $ withProject
          [ ("manifest.toml", manifest ["\"a.gm\"", "\"b.gm\""]),
            ("a.gm", "@import Common.gm * as c\n"),
            ("b.gm", "@import common.gm * as c\n"),
            ("Common.gm", "@set x = 1\n"),
            ("common.gm", "@set x = 1\n")
          ]
        $ \root -> do
          r <- loadProject root
          -- the written paths are compared on every file system (ADR 0006)
          codes r @?= ["G03004"]
          msgs r @?= ["大文字と小文字だけが異なるパスです: common.gm と Common.gm"],
      testCase "symbolic links are resolved to the same file"
        $ withProject
          [ ("manifest.toml", manifest ["\"a.gm\"", "\"b.gm\""]),
            ("a.gm", "@import real.gm * as r\n"),
            ("b.gm", "@import link.gm * as r\n"),
            ("real.gm", "@set x = 1\n")
          ]
        $ \root -> do
          createFileLink (root </> "real.gm") (root </> "link.gm")
          r <- loadProject root
          case r of
            Left ds -> assertFailure (show ds)
            Right p -> length (fileTableEntries (projectFiles p)) @?= 4,
      testCase "unknown manifest keys and missing id are errors" $ do
        withProject [("manifest.toml", manifest ["\"a.gm\""] <> "\n[extra]\nx = 1\n"), ("a.gm", "")] $ \root -> loadProject root >>= (@?= ["G03136"]) . codes
        withProject [("manifest.toml", T.replace "id = " "idd = " (manifest ["\"a.gm\""])), ("a.gm", "")] $ \root -> loadProject root >>= (@?= True) . (not . null) . codes,
      languageTests,
      sourceTests,
      diagnosticCodeTests,
      tomlMessageTests,
      TomlMessageSpec.tests,
      ColophonSpec.tests,
      GalleySettingsSpec.tests,
      PathDataSpec.pathDataTests,
      FramesSpec.tests,
      MasterPagesSpec.tests,
      FrameImagesSpec.tests,
      PathsSpec.tests,
      PublicationSpec.tests,
      SuiteLockSpec.tests,
      TableStylesSpec.tests,
      OutlinesSpec.tests,
      FeaturesSpec.tests,
      GenericFontsSpec.tests,
      FontLicensesSpec.tests,
      testCase "root ADR 0550 I1, A2: a font's display name is an optional nonblank single-line string" $ do
        let readName value = parseStyle (FileId 0) ("[fonts.body]\nja = 'body.otf'\n" <> value)
        forM_ ["", "display-name = '本文明朝と約物'", "display-name = '  本文 明朝  '"] $ \value ->
          codes (readName value) @?= []
        forM_ ["''", "'　 '", "7", "[]", "\"改\\n行\"", "\"制\\u0085御\"", "\"制\\t御\"", "\"行\\u2028区切り\""] $ \value ->
          assertBool (T.unpack value) (not (null (codes (readName ("display-name = " <> value))))),
      testCase "root ADR 0549 I1, I2: style accepts ordered Unicode font rules" $ do
        let src =
              T.unlines
                [ "[fonts.body]",
                  "ja = 'body.otf'",
                  "unicode-fonts = [{match = ['char=海', 'char=é'], font = 'alternate.otf'}, {match = ['gc=P', 'sc=Latn', 'U+3001..U+3002', 'emoji'], font = 'another.otf'}]",
                  "[fonts.heading]",
                  "unicode-fonts = []"
                ]
            rulesOf role st = maybe [] (map ufFont . frUnicodeFonts) (Map.lookup role (stFonts st))
        fmap (\st -> (rulesOf "body" st, rulesOf "heading" st)) (parseStyle (FileId 0) src) @?= Right (["alternate.otf", "another.otf"], []),
      testCase "root ADR 0549 A3: style rejects invalid Unicode font selectors" $ do
        let styleWith matcher = "[fonts.body]\nja = 'body.otf'\nunicode-fonts = [{match = " <> matcher <> ", font = 'other.otf'}]"
        forM_ ["[]", "['char=']", "['char=海？']", "['gc=Zz']", "['sc=XXXX']", "['U+3002..U+3001']", "['U+D7FF..U+E000']", "['U+110000']"] $ \matcher ->
          assertBool (T.unpack matcher) (not (null (codes (parseStyle (FileId 0) (styleWith matcher))))),
      KeepPartsSpec.tests,
      PositionSpec.tests,
      UnderlineSpec.tests,
      OutputCharsSpec.tests,
      SharedValuesSpec.tests,
      SignedDimSpaceSpec.tests,
      SinglePageSpec.tests,
      FoldsSpec.tests,
      StylePositionSpec.tests,
      StyleCauseCodesSpec.tests,
      DiagnosticSplitSpec.tests,
      StyleSchemaSpec.tests,
      HyphenationExceptionsSpec.tests,
      NamedPdfSpec.tests,
      DieSpec.tests,
      ProductionSpec.tests,
      KinsokuSetsSpec.tests,
      FrameLinksSpec.tests,
      ColumnSetsSpec.tests,
      NaturalKeySpec.tests,
      FunctionsSpec.tests,
      BookFiltersSpec.tests,
      FilesSpec.tests,
      testCase "root ADR 0468 I1, I2: headings can name an existing paragraph style" $ do
        case parseStyle (FileId 0) "[headings.1]\nparagraph-style = \"body\"\n" of
          Left ds -> assertFailure (show ds)
          Right _ -> pure (),
      testCase "root ADR 0468 I5: each missing heading paragraph style has G03302" $ do
        let src = "[headings.1]\nparagraph-style = \"missing\"\n[headings.2]\nparagraph-style = \"missing\"\n"
        case parseStyle (FileId 0) src of
          Left ds -> [c | d <- ds, let { DiagnosticCode c = diagCode d }] @?= ["G03302", "G03302"]
          Right _ -> assertFailure "missing styles accepted",
      testCase "root ADR 0468 I2, I3: headings inherit only the allowed paragraph keys" $ do
        let src = "[page]\nsize = \"B6\"\n[page.grid]\nfont-size = \"10pt\"\ncharacters = 20\nlines = 20\nline-pitch = \"16pt\"\nposition = { top = \"18mm\", gutter = \"20mm\" }\nalignment = \"free\"\n[paragraph-styles.parent]\nline-pitch = \"20pt\"\nalign = \"center\"\nsize = \"6pt\"\nindent = \"8zw\"\nspace-before = 2\n[paragraph-styles.h]\nbased-on = \"parent\"\n[headings.1]\nparagraph-style = \"h\"\nsize = \"16pt\"\n"
        case parseStyle (FileId 0) src of
          Left ds -> assertFailure (show ds)
          Right st -> do
            headingParaName st 1 @?= Just "h"
            fmap (\d -> (psLinePitch d, psAlign d, psSize d, psIndent d, psSpaceBefore d)) (headingParaStyle st 1) @?= Just (Just (PitchDim (Abs (20 * 65536))), Just ParaCenter, Nothing, Nothing, Nothing)
            (Map.lookup 1 (stHeadings st) >>= hsSize) @?= Just (Abs (16 * 65536)),
      TitleFormatSpec.tests,
      QuotesSpec.tests,
      FitCharactersSpec.tests,
      Bibliography0475RoundtripSpec.tests,
      BibliographyRequirementsSpec.tests,
      BibliographyStyleSpec.tests,
      VarsSpec.tests,
      testCase "dimensions" $ do
        parseDim "1pt" @?= Just (Abs 65536)
        parseDim "25.4mm" @?= Just (Abs (72 * 65536))
        parseDim "4Q" @?= Just (Abs (Sp (round (72 * 65536 / (25.4 :: Rational)))))
        parseDim "1H" @?= parseDim "0.25mm"
        parseDim "2zw" @?= Just (Zw 2)
        parseDim "3em" @?= Nothing,
      testCase "root ADR 0345 I1, I2: unitless zero is a typed zero" $ do
        map parseDim ["0", "-0", "0pt"] @?= replicate 3 (Just (Abs 0))
        map parseDim ["", "1", "0.0", "+0", "00"] @?= replicate 5 Nothing
        map parseAki ["0", "-0", "0pt"] @?= [Just 0, Just 0, Nothing]
        case parseStyle (FileId 0) "[page]\nsize = \"A5\"\nbleed = 0\n" of
          Left ds -> assertFailure (show ds)
          Right _ -> pure ()
        codes (parseStyle (FileId 0) "[page]\nsize = \"A5\"\nbleed = \"0\"\n") @?= [],
      testCase "root ADR 0345 I1: zero reaches style length fields" $ do
        mapM_
          (\src -> codes (parseStyle (FileId 0) src) @?= [])
          [ "[paragraph-styles.quote]\nindent = 0\nfirst-line-indent = \"-0\"\n",
            "[paragraph-styles.code]\npadding = 0\n",
            "[character-styles.code]\npadding = 0\nbaseline-shift = 0\n",
            "[composition.ruby]\noverhang = 0\n",
            "[lists]\ngap = 0\n",
            "[index]\ncolumn-gap = 0\n",
            "[paragraph-styles.body]\nrule-before = { weight = \"1pt\", space-before = 0, start-indent = 0 }\n"
          ]
        let notices = styleNotices (FileId 0) "[paragraph-styles.table]\nindent = 0\n"
        map diagCode notices @?= [DiagnosticCode "G03100"],
      testCase "ADR 0346 I1, I3: named length resolves after declarations" $ do
        let src = "[paragraph-styles.quote]\nindent = \"indent\"\n[values.length]\nindent = \"1zw\"\n"
        case parseStyle (FileId 0) src of
          Left ds -> assertFailure (show ds)
          Right s -> (paraStyle s (Just "quote") >>= psIndent) @?= Just (Zw 1)
        codes (parseStyle (FileId 0) "[values.length]\na = \"1zw\"\n[values.aki]\na = \"二分\"\n") @?= ["G03254"]
        codes (parseStyle (FileId 0) "[values.length]\na = \"b\"\nb = \"a\"\n") @?= ["G03162"],
      testCase "ADR 0346 I1: count expressions and @style-def share declarations" $ do
        let src = "[values.count]\nmore = \"rows + 1\"\nrows = 2\n[paragraph-styles.quote]\nkeep-with-next = \"more\"\n"
        case parseStyle (FileId 0) src of
          Left ds -> assertFailure (show ds)
          Right s -> do
            (paraStyle s (Just "quote") >>= psKeepWithNext) @?= Just 3
            fmap (either (const Nothing) psKeepWithNext) (localStyleDefWithValues s ParagraphKind [("keep-with-next", LocalWord "more")]) @?= Right (Just 3)
            fmap (either (const Nothing) psKeepWithNext) (localStyleDefWithValues s ParagraphKind [("keep-with-next", LocalString "rows + 1")]) @?= Right (Just 3)
            either (map fst) (const []) (localStyleDefWithValues s ParagraphKind [("keep-with-next", LocalWord "missing")]) @?= ["G03257"],
      testCase "ADR 0346 I1: repeated count references resolve once per declaration" $ do
        let names = ["v" <> T.pack (show n) | n <- [0 .. 30 :: Int]]
            declarations = "[values.count]\nv0 = 0\n" <> T.concat [name <> " = \"" <> prev <> " + " <> prev <> "\"\n" | (name, prev) <- zip (drop 1 names) names]
            source = declarations <> "[paragraph-styles.quote]\nkeep-with-next = \"v30\"\n"
        result <- timeout 5000000 (evaluate (either (const False) (\s -> (paraStyle s (Just "quote") >>= psKeepWithNext) == Just 0) (parseStyle (FileId 0) source)))
        result @?= Just True,
      testCase "root ADR 0424 I2: undefined and mistyped names on the right of a declaration are G03257 and G03258 at the name" $ do
        let located src = either (map (\d -> (diagCode d, spanStart (diagSpan d)))) (const []) (parseStyle (FileId 0) src)
            at src needle = BS.length (TE.encodeUtf8 (fst (T.breakOn needle src)))
            undefinedLength = "[values.length]\na = \"missing\"\n"
            mistyped = "[values.aki]\nh = \"二分\"\n[values.length]\na = \"h\"\n"
            undefinedCount = "[values.count]\nn = \"a+m\"\na = 1\n"
            nested = "[values.length]\na = \"b\"\nb = \"missing\"\n"
        located undefinedLength @?= [(DiagnosticCode "G03257", at undefinedLength "\"missing\"")]
        located mistyped @?= [(DiagnosticCode "G03258", at mistyped "\"h\"")]
        located undefinedCount @?= [(DiagnosticCode "G03257", at undefinedCount "\"a+m\"")]
        located nested @?= [(DiagnosticCode "G03257", at nested "\"missing\"")],
      testCase "root ADR 0424 I2: uses, cycles and wrong declared values keep their codes" $ do
        codes (parseStyle (FileId 0) "[values.length]\na = \"3mm\"\n[paragraph-styles.quote]\nindent = \"x\"\n") @?= ["G03257"]
        codes (parseStyle (FileId 0) "[values.length]\na = \"b\"\nb = \"a\"\n") @?= ["G03162"]
        codes (parseStyle (FileId 0) "[values.length]\na = \"b\"\nb = \"3mx\"\n") @?= ["G03256"],
      testCase "ADR 0346 I3: invalid names and typed references have located errors" $ do
        codes (parseStyle (FileId 0) "[values.length]\nBad = \"1zw\"\n") @?= ["G03255"]
        codes (parseStyle (FileId 0) "[paragraph-styles.quote]\nindent = \"missing\"\n") @?= ["G03257"]
        codes (parseStyle (FileId 0) "[values.aki]\nhalf = \"二分\"\n[paragraph-styles.quote]\nindent = \"half\"\n") @?= ["G03258"],
      testCase "ADR 0346 I3, I5: unused reserved names and count limits fail at declarations" $ do
        mapM_
          (\name -> codes (parseStyle (FileId 0) ("[values.length]\n" <> name <> " = \"1pt\"\n")) @?= ["G03255"])
          ["zw", "pt", "mm", "in", "Q", "H", "\"二分\""]
        mapM_
          (\v -> codes (parseStyle (FileId 0) ("[values.count]\nrows = " <> v <> "\n")) @?= ["G03256"])
          ["-1", "2147483648"]
        mapM_
          (\v -> codes (parseStyle (FileId 0) ("[values.count]\nrows = " <> v <> "\n")) @?= [])
          ["0", "2147483647"]
        codes (parseStyle (FileId 0) "[values.count]\nrows = 2147483647\nmore = \"rows + 1\"\n") @?= ["G03256"],
      testCase "ADR 0346 I5: bare names resolve and dollar names fail" $ do
        let declaration = "[values.length]\nindent = \"1zw\"\n[paragraph-styles.quote]\n"
        codes (parseStyle (FileId 0) (declaration <> "indent = \"indent\"\n")) @?= []
        codes (parseStyle (FileId 0) (declaration <> "indent = \"$indent\"\n")) @?= ["G03006"],
      testCase "ADR 0346 I2: typed source sites include only bound references" $ do
        let src = "[values.length]\nindent = \"1zw\"\n[values.count]\nrows = 2\n[paragraph-styles.quote]\nindent = \"indent\"\nkeep-with-next = \"rows\"\nbased-on = \"indent\"\n"
            sites = layoutValueSites src
        [(kind, name, def) | (kind, name, _, _, def) <- sites] @?= [("count", "rows", True), ("length", "indent", True), ("length", "indent", False), ("count", "rows", False)],
      testCase "the inch unit (golem-project ADR 0010)" $ do
        parseDim "1in" @?= Just (Abs (72 * 65536))
        parseDim "0.125in" @?= Just (Abs (9 * 65536))
        parseDim "8.5in" @?= parseDim "612pt"
        parseDim "0.1in" @?= Just (Abs (Sp (round (72 * 65536 / (10 :: Rational)))))
        fmap (\case Abs x -> x < 0; Zw _ -> False) (parseSignedDim "-0.5in") @?= Just True
        parseSignedDim "-0.5in" @?= Just (Abs (-(36 * 65536)))
        parseDim "1 in" @?= Nothing
        parseDim "1In" @?= Nothing,
      testCase "style.toml from the specification" $
        case parseStyle (FileId 0) specStyle of
          Left ds -> assertFailure (show ds)
          Right s -> do
            Map.keys (stHeadings s) @?= [1, 2]
            fmap pageSizeSpec (stPage s) @?= Just (NamedSize "B6")
            Map.lookup "accent" (stSwatches s) @?= Just (Swatch (0, 80, 100, 0)),
      testCase "mass-market paperback size (ADR 0003)" $ do
        pageSize "mass-market" @?= Just (10795 / 100, 174625 / 1000)
        pageSize "A6" @?= Just (105, 148)
        -- the millimetres of the table are the inches exactly: one rounding to sp
        fmap (bimap (L.toSp L.Mm) (L.toSp L.Mm)) (pageSize "mass-market") @?= Just (L.toSp L.In (17 / 4), L.toSp L.In (55 / 8)),
      testCase "style.toml errors" $ do
        codes (parseStyle (FileId 0) "[page]\nsize = \"B6\"\nunknown = 1\n") @?= ["G03136"]
        codes (parseStyle (FileId 0) "[emphasis]\nstrong = \"underline\"\n") @?= ["G03145"]
        codes (parseStyle (FileId 0) "[color.swatches]\na = { cmyk = [0, 0, 0, 101] }\n") @?= ["G03143"]
        codes (parseStyle (FileId 0) "[figures]\nnumber = \"{x}\"\n") @?= ["G03006"]
        codes (parseStyle (FileId 0) "[frames]\nx = 1\n") @?= ["G03142"],
      testCase "ADR 0373: block-align is set per heading level, defaults to center, and rejects other values" $ do
        let src = "[headings.1]\nblock-align = \"start\"\n[headings.2]\nlines = 3\n[headings.3]\nblock-align = \"end\"\n"
        fmap (map hsBlockAlign . Map.elems . stHeadings) (parseStyle (FileId 0) src) @?= Right [HeadingStart, HeadingCenter, HeadingEnd]
        codes (parseStyle (FileId 0) "[headings.1]\nblock-align = \"left\"\n") @?= ["G03006"],
      testCase "the lines of a heading (golem-driver ADR 0032)" $ do
        let linesOf src = either (const Nothing) (\s -> Just (hsLines <$> Map.lookup 2 (stHeadings s))) (parseStyle (FileId 0) src)
        linesOf "[headings.2]\nlines = 3\n" @?= Just (Just (Just 3))
        linesOf "[headings.2]\nnumber = \"{n}\"\n" @?= Just (Just Nothing)
        mapM_
          (\(v, c) -> codes (parseStyle (FileId 0) ("[headings.2]\nlines = " <> v <> "\n")) @?= [c])
          [("0", "G03143"), ("1.5", "G03142")]
        linesOf "[headings.2]\nlines = \"3\"\n" @?= Just (Just (Just 3))
        -- a negative number is G02103 (docs/adr ADR 0102)
        codes (parseStyle (FileId 0) "[headings.2]\nlines = -1\n") @?= ["G02103"],
      testCase "the placement of notes (golem-driver ADR 0026)" $ do
        fmap stNotesPlacement (parseStyle (FileId 0) "") @?= Right PlaceFoot
        fmap stNotesPlacement (parseStyle (FileId 0) "[notes]\nplacement = \"chapter-end\"\n") @?= Right PlaceChapterEnd
        codes (parseStyle (FileId 0) "[notes]\nchapter-end-title = \"注\"\n") @?= ["G03136"],
      testCase "ADR 0344 I1: note mark size is set by its character style" $
        case parseStyle (FileId 0) "[character-styles.note-mark]\nsize = \"0.65zw\"\n" of
          Left ds -> assertFailure (show ds)
          Right s -> (csSize =<< Map.lookup "note-mark" (stCharStyles s)) @?= Just (Zw (65 % 100)),
      noteMarkTests,
      noteBodyStyleTests,
      endnoteStyleTests,
      indentTests,
      listTests,
      characterFeatureTests,
      punctuationWidthTests,
      codeStyleTests,
      boxStyleTests,
      headingBoxStyleTests,
      captionSidenoteTests,
      alignSpaceTests,
      testCase "root ADR 0400 I4: side of [sidenotes] defaults to outside and also accepts physical sides" $ do
        let sn = "[sidenotes]\nwidth = \"6zw\"\ngap = \"1zw\"\n"
            sidenotesOf t = either (const Nothing) stSidenotes (parseStyle (FileId 0) t)
        sidenotesOf (sn <> "side = \"outside\"\n") @?= sidenotesOf sn
        assertBool "without side" (isJust (sidenotesOf sn))
        codes (parseStyle (FileId 0) (sn <> "side = \"inside\"\n")) @?= ["G03006"]
        msgs (parseStyle (FileId 0) (sn <> "side = \"inside\"\n")) @?= ["side に使えない値です: inside（outside, left, right のどれか） (sidenotes.side)"]
        codes (parseStyle (FileId 0) (sn <> "side = 1\n")) @?= ["G03142"],
      testCase "ADR 0345 I1: unitless zero in sidenote dimensions equals 0pt" $ do
        let sidenotesOf t = either (const Nothing) stSidenotes (parseStyle (FileId 0) t)
            unitless = sidenotesOf "[sidenotes]\nwidth = 0\ngap = 0\n"
            withUnit = sidenotesOf "[sidenotes]\nwidth = \"0pt\"\ngap = \"0pt\"\n"
        assertBool "the sidenote table parses" (isJust unitless)
        unitless @?= withUnit,
      testCase "the sidenote font and size are the paragraph style sidenote (golem-driver ADR 0011)" $ do
        let retired = either (map (\d -> let DiagnosticCode c = diagCode d in c <> " " <> diagMessage d)) (const [])
            hasIt ms = assertBool (show ms) (not (null ms) && all (\m -> "G03145" `T.isPrefixOf` m) ms && any ("[paragraph-styles.sidenote]" `T.isInfixOf`) ms)
        hasIt (retired (parseStyle (FileId 0) "[sidenotes]\nwidth = \"6zw\"\ngap = \"1zw\"\nsize = \"8pt\"\n"))
        hasIt (retired (parseStyle (FileId 0) "[sidenotes]\nwidth = \"6zw\"\ngap = \"1zw\"\nfont = \"note\"\n"))
        case parseStyle (FileId 0) "[fonts.note]\nlatin = \"n.otf\"\n\n[paragraph-styles.sidenote]\nfont = \"note\"\nsize = \"8pt\"\n" of
          Left ds -> assertFailure (show ds)
          Right s -> do
            (paraStyle s (Just "sidenote") >>= psFont) @?= Just "note"
            (paraStyle s (Just "sidenote") >>= psSize) @?= Just (Abs (8 * 65536))
        codes (parseStyle (FileId 0) "[paragraph-styles.sidenote]\nfont = \"nope\"\n") @?= ["G03008"],
      testCase "a caption style (golem-driver ADR 0010)" $ do
        case parseStyle (FileId 0) "[fonts.caption]\nlatin = \"c.otf\"\n\n[paragraph-styles.caption]\nfont = \"caption\"\nsize = \"8pt\"\n" of
          Left ds -> assertFailure (show ds)
          Right s -> do
            (paraStyle s (Just "caption") >>= psFont) @?= Just "caption"
            (paraStyle s (Just "caption") >>= psSize) @?= Just (Abs (8 * 65536))
        codes (parseStyle (FileId 0) "[figures]\ncaption = \"x\"\n") @?= ["G03136"]
        codes (parseStyle (FileId 0) "[figures.caption]\nfont = \"body\"\n") @?= ["G03136"],
      testCase "[composition] kenten takes the ten shapes (golem-driver ADR 0019)" $ do
        let kentenOf = fmap (compKenten . stComposition) . parseStyle (FileId 0)
        kentenOf "" @?= Right "sesame"
        kentenOf "[composition]\nkenten = \"triangle\"\n" @?= Right "triangle"
        codes (parseStyle (FileId 0) "[composition]\nkenten = \"star\"\n") @?= ["G03006"]
        kentenShapeNames @?= ["sesame", "open-sesame", "dot", "open-dot", "circle", "open-circle", "double-circle", "open-double-circle", "triangle", "open-triangle"],
      testCase "explicit-hyphen-penalty (golem-layout ADR 0008)" $ do
        fmap (compExplicitHyphenPenalty . stComposition) (parseStyle (FileId 0) "") @?= Right 50
        fmap (compExplicitHyphenPenalty . stComposition) (parseStyle (FileId 0) "[composition]\nexplicit-hyphen-penalty = 100\n") @?= Right 100
        fmap (compExplicitHyphenPenalty . stComposition) (parseStyle (FileId 0) "[composition]\nexplicit-hyphen-penalty = -9999\n") @?= Right (-9999)
        codes (parseStyle (FileId 0) "[composition]\nexplicit-hyphen-penalty = -10000\n") @?= ["G03143"]
        codes (parseStyle (FileId 0) "[composition]\nexplicit-hyphen-penalty = 10001\n") @?= ["G03143"],
      testCase "number-unit-penalty (docs/adr/0275): 10000 by default, -9999 to 10000 read" $ do
        let nu = fmap (compNumberUnitPenalty . stComposition) . parseStyle (FileId 0)
        nu "" @?= Right 10000
        mapM_ (\v -> nu ("[composition]\nnumber-unit-penalty = " <> T.pack (show v) <> "\n") @?= Right v) [-9999, 0, 50, 9999, 10000 :: Int],
      testCase "W7 (docs/adr/0275), root ADR 0547 I2: number-unit-penalty out of its range is one G03143, not an integer one G03142" $
        mapM_
          (\(v, c) -> (v, codes (parseStyle (FileId 0) ("[composition]\nnumber-unit-penalty = " <> v <> "\n"))) @?= (v, [c]))
          [("10001", "G03143"), ("-10000", "G03143"), ("1.5", "G03142"), ("\"10\"", "G03142")],
      testCase "[composition.ruby] (golem-layout ADR 0009)" $ do
        let rubyOf = fmap (compRuby . stComposition) . parseStyle (FileId 0)
        rubyOf "" @?= Right (RubyStyleDef "center" "1:2:1" "1:2:1" (Zw 0.5) "kana" Nothing "jukugo" 0)
        rubyOf "[composition.ruby]\nmono-align = \"start\"\ngroup-align = \"0:1:0\"\nbase-spacing = \"center\"\noverhang = \"1zw\"\noverhang-onto = \"none\"\n"
          @?= Right (RubyStyleDef "start" "0:1:0" "center" (Zw 1) "none" Nothing "jukugo" 0)
        rubyOf "[composition.ruby]\ngroup-align = \"center\"\n" @?= Right (RubyStyleDef "center" "center" "1:2:1" (Zw 0.5) "kana" Nothing "jukugo" 0)
        codes (parseStyle (FileId 0) "[composition.ruby]\ngroup-align = \"justify\"\n") @?= ["G03006"]
        codes (parseStyle (FileId 0) "[composition.ruby]\nmono-align = \"1:2:1\"\n") @?= ["G03006"]
        -- adjacent (root ADR 0511)
        rubyOf "[composition.ruby]\nadjacent = \"separate\"\n" @?= Right (RubyStyleDef "center" "1:2:1" "1:2:1" (Zw 0.5) "kana" Nothing "separate" 0)
        codes (parseStyle (FileId 0) "[composition.ruby]\nadjacent = \"group\"\n") @?= ["G03006"]
        codes (parseStyle (FileId 0) "[composition.ruby]\noverhang = \"-1zw\"\n") @?= ["G03143"]
        codes (parseStyle (FileId 0) "[composition.ruby]\nposition = \"mono-center\"\n") @?= ["G03136"]
        codes (parseStyle (FileId 0) "[composition]\nruby = { position = \"mono-center\", overhang = \"1zw\" }\n") @?= ["G03136"],
      testCase "root ADR 0507 I6: base-tracking and the tracking of [composition.tate-chu-yoko] out of their range or not integers are one G03021, as tracking" $
        forM_ ["[composition.ruby]\nbase-tracking = ", "[composition.tate-chu-yoko]\ntracking = "] $ \key -> do
          forM_ ["10001", "-1001", "1.5", "\"100\""] $ \v ->
            (key, v, codes (parseStyle (FileId 0) (key <> v <> "\n"))) @?= (key, v, ["G03021"])
          forM_ ["-1000", "0", "100", "10000"] $ \v ->
            (key, v, codes (parseStyle (FileId 0) (key <> v <> "\n"))) @?= (key, v, []),
      testCase "root ADR 0507: base-tracking and the tracking of [composition.tate-chu-yoko] are read, 0 when not written" $ do
        let composition = fmap stComposition . parseStyle (FileId 0)
        fmap (rdBaseTracking . compRuby) (composition "") @?= Right 0
        fmap compTcyTracking (composition "") @?= Right 0
        fmap (rdBaseTracking . compRuby) (composition "[composition.ruby]\nbase-tracking = -50\n") @?= Right (-50)
        fmap compTcyTracking (composition "[composition.tate-chu-yoko]\ntracking = 120\n") @?= Right 120
        fmap compTcyTracking (composition "[composition.tate-chu-yoko]\n") @?= Right 0
        codes (parseStyle (FileId 0) "[composition.tate-chu-yoko]\nspacing = 10\n") @?= ["G03136"],
      testCase "root ADR 0632: nested-kagi is read, normal when not written, and a value not of the choices is G03006 at it" $ do
        let composition = fmap stComposition . parseStyle (FileId 0)
        fmap compNestedKagiShort (composition "") @?= Right False
        fmap compNestedKagiShort (composition "[composition]\nnested-kagi = \"normal\"\n") @?= Right False
        fmap compNestedKagiShort (composition "[composition]\nnested-kagi = \"short\"\n") @?= Right True
        let source = "[composition]\nnested-kagi = \"tiny\"\n"
        codes (parseStyle (FileId 0) source) @?= ["G03006"]
        either (map (spanStart . diagSpan)) (const []) (parseStyle (FileId 0) source) @?= [T.length "[composition]\nnested-kagi = "],
      testCase "root ADR 0654: balance-columns is read, true when not written, and a non-bool value is G03142" $ do
        let composition = fmap stComposition . parseStyle (FileId 0)
        fmap compBalanceColumns (composition "") @?= Right True
        fmap compBalanceColumns (composition "[composition]\nbalance-columns = true\n") @?= Right True
        fmap compBalanceColumns (composition "[composition]\nbalance-columns = false\n") @?= Right False
        codes (parseStyle (FileId 0) "[composition]\nbalance-columns = \"yes\"\n") @?= ["G03142"],
      testCase "root ADR 0655: page-breaking, page-shortfall, figure-distance-weight are read, defaulted, and validated" $ do
        let composition = fmap stComposition . parseStyle (FileId 0)
        fmap compPageBreaking (composition "") @?= Right PageBreakOptimal
        fmap compPageBreaking (composition "[composition]\npage-breaking = \"greedy\"\n") @?= Right PageBreakGreedy
        fmap compPageBreaking (composition "[composition]\npage-breaking = \"optimal\"\n") @?= Right PageBreakOptimal
        fmap compPageShortfall (composition "") @?= Right 2
        fmap compPageShortfall (composition "[composition]\npage-shortfall = 0\n") @?= Right 0
        fmap compPageShortfall (composition "[composition]\npage-shortfall = 4\n") @?= Right 4
        fmap compFigureDistanceWeight (composition "") @?= Right 10
        fmap compFigureDistanceWeight (composition "[composition]\nfigure-distance-weight = 0\n") @?= Right 0
        fmap compFigureDistanceWeight (composition "[composition]\nfigure-distance-weight = 25\n") @?= Right 25
        codes (parseStyle (FileId 0) "[composition]\npage-breaking = \"auto\"\n") @?= ["G03006"]
        codes (parseStyle (FileId 0) "[composition]\npage-breaking = 1\n") @?= ["G03142"]
        codes (parseStyle (FileId 0) "[composition]\npage-shortfall = \"2\"\n") @?= ["G03142"]
        codes (parseStyle (FileId 0) "[composition]\npage-shortfall = -1\n") @?= ["G02103"]
        codes (parseStyle (FileId 0) "[composition]\nfigure-distance-weight = \"10\"\n") @?= ["G03142"]
        codes (parseStyle (FileId 0) "[composition]\nfigure-distance-weight = -1\n") @?= ["G02103"],
      testCase "root ADR 0656: balance-spreads and spread-mismatch-weight are read, defaulted, and validated" $ do
        let composition = fmap stComposition . parseStyle (FileId 0)
        fmap compBalanceSpreads (composition "") @?= Right True
        fmap compBalanceSpreads (composition "[composition]\nbalance-spreads = true\n") @?= Right True
        fmap compBalanceSpreads (composition "[composition]\nbalance-spreads = false\n") @?= Right False
        fmap compSpreadMismatchWeight (composition "") @?= Right 4
        fmap compSpreadMismatchWeight (composition "[composition]\nspread-mismatch-weight = 0\n") @?= Right 0
        fmap compSpreadMismatchWeight (composition "[composition]\nspread-mismatch-weight = 8\n") @?= Right 8
        codes (parseStyle (FileId 0) "[composition]\nbalance-spreads = \"yes\"\n") @?= ["G03142"]
        codes (parseStyle (FileId 0) "[composition]\nspread-mismatch-weight = \"4\"\n") @?= ["G03142"]
        codes (parseStyle (FileId 0) "[composition]\nspread-mismatch-weight = -1\n") @?= ["G02103"],
      testCase "[notes] numbering (golem-driver ADR 0018)" $ do
        fmap stNotesNumbering (parseStyle (FileId 0) "") @?= Right NumberPerChapter
        fmap stNotesNumbering (parseStyle (FileId 0) "[notes]\nplacement = \"page-foot\"\n") @?= Right NumberPerChapter
        fmap stNotesNumbering (parseStyle (FileId 0) "[notes]\nnumbering = \"file\"\n") @?= Right NumberPerFile
        fmap stNotesNumbering (parseStyle (FileId 0) "[notes]\nnumbering = \"chapter\"\n") @?= Right NumberPerChapter
        fmap stNotesNumbering (parseStyle (FileId 0) "[notes]\nnumbering = \"book\"\n") @?= Right NumberPerBook
        codes (parseStyle (FileId 0) "[notes]\nnumbering = \"week\"\n") @?= ["G03006"],
      testCase "ADR 0381: [notes] mark-shape = \"flat\" sets the kanji of the marks flat; no other value" $ do
        fmap stNotesMarkFlat (parseStyle (FileId 0) "[notes]\nmark-shape = \"flat\"\n") @?= Right True
        fmap stNotesMarkFlat (parseStyle (FileId 0) "") @?= Right False
        codes (parseStyle (FileId 0) "[notes]\nmark-shape = \"square\"\n") @?= ["G03006"],
      testCase "ADR 0383: [notes] numbering = \"page\" numbers the notes per page" $ do
        codes (parseStyle (FileId 0) "[notes]\nnumbering = \"page\"\n") @?= []
        fmap (show . stNotesNumbering) (parseStyle (FileId 0) "[notes]\nnumbering = \"page\"\n") @?= Right "NumberPerPage",
      testCase "the rule spec, read apart from its users (golem-driver ADR 0024; root ADR 0495 I3)" $ do
        parseRuleSpec (FileId 0) "length = \"30mm\"\nweight = \"0.5pt\"\n" @?= Right (RuleSpec (parseDim "30mm") 32768 Nothing Nothing Nothing RuleSolid (Zw 0) Nothing True)
        -- whether length is required is for the user to decide
        parseRuleSpec (FileId 0) "weight = \"1pt\"\n" @?= Right (RuleSpec Nothing 65536 Nothing Nothing Nothing RuleSolid (Zw 0) Nothing True)
        parseRuleSpec (FileId 0) "" @?= Right (RuleSpec Nothing 19661 Nothing Nothing Nothing RuleSolid (Zw 0) Nothing True)
        parseRuleSpec (FileId 0) "space-before = \"0pt\"\nspace-after = \"1zw\"\n" @?= Right (RuleSpec Nothing 19661 (Just (Abs 0)) (Just (Zw 1)) Nothing RuleSolid (Zw 0) Nothing True)
        codes (parseRuleSpec (FileId 0) "weight = \"1zw\"\n") @?= ["G03006"]
        -- root ADR 0547 I2, I3: a weight, a space and a length out of their range are G03143
        codes (parseRuleSpec (FileId 0) "weight = \"0pt\"\n") @?= ["G03143"]
        codes (parseRuleSpec (FileId 0) "space-before = \"-1pt\"\n") @?= ["G03143"]
        codes (parseRuleSpec (FileId 0) "length = \"0zw\"\n") @?= ["G03143"],
      testCase "[notes.rule] (golem-driver ADR 0024)" $ do
        let ruleOf = fmap stNotesRule . parseStyle (FileId 0)
        ruleOf "" @?= Right Nothing
        ruleOf "[notes]\nplacement = \"page-foot\"\n" @?= Right Nothing
        ruleOf "[notes.rule]\nlength = \"10zw\"\n" @?= Right (Just (RuleSpec (Just (Zw 10)) 19661 Nothing Nothing Nothing RuleSolid (Zw 0) Nothing True))
        ruleOf "[notes.rule]\nlength = \"30mm\"\nweight = \"0.5pt\"\n" @?= Right (Just (RuleSpec (parseDim "30mm") 32768 Nothing Nothing Nothing RuleSolid (Zw 0) Nothing True))
        ruleOf "[notes.rule]\nlength = \"10zw\"\nspace-before = \"1zw\"\nspace-after = \"0.5zw\"\n" @?= Right (Just (RuleSpec (Just (Zw 10)) 19661 (Just (Zw 1)) (Just (Zw 0.5)) Nothing RuleSolid (Zw 0) Nothing True))
        -- the side not written is 0
        ruleOf "[notes.rule]\nlength = \"10zw\"\nspace-after = \"5pt\"\n" @?= Right (Just (RuleSpec (Just (Zw 10)) 19661 (Just (Abs 0)) (Just (Abs (5 * 65536))) Nothing RuleSolid (Zw 0) Nothing True))
        -- a rule with chapter-end notes is not an error
        ruleOf "[notes]\nplacement = \"chapter-end\"\n\n[notes.rule]\nlength = \"10zw\"\n" @?= Right (Just (RuleSpec (Just (Zw 10)) 19661 Nothing Nothing Nothing RuleSolid (Zw 0) Nothing True))
        -- root ADR 0547 I2, I3: a [notes.rule] without length is G03166
        codes (parseStyle (FileId 0) "[notes.rule]\nweight = \"0.3pt\"\n") @?= ["G03166"]
        codes (parseStyle (FileId 0) "[notes.rule]\nlength = \"abc\"\n") @?= ["G03257"]
        codes (parseStyle (FileId 0) "[notes.rule]\nlength = \"0mm\"\n") @?= ["G03143"]
        codes (parseStyle (FileId 0) "[notes.rule]\nlength = \"10zw\"\nweight = \"1zw\"\n") @?= ["G03006"]
        codes (parseStyle (FileId 0) "[notes.rule]\nlength = \"10zw\"\nspace-before = \"-1pt\"\n") @?= ["G03143"]
        codes (parseStyle (FileId 0) "[notes.rule]\nlength = \"10zw\"\nspace-after = \"abc\"\n") @?= ["G03257"],
      testCase "the colour and the style of a rule (golem-driver ADR 0028; root ADR 0495 I3)" $ do
        let rule = parseRuleSpec (FileId 0)
            pt x = Sp (round (x * 65536 :: Rational))
        fmap (\r -> (rsColor r, rsStyle r)) (rule "") @?= Right (Nothing, RuleSolid)
        fmap rsStyle (rule "style = \"dashed\"\nweight = \"0.5pt\"\n") @?= Right (RuleDashed (pt 1.5) (pt 1))
        fmap rsStyle (rule "style = \"dashed\"\nweight = \"0.5pt\"\ndash = \"3pt\"\ngap = \"1.5pt\"\n") @?= Right (RuleDashed (pt 3) (pt 1.5))
        fmap rsStyle (rule "style = \"dotted\"\nweight = \"1pt\"\n") @?= Right (RuleDotted (pt 2))
        fmap rsStyle (rule "style = \"japanese-dots\"\nweight = \"1pt\"\n") @?= Right (RuleJapaneseDots (pt 1))
        fmap rsStyle (rule "style = \"dotted\"\nweight = \"1pt\"\ngap = \"4pt\"\n") @?= Right (RuleDotted (pt 4))
        forM_
          [ ("thin-thin", [1, 1, 1]),
            ("thick-thick", [2, 1, 2]),
            ("thick-thin", [2, 1, 1]),
            ("thin-thick", [1, 1, 2]),
            ("thick-thin-thick", [2, 1, 1, 1, 2]),
            ("thin-thick-thin", [1, 1, 2, 1, 1]),
            ("triple", [1, 1, 1, 1, 1])
          ]
          $ \(name, ratios) -> fmap rsStyle (rule ("style = \"" <> name <> "\"\n")) @?= Right (RuleMulti ratios)
        fmap rsStyle (rule "style = \"wavy\"\n") @?= Right RuleWavy
        fmap rsColor (rule "color = \"accent\"\n") @?= Right (Just "accent")
        forM_
          [ "style = \"straight-hash\"\n",
            "style = \"double\"\n",
            "style = \"dashed\"\ndash = \"1zw\"\n",
            "style = \"dashed\"\ndash = \"abc\"\n"
          ]
          $ \src -> codes (rule src) @?= ["G03006"]
        -- root ADR 0547 I2, I3: a gap out of its range is G03143, a colour of a wrong type G03142
        codes (rule "style = \"dashed\"\ngap = \"0pt\"\n") @?= ["G03143"]
        codes (rule "color = 3\n") @?= ["G03142"]
        -- root ADR 0547 I2, I3: a dash or a gap on a style that does not use it is G03144
        forM_
          [ "dash = \"3pt\"\n",
            "style = \"solid\"\ndash = \"3pt\"\n",
            "style = \"dotted\"\ndash = \"3pt\"\n",
            "style = \"thin-thin\"\ngap = \"1pt\"\n",
            "style = \"wavy\"\ngap = \"1pt\"\n"
          ]
          $ \src -> codes (rule src) @?= ["G03144"]
        let swatch = "[color.swatches]\naccent = { cmyk = [0, 100, 100, 0] }\n\n"
        fmap (fmap rsColor . stNotesRule) (parseStyle (FileId 0) (swatch <> "[notes.rule]\nlength = \"10zw\"\ncolor = \"accent\"\n")) @?= Right (Just (Just "accent"))
        codes (parseStyle (FileId 0) "[notes.rule]\nlength = \"10zw\"\ncolor = \"accent\"\n") @?= ["G03013"]
        codes (parseStyle (FileId 0) "[notes.rule]\nlength = \"10zw\"\nstyle = \"double\"\n") @?= ["G03006"],
      testCase "paragraph style rules (golem-driver ADR 0027)" $ do
        let rulesOf n src = fmap (\st -> paraRules st (Just n)) (parseStyle (FileId 0) src)
            plain w = RuleSpec Nothing w Nothing Nothing Nothing RuleSolid (Zw 0) Nothing True
        rulesOf "section" "[paragraph-styles.section]\nrule-before = { weight = \"0.5pt\" }\n" @?= Right (Just (plain 32768), Nothing)
        -- one space written alone stands for both (root ADR 0649)
        rulesOf "lead" "[paragraph-styles.lead]\nrule-after = { length = \"10zw\", space-before = \"0.5zw\" }\n"
          @?= Right (Nothing, Just (plain 19661) {rsLength = Just (Zw 10), rsSpaceBefore = Just (Zw 0.5), rsSpaceAfter = Just (Zw 0.5)})
        let parent = "[paragraph-styles.section]\nrule-before = { weight = \"0.5pt\", space-before = \"1zw\" }\n\n"
        fmap fst (rulesOf "sub" (parent <> "[paragraph-styles.sub]\nbased-on = \"section\"\n")) @?= Right (Just (plain 32768) {rsSpaceBefore = Just (Zw 1), rsSpaceAfter = Just (Zw 1)})
        fmap fst (rulesOf "sub" (parent <> "[paragraph-styles.sub]\nbased-on = \"section\"\nrule-before = { weight = \"1pt\" }\n")) @?= Right (Just (plain 65536))
        fmap fst (rulesOf "sub" (parent <> "[paragraph-styles.sub]\nbased-on = \"section\"\nrule-before = false\n")) @?= Right Nothing
        forM_
          [ ("[paragraph-styles.a]\nrule-before = true\n", "G03006"),
            ("[paragraph-styles.a]\nrule-before = { weight = \"1zw\" }\n", "G03006"),
            ("[paragraph-styles.a]\nrule-before = { colour = \"x\" }\n", "G03136"),
            ("[paragraph-styles.caption]\nrule-before = { weight = \"1pt\" }\n", "G03144"),
            ("[paragraph-styles.sidenote]\nrule-after = { weight = \"1pt\" }\n", "G03144"),
            ("[paragraph-styles.code]\nrule-before = { weight = \"1pt\" }\n", "G03144"),
            -- root ADR 0547 I2, I3: keys that cannot go together or that [notes.rule] cannot take are G03144
            ("[paragraph-styles.a]\nrule-before = { length = \"10zw\", end-indent = \"1zw\" }\n", "G03144"),
            ("[notes.rule]\nlength = \"10zw\"\nkeep-in-column = false\n", "G03144"),
            ("[notes.rule]\nlength = \"10zw\"\nstart-indent = \"1zw\"\n", "G03144"),
            ("[notes.rule]\nlength = \"10zw\"\nend-indent = \"1zw\"\n", "G03144")
          ]
          $ \(src, c) -> codes (parseStyle (FileId 0) src) @?= [c]
        -- 40 characters a line: 30zw from the start and 10zw from the end leave nothing
        let grid = "[page]\nsize = \"A5\"\n\n[page.grid]\nfont-size = \"10pt\"\ncharacters = 40\nlines = 30\nline-pitch = \"17pt\"\nposition = { top = \"18mm\", gutter = \"20mm\" }\n\n"
        codes (parseStyle (FileId 0) (grid <> "[paragraph-styles.a]\nrule-before = { start-indent = \"30zw\", end-indent = \"10zw\" }\n")) @?= ["G03143"]
        codes (parseStyle (FileId 0) (grid <> "[paragraph-styles.a]\nrule-before = { start-indent = \"29zw\", end-indent = \"10zw\" }\n")) @?= []
        rulesOf "a" "[paragraph-styles.a]\nrule-before = { start-indent = \"-2zw\", end-indent = \"-2zw\", keep-in-column = false }\n"
          @?= Right (Just (plain 19661) {rsStartIndent = Zw (-2), rsEndIndent = Just (Zw (-2)), rsKeepInColumn = False}, Nothing)
        -- the colour and the style of ADR 0028 on paragraph rules
        let swatch = "[color.swatches]\naccent = { cmyk = [0, 100, 100, 0] }\n\n"
        fmap (fmap rsColor . fst) (rulesOf "a" (swatch <> "[paragraph-styles.a]\nrule-before = { color = \"accent\", style = \"dotted\" }\n")) @?= Right (Just (Just "accent"))
        codes (parseStyle (FileId 0) "[paragraph-styles.a]\nrule-before = { color = \"accent\" }\n") @?= ["G03013"]
        codes (parseStyle (FileId 0) "[headings.1]\nrule-after = { color = \"accent\" }\n") @?= ["G03013"],
      testCase "heading rules (golem-driver ADR 0027)" $ do
        let headingOf src = fmap (Map.lookup 2 . stHeadings) (parseStyle (FileId 0) src)
        fmap (fmap hsRuleAfter) (headingOf "[headings.2]\nrule-after = { space-before = \"0.25zw\" }\n")
          @?= Right (Just (Just (RuleSpec Nothing 19661 (Just (Zw 0.25)) (Just (Zw 0.25)) Nothing RuleSolid (Zw 0) Nothing True)))
        fmap (fmap hsRuleBefore) (headingOf "[headings.2]\nrule-before = false\n") @?= Right (Just Nothing)
        codes (parseStyle (FileId 0) "[headings.2]\nrule-before = true\n") @?= ["G03006"],
      testCase "the spaces of a rule in mm (golem-driver ADR 0035)" $ do
        let mm r = Abs (Sp (round (r * 72 * 65536 / 25.4 :: Rational)))
            spaces r = (rsSpaceBefore r, rsSpaceAfter r)
        fmap (fmap spaces . fst . (`paraRules` Just "sec")) (parseStyle (FileId 0) "[paragraph-styles.sec]\nrule-before = { space-before = \"3mm\", space-after = \"1.5mm\" }\n")
          @?= Right (Just (Just (mm 3), Just (mm 1.5)))
        fmap (fmap (fmap rsSpaceBefore . hsRuleAfter) . Map.lookup 2 . stHeadings) (parseStyle (FileId 0) "[headings.2]\nrule-after = { space-before = \"2mm\" }\n")
          @?= Right (Just (Just (Just (mm 2)))),
      testCase "[toc] leader (golem-driver ADR 0009)" $ do
        fmap stTocLeader (parseStyle (FileId 0) "[toc]\nleader = \"none\"\n") @?= Right "none"
        fmap stTocLeader (parseStyle (FileId 0) "") @?= Right "dots"
        codes (parseStyle (FileId 0) "[toc]\nleader = \"dash\"\n") @?= ["G03006"]
        codes (parseStyle (FileId 0) "[toc]\nfont = \"body\"\n") @?= ["G03136"],
      testCase "[tables] number and caption-position (docs/adr/0262)" $ do
        fmap stTableNumber (parseStyle (FileId 0) "") @?= Right "表{chapter}-{n}"
        fmap stTableCaption (parseStyle (FileId 0) "") @?= Right CaptionAbove
        fmap stTableNumber (parseStyle (FileId 0) "[tables]\nnumber = \"Table {n}\"\n") @?= Right "Table {n}"
        fmap stTableCaption (parseStyle (FileId 0) "[tables]\ncaption-position = \"above\"\n") @?= Right CaptionAbove
        fmap stTableCaption (parseStyle (FileId 0) "[tables]\ncaption-position = \"below\"\n") @?= Right CaptionBelow
        codes (parseStyle (FileId 0) "[tables]\ncaption-position = \"left\"\n") @?= ["G03006"]
        codes (parseStyle (FileId 0) "[tables]\ncaption-position = 1\n") @?= ["G03142"]
        codes (parseStyle (FileId 0) "[tables]\nnumber = \"表\"\n") @?= ["G03006"]
        codes (parseStyle (FileId 0) "[tables]\nnumber = \"表{x}\"\n") @?= ["G03006"]
        codes (parseStyle (FileId 0) "[tables]\nsize = \"8pt\"\n") @?= ["G03136"],
      testCase "root ADR 0509: [figures] caption-position, caption-align and caption-gap, and the errors of their values" $ do
        fmap (\s -> (stFigureCaptionPosition s, stFigureCaptionAlign s, stFigureCaptionGap s)) (parseStyle (FileId 0) "") @?= Right ("below", Nothing, Abs 0)
        fmap (\s -> (stFigureCaptionPosition s, stFigureCaptionAlign s, stFigureCaptionGap s)) (parseStyle (FileId 0) "[figures]\ncaption-position = \"side\"\ncaption-align = \"center\"\ncaption-gap = \"1zw\"\n") @?= Right ("side", Just "center", Zw 1)
        codes (parseStyle (FileId 0) "[figures]\ncaption-position = \"left\"\n") @?= ["G03006"]
        codes (parseStyle (FileId 0) "[figures]\ncaption-align = \"middle\"\n") @?= ["G03006"]
        codes (parseStyle (FileId 0) "[figures]\ncaption-gap = \"wide\"\n") @?= ["G03257"]
        codes (parseStyle (FileId 0) "[figures]\ncaption-gap = \"-1zw\"\n") @?= ["G03143"],
      testCase "root ADR 0509: [figures] number-style and title-style name character styles" $ do
        fmap (\s -> (stFigureNumberStyle s, stFigureTitleStyle s)) (parseStyle (FileId 0) "") @?= Right (Nothing, Nothing)
        fmap (\s -> (stFigureNumberStyle s, stFigureTitleStyle s)) (parseStyle (FileId 0) "[character-styles.num]\nsynthetic-bold = true\n\n[figures]\nnumber-style = \"num\"\ntitle-style = \"num\"\n") @?= Right (Just "num", Just "num")
        codes (parseStyle (FileId 0) "[figures]\nnumber-style = \"none\"\n") @?= ["G03013"]
        codes (parseStyle (FileId 0) "[figures]\ntitle-style = \"none\"\n") @?= ["G03013"],
      testCase "the built-in table is based on body without indents, and takes no indent, rule or background (docs/adr/0262, root ADR 0547 I2, I3: G03144)" $ do
        let s = defaultStyle
            noBase = fmap (\d -> d {psBasedOn = Nothing})
        noBase (paraStyle s (Just "table")) @?= noBase (paraStyle s Nothing)
        forM_ ["indent = \"1zw\"", "first-line-indent = \"-1zw\"", "end-indent = \"1mm\"", "rule-before = {}", "background = \"x\"", "padding = \"1mm\""] $ \kv ->
          codes (parseStyle (FileId 0) ("[color.swatches.x]\ncmyk = [0, 0, 0, 10]\n\n[paragraph-styles.table]\n" <> kv <> "\n")) @?= ["G03144"]
        let src = "[paragraph-styles.table]\nindent = \"0zw\"\n"
        codes (parseStyle (FileId 0) src) @?= []
        [(diagCode d, diagMessage d) | d <- styleNotices (FileId 0) src] @?= [(DiagnosticCode "G03100", "表のセルは字下げを掛けないので、table.indent = \"0zw\" は効果がありません")],
      testCase "a heading font must name a font role (golem-driver ADR 0003)" $ do
        codes (parseStyle (FileId 0) "[headings.1]\nfont = \"nope\"\n") @?= ["G03008"]
        codes (parseStyle (FileId 0) "[fonts.heading]\nlatin = \"h.otf\"\n\n[headings.1]\nfont = \"heading\"\n") @?= [],
      testCase "a style loads although the files it names do not exist (ADR 0004)" $
        void (loadStyle (FileId 0) (Just "[fonts.body]\nja = \"fonts/none.otf\"\n\n[color]\nintent = \"icc/none.icc\"\n")) @?= Right (),
      testCase "a style's font files are listed by role name, Japanese before Latin (ADR 0004)" $
        fmap fontFiles (loadStyle (FileId 0) (Just "[fonts.mono]\nlatin = \"m.otf\"\n\n[fonts.body]\nja = \"b.otf\"\nlatin = \"l.otf\"\n"))
          @?= Right [("body", "b.otf"), ("body", "l.otf"), ("mono", "m.otf")],
      testCase "ADR 0358: a role names an instance and the coordinates of axes" $ do
        let role src = fmap (\s -> (\fr -> (frInstance fr, frAxes fr)) <$> Map.lookup "body" (stFonts s)) (parseStyle (FileId 0) ("[fonts.body]\nja = \"b.otf\"\n" <> src))
        role "" @?= Right (Just (Nothing, []))
        role "instance = \"Bold\"\naxes = { wght = 650, wdth = 87.5, opsz = -1 }\n" @?= Right (Just (Just "Bold", [("opsz", -1), ("wdth", 87.5), ("wght", 650)]))
        role "axes = {}\n" @?= Right (Just (Nothing, [])),
      testCase "ADR 0358: an instance that is not a string, axes that are not a table of finite numbers (root ADR 0413: G03260 to G03263)" $
        forM_ [("instance = 3", "G03260"), ("instance = [\"Bold\"]", "G03260"), ("axes = 3", "G03261"), ("axes = [650]", "G03261"), ("axes = { wght = \"650\" }", "G03262"), ("axes = { wght = true }", "G03262"), ("axes = { wght = nan }", "G03263"), ("axes = { wght = inf }", "G03263"), ("axes = { wght = { v = 1 } }", "G03262")] $ \(kv, code) ->
          codes (parseStyle (FileId 0) ("[fonts.body]\nja = \"b.otf\"\n" <> kv <> "\n")) @?= [code],
      testCase "character style fonts name font roles (golem-driver ADR 0004)" $
        codes (parseStyle (FileId 0) "[character-styles.term]\nfont = \"nope\"\n") @?= ["G03008"],
      styleTests,
      testCase "root ADR 0398 A1: separator styles load by name" $ do
        let src = "[separators.default]\nkind = \"blank\"\nlines = 2\n\n[separators.scene]\nkind = \"text\"\ntext = \"＊\"\nspace-before = 1\nspace-after = 1\n"
        fmap stSeparators (parseStyle (FileId 0) src)
          @?= Right (Map.fromList [("default", SeparatorBlank 2), ("scene", SeparatorText 1 1 "center" "＊" Nothing)]),
      testCase "root ADR 0398 A5, root ADR 0547 I2, I3: invalid separator definitions report the code of their cause" $ do
        codes (parseStyle (FileId 0) "[separators.default]\nkind = \"blank\"\nlines = 0\n") @?= ["G03143"]
        codes (parseStyle (FileId 0) "[separators.default]\nkind = \"text\"\ntext = \"x\\ny\"\n") @?= ["G03006"]
        codes (parseStyle (FileId 0) "[separators.default]\nkind = \"rule\"\n[separators.default.rule]\nspace-before = \"0pt\"\n") @?= ["G03136"]
        codes (parseStyle (FileId 0) "[separators.default]\nkind = \"rule\"\n[separators.default.rule]\nkeep-in-column = true\n") @?= ["G03136"],
      testCase "root ADR 0398 A5: separator function path stays inside the project" $
        codes (parseStyle (FileId 0) "[separators.default]\nfunction = \"../scene.emet\"\ncommand = \"scene\"\n") @?= ["G03003"],
      runningHeadTests,
      localStyleTests,
      akiTests,
      regexStyleTests,
      testCase "[page] bleed (golem-pdf ADR 0004)" $ do
        fmap (fmap pageBleed . stPage) (parseStyle (FileId 0) "[page]\nsize = \"A6\"\nbleed = \"3mm\"\n") @?= Right (Just 557314)
        fmap (fmap pageBleed . stPage) (parseStyle (FileId 0) "[page]\nsize = \"A6\"\n") @?= Right (Just 0)
        codes (parseStyle (FileId 0) "[page]\nsize = \"A6\"\nbleed = \"1zw\"\n") @?= ["G03006"],
      testGroup "page size by dimensions (ADR 0005)" pageSizeTests,
      silenceTests,
      silenceInfoTests,
      pluginDataTests,
      pluginPathTests,
      pdfConformanceTests,
      pdfVersionTests,
      pdfScreenTableTests,
      markdownTableTests,
      pageNumberingTests,
      indexStyleTests,
      hiddenFolioTests,
      findCycleTests,
      testCase "marks is not a key of the manifest (golem-pdf ADR 0004)" $
        withProject [("manifest.toml", manifest ["\"a.gm\""] <> "\n[targets.pdf]\nmarks = \"japanese\"\n"), ("a.gm", "")] $ \root ->
          loadProject root >>= (@?= ["G03136"]) . codes,
      testCase "root_adr0718_i3_hash_mismatch: pinned sha256 accepts lowercase 64 hex and rejects mismatches with G08021" $ do
        let goodSha = "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad" -- sha256("abc")
            src sha =
              T.unlines
                [ "[fonts.body]",
                  "ja = \"fonts/body.otf\"",
                  "ja-sha256 = \"" <> sha <> "\"",
                  "ja-version = \"1.0.0\"",
                  "unicode-fonts = [{ match = [\"gc=P\"], font = \"fonts/punct.otf\", sha256 = \"" <> sha <> "\", version = \"2.0\" }]"
                ]
        codes (parseStyle (FileId 0) (src "not-a-sha256")) @?= ["G03006"]
        codes (parseStyle (FileId 0) (src (T.toUpper goodSha))) @?= ["G03006"]
        case parseStyle (FileId 0) (src goodSha) of
          Left ds -> assertFailure (show ds)
          Right st -> do
            let roles = Map.toAscList (stFonts st)
            ok <- fontHashDiagnostics (FileId 0) (src goodSha) True roles (\_ -> pure (Just "abc"))
            ok @?= []
            ds <- fontHashDiagnostics (FileId 0) (src goodSha) True roles (\p -> pure (if p == "fonts/body.otf" then Just "other" else Just "abc"))
            case ds of
              [d] -> do
                diagCode d @?= DiagnosticCode "G08021"
                diagSeverity d @?= Error
                lookup "path" (diagFacts d) @?= Just (FactText "fonts/body.otf")
                lookup "role" (diagFacts d) @?= Just (FactText "body")
                lookup "script" (diagFacts d) @?= Just (FactText "ja")
                lookup "sha256" (diagFacts d) @?= Just (FactText goodSha)
              _ -> assertFailure ("expected 1 G08021, got " <> show ds)
            dsUni <- fontHashDiagnostics (FileId 0) (src goodSha) True roles (\p -> pure (if p == "fonts/punct.otf" then Just "other" else Just "abc"))
            case dsUni of
              [d] -> do
                diagCode d @?= DiagnosticCode "G08021"
                lookup "script" (diagFacts d) @?= Just (FactText "unicode")
              _ -> assertFailure ("expected 1 G08021, got " <> show dsUni)
    ]

-- | The paths findCycles returns are non-empty (docs/adr ADR 0027).
findCycleTests :: TestTree
findCycleTests =
  testGroup
    "findCycles (docs/adr ADR 0027)"
    [ testCase "a self-import is one path of length 1" $
        paths [(1, [1])] @?= [[1]],
      testCase "a -> b -> a is one path of length 2" $
        paths [(1, [2]), (2, [1])] @?= [[1, 2]],
      testCase "a -> b -> c -> a is one path of length 3" $
        paths [(1, [2]), (2, [3]), (3, [1])] @?= [[1, 2, 3]],
      testCase "a graph without cycles has none" $
        paths [(1, [2, 3]), (2, [3]), (3, [])] @?= [],
      testCase "the files before a cycle are not in its path" $
        paths [(1, [2]), (2, [3]), (3, [2])] @?= [[2, 3]],
      testCase "each import site along a path is the one that leaves its file" $
        map (map (\(FileId f, s) -> (f, isPath s)) . NE.toList) (findCycles (graph [(1, [2]), (2, [3]), (3, [2])])) @?= [[(2, "3"), (3, "2")]],
      testCase "two cycles through one file are two paths, in the order of the edges" $
        paths [(1, [3, 2]), (2, [1]), (3, [1])] @?= [[1, 3], [1, 2]],
      testCase "topoOrder: a file after the files it imports, ties by file id; a cycle at the end" $ do
        order [(1, [3]), (2, []), (3, [])] @?= [2, 3, 1]
        order [(1, []), (2, [1]), (3, [1, 2])] @?= [1, 2, 3]
        order [(3, []), (2, [3]), (1, [2])] @?= [3, 2, 1]
        order [(1, [2]), (2, [1]), (3, [])] @?= [3, 1, 2]
    ]
  where
    site t = ImportSite (T.pack (show t)) (ImportAll "x" (mkSpan (FileId 0) 0 0)) (mkSpan (FileId 0) 0 0)
    graph es = ImportGraph (Map.fromList [(FileId f, [(FileId t, site t) | t <- ts]) | (f, ts) <- es])
    order :: [(Int, [Int])] -> [Int]
    order = map (\(FileId f) -> f) . topoOrder . graph
    paths :: [(Int, [Int])] -> [[Int]]
    paths = map (map (\(FileId f, _) -> f) . NE.toList) . findCycles . graph

-- | [hidden-folio] (golem-driver ADR 0021).
hiddenFolioTests :: TestTree
hiddenFolioTests =
  testGroup
    "[hidden-folio] (golem-driver ADR 0021)"
    [ testCase "the defaults without [hidden-folio]" $
        fmap stHiddenFolio (parseStyle (FileId 0) "") @?= Right (HiddenFolio True HiddenUnnumbered (Abs (6 * 65536)) (Abs 278657) False Nothing False),
      testCase "root ADR 0365 I1: gutter uses the effective size" $ do
        let source explicit = "[character-styles.hidden]\nsize = \"12pt\"\n[hidden-folio]\ncharacter-style = \"hidden\"\ngutter = \"4pt\"\n" <> explicit
        codes (parseStyle (FileId 0) (source "")) @?= ["G03029"]
        codes (parseStyle (FileId 0) (source "size = \"6pt\"\n")) @?= [],
      testCase "root ADR 0365 I1: unknown character style is diagnosed" $
        codes (parseStyle (FileId 0) "[hidden-folio]\ncharacter-style = \"absent\"\n") @?= ["G03013"],
      testCase "the four keys are read" $
        fmap stHiddenFolio (parseStyle (FileId 0) "[hidden-folio]\nenabled = false\npages = \"all\"\nsize = \"8Q\"\ngutter = \"2mm\"\n")
          @?= Right (HiddenFolio False HiddenAll (Abs 371543) (Abs 371543) True Nothing True),
      testCase "root ADR 0547 I2: zw and an unknown pages are G03006, a size or gutter of 0 or less G03143, an unknown key G03136" $ do
        mapM_
          (\(body, c) -> codes (parseStyle (FileId 0) ("[hidden-folio]\n" <> body <> "\n")) @?= [c])
          [("size = \"1zw\"", "G03006"), ("gutter = \"-1mm\"", "G03143"), ("size = \"0pt\"", "G03143"), ("pages = \"blank\"", "G03006"), ("font = \"body\"", "G03136"), ("gutter = \"1zw\"", "G03006")]
        codes (parseStyle (FileId 0) "[hidden-folio]\nsize = \"abc\"\n") @?= ["G03257"],
      testCase "a gutter less than half the size is G03029 at gutter, with the values to fix (golem-driver ADR 0041)" $ do
        let src = "[hidden-folio]\nsize = \"6pt\"\ngutter = \"2pt\"\n"
        case parseStyle (FileId 0) src of
          Left [d] -> do
            diagCode d @?= DiagnosticCode "G03029"
            diagMessage d @?= "[hidden-folio] の gutter（0.71mm）が size（2.12mm）の半分（1.06mm）より小さいため、隠しノンブルの数字が仕上がりの線を越えます（gutter を 1.06mm 以上にするか、size を 1.41mm 以下にします）"
            spanStart (diagSpan d) @?= T.length "[hidden-folio]\nsize = \"6pt\"\ngutter = "
            map fst (diagFacts d) @?= ["gutter", "size", "min-gutter", "max-size"]
          other -> assertFailure (show (void other)),
      testCase "a length of exactly half a hundredth of a mm rounds half to even (docs/adr ADR 0103)" $
        -- 27pt is exactly 9.525mm, 60pt about 21.167mm
        case parseStyle (FileId 0) "[hidden-folio]\nsize = \"60pt\"\ngutter = \"27pt\"\n" of
          Left [d] -> assertBool (T.unpack (diagMessage d)) ("gutter（9.52mm）が size（21.17mm）の半分（10.58mm）" `T.isInfixOf` diagMessage d)
          other -> assertFailure (show (void other)),
      testCase "a size of 8mm with the default gutter is G03029 at size (golem-driver ADR 0041)" $
        case parseStyle (FileId 0) "[hidden-folio]\nsize = \"8mm\"\n" of
          Left [d] -> (diagCode d, spanStart (diagSpan d)) @?= (DiagnosticCode "G03029", T.length "[hidden-folio]\nsize = ")
          other -> assertFailure (show (void other)),
      testCase "the gutter and the size the message names pass, 0.01mm past them do not (golem-driver ADR 0041)" $
        forM_ [("6pt", "2pt"), ("8mm", "1.5mm"), ("13Q", "1mm"), ("7pt", "0.5mm"), ("60pt", "27pt")] $ \(size, gutter) -> do
          let style s g = "[hidden-folio]\nsize = \"" <> s <> "\"\ngutter = \"" <> g <> "\"\n"
          (minGutter, maxSize) <- case parseStyle (FileId 0) (style size gutter) of
            Left [d] | diagCode d == DiagnosticCode "G03029" -> pure (bounds (diagMessage d))
            other -> assertFailure (show (void other))
          codes (parseStyle (FileId 0) (style size (mmText minGutter))) @?= []
          codes (parseStyle (FileId 0) (style (mmText maxSize) gutter)) @?= []
          codes (parseStyle (FileId 0) (style size (mmText (minGutter - 1 % 100)))) @?= ["G03029"]
          codes (parseStyle (FileId 0) (style (mmText (maxSize + 1 % 100)) gutter)) @?= ["G03029"],
      testCase "a gutter of exactly half the size is no error (golem-driver ADR 0041)" $
        codes (parseStyle (FileId 0) "[hidden-folio]\nsize = \"6pt\"\ngutter = \"3pt\"\n") @?= [],
      testCase "G03029 also when the hidden folio is not enabled (golem-driver ADR 0041)" $
        codes (parseStyle (FileId 0) "[hidden-folio]\nenabled = false\nsize = \"6pt\"\ngutter = \"2pt\"\n") @?= ["G03029"],
      testCase "a gutter in zw is still G03006, not G03029 (golem-driver ADR 0041)" $
        codes (parseStyle (FileId 0) "[hidden-folio]\nsize = \"6pt\"\ngutter = \"1zw\"\n") @?= ["G03006"],
      testCase "G03029 comes with the other checks; a schema error stops the reading (golem-driver ADR 0041)" $ do
        let hf = "[hidden-folio]\nsize = \"6pt\"\ngutter = \"2pt\"\n"
            grid = "[page]\nsize = \"A5\"\n[page.grid]\nfont-size = \"10pt\"\ncharacters = 40\nlines = 30\nline-pitch = \"16pt\"\nposition = { top = \"14mm\", gutter = \"14mm\" }\n"
        Set.fromList (codes (parseStyle (FileId 0) (grid <> "[paragraph-styles.body]\nsize = \"30Q\"\n" <> hf))) @?= Set.fromList ["G03011", "G03029"]
        codes (parseStyle (FileId 0) (hf <> "font = \"body\"\n")) @?= ["G03136"]
    ]
  where
    -- the gutter and the size in mm the message of G03029 names
    bounds m = (mmIn "gutter を " m, mmIn "size を " m)
    mmIn key m = case T.breakOn "mm" (T.drop (T.length key) (snd (T.breakOn key m))) of
      (n, _) -> case T.splitOn "." n of
        [i, f] -> fromInteger (read (T.unpack i)) + read (T.unpack f) % 100
        _ -> error (T.unpack m)
    -- a length in mm to two decimals
    mmText :: Rational -> Text
    mmText r =
      let c = round (r * 100) :: Integer
       in T.pack (show (c `div` 100) <> "." <> (if c `mod` 100 < 10 then "0" else "") <> show (c `mod` 100) <> "mm")

-- | [index] (docs/adr ADR 0025).
indexStyleTests :: TestTree
indexStyleTests =
  testGroup
    "[index] (docs/adr ADR 0025)"
    [ testCase "columns and column-gap are read" $ do
        let src = "[index]\ncolumns = 2\ncolumn-gap = \"2zw\"\n"
        fmap stIndex (parseStyle (FileId 0) src) @?= Right (Just (IndexStyle (Just 2) (Just (Zw 2)) (T.length "[index]\ncolumns = ") True))
        fmap (fmap ixColumnGap . stIndex) (parseStyle (FileId 0) "[index]\ncolumns = 2\n") @?= Right (Just Nothing)
        fmap stIndex (parseStyle (FileId 0) "") @?= Right Nothing,
      testCase "a columns that is not an integer of 1 or more is G03025 at the value" $
        mapM_
          ( \v -> do
              let src = "[index]\ncolumns = " <> v <> "\n"
                  r = parseStyle (FileId 0) src
              codes r @?= ["G03025"]
              either (map (spanStart . diagSpan)) (const []) r @?= [T.length "[index]\ncolumns = "]
          )
          ["0", "1.5", "\"2\""],
      testCase "a column-gap that is negative or not a dimension is G03025" $ do
        codes (parseStyle (FileId 0) "[index]\ncolumns = 2\ncolumn-gap = \"-1zw\"\n") @?= ["G03025"]
        codes (parseStyle (FileId 0) "[index]\ncolumns = 2\ncolumn-gap = \"abc\"\n") @?= ["G03257"],
      testCase "section-headings is read, true without it (docs/adr/0265)" $ do
        fmap (fmap ixSectionHeadings . stIndex) (parseStyle (FileId 0) "[index]\nsection-headings = false\n") @?= Right (Just False)
        fmap (fmap ixSectionHeadings . stIndex) (parseStyle (FileId 0) "[index]\ncolumns = 2\n") @?= Right (Just True)
        fmap indexSectionHeadings (parseStyle (FileId 0) "") @?= Right True
        fmap indexSectionHeadings (parseStyle (FileId 0) "[index]\nsection-headings = false\n") @?= Right False,
      testCase "a section-headings that is not a boolean is G03025 at the value (docs/adr/0265)" $ do
        let r = parseStyle (FileId 0) "[index]\nsection-headings = \"yes\"\n"
        codes r @?= ["G03025"]
        either (map (spanStart . diagSpan)) (const []) r @?= [T.length "[index]\nsection-headings = "],
      testCase "an unknown key of [index] is G03136 (root ADR 0547)" $
        codes (parseStyle (FileId 0) "[index]\ncolums = 2\n") @?= ["G03136"]
    ]

-- | Character and paragraph styles (docs/adr ADR 0005).
styleTests :: TestTree
styleTests =
  testGroup
    "character and paragraph styles (docs/adr ADR 0005)"
    [ testCase "the built-in toc-1 to toc-6 and toc-page-number; a table of toc-<l> overrides the keys it writes (docs/adr/0264)" $ do
        s <- parsed ""
        [(psBasedOn d, psSize d, psIndent d, psFirstLineIndent d, psEndIndent d) | l <- [1 .. 6 :: Int], Just d <- [Map.lookup ("toc-" <> T.pack (show l)) (stParaStyles s)]]
          @?= [(Just "body", Just (Zw 1), Just (Zw (fromIntegral (l - 1))), Just (Zw 0), Just (Zw 0)) | l <- [1 .. 6 :: Int]]
        Map.member "toc-page-number" (stCharStyles s) @?= True
        s' <- parsed "[fonts.gothic]\nja = \"g.otf\"\n\n[paragraph-styles.toc-2]\nfont = \"gothic\"\nspace-before = 1\n"
        fmap (\d -> (psFont d, psSpaceBefore d, psIndent d, psSize d)) (Map.lookup "toc-2" (stParaStyles s')) @?= Just (Just "gothic", Just 1, Just (Zw 1), Just (Zw 1)),
      testGroup "the keep options of paragraph styles (docs/adr/0261)" keepOptionTests,
      testGroup "the opening-indent of paragraph styles (root ADR 0788)" openingIndentTests,
      testGroup "the line adjustment of paragraph styles (docs/adr/0274)" lineAdjustmentTests,
      testGroup "the order of the places of line adjustment (docs/adr/0278)" adjustOrderTests,
      testCase "the built-in styles" $ do
        s <- parsed ""
        (charStyle s "strong" >>= csSyntheticBold) @?= Just True
        (charStyle s "italic" >>= csSyntheticItalic) @?= Just True
        (charStyle s "bold" >>= csSyntheticBold) @?= Just True
        charStyle s "nope" @?= Nothing
        (paraStyle s (Just "verse") >>= psLineBreaks) @?= Just KeepLines
        (paraStyle s (Just "verse") >>= psSpaceBetween) @?= Just 1
        (paraStyle s Nothing >>= psLineBreaks) @?= Just JoinLines
        (paraStyle s Nothing >>= psSpaceBetween) @?= Just 0
        paraStyle s (Just "nope") @?= Nothing
        noBase (paraStyle s (Just "caption")) @?= noBase (paraStyle s Nothing)
        noBase (paraStyle s (Just "sidenote")) @?= noBase (paraStyle s Nothing)
        Map.keys (stParaStyles s) @?= ["body", "caption", "code", "display-math", "sidenote", "table", "toc-1", "toc-2", "toc-3", "toc-4", "toc-5", "toc-6", "verse"]
        Map.keys (stCharStyles s) @?= ["bold", "code", "italic", "no-break", "note-mark", "strong", "subscript", "superscript", "theorem-name", "toc-page-number", "url"],
      testCase "a user definition overrides the keys it writes" $ do
        s <- parsed "[paragraph-styles.caption]\nsize = \"0.8zw\"\n"
        (paraStyle s (Just "caption") >>= psSize) @?= Just (Zw (4 / 5))
        (paraStyle s (Just "caption") >>= psLineBreaks) @?= Just JoinLines
        t <- parsed "[character-styles.strong]\nbased-on = \"italic\"\n"
        (charStyle t "strong" >>= csSyntheticItalic) @?= Just True
        (charStyle t "strong" >>= csSyntheticBold) @?= Nothing
        u <- parsed "[fonts.gothic]\nja = \"g.otf\"\n\n[character-styles.bold]\nfont = \"gothic\"\n"
        (charStyle u "bold" >>= csFont) @?= Just "gothic"
        (charStyle u "bold" >>= csSyntheticBold) @?= Just True
        (charStyle u "strong" >>= csFont) @?= Just "gothic",
      testCase "a new paragraph style is based on body" $ do
        s <- parsed "[fonts.heading]\nlatin = \"h.otf\"\n\n[paragraph-styles.quote]\nfont = \"heading\"\nspace-between = 2\n"
        (paraStyle s (Just "quote") >>= psFont) @?= Just "heading"
        (paraStyle s (Just "quote") >>= psSpaceBetween) @?= Just 2
        (paraStyle s (Just "quote") >>= psLineBreaks) @?= Just JoinLines
        t <- parsed "[character-styles.term]\ncolor = \"accent\"\n\n[color.swatches]\naccent = { cmyk = [0, 80, 100, 0] }\n"
        (charStyle t "term" >>= csColor) @?= Just "accent",
      testCase "references between styles (G03013)" $ do
        codes (parseStyle (FileId 0) "[character-styles.a]\nbased-on = \"nope\"\n") @?= ["G03013"]
        codes (parseStyle (FileId 0) "[character-styles.a]\nbased-on = \"b\"\n\n[character-styles.b]\nbased-on = \"a\"\n") @?= ["G03147"]
        codes (parseStyle (FileId 0) "[paragraph-styles.a]\nbased-on = \"a\"\n") @?= ["G03147"]
        codes (parseStyle (FileId 0) "[paragraph-styles.body]\nbased-on = \"verse\"\n") @?= ["G03148"]
        codes (parseStyle (FileId 0) "[character-styles.term]\ncolor = \"accent\"\n") @?= ["G03013"],
      testCase "a paragraph style larger than the grid (G03011)" $ do
        let grid = "[page]\nsize = \"B6\"\n\n[page.grid]\nfont-size = \"13Q\"\ncharacters = 30\nlines = 20\nline-pitch = \"22H\"\nposition = { top = \"18mm\", gutter = \"20mm\" }\n\n"
        codes (parseStyle (FileId 0) (grid <> "[paragraph-styles.big]\nsize = \"2zw\"\n")) @?= ["G03011"]
        codes (parseStyle (FileId 0) (grid <> "[paragraph-styles.small]\nsize = \"0.9zw\"\n")) @?= []
        codes (parseStyle (FileId 0) (grid <> "[paragraph-styles.big]\nsize = \"14Q\"\n")) @?= ["G03011"],
      testCase "a paragraph style font must name a font role (G03008)" $
        codes (parseStyle (FileId 0) "[paragraph-styles.quote]\nfont = \"nope\"\n") @?= ["G03008"],
      testCase "names and values (G03006)" $ do
        codes (parseStyle (FileId 0) "[character-styles.Term]\nsize = \"1zw\"\n") @?= ["G03146"]
        codes (parseStyle (FileId 0) "[paragraph-styles.quote]\nline-breaks = \"x\"\n") @?= ["G03006"]
        codes (parseStyle (FileId 0) "[paragraph-styles.quote]\nspace-between = -1\n") @?= ["G03143"]
        codes (parseStyle (FileId 0) "[paragraph-styles.quote]\nleading = 1\n") @?= ["G03136"],
      testCase "retired keys name what replaces them" $ do
        messages (parseStyle (FileId 0) "[emphasis]\nstrong = \"bold\"\n") `hasAll` ["G03145", "character-styles"]
        messages (parseStyle (FileId 0) "[verse]\nstanza-gap = 1\n") `hasAll` ["G03145", "paragraph-styles.verse"]
    ]
  where
    parsed src = either (\ds -> assertFailure (show ds) >> error "unreachable") pure (parseStyle (FileId 0) src)
    noBase = fmap (\d -> d {psBasedOn = Nothing})
    messages = either (map (\d -> let DiagnosticCode c = diagCode d in c <> " " <> diagMessage d)) (const [])
    hasAll ms needles = assertBool (show ms) (not (null ms) && all (\n -> any (n `T.isInfixOf`) ms) needles)

-- | The table [endnotes] of the endnotes, a channel apart from the notes (root ADR 0412).
endnoteStyleTests :: TestTree
endnoteStyleTests =
  testGroup
    "[endnotes] (root ADR 0412)"
    [ testCase "root ADR 0412 I1: without [endnotes], the endnotes are numbered per chapter, marked {n} with note-mark, and take no other style" $ do
        s <- parsed ""
        let e = endnoteStyle s
        (stNotesNumbering e, stNotesMarkFormat e, stNotesMarkStyle e) @?= (NumberPerChapter, MarkFormat "" arabic "", "note-mark")
        (stNotesBodyMarkStyle e, stNotesMarkFlat e, stNotesBodyStyle e, stNotesHeadingStyle e) @?= (Nothing, False, Nothing, Nothing),
      testCase "root ADR 0412 I1: the keys of [notes] are not inherited by the endnotes" $ do
        s <- parsed "[paragraph-styles.small]\nsize = \"0.8zw\"\n[notes]\nnumbering = \"book\"\nmark-format = \"†{n}\"\nmark-style = \"strong\"\nbody-mark-style = \"strong\"\nmark-shape = \"flat\"\nbody-style = \"small\"\nheading-style = \"small\"\n[notes.chapter-end]\nbody-style = \"small\"\nheading-style = \"small\"\n"
        let e = noteStyleFor PlaceChapterEnd (endnoteStyle s)
        (stNotesNumbering e, stNotesMarkFormat e, stNotesMarkStyle e) @?= (NumberPerChapter, MarkFormat "" arabic "", "note-mark")
        (stNotesBodyMarkStyle e, stNotesMarkFlat e, stNotesBodyStyle e, stNotesHeadingStyle e) @?= (Nothing, False, Nothing, Nothing),
      testCase "root ADR 0412 I1: each key of [endnotes] is read as the key of [notes] of the same name" $ do
        s <- parsed "[paragraph-styles.small]\nsize = \"0.8zw\"\n[endnotes]\nnumbering = \"file\"\nmark-format = \"［{n:kanji}］\"\nmark-style = \"strong\"\nbody-mark-style = \"bold\"\nmark-shape = \"flat\"\nbody-style = \"small\"\nheading-style = \"caption\"\n"
        let e = endnoteStyle s
        (stNotesNumbering e, stNotesMarkFormat e, stNotesMarkStyle e) @?= (NumberPerFile, MarkFormat "［" kanjiNotation "］", "strong")
        (stNotesBodyMarkStyle e, stNotesMarkFlat e, stNotesBodyStyle e, stNotesHeadingStyle e) @?= (Just "bold", True, Just "small", Just "caption")
        -- the notes keep their own values
        (stNotesNumbering s, stNotesMarkFormat s) @?= (NumberPerChapter, MarkFormat "*" arabic ""),
      testCase "root ADR 0412 I5: [endnotes] numbering = \"page\" is one G03278 at the value" $ do
        let src = "[endnotes]\nnumbering = \"page\"\n"
        [(diagCode d, diagSeverity d, spanStart (diagSpan d)) | d <- fromLeft [] (parseStyle (FileId 0) src)] @?= [(DiagnosticCode "G03278", Error, 23)]
        -- [notes] numbering = "page" stays a value of the notes
        codes (parseStyle (FileId 0) "[notes]\nnumbering = \"page\"\n[endnotes]\nnumbering = \"chapter\"\n") @?= [],
      testCase "root ADR 0412: the values of [endnotes] are checked as those of [notes]" $ do
        codes (parseStyle (FileId 0) "[endnotes]\nnumbering = \"section\"\n") @?= ["G03006"]
        codes (parseStyle (FileId 0) "[endnotes]\nmark-format = \"{n}{n}\"\n") @?= ["G03006"]
        codes (parseStyle (FileId 0) "[endnotes]\nmark-shape = \"tall\"\n") @?= ["G03006"]
        codes (parseStyle (FileId 0) "[endnotes]\nplacement = \"page-foot\"\n") @?= ["G03136"]
        codes (parseStyle (FileId 0) "[endnotes]\nmark-style = \"nothing\"\n") @?= ["G03013"]
        codes (parseStyle (FileId 0) "[endnotes]\nbody-style = \"nothing\"\n") @?= ["G03013"]
    ]
  where
    parsed src = either (\ds -> assertFailure (show ds) >> error "unreachable") pure (parseStyle (FileId 0) src)

-- | The paragraph styles of the bodies of notes and of the title of their list (docs/adr/0366).
noteBodyStyleTests :: TestTree
noteBodyStyleTests =
  testGroup
    "the paragraph styles of notes (docs/adr/0366)"
    [ testCase "root ADR 0404 I1: footnote and chapter-end accept separate paragraph styles" $
        codes (parseStyle (FileId 0) "[notes.footnote]\nbody-style = \"caption\"\n[notes.chapter-end]\nbody-style = \"sidenote\"\nheading-style = \"caption\"\n") @?= [],
      testCase "root ADR 0404 I1: placement overrides are independent" $ do
        let st = defaultStyle {stNotesBodyStyle = Just "body", stNotesHeadingStyle = Just "caption", stFootnoteBodyStyle = Just "sidenote"}
        stNotesBodyStyle (noteStyleFor PlaceFoot st) @?= Just "sidenote"
        stNotesBodyStyle (noteStyleFor PlaceChapterEnd st) @?= Just "body"
        stNotesHeadingStyle (noteStyleFor PlaceChapterEnd st) @?= Just "caption",
      testCase "root ADR 0404 I2: omitted placement overrides preserve common defaults" $
        forM_ [Nothing, Just "body", Just "caption"] $ \body ->
          forM_ [Nothing, Just "caption"] $ \heading ->
            forM_ [PlaceFoot, PlaceChapterEnd] $ \placement -> do
              let st = defaultStyle {stNotesBodyStyle = body, stNotesHeadingStyle = heading}
              (stNotesBodyStyle (noteStyleFor placement st), stNotesHeadingStyle (noteStyleFor placement st)) @?= (body, heading),
      testCase "root ADR 0404 I1: unknown placement styles are diagnosed at configuration reading" $
        codes (parseStyle (FileId 0) "[notes.chapter-end]\nbody-style = \"absent\"\n") @?= ["G03013"],
      testCase "ADR 0366 I1: without the keys, the body and the title take no paragraph style" $
        case parseStyle (FileId 0) "" of
          Left ds -> assertFailure (show ds)
          Right s -> (stNotesBodyStyle s, stNotesHeadingStyle s) @?= (Nothing, Nothing),
      testCase "ADR 0366 I1: body-style and heading-style are read each on its own" $ do
        let keysOf src = either (const Nothing) (\s -> Just (stNotesBodyStyle s, stNotesHeadingStyle s)) (parseStyle (FileId 0) ("[paragraph-styles.small]\nsize = \"0.8zw\"\n[notes]\n" <> src))
        keysOf "body-style = \"small\"\n" @?= Just (Just "small", Nothing)
        keysOf "heading-style = \"small\"\n" @?= Just (Nothing, Just "small")
        keysOf "body-style = \"small\"\nheading-style = \"caption\"\n" @?= Just (Just "small", Just "caption"),
      testCase "ADR 0366: a paragraph style that does not exist is G03013 at the key" $ do
        codes (parseStyle (FileId 0) "[notes]\nbody-style = \"nothing\"\n") @?= ["G03013"]
        codes (parseStyle (FileId 0) "[notes]\nheading-style = \"nothing\"\n") @?= ["G03013"]
        let ms = either (map diagMessage) (const []) (parseStyle (FileId 0) "[notes]\nheading-style = \"nothing\"\n")
        assertBool (show ms) (any ("[notes] の heading-style の段落スタイルがありません: nothing" `T.isInfixOf`) ms)
        -- a character style is not a paragraph style
        codes (parseStyle (FileId 0) "[character-styles.mark]\nsize = \"0.5zw\"\n[notes]\nbody-style = \"mark\"\n") @?= ["G03013"],
      testCase "ADR 0366: the values are strings" $
        codes (parseStyle (FileId 0) "[notes]\nbody-style = 1\n") @?= ["G03142"]
    ]

-- | The marks of notes: their format, their character styles and mark-size (docs/adr/0177).
noteMarkTests :: TestTree
noteMarkTests =
  testGroup
    "the marks of notes (docs/adr/0177)"
    [ testCase "without [notes]: *{n} in Arabic, note-mark and no character style for the body mark" $
        case parseStyle (FileId 0) "" of
          Left ds -> assertFailure (show ds)
          Right s -> do
            stNotesMarkFormat s @?= MarkFormat "*" arabic ""
            stNotesMarkStyle s @?= "note-mark"
            stNotesBodyMarkStyle s @?= Nothing
            stNotesMarkSize s @?= Nothing
            (csSize =<< Map.lookup "note-mark" (stCharStyles s)) @?= Just (Zw (1 % 2)),
      testCase "the formats of mark-format" $ do
        let formatOf v = either (const Nothing) (Just . stNotesMarkFormat) (parseStyle (FileId 0) ("[notes]\nmark-format = " <> v <> "\n"))
        formatOf "\"{n}\"" @?= Just (MarkFormat "" arabic "")
        formatOf "'（{n:kanji}）'" @?= Just (MarkFormat "（" kanjiNotation "）")
        formatOf "\"{n:circled}\"" @?= Just (MarkFormat "" circledNotation "")
        formatOf "\"{n:asterisks}\"" @?= Just (MarkFormat "" asterisksNotation "")
        formatOf "\"{n:note-symbols}\"" @?= Just (MarkFormat "" noteSymbolsNotation "")
        formatOf "'\\{{n}\\}'" @?= Just (MarkFormat "{" arabic "}")
        formatOf "\"注{n}\"" @?= Just (MarkFormat "注" arabic ""),
      testCase "wrong formats of mark-format are G03006" $
        mapM_
          (\v -> codes (parseStyle (FileId 0) ("[notes]\nmark-format = " <> v <> "\n")) @?= ["G03006"])
          ["\"注\"", "\"{n}-{n}\"", "\"{x}\"", "\"{n:x}\"", "\"{n}{x}\"", "\"{n\"", "\"{{n}}\"", "'{n}\\'"],
      testCase "mark-style and body-mark-style take any character style" $ do
        let src =
              "[character-styles.mark]\nsize = \"0.6zw\"\nbaseline-shift = \"0.1zw\"\ntracking = 50\n"
                <> "[notes]\nmark-style = \"mark\"\nbody-mark-style = \"code\"\n"
        case parseStyle (FileId 0) src of
          Left ds -> assertFailure (show ds)
          Right s -> do
            stNotesMarkStyle s @?= "mark"
            stNotesBodyMarkStyle s @?= Just "code"
        codes (parseStyle (FileId 0) "[character-styles.mark]\ntracking = 50\n[notes]\nmark-style = \"mark\"\nbody-mark-style = \"mark\"\n") @?= [],
      testCase "mark-style takes the built-in code too (docs/adr/0177)" $ do
        codes (parseStyle (FileId 0) "[notes]\nmark-style = \"code\"\n") @?= []
        fmap stNotesMarkStyle (first (const ()) (parseStyle (FileId 0) "[notes]\nmark-style = \"code\"\nbody-mark-style = \"code\"\n")) @?= Right "code"
        fmap stNotesBodyMarkStyle (first (const ()) (parseStyle (FileId 0) "[notes]\nmark-style = \"code\"\nbody-mark-style = \"code\"\n")) @?= Right (Just "code"),
      testCase "a character style that does not exist is G03013" $ do
        codes (parseStyle (FileId 0) "[notes]\nmark-style = \"nothing\"\n") @?= ["G03013"]
        codes (parseStyle (FileId 0) "[notes]\nbody-mark-style = \"nothing\"\n") @?= ["G03013"],
      testCase "ADR 0363: marker-style of [lists] takes a character style; one that does not exist is G03013" $ do
        fmap (lsMarkerStyle . stLists) (first (const ()) (parseStyle (FileId 0) "[character-styles.accent]\nsynthetic-bold = true\n[lists]\nmarker-style = \"accent\"\n")) @?= Right (Just "accent")
        fmap (lsMarkerStyle . stLists) (first (const ()) (parseStyle (FileId 0) "[lists]\nmarker-style = \"strong\"\n")) @?= Right (Just "strong")
        fmap (lsMarkerStyle . stLists) (first (const ()) (parseStyle (FileId 0) "[lists]\ngap = \"1zw\"\n")) @?= Right Nothing
        codes (parseStyle (FileId 0) "[lists]\nmarker-style = \"nothing\"\n") @?= ["G03013"],
      testCase "ADR 0371: marker-style of [sidenotes] takes a character style; one that does not exist is G03013" $ do
        let sn = "[sidenotes]\nwidth = \"6zw\"\ngap = \"1zw\"\nmarker = \"symbol\"\n"
        fmap (fmap snMarkerStyle . stSidenotes) (first (const ()) (parseStyle (FileId 0) ("[character-styles.accent]\nsynthetic-bold = true\n" <> sn <> "marker-style = \"accent\"\n"))) @?= Right (Just (Just "accent"))
        fmap (fmap snMarkerStyle . stSidenotes) (first (const ()) (parseStyle (FileId 0) (sn <> "marker-style = \"strong\"\n"))) @?= Right (Just (Just "strong"))
        fmap (fmap snMarkerStyle . stSidenotes) (first (const ()) (parseStyle (FileId 0) sn)) @?= Right (Just Nothing)
        codes (parseStyle (FileId 0) (sn <> "marker-style = \"nothing\"\n")) @?= ["G03013"],
      testCase "ADR 0364: running-head and folio of a master take a character style each; one that does not exist is G03013" $ do
        let masterOf = fmap (\s -> [(fmap rhCharacterStyle (mdRunningHead m), mdFolioCharacterStyle m) | m <- Map.elems (stMasters s)]) . first (const ()) . parseStyle (FileId 0)
            master rh fo = "[masters.body]\nrunning-head = {position = \"top-outside\", content = \"title\"" <> rh <> "}\nfolio = {position = \"bottom-outside\", format = \"{n}\"" <> fo <> "}\n"
        masterOf ("[character-styles.accent]\nsynthetic-bold = true\n" <> master ", character-style = \"accent\"" ", character-style = \"strong\"") @?= Right [(Just (Just "accent"), Just "strong")]
        masterOf (master ", character-style = \"strong\"" "") @?= Right [(Just (Just "strong"), Nothing)]
        masterOf (master "" "") @?= Right [(Just Nothing, Nothing)]
        codes (parseStyle (FileId 0) (master ", character-style = \"nothing\"" "")) @?= ["G03013"]
        codes (parseStyle (FileId 0) (master "" ", character-style = \"nothing\"")) @?= ["G03013"]
        [diagMessage d | Left ds <- [parseStyle (FileId 0) (master "" ", character-style = \"nothing\"")], d <- ds]
          @?= ["style.toml のスタイルの参照が不正です: マスター body の folio の文字スタイルがありません: nothing"],
      testCase "ADR 0369: reading-style of [composition.ruby] takes a character style; one that does not exist is G03013" $ do
        let readingOf = fmap (rdReadingStyle . compRuby . stComposition) . first (const ()) . parseStyle (FileId 0)
        readingOf "[character-styles.accent]\nsynthetic-bold = true\n[composition.ruby]\nreading-style = \"accent\"\n" @?= Right (Just "accent")
        readingOf "[composition.ruby]\nreading-style = \"strong\"\n" @?= Right (Just "strong")
        readingOf "[composition.ruby]\nmono-align = \"start\"\n" @?= Right Nothing
        codes (parseStyle (FileId 0) "[composition.ruby]\nreading-style = \"nothing\"\n") @?= ["G03013"]
        [diagMessage d | Left ds <- [parseStyle (FileId 0) "[composition.ruby]\nreading-style = \"nothing\"\n"], d <- ds]
          @?= ["style.toml のスタイルの参照が不正です: [composition.ruby] の reading-style の文字スタイルがありません: nothing"],
      testCase "ADR 0344 I2, I5: mark-size is G03253 before a size conflict" $ do
        let src = "[notes]\nmark-size = \"0.6zw\"\n"
        [(diagCode d, diagSeverity d, spanStart (diagSpan d)) | d <- fromLeft [] (parseStyle (FileId 0) src)] @?= [(DiagnosticCode "G03253", Error, 20)]
        let both = "[character-styles.base]\nsize = \"0.6zw\"\n[character-styles.mark]\nbased-on = \"base\"\ncolor = \"red\"\n[color.swatches.red]\ncmyk = [0, 100, 100, 0]\n[notes]\nmark-size = \"0.5zw\"\nmark-style = \"mark\"\n"
        codes (parseStyle (FileId 0) both) @?= ["G03253"]
        codes (parseStyle (FileId 0) "[character-styles.mark]\nsynthetic-bold = true\n[notes]\nmark-size = \"0.5zw\"\nmark-style = \"mark\"\n") @?= ["G03253"],
      testCase "ADR 0344 I2: the message of G03253 names the character style of mark-style, note-mark by default" $ do
        msgs (parseStyle (FileId 0) "[notes]\nmark-size = \"0.5zw\"\n") @?= ["[notes] の mark-size は使えません。[character-styles.note-mark] の size に移します"]
        msgs (parseStyle (FileId 0) "[character-styles.mark]\nsize = \"0.5zw\"\n[notes]\nmark-size = \"0.5zw\"\nmark-style = \"mark\"\n") @?= ["[notes] の mark-size は使えません。[character-styles.mark] の size に移します"],
      testGroup "ADR 0344 I5: the size conflicts of docs/adr/0214 are G03253 alone, at the value of mark-size" markSizeConflictTests,
      testCase "the number formats read as the other formats" $ do
        codes (parseStyle (FileId 0) "[headings.1]\nnumber = \"第{n:kanji}章\"\n") @?= []
        codes (parseStyle (FileId 0) "[headings.1]\nnumber = \"{chapter:upper-roman}\"\n") @?= []
        codes (parseStyle (FileId 0) "[figures]\nnumber = \"図{n:circled}\"\n") @?= []
        codes (parseStyle (FileId 0) "[headings.1]\nnumber = \"{n}}\"\n") @?= ["G03006"]
        codes (parseStyle (FileId 0) "[headings.1]\nnumber = '{n}\\'\n") @?= ["G03006"]
        codes (parseStyle (FileId 0) "[headings.1]\nnumber = \"{n:x}\"\n") @?= ["G03006"],
      -- docs/adr/0188
      testCase "[headings.6] is taken, [headings.7] and [headings.0] are G03143 (docs/adr/0188, root ADR 0547)" $ do
        codes (parseStyle (FileId 0) "[headings.4]\nsize = \"1zw\"\n[headings.5]\nlines = 1\n[headings.6]\nnumber = \"{n}\"\n") @?= []
        codes (parseStyle (FileId 0) "[headings.7]\n") @?= ["G03143"]
        codes (parseStyle (FileId 0) "[headings.0]\n") @?= ["G03143"]
        let ms = msgs (parseStyle (FileId 0) "[headings.7]\n")
        assertBool (show ms) (any ("見出しの段は 1 から 6 のどれかです: 7" `T.isInfixOf`) ms),
      testCase "root ADR 0641: [theorems], [math], and [figures] align/space-before/space-after" $ do
        let ok = "[paragraph-styles.theorem]\n[theorems.theorem]\nname = \"定理\"\n[math]\nnumber = \"({chapter}.{n})\"\n[figures]\nalign = \"center\"\nspace-before = 1\nspace-after = 1\n"
        codes (parseStyle (FileId 0) ok) @?= []
        codes (parseStyle (FileId 0) "[theorems.nosuch]\nname = \"定理\"\n") @?= ["G03425"]
        codes (parseStyle (FileId 0) "[paragraph-styles.theorem]\n[theorems.theorem]\ncounter = \"t\"\n") @?= ["G03426"]
        codes (parseStyle (FileId 0) "[paragraph-styles.theorem]\n[theorems.theorem]\nname = \"定理\"\nunknown = 1\n") @?= ["G03427"]
        codes (parseStyle (FileId 0) "[paragraph-styles.theorem]\n[theorems.theorem]\nname = \"定理\"\nqed = \"yes\"\n") @?= ["G03428"]
        codes (parseStyle (FileId 0) "[paragraph-styles.theorem]\n[theorems.theorem]\nname = \"定理\"\nname-style = \"missing\"\n") @?= ["G03429"]
        codes (parseStyle (FileId 0) "[figures]\nalign = \"middle\"\n") @?= ["G03430"]
        codes (parseStyle (FileId 0) "[math]\nnumber = \"no-slot\"\n") @?= ["G03006"]
        codes (parseStyle (FileId 0) "[paragraph-styles.theorem]\n[theorems.theorem]\nname = \"定理\"\nnumber = \"no-slot\"\n") @?= ["G03006"],
      testCase "{k} of a heading's format is below its level (docs/adr/0188)" $ do
        codes (parseStyle (FileId 0) "[headings.2]\nnumber = \"{2}.{n}\"\n") @?= ["G03006"]
        codes (parseStyle (FileId 0) "[headings.1]\nnumber = \"{2}\"\n") @?= ["G03006"]
        codes (parseStyle (FileId 0) "[headings.1]\nnumber = \"{1}\"\n") @?= ["G03006"]
        codes (parseStyle (FileId 0) "[headings.5]\nnumber = \"{4}.{n}\"\n") @?= []
        codes (parseStyle (FileId 0) "[headings.6]\nnumber = \"{1}.{2}.{3}.{4}.{5}.{n}\"\n") @?= []
        codes (parseStyle (FileId 0) "[headings.6]\nnumber = \"{6}.{n}\"\n") @?= ["G03006"],
      testCase "the slots of [figures] and [code] do not change (docs/adr/0188)" $ do
        codes (parseStyle (FileId 0) "[figures]\nnumber = \"図{1}-{2}\"\n") @?= []
        codes (parseStyle (FileId 0) "[figures]\nnumber = \"図{3}\"\n") @?= ["G03006"]
        codes (parseStyle (FileId 0) "[code]\nnumber = \"リスト{4}\"\n") @?= ["G03006"]
    ]

-- | [lists] (golem-driver ADR 0013).
listTests :: TestTree
listTests =
  testGroup
    "[lists] (golem-driver ADR 0013)"
    [ testCase "bullets, numbers and gap are read" $
        case parseStyle (FileId 0) "[lists]\nbullets = [\"・\", \"◦\"]\nnumbers = [\"{n}.\", \"({n:lower-alpha})\"]\ngap = \"0.5zw\"\n" of
          Left ds -> assertFailure (show ds)
          Right s -> do
            lsBullets (stLists s) @?= Just ("・" :| ["◦"])
            lsNumbers (stLists s) @?= Just (NumberFormat "" NsBook "." :| [NumberFormat "(" (NsNotation lowerAlphaNotation) ")"])
            lsGap (stLists s) @?= Just (Zw (1 / 2)),
      testCase "without [lists]: no bullets, no numbers and no gap (golem-driver ADR 0044)" $
        case parseStyle (FileId 0) "" of
          Left ds -> assertFailure (show ds)
          Right s -> do
            lsBullets (stLists s) @?= Nothing
            lsNumbers (stLists s) @?= Nothing
            lsGap (stLists s) @?= Nothing,
      testCase "[lists] without bullets: no bullets (golem-driver ADR 0044)" $
        case parseStyle (FileId 0) "[lists]\nnumbers = [\"{n}.\"]\n" of
          Left ds -> assertFailure (show ds)
          Right s -> lsBullets (stLists s) @?= Nothing,
      testCase "errors of [lists] are G03022 and name the key" $ do
        let g03022 src key = do
              let ms = either (map (\d -> let DiagnosticCode c = diagCode d in c <> " " <> diagMessage d)) (const []) (parseStyle (FileId 0) src)
              assertBool (show ms) (not (null ms) && all ("G03022 [lists] の " `T.isPrefixOf`) ms && any (("[lists] の " <> key <> " が正しくありません") `T.isInfixOf`) ms)
        g03022 "[lists]\nbullets = []\n" "bullets"
        g03022 "[lists]\nbullets = [\"・\", \"\"]\n" "bullets"
        g03022 "[lists]\nnumbers = []\n" "numbers"
        g03022 "[lists]\nnumbers = [\"{n}\", \"x\"]\n" "numbers"
        g03022 "[lists]\nnumbers = [\"{n}{n}\"]\n" "numbers"
        g03022 "[lists]\nnumbers = [\"{x}\"]\n" "numbers"
        g03022 "[lists]\nnumbers = [\"\"]\n" "numbers"
        g03022 "[lists]\ngap = \"-1zw\"\n" "gap"
        codes (parseStyle (FileId 0) "[lists]\ngap = \"wide\"\n") @?= ["G03257"],
      testCase "escaped braces in a number format" $
        case parseStyle (FileId 0) "[lists]\nnumbers = ['\\{{n:kanji}\\}']\n" of
          Left ds -> assertFailure (show ds)
          Right s -> lsNumbers (stLists s) @?= Just (NumberFormat "{" (NsNotation kanjiNotation) "}" :| []),
      testCase "ADR 0344 I1, I2: each row of the table gives its codes, once per cause, at the value" $ do
        let sites src = [(c, s) | d <- fromLeft [] (parseStyle (FileId 0) src), let DiagnosticCode c = diagCode d, let s = spanStart (diagSpan d)]
            at src needle = fromIntegral (T.length (fst (T.breakOn needle src)))
            row src needle cs = sites src @?= [(c, at src needle) | c <- cs]
        -- the new forms only, and nothing written: none of the four
        codes (parseStyle (FileId 0) "") @?= []
        codes (parseStyle (FileId 0) "[lists]\nnumbers = [\"{n:lower-alpha}\", '\\{{n:kanji}\\}']\n[masters.book]\nrunning-head={position=\"top-outside\",content=['\\{x\\}']}\n[character-styles.note-mark]\nsize=\"0.5zw\"\n") @?= []
        row "[lists]\nnumbers = [\"{{{n}}}\"]\n" "\"{{{n}}}\"" ["G03250"]
        row "[lists]\nnumbers = [\"{a}\"]\n" "\"{a}\"" ["G03251"]
        -- one per cause, however many times it is written in the format
        row "[lists]\nnumbers = [\"{{{a}}}}}\"]\n" "\"{{{a}}}}}" ["G03250", "G03251"]
        row "[masters.book]\nrunning-head={position=\"top-outside\",content=[\"{{x}}\"]}\n" "\"{{x}}\"" ["G03252"]
        row "[notes]\nmark-size=\"0.5zw\"\n" "\"0.5zw\"" ["G03253"]
        -- a written notation or a size beside an old form still stops
        row "[lists]\nnumbers = [\"{n:kanji}\", \"{一}\"]\n" "\"{一}" ["G03251"]
        let both = "[character-styles.note-mark]\nsize=\"0.5zw\"\n[notes]\nmark-size=\"0.6zw\"\n"
        row both "\"0.6zw\"" ["G03253"]
        -- one error per format, at each value
        codes (parseStyle (FileId 0) "[lists]\nnumbers = [\"{{{n}}}\", \"{a}\"]\n") @?= ["G03250", "G03251"]
        msgs (parseStyle (FileId 0) "[lists]\nnumbers = [\"{一}.\"]\n") @?= ["[lists] の numbers の {一} は使えません。{n:kanji} と書きます: {一}."]
        msgs (parseStyle (FileId 0) "[lists]\nnumbers = [\"{{{n}}}\"]\n") @?= ["[lists] の numbers の {{ と }} は使えません。\\{ と \\} と書きます: {{{n}}}"]
        msgs (parseStyle (FileId 0) "[masters.book]\nrunning-head={position=\"top-outside\",content=[\"{{x}}\"]}\n") @?= ["柱の書式の {{ と }} は使えません。\\{ と \\} と書きます: {{x}}"],
      testCase "[lists] numbers takes the notations of the table (docs/adr/0177)" $
        case parseStyle (FileId 0) "[lists]\nnumbers = [\"{n:asterisks}\"]\n" of
          Left ds -> assertFailure (show ds)
          Right s -> lsNumbers (stLists s) @?= Just (NumberFormat "" (NsNotation asterisksNotation) "" :| [])
    ]

-- | Paragraph indents (docs/adr ADR 0006).
indentTests :: TestTree
indentTests =
  testGroup
    "paragraph indents (docs/adr ADR 0006)"
    [ testCase "the defaults of body and verse" $ do
        s <- parsed ""
        indents (paraStyle s Nothing) @?= Just (Zw 0, Zw 0)
        indents (paraStyle s (Just "verse")) @?= Just (Zw 2, Zw (-2)),
      testCase "a key not written is inherited" $ do
        s <- parsed "[paragraph-styles.quote]\nindent = \"2zw\"\n"
        indents (paraStyle s (Just "quote")) @?= Just (Zw 2, Zw 0),
      testCase "signed dimensions" $ do
        parseSignedDim "-1.5zw" @?= Just (Zw (-(3 / 2)))
        fmap (\case Abs x -> x < 0; Zw _ -> False) (parseSignedDim "-3mm") @?= Just True
        parseSignedDim "2zw" @?= Just (Zw 2)
        parseSignedDim "--1zw" @?= Nothing
        parseSignedDim "-zw" @?= Nothing,
      testCase "a first line outside the type area (G03012)" $ do
        codes (parseStyle (FileId 0) "[paragraph-styles.quote]\nindent = \"-1zw\"\n") @?= ["G03143"]
        codes (parseStyle (FileId 0) "[paragraph-styles.quote]\nindent = \"1zw\"\nfirst-line-indent = \"-2zw\"\n") @?= ["G03012"]
        codes (parseStyle (FileId 0) "[paragraph-styles.quote]\nindent = \"2zw\"\nfirst-line-indent = \"-2zw\"\n") @?= []
        let grid = "[page]\nsize = \"B6\"\n\n[page.grid]\nfont-size = \"13Q\"\ncharacters = 30\nlines = 20\nline-pitch = \"22H\"\nposition = { top = \"18mm\", gutter = \"20mm\" }\n\n"
        codes (parseStyle (FileId 0) (grid <> "[paragraph-styles.quote]\nindent = \"1mm\"\nfirst-line-indent = \"-1zw\"\n")) @?= ["G03012"]
        codes (parseStyle (FileId 0) (grid <> "[paragraph-styles.quote]\nindent = \"4mm\"\nfirst-line-indent = \"-1zw\"\n")) @?= [],
      testCase "[verse] is retired" $
        messages (parseStyle (FileId 0) "[verse]\nindent = \"0zw\"\n") `hasAll` ["G03145", "[paragraph-styles.verse]"]
    ]
  where
    indents = fmap (\d -> (fromMaybe (Zw 99) (psIndent d), fromMaybe (Zw 99) (psFirstLineIndent d)))
    parsed src = either (\ds -> assertFailure (show ds) >> error "unreachable") pure (parseStyle (FileId 0) src)
    messages = either (map (\d -> let DiagnosticCode c = diagCode d in c <> " " <> diagMessage d)) (const [])
    hasAll ms needles = assertBool (show ms) (not (null ms) && all (\n -> any (n `T.isInfixOf`) ms) needles)

specStyle :: Text
specStyle =
  T.unlines
    [ "[page]",
      "size = \"B6\"",
      "binding = \"right\"",
      "writing-mode = \"vertical\"",
      "",
      "[page.grid]",
      "font-size = \"13Q\"",
      "characters = 42",
      "lines = 16",
      "line-pitch = \"22H\"",
      "columns = 1",
      "column-gap = \"2zw\"",
      "position = { top = \"18mm\", gutter = \"20mm\" }",
      "",
      "[fonts.body]",
      "ja = \"fonts/a.otf\"",
      "latin = \"fonts/b.otf\"",
      "features = [\"palt\"]",
      "",
      "[fonts.heading]",
      "ja = \"fonts/c.otf\"",
      "",
      "[character-styles.term]",
      "font = \"heading\"",
      "color = \"accent\"",
      "",
      "[paragraph-styles.quote]",
      "font = \"heading\"",
      "size = \"0.9zw\"",
      "",
      "[headings.1]",
      "font = \"heading\"",
      "size = \"20Q\"",
      "number = \"第{n:kanji}章\"",
      "page-break = \"recto\"",
      "",
      "[headings.2]",
      "number = \"{1}.{n}\"",
      "",
      "[composition]",
      "kinsoku = \"strict\"",
      "hanging-punctuation = true",
      "kenten = \"sesame\"",
      "tolerance = 200",
      "protrusion = true",
      "expansion = { limit = 20, step = 5 }",
      "",
      "[composition.ruby]",
      "mono-align = \"center\"",
      "group-align = \"1:2:1\"",
      "base-spacing = \"1:2:1\"",
      "overhang = \"0.5zw\"",
      "overhang-onto = \"kana\"",
      "",
      "[numbers]",
      "vertical = \"kanji\"",
      "",
      "[notes]",
      "placement = \"page-foot\"",
      "",
      "[sidenotes]",
      "side = \"outside\"",
      "width = \"14zw\"",
      "gap = \"2zw\"",
      "marker = \"number\"",
      "",
      "[paragraph-styles.sidenote]",
      "font = \"body\"",
      "size = \"11Q\"",
      "",
      "[figures]",
      "number = \"図{chapter}-{n}\"",
      "",
      "[color]",
      "intent = \"icc/JapanColor2001Coated.icc\"",
      "",
      "[color.swatches]",
      "accent = { cmyk = [0, 80, 100, 0] }",
      "",
      "[masters.body]",
      "running-head = { position = \"top-outside\", content = \"heading.1.short\" }",
      "folio = { position = \"bottom-outside\", format = \"{n}\" }"
    ]

{- | Kerning, tracking, proportional metrics and baseline shift (docs/adr/0020).
| The paragraph style code and the character style code (golem-driver ADR 0017).
-}

{- | caption and sidenote take from body only the keys their layout uses
(golem-driver ADR 0043).
-}
captionSidenoteTests :: TestTree
captionSidenoteTests =
  testGroup
    "caption and sidenote (golem-driver ADR 0043)"
    [ testCase "ADR 0367: an indent of caption and a first-line-indent of sidenote are no error, and are read" $ do
        forM_ ["caption", "sidenote"] $ \n ->
          forM_ ["indent = \"1zw\"", "indent = \"1mm\"", "first-line-indent = \"-1zw\"\nindent = \"1zw\"", "end-indent = \"1zw\""] $ \kv ->
            codes (parseStyle (FileId 0) ("[paragraph-styles." <> n <> "]\n" <> kv <> "\n")) @?= []
        s <- styleOf "[paragraph-styles.caption]\nindent = \"2zw\"\nfirst-line-indent = \"-1zw\"\n"
        (paraStyle s (Just "caption") >>= psIndent) @?= Just (Zw 2)
        (paraStyle s (Just "caption") >>= psFirstLineIndent) @?= Just (Zw (-1)),
      testCase "ADR 0367, root ADR 0547 I2, I3: a non-zero indent of table is G03144, by name and key" $ do
        let r = parseStyle (FileId 0) "[paragraph-styles.table]\nindent = \"1zw\"\n"
        codes r @?= ["G03144"]
        messages r @?= ["段落スタイル table には 0 でない indent、first-line-indent、end-indent を書けません。表のセルは字下げをしません: indent (paragraph-styles.table.indent)"],
      testCase "ADR 0367: a zero indent of caption and sidenote is no notice; one of table is G03100, at the value" $ do
        forM_ ["caption", "sidenote"] $ \n ->
          forM_ [("indent", "0zw"), ("first-line-indent", "0mm"), ("end-indent", "0pt")] $ \(k, v) -> do
            let src = "[paragraph-styles." <> n <> "]\n" <> k <> " = \"" <> v <> "\"\n"
            codes (parseStyle (FileId 0) src) @?= []
            styleNotices (FileId 0) src @?= []
        let src = "[paragraph-styles.table]\nfirst-line-indent = \"0mm\"\n"
        [(diagCode d, diagSeverity d, diagMessage d, spanStart (diagSpan d)) | d <- styleNotices (FileId 0) src]
          @?= [(DiagnosticCode "G03100", Notice, "表のセルは字下げを掛けないので、table.first-line-indent = \"0mm\" は効果がありません", BS.length (TE.encodeUtf8 (fst (T.breakOn "\"" src))))],
      testCase "no G03100 for a non-zero indent, for body, or without the keys" $ do
        styleNotices (FileId 0) "[paragraph-styles.table]\nindent = \"1zw\"\n" @?= []
        styleNotices (FileId 0) "[paragraph-styles.body]\nindent = \"0zw\"\n" @?= []
        styleNotices (FileId 0) "[paragraph-styles.caption]\nsize = \"9pt\"\n" @?= []
        styleNotices (FileId 0) "not toml = = \n" @?= [],
      testCase "the keys caption and sidenote use are not errors" $
        forM_ ["caption", "sidenote"] $ \n ->
          forM_ ["size = \"9pt\"", "based-on = \"body\"", "line-breaks = \"keep\"", "space-between = 1", "aki-set = \"gyomatsu-yakumono-zenkaku\"", "kerning = \"none\"", "tracking = 10", "proportional-metrics = true", "baseline-shift = \"1pt\"", "regex-styles = []"] $ \kv ->
            codes (parseStyle (FileId 0) ("[paragraph-styles." <> n <> "]\n" <> kv <> "\n")) @?= [],
      testCase "font and size of caption are not errors" $
        codes (parseStyle (FileId 0) "[fonts.cap]\nja = \"c.otf\"\n\n[paragraph-styles.caption]\nfont = \"cap\"\nsize = \"9pt\"\n") @?= [],
      testCase "caption and sidenote do not take the indents of body" $ do
        s <- styleOf "[paragraph-styles.body]\nindent = \"2zw\"\nfirst-line-indent = \"1zw\"\n"
        forM_ ["caption", "sidenote"] $ \n -> do
          (paraStyle s (Just n) >>= psIndent) @?= Just (Zw 0)
          (paraStyle s (Just n) >>= psFirstLineIndent) @?= Just (Zw 0),
      testCase "ADR 0367: @style-def paragraph caption takes an indent; table does not" $ do
        base <- styleOf ""
        let checks n kvs = case localStyleDef ParagraphKind kvs of
              Right (Right d) -> pure [c | (c, _, _) <- checkLocalStyles base noLocalStyles {lsParaStyles = Map.fromList [(n, d)]}]
              other -> assertFailure (show other) >> pure []
        checks "caption" [("indent", LocalWord "1zw")] >>= (@?= [])
        checks "sidenote" [("first-line-indent", LocalWord "1zw")] >>= (@?= [])
        checks "caption" [("indent", LocalWord "0zw")] >>= (@?= [])
        checks "caption" [("size", LocalWord "9pt")] >>= (@?= [])
        checks "table" [("indent", LocalWord "1zw")] >>= (@?= ["G03144"])
    ]
  where
    styleOf t = either (\ds -> assertFailure (show ds) >> pure defaultStyle) pure (parseStyle (FileId 0) t)
    messages = either (map diagMessage) (const [])

{- | align, space-before, space-after and end-indent of a paragraph style
(docs/adr/0189).
-}
alignSpaceTests :: TestTree
alignSpaceTests =
  testGroup
    "align, space-before, space-after and end-indent (docs/adr/0189)"
    [ testCase "the four keys are read and inherited through based-on; body has the defaults" $ do
        s <- styleOf "[paragraph-styles.quote]\nalign = \"center\"\nspace-before = 1\nspace-after = 2\nend-indent = \"2zw\"\n\n[paragraph-styles.letter]\nbased-on = \"quote\"\n"
        forM_ ["quote", "letter"] $ \n -> do
          (paraStyle s (Just n) >>= psAlign) @?= Just ParaCenter
          (paraStyle s (Just n) >>= psSpaceBefore) @?= Just 1
          (paraStyle s (Just n) >>= psSpaceAfter) @?= Just 2
          (paraStyle s (Just n) >>= psEndIndent) @?= Just (Zw 2)
        b <- styleOf ""
        (paraStyle b (Just "body") >>= psAlign) @?= Just ParaLeftJustified
        (paraStyle b (Just "body") >>= psSpaceBefore) @?= Just 0
        (paraStyle b (Just "body") >>= psSpaceAfter) @?= Just 0
        (paraStyle b (Just "body") >>= psEndIndent) @?= Just (Zw 0)
        (paraStyle b (Just "verse") >>= psAlign) @?= Just ParaLeftJustified,
      testCase "root ADR 0491: the values of align, distributed among them" $
        forM_ (zip alignValues [ParaLeft, ParaCenter, ParaRight, ParaLeftJustified, ParaCenterJustified, ParaRightJustified, ParaFullyJustified, ParaTowardsSpine, ParaAwayFromSpine, ParaDistributed]) $ \(v, a) -> do
          s <- styleOf ("[paragraph-styles.quote]\nalign = \"" <> v <> "\"\n")
          (paraStyle s (Just "quote") >>= psAlign) @?= Just a,
      testCase "another align is G03006, a negative space and a negative end-indent G03143 (root ADR 0547)" $ do
        forM_ [("align = \"justify\"", "G03006"), ("align = \"Center\"", "G03006"), ("space-before = -1", "G03143"), ("space-after = -1", "G03143"), ("end-indent = \"-1zw\"", "G03143")] $ \(kv, c) ->
          codes (parseStyle (FileId 0) ("[paragraph-styles.quote]\n" <> kv <> "\n")) @?= [c]
        codes (parseStyle (FileId 0) "[paragraph-styles.quote]\nend-indent = \"x\"\n") @?= ["G03257"],
      testCase "@style-def reads the four keys and rejects the same values" $ do
        localStyleDef ParagraphKind [("align", LocalWord "right"), ("space-before", LocalWord "1"), ("space-after", LocalWord "2"), ("end-indent", LocalWord "1zw")]
          @?= Right (Right noParaDef {psAlign = Just ParaRight, psSpaceBefore = Just 1, psSpaceAfter = Just 2, psEndIndent = Just (Zw 1)})
        -- root ADR 0547 I2, I3: another align is G03006, a negative space and end-indent G03143
        forM_ [("align", "justify", "G03006"), ("space-before", "-1", "G03143"), ("space-after", "-1", "G03143"), ("end-indent", "-1zw", "G03143")] $ \(k, v, c) ->
          case localStyleDef ParagraphKind [(k, LocalWord v)] of
            Left es -> map fst es @?= [c]
            other -> assertFailure (show other),
      testCase "towards-spine and away-from-spine are G03118 in a vertical book, at the value" $ do
        let vertical = "[page]\nsize = \"B6\"\nwriting-mode = \"vertical\"\n\n"
        forM_ ["towards-spine", "away-from-spine"] $ \v -> do
          let src = vertical <> "[paragraph-styles.quote]\nalign = \"" <> v <> "\"\n"
              r = parseStyle (FileId 0) src
          codes r @?= ["G03118"]
          either (map diagMessage) (const []) r @?= ["縦組みの本では、段落スタイル quote の align に " <> v <> " を書けません。ノドと小口は横組みの本でだけ使えます"]
          either (map (spanStart . diagSpan)) (const []) r @?= [BS.length (TE.encodeUtf8 (fst (T.breakOnEnd "align = " src)))]
          codes (parseStyle (FileId 0) ("[page]\nsize = \"B6\"\nwriting-mode = \"horizontal\"\n\n[paragraph-styles.quote]\nalign = \"" <> v <> "\"\n")) @?= []
          codes (parseStyle (FileId 0) ("[paragraph-styles.quote]\nalign = \"" <> v <> "\"\n")) @?= []
          codes (parseStyle (FileId 0) (vertical <> "[paragraph-styles.quote]\nalign = \"right\"\n")) @?= [],
      testCase "@style-def towards-spine and away-from-spine are G03118 in a vertical book" $ do
        vertical <- styleOf "[page]\nsize = \"B6\"\nwriting-mode = \"vertical\"\n"
        horizontal <- styleOf "[page]\nsize = \"B6\"\n"
        forM_ [ParaTowardsSpine, ParaAwayFromSpine] $ \a -> do
          let ls = noLocalStyles {lsParaStyles = Map.fromList [("quote", noParaDef {psAlign = Just a})]}
          [(c, n) | (c, n, _) <- checkLocalStyles vertical ls] @?= [("G03118", "quote")]
          [(c, n) | (c, n, _) <- checkLocalStyles horizontal ls] @?= [],
      testCase "root ADR 0547 I2, I3: the four keys of code are G03144" $
        forM_ ["align = \"center\"", "space-before = 1", "space-after = 1", "end-indent = \"1zw\""] $ \kv ->
          codes (parseStyle (FileId 0) ("[paragraph-styles.code]\n" <> kv <> "\n")) @?= ["G03144"],
      testCase "a non-zero end-indent of table is G03144 (root ADR 0547), a zero one the notice G03100; caption and sidenote take both (docs/adr/0367)" $ do
        let n = "table"
        codes (parseStyle (FileId 0) ("[paragraph-styles." <> n <> "]\nend-indent = \"1zw\"\n")) @?= ["G03144"]
        let src = "[paragraph-styles." <> n <> "]\nend-indent = \"0zw\"\n"
        codes (parseStyle (FileId 0) src) @?= []
        [(diagCode d, diagMessage d) | d <- styleNotices (FileId 0) src] @?= [(DiagnosticCode "G03100", "表のセルは字下げを掛けないので、" <> n <> ".end-indent = \"0zw\" は効果がありません")]
        base <- styleOf ""
        [c | (c, _, _) <- checkLocalStyles base noLocalStyles {lsParaStyles = Map.fromList [(n, noParaDef {psEndIndent = Just (Zw 1)})]}] @?= ["G03144"]
        [c | (c, _, _) <- checkLocalStyles base noLocalStyles {lsParaStyles = Map.fromList [(n, noParaDef {psEndIndent = Just (Zw 0)})]}] @?= []
        captionZeroIndentKeys n noParaDef {psEndIndent = Just (Zw 0)} @?= ["end-indent"]
        forM_ ["caption", "sidenote"] $ \c -> do
          codes (parseStyle (FileId 0) ("[paragraph-styles." <> c <> "]\nend-indent = \"1zw\"\n")) @?= []
          [x | (x, _, _) <- checkLocalStyles base noLocalStyles {lsParaStyles = Map.fromList [(c, noParaDef {psEndIndent = Just (Zw 1)})]}] @?= []
          captionZeroIndentKeys c noParaDef {psEndIndent = Just (Zw 0)} @?= [],
      testCase "align, space-before, space-after and end-indent of caption and sidenote are not errors besides" $
        forM_ ["caption", "sidenote"] $ \n ->
          forM_ ["align = \"center\"", "space-before = 1", "space-after = 1"] $ \kv ->
            codes (parseStyle (FileId 0) ("[paragraph-styles." <> n <> "]\n" <> kv <> "\n")) @?= [],
      testCase "the keys of the schema for completion" $ do
        forM_ ["align", "space-before", "space-after", "end-indent"] $ \k -> assertBool (T.unpack k) (k `elem` paraStyleKeys)
        alignValues @?= ["left", "center", "right", "left-justified", "center-justified", "right-justified", "fully-justified", "towards-spine", "away-from-spine", "distributed"]
    ]
  where
    styleOf t = either (\ds -> assertFailure (show ds) >> pure defaultStyle) pure (parseStyle (FileId 0) t)

codeStyleTests :: TestTree
codeStyleTests =
  testGroup
    "code (golem-driver ADR 0017)"
    [ testCase "[paragraph-styles.code] reads font, size, background and padding" $ do
        s <- styleOf "[fonts.mono]\nlatin = \"m.otf\"\n\n[color.swatches]\ncode-bg = { cmyk = [0, 0, 0, 8] }\n\n[paragraph-styles.code]\nfont = \"mono\"\nsize = \"11Q\"\nbackground = \"code-bg\"\npadding = \"1zw\"\n"
        let d = paraStyle s (Just "code")
        (d >>= psFont) @?= Just "mono"
        (d >>= psSize) @?= parseDim "11Q"
        (d >>= psBackground) @?= Just (Just "code-bg")
        (d >>= psPadding) @?= Just (Zw 1),
      testCase "the defaults of code: font code, padding 0.5zw, no background" $ do
        s <- styleOf ""
        let d = paraStyle s (Just "code")
        (d >>= psFont) @?= Just "code"
        (d >>= psPadding) @?= Just (Zw 0.5)
        (d >>= psBackground) @?= Nothing
        (charStyle s "code" >>= csFont) @?= Just "code",
      testCase "code without [fonts.code] is not G03008; another role that is missing is" $ do
        codes (parseStyle (FileId 0) "[paragraph-styles.code]\nsize = \"11Q\"\n") @?= []
        codes (parseStyle (FileId 0) "[paragraph-styles.code]\nfont = \"mono\"\n") @?= ["G03008"]
        codes (parseStyle (FileId 0) "[character-styles.code]\nfont = \"mono\"\n") @?= ["G03008"],
      testCase "root ADR 0547 I2, I3: code takes only font, size, background and padding (G03144)" $
        forM_ ["based-on = \"body\"", "indent = \"1zw\"", "line-breaks = \"keep\"", "regex-styles = []"] $ \kv -> do
          let r = parseStyle (FileId 0) ("[paragraph-styles.code]\n" <> kv <> "\n")
          codes r @?= ["G03144"]
          assertBool (show (messages r)) (any ("font、size、background、padding" `T.isInfixOf`) (messages r)),
      testCase "background and padding in other styles too (docs/adr/0271)" $ do
        codes (parseStyle (FileId 0) "[color.swatches]\nbg = { cmyk = [0, 0, 0, 8] }\n\n[paragraph-styles.quote]\nbackground = \"bg\"\n") @?= []
        codes (parseStyle (FileId 0) "[paragraph-styles.quote]\npadding = \"1zw\"\n") @?= [],
      testCase "based-on = \"code\" is G03013" $
        codes (parseStyle (FileId 0) "[paragraph-styles.x]\nbased-on = \"code\"\n") @?= ["G03148"],
      testCase "a missing swatch is G03013; root ADR 0547 I2, I3: a negative padding G03143" $ do
        codes (parseStyle (FileId 0) "[paragraph-styles.code]\nbackground = \"nope\"\n") @?= ["G03013"]
        codes (parseStyle (FileId 0) "[paragraph-styles.code]\npadding = \"-1zw\"\n") @?= ["G03143"]
        codes (parseStyle (FileId 0) "[paragraph-styles.code]\npadding = \"abc\"\n") @?= ["G03257"],
      testCase "a size larger than the grid is G03011" $
        codes (parseStyle (FileId 0) "[page]\nsize = \"A5\"\n\n[page.grid]\nfont-size = \"13Q\"\ncharacters = 30\nlines = 20\nline-pitch = \"22H\"\nposition = { top = \"20mm\", gutter = \"20mm\" }\n\n[paragraph-styles.code]\nsize = \"14Q\"\n") @?= ["G03011"],
      testCase "@style-def paragraph code: the four keys only" $ do
        base <- styleOf ""
        case localStyleDef ParagraphKind [("size", LocalWord "10Q")] of
          Right (Right d) -> do
            [c | (c, _, _) <- checkLocalStyles base noLocalStyles {lsParaStyles = Map.fromList [("code", d)]}] @?= []
            (paraStyle (withLocalStyles base noLocalStyles {lsParaStyles = Map.fromList [("code", d)]}) (Just "code") >>= psSize) @?= parseDim "10Q"
          other -> assertFailure (show other)
        case localStyleDef ParagraphKind [("indent", LocalWord "1zw")] of
          Right (Right d) -> [c | (c, _, _) <- checkLocalStyles base noLocalStyles {lsParaStyles = Map.fromList [("code", d)]}] @?= ["G03144"]
          other -> assertFailure (show other),
      testCase "a user's [character-styles.code] keeps the built-in font" $ do
        s <- styleOf "[color.swatches]\nx = { cmyk = [90, 50, 0, 20] }\n\n[character-styles.code]\ncolor = \"x\"\n"
        (charStyle s "code" >>= csFont) @?= Just "code"
        (charStyle s "code" >>= csColor) @?= Just "x",
      testCase "a character style based on code is a code style" $ do
        s <- styleOf "[character-styles.path]\nbased-on = \"code\"\n"
        isCodeCharStyle s "path" @?= True
        isCodeCharStyle s "code" @?= True
        isCodeCharStyle s "strong" @?= False,
      -- the background and the padding of inline code (golem-driver ADR 0029)
      testCase "[character-styles.code] background and the default padding 0.25zw" $ do
        s <- styleOf "[color.swatches]\ncode-bg = { cmyk = [0, 0, 0, 8] }\n\n[character-styles.code]\nbackground = \"code-bg\"\n"
        (charStyle s "code" >>= csBackground) @?= Just (Just "code-bg")
        charStyleBackground s "code" @?= Just "code-bg"
        (charStyle s "code" >>= csPadding) @?= Just (Zw 0.25),
      testCase "the background of character style code defaults to that of paragraph style code" $ do
        s <- styleOf "[color.swatches]\ncode-bg = { cmyk = [0, 0, 0, 8] }\n\n[paragraph-styles.code]\nbackground = \"code-bg\"\n"
        charStyleBackground s "code" @?= Just "code-bg"
        s' <- styleOf ""
        charStyleBackground s' "code" @?= Nothing,
      testCase "background = false: no background; true is G03006" $ do
        s <- styleOf "[color.swatches]\ncode-bg = { cmyk = [0, 0, 0, 8] }\n\n[paragraph-styles.code]\nbackground = \"code-bg\"\n\n[character-styles.code]\nbackground = false\n"
        charStyleBackground s "code" @?= Nothing
        codes (parseStyle (FileId 0) "[character-styles.code]\nbackground = true\n") @?= ["G03006"],
      testCase "a padding without a background is no diagnostic" $ do
        s <- styleOf "[character-styles.code]\npadding = \"0.5zw\"\n"
        (charStyle s "code" >>= csPadding) @?= Just (Zw 0.5),
      testCase "a style based on code inherits background and padding and may override them" $ do
        s <- styleOf "[color.swatches]\ncode-bg = { cmyk = [0, 0, 0, 8] }\nother = { cmyk = [0, 0, 0, 20] }\n\n[character-styles.code]\nbackground = \"code-bg\"\n\n[character-styles.path]\nbased-on = \"code\"\n\n[character-styles.file]\nbased-on = \"code\"\nbackground = \"other\"\n"
        charStyleBackground s "path" @?= Just "code-bg"
        charStyleBackground s "file" @?= Just "other"
        (charStyle s "path" >>= csPadding) @?= Just (Zw 0.25),
      testCase "root ADR 0547 I2, I3: background and padding on a style that is not code are G03144" $ do
        codes (parseStyle (FileId 0) "[color.swatches]\nbg = { cmyk = [0, 0, 0, 8] }\n\n[character-styles.term]\nbackground = \"bg\"\n") @?= ["G03144"]
        codes (parseStyle (FileId 0) "[character-styles.term]\npadding = \"1zw\"\n") @?= ["G03144"],
      -- the wrap mark of inline code (golem-layout ADR 0034)
      testCase "C8: [character-styles.code] wrap-mark defaults to U+23CE; a written one and the empty one are read, and inherited" $ do
        s <- styleOf ""
        (charStyle s "code" >>= csWrapMark) @?= Just "\x23CE"
        e <- styleOf "[character-styles.code]\nwrap-mark = \"\"\n\n[character-styles.path]\nbased-on = \"code\"\n"
        (charStyle e "code" >>= csWrapMark) @?= Just ""
        (charStyle e "path" >>= csWrapMark) @?= Just ""
        m <- styleOf "[character-styles.code]\nwrap-mark = \"→\"\n"
        (charStyle m "code" >>= csWrapMark) @?= Just "→",
      -- the ranges that do not break (docs/adr ADR 0272)
      testCase "the built-in no-break is there without style.toml, no-break = true only" $ do
        s <- styleOf ""
        charStyle s "no-break" @?= Just noCharDef {csNoBreak = Just True},
      testCase "a user's [character-styles.no-break] overrides the keys it writes only" $ do
        s <- styleOf "[color.swatches]\nred = { cmyk = [0, 100, 100, 0] }\n\n[character-styles.no-break]\ncolor = \"red\"\n"
        (charStyle s "no-break" >>= csNoBreak) @?= Just True
        (charStyle s "no-break" >>= csColor) @?= Just "red"
        f <- styleOf "[character-styles.no-break]\nno-break = false\n"
        (charStyle f "no-break" >>= csNoBreak) @?= Just False,
      testCase "no-break of a character style is read and inherited; not a boolean is G03006" $ do
        s <- styleOf "[character-styles.name]\nno-break = true\n\n[character-styles.full-name]\nbased-on = \"name\"\n"
        (charStyle s "name" >>= csNoBreak) @?= Just True
        (charStyle s "full-name" >>= csNoBreak) @?= Just True
        codes (parseStyle (FileId 0) "[character-styles.name]\nno-break = 1\n") @?= ["G03142"],
      testCase "C8, root ADR 0547 I2, I3: wrap-mark on a style that is not code is G03144, not a string G03142" $ do
        codes (parseStyle (FileId 0) "[character-styles.term]\nwrap-mark = \"→\"\n") @?= ["G03144"]
        codes (parseStyle (FileId 0) "[character-styles.code]\nwrap-mark = 1\n") @?= ["G03142"],
      testCase "a missing background swatch is G03013; root ADR 0547 I2, I3: a negative padding G03143" $ do
        codes (parseStyle (FileId 0) "[character-styles.code]\nbackground = \"none-such\"\n") @?= ["G03013"]
        codes (parseStyle (FileId 0) "[character-styles.code]\npadding = \"-1pt\"\n") @?= ["G03143"]
        codes (parseStyle (FileId 0) "[character-styles.code]\npadding = \"abc\"\n") @?= ["G03257"],
      testCase "@style-def character code background=code-bg" $ do
        base <- styleOf "[color.swatches]\ncode-bg = { cmyk = [0, 0, 0, 8] }\n"
        case localStyleDef CharacterKind [("background", LocalWord "code-bg"), ("padding", LocalWord "0.5zw")] of
          Right (Left d) -> do
            let ls = noLocalStyles {lsCharStyles = Map.fromList [("code", d)]}
            [c | (c, _, _) <- checkLocalStyles base ls] @?= []
            charStyleBackground (withLocalStyles base ls) "code" @?= Just "code-bg"
            (charStyle (withLocalStyles base ls) "code" >>= csPadding) @?= Just (Zw 0.5)
          other -> assertFailure (show other),
      -- golem-doc ADR 0005
      testCase "the built-in url has no keys; a user's font overrides only the font" $ do
        s <- styleOf ""
        Map.lookup "url" (stCharStyles s) @?= Just noCharDef
        isUrlCharStyle s "url" @?= True
        isCodeCharStyle s "url" @?= False
        u <- styleOf "[fonts.code]\nlatin = \"m.otf\"\n\n[character-styles.url]\nfont = \"code\"\n\n[character-styles.link]\nbased-on = \"url\"\n"
        Map.lookup "url" (stCharStyles u) @?= Just noCharDef {csFont = Just "code"}
        isUrlCharStyle u "link" @?= True
        isUrlCharStyle u "code" @?= False
        isCodeCharStyle u "url" @?= False,
      -- golem-driver ADR 0023
      testCase "[code] and [code.colors]: every key is read" $ do
        s <- styleOf (swatches <> "\n[code]\nnumber = \"リスト{n}\"\nline-numbers = true\nline-number-color = \"gray\"\nhighlight = \"hl\"\nadded = \"add\"\nremoved = \"del\"\nwrap-mark = \"↩\"\ncontinued = \"（次ページに続く）\"\nplain-languages = [\"golem\", \"text\"]\n\n[code.colors]\nkeyword = \"kw\"\ncomment = \"gray\"\ndata-type = \"kw\"\n")
        stCode s
          @?= defaultCodeStyle
            { cdNumber = "リスト{n}",
              cdLineNumbers = True,
              cdLineNumberColor = Just "gray",
              cdHighlight = Just "hl",
              cdAdded = Just "add",
              cdRemoved = Just "del",
              cdWrapMark = "↩",
              cdContinued = "（次ページに続く）",
              cdColors = Map.fromList [("comment", "gray"), ("data-type", "kw"), ("keyword", "kw")],
              cdPlainLanguages = ["golem", "text"]
            },
      testCase "[code]: the defaults" $ do
        s <- styleOf ""
        stCode s @?= defaultCodeStyle
        cdNumber defaultCodeStyle @?= "リスト{chapter}-{n}"
        cdLineNumbers defaultCodeStyle @?= False
        (cdLineNumberColor defaultCodeStyle, cdHighlight defaultCodeStyle, cdAdded defaultCodeStyle, cdRemoved defaultCodeStyle) @?= (Nothing, Nothing, Nothing, Nothing)
        (cdWrapMark defaultCodeStyle, cdContinued defaultCodeStyle) @?= ("", "")
        cdColors defaultCodeStyle @?= Map.empty,
      testCase "root ADR 0856 I8: the 30 token kinds of [code.colors] are read" $ do
        let kinds = T.words "keyword data-type dec-val base-n float char string comment other alert function region-marker error constant special-char verbatim-string special-string import documentation annotation comment-var variable control-flow operator built-in extension preprocessor attribute information warning"
        length kinds @?= 30
        s <- styleOf (swatches <> "\n[code.colors]\n" <> T.unlines [k <> " = \"kw\"" | k <- kinds])
        Map.keys (cdColors (stCode s)) @?= sort kinds,
      testCase "root ADR 0856 I9: a language with colours in plain-languages is G03439, in any case of letters" $ do
        let of' names = codes (parseStyle (FileId 0) ("[code]\nplain-languages = [" <> T.intercalate ", " ["\"" <> n <> "\"" | n <- names] <> "]\n"))
        mapM_ (\n -> of' [n] @?= ["G03439"]) ["rust", "Rust", "RUST", "yml", "C++"]
        of' ["golem", "rust"] @?= ["G03439"]
        mapM_ (\ns -> of' ns @?= []) [[], ["golem"], ["text"], ["plain", "Text"], ["golem", "cddl"]]
        codes (parseStyle (FileId 0) "[code]\nplain-languages = \"golem\"\n") @?= ["G03142"],
      testCase "root ADR 0873 I4: [code.grammars] is read, and its names and paths are checked" $ do
        s <- styleOf "[code.grammars]\nnim = \"g/./nim.hpeg\"\n\"c--\" = \"g/nim.hpeg\"\n"
        cdGrammars (stCode s) @?= Map.fromList [("nim", "g/nim.hpeg"), ("c--", "g/nim.hpeg")]
        cdGrammars defaultCodeStyle @?= Map.empty
        let of' body = codes (parseStyle (FileId 0) ("[code.grammars]\n" <> body))
        of' "nim = \"../nim.hpeg\"\n" @?= ["G03003"]
        of' "nim = \"/nim.hpeg\"\n" @?= ["G03003"]
        of' "nim = \"https://example.com/nim.hpeg\"\n" @?= ["G03003"]
        of' "nim = \"g/nim.hpeg\"\nNim = \"g/nim.hpeg\"\n" @?= ["G03445"]
        of' "text = \"g/nim.hpeg\"\n" @?= ["G03445"]
        of' "nim = 1\n" @?= ["G03142"],
      testCase "root ADR 0873: a name in plain-languages and in [code.grammars] is G03439, in any case of letters" $
        codes (parseStyle (FileId 0) "[code]\nplain-languages = [\"cddl\", \"NIM\"]\n\n[code.grammars]\nnim = \"g/nim.hpeg\"\n") @?= ["G03439"],
      testCase "[code]: a wrong line-numbers is G03142, an unknown key and an unknown token kind G03136 (root ADR 0547), a number without a placeholder G03006" $ do
        codes (parseStyle (FileId 0) "[code]\nline-numbers = \"yes\"\n") @?= ["G03142"]
        codes (parseStyle (FileId 0) "[code]\nnumbers = true\n") @?= ["G03136"]
        codes (parseStyle (FileId 0) (swatches <> "\n[code.colors]\nkeywords = \"kw\"\n")) @?= ["G03136"]
        codes (parseStyle (FileId 0) "[code]\nnumber = \"リスト\"\n") @?= ["G03006"],
      testCase "[code]: a swatch that is not there is G03013" $ do
        codes (parseStyle (FileId 0) "[code]\nhighlight = \"nope\"\n") @?= ["G03013"]
        codes (parseStyle (FileId 0) "[code.colors]\nkeyword = \"nope\"\n") @?= ["G03013"],
      testCase "border and border-width of code, of another style too (docs/adr/0271); not in zw" $ do
        s <- styleOf (swatches <> "\n[paragraph-styles.code]\nborder = \"black\"\nborder-width = \"0.5pt\"\n")
        let d = paraStyle s (Just "code")
        (d >>= psBorder) @?= Just (Just "black")
        (d >>= psBorderWidth) @?= parseDim "0.5pt"
        codes (parseStyle (FileId 0) (swatches <> "\n[paragraph-styles.quote]\nborder = \"black\"\n")) @?= []
        codes (parseStyle (FileId 0) (swatches <> "\n[paragraph-styles.code]\nborder-width = \"1zw\"\n")) @?= ["G03006"]
        codes (parseStyle (FileId 0) "[paragraph-styles.code]\nborder = \"nope\"\n") @?= ["G03013"],
      testCase "@style-def paragraph code takes border and border-width" $ do
        base <- styleOf swatches
        case localStyleDef ParagraphKind [("border", LocalWord "black"), ("border-width", LocalWord "1pt")] of
          Right (Right d) -> do
            [c | (c, _, _) <- checkLocalStyles base noLocalStyles {lsParaStyles = Map.fromList [("code", d)]}] @?= []
            (paraStyle (withLocalStyles base noLocalStyles {lsParaStyles = Map.fromList [("code", d)]}) (Just "code") >>= psBorder) @?= Just (Just "black")
          other -> assertFailure (show other)
    ]
  where
    styleOf t = either (\ds -> assertFailure (show ds) >> pure defaultStyle) pure (parseStyle (FileId 0) t)
    messages = either (map diagMessage) (const [])
    swatches = "[color.swatches]\ngray = { cmyk = [0, 0, 0, 60] }\nhl = { cmyk = [0, 0, 20, 0] }\nadd = { cmyk = [20, 0, 20, 0] }\ndel = { cmyk = [0, 20, 20, 0] }\nkw = { cmyk = [100, 50, 0, 0] }\nblack = { cmyk = [0, 0, 0, 100] }\n"

-- | The boxes of paragraph styles (docs/adr/0271).
boxStyleTests :: TestTree
boxStyleTests =
  testGroup
    "boxes of paragraph styles (docs/adr/0271)"
    [ testCase "a paragraph style reads background, padding, border, border-width, border-style, border-sides and border-radius" $ do
        s <- styleOf (swatches <> "\n[paragraph-styles.column]\nbackground = \"gray\"\npadding = \"1zw\"\nborder = \"black\"\nborder-width = \"0.5pt\"\nborder-style = \"dashed\"\nborder-sides = [\"start\", \"before\"]\nborder-radius = \"2mm\"\n")
        let d = paraStyle s (Just "column")
        (d >>= psBackground) @?= Just (Just "gray")
        (d >>= psPadding) @?= Just (Zw 1)
        (d >>= psBorder) @?= Just (Just "black")
        (d >>= psBorderWidth) @?= parseDim "0.5pt"
        fmap borderStyleName (d >>= psBorderStyle) @?= Just "dashed"
        (d >>= psBorderSides) @?= Just [SideStart, SideBefore]
        (d >>= psBorderRadius) @?= parseDim "2mm"
        hasBox <$> d @?= Just True,
      testCase "the keys go down through based-on; false takes away the background and the border written above" $ do
        s <- styleOf (swatches <> "\n[paragraph-styles.column]\nbackground = \"gray\"\nborder = \"black\"\nborder-radius = \"1zw\"\n\n[paragraph-styles.note]\nbased-on = \"column\"\nbackground = false\n\n[paragraph-styles.plain]\nbased-on = \"note\"\nborder = false\n")
        (paraStyle s (Just "note") >>= psBackground) @?= Just Nothing
        (paraStyle s (Just "note") >>= psBorder) @?= Just (Just "black")
        (paraStyle s (Just "note") >>= psBorderRadius) @?= Just (Zw 1)
        hasBox <$> paraStyle s (Just "note") @?= Just True
        hasBox <$> paraStyle s (Just "plain") @?= Just False
        hasBox <$> paraStyle s (Just "body") @?= Just False,
      testCase "a border-style other than solid, dashed and dotted is G03006" $ do
        forM_ ["solid", "dashed", "dotted"] $ \v -> codes (parseStyle (FileId 0) ("[paragraph-styles.a]\nborder-style = \"" <> v <> "\"\n")) @?= []
        forM_ ["thin-thin", "triple", "japanese-dots", "wavy", "double"] $ \v -> codes (parseStyle (FileId 0) ("[paragraph-styles.a]\nborder-style = \"" <> v <> "\"\n")) @?= ["G03006"],
      testCase "an empty border-sides, a side twice and a side not of the four are G03006, a string G03142 (root ADR 0547)" $ do
        codes (parseStyle (FileId 0) "[paragraph-styles.a]\nborder-sides = [\"before\", \"after\", \"start\", \"end\"]\n") @?= []
        forM_ ["[]", "[\"start\", \"start\"]", "[\"top\"]"] $ \v -> codes (parseStyle (FileId 0) ("[paragraph-styles.a]\nborder-sides = " <> v <> "\n")) @?= ["G03006"]
        codes (parseStyle (FileId 0) "[paragraph-styles.a]\nborder-sides = \"start\"\n") @?= ["G03142"],
      testCase "root ADR 0547 I2, I3: a negative border-radius is G03143; zw is the size of the style" $ do
        codes (parseStyle (FileId 0) "[paragraph-styles.a]\nborder-radius = \"1zw\"\n") @?= []
        codes (parseStyle (FileId 0) "[paragraph-styles.a]\nborder-radius = \"-1pt\"\n") @?= ["G03143"]
        codes (parseStyle (FileId 0) "[paragraph-styles.a]\nborder-radius = \"abc\"\n") @?= ["G03257"],
      testCase "root ADR 0547 I2, I3: a negative padding is G03143, a border-width in zw stays G03006, in any style" $ do
        codes (parseStyle (FileId 0) "[paragraph-styles.a]\npadding = \"-1zw\"\n") @?= ["G03143"]
        codes (parseStyle (FileId 0) "[paragraph-styles.a]\nborder-width = \"1zw\"\n") @?= ["G03006"],
      testCase "root ADR 0547 I2, I3: a box with a rule, its own or through based-on, is G03144" $ do
        let r = parseStyle (FileId 0) (swatches <> "\n[paragraph-styles.a]\nbackground = \"gray\"\nrule-before = { weight = \"1pt\" }\n")
        codes r @?= ["G03144"]
        messages r @?= ["段落スタイル a には囲みと罫線を一緒に書けません"]
        codes (parseStyle (FileId 0) (swatches <> "\n[paragraph-styles.a]\nrule-after = { weight = \"1pt\" }\n\n[paragraph-styles.b]\nbased-on = \"a\"\nborder = \"black\"\n")) @?= ["G03144"]
        codes (parseStyle (FileId 0) (swatches <> "\n[paragraph-styles.a]\nbackground = \"gray\"\nrule-after = false\n")) @?= [],
      testCase "a missing swatch of the background or the border is G03013" $ do
        codes (parseStyle (FileId 0) "[paragraph-styles.a]\nbackground = \"nope\"\n") @?= ["G03013"]
        codes (parseStyle (FileId 0) "[paragraph-styles.a]\nborder = \"nope\"\n") @?= ["G03013"],
      testCase "root ADR 0547 I2, I3: caption, sidenote, table and toc-1 to toc-6 take none of the keys of the box (G03144)" $
        forM_ ["caption", "sidenote", "table", "toc-1", "toc-6"] $ \n ->
          forM_ ["background = \"gray\"", "padding = \"1zw\"", "border = \"black\"", "border-width = \"1pt\"", "border-style = \"dotted\"", "border-sides = [\"start\"]", "border-radius = \"1pt\""] $ \kv ->
            (n, kv, codes (parseStyle (FileId 0) (swatches <> "\n[paragraph-styles." <> n <> "]\n" <> kv <> "\n"))) @?= (n, kv, ["G03144"]),
      testCase "code takes border-style, border-sides and border-radius" $
        codes (parseStyle (FileId 0) "[paragraph-styles.code]\nborder-style = \"dotted\"\nborder-sides = [\"start\"]\nborder-radius = \"1mm\"\n") @?= [],
      testCase "@style-def takes the keys, border-sides as words separated by commas" $ do
        base <- styleOf swatches
        case localStyleDef ParagraphKind [("background", LocalWord "gray"), ("border-sides", LocalWord "start,end"), ("border-style", LocalWord "dotted"), ("border-radius", LocalWord "1zw")] of
          Right (Right d) -> do
            let ls = noLocalStyles {lsParaStyles = Map.fromList [("column", d)]}
            [c | (c, _, _) <- checkLocalStyles base ls] @?= []
            (paraStyle (withLocalStyles base ls) (Just "column") >>= psBorderSides) @?= Just [SideStart, SideEnd]
          other -> assertFailure (show other)
        case localStyleDef ParagraphKind [("border-sides", LocalWord "start,start")] of
          Left es -> map fst es @?= ["G03006"]
          other -> assertFailure (show other)
    ]
  where
    styleOf t = either (\ds -> assertFailure (show ds) >> pure defaultStyle) pure (parseStyle (FileId 0) t)
    messages = either (map diagMessage) (const [])
    swatches = "[color.swatches]\ngray = { cmyk = [0, 0, 0, 10] }\nblack = { cmyk = [0, 0, 0, 100] }\n"

-- | The box of a heading (root ADR 0720): the seven keys of a paragraph style in [headings.<l>].
headingBoxStyleTests :: TestTree
headingBoxStyleTests =
  testGroup
    "the box of a heading (root ADR 0720)"
    [ testCase "root ADR 0720 I2: [headings.<l>] reads background, padding, border, border-width, border-style, border-sides and border-radius" $ do
        let toml = swatches <> "\n[headings.2]\nbackground = \"gray\"\npadding = \"0.4zw\"\nborder = \"black\"\nborder-width = \"0.5pt\"\nborder-style = \"dashed\"\nborder-sides = [\"start\", \"before\"]\nborder-radius = \"1.5mm\"\n"
        codes (parseStyle (FileId 0) toml) @?= []
        s <- styleOf toml
        let h = Map.lookup 2 (stHeadings s)
        (h >>= hsBackground) @?= Just (Just "gray")
        (h >>= hsPadding) @?= parseDim "0.4zw"
        (h >>= hsBorder) @?= Just (Just "black")
        (h >>= hsBorderWidth) @?= parseDim "0.5pt"
        fmap borderStyleName (h >>= hsBorderStyle) @?= Just "dashed"
        (h >>= hsBorderSides) @?= Just [SideStart, SideBefore]
        (h >>= hsBorderRadius) @?= parseDim "1.5mm"
        hasBox . headingBoxDef <$> h @?= Just True,
      testCase "root ADR 0720 I2: a heading of false or of the five keys without a background or a border has no box" $ do
        s <- styleOf (swatches <> "\n[headings.1]\nbackground = false\nborder = false\n\n[headings.2]\npadding = \"1zw\"\nborder-width = \"1pt\"\nborder-style = \"dotted\"\nborder-sides = [\"start\"]\nborder-radius = \"1mm\"\n")
        [(l, hasBox (headingBoxDef h)) | (l, h) <- Map.toList (stHeadings s)] @?= [(1, False), (2, False)],
      testCase "root ADR 0720 I2: the box of the paragraph style of a heading is not that of the heading" $ do
        s <- styleOf (swatches <> "\n[paragraph-styles.boxed]\nbackground = \"gray\"\n\n[headings.2]\nparagraph-style = \"boxed\"\n")
        hasBox . headingBoxDef <$> Map.lookup 2 (stHeadings s) @?= Just False
        (headingParaStyle s 2 >>= psBackground) @?= Nothing,
      testCase "root ADR 0720 I6: a box with rule-before or rule-after in [headings.<l>] is G03144" $ do
        let r = parseStyle (FileId 0) (swatches <> "\n[headings.2]\nbackground = \"gray\"\nrule-after = { weight = \"1pt\" }\n")
        codes r @?= ["G03144"]
        messages r @?= ["見出し 2 には囲みと罫線を一緒に書けません"]
        codes (parseStyle (FileId 0) (swatches <> "\n[headings.3]\nborder = \"black\"\nrule-before = { weight = \"1pt\" }\n")) @?= ["G03144"]
        -- false is no rule, and the five keys without a background or a border are no box
        codes (parseStyle (FileId 0) (swatches <> "\n[headings.2]\nbackground = \"gray\"\nrule-after = false\n")) @?= []
        codes (parseStyle (FileId 0) (swatches <> "\n[headings.2]\npadding = \"1zw\"\nrule-after = { weight = \"1pt\" }\n")) @?= [],
      testCase "root ADR 0720 I6: the values of the keys are wrong as those of a paragraph style are" $ do
        forM_
          [ ("padding = \"-1zw\"", "G03143"),
            ("border-radius = \"-1pt\"", "G03143"),
            ("border-width = \"1zw\"", "G03006"),
            ("border-width = \"-1pt\"", "G03143"),
            ("border-style = \"double\"", "G03006"),
            ("border-sides = []", "G03006"),
            ("border-sides = [\"start\", \"start\"]", "G03006"),
            ("border-sides = [\"top\"]", "G03006"),
            ("background = true", "G03006")
          ]
          $ \(kv, expected) -> (kv, codes (parseStyle (FileId 0) (swatches <> "\n[headings.2]\n" <> kv <> "\n"))) @?= (kv, [expected]),
      testCase "root ADR 0720 I6: a swatch of the background or the border of a heading that is not there is G03013" $ do
        codes (parseStyle (FileId 0) "[headings.2]\nbackground = \"nope\"\n") @?= ["G03013"]
        codes (parseStyle (FileId 0) "[headings.4]\nborder = \"nope\"\n") @?= ["G03013"]
    ]
  where
    styleOf t = either (\ds -> assertFailure (show ds) >> pure defaultStyle) pure (parseStyle (FileId 0) t)
    messages = either (map diagMessage) (const [])
    swatches = "[color.swatches]\ngray = { cmyk = [0, 0, 0, 10] }\nblack = { cmyk = [0, 0, 0, 100] }\n"

characterFeatureTests :: TestTree
characterFeatureTests =
  testGroup
    "character features (docs/adr/0020)"
    [ testCase "a character style reads kerning, tracking, proportional-metrics and baseline-shift" $
        case parseStyle (FileId 0) "[character-styles.tight]\nkerning = \"none\"\ntracking = -50\nproportional-metrics = true\nbaseline-shift = \"1pt\"\n" of
          Left ds -> assertFailure (show ds)
          Right s -> do
            let cs = charStyle s "tight"
            fmap csKerning cs @?= Just (Just KernNone)
            fmap csTracking cs @?= Just (Just (-50))
            fmap csProportional cs @?= Just (Just True)
            fmap csBaselineShift cs @?= Just (Just (Abs 65536)),
      testCase "the other kerning values and a negative baseline shift are read" $
        case parseStyle (FileId 0) "[character-styles.a]\nkerning = \"metrics\"\n\n[character-styles.b]\nkerning = \"japanese-equal-width\"\nbaseline-shift = \"-0.5zw\"\n" of
          Left ds -> assertFailure (show ds)
          Right s -> do
            (charStyle s "a" >>= csKerning) @?= Just KernMetrics
            (charStyle s "b" >>= csKerning) @?= Just KernJapaneseEqualWidth
            (charStyle s "b" >>= csBaselineShift) @?= Just (Zw (-(1 / 2))),
      testCase "wrong values are G03021" $ do
        let g03021 src = codes (parseStyle (FileId 0) src) @?= ["G03021"]
        g03021 "[character-styles.a]\nkerning = \"optical\"\n"
        g03021 "[character-styles.a]\nkerning = \"auto\"\n"
        g03021 "[character-styles.a]\ntracking = 10001\n"
        g03021 "[character-styles.a]\ntracking = -1001\n"
        codes (parseStyle (FileId 0) "[character-styles.a]\nbaseline-shift = \"up\"\n") @?= ["G03257"]
        g03021 "[paragraph-styles.a]\nkerning = \"optical\"\n"
        g03021 "[paragraph-styles.a]\ntracking = 10001\n"
        codes (parseStyle (FileId 0) "[paragraph-styles.a]\nbaseline-shift = \"up\"\n") @?= ["G03257"],
      testCase "optical kerning names v1" $
        assertBool "message" (any ("v1 ではオプティカルカーニングを使えません" `T.isInfixOf`) (msgs (parseStyle (FileId 0) "[character-styles.a]\nkerning = \"optical\"\n"))),
      testCase "the bounds of tracking are allowed" $ do
        codes (parseStyle (FileId 0) "[character-styles.a]\ntracking = 10000\n") @?= []
        codes (parseStyle (FileId 0) "[character-styles.a]\ntracking = -1000\n") @?= [],
      testCase "paragraph styles inherit the keys through based-on; body defaults to metrics, 0, false, 0" $
        case parseStyle (FileId 0) "[paragraph-styles.a]\nkerning = \"none\"\ntracking = 20\n\n[paragraph-styles.b]\nbased-on = \"a\"\nbaseline-shift = \"1pt\"\n" of
          Left ds -> assertFailure (show ds)
          Right s -> do
            let b = paraStyle s (Just "b")
            fmap psKerning b @?= Just (Just KernNone)
            fmap psTracking b @?= Just (Just 20)
            fmap psProportional b @?= Just (Just False)
            fmap psBaselineShift b @?= Just (Just (Abs 65536))
            let body = paraStyle s Nothing
            fmap psKerning body @?= Just (Just KernMetrics)
            fmap psTracking body @?= Just (Just 0)
            fmap psProportional body @?= Just (Just False)
            fmap psBaselineShift body @?= Just (Just (Abs 0)),
      testCase "@style-def takes the same keys; their errors are G03021" $ do
        localStyleDef CharacterKind [("kerning", LocalWord "none"), ("tracking", LocalWord "-50"), ("proportional-metrics", LocalWord "true"), ("baseline-shift", LocalWord "1pt")]
          @?= Right (Left noCharDef {csKerning = Just KernNone, csTracking = Just (-50), csProportional = Just True, csBaselineShift = Just (Abs 65536)})
        either (map fst) (const []) (localStyleDef ParagraphKind [("kerning", LocalWord "auto")]) @?= ["G03021"]
        [c | (c, _, _) <- checkLocalStyles defaultStyle noLocalStyles {lsCharStyles = Map.fromList [("a", noCharDef {csKerning = Just KernOptical})]}] @?= ["G03021"]
        either (map fst) (const []) (localStyleDef CharacterKind [("tracking", LocalWord "20000")]) @?= ["G03021"]
        either (map fst) (const []) (localStyleDef CharacterKind [("colour", LocalWord "x")]) @?= ["G03136"]
        -- a rule is a table, which @style-def cannot write (golem-driver ADR 0027)
        either (map fst) (const []) (localStyleDef ParagraphKind [("rule-before", LocalWord "x")]) @?= ["G03142"]
    ]

-- | punctuation-width of paragraph and character styles (docs/adr/0302).
punctuationWidthTests :: TestTree
punctuationWidthTests =
  testGroup
    "punctuation-width (docs/adr/0302)"
    [ testCase "N8: style.toml reads both values on paragraph and character styles; body is full-width" $
        case parseStyle (FileId 0) "[paragraph-styles.a]\npunctuation-width = \"font\"\n\n[character-styles.b]\npunctuation-width = \"full-width\"\n\n[character-styles.c]\npunctuation-width = \"font\"\n" of
          Left ds -> assertFailure (show ds)
          Right s -> do
            (paraStyle s (Just "a") >>= psPunctuationWidth) @?= Just PunctuationFont
            (charStyle s "b" >>= csPunctuationWidth) @?= Just PunctuationFullWidth
            (charStyle s "c" >>= csPunctuationWidth) @?= Just PunctuationFont
            (paraStyle s Nothing >>= psPunctuationWidth) @?= Just PunctuationFullWidth,
      testCase "N8: a child of based-on replaces the value of its parent, and inherits it when it writes none" $
        case parseStyle (FileId 0) "[paragraph-styles.a]\npunctuation-width = \"font\"\n\n[paragraph-styles.b]\nbased-on = \"a\"\n\n[paragraph-styles.c]\nbased-on = \"a\"\npunctuation-width = \"full-width\"\n\n[character-styles.x]\npunctuation-width = \"font\"\n\n[character-styles.y]\nbased-on = \"x\"\n\n[character-styles.z]\nbased-on = \"x\"\npunctuation-width = \"full-width\"\n" of
          Left ds -> assertFailure (show ds)
          Right s -> do
            (paraStyle s (Just "b") >>= psPunctuationWidth) @?= Just PunctuationFont
            (paraStyle s (Just "c") >>= psPunctuationWidth) @?= Just PunctuationFullWidth
            (charStyle s "y" >>= csPunctuationWidth) @?= Just PunctuationFont
            (charStyle s "z" >>= csPunctuationWidth) @?= Just PunctuationFullWidth,
      testCase "N8: caption, sidenote, table and code take the key" $
        forM_ ["caption", "sidenote", "table", "code"] $ \n ->
          codes (parseStyle (FileId 0) ("[paragraph-styles." <> n <> "]\npunctuation-width = \"font\"\n")) @?= [],
      testCase "N8: a value that does not read is G03021" $ do
        let g03021 src = codes (parseStyle (FileId 0) src) @?= ["G03021"]
        g03021 "[paragraph-styles.a]\npunctuation-width = \"half-width\"\n"
        g03021 "[character-styles.a]\npunctuation-width = \"half-width\"\n"
        g03021 "[character-styles.a]\npunctuation-width = true\n",
      testCase "N8: @style-def takes the key; a wrong value is G03021" $ do
        localStyleDef CharacterKind [("punctuation-width", LocalWord "font")] @?= Right (Left noCharDef {csPunctuationWidth = Just PunctuationFont})
        localStyleDef ParagraphKind [("punctuation-width", LocalWord "full-width")] @?= Right (Right noParaDef {psPunctuationWidth = Just PunctuationFullWidth})
        either (map fst) (const []) (localStyleDef CharacterKind [("punctuation-width", LocalWord "half")]) @?= ["G03021"]
    ]

-- | Aki amounts and aki sets (docs/adr ADR 0019).
akiTests :: TestTree
akiTests =
  testGroup
    "aki amounts and aki sets (docs/adr ADR 0019)"
    [ testCase "an aki amount is a name, an amount in zw or a percentage" $ do
        map parseAki ["ベタ", "全角", "二分", "三分", "四分", "五分", "六分", "八分", "二分四分", "0.2zw", "12.5%"]
          @?= map Just [0, 1, 1 / 2, 1 / 3, 1 / 4, 1 / 5, 1 / 6, 1 / 8, 3 / 4, 1 / 5, 1 / 8]
        map parseAki ["-1zw", "1mm", "十分"] @?= [Nothing, Nothing, Nothing],
      testCase "[aki-sets.<name>] and the aki-set of a paragraph style are read" $
        case parseStyle (FileId 0) wideWaou of
          Left ds -> assertFailure (show ds)
          Right s -> do
            fmap asBasedOn (Map.lookup "wide-waou" (stAkiSets s)) @?= Just (Just "gyomatsu-yakumono-hankaku")
            fmap asRules (Map.lookup "wide-waou" (stAkiSets s))
              @?= Just
                [ AkiRuleDef ["japanese"] ["western"] (1 / 4) (1 / 3) (1 / 2),
                  AkiRuleDef ["western"] ["japanese"] (1 / 4) (1 / 3) (1 / 2)
                ]
            (paraStyle s Nothing >>= psAkiSet) @?= Just "wide-waou"
            (paraStyle s (Just "caption") >>= psAkiSet) @?= Just "wide-waou",
      testCase "body uses gyomatsu-yakumono-hankaku by default; minimum and maximum default to optimum" $ do
        case parseStyle (FileId 0) "" of
          Left ds -> assertFailure (show ds)
          Right s -> (paraStyle s (Just "verse") >>= psAkiSet) @?= Just "gyomatsu-yakumono-hankaku"
        case parseStyle (FileId 0) "[aki-sets.a]\nrules = [{ before = [\"kana\", \"ideograph\"], after = \"line-end\", optimum = \"25%\" }]\n" of
          Left ds -> assertFailure (show ds)
          Right s -> do
            fmap asBasedOn (Map.lookup "a" (stAkiSets s)) @?= Just Nothing
            fmap asRules (Map.lookup "a" (stAkiSets s)) @?= Just [AkiRuleDef ["kana", "ideograph"] ["line-end"] (1 / 4) (1 / 4) (1 / 4)],
      testCase "root ADR 0547 I2: an aki amount not read is G03020, the order of the amounts G03154, a class G03155, a built-in set name G03156" $ do
        let rule r = "[aki-sets.a]\nrules = [" <> r <> "]\n"
        codes (parseStyle (FileId 0) (rule "{ before = \"kana\", after = \"kana\", optimum = \"四分\", minimum = \"二分\" }")) @?= ["G03154"]
        codes (parseStyle (FileId 0) (rule "{ before = \"kana\", after = \"kana\", optimum = \"四分\", maximum = \"八分\" }")) @?= ["G03154"]
        codes (parseStyle (FileId 0) (rule "{ before = \"kanji\", after = \"kana\", optimum = \"四分\" }")) @?= ["G03155"]
        codes (parseStyle (FileId 0) (rule "{ before = \"line-end\", after = \"kana\", optimum = \"四分\" }")) @?= ["G03155"]
        codes (parseStyle (FileId 0) (rule "{ before = \"kana\", after = \"line-start\", optimum = \"四分\" }")) @?= ["G03155"]
        codes (parseStyle (FileId 0) (rule "{ before = \"kana\", after = \"paragraph-start\", optimum = \"四分\" }")) @?= ["G03155"]
        codes (parseStyle (FileId 0) (rule "{ before = \"kana\", after = \"kana\", optimum = \"十分\" }")) @?= ["G03020"]
        codes (parseStyle (FileId 0) "[aki-sets.gyomatsu-yakumono-hankaku]\nrules = []\n") @?= ["G03156"]
        codes (parseStyle (FileId 0) "[aki-sets.gyomatsu-yakumono-zenkaku]\n") @?= ["G03156"]
        let ms = either (map diagMessage) (const []) (parseStyle (FileId 0) (rule "{ before = \"kanji\", after = \"kana\", optimum = \"四分\" }"))
        assertBool (show ms) (not (null ms) && all ("アキの量の指定が正しくありません: " `T.isPrefixOf`) ms),
      testCase "root ADR 0547 I2: an aki name in another dimension is G03157" $ do
        codes (parseStyle (FileId 0) "[paragraph-styles.quote]\nindent = \"二分\"\n") @?= ["G03157"]
        codes (parseStyle (FileId 0) "[paragraph-styles.quote]\nindent = \"wide\"\n") @?= ["G03257"],
      testCase "references to aki sets are G03013" $ do
        codes (parseStyle (FileId 0) "[paragraph-styles.body]\naki-set = \"nope\"\n") @?= ["G03013"]
        codes (parseStyle (FileId 0) "[aki-sets.a]\nbased-on = \"nope\"\n") @?= ["G03013"]
        codes (parseStyle (FileId 0) "[aki-sets.a]\nbased-on = \"b\"\n\n[aki-sets.b]\nbased-on = \"a\"\n") @?= ["G03147"]
        codes (parseStyle (FileId 0) "[aki-sets.a]\nbased-on = \"gyomatsu-yakumono-zenkaku\"\n\n[paragraph-styles.quote]\naki-set = \"a\"\n") @?= [],
      testCase "a paragraph style of a file may name an aki set" $ do
        base <- either (\ds -> assertFailure (show ds) >> error "unreachable") pure (parseStyle (FileId 0) wideWaou)
        localStyleDef ParagraphKind [("aki-set", LocalWord "wide-waou")] @?= Right (Right noParaDef {psAkiSet = Just "wide-waou"})
        [(c, n) | (c, n, _) <- checkLocalStyles base noLocalStyles {lsParaStyles = Map.singleton "q" noParaDef {psAkiSet = Just "nope"}}] @?= [("G03013", "q")]
        [(c, n) | (c, n, _) <- checkLocalStyles base noLocalStyles {lsParaStyles = Map.singleton "q" noParaDef {psAkiSet = Just "wide-waou"}}] @?= []
    ]
  where
    wideWaou =
      T.unlines
        [ "[aki-sets.wide-waou]",
          "based-on = \"gyomatsu-yakumono-hankaku\"",
          "rules = [",
          "  { before = \"japanese\", after = \"western\", optimum = \"三分\", minimum = \"四分\", maximum = \"二分\" },",
          "  { before = \"western\", after = \"japanese\", optimum = \"三分\", minimum = \"四分\", maximum = \"二分\" },",
          "]",
          "",
          "[paragraph-styles.body]",
          "aki-set = \"wide-waou\""
        ]

-- | Regex styles (docs/adr ADR 0015).
regexStyleTests :: TestTree
regexStyleTests =
  testGroup
    "regex styles (docs/adr ADR 0015)"
    [ testCase "regex-styles is read as an array of tables" $ do
        s <- styleOf "[paragraph-styles.body]\nregex-styles = [{ pattern = '[0-9]+', style = \"bold\" }]\n"
        (paraStyle s Nothing >>= psRegexStyles) @?= Just [RegexStyleDef "[0-9]+" "bold" Nothing Nothing],
      testCase "regex-styles is inherited through based-on, and replaced as a whole" $ do
        s <- styleOf (body <> "[paragraph-styles.quote]\nindent = \"1zw\"\n")
        (paraStyle s (Just "quote") >>= psRegexStyles) @?= Just [RegexStyleDef "[0-9]+" "bold" Nothing Nothing]
        e <- styleOf (body <> "[paragraph-styles.quote]\nregex-styles = []\n")
        (paraStyle e (Just "quote") >>= psRegexStyles) @?= Just []
        o <- styleOf (body <> "[paragraph-styles.quote]\nregex-styles = [{ pattern = 'x', style = \"italic\" }]\n")
        (paraStyle o (Just "quote") >>= psRegexStyles) @?= Just [RegexStyleDef "x" "italic" Nothing Nothing],
      testCase "the built-in paragraph styles have no regex styles" $ do
        s <- styleOf ""
        mapM_ (\n -> (paraStyle s (Just n) >>= psRegexStyles) @?= Nothing) ["body", "verse", "caption", "sidenote"],
      testCase "root ADR 0547 I2, I3: a missing key of a regex style is G03166, an unknown one G03136" $ do
        codes (parseStyle (FileId 0) "[paragraph-styles.body]\nregex-styles = [{ style = \"bold\" }]\n") @?= ["G03166"]
        codes (parseStyle (FileId 0) "[paragraph-styles.body]\nregex-styles = [{ pattern = 'a' }]\n") @?= ["G03166"]
        codes (parseStyle (FileId 0) "[paragraph-styles.body]\nregex-styles = [{ pattern = 'a', style = \"bold\", colour = \"x\" }]\n") @?= ["G03136"]
        codes (parseStyle (FileId 0) "[paragraph-styles.body]\nregex-styles = [{ pattern = 1, style = \"bold\" }]\n") @?= ["G03142"],
      testCase "a pattern outside the dialect is G03015, an unknown character style G03013" $ do
        codes (parseStyle (FileId 0) "[paragraph-styles.body]\nregex-styles = [{ pattern = '\\1', style = \"bold\" }]\n") @?= ["G03015"]
        codes (parseStyle (FileId 0) "[paragraph-styles.body]\nregex-styles = [{ pattern = 'a', style = \"nope\" }]\n") @?= ["G03013"]
        codes (parseStyle (FileId 0) "[character-styles.n]\nsynthetic-bold = true\n\n[paragraph-styles.body]\nregex-styles = [{ pattern = 'a', style = \"n\" }]\n") @?= [],
      testCase "the message of G03015 names the style, the place in the array and the offset" $
        messages (parseStyle (FileId 0) "[paragraph-styles.quote]\nregex-styles = [{ pattern = 'a', style = \"bold\" }, { pattern = 'ab\\1', style = \"bold\" }]\n")
          @?= ["G03015 正規表現を解釈できません: 後方参照は使えません（quote の 2 番目の正規表現の 3 字目）"],
      testCase "root ADR 0547 I2: the message of G03151 for a repetition count over the bound names the bound" $
        map (T.isPrefixOf "G03151 正規表現を解釈できません: 繰り返しの回数が上限の 65535 回を超えています") (messages (parseStyle (FileId 0) "[paragraph-styles.body]\nregex-styles = [{ pattern = \"a{65536}\", style = \"bold\" }]\n"))
          @?= [True],
      testCase "root_adr0661_settings: box, inner-tracking and box-width of a character style and a regex style" $ do
        s <- styleOf "[character-styles.dash]\nbox = \"fit\"\ninner-tracking = -50\nbox-width = 1.5\n\n[paragraph-styles.body]\nregex-styles = [{ pattern = '[―]{2}', style = \"dash\", box = \"tcy\", box-width = 2 }]\n"
        fmap (\d -> (csBox d, csInnerTracking d, csBoxWidth d)) (charStyle s "dash") @?= Just (Just CharBoxFit, Just (-50), Just (3 / 2))
        (paraStyle s Nothing >>= psRegexStyles) @?= Just [RegexStyleDef "[―]{2}" "dash" (Just CharBoxTcy) (Just 2)]
        codes (parseStyle (FileId 0) "[character-styles.d]\nbox = \"round\"\n") @?= ["G03006"]
        codes (parseStyle (FileId 0) "[character-styles.d]\ninner-tracking = 10001\n") @?= ["G03006"],
      testCase "root_adr0710_i1_g03338: G03338 at a box-width of 0 or less, or without a box, where it is written" $ do
        let regex more = "[character-styles.d]\nsynthetic-bold = true\n" <> more <> "\n[paragraph-styles.body]\nregex-styles = [{ pattern = 'a', style = \"d\", box = \"fit\", box-width = 0 }, { pattern = 'b', style = \"d\", box-width = 2 }]\n"
        messages (parseStyle (FileId 0) (regex ""))
          @?= [ "G03338 box-width は 0 より大きい数です（body の 1 番目の正規表現）",
                "G03338 箱のない正規表現スタイルに box-width があります。box を fit か tcy にします（body の 2 番目の正規表現）"
              ]
        -- both conditions on one rule emit two G03338s
        codes (parseStyle (FileId 0) "[character-styles.d]\nsynthetic-bold = true\n\n[paragraph-styles.body]\nregex-styles = [{ pattern = 'a', style = \"d\", box-width = 0 }]\n") @?= ["G03338", "G03338"]
        -- valid box-width = 1 emits no diagnostic
        codes (parseStyle (FileId 0) "[character-styles.d]\nbox = \"fit\"\n\n[paragraph-styles.body]\nregex-styles = [{ pattern = 'a', style = \"d\", box-width = 1 }]\n") @?= []
        -- the width of the character style, where the character style writes it
        codes (parseStyle (FileId 0) "[character-styles.d]\nbox-width = -1\n\n[paragraph-styles.body]\nregex-styles = [{ pattern = 'a', style = \"d\", box = \"fit\" }]\n") @?= ["G03338"]
        -- a box of the character style takes the width of the regex style
        codes (parseStyle (FileId 0) "[character-styles.d]\nbox = \"tcy\"\n\n[paragraph-styles.body]\nregex-styles = [{ pattern = 'a', style = \"d\", box-width = 0.5 }]\n") @?= [],
      testCase "the message of G03013 for a regex style" $
        messages (parseStyle (FileId 0) "[paragraph-styles.body]\nregex-styles = [{ pattern = 'a', style = \"nope\" }]\n")
          @?= ["G03013 style.toml のスタイルの参照が不正です: 正規表現スタイルの文字スタイルがありません: nope"],
      testCase "a regex style of a file goes after style.toml's, and reaches the styles based on it" $ do
        base <- styleOf (body <> "[paragraph-styles.quote]\nindent = \"1zw\"\n")
        let ls = noLocalStyles {lsRegexStyles = Map.fromList [("body", [RegexStyleDef "x" "italic" Nothing Nothing])]}
            s = withLocalStyles base ls
        (paraStyle s Nothing >>= psRegexStyles) @?= Just [RegexStyleDef "[0-9]+" "bold" Nothing Nothing, RegexStyleDef "x" "italic" Nothing Nothing]
        (paraStyle s (Just "quote") >>= psRegexStyles) @?= Just [RegexStyleDef "[0-9]+" "bold" Nothing Nothing, RegexStyleDef "x" "italic" Nothing Nothing]
        (paraStyle base (Just "quote") >>= psRegexStyles) @?= Just [RegexStyleDef "[0-9]+" "bold" Nothing Nothing],
      testCase "a regex style of a file does not reach a style with its own regex-styles" $ do
        base <- styleOf (body <> "[paragraph-styles.quote]\nregex-styles = [{ pattern = 'q', style = \"bold\" }]\n")
        let s = withLocalStyles base noLocalStyles {lsRegexStyles = Map.fromList [("body", [RegexStyleDef "x" "italic" Nothing Nothing])]}
        (paraStyle s (Just "quote") >>= psRegexStyles) @?= Just [RegexStyleDef "q" "bold" Nothing Nothing],
      testCase "a regex style of a file can use a character style of the file" $ do
        base <- styleOf ""
        let ls = noLocalStyles {lsCharStyles = Map.fromList [("n", noCharDef)], lsRegexStyles = Map.fromList [("body", [RegexStyleDef "a" "n" Nothing Nothing])]}
        checkLocalRegexStyles base ls @?= [],
      testCase "the errors of a file's regex styles, each at its place" $ do
        base <- styleOf body
        let ls = noLocalStyles {lsRegexStyles = Map.fromList [("body", [RegexStyleDef "a" "bold" Nothing Nothing, RegexStyleDef "\\1" "bold" Nothing Nothing, RegexStyleDef "b" "nope" Nothing Nothing]), ("nope", [RegexStyleDef "a" "bold" Nothing Nothing])]}
        [(n, i, c) | (n, i, c, _) <- checkLocalRegexStyles base ls] @?= [("body", 1, "G03015"), ("body", 2, "G03013"), ("nope", 0, "G03013")],
      testCase "the errors of a file's regex styles are not reported twice" $ do
        base <- styleOf body
        checkLocalStyles base noLocalStyles {lsRegexStyles = Map.fromList [("body", [RegexStyleDef "\\1" "bold" Nothing Nothing])]} @?= [],
      testCase "a regex style in a file takes a pattern, a style, and a box and its width (root ADR 0661)" $ do
        localRegexStyleDef [("pattern", LocalString "!?"), ("style", LocalWord "bold"), ("box", LocalWord "tcy"), ("box-width", LocalWord "0.5")] @?= Right (RegexStyleDef "!?" "bold" (Just CharBoxTcy) (Just (1 / 2)))
        localRegexStyleDef [("pattern", LocalString "[0-9]+"), ("style", LocalWord "bold")] @?= Right (RegexStyleDef "[0-9]+" "bold" Nothing Nothing)
        assertBool "missing style" (isLeftE (localRegexStyleDef [("pattern", LocalString "a")]))
        assertBool "missing pattern" (isLeftE (localRegexStyleDef [("style", LocalWord "bold")]))
        assertBool "unknown key" (isLeftE (localRegexStyleDef [("pattern", LocalString "a"), ("style", LocalWord "bold"), ("colour", LocalWord "x")]))
        regexStyleKeys @?= ["pattern", "style", "box", "box-width"],
      testCase "regex-styles cannot be written in @style-def paragraph; root ADR 0547 I2, I3: it is an unknown key there (G03136)" $
        either (map fst) (const []) (localStyleDef ParagraphKind [("regex-styles", LocalString "x")]) @?= ["G03136"]
    ]
  where
    body = "[paragraph-styles.body]\nregex-styles = [{ pattern = '[0-9]+', style = \"bold\" }]\n\n"
    styleOf t = either (\ds -> assertFailure (show ds) >> pure defaultStyle) pure (parseStyle (FileId 0) t)
    messages = either (map (\d -> let DiagnosticCode c = diagCode d in c <> " " <> diagMessage d)) (const [])
    isLeftE = either (const True) (const False)

-- | Styles defined in a file (docs/adr ADR 0014).
localStyleTests :: TestTree
localStyleTests =
  testGroup
    "styles defined in a file (docs/adr ADR 0014)"
    [ testCase "the words and strings of a style defined in a file are read as TOML values" $ do
        localStyleDef ParagraphKind [("based-on", LocalWord "body"), ("indent", LocalWord "2zw"), ("line-breaks", LocalWord "keep"), ("space-between", LocalWord "1")]
          @?= Right (Right noParaDef {psBasedOn = Just "body", psIndent = Just (Zw 2), psLineBreaks = Just KeepLines, psSpaceBetween = Just 1})
        localStyleDef CharacterKind [("synthetic-bold", LocalWord "true")] @?= Right (Left noCharDef {csSyntheticBold = Just True})
        let bad k xs = assertBool (show xs) (isLeftE (localStyleDef k xs))
        bad CharacterKind [("synthetic-bold", LocalString "true")]
        bad ParagraphKind [("space-between", LocalString "1")]
        bad CharacterKind [("colour", LocalWord "x")]
        bad ParagraphKind [("line-breaks", LocalWord "x")]
        bad ParagraphKind [("space-between", LocalWord "-1")],
      testCase "every key of charStyleKeys and paraStyleKeys is known" $ do
        let valueOf = \case
              "synthetic-bold" -> "true"
              "synthetic-italic" -> "true"
              "no-break" -> "true"
              "line-breaks" -> "keep"
              "line-pitch" -> "auto"
              "space-between" -> "1"
              "space-before" -> "1"
              "space-after" -> "1"
              "align" -> "center"
              "end-indent" -> "1zw"
              "size" -> "1zw"
              "indent" -> "1zw"
              "first-line-indent" -> "1zw"
              "kerning" -> "none"
              "tracking" -> "10"
              "proportional-metrics" -> "true"
              "baseline-shift" -> "1pt"
              "punctuation-width" -> "font"
              "aki-set" -> "gyomatsu-yakumono-hankaku"
              "padding" -> "1zw"
              "border-width" -> "1pt"
              "border-style" -> "dashed"
              "border-sides" -> "start,end"
              "border-radius" -> "1zw"
              "features" -> "smcp,-liga"
              "position" -> "superscript"
              "underline" -> "true"
              "strikethrough" -> "false"
              "keep-with-next" -> "1"
              "keep-all-lines" -> "true"
              "keep-first-lines" -> "2"
              "keep-last-lines" -> "2"
              "page-break" -> "page"
              "line-adjustment" -> "balanced"
              "stretch-limit" -> "2500"
              "shrink-order" -> "word-space,comma"
              "stretch-order" -> "word-space"
              "opening-indent" -> "half"
              "line-number-interval" -> "5"
              "drop-lines" -> "2"
              "drop-gap" -> "2pt"
              "fit-characters" -> "4"
              -- the box of a regex style (root ADR 0661)
              "box" -> "fit"
              "inner-tracking" -> "-50"
              "box-width" -> "1.5"
              _ -> "x"
            known k key = not (isLeftE (localStyleDef k [(key, LocalWord (valueOf key))]))
        assertBool "char" (all (known CharacterKind) charStyleKeys)
        assertBool "para" (all (known ParagraphKind) paraStyleKeys)
        assertBool "a made-up key is unknown" (not (known ParagraphKind "colour")),
      testCase "a local style inherits a style.toml style through based-on" $ do
        base <- styleOf "[paragraph-styles.quote]\nindent = \"3zw\"\nspace-between = 2\n"
        let s = withLocalStyles base (localPara [("letter", noParaDef {psBasedOn = Just "quote"})])
        fmap psIndent (paraStyle s (Just "letter")) @?= Just (Just (Zw 3))
        fmap psSpaceBetween (paraStyle s (Just "letter")) @?= Just (Just 2),
      testCase "styles defined in a file get the checks of style.toml" $ do
        base <- styleOf "[page]\nsize = \"A6\"\n\n[page.grid]\nfont-size = \"13Q\"\ncharacters = 20\nlines = 10\nline-pitch = \"20H\"\nposition = { top = \"10mm\", gutter = \"10mm\" }\n\n[color.swatches]\naccent = { cmyk = [0, 80, 100, 0] }\n"
        let chk ls = [(c, n) | (c, n, _) <- checkLocalStyles base ls]
        chk (localPara [("Letter", noParaDef)]) @?= [("G03146", "Letter")]
        chk (localPara [("a", noParaDef {psBasedOn = Just "nope"})]) @?= [("G03013", "a")]
        assertBool "cycle" (("G03147", "a") `elem` chk (localPara [("a", noParaDef {psBasedOn = Just "b"}), ("b", noParaDef {psBasedOn = Just "a"})]))
        chk (localChar [("t", noCharDef {csFont = Just "nope"})]) @?= [("G03008", "t")]
        chk (localChar [("t", noCharDef {csColor = Just "nope"})]) @?= [("G03013", "t")]
        chk (localChar [("t", noCharDef {csColor = Just "accent"})]) @?= []
        chk (localPara [("a", noParaDef {psSize = Just (Zw 2)})]) @?= [("G03011", "a")]
        chk (localPara [("a", noParaDef {psIndent = Just (Zw 1), psFirstLineIndent = Just (Zw (-2))})]) @?= [("G03012", "a")],
      testCase "errors style.toml has by itself are not reported for styles defined in a file" $ do
        let base = defaultStyle {stParaStyles = Map.insert "q" noParaDef {psBasedOn = Just "nope"} (stParaStyles defaultStyle)}
        [c | (c, _, _) <- checkLocalStyles base (localPara [("letter", noParaDef)])] @?= [],
      testCase "an override changes only the keys it writes, in its file" $ do
        base <- styleOf "[fonts.heading]\nlatin = \"h.otf\"\n\n[paragraph-styles.quote]\nfont = \"heading\"\n"
        let s = withLocalStyles base (localPara [("quote", noParaDef {psIndent = Just (Zw 1)})])
        fmap psFont (paraStyle s (Just "quote")) @?= Just (Just "heading")
        fmap psIndent (paraStyle s (Just "quote")) @?= Just (Just (Zw 1))
        fmap psIndent (paraStyle base (Just "quote")) @?= Just (Just (Zw 0)),
      testCase "overriding body changes the styles based on it" $ do
        base <- styleOf "[paragraph-styles.quote]\nspace-between = 1\n"
        let s = withLocalStyles base (localPara [("body", noParaDef {psIndent = Just (Zw 1)})])
        fmap psIndent (paraStyle s (Just "quote")) @?= Just (Just (Zw 1)),
      testCase "root ADR 0547 I2: based-on cycles through overrides are G03147, body based on another style G03148" $ do
        let chk b ls = [(c, n) | (c, n, _) <- checkLocalStyles b ls]
        base <- styleOf "[paragraph-styles.quote]\nindent = \"1zw\"\n"
        assertBool "self" (("G03147", "quote") `elem` chk base (localPara [("quote", noParaDef {psBasedOn = Just "quote"})]))
        ab <- styleOf "[paragraph-styles.a]\nbased-on = \"b\"\n\n[paragraph-styles.b]\nindent = \"1zw\"\n"
        assertBool "through style.toml" (("G03147", "b") `elem` chk ab (localPara [("b", noParaDef {psBasedOn = Just "a"})]))
        assertBool "body" (("G03148", "body") `elem` chk base (localPara [("body", noParaDef {psBasedOn = Just "quote"})])),
      testCase "an override of body can make a style.toml style hang out (G03012)" $ do
        base <- styleOf "[paragraph-styles.quote]\nspace-between = 1\n"
        assertBool "quote" (("G03012", "quote") `elem` [(c, n) | (c, n, _) <- checkLocalStyles base (localPara [("body", noParaDef {psFirstLineIndent = Just (Zw (-1))})])]),
      testCase "a table written twice in style.toml is a TOML error (G03006)" $
        codes (parseStyle (FileId 0) "[paragraph-styles.quote]\nindent = \"1zw\"\n\n[paragraph-styles.quote]\nindent = \"2zw\"\n") @?= ["G03006"]
    ]
  where
    styleOf t = either (\ds -> assertFailure (show ds) >> pure defaultStyle) pure (parseStyle (FileId 0) t)
    localPara xs = noLocalStyles {lsParaStyles = Map.fromList xs}
    localChar xs = noLocalStyles {lsCharStyles = Map.fromList xs}
    isLeftE = either (const True) (const False)

pageSizeTests :: [TestTree]
pageSizeTests =
  [ testCase "width and height are dimensions" $ do
      trim "{ width = \"148mm\", height = \"210mm\" }" @?= Right (Just (abs' "148mm", abs' "210mm"))
      trim "{ width = \"396pt\", height = \"612pt\" }" @?= Right (Just (396 * 65536, 612 * 65536))
      trim "{ width = \"100mm\", height = \"600Q\" }" @?= Right (Just (abs' "100mm", abs' "600Q"))
      trim "{ width = \"210mm\", height = \"148mm\" }" @?= Right (Just (abs' "210mm", abs' "148mm")),
    testCase "a page given in inches (golem-project ADR 0010)" $
      trim "{ width = \"5.5in\", height = \"8.5in\" }" @?= trim "{ width = \"396pt\", height = \"612pt\" }",
    testCase "a page given by dimensions is the same as the named size" $
      trim "{ width = \"107.95mm\", height = \"174.625mm\" }" @?= trim "\"mass-market\"",
    testCase "the named sizes are the table in sp" $
      sequence_
        [ trim ("\"" <> n <> "\"") @?= Right (Just (mm w, mm h))
        | n <- ["A4", "A5", "A6", "B5", "B6", "四六判", "mass-market"],
          Just (w, h) <- [pageSize n]
        ],
    testCase "the sp of every named size are fixed across the move to Golem.Length (docs/adr ADR 0103)" $
      sequence_
        [ trim ("\"" <> n <> "\"") @?= Right (Just wh)
        | (n, wh) <-
            [ ("A4", (39011981, 55174088)),
              ("A5", (27494158, 39011981)),
              ("A6", (19505991, 27494158)),
              ("B5", (33810384, 47743234)),
              ("B6", (23778731, 33810384)),
              ("四六判", (23592960, 34925012)),
              ("菊判", (27865701, 40869694)),
              ("新書判", (19134448, 33810384)),
              ("mass-market", (20054016, 32440320))
            ]
        ],
    testCase "菊判 and 新書判" $ do
      trim "\"菊判\"" @?= trim "{ width = \"150mm\", height = \"220mm\" }"
      trim "\"新書判\"" @?= trim "{ width = \"103mm\", height = \"182mm\" }"
      assertBool "菊判" (isRight (trim "\"菊判\""))
      assertBool "新書判" (isRight (trim "\"新書判\"")),
    testCase "root ADR 0547 I2: an unknown size and a value not a length are G03017, a missing width or height G03152, a size out of range G03153, an unknown key G03136" $ do
      sizeError "G03017" "\"148mm x 210mm\"" "未知の判型です: 148mm x 210mm。表にない判型は size = { width = \"…\", height = \"…\" } で書きます"
      sizeError "G03017" "\"A3\"" "未知の判型です: A3"
      -- a name with x is no longer left to the PDF's G07001 (golem-driver ADR 0016)
      sizeError "G03017" "\"148x210\"" "未知の判型です: 148x210"
      sizeError "G03017" "\"菊版\"" "未知の判型です: 菊版"
      sizeError "G03017" "\"新書版\"" "未知の判型です: 新書版"
      sizeError "G03152" "{ width = \"148mm\" }" "判型には height と、width か panels のどちらか一方を書きます"
      sizeError "G03136" "{ width = \"148mm\", height = \"210mm\", depth = \"1mm\" }" "depth"
      sizeError "G03153" "{ width = \"10zw\", height = \"210mm\" }" "判型には zw を使えません"
      sizeError "G03153" "{ width = \"0mm\", height = \"210mm\" }" "判型の幅と高さは 0 より大きい寸法です"
      sizeError "G03017" "{ width = \"148\", height = \"210mm\" }" "長さの書き方が不正です: 148",
    testCase "G03017 is at the value of size" $
      case parseStyle (FileId 0) "[page]\nsize = \"A3\"\n" of
        Left [d] -> spanStart (diagSpan d) @?= 14
        r -> assertFailure (show r)
  ]
  where
    src v = "[page]\nsize = " <> v <> "\n"
    trim v = fmap (fmap pageTrimSize . stPage) (parseStyle (FileId 0) (src v))
    abs' t = case parseDim t of
      Just (Abs x) -> x
      d -> error (show d)
    mm x = Sp (round (x * 72 * 65536 / (254 / 10) :: Rational))
    isRight = either (const False) (const True)
    sizeError code v needle = case parseStyle (FileId 0) (src v) of
      Left ds -> do
        map (\d -> let DiagnosticCode c = diagCode d in c) ds @?= [code]
        assertBool (show (map diagMessage ds)) (any ((needle `T.isInfixOf`) . diagMessage) ds)
      Right _ -> assertFailure ("not an error: " <> T.unpack v)

{- | The size conflicts of docs/adr/0214 with [notes] mark-size written:
G03253 alone, at the value of mark-size, before the conflict G03144
(ADR 0344 I5); without mark-size the same styles give nothing (I1).
-}
markSizeConflictTests :: [TestTree]
markSizeConflictTests =
  [ testCase ("ADR 0344 I5: " <> name) (retired styles notes)
  | (name, styles, notes) <-
      [ ("mark-style not written, the user's note-mark writes the size", "[character-styles.note-mark]\nsize = \"0.6zw\"\n", ""),
        ("mark-style not written, note-mark is based on a style that writes the size", "[character-styles.big]\nsize = \"0.6zw\"\n[character-styles.note-mark]\nbased-on = \"big\"\n", ""),
        ("mark-style = \"note-mark\" that writes the size", "[character-styles.note-mark]\nsize = \"0.6zw\"\n", "mark-style = \"note-mark\"\n"),
        ("mark-style itself writes the size", "[character-styles.mine]\nsize = \"0.6zw\"\n", "mark-style = \"mine\"\n"),
        ("the size one based-on away", "[character-styles.big]\nsize = \"0.6zw\"\n[character-styles.mine]\nbased-on = \"big\"\n", "mark-style = \"mine\"\n"),
        ("the size two based-on away", "[character-styles.big]\nsize = \"0.6zw\"\n[character-styles.mid]\nbased-on = \"big\"\n[character-styles.mine]\nbased-on = \"mid\"\n", "mark-style = \"mine\"\n"),
        ("no definition writes a size", "", ""),
        ("mark-style without a size", "[character-styles.mine]\nsynthetic-bold = true\n", "mark-style = \"mine\"\n")
      ]
  ]
    <> [ testCase "ADR 0344 I1: the same styles without mark-size give no G03253" $ do
           codes (parseStyle (FileId 0) "[character-styles.note-mark]\nsize = \"0.6zw\"\n") @?= []
           codes (parseStyle (FileId 0) "[character-styles.big]\nsize = \"0.6zw\"\n[character-styles.mine]\nbased-on = \"big\"\n[notes]\nmark-style = \"mine\"\n") @?= []
       ]
  where
    retired styles notes = do
      let src = styles <> "[notes]\nmark-size = \"0.65zw\"\n" <> notes
      case parseStyle (FileId 0) src of
        Left [d] -> do
          diagCode d @?= DiagnosticCode "G03253"
          spanStart (diagSpan d) @?= fromIntegral (T.length (fst (T.breakOn "\"0.65zw\"" src)))
        other -> assertFailure (show other)
