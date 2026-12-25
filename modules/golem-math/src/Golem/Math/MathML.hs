{- | MathML Core from the AST and from semantic IR 'MathExpr' (root ADR 0702,
root ADR 0643).
-}
module Golem.Math.MathML
  ( Xml (..),
    mathExprToMathML,
  )
where

import Data.Char (isDigit)
import Data.Text (Text)
import Data.Text qualified as T
import Golem.Doc.IR (MathExpr (..))
import Golem.Math.Symbols

data Xml = XEl !Text ![(Text, Text)] ![Xml] | XText !Text
  deriving stock (Eq, Show)

-- | Build a MathML Core element from a semantic IR 'MathExpr'.
mathExprToMathML :: Bool -> Text -> MathExpr -> Xml
mathExprToMathML block src expr =
  XEl "math" [("xmlns", "http://www.w3.org/1998/Math/MathML"), ("display", if block then "block" else "inline"), ("alttext", src)] [exprToXml expr]

exprToXml :: MathExpr -> Xml
exprToXml = \case
  MathAtom t
    | T.null t -> el "mrow" []
    | T.all isDigit t -> txt "mn" t
    | T.length t == 1,
      Just (c, _) <- T.uncons t,
      charClass c `elem` [Bin, Rel, Open, Close, Punct, Op] ->
        txt "mo" t
    | otherwise -> txt "mi" t
  MathSeq xs -> case xs of
    [x] -> exprToXml x
    _ -> el "mrow" (map exprToXml xs)
  MathScript b sup sub -> case (sup, sub) of
    (Just u, Just l) -> el "msubsup" [exprToXml b, exprToXml l, exprToXml u]
    (Just u, Nothing) -> el "msup" [exprToXml b, exprToXml u]
    (Nothing, Just l) -> el "msub" [exprToXml b, exprToXml l]
    (Nothing, Nothing) -> exprToXml b
  MathOp op args -> case (op, args) of
    ("mn", [MathAtom t]) -> txt "mn" t
    ("mo", [MathAtom t]) -> txt "mo" t
    ("mi", [MathAtom t]) -> txt "mi" t
    ("mathrm", [MathAtom t]) -> XEl "mi" [("mathvariant", "normal")] [XText t]
    ("mtext", [MathAtom t]) -> txt "mtext" t
    ("mspace", [MathAtom w]) -> XEl "mspace" [("width", w)] []
    ("merror", [MathAtom t]) -> el "merror" [txt "mtext" t]
    ("op", [MathAtom t]) -> txt "mi" t
    ("bigop", [MathAtom t]) -> XEl "mo" [("largeop", "true")] [XText t]
    ("frac", [a, b]) -> el "mfrac" [exprToXml a, exprToXml b]
    ("dfrac", [a, b]) -> XEl "mstyle" [("displaystyle", "true")] [el "mfrac" [exprToXml a, exprToXml b]]
    ("tfrac", [a, b]) -> XEl "mstyle" [("displaystyle", "false")] [el "mfrac" [exprToXml a, exprToXml b]]
    ("frac-norule", [a, b]) -> XEl "mfrac" [("linethickness", "0")] [exprToXml a, exprToXml b]
    ("dfrac-norule", [a, b]) -> XEl "mstyle" [("displaystyle", "true")] [XEl "mfrac" [("linethickness", "0")] [exprToXml a, exprToXml b]]
    ("tfrac-norule", [a, b]) -> XEl "mstyle" [("displaystyle", "false")] [XEl "mfrac" [("linethickness", "0")] [exprToXml a, exprToXml b]]
    ("sqrt", [b]) -> el "msqrt" [exprToXml b]
    ("mroot", [b, i]) -> el "mroot" [exprToXml b, exprToXml i]
    ("leftright", [MathAtom l, b, MathAtom r]) ->
      el "mrow" ([txt "mo" l | not (T.null l)] <> [exprToXml b] <> [txt "mo" r | not (T.null r)])
    ("middle", [MathAtom d]) -> el "mrow" [txt "mo" d | not (T.null d)]
    ("big", [MathAtom d]) -> el "mrow" [XEl "mo" [("stretchy", "false")] [XText d] | not (T.null d)]
    ("mover-accent", [b, MathAtom c]) -> XEl "mover" [("accent", "true")] [exprToXml b, txt "mo" c]
    ("overline", [b]) -> XEl "mover" [("accent", "true")] [exprToXml b, txt "mo" "\x203E"]
    ("underline", [b]) -> XEl "munder" [("accentunder", "true")] [exprToXml b, txt "mo" "_"]
    ("mphantom", [b]) -> el "mphantom" [exprToXml b]
    ("munderover", [b, lo, up]) -> el "munderover" [exprToXml b, exprToXml lo, exprToXml up]
    ("mover", [b, up]) -> el "mover" [exprToXml b, exprToXml up]
    ("munder", [b, lo]) -> el "munder" [exprToXml b, exprToXml lo]
    _ -> el "mrow" (map exprToXml args)
  MathMatrix kind rows ->
    let table = el "mtable" [el "mtr" [el "mtd" [exprToXml c] | c <- r] | r <- rows]
        wrap l r = el "mrow" ([txt "mo" l | not (T.null l)] <> [table] <> [txt "mo" r | not (T.null r)])
     in case kind of
          "pmatrix" -> wrap "(" ")"
          "bmatrix" -> wrap "[" "]"
          "Bmatrix" -> wrap "{" "}"
          "vmatrix" -> wrap "|" "|"
          "Vmatrix" -> wrap "‖" "‖"
          "cases" -> wrap "{" ""
          _ -> table

el :: Text -> [Xml] -> Xml
el n = XEl n []

txt :: Text -> Text -> Xml
txt n t = XEl n [] [XText t]
