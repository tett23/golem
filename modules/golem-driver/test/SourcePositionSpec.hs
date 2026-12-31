{- | The positions of the diagnostics of filters, of Emet and of the
manifest (root ADR 0609): the nodes a filter makes take the range of the
nearest node of the source, with where the filter made them as a related
position, and the errors of the manifest are at their values.
-}
module SourcePositionSpec (sourcePositionTests) where

import Control.Monad (forM_)
import Data.ByteString qualified as BS
import Data.Functor.Const (Const (..))
import Data.List (nub)
import Data.Map.Strict qualified as Map
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Data.Text.IO qualified as TIO
import Golem.Doc.IR
import Golem.Doc.Made (traverseFormulas)
import Golem.Driver
import Golem.Eval.File.Context (EvalResult (..))
import Golem.Project (Project (..), ProjectFailure (..), SourceFile (..))
import Golem.Syntax
import OnlyWithPlugins (onlyWithPlugins)
import Support
import System.Directory (createDirectoryIfMissing)
import System.FilePath (takeDirectory, (</>))
import Test.Tasty
import Test.Tasty.HUnit

-- | A project of chapters, with more files, and lines added to the manifest.
withBook :: [(FilePath, Text)] -> [(FilePath, Text)] -> Text -> (FilePath -> IO a) -> IO a
withBook chapters files extra k =
  withChapters "" chapters [] $ \tmp -> do
    -- keys outside a table go first, where no table takes them
    m <- TIO.readFile (tmp </> "manifest.toml")
    TIO.writeFile (tmp </> "manifest.toml") (if "[" `T.isPrefixOf` extra then m <> "\n" <> extra else extra <> m)
    mapM_ (\(p, t) -> createDirectoryIfMissing True (takeDirectory (tmp </> p)) >> BS.writeFile (tmp </> p) (TE.encodeUtf8 t)) files
    k tmp

-- | A book of a.gm with the filter f of f.emet over it.
withFilter :: Text -> Text -> (FilePath -> IO a) -> IO a
withFilter chapter emet = withBook [("a.gm", chapter)] [("f.emet", emet)] filterItem

filterItem :: Text
filterItem = "[[filters]]\nfunction = \"f.emet\"\nfilter = \"f\"\nfiles = [\"a.gm\"]\n"

-- | The diagnostics of the evaluation, or of the failure to load.
buildDiagnostics :: FilePath -> IO [Diagnostic]
buildDiagnostics tmp = either pfDiagnostics evDiagnostics <$> evaluateProject Dev tmp

-- | The diagnostics of a code.
codeOf :: Text -> [Diagnostic] -> [Diagnostic]
codeOf c = filter ((== DiagnosticCode c) . diagCode)

-- | a.gm is the first chapter, after manifest.toml.
chapterFile, manifestFile :: FileId
chapterFile = FileId 1
manifestFile = FileId 0

-- | The range of the bytes of the first occurrence of a piece of a.gm.
inChapter :: Text -> Text -> SrcSpan
inChapter src piece =
  let start = BS.length (TE.encodeUtf8 (fst (T.breakOn piece src)))
   in mkSpan chapterFile start (start + BS.length (TE.encodeUtf8 piece))

-- | Where a value starts in manifest.toml: before the first occurrence of the piece after the key.
inManifest :: FilePath -> Text -> IO SrcSpan
inManifest tmp piece = do
  m <- TIO.readFile (tmp </> "manifest.toml")
  let start = BS.length (TE.encodeUtf8 (fst (T.breakOn piece m)))
  pure (mkSpan manifestFile start start)

-- | Whether a span is in neither a.gm nor manifest.toml, as one in f.emet is.
inEmet :: SrcSpan -> Bool
inEmet sp = spanFile sp `notElem` [chapterFile, manifestFile]

isBorrowed :: Made -> Bool
isBorrowed = \case
  Borrowed _ -> True
  _ -> False

isTop :: SrcSpan -> Bool
isTop sp = spanStart sp == 0 && spanEnd sp == 0

-- | The blocks of a.gm after the filters.
blocksOf :: Evaluated -> [Block]
blocksOf e = concat [docBlocks (erDocument r) | (fid, sf) <- Map.toList (projectSources (evProject e)), sfPath sf == "a.gm", Just r <- [Map.lookup fid (evResults e)]]

