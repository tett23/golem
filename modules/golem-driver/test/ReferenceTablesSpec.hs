{-# LANGUAGE CPP #-}

{- | The generated files of the user reference (reference/generated/,
root ADR 0832): .gm files of variables that the reference imports, so that
the forms of the commands it shows are those of the implementation.

The tests make each file from the data of the implementation and compare it
with the committed one, as the other goldens: after a change of the data,
@--accept@ writes it again, and the reference builds only when its sources
use every variable (scripts/reference/build.sh).

commands.gm has the form of every built-in command, by its
'CommandSignature'. plugins.gm has the names that the plugins of extensions/
provide, by their descriptions, and the public declarations of its .emet
files, but those of extensions/recipes/, which are examples to copy and
change. functions.gm has the public declarations of the modules that Golem
gives to the .emet files of a book.
-}
module ReferenceTablesSpec (referenceTablesTests) where

import Data.ByteString.Lazy qualified as BL
import Data.Char (isAsciiLower, isAsciiUpper, isDigit)
import Data.List (sort)
import Data.Map.Strict qualified as Map
import Data.Maybe (mapMaybe)
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Golem.Emet.Embed
import Golem.Emet.Embed.Prelude (golemPreludeFiles)
import Golem.Eval.Builtin
import System.FilePath (dropExtension, takeFileName)
import Test.Tasty
import Test.Tasty.Golden (goldenVsStringDiff)
import Test.Tasty.HUnit
#ifdef GOLEM_PLUGINS
import Data.ByteString qualified as BS
import Golem.Doc.IR (ChannelDecl (..))
import Golem.Parser.Options (mathDelimiterText)
import Golem.Plugin
import System.Directory (listDirectory)
import System.FilePath (takeExtension, (</>))
#endif

-- | A variable of a generated file: its name and its value.
type Variable = (Text, Text)

-- | The generated files, from the directory of golem-driver, where the tests run.
generated :: FilePath
generated = "../../reference/generated/"

referenceTablesTests :: TestTree
referenceTablesTests =
  testGroup
    "the generated files of the reference (root ADR 0832)"
    [ testCase "root ADR 0832 I1: every built-in command has one variable" $ do
        sort (map fst commands)
          @?= sort
            ( ["inline_" <> variablePart (builtinName b) | b <- allBuiltins]
                <> ["block_" <> variablePart n | n <- builtinBlockCommands]
            )
        -- the boundary inputs of the ADR
        lookup "inline_shy" commands @?= Just "[shy]"
        lookup "inline_link" commands @?= Just "[link url: 本文?]"
        lookup "inline_cites" commands @?= Just "[cites: 本文 | …]"
        lookup "inline_note" commands @?= Just "[note name? label=: 本文?]"
        fmap (T.isPrefixOf "[cite key key… ") (lookup "inline_cite" commands) @?= Just True
        lookup "block_table_style" commands @?= Nothing
        lookup "block_set" commands @?= Just "@set 名前 = 式"
        lookup "block_import" commands @?= Just "@import パス * as 名前空間"
        -- a body, and the keywords in the order of the signature
        lookup "block_hide" commands @?= Just "@hide page= x= y= width= height=（本体）",
      testCase "root ADR 0832 I2, I3: variable names are distinct and valid" $ do
        let names = map fst commands
        Set.size (Set.fromList names) @?= length names
        filter (not . isVariableName) names @?= []
        filter (`notElem` names) ["inline_hide", "block_hide", "block_page_break"] @?= [],
      testGroup
        "root ADR 0832 I4: generated files match their sources"
        [ goldenVsStringDiff
            "commands.gm"
            (\ref new -> ["diff", "-u", ref, new])
            (generated <> "commands.gm")
            (pure (BL.fromStrict (TE.encodeUtf8 commandsFile))),
          testCase "a file without one of its lines is not the file" $ do
            let ls = T.lines commandsFile
                without i = T.unlines (take i ls <> drop (i + 1) ls)
            filter ((== commandsFile) . without) [0 .. length ls - 1] @?= []
        ],
      withResource readFunctions (const (pure ())) (testGroup "functions.gm" . functionTests),
      withResource readPlugins (const (pure ())) (testGroup "plugins.gm" . pluginTests)
    ]

commandsFile :: Text
commandsFile = variablesFile "Golem.Eval.Builtin" commands

{- | A generated file: a comment and one \@set for each variable. The names
and the roles of the data have no quotation mark nor backslash.
-}
variablesFile :: Text -> [Variable] -> Text
variablesFile source variables =
  T.unlines
    ( ("%% " <> source <> " から生成したファイルです。手で直さず、ReferenceTablesSpec を --accept で動かして書き直します。 %%")
        : ["@set " <> name <> " = \"" <> value <> "\"" | (name, value) <- variables]
    )

-- | The form of every built-in command, the inline ones first.
commands :: [Variable]
commands =
  [("inline_" <> variablePart n, inlineForm n (inlineSignature b)) | b <- allBuiltins, let n = builtinName b]
    <> mapMaybe block builtinBlockCommands
  where
    block n = ("block_" <> variablePart n,) <$> blockForm n

-- | The part of a variable for a name of the data: _ for each hyphen.
variablePart :: Text -> Text
variablePart = T.replace "-" "_"

inlineForm :: Text -> CommandSignature -> Text
inlineForm name sig = "[" <> T.unwords (name : arguments sig) <> slot <> "]"
  where
    slot = case signatureSlots sig of
      NoSlots -> ""
      OneSlot -> ": 本文"
      OptionalSlot -> ": 本文?"
      NamedNoteSlot -> ": 本文?"
      OneOrMoreSlots -> ": 本文 | …"

{- | Nothing for a command without a signature. The signatures of \@set and
\@import do not tell their form.
-}
blockForm :: Text -> Maybe Text
blockForm = \case
  "set" -> Just "@set 名前 = 式"
  "import" -> Just "@import パス * as 名前空間"
  name -> form name <$> blockSignature name
  where
    form name sig = T.unwords (("@" <> name) : arguments sig) <> (if signatureBody sig then "（本体）" else "")

-- | The positional arguments, then the keywords.
arguments :: CommandSignature -> [Text]
arguments sig =
  required
    <> map (<> "?") optional
    <> [role <> "…" | Just role <- [rest]]
    <> map (<> "=") (signatureKeywords sig)
  where
    Arguments required optional rest = signaturePositionals sig

-- | A name of the expression context: a letter or _, then letters, digits and _.
isVariableName :: Text -> Bool
isVariableName name = case T.uncons name of
  Just (c, rest) -> start c && T.all (\x -> start x || isDigit x) rest
  Nothing -> False
  where
    start c = isAsciiLower c || isAsciiUpper c || c == '_'

-- | The tests of functions.gm.
functionTests :: IO [Variable] -> [TestTree]
functionTests functions =
  [ testCase "root ADR 0832 I2, I3: the variable names of the functions are distinct and valid" $ do
      names <- map fst <$> functions
      Set.size (Set.fromList names) @?= length names
      filter (not . isVariableName) names @?= [],
    testCase "root ADR 0832 I4: every public declaration of the modules has one variable" $ do
      names <- map fst <$> functions
      sort names
        @?= sort
          [ prefix file <> name
            | (file, source) <- preludeModules,
              line <- T.lines source,
              Just declaration <- [T.stripPrefix "pub " line],
              let name = case T.words declaration of
                    keyword : n : _ | keyword `elem` ["data", "type"] -> n
                    n : _ -> n
                    [] -> ""
          ]
      -- the modules that a file imports as golem::<module>
      Set.fromList (map (T.takeWhile (/= '_')) names)
        @?= Set.fromList ["types", "inline", "block", "layout", "pdf", "file", "setting"],
    testCase "root ADR 0832 I4: the declarations of the modules are those of their sources" $ do
      variables <- functions
      let is name value = lookup name variables @?= Just value
      -- the boundary input of the ADR: a declaration of several lines
      fmap (T.isPrefixOf "data Inline = Text String | Ruby RubyAnnotation | Kenten ") (lookup "types_Inline" variables) @?= Just True
      "types_Inlines" `is` "type Inlines = List Inline"
      "block_styled" `is` "styled :: Symbol -> Inlines -> Blocks"
      -- the parentheses of an argument that is a function
      "block_walkBlocks" `is` "walkBlocks :: forall e. (Inline -> String -> <| e> (Maybe Inlines)) -> Blocks -> <| e> Blocks"
      -- names that differ in the case of a letter
      "layout_stroke" `is` "stroke :: Symbol -> Rat -> Stroke"
      "layout_Stroke" `is` "data Stroke = Stroke Symbol Rat",
    testCase "root ADR 0832 I4: a declaration of several lines is one line, and what is not public has no variable" $ do
      let source =
            T.unlines
              [ "-- a comment",
                "pub data Shape =",
                "  Dot",
                "  | Line Nat",
                "",
                "pub size ::",
                "  Shape ->",
                "  Nat",
                "size Dot = 0",
                "size (Line n) = n",
                "",
                "hidden :: Nat",
                "hidden = 1"
              ]
      variables <- emetVariables "two-shapes.emet" source
      variables @?= [("two_shapes_Shape", "data Shape = Dot | Line Nat"), ("two_shapes_size", "size :: Shape -> Nat")],
    goldenVsStringDiff
      "root ADR 0832 I4: functions.gm matches the modules"
      (\ref new -> ["diff", "-u", ref, new])
      (generated <> "functions.gm")
      (BL.fromStrict . TE.encodeUtf8 . variablesFile "Golem.Emet.Embed.Prelude" <$> functions)
  ]

-- | The public declarations of the modules of Golem, in the order of the modules.
readFunctions :: IO [Variable]
readFunctions = concat <$> traverse (uncurry emetVariables) preludeModules

-- | The modules that Golem gives to an .emet file, by the names of their files.
preludeModules :: [(FilePath, Text)]
preludeModules = [(takeFileName (T.unpack path), source) | (path, source) <- Map.toAscList golemPreludeFiles, ".emet" `T.isSuffixOf` path, not (T.null source)]

{- | The public declarations of an .emet file: the declarations that the
language server lists, as the file writes them. A declaration goes on over
the lines that start with a space.
-}
emetVariables :: FilePath -> Text -> IO [Variable]
emetVariables file source =
  ideDocumentSymbols (Map.singleton file source) file
    >>= either (assertFailure . ((file <> ": ") <>) . show) (pure . mapMaybe variable)
  where
    variable symbol = (prefix file <> variablePart (eidsName symbol),) <$> declaration (eipLine (eirStart (eidsSelectionRange symbol)))
    declaration line = case drop line (T.lines source) of
      first : rest -> T.unwords . T.words . T.unlines . (: takeWhile (" " `T.isPrefixOf`) rest) <$> T.stripPrefix "pub " first
      [] -> Nothing

-- | The start of the variables of a file: its name without the extension.
prefix :: FilePath -> Text
prefix file = variablePart (T.pack (dropExtension file)) <> "_"

-- | The tests of plugins.gm, none in a build that has no plugins.
pluginTests :: IO [Variable] -> [TestTree]
#ifdef GOLEM_PLUGINS
pluginTests plugins =
  [ testCase "root ADR 0832 I2, I3: the variable names of the plugins are distinct and valid" $ do
      variables <- plugins
      let names = map fst variables
          is name value = lookup name variables @?= Just value
      Set.size (Set.fromList names) @?= length names
      filter (not . isVariableName) names @?= []
      -- the boundary inputs of the ADR
      "bar_chart_data_any" `is` "*"
      "dollar_math_math" `is` "$ $$"
      -- a name of each kind
      "glossary_inline_term" `is` "term"
      "tsv_table_block_tsv_table" `is` "tsv-table"
      "auto_tcy_filter_auto_tcy" `is` "auto-tcy"
      "glossary_channel_glossary" `is` "glossary"
      "kansuji_context_writing_mode" `is` "writing-mode"
      "glossary_data_terms" `is` "terms"
      "dates_warekiString" `is` "warekiString :: (Nat -> String) -> Nat -> Nat -> Nat -> String"
      "dates_Era" `is` "data Era = Era String Nat Nat Nat",
    goldenVsStringDiff
      "root ADR 0832 I4: plugins.gm matches the plugins"
      (\ref new -> ["diff", "-u", ref, new])
      (generated <> "plugins.gm")
      (BL.fromStrict . TE.encodeUtf8 . variablesFile "extensions/ の .wasm と .emet" <$> plugins)
  ]
#else
pluginTests _ = []
#endif

{- | The names that the plugins of extensions/ provide and the public
declarations of its .emet files, in the order of the files; none in a build
that has no plugins.
-}
readPlugins :: IO [Variable]
#ifdef GOLEM_PLUGINS
readPlugins = fmap concat . traverse variablesOf . sort =<< listDirectory extensions
  where
    variablesOf file = case takeExtension file of
      ".wasm" -> wasmVariables file =<< BS.readFile (extensions </> file)
      ".emet" -> emetVariables file . TE.decodeUtf8 =<< BS.readFile (extensions </> file)
      _ -> pure []

-- | The directory of the plugins, from the directory of golem-driver.
extensions :: FilePath
extensions = "../../extensions"

-- | The names in the description of a plugin, as Golem reads it to call the plugin.
wasmVariables :: FilePath -> BS.ByteString -> IO [Variable]
wasmVariables file wasm = loadPlugin wasm >>= either (assertFailure . ((file <> ": ") <>) . T.unpack . describePluginError) (pure . names)
  where
    names plugin =
      concat
        [ named "inline" (pluginCommands plugin),
          named "block" (pluginBlocks plugin),
          named "filter" (pluginFilters plugin),
          named "channel" (map channelName (pluginChannels plugin)),
          named "context" (pluginContextNames plugin),
          named "data" (pluginDataNames plugin),
          [(prefix file <> "math", T.unwords (map mathDelimiterText delimiters)) | let delimiters = pluginMathDelimiters plugin, not (null delimiters)]
        ]
    named kind ns = [(prefix file <> kind <> "_" <> (if n == "*" then "any" else variablePart n), n) | n <- ns]
#else
readPlugins = pure []
#endif
