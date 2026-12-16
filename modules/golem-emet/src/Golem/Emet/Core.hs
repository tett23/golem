{- | The checked program (docs/adr/0160): every name is resolved, records
are positional, and @True@ and @False@ are the values of the expression
context. The evaluator runs this form.
-}
module Golem.Emet.Core
  ( GKey,
    Lit (..),
    CExpr (..),
    CAlt (..),
    CRhs (..),
    CPat (..),
    CEq (..),
    CBind (..),
    CFun (..),
    Global (..),
  )
where

import Data.Text (Text)
import Golem.Emet.Syntax (BinOp, Loc, Name)
import Golem.Emet.Types (CompatibleName)
import Golem.Eval.Value (Value)

-- | A top-level function: the path of its module and its name.
type GKey = (FilePath, Name)

-- | A literal: a value of the expression context, or a character.
data Lit = LValue !Value | LChar !Char
  deriving stock (Eq, Show)

data CExpr
  = CLocal !Name
  | CGlobal !Loc !GKey
  | {- | a constructor, its arity, and the place of the expression that
    applies it when it makes a node of the IR (root ADR 0609)
    -}
    CConV !Name !Int !(Maybe Loc)
  | CLit !Lit
  | CCompatibleName !CompatibleName !CExpr
  | CList ![CExpr]
  | CTuple ![CExpr]
  | -- | the application of a function to one argument or more
    CApp !Loc !CExpr ![CExpr]
  | CBin !Loc !BinOp !CExpr !CExpr
  | CNeg !Loc !CExpr
  | CCase !CExpr ![CAlt]
  | CTern !CExpr !CExpr !CExpr
  deriving stock (Show)

data CAlt = CAlt !CPat !CRhs
  deriving stock (Show)

-- | A body, or guards (Nothing for otherwise) and their bodies.
data CRhs = CPlain !CExpr | CGuards ![(Maybe CExpr, CExpr)]
  deriving stock (Show)

data CPat
  = CPVar !Name
  | CPWild
  | CPLit !Lit
  | CPCon !Name ![CPat]
  | CPList ![CPat]
  | CPCons !CPat !CPat
  | CPTuple ![CPat]
  deriving stock (Show)

data CEq = CEq ![CPat] !CRhs
  deriving stock (Show)

{- | A binding of @where@: a value (arity 0), evaluated once when first
used, or a local function.
-}
data CBind = CBind
  { cbName :: !Name,
    cbArity :: !Int,
    cbEqs :: ![CEq],
    -- | the line of the binding, from 1
    cbLine :: !Int,
    -- | the place of the name of the binding (root ADR 0609)
    cbLoc :: !Loc
  }
  deriving stock (Show)

data CFun = CFun
  { cfName :: !Name,
    cfPath :: !FilePath,
    -- | the line of the declaration, from 1
    cfLine :: !Int,
    -- | the place of the declaration (root ADR 0609)
    cfLoc :: !Loc,
    cfArity :: !Int,
    cfEqs :: ![CEq],
    cfWhere :: ![CBind]
  }
  deriving stock (Show)

-- | A top-level function: written in .emet, or a primitive of a built-in module.
data Global
  = GFun !CFun
  | GPrim !Text !Int
  deriving stock (Show)
