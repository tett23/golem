{- | The requirement @setting@ in a book (root ADR 0614): the values of
@Golem.Setting@ are those of the context a plugin gets, from style.toml,
for every entry of the evaluation; golem build and golem svg give them.
-}
module SettingSpec (settingTests) where

import Control.Monad (forM, forM_)
import Data.Bifunctor (first)
import Data.ByteString qualified as BS
import Data.List (isSuffixOf, sort)
import Data.Map.Strict qualified as Map
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Golem.Doc.IR
import Golem.Driver
import Golem.Eval.File.Context (EvalResult (..))
import Golem.Evaluate.Plugins (HostContext (..))
import Golem.Project (Project (..), ProjectFailure (..), SourceFile (..))
import Golem.Project.Style.Checks (parseStyle)
import Golem.Syntax
import Golem.TestSupport.Manifest (TestManifest (..), manifestToml, testManifest)
import Support (horizontalStyle, pdfStyle)
import System.Directory (createDirectoryIfMissing, doesDirectoryExist, listDirectory)
import System.FilePath (takeDirectory, (</>))
import System.IO.Temp (withSystemTempDirectory)
import Test.Tasty
import Test.Tasty.HUnit

-- | The functions that read the settings: the inline command values, and the filters mark and numerals.
settings :: Text
settings =
  T.unlines
    [ "import Golem.Inline",
      "import Golem.Block",
      "import Golem.Setting",
      "",
      "pub inline values :: <setting \"writing-mode\", setting \"vertical-numbers\"> Inlines",
      "values = Inline.text (modeName ++ \"/\" ++ numbersName)",
      "",
      "modeName :: <setting \"writing-mode\"> String",
      "modeName = case Setting.writingMode of {",
      "  Setting.Horizontal -> \"horizontal\"",
      "  Setting.Vertical -> \"vertical\"",
      "}",
      "",
      "numbersName :: <setting \"vertical-numbers\"> String",
      "numbersName = case Setting.verticalNumbers of {",
      "  Setting.Kanji -> \"kanji\"",
      "  Setting.KanjiDigits -> \"kanji-digits\"",
      "  Setting.Tcy -> \"tcy\"",
      "  Setting.Auto -> \"auto\"",
      "  Setting.AutoDigits -> \"auto-digits\"",
      "}",
      "",
      "pub filter \"mark\" mark :: Blocks -> <setting \"writing-mode\", setting \"vertical-numbers\"> Blocks",
      "mark bs = bs ++ Block.paragraph values",
      "",
      "pub filter \"numerals\" numerals :: Blocks -> <setting \"writing-mode\"> Blocks",
      "numerals bs = bs ++ Block.paragraph (Inline.text (digits 123))",
      "",
      "digits :: Nat -> <setting \"writing-mode\"> String",
      "digits n = case Setting.writingMode of {",
      "  Setting.Vertical -> String.map kanji (String.fromNat n)",
      "  Setting.Horizontal -> String.fromNat n",
      "}",
      "",
      "kanji :: Char -> Char",
      "kanji '0' = '〇'",
      "kanji '1' = '一'",
      "kanji '2' = '二'",
      "kanji '3' = '三'",
      "kanji '4' = '四'",
      "kanji '5' = '五'",
      "kanji '6' = '六'",
      "kanji '7' = '七'",
      "kanji '8' = '八'",
      "kanji '9' = '九'",
      "kanji c = c"
    ]

-- | The import of the functions as s.
imported :: Text -> Text
imported body = "@import functions/settings.emet * as s\n\n" <> body

-- | A filter of the functions over these chapters.
filterOn :: Text -> [Text] -> Text
filterOn name files = "\n[[filters]]\nfunction = \"functions/settings.emet\"\nfilter = \"" <> name <> "\"\nfiles = [" <> T.intercalate ", " ["\"" <> f <> "\"" | f <- files] <> "]\n"

