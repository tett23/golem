{- | Names that point at nothing are errors (root ADR 0877): the paths of
files of [[filters]] of manifest.toml, and the font roles of the units and
of the pictures drawn with characters that functions and filters make.
-}
module NamesSpec (namesTests) where

import Control.Monad (forM_)
import Data.ByteString qualified as BS
import Data.List (nub, sort)
import Data.Map.Strict qualified as Map
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Golem.Doc.Made (documentTexts)
import Golem.Driver
import Golem.Eval.File.Context (EvalResult (..))
import Golem.Project (Project (..), ProjectFailure (..), SourceFile (..))
import Golem.Syntax
import Golem.TestSupport.Manifest (TestManifest (..), manifestToml, testManifest)
import Support (fakeBody, horizontalStyle)
import System.Directory (createDirectoryIfMissing, createFileLink)
import System.FilePath (takeDirectory, (</>))
import System.IO.Temp (withSystemTempDirectory)
import Test.Tasty
import Test.Tasty.HUnit

namesTests :: TestTree
namesTests =
  testGroup
    "names that point at nothing (root ADR 0877)"
    [ testGroup "files of [[filters]]" filesTests,
      testGroup "the font roles of units and pictures drawn with characters" rolesTests
    ]

-- | A project of chapters and other files, with lines after the manifest.
withProject :: [Text] -> BS.ByteString -> Text -> [(FilePath, Text)] -> (FilePath -> IO a) -> IO a
withProject chapters style extra files k = withSystemTempDirectory "golem-0877" $ \tmp -> do
  let write p t = createDirectoryIfMissing True (takeDirectory (tmp </> p)) >> BS.writeFile (tmp </> p) t
  write "manifest.toml" (TE.encodeUtf8 (manifestToml testManifest {tmChapters = chapters, tmTargets = ["text"]} <> extra))
  write "style.toml" style
  forM_ files $ \(p, t) -> write p (TE.encodeUtf8 t)
  k tmp

evaluated :: FilePath -> IO Evaluated
evaluated tmp = evaluateProject Dev tmp >>= either (assertFailure . show . pfDiagnostics) pure

codeOf :: Diagnostic -> Text
codeOf d = let DiagnosticCode c = diagCode d in c

errorsOf :: Evaluated -> [Diagnostic]
errorsOf e = filter ((== Error) . diagSeverity) (evDiagnostics e)

-- | The chapters the filter put its mark in.
marked :: Evaluated -> [FilePath]
marked e = [sfPath sf | (fid, sf) <- Map.toList (projectSources (evProject e)), Just r <- [Map.lookup fid (evResults e)], "印" `elem` map snd (documentTexts (erDocument r))]

markEmet :: Text
markEmet = "@filter(\"mark\")\npub mark :: Blocks -> Blocks\nmark bs = bs ++ block::paragraph (inline::text \"印\")\n"

markItem :: [Text] -> Text
markItem given = "\n[[filters]]\nfunction = \"f.emet\"\nfilter = \"mark\"\nfiles = [" <> T.intercalate ", " ["\"" <> p <> "\"" | p <- given] <> "]\n"

-- | Two chapters, a .gm that is no chapter, one that a chapter imports, and a link to the first chapter.
withFiles :: Text -> (FilePath -> IO a) -> IO a
withFiles extra k =
  withProject
    ["chapters/01.gm", "./chapters/02.gm"]
    horizontalStyle
    extra
    [ ("chapters/01.gm", "@import vars.gm { price }\n\n一 [= price]\n"),
      ("chapters/02.gm", "二\n"),
      ("chapters/03.gm", "三\n"),
      ("vars.gm", "@set price = 1\n"),
      ("f.emet", markEmet)
    ]
    $ \tmp -> createFileLink (tmp </> "chapters/01.gm") (tmp </> "link.gm") >> k tmp

