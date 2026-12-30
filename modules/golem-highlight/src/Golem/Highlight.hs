{- | The colours of code (root ADR 0856): the tokens of a text in a language,
from the grammars in grammar/, which peg-hs turns into parsers.
-}
module Golem.Highlight
  ( Language (..),
    Token (..),
    TokenKind (..),
    languageOf,
    languageNames,
    tokenize,
    tokenKinds,
    kindName,
  )
where

import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Text (Text)
import Data.Text qualified as T
import Golem.Highlight.Grammar.C qualified as C
import Golem.Highlight.Grammar.CSharp qualified as CSharp
import Golem.Highlight.Grammar.Cpp qualified as Cpp
import Golem.Highlight.Grammar.Css qualified as Css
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
import Peg.Runtime (ParseError)

-- | The languages whose grammars golem has.
data Language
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
  deriving stock (Eq, Ord, Show, Enum, Bounded)

-- | Text of one kind; Nothing is text without a kind.
data Token = Token !(Maybe TokenKind) !Text
  deriving stock (Eq, Show)

{- | The names of a language, in lower case: the usual ones first, then every
name that skylighting 0.15 took for it, its file name extensions among them.
-}
languageNames :: Language -> [Text]
languageNames = \case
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

-- | The language of a name, in any case of letters.
languageOf :: Text -> Maybe Language
languageOf name = Map.lookup (T.toLower name) byName

byName :: Map Text Language
byName = Map.fromList [(n, l) | l <- [minBound .. maxBound], n <- languageNames l]

grammarOf :: Language -> Text -> Either ParseError Pieces
grammarOf = \case
  Haskell -> Haskell.parse
  Toml -> Toml.parse
  Shell -> Shell.parse
  Rust -> Rust.parse
  TypeScript -> TypeScript.parse
  Json -> Json.parse
  Lua -> Lua.parse
  Tex -> Tex.parse
  Markdown -> Markdown.parse
  Yaml -> Yaml.parse
  Diff -> Diff.parse
  JavaScript -> JavaScript.parse
  Html -> Html.parse
  Css -> Css.parse
  Sql -> Sql.parse
  Python -> Python.parse
  Java -> Java.parse
  CSharp -> CSharp.parse
  Cpp -> Cpp.parse
  PowerShell -> PowerShell.parse
  C -> C.parse
  Php -> Php.parse
  Go -> Go.parse
  Kotlin -> Kotlin.parse
  Xml -> Xml.parse
  Ruby -> Ruby.parse

{- | The tokens of each line of the code. The lines are those between the
line feeds of the code, and the texts of a line joined are the line (I1).
A comment or a string over several lines has its kind on each of them.
-}
tokenize :: Language -> Text -> [[Token]]
tokenize language code = linesOf (tokensOf language code)

{- | The tokens of the code, those of the languages inside it in their place.
The code of a language inside is shorter than the code around it, so this
ends. No grammar fails (I2); if one did, the code would have no kinds.
-}
tokensOf :: Language -> Text -> [Token]
tokensOf language code = case grammarOf language code of
  Left _ -> [Token Nothing code]
  Right ps -> concatMap resolve (pieces ps)
  where
    resolve = \case
      Piece kind t -> [Token kind t]
      Embedded name t -> maybe [Token Nothing t] (`tokensOf` t) (languageOf name)

-- | The tokens cut at the line feeds, neighbours of the same kind joined.
linesOf :: [Token] -> [[Token]]
linesOf = finish . foldl' step ([], [])
  where
    finish (done, line) = reverse (close line : done)
    step acc (Token kind t) = case T.splitOn "\n" t of
      [] -> acc
      first : rest -> foldl' (\(done, line) l -> (close line : done, [(kind, [l])])) (add kind first acc) rest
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
