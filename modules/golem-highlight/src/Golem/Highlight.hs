{- | The colours of code (root ADR 0856): the tokens of a text in a language.
The grammars in grammar/ are turned into parsers by peg-hs; those in
grammar/data/, and those that a project adds, are run by its interpreter
(root ADR 0873).
-}
module Golem.Highlight
  ( Bundled (..),
    Language (..),
    Languages,
    builtIn,
    addGrammar,
    GrammarError (..),
    GrammarProblem (..),
    Token (..),
    TokenKind (..),
    languageOf,
    bundledNames,
    languageNames,
    Unread (..),
    tokenize,
    tokenKinds,
    kindName,
  )
where

import Control.DeepSeq (NFData (..))
import Control.Monad (void)
import Data.Bifunctor (first)
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Text (Text)
import Data.Text qualified as T
import Golem.Highlight.Data
import Golem.Highlight.Grammar.C qualified as C
import Golem.Highlight.Grammar.CSharp qualified as CSharp
import Golem.Highlight.Grammar.Cpp qualified as Cpp
import Golem.Highlight.Grammar.Css qualified as Css
import Golem.Highlight.Grammar.DataIni qualified as DataIni
import Golem.Highlight.Grammar.Diff qualified as Diff
import Golem.Highlight.Grammar.Go qualified as Go
import Golem.Highlight.Grammar.Haskell qualified as Haskell
import Golem.Highlight.Grammar.Html qualified as Html
import Golem.Highlight.Grammar.Java qualified as Java
import Golem.Highlight.Grammar.JavaScript qualified as JavaScript
import Golem.Highlight.Grammar.Json qualified as Json
import Golem.Highlight.Grammar.Kotlin qualified as Kotlin
import Golem.Highlight.Grammar.Lua qualified as Lua
import Golem.Highlight.Grammar.Markdown qualified as Markdown
import Golem.Highlight.Grammar.Php qualified as Php
import Golem.Highlight.Grammar.PowerShell qualified as PowerShell
import Golem.Highlight.Grammar.Python qualified as Python
import Golem.Highlight.Grammar.Ruby qualified as Ruby
import Golem.Highlight.Grammar.Rust qualified as Rust
import Golem.Highlight.Grammar.Shell qualified as Shell
import Golem.Highlight.Grammar.Sql qualified as Sql
import Golem.Highlight.Grammar.Tex qualified as Tex
import Golem.Highlight.Grammar.Toml qualified as Toml
import Golem.Highlight.Grammar.TypeScript qualified as TypeScript
import Golem.Highlight.Grammar.Xml qualified as Xml
import Golem.Highlight.Grammar.Yaml qualified as Yaml
import Golem.Highlight.Token
import Peg.Runtime (ParseError (..), Pos (..))

-- | The languages whose grammars golem has.
data Bundled
  = Haskell
  | Toml
  | Shell
  | Rust
  | TypeScript
  | Json
  | Lua
  | Tex
  | Markdown
  | Yaml
  | Diff
  | JavaScript
  | Html
  | Css
  | Sql
  | Python
  | Java
  | CSharp
  | Cpp
  | PowerShell
  | C
  | Php
  | Go
  | Kotlin
  | Xml
  | Ruby
  | Ini
  deriving stock (Eq, Ord, Show, Enum, Bounded)

-- | A language golem has a grammar for, or one a project added.
data Language
  = Bundled !Bundled
  | Added !Grammar
  deriving stock (Eq, Show)

-- | The languages of a book: those golem has, and those added, by their names in lower case.
newtype Languages = Languages (Map Text Grammar)
  deriving stock (Eq, Show)

instance NFData Languages where
  rnf (Languages added) = rnf (Map.map grammarSource added)

-- | The languages golem has.
builtIn :: Languages
builtIn = Languages Map.empty

{- | Adds the grammar of a text to the languages, for a name in any case of
letters. A name golem has keeps the grammar of golem.
-}
addGrammar :: Text -> Text -> Languages -> Either [GrammarError] Languages
addGrammar name source (Languages added) = (\grammar -> Languages (Map.insert (T.toLower name) grammar added)) <$> readGrammar source

