-- | The resolution of the values of style.toml: the declared layout values (ADR 0346) and the values that styles reach (root ADR 0497).
module Golem.Project.Style.Resolve
  ( charStyleBackground,
    SizeSource (..),
    paraSizeSource,
    charSizeSource,
    namedChainOf,
    sizeSourcePath,
    sizeSourceText,
    paraRules,
    paraLineBreaks,
    validStyleName,
    resolveStyleValues,
    quantityKindAt,
    isParagraphSpacingPath,
    layoutValueSites,
    TableRules (..),
    tableStyleOf,
    tableRulesOf,
  )
where

import Control.DeepSeq (NFData)
import Control.Monad (foldM, join)
import Data.ByteString qualified as BS
import Data.Char (isAsciiLower, isDigit)
import Data.List (sortOn)
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Maybe (catMaybes, fromMaybe, isJust)
import Data.Ratio ((%))
import Data.Text (Text)
import Data.Text qualified as T
import Data.Text.Encoding qualified as TE
import GHC.Generics (Generic)
import Golem.Length qualified as L
import Golem.Project.Manifest (maxNaturalInt, positionSpan)
import Golem.Project.Style.Read (validStyleName)
import Golem.Project.Style.Schema
import Golem.Project.Style.Types
import Golem.Project.TomlSchema
import Golem.Syntax
import Golem.Syntax.SameKey (SameKey)
import Toml qualified
import Toml.Schema
import Toml.Semantics (valueAnn)
import Toml.Syntax (Position (..))
import Prelude hiding (fail)

{- | The background of a character style, resolved (golem-driver ADR
0029): its background through based-on, or else the background of the
paragraph style code; false is none.
-}
charStyleBackground :: Style -> Text -> Maybe Text
charStyleBackground style name = case charStyle style name >>= csBackground of
  Just b -> b
  Nothing -> join (paraStyle style (Just "code") >>= psBackground)

{- | The definition of style.toml that decided the size of a character
(golem-cli ADR 0008): the definition that writes @size@ (or @mark-size@,
@font-size@), not the one applied, so that one fix fixes every character
of the group.
-}
data SizeSource
  = -- | @[paragraph-styles.<name>]@ @size@, built-in styles included
    SourceParagraphStyle !Text
  | -- | @[character-styles.<name>]@ @size@, regex styles included
    SourceCharacterStyle !Text
  | -- | @[headings.<level>]@ @size@
    SourceHeading !Int
  | -- | @[notes]@ @mark-size@
    SourceNoteMark
  | -- | @[page.grid]@ @font-size@: no definition writes a size
    SourceGrid
  | -- | @[hidden-folio]@ @size@
    SourceHiddenFolio
  | -- | a label of a drawing of Emet, which has its size (root ADR 0808)
    SourceFigure
  deriving stock (Eq, Ord, Show, Generic)
  deriving anyclass (NFData, SameKey)

{- | The paragraph style of a based-on chain that writes @size@ (Nothing is
body); the grid when none of the chain does.
-}
paraSizeSource :: Style -> Maybe Text -> SizeSource
paraSizeSource style mname =
  maybe SourceGrid SourceParagraphStyle (firstWriting (namedChainOf paraParent (stParaStyles style) (fromMaybe "body" mname)))
  where
    firstWriting chain = case [n | (n, d) <- chain, isJust (psSize d)] of
      (n : _) -> Just n
      [] -> Nothing

-- | The character style of a based-on chain that writes @size@, if any.
charSizeSource :: Style -> Text -> Maybe Text
charSizeSource style name = case [n | (n, d) <- namedChainOf (const csBasedOn) (stCharStyles style) name, isJust (csSize d)] of
  (n : _) -> Just n
  [] -> Nothing

-- | 'chainOf' with the name of each definition.
namedChainOf :: (Text -> a -> Maybe Text) -> Map Text a -> Text -> [(Text, a)]
namedChainOf parent styles = go []
  where
    go seen name
      | name `elem` seen = []
      | otherwise = case Map.lookup name styles of
          Nothing -> []
          Just d -> (name, d) : maybe [] (go (name : seen)) (parent name d)

