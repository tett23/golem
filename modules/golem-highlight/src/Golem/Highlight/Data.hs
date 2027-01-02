{- | The grammars of data (root ADR 0873): grammars of peg-hs that its
interpreter runs, without code generated from them. The kinds of the tokens
are those of the templates of Kinds.hpeg.
-}
module Golem.Highlight.Data
  ( Grammar,
    grammarSource,
    GrammarError (..),
    GrammarProblem (..),
    readGrammar,
    runGrammar,
  )
where

import Data.List (sortOn)
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Maybe (isJust)
import Data.Text (Text)
import Data.Text qualified as T
import Golem.Highlight.Grammar.DataKinds qualified as DataKinds
import Golem.Highlight.Token
import Peg.Grammar qualified as Peg
import Peg.Grammar.Check (check)
import Peg.Grammar.Import (resolveImports)
import Peg.Grammar.Interpret (Interpreter, interpret, interpreter, interpreterKindName)
import Peg.Grammar.Parser (parseGrammar)
import Peg.Grammar.Templates (expandTemplates)
import Peg.Runtime (ParseError)
import Peg.Runtime.Syntax (GreenElement (..), greenNodeChildren, greenNodeKind, greenTokenText, syntaxGreen)

-- | A grammar that can be run.
data Grammar = Grammar
  { grammarSource :: !Text,
    grammarInterpreter :: !Interpreter,
    -- | the kind of the text inside each instance of a template of Kinds.hpeg
    grammarKinds :: !(Map Text (Maybe TokenKind))
  }

-- | The text of a grammar decides the rest of it.
instance Eq Grammar where
  a == b = grammarSource a == grammarSource b

instance Show Grammar where
  showsPrec d g = showParen (d > 10) (showString "Grammar " . showsPrec 11 (grammarSource g))

-- | An error of a grammar, at a line and a column of its text, from 1.
data GrammarError = GrammarError
  { geLine :: !Int,
    geColumn :: !Int,
    geProblem :: !GrammarProblem
  }
  deriving stock (Eq, Show)

data GrammarProblem
  = -- | an action or a block of Haskell, which the interpreter does not run
    HaskellCode
  | -- | the directive, @%nomemo@ or @%nomemo-repeat@, that takes the bound of the time away
    NotMemoised !Text
  | -- | an import of another file than Kinds.hpeg
    OtherImport !Text
  | -- | a rule with the name of a template of Kinds.hpeg
    TemplateName !Text
  | -- | what peg-hs says of it
    Rejected !Text
  deriving stock (Eq, Show)

{- | Reads a grammar. What the interpreter would pass over in silence is an
error: the text would have other colours than its writer meant.
-}
readGrammar :: Text -> Either [GrammarError] Grammar
readGrammar source = do
  written <- rejected (parseGrammar source)
  case unusable written of
    [] -> pure ()
    problems -> Left problems
  -- only the shape of the tree follows from these: with %syntax the instances
  -- of the templates would not be in it, and a %token would hide them
  let grammar = written {Peg.grammarSyntax = Nothing, Peg.grammarTokens = [], Peg.grammarTrivia = [], Peg.grammarInline = []}
  expanded <- rejected (resolveImports grammar [(kindsFile, DataKinds.sourceText)] >>= expandTemplates)
  analysis <- rejected (check expanded)
  run <- rejected (interpreter expanded analysis)
  pure
    Grammar
      { grammarSource = source,
        grammarInterpreter = run,
        grammarKinds =
          Map.fromList
            [ (name, kind)
            | rule <- Peg.grammarRules expanded,
              Peg.locFile (Peg.ruleLoc rule) /= 0,
              let name = Peg.ruleName rule,
              Just kind <- [Map.lookup (T.takeWhile (/= '\'') name) templateKinds]
            ]
      }
  where
    rejected = either (Left . map ofDiagnostic) Right
    -- the errors of the grammar are in its own file: Kinds.hpeg has none
    ofDiagnostic d = errorAt (Peg.diagLoc d) (Rejected (Peg.diagMessage d))

-- | The file that every grammar may import, and the only one.
kindsFile :: FilePath
kindsFile = "Kinds.hpeg"

errorAt :: Peg.Loc -> GrammarProblem -> GrammarError
errorAt (Peg.Loc file line column)
  | file == 0 = GrammarError line column
  | otherwise = GrammarError 1 1

-- | What a grammar of data cannot have, in the order of the text.
unusable :: Peg.Grammar -> [GrammarError]
unusable g =
  sortOn (\e -> (geLine e, geColumn e)) $
    [errorAt (Peg.locOf code) HaskellCode | code <- Peg.grammarVerbatim g]
      <> [errorAt (Peg.locOf code) HaskellCode | rule <- Peg.grammarRules g, alt <- Peg.ruleAlts rule, Just code <- [Peg.altAction alt]]
      <> [errorAt (Peg.locOf name) (NotMemoised "%nomemo") | name <- Peg.grammarNoMemo g]
      <> [errorAt (Peg.locOf name) (NotMemoised "%nomemo-repeat") | (name, _) <- Peg.grammarNoMemoRepeats g]
      <> [errorAt (Peg.locOf path) (OtherImport (T.pack (Peg.unLoc path))) | path <- Peg.grammarImports g, Peg.unLoc path /= kindsFile]
      <> [ errorAt (Peg.ruleLoc rule) (TemplateName (Peg.ruleName rule))
         | not (null (Peg.grammarImports g)),
           rule <- Peg.grammarRules g,
           isJust (Map.lookup (Peg.ruleName rule) templateKinds)
         ]

{- | The pieces of a text: the leaves of its tree in order, each of the kind of
the outermost template around it. Left when the grammar does not read the
text to its end.
-}
runGrammar :: Grammar -> Text -> Either ParseError [Piece]
runGrammar grammar code = (\tree -> outside (syntaxGreen tree) []) <$> interpret ip Nothing code
  where
    ip = grammarInterpreter grammar
    outside node = case Map.lookup (interpreterKindName ip (greenNodeKind node)) (grammarKinds grammar) of
      Just kind -> leaves (inside kind) kind node
      Nothing -> leaves outside Nothing node
    inside kind = leaves (inside kind) kind
    leaves below kind = foldr ((.) . element . snd) id . greenNodeChildren
      where
        element = \case
          GreenNodeElement node -> below node
          GreenTokenElement token -> (Piece kind (greenTokenText token) :)

-- | The templates of Kinds.hpeg.
templateKinds :: Map Text (Maybe TokenKind)
templateKinds =
  Map.fromList
    [ ("Pl", Nothing),
      ("Kw", Just Keyword),
      ("Dt", Just DataType),
      ("Dv", Just DecVal),
      ("Bn", Just BaseN),
      ("Fl", Just Float'),
      ("Ch", Just Char'),
      ("St", Just String'),
      ("Co", Just Comment),
      ("Ot", Just Other),
      ("Al", Just Alert),
      ("Fu", Just Function),
      ("Re", Just RegionMarker),
      ("Er", Just Error'),
      ("Cn", Just Constant),
      ("Sc", Just SpecialChar),
      ("Vs", Just VerbatimString),
      ("Ss", Just SpecialString),
      ("Im", Just Import),
      ("Do", Just Documentation),
      ("An", Just Annotation),
      ("Cv", Just CommentVar),
      ("Va", Just Variable),
      ("Cf", Just ControlFlow),
      ("Op", Just Operator),
      ("Bu", Just BuiltIn),
      ("Ex", Just Extension),
      ("Pp", Just Preprocessor),
      ("At", Just Attribute),
      ("In", Just Information),
      ("Wa", Just Warning)
    ]