-- | Text of one kind; Nothing is text without a kind.
data Token = Token !(Maybe TokenKind) !Text
  deriving stock (Eq, Show)

{- | The names of a language of golem, in lower case: the usual ones first, then every
name that skylighting 0.15 took for it, its file name extensions among them.
-}
bundledNames :: Bundled -> [Text]
bundledNames = \case
  Haskell -> ["haskell", "hs", "chs", "hs-boot"]
  Toml -> ["toml", "cf", "cnf", "conf", "rc"]
  Shell -> ["sh", "bash", "zsh", "ebuild", "eclass", "exheres-0", "exlib"]
  Rust -> ["rust", "rs"]
  TypeScript -> ["typescript", "ts", "tsx", "cts", "mts"]
  Json -> ["json", "jsonc", "cast", "geojson", "gltf", "jsonl", "ndjson", "theme"]
  Lua -> ["lua", "rockspec"]
  Tex -> ["tex", "latex", "bbx", "cbx", "cls", "dtx", "lbx", "ltx", "pgf", "sty", "tikz"]
  Markdown -> ["markdown", "md", "mmd"]
  Yaml -> ["yaml", "yml", "ksy"]
  Diff -> ["diff", "rej"]
  JavaScript -> ["javascript", "js", "jsx", "cjs", "javascript react (jsx)", "javascriptreact", "julius", "kwinscript", "mjs"]
  Html -> ["html", "aspx", "shtm", "shtml"]
  Css -> ["css"]
  Sql -> ["sql", "ddl", "sql (mysql)", "sql (postgresql)", "sqlmysql", "sqlpostgresql"]
  Python -> ["python", "py", "pyi", "pyw", "sage"]
  Java -> ["java"]
  CSharp -> ["csharp", "cs", "ashx", "c#"]
  Cpp -> ["cpp", "c++", "cxx", "c++m", "cc", "ccm", "cppm", "cu", "cuh", "cxxm", "h++", "hcc", "hh", "hpp", "hxx", "inl", "ino", "iso c++", "isocpp", "ixx", "moc", "mpp", "pde"]
  PowerShell -> ["powershell", "ps1", "psd1", "psm1"]
  C -> ["c", "h"]
  Php -> ["php", "php/php"]
  Go -> ["go"]
  Kotlin -> ["kotlin", "kt", "kts"]
  Xml -> ["xml", "svg", "brd", "dae", "daml", "docbook", "fb2", "kcfg", "page", "qrc", "rdf", "rss", "sch", "scxml", "ui", "wsdl", "xbel", "xsd", "xspf"]
  Ruby -> ["ruby", "rb", "gemspec", "rake", "rjs", "rxml"]
  Ini -> ["ini"]

-- | The language of a name, in any case of letters.
languageOf :: Languages -> Text -> Maybe Language
languageOf (Languages added) name = maybe (Added <$> Map.lookup key added) (Just . Bundled) (Map.lookup key byName)
  where
    key = T.toLower name

byName :: Map Text Bundled
byName = Map.fromList [(n, l) | l <- [minBound .. maxBound], n <- bundledNames l]

-- | Every name of a language, in lower case and in the order of characters.
languageNames :: Languages -> [Text]
languageNames (Languages added) = Map.keys (Map.union (void byName) (void added))

-- | How golem reads a language: a parser made of its grammar, or a grammar of data.
data Reader = Parser (Text -> Either ParseError Pieces) | Data (Either [GrammarError] Grammar)

-- | Read once, when its language is first used.
ini :: Either [GrammarError] Grammar
ini = readGrammar DataIni.sourceText

{- | The pieces of a code, or how far its grammar read it. No grammar of golem
fails (root ADR 0856 I2, root ADR 0873 I2).
-}
piecesOf :: Language -> Text -> Either Unread [Piece]
piecesOf language code = case language of
  Added grammar -> run grammar
  Bundled bundled -> case readerOf bundled of
    Parser parse -> first unread (pieces <$> parse code)
    Data grammar -> either (const (Left (Unread 1 1))) run grammar
  where
    run grammar = first unread (runGrammar grammar code)
    unread e = let p = parseErrorPos e in Unread (posLine p) (posColumn p)

