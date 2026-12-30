{- | The generated files of the user reference (reference/generated/,
root ADR 0832): .gm files of variables that the reference imports, so that
the forms of the commands it shows are those of the implementation.

The tests make each file from the data of the implementation and compare it
with the committed one, as the other goldens: after a change of the data,
@--accept@ writes it again, and the reference builds only when its sources
use every variable (scripts/reference/build.sh).

commands.gm has the form of every built-in command, by its
'CommandSignature'.
-}
module ReferenceTablesSpec (referenceTablesTests) where

import Data.ByteString.Lazy qualified as BL
import Data.Char (isAsciiLower, isAsciiUpper, isDigit)
import Data.List (sort)
import Data.Maybe (mapMaybe)
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import Golem.Eval.Builtin
import Test.Tasty
import Test.Tasty.Golden (goldenVsStringDiff)
import Test.Tasty.HUnit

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
        ]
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
