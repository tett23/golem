module Golem.Eval.Value
  ( Value (..),
    ArgType (..),
    argTypeText,
    Content (..),
    BuiltinChoice (..),
    builtinChoiceName,
    nullaryChoice,
    nullaryChoiceNames,
    KentenShape (..),
    FontTag,
    makeFontTag,
    fontTagText,
    OpenTypeFeature (..),
    featureSetting,
    legacyFeature,
    kentenConstructor,
    legacyKentenShape,
    kentenShapeWire,
    PluginArg (..),
    pluginArgValue,
    NumType (..),
    typeName,
    valueToExpr,
    numberOf,
    mkNumber,
    projectVarValues,
  )
where

import Control.DeepSeq (NFData)
import Data.List.NonEmpty (NonEmpty)
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Ratio (numerator)
import Data.Text (Text)
import Data.Text qualified as T
import GHC.Generics (Generic)
import Golem.Doc.IR (Block, BreakKind (..), Figure, FigureCaptionAlign (..), FigureCaptionPosition (..), IndexKind (..), NumberStyle (..))
import Golem.Eval.Builtin (TableFormat (..))
import Golem.Parser.AST (Expr (..), Located (..))
import Golem.Project.Manifest (ProjectVar (..))
import Golem.Syntax.OpenType (isFeatureTag, parseFeature)
import Numeric.Natural (Natural)

-- | The types shared across the .gm and Emet expression boundary.
data ArgType
  = ArgNat
  | ArgInt
  | ArgRat
  | ArgString
  | ArgSymbol
  | ArgBool
  | ArgList !ArgType
  | ArgAdt !Text ![ArgType]
  | ArgTypeVar !Int
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData)

-- | A type as .emet writes it, for the messages.
argTypeText :: ArgType -> Text
argTypeText = \case
  ArgNat -> "Nat"
  ArgInt -> "Int"
  ArgRat -> "Rat"
  ArgString -> "String"
  ArgSymbol -> "Symbol"
  ArgBool -> "Bool"
  ArgAdt key ts -> T.unwords (key : map (paren . argTypeText) ts)
  ArgTypeVar n -> T.pack (show n)
  ArgList t -> "List " <> paren (argTypeText t)
  where
    paren t = if " " `T.isInfixOf` t then "(" <> t <> ")" else t

{- | Values of the expression language. The three number types are
natural numbers, integers and rationals (docs/adr ADR 0101); the type of
a value is decided by the expression, not by the value, so 'VInt' and
'VRat' may hold a value of a narrower type. A 'VRat' is in lowest terms
with a positive denominator ('Rational' keeps it so).
-}
data Value
  = VNat !Natural
  | VInt !Integer
  | VRat !Rational
  | VString !Text
  | VSymbol !Text
  | VChoice !BuiltinChoice
  | VPublicAdt !Text ![ArgType] !Text ![Value]
  | VBool !Bool
  | VNil
  | VArray ![Value]
  | VHash !(Map Text Value)
  | -- | the closed range of two integers, both included; the first is not after the last (docs/adr ADR 0113)
    VRange !Integer !Integer
  | VContent !Content
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData)

-- | Built-in values retain the expected type and constructor (root ADR 0583).
data BuiltinChoice
  = KentenChoice !KentenShape
  | FontTagChoice !FontTag
  | FeatureChoice !OpenTypeFeature
  | GradientFillChoice !Text
  | BreakKindChoice !BreakKind
  | NumberStyleChoice !NumberStyle
  | IndexRangeChoice !IndexKind
  | TableFormatChoice !TableFormat
  | FigureCaptionPositionChoice !FigureCaptionPosition
  | FigureCaptionAlignChoice !FigureCaptionAlign
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData)

builtinChoiceName :: BuiltinChoice -> Text
builtinChoiceName = \case
  KentenChoice _ -> "Kenten"
  FontTagChoice _ -> "FontTag"
  FeatureChoice _ -> "Feature"
  GradientFillChoice _ -> "PathFill"
  BreakKindChoice _ -> "BreakKind"
  NumberStyleChoice _ -> "NumberStyle"
  IndexRangeChoice _ -> "IndexRange"
  TableFormatChoice _ -> "TableFormat"
  FigureCaptionPositionChoice _ -> "FigureCaptionPosition"
  FigureCaptionAlignChoice _ -> "FigureCaptionAlign"