-- | The key of style.toml of a size source, as a path: @paragraph-styles.a.size@.
sizeSourcePath :: SizeSource -> Text
sizeSourcePath = \case
  SourceParagraphStyle n -> "paragraph-styles." <> n <> ".size"
  SourceCharacterStyle n -> "character-styles." <> n <> ".size"
  SourceHeading l -> "headings." <> T.pack (show l) <> ".size"
  SourceNoteMark -> "notes.mark-size"
  SourceGrid -> "page.grid.font-size"
  SourceHiddenFolio -> "hidden-folio.size"
  SourceFigure -> "figure"

-- | A size source as messages name it: @段落スタイル a の size@.
sizeSourceText :: SizeSource -> Text
sizeSourceText = \case
  SourceParagraphStyle n -> "段落スタイル " <> n <> " の size"
  SourceCharacterStyle n -> "文字スタイル " <> n <> " の size"
  SourceHeading l -> "[headings." <> T.pack (show l) <> "] の size"
  SourceNoteMark -> "[notes] の mark-size"
  SourceGrid -> "[page.grid] の font-size"
  SourceHiddenFolio -> "[hidden-folio] の size"
  SourceFigure -> "図版の字"

{- | The rules before and after the paragraphs of a style, resolved
through based-on (golem-driver ADR 0027).
-}
paraRules :: Style -> Maybe Text -> (Maybe RuleSpec, Maybe RuleSpec)
paraRules style name = case paraStyle style name of
  Just d -> (join (psRuleBefore d), join (psRuleAfter d))
  Nothing -> (Nothing, Nothing)

-- | Whether each paragraph style keeps its lines, resolved (docs/adr ADR 0005).
paraLineBreaks :: Style -> Map Text LineBreaks
paraLineBreaks style =
  Map.fromList [(n, fromMaybe JoinLines (psLineBreaks d)) | n <- Map.keys (stParaStyles style), Just d <- [paraStyle style (Just n)]]