readerOf :: Bundled -> Reader
readerOf = \case
  Haskell -> Parser Haskell.parse
  Toml -> Parser Toml.parse
  Shell -> Parser Shell.parse
  Rust -> Parser Rust.parse
  TypeScript -> Parser TypeScript.parse
  Json -> Parser Json.parse
  Lua -> Parser Lua.parse
  Tex -> Parser Tex.parse
  Markdown -> Parser Markdown.parse
  Yaml -> Parser Yaml.parse
  Diff -> Parser Diff.parse
  JavaScript -> Parser JavaScript.parse
  Html -> Parser Html.parse
  Css -> Parser Css.parse
  Sql -> Parser Sql.parse
  Python -> Parser Python.parse
  Java -> Parser Java.parse
  CSharp -> Parser CSharp.parse
  Cpp -> Parser Cpp.parse
  PowerShell -> Parser PowerShell.parse
  C -> Parser C.parse
  Php -> Parser Php.parse
  Go -> Parser Go.parse
  Kotlin -> Parser Kotlin.parse
  Xml -> Parser Xml.parse
  Ruby -> Parser Ruby.parse
  Ini -> Data ini

-- | The line and the column of a code, from 1, that its grammar did not get over.
data Unread = Unread
  { unreadLine :: !Int,
    unreadColumn :: !Int
  }
  deriving stock (Eq, Show)

{- | The tokens of each line of the code. The lines are those between the
line feeds of the code, and the texts of a line joined are the line (I1).
A comment or a string over several lines has its kind on each of them. Left
when the grammar does not read the code to its end.
-}
tokenize :: Languages -> Language -> Text -> Either Unread [[Token]]
tokenize languages language code = linesOf . concatMap resolve <$> piecesOf language code
  where
    {- the tokens of the languages inside in their place: the code of one is
    shorter than the code around it, so this ends; one that is not read to
    its end has no kinds -}
    resolve = \case
      Piece kind t -> [Token kind t]
      Embedded name t -> either (const [Token Nothing t]) (concatMap resolve) (maybe (Right [Piece Nothing t]) (`piecesOf` t) (languageOf languages name))

-- | The tokens cut at the line feeds, neighbours of the same kind joined.
linesOf :: [Token] -> [[Token]]
linesOf = finish . foldl' step ([], [])
  where
    finish (done, line) = reverse (close line : done)
    step acc (Token kind t) = case T.splitOn "\n" t of
      [] -> acc
      start : rest -> foldl' (\(done, line) l -> (close line : done, [(kind, [l])])) (add kind start acc) rest
    add kind t (done, line) = case line of
      (k, ts) : more | k == kind -> (done, (k, t : ts) : more)
      _ -> (done, (kind, [t]) : line)
    close line = [Token kind t | (kind, ts) <- reverse line, let t = T.concat (reverse ts), not (T.null t)]

-- | Every token kind, in the order of the rules of the CSS.
tokenKinds :: [TokenKind]
tokenKinds = [minBound .. maxBound]

-- | The name of a token kind in [code.colors] (golem-driver ADR 0023).
kindName :: TokenKind -> Text
kindName = \case
  Keyword -> "keyword"
  DataType -> "data-type"
  DecVal -> "dec-val"
  BaseN -> "base-n"
  Float' -> "float"
  Char' -> "char"
  String' -> "string"
  Comment -> "comment"
  Other -> "other"
  Alert -> "alert"
  Function -> "function"
  RegionMarker -> "region-marker"
  Error' -> "error"
  Constant -> "constant"
  SpecialChar -> "special-char"
  VerbatimString -> "verbatim-string"
  SpecialString -> "special-string"
  Import -> "import"
  Documentation -> "documentation"
  Annotation -> "annotation"
  CommentVar -> "comment-var"
  Variable -> "variable"
  ControlFlow -> "control-flow"
  Operator -> "operator"
  BuiltIn -> "built-in"
  Extension -> "extension"
  Preprocessor -> "preprocessor"
  Attribute -> "attribute"
  Information -> "information"
  Warning -> "warning"
