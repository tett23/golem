{- | Completion in style.toml and preflight.toml, and TOML files that are
not read as sources (docs/adr ADR 0169). The candidates are written as
strings, not built from the schemas.
-}
module TomlSpec (tomlTests) where

import Data.ByteString qualified as BS
import Data.Maybe (isNothing)
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Data.Text.IO qualified as TIO
import Golem.Lsp.Features
import Golem.Lsp.Toml
import Golem.Lsp.Workspace
import Support (codesOf)
import System.FilePath ((</>))
import System.IO.Temp (withSystemTempDirectory)
import Test.Tasty hiding (after)
import Test.Tasty.HUnit
import Toml qualified

root :: FilePath
root = "test/fixtures/proj"

-- | A text with the cursor at ▮: the text without it, and the byte offset of the cursor.
cursor :: Text -> (Text, Int)
cursor t =
  let (before, after) = T.breakOn "▮" t
   in (before <> T.drop 1 after, BS.length (TE.encodeUtf8 before))

labelsIn :: FilePath -> Text -> [Text]
labelsIn path t = let (src, off) = cursor t in map cmpLabel (tomlFileCompletions path src off)

contextOf :: Text -> Context
contextOf t = let (src, off) = cursor t in contextAt src off

-- | The candidates of a row are exactly these.
exactly :: FilePath -> Text -> [Text] -> TestTree
exactly path t = exactlyNamed (show t) path t

exactlyNamed :: String -> FilePath -> Text -> [Text] -> TestTree
exactlyNamed name path t want = testCase name (labelsIn path t @?= want)

-- | The candidates of a row include some and exclude others.
including :: FilePath -> Text -> [Text] -> [Text] -> TestTree
including path t = includingNamed (show t) path t

includingNamed :: String -> FilePath -> Text -> [Text] -> [Text] -> TestTree
includingNamed name path t yes no = testCase name $ do
  let got = labelsIn path t
  mapM_ (\x -> assertBool ("missing " <> T.unpack x <> " in " <> show got) (x `elem` got)) yes
  mapM_ (\x -> assertBool ("unexpected " <> T.unpack x <> " in " <> show got) (x `notElem` got)) no