-- | Each path, and the chapter it is or its error.
paths :: [(Text, Either (Text, Text) FilePath)]
paths =
  [ ("chapters/01.gm", Right "chapters/01.gm"),
    ("./chapters/01.gm", Right "chapters/01.gm"),
    ("chapters/../chapters//01.gm", Right "chapters/01.gm"),
    ("link.gm", Right "chapters/01.gm"),
    ("chapters/02.gm", Right "chapters/02.gm"),
    ("chapters/09.gm", Left ("G03002", "ファイルがありません: chapters/09.gm")),
    ("chapters/*.gm", Left ("G03002", "ファイルがありません: chapters/*.gm")),
    ("chapters", Left ("G03002", "ファイルがありません: chapters")),
    ("chapters/03.gm", Left ("G03444", "[[filters]] の files のファイルが、本の章にありません: chapters/03.gm")),
    ("./chapters/03.gm", Left ("G03444", "[[filters]] の files のファイルが、本の章にありません: ./chapters/03.gm")),
    ("vars.gm", Left ("G03444", "[[filters]] の files のファイルが、本の章にありません: vars.gm")),
    ("../x.gm", Left ("G03003", "プロジェクトルートの外を指しています: ../x.gm")),
    ("/x.gm", Left ("G03003", "絶対パスは使えません: /x.gm")),
    ("https://example.com/x.gm", Left ("G03003", "URL は使えません: https://example.com/x.gm"))
  ]

-- | The errors of files are those expected, each where its element starts, and the filter is applied to the chapters expected.
checkFiles :: [(Text, Either (Text, Text) FilePath)] -> IO ()
checkFiles given = withFiles (markItem (map fst given)) $ \tmp -> do
  e <- evaluated tmp
  manifest <- TE.decodeUtf8Lenient <$> BS.readFile (tmp </> "manifest.toml")
  let (before, items) = T.breakOnEnd "files = [" manifest
      startOf p = BS.length (TE.encodeUtf8 (before <> fst (T.breakOn ("\"" <> p <> "\"") items)))
      at p = mkSpan (projectManifestFile (evProject e)) (startOf p) (startOf p)
      name = show (map fst given)
  assertEqual name [(c, m, at p) | (p, Left (c, m)) <- given] [(codeOf d, diagMessage d, diagSpan d) | d <- errorsOf e]
  assertEqual name (sort (nub [c | (_, Right c) <- given])) (sort (marked e))

filesTests :: [TestTree]
filesTests =
  [ testCase "root ADR 0877 I1, I4: no path is no error, and the filter is applied to no chapter" $ checkFiles [],
    testCase "root ADR 0877 I1, I2: each way to write a path, alone" $ forM_ paths (checkFiles . pure),
    testCase "root ADR 0877 I1, I2: every path at once, each error at its element" $ checkFiles paths,
    testCase "root ADR 0877 I2: a path written in another way gives the same documents" $ do
      let documents p = withFiles (markItem [p]) (fmap (Map.map erDocument . evResults) . evaluated)
      canonical <- documents "chapters/01.gm"
      forM_ ["./chapters/01.gm", "chapters/../chapters//01.gm", "link.gm"] $ \p -> documents p >>= assertEqual (T.unpack p) canonical
  ]

fontsEmet :: Text
fontsEmet =
  T.unlines
    [ "@inline",
      "@defaults(font = \"\")",
      "pub face :: String -> Inlines",
      "face font = [unitOf font]",
      "@inline",
      "@defaults(font = \"\")",
      "pub twice :: String -> Inlines",
      "twice font = [unitOf font, unitOf font, unitOf \"other\"]",
      "@inline",
      "pub deep :: Inlines -> Inlines",
      "deep xs = [Ruby (RubyAnnotation [unitOf \"nosuch\"] \"よみ\" Nothing)] ++ xs",
      "@block",
      "@defaults(font = \"\")",
      "pub art :: String -> Blocks",
      "art font = [artOf font]",
      "@filter(\"arts\")",
      "pub arts :: Blocks -> Blocks",
      "arts bs = bs ++ [artOf \"nosuch\", artOf \"nosuch\", artOf \"heading\", artOf \"\"]",
      "@filter(\"units\")",
      "pub units :: Blocks -> Blocks",
      "units bs = bs ++ block::paragraph [unitOf \"nosuch\", Kenten Nothing [unitOf \"nosuch\"], unitOf \"heading\", unitOf \"\"]",
      "@book(\"book\")",
      "pub book :: List Blocks -> List Blocks",
      "book chapters = List.map withBoth chapters",
      "withBoth :: Blocks -> Blocks",
      "withBoth bs = bs ++ [artOf \"nosuch\"] ++ block::paragraph [unitOf \"nosuch\"]",
      "@block(\"scene-break\")",
      "pub sceneBreak :: Blocks",
      "sceneBreak = [artOf \"nosuch\", artOf \"nosuch\"]",
      "unitOf :: String -> Inline",
      "unitOf font = Unit (roleOf font) UnitIdeograph UnitSideways Nothing \"(^_^)\"",
      "artOf :: String -> Block",
      "artOf font = TextArtBlock [\"(^_^)\"] (roleOf font) (Just \"顔\") 0.5",
      "roleOf :: String -> Maybe Symbol",
      "roleOf \"\" = Nothing",
      "roleOf s = Just (Symbol.fromString s)"
    ]

