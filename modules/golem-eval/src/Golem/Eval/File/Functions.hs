{- | The functions of .emet in the evaluation of a file (docs/adr/0162,
root ADR 0497): their namespace, the check of their output and the
filters. The calls of the functions are evaluated with the inlines and the
blocks, which they evaluate in turn.
-}
module Golem.Eval.File.Functions
  ( functionNamespace,
    outputChecked,
    fontRolesChecked,
    functionFilterNames,
    unknownFontRoles,
    unknownFontRole,
    fillFilterKenten,
    fillKenten,
    fillKentenBlock,
  )
where

import Control.Monad.State.Strict
import Data.List.NonEmpty qualified as NE
import Data.Map.Strict qualified as Map
import Data.Maybe (fromMaybe, mapMaybe)
import Data.Set qualified as Set
import Data.Text (Text)
import Golem.Doc.IR
import Golem.Doc.Made (documentFontRoles)
import Golem.Eval.File.Context
import Golem.Eval.Functions
import Golem.Project.Style.Local (paraStyleKeys)
import Golem.Project.Style.Types (Style (..))
import Golem.Syntax

{- | The namespace of a command of a .emet (docs/adr/0162): Left with the
diagnostic of a namespace the file has not imported (@code@), or of a
namespace of variables of a .gm (G02160, root ADR 0547), or what the namespace
gives: its functions, or why the evaluation cannot call them (root ADR
0461).
-}
functionNamespace :: Text -> SrcSpan -> Text -> Text -> M (Either Diagnostic FunctionRef)
functionNamespace code nsp ns shown = do
  -- the namespace is used, for the lint of unused imports (G05003)
  modify' (\s -> s {stNsRefs = Map.insertWith Set.union ns (Set.singleton shown) (stNsRefs s)})
  refs <- gets stFunctions
  isVars <- gets (Map.member ns . stNamespaces)
  pure $ case Map.lookup ns refs of
    Just ref -> Right ref
    Nothing
      | isVars -> Left (diagnostic "G02160" Error nsp ("名前空間 " <> ns <> " は .gm の変数の取り込みで、コマンドを持ちません: " <> shown))
      | otherwise -> Left (diagnostic code Error nsp ("未定義の名前空間 " <> ns <> " のコマンドです: " <> shown))

{- | The names a function put in its output, checked as the built-in
commands check them (docs/adr/0162): a character style (G02018), a
swatch (G02017), a paragraph style (G02047), a shape of kenten (G02039)
and a key of the bibliography (G02021), at the call, and the font roles
('fontRolesChecked'). False after an error: the caller drops the output.
-}
outputChecked :: EvalContext -> SrcSpan -> [Inline] -> [Block] -> M Bool
outputChecked ctx sp is bs = do
  let errors = nameErrors ctx is bs
  mapM_ (\(c, m) -> err c sp m) errors
  roles <- fontRolesChecked ctx sp is bs
  pure (null errors && roles)

{- | The font roles of the units and of the pictures drawn with characters
in the output of a function or of a command of a plugin (root ADR 0877):
G03008 at the call for each role that [fonts] does not have. False after
an error: the caller drops the output.
-}
fontRolesChecked :: EvalContext -> SrcSpan -> [Inline] -> [Block] -> M Bool
fontRolesChecked ctx sp is bs = do
  let made = Document (spanFile sp) (Block sp Nothing Nothing (Paragraph Nothing is) : bs)
      roles = Set.fromList (map snd (unknownFontRoles (ctxStyle ctx) made))
  mapM_ (report . unknownFontRole sp) roles
  pure (null roles)

-- | The font roles of a document that [fonts] does not have, each with the span of the unit or the picture that names it (root ADR 0877).
unknownFontRoles :: Style -> Document -> [(SrcSpan, Text)]
unknownFontRoles style d = [(sp, role) | (sp, role) <- documentFontRoles d, Map.notMember role (stFonts style)]

-- | G03008 of a font role that the manuscript, a function or a filter names.
unknownFontRole :: SrcSpan -> Text -> Diagnostic
unknownFontRole sp role = diagnostic "G03008" Error sp ("style.toml にないフォントの役割です: " <> role)