nullaryChoice :: [Text] -> Maybe BuiltinChoice
nullaryChoice name = lookup name nullaryChoices

nullaryChoiceNames :: Text -> [Text]
nullaryChoiceNames kind = [name | ([namespace, name], _) <- nullaryChoices, namespace == kind]

nullaryChoices :: [([Text], BuiltinChoice)]
nullaryChoices =
  [ ([builtinChoiceName choice, name], choice)
  | (name, choice) <-
      [(T.pack (show shape), KentenChoice shape) | shape <- kentenChoices]
        <> [ ("BreakPage", BreakKindChoice BreakPage),
             ("BreakRecto", BreakKindChoice BreakRecto),
             ("BreakVerso", BreakKindChoice BreakVerso),
             ("BreakColumn", BreakKindChoice BreakColumn),
             ("Kanji", NumberStyleChoice StyleKanji),
             ("KanjiDigits", NumberStyleChoice StyleKanjiDigits),
             ("TateChuYoko", NumberStyleChoice StyleTcy),
             ("Begin", IndexRangeChoice IndexRangeBegin),
             ("End", IndexRangeChoice IndexRangeEnd),
             ("Csv", TableFormatChoice TableCsv),
             ("Tsv", TableFormatChoice TableTsv),
             ("Above", FigureCaptionPositionChoice FigCaptionAbove),
             ("Below", FigureCaptionPositionChoice FigCaptionBelow),
             ("Side", FigureCaptionPositionChoice FigCaptionSide),
             ("Start", FigureCaptionAlignChoice FigCaptionStart),
             ("Center", FigureCaptionAlignChoice FigCaptionCenter),
             ("End", FigureCaptionAlignChoice FigCaptionEnd)
           ]
  ]

newtype FontTag = FontTag Text
  deriving stock (Eq, Ord, Show, Generic)
  deriving anyclass (NFData)

fontTagText :: FontTag -> Text
fontTagText (FontTag text) = text

makeFontTag :: Text -> Maybe FontTag
makeFontTag tag
  | isFeatureTag tag = Just (FontTag tag)
  | otherwise = Nothing

data OpenTypeFeature
  = FeatureEnable !FontTag
  | FeatureDisable !FontTag
  | FeatureSelect !FontTag !Int
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData)

legacyFeature :: Text -> Maybe OpenTypeFeature
legacyFeature spelling = do
  (tag, setting) <- parseFeature spelling
  pure $ case setting of
    0 -> FeatureDisable (FontTag tag)
    1 -> FeatureEnable (FontTag tag)
    _ -> FeatureSelect (FontTag tag) setting

-- | The tag and setting used by the semantic IR and shapers.
featureSetting :: OpenTypeFeature -> (Text, Int)
featureSetting = \case
  FeatureEnable (FontTag tag) -> (tag, 1)
  FeatureDisable (FontTag tag) -> (tag, 0)
  FeatureSelect (FontTag tag) n -> (tag, n)

data KentenShape
  = Sesame
  | OpenSesame
  | Dot
  | OpenDot
  | Circle
  | OpenCircle
  | DoubleCircle
  | OpenDoubleCircle
  | Triangle
  | OpenTriangle
  deriving stock (Bounded, Enum, Eq, Show, Generic)
  deriving anyclass (NFData)

kentenChoices :: [KentenShape]
kentenChoices = [minBound .. maxBound]

kentenConstructor :: Text -> Maybe KentenShape
kentenConstructor name = lookup name [(T.pack (show constructor), constructor) | constructor <- kentenChoices]

legacyKentenShape :: Text -> Maybe KentenShape
legacyKentenShape name = lookup name [(kentenShapeWire constructor, constructor) | constructor <- kentenChoices]

-- | The semantic IR retains its existing vocabulary and CBOR representation.
kentenShapeWire :: KentenShape -> Text
kentenShapeWire = \case
  Sesame -> "sesame"
  OpenSesame -> "open-sesame"
  Dot -> "dot"
  OpenDot -> "open-dot"
  Circle -> "circle"
  OpenCircle -> "open-circle"
  DoubleCircle -> "double-circle"
  OpenDoubleCircle -> "open-double-circle"
  Triangle -> "triangle"
  OpenTriangle -> "open-triangle"