evaluated :: FilePath -> IO Evaluated
evaluated tmp = evaluateProject Dev tmp >>= either (\f -> assertFailure (show (pfDiagnostics f)) >> fail "unreachable") pure

-- | A paragraph a filter makes, with a link whose URL the IR does not take (E06104 from validateDocument).
badParagraph :: Text
badParagraph = "block::paragraph [Link \"javascript:x\" (inline::text \"a\")]"

-- | A paragraph a filter makes, of a character style that style.toml does not have (G02018).
unknownStyle :: Text
unknownStyle = "block::paragraph (inline::style (Symbol.fromString \"nostyle\") (inline::text \"x\"))"

{- | The projects of the codes of I1, each with what to check: a code and
a build where it comes out, from a filter, from Emet or from the
manifest. E06101, which comes out where a function is called, has a test
of its own (I10).
-}
i1Cases :: [(Text, [(FilePath, Text)], [(FilePath, Text)], Text)]
i1Cases =
  [ ("E04100", [("a.gm", "本文。\n")], [("f.emet", "@filter\npub f :: Blocks -> Blocks\nf bs = spin bs\nspin :: Blocks -> Blocks\nspin bs = spin bs\n")], filterItem),
    ("E04101", [("a.gm", "本文。\n")], [("f.emet", "import golem_host\n@filter\npub f :: Blocks -> Blocks\nf bs = case deep 20000 == 0 of { True -> bs; False -> bs }\ndeep :: Int -> Int\ndeep 0 = 0\ndeep n = 1 + deep (n - 1)\n")], filterItem),
    ("E04102", [("a.gm", "本文。\n")], [("f.emet", "import golem_host\n@filter\npub f :: Blocks -> Blocks\nf bs = case a == 0 of { True -> bs; False -> bs }\n  where {\n    a :: Nat\n    a = case 1 == 1 of { True -> a + 1; False -> 0 }\n  }\n")], filterItem),
    ("G02355", [("a.gm", "本文。\n")], [("f.emet", "import golem_host\n@filter\npub f :: Blocks -> Blocks\nf bs = case bs of {\n  [Paragraph s [t]] -> [Paragraph s [inline::at (inline::spanOf t 0 99) t]]\n  _ -> bs\n}\n")], filterItem),
    ("E06104", [("a.gm", "本文。\n")], [("f.emet", "import golem_host\n@filter\npub f :: Blocks -> Blocks\nf bs = " <> badParagraph <> " ++ bs\n")], filterItem),
    ("G02017", [("a.gm", "本文。\n")], [("f.emet", "import golem_host\n@filter\npub f :: Blocks -> Blocks\nf bs = bs ++ block::paragraph (inline::color (Symbol.fromString \"nocolor\") (inline::text \"x\"))\n")], filterItem),
    ("G02018", [("a.gm", "本文。\n")], [("f.emet", "import golem_host\n@filter\npub f :: Blocks -> Blocks\nf bs = bs ++ " <> unknownStyle <> "\n")], filterItem),
    ("G02021", [("a.gm", "本文。\n")], [("f.emet", "import golem_host\n@filter\npub f :: Blocks -> Blocks\nf bs = bs ++ block::paragraph [Cite [CiteYearItem \"nokey\" Nothing [] []]]\n")], filterItem),
    -- G02039 is left out: the shape of a kenten of Emet is a closed type (root ADR 0583), so a filter cannot make an unknown one
    ("G02047", [("a.gm", "本文。\n")], [("f.emet", "import golem_host\n@filter\npub f :: Blocks -> Blocks\nf bs = bs ++ block::styled (Symbol.fromString \"nostyle\") (inline::text \"x\")\n")], filterItem),
    ("G02288", [("a.gm", "@style body colour=\"red\"\n本文\n")], [("f.emet", "@filter\npub f :: Blocks -> Blocks\nf bs = bs\n")], filterItem),
    -- the table style of a table of the source, which an Emet filter keeps; Emet makes no table style
    ("G02318", [("a.gm", "@style small\n| 項 |\n|---|\n| 幅 |\n")], [("f.emet", "@filter\npub f :: Blocks -> Blocks\nf bs = bs\n")], filterItem),
    ("G03141", [("a.gm", "本文。\n")], [("f.emet", "@filter\npub k :: Blocks -> Blocks\nk bs = bs\n")], filterItem),
    ("G03002", [("a.gm", "本文。\n")], [], filterItem),
    ("G03003", [("a.gm", "本文。\n")], [], "[[filters]]\nfunction = \"../f.emet\"\nfilter = \"f\"\nfiles = [\"a.gm\"]\n"),
    ("G03102", [("a.gm", "本文。\n")], [("w.tsv", "w\n")], "[functions.requires]\nfile = [\"w.tsv\", \"none.tsv\"]\n"),
    ("G03004", [("a.gm", "本文。\n")], [("w.tsv", "w\n")], "[functions.requires]\nfile = [\"w.tsv\", \"W.tsv\"]\n"),
    ("G03026", [("a.gm", "本文。\n")], [], "bibliography = [\"none.json\"]\n"),
    ("G03108", [("a.gm", "本文。\n")], [("refs.json", "[{\"id\":\"a\",\"title\":\"\\u0001\"}]")], "bibliography = [\"refs.json\"]\n")
  ]
    <> onlyWithPlugins [("G06104", [("a.gm", "本文。\n")], [], "[plugins.p]\npath = \"none.wasm\"\n")]