{- | A book of the text target: style.toml, the chapters, the functions,
and lines added to the manifest.
-}
withBook :: BS.ByteString -> [(FilePath, Text)] -> Text -> (FilePath -> IO a) -> IO a
withBook style chapters extra k = withSystemTempDirectory "golem-0614" $ \tmp -> do
  BS.writeFile (tmp </> "manifest.toml") (TE.encodeUtf8 (manifestToml testManifest {tmChapters = map (T.pack . fst) chapters, tmTargets = ["text"]} <> extra))
  BS.writeFile (tmp </> "style.toml") style
  forM_ (("functions/settings.emet", settings) : chapters) $ \(p, t) ->
    createDirectoryIfMissing True (takeDirectory (tmp </> p)) >> BS.writeFile (tmp </> p) (TE.encodeUtf8 t)
  k tmp

evaluated :: FilePath -> IO Evaluated
evaluated tmp = evaluateProject Dev tmp >>= either (\f -> assertFailure (show (pfDiagnostics f)) >> fail "unreachable") pure

codesIn :: Evaluated -> [Text]
codesIn e = [c | d <- evDiagnostics e, let DiagnosticCode c = diagCode d]

-- | The texts of the paragraphs of a file, a paragraph a text.
texts :: Evaluated -> FilePath -> [Text]
texts e path =
  [ T.concat [t | Text _ t <- is]
  | (fid, sf) <- Map.toList (projectSources (evProject e)),
    sfPath sf == path,
    Just r <- [Map.lookup fid (evResults e)],
    Block _ _ _ (Paragraph _ is) <- docBlocks (erDocument r)
  ]

-- | The context of a style.toml as a plugin gets it.
contextOf :: BS.ByteString -> IO HostContext
contextOf style = either (\ds -> assertFailure (show ds) >> fail "unreachable") (pure . hostContext) (parseStyle (FileId 0) (TE.decodeUtf8 style))

-- | The style of the vertical writing with this value of [numbers] vertical.
verticalWith :: Text -> BS.ByteString
verticalWith v = pdfStyle <> TE.encodeUtf8 ("\n[numbers]\nvertical = \"" <> v <> "\"\n")

-- | The files under a folder and their bytes, by their paths from it.
filesUnder :: FilePath -> IO [(FilePath, BS.ByteString)]
filesUnder dir = do
  entries <- sort <$> listDirectory dir
  concat
    <$> forM
      entries
      ( \e -> do
          isDir <- doesDirectoryExist (dir </> e)
          if isDir then map (first (e </>)) <$> filesUnder (dir </> e) else (\b -> [(e, b)]) <$> BS.readFile (dir </> e)
      )

