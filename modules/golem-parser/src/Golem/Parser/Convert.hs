{- | Conversion from the peg-hs syntax tree to the Golem CST
(golem-parser ADR 0002). Rules without a Golem kind are flattened, so
the text of the tree is preserved. The conversion reads the green tree,
whose kinds, child order and token texts are all it needs (golem-parser
ADR 0016).
-}
module Golem.Parser.Convert
  ( convert,
    kindForRule,
    kindForToken,
  )
where

import Data.Text (Text)
import Golem.Parser.CST
import Golem.Parser.Generated (nameOfSyntaxKind)
import Peg.Runtime.Syntax qualified as P

kindForRule :: Text -> Maybe SyntaxKind
kindForRule = \case
  "File" -> Just NFile
  "BlankLines" -> Just NBlankLines
  "SeparatorLine" -> Just NSeparatorLine
  "Heading" -> Just NHeading
  "Paragraph" -> Just NParagraph
  "NamedCommand" -> Just NInlineCommand
  "MathCommand" -> Just NMath
  "DollarMath" -> Just NMath
  "Argument" -> Just NArgument
  -- the parts of the text of @caption and @toc-title (docs/markup.md)
  "LineTextArgument" -> Just NArgument
  "LineTextQuoted" -> Just NArgument
  "KeywordArgument" -> Just NKeywordArgument
  "MathAlt" -> Just NKeywordArgument
  "SplatArgument" -> Just NSplatArgument
  "ProseSlot" -> Just NProseSlot
  "ExprCtx" -> Just NExpr
  "RangeExpr" -> Just NRangeExpr
  "CompareExpr" -> Just NBinaryExpr
  "AddExpr" -> Just NBinaryExpr
  "MulExpr" -> Just NBinaryExpr
  "PowExpr" -> Just NBinaryExpr
  "UnaryExpr" -> Just NUnaryExpr
  "CallExpr" -> Just NCallExpr
  "CallKwArg" -> Just NCallKeywordArgument
  "NumberLiteral" -> Just NLiteral
  "StringLiteral" -> Just NLiteral
  "SymbolLiteral" -> Just NLiteral
  "KeywordLiteral" -> Just NLiteral
  "VarExpr" -> Just NVarExpr
  "ArrayExpr" -> Just NArrayExpr
  "HashExpr" -> Just NHashExpr
  "HashEntry" -> Just NHashEntry
  "ParenExpr" -> Just NParenExpr
  "BlockGroup" -> Just NAttributed
  "BlockCommand" -> Just NBlockCommand
  "BlockProse" -> Just NBlockProse
  "CommandBody" -> Just NCommandBody
  "Div" -> Just NDiv
  "BulletList" -> Just NBulletList
  "OrderedList" -> Just NOrderedList
  "ListItem" -> Just NListItem
  "DefList" -> Just NDefList
  "DefGroup" -> Just NDefGroup
  "DefTerm" -> Just NDefTerm
  "DefNew" -> Just NDefNew
  "DefBody" -> Just NDefBody
  "Table" -> Just NTable
  "TableRow" -> Just NTableRow
  "TableCell" -> Just NTableCell
  "TableDelimiter" -> Just NTableDelimiter
  "CodeBlock" -> Just NCodeBlock
  "DisplayMath" -> Just NDisplayMath
  "OpenDisplay" -> Just NParagraph
  "Quote" -> Just NQuote
  "QuoteParagraph" -> Just NParagraph
  "ProseBlock" -> Just NProseBlock
  "ProseParagraph" -> Just NParagraph
  "HardBreak" -> Just NHardBreak
  "ERROR" -> Just NErrorNode
  _ -> Nothing

kindForToken :: Text -> SyntaxKind
kindForToken = \case
  "Text" -> KText
  "SlotText" -> KText
  "CellText" -> KText
  "DollarText" -> KText
  "DollarSlotText" -> KText
  "DollarCellText" -> KText
  "Escape" -> KEscape
  "Backslash" -> KBackslash
  "Ws" -> KWhitespace
  "Ind" -> KWhitespace
  "Spaces" -> KWhitespace
  "Nl" -> KNewline
  "Comment" -> KComment
  "ProofComment" -> KProofComment
  "Ident" -> KIdent
  "ExprIdent" -> KIdent
  "SetIdent" -> KIdent
  "Word" -> KWord
  "LineTextWord" -> KWord
  "DollarWord" -> KWord
  "Number" -> KNumber
  "StringLit" -> KString
  "SymbolLit" -> KSymbol
  "Fence" -> KFence
  "DivMark" -> KDivMark
  "CodeLine" -> KCodeText
  "Lang" -> KWord
  "ProseLang" -> KWord
  "QuoteMark" -> KQuoteMark
  "LBr" -> KLBracket
  "RBr" -> KRBracket
  "ExprOpen" -> KExprOpen
  "Colon" -> KColon
  "Pipe" -> KPipe
  "Eq" -> KEquals
  "At" -> KAt
  "HashMark" -> KHash
  "BulletMark" -> KDash
  "OrderedMark" -> KPlus
  "TermMark" -> KEquals
  "NewDefMark" -> KNewDefMark
  "AddOp" -> KOperator
  "MulOp" -> KOperator
  "PowOp" -> KOperator
  "CmpOp" -> KOperator
  "RangeOp" -> KOperator
  "NegOp" -> KOperator
  "Comma" -> KComma
  "LBrace" -> KLBrace
  "RBrace" -> KRBrace
  "LParen" -> KLParen
  "RParen" -> KRParen
  "Dot" -> KDot
  "Splat" -> KStar
  "Delim" -> KDelim
  "Keyword" -> KKeyword
  "Rest" -> KError
  "SkippedArgs" -> KError
  "SkippedCallArgs" -> KError
  "SkippedExpr" -> KError
  "SkippedReserved" -> KError
  "MathName" -> KIdent
  "MathAltKey" -> KWord
  "MathText" -> KMathText
  "MathOpen" -> KMathText
  "MathClose" -> KMathText
  "DollarTeX" -> KMathText
  "DisplayTeX" -> KMathText
  "DisplayLine" -> KMathText
  "Dollar" -> KDollar
  "DisplayMark" -> KDollar
  "ERROR" -> KError
  _ -> KOperator

-- | Converts the root, which is always the File rule.
convert :: P.SyntaxNode -> Node
convert root
  | nameOfSyntaxKind (P.greenNodeKind green) == "File" = node NFile (children green)
  | otherwise = node NFile (nodeElement green)
  where
    green = P.syntaxGreen root
    children n = joinMath (concatMap (element . snd) (P.greenNodeChildren n))
    -- the TeX of a line of a formula is one token (root ADR 0784)
    joinMath = \case
      ElemToken (Token KMathText a) : ElemToken (Token KMathText b) : rest -> joinMath (token KMathText (a <> b) : rest)
      e : rest -> e : joinMath rest
      [] -> []
    element = \case
      P.GreenTokenElement t -> [token (kindForToken (nameOfSyntaxKind (P.greenTokenKind t))) (P.greenTokenText t)]
      P.GreenNodeElement m -> nodeElement m
    nodeElement m = case kindForRule (nameOfSyntaxKind (P.greenNodeKind m)) of
      Just k -> [ElemNode (node k (children m))]
      Nothing -> children m