sourcePositionTests :: TestTree
sourcePositionTests =
  testGroup
    "the positions of the diagnostics of filters, Emet and the manifest (root ADR 0609)"
    $ onlyWithPlugins [missingPluginTest]
      <> [
           -- one test for each project, so that each build has the time limit of one test (ADR 0091)
           testGroup
             "root ADR 0609 I1: none of the diagnostics of the list is at the top of a file"
             [ testCase (T.unpack code) $ withBook chapters files extra $ \tmp -> do
                 all' <- buildDiagnostics tmp
                 let ds = codeOf code all'
                 assertBool (T.unpack code <> " comes out: " <> show [(diagCode d, diagSpan d, diagMessage d) | d <- all']) (not (null ds))
                 forM_ ds $ \d -> assertBool (T.unpack code <> " at the top: " <> show d) (not (isTop (diagSpan d)))
             | (code, chapters, files, extra) <- i1Cases
             ],
           testCase "root ADR 0609 I7, I8, I12: a paragraph a filter adds after the source takes the range of the last text before it" $
             withFilter "本文。\n" ("import golem_host\n@filter\npub f :: Blocks -> Blocks\nf bs = bs ++ " <> unknownStyle <> "\n") $ \tmp -> do
               ds <- codeOf "G02018" <$> buildDiagnostics tmp
               case ds of
                 [d] -> do
                   diagSpan d @?= inChapter "本文。\n" "本文。"
                   map snd (diagRelated d) @?= [madeHereMessage]
                   assertBool (show d) (all (inEmet . fst) (diagRelated d))
                 _ -> assertFailure (show ds),
           testCase "root ADR 0609 I12: the same unknown name at two places is two diagnostics, each at its place" $
             withFilter "一\n\n二\n" ("import golem_host\n@filter\npub f :: Blocks -> Blocks\nf bs = case bs of {\n  [a, b] -> [a] ++ " <> unknownStyle <> " ++ [b] ++ " <> unknownStyle <> "\n  _ -> bs\n}\n") $ \tmp -> do
               ds <- codeOf "G02018" <$> buildDiagnostics tmp
               map diagSpan ds @?= [inChapter "一\n\n二\n" "一", inChapter "一\n\n二\n" "二"],
           testCase "root ADR 0609 I7, I8, I11: a bad paragraph a filter puts first takes the range of the paragraph after it" $
             withFilter "本文。\n" ("import golem_host\n@filter\npub f :: Blocks -> Blocks\nf bs = " <> badParagraph <> " ++ bs\n") $ \tmp -> do
               ds <- codeOf "E06104" <$> buildDiagnostics tmp
               case ds of
                 [d] -> do
                   assertEqual "at the paragraph after it" chapterFile (spanFile (diagSpan d))
                   assertBool (show d) (spanStart (diagSpan d) == 0 && spanEnd (diagSpan d) > 0)
                   map snd (diagRelated d) @?= [madeHereMessage]
                   assertBool (show d) (all (inEmet . fst) (diagRelated d))
                 _ -> assertFailure (show ds),
           testCase "root ADR 0609 I7, I8: a bad node of a filter that keeps no node of the source is at the construction position" $
             withFilter "本文。\n" ("import golem_host\n@filter\npub f :: Blocks -> Blocks\nf bs = " <> badParagraph <> "\n") $ \tmp -> do
               ds <- codeOf "E06104" <$> buildDiagnostics tmp
               case ds of
                 [d] -> do
                   assertBool (show d) (inEmet (diagSpan d))
                   diagRelated d @?= []
                 _ -> assertFailure (show ds),
           testCase "root ADR 0609 I11: two bad nodes are two E06104, each at its node" $
             withFilter "一\n\n二\n" ("import golem_host\n@filter\npub f :: Blocks -> Blocks\nf bs = case bs of {\n  [a, b] -> [a] ++ " <> badParagraph <> " ++ [b] ++ " <> badParagraph <> "\n  _ -> bs\n}\n") $ \tmp -> do
               ds <- codeOf "E06104" <$> buildDiagnostics tmp
               map diagSpan ds @?= [inChapter "一\n\n二\n" "一", inChapter "一\n\n二\n" "二"],
           testCase "root ADR 0609 I7, I20: a paragraph the first filter adds has no range in the second, and is read back by rule 1 again"
             $ withBook
               [("a.gm", "本文。\n")]
               [ ( "f.emet",
                   T.unlines
                     [ "",
                       "",
                       "import golem_host",
                       "@filter\npub f :: Blocks -> Blocks",
                       "f bs = bs ++ block::paragraph (inline::text \"足\")",
                       "@filter\npub g :: Blocks -> Blocks",
                       "g bs = case bs of {",
                       "  [a, b] -> [a, b, block::at (block::spanOf b) (Paragraph Nothing (inline::text \"後\"))]",
                       "  _ -> bs",
                       "}"
                     ]
                 )
               ]
               (filterItem <> "\n[[filters]]\nfunction = \"f.emet\"\nfilter = \"g\"\nfiles = [\"a.gm\"]\n")
             $ \tmp -> do
               e <- evaluated tmp
               let text = inChapter "本文。\n" "本文。"
               case blocksOf e of
                 [_, added, later] -> do
                   -- both made: the range of the last text of the source, borrowed
                   (blockSpan added, blockSpan later) @?= (text, text)
                   [isBorrowed (spanMade (blockSpan b)) | b <- [added, later]] @?= [True, True]
                 bs -> assertFailure (show bs),
           testCase "root ADR 0609 I9: E04100, E04101 and E04102 are in the .emet, and their related place is where the call comes from" $
             forM_ [c | c@(code, _, _, _) <- i1Cases, code `elem` ["E04100", "E04101", "E04102"]] $ \(code, chapters, files, extra) ->
               withBook chapters files extra $ \tmp -> do
                 ds <- codeOf code <$> buildDiagnostics tmp
                 at <- inManifest tmp "\"f\"\nfiles"
                 [(inEmet (diagSpan d), diagRelated d) | d <- ds] @?= [(True, [(at, "呼び出しの元")])],
           testCase "root ADR 0609 I10: E06101 of a value .gm cannot have is at the call, and its related place is the declaration"
             $ forM_
               [ ("pub f :: Nat -> Maybe Nat\nf n = Just n\n", "関数が .gm の値に写せない値を返しました: f"),
                 ("pub data Size = Size (Maybe Nat)\npub f :: Nat -> Size\nf n = Size (Just n)\n", "変換できないデータ型です: Size (package)")
               ]
             $ \(source, message) ->
               withBook [("a.gm", "@import f.emet * as r\n\n[= r.f(1)]\n")] [("f.emet", source)] "" $ \tmp -> do
                 ds <- codeOf "E06101" <$> buildDiagnostics tmp
                 map diagMessage ds @?= [message]
                 map diagSpan ds @?= [inChapter "@import f.emet * as r\n\n[= r.f(1)]\n" "r.f(1)"]
                 [(inEmet at, what) | d <- ds, (at, what) <- diagRelated d] @?= [(True, "関数の宣言")],
           testCase "root ADR 0609 I13, root ADR 0547 I2: a filter the .emet has not is G03141 at the value filter" $
             withFilter "本文。\n" "@filter\npub k :: Blocks -> Blocks\nk bs = bs\n" $ \tmp -> do
               ds <- codeOf "G03141" <$> buildDiagnostics tmp
               at <- inManifest tmp "\"f\"\nfiles"
               map diagSpan ds @?= [at],
           testCase "root ADR 0609 I13: a missing .emet of [[filters]] is G03002 at the value function" $
             withBook [("a.gm", "本文。\n")] [] filterItem $ \tmp -> do
               ds <- codeOf "G03002" <$> buildDiagnostics tmp
               at <- inManifest tmp "\"f.emet\""
               map diagSpan ds @?= [at],
           testCase "root ADR 0609 I13: the second element of [functions.requires] that is missing is G03102 at that element" $
             withBook [("a.gm", "本文。\n")] [("w.tsv", "w\n")] "[functions.requires]\nfile = [\"w.tsv\", \"none.tsv\"]\n" $ \tmp -> do
               ds <- codeOf "G03102" <$> buildDiagnostics tmp
               at <- inManifest tmp "\"none.tsv\""
               map diagSpan ds @?= [at],
           testCase "root ADR 0609 I13: a missing file of the bibliography is G03026 at its element" $
             withBook [("a.gm", "本文。\n")] [] "bibliography = [\"none.json\"]\n" $ \tmp -> do
               ds <- codeOf "G03026" <$> buildDiagnostics tmp
               at <- inManifest tmp "\"none.json\""
               map diagSpan ds @?= [at],
           testCase "root ADR 0609 I13: a chapter that is missing is G03002 at its entry" $
             withBook [("a.gm", "本文。\n")] [] "" $ \tmp -> do
               m <- TIO.readFile (tmp </> "manifest.toml")
               TIO.writeFile (tmp </> "manifest.toml") (T.replace "chapters = [\"a.gm\"]" "chapters = [\"a.gm\", \"b.gm\"]" m)
               ds <- codeOf "G03002" <$> buildDiagnostics tmp
               at <- inManifest tmp "\"b.gm\""
               map diagSpan ds @?= [at],
           testCase "root ADR 0700 I2: the headings and the rows of the formulas of a chapter keep places of their own when a filter makes them anew" $ do
             let chapter = "# 甲\n\n文\n@math\n```math\na = b\n```\n続き\n\n## 甲\n\n@math\n```math\n\\begin{align}\na &= b \\\\\nc &= d\n\\end{align}\n```\n\n@math\n```math\na = b\n```\n\n@math\n```math\na = b\n```\n\n## 甲\n"
                 rewriting =
                   "import golem_host\n@filter\npub f :: Blocks -> Blocks\nf bs = List.map g bs\ng :: Block -> Block\ng b = case b of {\n  Heading l a xs -> Heading l a (xs ++ inline::text \"乙\")\n  Paragraph s xs -> Paragraph s (xs ++ inline::text \"乙\")\n  _ -> b\n}\n"
                 headings bs = [blockSpan b | b@(Block _ _ _ (Heading {})) <- bs]
                 rows bs = concat (getConst (traverseFormulas (\m -> Const [map mathRowSpan (mathBlockRows m)]) (Document chapterFile bs)))
             asWritten <- withBook [("a.gm", chapter)] [] "" (fmap blocksOf . evaluated)
             made <- withFilter chapter rewriting (fmap blocksOf . evaluated)
             length (rows asWritten) @?= 5
             rows made @?= rows asWritten
             length (nub (headings made)) @?= 3,
           testCase "root ADR 0609 I17: the same project twice gives the same diagnostics, at the same primary and related positions" $
             withFilter "一\n\n二\n" ("import golem_host\n@filter\npub f :: Blocks -> Blocks\nf bs = " <> badParagraph <> " ++ bs ++ " <> unknownStyle <> "\n") $ \tmp -> do
               a <- buildDiagnostics tmp
               b <- buildDiagnostics tmp
               let sites ds = [(diagCode d, diagSpan d, diagRelated d) | d <- ds]
               assertBool "some diagnostics" (not (null a))
               sites a @?= sites b
         ]

-- | Without the plugins, the project is G06106 instead.
missingPluginTest :: TestTree
missingPluginTest =
  testCase "root ADR 0609 I13: a missing file of a plugin of the project is G06104 at its path" $
    withBook [("a.gm", "本文。\n")] [] "[plugins.p]\npath = \"none.wasm\"\n" $ \tmp -> do
      ds <- codeOf "G06104" <$> buildDiagnostics tmp
      at <- inManifest tmp "\"none.wasm\""
      map diagSpan ds @?= [at]
