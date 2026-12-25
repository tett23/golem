{- | The lossless concrete syntax tree (golem-parser ADR 0001).

Nodes carry only their width; absolute positions are computed while
walking the tree. The only way to build a node is 'node', which computes
the width from the children, so widths are always consistent.
-}
module Golem.Parser.CST
  ( SyntaxKind (..),
    Token (..),
    Node,
    nodeKind,
    nodeWidth,
    nodeChildren,
    Element (..),
    node,
    token,
    elementWidth,
    PositionedChild (..),
    indexedChildrenAt,
    render,
    Positioned (..),
    withPositions,
    tokens,
    pretty,
  )
where

import Control.DeepSeq (NFData)
import Data.ByteString qualified as BS
import Data.Map.Strict qualified as Map
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import GHC.Generics (Generic)
import Golem.Syntax.Span

data SyntaxKind
  = -- tokens
    KText
  | KEscape
  | KWhitespace
  | KNewline
  | KComment
  | KProofComment
  | KLBracket
  | KRBracket
  | KColon
  | KPipe
  | KEquals
  | KAt
  | KHash
  | KDash
  | KPlus
  | KIdent
  | KNumber
  | KString
  | KSymbol
  | KOperator
  | KComma
  | KLBrace
  | KRBrace
  | KLParen
  | KRParen
  | KDot
  | KStar
  | KFence
  | -- | the ::: of the lines around a body (root ADR 0459)
    KDivMark
  | KCodeText
  | -- | the > that starts a line of a quote (root ADR 0696)
    KQuoteMark
  | KWord
  | KExprOpen
  | KNewDefMark
  | KDelim
  | KKeyword
  | KBackslash
  | -- | the TeX of a line of a formula (root ADR 0784)
    KMathText
  | {- | \$ or $$ where a plugin of the project declares it (root ADR 0785);
    outside a formula, one that does not close
    -}
    KDollar
  | KError
  | -- nodes
    NFile
  | NParagraph
  | NHeading
  | NBulletList
  | NOrderedList
  | NListItem
  | NDefList
  | NDefTerm
  | NDefBody
  | NTable
  | NTableRow
  | NTableDelimiter
  | NCodeBlock
  | -- | the lines of a quote that start with > (root ADR 0696)
    NQuote
  | -- | a fence of quote or prose (root ADR 0696)
    NProseBlock
  | NBlockCommand
  | NAttributed
  | NCommandBody
  | -- | the blocks between ::: lines a block command takes as its body (root ADR 0459)
    NDiv
  | NBlankLines
  | NSeparatorLine
  | NDefGroup
  | NDefNew
  | NTableCell
  | NInlineCommand
  | -- | a formula in the text, [math: …] (root ADR 0784) or $…$ (root ADR 0785), or a picture of TikZ in it (root ADR 0786)
    NMath
  | -- | a formula of its own lines between $$ (root ADR 0785)
    NDisplayMath
  | NExpr
  | NProseSlot
  | NBlockProse
  | NArgument
  | NKeywordArgument
  | NSplatArgument
  | NBinaryExpr
  | NUnaryExpr
  | NCallExpr
  | -- | a keyword argument name=expr of a call in the expression context (root ADR 0613)
    NCallKeywordArgument
  | NLiteral
  | NVarExpr
  | NArrayExpr
  | NHashExpr
  | NHashEntry
  | NParenExpr
  | -- | the closed range a...b (docs/adr ADR 0113)
    NRangeExpr
  | NHardBreak
  | NErrorNode
  deriving stock (Eq, Ord, Show, Enum, Bounded, Generic)
  deriving anyclass (NFData)

data Token = Token
  { tokKind :: !SyntaxKind,
    tokText :: !Text
  }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData)

data Node = Node
  { nodeKind :: !SyntaxKind,
    nodeWidth :: !Int,
    nodeChildren :: ![Element]
  }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData)

data Element = ElemNode !Node | ElemToken !Token
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData)

utf8Length :: Text -> Int
utf8Length = BS.length . TE.encodeUtf8

elementWidth :: Element -> Int
elementWidth (ElemNode n) = nodeWidth n
elementWidth (ElemToken t) = utf8Length (tokText t)

{- | Children in source order, with byte offsets and the anchor step of
each child node. Tokens contribute to offsets and have no step.
-}
data PositionedChild = ChildNode !Int !AnchorStep !Node | ChildToken !Int !Token

indexedChildrenAt :: Int -> Node -> [PositionedChild]
indexedChildrenAt start = walk start Map.empty . nodeChildren
  where
    walk _ _ [] = []
    walk offset counts (element : rest) = case element of
      ElemToken t -> ChildToken offset t : walk (offset + elementWidth element) counts rest
      ElemNode child ->
        let kind = nodeKind child
            index = Map.findWithDefault 0 kind counts
            step = AnchorStep (T.pack (show kind)) index
         in ChildNode offset step child
              : walk (offset + nodeWidth child) (Map.insert kind (index + 1) counts) rest

-- | The only node constructor: the width is computed from the children.
node :: SyntaxKind -> [Element] -> Node
node k cs = Node k (sum (map elementWidth cs)) cs

token :: SyntaxKind -> Text -> Element
token k t = ElemToken (Token k t)

render :: Node -> Text
render = T.concat . map tokText . tokens

-- | All tokens in order.
tokens :: Node -> [Token]
tokens n = concatMap go (nodeChildren n)
  where
    go (ElemToken t) = [t]
    go (ElemNode m) = tokens m

-- | An element together with its absolute span.
data Positioned = Positioned
  { posSpan :: !SrcSpan,
    posKind :: !SyntaxKind,
    posDepth :: !Int,
    posText :: !(Maybe Text) -- tokens only
  }
  deriving stock (Eq, Show)

-- | Pre-order list of every node and token with absolute spans.
withPositions :: FileId -> Node -> [Positioned]
withPositions fid = goNode 0 0
  where
    goNode depth start n =
      Positioned (mkSpan fid start (start + nodeWidth n)) (nodeKind n) depth Nothing
        : goChildren (depth + 1) start (nodeChildren n)
    goChildren _ _ [] = []
    goChildren depth start (e : es) =
      let here = case e of
            ElemNode m -> goNode depth start m
            ElemToken t ->
              [Positioned (mkSpan fid start (start + utf8Length (tokText t))) (tokKind t) depth (Just (tokText t))]
       in here <> goChildren depth (start + elementWidth e) es

-- | Indented debug form used by golden tests and @golem inspect@.
pretty :: Node -> Text
pretty root = T.unlines (map line (withPositions (FileId 0) root))
  where
    line p =
      T.replicate (2 * posDepth p) " "
        <> T.pack (show (posKind p))
        <> "@"
        <> T.pack (show (spanStart (posSpan p)))
        <> ".."
        <> T.pack (show (spanEnd (posSpan p)))
        <> maybe "" (\t -> " \"" <> T.concatMap esc t <> "\"") (posText p)
    esc '\n' = "\\n"
    esc '\r' = "\\r"
    esc '"' = "\\\""
    esc '\\' = "\\\\"
    esc c = T.singleton c
