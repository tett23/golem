{- | The abstract syntax tree (golem-parser ADR 0005): the meaning of the
source before evaluation. Trivia is already removed; an escaped character
stays as 'Escaped', which the evaluation makes text with 'plainEscapes'
after it has read the separators (golem-parser ADR 0010). A
newline inside a paragraph or a prose slot stays as 'SoftBreak'; the
evaluation drops it except in the body of @style verse (docs/adr ADR 0003).
-}
module Golem.Parser.AST
  ( File (..),
    Located (..),
    Name,
    Block (..),
    ListItem,
    DefGroup (..),
    Alignment (..),
    Inline (..),
    Argument (..),
    ArgValue (..),
    captionInlines,
    writtenArgument,
    contentVariableName,
    variableReference,
    Expr (..),
    keywordNameSpan,
    UnaryOp (..),
    BinaryOp (..),
    plainEscapes,
    plainEscapesIn,
    joinText,
  )
where

import Control.DeepSeq (NFData)
import Data.ByteString qualified as BS
import Data.Char (isAsciiLower, isAsciiUpper, isDigit)
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import GHC.Generics (Generic)
import Golem.Syntax.Diagnostic (Diagnostic)
import Golem.Syntax.SameKey (SameKey)
import Golem.Syntax.Span
import Numeric.Natural (Natural)

data File = File {fileId :: !FileId, fileBlocks :: ![Located Block]}
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData)

data Located a = Located {locSpan :: !SrcSpan, locValue :: !a}
  deriving stock (Eq, Show, Functor, Generic)
  deriving anyclass (NFData, SameKey)

type Name = Text

data Block
  = Paragraph [Located Inline]
  | Separator Text
  | Heading !Int [Located Inline]
  | BulletList [ListItem]
  | OrderedList [ListItem]
  | DefList [DefGroup]
  | Table [Alignment] [[Located Inline]] [[[Located Inline]]]
  | -- | the language, the arguments after it and the lines with their spans (golem-driver ADR 0023)
    CodeBlock (Maybe (Located Text)) [Located Argument] [Located Text]
  | SetVar (Located Name) (Located Expr)
  | BlockCommand (Located Name) [Located Argument] (Maybe (Located [Located Inline])) [Located Block]
  | Attributed [Located Block] (Maybe (Located Block))
  | -- | whether the closing delimiter was written, then the body blocks (root ADR 0459, root ADR 0473)
    Fenced Bool [Located Block]
  | -- | a quote, written with > or in a fence of quote: its paragraphs (root ADR 0696)
    Quoted [Located Block]
  | -- | the paragraphs of a fence of prose (root ADR 0696)
    ProseFence [Located Block]
  | ErrorBlock
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData)

-- | The first block of an item is the paragraph on the marker line.
type ListItem = [Located Block]

data DefGroup = DefGroup
  { dgTerms :: [[Located Inline]],
    dgDefs :: [[Located Block]]
  }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData)

data Alignment = AlignDefault | AlignLeft | AlignCenter | AlignRight
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData)

data Inline
  = Text Text
  | -- | a character written after a backslash (golem-parser ADR 0010)
    Escaped Char
  | SoftBreak
  | -- | a backslash at the end of a line: the line breaks in the paragraph (docs/adr ADR 0016)
    HardBreak
  | Expr (Located Expr)
  | Command (Located Name) [Located Argument] [[Located Inline]]
  | ProofComment Text
  | -- | a formula in the text, [math: …], with its TeX (root ADR 0703, root ADR 0784)
    MathInline Text
  | -- | a picture of TikZ in the text, [math alt="…": …]: its alternate text, the lines of its body and its options (root ADR 0786)
    TikzInline (Maybe Text) [Located Text] (Maybe (Located Text))
  | ErrorInline
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData)

data Argument
  = Positional ArgValue
  | Keyword (Located Name) ArgValue
  | SplatPositional (Located Expr)
  | SplatKeyword (Located Expr)
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData)

data ArgValue
  = Word Text
  | StringLit Text
  | ExprArg (Located Expr)
  | CommandArg (Located Inline)
  | -- | the text of caption= of a tikz fence after @math, read as that of @caption (root ADR 0782, root ADR 0784)
    CaptionArg [Located Inline]
  | {- | a word or a string literal that the built-in command of its name
    reads as text of the source (root ADR 0789): the value as written, for
    a command of a plugin or a function in its place, its inlines, and
    what is wrong in them. A value without markup stays as it is written.
    -}
    ProseArg ArgValue [Located Inline] [Diagnostic]
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData)

-- | An argument with the value of a 'ProseArg' as it is written.
writtenArgument :: Argument -> Argument
writtenArgument = \case
  Keyword key (ProseArg value _ _) -> Keyword key value
  other -> other

{- | The arguments of @caption as inlines (golem-driver ADR 0023): words
and strings are text, commands and expressions are themselves, a space
where the line has space between two arguments.
-}
captionInlines :: [Located Argument] -> [Located Inline]
captionInlines args = concat (zipWith (\prev a -> [space a | Just p <- [prev], spanEnd (locSpan p) < spanStart (locSpan a)] <> one a) (Nothing : map Just args) args)
  where
    space (Located asp _) = Located (mkSpan (spanFile asp) (spanStart asp) (spanStart asp)) (Text " ")
    one (Located asp a) = case a of
      Positional v -> value asp v
      Keyword (Located _ k) v -> Located asp (Text (k <> "=")) : value asp v
      _ -> []
    value asp = \case
      Word t -> [Located asp (Text t)]
      StringLit t -> [Located asp (Text t)]
      CommandArg i -> [i]
      CaptionArg is -> is
      ProseArg _ is _ -> is
      ExprArg e -> [Located asp (Expr e)]