{- | Content ready to put in a frame (root ADR 0531). The paragraph
blocks keep their source spans and language in the semantic IR.
-}
data Content
  = ContentParagraphs !(NonEmpty Block)
  | ContentFigure !Figure
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData)

{- | An argument of a call of a plugin's command, as golem-doc.cddl's
@argument@: a positional value, or a keyword and its value (docs/adr/0110).
-}
data PluginArg
  = PluginPositional !Value
  | PluginKeyword !Text !Value
  deriving stock (Eq, Show)

-- | The value of an argument of a plugin's command.
pluginArgValue :: PluginArg -> Value
pluginArgValue = \case
  PluginPositional v -> v
  PluginKeyword _ v -> v

-- | The three number types, from the narrowest (docs/adr ADR 0101).
data NumType = TNat | TInt | TRat
  deriving stock (Eq, Ord, Show)

typeName :: Value -> Text
typeName = \case
  VNat _ -> "自然数"
  VInt _ -> "整数"
  VRat _ -> "有理数"
  VString _ -> "文字列"
  VSymbol _ -> "Symbol"
  VChoice choice -> builtinChoiceName choice
  VPublicAdt typeKey typeArgs _ _ -> argTypeText (ArgAdt typeKey typeArgs)
  VBool _ -> "真偽値"
  VNil -> "nil"
  VArray _ -> "配列"
  VHash _ -> "連想配列"
  VRange _ _ -> "範囲"
  VContent _ -> "content"

-- | The type and the value of a number; Nothing for a value that is not one.
numberOf :: Value -> Maybe (NumType, Rational)
numberOf = \case
  VNat n -> Just (TNat, toRational n)
  VInt i -> Just (TInt, fromInteger i)
  VRat q -> Just (TRat, q)
  _ -> Nothing

{- | A number of a type. The value is one of the type: an integer for
'TInt', and an integer of 0 or more for 'TNat'.
-}
mkNumber :: NumType -> Rational -> Value
mkNumber t q = case t of
  TNat -> VNat (fromInteger (numerator q))
  TInt -> VInt (numerator q)
  TRat -> VRat q

{- | A literal expression for a value, used to substitute S0 values into
expressions deferred to S1. The literal keeps the type of the value.
-}
valueToExpr :: Located Expr -> Value -> Located Expr
valueToExpr at v = Located (locSpan at) $ case v of
  VNat n -> ENat n
  VInt i -> EInt i
  VRat q -> ERat q
  VString s -> EString s
  VSymbol s -> ESymbol s
  VChoice (FontTagChoice (FontTag tag)) -> ECall "FontTag.Tag" [Located (locSpan at) (EString tag)] []
  VChoice (FeatureChoice feature) ->
    let tagArg tag = valueToExpr at (VChoice (FontTagChoice tag))
     in case feature of
          FeatureEnable tag -> ECall "Feature.Enable" [tagArg tag] []
          FeatureDisable tag -> ECall "Feature.Disable" [tagArg tag] []
          FeatureSelect tag n -> ECall "Feature.Select" [tagArg tag, Located (locSpan at) (ENat (fromIntegral n))] []
  VChoice (GradientFillChoice name) -> ECall "PathFill.Gradient" [Located (locSpan at) (ESymbol name)] []
  VChoice choice -> maybe (locValue at) EVar (lookup choice [(c, name) | (name, c) <- nullaryChoices])
  VBool b -> EBool b
  VNil -> ENil
  VArray vs -> EArray (map (valueToExpr at) vs)
  VHash m -> EHash [(k, valueToExpr at x) | (k, x) <- Map.toAscList m]
  VPublicAdt {} -> locValue at
  VContent _ -> locValue at
  VRange a b -> ERange (Located (locSpan at) (EInt a)) (Located (locSpan at) (EInt b))

{- | The namespace vars: the values of [vars] of manifest.toml as values of
expressions (docs/adr/0185). An integer of 0 or more is a natural number,
a date the string of meta.date, a table a hash.
-}
projectVarValues :: Map Text ProjectVar -> Map Text Value
projectVarValues = Map.map value
  where
    value = \case
      VarString t -> VString t
      VarInteger i
        | i >= 0 -> VNat (fromInteger i)
        | otherwise -> VInt i
      VarBool b -> VBool b
      VarDate d -> VString (T.pack (show d))
      VarArray xs -> VArray (map value xs)
      VarTable t -> VHash (Map.map value t)