{- | Resolve typed layout values in the TOML tree while retaining each use's
original position (ADR 0346). The declaration table is removed only after
its names and values have been checked.
-}
resolveStyleValues :: FileId -> Text -> Table' Position -> Either Diagnostic (Table' Position, Map Text (QuantityKind, QuantityValue))
resolveStyleValues fid src (MkTable root) = do
  definitions <- case Map.lookup "values" root of
    Nothing -> Right Map.empty
    Just (_, Table' _ (MkTable kinds)) -> do
      entries <- fmap concat . traverse typeEntries $ Map.toList kinds
      foldM insert Map.empty (sortOn (place . third) entries)
    Just (_, v) -> Left (bad "G03163" (valueAnn v) "values には length、aki、count の表を書きます")
  resolved <- foldM (\cache name -> snd <$> resolveName definitions cache [] name) Map.empty (Map.keys definitions)
  MkTable changed <- rewrite definitions [] resolved (MkTable (Map.delete "values" root))
  pure (MkTable changed, resolved)
  where
    typeEntries (kindName, (_, v)) = case (kindName, v) of
      ("length", Table' _ (MkTable entries)) -> Right [(name, LengthKind, pos, value) | (name, (pos, value)) <- Map.toList entries]
      ("aki", Table' _ (MkTable entries)) -> Right [(name, AkiKind, pos, value) | (name, (pos, value)) <- Map.toList entries]
      ("count", Table' _ (MkTable entries)) -> Right [(name, CountKind, pos, value) | (name, (pos, value)) <- Map.toList entries]
      _ -> Left (bad "G03163" (valueAnn v) ("values." <> kindName <> " は length、aki、count の表にします"))
    third (_, _, x, _) = x
    place (Position _ line column) = (line, column)
    insert defs (name, kind, pos, value)
      | not (validName name) || reservedName name = Left (bad "G03255" pos ("値の名前が正しくありません: " <> name))
      | Map.member name defs = Left (bad "G03254" pos ("値の名前を重複して登録しています: " <> name))
      | otherwise = Right (Map.insert name (kind, value) defs)
    validName name = case T.uncons name of
      Just (first, rest) -> isAsciiLower first && T.all (\c -> isAsciiLower c || isDigit c || c == '-') rest
      Nothing -> False
    reservedName name = name `elem` ["pt", "in", "mm", "Q", "H", "zw", "ベタ", "全角", "二分", "三分", "四分", "五分", "六分", "八分", "二分四分"]
    bad code pos = diagnostic code Error (positionSpan fid src (Just pos))
    resolveName defs cache stack name = case Map.lookup name cache of
      Just result -> Right (result, cache)
      Nothing -> case Map.lookup name defs of
        Nothing -> Left (bad "G03257" (Position 0 1 1) ("値の名前がありません: " <> name))
        Just (kind, value)
          | name `elem` stack -> Left (bad "G03162" (valueAnn value) ("値の宣言が循環しています: " <> T.intercalate " → " (reverse (name : stack))))
          | otherwise -> do
              (resolved, cache') <- resolveValue defs cache (name : stack) kind value
              let result = (kind, resolved)
              Right (result, Map.insert name result cache')
    resolveValue defs cache stack kind value = case value of
      Integer' pos n
        | kind == CountKind, n >= 0, n <= toInteger maxNaturalInt -> Right (QuantityCount n, cache)
        | kind /= CountKind, n == 0 -> Right (QuantityText "0", cache)
        | otherwise -> Left (bad "G03256" pos "宣言の値が種類に合いません")
      Text' pos raw -> term defs cache stack kind pos (T.strip raw)
      _ -> Left (bad "G03256" (valueAnn value) "宣言の値が種類に合いません")
    term defs cache stack kind pos raw = case kind of
      LengthKind
        | Just _ <- parseSignedDim raw -> Right (QuantityText raw, cache)
        | validName raw -> reference defs cache stack kind pos raw
        | oversizedDim raw -> Left (bad "G03143" pos (oversizedDimText raw))
        | otherwise -> Left (bad "G03256" pos ("長さの宣言値が正しくありません: " <> raw))
      AkiKind
        | Just _ <- parseAki raw -> Right (QuantityText raw, cache)
        | validName raw -> reference defs cache stack kind pos raw
        | oversizedDim raw -> Left (bad "G03143" pos (oversizedDimText raw))
        | otherwise -> Left (bad "G03256" pos ("アキ量の宣言値が正しくありません: " <> raw))
      CountKind -> do
        (values, cache') <-
          foldM
            ( \(values, current) atom -> do
                (n, next) <- countAtom current atom
                Right (n : values, next)
            )
            ([], cache)
            (T.splitOn "+" raw)
        let total = sum values
        if total <= toInteger maxNaturalInt then Right (QuantityCount total, cache') else Left (bad "G03256" pos "行数が上限を超えています")
        where
          countAtom current atom
            | let t = T.strip atom, not (T.null t), T.all isDigit t = Right (read (T.unpack (T.strip atom)), current)
            | validName (T.strip atom) = do
                (v, next) <- reference defs current stack CountKind pos (T.strip atom)
                case v of
                  QuantityCount n -> Right (n, next)
                  _ -> Left (bad "G03256" pos "行数の宣言値が正しくありません")
            | oversizedDim raw = Left (bad "G03143" pos (oversizedDimText raw))
            | otherwise = Left (bad "G03256" pos ("行数の宣言値が正しくありません: " <> raw))
    reference defs cache stack wanted pos name = do
      case Map.lookup name defs of
        Nothing -> Left (bad "G03257" pos ("値の名前がありません: " <> name))
        Just _ -> do
          ((actual, resolved), next) <- resolveName defs cache stack name
          if actual == wanted then Right (resolved, next) else Left (bad "G03258" pos ("値 " <> name <> " の種類が違います: 要求 " <> kindText wanted <> "、実際 " <> kindText actual))
    kindText = \case
      LengthKind -> "length"
      AkiKind -> "aki"
      CountKind -> "count"
    expected = quantityKindAt
    rewrite defs path names (MkTable entries) = MkTable <$> Map.traverseWithKey (\key (pos, value) -> (pos,) <$> rewriteValue defs (path <> [key]) names value) entries
    rewriteValue defs path names = \case
      Table' pos entries -> Table' pos <$> rewrite defs path names entries
      List' pos xs -> List' pos <$> traverse (rewriteValue defs path names) xs
      Text' pos raw
        | isParagraphSpacingPath path,
          isJust (parseSignedDim raw) ->
            Right (Text' pos raw)
      Text' pos "auto"
        | lastMayText path == Just "line-pitch",
          "paragraph-styles" `elem` path ->
            Right (Text' pos "auto")
      Text' pos raw
        | isParagraphSpacingPath path,
          Just (LengthKind, QuantityText value) <- Map.lookup raw names ->
            Right (Text' pos value)
      Text' pos raw
        | isParagraphSpacingPath path || isParagraphPitchPath path,
          validName raw,
          Map.notMember raw names ->
            Right (Text' pos raw)
      Text' pos raw
        | Just CountKind <- expected path,
          T.all (\c -> isDigit c || c == '+' || c == ' ' || c == '-' || isAsciiLower c) raw,
          not (T.null raw) -> do
            result <- fst <$> term defs names [] CountKind pos (T.strip raw)
            case result of
              QuantityCount n -> Right (Integer' pos n)
              _ -> Right (Text' pos raw)
      Text' pos raw
        | Just kind <- expected path,
          validName raw -> case Map.lookup raw names of
            Nothing -> Left (bad "G03257" pos ("値の名前がありません: " <> raw))
            Just (actual, item)
              | actual /= kind -> Left (bad "G03258" pos ("値 " <> raw <> " の種類が違います: 要求 " <> kindText kind <> "、実際 " <> kindText actual))
              | otherwise -> Right (case item of QuantityText t -> Text' pos t; QuantityCount n -> Integer' pos n)
      value -> Right value

quantityKindAt :: [Text] -> Maybe QuantityKind
quantityKindAt path = case nodeAt styleSchema path of
  Just (NValue LDimension) -> Just LengthKind
  Just (NEither [NValue (LEnum ["auto"]), NValue LDimension]) -> Just LengthKind
  Just (NEither [NValue LInteger, NValue LDimension]) -> Just CountKind
  Just (NValue LInteger) | lastMay path `elem` map Just ["lines", "keep-first-lines", "keep-last-lines", "keep-with-next", "space-before", "space-after", "space-between"] -> Just CountKind
  _ | lastMay path `elem` map Just ["optimum", "minimum", "maximum"], "aki-sets" `elem` path -> Just AkiKind
  _ -> Nothing
  where
    lastMay [] = Nothing
    lastMay xs = Just (last xs)

isParagraphSpacingPath :: [Text] -> Bool
isParagraphSpacingPath path = "paragraph-styles" `elem` path && lastMayText path `elem` map Just ["space-before", "space-after", "space-between"]

isParagraphPitchPath :: [Text] -> Bool
isParagraphPitchPath path = "paragraph-styles" `elem` path && lastMayText path == Just "line-pitch"

lastMayText :: [a] -> Maybe a
lastMayText [] = Nothing
lastMayText xs = Just (last xs)

{- | Typed declaration and reference spans in style.toml, as UTF-8 byte
offsets. The last flag marks a declaration (ADR 0346).
-}
layoutValueSites :: Text -> [(Text, Text, Int, Int, Bool)]
layoutValueSites src = case Toml.parse src of
  Left _ -> []
  Right root -> declarations root <> uses [] root
  where
    declarations (MkTable root) = case Map.lookup "values" root of
      Just (_, Table' _ (MkTable kinds)) ->
        [ (kind, name, start, start + BS.length (TE.encodeUtf8 name), True)
        | (kind, (_, Table' _ (MkTable entries))) <- Map.toList kinds,
          kind `elem` ["length", "aki", "count"],
          (name, (pos, _)) <- Map.toList entries,
          Just start <- [findName pos (T.length name + 2) name]
        ]
      _ -> []
    known = [(kind, name) | (kind, name, _, _, True) <- case Toml.parse src of Right root -> declarations root; Left _ -> []]
    uses path (MkTable entries) =
      concat
        [ walk (path <> [key]) value
        | (key, (_, value)) <- Map.toList entries
        ]
    walk path = \case
      Table' _ tab -> uses path tab
      List' _ xs -> concatMap (walk path) xs
      Text' pos raw ->
        [ (kind, name, start, start + BS.length (TE.encodeUtf8 name), False)
        | kind <- if isParagraphSpacingPath path then ["length", "count"] else catMaybes [kindAt path],
          (kind', name) <- known,
          kind' == kind,
          start <- findNames pos (T.length raw + 2) name
        ]
      _ -> []
    kindAt path = case path of
      ["values", "length", _] -> Just "length"
      ["values", "aki", _] -> Just "aki"
      ["values", "count", _] -> Just "count"
      _ -> fmap kindText (quantityKindAt path)
    kindText = \case
      LengthKind -> "length"
      AkiKind -> "aki"
      CountKind -> "count"
    findName pos width name = case findNames pos width name of
      x : _ -> Just x
      [] -> Nothing
    findNames pos width name = case positionSpan (FileId 0) src (Just pos) of
      sp -> scan (spanStart sp) (T.take width (TE.decodeUtf8Lenient (BS.drop (spanStart sp) (TE.encodeUtf8 src))))
      where
        scan off text = case T.breakOn name text of
          (_, rest) | T.null rest -> []
          (before, rest) ->
            let start = off + BS.length (TE.encodeUtf8 before)
                after = T.drop (T.length name) rest
                boundary c = isAsciiLower c || isDigit c || c == '-'
                leftOk = T.null before || not (boundary (T.last before))
                rightOk = T.null after || not (boundary (T.head after))
             in [start | leftOk && rightOk] <> scan (start + BS.length (TE.encodeUtf8 name)) after

{- | The rules of a table (root ADR 0526), each a line style or none: the
start and the end of a part of the table (above and below it in
horizontal text), the edges at the start and the end of its lines, below
the header row, between the body rows and between the columns.
-}
data TableRules = TableRules
  { trFrameBefore :: !(Maybe LineStyleDef),
    trFrameAfter :: !(Maybe LineStyleDef),
    trFrameStart :: !(Maybe LineStyleDef),
    trFrameEnd :: !(Maybe LineStyleDef),
    trHeader :: !(Maybe LineStyleDef),
    trRows :: !(Maybe LineStyleDef),
    trColumns :: !(Maybe LineStyleDef)
  }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (NFData, SameKey)

{- | The name of the table style a table is set by (root ADR 0526): its
own when it is there (the built-in default or a key of [table-styles]),
else that of [tables] table-style when it is there, else default.
-}
tableStyleOf :: Style -> Maybe Text -> Text
tableStyleOf s name = case name of
  Just n | known n -> n
  _ -> case stTableStyle s of
    Just n | known n -> n
    _ -> "default"
  where
    known n = n == "default" || Map.member n (stTableStyles s)

{- | The rules of a table by the name of its table style (root ADR 0526,
'tableStyleOf'): each rule key that its style writes, else that default
writes, else that of the built-in default; a name of a line style that
[line-styles] does not have (G03311) draws nothing.
-}
tableRulesOf :: Style -> Maybe Text -> TableRules
tableRulesOf s name =
  TableRules (rule "frame-before") (rule "frame-after") (rule "frame-start") (rule "frame-end") (rule "header") (rule "rows") (rule "columns")
  where
    written n = maybe Map.empty (\(TableStyleDef m) -> m) (Map.lookup n (stTableStyles s))
    rules = written (tableStyleOf s name) `Map.union` written "default" `Map.union` builtinTableRules
    rule k =
      Map.lookup k rules >>= \case
        TableRuleOff -> Nothing
        TableRuleNamed l -> Map.lookup l (stLineStyles s)
        TableRuleLine ls -> Just ls

{- | The rules of the built-in table style default (root ADR 0526): those
of the tables before it, 0.6pt before and after a part of the table and
0.3pt below the header row (golem-driver ADR 0031).
-}
builtinTableRules :: Map Text TableRuleDef
builtinTableRules =
  Map.fromList
    [ ("frame-before", solid (6 % 10)),
      ("frame-after", solid (6 % 10)),
      ("frame-start", TableRuleOff),
      ("frame-end", TableRuleOff),
      ("header", solid (3 % 10)),
      ("rows", TableRuleOff),
      ("columns", TableRuleOff)
    ]
  where
    solid pt = TableRuleLine (LineStyleDef (L.toSp L.Pt pt) Nothing RuleSolid)