-- | The errors of the names of inlines and blocks, each name once.
nameErrors :: EvalContext -> [Inline] -> [Block] -> [(Text, Text)]
nameErrors ctx is bs =
  let uses = nameUses ctx is bs
   in concat [Set.toList (Set.fromList [(c', m) | (_, c', m) <- uses, c' == c]) | c <- ["G02018", "G02017", "G02047", "G02288", "G02039", "G02021"]]

{- | The errors of the names of inlines and blocks, one for each node that
uses a name, at the node (root ADR 0609), by code, in the order of the
document.
-}
nameUses :: EvalContext -> [Inline] -> [Block] -> [(SrcSpan, Text, Text)]
nameUses ctx is bs =
  let inl = universeInlines (is <> concatMap blockInlines (universeBlocks bs))
   in [(sp, "G02018", "定義されていない文字スタイルです: " <> x) | CharStyle sp x _ <- inl, not (Set.member x (ctxCharStyles ctx))]
        <> [(sp, "G02017", "style.toml にないスウォッチです: " <> x) | Color sp x _ <- inl, not (Set.member x (ctxSwatches ctx))]
        <> [(sp, "G02047", "定義されていない段落スタイルです: " <> styleRefName r) | (sp, r) <- concatMap paraStyleOf (universeBlocks bs), not (Map.member (styleRefName r) (ctxParaStyles ctx))]
        <> [(sp, "G02288", "@style の名前付き引数に書けない名前です: " <> k) | (sp, r) <- concatMap paraStyleOf (universeBlocks bs), k <- Map.keys (styleRefKeys r), k == "based-on" || k `notElem` paraStyleKeys]
        <> [(sp, "G02039", "未知の圏点の形です: " <> x) | Kenten sp (Just x) _ <- inl, x `notElem` kentenShapes]
        <> [(sp, "G02021", "書誌データにないキーです: " <> x) | Cite sp items <- inl, x <- map citKey items, not (Set.member x (ctxCiteKeys ctx))]
  where
    -- the paragraph style of a paragraph, theorem, and cells of a table (docs/adr/0262, root ADR 0739)
    paraStyleOf (Block sp _ _ body) = case body of
      Paragraph (Just x) _ -> [(sp, x)]
      TheoremBlock x _ _ -> [(sp, x)]
      TableBlock Table {tableStyle = Just x} -> [(sp, x)]
      _ -> []
    universeBlocks = concatMap (\b -> b : universeBlocks (innerBlocks b))
    innerBlocks (Block _ _ _ body) = case body of
      BulletList items -> concatMap itemBlocks items
      OrderedList items -> concatMap itemBlocks items
      DefList gs -> concat (concatMap dgDefs gs)
      FigureBlock f -> figCaption f
      FrameBlock _ inner -> inner
      QuoteBlock inner -> inner
      TocBlock _ inner -> NE.toList inner
      _ -> []
    blockInlines (Block _ _ _ body) = case body of
      Paragraph _ xs -> xs
      Heading _ a xs -> fromMaybe [] (haTocTitle a) <> xs
      TableBlock t -> fromMaybe [] (tableCaption t) <> concat (tableHeader t) <> concat (concat (tableRows t))
      DefList gs -> concat (concatMap dgTerms gs)
      CodeBlock c -> fromMaybe [] (codeCaption c)
      _ -> []
    universeInlines = concatMap (\i -> i : universeInlines (children i))
    children = \case
      Kenten _ _ xs -> xs
      Color _ _ xs -> xs
      CharStyle _ _ xs -> xs
      OpenTypeFeatures _ _ _ xs -> xs
      FontAxes _ _ _ xs -> xs
      FontFallback _ _ xs -> xs
      Outlined _ xs -> xs
      Note _ _ _ nb -> concat (noteParagraphs nb)
      Sidenote _ _ _ nb -> concat (noteParagraphs nb)
      Endnote _ _ _ nb -> concat (noteParagraphs nb)
      Cite _ items -> citeInlines items
      ChannelItem _ c -> ciBody c
      IndexMark _ e -> concat (ieTerms e)
      Link _ _ xs -> xs
      Lang _ _ xs -> xs
      Resolved _ _ _ xs -> xs
      Distribute _ _ xs -> xs
      Boxed _ _ xs -> xs
      Ruby _ _ a -> mapMaybe withRubyInline (raBase a)
      _ -> []
    withRubyInline :: InlineNoRuby -> Maybe Inline
    withRubyInline = \case
      Text a t -> Just (Text a t)
      _ -> Nothing

{- | The errors of the names of a document after the filters of .emet
(docs/adr/0162), one for each node that uses a name, at the node (root
ADR 0609): the filters of a plugin check the paragraph styles alone
('unknownParaStyles').
-}
functionFilterNames :: EvalContext -> Document -> [Diagnostic]
functionFilterNames ctx d
  | Set.member (ctxPath ctx) (ftFilterFiles (ctxFunctions ctx)) =
      [diagnostic c Error sp m | (sp, c, m) <- nameUses ctx [] (docBlocks d), c `notElem` ["G02047", "G02288"]]
  | otherwise = []

-- | 'fillKenten' over a document a filter of a .emet applies to (docs/adr/0162).
fillFilterKenten :: EvalContext -> Document -> Document
fillFilterKenten ctx d
  | Set.member (ctxPath ctx) (ftFilterFiles (ctxFunctions ctx)) = d {docBlocks = map (fillKentenBlock ctx) (docBlocks d)}
  | otherwise = d

-- | A kenten a function made without a shape takes the default of style.toml (docs/adr/0162).
fillKenten :: EvalContext -> Inline -> Inline
fillKenten ctx = \case
  Kenten s Nothing xs -> Kenten s (Just (ctxDefaultKenten ctx)) (map (fillKenten ctx) xs)
  Kenten s sh xs -> Kenten s sh (map (fillKenten ctx) xs)
  Color s c xs -> Color s c (map (fillKenten ctx) xs)
  CharStyle s c xs -> CharStyle s c (map (fillKenten ctx) xs)
  OpenTypeFeatures s features fallback xs -> OpenTypeFeatures s features fallback (map (fillKenten ctx) xs)
  FontAxes s instanceName axes xs -> FontAxes s instanceName axes (map (fillKenten ctx) xs)
  FontFallback s roles xs -> FontFallback s roles (map (fillKenten ctx) xs)
  Outlined s xs -> Outlined s (map (fillKenten ctx) xs)
  Note s n lbl bs -> Note s n lbl (mapNoteBody (map (fillKenten ctx)) bs)
  Sidenote s n lbl bs -> Sidenote s n lbl (mapNoteBody (map (fillKenten ctx)) bs)
  Endnote s n lbl bs -> Endnote s n lbl (mapNoteBody (map (fillKenten ctx)) bs)
  Link s u xs -> Link s u (map (fillKenten ctx) xs)
  Lang s l xs -> Lang s l (map (fillKenten ctx) xs)
  Resolved s k l xs -> Resolved s k l (map (fillKenten ctx) xs)
  Distribute s w xs -> Distribute s w (map (fillKenten ctx) xs)
  Boxed s w xs -> Boxed s w (map (fillKenten ctx) xs)
  IndexMark s e -> IndexMark s e {ieTerms = map (map (fillKenten ctx)) (ieTerms e)}
  i -> i

-- | 'fillKenten' in the inlines of blocks.
fillKentenBlock :: EvalContext -> Block -> Block
fillKentenBlock ctx (Block sp l lang body) = Block sp l lang $ case body of
  Paragraph st xs -> Paragraph st (map f xs)
  Heading lv a xs -> Heading lv a (map f xs)
  BulletList items -> BulletList [ListItem n (map (fillKentenBlock ctx) bs) | ListItem n bs <- items]
  OrderedList items -> OrderedList [ListItem n (map (fillKentenBlock ctx) bs) | ListItem n bs <- items]
  DefList gs -> DefList [DefGroup (map (map f) ts) (map (map (fillKentenBlock ctx)) ds) | DefGroup ts ds <- gs]
  TableBlock t -> TableBlock t {tableCaption = map f <$> tableCaption t, tableHeader = map (map f) (tableHeader t), tableRows = map (map (map f)) (tableRows t)}
  FrameBlock name bs -> FrameBlock name (map (fillKentenBlock ctx) bs)
  QuoteBlock bs -> QuoteBlock (map (fillKentenBlock ctx) bs)
  TocBlock depth bs -> TocBlock depth (fmap (fillKentenBlock ctx) bs)
  other -> other
  where
    f = fillKenten ctx
