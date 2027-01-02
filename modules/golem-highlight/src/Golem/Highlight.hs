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
import Golem.Highlight.Grammar.DataAda qualified as DataAda
import Golem.Highlight.Grammar.DataCMake qualified as DataCMake
import Golem.Highlight.Grammar.DataClojure qualified as DataClojure
import Golem.Highlight.Grammar.DataCobol qualified as DataCobol
import Golem.Highlight.Grammar.DataCommonLisp qualified as DataCommonLisp
import Golem.Highlight.Grammar.DataDart qualified as DataDart
import Golem.Highlight.Grammar.DataDosBat qualified as DataDosBat
import Golem.Highlight.Grammar.DataElixir qualified as DataElixir
import Golem.Highlight.Grammar.DataErlang qualified as DataErlang
import Golem.Highlight.Grammar.DataFSharp qualified as DataFSharp
import Golem.Highlight.Grammar.DataFasm qualified as DataFasm
import Golem.Highlight.Grammar.DataFortranFixed qualified as DataFortranFixed
import Golem.Highlight.Grammar.DataFortranFree qualified as DataFortranFree
import Golem.Highlight.Grammar.DataGdScript qualified as DataGdScript
import Golem.Highlight.Grammar.DataGlsl qualified as DataGlsl
import Golem.Highlight.Grammar.DataGnuAssembler qualified as DataGnuAssembler
import Golem.Highlight.Grammar.DataGraphQl qualified as DataGraphQl
import Golem.Highlight.Grammar.DataGroovy qualified as DataGroovy
import Golem.Highlight.Grammar.DataIni qualified as DataIni
import Golem.Highlight.Grammar.DataJinja qualified as DataJinja
import Golem.Highlight.Grammar.DataJulia qualified as DataJulia
import Golem.Highlight.Grammar.DataMakefile qualified as DataMakefile
import Golem.Highlight.Grammar.DataMatlab qualified as DataMatlab
import Golem.Highlight.Grammar.DataMips qualified as DataMips
import Golem.Highlight.Grammar.DataMonoBasic qualified as DataMonoBasic
import Golem.Highlight.Grammar.DataNasm qualified as DataNasm
import Golem.Highlight.Grammar.DataNix qualified as DataNix
import Golem.Highlight.Grammar.DataObjectiveC qualified as DataObjectiveC
import Golem.Highlight.Grammar.DataOctave qualified as DataOctave
import Golem.Highlight.Grammar.DataPascal qualified as DataPascal
import Golem.Highlight.Grammar.DataProtobuf qualified as DataProtobuf
import Golem.Highlight.Grammar.DataR qualified as DataR
import Golem.Highlight.Grammar.DataScala qualified as DataScala
import Golem.Highlight.Grammar.DataScss qualified as DataScss
import Golem.Highlight.Grammar.DataSwift qualified as DataSwift
import Golem.Highlight.Grammar.DataXslt qualified as DataXslt
import Golem.Highlight.Grammar.DataZig qualified as DataZig
import Golem.Highlight.Grammar.Diff qualified as Diff
import Golem.Highlight.Grammar.DjangoTemplate qualified as DjangoTemplate
import Golem.Highlight.Grammar.Dockerfile qualified as Dockerfile
import Golem.Highlight.Grammar.Go qualified as Go
import Golem.Highlight.Grammar.Haskell qualified as Haskell
import Golem.Highlight.Grammar.Html qualified as Html
import Golem.Highlight.Grammar.Java qualified as Java
import Golem.Highlight.Grammar.JavaScript qualified as JavaScript
import Golem.Highlight.Grammar.Json qualified as Json
import Golem.Highlight.Grammar.Kotlin qualified as Kotlin
import Golem.Highlight.Grammar.Lua qualified as Lua
import Golem.Highlight.Grammar.Mandoc qualified as Mandoc
import Golem.Highlight.Grammar.Markdown qualified as Markdown
import Golem.Highlight.Grammar.OCaml qualified as OCaml
import Golem.Highlight.Grammar.Perl qualified as Perl
import Golem.Highlight.Grammar.Php qualified as Php
import Golem.Highlight.Grammar.PowerShell qualified as PowerShell
import Golem.Highlight.Grammar.Python qualified as Python
import Golem.Highlight.Grammar.Roff qualified as Roff
import Golem.Highlight.Grammar.Ruby qualified as Ruby
import Golem.Highlight.Grammar.Rust qualified as Rust
import Golem.Highlight.Grammar.Shell qualified as Shell
import Golem.Highlight.Grammar.Sql qualified as Sql
import Golem.Highlight.Grammar.Terraform qualified as Terraform
import Golem.Highlight.Grammar.Tex qualified as Tex
import Golem.Highlight.Grammar.Toml qualified as Toml
import Golem.Highlight.Grammar.TypeScript qualified as TypeScript
import Golem.Highlight.Grammar.Vue qualified as Vue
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
  | Ada
  | Clojure
  | CMake
  | Cobol
  | CommonLisp
  | Dart
  | DjangoTemplate
  | Dockerfile
  | DosBat
  | Elixir
  | Erlang
  | Fasm
  | FortranFixed
  | FortranFree
  | FSharp
  | GdScript
  | Glsl
  | GnuAssembler
  | GraphQl
  | Groovy
  | Jinja
  | Julia
  | Makefile
  | Mandoc
  | Matlab
  | Mips
  | MonoBasic
  | Nasm
  | Nix
  | ObjectiveC
  | OCaml
  | Octave
  | Pascal
  | Perl
  | Protobuf
  | R
  | Roff
  | Scala
  | Scss
  | Swift
  | Terraform
  | Vue
  | Xslt
  | Zig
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