settingTests :: TestTree
settingTests =
  testGroup
    "the requirement setting (root ADR 0614)"
    [ testCase "root ADR 0614 I1, I4: Setting is the context of a plugin, for the default, vertical writing and each value of [numbers] vertical" $
        forM_ ("" : pdfStyle : map verticalWith ["kanji", "kanji-digits", "tcy", "auto", "auto-digits"]) $ \style ->
          withBook style [("a.gm", imported "[s.values]\n")] "" $ \tmp -> do
            e <- evaluated tmp
            HostContext mode numbers <- contextOf style
            (codesIn e, texts e "a.gm") @?= ([], [mode <> "/" <> numbers]),
      testCase "root ADR 0614 I2: two chapters, before and after @set, and a filter give the same values" $
        withBook (verticalWith "tcy") [("a.gm", imported "[s.values]\n\n@set x = \"v\"\n\n[s.values]\n\n[= x]\n"), ("b.gm", imported "[s.values]\n")] (filterOn "mark" ["a.gm", "b.gm"]) $ \tmp -> do
          e <- evaluated tmp
          codesIn e @?= []
          texts e "a.gm" @?= ["vertical/tcy", "vertical/tcy", "v", "vertical/tcy"]
          texts e "b.gm" @?= ["vertical/tcy", "vertical/tcy"],
      testCase "root ADR 0614 I4: setting in [functions.requires] is G03101" $
        withBook "" [("a.gm", "本文。\n")] "\n[functions.requires]\nsetting = [\"writing-mode\"]\n" $ \tmp -> do
          r <- evaluateProject Dev tmp
          let ds = either pfDiagnostics evDiagnostics r
          [c | d <- ds, let { DiagnosticCode c = diagCode d }, c == "G03101"] @?= ["G03101"],
      testCase "root ADR 0614 I6: style.toml is a file to watch only when a signature asks for setting" $ do
        withBook "" [("a.gm", imported "[s.values]\n")] "" $ \tmp -> do
          e <- evaluated tmp
          assertBool (show (evTableFiles e)) ("style.toml" `elem` evTableFiles e)
        withBook "" [("a.gm", "本文。\n")] "" $ \tmp -> do
          BS.writeFile (tmp </> "functions/settings.emet") "import Golem.Inline\npub inline plain :: Inlines\nplain = Inline.text \"x\"\n"
          BS.writeFile (tmp </> "a.gm") "@import functions/settings.emet * as s\n\n[s.plain]\n"
          e <- evaluated tmp
          codesIn e @?= []
          assertBool (show (evTableFiles e)) ("style.toml" `notElem` evTableFiles e),
      testCase "root ADR 0614 I8: a filter that reads setting over three chapters builds the same bytes and diagnostics, twice, in parallel and in sequence" $ do
        let chapters = [(c, "第" <> T.pack c <> "章。\n") | c <- ["a.gm", "b.gm", "c.gm"]]
        runs <- forM [True, True, False] $ \par -> withBook (verticalWith "auto") chapters (filterOn "mark" ["a.gm", "b.gm", "c.gm"]) $ \tmp -> do
          r <- build (defaultOptions tmp) {optParallel = par}
          outs <- filesUnder (tmp </> "build")
          pure ([(diagCode d, diagSpan d, diagMessage d) | d <- brDiagnostics r], outs)
        case runs of
          run0 : rest -> do
            [c | (c, _, _) <- fst run0] @?= []
            assertBool "the mark in the outputs" (any (BS.isInfixOf (TE.encodeUtf8 "vertical/auto") . snd) (snd run0))
            mapM_ (@?= run0) rest
          [] -> assertFailure "no run",
      testCase "root ADR 0614 A1: a filter that reads Setting.writingMode gives kanji in a vertical book and Arabic numerals in a horizontal one" $
        forM_ [(pdfStyle, "一二三", "123"), (horizontalStyle, "123", "一二三")] $ \(style, wanted, unwanted) ->
          withBook style [("a.gm", "本文。\n")] (filterOn "numerals" ["a.gm"]) $ \tmp -> do
            r <- build (defaultOptions tmp)
            [c | d <- brDiagnostics r, let { c = diagCode d }, diagSeverity d == Error] @?= []
            outs <- filesUnder (tmp </> "build")
            let text = BS.concat [b | (p, b) <- outs, ".txt" `isSuffixOf` p]
            assertBool (show outs) (TE.encodeUtf8 wanted `BS.isInfixOf` text)
            assertBool (show outs) (not (TE.encodeUtf8 unwanted `BS.isInfixOf` text)),
      testCase "root ADR 0614 A2: golem svg evaluates setting in the horizontal default without --style, and in the vertical writing of the --style given" $
        withSystemTempDirectory "golem-0614-svg" $ \root -> do
          BS.writeFile (root </> "art.emet")
            $ TE.encodeUtf8
            $ T.unlines
              [ "import Golem.Layout",
                "import Golem.Setting",
                "pub block art :: <setting \"writing-mode\"> Layout.Drawing",
                "art = Layout.Drawing 10 10 alt []",
                "",
                "alt :: <setting \"writing-mode\"> String",
                "alt = case Setting.writingMode of {",
                "  Setting.Horizontal -> \"horizontal-art\"",
                "  Setting.Vertical -> \"vertical-art\"",
                "}"
              ]
          BS.writeFile (root </> "vertical.toml") pdfStyle
          plain <- standaloneSvg (root </> "art.emet") Nothing Nothing (Just "art") Nothing
          vertical <- standaloneSvg (root </> "art.emet") Nothing Nothing (Just "art") (Just (root </> "vertical.toml"))
          let has t = either (const False) (T.isInfixOf t)
          assertBool (show (first pfDiagnostics plain)) (has "horizontal-art" plain)
          assertBool (show (first pfDiagnostics vertical)) (has "vertical-art" vertical)
    ]