{- | The errors of a chapter with the functions, each with the text of the
chapter at its span. style.toml has the roles body and heading.
-}
rolesOf :: Text -> Text -> Text -> IO [(Text, Text, Text)]
rolesOf styleExtra extra source =
  withProject ["a.gm"] (horizontalStyle <> fakeBody <> TE.encodeUtf8 ("\n[fonts.heading]\nja = \"fonts/h.otf\"\n" <> styleExtra)) extra [("a.gm", chapter), ("f.emet", fontsEmet)] $ \tmp -> do
    e <- evaluated tmp
    pure [(codeOf d, diagMessage d, textAt (diagSpan d)) | d <- errorsOf e]
  where
    chapter = "@import f.emet { face, twice, deep, art }\n\n" <> source
    textAt sp = T.strip (TE.decodeUtf8Lenient (BS.take (spanEnd sp - spanStart sp) (BS.drop (spanStart sp) (TE.encodeUtf8 chapter))))

unknown :: Text -> (Text, Text)
unknown role = ("G03008", "style.toml にないフォントの役割です: " <> role)

withoutPlaces :: [(Text, Text, Text)] -> [(Text, Text)]
withoutPlaces ds = [(c, m) | (c, m, _) <- ds]

filterItem :: Text -> Text -> Text
filterItem table name = "\n[[" <> table <> "]]\nfunction = \"f.emet\"\nfilter = \"" <> name <> "\"\n"

rolesTests :: [TestTree]
rolesTests =
  [ testCase "root ADR 0877 I3: a unit of a role that [fonts] does not have is one G03008 at the command" $
      rolesOf "" "" "あ[face font=nosuch]い\n" >>= (@?= [("G03008", "style.toml にないフォントの役割です: nosuch", "[face font=nosuch]")]),
    testCase "root ADR 0877 I3: a picture drawn with characters of such a role is one G03008 at the block command" $
      rolesOf "" "" "あ\n\n@art font=nosuch\n" >>= (@?= [("G03008", "style.toml にないフォントの役割です: nosuch", "@art font=nosuch")]),
    testCase "root ADR 0877 I3: each role of a command is one error" $
      rolesOf "" "" "[twice font=nosuch]\n" >>= (@?= [unknown "nosuch", unknown "other"]) . withoutPlaces,
    testCase "root ADR 0877 I3: a unit inside a ruby is checked" $
      rolesOf "" "" "[deep: 字]\n" >>= (@?= [unknown "nosuch"]) . withoutPlaces,
    testCase "root ADR 0877 I3, I4: a role of [fonts] and no role are no error; code is an error when it is written and is not there" $ do
      rolesOf "" "" "[face font=heading][face]\n\n@art font=heading\n\n@art\n" >>= (@?= [])
      rolesOf "" "" "@art font=code\n" >>= (@?= [unknown "code"]) . withoutPlaces,
    testCase "root ADR 0877 I3: each picture a filter made of such a role is an error" $
      rolesOf "" (filterItem "filters" "arts" <> "files = [\"a.gm\"]\n") "本文\n" >>= (@?= [unknown "nosuch", unknown "nosuch"]) . withoutPlaces,
    testCase "root ADR 0877 I3: each unit a filter made of such a role is an error" $
      rolesOf "" (filterItem "filters" "units" <> "files = [\"a.gm\"]\n") "本文\n" >>= (@?= [unknown "nosuch", unknown "nosuch"]) . withoutPlaces,
    testCase "root ADR 0877 I3: each picture and each unit a book filter made of such a role is an error" $
      rolesOf "" (filterItem "book-filters" "book") "本文\n" >>= (@?= [unknown "nosuch", unknown "nosuch"]) . withoutPlaces,
    testCase "root ADR 0877 I3: the function of a separator gives one error for each role at the separator" $
      rolesOf "\n[separators.default]\nfunction = \"f.emet\"\ncommand = \"scene-break\"\n" "" "前\n\n---\n\n後\n" >>= (@?= [("G03008", "style.toml にないフォントの役割です: nosuch", "---")])
  ]