{- | The names of a language of golem, in lower case: the usual ones first, then its
file name extensions. The languages before 'Ini' have every name that skylighting
0.15 took for them.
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
  Ada -> ["ada", "adb", "ads"]
  Clojure -> ["clojure", "clj", "cljc", "cljs", "edn"]
  CMake -> ["cmake"]
  Cobol -> ["cobol", "cbl", "cob"]
  CommonLisp -> ["commonlisp", "common-lisp", "lisp", "cl"]
  Dart -> ["dart"]
  DjangoTemplate -> ["djangotemplate", "django", "django html template"]
  Dockerfile -> ["dockerfile", "docker", "containerfile"]
  DosBat -> ["dosbat", "bat", "batch", "cmd"]
  Elixir -> ["elixir", "ex", "exs"]
  Erlang -> ["erlang", "erl", "hrl"]
  Fasm -> ["fasm"]
  FortranFixed -> ["fortran-fixed", "fortranfixed", "f77"]
  FortranFree -> ["fortran-free", "fortranfree", "fortran", "f90", "f95", "f03", "f08"]
  FSharp -> ["fsharp", "f#", "fs", "fsi", "fsx"]
  GdScript -> ["gd-script", "gdscript", "gd"]
  Glsl -> ["glsl", "frag", "vert"]
  GnuAssembler -> ["gnuassembler", "gas"]
  GraphQl -> ["graphql", "gql"]
  Groovy -> ["groovy", "gradle"]
  Jinja -> ["jinja", "jinja2", "j2"]
  Julia -> ["julia", "jl"]
  Makefile -> ["makefile", "make", "mk"]
  Mandoc -> ["mandoc", "mdoc"]
  Matlab -> ["matlab"]
  Mips -> ["mips"]
  MonoBasic -> ["monobasic", "vb", "vbnet"]
  Nasm -> ["nasm", "asm"]
  Nix -> ["nix"]
  ObjectiveC -> ["objectivec", "objective-c", "objc"]
  OCaml -> ["ocaml", "ml", "mli"]
  Octave -> ["octave"]
  Pascal -> ["pascal", "pas", "delphi"]
  Perl -> ["perl", "pl", "pm"]
  Protobuf -> ["protobuf", "proto"]
  R -> ["r"]
  Roff -> ["roff", "groff", "troff"]
  Scala -> ["scala", "sc"]
  Scss -> ["scss"]
  Swift -> ["swift"]
  Terraform -> ["terraform", "hcl", "tf", "tfvars"]
  Vue -> ["vue"]
  Xslt -> ["xslt", "xsl"]
  Zig -> ["zig", "zon"]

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

-- The grammars of data: each is read once, when its language is first used.

ada, clojure, cmake, cobol, commonLisp, dart, dosBat, elixir, erlang, fasm, fortranFixed, fortranFree, fsharp, gdScript, glsl, gnuAssembler, graphQl, groovy, ini, jinja, julia, makefile, matlab, mips, monoBasic, nasm, nix, objectiveC, octave, pascal, protobuf, r, scala, scss, swift, xslt, zig :: Either [GrammarError] Grammar
ada = readGrammar DataAda.sourceText
clojure = readGrammar DataClojure.sourceText
cmake = readGrammar DataCMake.sourceText
cobol = readGrammar DataCobol.sourceText
commonLisp = readGrammar DataCommonLisp.sourceText
dart = readGrammar DataDart.sourceText
dosBat = readGrammar DataDosBat.sourceText
elixir = readGrammar DataElixir.sourceText
erlang = readGrammar DataErlang.sourceText
fasm = readGrammar DataFasm.sourceText
fortranFixed = readGrammar DataFortranFixed.sourceText
fortranFree = readGrammar DataFortranFree.sourceText
fsharp = readGrammar DataFSharp.sourceText
gdScript = readGrammar DataGdScript.sourceText
glsl = readGrammar DataGlsl.sourceText
gnuAssembler = readGrammar DataGnuAssembler.sourceText
graphQl = readGrammar DataGraphQl.sourceText
groovy = readGrammar DataGroovy.sourceText
ini = readGrammar DataIni.sourceText
jinja = readGrammar DataJinja.sourceText
julia = readGrammar DataJulia.sourceText
makefile = readGrammar DataMakefile.sourceText
matlab = readGrammar DataMatlab.sourceText
mips = readGrammar DataMips.sourceText
monoBasic = readGrammar DataMonoBasic.sourceText
nasm = readGrammar DataNasm.sourceText
nix = readGrammar DataNix.sourceText
objectiveC = readGrammar DataObjectiveC.sourceText
octave = readGrammar DataOctave.sourceText
pascal = readGrammar DataPascal.sourceText
protobuf = readGrammar DataProtobuf.sourceText
r = readGrammar DataR.sourceText
scala = readGrammar DataScala.sourceText
scss = readGrammar DataScss.sourceText
swift = readGrammar DataSwift.sourceText
xslt = readGrammar DataXslt.sourceText
zig = readGrammar DataZig.sourceText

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
  Ada -> Data ada
  Clojure -> Data clojure
  CMake -> Data cmake
  Cobol -> Data cobol
  CommonLisp -> Data commonLisp
  Dart -> Data dart
  DjangoTemplate -> Parser DjangoTemplate.parse
  Dockerfile -> Parser Dockerfile.parse
  DosBat -> Data dosBat
  Elixir -> Data elixir
  Erlang -> Data erlang
  Fasm -> Data fasm
  FortranFixed -> Data fortranFixed
  FortranFree -> Data fortranFree
  FSharp -> Data fsharp
  GdScript -> Data gdScript
  Glsl -> Data glsl
  GnuAssembler -> Data gnuAssembler
  GraphQl -> Data graphQl
  Groovy -> Data groovy
  Jinja -> Data jinja
  Julia -> Data julia
  Makefile -> Data makefile
  Mandoc -> Parser Mandoc.parse
  Matlab -> Data matlab
  Mips -> Data mips
  MonoBasic -> Data monoBasic
  Nasm -> Data nasm
  Nix -> Data nix
  ObjectiveC -> Data objectiveC
  OCaml -> Parser OCaml.parse
  Octave -> Data octave
  Pascal -> Data pascal
  Perl -> Parser Perl.parse
  Protobuf -> Data protobuf
  R -> Data r
  Roff -> Parser Roff.parse
  Scala -> Data scala
  Scss -> Data scss
  Swift -> Data swift
  Terraform -> Parser Terraform.parse
  Vue -> Parser Vue.parse
  Xslt -> Data xslt
  Zig -> Data zig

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