-- | The single, unquoted name of a content declaration (root ADR 0531).
contentVariableName :: [Located Argument] -> Maybe (Located Name)
contentVariableName [Located sp (Positional (Word name))]
  | validVariableName name = Just (Located sp name)
contentVariableName _ = Nothing

-- | A variable name as written in the second argument of @frame.
variableReference :: Located Argument -> Maybe (Located Expr)
variableReference (Located sp (Positional (Word name)))
  | let parts = T.splitOn "." name,
    all validVariableName parts =
      Just (Located sp (EVar parts))
variableReference _ = Nothing

-- | The spelling of SetName and ExprIdent in Golem.hpeg.
validVariableName :: Name -> Bool
validVariableName name = case T.uncons name of
  Just (c, rest) -> start c && T.all (\x -> start x || isDigit x) rest
  Nothing -> False
  where
    start c = isAsciiLower c || isAsciiUpper c || c == '_'

{- | An expression. The three number literals are the three number types
(docs/adr ADR 0101): the parser makes 'ENat' of an integer literal and
'ERat' of a decimal or an exponent; 'EInt' comes from an S0 value put
back into an expression and from the output of a plugin.
-}
data Expr
  = ENat Natural
  | EInt Integer
  | ERat Rational
  | EString Text
  | ESymbol Text
  | EBool Bool
  | ENil
  | EArray [Located Expr]
  | EHash [(Text, Located Expr)]
  | EVar [Name]
  | {- | the name, the positional arguments and the keyword arguments
    name=expr in the order written, each with its span from the start of
    its name to the end of its value (root ADR 0613, root ADR 0618)
    -}
    ECall Name [Located Expr] [Located (Name, Located Expr)]
  | EUnary UnaryOp (Located Expr)
  | EBinary BinaryOp (Located Expr) (Located Expr)
  | -- | the closed range a...b, both ends included (docs/adr ADR 0113)
    ERange (Located Expr) (Located Expr)
  | EError
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData, SameKey)

{- | The span of the name of a keyword argument of a call (root ADR 0618):
from the start of the keyword argument, as long as the name in UTF-8. The
AST does not hold it, so that it cannot differ from that of the argument.
-}
keywordNameSpan :: Located (Name, Located Expr) -> SrcSpan
keywordNameSpan (Located sp (name, _)) = mkSpan (spanFile sp) (spanStart sp) (spanStart sp + BS.length (TE.encodeUtf8 name))

data UnaryOp = Negate
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData, SameKey)

data BinaryOp = Add | Sub | Mul | Div | Mod | Pow | OpEq | OpNe | OpLt | OpLe | OpGt | OpGe
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData, SameKey)

{- | Escaped characters as text, joined with the text around them
(golem-parser ADR 0010). Only the top level of the inlines: the slots of
a command are made plain when the command is evaluated.
-}
plainEscapes :: [Located Inline] -> [Located Inline]
plainEscapes = joinText . map plain
  where
    plain = \case
      -- the character maps to the whole escape (root ADR 0609)
      Located sp (Escaped c) -> Located (tokenOrigins sp) (Text (T.singleton c))
      other -> other

{- | Each run of neighbouring 'Text' joined into one at once, whose span
covers the run, with the tables of the texts, each taken as written
('verbatimOrigins'), in a row (root ADR 0617); 'Escaped' is not joined
(golem-parser ADR 0010).
-}
joinText :: [Located Inline] -> [Located Inline]
joinText = \case
  Located a (Text x) : rest@(Located _ (Text _) : _) ->
    let (run, after) = span isText rest
        pieces = (a, x) : [(b, y) | Located b (Text y) <- run]
        range = mkSpan (spanFile a) (spanStart a) (spanEnd (fst (last pieces)))
     in Located (joinOrigins pieces range) (Text (T.concat (map snd pieces))) : joinText after
  x : rest -> x : joinText rest
  [] -> []
  where
    isText = \case
      Located _ (Text _) -> True
      _ -> False

{- | The escaped characters that match made text, everywhere in a file:
in every block, slot and argument (golem-parser ADR 0010). The formatter
compares the ASTs with the escapes it may remove made text.
-}
plainEscapesIn :: (Char -> Bool) -> File -> File
plainEscapesIn p (File fid bs) = File fid (map (fmap block) bs)
  where
    block = \case
      Paragraph is -> Paragraph (inlines is)
      Heading l is -> Heading l (inlines is)
      BulletList items -> BulletList (map (map (fmap block)) items)
      OrderedList items -> OrderedList (map (map (fmap block)) items)
      DefList gs -> DefList [DefGroup (map inlines ts) (map (map (fmap block)) ds) | DefGroup ts ds <- gs]
      Table al h rows -> Table al (map inlines h) (map (map inlines) rows)
      BlockCommand n args prose body -> BlockCommand n (map (fmap argument) args) (fmap (fmap (map (fmap inline))) prose) (map (fmap block) body)
      Attributed cs t -> Attributed (map (fmap block) cs) (fmap (fmap block) t)
      Fenced closed inner -> Fenced closed (map (fmap block) inner)
      Quoted inner -> Quoted (map (fmap block) inner)
      ProseFence inner -> ProseFence (map (fmap block) inner)
      other -> other
    inlines = joinText . map (fmap inline)
    inline = \case
      Escaped c | p c -> Text (T.singleton c)
      Command n args slots -> Command n (map (fmap argument) args) (map inlines slots)
      other -> other
    argument = \case
      Positional v -> Positional (value v)
      Keyword k v -> Keyword k (value v)
      other -> other
    value = \case
      CommandArg i -> CommandArg (fmap inline i)
      CaptionArg is -> CaptionArg (inlines is)
      ProseArg v is ds -> ProseArg v (inlines is) ds
      other -> other