-- | The codes of the diagnostics of a file.
tomlTests :: TestTree
tomlTests =
  testGroup
    "style.toml and preflight.toml (docs/adr ADR 0169)"
    [ testGroup
        "the context of the cursor"
        [ testCase "a header" $ contextOf "[paragraph-styles.bo▮" @?= AtHeader ["paragraph-styles"] "bo",
          testCase "a key under a header, with the keys written" $ contextOf "[page]\nsize = \"B6\"\nbi▮" @?= AtKey ["page"] ["size"] "bi",
          testCase "a key of an inline table" $ contextOf "[page]\ngrid = { font-size = \"10pt\", ch▮" @?= AtKey ["page", "grid"] ["font-size"] "ch",
          testCase "a value outside a string" $ contextOf "[page]\nbinding = ri▮" @?= AtValue ["page", "binding"] False Bare "ri",
          testCase "a value in a basic string" $ contextOf "[page]\nbinding = \"ri▮" @?= AtValue ["page", "binding"] False Basic "ri",
          testCase "a value in a literal string" $ contextOf "[page]\nbinding = 'ri▮" @?= AtValue ["page", "binding"] False Literal "ri",
          testCase "an element of an array" $ contextOf "[font-formats]\nallowed = [\"cff\", ▮" @?= AtValue ["font-formats", "allowed"] True Bare "",
          testCase "a dotted key" $ contextOf "[page]\ngrid.lines = 3\ngrid.▮" @?= AtKey ["page", "grid"] [] "",
          testCase "after a value" $ contextOf "[page]\nbinding = \"right\" ▮" @?= Nowhere,
          testCase "in a comment" $ contextOf "[page]\n# binding = ▮" @?= Nowhere,
          testCase "in a multi-line string" $ contextOf "[page]\nbinding = '''\n▮" @?= Nowhere,
          testCase "a string with an escaped quote is closed where it ends" $ contextOf "[page]\nsize = \"a\\\"b\"\nbinding = ▮" @?= AtValue ["page", "binding"] False Bare "",
          testCase "a quoted key of a header is one step" $ contextOf "[fonts.\"a.b\"]\n▮" @?= AtKey ["fonts", "a.b"] [] "",
          testCase "the defined paths" $
            definedPaths "[page]\nsize = \"B6\"\ngrid = { lines = 3 }\n[fonts.heading]\nja = \"a.otf\"\n"
              @?= [["page"], ["page", "size"], ["page", "grid"], ["page", "grid", "lines"], ["fonts"], ["fonts", "heading"], ["fonts", "heading", "ja"]]
        ],
      testGroup
        "style.toml"
        [ including "style.toml" "[▮" ["page", "fonts", "character-styles", "paragraph-styles", "color"] ["emphasis", "verse"],
          -- the table of the endnotes, its keys those of [notes] without placement and the tables of placement (root ADR 0412)
          including "style.toml" "[▮" ["notes", "endnotes"] [],
          exactlyNamed "root ADR 0412: complete the keys of [endnotes]" "style.toml" "[endnotes]\n▮" ["numbering", "mark-format", "mark-style", "body-mark-style", "body-style", "heading-style", "mark-shape"],
          exactlyNamed "root ADR 0526: complete default and the table styles at [tables] table-style" "style.toml" "[table-styles.grid]\n[tables]\ntable-style = ▮" ["\"default\"", "\"grid\""],
          exactlyNamed "root ADR 0675: composition completes none and the declared kinsoku sets" "style.toml" "[kinsoku-sets.a-1]\nstart-add = [\"★\"]\n[kinsoku-sets.note]\n[composition]\nkinsoku-set = ▮" ["\"none\"", "\"a-1\"", "\"note\""],
          exactlyNamed "root ADR 0675: quoted paragraph selections complete valid kinsoku set names" "style.toml" "[kinsoku-sets.a-1]\n[kinsoku-sets.Bad]\n[kinsoku-sets.none]\n[paragraph-styles.body]\nkinsoku-set = \"▮\"" ["none", "a-1"],
          exactlyNamed "root ADR 0526: complete the rules of a table style" "style.toml" "[table-styles.grid]\n▮" ["frame-before", "frame-after", "frame-start", "frame-end", "header", "rows", "columns"],
          exactlyNamed "root ADR 0412 I5: complete the values of [endnotes] numbering without page" "style.toml" "[endnotes]\nnumbering = ▮" ["\"chapter\"", "\"file\"", "\"book\""],
          exactly "style.toml" "[paragraph-styles.quote]\n[paragraph-styles.▮" ["body", "caption", "code", "display-math", "sidenote", "table", "toc-1", "toc-2", "toc-3", "toc-4", "toc-5", "toc-6", "verse", "quote"],
          including "style.toml" "[page]\nbinding = \"right\"\n▮" ["size", "writing-mode", "grid", "bleed"] ["binding"],
          exactly "style.toml" "[page]\nbinding = ▮" ["\"right\"", "\"left\""],
          testGroup
            "root ADR 0400 A4"
            [ exactlyNamed "root ADR 0400 A4: complete the layout modes" "style.toml" "[page]\nlayout = ▮" ["\"single\"", "\"facing\""],
              includingNamed "root ADR 0400 A4: complete physical reference edges" "style.toml" "[page.grid.position]\n▮" ["top", "left", "right", "gutter"] [],
              exactlyNamed "root ADR 0400 A4: complete sidenote sides" "style.toml" "[sidenotes]\nside = ▮" ["\"outside\"", "\"left\"", "\"right\""],
              includingNamed "root ADR 0400 A4: complete physical and central master positions" "style.toml" "[masters.default.folio]\nposition = ▮" ["\"top-left\"", "\"top-right\"", "\"bottom-left\"", "\"bottom-right\"", "\"top-center\"", "\"bottom-center\""] []
            ],
          exactly "style.toml" "[page]\nbinding = \"▮" ["right", "left"],
          exactlyNamed "root ADR 0788: complete the values of opening-indent" "style.toml" "[paragraph-styles.body]\nopening-indent = ▮" ["\"normal\"", "\"half\"", "\"tight\""],
          -- the parent of a master page and its master frame (root ADR 0530)
          exactlyNamed "root ADR 0530: based-on of a master page completes the other master pages" "style.toml" "[masters.a]\n[masters.b]\nbased-on = ▮" ["\"a\""],
          exactlyNamed "root ADR 0530: body-frame of a master page completes the frames" "style.toml" "[frames.x]\n[frames.y]\n[masters.a]\nbody-frame = \"▮" ["x", "y"],
          exactly "style.toml" "[character-styles.em]\nsynthetic-bold = ▮" ["true", "false"],
          exactly "style.toml" "[paragraph-styles.quote]\nbased-on = ▮" ["\"body\"", "\"caption\"", "\"display-math\"", "\"sidenote\"", "\"table\"", "\"toc-1\"", "\"toc-2\"", "\"toc-3\"", "\"toc-4\"", "\"toc-5\"", "\"toc-6\"", "\"verse\""],
          exactly "style.toml" "[fonts.heading]\nja = \"a.otf\"\n[character-styles.em]\nfont = ▮" ["\"heading\""],
          exactly "style.toml" "[color.swatches]\naccent = { cmyk = [0, 80, 100, 0] }\n[character-styles.em]\ncolor = ▮" ["\"accent\""],
          exactly "style.toml" "[character-styles.em]\n[paragraph-styles.body]\nregex-styles = [\n  { pattern = 'x', style = ▮" ["\"bold\"", "\"code\"", "\"italic\"", "\"no-break\"", "\"note-mark\"", "\"strong\"", "\"subscript\"", "\"superscript\"", "\"theorem-name\"", "\"toc-page-number\"", "\"url\"", "\"em\""],
          exactly "style.toml" "[page]\n# binding = ▮" [],
          exactly "style.toml" "[page]\nbinding = \"\"\"\n▮" [],
          exactly "style.toml" "[page]\nsize = \n[page.grid]\n▮" ["font-size", "character-advance", "characters", "lines", "line-pitch", "alignment", "columns", "column-gap", "position"],
          exactly "style.toml" "# 日本語のコメント😀\n[page]\nbinding = ▮" ["\"right\"", "\"left\""],
          exactly "style.toml" "[page]\nsize = { width = \"100mm\", ▮" ["panels", "height"],
          exactly "style.toml" "[headings.1]\nrunning-head = ▮" [],
          including "style.toml" "[headings.1]\n▮" ["font", "page-break", "rule-before"] ["running-head"],
          exactly "style.toml" "[paragraph-styles.body]\nrule-before = ▮" ["false"],
          testCase "root ADR 0397 A2: completion offers grid and free alignment" $
            labelsIn "style.toml" "[page.grid]\nalignment = ▮" @?= ["\"grid\"", "\"free\""],
          testCase "root ADR 0397 A2: completion offers paragraph pitch and spacing" $ do
            let keys = labelsIn "style.toml" "[paragraph-styles.quote]\n▮"
            mapM_ (\key -> assertBool (T.unpack key) (key `elem` keys)) ["line-pitch", "space-between", "space-before", "space-after"],
          testCase "root ADR 0397 A2: pitch completion includes auto and named lengths" $
            labelsIn "style.toml" "[values.length]\npitch = \"2zw\"\n[paragraph-styles.body]\nline-pitch = ▮" @?= ["\"auto\"", "\"pitch\""],
          testCase "root ADR 0397 A2: spacing completion includes named lengths and counts" $
            labelsIn "style.toml" "[values.length]\ngap = \"1zw\"\n[values.count]\nrows = 2\n[paragraph-styles.body]\nspace-between = ▮" @?= ["\"gap\"", "\"rows\""],
          -- docs/adr/0189
          exactly "style.toml" "[paragraph-styles.quote]\nalign = ▮" ["\"left\"", "\"center\"", "\"right\"", "\"left-justified\"", "\"center-justified\"", "\"right-justified\"", "\"fully-justified\"", "\"towards-spine\"", "\"away-from-spine\"", "\"distributed\""],
          including "style.toml" "[paragraph-styles.quote]\n▮" ["align", "space-before", "space-after", "end-indent"] [],
          exactly "style.toml" "[character-styles.em]\nbackground = ▮" ["false"],
          exactly "style.toml" "[color.swatches.a]\ncmyk = [0, 0, 0, 0]\n[character-styles.em]\nbackground = ▮" ["\"a\"", "false"],
          exactly "style.toml" "[aki-sets.mine]\nrules = [{ before = [▮" ["\"opening\"", "\"closing\"", "\"hyphen\"", "\"dividing\"", "\"middle-dot\"", "\"full-stop\"", "\"comma\"", "\"inseparable\"", "\"iteration\"", "\"prolonged-sound\"", "\"small-kana\"", "\"ideographic-space\"", "\"kana\"", "\"ideograph\"", "\"western\"", "\"japanese\"", "\"line-start\"", "\"paragraph-start\""],
          exactly "style.toml" "[aki-sets.mine]\nbased-on = ▮" ["\"gyomatsu-yakumono-hankaku\"", "\"gyomatsu-yakumono-zenkaku\""],
          exactly "style.toml" "[page]\nbleed = ▮" [],
          exactly "style.toml" "[values.length]\nindent = \"1zw\"\n[values.count]\nrows = 2\n[paragraph-styles.quote]\nindent = ▮" ["\"indent\""],
          exactly "style.toml" "[values.length]\nindent = \"1zw\"\n[values.count]\nrows = 2\n[paragraph-styles.quote]\nkeep-with-next = ▮" ["\"rows\""],
          testCase "the kinds of the candidates" $ do
            let kinds t = let (src, off) = cursor t in map cmpKind (tomlFileCompletions "style.toml" src off)
            take 1 (kinds "[▮") @?= [CkTable]
            take 1 (kinds "[page]\n▮") @?= [CkSettingKey]
            kinds "[page]\nbinding = ▮" @?= [CkSettingValue, CkSettingValue]
            kinds "[color.swatches.a]\ncmyk = [0, 0, 0, 0]\n[character-styles.em]\ncolor = ▮" @?= [CkSwatch]
            take 1 (kinds "[character-styles.em]\nbased-on = ▮") @?= [CkCharStyle]
            take 1 (kinds "[paragraph-styles.em]\nbased-on = ▮") @?= [CkParaStyle]
        ],
      testGroup
        "root ADR 0347 I1: manifest.toml finite value positions"
        [ exactly "manifest.toml" "chapters = [{ paragraph-separator = '▮" ["blank-line", "line"],
          including "manifest.toml" "chapters = [{ page-numbering = { style = '▮" ["arabic"] ["line"],
          exactly "manifest.toml" "[metadata]\ncreators = [{ role = '▮" roles,
          exactly "manifest.toml" "[[metadata.contributors]]\nrole = '▮" roles,
          exactly "manifest.toml" "[targets.text]\nvariants = ['▮" ["vertical", "horizontal"],
          exactly "manifest.toml" "[targets.text]\nvariants = ▮" [],
          including "manifest.toml" "[diagnostics]\nsilence-notices = ['▮" ["G02062"] ["G03024"],
          exactly "manifest.toml" "[diagnostics]\nsilence-info = ['▮" ["G01031", "G02254", "G05100", "G07047", "E05108"],
          exactly "manifest.toml" "[vars]\nflag = ▮" []
        ],
      testGroup
        "root ADR 0347 I1: finite values remain valid TOML after completion"
        [ testCase (T.unpack source) $ do
            let labels = labelsIn path source
            labels @?= expected
            mapM_
              ( \label -> case Toml.parse (T.replace "▮" label source) of
                  Left err -> assertFailure ("invalid completed TOML: " <> show err)
                  Right _ -> pure ()
              )
              labels
        | (path, source, expected) <-
            [ ("style.toml", "[page]\nbinding = ▮", ["\"right\"", "\"left\""]),
              ("style.toml", "[page]\nbinding = \"▮\"", ["right", "left"]),
              ("style.toml", "[character-styles.em]\nsynthetic-bold = ▮", ["true", "false"]),
              ("style.toml", "[character-styles.em]\nsynthetic-bold = \"▮\"", []),
              ("style.toml", "[paragraph-styles.body]\nrule-before = ▮", ["false"]),
              ("style.toml", "[paragraph-styles.body]\nrule-before = \"▮\"", []),
              ("preflight.toml", "[font-formats]\nallowed = [▮]", ["\"cff\"", "\"cff2\"", "\"truetype\""]),
              ("preflight.toml", "[font-formats]\nallowed = [\"▮\"]", ["cff", "cff2", "truetype"]),
              ("preflight.toml", "[type-size]\nmulti-ink-only = ▮", ["true", "false"]),
              ("preflight.toml", "[type-size]\nmulti-ink-only = \"▮\"", []),
              ("manifest.toml", "[source]\nparagraph-separator = ▮", ["\"blank-line\"", "\"line\""]),
              ("manifest.toml", "[source]\nparagraph-separator = \"▮\"", ["blank-line", "line"]),
              ("manifest.toml", "[targets.pdf]\npdfa = ▮", ["\"2a\""]),
              ("manifest.toml", "[targets.pdf]\npdfua = ▮", ["\"1\""]),
              ("manifest.toml", "[targets.text]\nvariants = [▮]", ["\"vertical\"", "\"horizontal\""]),
              ("manifest.toml", "[targets.text]\nvariants = [\"▮\"]", ["vertical", "horizontal"]),
              ("manifest.toml", "[metadata]\nlanguage = ▮", []),
              ("manifest.toml", "[vars]\nflag = ▮", [])
            ]
        ],
      testGroup
        "preflight.toml"
        [ exactly "preflight.toml" "based-on = ▮" ["\"basic\"", "\"print\"", "\"screen\"", "\"none\""],
          exactly "preflight.toml" "[type-size]\nseverity = ▮" ["\"error\"", "\"warning\"", "\"off\""],
          exactly "preflight.toml" "[font-formats]\nallowed = [▮" ["\"cff\"", "\"cff2\"", "\"truetype\""],
          exactly "preflight.toml" "[font-formats]\nallowed = ▮" [],
          including "preflight.toml" "[▮" ["glyph-missing", "bleed-size", "stroke-weight"] ["image-unplaceable", "based-on", "name"],
          exactly "preflight.toml" "[image-resolution]\ncolor = { ▮" ["error-below", "warning-below"]
        ],
      testGroup
        "the workspace"
        [ testCase "style.toml in the editor is not read as a source" $ do
            ws0 <- openWorkspace root
            ws <- updateFile ws0 "style.toml" "[page]\nsize = \"B6\"\n"
            assertBool "no source" (isNothing (sourceOf ws "style.toml"))
            -- read as a source, [page] was G02022, an unknown command
            codesOf ws "style.toml" @?= [],
          testCase "manifest.toml in the editor is not read as a source" $ do
            ws0 <- openWorkspace root
            text <- TIO.readFile (root </> "manifest.toml")
            ws <- updateFile ws0 "manifest.toml" text
            assertBool "no source" (isNothing (sourceOf ws "manifest.toml"))
            codesOf ws "manifest.toml" @?= [],
          testCase "completion in the edited style.toml of the root" $ do
            ws0 <- openWorkspace root
            ws <- updateFile ws0 "style.toml" "[page]\nbinding = "
            map cmpLabel (completions ws "style.toml" (BS.length (TE.encodeUtf8 "[page]\nbinding = "))) @?= ["\"right\"", "\"left\""],
          testCase "root ADR 0675: kinsoku completions switch from disk to the unsaved buffer" $
            withSystemTempDirectory "golem-lsp-kinsoku" $ \tmp -> do
              let (disk, diskOff) = cursor "[kinsoku-sets.disk]\nstart-add = [\"★\"]\n[composition]\nkinsoku-set = \"▮none\"\n"
                  (live, liveOff) = cursor "[kinsoku-sets.buffer]\nstart-add = [\"☆\"]\n[composition]\nkinsoku-set = \"▮none\"\n"
                  labels ws off = map cmpLabel (completions ws "style.toml" off)
              TIO.writeFile (tmp </> "style.toml") disk
              ws0 <- openWorkspace tmp
              labels ws0 diskOff @?= ["none", "disk"]
              ws <- updateFile ws0 "style.toml" live
              labels ws liveOff @?= ["none", "buffer"],
          testCase "root ADR 0675: kinsoku rename rejects the reserved name and malformed names" $ do
            ws0 <- openWorkspace root
            let (style, off) = cursor "[kinsoku-sets.old]\nstart-add = [\"★\"]\n[composition]\nkinsoku-set = \"▮old\"\n"
            ws <- updateFile ws0 "style.toml" style
            let rename new = resolveProjectTarget ws "style.toml" off >>= (`runRename` new)
            rename "none" @?= Left (ProjectNameTaken "none")
            rename "Bad" @?= Left (InvalidProjectName "Bad")
            fmap (map snd) (rename "valid-2") @?= Right ["valid-2", "valid-2"],
          testCase "no completion in a style.toml below the root, nor in a manifest.toml header" $ do
            ws0 <- openWorkspace root
            ws1 <- updateFile ws0 "sub/style.toml" "["
            ws <- updateFile ws1 "manifest.toml" "["
            completions ws "sub/style.toml" 1 @?= []
            completions ws "manifest.toml" 1 @?= []
        ]
    ]

roles :: [Text]
roles = ["author", "translator", "editor", "illustrator", "book-designer", "cover-designer", "typesetter", "printer", "binder"]
